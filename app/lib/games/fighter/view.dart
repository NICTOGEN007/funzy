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
import 'prediction.dart';
import 'select_screen.dart';
import '../../settings/app_settings.dart';
import '../../ui/haptics.dart';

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
  double _stageAspect = _aspect; // set from the layout each build
  double _punch = 0; // camera push-in for big moments, easing back to 0
  double _punchX = FighterStage.width / 2;
  double _ghostAt = 0;
  final _rng = math.Random();
  bool _cameraReady = false;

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
      if (kind.startsWith('hit') ||
          kind.startsWith('koHit') ||
          kind == 'throwHit') {
        final ko = kind.startsWith('koHit');
        final heavy = kind.endsWith('H') || ko || kind == 'throwHit';
        _sfx.play(
          heavy ? Sfx.hitHeavy : Sfx.hitLight,
          volume: 0.55 + 0.45 * power,
        );
        _scene.sparks.add(Spark(at.dx, at.dy, 'hit', heavy ? 1 : power));
        _scene.shake = math.min(1, _scene.shake + (heavy ? 0.8 : 0.3));
        if (heavy) _scene.flash = math.max(_scene.flash, ko ? 0.9 : 0.35);
        if (heavy) _bigMoment(at.dx, ko ? 1.0 : 0.45);
        who == _me ? Haptics.medium() : Haptics.light();
      } else {
        switch (kind) {
          case 'block':
            _sfx.play(Sfx.blockHit, volume: 0.8);
            _scene.sparks.add(Spark(at.dx, at.dy, 'block', power));
            Haptics.selection();
          case 'swing' || 'grab':
            // Your own swing already made its sound when you pressed.
            if (who == _me && _now - _ownSoundAt < 0.4) break;
            _sfx.play(
              kind == 'grab' ? Sfx.grab : Sfx.whoosh,
              volume: power > 0.7 ? 0.6 : 0.4,
            );
          case 'jump':
            if (who == _me && _now - _ownSoundAt < 0.4) break;
            _sfx.play(Sfx.jump, volume: 0.35);
            _puff(at.dx, 0, 3, 0);
          case 'dash' || 'airDash':
            _sfx.play(Sfx.dash, volume: 0.55);
            // Dust kicked up opposite the way the dasher is going.
            final dasher = who >= 0 && who < _snap.length ? _snap[who] : null;
            final away = dasher == null
                ? 0
                : -(dasher['vx'] as num).sign.toInt();
            _puff(at.dx, kind == 'dash' ? 0 : at.dy, 4, away * 1.0);
          case 'parry' || 'grabClash':
            _sfx.play(kind == 'parry' ? Sfx.parry : Sfx.blockHit, volume: 1);
            _scene.sparks.add(Spark(at.dx, at.dy, 'block', 1));
            _scene.shake = math.min(1, _scene.shake + 0.35);
            if (kind == 'parry') {
              _scene.flash = math.max(_scene.flash, 0.5);
              _bigMoment(at.dx, 0.7);
            }
            Haptics.medium();
          case 'fireball':
            _sfx.play(Sfx.fireball, volume: 0.8);
          case 'land':
            if (power > 0.25) _puff(at.dx, 0, power > 0.5 ? 6 : 3, 0);
            if (power > 0.5) {
              _sfx.play(Sfx.land, volume: 0.5);
              _scene.shake = math.min(1, _scene.shake + 0.25);
            }
          case 'fight':
            _sfx.play(Sfx.go);
            _fightUntil = _now + 0.9;
          case 'ko' || 'time':
            _sfx.play(Sfx.ko);
        }
      }
    }
  }

  /// Dust kicked up at the feet; [drift] pushes it sideways (-1, 0 or 1).
  void _puff(double x, double y, int count, double drift) {
    for (var i = 0; i < count; i++) {
      _scene.dust.add(
        Dust(
          x + (_rng.nextDouble() - 0.5) * 0.12,
          y,
          drift * (0.25 + _rng.nextDouble() * 0.35) +
              (_rng.nextDouble() - 0.5) * 0.3,
          0.1 + _rng.nextDouble() * 0.25,
          0.35 + _rng.nextDouble() * 0.2,
          0.03 + _rng.nextDouble() * 0.025,
        ),
      );
    }
  }

  /// A push of the camera toward [x]: [strength] 0..1.
  void _bigMoment(double x, double strength) {
    if (strength >= _punch) {
      _punch = strength;
      _punchX = x;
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
        'dash',
      }.contains(state);
      final vx = (f['vx'] as num).toDouble(), vy = (f['vy'] as num).toDouble();
      final target = Offset(
        (f['x'] as num).toDouble() + (moving ? vx * age : 0),
        math.max(0, (f['y'] as num).toDouble() + (moving ? vy * age : 0)),
      );
      final from = _drawn[i];
      var drawnState = state;
      var drawnMove = state == 'stun' && f['dk'] == true
          ? 'block'
          : f['m'] as String;
      var drawnT = (f['t'] as num).toDouble() + age;
      var drawnVx = vx;
      var drawnCrouch = f['cr'] as bool;

      if (i == _me && _state['phase'] == 'fight') {
        // Your own fighter reacts to your fingers at once; the host's word
        // pulls it back into line a moment later.
        final p = _predictLocal(f, from, target, dt, now);
        if (p != null) {
          _drawn[i] = p.pos;
          drawnState = p.state;
          drawnMove = p.move;
          drawnT = p.t;
          drawnVx = p.vx;
          drawnCrouch = p.crouch;
        }
        if (p == null) {
          _drawn[i] = (target - from).distance > 0.5
              ? target
              : from + (target - from) * k;
        }
      } else {
        _drawn[i] = (target - from).distance > 0.5
            ? target
            : from + (target - from) * k;
      }
      draws.add(
        FighterDraw(
          seat: i,
          x: _drawn[i].dx,
          y: _drawn[i].dy,
          face: f['face'] as int,
          state: drawnState,
          // The painter shows a shielded recoil for block-stun.
          move: drawnMove,
          t: drawnT,
          vx: drawnVx,
          crouch: drawnCrouch,
          style: _style(i),
          color: _color(i),
        ),
      );
    }
    // Afterimages behind a dash or a lunge.
    if (now - _ghostAt > 0.035) {
      for (final d in draws) {
        final lunging =
            d.state == 'dash' ||
            (d.state == 'attack' && (fighterMoves[d.move]?.lunge ?? 0) > 0.5);
        if (lunging) {
          _scene.ghosts.add(
            Ghost(
              FighterDraw(
                seat: d.seat,
                x: d.x,
                y: d.y,
                face: d.face,
                state: d.state,
                move: d.move,
                t: d.t,
                vx: d.vx,
                crouch: d.crouch,
                style: d.style,
                color: d.color,
              ),
            ),
          );
          _ghostAt = now;
        }
      }
    }
    for (final g in _scene.ghosts) {
      g.age += dt;
    }
    _scene.ghosts.removeWhere((g) => g.age > 0.25);
    for (final d in _scene.dust) {
      d
        ..age += dt
        ..x += d.vx * dt
        ..y += d.vy * dt;
    }
    _scene.dust.removeWhere((d) => d.age > d.life);
    _scene.flash = math.max(0, _scene.flash - dt * 5);
    _punch = math.max(0, _punch - dt * 1.6);

    _scene.cam.update(
      [for (final d in _drawn) (x: d.dx, y: d.dy)],
      _stageAspect,
      dt,
      snap: !_cameraReady,
      punch: _punch,
      focus: _punchX,
    );
    _cameraReady = true;
    _scene
      ..fighters = draws
      ..fireballs = [
        for (final b
            in (_state['fireballs'] as List).cast<Map<String, dynamic>>())
          _projectile(b, age),
      ]
      ..clock = now
      ..shake = math.max(0, _scene.shake - dt * 3);
    for (final sp in _scene.sparks) {
      sp.age += dt;
    }
    _scene.sparks.removeWhere((sp) => sp.age > 0.3);
    _scene.repaint();
  }

  // ---- local prediction (see prediction.dart) ------------------------------

  double _jumpAt = -1; // when you pressed jump, until the host agrees
  String? _atkMove; // what you started, until the host agrees
  double _atkAt = -1;
  double _ownSoundAt = -9; // when your own button last made its sound

  Set<String> get _held => {..._touchHeld, ..._keyHeld};

  /// What to draw for your own fighter this frame, or null to use the host's
  /// version as it is. [auth] is the host's snapshot of you.
  ({Offset pos, String state, String move, double t, double vx, bool crouch})?
  _predictLocal(
    Map<String, dynamic> auth,
    Offset from,
    Offset target,
    double dt,
    double now,
  ) {
    final authState = auth['s'] as String;
    final style = fighterStyles[_style(_me)];
    final face = auth['face'] as int;
    final held = _held;
    final free = LocalPrediction.isFree(authState);

    // A swing you started that the host hasn't shown yet.
    if (_atkMove != null) {
      final t = now - _atkAt;
      if (!free || t >= LocalPrediction.maxLead) {
        _atkMove = null;
      } else {
        return (
          pos: Offset(
            LocalPrediction.advance(
              drawn: from.dx,
              authoritative: target.dx,
              velocity: 0,
              dt: dt,
            ),
            0,
          ),
          state: 'attack',
          move: _atkMove!,
          t: t,
          vx: 0,
          crouch: false,
        );
      }
    }
    // A jump you started that the host hasn't shown yet.
    if (_jumpAt >= 0) {
      final t = now - _jumpAt;
      if (!free || t >= LocalPrediction.maxLead) {
        _jumpAt = -1;
      } else {
        return (
          pos: Offset(
            LocalPrediction.advance(
              drawn: from.dx,
              authoritative: target.dx,
              velocity: 0,
              dt: dt,
            ),
            LocalPrediction.jumpHeight(t, jump: style.jump),
          ),
          state: 'jump',
          move: '',
          t: t,
          vx: 0,
          crouch: false,
        );
      }
    }

    final pose = LocalPrediction.poseState(
      auth: authState,
      left: held.contains('l'),
      right: held.contains('r'),
      down: held.contains('d'),
      block: held.contains('b'),
    );
    if (pose == null) return null;
    final v = LocalPrediction.velocity(
      left: held.contains('l'),
      right: held.contains('r'),
      crouchOrBlock: held.contains('d') || held.contains('b'),
      face: face,
      speed: style.speed,
    );
    final other = _drawn[1 - _me];
    final x = LocalPrediction.advance(
      drawn: from.dx,
      authoritative: target.dx,
      velocity: v,
      dt: dt,
      opponentX: other.dx,
      opponentOnGround: other.dy < 0.35,
    );
    return (
      pos: Offset(x, 0),
      state: pose,
      move: '',
      t: pose == authState ? (auth['t'] as num).toDouble() + dt : 0.0,
      vx: v,
      crouch: held.contains('d'),
    );
  }

  /// Starts the animation and sound of a button you just pressed, without
  /// waiting for the host to say it happened.
  void _predictPress(String btn) {
    if (_snap.isEmpty || _state['phase'] != 'fight') return;
    final me = _snap[_me];
    if (!LocalPrediction.isFree(me['s'] as String)) return;
    if (btn == 'jump') {
      if (!_held.contains('b')) {
        _jumpAt = _now;
        _ownSoundAt = _now;
        _sfx.play(Sfx.jump, volume: 0.35);
      }
      return;
    }
    final move = LocalPrediction.moveFor(
      btn,
      down: _held.contains('d'),
      style: fighterStyles[_style(_me)],
      meter: (me['mt'] as num).toDouble(),
    );
    if (move == null) return;
    _atkMove = move;
    _atkAt = _now;
    _ownSoundAt = _now;
    final heavy = fighterMoves[move]?.heavy ?? false;
    _sfx.play(
      move == 'throw' ? Sfx.grab : Sfx.whoosh,
      volume: heavy ? 0.6 : 0.4,
    );
  }

  /// A shot carried forward by its own speed since the snapshot it came in.
  Projectile _projectile(Map<String, dynamic> b, double age) {
    final kind = (b['k'] as String?) ?? 'fireball';
    final speed = fighterMoves[kind]?.speed ?? 2.4;
    final dir = b['dir'] as int;
    return Projectile(
      (b['x'] as num).toDouble() + dir * speed * age,
      (b['y'] as num).toDouble(),
      kind,
      dir,
    );
  }

  /// Each fighter's style (the select-screen pick) and, when both chose the
  /// same one, a shifted colour for the second so they can be told apart.
  int _style(int seat) =>
      ((_snap[seat]['st'] as int?) ?? seat).clamp(0, fighterStyles.length - 1);

  Color _color(int seat) =>
      styleColor(_style(seat), alt: seat == 1 && _style(0) == _style(1));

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

  void _press(String btn) {
    _predictPress(btn);
    widget.session.sendAction({'type': 'press', 'btn': btn});
  }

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
    LogicalKeyboardKey.keyI: 'grab',
    LogicalKeyboardKey.keyG: 'grab',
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
    if (_state['phase'] == 'select') {
      return FighterSelect(
        state: _state,
        nameOf: _name,
        onPick: (id) =>
            widget.session.sendAction({'type': 'pick', 'fighter': id}),
        onLock: () => widget.session.sendAction({'type': 'lock'}),
      );
    }
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: LayoutBuilder(
        builder: (context, box) {
          final full = _fullScreenLayout(box);
          if (full != null) return full;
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

  /// Wide and short (a phone held sideways): the arena fills the whole
  /// screen and the d-pad and buttons float over its bottom corners, under the
  /// thumbs. Null when the window is tall, so the stacked layout is used.
  Widget? _fullScreenLayout(BoxConstraints box) {
    if (box.maxWidth <= box.maxHeight || box.maxHeight >= 520) return null;
    final s = (box.maxHeight * 0.17).clamp(44.0, 72.0);
    final padH = 2 * s + 8 + 16; // two rows of buttons plus their padding
    return Stack(
      children: [
        Positioned.fill(child: _stage(box.maxWidth, box.maxHeight, radius: 0)),
        Positioned(
          left: 0,
          bottom: 0,
          width: FighterControls.dpadWidth(s),
          height: padH,
          child: Opacity(
            opacity: _controlsOpacity,
            child: FighterControls(
              pad: FighterPad.dpad,
              size: s,
              onHold: _touchHold,
              onPress: _press,
            ),
          ),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          width: FighterControls.buttonsWidth(s),
          height: padH,
          child: Opacity(
            opacity: _controlsOpacity,
            child: FighterControls(
              pad: FighterPad.buttons,
              size: s,
              onHold: _touchHold,
              onPress: _press,
            ),
          ),
        ),
      ],
    );
  }

  /// See-through enough to watch the fight behind them.
  static double get _controlsOpacity => AppSettings.instance.controlOpacity;

  Widget _stage(double stageW, double stageH, {double radius = 12}) {
    _stageAspect = stageW / stageH;
    // Text and bars are sized for a 16:9 stage; on a wider one, by its height.
    final ref = math.min(stageW, stageH * _aspect);
    return SizedBox(
      key: const ValueKey('fighter-stage'),
      width: stageW,
      height: stageH,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: FighterPainter(_scene)),
              ),
            ),
            Positioned(left: 0, right: 0, top: 0, child: _hud(ref / 520)),
            Positioned.fill(child: IgnorePointer(child: _overlay(ref))),
            if (_celebrate) const Positioned.fill(child: Confetti()),
          ],
        ),
      ),
    );
  }

  Widget _hud(double k) {
    k = k.clamp(0.7, 1.6);
    final target = _state['target'] as int;
    final round = _state['round'] as int;
    final clock = (_state['clock'] as num).ceil();

    Widget side(int seat) {
      final f = _snap[seat];
      final color = _color(seat);
      final maxHp = (f['mh'] as num?) ?? 100;
      final hp = ((f['hp'] as num) / maxHp).clamp(0.0, 1.0).toDouble();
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
                meter >= 0.5 ? FunzyColors.primary : FunzyColors.onStageMuted,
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
        small = 'A/D move (tap twice to dash) · W jump · S crouch · J punch · K kick · I grab · L block (tap just before a hit to parry) · U special';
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
          // It pops each time the count goes up.
          child: TweenAnimationBuilder<double>(
            key: ValueKey('combo-pop-$attacker-$n'),
            tween: Tween(begin: 1.5, end: 1),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            builder: (_, scale, child) => Transform.scale(
              scale: scale,
              alignment: attacker == 0
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              child: child,
            ),
            child: Text(
              '$n HIT COMBO!',
              key: const ValueKey('combo'),
              style: TextStyle(
                color: Color.lerp(
                  FunzyColors.gold,
                  FunzyColors.markX,
                  ((n - 2) / 8).clamp(0.0, 1.0),
                ),
                fontSize: math.max(14, w * (0.05 + 0.004 * math.min(n, 8))),
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
                shadows: const [Shadow(blurRadius: 8, color: Colors.black)],
              ),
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
