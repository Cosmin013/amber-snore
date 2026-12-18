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

  /// The night being recorded right now, if any. [loadAll] leaves it out,
  /// so its clips can't be played, removed or deleted while the recorder is
  /// still writing them. It shows up once the night is stopped.
  String? recordingId;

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
          final s = SleepSession.fromJson(json);
          if (s.id != recordingId) out.add(s);
        } catch (_) {
          // Skip unreadable files.
        }
      }
    }
    out.sort((a, b) => b.start.compareTo(a.start));
    return out;
  }

  Future<void> save(SleepSession s) async {
    await _write(s);
    changes.value++;
  }

  Future<void> _write(SleepSession s) async {
    final d = await _dir('sessions');
    final file = File('${d.path}/${s.id}.json');
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(s.toJson()));
    await tmp.rename(file.path);
  }

  Future<void> _deleteAudio(SnoreClip clip) async {
    final f = File(await clipPath(clip));
    if (await f.exists()) await f.delete();
  }

  /// Marks [clip] as not snoring, or clears the mark, and saves the night.
  /// The recording is kept either way.
  Future<void> setNotSnore(SleepSession s, SnoreClip clip, bool notSnore) =>
      save(s..putClip(clip.withNotSnore(notSnore)));

  /// Removes [clip] from the night, saves it, and deletes the clip's audio.
  Future<void> deleteClip(SleepSession s, SnoreClip clip) async {
    s.removeClip(clip.fileName);
    await save(s);
    await _deleteAudio(clip);
  }

  /// Deletes every clip of [nights] and its audio. The nights and their
  /// stats stay, as when clips are deleted one by one.
  Future<void> deleteAllClips(List<SleepSession> nights) async {
    for (final s in nights) {
      final clips = [...s.clips];
      if (clips.isEmpty) continue;
      for (final c in clips) {
        s.removeClip(c.fileName);
      }
      await _write(s);
      await Future.wait(clips.map(_deleteAudio));
    }
    changes.value++;
  }

  Future<void> delete(SleepSession s) async {
    final d = await _dir('sessions');
    final file = File('${d.path}/${s.id}.json');
    if (await file.exists()) await file.delete();
    await Future.wait(s.clips.map(_deleteAudio));
    final debug = await debugDir(s.id);
    if (await debug.exists()) await debug.delete(recursive: true);
    final log = await recordingLog(s.id);
    if (await log.exists()) await log.delete();
    changes.value++;
  }
}
