import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'state/babel_controller.dart';
import 'ui/main_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Color(0xFF14171D),
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
    );
  }
  final controller = BabelAppController();
  await controller.init();
  runApp(BabelFloatApp(controller: controller));
}

class BabelFloatApp extends StatelessWidget {
  const BabelFloatApp({super.key, required this.controller});

  final BabelAppController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BabelFloat',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF38BDF8),
        scaffoldBackgroundColor: const Color(0xFF0E1014),
      ),
      home: MainShell(controller: controller),
    );
  }
}
