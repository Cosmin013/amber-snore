import 'package:material_ui/material_ui.dart';

import '../models/sleep_session.dart';
import '../services/clip_player.dart';
import '../services/session_store.dart';
import '../theme.dart';
import '../util/format.dart';
import '../widgets/amber_background.dart';
import '../widgets/clip_tile.dart';
import '../widgets/confirm_delete.dart';
import '../widgets/mini_bars.dart';
import 'session_detail_screen.dart';

/// Past nights, newest first, with each night's first clips.
/// Refreshes when nights are saved or deleted.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  /// Clips listed per night; the rest are on the night's detail screen.
  static const clipsPerNight = 3;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _store = SessionStore.instance;
  final _player = ClipPlayer();

  /// Nights newest first, each with its stats (computed once per load).
  List<_Night>? _nights;

  @override
  void initState() {
    super.initState();
    _store.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _store.changes.removeListener(_load);
    _player.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final sessions = await _store.loadAll();
    final nights = [
      for (final s in sessions) (session: s, stats: NightStats.of(s)),
    ];
    if (mounted) setState(() => _nights = nights);
  }

  Future<void> _openSession(SleepSession s) async {
    await _player.stop();
    if (!mounted) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SessionDetailScreen(session: s)),
    );
  }

  Future<void> _deleteAllClips(List<_Night> nights) async {
    final count = nights.fold(0, (n, night) => n + night.session.clips.length);
    if (!await confirmDelete(context,
        title: 'Delete all clips?',
        message: 'All $count ${count == 1 ? 'recording' : 'recordings'} '
            'will be removed from this device, including ones marked '
            '“Not a snore”. Your nights and their stats stay.',
        action: 'Delete all')) {
      return;
    }
    await _player.stop();
    await _store.deleteAllClips([for (final n in nights) n.session]);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final nights = _nights;
    return AmberBackground(
      child: Stack(
        children: [
          // Rings rippling out from the top-right corner.
          const Positioned(
            right: 60,
            top: 40,
            child: AmberRings(rings: [
              (diameter: 220, opacity: 0.55),
              (diameter: 340, opacity: 0.32),
              (diameter: 480, opacity: 0.16),
            ]),
          ),
          if (nights == null)
            const Center(child: CircularProgressIndicator())
          else
            // Content scrolls out of sight below the status bar.
            Padding(
              padding: EdgeInsets.only(top: pad.top),
              child: ListView(
                padding: EdgeInsets.fromLTRB(24, 12, 24, pad.bottom + 24),
                children: [
                  Text('History',
                      style: displayStyle(36,
                          color: AmberColors.accent,
                          height: 44 / 36,
                          letterSpacing: -0.5)),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          switch (nights.length) {
                            0 => 'No nights yet',
                            1 => 'Your first night',
                            < 7 => 'Last ${nights.length} nights',
                            _ => 'Last 7 nights',
                          },
                          style: const TextStyle(
                              fontSize: 14,
                              height: 20 / 14,
                              color: AmberColors.textMuted),
                        ),
                      ),
                      if (nights.any((n) => n.session.clips.isNotEmpty))
                        TextButton.icon(
                          onPressed: () => _deleteAllClips(nights),
                          style: TextButton.styleFrom(
                            foregroundColor: AmberColors.textMuted,
                            textStyle: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          icon:
                              const Icon(Icons.delete_sweep_outlined, size: 18),
                          label: const Text('Delete all clips'),
                        ),
                    ],
                  ),
                  if (nights.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 32),
                      child: Text(
                        'Start a night from Home. Each night’s snoring and '
                        'clips will be listed here.',
                        style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: AmberColors.textMuted),
                      ),
                    )
                  else ...[
                    const SizedBox(height: 20),
                    _WeekCard(nights: nights.take(7).toList()),
                    for (var i = 0; i < nights.length; i++)
                      _NightSection(
                        night: nights[i],
                        player: _player,
                        onOpen: () => _openSession(nights[i].session),
                        showClipNote: i == 0,
                      ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

typedef _Night = ({SleepSession session, NightStats stats});

/// Snoring minutes for the latest nights, with the average.
class _WeekCard extends StatelessWidget {
  const _WeekCard({required List<_Night> nights}) : _newestFirst = nights;

  final List<_Night> _newestFirst;

  @override
  Widget build(BuildContext context) {
    final nights = _newestFirst.reversed.toList();
    final avgSec = nights.fold(0.0, (sum, n) => sum + n.stats.snoringSeconds) /
        nights.length;
    final bars = [
      for (var i = 0; i < nights.length; i++)
        (
          label: fmtWeekdayLetter(nights[i].session.start),
          value: nights[i].stats.snoringSeconds / 60,
          highlight: i == nights.length - 1,
        ),
    ];
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: amberCard(radius: 20),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              const Text('Avg per night',
                  style: TextStyle(fontSize: 13, color: AmberColors.textMuted)),
              Text(fmtMinutes(avgSec),
                  style: displayStyle(20, color: AmberColors.accent)),
            ],
          ),
          const SizedBox(height: 14),
          MiniBars(
            bars: bars,
            height: 96,
            gap: 12,
            semanticsLabel: 'Snoring per night: ${[
              for (final n in nights)
                '${fmtDate(n.session.start)} '
                    '${fmtMinutes(n.stats.snoringSeconds)}'
            ].join(', ')}',
          ),
        ],
      ),
    );
  }
}

/// One night: date and totals (tap for details), then its first clips in
/// recording order.
class _NightSection extends StatelessWidget {
  const _NightSection({
    required this.night,
    required this.player,
    required this.onOpen,
    required this.showClipNote,
  });

  final _Night night;
  final ClipPlayer player;
  final VoidCallback onOpen;
  final bool showClipNote;

  @override
  Widget build(BuildContext context) {
    final s = night.session;
    final clips = s.clips;
    final shown = clips.take(HistoryScreen.clipsPerNight).toList();
    final more = clips.length - shown.length;
    final count = '${clips.length} ${clips.length == 1 ? 'clip' : 'clips'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: '${fmtDate(s.start)} '),
                      const TextSpan(
                          text: '›',
                          style: TextStyle(color: AmberColors.accent)),
                    ]),
                    style: displayStyle(16, weight: FontWeight.w500),
                  ),
                ),
                Text('${fmtMinutes(night.stats.snoringSeconds)} · $count',
                    style: const TextStyle(
                        fontSize: 13, color: AmberColors.textMuted)),
              ],
            ),
          ),
        ),
        if (shown.isEmpty)
          const Text('No clips saved this night.',
              style: TextStyle(fontSize: 13, color: AmberColors.textMuted))
        else
          for (final clip in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ClipTile(
                key: ValueKey(clip.fileName),
                session: s,
                clip: clip,
                player: player,
              ),
            ),
        if (more > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onOpen,
              style: TextButton.styleFrom(
                foregroundColor: AmberColors.accent,
                padding: EdgeInsets.zero,
                textStyle:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              child: Text('All $count →'),
            ),
          ),
        if (showClipNote && shown.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Deleting a clip frees up space. Its snore time stays in your '
              'stats. If a clip isn’t snoring, tap “Not a snore” to take it '
              'out of your stats; the recording is kept until you delete it.',
              style: TextStyle(
                  fontSize: 12, height: 17 / 12, color: AmberColors.textMuted),
            ),
          ),
      ],
    );
  }
}
