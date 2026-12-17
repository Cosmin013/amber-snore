import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snoring_app/audio/yamnet_classifier.dart';

const sr = YamnetClassifier.sampleRate;

Int16List synth(double seconds, double Function(double t) signal) {
  final n = (seconds * sr).round();
  return Int16List.fromList([
    for (var i = 0; i < n; i++)
      (signal(i / sr).clamp(-1.0, 1.0) * 32767).round(),
  ]);
}

void main() {
  late YamnetClassifier yamnet;

  setUpAll(() async {
    yamnet = await YamnetClassifier.loadFile('assets/models/yamnet.tflite');
  });
  tearDownAll(() => yamnet.close());

  test('silence is not snoring', () async {
    expect(await yamnet.snoringScore(Int16List(sr)), lessThan(0.1));
  });

  test('a steady whistle is not snoring', () async {
    final audio = synth(2, (t) => 0.3 * sin(2 * pi * 1500 * t));
    expect(await yamnet.snoringScore(audio), lessThan(0.1));
  });

  test('handles clips shorter and longer than one window', () async {
    final rng = Random(1);
    final noise = synth(3.3, (_) => (rng.nextDouble() * 2 - 1) * 0.05);
    for (final audio in [noise.sublist(0, 4000), noise]) {
      final score = await yamnet.snoringScore(audio);
      expect(score, inInclusiveRange(0, 1));
    }
  });

  test('faint room noise is not boosted into snoring', () async {
    final rng = Random(2);
    final hiss = synth(3, (_) => (rng.nextDouble() * 2 - 1) * 0.0005);
    expect(await yamnet.snoringScore(hiss), lessThan(0.1));
  });

  // Uses the snoring recording in test/recordings/ when it's there.
  const snoreFile = 'test/recordings/114609__daxter31__snoring.wav';
  test('quiet, distant snoring is still recognised', () async {
    final r = await Process.run(
        'ffmpeg',
        [
          '-v', 'error', '-i', snoreFile, '-t', '13', '-ac', '1', //
          '-ar', '$sr', '-af', 'volume=-30dB', '-f', 's16le', '-',
        ],
        stdoutEncoding: null);
    final bytes = Uint8List.fromList(r.stdout as List<int>);
    final quiet = bytes.buffer.asInt16List(0, bytes.length ~/ 2);
    // 10.5–12 s is a clear snore in this recording.
    final snore = quiet.sublist((10.6 * sr).round(), (12.1 * sr).round());
    expect(await yamnet.snoringScore(snore, normalize: false), lessThan(0.1));
    expect(await yamnet.snoringScore(snore), greaterThan(0.5));
  }, skip: File(snoreFile).existsSync() ? false : 'needs $snoreFile');
}
