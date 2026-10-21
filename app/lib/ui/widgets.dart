import 'package:flutter/material.dart';

import '../audio/sfx.dart';
import 'bounce.dart';
import 'clay.dart';
import 'theme.dart';

/// Flat-background [Scaffold] shared by every screen.
class FunzyScaffold extends StatelessWidget {
  const FunzyScaffold({
    super.key,
    this.title,
    this.actions,
    this.leading,
    required this.body,
    this.bottom,
    this.toolbarHeight,
  });

  final String? title;
  final List<Widget>? actions;
  final Widget? leading;
  final Widget body;

  /// Pinned below the body (primary action bar).
  final Widget? bottom;

  /// A slimmer app bar than the default 56.
  final double? toolbarHeight;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: title == null && actions == null && leading == null
          ? null
          : AppBar(
              toolbarHeight: toolbarHeight,
              title: title == null ? null : Text(title!),
              // Every app bar button squishes when pressed; "back" has its own sound.
              actions: actions == null
                  ? null
                  : [
                      for (final a in actions!) Bounce(child: _puck(a)),
                      const SizedBox(width: 8),
                    ],
              leading: leading == null
                  ? null
                  : Bounce(sound: Sfx.back, child: _puck(leading!)),
            ),
      body: SafeArea(child: body),
      bottomNavigationBar: bottom == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: bottom,
              ),
            ),
    );
  }
}

/// An app bar button sitting on a little round lump of clay.
Widget _puck(Widget button) => Padding(
  padding: const EdgeInsets.all(5),
  child: Clay.circle(size: 42, depth: 4, child: Center(child: button)),
);

/// A raised lump of clay for grouped content. [borderColor] puts a candy ring
/// round it (the result panel, a picked server).
class FunzyCard extends StatelessWidget {
  const FunzyCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.borderColor,
    this.color,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? borderColor;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(funzyCardRadius),
    );
    final card = CustomPaint(
      painter: ClayPainter(
        color: color ?? FunzyColors.surface,
        ring: borderColor,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    return onTap == null ? card : Bounce(scale: 0.97, child: card);
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 22, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: funzyDisplay(
                size: 18,
                color: FunzyColors.textMuted,
                letterSpacing: 0.3,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Coloured circle with the player's initial.
class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({
    super.key,
    required this.name,
    required this.color,
    this.size = 44,
  });

  final String name;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Clay.circle(
      color: color,
      size: size,
      depth: size * 0.1,
      child: Center(
        child: Text(
          initial,
          style: funzyDisplay(size: size * 0.46, color: FunzyColors.onAccent),
        ),
      ),
    );
  }
}
