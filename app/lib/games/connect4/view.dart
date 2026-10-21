import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import '../shared/player_chip.dart';
import '../shared/state_builder.dart';

const connect4Blue = Color(0xFF2B50D6);
const _firstColor = FunzyColors.markX;
const _secondColor = FunzyColors.gold;

class Connect4View extends StatelessWidget {
  const Connect4View({super.key, required this.session});

  final GameSession session;

  void _sounds(Map<String, dynamic>? prev, Map<String, dynamic> s) {
    final sfx = SfxService.instance;
    if (s['last'] != null && s['last'] != prev?['last']) {
      Future<void>.delayed(
        const Duration(milliseconds: 420),
        () => sfx.play(Sfx.land),
      );
    }
    if (s['win'] != null && prev?['win'] == null) {
      final won =
          (s['board'] as List)[(s['win'] as List).first] ==
          session.localPlayerId;
      Future<void>.delayed(
        const Duration(milliseconds: 520),
        () => sfx.play(won ? Sfx.win : Sfx.blocked),
      );
    } else if (s['turn'] == session.localPlayerId &&
        prev?['turn'] != session.localPlayerId) {
      Future<void>.delayed(
        const Duration(milliseconds: 520),
        () => sfx.play(Sfx.turn),
      );
    }
  }

  @override
  Widget build(BuildContext context) => GameStateBuilder(
    session: session,
    onChange: _sounds,
    builder: (context, state, _) =>
        _Connect4Body(session: session, state: state),
  );
}

class _Connect4Body extends StatefulWidget {
  const _Connect4Body({required this.session, required this.state});

  final GameSession session;
  final Map<String, dynamic> state;

  @override
  State<_Connect4Body> createState() => _Connect4BodyState();
}

class _Connect4BodyState extends State<_Connect4Body>
    with TickerProviderStateMixin {
  late final AnimationController _drop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
    value: 1,
  );
  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  int? _hoverCol;

  GameSession get _session => widget.session;
  Map<String, dynamic> get _s => widget.state;
  bool get _myTurn => _s['turn'] == _session.localPlayerId;

  @override
  void didUpdateWidget(_Connect4Body old) {
    super.didUpdateWidget(old);
    if (_s['last'] != old.state['last'] && _s['last'] != null) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _drop.value = 1;
      } else {
        _drop.forward(from: 0);
      }
    }
    if (_s['win'] != null && !_glow.isAnimating) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _glow.value = 0.6;
      } else {
        _glow.repeat(reverse: true);
      }
    }
  }

  @override
  void dispose() {
    _drop.dispose();
    _glow.dispose();
    super.dispose();
  }

  int? _colAt(Offset p, double cell) {
    final c = (p.dx / cell).floor();
    return c >= 0 && c < Connect4Board.cols ? c : null;
  }

  bool _full(int col) => (_s['board'] as List)[col] != null;

  @override
  Widget build(BuildContext context) {
    final board = (_s['board'] as List).cast<String?>();
    final first = _s['first'] as String, second = _s['second'] as String;
    final turn = _s['turn'] as String?;
    final win = (_s['win'] as List?)?.cast<int>();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: PlayerChip(
                  name: playerLabel(_session, first),
                  color: _firstColor,
                  active: turn == first,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PlayerChip(
                  name: playerLabel(_session, second),
                  color: _secondColor,
                  active: turn == second,
                ),
              ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                // The grid plus one row of headroom for the falling disc.
                const rows = Connect4Board.rows + 1;
                final cell = math.min(
                  box.maxWidth / Connect4Board.cols,
                  box.maxHeight / rows,
                );
                return Center(
                  child: SizedBox(
                    key: const ValueKey('c4-board'),
                    width: cell * Connect4Board.cols,
                    height: cell * rows,
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) => setState(
                        () => _hoverCol = _myTurn
                            ? _colAt(e.localPosition, cell)
                            : null,
                      ),
                      onPointerMove: (e) => setState(
                        () => _hoverCol = _myTurn
                            ? _colAt(e.localPosition, cell)
                            : null,
                      ),
                      onPointerCancel: (_) => setState(() => _hoverCol = null),
                      onPointerUp: (e) {
                        final col = _colAt(e.localPosition, cell);
                        setState(() => _hoverCol = null);
                        if (col == null || !_myTurn || _full(col)) return;
                        HapticFeedback.selectionClick();
                        _session.sendAction({'col': col});
                      },
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_drop, _glow]),
                        builder: (context, _) => CustomPaint(
                          painter: Connect4Painter(
                            board: board,
                            first: first,
                            last: _s['last'] as int?,
                            drop: _drop.value,
                            win: win,
                            glow: _glow.value,
                            hoverCol: _hoverCol,
                            hoverColor: _session.localPlayerId == first
                                ? _firstColor
                                : _secondColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              turn == null
                  ? ''
                  : turn == _session.localPlayerId
                  ? 'Your turn: tap a column'
                  : 'Waiting for ${_session.player(turn)?.name ?? 'opponent'}...',
              style: const TextStyle(
                color: FunzyColors.textMuted,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The blue frame with round holes, the discs behind it, a falling disc and
/// (while you touch a column) a ghost disc above it. One extra row of
/// headroom sits on top of the 7x6 grid.
class Connect4Painter extends CustomPainter {
  Connect4Painter({
    required this.board,
    required this.first,
    required this.last,
    required this.drop,
    required this.win,
    required this.glow,
    required this.hoverCol,
    required this.hoverColor,
  });

  final List<String?> board;
  final String first;
  final int? last;
  final double drop;
  final List<int>? win;
  final double glow;
  final int? hoverCol;
  final Color hoverColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / Connect4Board.cols;
    final r = cell * 0.4;
    Offset centre(int col, int row) =>
        Offset((col + 0.5) * cell, (row + 1.5) * cell);

    // Discs sit behind the frame so they drop "into" the holes.
    for (var i = 0; i < board.length; i++) {
      final owner = board[i];
      if (owner == null) continue;
      final col = i % Connect4Board.cols, row = i ~/ Connect4Board.cols;
      var c = centre(col, row);
      if (i == last && drop < 1) {
        final fall = 1 - Curves.bounceOut.transform(drop);
        c = c.translate(0, -fall * (row + 1) * cell);
      }
      canvas.drawCircle(
        c,
        r,
        Paint()..color = owner == first ? _firstColor : _secondColor,
      );
    }

    // Frame with holes punched out.
    final frame = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, cell, size.width, cell * Connect4Board.rows),
      Radius.circular(cell * 0.35),
    );
    var path = Path()..addRRect(frame);
    for (var row = 0; row < Connect4Board.rows; row++) {
      for (var col = 0; col < Connect4Board.cols; col++) {
        path = Path.combine(
          PathOperation.difference,
          path,
          Path()..addOval(Rect.fromCircle(center: centre(col, row), radius: r)),
        );
      }
    }
    canvas.drawShadow(path, Colors.black, 6, true);
    canvas.drawPath(path, Paint()..color = connect4Blue);
    // Lip highlight around each hole.
    for (var row = 0; row < Connect4Board.rows; row++) {
      for (var col = 0; col < Connect4Board.cols; col++) {
        canvas.drawCircle(
          centre(col, row),
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = cell * 0.05
            ..color = Colors.black.withValues(alpha: 0.18),
        );
      }
    }

    if (hoverCol != null) {
      canvas.drawCircle(
        Offset((hoverCol! + 0.5) * cell, cell * 0.5),
        r,
        Paint()..color = hoverColor.withValues(alpha: 0.7),
      );
    }

    for (final i in win ?? const <int>[]) {
      final c = centre(i % Connect4Board.cols, i ~/ Connect4Board.cols);
      canvas.drawCircle(
        c,
        r * (1.02 + 0.1 * glow),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.09
          ..color = Colors.white.withValues(alpha: 0.6 + 0.4 * glow),
      );
    }
  }

  @override
  bool shouldRepaint(Connect4Painter old) => true;
}
