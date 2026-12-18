import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../models/sleep_session.dart';
import 'session_store.dart';

/// What [ClipPlayer] has loaded: a clip's file name (or the path of a file
/// started with [ClipPlayer.playFrom]), and whether it is paused.
typedef Loaded = ({String id, bool paused});

/// Plays one snore clip (or one debug recording) at a time. Tapping the
/// playing clip pauses it, and tapping it again resumes where it left off.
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

  /// What is loaded now, playing or paused; null when nothing is.
  Loaded? get loaded => _loaded;
  Loaded? _loaded;

  /// Playback position, while something is playing.
  Stream<Duration> get position => _player.positionStream;

  /// Whether [clip] is playing right now (not paused).
  bool isPlaying(SnoreClip clip) =>
      _loaded == (id: clip.fileName, paused: false);

  /// Whether [clip] is the one loaded, playing or paused.
  bool isCurrent(SnoreClip clip) => _loaded?.id == clip.fileName;

  /// Starts [clip], pauses it if it is playing, or resumes it if paused.
  /// Throws if the file can't be played.
  Future<void> toggle(SnoreClip clip) async {
    final id = clip.fileName;
    switch (_loaded) {
      case (id: final current, paused: true) when current == id:
        _set((id: id, paused: false));
        unawaited(_player.play());
      case (id: final current, paused: false) when current == id:
        await _player.pause();
        _set((id: id, paused: true));
      default:
        await _player.stop();
        await _player.setFilePath(await SessionStore.instance.clipPath(clip));
        _set((id: id, paused: false));
        unawaited(_player.play());
    }
  }

  /// Plays the audio file at [path] from [at], replacing what was playing.
  /// Throws if the file can't be played.
  Future<void> playFrom(String path, Duration at) async {
    await _player.stop();
    await _player.setFilePath(path, initialPosition: at);
    _set((id: path, paused: false));
    unawaited(_player.play());
  }

  Future<void> stop() async {
    await _player.stop();
    _set(null);
  }

  void _set(Loaded? v) {
    if (_disposed || _loaded == v) return;
    _loaded = v;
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
