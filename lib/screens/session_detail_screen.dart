import 'package:material_ui/material_ui.dart';

import '../models/sleep_session.dart';
import '../services/clip_player.dart';
import '../services/debug_mode.dart';
import '../services/night_debug_log.dart';
import '../services/recording_log.dart';
import '../services/session_store.dart';
import '../theme.dart';
import '../util/format.dart';
import '../widgets/amber_background.dart';
import '../widgets/clip_tile.dart';
import '../widgets/confirm_delete.dart';
import '../widgets/night_debug_section.dart';
import '../widgets/recording_log_card.dart';
import '../widgets/snore_timeline.dart';

/// Night recap: one night's stats, its chart and its saved clips.
class SessionDetailScreen extends StatefulWidget {
  const SessionDetailScreen({super.key, required this.session});

  final SleepSession session;

  /// Clips (earliest first) listed before "See all".
  static const clipsShown = 3;

  @override
  State<SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends State<SessionDetailScreen> {
  final _player = ClipPlayer();
  final _store = SessionStore.instance;
  bool _showAllClips = false;

  /// Full-night recording and loudness log, for nights recorded in debug mode.
  NightDebugData? _debug;

  /// The night's recording log, shown in debug mode.
  ({List<String> lines, String path})? _log;

  @override
  void initState() {
    super.initState();
    _store.debugDir(widget.session.id).then(NightDebugData.load).then((d) {
      if (mounted && d != null) setState(() => _debug = d);
    });
    if (DebugMode.enabled.value) _loadLog();
    // Clip deletions change the session in place.
    _store.changes.addListener(_refresh);
  }

  Future<void> _loadLog() async {
    final file = await _store.recordingLog(widget.session.id);
    final lines = await RecordingLog.read(file);
    if (mounted && lines.isNotEmpty) {
      setState(() => _log = (lines: lines, path: file.path));
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store.changes.removeListener(_refresh);
    _player.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (!await confirmDeleteNight(context)) return;
    await _player.stop();
    await _store.delete(widget.session);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final pad = MediaQuery.paddingOf(context);
    final loudest = s.loudestEvent;
    final clips = s.clipsByTime();
    final shown = _showAllClips
        ? clips
        : clips.take(SessionDetailScreen.clipsShown).toList();
    final count = '${clips.length} ${clips.length == 1 ? 'clip' : 'clips'}';

    return AmberBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            // Rings rippling out from the top-right corner.
            const Positioned(
              right: 50,
              top: 60,
              child: AmberRings(rings: [
                (diameter: 220, opacity: 0.45),
                (diameter: 340, opacity: 0.25),
                (diameter: 480, opacity: 0.12),
              ]),
            ),
            // Content scrolls out of sight below the status bar.
            Padding(
              padding: EdgeInsets.only(top: pad.top),
              child: ListView(
                padding: EdgeInsets.fromLTRB(24, 4, 24, pad.bottom + 24),
                children: [
                  Row(
                    children: [
                      Transform.translate(
                        offset: const Offset(-12, 0),
                        child: IconButton(
                          tooltip: 'Back',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.chevron_left,
                              size: 28, color: AmberColors.accent),
                        ),
                      ),
                      Transform.translate(
                        offset: const Offset(-12, 0),
                        child: Text(fmtDate(s.start),
                            style: const TextStyle(
                                fontSize: 14, color: AmberColors.textMuted)),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Delete night',
                        onPressed: _delete,
                        icon: const Icon(Icons.delete_outline,
                            color: AmberColors.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('Night recap',
                      style: displayStyle(32,
                          color: AmberColors.accent,
                          height: 40 / 32,
                          letterSpacing: -0.5)),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 10,
                          children: [
                            Text(fmtTime(context, s.start),
                                style:
                                    displayStyle(22, weight: FontWeight.w500)),
                            const Icon(Icons.arrow_forward,
                                size: 18,
                                color: AmberColors.accent,
                                semanticLabel: 'to'),
                            Text(fmtTime(context, s.end),
                                style:
                                    displayStyle(22, weight: FontWeight.w500)),
                          ],
                        ),
                      ),
                      Text(fmtDuration(s.duration),
                          style: const TextStyle(
                              fontSize: 14, color: AmberColors.textMuted)),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _StatGrid(session: s),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: amberCard(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            const Expanded(
                              child: Text('Through the night',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AmberColors.text)),
                            ),
                            if (loudest != null)
                              Text(
                                'loudest at '
                                '${fmtTime(context, s.timeAt(loudest.offsetSec))}',
                                style: const TextStyle(
                                    fontSize: 12, color: AmberColors.textMuted),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SnoreTimeline(session: s),
                      ],
                    ),
                  ),
                  if (_debug case final debug?) ...[
                    const SizedBox(height: 12),
                    NightDebugSection(session: s, data: debug, player: _player),
                  ],
                  if (_log case final log?) ...[
                    const SizedBox(height: 12),
                    RecordingLogCard(lines: log.lines, path: log.path),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text('Recordings',
                            style: displayStyle(18, weight: FontWeight.w500)),
                      ),
                      Text('$count saved',
                          style: const TextStyle(
                              fontSize: 13, color: AmberColors.textMuted)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (clips.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('No recordings this night.',
                          style: TextStyle(color: AmberColors.textMuted)),
                    )
                  else
                    for (final clip in shown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ClipTile(
                          key: ValueKey(clip.fileName),
                          session: s,
                          clip: clip,
                          player: _player,
                        ),
                      ),
                  if (clips.length > shown.length)
                    TextButton(
                      onPressed: () => setState(() => _showAllClips = true),
                      style: TextButton.styleFrom(
                        foregroundColor: AmberColors.accent,
                        minimumSize: const Size.fromHeight(44),
                        textStyle: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      child: Text('See all $count →'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Six tiles in two columns: snoring time, share of the night, snores,
/// snores per hour, loudness and episodes.
class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.session});

  final SleepSession session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final minutes = fmtMinutes(s.snoringSeconds).split(' ');
    final pct = s.snorePercent;
    final tiles = [
      _Stat(
        label: 'Snoring time',
        value: minutes.first,
        unit: minutes.last,
        highlight: true,
      ),
      _Stat(
        label: 'Of the night',
        value: pct > 0 && pct < 10
            ? pct.toStringAsFixed(1)
            : pct.toStringAsFixed(0),
        unit: '%',
      ),
      _Stat(label: 'Snores', value: '${s.events.length}'),
      _Stat(label: 'Per hour', value: s.eventsPerHour.toStringAsFixed(0)),
      _Stat(
        label: 'Loudness',
        value: s.events.isEmpty ? '–' : ClipLevel.fromDb(s.maxLoudnessDb).label,
      ),
      _Stat(label: 'Episodes', value: '${s.episodes().length}'),
    ];
    return LayoutBuilder(builder: (context, c) {
      const gap = 10.0;
      final w = (c.maxWidth - gap) / 2;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final t in tiles) SizedBox(width: w, child: t)],
      );
    });
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    this.unit,
    this.highlight = false,
  });

  final String label;
  final String value;
  final String? unit;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: amberCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: value),
              if (unit != null)
                TextSpan(
                  text: ' $unit',
                  style: displayStyle(14,
                      weight: FontWeight.w500, color: AmberColors.textMuted),
                ),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: displayStyle(24,
                height: 28 / 24,
                color: highlight ? AmberColors.accent : AmberColors.text),
          ),
          const SizedBox(height: 4),
          Text(label,
              style:
                  const TextStyle(fontSize: 12, color: AmberColors.textMuted)),
        ],
      ),
    );
  }
}
