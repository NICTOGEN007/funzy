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
      final power = (e['v'] as num).toDouble().clamp(0.0, 1.0);
      final team = e['team'] as int;
      final x = (e['x'] as num?)?.toDouble() ?? 0.5;
      final y = (e['y'] as num?)?.toDouble() ?? _h / 2;
      final color = team >= 0 ? hockeyTeamColor(team) : Colors.white;
      switch (e['k']) {
        case 'hit': // puck on a mallet
          _sfx.play(
            Sfx.hockeyHit,
            volume: 0.45 + 0.55 * power,
            speed: 0.85 + 0.45 * power,
          );
          _sparks(x, y, color, 8 + (18 * power).round(), 0.7 + 1.1 * power);
          _ring(x, y, color, 0.08 + 0.12 * power);
          _scene.puckFlash = 1;
          _shake(0.15 + 0.45 * power);
          if (team == myTeam) HapticFeedback.lightImpact();
        case 'wall': // puck on a rail
          if (_now - _wallSfxAt > 0.05) {
            _wallSfxAt = _now;
            _sfx.play(
              Sfx.hockeyWall,
              volume: 0.2 + 0.5 * power,
              speed: 0.9 + 0.3 * power,
            );
          }
          _scene.railFlashes.add(
            HockeyRailFlash(x, y, _railColor(x, y, s), power),
          );
          _sparks(
            x,
            y,
            Colors.white,
            3 + (8 * power).round(),
            0.5 + power,
            away: _awayFromRail(x, y),
          );
          _ring(x, y, Colors.white, 0.04 + 0.05 * power);
          if (power > 0.55) _shake(0.12 * power);
        case 'post': // puck on a goal post
          _sfx.play(Sfx.hockeyPost, volume: 0.5 + 0.5 * power);
          _sparks(x, y, FunzyColors.gold, 12, 1.1, away: _awayFromRail(x, y));
          _ring(x, y, FunzyColors.gold, 0.12);
          _shake(0.3);
          HapticFeedback.selectionClick();
        case 'bump': // a mallet against a wall or its team-mate
          if (power > 0.3) {
            _sfx.play(Sfx.hockeyBump, volume: 0.3 + 0.4 * power);
            _ring(x, y, color, 0.06 + 0.05 * power);
            _sparks(x, y, color, 4, 0.5);
            if (team == myTeam) HapticFeedback.selectionClick();
          }
        case 'goal':
          final scorer = team;
          _sfx.play(Sfx.hockeyGoal);
          Future<void>.delayed(
            const Duration(milliseconds: 250),
            () => _sfx.play(Sfx.cheer, volume: 0.8),
          );
          HapticFeedback.heavyImpact();
          // A fountain from the goal mouth, and rings rippling out of it.
          final c = hockeyTeamColor(scorer);
          _sparks(x, y, c, 34, 1.9, away: _awayFromRail(x, y), spread: 1.5);
          _sparks(
            x,
            y,
            FunzyColors.gold,
            16,
            1.5,
            away: _awayFromRail(x, y),
            spread: 1.8,
          );
          for (var i = 0; i < 3; i++) {
            _scene.rings.add(
              HockeyRing(
                x,
                y,
                i.isEven ? c : FunzyColors.gold,
                0.5 + 0.2 * i,
                0.7,
                delay: 0.12 * i,
              ),
            );
          }
          _shake(1);
          _scene
            ..flash = 1
            ..flashColor = c
            ..flashAtTop = scorer == myTeam;
      }
    }
  }

  // ---- collision effects -------------------------------------------------

  /// Hardest an effect may shake the table.
  static const _maxShake = 0.011;
  double _shakeAmount = 0;
  bool _reducedMotion = false;
  final _random = math.Random();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
  }

  void _shake(double amount) {
    if (_reducedMotion) return;
    _shakeAmount = math.max(_shakeAmount, amount);
  }

  /// The inward direction (radians) from the rail nearest to [x], [y].
  double _awayFromRail(double x, double y) {
    final toTop = y, toBottom = _h - y, toLeft = x, toRight = 1 - x;
    final nearest = [toTop, toBottom, toLeft, toRight].reduce(math.min);
    if (nearest == toTop) return math.pi / 2; // down the screen
    if (nearest == toBottom) return -math.pi / 2;
    if (nearest == toLeft) return 0;
    return math.pi;
  }

  /// Rails fade from the opponent's colour to ours; tint the flash to match.
  Color _railColor(double x, double y, Map<String, dynamic> s) {
    final myTeam = s['myTeam'] as int;
    final f = (y / _h).clamp(0.0, 1.0);
    return Color.lerp(hockeyTeamColor(1 - myTeam), hockeyTeamColor(myTeam), f)!;
  }

  void _sparks(
    double x,
    double y,
    Color color,
    int count,
    double speed, {
    double? away,
    double spread = math.pi,
  }) {
    final n = _reducedMotion ? (count / 3).ceil() : count;
    for (var i = 0; i < n; i++) {
      final angle = away == null
          ? _random.nextDouble() * 2 * math.pi
          : away + (_random.nextDouble() * 2 - 1) * spread / 2;
      final v = speed * (0.4 + 0.9 * _random.nextDouble());
      _scene.sparks.add(
        HockeySpark(
          x,
          y,
          math.cos(angle) * v,
          math.sin(angle) * v,
          Color.lerp(color, Colors.white, 0.35 + 0.4 * _random.nextDouble())!,
          0.006 + 0.006 * _random.nextDouble(),
          0.28 + 0.4 * _random.nextDouble(),
        ),
      );
    }
    // Never let a flurry of hits grow the list without bound.
    final extra = _scene.sparks.length - 140;
    if (extra > 0) _scene.sparks.removeRange(0, extra);
  }

  void _ring(double x, double y, Color color, double reach) {
    _scene.rings.add(HockeyRing(x, y, color, reach, 0.4));
    if (_scene.rings.length > 24) _scene.rings.removeAt(0);
  }

  /// Ages every effect by [dt] seconds and works out this frame's shake.
  void _stepEffects(double dt, double now) {
    final drag = math.max(0.0, 1 - 2.6 * dt);
    for (final p in _scene.sparks) {
      p.age += dt;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vx *= drag;
      p.vy *= drag;
    }
    _scene.sparks.removeWhere((p) => p.age >= p.life);
    for (final r in _scene.rings) {
      r.age += dt;
    }
    _scene.rings.removeWhere((r) => r.age - r.delay >= r.life);
    for (final f in _scene.railFlashes) {
      f.age += dt;
    }
    _scene.railFlashes.removeWhere((f) => f.age >= HockeyRailFlash.life);
    _scene.puckFlash = math.max(0, _scene.puckFlash - dt * 4.5);
    _shakeAmount = math.max(0, _shakeAmount - dt * 3.2);
    final amp = _shakeAmount * _shakeAmount * _maxShake;
    _scene
      ..shakeX = math.sin(now * 91) * amp
      ..shakeY = math.cos(now * 77) * amp;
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
    _stepEffects(dt, now);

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
