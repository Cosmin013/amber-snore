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
    expect(s.clipsByLoudness(), [loud, quiet]);
    expect(s.loudestEvent!.offsetSec, 2000);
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
