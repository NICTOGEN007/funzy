import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keeps a phone or tablet sideways while [locked], then stands it back up
/// (portrait) once [locked] turns false, and lets it turn freely again when
/// it leaves the screen. Does nothing on desktop, where there is no rotation
/// to lock.
class LandscapeLock extends StatefulWidget {
  const LandscapeLock({
    super.key,
    required this.child,
    this.locked = true,
    this.releaseDelay = const Duration(milliseconds: 1800),
  });

  final Widget child;

  /// True while the game is being played.
  final bool locked;

  /// How long to wait before turning upright once the game ends, so the final
  /// knock-out or celebration isn't cut off by the screen spinning.
  final Duration releaseDelay;

  @override
  State<LandscapeLock> createState() => _LandscapeLockState();
}

class _LandscapeLockState extends State<LandscapeLock> {
  static bool get _mobile =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  Timer? _release;

  void _sideways() => SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  void _upright() => SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  @override
  void initState() {
    super.initState();
    if (_mobile) widget.locked ? _sideways() : _upright();
  }

  @override
  void didUpdateWidget(LandscapeLock old) {
    super.didUpdateWidget(old);
    if (!_mobile || widget.locked == old.locked) return;
    _release?.cancel();
    if (widget.locked) {
      _sideways(); // a rematch
    } else {
      _release = Timer(widget.releaseDelay, _upright);
    }
  }

  @override
  void dispose() {
    _release?.cancel();
    // An empty list hands rotation back to the system.
    if (_mobile) SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
