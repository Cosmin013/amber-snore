import 'dart:math' as math;

/// How easily sounds count as snoring: the margin (in dB) a sound must rise
/// above the room's background noise. A smaller margin is more sensitive.
class Sensitivity {
  const Sensitivity(this.marginDb);

  static const minMarginDb = 4.0;
  static const maxMarginDb = 16.0;
  static const standard = Sensitivity(10);

  /// The margins of the old Low / Medium / High presets, for nights saved
  /// before the margin itself was.
  static Sensitivity fromPresetName(String? name) => switch (name) {
        'low' => const Sensitivity(14),
        'high' => const Sensitivity(7),
        _ => standard,
      };

  /// dB above background noise a sound needs to reach.
  final double marginDb;

  /// Lowest YAMNet "Snoring" score (0–1) for a sound to count as a snore.
  /// Stricter as the margin grows, matching the old presets at 7, 10 and
  /// 14 dB (0.1, 0.2, 0.3). Rounded to 0.01 so it reads cleanly in logs.
  double get minSnoringScore {
    final s = marginDb <= 10
        ? 0.2 + (marginDb - 10) / 30
        : 0.2 + (marginDb - 10) / 40;
    return (s.clamp(0.05, 0.35) * 100).round() / 100;
  }

  /// What this margin means for the user.
  String get description => marginDb >= 13
      ? 'Only loud snoring is counted'
      : marginDb <= 8
          ? 'Catches soft snoring in quiet rooms'
          : 'Works for most bedrooms';

  @override
  bool operator ==(Object other) =>
      other is Sensitivity && other.marginDb == marginDb;

  @override
  int get hashCode => marginDb.hashCode;
}

/// One detected snore sound.
class SnoreEvent {
  const SnoreEvent({
    required this.offsetSec,
    required this.durationSec,
    required this.loudnessDb,
    this.snoringScore,
  });

  /// Seconds since the night started.
  final double offsetSec;
  final double durationSec;

  /// Peak loudness above the room's background noise, in dB.
  final double loudnessDb;

  /// YAMNet's "Snoring" score (0–1), or null if the model wasn't available.
  final double? snoringScore;

  double get endSec => offsetSec + durationSec;

  /// One snore covering both this and [other]: loudest level, best score.
  SnoreEvent mergedWith(SnoreEvent other) {
    final a = snoringScore, b = other.snoringScore;
    final start = math.min(offsetSec, other.offsetSec);
    return SnoreEvent(
      offsetSec: start,
      durationSec: math.max(endSec, other.endSec) - start,
      loudnessDb: math.max(loudnessDb, other.loudnessDb),
      snoringScore: a == null || b == null ? a ?? b : math.max(a, b),
    );
  }

  Map<String, dynamic> toJson() => {
        'o': offsetSec,
        'd': durationSec,
        'l': loudnessDb,
        if (snoringScore != null) 's': snoringScore,
      };

  factory SnoreEvent.fromJson(Map<String, dynamic> j) => SnoreEvent(
        offsetSec: (j['o'] as num).toDouble(),
        durationSec: (j['d'] as num).toDouble(),
        loudnessDb: (j['l'] as num).toDouble(),
        snoringScore: (j['s'] as num?)?.toDouble(),
      );
}

/// The recording of one snoring episode, stored on the device.
class SnoreClip {
  const SnoreClip({
    required this.fileName,
    required this.offsetSec,
    required this.durationSec,
    this.notSnore = false,
  });

  /// Length of clips saved before each clip covered a whole episode (they
  /// were all this long, and their length wasn't stored).
  static const legacyLengthSec = 12.0;

  /// File name inside the app's clips folder.
  final String fileName;

  /// Where the recording starts, in seconds since the night started.
  final double offsetSec;

  /// Length of the recording, in seconds.
  final double durationSec;

  /// Marked by the user as not snoring (a false positive). The snores in it
  /// no longer count toward the night's stats, but the clip, its audio and
  /// its snores' detector and YAMNet data are kept as labelled examples.
  final bool notSnore;

  double get endSec => offsetSec + durationSec;

  /// Whether the snore [e] happened during this clip.
  bool covers(SnoreEvent e) => e.offsetSec < endSec && e.endSec > offsetSec;

  SnoreClip withDuration(double durationSec) => SnoreClip(
        fileName: fileName,
        offsetSec: offsetSec,
        durationSec: durationSec,
        notSnore: notSnore,
      );

  SnoreClip withNotSnore(bool notSnore) => SnoreClip(
        fileName: fileName,
        offsetSec: offsetSec,
        durationSec: durationSec,
        notSnore: notSnore,
      );

  Map<String, dynamic> toJson() => {
        'f': fileName,
        'o': offsetSec,
        'd': durationSec,
        if (notSnore) 'notSnore': true,
      };

  factory SnoreClip.fromJson(Map<String, dynamic> j) => SnoreClip(
        fileName: j['f'] as String,
        offsetSec: (j['o'] as num).toDouble(),
        durationSec: (j['d'] as num?)?.toDouble() ?? legacyLengthSec,
        notSnore: j['notSnore'] == true,
      );
}

typedef Episode = ({double start, double end});

/// Snoring minutes within one clock hour of the night.
typedef HourBucket = ({DateTime hour, double minutes});

/// One night of listening.
class SleepSession {
  SleepSession({
    required this.id,
    required this.start,
    required this.end,
    required this.marginDb,
    List<SnoreEvent>? events,
    List<SnoreClip>? clips,
  })  : events = events ?? [],
        clips = clips ?? [];

  final String id;
  final DateTime start;
  DateTime end;

  /// The night's sensitivity: dB above the room's noise a sound had to reach.
  final double marginDb;
  final List<SnoreEvent> events;
  final List<SnoreClip> clips;

  Duration get duration => end.difference(start);

  /// Snores less than this far apart (end to start) count as one.
  static const mergeGapSec = 1.0;

  /// Snores at most this far apart (end to start), in seconds, belong to the
  /// same snoring episode. Each episode is saved as one clip, so this is
  /// also how long the recorder waits without a snore before closing the
  /// clip. Smaller values split the night into more, shorter episodes (and
  /// clips); a single missed snore then already ends an episode.
  static const episodeGapSec = 30.0;

  /// Whether a snore starting at [nextStartSec] continues the episode whose
  /// latest snore ended at [prevEndSec]. Used both for the night's episodes
  /// and for cutting clips while recording, so the two always match.
  static bool sameEpisode(double prevEndSec, double nextStartSec) =>
      nextStartSec - prevEndSec <= episodeGapSec;

  /// Adds a snore, keeping [events] sorted by time. A snore within
  /// [mergeGapSec] of others is merged with them into one. Returns false
  /// when it was merged, i.e. no new snore was counted.
  bool addSnore(SnoreEvent e) {
    var merged = e;
    var isNew = true;
    // Snores may arrive out of order, so one can bridge two existing ones.
    for (var i = events.length - 1; i >= 0; i--) {
      final other = events[i];
      if (merged.offsetSec - other.endSec < mergeGapSec &&
          other.offsetSec - merged.endSec < mergeGapSec) {
        merged = merged.mergedWith(events.removeAt(i));
        isNew = false;
      }
    }
    var i = events.length;
    while (i > 0 && events[i - 1].offsetSec > merged.offsetSec) {
      i--;
    }
    events.insert(i, merged);
    return isNew;
  }

  /// Snores that count toward the night's stats: all of them except those
  /// in clips marked [SnoreClip.notSnore].
  List<SnoreEvent> get countedEvents {
    final rejected = [
      for (final c in clips)
        if (c.notSnore) c
    ];
    if (rejected.isEmpty) return events;
    return [
      for (final e in events)
        if (!rejected.any((c) => c.covers(e))) e,
    ];
  }

  /// Clips that count as snoring (not marked [SnoreClip.notSnore]).
  int get snoreClipCount => clips.where((c) => !c.notSnore).length;

  /// Counted snores ([countedEvents]) grouped into episodes (see
  /// [sameEpisode]). Snoring time, share of the night and the hourly chart
  /// all come from these.
  List<Episode> episodes() {
    final sorted = [...countedEvents]
      ..sort((a, b) => a.offsetSec.compareTo(b.offsetSec));
    final out = <Episode>[];
    for (final e in sorted) {
      final eEnd = e.offsetSec + e.durationSec;
      if (out.isNotEmpty && sameEpisode(out.last.end, e.offsetSec)) {
        out[out.length - 1] =
            (start: out.last.start, end: math.max(out.last.end, eEnd));
      } else {
        out.add((start: e.offsetSec, end: eEnd));
      }
    }
    return out;
  }

  /// Total time spent in snoring episodes.
  double get snoringSeconds =>
      episodes().fold(0.0, (sum, ep) => sum + (ep.end - ep.start));

  double get snorePercent {
    final total = duration.inMilliseconds / 1000;
    if (total <= 0) return 0;
    return (100 * snoringSeconds / total).clamp(0, 100).toDouble();
  }

  /// Wall-clock time of a point in the night.
  DateTime timeAt(double offsetSec) =>
      start.add(Duration(milliseconds: (offsetSec * 1000).round()));

  /// Clips in the order they were recorded (earliest first), whatever order
  /// they were saved or loaded in.
  List<SnoreClip> clipsByTime() => [...clips]..sort((a, b) {
      final byTime = a.offsetSec.compareTo(b.offsetSec);
      return byTime != 0 ? byTime : a.fileName.compareTo(b.fileName);
    });

  /// Snoring minutes for each clock hour the night covers (11 pm, 12 am, …).
  List<HourBucket> snoreMinutesByHour() {
    final first = DateTime(start.year, start.month, start.day, start.hour);
    final out = <HourBucket>[];
    for (var h = first;
        h.isBefore(end) || out.isEmpty;
        h = h.add(const Duration(hours: 1))) {
      out.add((hour: h, minutes: 0));
    }
    for (final ep in episodes()) {
      final epStart = timeAt(ep.start), epEnd = timeAt(ep.end);
      for (var i = 0; i < out.length; i++) {
        final hStart = out[i].hour;
        final hEnd = hStart.add(const Duration(hours: 1));
        final a = epStart.isAfter(hStart) ? epStart : hStart;
        final b = epEnd.isBefore(hEnd) ? epEnd : hEnd;
        if (b.isAfter(a)) {
          out[i] = (
            hour: hStart,
            minutes: out[i].minutes + b.difference(a).inMilliseconds / 60000,
          );
        }
      }
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
        'marginDb': marginDb,
        'events': events.map((e) => e.toJson()).toList(),
        'clips': clips.map((c) => c.toJson()).toList(),
      };

  factory SleepSession.fromJson(Map<String, dynamic> j) => SleepSession(
        id: j['id'] as String,
        start: DateTime.parse(j['start'] as String),
        end: DateTime.parse(j['end'] as String),
        marginDb: (j['marginDb'] as num?)?.toDouble() ??
            Sensitivity.fromPresetName(j['sensitivity'] as String?).marginDb,
        events: (j['events'] as List? ?? [])
            .map((e) => SnoreEvent.fromJson(e as Map<String, dynamic>))
            .toList(),
        clips: (j['clips'] as List? ?? [])
            .map((e) => SnoreClip.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
