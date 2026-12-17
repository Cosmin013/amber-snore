import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_litert/flutter_litert.dart';

/// Runs Google's YAMNet sound classifier (521 AudioSet classes) on the device
/// to check whether a sound is really snoring.
///
/// Model: assets/models/yamnet.tflite (16 kHz mono, 0.975 s windows).
class YamnetClassifier {
  YamnetClassifier._(this._interpreter, this._isolate, this._batchedInput);

  static const asset = 'assets/models/yamnet.tflite';
  static const sampleRate = 16000;

  /// Samples per YAMNet window (0.975 s).
  static const windowSamples = 15600;

  /// Index of "Snoring" in yamnet_label_list.txt (0-based).
  static const snoringIndex = 38;

  static const _classCount = 521;

  /// Each window is scaled so its loudest sample reaches this level...
  static const targetPeak = 0.5;

  /// ...but boosted by at most this much (×316 = 50 dB), so near-silence and
  /// faint room noise aren't blown up into something they're not.
  static const maxGain = 316.0;

  final Interpreter _interpreter;
  final IsolateInterpreter _isolate;
  final bool _batchedInput;

  static Future<YamnetClassifier?>? _shared;

  /// The app-wide model, loaded on first use (at startup, behind the splash
  /// screen) and kept for the app's lifetime.
  static Future<YamnetClassifier?> shared() => _shared ??= load();

  /// Loads the model. Returns null if it can't be loaded (for example in
  /// unit tests, where the native TensorFlow Lite library isn't available).
  static Future<YamnetClassifier?> load() async {
    try {
      return await _create(await Interpreter.fromAsset(asset));
    } catch (e) {
      debugPrint('YAMNet unavailable: $e');
      return null;
    }
  }

  /// Loads the model from a file path (for tests on desktop).
  @visibleForTesting
  static Future<YamnetClassifier> loadFile(String path) =>
      _create(Interpreter.fromFile(File(path)));

  static Future<YamnetClassifier> _create(Interpreter interpreter) async {
    final shape = interpreter.getInputTensor(0).shape;
    final isolate =
        await IsolateInterpreter.create(address: interpreter.address);
    return YamnetClassifier._(interpreter, isolate, shape.length > 1);
  }

  /// Highest "Snoring" score (0–1) over [samples], checked in overlapping
  /// 0.975 s windows. Shorter audio is zero-padded.
  ///
  /// A phone across the room records snoring far quieter than the audio
  /// YAMNet was trained on, and it scores such quiet audio near zero. With
  /// [normalize] (the default) each window is first brought up to a normal
  /// level.
  Future<double> snoringScore(Int16List samples,
      {bool normalize = true}) async {
    const hop = windowSamples ~/ 2;
    final windows =
        math.max(1, ((samples.length - windowSamples) / hop).ceil() + 1);
    var best = 0.0;
    for (var w = 0; w < windows; w++) {
      final start =
          math.max(0, math.min(w * hop, samples.length - windowSamples));
      final scores = await _classify(samples, start, normalize);
      best = math.max(best, scores[snoringIndex]);
    }
    return best;
  }

  Future<List<double>> _classify(
      Int16List samples, int start, bool normalize) async {
    final input = Float32List(windowSamples);
    final end = math.min(samples.length, start + windowSamples);
    var peak = 0;
    for (var i = start; i < end; i++) {
      peak = math.max(peak, samples[i].abs());
    }
    final gain = normalize && peak > 0
        ? math.min(maxGain, targetPeak * 32768 / peak)
        : 1.0;
    for (var i = start; i < end; i++) {
      input[i - start] = samples[i] * gain / 32768.0;
    }
    final output = [List<double>.filled(_classCount, 0)];
    await _isolate.run(_batchedInput ? [input] : input, output);
    return output[0];
  }

  Future<void> close() async {
    await _isolate.close();
    _interpreter.close();
  }
}
