import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../models/sleep_session.dart';
import 'session_store.dart';

/// Plays one snore clip (or one debug recording) at a time; tapping the
/// playing clip stops it.
class ClipPlayer extends ChangeNotifier {
  ClipPlayer() {
    _stateSub = _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        _player.stop();
        _set(null);
      }
    });
  }

  final _player = AudioPlayer();
  StreamSubscription<PlayerState>? _stateSub;
  bool _disposed = false;

  /// File name of the clip playing now, or path of a file started with
  /// [playFrom], if any.
  String? playing;

  /// Playback position, while something is playing.
  Stream<Duration> get position => _player.positionStream;

  bool isPlaying(SnoreClip clip) => playing == clip.fileName;

  /// Starts [clip], or stops it if it is already playing.
  /// Throws if the file can't be played.
  Future<void> toggle(SnoreClip clip) async {
    if (isPlaying(clip)) {
      await stop();
      return;
    }
    await _player.stop();
    await _player.setFilePath(await SessionStore.instance.clipPath(clip));
    _set(clip.fileName);
    unawaited(_player.play());
  }

  /// Plays the audio file at [path] from [at], replacing what was playing.
  /// Throws if the file can't be played.
  Future<void> playFrom(String path, Duration at) async {
    await _player.stop();
    await _player.setFilePath(path, initialPosition: at);
    _set(path);
    unawaited(_player.play());
  }

  Future<void> stop() async {
    await _player.stop();
    _set(null);
  }

  void _set(String? v) {
    if (_disposed || playing == v) return;
    playing = v;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stateSub?.cancel();
    _player.dispose();
    super.dispose();
  }
}
