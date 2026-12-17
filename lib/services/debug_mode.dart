import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Hidden debug mode (tap the logo on Home 7 times). While it's on, each
/// night also records all of its audio plus a loudness log, for checking
/// what the snore detector heard.
abstract final class DebugMode {
  static final enabled = ValueNotifier<bool>(false);

  static Future<File> _flagFile() async =>
      File('${(await getApplicationDocumentsDirectory()).path}/debug_mode');

  /// Reads the saved setting. Call once at startup.
  static Future<void> load() async {
    try {
      enabled.value = await (await _flagFile()).exists();
    } catch (_) {
      enabled.value = false;
    }
  }

  static Future<void> set(bool on) async {
    enabled.value = on;
    final f = await _flagFile();
    if (on) {
      await f.writeAsString('on');
    } else if (await f.exists()) {
      await f.delete();
    }
  }

  /// Folder for one night's debug data. On Android it's in the app's
  /// external files folder, so it can be copied off with
  /// `adb pull /sdcard/Android/data/<app id>/files/debug`.
  static Future<Directory> nightDir(String sessionId) async {
    Directory? base;
    if (Platform.isAndroid) base = await getExternalStorageDirectory();
    base ??= await getApplicationDocumentsDirectory();
    return Directory('${base.path}/debug/$sessionId');
  }
}
