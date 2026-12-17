import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../audio/snore_detector.dart';
import '../audio/wav_file_writer.dart';

/// What happened to a sound the detector noticed.
enum DebugOutcome {
  counted('Counted as a snore'),
  yamnetRejected('YAMNet: not snoring'),

  /// Turned down by the detector's rules; see [DebugEvent.reason].
  rulesRejected('Rules: not snoring');

  const DebugOutcome(this.label);
  final String label;
}

/// One sound in the debug log.
class DebugEvent {
  DebugEvent._({
    required this.startSec,
    required this.durationSec,
    required this.aboveFloorDb,
    required this.lowBandRatio,
    required this.outcome,
    this.reason,
    this.yamnetScore,
  });

  /// A sound YAMNet checked ([yamnetScore]), or one counted without it.
  DebugEvent.checked(DetectedEvent e, {required bool counted, this.yamnetScore})
      : reason = null,
        outcome = counted ? DebugOutcome.counted : DebugOutcome.yamnetRejected,
        startSec = e.startSec,
        durationSec = e.durationSec,
        aboveFloorDb = e.loudnessAboveFloor,
        lowBandRatio = e.lowBandRatio;

  /// A sound the detector's rules turned down.
  DebugEvent.rejected(DetectedEvent e, RejectReason this.reason)
      : outcome = DebugOutcome.rulesRejected,
        yamnetScore = null,
        startSec = e.startSec,
        durationSec = e.durationSec,
        aboveFloorDb = e.loudnessAboveFloor,
        lowBandRatio = e.lowBandRatio;

  final double startSec;
  final double durationSec;
  final double aboveFloorDb;
  final double lowBandRatio;
  final DebugOutcome outcome;

  /// Set exactly when [outcome] is [DebugOutcome.rulesRejected].
  final RejectReason? reason;
  final double? yamnetScore;

  String get label =>
      reason == null ? outcome.label : 'Rules: ${reason!.label}';

  // 'out' is 'counted', 'yamnetRejected' or the rejecting rule's name.
  Map<String, dynamic> toJson() => {
        't': double.parse(startSec.toStringAsFixed(2)),
        'd': double.parse(durationSec.toStringAsFixed(2)),
        'db': double.parse(aboveFloorDb.toStringAsFixed(1)),
        'low': double.parse(lowBandRatio.toStringAsFixed(2)),
        'out': reason?.name ?? outcome.name,
        if (yamnetScore != null)
          'y': double.parse(yamnetScore!.toStringAsFixed(3)),
      };

  factory DebugEvent.fromJson(Map<String, dynamic> j) {
    final out = j['out'] as String;
    final reason = out == DebugOutcome.counted.name ||
            out == DebugOutcome.yamnetRejected.name
        ? null
        : RejectReason.values.byName(out);
    return DebugEvent._(
      startSec: (j['t'] as num).toDouble(),
      durationSec: (j['d'] as num).toDouble(),
      aboveFloorDb: (j['db'] as num).toDouble(),
      lowBandRatio: (j['low'] as num).toDouble(),
      outcome: reason == null
          ? DebugOutcome.values.byName(out)
          : DebugOutcome.rulesRejected,
      reason: reason,
      yamnetScore: (j['y'] as num?)?.toDouble(),
    );
  }
}

const _levelsFile = 'levels.f32';
const _eventsFile = 'events.json';
const _audioFile = 'audio.wav';

/// Records a debug night: all audio (one WAV file; 16 kHz mono fits about
/// 37 hours), loudness per second and every sound the detector noticed.
/// Failures (e.g. a full disk) stop the logging but never the night itself.
class NightDebugLog {
  NightDebugLog._(this._dir, this.sampleRate)
      : _wav = WavFileWriter('${_dir.path}/$_audioFile', sampleRate);

  /// Resolution of the loudness log.
  static const binSec = 1.0;

  /// Starts a log in [dir] (see `SessionStore.debugDir`).
  static Future<NightDebugLog?> open(Directory dir, int sampleRate) async {
    try {
      await dir.create(recursive: true);
      return NightDebugLog._(dir, sampleRate);
    } catch (e) {
      debugPrint('Debug log unavailable: $e');
      return null;
    }
  }

  final Directory _dir;
  final int sampleRate;
  final WavFileWriter _wav;
  bool _failed = false;

  // Loudness: [max dB, floor dB] for each bin.
  final _levels = <double>[];
  double _binMax = -200;
  late double _binFloor;
  double _binFill = 0;

  final _events = <DebugEvent>[];

  void addSamples(Int16List samples) {
    if (_failed) return;
    _wav.add(samples);
    // Write about once a second.
    if (_wav.pendingBytes >= sampleRate * 2) _guard(_wav.flush());
  }

  /// One analysed frame from the detector.
  void addFrame(double db, double floor, double frameSec) {
    _binMax = math.max(_binMax, db);
    _binFloor = floor;
    _binFill += frameSec;
    if (_binFill >= binSec) {
      _levels
        ..add(_binMax)
        ..add(_binFloor);
      _binMax = -200;
      _binFill -= binSec;
    }
  }

  void addEvent(DebugEvent e) => _events.add(e);

  /// Writes the loudness and event logs and pending audio.
  Future<void> flush() async {
    if (_failed) return;
    try {
      await _wav.flush();
      await _replace(
          _levelsFile, Float32List.fromList(_levels).buffer.asUint8List());
      final sorted = [..._events]
        ..sort((a, b) => a.startSec.compareTo(b.startSec));
      await _replace(_eventsFile,
          utf8.encode(jsonEncode([for (final e in sorted) e.toJson()])));
    } catch (e) {
      _fail(e);
    }
  }

  /// Writes a file in full, then swaps it in, so a crash mid-write leaves
  /// the previous version rather than half a file.
  Future<void> _replace(String name, List<int> bytes) async {
    final tmp = File('${_dir.path}/$name.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename('${_dir.path}/$name');
  }

  Future<void> close() async {
    await flush();
    try {
      await _wav.close();
    } catch (e) {
      _fail(e);
    }
  }

  void _guard(Future<void> f) => f.catchError(_fail);

  void _fail(Object e) {
    if (!_failed) debugPrint('Debug log stopped: $e');
    _failed = true;
  }
}

/// A saved debug night, for the graph on the night screen.
class NightDebugData {
  NightDebugData._(
      this.dir, this._levels, this.events, this.audio, this.audioBytes);

  final Directory dir;

  /// [max dB, floor dB] pairs, one per [NightDebugLog.binSec]; read them
  /// with [maxDb] and [floorDb].
  final Float32List _levels;
  final List<DebugEvent> events;

  /// The night's full recording, if it was saved.
  final File? audio;

  int get bins => _levels.length ~/ 2;
  double maxDb(int i) => _levels[i * 2];
  double floorDb(int i) => _levels[i * 2 + 1];
  double get durationSec => bins * NightDebugLog.binSec;

  /// Size of the recorded audio.
  final int audioBytes;

  /// How many sounds had each result, by [DebugEvent.label]: counted first,
  /// then YAMNet, then each rule in the detector's order.
  late final Map<String, int> countsByLabel = () {
    int kind(DebugEvent e) => e.outcome.index * 100 + (e.reason?.index ?? 0);
    final counts = <String, int>{};
    for (final e in [...events]..sort((a, b) => kind(a) - kind(b))) {
      counts[e.label] = (counts[e.label] ?? 0) + 1;
    }
    return counts;
  }();

  /// Loads the debug data in [dir], or null if it was not a debug night.
  /// Each file loads on its own: a damaged one only leaves its part empty.
  static Future<NightDebugData?> load(Directory dir) async {
    final levelsFile = File('${dir.path}/$_levelsFile');
    if (!await levelsFile.exists()) return null;
    final audio = File('${dir.path}/$_audioFile');
    final hasAudio = await audio.exists();
    return NightDebugData._(
      dir,
      await _read(levelsFile, Float32List(0), (bytes) {
        // Copy, so the floats are aligned whatever the read buffer was.
        final whole = bytes.length - bytes.length % 4;
        return Uint8List.fromList(bytes.sublist(0, whole))
            .buffer
            .asFloat32List();
      }),
      await _read(
          File('${dir.path}/$_eventsFile'),
          <DebugEvent>[],
          (bytes) => [
                for (final j in jsonDecode(utf8.decode(bytes)) as List<dynamic>)
                  DebugEvent.fromJson(j as Map<String, dynamic>)
              ]),
      hasAudio ? audio : null,
      hasAudio ? await audio.length() : 0,
    );
  }

  static Future<T> _read<T>(
      File f, T empty, T Function(Uint8List bytes) parse) async {
    try {
      if (!await f.exists()) return empty;
      return parse(await f.readAsBytes());
    } catch (e) {
      debugPrint('Could not read ${f.path}: $e');
      return empty;
    }
  }
}
