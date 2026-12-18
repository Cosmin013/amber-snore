import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/sleep_session.dart';
import '../services/night_recorder.dart';
import '../theme.dart';
import '../util/format.dart';
import '../widgets/amber_background.dart';

/// Dark screen shown while listening overnight.
class RecordingScreen extends StatefulWidget {
  const RecordingScreen({super.key, required this.sensitivity});

  final Sensitivity sensitivity;

  @override
  State<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends State<RecordingScreen> {
  /// The screen dims after this long without a touch.
  static const _dimAfter = Duration(seconds: 10);
  static const _levelBars = 24;

  final _recorder = NightRecorder();
  final _levels = List<double>.filled(_levelBars, 0, growable: true);
  Timer? _ticker;
  Timer? _sampler;
  Timer? _dimTimer;
  bool _dim = false;
  bool _starting = true;
  bool _stopping = false;

  @override
  void initState() {
    super.initState();
    _start();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _wake();
  }

  Future<void> _start() async {
    String? error;
    try {
      final ok = await _recorder.start(widget.sensitivity);
      if (!ok) {
        error = 'Microphone access is needed to listen for snoring. '
            'Please allow it in your phone settings.';
      }
    } catch (e) {
      error = 'Could not start listening: $e';
    }
    if (!mounted) return;
    if (error != null) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Cannot start'),
          content: Text(error!),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop();
      return;
    }
    setState(() => _starting = false);
    // Scrolling sound-level bars.
    _sampler = Timer.periodic(const Duration(milliseconds: 150), (_) {
      final r = _recorder;
      final v =
          r.calibrating ? 0.0 : ((r.levelDb - r.floorDb) / 40).clamp(0.0, 1.0);
      _levels
        ..removeAt(0)
        ..add(v);
      if (mounted && !_dim) setState(() {});
    });
  }

  /// Brightens the screen and restarts the dim countdown.
  void _wake() {
    _dimTimer?.cancel();
    _dimTimer = Timer(_dimAfter, () {
      if (mounted) setState(() => _dim = true);
    });
    if (_dim) setState(() => _dim = false);
  }

  void _onTap() {
    if (_dim) {
      _wake();
    } else {
      _dimTimer?.cancel();
      setState(() => _dim = true);
    }
  }

  Future<void> _stop() async {
    if (_stopping) return;
    setState(() => _stopping = true);
    final session = await _recorder.stop();
    if (!mounted) return;
    Navigator.of(context).pop(session);
  }

  void _holdHint() {
    _wake();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Press and hold to stop and save the night')),
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _sampler?.cancel();
    _dimTimer?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _holdHint();
      },
      child: Scaffold(
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _onTap,
          child: AmberBackground(
            child: SafeArea(
              child: AnimatedOpacity(
                opacity: _dim ? 0.12 : 1,
                duration: const Duration(milliseconds: 600),
                // While dimmed, the first touch only wakes the screen.
                child: IgnorePointer(
                  ignoring: _dim,
                  child: ListenableBuilder(
                    listenable: _recorder,
                    builder: (context, _) => _starting
                        ? const Center(child: CircularProgressIndicator())
                        : _content(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final r = _recorder;
    final session = r.session;
    final now = DateTime.now();
    final elapsed =
        session == null ? Duration.zero : now.difference(session.start);
    final last = r.lastSnoreAt;
    final snoringNow = last != null && now.difference(last).inSeconds < 30;
    final episodes = session?.episodes().length ?? 0;
    final clipSec = (session?.clips ?? const <SnoreClip>[])
        .fold(0.0, (sum, c) => sum + c.durationSec)
        .round();
    final clipText = clipSec == 0
        ? '0 min'
        : clipSec < 60
            ? '$clipSec s'
            : '${(clipSec / 60).round()} min';

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _Counter(
                  value: '$episodes',
                  label: episodes == 1 ? 'snoring episode' : 'snoring episodes',
                  color: AmberColors.accent,
                  align: CrossAxisAlignment.start,
                ),
              ),
              _StatusPill(
                text: r.calibrating
                    ? 'Measuring room'
                    : snoringNow
                        ? 'Snoring heard'
                        : 'Listening',
                active: !r.calibrating,
              ),
              Expanded(
                child: _Counter(
                  value: clipText,
                  label: 'saved as clips',
                  color: AmberColors.text,
                  align: CrossAxisAlignment.end,
                ),
              ),
            ],
          ),
          const Spacer(flex: 5),
          AmberRings(
            rings: AmberRings.soft,
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _clock(context, now),
                    style: TextStyle(
                      fontFamily: AmberFonts.clock,
                      fontWeight: FontWeight.w600,
                      fontSize: 64,
                      height: 1,
                      letterSpacing: 2,
                      color: AmberColors.accent,
                      shadows: [
                        Shadow(
                          color: AmberColors.accent.withValues(alpha: 0.45),
                          blurRadius: 18,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Recording for ${fmtDuration(elapsed)}'
                  '${r.debugRecording ? ' · debug: saving all audio' : ''}',
                  style: const TextStyle(
                      fontSize: 13, color: AmberColors.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 56),
          _LevelBars(levels: _levels),
          const Spacer(flex: 6),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton.icon(
              onPressed: _stopping ? null : _holdHint,
              onLongPress: _stopping ? null : _stop,
              style: OutlinedButton.styleFrom(
                foregroundColor: AmberColors.accent,
                side: const BorderSide(color: AmberColors.accent, width: 1.5),
                shape: const StadiumBorder(),
                textStyle: displayStyle(17),
              ),
              icon: const Icon(Icons.stop_rounded, size: 22),
              label: Text(_stopping ? 'Saving…' : 'Stop and save night'),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Hold to stop. Screen dims after 10 s. Keep it plugged in.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AmberColors.textMuted),
          ),
        ],
      ),
    );
  }

  /// Bedside-clock time: "01:40" (12-hour) or "13:40" (24-hour).
  static String _clock(BuildContext context, DateTime t) {
    if (use24h(context)) return fmtClock(t);
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '${two(h)}:${two(t.minute)}';
  }
}

class _Counter extends StatelessWidget {
  const _Counter({
    required this.value,
    required this.label,
    required this.color,
    required this.align,
  });

  final String value;
  final String label;
  final Color color;
  final CrossAxisAlignment align;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: align,
      children: [
        Text(value, style: displayStyle(24, color: color, height: 28 / 24)),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(fontSize: 12, color: AmberColors.textMuted)),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.text, required this.active});

  final String text;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AmberColors.card,
        border: Border.all(color: AmberColors.border),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? AmberColors.accent : AmberColors.textMuted,
            ),
          ),
          const SizedBox(width: 8),
          Text(text,
              style:
                  const TextStyle(fontSize: 13, color: AmberColors.textSoft)),
        ],
      ),
    );
  }
}

/// Live sound level as a row of thin bars, newest on the right.
class _LevelBars extends StatelessWidget {
  const _LevelBars({required this.levels});

  final List<double> levels;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: 48,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < levels.length; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Container(
                width: 4,
                height: 5 + 43 * levels[i],
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  color: levels[i] > 0.5
                      ? AmberColors.accent
                      : AmberColors.accentDeep,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
