import 'package:flutter/material.dart';

import '../audio/sfx.dart';
import '../ui/bounce.dart';
import '../ui/theme.dart';

/// A game's card in the lobby's picker: a flat colour with the game's artwork
/// behind a chunky title and accent bar, the player count at the bottom and an
/// optional sticker. It pops in when the lobby opens and squishes when tapped.
class GameTile extends StatefulWidget {
  const GameTile({
    super.key,
    required this.name,
    required this.hint,
    required this.cardColor,
    required this.accent,
    required this.buildArt,
    required this.selected,
    this.badge,
    this.index = 0,
    this.count = 1,
    this.onTap,
  });

  final String name;
  final String hint;
  final Color cardColor;
  final Color accent;

  /// Paints the artwork; handed an animation that loops 0..1.
  final CustomPainter Function(Animation<double> t) buildArt;
  final bool selected;
  final String? badge;

  /// Position among [count] cards, so they pop in one after another.
  final int index;
  final int count;

  /// Null when the viewer can't pick (only the host does).
  final VoidCallback? onTap;

  @override
  State<GameTile> createState() => _GameTileState();
}

class _GameTileState extends State<GameTile> with TickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 380 + 70 * widget.count),
  )..forward();
  late final CustomPainter _art = widget.buildArt(_loop);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      // Reduced motion: hold a frame where the art looks complete.
      _loop
        ..stop()
        ..value = 0.62;
      _enter.value = 1;
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _enter.dispose();
    super.dispose();
  }

  /// The game's name in the display face. A single long word (Battleship)
  /// shrinks to fit rather than breaking mid-word.
  Widget _title(double size) {
    final text = Text(
      widget.name.toUpperCase(),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: funzyDisplay(
        size: size,
        color: widget.accent,
        letterSpacing: 0.4,
        height: 1.0,
      ),
    );
    if (widget.name.contains(' ')) return text;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final start = (widget.index * 70) / (380 + 70 * widget.count);
    final pop = CurvedAnimation(
      parent: _enter,
      curve: Interval(start, 1, curve: Curves.easeOutBack),
    );
    final fade = CurvedAnimation(
      parent: _enter,
      curve: Interval(start, (start + 0.4).clamp(0, 1), curve: Curves.easeOut),
    );

    final selected = widget.selected;
    Widget card = AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: FunzyColors.surface,
        borderRadius: BorderRadius.circular(36),
        border: Border.all(
          color: selected ? FunzyColors.primary : FunzyColors.surfaceHigh,
          width: 3,
        ),
        boxShadow: [
          if (selected)
            BoxShadow(
              color: FunzyColors.primary.withValues(alpha: 0.35),
              blurRadius: 22,
            ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: widget.cardColor),
            RepaintBoundary(child: CustomPaint(painter: _art)),
            LayoutBuilder(
              builder: (context, box) {
                final titleSize = (box.maxWidth * 0.105).clamp(18.0, 28.0);
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        // Leave room for the sticker in the corner.
                        padding: EdgeInsets.only(
                          right: widget.badge == null ? 0 : 52,
                        ),
                        child: _title(titleSize),
                      ),
                      const SizedBox(height: 7),
                      Container(
                        width: 56,
                        height: 5,
                        decoration: BoxDecoration(
                          color: widget.accent,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          // Takes all the width the check mark leaves, so the
                          // count isn't squeezed into half of it.
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  widget.hint,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Pops in when this card becomes the pick.
                          AnimatedScale(
                            scale: selected ? 1 : 0,
                            duration: const Duration(milliseconds: 360),
                            curve: Curves.elasticOut,
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: FunzyColors.primary,
                              ),
                              child: const Icon(
                                Icons.check_rounded,
                                size: 20,
                                color: FunzyColors.onAccent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
            if (widget.badge != null)
              Positioned(
                top: 8,
                right: 6,
                child: Transform.rotate(
                  angle: 0.2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF3D5A),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: Text(
                      widget.badge!,
                      style: funzyDisplay(size: 12.5, color: Colors.white),
                    ),
                  ),
                ),
              ),
            if (widget.onTap != null)
              Positioned.fill(
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: widget.onTap),
                ),
              ),
          ],
        ),
      ),
    );

    if (widget.onTap != null) {
      card = Bounce(scale: 0.95, sound: Sfx.select, child: card);
    }
    return FadeTransition(
      opacity: fade,
      child: ScaleTransition(scale: pop, child: card),
    );
  }
}
