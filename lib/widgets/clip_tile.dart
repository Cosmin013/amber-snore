import 'package:material_ui/material_ui.dart';

import '../models/sleep_session.dart';
import '../services/clip_player.dart';
import '../services/session_store.dart';
import '../theme.dart';
import '../util/format.dart';
import 'confirm_delete.dart';

/// One saved snore clip: play/pause, time and length, "Not a snore" and
/// delete. Clips marked as not snoring are shown greyed out.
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
    final notSnore = clip.notSnore;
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
                    backgroundColor: notSnore
                        ? AmberColors.textMuted.withValues(alpha: 0.35)
                        : AmberColors.accent,
                    foregroundColor:
                        notSnore ? AmberColors.text : AmberColors.button,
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
                child: Opacity(
                  opacity: notSnore ? 0.5 : 1,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        time,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AmberColors.text,
                          decoration:
                              notSnore ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        notSnore
                            ? '${fmtClipLength(clip.durationSec)} · Not a snore'
                            : fmtClipLength(clip.durationSec),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, color: AmberColors.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: notSnore
                    ? 'Count clip from $time as snoring again'
                    : 'Not a snore: stop counting clip from $time',
                onPressed: () =>
                    markNotSnoreWithUndo(context, session, clip, !notSnore),
                icon: Icon(notSnore ? Icons.undo : Icons.block,
                    size: 20, color: AmberColors.textMuted),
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

/// After confirmation, removes a clip and offers Undo; the audio file is
/// deleted once the message goes away without Undo.
Future<void> deleteClipWithUndo(
  BuildContext context,
  SleepSession session,
  SnoreClip clip,
  ClipPlayer player,
) async {
  final store = SessionStore.instance;
  final messenger = ScaffoldMessenger.of(context);
  if (!await confirmDeleteClip(context)) return;
  if (player.isCurrent(clip)) await player.stop();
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

/// Marks a clip as not snoring (or, with [notSnore] false, as snoring
/// again), which updates the night's stats, and offers Undo. The clip and
/// its audio are kept either way.
Future<void> markNotSnoreWithUndo(
  BuildContext context,
  SleepSession session,
  SnoreClip clip,
  bool notSnore,
) async {
  final store = SessionStore.instance;
  final messenger = ScaffoldMessenger.of(context);
  final updated = await store.setNotSnore(session, clip, notSnore);
  if (updated == null) return;
  messenger.hideCurrentSnackBar();
  final reason = await messenger
      .showSnackBar(
        SnackBar(
          content: Text(notSnore
              ? 'Marked as not a snore. It no longer counts in this night.'
              : 'Counted as snoring again.'),
          persist: false,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(label: 'Undo', onPressed: () {}),
        ),
      )
      .closed;
  if (reason == SnackBarClosedReason.action) {
    await store.setNotSnore(session, updated, !notSnore);
  }
}
