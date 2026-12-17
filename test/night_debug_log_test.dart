import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snoring_app/audio/snore_detector.dart';
import 'package:snoring_app/services/night_debug_log.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('debug_log'));
  tearDown(() => dir.delete(recursive: true));

  const rate = 16000;
  const frameSec = 512 / rate;

  DetectedEvent sound(double at) => DetectedEvent(
        startSec: at,
        durationSec: 0.8,
        peakDb: -30,
        floorDb: -60,
        lowBandRatio: 0.9,
      );

  test('a closed log loads back with its audio, loudness and sounds', () async {
    final log = (await NightDebugLog.open(dir, rate))!;
    // 3.5 s of audio in uneven chunks, as the microphone delivers it.
    for (final n in [5000, 20000, 31000]) {
      log.addSamples(Int16List(n));
    }
    // 3.5 s of frames: loud in the second second.
    for (var i = 0; i * frameSec < 3.5; i++) {
      final t = i * frameSec;
      log.addFrame(t >= 1 && t < 2 ? -20 : -50, -55, frameSec);
    }
    log
      ..addEvent(DebugEvent.rejected(sound(2.5), RejectReason.tooShort))
      ..addEvent(
          DebugEvent.checked(sound(1.2), counted: true, yamnetScore: 0.734));
    await log.close();

    final data = (await NightDebugData.load(dir))!;
    expect(data.bins, 3, reason: 'only whole seconds are logged');
    expect([for (var i = 0; i < 3; i++) data.maxDb(i)], [-50, -20, -50]);
    expect(data.floorDb(1), -55);

    expect([for (final e in data.events) e.startSec], [1.2, 2.5],
        reason: 'sorted by time');
    expect(data.events.first.outcome, DebugOutcome.counted);
    expect(data.events.first.yamnetScore, 0.734);
    expect(data.events.first.reason, isNull);
    expect(data.events.last.outcome, DebugOutcome.rulesRejected);
    expect(data.events.last.reason, RejectReason.tooShort);
    expect(data.events.last.aboveFloorDb, 30);

    expect(data.audioBytes, 44 + 56000 * 2);
    expect(
        data.countsByLabel, {'Counted as a snore': 1, 'Rules: too short': 1});
  });

  test('a damaged events file still leaves the loudness graph', () async {
    final log = (await NightDebugLog.open(dir, rate))!;
    for (var i = 0; i * frameSec < 2; i++) {
      log.addFrame(-40, -55, frameSec);
    }
    log.addEvent(DebugEvent.checked(sound(0.5), counted: true));
    await log.close();
    expect(dir.listSync().where((f) => f.path.endsWith('.tmp')), isEmpty);

    // As if the app was killed halfway through writing it.
    await File('${dir.path}/events.json').writeAsString('[{"t": 0.5, "d"');
    final data = (await NightDebugData.load(dir))!;
    expect(data.bins, 2);
    expect(data.events, isEmpty);
    expect(data.audio, isNotNull);
  });

  test('a folder without a log is not a debug night', () async {
    expect(await NightDebugData.load(dir), isNull);
  });

  test('reads sounds logged by the old rhythm check', () {
    final e = DebugEvent.fromJson(
        {'t': 1.0, 'd': 0.8, 'db': 15.0, 'low': 0.9, 'out': 'noRhythm'});
    expect(e.reason, RejectReason.noRhythm);
  });
}
