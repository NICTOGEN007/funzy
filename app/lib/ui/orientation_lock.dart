import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keeps a phone or tablet sideways while it is on screen, then lets it turn
/// freely again. Does nothing on desktop, where there is no rotation to lock.
class LandscapeLock extends StatefulWidget {
  const LandscapeLock({super.key, required this.child});

  final Widget child;

  @override
  State<LandscapeLock> createState() => _LandscapeLockState();
}

class _LandscapeLockState extends State<LandscapeLock> {
  static bool get _mobile =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    if (_mobile) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
  }

  @override
  void dispose() {
    // An empty list hands rotation back to the system.
    if (_mobile) SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
