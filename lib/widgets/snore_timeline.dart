import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sleep_session.dart';
import '../theme.dart';
import '../util/format.dart';

/// Graph of the night: for each stretch of time, the percentage of it spent
/// snoring (0–100 %), as an amber line over a filled area, with hour labels
/// underneath.
class SnoreTimeline extends StatelessWidget {
  const SnoreTimeline({
    super.key,
    required this.session,
    required this.stats,
    this.chartHeight = 96,
  });

  final SleepSession session;

  /// [session]'s stats, computed by the screen.
  final NightStats stats;

  /// Height of the plot, without the hour labels.
  final double chartHeight;

  /// Points for a full night (10-minute stretches over 8 hours); short
  /// nights get one per minute.
  static const maxPoints = 48;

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

    final episodes = stats.episodes;
    final shares = _shares(episodes, totalSec);
    final peak = shares.fold(0.0, math.max);
    return Semantics(
      label: episodes.isEmpty
          ? 'No snoring detected'
          : 'Snoring through the night: '
              '${fmtMinutes(stats.snoringSeconds)} in '
              'total, at most ${(peak * 100).round()} percent of any '
              '${fmtMinutes(totalSec / shares.length)} stretch',
      excludeSemantics: true,
      child: SizedBox(
        height: chartHeight + _labelHeight,
        width: double.infinity,
        child: CustomPaint(
          painter: _TimelinePainter(
            shares: shares,
            chartHeight: chartHeight,
            labels: labels,
            emptyText: episodes.isEmpty ? 'No snoring detected' : null,
          ),
        ),
      ),
    );
  }

  /// Share (0–1) of each stretch of the night covered by [episodes].
  static List<double> _shares(List<Episode> episodes, double totalSec) {
    final n = (totalSec / 60).ceil().clamp(1, maxPoints);
    final size = totalSec / n;
    final out = List<double>.filled(n, 0);
    for (final ep in episodes) {
      final first = (ep.start / size).floor().clamp(0, n - 1);
      final last = (ep.end / size).floor().clamp(0, n - 1);
      for (var b = first; b <= last; b++) {
        final overlap =
            math.min(ep.end, (b + 1) * size) - math.max(ep.start, b * size);
        if (overlap > 0) out[b] += overlap / size;
      }
    }
    return [for (final v in out) v.clamp(0.0, 1.0).toDouble()];
  }
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.shares,
    required this.chartHeight,
    required this.labels,
    required this.emptyText,
  });

  final List<double> shares;
  final double chartHeight;

  /// Position across the night (0–1) and text.
  final List<(double, String)> labels;
  final String? emptyText;

  /// Room on the left for the percentage labels.
  static const _axisWidth = 34.0;

  /// Keeps the 100 % line and its label from being cut off at the top.
  static const _top = 6.0;
  static const _labelStyle =
      TextStyle(color: AmberColors.textMuted, fontSize: 11);

  @override
  void paint(Canvas canvas, Size size) {
    final left = _axisWidth;
    final width = math.max(1.0, size.width - left);
    final plotH = chartHeight - _top;
    double y(double share) => _top + plotH * (1 - share);

    // Grid lines and percentage labels at 0, 50 and 100 %.
    final grid = Paint()
      ..color = AmberColors.textMuted.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    for (final pct in const [0, 50, 100]) {
      final gy = y(pct / 100);
      canvas.drawLine(Offset(left, gy), Offset(size.width, gy), grid);
      final tp = _layout('$pct%', 11);
      tp.paint(canvas, Offset(left - 6 - tp.width, gy - tp.height / 2));
    }

    // Each share sits in the middle of its stretch; the line runs edge to
    // edge, holding the first and last values.
    final n = shares.length;
    final points = [
      Offset(left, y(shares.first)),
      for (var i = 0; i < n; i++)
        Offset(left + width * (i + 0.5) / n, y(shares[i])),
      Offset(left + width, y(shares.last)),
    ];
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }
    final area = Path.from(line)
      ..lineTo(left + width, y(0))
      ..lineTo(left, y(0))
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AmberColors.accent.withValues(alpha: 0.45),
            AmberColors.accentDeep.withValues(alpha: 0.05),
          ],
        ).createShader(Rect.fromLTWH(left, _top, width, plotH)),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = AmberColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    final empty = emptyText;
    if (empty != null) {
      final tp = _layout(empty, 13);
      tp.paint(
          canvas,
          Offset(
              left + (width - tp.width) / 2, _top + (plotH - tp.height) / 2));
    }

    // Hour labels, kept inside the chart and apart from each other.
    var lastRight = double.negativeInfinity;
    for (final (pos, text) in labels) {
      final tp = _layout(text, 11);
      final x = (left + pos * width - tp.width / 2)
          .clamp(left, math.max(left, size.width - tp.width))
          .toDouble();
      if (x < lastRight + 8) continue;
      tp.paint(canvas, Offset(x, chartHeight + 8));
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
      !listEquals(old.shares, shares) ||
      !listEquals(old.labels, labels) ||
      old.emptyText != emptyText ||
      old.chartHeight != chartHeight;
}
