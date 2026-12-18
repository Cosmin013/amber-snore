import 'package:material_ui/material_ui.dart';

import '../models/sleep_session.dart';
import '../services/clip_player.dart';
import '../services/session_store.dart';
import '../theme.dart';
import '../util/format.dart';
import 'confirm_delete.dart';

/// A "Delete all clips" button for one night. Asks first, then deletes the
/// night's clips and their audio; the night and its stats stay.
class DeleteNightClipsButton extends StatelessWidget {
  const DeleteNightClipsButton({
    super.key,
    required this.session,
    required this.player,
  });

  final SleepSession session;
  final ClipPlayer player;

  Future<void> _delete(BuildContext context) async {
    final count = session.clips.length;
    if (!await confirmDelete(context,
        title: 'Delete all clips?',
        message: 'This night’s $count '
            '${count == 1 ? 'recording' : 'recordings'} will be removed from '
            'this device, including ones marked “Not a snore”. The night '
            'and its stats stay.',
        action: 'Delete all')) {
      return;
    }
    if (session.clips.any(player.isCurrent)) await player.stop();
    await SessionStore.instance.deleteAllClips(session);
  }

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () => _delete(context),
      style: TextButton.styleFrom(
        foregroundColor: AmberColors.textMuted,
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
      label: const Text('Delete all clips'),
    );
  }
}

/// One saved snore clip: play/pause, time and length, "Not a snore" and
/// delete. A clip marked "Not a snore" is greyed out but can still be
/// played, and unmarked.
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

  /// After confirmation, deletes the clip and its audio.
  Future<void> _delete(BuildContext context) async {
    final ok = await confirmDelete(context,
        title: 'Delete this clip?',
        message: clip.notSnore
            ? 'The recording will be removed from this device. Its sounds '
                'stay out of your stats.'
            : 'The recording will be removed from this device. Its snore '
                'time stays in your stats. If it isn’t snoring, use '
                '“Not a snore” instead.');
    if (!ok) return;
    if (player.isCurrent(clip)) await player.stop();
    await SessionStore.instance.deleteClip(session, clip);
  }

  Future<void> _toggleNotSnore() =>
      SessionStore.instance.setNotSnore(session, clip, !clip.notSnore);

  @override
  Widget build(BuildContext context) {
    final time = fmtTime(context, session.timeAt(clip.offsetSec));
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final playing = player.isPlaying(clip);
        final marked = clip.notSnore;
        return Container(
          height: 64,
          clipBehavior: Clip.antiAlias,
          decoration: amberCard(),
          foregroundDecoration: marked
              ? BoxDecoration(
                  color: AmberColors.background.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(16),
                )
              : null,
          child: Material(
            type: MaterialType.transparency,
            // Tapping anywhere on the row plays or pauses, like the play
            // button (which screen readers use instead).
            child: InkWell(
              onTap: () => _play(context),
              excludeFromSemantics: true,
              child: Padding(
                padding: const EdgeInsets.only(left: 10),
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
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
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
                            marked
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
                    IconButton(
                      tooltip: marked
                          ? 'Count clip from $time as snoring again'
                          : 'Not a snore: leave clip from $time out of the stats',
                      isSelected: marked,
                      onPressed: _toggleNotSnore,
                      icon: const Icon(Icons.block,
                          size: 20, color: AmberColors.textMuted),
                      selectedIcon: const Icon(Icons.block,
                          size: 20, color: AmberColors.accent),
                    ),
                    IconButton(
                      tooltip: 'Delete clip from $time',
                      onPressed: () => _delete(context),
                      icon: const Icon(Icons.delete_outline,
                          size: 20, color: AmberColors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
