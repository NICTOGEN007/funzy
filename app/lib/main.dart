import 'package:flutter/material.dart';

import 'audio/sfx.dart';
import 'lobby/home_screen.dart';
import 'settings/app_settings.dart';
import 'ui/phone_frame.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettings.instance.load(); // sound level, vibration and the rest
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
