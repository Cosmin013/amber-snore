import 'package:material_ui/material_ui.dart';

import '../models/sleep_session.dart';
import '../services/clip_player.dart';
import '../services/session_store.dart';
import '../theme.dart';
import '../util/format.dart';

Color clipLevelColor(ClipLevel level) => switch (level) {
      ClipLevel.loud => AmberColors.accent,
      ClipLevel.medium => AmberColors.textSoft,
      ClipLevel.quiet => AmberColors.textMuted,
    };

/// One saved snore clip: play button, time, length and loudness, delete.
class ClipTile extends StatelessWidget {
  const ClipTile({
    super.key,
    required this.session,
    required this.clip,
    required this.player,
  });

  final SleepSession session;
  final SnoreClip clip;
  final ClipPlayer player;

  Future<void> _play(BuildContext context) async {
    try {
      await player.toggle(clip);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not play recording: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final time = fmtTime(context, session.timeAt(clip.offsetSec));
    final level = session.clipLevel(clip);
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final playing = player.isPlaying(clip);
        return Container(
          height: 64,
          padding: const EdgeInsets.fromLTRB(10, 0, 8, 0),
          decoration: amberCard(),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 44,
                child: IconButton.filled(
                  tooltip:
                      playing ? 'Stop clip from $time' : 'Play clip from $time',
                  onPressed: () => _play(context),
                  style: IconButton.styleFrom(
                    backgroundColor: AmberColors.accent,
                    foregroundColor: AmberColors.button,
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(
                    playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      time,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AmberColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        style: const TextStyle(
                            fontSize: 13, color: AmberColors.textMuted),
                        children: [
                          TextSpan(
                              text: '${fmtClipLength(SnoreClip.lengthSec)} · '),
                          TextSpan(
                            text: level.label,
                            style: TextStyle(color: clipLevelColor(level)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Delete clip from $time',
                onPressed: () =>
                    deleteClipWithUndo(context, session, clip, player),
                icon: const Icon(Icons.delete_outline,
                    size: 20, color: AmberColors.textMuted),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Removes a clip right away and offers Undo; the audio file is deleted once
/// the message goes away without Undo.
Future<void> deleteClipWithUndo(
  BuildContext context,
  SleepSession session,
  SnoreClip clip,
  ClipPlayer player,
) async {
  final store = SessionStore.instance;
  final messenger = ScaffoldMessenger.of(context);
  if (player.isPlaying(clip)) await player.stop();
  final index = await store.removeClip(session, clip);
  if (index < 0) return;
  messenger.hideCurrentSnackBar();
  final reason = await messenger
      .showSnackBar(
        SnackBar(
          content: const Text('Clip deleted'),
          persist: false,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(label: 'Undo', onPressed: () {}),
        ),
      )
      .closed;
  if (reason == SnackBarClosedReason.action) {
    await store.restoreClip(session, clip, index);
  } else {
    await store.purgeClip(clip);
  }
}
