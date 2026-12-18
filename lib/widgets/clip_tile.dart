import 'package:material_ui/material_ui.dart';

import '../models/sleep_session.dart';
import '../services/clip_player.dart';
import '../services/session_store.dart';
import '../theme.dart';
import '../util/format.dart';
import 'confirm_delete.dart';

/// One saved snore clip: play/pause, time and length, "Not a snore" and
/// delete.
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

  /// After confirmation, deletes the clip and its audio. With [notSnore],
  /// its snores are removed from the night's stats too.
  Future<void> _delete(BuildContext context, {required bool notSnore}) async {
    final ok = notSnore
        ? await confirmDelete(context,
            title: 'Not a snore?',
            message: 'The recording will be deleted, and its snoring will no '
                'longer count in this night’s stats.',
            action: 'Remove')
        : await confirmDelete(context,
            title: 'Delete this clip?',
            message: 'The recording will be removed from this device. Its '
                'snore time stays in your stats. If it isn’t snoring, use '
                '“Not a snore” instead.');
    if (!ok) return;
    if (player.isCurrent(clip)) await player.stop();
    await SessionStore.instance.deleteClip(session, clip, notSnore: notSnore);
  }

  @override
  Widget build(BuildContext context) {
    final time = fmtTime(context, session.timeAt(clip.offsetSec));
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final playing = player.isPlaying(clip);
        return Container(
          height: 64,
          padding: const EdgeInsets.fromLTRB(10, 0, 0, 0),
          decoration: amberCard(),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 44,
                child: IconButton.filled(
                  tooltip: playing
                      ? 'Pause clip from $time'
                      : 'Play clip from $time',
                  onPressed: () => _play(context),
                  style: IconButton.styleFrom(
                    backgroundColor: AmberColors.accent,
                    foregroundColor: AmberColors.button,
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AmberColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      fmtClipLength(clip.durationSec),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13, color: AmberColors.textMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Not a snore: remove clip from $time from the stats',
                onPressed: () => _delete(context, notSnore: true),
                icon: const Icon(Icons.block,
                    size: 20, color: AmberColors.textMuted),
              ),
              IconButton(
                tooltip: 'Delete clip from $time',
                onPressed: () => _delete(context, notSnore: false),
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
