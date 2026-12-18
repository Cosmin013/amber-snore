import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/sleep_session.dart';

/// Saves nights and snore clips in the app's private storage on the device.
/// Nothing is uploaded anywhere.
class SessionStore {
  SessionStore._();
  static final SessionStore instance = SessionStore._();

  Directory? _root;

  /// Bumped whenever a night is saved or deleted, so lists can refresh.
  final changes = ValueNotifier<int>(0);

  Future<Directory> _dir(String name) async {
    _root ??= await getApplicationDocumentsDirectory();
    final d = Directory('${_root!.path}/$name');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<Directory> clipsDir() => _dir('clips');

  Future<String> clipPath(SnoreClip clip) async =>
      '${(await clipsDir()).path}/${clip.fileName}';

  /// Base folder for files meant to be copied off the phone for checking.
  /// On Android it is the app's external files folder, so it can be read
  /// with `adb pull /sdcard/Android/data/<app id>/files/...`.
  Future<Directory> _shareableBase() async {
    Directory? base;
    if (Platform.isAndroid) base = await getExternalStorageDirectory();
    return base ?? (_root ??= await getApplicationDocumentsDirectory());
  }

  /// Folder for a debug night's full recording and logs (not created here).
  Future<Directory> debugDir(String sessionId) async =>
      Directory('${(await _shareableBase()).path}/debug/$sessionId');

  /// A night's recording log: microphone and audio session events, and
  /// every recorder restart (not created here). Kept for every night.
  Future<File> recordingLog(String sessionId) async =>
      File('${(await _shareableBase()).path}/logs/$sessionId.log');

  Future<List<SleepSession>> loadAll() async {
    final d = await _dir('sessions');
    final out = <SleepSession>[];
    await for (final f in d.list()) {
      if (f is File && f.path.endsWith('.json')) {
        try {
          final json =
              jsonDecode(await f.readAsString()) as Map<String, dynamic>;
          out.add(SleepSession.fromJson(json));
        } catch (_) {
          // Skip unreadable files.
        }
      }
    }
    out.sort((a, b) => b.start.compareTo(a.start));
    return out;
  }

  Future<void> save(SleepSession s) async {
    final d = await _dir('sessions');
    final file = File('${d.path}/${s.id}.json');
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(s.toJson()));
    await tmp.rename(file.path);
    changes.value++;
  }

  /// Removes [clip] from the night and saves it. The audio file is kept until
  /// [purgeClip] is called, so the removal can still be undone.
  Future<int> removeClip(SleepSession s, SnoreClip clip) async {
    final i = s.clips.indexWhere((c) => c.fileName == clip.fileName);
    if (i < 0) return -1;
    s.clips.removeAt(i);
    await save(s);
    return i;
  }

  /// Puts back a clip taken out with [removeClip].
  Future<void> restoreClip(SleepSession s, SnoreClip clip, int index) async {
    s.clips.insert(index.clamp(0, s.clips.length), clip);
    await save(s);
  }

  /// Marks [clip] as not snoring (or, with [notSnore] false, as snoring
  /// again) and saves the night. The clip and its audio are kept.
  /// Returns the updated clip, or null if it is no longer in the night.
  Future<SnoreClip?> setNotSnore(
      SleepSession s, SnoreClip clip, bool notSnore) async {
    final i = s.clips.indexWhere((c) => c.fileName == clip.fileName);
    if (i < 0) return null;
    final updated = s.clips[i] = s.clips[i].withNotSnore(notSnore);
    await save(s);
    return updated;
  }

  /// Deletes a removed clip's audio file.
  Future<void> purgeClip(SnoreClip clip) async {
    final f = File(await clipPath(clip));
    if (await f.exists()) await f.delete();
  }

  Future<void> delete(SleepSession s) async {
    final d = await _dir('sessions');
    final file = File('${d.path}/${s.id}.json');
    if (await file.exists()) await file.delete();
    for (final clip in s.clips) {
      final f = File(await clipPath(clip));
      if (await f.exists()) await f.delete();
    }
    final debug = await debugDir(s.id);
    if (await debug.exists()) await debug.delete(recursive: true);
    final log = await recordingLog(s.id);
    if (await log.exists()) await log.delete();
    changes.value++;
  }
}
