import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/sleep_session.dart';
import '../services/debug_mode.dart';
import '../services/session_store.dart';
import '../theme.dart';
import '../util/format.dart';
import '../util/links.dart';
import '../widgets/amber_background.dart';
import '../widgets/amber_icons.dart';
import '../widgets/mini_bars.dart';
import 'recording_screen.dart';
import 'session_detail_screen.dart';

/// Home: start the night, and a summary of the latest one.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onShowHistory});

  /// Switches to the History tab.
  final VoidCallback onShowHistory;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _store = SessionStore.instance;
  Sensitivity _sensitivity = Sensitivity.standard;
  SleepSession? _latest;
  bool _loaded = false;

  // Hidden debug toggle: 7 quick taps on the logo.
  int _logoTaps = 0;
  DateTime _lastLogoTap = DateTime(0);

  @override
  void initState() {
    super.initState();
    _store.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _store.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final all = await _store.loadAll();
    if (!mounted) return;
    setState(() {
      _latest = all.isEmpty ? null : all.first;
      _loaded = true;
    });
  }

  Future<void> _startNight() async {
    final session = await Navigator.of(context).push<SleepSession>(
      MaterialPageRoute(
        builder: (_) => RecordingScreen(sensitivity: _sensitivity),
      ),
    );
    if (!mounted || session == null) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => SessionDetailScreen(session: session)),
    );
  }

  Future<void> _onLogoTap() async {
    final now = DateTime.now();
    _logoTaps =
        now.difference(_lastLogoTap).inMilliseconds < 600 ? _logoTaps + 1 : 1;
    _lastLogoTap = now;
    if (_logoTaps < 7) return;
    _logoTaps = 0;
    final on = !DebugMode.enabled.value;
    await DebugMode.set(on);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(on
            ? 'Debug mode on. Nights now record all audio '
                '(about 115 MB per hour) and a loudness log.'
            : 'Debug mode off'),
      ));
  }

  Future<void> _openSettings() async {
    final picked = await showModalBottomSheet<Sensitivity>(
      context: context,
      builder: (_) => _SettingsSheet(initial: _sensitivity),
    );
    if (picked != null) setState(() => _sensitivity = picked);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return AmberBackground(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, pad.top + 12, 24, pad.bottom + 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 44,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: _onLogoTap,
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        child: const AmberWordmark(),
                      ),
                      IconButton(
                        tooltip: 'Settings',
                        onPressed: _openSettings,
                        style: IconButton.styleFrom(
                          backgroundColor:
                              AmberColors.accent.withValues(alpha: 0.12),
                          fixedSize: const Size.square(44),
                        ),
                        icon: const Icon(Icons.settings_outlined,
                            size: 20, color: AmberColors.accent),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 36),
                Center(
                  child: AmberRings(
                    rings: AmberRings.bright,
                    fadeStart: 50,
                    fadeEnd: 204,
                    child: _StartButton(onPressed: _startNight),
                  ),
                ),
                const SizedBox(height: 24),
                const Center(child: _PrivacyPill()),
                const SizedBox(height: 36),
                if (_loaded)
                  _latest == null
                      ? const _NoNights()
                      : _LastNight(
                          session: _latest!,
                          onListen: widget.onShowHistory,
                        ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Big round "Start night" button with a soft amber halo.
class _StartButton extends StatelessWidget {
  const _StartButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 188,
      height: 188,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: AmberColors.accent.withValues(alpha: 0.1),
            spreadRadius: 10,
          ),
        ],
      ),
      child: Material(
        color: AmberColors.startFill,
        shape: const CircleBorder(
          side: BorderSide(color: AmberColors.accent, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const MoonIcon(size: 34),
              const SizedBox(height: 10),
              Text('Start night',
                  style: displayStyle(20, color: AmberColors.accent)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrivacyPill extends StatelessWidget {
  const _PrivacyPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AmberColors.card,
        border: Border.all(color: AmberColors.border),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline, size: 14, color: AmberColors.accent),
          SizedBox(width: 8),
          Text(
            'Recordings never leave this phone',
            style: TextStyle(fontSize: 13, color: AmberColors.textSoft),
          ),
        ],
      ),
    );
  }
}

class _NoNights extends StatelessWidget {
  const _NoNights();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'Put the phone near your bed, plugged in, and start the night. '
      'Your snoring summary will show up here in the morning.',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 13, height: 1.4, color: AmberColors.textMuted),
    );
  }
}

/// Summary of the latest night: snoring minutes, share of the night and
/// episodes, and snoring minutes in each hour.
class _LastNight extends StatelessWidget {
  const _LastNight({required this.session, required this.onListen});

  final SleepSession session;
  final VoidCallback onListen;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final recent = DateTime.now().difference(s.end) < const Duration(hours: 20);
    final stats = NightStats.of(s);
    final snoreSec = stats.snoringSeconds;
    final minutes = snoreSec <= 0
        ? '0'
        : snoreSec < 60
            ? '<1'
            : '${(snoreSec / 60).round()}';
    final episodes = stats.episodes.length;
    final details = episodes == 0
        ? 'No snoring heard'
        : '${fmtPercent(stats.percent)}% of the night · $episodes '
            '${episodes == 1 ? 'episode' : 'episodes'}';

    final hours = s.snoreMinutesByHour(stats.episodes);
    final peak = hours.fold(0.0, (m, h) => math.max(m, h.minutes));
    final bars = [
      for (final h in hours)
        (
          label: fmtHourShort(context, h.hour.hour),
          value: h.minutes,
          highlight: h.minutes > 0 && h.minutes >= peak * 0.6,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(recent ? 'Last night' : 'Latest night',
                style: displayStyle(18, weight: FontWeight.w500)),
            Text(fmtDate(s.start),
                style: const TextStyle(
                    fontSize: 13, color: AmberColors.textMuted)),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(minutes,
                style: displayStyle(44, color: AmberColors.accent, height: 1)),
            const SizedBox(width: 8),
            const Text('min of snoring',
                style: TextStyle(fontSize: 15, color: AmberColors.textSoft)),
          ],
        ),
        const SizedBox(height: 16),
        Text(details,
            style: const TextStyle(fontSize: 13, color: AmberColors.textMuted)),
        const SizedBox(height: 16),
        MiniBars(
          bars: bars,
          height: 84,
          gap: bars.length > 8 ? 6 : 10,
          semanticsLabel: 'Snoring minutes per hour: ${[
            for (final b in bars) '${b.label} ${b.value.round()}'
          ].join(', ')}',
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 44,
          child: TextButton(
            onPressed: s.clips.isEmpty
                ? () => Navigator.of(context).push<bool>(MaterialPageRoute(
                    builder: (_) => SessionDetailScreen(session: s)))
                : onListen,
            style: TextButton.styleFrom(
              foregroundColor: AmberColors.accent,
              textStyle:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            child: Text(s.clips.isEmpty
                ? 'See the night in detail →'
                : recent
                    ? 'Listen to last night’s clips →'
                    : 'Listen to the clips →'),
          ),
        ),
      ],
    );
  }
}

/// Opens [uri] in another app (the browser, the email app), or says so if
/// none can.
Future<void> _openExternal(
    BuildContext context, Uri uri, String failMessage) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!opened) {
    messenger.showSnackBar(SnackBar(content: Text(failMessage)));
  }
}

/// Settings: how easily sounds count as snoring.
class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({required this.initial});

  final Sensitivity initial;

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late Sensitivity _value = widget.initial;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Settings',
                style: displayStyle(22, color: AmberColors.accent)),
            const SizedBox(height: 20),
            const Text('Sensitivity',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AmberColors.textMuted)),
            const SizedBox(height: 10),
            // Right is more sensitive: a smaller margin above the room's noise.
            Slider(
              min: Sensitivity.minMarginDb,
              max: Sensitivity.maxMarginDb,
              divisions:
                  (Sensitivity.maxMarginDb - Sensitivity.minMarginDb).round(),
              value: Sensitivity.maxMarginDb +
                  Sensitivity.minMarginDb -
                  _value.marginDb,
              label: '${_value.marginDb.round()} dB',
              semanticFormatterCallback: (_) =>
                  '${_value.marginDb.round()} dB above room noise',
              onChanged: (v) => setState(() => _value = Sensitivity(
                  Sensitivity.maxMarginDb + Sensitivity.minMarginDb - v)),
            ),
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Less sensitive',
                    style:
                        TextStyle(fontSize: 12, color: AmberColors.textMuted)),
                Text('More sensitive',
                    style:
                        TextStyle(fontSize: 12, color: AmberColors.textMuted)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${_value.description} · sounds must be '
              '${_value.marginDb.round()} dB above the room’s noise',
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontSize: 13, color: AmberColors.textMuted),
            ),
            const SizedBox(height: 20),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading:
                  const Icon(Icons.mail_outline, color: AmberColors.accent),
              title: const Text('Send feedback',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AmberColors.text)),
              subtitle: const Text(feedbackEmail,
                  style: TextStyle(fontSize: 13, color: AmberColors.textMuted)),
              trailing:
                  const Icon(Icons.open_in_new, color: AmberColors.textMuted),
              onTap: () => _openExternal(context, feedbackMailUri,
                  'No email app found. Write to $feedbackEmail'),
            ),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.code, color: AmberColors.accent),
              title: const Text('Source code',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AmberColors.text)),
              trailing:
                  const Icon(Icons.open_in_new, color: AmberColors.textMuted),
              onTap: () => _openExternal(context, Uri.parse(sourceCodeUrl),
                  'Could not open $sourceCodeUrl'),
            ),
            const Divider(height: 1),
            // Only shown once debug mode was turned on from the logo.
            ValueListenableBuilder(
              valueListenable: DebugMode.enabled,
              builder: (context, on, _) => !on
                  ? const SizedBox.shrink()
                  : Column(children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: on,
                        onChanged: (v) => DebugMode.set(v),
                        secondary: const Icon(Icons.bug_report_outlined,
                            color: AmberColors.accent),
                        title: const Text('Debug mode',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AmberColors.text)),
                        subtitle: const Text(
                            'Records whole nights with a loudness graph',
                            style: TextStyle(
                                fontSize: 13, color: AmberColors.textMuted)),
                      ),
                      const Divider(height: 1),
                    ]),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(context, _value),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                shape: const StadiumBorder(),
                textStyle: displayStyle(16),
              ),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}
