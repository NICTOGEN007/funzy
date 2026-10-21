import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../snakesladders/confetti.dart';
import 'painter.dart';
import '../../ui/haptics.dart';

const _pad = 8.0;

Offset _centre(int cell) =>
    Offset(SnakeArena.xOf(cell) + 0.5, SnakeArena.yOf(cell) + 0.5);

Offset _vec(String heading) {
  final (dx, dy) = SnakeArena.heading[heading]!;
  return Offset(dx.toDouble(), dy.toDouble());
}

String _clockText(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

class SnakeBattleView extends StatefulWidget {
  const SnakeBattleView({super.key, required this.session});

  final GameSession session;

  @override
  State<SnakeBattleView> createState() => _SnakeBattleViewState();
}

class _SnakeBattleViewState extends State<SnakeBattleView>
    with SingleTickerProviderStateMixin {
  final _scene = SnakeScene();
  late final Ticker _ticker = createTicker(_frame);
  StreamSubscription<Map<String, dynamic>>? _sub;

  Map<String, dynamic> _state = const {};
  List<Map<String, dynamic>> _snakes = const [];
  double _now = 0; // seconds on the ticker's clock, as of the latest frame
  double _snapAt = 0; // when the newest snapshot arrived

  // The last shape drawn for each snake, so a crash can leave a fading ghost.
  final _shapes = <String, SnakeShape>{};
  final _wasAlive = <String, bool>{};

  int _lastEvent = 0;
  String _lastPhase = '';
  int _lastBeep = -1;
  double _goUntil = -1;
  bool _goShown = false;
  bool _celebrate = false;

  // Swipe steering: a drag longer than a fraction of a cell turns the snake,
  // then starts measuring again from there so a zig-zag works in one stroke.
  int? _pointer;
  Offset _swipeFrom = Offset.zero;
  double _cellPx = 20;

  SfxService get _sfx => SfxService.instance;
  String get _me => widget.session.localPlayerId;

  @override
  void initState() {
    super.initState();
    _ticker.start();
    final first = widget.session.latestState;
    if (first != null) _onState(first);
    _sub = widget.session.states.listen((s) {
      final before = _uiKey;
      _onState(s);
      // Snapshots come 20 times a second but the widgets (scoreboard, clock,
      // banners) change about once a second: don't rebuild them for nothing.
      // The snakes themselves are drawn straight from the frame loop.
      if (mounted && _uiKey != before) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker.dispose();
    _scene.dispose();
    super.dispose();
  }

  Color _colorOf(String id) {
    final i = widget.session.players.indexWhere((p) => p.id == id);
    return FunzyColors.player(i < 0 ? 0 : i);
  }

  String _nameOf(String id) =>
      id == _me ? 'You' : widget.session.player(id)?.name ?? '?';

  // ---- host snapshots ----------------------------------------------------

  List<Map<String, dynamic>> _events(Map<String, dynamic> s) =>
      (s['events'] as List).cast<Map<String, dynamic>>();

  void _onState(Map<String, dynamic> s) {
    final first = _state.isEmpty;
    _state = s;
    _snapAt = _now;
    _snakes = (s['snakes'] as List).cast<Map<String, dynamic>>();
    _scene.food = [for (final c in (s['food'] as List).cast<int>()) _centre(c)];

    for (final snake in _snakes) {
      final id = snake['id'] as String;
      final alive = snake['a'] as bool;
      if (_wasAlive[id] == true && !alive) {
        final shape = _shapes.remove(id);
        if (shape != null) _scene.ghosts.add(SnakeGhost(shape));
      }
      _wasAlive[id] = alive;
    }
    _wasAlive.removeWhere((id, _) => !_snakes.any((s) => s['id'] == id));

    if (first) {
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
      final id = e['id'] as String;
      final mine = id == _me;
      switch (e['k']) {
        case 'eat':
          _sfx.play(Sfx.eat, volume: mine ? 1 : 0.35);
          if (mine) Haptics.selection();
        case 'die':
          final at = _centre(e['c'] as int);
          _scene.bursts.add(SnakeBurst(at.dx, at.dy, _colorOf(id)));
          _sfx.play(Sfx.crash, volume: mine ? 1 : 0.55);
          if (mine) Haptics.heavy();
        case 'time':
          _sfx.play(Sfx.beep);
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
      _goShown = true;
    }
    if (phase == 'end' && _lastPhase != 'end' && _lastPhase.isNotEmpty) {
      if (s['roundWinner'] == _me) _sfx.play(Sfx.turn);
    }
    if (phase == 'over' && _lastPhase != 'over' && _lastPhase.isNotEmpty) {
      final me = _snakes.where((x) => x['id'] == _me).firstOrNull;
      final won = me != null && (me['w'] as int) >= (s['target'] as int);
      _sfx.play(won ? Sfx.win : Sfx.blocked);
      if (won) _celebrate = true;
    }
    _lastPhase = phase;
  }

  /// Everything the widgets around the arena show. Equal keys mean a rebuild
  /// would draw exactly what is already on screen.
  String get _uiKey {
    if (_state.isEmpty) return '';
    return [
      _state['phase'],
      _state['round'],
      (_state['clock'] as num).ceil(),
      (_state['left'] as num).ceil(),
      _state['roundWinner'],
      _celebrate,
      for (final s in _snakes)
        '${s['id']}:${s['a']}:${s['w']}:${(s['c'] as List).length}',
    ].join('|');
  }

  // ---- frame loop --------------------------------------------------------

  void _frame(Duration elapsed) {
    final now = elapsed.inMicroseconds / 1e6;
    final dt = math.min(0.05, now - _now);
    _now = now;
    if (_state.isEmpty) return;
    if (_goShown && _now >= _goUntil) {
      _goShown = false;
      if (mounted) setState(() {}); // take the GO! banner down
    }

    final phase = _state['phase'] as String;
    final step = (_state['step'] as num).toDouble();
    // How far through the current move the snakes are. The host's own
    // progress at the snapshot, plus the time since it arrived.
    final u = phase == 'play'
        ? ((_state['prog'] as num).toDouble() + (now - _snapAt) / step).clamp(
            0.0,
            1.0,
          )
        : 0.0;

    final shapes = <SnakeShape>[];
    for (final snake in _snakes) {
      final id = snake['id'] as String;
      if (snake['a'] != true) continue;
      final cells = (snake['c'] as List).cast<int>();
      if (cells.length < 2) continue;
      final pts = [for (final c in cells) _centre(c)];
      final ahead = _vec(snake['nd'] as String);

      var line = pts;
      if (u > 0) {
        // Slide the head into the next cell and pull the tail in after it,
        // unless an apple is about to make the snake longer.
        final next = pts.first + ahead;
        final growing =
            (snake['g'] as int) > 0 ||
            _scene.food.any((f) => (f - next).distanceSquared < 0.01);
        final head = pts.first + ahead * u;
        final tail = growing
            ? pts.last
            : pts.last + (pts[pts.length - 2] - pts.last) * u;
        line = [
          Offset(
            head.dx.clamp(0.25, SnakeArena.cols - 0.25),
            head.dy.clamp(0.25, SnakeArena.rows - 0.25),
          ),
          ...pts.sublist(0, pts.length - 1),
          tail,
        ];
      }
      final shape = SnakeShape(
        points: line,
        color: _colorOf(id),
        heading: ahead,
        mine: id == _me,
      );
      _shapes[id] = shape;
      shapes.add(shape);
    }

    for (final g in _scene.ghosts) {
      g.age += dt;
    }
    _scene.ghosts.removeWhere((g) => g.age > snakeGhostSeconds);
    for (final b in _scene.bursts) {
      b.age += dt;
    }
    _scene.bursts.removeWhere((b) => b.age > snakeGhostSeconds);

    _scene
      ..snakes = shapes
      ..clock = now
      ..youLabel = phase == 'countdown'
      ..repaint();
  }

  // ---- input -------------------------------------------------------------

  void _turn(String dir) {
    final phase = _state['phase'];
    if (phase != 'countdown' && phase != 'play') return;
    final me = _snakes.where((s) => s['id'] == _me).firstOrNull;
    if (me == null || me['a'] != true) return;
    widget.session.sendAction({'type': 'turn', 'dir': dir});
  }

  void _pointerDown(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _swipeFrom = e.localPosition;
  }

  void _pointerMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    final d = e.localPosition - _swipeFrom;
    final need = math.max(10.0, _cellPx * 0.7);
    if (d.dx.abs() < need && d.dy.abs() < need) return;
    _turn(
      d.dx.abs() > d.dy.abs() ? (d.dx > 0 ? 'r' : 'l') : (d.dy > 0 ? 'd' : 'u'),
    );
    _swipeFrom = e.localPosition;
  }

  void _pointerEnd(PointerEvent e) {
    if (e.pointer == _pointer) _pointer = null;
  }

  static final _keys = {
    LogicalKeyboardKey.arrowUp: 'u',
    LogicalKeyboardKey.keyW: 'u',
    LogicalKeyboardKey.arrowDown: 'd',
    LogicalKeyboardKey.keyS: 'd',
    LogicalKeyboardKey.arrowLeft: 'l',
    LogicalKeyboardKey.keyA: 'l',
    LogicalKeyboardKey.arrowRight: 'r',
    LogicalKeyboardKey.keyD: 'r',
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final dir = _keys[e.logicalKey];
    if (dir == null) return KeyEventResult.ignored;
    if (e is KeyDownEvent) _turn(dir);
    return KeyEventResult.handled;
  }

  // ---- layout ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_state.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: LayoutBuilder(
        builder: (context, box) {
          final compact = box.maxHeight < 360;
          return Column(
            children: [
              _hud(compact),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, area) {
                    final cell = math.max(
                      4.0,
                      math.min(
                        (area.maxWidth - 2 * _pad) / SnakeArena.cols,
                        (area.maxHeight - 2 * _pad) / SnakeArena.rows,
                      ),
                    );
                    _cellPx = cell;
                    final w = cell * SnakeArena.cols;
                    final h = cell * SnakeArena.rows;
                    return Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _pointerDown,
                      onPointerMove: _pointerMove,
                      onPointerUp: _pointerEnd,
                      onPointerCancel: _pointerEnd,
                      child: SizedBox.expand(
                        child: Center(
                          child: SizedBox(
                            width: w,
                            height: h,
                            child: Stack(
                              children: [
                                // The floor never changes: its own layer, drawn once.
                                const Positioned.fill(
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: SnakeBoardPainter(),
                                    ),
                                  ),
                                ),
                                Positioned.fill(
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: SnakePainter(_scene),
                                    ),
                                  ),
                                ),
                                Positioned.fill(
                                  child: IgnorePointer(child: _overlay(w)),
                                ),
                                if (_celebrate)
                                  const Positioned.fill(child: Confetti()),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _hud(bool compact) {
    final round = _state['round'] as int;
    final target = _state['target'] as int;
    final clock = (_state['clock'] as num).ceil();
    const muted = TextStyle(
      color: FunzyColors.textMuted,
      fontSize: 12,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.1,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // A Wrap, not a Row: on a very narrow window the three bits drop
          // onto a second line instead of overflowing.
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 14,
            children: [
              Text('ROUND $round', style: muted),
              Text(
                _clockText(clock),
                key: const ValueKey('snake-clock'),
                style: TextStyle(
                  color: clock <= 10 ? FunzyColors.markX : Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  height: 1.1,
                ),
              ),
              Text(
                target == 1 ? 'SINGLE ROUND' : 'FIRST TO $target',
                style: muted,
              ),
            ],
          ),
          if (!compact) ...[
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 14,
              runSpacing: 4,
              children: [for (final s in _snakes) _chip(s, target)],
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(Map<String, dynamic> snake, int target) {
    final id = snake['id'] as String;
    final alive = snake['a'] as bool;
    final color = _colorOf(id);
    final name = _nameOf(id);
    final wins = snake['w'] as int;
    return Opacity(
      opacity: alive ? 1 : 0.4,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerAvatar(name: name, color: color, size: 22),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 78),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  key: ValueKey('chip-$id'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
                if (target > 1)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < target; i++)
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.only(right: 3, top: 2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < wins ? color : Colors.transparent,
                            border: Border.all(color: color, width: 1.2),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          if (alive) ...[
            const SizedBox(width: 6),
            Text(
              '${(snake['c'] as List).length}',
              style: const TextStyle(
                color: FunzyColors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _overlay(double w) {
    final phase = _state['phase'] as String;
    final round = _state['round'] as int;
    String? big, small;
    var color = Colors.white;
    if (phase == 'countdown') {
      big = '${(_state['left'] as num).ceil().clamp(1, 9)}';
      small = round == 1
          ? 'Swipe to steer\n(arrow keys or WASD on a keyboard)'
          : 'Round $round';
    } else if (phase == 'play' && _now < _goUntil) {
      big = 'GO!';
      color = FunzyColors.primary;
    } else if (phase == 'end') {
      final winner = _state['roundWinner'] as String?;
      big = winner == null
          ? 'DRAW'
          : winner == _me
          ? 'ROUND WON!'
          : '${_nameOf(winner).toUpperCase()} WINS';
      color = winner == null ? Colors.white : _colorOf(winner);
      small = (_state['clock'] as num) <= 0.01
          ? "Time's up"
          : winner == null
          ? 'Everyone crashed'
          : 'Last snake alive';
    }
    if (big == null) return const SizedBox.expand();
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            big,
            key: const ValueKey('snake-banner'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: color,
              fontSize: w * (big.length > 2 ? 0.1 : 0.3),
              fontWeight: FontWeight.w900,
              shadows: [Shadow(color: color, blurRadius: w * 0.05)],
            ),
          ),
          if (small != null)
            Padding(
              padding: EdgeInsets.only(top: w * 0.02),
              child: Text(
                small,
                key: const ValueKey('snake-hint'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: math.max(11, w * 0.045),
                  fontWeight: FontWeight.w600,
                  shadows: const [Shadow(blurRadius: 6, color: Colors.black)],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
