import 'dart:async';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:record/record.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../audio/ring_buffer.dart';
import '../audio/snore_check.dart';
import '../audio/snore_detector.dart';
import '../audio/yamnet_classifier.dart';
import '../models/sleep_session.dart';
import 'debug_mode.dart';
import 'episode_clip_recorder.dart';
import 'mic_watchdog.dart';
import 'night_debug_log.dart';
import 'night_service.dart';
import 'recording_audio_session.dart';
import 'recording_log.dart';
import 'session_store.dart';

/// Listens to the microphone all night, runs the snore detector, and
/// saves one clip per snoring episode plus the night's summary on the
/// device.
///
/// Sounds the detector flags are double-checked with YAMNet; only those it
/// also hears as snoring are counted.
///
/// Clips are cut by [EpisodeClipRecorder], one per snoring episode.
class NightRecorder extends ChangeNotifier {
  NightRecorder({SessionStore? store})
      : _store = store ?? SessionStore.instance;

  static const sampleRate = 16000;

  /// Audio kept in memory: what the episode clips need, which also covers
  /// YAMNet's look at a sound.
  static final bufferSeconds = EpisodeClipRecorder.audioNeededSec.ceil();

  static const _recordConfig = RecordConfig(
    encoder: AudioEncoder.pcm16bits,
    sampleRate: sampleRate,
    numChannels: 1,
    // Processing meant for voice calls can filter out snoring.
    autoGain: false,
    echoCancel: false,
    noiseSuppress: false,
    // The plugin's own handling requests audio focus (pausing other apps'
    // audio) and pauses the recording for good the first time focus is
    // lost. Interruptions are handled here instead.
    audioInterruption: AudioInterruptionMode.none,
    androidConfig: AndroidRecordConfig(
      // Don't switch the microphone to a Bluetooth headset's call link
      // (SCO) when one connects; snoring is recorded from the phone.
      manageBluetooth: false,
    ),
  );

  final SessionStore _store;
  final AudioRecorder _rec = AudioRecorder();

  StreamSubscription<Uint8List>? _sub;
  SnoreDetector? _detector;
  RingBuffer? _ring;
  EpisodeClipRecorder? _clips;
  Timer? _autosave;
  YamnetClassifier? _yamnet;
  NightDebugLog? _debug;
  RecordingLog? _log;
  AudioSession? _audioSession;
  final List<StreamSubscription<Object?>> _audioEventSubs = [];

  /// A night is in progress (the microphone may be briefly closed while it
  /// restarts).
  bool _active = false;
  Timer? _restartTimer;
  Future<void>? _restartRun;
  MicWatchdog? _watchdog;
  Timer? _watchdogTimer;
  Sensitivity _sensitivity = Sensitivity.standard;
  final Set<Future<void>> _checks = {};
  int? _pendingByte;
  bool _disposed = false;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
  bool _baselineLogged = false;

  SleepSession? session;
  double levelDb = -90;
  double floorDb = -90;
  DateTime? lastSnoreAt;

  bool get isRecording => _active;
  bool get calibrating => _detector?.noiseFloorDb == null;

  /// Snoring episodes so far tonight, kept up to date as snores come in
  /// (no need to regroup the night's snores on every screen update).
  int get episodeCount => _clips?.episodeCount ?? 0;

  /// Whether this night is also recording all audio for debugging.
  bool get debugRecording => _debug != null;

  /// Returns false if microphone permission was refused.
  Future<bool> start(Sensitivity sensitivity) async {
    if (isRecording) return true;
    if (!await _rec.hasPermission()) return false;
    _yamnet = await YamnetClassifier.shared();
    _sensitivity = sensitivity;

    final now = DateTime.now();
    final s = SleepSession(
      id: now.millisecondsSinceEpoch.toString(),
      start: now,
      end: now,
      marginDb: sensitivity.marginDb,
    );
    session = s;
    final log = _log = RecordingLog(await _store.recordingLog(s.id));
    log.add('Night started (gate margin '
        '${sensitivity.marginDb.toStringAsFixed(0)} dB, YAMNet min score '
        '${sensitivity.minSnoringScore.toStringAsFixed(2)}'
        '${DebugMode.enabled.value ? ', debug mode' : ''})');
    _baselineLogged = false;
    final ring = _ring = RingBuffer(sampleRate * bufferSeconds);
    final detector = _detector = SnoreDetector(
      config: DetectorConfig(
        sampleRate: sampleRate,
        marginDb: sensitivity.marginDb,
      ),
      onSnore: _onSnore,
      onFrame: _onFrame,
      onRejected: (e, r) => _debug?.addEvent(DebugEvent.rejected(e, r)),
    );
    _clips = EpisodeClipRecorder(
      session: s,
      audio: ring,
      clipsDir: (await _store.clipsDir()).path,
      sampleRate: sampleRate,
      maxReportDelaySec: detector.maxReportDelaySec,
      log: log.add,
    );
    if (DebugMode.enabled.value) {
      _debug =
          await NightDebugLog.open(await _store.debugDir(s.id), sampleRate);
    }

    try {
      final audioSession = _audioSession = await RecordingAudioSession.begin();
      // On iOS the session above is used instead of the plugin's own.
      await _rec.ios?.manageAudioSession(false);
      _listenForAudioEvents(audioSession);
    } catch (e) {
      log.add('Audio session setup failed: $e');
    }

    _watchdog = MicWatchdog(
      sampleRate: sampleRate,
      onStall: (quiet) => _restart('no audio for ${quiet.inSeconds} s'),
      onSilenced: () => _log?.add('Microphone silenced by the system '
          '(a call or another app is using it)'),
      onUnsilenced: () {
        _log?.add('Microphone back');
        _scheduleRestart('silence ended');
      },
    );

    // Keeps the microphone (and CPU) running with the screen locked.
    await NightService.start();
    _active = true;
    try {
      await _openMic();
    } catch (e) {
      log.add('Microphone failed to start: $e');
      _active = false;
      _watchdog = null;
      await _stopAudioEvents();
      await NightService.stop();
      await _endAudioSession();
      await _closeDebug();
      await _closeLog();
      rethrow;
    }

    _watchdogTimer =
        Timer.periodic(const Duration(seconds: 1), (_) => _watchdog?.tick());

    await WakelockPlus.enable();
    _store.recordingId = s.id;
    await _store.save(s);
    _autosave = Timer.periodic(const Duration(minutes: 1), (_) {
      // Keeps an open clip playable if the app is killed mid-episode.
      _clips?.flush();
      _save();
      _debug?.flush();
      _logLevels();
    });
    _notify(force: true);
    return true;
  }

  Future<SleepSession?> stop() async {
    if (!_active) return session;
    _active = false;
    _restartTimer?.cancel();
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    // A restart in progress must not reopen the microphone afterwards.
    await _restartRun;
    _autosave?.cancel();
    _autosave = null;
    await _stopAudioEvents();
    await _closeMic();
    await _endAudioSession();
    _detector?.flush();
    await Future.wait([..._checks]);
    // An episode still going on when the night ends gets the audio so far.
    await _clips?.finish();
    await _closeDebug();
    _log?.add('Night stopped after ${session?.duration.inMinutes ?? 0} min, '
        '$episodeCount episodes');
    await _closeLog();
    await WakelockPlus.disable();
    await NightService.stop();
    // The last save tells History to reload, now with tonight included.
    _store.recordingId = null;
    await _save();
    _notify(force: true);
    return session;
  }

  /// Opens the microphone stream. Throws if it can't.
  Future<void> _openMic() async {
    // A new stream starts on a sample boundary.
    _pendingByte = null;
    _watchdog?.reset();
    final stream = await _rec.startStream(_recordConfig);
    _sub = stream.listen(
      _onData,
      onError: (Object e) => _log?.add('Audio stream error: $e'),
      onDone: () {
        if (_active) _scheduleRestart('audio stream ended');
      },
    );
  }

  Future<void> _closeMic() async {
    final sub = _sub;
    _sub = null;
    await sub?.cancel();
    try {
      await _rec.stop();
    } catch (e) {
      _log?.add('Recorder stop failed: $e');
    }
  }

  /// Closes the microphone and opens it again, rather than trusting it to
  /// recover by itself. The night, detector and logs carry on; they only
  /// miss the audio of the gap. Calls during a restart share it.
  Future<void> _restart(String reason) {
    _restartTimer?.cancel();
    if (!_active) return Future.value();
    return _restartRun ??= () async {
      _log?.add('Restart ($reason)');
      try {
        await _closeMic();
        if (_audioSession case final session?) {
          try {
            await RecordingAudioSession.reactivate(session);
          } catch (e) {
            _log?.add('Audio session reactivation failed: $e');
          }
        }
        await _openMic();
        _log?.add('Restart done');
      } catch (e) {
        _log?.add('Restart failed: $e');
      } finally {
        _restartRun = null;
      }
    }();
  }

  /// Restarts after a moment, so a burst of events (e.g. a headset adding
  /// several devices) causes a single restart.
  void _scheduleRestart(String reason) {
    _restartTimer?.cancel();
    _restartTimer = Timer(const Duration(seconds: 1), () => _restart(reason));
  }

  /// Logs audio session and recorder events, restarting the microphone
  /// when an interruption ends or an input device comes or goes.
  void _listenForAudioEvents(AudioSession session) {
    String describe(Set<AudioDevice> devices) => devices
        .map((d) => '${d.type.name}${d.isInput ? ' (input)' : ''}')
        .join(', ');

    _audioEventSubs.addAll([
      session.interruptionEventStream.listen((e) {
        _log?.add('Interruption ${e.begin ? 'began' : 'ended'} '
            '(${e.type.name})');
        if (!e.begin) _scheduleRestart('interruption ended');
      }),
      // Headphones unplugged: the output changes. A headset microphone
      // going away also arrives as a device change below.
      session.becomingNoisyEventStream
          .listen((_) => _log?.add('Becoming noisy (audio output removed)')),
      session.devicesChangedEventStream.listen((e) {
        if (e.devicesAdded.isNotEmpty) {
          _log?.add('Devices added: ${describe(e.devicesAdded)}');
        }
        if (e.devicesRemoved.isNotEmpty) {
          _log?.add('Devices removed: ${describe(e.devicesRemoved)}');
        }
        if ({...e.devicesAdded, ...e.devicesRemoved}.any((d) => d.isInput)) {
          _scheduleRestart('input device changed');
        }
      }),
      _rec.onStateChanged().listen(
            (state) => _log?.add('Recorder state: ${state.name}'),
            onError: (Object e) => _log?.add('Recorder error: $e'),
          ),
    ]);
  }

  Future<void> _stopAudioEvents() async {
    final subs = [..._audioEventSubs];
    _audioEventSubs.clear();
    await Future.wait([for (final s in subs) s.cancel()]);
  }

  Future<void> _closeDebug() async {
    await _debug?.close();
    _debug = null;
  }

  Future<void> _endAudioSession() async {
    final session = _audioSession;
    _audioSession = null;
    if (session == null) return;
    try {
      await RecordingAudioSession.end(session);
    } catch (e) {
      _log?.add('Audio session release failed: $e');
    }
  }

  Future<void> _closeLog() async {
    await _log?.close();
    _log = null;
  }

  void _onData(Uint8List data) {
    final samples = _decode(data);
    if (samples.isEmpty) return;
    _watchdog?.onSamples(samples);
    _ring!.add(samples);
    _debug?.addSamples(samples);
    _detector!.addSamples(samples);
    _clips?.onAudio(checksPending: _checks.isNotEmpty);
  }

  /// Converts little-endian PCM16 bytes to samples, carrying odd bytes over.
  Int16List _decode(Uint8List data) {
    var bytes = data;
    final pending = _pendingByte;
    if (pending != null) {
      bytes = Uint8List(data.length + 1);
      bytes[0] = pending;
      bytes.setRange(1, bytes.length, data);
      _pendingByte = null;
    }
    if (bytes.length.isOdd) _pendingByte = bytes[bytes.length - 1];
    final count = bytes.length >> 1;
    final view = ByteData.sublistView(bytes);
    final out = Int16List(count);
    for (var i = 0; i < count; i++) {
      out[i] = view.getInt16(i * 2, Endian.little);
    }
    return out;
  }

  /// On debug nights, logs the background noise baseline and the gate
  /// sounds must exceed, for tuning.
  void _logLevels() {
    final d = _detector;
    if (_debug == null || d == null) return;
    final baseline = d.noiseFloorDb, gate = d.gateDb;
    _log?.add(baseline == null || gate == null
        ? 'Baseline: still calibrating'
        : 'Baseline ${baseline.toStringAsFixed(1)} dB, '
            'gate ${gate.toStringAsFixed(1)} dB '
            '(now ${levelDb.toStringAsFixed(1)} dB)');
  }

  void _onFrame(double db, double floor) {
    _debug?.addFrame(db, floor, _detector!.frameSec);
    // First baseline: log it right away rather than at the next minute.
    if (!_baselineLogged && _detector!.noiseFloorDb != null) {
      _baselineLogged = true;
      _logLevels();
    }
    levelDb = db;
    floorDb = floor;
    _notify();
  }

  void _onSnore(DetectedEvent e) {
    final s = session;
    if (s == null) return;
    final yamnet = _yamnet;
    if (yamnet == null) return _decide(s, e, null);
    // Copy the sound now; the ring buffer keeps moving while YAMNet runs.
    final (from, to) = yamnetRange(e.startSec, e.durationSec);
    final audio = _ring!.range(from, to);
    if (audio.isEmpty) return;

    final check = () async {
      try {
        _decide(s, e, await yamnet.snoringScore(audio));
      } catch (err) {
        debugPrint('YAMNet check failed: $err');
      }
    }();
    _checks.add(check);
    unawaited(check.whenComplete(() => _checks.remove(check)));
  }

  /// Counts [e] as a snore unless YAMNet's [score] is too low (null when
  /// YAMNet isn't available), and logs the result on debug nights.
  void _decide(SleepSession s, DetectedEvent e, double? score) {
    final counted = score == null || score >= _sensitivity.minSnoringScore;
    _debug
        ?.addEvent(DebugEvent.checked(e, counted: counted, yamnetScore: score));
    if (counted && identical(session, s)) _addSnore(s, e);
  }

  void _addSnore(SleepSession s, DetectedEvent e) {
    s.addSnore(SnoreEvent(offsetSec: e.startSec, durationSec: e.durationSec));
    lastSnoreAt = DateTime.now();
    _clips?.addSnore(e.startSec, e.startSec + e.durationSec);
    _notify(force: true);
  }

  Future<void> _save() async {
    final s = session;
    if (s == null) return;
    s.end = DateTime.now();
    try {
      await _store.save(s);
    } catch (e) {
      debugPrint('Could not save session: $e');
    }
  }

  void _notify({bool force = false}) {
    if (_disposed) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastNotify).inMilliseconds < 150) return;
    _lastNotify = now;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    // YAMNet is shared for the app's lifetime, so only the mic is released.
    if (isRecording) {
      unawaited(stop().whenComplete(_rec.dispose));
    } else {
      unawaited(_rec.dispose());
    }
    super.dispose();
  }
}
