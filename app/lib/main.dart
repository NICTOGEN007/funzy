import 'package:flutter/material.dart';

import 'audio/sfx.dart';
import 'lobby/home_screen.dart';
import 'ui/phone_frame.dart';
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
      builder: (context, child) => PhoneFrame(child: child),
      home: const HomeScreen(),
    );
  }
}
