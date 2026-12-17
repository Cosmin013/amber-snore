// Runs real recordings through the same snore pipeline the app uses and
// prints where snores get lost. Put audio files (any format ffmpeg reads) in
// test/recordings/ and run:
//
//   flutter test test/recordings_test.dart
//
// Skipped when the folder is empty, so normal test runs aren't affected.
//
// "Snoring" here is judged by YAMNet scanning the whole file, which is a
// stand-in for a human listener: good for spotting misses, not perfect.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snoring_app/audio/snore_check.dart';
import 'package:snoring_app/audio/snore_detector.dart';
import 'package:snoring_app/audio/yamnet_classifier.dart';
import 'package:snoring_app/models/sleep_session.dart';

const sr = YamnetClassifier.sampleRate;

const dir = 'test/recordings';

/// YAMNet score above which a stretch of the file counts as snoring.
const refScore = 0.3;

/// Decodes any audio file to 16 kHz mono PCM16 with ffmpeg.
Future<Int16List> decode(File f) async {
  final r = await Process.run(
    'ffmpeg',
    ['-v', 'error', '-i', f.path, '-ac', '1', '-ar', '$sr', '-f', 's16le', '-'],
    stdoutEncoding: null,
  );
  if (r.exitCode != 0) throw 'ffmpeg failed on ${f.path}: ${r.stderr}';
  final bytes = Uint8List.fromList(r.stdout as List<int>);
  return bytes.buffer.asInt16List(0, bytes.length ~/ 2);
}

Int16List slice(Int16List a, (int, int) range) {
  final (from, to) = range;
  return Int16List.sublistView(
      a, from.clamp(0, a.length), to.clamp(0, a.length));
}

String t(double sec) {
  final m = sec ~/ 60, s = sec - m * 60;
  return '$m:${s.toStringAsFixed(1).padLeft(4, '0')}';
}

class Run {
  final confirmed = <DetectedEvent>[];
  final rejected = <(DetectedEvent, RejectReason)>[];

  /// Per-frame dB above the noise floor.
  final aboveFloor = <double>[];
}

Run detect(Int16List audio, Sensitivity s) {
  final run = Run();
  final d = SnoreDetector(
    config: DetectorConfig(sampleRate: sr, marginDb: s.marginDb),
    onSnore: run.confirmed.add,
    onRejected: (e, r) => run.rejected.add((e, r)),
    onFrame: (db, floor) => run.aboveFloor.add(db - floor),
  );
  for (var i = 0; i < audio.length; i += 1600) {
    d.addSamples(
        Int16List.sublistView(audio, i, math.min(i + 1600, audio.length)));
  }
  d.flush();
  return run;
}

void main() {
  final files = [
    for (final d in [Directory(dir)].where((d) => d.existsSync()))
      ...d.listSync().whereType<File>().where((f) =>
          !f.path.endsWith('.md') && !f.path.split('/').last.startsWith('.')),
  ]..sort((a, b) => a.path.compareTo(b.path));

  test('recordings report', () async {
    final yamnet =
        await YamnetClassifier.loadFile('assets/models/yamnet.tflite');
    addTearDown(yamnet.close);

    for (final f in files) {
      final audio = await decode(f);
      final secs = audio.length / sr;
      final out = StringBuffer()
        ..writeln('\n=== ${f.path.split('/').last}  (${t(secs)})');

      // Reference: YAMNet over the whole file in half-overlapping windows.
      const hop = YamnetClassifier.windowSamples ~/ 2;
      final ref = <(double, double)>[]; // (start sec, score)
      for (var i = 0;
          i + YamnetClassifier.windowSamples <= audio.length;
          i += hop) {
        final w =
            Int16List.sublistView(audio, i, i + YamnetClassifier.windowSamples);
        ref.add((i / sr, await yamnet.snoringScore(w)));
      }
      final snoringWin = ref.where((r) => r.$2 >= refScore).toList();
      out.writeln('YAMNet hears snoring in ${snoringWin.length}/${ref.length} '
          'windows (score ≥ $refScore)');

      for (final s in const [
        Sensitivity(14),
        Sensitivity.standard,
        Sensitivity(7),
      ]) {
        final run = detect(audio, s);
        var kept = 0, keptTight = 0;
        final keptEvents = <DetectedEvent>[];
        final lowScores = <String>[];
        for (final e in run.confirmed) {
          final score = await yamnet.snoringScore(
              slice(audio, yamnetRange(e.startSec, e.durationSec)));
          final tight = await yamnet.snoringScore(slice(
              audio, yamnetRange(e.startSec, e.durationSec, context: false)));
          if (tight >= s.minSnoringScore) keptTight++;
          if (score >= s.minSnoringScore) {
            kept++;
            keptEvents.add(e);
          } else if (lowScores.length < 6) {
            lowScores.add('${t(e.startSec)} ${score.toStringAsFixed(2)}');
          }
        }
        final reasons = <RejectReason, int>{};
        for (final (_, r) in run.rejected) {
          reasons[r] = (reasons[r] ?? 0) + 1;
        }

        // Recall: snoring windows that overlap a counted snore.
        bool overlaps(double start, Iterable<DetectedEvent> evs) =>
            evs.any((e) =>
                e.startSec < start + 0.975 + 0.5 &&
                e.startSec + e.durationSec > start - 0.5);
        final hit = snoringWin.where((w) => overlaps(w.$1, keptEvents)).length;

        // Why were the others missed?
        final why = <String, int>{};
        for (final w in snoringWin) {
          if (overlaps(w.$1, keptEvents)) continue;
          String reason;
          if (overlaps(w.$1, run.confirmed)) {
            reason = 'YAMNet score below ${s.minSnoringScore}';
          } else {
            final rej = run.rejected
                .where((r) => overlaps(w.$1, [r.$1]))
                .map((r) => r.$2.label)
                .toSet();
            if (rej.isNotEmpty) {
              reason = rej.join(' / ');
            } else {
              final f0 = (w.$1 * sr / 512).floor();
              final f1 = math.min(
                  run.aboveFloor.length, ((w.$1 + 0.975) * sr / 512).ceil());
              final peak = f0 < f1
                  ? run.aboveFloor.sublist(f0, f1).reduce(math.max)
                  : 0.0;
              reason = peak >= s.marginDb
                  ? 'loud enough but no sound detected'
                  : 'too quiet (< ${s.marginDb.toStringAsFixed(0)} dB above room)';
            }
          }
          why[reason] = (why[reason] ?? 0) + 1;
        }

        out
          ..writeln(
              '-- ${s.marginDb.toStringAsFixed(0)} dB margin: rhythm-confirmed ${run.confirmed.length}, '
              'counted $kept (with old tight window: $keptTight)')
          ..writeln(
              '   rejected by rules: ${reasons.entries.map((e) => '${e.key.label} ${e.value}').join(', ')}')
          ..writeln('   snoring windows covered: $hit/${snoringWin.length}');
        for (final e in why.entries) {
          out.writeln('   missed ${e.value}: ${e.key}');
        }
        if (lowScores.isNotEmpty) {
          out.writeln('   low YAMNet scores: ${lowScores.join(', ')}');
        }
      }

      // A few sample sounds the rules found, for eyeballing.
      final run = detect(audio, Sensitivity.standard);
      final all = [
        for (final e in run.confirmed) (e, 'confirmed'),
        for (final (e, r) in run.rejected) (e, r.label),
      ]..sort((a, b) => a.$1.startSec.compareTo(b.$1.startSec));
      out.writeln(
          '   first sounds (10 dB margin): ${all.take(12).map((x) => '${t(x.$1.startSec)} '
              '${x.$1.durationSec.toStringAsFixed(1)}s '
              '+${x.$1.loudnessAboveFloor.toStringAsFixed(0)}dB '
              'low${(x.$1.lowBandRatio * 100).round()}% ${x.$2}').join('; ')}');
      // ignore: avoid_print
      print(out);
    }
  },
      skip: files.isEmpty ? 'No recordings in $dir' : false,
      timeout: const Timeout(Duration(minutes: 30)));
}
