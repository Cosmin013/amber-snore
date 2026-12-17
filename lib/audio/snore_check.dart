import 'dart:math' as math;

import 'yamnet_classifier.dart';

/// Extra audio kept around a sound when it is checked with YAMNet.
const yamnetMarginSec = 0.15;

/// Sample range `[from, to)` given to YAMNet for a sound starting at
/// [startSec] and lasting [durationSec].
///
/// With [context] (the app's default) the range is widened to at least one
/// full YAMNet window centred on the sound, so the model hears real room
/// audio around a short snore instead of digital silence padding.
(int, int) yamnetRange(
  double startSec,
  double durationSec, {
  int sampleRate = YamnetClassifier.sampleRate,
  bool context = true,
}) {
  var from = ((startSec - yamnetMarginSec) * sampleRate).floor();
  var to = ((startSec + durationSec + yamnetMarginSec) * sampleRate).ceil();
  const window = YamnetClassifier.windowSamples;
  if (context && to - from < window) {
    final mid = (from + to) ~/ 2;
    from = mid - window ~/ 2;
    to = from + window;
  }
  return (math.max(0, from), to);
}
