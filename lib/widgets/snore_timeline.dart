import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sleep_session.dart';
import '../theme.dart';
import '../util/format.dart';

/// Bar chart of the night: each bar is how much of that stretch was snoring,
/// brighter amber where it was worst, with hour labels underneath.
class SnoreTimeline extends StatelessWidget {
  const SnoreTimeline({super.key, required this.session, this.barHeight = 96});

  final SleepSession session;
  final double barHeight;

  /// Bars for a full night; short nights get one per minute.
  static const maxBars = 28;

  static const _labelHeight = 22.0;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final totalSec = math.max(s.duration.inSeconds, 1).toDouble();

    // Whole hours inside the night, placed by time.
    final labels = <(double, String)>[];
    var t = DateTime(s.start.year, s.start.month, s.start.day, s.start.hour);
    if (t.isBefore(s.start)) t = t.add(const Duration(hours: 1));
    while (!t.isAfter(s.end)) {
      labels.add((
        t.difference(s.start).inSeconds / totalSec,
        fmtHourShort(context, t.hour),
      ));
      t = t.add(const Duration(hours: 1));
    }
    if (labels.isEmpty) labels.add((0, fmtTime(context, s.start)));

    return Semantics(
      label: s.events.isEmpty
          ? 'No snoring detected'
          : 'Snoring through the night, '
              '${fmtMinutes(s.snoringSeconds)} in total',
      excludeSemantics: true,
      child: SizedBox(
        height: barHeight + _labelHeight,
        width: double.infinity,
        child: CustomPaint(
          painter: _TimelinePainter(
            buckets: _buckets(s, totalSec),
            barHeight: barHeight,
            labels: labels,
            emptyText: s.events.isEmpty ? 'No snoring detected' : null,
          ),
        ),
      ),
    );
  }

  /// Fraction of each stretch of the night covered by snoring episodes.
  static List<double> _buckets(SleepSession s, double totalSec) {
    final n = (totalSec / 60).ceil().clamp(1, maxBars);
    final size = totalSec / n;
    final out = List<double>.filled(n, 0);
    for (final ep in s.episodes()) {
      final first = (ep.start / size).floor().clamp(0, n - 1);
      final last = (ep.end / size).floor().clamp(0, n - 1);
      for (var b = first; b <= last; b++) {
        final overlap =
            math.min(ep.end, (b + 1) * size) - math.max(ep.start, b * size);
        if (overlap > 0) out[b] += overlap / size;
      }
    }
    return out;
  }
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.buckets,
    required this.barHeight,
    required this.labels,
    required this.emptyText,
  });

  final List<double> buckets;
  final double barHeight;

  /// Position across the chart (0–1) and text.
  final List<(double, String)> labels;
  final String? emptyText;

  static const _gap = 3.0;
  static const _minBar = 3.0;
  static const _labelStyle =
      TextStyle(color: AmberColors.textMuted, fontSize: 11);

  @override
  void paint(Canvas canvas, Size size) {
    final n = buckets.length;
    final peak = buckets.fold(0.0, math.max);
    final barW = math.max(1.0, (size.width - _gap * (n - 1)) / n);
    final paint = Paint();
    for (var i = 0; i < n; i++) {
      final v = peak <= 0 ? 0.0 : buckets[i] / peak;
      final h = math.max(_minBar, v * barHeight);
      paint.color = v > 0.52
          ? AmberColors.accent
          : v > 0.21
              ? AmberColors.accentMid
              : AmberColors.accentDeep;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * (barW + _gap), barHeight - h, barW, h),
          const Radius.circular(2),
        ),
        paint,
      );
    }

    final empty = emptyText;
    if (empty != null) {
      final tp = _layout(empty, 13);
      tp.paint(canvas,
          Offset((size.width - tp.width) / 2, (barHeight - tp.height) / 2));
    }

    // Hour labels, kept inside the chart and apart from each other.
    var lastRight = double.negativeInfinity;
    for (final (pos, text) in labels) {
      final tp = _layout(text, 11);
      final x = (pos * size.width - tp.width / 2)
          .clamp(0.0, math.max(0.0, size.width - tp.width))
          .toDouble();
      if (x < lastRight + 8) continue;
      tp.paint(canvas, Offset(x, barHeight + 8));
      lastRight = x + tp.width;
    }
  }

  TextPainter _layout(String text, double fontSize) => TextPainter(
        text: TextSpan(
            text: text, style: _labelStyle.copyWith(fontSize: fontSize)),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      !listEquals(old.buckets, buckets) ||
      !listEquals(old.labels, labels) ||
      old.emptyText != emptyText ||
      old.barHeight != barHeight;
}
