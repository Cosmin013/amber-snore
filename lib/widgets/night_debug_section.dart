import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sleep_session.dart';
import '../services/night_debug_log.dart';
import '../theme.dart';
import '../util/format.dart';

/// Debug nights only: loudness through the whole night with every sound the
/// detector noticed, and playback of the full recording from any point.
class NightDebugSection extends StatefulWidget {
  const NightDebugSection(
      {super.key, required this.session, required this.data});

  final SleepSession session;
  final NightDebugData data;

  @override
  State<NightDebugSection> createState() => _NightDebugSectionState();
}

enum _Zoom {
  night('Night', null),
  hour('1 h', 3600),
  tenMin('10 min', 600),
  minute('1 min', 60);

  const _Zoom(this.label, this.spanSec);
  final String label;
  final double? spanSec;
}

class _NightDebugSectionState extends State<NightDebugSection> {
  final _player = AudioPlayer();
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _stateSub;
  _Zoom _zoom = _Zoom.night;
  double _viewStart = 0;
  File? _loadedFile;

  /// Night time being played, or null.
  double? _playingAt;
  double _fileStartSec = 0;

  double get _duration => math.max(1, widget.data.durationSec);
  double get _span => math.min(_duration, _zoom.spanSec ?? _duration);

  @override
  void initState() {
    super.initState();
    _posSub = _player.positionStream.listen((p) {
      if (_playingAt != null && mounted) {
        setState(() => _playingAt = _fileStartSec + p.inMilliseconds / 1000);
      }
    });
    _stateSub = _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) _stop();
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _stateSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _playFrom(double sec) async {
    final at = widget.data.audioAt(sec);
    if (at == null) return;
    final (file, pos) = at;
    try {
      if (_loadedFile?.path != file.path) {
        await _player.setFilePath(file.path);
        _loadedFile = file;
      }
      _fileStartSec = sec - pos.inMilliseconds / 1000;
      await _player.seek(pos);
      setState(() => _playingAt = sec);
      unawaited(_player.play());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not play the recording: $e')));
    }
  }

  Future<void> _stop() async {
    await _player.pause();
    if (mounted) setState(() => _playingAt = null);
  }

  void _setZoom(_Zoom z) {
    // Keep the middle of the view (or the playhead) in place.
    final centre = _playingAt ?? _viewStart + _span / 2;
    setState(() {
      _zoom = z;
      _viewStart = (centre - _span / 2).clamp(0, _duration - _span);
    });
  }

  /// Wall-clock time [sec] into the night, with seconds when asked.
  String _clock(double sec, [bool seconds = false]) {
    final t =
        widget.session.start.add(Duration(milliseconds: (sec * 1000).round()));
    final s = fmtTime(context, t);
    if (!seconds) return s;
    // "3:35 pm" -> "3:35:07 pm", "15:35" -> "15:35:07".
    final space = s.indexOf(' ');
    final at = space < 0 ? s.length : space;
    return '${s.substring(0, at)}:${two(t.second)}${s.substring(at)}';
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final threshold = Sensitivity.values
        .firstWhere((s) => s.name == widget.session.sensitivity,
            orElse: () => Sensitivity.medium)
        .thresholdDb;
    final counts = <DebugOutcome, int>{};
    for (final e in d.events) {
      counts[e.outcome] = (counts[e.outcome] ?? 0) + 1;
    }
    final mb = d.audioBytes / (1024 * 1024);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: amberCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.bug_report_outlined,
                  size: 18, color: AmberColors.accent),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Debug: loudness',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AmberColors.text)),
              ),
              Text(
                  '${_clock(_viewStart, _span < 600)} – ${_clock(_viewStart + _span, _span < 600)}',
                  style: const TextStyle(
                      fontSize: 12, color: AmberColors.textMuted)),
            ],
          ),
          const SizedBox(height: 12),
          SegmentedButton<_Zoom>(
            showSelectedIcon: false,
            style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.padded),
            segments: [
              for (final z in _Zoom.values)
                if (z.spanSec == null || z.spanSec! < _duration)
                  ButtonSegment(value: z, label: Text(z.label)),
            ],
            selected: {_zoom},
            onSelectionChanged: (v) => _setZoom(v.first),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, c) {
            final pxPerSec = c.maxWidth / _span;
            return GestureDetector(
              onHorizontalDragUpdate: _span >= _duration
                  ? null
                  : (g) => setState(() => _viewStart =
                      (_viewStart - g.delta.dx / pxPerSec)
                          .clamp(0, _duration - _span)),
              onTapUp: (g) =>
                  _playFrom(_viewStart + g.localPosition.dx / pxPerSec),
              child: SizedBox(
                height: 200,
                width: double.infinity,
                child: CustomPaint(
                  painter: _LoudnessPainter(
                    data: d,
                    viewStart: _viewStart,
                    span: _span,
                    thresholdDb: threshold,
                    playhead: _playingAt,
                    labelFor: _clock,
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 8),
          if (_playingAt != null)
            Row(
              children: [
                IconButton(
                  tooltip: 'Stop',
                  onPressed: _stop,
                  icon:
                      const Icon(Icons.stop_rounded, color: AmberColors.accent),
                ),
                Text('Playing from ${_clock(_playingAt!, true)}',
                    style:
                        const TextStyle(fontSize: 13, color: AmberColors.text)),
              ],
            )
          else
            const Text(
                'Tap the graph to listen from that moment. '
                'Drag to move along the night.',
                style: TextStyle(fontSize: 12, color: AmberColors.textMuted)),
          const SizedBox(height: 12),
          const _Legend(),
          if (counts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              [
                for (final o in DebugOutcome.values)
                  if (counts[o] != null) '${o.label}: ${counts[o]}',
              ].join(' · '),
              style: const TextStyle(
                  fontSize: 12, height: 1.5, color: AmberColors.textSoft),
            ),
          ],
          const SizedBox(height: 8),
          SelectableText(
            '${d.audioFiles.length} audio '
            '${d.audioFiles.length == 1 ? 'file' : 'files'}, '
            '${mb.toStringAsFixed(0)} MB, in ${d.dir.path}',
            style: const TextStyle(fontSize: 11, color: AmberColors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    Widget item(Widget mark, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            mark,
            const SizedBox(width: 6),
            Text(text,
                style: const TextStyle(
                    fontSize: 11, color: AmberColors.textMuted)),
          ],
        );
    Widget line(Color c) => Container(width: 14, height: 2, color: c);
    Widget dot(Color c, {bool hollow = false}) => Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: hollow ? null : c,
            border: Border.all(color: c, width: 1.5),
          ),
        );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        item(line(AmberColors.accent), 'Loudness'),
        item(line(AmberColors.textMuted), 'Room noise'),
        item(line(AmberColors.accentMid), 'Detection level'),
        item(dot(AmberColors.accent), 'Counted'),
        item(dot(AmberColors.accent, hollow: true), 'YAMNet said no'),
        item(dot(AmberColors.textMuted), 'Rules said no'),
      ],
    );
  }
}

class _LoudnessPainter extends CustomPainter {
  _LoudnessPainter({
    required this.data,
    required this.viewStart,
    required this.span,
    required this.thresholdDb,
    required this.playhead,
    required this.labelFor,
  });

  final NightDebugData data;
  final double viewStart;
  final double span;
  final double thresholdDb;
  final double? playhead;
  final String Function(double sec, bool seconds) labelFor;

  static const _markerBand = 16.0;
  static const _axisBand = 18.0;

  @override
  void paint(Canvas canvas, Size size) {
    final bins = data.bins;
    if (bins == 0) return;
    const binSec = NightDebugLog.binSec;
    final pxPerSec = size.width / span;
    final top = _markerBand;
    final bottom = size.height - _axisBand;

    // dB range over the visible part.
    final first = (viewStart / binSec).floor().clamp(0, bins - 1);
    final last = ((viewStart + span) / binSec).ceil().clamp(0, bins);
    var lo = 0.0, hi = -120.0;
    for (var i = first; i < last; i++) {
      lo = math.min(lo, data.floorDb(i));
      hi = math.max(hi, math.max(data.maxDb(i), data.floorDb(i) + thresholdDb));
    }
    lo = math.max(-100, lo - 3);
    hi = math.max(lo + 10, math.min(0, hi + 3));
    double y(double db) =>
        bottom - (db.clamp(lo, hi) - lo) / (hi - lo) * (bottom - top);
    double x(double sec) => (sec - viewStart) * pxPerSec;

    // Faint dB grid every 10 dB.
    final grid = Paint()
      ..color = AmberColors.cardEdge
      ..strokeWidth = 1;
    for (var db = (lo / 10).ceil() * 10.0; db <= hi; db += 10) {
      canvas.drawLine(Offset(0, y(db)), Offset(size.width, y(db)), grid);
      _text(canvas, '${db.round()}', Offset(2, y(db) - 12), 9);
    }

    // Loudness: max per pixel column, so short sounds stay visible.
    final columns = size.width.ceil();
    final level = Path();
    final floor = Path();
    final thresh = Path();
    for (var c = 0; c < columns; c++) {
      final s0 = viewStart + c / pxPerSec;
      final s1 = viewStart + (c + 1) / pxPerSec;
      final b0 = (s0 / binSec).floor().clamp(0, bins - 1);
      final b1 = math.max(b0 + 1, (s1 / binSec).ceil()).clamp(0, bins);
      var mx = -200.0;
      var fl = 0.0;
      for (var b = b0; b < b1; b++) {
        mx = math.max(mx, data.maxDb(b));
        fl += data.floorDb(b);
      }
      fl /= (b1 - b0);
      final px = c.toDouble();
      if (c == 0) {
        level.moveTo(px, y(mx));
        floor.moveTo(px, y(fl));
        thresh.moveTo(px, y(fl + thresholdDb));
      } else {
        level.lineTo(px, y(mx));
        floor.lineTo(px, y(fl));
        thresh.lineTo(px, y(fl + thresholdDb));
      }
      if (s1 >= data.durationSec) break;
    }
    final area = Path.from(level)
      ..lineTo(math.min(size.width, x(data.durationSec)), bottom)
      ..lineTo(0, bottom)
      ..close();
    canvas.drawPath(
        area, Paint()..color = AmberColors.accent.withValues(alpha: 0.18));
    canvas.drawPath(
        level,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = AmberColors.accent);
    canvas.drawPath(
        thresh,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = AmberColors.accentMid);
    canvas.drawPath(
        floor,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = AmberColors.textMuted);

    // Sounds the detector noticed, in a band along the top.
    final rejected = Paint()..color = AmberColors.textMuted;
    final counted = Paint()..color = AmberColors.accent;
    final yamnetNo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = AmberColors.accent;
    for (final e in data.events) {
      final ex = x(e.startSec);
      if (ex < -4 || ex > size.width + 4) continue;
      switch (e.outcome) {
        case DebugOutcome.counted:
          canvas.drawCircle(Offset(ex, 8), 3.5, counted);
        case DebugOutcome.yamnetRejected:
          canvas.drawCircle(Offset(ex, 8), 3.2, yamnetNo);
        default:
          canvas.drawRect(Rect.fromLTWH(ex - 0.75, 4, 1.5, 8), rejected);
      }
      // Event extent on the zoomed-in views.
      final w = e.durationSec * pxPerSec;
      if (w >= 3) {
        canvas.drawRect(
            Rect.fromLTWH(ex, top, w, bottom - top),
            Paint()
              ..color = (e.outcome == DebugOutcome.counted
                      ? AmberColors.accent
                      : AmberColors.textMuted)
                  .withValues(alpha: 0.08));
      }
    }

    // Time axis.
    final step = _labelStep(span, size.width);
    for (var s = (viewStart / step).ceil() * step;
        s <= viewStart + span;
        s += step) {
      final px = x(s);
      canvas.drawLine(Offset(px, bottom), Offset(px, bottom + 4), grid);
      _text(canvas, labelFor(s, step < 60), Offset(px, bottom + 4), 10,
          center: true, maxX: size.width);
    }

    final p = playhead;
    if (p != null && p >= viewStart && p <= viewStart + span) {
      canvas.drawLine(
          Offset(x(p), 0),
          Offset(x(p), bottom),
          Paint()
            ..color = AmberColors.text
            ..strokeWidth = 1.5);
    }
  }

  /// Seconds between time labels, about one per 80 px.
  static double _labelStep(double span, double width) {
    const steps = <double>[
      5,
      10,
      15,
      30,
      60,
      120,
      300,
      600,
      900,
      1800,
      3600,
      7200
    ];
    final want = span / math.max(1, width / 80);
    return steps.firstWhere((s) => s >= want, orElse: () => 7200);
  }

  void _text(Canvas canvas, String s, Offset at, double size,
      {bool center = false, double? maxX}) {
    final tp = TextPainter(
      text: TextSpan(
          text: s,
          style: TextStyle(fontSize: size, color: AmberColors.textMuted)),
      textDirection: TextDirection.ltr,
    )..layout();
    var dx = center ? at.dx - tp.width / 2 : at.dx;
    if (maxX != null) dx = dx.clamp(0, math.max(0, maxX - tp.width));
    tp.paint(canvas, Offset(dx, at.dy));
  }

  @override
  bool shouldRepaint(_LoudnessPainter old) =>
      old.viewStart != viewStart ||
      old.span != span ||
      old.playhead != playhead ||
      !identical(old.data, data);
}
