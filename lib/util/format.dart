import 'package:flutter/widgets.dart';

String two(int v) => v.toString().padLeft(2, '0');

/// 24-hour clock time, e.g. "02:14".
String fmtClock(DateTime t) => '${two(t.hour)}:${two(t.minute)}';

/// Whether the phone is set to show 24-hour time.
bool use24h(BuildContext context) =>
    MediaQuery.alwaysUse24HourFormatOf(context);

/// Time of day following the phone's setting: "02:14" or "2:14 am".
String fmtTime(BuildContext context, DateTime t) {
  if (use24h(context)) return fmtClock(t);
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${two(t.minute)} ${t.hour < 12 ? 'am' : 'pm'}';
}

/// Short hour label for charts: "23" / "11p", "00" / "12a".
String fmtHourShort(BuildContext context, int hour) {
  if (use24h(context)) return two(hour);
  final h = hour % 12 == 0 ? 12 : hour % 12;
  return '$h${hour < 12 ? 'a' : 'p'}';
}

String fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h > 0) return '${h}h ${m}m';
  if (d.inMinutes > 0) return '${m}m';
  return '${d.inSeconds}s';
}

/// Whole minutes, e.g. "38 min"; "<1 min" for a little snoring.
String fmtMinutes(double seconds) {
  if (seconds <= 0) return '0 min';
  if (seconds < 60) return '<1 min';
  return '${(seconds / 60).round()} min';
}

/// Share of the night as a number without the % sign: one decimal below
/// 10 % (e.g. "2.5"), whole numbers above ("23").
String fmtPercent(double pct) =>
    pct > 0 && pct < 10 ? pct.toStringAsFixed(1) : pct.toStringAsFixed(0);

/// Clip length as m:ss, e.g. "0:12" or "4:05".
String fmtClipLength(double seconds) {
  final s = seconds.round();
  return '${s ~/ 60}:${two(s % 60)}';
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// e.g. "Tue 15 Dec".
String fmtDate(DateTime t) =>
    '${_days[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}';

/// Single-letter weekday for charts, e.g. "T".
String fmtWeekdayLetter(DateTime t) => _days[t.weekday - 1][0];
