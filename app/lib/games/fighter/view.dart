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
import 'controls.dart';
import 'painter.dart';

const _aspect = FighterStage.width / FighterStage.height;

/// Between snapshots, things are carried forward by their velocity for at
/// most this long (seconds).
const _maxExtrapolation = 0.1;

class FighterView extends StatefulWidget {
  const FighterView({super.key, required this.session});

  final GameSession session;

  @override
  State<FighterView> createState() => _FighterViewState();
}

class _FighterViewState extends State<FighterView>
    with SingleTickerProviderStateMixin {
  final _scene = FighterScene();
  late final Ticker _ticker = createTicker(_frame);
  StreamSubscription<Map<String, dynamic>>? _sub;

  Map<String, dynamic> _state = const {};
  double _now = 0; // seconds on the ticker's clock, as of the latest frame
  double _snapAt = 0;
  List<Map<String, dynamic>> _snap = const [];
  final _drawn = <Offset>[];

  // Held directions from touch and from the keyboard.
  final _touchHeld = <String>{};
  final _keyHeld = <String>{};
  String _lastHold = '';

  int _lastEvent = 0;
  String _lastPhase = '';
  double _fightUntil = -1;
  bool _celebrate = false;

  SfxService get _sfx => SfxService.instance;
  int get _me => (_state['me'] as int?) ?? 0;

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

  List<Map<String, dynamic>> _events(Map<String, dynamic> s) =>
      (s['events'] as List).cast<Map<String, dynamic>>();

  void _onState(Map<String, dynamic> s) {
    final first = _state.isEmpty;
    _state = s;
    _snapAt = _now;
    _snap = (s['fighters'] as List).cast<Map<String, dynamic>>();
    if (first) {
      _drawn
        ..clear()
        ..addAll([
          for (final f in _snap)
            Offset((f['x'] as num).toDouble(), (f['y'] as num).toDouble()),
        ]);
      _lastEvent = _events(s).fold(0, (m, e) => math.max(m, e['i'] as int));
    } else {
      _playEvents(s);
    }
    _onPhase(s);
  }

  void _playEvents(Map<String, dynamic> s) {
    final fresh = _events(s).where((e) => (e['i'] as int) > _lastEvent).toList()
      ..sort((a, b) => (a['i'] as int).compareTo(b['i'] as int));
    for (final e in fresh) {
      _lastEvent = e['i'] as int;
      final kind = e['k'] as String;
      final power = (e['v'] as num).toDouble();
      final who = e['who'] as int;
      final at = Offset((e['x'] as num).toDouble(), (e['y'] as num).toDouble());
      if (kind.startsWith('hit') || kind.startsWith('koHit')) {
        final heavy = kind.endsWith('H') || kind.startsWith('koHit');
        _sfx.play(
          heavy ? Sfx.hitHeavy : Sfx.hitLight,
          volume: 0.55 + 0.45 * power,
        );
        _scene.sparks.add(Spark(at.dx, at.dy, 'hit', heavy ? 1 : power));
        _scene.shake = math.min(1, _scene.shake + (heavy ? 0.8 : 0.3));
        who == _me
            ? HapticFeedback.mediumImpact()
            : HapticFeedback.lightImpact();
      } else {
        switch (kind) {
          case 'block':
            _sfx.play(Sfx.blockHit, volume: 0.8);
            _scene.sparks.add(Spark(at.dx, at.dy, 'block', power));
            HapticFeedback.selectionClick();
          case 'swing':
            _sfx.play(Sfx.whoosh, volume: power > 0.7 ? 0.6 : 0.3);
          case 'fireball':
            _sfx.play(Sfx.fireball, volume: 0.8);
          case 'land' when power > 0.5:
            _sfx.play(Sfx.land, volume: 0.5);
            _scene.shake = math.min(1, _scene.shake + 0.25);
          case 'fight':
            _sfx.play(Sfx.go);
            _fightUntil = _now + 0.9;
          case 'ko' || 'time':
            _sfx.play(Sfx.ko);
        }
      }
    }
  }

  void _onPhase(Map<String, dynamic> s) {
    final phase = s['phase'] as String;
    if (phase == 'intro' && _lastPhase != 'intro') _sfx.play(Sfx.beep);
    if (phase == 'over' && _lastPhase != 'over' && _lastPhase.isNotEmpty) {
      final me = _snap[_me];
      final won = (me['rw'] as int) >= (s['target'] as int);
      _sfx.play(won ? Sfx.win : Sfx.blocked);
      if (won) _celebrate = true;
    }
    _lastPhase = phase;
  }

  // ---- frame loop --------------------------------------------------------

  void _frame(Duration elapsed) {
    final now = elapsed.inMicroseconds / 1e6;
    final dt = math.min(0.05, now - _now);
    _now = now;
    if (_snap.isEmpty) return;

    final age = math.min(_maxExtrapolation, now - _snapAt);
    final k = 1 - math.exp(-dt * 28);
    while (_drawn.length < _snap.length) {
      _drawn.add(Offset.zero);
    }
    final draws = <FighterDraw>[];
    for (final (i, f) in _snap.indexed) {
      final state = f['s'] as String;
      final moving = const {
        'walk',
        'jump',
        'launched',
        'attack',
      }.contains(state);
      final vx = (f['vx'] as num).toDouble(), vy = (f['vy'] as num).toDouble();
      final target = Offset(
        (f['x'] as num).toDouble() + (moving ? vx * age : 0),
        math.max(0, (f['y'] as num).toDouble() + (moving ? vy * age : 0)),
      );
      final from = _drawn[i];
      _drawn[i] = (target - from).distance > 0.5
          ? target
          : from + (target - from) * k;
      draws.add(
        FighterDraw(
          seat: i,
          x: _drawn[i].dx,
          y: _drawn[i].dy,
          face: f['face'] as int,
          state: state,
          // The painter shows a shielded recoil for block-stun.
          move: state == 'stun' && f['dk'] == true ? 'block' : f['m'] as String,
          t: (f['t'] as num).toDouble() + age,
          vx: vx,
          crouch: f['cr'] as bool,
        ),
      );
    }
    _scene
      ..fighters = draws
      ..fireballs = [
        for (final b
            in (_state['fireballs'] as List).cast<Map<String, dynamic>>())
          Offset(
            (b['x'] as num).toDouble() + (b['dir'] as int) * 2.4 * age,
            (b['y'] as num).toDouble(),
          ),
      ]
      ..clock = now
      ..shake = math.max(0, _scene.shake - dt * 3);
    for (final sp in _scene.sparks) {
      sp.age += dt;
    }
    _scene.sparks.removeWhere((sp) => sp.age > 0.3);
    _scene.repaint();
  }

  // ---- input -------------------------------------------------------------

  void _syncHold() {
    final held = {..._touchHeld, ..._keyHeld};
    final key = [
      'l',
      'r',
      'd',
      'b',
    ].map((d) => held.contains(d) ? d : '').join();
    if (key == _lastHold) return;
    _lastHold = key;
    widget.session.sendAction({
      'type': 'input',
      'l': held.contains('l'),
      'r': held.contains('r'),
      'd': held.contains('d'),
      'b': held.contains('b'),
    });
  }

  void _touchHold(String dir, bool down) {
    down ? _touchHeld.add(dir) : _touchHeld.remove(dir);
    _syncHold();
  }

  void _press(String btn) =>
      widget.session.sendAction({'type': 'press', 'btn': btn});

  static final _holdKeys = {
    LogicalKeyboardKey.keyA: 'l',
    LogicalKeyboardKey.arrowLeft: 'l',
    LogicalKeyboardKey.keyD: 'r',
    LogicalKeyboardKey.arrowRight: 'r',
    LogicalKeyboardKey.keyS: 'd',
    LogicalKeyboardKey.arrowDown: 'd',
    LogicalKeyboardKey.keyL: 'b',
    LogicalKeyboardKey.keyC: 'b',
  };
  static final _pressKeys = {
    LogicalKeyboardKey.keyW: 'jump',
    LogicalKeyboardKey.arrowUp: 'jump',
    LogicalKeyboardKey.space: 'jump',
    LogicalKeyboardKey.keyJ: 'punch',
    LogicalKeyboardKey.keyZ: 'punch',
    LogicalKeyboardKey.keyK: 'kick',
    LogicalKeyboardKey.keyX: 'kick',
    LogicalKeyboardKey.keyU: 'special',
    LogicalKeyboardKey.keyV: 'special',
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final hold = _holdKeys[e.logicalKey];
    final press = _pressKeys[e.logicalKey];
    if (hold == null && press == null) return KeyEventResult.ignored;
    if (e is KeyRepeatEvent) return KeyEventResult.handled;
    final down = e is KeyDownEvent;
    if (hold != null) {
      down ? _keyHeld.add(hold) : _keyHeld.remove(hold);
      _syncHold();
    } else if (down) {
      _press(press!);
    }
    return KeyEventResult.handled;
  }

  // ---- layout ------------------------------------------------------------

  String _name(int seat) {
    final id = _snap[seat]['id'] as String;
    return seat == _me ? 'You' : widget.session.player(id)?.name ?? '?';
  }

  @override
  Widget build(BuildContext context) {
    if (_snap.isEmpty) return const Center(child: CircularProgressIndicator());
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: LayoutBuilder(
        builder: (context, box) {
          final side = _sideLayout(box);
          if (side != null) return side;
          final controlsH = box.maxHeight >= 300
              ? (box.maxHeight * 0.34).clamp(112.0, 190.0)
              : 0.0;
          final stageW = math.max(
            120.0,
            math.min(box.maxWidth, (box.maxHeight - controlsH) * _aspect),
          );
          final stageH = stageW / _aspect;
          return Column(
            children: [
              _stage(stageW, stageH),
              if (controlsH > 0)
                Expanded(
                  child: FighterControls(onHold: _touchHold, onPress: _press),
                ),
            ],
          );
        },
      ),
    );
  }

  /// Wide and short (a phone held sideways): the stage fills the height with
  /// the d-pad on its left and the buttons on its right, under the thumbs.
  /// Null when there isn't room, so the stacked layout is used instead.
  Widget? _sideLayout(BoxConstraints box) {
    if (box.maxWidth <= box.maxHeight || box.maxHeight >= 520) return null;
    // Buttons as big as the height allows, but the two halves plus a stage of
    // at least 160 must fit across.
    final fitW =
        (box.maxWidth - 160 - 4 * 14 - 3 * 8) / 5; // 5 buttons across in all
    final s = math.min(((box.maxHeight - 24) / 2).clamp(36.0, 56.0), fitW);
    if (s < 36) return null;
    final leftW = FighterControls.dpadWidth(s);
    final rightW = FighterControls.buttonsWidth(s);
    final stageW = math.min(
      box.maxHeight * _aspect,
      box.maxWidth - leftW - rightW,
    );
    final stageH = stageW / _aspect;
    return Row(
      children: [
        SizedBox(
          width: leftW,
          child: FighterControls(
            pad: FighterPad.dpad,
            size: s,
            onHold: _touchHold,
            onPress: _press,
          ),
        ),
        Expanded(child: Center(child: _stage(stageW, stageH))),
        SizedBox(
          width: rightW,
          child: FighterControls(
            pad: FighterPad.buttons,
            size: s,
            onHold: _touchHold,
            onPress: _press,
          ),
        ),
      ],
    );
  }

  Widget _stage(double stageW, double stageH) => SizedBox(
    key: const ValueKey('fighter-stage'),
    width: stageW,
    height: stageH,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(painter: FighterPainter(_scene)),
            ),
          ),
          Positioned(left: 0, right: 0, top: 0, child: _hud(stageW / 420)),
          Positioned.fill(child: IgnorePointer(child: _overlay(stageW))),
          if (_celebrate) const Positioned.fill(child: Confetti()),
        ],
      ),
    ),
  );

  Widget _hud(double k) {
    k = k.clamp(0.6, 1.4);
    final target = _state['target'] as int;
    final round = _state['round'] as int;
    final clock = (_state['clock'] as num).ceil();

    Widget side(int seat) {
      final f = _snap[seat];
      final color = fighterColor(seat);
      final hp = ((f['hp'] as num) / 100).clamp(0.0, 1.0).toDouble();
      final meter = ((f['mt'] as num) / 100).clamp(0.0, 1.0).toDouble();
      final right = seat == 1;
      Widget bar(double value, Color c, double h) => ClipRRect(
        borderRadius: BorderRadius.circular(h),
        child: Container(
          height: h,
          color: Colors.black.withValues(alpha: 0.55),
          child: FractionallySizedBox(
            alignment: right ? Alignment.centerRight : Alignment.centerLeft,
            widthFactor: value,
            child: Container(color: c),
          ),
        ),
      );
      return Expanded(
        child: Column(
          crossAxisAlignment: right
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: right
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: [
                if (right) ..._pips(f['rw'] as int, target, color, k),
                Flexible(
                  child: Text(
                    _name(seat),
                    key: ValueKey('name-$seat'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 13 * k,
                      shadows: const [Shadow(blurRadius: 4)],
                    ),
                  ),
                ),
                if (!right) ..._pips(f['rw'] as int, target, color, k),
              ],
            ),
            SizedBox(height: 2 * k),
            Stack(
              children: [
                // The pale bar lags behind so you can see how much just hit.
                TweenAnimationBuilder<double>(
                  tween: Tween(end: hp),
                  duration: const Duration(milliseconds: 600),
                  builder: (_, v, _) =>
                      bar(v, FunzyColors.gold.withValues(alpha: 0.9), 14 * k),
                ),
                bar(hp, color, 14 * k),
              ],
            ),
            SizedBox(height: 3 * k),
            SizedBox(
              width: 120 * k,
              child: bar(
                meter,
                meter >= 0.5 ? FunzyColors.primary : FunzyColors.textMuted,
                5 * k,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(10 * k, 8 * k, 10 * k, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          side(0),
          SizedBox(
            width: 64 * k,
            child: Column(
              children: [
                Text(
                  '$clock',
                  key: const ValueKey('fighter-clock'),
                  style: TextStyle(
                    color: clock <= 10 ? FunzyColors.markX : Colors.white,
                    fontSize: 26 * k,
                    fontWeight: FontWeight.w900,
                    height: 1,
                    shadows: const [Shadow(blurRadius: 6)],
                  ),
                ),
                Text(
                  'ROUND $round',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 9 * k,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          side(1),
        ],
      ),
    );
  }

  List<Widget> _pips(int won, int target, Color color, double k) => [
    for (var i = 0; i < target; i++)
      Container(
        width: 8 * k,
        height: 8 * k,
        margin: EdgeInsets.symmetric(horizontal: 2 * k),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: i < won ? color : Colors.transparent,
          border: Border.all(color: color, width: 1.5),
        ),
      ),
  ];

  Widget _overlay(double w) {
    final phase = _state['phase'] as String;
    final round = _state['round'] as int;
    String? big, small;
    var color = Colors.white;
    if (phase == 'intro') {
      big = 'ROUND $round';
      if (round == 1) {
        small = 'A/D move · W jump · S crouch · J punch · K kick · L block · U special';
      }
    } else if (phase == 'fight' && _now < _fightUntil) {
      big = 'FIGHT!';
      color = FunzyColors.primary;
    } else if (phase == 'ko') {
      final winner = _state['roundWinner'] as int;
      final timeUp = (_state['clock'] as num) <= 0.01;
      big = timeUp ? 'TIME!' : 'K.O.!';
      color = FunzyColors.gold;
      small = winner < 0 ? 'Draw' : '${_name(winner)} won the round';
    }
    final combos = <Widget>[];
    for (final (i, f) in _snap.indexed) {
      final n = f['cb'] as int;
      if (n < 2) continue;
      // The combo belongs to whoever is landing it: the other fighter.
      final attacker = 1 - i;
      combos.add(
        Positioned(
          top: w * 0.18,
          left: attacker == 0 ? w * 0.04 : null,
          right: attacker == 1 ? w * 0.04 : null,
          child: Text(
            '$n HIT COMBO!',
            key: const ValueKey('combo'),
            style: TextStyle(
              color: FunzyColors.gold,
              fontSize: math.max(11, w * 0.045),
              fontWeight: FontWeight.w900,
              fontStyle: FontStyle.italic,
              shadows: const [Shadow(blurRadius: 8, color: Colors.black)],
            ),
          ),
        ),
      );
    }
    return Stack(
      children: [
        if (big != null)
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  big,
                  key: const ValueKey('fighter-banner'),
                  style: TextStyle(
                    color: color,
                    fontSize: w * 0.12,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    shadows: [Shadow(color: color, blurRadius: w * 0.04)],
                  ),
                ),
                if (small != null)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: w * 0.04),
                    child: Text(
                      small,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: math.max(9, w * 0.03),
                        fontWeight: FontWeight.w700,
                        shadows: const [
                          Shadow(blurRadius: 6, color: Colors.black),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ...combos,
      ],
    );
  }
}
