import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snoring_app/audio/snore_detector.dart';

const sr = 16000;

Int16List synth(double seconds, double Function(double t) signal) {
  final rng = Random(42);
  final n = (seconds * sr).round();
  final out = Int16List(n);
  for (var i = 0; i < n; i++) {
    final t = i / sr;
    final v = signal(t) + (rng.nextDouble() * 2 - 1) * 0.003;
    out[i] = (v.clamp(-1.0, 1.0) * 32767).round();
  }
  return out;
}

bool inBurst(double t, double start, double period, double len) =>
    t >= start && (t - start) % period < len;

double snoreTone(double t) =>
    0.25 *
    (sin(2 * pi * 110 * t) +
        0.6 * sin(2 * pi * 220 * t) +
        0.3 * sin(2 * pi * 330 * t)) /
    1.9;

double speechTone(double t) =>
    0.15 * (sin(2 * pi * 1800 * t) + sin(2 * pi * 2600 * t)) / 2;

List<DetectedEvent> run(Int16List audio) {
  final found = <DetectedEvent>[];
  final d = SnoreDetector(onSnore: found.add);
  // Feed in uneven chunks like a real microphone stream.
  for (var i = 0; i < audio.length; i += 1234) {
    d.addSamples(Int16List.sublistView(audio, i, min(i + 1234, audio.length)));
  }
  d.flush();
  return found;
}

void main() {
  test('detects low-pitched snoring', () {
    final audio = synth(40, (t) => inBurst(t, 5, 4, 1.2) ? snoreTone(t) : 0);
    final found = run(audio);
    expect(found.length, greaterThanOrEqualTo(7));
    for (final e in found) {
      expect(e.durationSec, closeTo(1.2, 0.3));
    }
  });

  test('reports the longest snore within maxReportDelaySec of its start', () {
    final d = SnoreDetector();
    // Just short of the longest sound still reported.
    final len = d.config.maxEventSec - 0.05;
    final audio = synth(20, (t) => inBurst(t, 6, 100, len) ? snoreTone(t) : 0);
    double? reportedAtSec;
    d.onSnore = (_) => reportedAtSec ??= d.elapsedSec;
    for (var i = 0; i < audio.length; i += 1234) {
      d.addSamples(
          Int16List.sublistView(audio, i, min(i + 1234, audio.length)));
    }
    expect(reportedAtSec, isNotNull);
    expect(reportedAtSec! - 6, lessThanOrEqualTo(d.maxReportDelaySec));
    expect(reportedAtSec! - 6, greaterThan(d.maxReportDelaySec - 0.3));
  });

  test('ignores high-pitched sounds', () {
    final audio = synth(40, (t) => inBurst(t, 5, 4, 1.2) ? speechTone(t) : 0);
    expect(run(audio), isEmpty);
  });

  test('reports a single low-pitched sound, for YAMNet to judge', () {
    final audio = synth(20, (t) => inBurst(t, 6, 100, 1.0) ? snoreTone(t) : 0);
    final found = run(audio);
    expect(found, hasLength(1));
    expect(found.single.startSec, closeTo(6, 0.1));
  });

  test('reports irregularly spaced snores too', () {
    final starts = [5.0, 7.0, 16.0, 19.0, 33.0];
    final audio = synth(
        40, (t) => starts.any((s) => t >= s && t < s + 1) ? snoreTone(t) : 0);
    expect([for (final e in run(audio)) e.startSec.roundToDouble()], starts);
  });

  test('ignores long continuous noise', () {
    final audio = synth(30, (t) => t > 5 ? snoreTone(t) : 0);
    expect(run(audio), isEmpty);
  });

  test('stays quiet on background noise only', () {
    expect(run(synth(30, (_) => 0)), isEmpty);
  });

  test('a snore with a short dip in the middle stays one sound', () {
    // 0.6 s on, 0.3 s dip, 0.6 s on, every 4 s.
    final audio = synth(
        40,
        (t) => inBurst(t, 5, 4, 0.6) || inBurst(t, 5.9, 4, 0.6)
            ? snoreTone(t)
            : 0);
    final found = run(audio);
    expect(found.length, greaterThanOrEqualTo(7));
    for (final e in found) {
      expect(e.durationSec, closeTo(1.5, 0.3));
    }
  });

  test('reports both sounds when a faint breath comes just before a snore', () {
    // Faint 0.4 s breath, then 0.8 s later a loud 1.2 s snore, every 4 s.
    final audio = synth(
        40,
        (t) => inBurst(t, 5, 4, 0.4)
            ? 0.15 * snoreTone(t)
            : inBurst(t, 6.2, 4, 1.2)
                ? snoreTone(t)
                : 0);
    // Breaths at 5, 9, … 37 s and snores at 6.2, 10.2, … 38.2 s: YAMNet
    // judges each one.
    final starts = [for (final e in run(audio)) e.startSec];
    expect(starts, hasLength(18));
    for (var i = 0; i < 9; i++) {
      expect(starts[2 * i], closeTo(5 + 4 * i, 0.1));
      expect(starts[2 * i + 1], closeTo(6.2 + 4 * i, 0.1));
    }
  });

  group('baseline', () {
    /// Background level after feeding [audio], in dBFS.
    double floorAfter(Int16List audio) {
      final d = SnoreDetector();
      d.addSamples(audio);
      return d.noiseFloorDb!;
    }

    test('is not raised by minutes of snoring', () {
      final quiet = floorAfter(synth(180, (_) => 0));
      final snoring = floorAfter(
          synth(180, (t) => inBurst(t, 5, 4, 1.2) ? snoreTone(t) : 0));
      expect(snoring, closeTo(quiet, 1));
    });

    test('follows the room getting louder, then quieter', () {
      // Steady noise about 20 dB above the synth's hiss, e.g. a fan.
      final rng = Random(7);
      double fan(double t) => (rng.nextDouble() * 2 - 1) * 0.03;

      final quiet = floorAfter(synth(60, (_) => 0));
      final loud = floorAfter(synth(90, fan));
      expect(loud - quiet, greaterThan(15));

      final up = floorAfter(synth(150, (t) => t > 30 ? fan(t) : 0));
      expect(up, closeTo(loud, 2));

      final down = floorAfter(synth(150, (t) => t < 60 ? fan(t) : 0));
      expect(down, closeTo(quiet, 2));
    });

    test('gate is the baseline plus the margin', () {
      final d = SnoreDetector(config: const DetectorConfig(marginDb: 8));
      expect(d.gateDb, isNull);
      d.addSamples(synth(5, (_) => 0));
      expect(d.gateDb, d.noiseFloorDb! + 8);
    });
  });

  test('says why sounds were rejected', () {
    final reasons = <RejectReason>{};
    final d = SnoreDetector(onRejected: (_, r) => reasons.add(r));
    d.addSamples(synth(40, (t) => inBurst(t, 5, 4, 1.2) ? speechTone(t) : 0));
    d.flush();
    expect(reasons, {RejectReason.notLowPitched});
  });
}
