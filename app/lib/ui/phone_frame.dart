import 'package:flutter/widgets.dart';

import 'theme.dart';

/// Widest the app gets on a tall window, so a phone layout isn't stretched
/// across a desktop or tablet.
const phoneMaxWidth = 560.0;

/// Windows shorter than this are a phone held sideways (or a tiny window):
/// every pixel of width is wanted there, for landscape games.
const phoneLandscapeHeight = 500.0;

/// Keeps the phone layout in the middle of wide, tall windows, but not on a
/// short, wide screen: a landscape phone would otherwise get a 560 px strip
/// and a postage-stamp game.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final cap = height < phoneLandscapeHeight ? double.infinity : phoneMaxWidth;
    return ColoredBox(
      color: FunzyColors.bg,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: cap),
          child: child,
        ),
      ),
    );
  }
}
