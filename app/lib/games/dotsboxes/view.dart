import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import '../shared/player_chip.dart';
import '../shared/state_builder.dart';

class DotsBoxesView extends StatelessWidget {
  const DotsBoxesView({super.key, required this.session});

  final GameSession session;

  void _sounds(Map<String, dynamic>? prev, Map<String, dynamic> s) {
    final sfx = SfxService.instance;
    if (prev == null) return;
    final closed = s['closed'] as int;
    if (s['last'] != prev['last']) {
      sfx.play(closed > 0 ? Sfx.eat : Sfx.select, speed: closed > 1 ? 1.3 : 1);
    }
    if (s['turn'] == null && prev['turn'] != null) {
      final scores = (s['scores'] as Map).cast<String, int>();
      final best = scores.values.fold(0, math.max);
      sfx.play(scores[session.localPlayerId] == best ? Sfx.win : Sfx.blocked);
    } else if (s['turn'] == session.localPlayerId &&
        prev['turn'] != session.localPlayerId &&
        closed == 0) {
      Future<void>.delayed(
        const Duration(milliseconds: 250),
        () => sfx.play(Sfx.turn),
      );
    }
  }

  @override
  Widget build(BuildContext context) => GameStateBuilder(
    session: session,
    onChange: _sounds,
    builder: (context, state, _) => _DotsBody(session: session, state: state),
  );
}

Color dotsColor(int seatIndex) => FunzyColors.player(seatIndex);

class _DotsBody extends StatefulWidget {
  const _DotsBody({required this.session, required this.state});

  final GameSession session;
  final Map<String, dynamic> state;

  @override
  State<_DotsBody> createState() => _DotsBodyState();
}

class _DotsBodyState extends State<_DotsBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  Set<int> _fresh = {};
  int? _preview;

  GameSession get _session => widget.session;
  Map<String, dynamic> get _s => widget.state;
  bool get _myTurn => _s['turn'] == _session.localPlayerId;

  @override
  void didUpdateWidget(_DotsBody old) {
    super.didUpdateWidget(old);
    final before = (old.state['boxes'] as List);
    final now = (_s['boxes'] as List);
    final fresh = {
      for (var i = 0; i < now.length; i++)
        if (now[i] != null && before[i] == null) i,
    };
    if (fresh.isNotEmpty) {
      _fresh = fresh;
      if (MediaQuery.disableAnimationsOf(context)) {
        _pop.value = 1;
      } else {
        _pop.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  /// The undrawn line nearest to [p], if it is close enough to mean it.
  int? _lineAt(Offset p, double side) {
    final g = DotsGeometry(side);
    final lines = _s['lines'] as List;
    int? best;
    var bestD = g.step * 0.45;
    for (var l = 0; l < DotsBoard.lineCount; l++) {
      if (lines[l] != null) continue;
      final (a, b) = g.ends(l);
      final d = _distToSegment(p, a, b);
      if (d < bestD) {
        bestD = d;
        best = l;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final order = (_s['order'] as List).cast<String>();
    final scores = (_s['scores'] as Map).cast<String, int>();
    final turn = _s['turn'] as String?;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              for (final (i, id) in order.indexed)
                PlayerChip(
                  name: playerLabel(_session, id),
                  color: dotsColor(i),
                  active: turn == id,
                  score: scores[id],
                ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final side = math.min(box.maxWidth, box.maxHeight);
                return Center(
                  child: SizedBox.square(
                    key: const ValueKey('dots-board'),
                    dimension: side,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => setState(
                        () => _preview = _myTurn
                            ? _lineAt(d.localPosition, side)
                            : null,
                      ),
                      onTapCancel: () => setState(() => _preview = null),
                      onTapUp: (d) {
                        final line = _myTurn
                            ? _lineAt(d.localPosition, side)
                            : null;
                        setState(() => _preview = null);
                        if (line == null) return;
                        HapticFeedback.selectionClick();
                        _session.sendAction({'line': line});
                      },
                      child: AnimatedBuilder(
                        animation: _pop,
                        builder: (context, _) => CustomPaint(
                          painter: DotsPainter(
                            lines: (_s['lines'] as List).cast<String?>(),
                            boxes: (_s['boxes'] as List).cast<String?>(),
                            order: order,
                            last: _s['last'] as int?,
                            preview: _preview,
                            previewColor: dotsColor(
                              math.max(
                                0,
                                order.indexOf(_session.localPlayerId),
                              ),
                            ),
                            fresh: _fresh,
                            pop: _pop.value,
                            letters: [
                              for (final id in order)
                                (playerLabel(
                                  _session,
                                  id,
                                )).characters.first.toUpperCase(),
                            ],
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
                  ? 'Your turn: tap a line'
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

double _distToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final t =
      ((p - a).dx * ab.dx + (p - a).dy * ab.dy) /
      (ab.dx * ab.dx + ab.dy * ab.dy);
  final c = a + ab * t.clamp(0.0, 1.0);
  return (p - c).distance;
}

/// Where the dots and lines sit inside a square of side [side].
class DotsGeometry {
  DotsGeometry(this.side)
    : margin = side * 0.08,
      step = side * 0.84 / DotsBoard.size;

  final double side;
  final double margin;
  final double step;

  Offset dot(int row, int col) =>
      Offset(margin + col * step, margin + row * step);

  (Offset, Offset) ends(int line) {
    if (line < DotsBoard.horizontals) {
      final r = line ~/ DotsBoard.size, c = line % DotsBoard.size;
      return (dot(r, c), dot(r, c + 1));
    }
    final v = line - DotsBoard.horizontals;
    final r = v ~/ (DotsBoard.size + 1), c = v % (DotsBoard.size + 1);
    return (dot(r, c), dot(r + 1, c));
  }

  Offset midpoint(int line) {
    final (a, b) = ends(line);
    return Offset.lerp(a, b, 0.5)!;
  }
}

class DotsPainter extends CustomPainter {
  DotsPainter({
    required this.lines,
    required this.boxes,
    required this.order,
    required this.last,
    required this.preview,
    required this.previewColor,
    required this.fresh,
    required this.pop,
    required this.letters,
  });

  final List<String?> lines;
  final List<String?> boxes;
  final List<String> order;
  final int? last;
  final int? preview;
  final Color previewColor;
  final Set<int> fresh;
  final double pop;
  final List<String> letters;

  Color _colorOf(String id) => dotsColor(math.max(0, order.indexOf(id)));

  @override
  void paint(Canvas canvas, Size size) {
    final g = DotsGeometry(size.width);

    // Claimed boxes.
    for (var b = 0; b < boxes.length; b++) {
      final owner = boxes[b];
      if (owner == null) continue;
      final r = b ~/ DotsBoard.size, c = b % DotsBoard.size;
      final rect = Rect.fromPoints(g.dot(r, c), g.dot(r + 1, c + 1));
      final k = fresh.contains(b) ? Curves.easeOutBack.transform(pop) : 1.0;
      final shown = Rect.fromCenter(
        center: rect.center,
        width: rect.width * 0.86 * k,
        height: rect.height * 0.86 * k,
      );
      final color = _colorOf(owner);
      canvas.drawRRect(
        RRect.fromRectAndRadius(shown, Radius.circular(g.step * 0.22)),
        Paint()..color = color.withValues(alpha: 0.4),
      );
      final idx = order.indexOf(owner);
      if (idx >= 0 && k > 0.5) {
        final tp = TextPainter(
          text: TextSpan(
            text: letters[idx],
            style: funzyDisplay(size: g.step * 0.5, color: color),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, rect.center - Offset(tp.width / 2, tp.height / 2));
      }
    }

    // Lines: faint guides for the free ones, bold colour for drawn ones.
    final guide = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = g.step * 0.07
      ..color = Colors.white.withValues(alpha: 0.12);
    for (var l = 0; l < DotsBoard.lineCount; l++) {
      final (a, b) = g.ends(l);
      final owner = lines[l];
      if (owner == null) {
        if (l == preview) {
          canvas.drawLine(
            a,
            b,
            Paint()
              ..strokeCap = StrokeCap.round
              ..strokeWidth = g.step * 0.16
              ..color = previewColor.withValues(alpha: 0.7),
          );
        } else {
          canvas.drawLine(a, b, guide);
        }
        continue;
      }
      final color = _colorOf(owner);
      if (l == last) {
        canvas.drawLine(
          a,
          b,
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = g.step * 0.3
            ..color = color.withValues(alpha: 0.3 * (1 - pop))
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, g.step * 0.1),
        );
      }
      canvas.drawLine(
        a,
        b,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = g.step * 0.16
          ..color = color,
      );
    }

    // Dots on top.
    for (var r = 0; r <= DotsBoard.size; r++) {
      for (var c = 0; c <= DotsBoard.size; c++) {
        canvas.drawCircle(
          g.dot(r, c),
          g.step * 0.11,
          Paint()..color = Colors.white,
        );
      }
    }
  }

  @override
  bool shouldRepaint(DotsPainter old) => true;
}
