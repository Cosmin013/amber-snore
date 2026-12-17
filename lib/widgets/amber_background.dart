import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Near-black screen background with a warm amber glow rising from the bottom
/// and a scatter of faint stars across the top.
class AmberBackground extends StatelessWidget {
  const AmberBackground({super.key, required this.child});

  final Widget child;

  /// Height of the glow, in logical pixels from the bottom.
  static const glowHeight = 300.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final stop = math.min(1.0, glowHeight / math.max(c.maxHeight, 1));
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: const [AmberColors.glow, AmberColors.background],
            stops: [0, stop],
          ),
        ),
        // The stars stay put while content scrolls or updates over them.
        child: CustomPaint(
          painter: const _StarsPainter(),
          isComplex: true,
          child: RepaintBoundary(child: child),
        ),
      );
    });
  }
}

/// Stars from the design: x, y, radius and opacity on a 390-wide screen.
const _stars = <(double, double, double, double)>[
  (173, 85, 1.6, 0.25),
  (45, 428, 0.8, 0.5),
  (306, 37, 1, 0.25),
  (52, 230, 1.6, 0.25),
  (131, 54, 1.6, 0.25),
  (297, 71, 1, 0.25),
  (303, 307, 1.6, 0.25),
  (293, 447, 1, 0.5),
  (222, 81, 0.8, 0.5),
  (357, 100, 0.8, 0.35),
  (198, 57, 0.8, 0.25),
  (324, 113, 1.6, 0.7),
  (168, 246, 1.6, 0.5),
  (161, 135, 1, 0.35),
  (49, 302, 1.2, 0.7),
  (183, 381, 1.6, 0.5),
  (68, 270, 1.6, 0.35),
  (258, 223, 0.8, 0.25),
  (168, 182, 1.2, 0.7),
  (304, 416, 1.6, 0.25),
  (55, 146, 1.6, 0.25),
  (39, 382, 1.2, 0.7),
  (153, 374, 1.6, 0.5),
  (19, 244, 1.2, 0.35),
  (260, 38, 1, 0.5),
  (74, 386, 1, 0.7),
];

/// Four-point amber sparkles among the stars.
const _sparkles = <(double, double)>[(318, 150), (64, 402), (352, 436)];

class _StarsPainter extends CustomPainter {
  const _StarsPainter();

  static const _designWidth = 390.0;

  @override
  void paint(Canvas canvas, Size size) {
    // Spread across wider screens; keep the vertical layout as designed.
    final sx = size.width / _designWidth;
    final paint = Paint();
    for (final (x, y, r, a) in _stars) {
      paint.color = AmberColors.star.withValues(alpha: a);
      canvas.drawCircle(Offset(x * sx, y), r, paint);
    }
    paint.color = AmberColors.accent.withValues(alpha: 0.75);
    for (final (x, y) in _sparkles) {
      final cx = x * sx;
      const arm = 5.0, waist = 1.2;
      canvas.drawPath(
        Path()
          ..moveTo(cx, y - arm)
          ..lineTo(cx + waist, y - waist)
          ..lineTo(cx + arm, y)
          ..lineTo(cx + waist, y + waist)
          ..lineTo(cx, y + arm)
          ..lineTo(cx - waist, y + waist)
          ..lineTo(cx - arm, y)
          ..lineTo(cx - waist, y - waist)
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_StarsPainter old) => false;
}

/// One concentric ring: diameter and stroke opacity.
typedef Ring = ({double diameter, double opacity});

/// Concentric amber rings drawn around the centre of [child], spilling
/// outside its bounds (like ripples of sound around the moon).
class AmberRings extends StatelessWidget {
  const AmberRings({
    super.key,
    required this.rings,
    this.child = const SizedBox.shrink(),
    this.fadeStart,
    this.fadeEnd,
  });

  /// Strong rings, used on Home and History.
  static const bright = <Ring>[
    (diameter: 300, opacity: 0.55),
    (diameter: 400, opacity: 0.32),
    (diameter: 520, opacity: 0.16),
  ];

  /// Softer rings for the recording screen, which stays on all night.
  static const soft = <Ring>[
    (diameter: 310, opacity: 0.35),
    (diameter: 410, opacity: 0.18),
    (diameter: 530, opacity: 0.08),
  ];

  final List<Ring> rings;
  final Widget child;

  /// If set, rings fade out between these distances below the centre.
  final double? fadeStart;
  final double? fadeEnd;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _RingsPainter(rings, fadeStart, fadeEnd),
      child: child,
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.rings, this.fadeStart, this.fadeEnd);

  final List<Ring> rings;
  final double? fadeStart;
  final double? fadeEnd;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (final r in rings) {
      final color = AmberColors.accent.withValues(alpha: r.opacity);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = color;
      final fs = fadeStart, fe = fadeEnd;
      if (fs != null && fe != null) {
        // Opaque from the top of the ring down to centre + fs, then fading
        // to nothing at centre + fe.
        final top = c.dy - r.diameter / 2;
        final len = c.dy + fe - top;
        paint.shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color, color, color.withValues(alpha: 0)],
          stops: [0, ((c.dy + fs - top) / len).clamp(0.0, 1.0), 1],
        ).createShader(Rect.fromLTWH(c.dx - 1, top, 2, len));
      }
      canvas.drawCircle(c, r.diameter / 2, paint);
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.rings != rings ||
      old.fadeStart != fadeStart ||
      old.fadeEnd != fadeEnd;
}
