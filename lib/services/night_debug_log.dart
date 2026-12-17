import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../audio/snore_detector.dart';
import '../audio/wav_file_writer.dart';
import 'debug_mode.dart';

/// What happened to a sound the detector noticed.
enum DebugOutcome {
  counted('Counted as a snore'),
  yamnetRejected('YAMNet: not snoring'),
  tooShort('Too short'),
  tooLong('Too long'),
  notLowPitched('Not low-pitched'),
  noRhythm('No breathing rhythm'),
  sameBreath('Same breath');

  const DebugOutcome(this.label);
  final String label;

  static DebugOutcome fromReject(RejectReason r) => switch (r) {
        RejectReason.tooShort => tooShort,
        RejectReason.tooLong => tooLong,
        RejectReason.notLowPitched => notLowPitched,
        RejectReason.noRhythm => noRhythm,
        RejectReason.sameBreath => sameBreath,
      };
}

/// One sound in the debug log.
class DebugEvent {
  DebugEvent({
    required this.startSec,
    required this.durationSec,
    required this.aboveFloorDb,
    required this.lowBandRatio,
    required this.outcome,
    this.yamnetScore,
  });

  DebugEvent.from(DetectedEvent e, this.outcome, {this.yamnetScore})
      : startSec = e.startSec,
        durationSec = e.durationSec,
        aboveFloorDb = e.loudnessAboveFloor,
        lowBandRatio = e.lowBandRatio;

  final double startSec;
  final double durationSec;
  final double aboveFloorDb;
  final double lowBandRatio;
  final DebugOutcome outcome;
  final double? yamnetScore;

  Map<String, dynamic> toJson() => {
        't': double.parse(startSec.toStringAsFixed(2)),
        'd': double.parse(durationSec.toStringAsFixed(2)),
        'db': double.parse(aboveFloorDb.toStringAsFixed(1)),
        'low': double.parse(lowBandRatio.toStringAsFixed(2)),
        'out': outcome.name,
        if (yamnetScore != null)
          'y': double.parse(yamnetScore!.toStringAsFixed(3)),
      };

  factory DebugEvent.fromJson(Map<String, dynamic> j) => DebugEvent(
        startSec: (j['t'] as num).toDouble(),
        durationSec: (j['d'] as num).toDouble(),
        aboveFloorDb: (j['db'] as num).toDouble(),
        lowBandRatio: (j['low'] as num).toDouble(),
        outcome: DebugOutcome.values.byName(j['out'] as String),
        yamnetScore: (j['y'] as num?)?.toDouble(),
      );
}

const _levelsFile = 'levels.f32';
const _eventsFile = 'events.json';
String _audioFile(int part) =>
    'audio_${(part + 1).toString().padLeft(2, '0')}.wav';

/// Records a debug night: all audio (hourly WAV files), loudness per second
/// and every sound the detector noticed. Failures (e.g. a full disk) stop
/// the logging but never the night itself.
class NightDebugLog {
  NightDebugLog._(this._dir, this.sampleRate);

  /// Seconds of audio per WAV file.
  static const partSec = 3600;

  /// Resolution of the loudness log.
  static const binSec = 1.0;

  static Future<NightDebugLog?> open(String sessionId, int sampleRate) async {
    try {
      final dir = await DebugMode.nightDir(sessionId);
      await dir.create(recursive: true);
      return NightDebugLog._(dir, sampleRate);
    } catch (e) {
      debugPrint('Debug log unavailable: $e');
      return null;
    }
  }

  final Directory _dir;
  final int sampleRate;
  WavFileWriter? _wav;
  int _part = -1;
  int _samples = 0;
  bool _failed = false;

  // Loudness: [max dB, floor dB] for each bin.
  final _levels = <double>[];
  double _binMax = -200;
  double _binFloor = -90;
  double _binFill = 0;

  final _events = <DebugEvent>[];

  String get path => _dir.path;

  void addSamples(Int16List samples) {
    if (_failed) return;
    var offset = 0;
    while (offset < samples.length) {
      final part = _samples ~/ (partSec * sampleRate);
      if (part != _part) _startPart(part);
      final room = (part + 1) * partSec * sampleRate - _samples;
      final n = math.min(room, samples.length - offset);
      _wav?.add(Int16List.sublistView(samples, offset, offset + n));
      _samples += n;
      offset += n;
    }
    // Write about once a second.
    final wav = _wav;
    if (wav != null && wav.pendingBytes >= sampleRate * 2) {
      _guard(wav.flush());
    }
  }

  void _startPart(int part) {
    _part = part;
    final old = _wav;
    if (old != null) _guard(old.close());
    _wav = WavFileWriter('${_dir.path}/${_audioFile(part)}', sampleRate);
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
      await _wav?.flush();
      await File('${_dir.path}/$_levelsFile')
          .writeAsBytes(Float32List.fromList(_levels).buffer.asUint8List());
      final sorted = [..._events]
        ..sort((a, b) => a.startSec.compareTo(b.startSec));
      await File('${_dir.path}/$_eventsFile')
          .writeAsString(jsonEncode([for (final e in sorted) e.toJson()]));
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> close() async {
    await flush();
    try {
      await _wav?.close();
    } catch (e) {
      _fail(e);
    }
    _wav = null;
  }

  void _guard(Future<void> f) => f.catchError(_fail);

  void _fail(Object e) {
    if (!_failed) debugPrint('Debug log stopped: $e');
    _failed = true;
  }
}

/// A saved debug night, for the graph on the night screen.
class NightDebugData {
  NightDebugData._(this.dir, this.levels, this.events, this.audioFiles);

  final Directory dir;

  /// [max dB, floor dB] pairs, one per [NightDebugLog.binSec].
  final Float32List levels;
  final List<DebugEvent> events;
  final List<File> audioFiles;

  int get bins => levels.length ~/ 2;
  double maxDb(int i) => levels[i * 2];
  double floorDb(int i) => levels[i * 2 + 1];
  double get durationSec => bins * NightDebugLog.binSec;

  /// Total size of the recorded audio.
  int get audioBytes => audioFiles.fold(0, (s, f) => s + f.lengthSync());

  /// Audio file and position within it for a time in the night.
  (File, Duration)? audioAt(double sec) {
    final part = sec ~/ NightDebugLog.partSec;
    if (part < 0 || part >= audioFiles.length) return null;
    final ms = ((sec - part * NightDebugLog.partSec) * 1000).round();
    return (audioFiles[part], Duration(milliseconds: ms));
  }

  /// Loads a night's debug data, or null if it was not a debug night.
  static Future<NightDebugData?> load(String sessionId) async {
    try {
      final dir = await DebugMode.nightDir(sessionId);
      final levelsFile = File('${dir.path}/$_levelsFile');
      if (!await levelsFile.exists()) return null;
      final bytes = await levelsFile.readAsBytes();
      final levels = Float32List.fromList(
          bytes.buffer.asFloat32List(bytes.offsetInBytes, bytes.length ~/ 4));
      final eventsFile = File('${dir.path}/$_eventsFile');
      final events = await eventsFile.exists()
          ? [
              for (final j in jsonDecode(await eventsFile.readAsString())
                  as List<dynamic>)
                DebugEvent.fromJson(j as Map<String, dynamic>)
            ]
          : <DebugEvent>[];
      final audio = <File>[];
      for (var p = 0;; p++) {
        final f = File('${dir.path}/${_audioFile(p)}');
        if (!await f.exists()) break;
        audio.add(f);
      }
      return NightDebugData._(dir, levels, events, audio);
    } catch (e) {
      debugPrint('Could not read debug data: $e');
      return null;
    }
  }

  /// Removes a night's debug data, if any.
  static Future<void> delete(String sessionId) async {
    try {
      final dir = await DebugMode.nightDir(sessionId);
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}
