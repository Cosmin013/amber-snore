import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snoring_app/audio/ring_buffer.dart';
import 'package:snoring_app/models/sleep_session.dart';
import 'package:snoring_app/services/episode_clip_recorder.dart';

const sr = 16000;
const pad = EpisodeClipRecorder.padSec;
const maxReportDelaySec = 6.0;

/// A night fed to an [EpisodeClipRecorder] in 0.1 s chunks. Each sample is
/// the second it was recorded in, so a clip's audio shows where it is from.
class Night {
  Night(this.dir)
      : session = SleepSession(
          id: 'n',
          start: DateTime(2026, 12, 15, 23),
          end: DateTime(2026, 12, 16, 7),
          marginDb: 10,
        ),
        audio = RingBuffer((EpisodeClipRecorder.audioNeededSec * sr).ceil());

  final Directory dir;
  final SleepSession session;
  final RingBuffer audio;
  late final clips = EpisodeClipRecorder(
    session: session,
    audio: audio,
    clipsDir: dir.path,
    sampleRate: sr,
    maxReportDelaySec: maxReportDelaySec,
  );

  double get nowSec => audio.total / sr;

  /// Records until [untilSec], confirming each snore at its time in
  /// [confirmAt] (in order), with YAMNet checks pending while [pending].
  void run(
    double untilSec, {
    List<(SnoreEvent, double)> confirmAt = const [],
    bool Function(double nowSec)? pending,
  }) {
    var next = 0;
    while (nowSec < untilSec) {
      final chunk = Int16List(sr ~/ 10);
      for (var i = 0; i < chunk.length; i++) {
        chunk[i] = (audio.total + i) ~/ sr;
      }
      audio.add(chunk);
      while (next < confirmAt.length && confirmAt[next].$2 <= nowSec) {
        final e = confirmAt[next++].$1;
        session.addSnore(e);
        clips.addSnore(e.offsetSec, e.endSec);
      }
      clips.onAudio(checksPending: pending?.call(nowSec) ?? false);
    }
  }

  /// The clip's audio as saved.
  Int16List samplesOf(SnoreClip clip) {
    final bytes = File('${dir.path}/${clip.fileName}').readAsBytesSync();
    return Int16List.sublistView(Uint8List.fromList(bytes.sublist(44)));
  }
}

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('clips'));
  tearDown(() => dir.delete(recursive: true));

  test('saves exactly one clip per episode, covering it', () async {
    for (var seed = 0; seed < 8; seed++) {
      final rng = Random(seed);
      // Snores with gaps both inside and well over the episode gap, each
      // confirmed up to the detector's longest report delay after it
      // started, in order.
      final confirmAt = <(SnoreEvent, double)>[];
      var t = 5.0, lastConfirm = 0.0;
      while (t < 11 * 60) {
        final e =
            SnoreEvent(offsetSec: t, durationSec: 0.3 + rng.nextDouble() * 3.5);
        lastConfirm = max(
            lastConfirm,
            e.offsetSec +
                max(e.durationSec, rng.nextDouble() * maxReportDelaySec));
        confirmAt.add((e, lastConfirm));
        t = e.endSec +
            (rng.nextDouble() < 0.15
                ? SleepSession.episodeGapSec + rng.nextDouble() * 60
                : 1 + rng.nextDouble() * (SleepSession.episodeGapSec - 1));
      }
      final night = Night(dir)..run(12 * 60, confirmAt: confirmAt);
      await night.clips.finish();

      final episodes = night.session.episodes();
      final clips = night.session.clips;
      expect(clips.length, episodes.length, reason: 'seed $seed');
      expect(night.clips.episodeCount, episodes.length, reason: 'seed $seed');
      for (var i = 0; i < clips.length; i++) {
        final clip = clips[i], ep = episodes[i];
        expect(clip.offsetSec, closeTo(max(0.0, ep.start - pad), 1 / sr));
        expect(clip.endSec, closeTo(ep.end + pad, 1 / sr));
        final samples = night.samplesOf(clip);
        expect(samples.length, (clip.durationSec * sr).round());
        expect(samples.first, clip.offsetSec.floor());
        expect(samples.last, (clip.endSec - 1 / sr).floor());
      }
    }
  });

  test('an episode still going on at the end keeps the audio so far', () async {
    final e = const SnoreEvent(offsetSec: 10, durationSec: 2);
    final night = Night(dir)..run(12.5, confirmAt: [(e, 12.4)]);
    await night.clips.finish();
    final clip = night.session.clips.single;
    expect(clip.offsetSec, 9);
    expect(clip.endSec, closeTo(12.5, 1e-9));
    expect(night.samplesOf(clip).length, (3.5 * sr).round());
  });

  test('waits for pending checks before closing an episode', () async {
    final first = const SnoreEvent(offsetSec: 10, durationSec: 1);
    // Starts exactly one episode gap after the first ends, but its check
    // only finishes well past the usual closing time.
    final late = const SnoreEvent(
        offsetSec: 11 + SleepSession.episodeGapSec, durationSec: 1);
    final checkedAt = late.endSec + 20;
    final night = Night(dir)
      ..run(checkedAt + 60,
          confirmAt: [(first, 11.5), (late, checkedAt)],
          pending: (now) => now < checkedAt);
    await night.clips.finish();
    expect(night.session.episodes(), hasLength(1));
    final clip = night.session.clips.single;
    expect(clip.offsetSec, 9);
    expect(clip.endSec, closeTo(late.endSec + pad, 1 / sr));
  });
}
