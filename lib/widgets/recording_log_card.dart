import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// A night's recording log (microphone and audio session events, recorder
/// restarts), folded by default. Shown on the night screen in debug mode.
class RecordingLogCard extends StatelessWidget {
  const RecordingLogCard({super.key, required this.lines, required this.path});

  final List<String> lines;

  /// Where the log file is, for copying it off the phone.
  final String path;

  @override
  Widget build(BuildContext context) {
    final restarts = lines.where((l) => l.contains('Restart (')).length;
    return Container(
      decoration: amberCard(),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        // No divider lines around the expanded tile.
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          leading: const Icon(Icons.receipt_long_outlined,
              size: 18, color: AmberColors.accent),
          title: const Text('Recording log',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AmberColors.text)),
          subtitle: Text(
              '${lines.length} ${lines.length == 1 ? 'event' : 'events'}, '
              '$restarts ${restarts == 1 ? 'restart' : 'restarts'}',
              style:
                  const TextStyle(fontSize: 12, color: AmberColors.textMuted)),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SelectableText(
              lines.join('\n'),
              style: const TextStyle(
                  fontSize: 11, height: 1.5, color: AmberColors.textSoft),
            ),
            const SizedBox(height: 8),
            SelectableText(path,
                style: const TextStyle(
                    fontSize: 11, color: AmberColors.textMuted)),
          ],
        ),
      ),
    );
  }
}
