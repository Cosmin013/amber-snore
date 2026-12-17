import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The crescent moon from the design (24×24 viewBox):
/// `M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z`.
Path _moonPath() => Path()
  ..moveTo(21, 12.8)
  ..arcToPoint(const Offset(11.2, 3),
      radius: const Radius.circular(9), largeArc: true, clockwise: true)
  ..relativeArcToPoint(const Offset(9.8, 9.8),
      radius: const Radius.circular(7), clockwise: false)
  ..close();

/// Crescent moon icon, outlined or filled.
class MoonIcon extends StatelessWidget {
  const MoonIcon({
    super.key,
    this.size = 24,
    this.color = AmberColors.accent,
    this.filled = false,
  });

  final double size;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) => _SvgLike(
        size: size,
        paint: (canvas) {
          canvas.drawPath(
            _moonPath(),
            Paint()
              ..color = color
              ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
              ..strokeWidth = 2
              ..strokeJoin = StrokeJoin.round
              ..strokeCap = StrokeCap.round,
          );
        },
      );
}

/// Five vertical bars of different heights (History tab icon).
class BarsIcon extends StatelessWidget {
  const BarsIcon({super.key, this.size = 24, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => _SvgLike(
        size: size,
        paint: (canvas) {
          final p = Paint()
            ..color = color
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round;
          const bars = [
            (4.0, 10.0, 14.0),
            (8.0, 6.0, 18.0),
            (12.0, 9.0, 15.0),
            (16.0, 4.0, 20.0),
            (20.0, 10.0, 14.0)
          ];
          for (final (x, y0, y1) in bars) {
            canvas.drawLine(Offset(x, y0), Offset(x, y1), p);
          }
        },
      );
}

/// The amber logo mark: a filled moon inside two fading rings.
class AmberMark extends StatelessWidget {
  const AmberMark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _MarkPainter(),
      );
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32);
    const c = Offset(16, 16);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(
        c, 14.5, ring..color = AmberColors.accent.withValues(alpha: 0.35));
    canvas.drawCircle(
        c, 10.5, ring..color = AmberColors.accent.withValues(alpha: 0.7));
    canvas
      ..translate(9.5, 9.5)
      ..scale(0.55)
      ..drawPath(_moonPath(), Paint()..color = AmberColors.accent);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => false;
}

/// Logo mark plus the "amber" wordmark.
class AmberWordmark extends StatelessWidget {
  const AmberWordmark({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'amber',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AmberMark(),
          const SizedBox(width: 8),
          Text(
            'amber',
            style: displayStyle(22,
                color: AmberColors.accent, letterSpacing: -0.5),
          ),
        ],
      ),
    );
  }
}

/// Paints in a 24×24 coordinate space scaled to [size].
class _SvgLike extends StatelessWidget {
  const _SvgLike({required this.size, required this.paint});

  final double size;
  final void Function(Canvas canvas) paint;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _Painter(paint),
      );
}

class _Painter extends CustomPainter {
  _Painter(this.draw);

  final void Function(Canvas canvas) draw;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    draw(canvas);
  }

  @override
  bool shouldRepaint(_Painter old) => true;
}
