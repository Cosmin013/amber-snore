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

  SnoreEvent snore(double offsetSec) =>
      SnoreEvent(offsetSec: offsetSec, durationSec: 1);

  test('splits snoring minutes by clock hour', () {
    // An episode from 23:55 to 00:05 (snores every 10 s).
    final events = [
      for (var t = 25 * 60.0; t <= 35 * 60; t += 10) snore(t),
    ];
    final s = night(events);
    final hours = s.snoreMinutesByHour(s.episodes());
    expect([for (final h in hours) h.hour.hour], [23, 0, 1, 2]);
    expect(hours[0].minutes, closeTo(5, 0.05));
    expect(hours[1].minutes, closeTo(5, 0.05));
    expect(hours[2].minutes, 0);
  });

  test('lists clips by recording time, whatever order they were saved in', () {
    final late =
        SnoreClip(fileName: '1_10.wav', offsetSec: 5000, durationSec: 12);
    final early =
        SnoreClip(fileName: '1_2.wav', offsetSec: 100, durationSec: 12);
    final middle =
        SnoreClip(fileName: '1_1.wav', offsetSec: 900, durationSec: 12);
    final s = night([], [late, early, middle]);
    expect(s.clips, [early, middle, late]);

    // A growing clip replaces itself; a new one goes in its place in time.
    s.putClip(middle.withDuration(40));
    s.putClip(SnoreClip(fileName: '1_3.wav', offsetSec: 2000, durationSec: 12));
    expect([for (final c in s.clips) c.fileName],
        ['1_2.wav', '1_1.wav', '1_3.wav', '1_10.wav']);
    expect(s.clips[1].durationSec, 40);

    s.removeClip('1_1.wav');
    expect([for (final c in s.clips) c.fileName],
        ['1_2.wav', '1_3.wav', '1_10.wav']);
    expect(() => s.clips.removeLast(), throwsUnsupportedError);
  });

  group('addSnore', () {
    SnoreEvent ev(double at, double len) =>
        SnoreEvent(offsetSec: at, durationSec: len);

    test('counts snores less than 1 s apart as one', () {
      final s = night([]);
      expect(s.addSnore(ev(5, 0.4)), isTrue);
      // Starts 0.8 s after the first ends.
      expect(s.addSnore(ev(6.2, 1.2)), isFalse);
      final e = s.events.single;
      expect(e.offsetSec, 5);
      expect(e.durationSec, closeTo(2.4, 1e-9));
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

  test('splits episodes where snores are more than the episode gap apart', () {
    const gap = SleepSession.episodeGapSec;
    // Snores last 1 s: 10–11, then exactly one gap later, then just over.
    final s = night([snore(10), snore(11 + gap), snore(12 + 2 * gap + 0.1)]);
    expect(s.episodes(), [
      (start: 10.0, end: 12.0 + gap),
      (start: 12 + 2 * gap + 0.1, end: 13 + 2 * gap + 0.1),
    ]);
    expect(SleepSession.sameEpisode(11, 11 + gap), isTrue);
    expect(SleepSession.sameEpisode(11, 11.01 + gap), isFalse);
  });

  test('keeps clip lengths, and reads fixed-length clips saved before', () {
    final clip = SnoreClip(fileName: 'c', offsetSec: 60, durationSec: 95.5);
    final s = SleepSession.fromJson(night([], [clip]).toJson());
    expect(s.clips.single.durationSec, 95.5);
    expect(s.clips.single.endSec, 155.5);

    final old = night([], [clip]).toJson();
    (old['clips'] as List)[0] = {'f': 'c', 'o': 60};
    expect(SleepSession.fromJson(old).clips.single.durationSec,
        SnoreClip.legacyLengthSec);
  });

  group('not a snore', () {
    // Two episodes, 10–20 s and 1000–1010 s, each with its clip.
    const first = SnoreClip(fileName: 'a', offsetSec: 9, durationSec: 13);
    const second = SnoreClip(fileName: 'b', offsetSec: 999, durationSec: 13);
    SleepSession twoEpisodes() => night([
          for (var t = 10.0; t < 20; t += 3) snore(t),
          for (var t = 1000.0; t < 1010; t += 3) snore(t),
        ], [
          first,
          second
        ]);

    test('a marked clip is kept but its episode leaves the stats', () {
      final s = twoEpisodes();
      final before = NightStats.of(s).snoringSeconds;

      s.putClip(second.withNotSnore(true));
      expect(s.clips.map((c) => c.notSnore), [false, true]);
      expect(s.episodes(), [(start: 10.0, end: 20.0)]);
      expect(NightStats.of(s).snoringSeconds, closeTo(before - 10, 1e-9));

      // Unmarking brings it back.
      s.putClip(second);
      expect(s.episodes(), hasLength(2));
    });

    test('the mark is saved', () {
      final s = twoEpisodes()..putClip(second.withNotSnore(true));
      final back = SleepSession.fromJson(s.toJson());
      expect(back.clips.map((c) => c.notSnore), [false, true]);
      expect(back.episodes(), hasLength(1));
    });

    test('deleting a marked clip keeps its sounds out of the stats', () {
      final s = twoEpisodes()
        ..putClip(second.withNotSnore(true))
        ..removeClip('b');
      expect(s.clips.single.fileName, 'a');
      expect(s.episodes(), [(start: 10.0, end: 20.0)]);
    });

    test('deleting an unmarked clip keeps its snores in the stats', () {
      final s = twoEpisodes()..removeClip('b');
      expect(s.episodes(), hasLength(2));
    });
  });

  test('stats: snoring time and share of the night', () {
    // 2 h 40 min night; one 10 s episode and one 20 s episode.
    final s = night([snore(100), snore(109), snore(5000), snore(5019)]);
    final stats = NightStats.of(s);
    expect(stats.episodes, hasLength(2));
    expect(stats.snoringSeconds, closeTo(30, 1e-9));
    expect(stats.percent, closeTo(100 * 30 / (160 * 60), 1e-9));
  });

  test('drops the loudness and YAMNet score older nights saved per snore', () {
    final old = night([]).toJson()
      ..['events'] = [
        {'o': 5, 'd': 1.5, 'l': 22.0, 's': 0.8},
      ];
    final s = SleepSession.fromJson(old);
    expect(s.events.single.endSec, 6.5);
    expect(s.toJson()['events'], [
      {'o': 5.0, 'd': 1.5},
    ]);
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
