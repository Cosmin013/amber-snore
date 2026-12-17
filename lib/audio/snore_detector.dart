import 'dart:math' as math;
import 'dart:typed_data';

import 'fft.dart';

/// Tuning values for [SnoreDetector].
class DetectorConfig {
  const DetectorConfig({
    this.sampleRate = 16000,
    this.frameSize = 512,
    this.marginDb = 10,
    this.lowBandMaxHz = 800,
    this.minLowBandRatio = 0.5,
    this.minEventSec = 0.25,
    this.maxEventSec = 5.0,
    this.hangoverSec = 0.35,
    this.minIntervalSec = 1.5,
    this.mergeGapSec = 0.5,
    this.maxIntervalSec = 12.0,
    this.maxIntervalRatio = 2.5,
    this.minRhythmEvents = 3,
    this.calibrationSec = 3.0,
    this.baselineWindowSec = 60,
    this.baselinePercentile = 0.1,
  });

  final int sampleRate;

  /// Samples per analysis frame (power of two). 512 @ 16 kHz = 32 ms.
  final int frameSize;

  /// How many dB above the background noise (the baseline) a frame must be
  /// to count as sound: the gate is the baseline plus this margin.
  final double marginDb;

  /// Snoring has most of its energy below this frequency.
  final double lowBandMaxHz;

  /// Minimum fraction of the sound's energy that must be in the low band.
  final double minLowBandRatio;

  /// A single snore lasts roughly between these durations.
  final double minEventSec;
  final double maxEventSec;

  /// Quiet time needed before a sound is considered finished.
  final double hangoverSec;

  /// Snores follow breathing: time between consecutive snores.
  final double minIntervalSec;

  /// A sound starting this soon after the previous one ended is treated as
  /// its continuation, never as a separate snore.
  final double mergeGapSec;
  final double maxIntervalSec;

  /// Longest/shortest interval allowed in a rhythmic run.
  final double maxIntervalRatio;

  /// How many rhythmic sounds in a row are needed to call it snoring.
  final int minRhythmEvents;

  /// Initial period used to measure the room's background noise.
  final double calibrationSec;

  /// The baseline is a low percentile of the last this-many seconds of
  /// quiet audio.
  final double baselineWindowSec;

  /// Which percentile (0–1) of those quiet frames is the baseline. Low, so
  /// brief noises in the quiet stretches barely move it.
  final double baselinePercentile;
}

/// Why a sound was not reported as a snore.
enum RejectReason {
  tooShort('too short'),
  tooLong('too long'),
  notLowPitched('not low-pitched'),
  noRhythm('no breathing rhythm'),
  sameBreath('same breath as the last sound');

  const RejectReason(this.label);
  final String label;
}

/// A loud, low-pitched sound of snore-like length.
class DetectedEvent {
  DetectedEvent({
    required this.startSec,
    required this.durationSec,
    required this.peakDb,
    required this.floorDb,
    required this.lowBandRatio,
  });

  final double startSec;
  final double durationSec;
  final double peakDb;
  final double floorDb;
  final double lowBandRatio;
  bool confirmed = false;

  double get loudnessAboveFloor => peakDb - floorDb;
}

/// Streaming snore detector.
///
/// Feed it PCM samples with [addSamples]. It:
///  1. measures the background noise level (the baseline): a low percentile
///     of the last minute of quiet audio, so snoring doesn't raise it,
///  2. finds sounds that rise [DetectorConfig.marginDb] above it (the gate),
///  3. keeps those that are snore-length and mostly low-frequency,
///  4. reports them via [onSnore] once several repeat with a breathing rhythm.
class SnoreDetector {
  SnoreDetector({
    this.config = const DetectorConfig(),
    this.onSnore,
    this.onFrame,
    this.onRejected,
  })  : _fft = Fft(config.frameSize),
        _frame = Float64List(config.frameSize),
        _spectrum = Float64List(config.frameSize ~/ 2 + 1);

  final DetectorConfig config;

  /// Called for each sound confirmed as a snore (in chronological order).
  void Function(DetectedEvent event)? onSnore;

  /// Called for every analysed frame with its level and the current floor.
  void Function(double db, double floorDb)? onFrame;

  /// Called for each sound that stood out from the background but was not
  /// reported as a snore, with the reason (for tuning and diagnostics).
  void Function(DetectedEvent event, RejectReason reason)? onRejected;

  final Fft _fft;
  final Float64List _frame;
  final Float64List _spectrum;
  int _frameFill = 0;
  int _framesProcessed = 0;
  late final _baseline = _RollingPercentile(
    capacity: math.max(1, (config.baselineWindowSec / frameSec).round()),
    percentile: config.baselinePercentile,
  );
  late final int _calibrationFrames =
      math.max(1, (config.calibrationSec / frameSec).round());
  double? _floorDb;

  int? _evStartFrame;
  int _evLastActiveFrame = 0;
  double _evPeakDb = -200;
  double _evFloorDb = 0;
  double _evLowPower = 0;
  double _evTotalPower = 0;

  final List<DetectedEvent> _chain = [];

  double get frameSec => config.frameSize / config.sampleRate;

  /// Seconds of audio analysed so far.
  double get elapsedSec => _framesProcessed * frameSec;

  /// Background noise level (the baseline) in dBFS, or null while still
  /// calibrating.
  double? get noiseFloorDb => _floorDb;

  /// Level a frame must exceed to count as sound, or null while calibrating.
  double? get gateDb {
    final floor = _floorDb;
    return floor == null ? null : floor + config.marginDb;
  }

  void addSamples(Int16List samples) {
    for (final s in samples) {
      _frame[_frameFill++] = s / 32768.0;
      if (_frameFill == config.frameSize) {
        _processFrame();
        _frameFill = 0;
      }
    }
  }

  /// Finishes any sound still in progress (call when recording stops).
  void flush() {
    if (_evStartFrame != null) _finishEvent();
    _drop(_chain);
    _chain.clear();
  }

  void _processFrame() {
    final idx = _framesProcessed++;
    final n = config.frameSize;

    var sumSq = 0.0;
    for (var i = 0; i < n; i++) {
      sumSq += _frame[i] * _frame[i];
    }
    final rms = math.sqrt(sumSq / n);
    final db = math.max(-100.0, 20 * math.log(rms + 1e-10) / math.ln10);

    if (_floorDb == null) {
      // Nothing is known about the room yet, so every frame counts; the low
      // percentile keeps a sound during calibration from skewing it.
      _baseline.add(db);
      if (_baseline.length >= _calibrationFrames) _updateFloor();
      onFrame?.call(db, _floorDb ?? db);
      return;
    }

    final floor = _floorDb!;
    final active = db > floor + config.marginDb;

    // Only quiet audio updates the baseline, so snoring doesn't raise it:
    // frames below the gate outside any sound (including its hangover).
    // A sound too long to be a snore is the room getting louder (a fan, rain),
    // so it is let in too; once it fills enough of the window the baseline
    // follows it.
    final quiet = !active && _evStartFrame == null;
    final sustained = _evStartFrame != null &&
        (idx - _evStartFrame!) * frameSec > config.maxEventSec;
    if (quiet || sustained) {
      _baseline.add(db);
      _updateFloor();
    }
    onFrame?.call(db, _floorDb!);

    if (active) {
      if (_evStartFrame == null) {
        _evStartFrame = idx;
        _evPeakDb = db;
        _evFloorDb = floor;
        _evLowPower = 0;
        _evTotalPower = 0;
      }
      _evLastActiveFrame = idx;
      _evPeakDb = math.max(_evPeakDb, db);
      _accumulateSpectrum();
    } else if (_evStartFrame != null &&
        (idx - _evLastActiveFrame) * frameSec >= config.hangoverSec) {
      _finishEvent();
    }
  }

  void _updateFloor() => _floorDb = math.max(-90.0, _baseline.value);

  void _accumulateSpectrum() {
    _fft.powerSpectrum(_frame, _spectrum);
    final binHz = config.sampleRate / config.frameSize;
    final minBin = (50 / binHz).ceil();
    final lowMax = (config.lowBandMaxHz / binHz).floor();
    final totalMax = math.min(_spectrum.length - 1, (4000 / binHz).floor());
    for (var k = minBin; k <= totalMax; k++) {
      final p = _spectrum[k];
      _evTotalPower += p;
      if (k <= lowMax) _evLowPower += p;
    }
  }

  void _finishEvent() {
    final start = _evStartFrame!;
    _evStartFrame = null;
    final duration = (_evLastActiveFrame - start + 1) * frameSec;
    final ratio = _evTotalPower > 0 ? _evLowPower / _evTotalPower : 0.0;
    final ev = DetectedEvent(
      startSec: start * frameSec,
      durationSec: duration,
      peakDb: _evPeakDb,
      floorDb: _evFloorDb,
      lowBandRatio: ratio,
    );
    final reason = duration < config.minEventSec
        ? RejectReason.tooShort
        : duration > config.maxEventSec
            ? RejectReason.tooLong
            : ratio < config.minLowBandRatio
                ? RejectReason.notLowPitched
                : null;
    if (reason != null) {
      onRejected?.call(ev, reason);
      return;
    }
    _addCandidate(ev);
  }

  /// Reports chain members that leave without ever being confirmed.
  void _drop(Iterable<DetectedEvent> events) {
    for (final e in events) {
      if (!e.confirmed) onRejected?.call(e, RejectReason.noRhythm);
    }
  }

  void _addCandidate(DetectedEvent ev) {
    if (_chain.isNotEmpty) {
      final gap = ev.startSec - _chain.last.startSec;
      if (gap < config.minIntervalSec) {
        // Two sounds in one breath, e.g. a faint breath then the snore.
        // Keep the louder one, unless this is just the tail of the last
        // sound after a brief dip.
        final last = _chain.last;
        final sinceEnd = ev.startSec - (last.startSec + last.durationSec);
        if (ev.peakDb <= last.peakDb || sinceEnd < config.mergeGapSec) {
          onRejected?.call(ev, RejectReason.sameBreath);
          return;
        }
        _chain.removeLast();
        if (last.confirmed) {
          // The rhythm is already established: report the louder sound too.
          ev.confirmed = true;
          _chain.add(ev);
          onSnore?.call(ev);
          return;
        }
        onRejected?.call(last, RejectReason.sameBreath);
      }
      if (gap > config.maxIntervalSec) {
        _drop(_chain);
        _chain.clear();
      }
    }
    _chain.add(ev);

    final need = config.minRhythmEvents;
    if (_chain.length < need) return;

    // The last `need` sounds must be reasonably evenly spaced.
    final recent = _chain.sublist(_chain.length - need);
    var minGap = double.infinity;
    var maxGap = 0.0;
    for (var i = 1; i < recent.length; i++) {
      final g = recent[i].startSec - recent[i - 1].startSec;
      minGap = math.min(minGap, g);
      maxGap = math.max(maxGap, g);
    }
    if (need > 2 && maxGap / minGap > config.maxIntervalRatio) {
      _drop([_chain.removeAt(0)]);
      return;
    }

    for (final e in _chain) {
      if (!e.confirmed) {
        e.confirmed = true;
        onSnore?.call(e);
      }
    }
    // Keep enough history so the next rhythmic sound confirms immediately.
    _chain.removeRange(0, _chain.length - (need - 1));
  }
}

/// A percentile of the last [capacity] values added.
///
/// Keeps the window both in arrival order (to drop the oldest) and sorted
/// (to read the percentile directly).
class _RollingPercentile {
  _RollingPercentile({required this.capacity, required this.percentile})
      : _ring = Float64List(capacity);

  final int capacity;
  final double percentile;
  final Float64List _ring;
  final List<double> _sorted = [];
  int _next = 0;

  int get length => _sorted.length;

  /// The percentile of the current window. Only valid once a value was added.
  double get value {
    final i = (percentile * (_sorted.length - 1)).round();
    return _sorted[i.clamp(0, _sorted.length - 1)];
  }

  void add(double v) {
    if (_sorted.length == capacity) {
      _sorted.removeAt(_indexOf(_ring[_next]));
    }
    _ring[_next] = v;
    _next = (_next + 1) % capacity;
    _sorted.insert(_indexOf(v), v);
  }

  /// First index in [_sorted] whose value is not less than [v].
  int _indexOf(double v) {
    var lo = 0, hi = _sorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_sorted[mid] < v) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}
