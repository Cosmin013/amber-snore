import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android foreground service that keeps a night recording alive while the
/// screen is locked or the app is in the background. It shows an ongoing
/// "Listening for snoring" notification and holds a partial wake lock.
///
/// Does nothing on other platforms.
class NightService {
  NightService._();

  static const _channel = MethodChannel('amber/night_service');

  static bool get _supported => !kIsWeb && Platform.isAndroid;

  /// Must be called while the app is in the foreground.
  static Future<void> start() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('start');
    } catch (e) {
      // Recording still works while the app stays open.
      debugPrint('Night service failed to start: $e');
    }
  }

  static Future<void> stop() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (e) {
      debugPrint('Night service failed to stop: $e');
    }
  }
}
