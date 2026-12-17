import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Timestamped, append-only text log for one night (see
/// `SessionStore.recordingLog`), so what happened to the microphone can be
/// checked the next morning. Lines are also printed to the debug console.
///
/// Writing is best effort: a failed write is printed, never thrown, so the
/// log can't stop a night.
class RecordingLog {
  RecordingLog(this.file);

  final File file;
  Future<void> _queue = Future.value();

  void add(String message) {
    final line = '${_stamp(DateTime.now())}  $message\n';
    debugPrint('[recording] $message');
    // One write at a time, in order.
    _queue = _queue.then((_) async {
      try {
        await file.parent.create(recursive: true);
        await file.writeAsString(line, mode: FileMode.append, flush: true);
      } catch (e) {
        debugPrint('Could not write recording log: $e');
      }
    });
  }

  /// Completes once every line added so far is on disk.
  Future<void> close() => _queue;

  /// The log's lines, or none if there is no log.
  static Future<List<String>> read(File file) async {
    try {
      if (!await file.exists()) return const [];
      return (await file.readAsLines()).where((l) => l.isNotEmpty).toList();
    } catch (e) {
      debugPrint('Could not read recording log: $e');
      return const [];
    }
  }

  static String _stamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    final ms = t.millisecond.toString().padLeft(3, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.$ms';
  }
}
