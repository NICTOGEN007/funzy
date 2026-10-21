import 'package:flutter/material.dart';

import '../audio/sfx.dart';

/// Squishes its child while a finger is down and springs it back on release.
/// A real tap (the finger stayed put) also plays [sound]. It only listens to
/// raw pointers, so the button inside still gets its own tap, and a drag that
/// turns into a scroll lets go of the squish without a click.
class Bounce extends StatefulWidget {
  const Bounce({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = 0.94,
    this.sound = Sfx.tap,
  });

  final Widget child;

  /// False for a disabled button: no squish and no sound.
  final bool enabled;

  /// How small the child gets while pressed.
  final double scale;

  /// Null for none.
  final Sfx? sound;

  @override
  State<Bounce> createState() => _BounceState();
}

class _BounceState extends State<Bounce> {
  /// Further than this and the finger is dragging, not tapping.
  static const _slop = 18.0;

  bool _down = false;
  Offset _from = Offset.zero;

  void _press(PointerDownEvent e) {
    if (!widget.enabled) return;
    _from = e.position;
    setState(() => _down = true);
  }

  void _move(PointerMoveEvent e) {
    if (_down && (e.position - _from).distance > _slop) {
      setState(() => _down = false);
    }
  }

  void _release(PointerUpEvent e) {
    if (!_down) return;
    setState(() => _down = false);
    final sound = widget.sound;
    if (sound != null && (e.position - _from).distance <= _slop) {
      SfxService.instance.play(sound, volume: 0.7);
    }
  }

  void _cancel(PointerCancelEvent e) {
    if (_down) setState(() => _down = false);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _press,
      onPointerMove: _move,
      onPointerUp: _release,
      onPointerCancel: _cancel,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 90 : 420),
        curve: _down ? Curves.easeOut : Curves.elasticOut,
        child: widget.child,
      ),
    );
  }
}
