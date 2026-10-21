import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/clay.dart';
import '../../ui/theme.dart';
import '../../ui/haptics.dart';

/// Which half of the controls to build.
enum FighterPad { both, dpad, buttons }

/// Touch controls: a direction pad on the left and five buttons on the
/// right (punch, kick, block, special and grab); a quick double-tap on left or
/// right dashes. Each button is its own pointer listener, so you can hold a
/// direction with one thumb and tap attacks with the other.
class FighterControls extends StatelessWidget {
  const FighterControls({
    super.key,
    required this.onHold,
    required this.onPress,
    this.pad = FighterPad.both,
    this.size,
  });

  /// [dir] is `l`, `r`, `d` or `b` (block); [down] is whether it is held.
  final void Function(String dir, bool down) onHold;

  /// `jump`, `punch`, `kick`, `special` or `grab`.
  final void Function(String btn) onPress;

  /// Landscape puts the pad and the buttons either side of the stage, so each
  /// half is built on its own.
  final FighterPad pad;

  /// Button diameter; by default it follows the height we are given.
  final double? size;

  /// Space the left and right halves take up for buttons of diameter [s].
  static double dpadWidth(double s) => 3 * s + 2 * _gap + 2 * _inset;
  static double buttonsWidth(double s) => 3 * s + 2 * _gap + 2 * _inset;

  static const _gap = 8.0;
  static const _inset = 14.0;

  @override
  Widget build(BuildContext context) {
    final fixed = size;
    if (fixed != null) return _layout(fixed);
    return LayoutBuilder(
      builder: (context, box) {
        // Both halves have to fit across with room between them.
        final fitW = (box.maxWidth - 2 * _inset - 4 * _gap - 12) / 6;
        final fitH = (box.maxHeight - 24) / 2;
        return _layout(math.min(fitH.clamp(36.0, 64.0), math.max(30.0, fitW)));
      },
    );
  }

  Widget _layout(double s) {
    const gap = _gap;
    Widget button(
      String key,
      Widget face, {
      String? hold,
      String? press,
      Color? color,
    }) => _PadButton(
      key: ValueKey('btn-$key'),
      size: s,
      color: color ?? FunzyColors.surfaceHigh,
      onDown: () {
        Haptics.selection();
        if (hold != null) onHold(hold, true);
        if (press != null) onPress(press);
      },
      onUp: hold == null ? null : () => onHold(hold, false),
      child: face,
    );
    Widget arrow(IconData icon) =>
        Icon(icon, size: s * 0.62, color: FunzyColors.ink);
    Widget label(String text, Color c) => Text(
      text,
      style: TextStyle(
        color: c,
        fontWeight: FontWeight.w900,
        fontSize: s * 0.2,
        letterSpacing: 0.3,
      ),
    );

    final dpad = SizedBox(
      width: 3 * s + 2 * gap,
      height: 2 * s + gap,
      child: Stack(
        children: [
          Positioned(
            left: s + gap,
            top: 0,
            child: button(
              'jump',
              arrow(Icons.keyboard_arrow_up_rounded),
              press: 'jump',
            ),
          ),
          Positioned(
            left: 0,
            top: s + gap,
            child: button(
              'left',
              arrow(Icons.keyboard_arrow_left_rounded),
              hold: 'l',
            ),
          ),
          Positioned(
            left: s + gap,
            top: s + gap,
            child: button(
              'down',
              arrow(Icons.keyboard_arrow_down_rounded),
              hold: 'd',
            ),
          ),
          Positioned(
            left: 2 * (s + gap),
            top: s + gap,
            child: button(
              'right',
              arrow(Icons.keyboard_arrow_right_rounded),
              hold: 'r',
            ),
          ),
        ],
      ),
    );
    final buttons = SizedBox(
      width: 3 * s + 2 * gap,
      height: 2 * s + gap,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: button(
              'punch',
              label('PUNCH', FunzyColors.onAccent),
              press: 'punch',
              color: FunzyColors.markX,
            ),
          ),
          Positioned(
            left: s + gap,
            top: 0,
            child: button(
              'kick',
              label('KICK', FunzyColors.onAccent),
              press: 'kick',
              color: FunzyColors.markO,
            ),
          ),
          Positioned(
            left: 0,
            top: s + gap,
            child: button(
              'block',
              label('BLOCK', FunzyColors.onAccent),
              hold: 'b',
              color: FunzyColors.gold,
            ),
          ),
          Positioned(
            left: s + gap,
            top: s + gap,
            child: button(
              'special',
              label('SPECIAL', FunzyColors.onAccent),
              press: 'special',
              color: FunzyColors.primary,
            ),
          ),
          // Beats a block; the others beat it.
          Positioned(
            left: 2 * (s + gap),
            top: (s + gap) / 2,
            child: button(
              'grab',
              label('GRAB', FunzyColors.onAccent),
              press: 'grab',
              color: const Color(0xFFB388FF),
            ),
          ),
        ],
      ),
    );
    const inset = EdgeInsets.fromLTRB(_inset, 8, _inset, 8);
    return switch (pad) {
      FighterPad.dpad => Center(
        child: Padding(padding: inset, child: dpad),
      ),
      FighterPad.buttons => Center(
        child: Padding(padding: inset, child: buttons),
      ),
      FighterPad.both => Padding(
        padding: inset,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [dpad, buttons],
        ),
      ),
    };
  }
}

class _PadButton extends StatefulWidget {
  const _PadButton({
    super.key,
    required this.size,
    required this.color,
    required this.onDown,
    required this.onUp,
    required this.child,
  });

  final double size;
  final Color color;
  final VoidCallback onDown;
  final VoidCallback? onUp;
  final Widget child;

  @override
  State<_PadButton> createState() => _PadButtonState();
}

class _PadButtonState extends State<_PadButton> {
  final _pointers = <int>{};

  void _down(PointerDownEvent e) {
    if (_pointers.isEmpty) {
      setState(() {});
      widget.onDown();
    }
    _pointers.add(e.pointer);
  }

  void _up(PointerEvent e) {
    if (!_pointers.remove(e.pointer)) return;
    if (_pointers.isEmpty) {
      widget.onUp?.call();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    // Never leave a direction stuck "held" if the screen goes away.
    if (_pointers.isNotEmpty) widget.onUp?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pressed = _pointers.isNotEmpty;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: AnimatedScale(
        scale: pressed ? 0.9 : 1,
        duration: const Duration(milliseconds: 60),
        child: Clay.circle(
          size: widget.size,
          depth: widget.size * 0.11,
          inset: pressed,
          color: widget.color,
          child: Center(child: widget.child),
        ),
      ),
    );
  }
}
