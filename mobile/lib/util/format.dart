import 'package:intl/intl.dart';

// UI is English; en_GB gives a 24-hour clock and day-month dates.
const locale = 'en_GB';
const lbPerKg = 2.2046226218;

String pad2(int n) => n.toString().padLeft(2, '0');
String dayKey(DateTime d) => '${d.year}-${pad2(d.month)}-${pad2(d.day)}';
DateTime parseDay(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String todayKey() => dayKey(DateTime.now());
String addDays(String key, int n) {
  final d = parseDay(key);
  return dayKey(DateTime(d.year, d.month, d.day + n));
}

final _int = NumberFormat.decimalPattern(locale);
String fmtInt(num n) => _int.format(n.round());

String hoursLabel(double h) => h == h.roundToDouble() ? h.toInt().toString() : h.toStringAsFixed(1);

String hms(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  return '${pad2(s ~/ 3600)}:${pad2((s % 3600) ~/ 60)}:${pad2(s % 60)}';
}

String hm(Duration d) {
  final m = d.isNegative ? 0 : (d.inSeconds / 60).round();
  final h = m ~/ 60;
  return h > 0 ? '${h}h ${pad2(m % 60)}m' : '${m}m';
}

String clock(DateTime d) => DateFormat.Hm(locale).format(d);

String when(DateTime d) {
  final t = todayKey();
  final k = dayKey(d);
  if (k == t) return 'Today ${clock(d)}';
  if (k == addDays(t, -1)) return 'Yesterday ${clock(d)}';
  if (k == addDays(t, 1)) return 'Tomorrow ${clock(d)}';
  return '${DateFormat('EEE d MMM', locale).format(d)} ${clock(d)}';
}

String fmtDay(String key) => DateFormat('EEE d MMM', locale).format(parseDay(key));
String fmtDayShort(String key) => DateFormat('d MMM', locale).format(parseDay(key));
String fmtDateLong(DateTime d) => DateFormat('EEEE d MMMM', locale).format(d);

class Units {
  Units(this.unit);
  final String unit; // 'kg' | 'lb'

  double show(double kg) => unit == 'lb' ? kg * lbPerKg : kg;
  double toKg(double v) => unit == 'lb' ? v / lbPerKg : v;
  String w(double kg) => show(kg).toStringAsFixed(1);
  String delta(double kg) {
    final v = show(kg);
    if (v.abs() < 0.05) return '±0.0 $unit';
    return '${v > 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)} $unit';
  }
}
