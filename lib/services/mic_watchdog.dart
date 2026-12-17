import 'dart:math' as math;
import 'dart:typed_data';

/// Watches the microphone stream for two failures the recorder doesn't
/// report itself:
///  * stalled: no audio arrives at all;
///  * silenced: audio arrives but is exact digital silence. Android does
///    this while a call or another app is using the microphone; a real
///    microphone never gives exact zeros, even in a silent room.
///
/// Feed it every chunk with [onSamples], call [tick] about once a second,
/// and [reset] whenever the microphone is (re)opened.
class MicWatchdog {
  MicWatchdog({
    required this.sampleRate,
    required this.onStall,
    required this.onSilenced,
    required this.onUnsilenced,
    this.stallAfter = const Duration(seconds: 5),
    this.maxStallWait = const Duration(minutes: 1),
    this.silenceAfter = const Duration(seconds: 2),
    Duration Function()? clock,
  }) : _clock = clock ?? _monotonic() {
    _lastActivity = _clock();
    _wait = stallAfter;
  }

  final int sampleRate;

  /// No audio for [quiet]; the microphone should be restarted. If audio
  /// still doesn't come back, this is called again after twice the wait,
  /// up to [maxStallWait].
  final void Function(Duration quiet) onStall;
  final void Function() onSilenced;
  final void Function() onUnsilenced;

  final Duration stallAfter;
  final Duration maxStallWait;
  final Duration silenceAfter;

  final Duration Function() _clock;
  late Duration _lastActivity;
  late Duration _wait;
  int _zeroSamples = 0;
  bool _silenced = false;

  bool get silenced => _silenced;

  void onSamples(Int16List samples) {
    _lastActivity = _clock();
    _wait = stallAfter;
    if (samples.every((v) => v == 0)) {
      _zeroSamples += samples.length;
      if (!_silenced &&
          _zeroSamples >= sampleRate * silenceAfter.inMilliseconds ~/ 1000) {
        _silenced = true;
        onSilenced();
      }
    } else {
      _zeroSamples = 0;
      if (_silenced) {
        _silenced = false;
        onUnsilenced();
      }
    }
  }

  /// Checks for a stall; call about once a second.
  void tick() {
    final quiet = _clock() - _lastActivity;
    if (quiet < _wait) return;
    // Wait longer before the next try, in case the restart doesn't help.
    _lastActivity = _clock();
    _wait = Duration(
        microseconds:
            math.min(_wait.inMicroseconds * 2, maxStallWait.inMicroseconds));
    onStall(quiet);
  }

  /// The microphone was (re)opened: count a stall from now.
  void reset() => _lastActivity = _clock();

  /// Time that never jumps with the wall clock (e.g. daylight saving).
  static Duration Function() _monotonic() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }
}
