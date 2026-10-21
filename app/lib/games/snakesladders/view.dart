import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import 'board_painter.dart';
import 'confetti.dart';
import 'die.dart';

/// How long the die tumbles at minimum, so even instant replies feel rolled.
const _minRoll = Duration(milliseconds: 750);

/// One square of walking: the piece hops for [_hop], then rests briefly.
const _hop = Duration(milliseconds: 110);
const _rest = Duration(milliseconds: 100);

class SnakesLaddersView extends StatefulWidget {
  const SnakesLaddersView({super.key, required this.session});

  final GameSession session;

  @override
  State<SnakesLaddersView> createState() => _SnakesLaddersViewState();
}

class _SnakesLaddersViewState extends State<SnakesLaddersView>
    with TickerProviderStateMixin {
  late Map<String, dynamic> _state; // newest state from the host
  Map<String, int> _shown = {}; // where pieces are drawn right now
  int _seenMoves = 0;
  int? _face; // die face on screen
  String? _lifted; // piece mid-hop
  Duration _moveDuration = const Duration(milliseconds: 300);
  bool _busy = false; // a move animation is playing
  bool _celebrate = false;
  Future<void> _queue = Future.value();
  StreamSubscription<Map<String, dynamic>>? _sub;

  // Die tumbling.
  bool _rolling = false;
  DateTime? _rollStart;
  Timer? _flicker;
  Timer? _failsafe;
  final _rng = math.Random();
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  late final AnimationController _land = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
    value: 1,
  );
  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat(reverse: true);

  GameSession get _session => widget.session;
  String get _me => _session.localPlayerId;
  SfxService get _sfx => SfxService.instance;

  @override
  void initState() {
    super.initState();
    final first = _session.latestState;
    if (first != null) {
      _state = first;
      _shown = _positions(first);
      _seenMoves = first['moves'] as int;
      _face = (first['lastMove'] as Map?)?['die'] as int?;
      if (first['turn'] == _me && _seenMoves == 0) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _sfx.play(Sfx.turn),
        );
      }
    } else {
      _state = const {};
    }
    _sub = _session.states.listen((s) {
      _state = s;
      _queue = _queue.then((_) => _play(s));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _flicker?.cancel();
    _failsafe?.cancel();
    _spin.dispose();
    _land.dispose();
    _glow.dispose();
    super.dispose();
  }

  Map<String, int> _positions(Map<String, dynamic> s) =>
      (s['positions'] as Map).cast<String, int>();

  Future<void> _wait(Duration d) => Future<void>.delayed(d);

  // ---- die ---------------------------------------------------------------

  void _startTumble() {
    if (_rolling) return;
    _rolling = true;
    _rollStart = DateTime.now();
    _spin.repeat();
    _flicker = Timer.periodic(const Duration(milliseconds: 70), (_) {
      if (mounted) setState(() => _face = _rng.nextInt(6) + 1);
    });
    // If the host never answers (rejected roll, lost message), stop tumbling.
    _failsafe?.cancel();
    _failsafe = Timer(const Duration(seconds: 4), _stopTumble);
    _sfx.play(Sfx.roll);
    setState(() {});
  }

  void _stopTumble() {
    _flicker?.cancel();
    _failsafe?.cancel();
    _spin.stop();
    if (mounted) setState(() => _rolling = false);
  }

  Future<void> _settleTumble(int face) async {
    final elapsed = DateTime.now().difference(_rollStart ?? DateTime.now());
    if (elapsed < _minRoll) await _wait(_minRoll - elapsed);
    if (!mounted) return;
    _stopTumble();
    setState(() => _face = face);
    _land.forward(from: 0);
    _sfx.play(Sfx.land);
  }

  void _onDieTap() {
    if (_state['turn'] != _me || _busy || _rolling) return;
    HapticFeedback.mediumImpact();
    _startTumble();
    _session.sendAction({'roll': true});
  }

  // ---- move playback -----------------------------------------------------

  void _sync(Map<String, dynamic> s) {
    setState(() {
      _shown = _positions(s);
      _seenMoves = s['moves'] as int;
    });
  }

  /// Plays the newest move: the die tumbles and lands, the piece hops one
  /// square at a time, then slides or climbs if it landed on a snake or ladder.
  Future<void> _play(Map<String, dynamic> s) async {
    if (!mounted) return;
    final moves = s['moves'] as int;
    final last = s['lastMove'] as Map<String, dynamic>?;
    if (last == null || moves <= _seenMoves) return _sync(s);
    _seenMoves = moves;
    setState(() => _busy = true);

    _startTumble(); // no-op when this player already started it by tapping
    await _settleTumble(last['die'] as int);
    if (!mounted) return;
    await _walk(last, _positions(s));
    if (!mounted) return;

    setState(() => _busy = false);
    if (s['turn'] == null) {
      setState(() => _celebrate = true);
      _sfx.play(Sfx.win);
    } else if (s['turn'] == _me) {
      _sfx.play(Sfx.turn);
    }
  }

  Future<void> _walk(
    Map<String, dynamic> last,
    Map<String, int> positions,
  ) async {
    final who = last['player'] as String;
    final from = last['from'] as int;
    final landed = last['landed'] as int;
    final to = last['to'] as int;
    final volume = who == _me ? 1.0 : 0.6;

    if (last['blocked'] == true) {
      _sfx.play(Sfx.blocked, volume: volume);
      await _wait(const Duration(milliseconds: 450));
      return;
    }

    _moveDuration = _hop + const Duration(milliseconds: 60);
    final steps = landed - from;
    for (var i = 1; i <= steps; i++) {
      setState(() {
        _shown = {...positions, who: from + i};
        _lifted = who;
      });
      _sfx.play(Sfx.step, volume: volume, speed: 0.85 + 0.5 * i / steps);
      await _wait(_hop);
      if (!mounted) return;
      setState(() => _lifted = null);
      await _wait(_rest);
      if (!mounted) return;
    }

    if (to != landed) {
      final climbing = to > landed;
      await _wait(const Duration(milliseconds: 160));
      if (!mounted) return;
      _sfx.play(climbing ? Sfx.ladder : Sfx.snake, volume: volume);
      _moveDuration = Duration(milliseconds: climbing ? 800 : 1000);
      setState(() => _shown = positions);
      await _wait(_moveDuration + const Duration(milliseconds: 150));
      if (!mounted) return;
    }
    setState(() => _shown = positions);
    _moveDuration = const Duration(milliseconds: 300);
  }

  // ---- presentation ------------------------------------------------------

  Color _color(String id) {
    final i = _session.players.indexWhere((p) => p.id == id);
    return FunzyColors.player(i < 0 ? 0 : i);
  }

  String _name(String id) =>
      id == _me ? 'You' : (_session.player(id)?.name ?? 'Player');

  String _describe(Map<String, dynamic> last) {
    final who = _name(last['player'] as String);
    final die = last['die'];
    if (last['blocked'] == true) {
      return '$who rolled $die. Needs an exact roll to finish';
    }
    return switch (last['kind']) {
      'ladder' => '$who rolled $die and climbed a ladder to ${last['to']}',
      'snake' => '$who rolled $die and slid down a snake to ${last['to']}',
      _ => '$who rolled $die and moved to ${last['to']}',
    };
  }

  Widget _die(double size, bool canRoll) {
    return AnimatedBuilder(
      animation: Listenable.merge([_spin, _land, _glow]),
      builder: (context, _) {
        final t = _spin.value;
        final tumbling = _rolling;
        final settle = Curves.elasticOut.transform(_land.value);
        final scale = tumbling
            ? 1.1 + 0.08 * math.sin(t * math.pi * 4)
            : 0.8 + 0.2 * settle;
        final hop = tumbling
            ? -size * 0.28 * math.sin(t * math.pi * 2).abs()
            : 0.0;
        final glow = tumbling ? 1.0 : (canRoll ? 0.2 + 0.6 * _glow.value : 0.0);
        final transform = Matrix4.identity()
          ..setEntry(3, 2, 0.003)
          ..rotateX(tumbling ? math.sin(t * math.pi * 4) * 0.7 : 0)
          ..rotateY(tumbling ? math.cos(t * math.pi * 4) * 0.5 : 0)
          ..rotateZ(tumbling ? t * math.pi * 2 : 0);
        return Transform.translate(
          offset: Offset(0, hop),
          child: Transform.scale(
            scale: scale,
            child: Transform(
              alignment: Alignment.center,
              transform: transform,
              child: DieFace(face: _face, size: size, glow: glow),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_state.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final order = (_state['order'] as List).cast<String>();
    final turn = _state['turn'] as String?;
    final last = _state['lastMove'] as Map<String, dynamic>?;
    final canRoll = turn == _me && !_busy && !_rolling;

    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 520 || box.maxWidth < 340;
        final dieSize = compact ? 48.0 : 72.0;
        return Stack(
          children: [
            Column(
              children: [
                _PlayerStrip(
                  order: order,
                  turn: turn,
                  positions: _shown,
                  name: _name,
                  color: _color,
                  compact: compact,
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, b) {
                      // Square board plus a start strip one cell tall below.
                      final side = math.min(b.maxWidth - 16, b.maxHeight / 1.1);
                      if (side < 50) return const SizedBox.shrink();
                      return Center(
                        child: SizedBox(
                          width: side,
                          height: side * 1.1,
                          child: _Board(
                            side: side,
                            positions: _shown,
                            order: order,
                            color: _color,
                            name: _name,
                            turn: turn,
                            lifted: _lifted,
                            moveDuration: _moveDuration,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (!compact && last != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 4,
                    ),
                    child: Text(
                      _describe(last),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: FunzyColors.textMuted),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, compact ? 4 : 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MouseRegion(
                        cursor: canRoll
                            ? SystemMouseCursors.click
                            : SystemMouseCursors.basic,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _onDieTap,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: SizedBox(
                              width: dieSize + 24,
                              height: dieSize + 12,
                              child: Center(child: _die(dieSize, canRoll)),
                            ),
                          ),
                        ),
                      ),
                      Text(
                        turn == null
                            ? 'Game over'
                            : turn == _me
                            ? (canRoll ? 'Your turn. Tap the die!' : '')
                            : 'Waiting for ${_name(turn)}...',
                        style: TextStyle(
                          color: canRoll
                              ? FunzyColors.primary
                              : FunzyColors.textMuted,
                          fontWeight: FontWeight.w700,
                          fontSize: compact ? 12 : 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_celebrate) const Positioned.fill(child: Confetti()),
          ],
        );
      },
    );
  }
}

class _PlayerStrip extends StatelessWidget {
  const _PlayerStrip({
    required this.order,
    required this.turn,
    required this.positions,
    required this.name,
    required this.color,
    required this.compact,
  });

  final List<String> order;
  final String? turn;
  final Map<String, int> positions;
  final String Function(String) name;
  final Color Function(String) color;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: compact ? 38 : 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        itemCount: order.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final id = order[i];
          final active = id == turn;
          final c = color(id);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: active ? c.withValues(alpha: 0.2) : FunzyColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: active ? c : Colors.transparent,
                width: 2,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: compact ? 10 : 14,
                  height: compact ? 10 : 14,
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(
                  '${name(id)}  ${positions[id] ?? 0}',
                  style: TextStyle(
                    fontSize: compact ? 12 : 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Board extends StatelessWidget {
  const _Board({
    required this.side,
    required this.positions,
    required this.order,
    required this.color,
    required this.name,
    required this.turn,
    required this.lifted,
    required this.moveDuration,
  });

  final double side;
  final Map<String, int> positions;
  final List<String> order;
  final Color Function(String) color;
  final String Function(String) name;
  final String? turn;
  final String? lifted;
  final Duration moveDuration;

  @override
  Widget build(BuildContext context) {
    final c = side / 10;

    // Group pieces by square so several on one square fan out.
    final bySquare = <int, List<String>>{};
    for (final id in order) {
      bySquare.putIfAbsent(positions[id] ?? 0, () => []).add(id);
    }

    final pieces = <Widget>[];
    bySquare.forEach((square, ids) {
      for (final (k, id) in ids.indexed) {
        final Offset center;
        final double size;
        if (square <= 0) {
          center = squareCenter(0, side, slot: k);
          size = c * 0.46;
        } else {
          final base = squareCenter(square, side);
          if (ids.length == 1) {
            center = base;
            size = c * 0.62;
          } else {
            // Up to 8 pieces on a 3x3 mini-grid inside the square.
            final dx = (k % 3 - 1) * c * 0.27;
            final dy = (k ~/ 3 - 1) * c * 0.27;
            center = base + Offset(dx, dy);
            size = c * 0.3;
          }
        }
        pieces.add(
          AnimatedPositioned(
            key: ValueKey(id),
            duration: moveDuration,
            curve: Curves.easeInOut,
            left: center.dx - size / 2,
            top: center.dy - size / 2,
            width: size,
            height: size,
            child: _Piece(
              color: color(id),
              label: name(id),
              active: id == turn,
              lifted: id == lifted,
            ),
          ),
        );
      }
    });

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: RepaintBoundary(
              child: CustomPaint(
                painter: const BoardPainter(),
                size: Size(side, side * 1.1),
              ),
            ),
          ),
        ),
        ...pieces,
      ],
    );
  }
}

class _Piece extends StatelessWidget {
  const _Piece({
    required this.color,
    required this.label,
    required this.active,
    required this.lifted,
  });

  final Color color;
  final String label;
  final bool active;
  final bool lifted;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: lifted ? 1.4 : 1,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOut,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: active ? Colors.white : FunzyColors.bg,
            width: active ? 2.5 : 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black54,
              blurRadius: lifted ? 8 : 3,
              offset: Offset(0, lifted ? 4 : 1),
            ),
          ],
        ),
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Text(
              label.isEmpty ? '?' : label[0].toUpperCase(),
              style: const TextStyle(
                color: FunzyColors.onAccent,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
