import 'package:flutter/material.dart';

import '../audio/sfx.dart';
import '../ui/bounce.dart';
import '../ui/clay.dart';
import '../ui/theme.dart';

/// A game's card in the lobby's picker: a raised clay frame holding a pressed-in
/// window of the game's colour, with its artwork behind a chunky title and
/// accent bar, the player count at the bottom and an optional sticker. It pops in when the lobby opens and squishes when tapped.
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
    Widget card = TweenAnimationBuilder<double>(
      tween: Tween(end: selected ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, lift, child) => Transform.translate(
        offset: Offset(0, -4 * lift),
        child: Clay(
          radius: 36,
          depth: 9 + 3 * lift,
          color: Color.lerp(FunzyColors.surface, FunzyColors.primary, lift)!,
          padding: const EdgeInsets.all(7),
          child: child,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(29),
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
                              child: Clay(
                                radius: 20,
                                depth: 3,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 4,
                                ),
                                child: Text(
                                  widget.hint,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: FunzyColors.ink,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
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
                            child: const Clay.circle(
                              size: 30,
                              depth: 4,
                              color: FunzyColors.primary,
                              child: Icon(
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
                  child: Clay(
                    color: FunzyColors.markX,
                    radius: 14,
                    depth: 3,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    child: Text(widget.badge!, style: funzyDisplay(size: 12.5)),
                  ),
                ),
              ),
            // The window is a dent in the frame: shade just inside its edge.
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: ClayPainter(
                    radius: 29,
                    depth: 7,
                    inset: true,
                    shadows: false,
                    fill: false,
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
