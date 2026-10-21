import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:funzy_core/funzy_core.dart';

import '../../audio/sfx.dart';
import '../../ui/theme.dart';
import '../shared/player_chip.dart';
import '../shared/state_builder.dart';

/// The twelve faces, in symbol order.
const memoryFaces = <(IconData, Color)>[
  (Icons.favorite_rounded, Color(0xFFFF4D6D)),
  (Icons.star_rounded, Color(0xFFFFB400)),
  (Icons.bolt_rounded, Color(0xFFFFD60A)),
  (Icons.pets_rounded, Color(0xFFB5651D)),
  (Icons.cake_rounded, Color(0xFFFF7EB6)),
  (Icons.rocket_launch_rounded, Color(0xFF6C63FF)),
  (Icons.music_note_rounded, Color(0xFF00B8D9)),
  (Icons.sports_soccer_rounded, Color(0xFF2E3A59)),
  (Icons.local_fire_department_rounded, Color(0xFFFF6B1A)),
  (Icons.ac_unit_rounded, Color(0xFF3AA8FF)),
  (Icons.diamond_rounded, Color(0xFF1FC8A0)),
  (Icons.emoji_nature_rounded, Color(0xFF58C322)),
  (Icons.local_pizza_rounded, Color(0xFFE8A33D)),
  (Icons.sunny, Color(0xFFFF9F1C)),
  (Icons.directions_car_rounded, Color(0xFFE63946)),
  (Icons.anchor_rounded, Color(0xFF3D5A80)),
  (Icons.beach_access_rounded, Color(0xFF2EC4B6)),
  (Icons.extension_rounded, Color(0xFF9B5DE5)),
];

const _cardBack = Color(0xFF7C4DFF);

class MemoryView extends StatelessWidget {
  const MemoryView({super.key, required this.session});

  final GameSession session;

  void _sounds(Map<String, dynamic>? prev, Map<String, dynamic> s) {
    final sfx = SfxService.instance;
    if (prev == null) return;
    int total(Map<String, dynamic> m) =>
        (m['scores'] as Map).values.fold<int>(0, (a, b) => a + (b as int));
    if (s['flips'] != prev['flips']) sfx.play(Sfx.select);
    if (prev['phase'] == 'preview' && s['phase'] == 'play') {
      sfx.play(Sfx.whoosh, volume: 0.6); // the cards turn down
    }
    if (total(s) > total(prev)) {
      Future<void>.delayed(
        const Duration(milliseconds: 250),
        () => sfx.play(Sfx.eat),
      );
    }
    if (s['peeking'] == true && prev['peeking'] != true) {
      Future<void>.delayed(
        const Duration(milliseconds: 300),
        () => sfx.play(Sfx.blocked, volume: 0.7),
      );
    }
    if (s['turn'] == null && prev['turn'] != null) {
      final scores = (s['scores'] as Map).cast<String, int>();
      final best = scores.values.fold(0, math.max);
      sfx.play(scores[session.localPlayerId] == best ? Sfx.win : Sfx.crash);
    } else if (s['turn'] == session.localPlayerId &&
        prev['turn'] != session.localPlayerId) {
      Future<void>.delayed(
        const Duration(milliseconds: 300),
        () => sfx.play(Sfx.turn),
      );
    }
  }

  @override
  Widget build(BuildContext context) => GameStateBuilder(
    session: session,
    onChange: _sounds,
    builder: (context, s, _) {
      final order = (s['order'] as List).cast<String>();
      final scores = (s['scores'] as Map).cast<String, int>();
      final turn = s['turn'] as String?;
      final cards = (s['cards'] as List).cast<int>();
      final matched = (s['matched'] as List).cast<bool>();
      final peeking = s['peeking'] == true;
      final myTurn = turn == session.localPlayerId;
      final cols = s['cols'] as int, rows = s['rows'] as int;
      final previewing = s['phase'] == 'preview';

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
                    name: playerLabel(session, id),
                    color: FunzyColors.player(i),
                    active: turn == id,
                    score: scores[id],
                  ),
              ],
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final gap = cols > 4 ? 6.0 : 8.0;
                  const ratio = 0.78; // card width / height
                  var w = (box.maxWidth - gap * (cols - 1)) / cols;
                  var h = w / ratio;
                  final maxH = (box.maxHeight - 16 - gap * (rows - 1)) / rows;
                  if (h > maxH) {
                    h = maxH;
                    w = h * ratio;
                  }
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var r = 0; r < rows; r++) ...[
                          if (r > 0) SizedBox(height: gap),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var c = 0; c < cols; c++) ...[
                                if (c > 0) SizedBox(width: gap),
                                MemoryCardTile(
                                  key: ValueKey('card-${r * cols + c}'),
                                  width: w,
                                  height: h,
                                  face: cards[r * cols + c],
                                  matched: matched[r * cols + c],
                                  onTap:
                                      myTurn &&
                                          !peeking &&
                                          !previewing &&
                                          cards[r * cols + c] < 0
                                      ? () {
                                          HapticFeedback.selectionClick();
                                          session.sendAction({
                                            'card': r * cols + c,
                                          });
                                        }
                                      : null,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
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
                    : previewing
                    ? 'Memorise the cards!'
                    : peeking
                    ? 'No match...'
                    : myTurn
                    ? 'Your turn: flip two cards'
                    : 'Waiting for ${session.player(turn)?.name ?? 'player'}...',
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
    },
  );
}

/// One card. When it turns face down the host stops sending its picture, so
/// the card remembers the last one it was shown: the flip back needs to keep
/// drawing it until the card has turned past edge-on.
class MemoryCardTile extends StatefulWidget {
  const MemoryCardTile({
    super.key,
    required this.width,
    required this.height,
    required this.face,
    required this.matched,
    required this.onTap,
  });

  final double width;
  final double height;

  /// Symbol 0..17, or -1 while face down.
  final int face;
  final bool matched;
  final VoidCallback? onTap;

  @override
  State<MemoryCardTile> createState() => _MemoryCardTileState();
}

class _MemoryCardTileState extends State<MemoryCardTile> {
  int _lastFace = -1;

  @override
  Widget build(BuildContext context) {
    // The picture last shown, never a made-up one (that was a heart).
    if (widget.face >= 0) _lastFace = widget.face;
    final width = widget.width;
    final radius = BorderRadius.circular(width * 0.22);
    final up = widget.face >= 0;
    final instant = MediaQuery.disableAnimationsOf(context);

    Widget back() => Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF9C7BFF), _cardBack],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        '?',
        style: funzyDisplay(size: width * 0.55, color: Colors.white54),
      ),
    );

    Widget front() {
      // A card that has never been face up has nothing to draw yet.
      final face = _lastFace;
      return Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: Colors.white,
          border: Border.all(
            color: widget.matched ? FunzyColors.primary : Colors.transparent,
            width: 3,
          ),
          boxShadow: [
            if (widget.matched)
              BoxShadow(
                color: FunzyColors.primary.withValues(alpha: 0.5),
                blurRadius: 12,
              ),
          ],
        ),
        alignment: Alignment.center,
        child: face < 0
            ? null
            : Icon(
                memoryFaces[face % memoryFaces.length].$1,
                color: memoryFaces[face % memoryFaces.length].$2,
                size: width * 0.62,
              ),
      );
    }

    return GestureDetector(
      onTap: widget.onTap,
      child: SizedBox(
        width: width,
        height: widget.height,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: up ? 1 : 0),
          duration: instant ? Duration.zero : const Duration(milliseconds: 280),
          curve: Curves.easeInOut,
          builder: (context, t, _) {
            final showFront = t >= 0.5;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.002)
                ..rotateY(math.pi * t),
              child: showFront
                  ? Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.rotationY(math.pi),
                      child: front(),
                    )
                  : back(),
            );
          },
        ),
      ),
    );
  }
}
