import 'package:flutter_test/flutter_test.dart';
import 'package:snoring_app/models/sleep_session.dart';

void main() {
  // 23:30 → 02:10.
  final start = DateTime(2026, 12, 15, 23, 30);
  SleepSession night(List<SnoreEvent> events, [List<SnoreClip>? clips]) =>
      SleepSession(
        id: '1',
        start: start,
        end: start.add(const Duration(hours: 2, minutes: 40)),
        marginDb: 10,
        events: events,
        clips: clips,
      );

  SnoreEvent snore(double offsetSec, {double db = 20}) =>
      SnoreEvent(offsetSec: offsetSec, durationSec: 1, loudnessDb: db);

  test('splits snoring minutes by clock hour', () {
    // An episode from 23:55 to 00:05 (snores every 10 s).
    final events = [
      for (var t = 25 * 60.0; t <= 35 * 60; t += 10) snore(t),
    ];
    final hours = night(events).snoreMinutesByHour();
    expect([for (final h in hours) h.hour.hour], [23, 0, 1, 2]);
    expect(hours[0].minutes, closeTo(5, 0.05));
    expect(hours[1].minutes, closeTo(5, 0.05));
    expect(hours[2].minutes, 0);
  });

  test('rates clips by their loudest snore', () {
    final quiet = SnoreClip(fileName: 'a', offsetSec: 100);
    final loud = SnoreClip(fileName: 'b', offsetSec: 1000);
    final s = night(
      [snore(105, db: 10), snore(1005, db: 30), snore(2000, db: 40)],
      [quiet, loud],
    );
    expect(s.clipLevel(quiet), ClipLevel.quiet);
    expect(s.clipLevel(loud), ClipLevel.loud);
    expect(s.loudestEvent!.offsetSec, 2000);
  });

  test('lists clips by recording time, whatever order they were saved in',
      () {
    final late = SnoreClip(fileName: '1_10.wav', offsetSec: 5000);
    final early = SnoreClip(fileName: '1_2.wav', offsetSec: 100);
    final middle = SnoreClip(fileName: '1_1.wav', offsetSec: 900);
    final s = night([], [late, early, middle]);
    expect(s.clipsByTime(), [early, middle, late]);
    // The stored list is left as it was.
    expect(s.clips, [late, early, middle]);
  });

  group('addSnore', () {
    SnoreEvent ev(double at, double len, {double db = 20, double? score}) =>
        SnoreEvent(
            offsetSec: at,
            durationSec: len,
            loudnessDb: db,
            snoringScore: score);

    test('counts snores less than 1 s apart as one', () {
      final s = night([]);
      expect(s.addSnore(ev(5, 0.4, db: 12, score: 0.5)), isTrue);
      // Starts 0.8 s after the first ends.
      expect(s.addSnore(ev(6.2, 1.2, db: 25, score: 0.3)), isFalse);
      final e = s.events.single;
      expect(e.offsetSec, 5);
      expect(e.durationSec, closeTo(2.4, 1e-9));
      expect(e.loudnessDb, 25);
      expect(e.snoringScore, 0.5);
    });

    test('keeps snores 1 s or more apart separate, sorted', () {
      final s = night([]);
      expect(s.addSnore(ev(10, 1)), isTrue);
      expect(s.addSnore(ev(5, 1)), isTrue); // Ends 4 s before.
      expect(s.addSnore(ev(12, 1)), isTrue); // Exactly 1 s after.
      expect([for (final e in s.events) e.offsetSec], [5, 10, 12]);
    });

    test('a late snore between two others joins all three', () {
      final s = night([]);
      s.addSnore(ev(5, 1));
      s.addSnore(ev(7.5, 1));
      expect(s.addSnore(ev(6.3, 1)), isFalse);
      final e = s.events.single;
      expect([e.offsetSec, e.endSec], [5, 8.5]);
    });
  });

  test('keeps the margin, and reads nights saved with a preset', () {
    final s = night([]);
    expect(SleepSession.fromJson(s.toJson()).marginDb, 10);

    final old = s.toJson()
      ..remove('marginDb')
      ..['sensitivity'] = 'low';
    expect(SleepSession.fromJson(old).marginDb, 14);
  });

  test('sensitivity keeps the old presets\' YAMNet scores', () {
    expect(const Sensitivity(7).minSnoringScore, closeTo(0.1, 1e-9));
    expect(Sensitivity.standard.minSnoringScore, closeTo(0.2, 1e-9));
    expect(const Sensitivity(14).minSnoringScore, closeTo(0.3, 1e-9));
  });
}
