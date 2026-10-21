import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';

import '../../ui/theme.dart';

const _lines = [
  [0, 1, 2],
  [3, 4, 5],
  [6, 7, 8],
  [0, 3, 6],
  [1, 4, 7],
  [2, 5, 8],
  [0, 4, 8],
  [2, 4, 6],
];

List<int>? _winningLine(List<String?> board) {
  for (final l in _lines) {
    final a = board[l[0]];
    if (a != null && a == board[l[1]] && a == board[l[2]]) return l;
  }
  return null;
}

class TicTacToeView extends StatelessWidget {
  const TicTacToeView({super.key, required this.session});

  final GameSession session;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Map<String, dynamic>>(
      stream: session.states,
      initialData: session.latestState,
      builder: (context, snapshot) {
        final state = snapshot.data;
        if (state == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final board = (state['board'] as List).cast<String?>();
        final xId = state['x'] as String;
        final oId = state['o'] as String;
        final turn = state['turn'] as String?;
        final me = session.localPlayerId;
        final win = _winningLine(board);

        // Tiled desktop windows and split screens can be tiny; trade chrome
        // for board size when space is short.
        return LayoutBuilder(
          builder: (context, outer) {
            final compact = outer.maxHeight < 480 || outer.maxWidth < 340;
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 20),
              child: Column(
                children: [
                  SizedBox(height: compact ? 4 : 12),
                  Row(
                    children: [
                      Expanded(
                        child: _SideChip(
                          mark: 'X',
                          name: _label(xId),
                          active: turn == xId,
                          compact: compact,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _SideChip(
                          mark: 'O',
                          name: _label(oId),
                          active: turn == oId,
                          compact: compact,
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        // Fit the square board to whatever room is left, so
                        // short screens and the result panel don't overflow.
                        final side = [
                          box.maxWidth,
                          box.maxHeight,
                          380.0,
                        ].reduce((a, b) => a < b ? a : b);
                        return Center(
                          child: SizedBox.square(
                            dimension: side,
                            child: Container(
                              padding: EdgeInsets.all(compact ? 6 : 12),
                              decoration: BoxDecoration(
                                color: FunzyColors.surface,
                                borderRadius: BorderRadius.circular(
                                  compact ? 18 : 28,
                                ),
                              ),
                              child: GridView.count(
                                crossAxisCount: 3,
                                mainAxisSpacing: compact ? 6 : 10,
                                crossAxisSpacing: compact ? 6 : 10,
                                physics: const NeverScrollableScrollPhysics(),
                                children: [
                                  for (var i = 0; i < 9; i++)
                                    _Cell(
                                      mark: board[i] == null
                                          ? null
                                          : board[i] == xId
                                          ? 'X'
                                          : 'O',
                                      highlight: win?.contains(i) ?? false,
                                      dim: win != null && !win.contains(i),
                                      onTap: turn == me && board[i] == null
                                          ? () {
                                              HapticFeedback.selectionClick();
                                              session.sendAction({'cell': i});
                                            }
                                          : null,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(height: 12),
                    Text(
                      turn == null
                          ? ''
                          : turn == me
                          ? 'Your turn'
                          : 'Waiting for ${session.player(turn)?.name ?? 'opponent'}...',
                      style: const TextStyle(
                        color: FunzyColors.textMuted,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (compact) const SizedBox(height: 4),
                ],
              ),
            );
          },
        );
      },
    );
  }

  String _label(String id) {
    final name = session.player(id)?.name ?? 'Player';
    return id == session.localPlayerId ? 'You' : name;
  }
}

class _SideChip extends StatelessWidget {
  const _SideChip({
    required this.mark,
    required this.name,
    required this.active,
    required this.compact,
  });

  final String mark;
  final String name;
  final bool active;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = mark == 'X' ? FunzyColors.markX : FunzyColors.markO;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 14,
        vertical: compact ? 6 : 12,
      ),
      decoration: BoxDecoration(
        color: active ? color.withValues(alpha: 0.18) : FunzyColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: active ? color : Colors.transparent,
          width: 2,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: compact ? 18 : 28,
            height: compact ? 18 : 28,
            child: CustomPaint(painter: _MarkPainter(mark, color, 1)),
          ),
          SizedBox(width: compact ? 6 : 10),
          Expanded(
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 13 : 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.mark,
    required this.highlight,
    required this.dim,
    required this.onTap,
  });

  final String? mark;
  final bool highlight;
  final bool dim;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = mark == 'X' ? FunzyColors.markX : FunzyColors.markO;
    return Material(
      color: highlight
          ? FunzyColors.gold.withValues(alpha: 0.22)
          : FunzyColors.surfaceHigh,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: mark == null
            ? null
            : Padding(
                padding: const EdgeInsets.all(22),
                // Keyed on the mark so it animates in once, when placed.
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(mark),
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  builder: (context, t, _) => Opacity(
                    opacity: dim ? 0.35 : 1,
                    child: CustomPaint(painter: _MarkPainter(mark!, color, t)),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Draws an X or an O; [progress] 0..1 animates the stroke in.
class _MarkPainter extends CustomPainter {
  _MarkPainter(this.mark, this.color, this.progress);

  final String mark;
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    final stroke = size.shortestSide * 0.16;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final inset = stroke / 2;
    final r = Rect.fromLTWH(
      inset,
      inset,
      size.width - stroke,
      size.height - stroke,
    );
    if (mark == 'X') {
      canvas.drawLine(
        r.topLeft,
        Offset.lerp(r.topLeft, r.bottomRight, p)!,
        paint,
      );
      canvas.drawLine(
        r.topRight,
        Offset.lerp(r.topRight, r.bottomLeft, p)!,
        paint,
      );
    } else {
      canvas.drawArc(r, -1.5708, 6.2832 * p, false, paint);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.mark != mark || old.color != color || old.progress != progress;
}
