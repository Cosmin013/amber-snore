import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:material_ui/material_ui.dart';

import 'audio/yamnet_classifier.dart';
import 'screens/app_shell.dart';
import 'services/debug_mode.dart';
import 'theme.dart';

void main() {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  // Keep the native splash up only while the YAMNet model loads (at most a
  // few seconds), then go straight to Home.
  FlutterNativeSplash.preserve(widgetsBinding: binding);
  YamnetClassifier.shared()
      .timeout(const Duration(seconds: 4), onTimeout: () => null)
      .whenComplete(FlutterNativeSplash.remove);
  DebugMode.load();
  // Dark app: light status bar icons over a see-through system bar.
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  // Store billing (tips) starts only when the Support page opens, so the
  // app doesn't contact the store otherwise.
  runApp(const SnoreApp());
}

class SnoreApp extends StatelessWidget {
  const SnoreApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Amber',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: buildTheme(),
      darkTheme: buildTheme(),
      home: const AppShell(),
    );
  }
}
