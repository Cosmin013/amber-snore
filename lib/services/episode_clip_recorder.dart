import 'dart:async';
import 'dart:math' as math;

import '../audio/ring_buffer.dart';
import '../audio/wav_file_writer.dart';
import '../models/sleep_session.dart';

/// Saves one clip per snoring episode of a night.
///
/// A clip opens with an episode's first confirmed snore, grows with each
/// snore that follows within [SleepSession.episodeGapSec]
/// ([SleepSession.sameEpisode], the rule the night's episodes use too), and
/// is closed once no snore can still join it. So the night has one clip per
/// episode.
///
/// Audio is read from [audio] (which must hold at least [audioNeededSec])
/// and written to [clipsDir] as it arrives. This object is the only one
/// that changes the open clip; the night gets its latest state through
/// [SleepSession.putClip].
class EpisodeClipRecorder {
  EpisodeClipRecorder({
    required this.session,
    required this.audio,
    required this.clipsDir,
    required this.sampleRate,
    required this.maxReportDelaySec,
    this.log,
  });

  /// Audio kept in a clip before an episode's first snore and after its last.
  static const padSec = 1.0;

  /// Audio [audio] must hold: enough to carry an open clip across the
  /// longest gap between two snores of an episode, plus the time it takes
  /// for a snore to be reported and checked.
  static final audioNeededSec = SleepSession.episodeGapSec + 20;

  final SleepSession session;
  final RingBuffer audio;
  final String clipsDir;
  final int sampleRate;

  /// The longest a snore can take, from its start, to reach [addSnore]
  /// before its check (see [onAudio]).
  final double maxReportDelaySec;
  final void Function(String message)? log;

  _OpenClip? _open;
  final Set<Future<void>> _writes = {};

  /// Episodes (and so clips) started this night.
  int episodeCount = 0;

  /// A confirmed snore from [startSec] to [endSec] (seconds since the night
  /// started): stretches the open clip over it, or, when it starts a new
  /// episode, closes that clip and opens the next.
  void addSnore(double startSec, double endSec) {
    var open = _open;
    if (open != null &&
        !SleepSession.sameEpisode(open.lastSnoreEndSec, startSec)) {
      _close();
      open = null;
    }
    open ??= _start(startSec);
    open.lastSnoreEndSec = math.max(open.lastSnoreEndSec, endSec);
    open.targetTo =
        math.max(open.targetTo, ((endSec + padSec) * sampleRate).ceil());
    _write(open);
  }

  /// Call after new audio is added to [audio]. Writes the open clip's audio,
  /// and closes the clip once no snore can still join its episode: the gap
  /// has passed, any sound that started within it has been reported, and
  /// (unless [checksPending]) every reported sound has been checked.
  void onAudio({required bool checksPending}) {
    final open = _open;
    if (open == null) return;
    _write(open);
    final nowSec = audio.total / sampleRate;
    if (!checksPending &&
        open.writtenTo >= open.targetTo &&
        nowSec - open.lastSnoreEndSec >
            SleepSession.episodeGapSec + maxReportDelaySec) {
      _close();
    }
  }

  /// Writes what the open clip has so far to disk, so it stays playable if
  /// the app is killed.
  void flush() => _open?.writer.flush().ignore();

  /// Closes the open clip with the audio available now (an episode still
  /// going on when the night ends), and waits for every clip to be written.
  Future<void> finish() async {
    _close();
    await Future.wait([..._writes]);
  }

  _OpenClip _start(double startSec) {
    episodeCount++;
    final from =
        math.max(audio.oldest, ((startSec - padSec) * sampleRate).floor());
    // Named by start time: episodes never overlap, so names are unique.
    final fileName = '${session.id}_${(from * 1000 / sampleRate).round()}.wav';
    final open = _open = _OpenClip(
      fileName: fileName,
      writer: WavFileWriter('$clipsDir/$fileName', sampleRate),
      from: from,
      lastSnoreEndSec: startSec,
    );
    session.putClip(open.clip(sampleRate));
    return open;
  }

  /// Appends the open clip's audio held in [audio] up to its target.
  void _write(_OpenClip open) {
    final to = math.min(open.targetTo, audio.total);
    if (to <= open.writtenTo) return;
    open.writer.add(audio.range(open.writtenTo, to));
    open.writtenTo = to;
    session.putClip(open.clip(sampleRate));
  }

  void _close() {
    final open = _open;
    if (open == null) return;
    _open = null;
    _write(open);
    final write = () async {
      final clip = open.clip(sampleRate);
      try {
        await open.writer.close();
        log?.call('Episode clip saved: ${clip.fileName} '
            '(${clip.durationSec.toStringAsFixed(0)} s)');
      } catch (e) {
        session.removeClip(clip.fileName);
        log?.call('Could not save clip ${clip.fileName}: $e');
      }
    }();
    _writes.add(write);
    unawaited(write.whenComplete(() => _writes.remove(write)));
  }
}

/// The clip of the episode in progress.
class _OpenClip {
  _OpenClip({
    required this.fileName,
    required this.writer,
    required this.from,
    required this.lastSnoreEndSec,
  })  : writtenTo = from,
        targetTo = from;

  final String fileName;
  final WavFileWriter writer;

  /// Absolute sample positions: where the clip starts, how far it has been
  /// written, and how far it should go (just past the latest snore).
  final int from;
  int writtenTo;
  int targetTo;

  /// End of the episode's latest snore, in seconds since the night started.
  double lastSnoreEndSec;

  SnoreClip clip(int sampleRate) => SnoreClip(
        fileName: fileName,
        offsetSec: from / sampleRate,
        durationSec: (writtenTo - from) / sampleRate,
      );
}
