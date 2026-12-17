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
  test('detects rhythmic low-pitched snoring', () {
    final audio = synth(40, (t) => inBurst(t, 5, 4, 1.2) ? snoreTone(t) : 0);
    final found = run(audio);
    expect(found.length, greaterThanOrEqualTo(7));
    for (final e in found) {
      expect(e.durationSec, closeTo(1.2, 0.3));
    }
  });

  test('ignores high-pitched sounds even when rhythmic', () {
    final audio = synth(40, (t) => inBurst(t, 5, 4, 1.2) ? speechTone(t) : 0);
    expect(run(audio), isEmpty);
  });

  test('ignores a single low-pitched sound', () {
    final audio = synth(20, (t) => inBurst(t, 6, 100, 1.0) ? snoreTone(t) : 0);
    expect(run(audio), isEmpty);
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

  test('keeps the loud snore when a faint breath comes just before it', () {
    // Faint 0.4 s breath, then 0.8 s later a loud 1.2 s snore, every 4 s.
    final audio = synth(
        40,
        (t) => inBurst(t, 5, 4, 0.4)
            ? 0.15 * snoreTone(t)
            : inBurst(t, 6.2, 4, 1.2)
                ? snoreTone(t)
                : 0);
    // Loud snores start at 6.2, 10.2, … 38.2 s: 9 of them. YAMNet later
    // decides about the faint breaths, so they may be reported too.
    final loud = run(audio).where((e) {
      final phase = (e.startSec - 6.2) / 4;
      return (phase - phase.round()).abs() * 4 < 0.1;
    }).length;
    expect(loud, greaterThanOrEqualTo(8));
  });

  test('says why sounds were rejected', () {
    final reasons = <RejectReason>{};
    final d = SnoreDetector(onRejected: (_, r) => reasons.add(r));
    d.addSamples(synth(40, (t) => inBurst(t, 5, 4, 1.2) ? speechTone(t) : 0));
    d.flush();
    expect(reasons, {RejectReason.notLowPitched});
  });
}
