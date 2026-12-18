import 'dart:collection';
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

/// One detected snore: when it happened and how long it lasted. Nothing
/// else about the sound is kept.
class SnoreEvent {
  const SnoreEvent({required this.offsetSec, required this.durationSec});

  /// Seconds since the night started.
  final double offsetSec;
  final double durationSec;

  double get endSec => offsetSec + durationSec;

  /// One snore covering both this and [other].
  SnoreEvent mergedWith(SnoreEvent other) {
    final start = math.min(offsetSec, other.offsetSec);
    return SnoreEvent(
      offsetSec: start,
      durationSec: math.max(endSec, other.endSec) - start,
    );
  }

  /// Nights saved before also stored each snore's loudness ('l') and YAMNet
  /// score ('s'); they are ignored, and dropped when the night is saved.
  Map<String, dynamic> toJson() => {'o': offsetSec, 'd': durationSec};

  factory SnoreEvent.fromJson(Map<String, dynamic> j) => SnoreEvent(
        offsetSec: (j['o'] as num).toDouble(),
        durationSec: (j['d'] as num).toDouble(),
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

  /// Marked by the user as not snoring. The recording is kept, but the
  /// snores heard during it don't count in the night's stats.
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

/// A night's snoring summary. Grouping snores into episodes is the costly
/// part, so screens compute this once per build and pass it down.
class NightStats {
  const NightStats._(this.episodes, this.snoringSeconds, this.percent);

  factory NightStats.of(SleepSession s) {
    final episodes = s.episodes();
    final snoring = episodes.fold(0.0, (sum, ep) => sum + (ep.end - ep.start));
    final total = s.duration.inMilliseconds / 1000;
    final percent =
        total <= 0 ? 0.0 : (100 * snoring / total).clamp(0, 100).toDouble();
    return NightStats._(episodes, snoring, percent);
  }

  final List<Episode> episodes;

  /// Total time spent in snoring episodes.
  final double snoringSeconds;

  /// Share of the night spent snoring, 0–100.
  final double percent;
}

/// Snoring minutes within one clock hour of the night.
typedef HourBucket = ({DateTime hour, double minutes});

/// One night of listening.
///
/// Its snores and clips are kept sorted by time and change only through
/// the methods here; a clip is identified by its file name.
class SleepSession {
  SleepSession({
    required this.id,
    required this.start,
    required this.end,
    required this.marginDb,
    List<SnoreEvent>? events,
    List<SnoreClip>? clips,
  })  : _events = [...?events]
          ..sort((a, b) => a.offsetSec.compareTo(b.offsetSec)),
        _clips = [...?clips]
          ..sort((a, b) => a.offsetSec.compareTo(b.offsetSec));

  final String id;
  final DateTime start;
  DateTime end;

  /// The night's sensitivity: dB above the room's noise a sound had to reach.
  final double marginDb;

  final List<SnoreEvent> _events;
  final List<SnoreClip> _clips;

  /// The night's snores, earliest first.
  late final List<SnoreEvent> events = UnmodifiableListView(_events);

  /// The night's clips, earliest first.
  late final List<SnoreClip> clips = UnmodifiableListView(_clips);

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
    for (var i = _events.length - 1; i >= 0; i--) {
      final other = _events[i];
      if (merged.offsetSec - other.endSec < mergeGapSec &&
          other.offsetSec - merged.endSec < mergeGapSec) {
        merged = merged.mergedWith(_events.removeAt(i));
        isNew = false;
      }
    }
    var i = _events.length;
    while (i > 0 && _events[i - 1].offsetSec > merged.offsetSec) {
      i--;
    }
    _events.insert(i, merged);
    return isNew;
  }

  /// Adds [clip], or replaces the clip with the same file name (a clip
  /// still growing while its episode is recorded, or one being marked).
  void putClip(SnoreClip clip) {
    _clips.removeWhere((c) => c.fileName == clip.fileName);
    var i = _clips.length;
    while (i > 0 && _clips[i - 1].offsetSec > clip.offsetSec) {
      i--;
    }
    _clips.insert(i, clip);
  }

  /// Removes the clip saved as [fileName], if the night has it. The snores
  /// heard during a clip marked [SnoreClip.notSnore] go with it, so they
  /// stay out of the stats; other clips' snores keep counting.
  void removeClip(String fileName) {
    for (final c in _clips.where((c) => c.fileName == fileName).toList()) {
      if (c.notSnore) _events.removeWhere(c.covers);
      _clips.remove(c);
    }
  }

  /// Snores grouped into episodes (see [sameEpisode]), leaving out snores
  /// heard during clips marked [SnoreClip.notSnore]. Snoring time, share of
  /// the night and the charts all come from these.
  List<Episode> episodes() {
    final notSnore = _clips.where((c) => c.notSnore).toList();
    final out = <Episode>[];
    for (final e in _events) {
      if (notSnore.any((c) => c.covers(e))) continue;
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

  /// Wall-clock time of a point in the night.
  DateTime timeAt(double offsetSec) =>
      start.add(Duration(milliseconds: (offsetSec * 1000).round()));

  /// Snoring minutes for each clock hour the night covers (11 pm, 12 am, …).
  List<HourBucket> snoreMinutesByHour(List<Episode> episodes) {
    final first = DateTime(start.year, start.month, start.day, start.hour);
    final out = <HourBucket>[];
    for (var h = first;
        h.isBefore(end) || out.isEmpty;
        h = h.add(const Duration(hours: 1))) {
      out.add((hour: h, minutes: 0));
    }
    for (final ep in episodes) {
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
