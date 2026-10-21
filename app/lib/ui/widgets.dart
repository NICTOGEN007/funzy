import 'package:flutter/material.dart';

import '../audio/sfx.dart';
import 'bounce.dart';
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
                  : [for (final a in actions!) Bounce(child: a)],
              leading: leading == null
                  ? null
                  : Bounce(sound: Sfx.back, child: leading!),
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

/// Rounded surface used for grouped content.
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
      side: borderColor == null
          ? BorderSide.none
          : BorderSide(color: borderColor!, width: 3),
    );
    final card = Material(
      color: color ?? FunzyColors.surface,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(padding: padding, child: child),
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
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: funzyDisplay(
                size: 15,
                color: FunzyColors.textMuted,
                letterSpacing: 1.3,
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
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Text(
        initial,
        style: TextStyle(
          color: FunzyColors.onAccent,
          fontSize: size * 0.45,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
