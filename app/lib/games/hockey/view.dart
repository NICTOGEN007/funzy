import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import '../snakesladders/confetti.dart';
import 'painter.dart';

const _h = HockeyTable.height;

/// Finger positions are sent at most this often.
const _sendEvery = 1 / 30;

/// Between snapshots, things are carried forward by their velocity for at
/// most this long (seconds).
const _maxExtrapolation = 0.1;

class HockeyView extends StatefulWidget {
  const HockeyView({super.key, required this.session});

  final GameSession session;

  @override
  State<HockeyView> createState() => _HockeyViewState();
}

class _HockeyViewState extends State<HockeyView>
    with SingleTickerProviderStateMixin {
  final _scene = HockeyScene();
  late final Ticker _ticker = createTicker(_frame);
  StreamSubscription<Map<String, dynamic>>? _sub;

  Map<String, dynamic> _state = const {};
  double _now = 0; // seconds on the ticker's clock, as of the latest frame

  // Newest snapshot: where things were and how fast they moved when it came in.
  double _snapAt = 0;
  List<double> _puckSnap = const [0.5, _h / 2, 0, 0];
  final _malletSnap = <String, List<double>>{};
  final _malletTeam = <String, int>{};
  Offset _puckDrawn = const Offset(0.5, _h / 2);
  final _malletDrawn = <String, Offset>{};

  // This player's own mallet runs ahead of the host on a local copy of the
  // host's movement rules, so it never waits for the network.
  Offset? _finger;
  Offset? _predicted;
  Offset? _lastSent;
  double _lastSend = -1;
  int? _pointer;
  Rect _tableRect = Rect.zero;

  // Sound and effects driven by what the host reports.
  int _lastEvent = 0;
  String _lastPhase = '';
  int _lastBeep = -1;
  double _wallSfxAt = -1;
  double _goUntil = -1;
  bool _celebrate = false;

  SfxService get _sfx => SfxService.instance;
  String get _me => widget.session.localPlayerId;

  @override
  void initState() {
    super.initState();
    _ticker.start();
    final first = widget.session.latestState;
    if (first != null) _onState(first);
    _sub = widget.session.states.listen((s) {
      _onState(s);
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker.dispose();
    _scene.dispose();
    super.dispose();
  }

  // ---- host snapshots ----------------------------------------------------

  List<double> _nums(Object? list) => [
    for (final v in list as List) (v as num).toDouble(),
  ];

  void _onState(Map<String, dynamic> s) {
    final first = _state.isEmpty;
    _state = s;
    _snapAt = _now;
    _puckSnap = _nums(s['puck']);
    for (final m in (s['mallets'] as List).cast<Map<String, dynamic>>()) {
      final id = m['id'] as String;
      _malletSnap[id] = _nums(m['p']);
      _malletTeam[id] = m['team'] as int;
    }
    _malletSnap.removeWhere(
      (id, _) => !(s['mallets'] as List).any((m) => (m as Map)['id'] == id),
    );

    _scene
      ..doubles = s['doubles'] as bool
      ..myTeam = s['myTeam'] as int
      ..zone = s['zone'] == null ? null : _nums(s['zone'])
      ..score = (s['score'] as List).cast<int>();

    if (first) {
      _puckDrawn = Offset(_puckSnap[0], _puckSnap[1]);
      _lastEvent = _events(s).fold(0, (m, e) => math.max(m, e['i'] as int));
    } else {
      _playEvents(s);
    }
    _onPhase(s);
  }

  List<Map<String, dynamic>> _events(Map<String, dynamic> s) =>
      (s['events'] as List).cast<Map<String, dynamic>>();

  void _playEvents(Map<String, dynamic> s) {
    final myTeam = s['myTeam'] as int;
    final fresh = _events(s).where((e) => (e['i'] as int) > _lastEvent).toList()
      ..sort((a, b) => (a['i'] as int).compareTo(b['i'] as int));
    for (final e in fresh) {
      _lastEvent = e['i'] as int;
      final power = (e['v'] as num).toDouble();
      switch (e['k']) {
        case 'hit':
          _sfx.play(
            Sfx.puckHit,
            volume: 0.35 + 0.65 * power,
            speed: 0.9 + 0.25 * power,
          );
          if (e['team'] == myTeam) HapticFeedback.lightImpact();
        case 'wall':
          if (_now - _wallSfxAt > 0.06) {
            _wallSfxAt = _now;
            _sfx.play(Sfx.puckWall, volume: 0.15 + 0.5 * power);
          }
        case 'goal':
          final scorer = e['team'] as int;
          _sfx.play(Sfx.goal);
          HapticFeedback.heavyImpact();
          _scene
            ..flash = 1
            ..flashColor = hockeyTeamColor(scorer)
            ..flashAtTop = scorer == myTeam;
      }
    }
  }

  void _onPhase(Map<String, dynamic> s) {
    final phase = s['phase'] as String;
    if (phase == 'countdown') {
      final beep = (s['left'] as num).ceil();
      if (beep != _lastBeep && beep >= 1) _sfx.play(Sfx.beep);
      _lastBeep = beep;
    } else {
      _lastBeep = -1;
    }
    if (_lastPhase == 'countdown' && phase == 'play') {
      _sfx.play(Sfx.go);
      _goUntil = _now + 0.7;
    }
    if (phase == 'over' && _lastPhase != 'over' && _lastPhase.isNotEmpty) {
      final score = (s['score'] as List).cast<int>();
      final myTeam = s['myTeam'] as int;
      final target = s['target'] as int;
      final lost = score[1 - myTeam] >= target;
      _sfx.play(lost ? Sfx.blocked : Sfx.win);
      if (!lost) _celebrate = true;
    }
    _lastPhase = phase;
  }

  // ---- frame loop --------------------------------------------------------

  Offset _extrapolate(List<double> p, double age) =>
      Offset(p[0] + p[2] * age, p[1] + p[3] * age);

  Offset _approach(Offset from, Offset to, double dt, double rate) {
    if ((to - from).distance > 0.35) return to; // a reset, not a movement
    return from + (to - from) * (1 - math.exp(-dt * rate));
  }

  void _frame(Duration elapsed) {
    final now = elapsed.inMicroseconds / 1e6;
    final dt = math.min(0.05, now - _now);
    _now = now;
    if (_state.isEmpty) return;

    final age = math.min(_maxExtrapolation, now - _snapAt);
    final phase = _state['phase'] as String;

    // Puck.
    var target = _extrapolate(_puckSnap, phase == 'play' ? age : 0);
    const pr = HockeyTable.puckRadius;
    target = Offset(target.dx.clamp(pr, 1 - pr), target.dy);
    _puckDrawn = _approach(_puckDrawn, target, dt, 24);
    final trail = _scene.trail;
    if (phase == 'play') {
      trail.add(_puckDrawn);
      if (trail.length > 9) trail.removeAt(0);
    } else if (trail.isNotEmpty) {
      trail.removeAt(0);
    }
    _scene
      ..puckX = _puckDrawn.dx
      ..puckY = _puckDrawn.dy
      ..puckVisible = phase != 'goal'
      ..flash = math.max(0, _scene.flash - dt * 1.3);

    // Mallets.
    final out = <HockeyMallet>[];
    for (final entry in _malletSnap.entries) {
      final id = entry.key;
      final host = _extrapolate(entry.value, age);
      final mine = id == _me;
      Offset drawn;
      if (mine) {
        drawn = _predictOwn(host, dt);
      } else {
        drawn = _approach(_malletDrawn[id] ?? host, host, dt, 24);
      }
      _malletDrawn[id] = drawn;
      out.add(HockeyMallet(id, _malletTeam[id]!, drawn.dx, drawn.dy, mine));
    }
    _malletDrawn.removeWhere((id, _) => !_malletSnap.containsKey(id));
    _scene.mallets = out;
    _scene.repaint();

    _sendFinger(now);
  }

  Offset _predictOwn(Offset host, double dt) {
    var p = _predicted ?? host;
    final finger = _finger;
    if (finger == null) {
      p = host;
    } else {
      final to = finger - p;
      final reach = HockeyTable.malletSpeed * dt;
      p = to.distance <= reach ? finger : p + to / to.distance * reach;
      // Stay honest: if the host disagrees (puck shoved us), drift back.
      final err = host - p;
      if (err.distance > 0.12) p += err * (1 - math.exp(-dt * 6));
    }
    return _predicted = p;
  }

  // ---- input -------------------------------------------------------------

  Offset _toTable(Offset local) {
    final p = (local - _tableRect.topLeft) / _tableRect.width;
    final z = _scene.zone;
    if (z == null) return Offset(p.dx.clamp(0, 1), p.dy.clamp(_h / 2, _h));
    return Offset(p.dx.clamp(z[0], z[1]), p.dy.clamp(z[2], z[3]));
  }

  void _pointerDown(PointerDownEvent e) {
    if (_pointer != null || _state['phase'] == 'over') return;
    _pointer = e.pointer;
    _finger = _toTable(e.localPosition);
    _sendFinger(_now, force: true);
  }

  void _pointerMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    _finger = _toTable(e.localPosition);
  }

  void _pointerEnd(PointerEvent e) {
    if (e.pointer == _pointer) _pointer = null;
  }

  void _sendFinger(double now, {bool force = false}) {
    final f = _finger;
    if (f == null || f == _lastSent) return;
    if (!force && now - _lastSend < _sendEvery) return;
    _lastSend = now;
    _lastSent = f;
    widget.session.sendAction({'type': 'move', 'x': f.dx, 'y': f.dy});
  }

  // ---- layout ------------------------------------------------------------

  String _names(int team) {
    final names = [
      for (final m in (_state['mallets'] as List).cast<Map<String, dynamic>>())
        if (m['team'] == team)
          m['id'] == _me
              ? 'You'
              : widget.session.player(m['id'] as String)?.name ?? '?',
    ];
    return names.join(' & ');
  }

  @override
  Widget build(BuildContext context) {
    if (_state.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return LayoutBuilder(
      builder: (context, box) {
        final showHeader = box.maxHeight >= 520;
        final headerH = showHeader ? 60.0 : 0.0;
        const pad = 8.0;
        final availH = box.maxHeight - headerH - 2 * pad;
        final w = math.max(40.0, math.min(box.maxWidth - 2 * pad, availH / _h));
        _tableRect = Rect.fromLTWH(
          (box.maxWidth - w) / 2,
          headerH + (box.maxHeight - headerH - w * _h) / 2,
          w,
          w * _h,
        );
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _pointerDown,
          onPointerMove: _pointerMove,
          onPointerUp: _pointerEnd,
          onPointerCancel: _pointerEnd,
          child: Stack(
            children: [
              if (showHeader)
                Positioned(
                  left: 20,
                  right: 20,
                  top: 0,
                  height: headerH,
                  child: _header(),
                ),
              Positioned.fromRect(
                rect: _tableRect,
                child: RepaintBoundary(
                  child: CustomPaint(painter: HockeyPainter(_scene)),
                ),
              ),
              Positioned.fromRect(
                rect: _tableRect,
                child: IgnorePointer(child: _overlay(w)),
              ),
              if (_celebrate) const Positioned.fill(child: Confetti()),
            ],
          ),
        );
      },
    );
  }

  Widget _header() {
    final score = (_state['score'] as List).cast<int>();
    final myTeam = _state['myTeam'] as int;
    Widget side(int team, CrossAxisAlignment align) => Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: align,
        children: [
          Text(
            '${score[team]}',
            key: ValueKey('score-$team'),
            style: TextStyle(
              color: hockeyTeamColor(team),
              fontSize: 28,
              fontWeight: FontWeight.w900,
              height: 1,
            ),
          ),
          Text(
            _names(team),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: team == myTeam ? Colors.white : FunzyColors.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    return Row(
      children: [
        side(0, CrossAxisAlignment.start),
        Text(
          'First to ${_state['target']}',
          style: const TextStyle(
            color: FunzyColors.textMuted,
            fontWeight: FontWeight.w700,
          ),
        ),
        side(1, CrossAxisAlignment.end),
      ],
    );
  }

  Widget _overlay(double w) {
    final phase = _state['phase'] as String;
    String? big;
    var color = Colors.white;
    if (phase == 'countdown') {
      big = '${(_state['left'] as num).ceil().clamp(1, 9)}';
    } else if (phase == 'goal') {
      big = 'GOAL!';
      color = hockeyTeamColor(1 - (_state['serving'] as int));
    } else if (phase == 'play' && _now < _goUntil) {
      big = 'GO!';
      color = FunzyColors.primary;
    }
    final hint = _finger == null && phase != 'over';
    return Stack(
      children: [
        if (big != null)
          Center(
            child: Text(
              big,
              key: const ValueKey('hockey-banner'),
              style: TextStyle(
                color: color,
                fontSize: w * (big.length > 1 ? 0.2 : 0.34),
                fontWeight: FontWeight.w900,
                shadows: [Shadow(color: color, blurRadius: w * 0.06)],
              ),
            ),
          ),
        if (hint)
          Positioned(
            left: 0,
            right: 0,
            bottom: w * 0.1,
            child: Text(
              'Drag to move your mallet',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.55),
                fontSize: math.max(11, w * 0.045),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}
