import 'package:flutter/material.dart';

import 'audio/sfx.dart';
import 'lobby/home_screen.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SfxService.instance.warmUp(); // load sounds in the background
  runApp(const FunzyApp());
}

class FunzyApp extends StatelessWidget {
  const FunzyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Funzy',
      debugShowCheckedModeBanner: false,
      theme: funzyTheme(),
      // Keep the phone layout on wide desktop windows instead of stretching it.
      builder: (context, child) => ColoredBox(
        color: FunzyColors.bg,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: child,
          ),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
