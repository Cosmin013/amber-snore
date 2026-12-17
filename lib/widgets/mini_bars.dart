import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// One labelled bar.
typedef MiniBar = ({String label, double value, bool highlight});

/// Small rounded bar chart with labels underneath (Home and History).
class MiniBars extends StatelessWidget {
  const MiniBars({
    super.key,
    required this.bars,
    required this.height,
    this.gap = 10,
    this.semanticsLabel,
  });

  final List<MiniBar> bars;

  /// Total height including labels.
  final double height;
  final double gap;
  final String? semanticsLabel;

  static const _labelHeight = 20.0;

  /// Bars never get wider than this, so a short night isn't one huge slab.
  static const _maxBarWidth = 36.0;

  @override
  Widget build(BuildContext context) {
    final maxValue = bars.fold(0.0, (m, b) => math.max(m, b.value));
    final barMax = height - _labelHeight;
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: semanticsLabel != null,
      child: SizedBox(
        height: height,
        child: LayoutBuilder(builder: (context, c) {
          final fill = (c.maxWidth - gap * (bars.length - 1)) / bars.length;
          final barWidth = math.min(fill, _maxBarWidth);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < bars.length; i++) ...[
                if (i > 0) SizedBox(width: gap),
                SizedBox(
                  width: barWidth,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: maxValue <= 0
                            ? 4
                            : math.max(4, barMax * bars[i].value / maxValue),
                        decoration: BoxDecoration(
                          color: bars[i].highlight
                              ? AmberColors.accent
                              : AmberColors.accentDim,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: _labelHeight - 6,
                        child: Text(
                          bars[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.2,
                            color: AmberColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        }),
      ),
    );
  }
}
