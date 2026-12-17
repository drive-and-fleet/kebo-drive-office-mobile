/// Dates as on the web: "2026.12.01 11:00", local time.
String two(int n) => n.toString().padLeft(2, '0');

DateTime? parseTime(dynamic value) {
  if (value == null) return null;
  final parsed = DateTime.tryParse('$value');
  return parsed?.toLocal();
}

String fmtDate(DateTime d) => '${d.year}.${two(d.month)}.${two(d.day)}';
String fmtTime(DateTime d) => '${two(d.hour)}:${two(d.minute)}';
String fmtDateTime(dynamic value) {
  final d = parseTime(value);
  return d == null ? '—' : '${fmtDate(d)} ${fmtTime(d)}';
}

/// The second time of a pair: only the time when it is the same day as the first.
String fmtAfter(dynamic first, dynamic second) {
  final a = parseTime(first);
  final b = parseTime(second);
  if (b == null) return '—';
  if (a != null && fmtDate(a) == fmtDate(b)) return fmtTime(b);
  return '${fmtDate(b)} ${fmtTime(b)}';
}

/// "2026-12-01" for the API's date filters.
String isoDay(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

const _weekdays = ['hétfő', 'kedd', 'szerda', 'csütörtök', 'péntek', 'szombat', 'vasárnap'];
String weekday(DateTime d) => _weekdays[d.weekday - 1];

/// A "true / 1" flag from the API.
bool isFlag(dynamic v) => v == true || v == 1 || '$v' == 'true' || '$v' == '1';

/// A planned time; with only the day known: "2026.12.10 – időpont egyeztetés alatt".
String fmtPlanned(dynamic value, dynamic dayOnly) {
  final d = parseTime(value);
  if (d == null) return '—';
  return isFlag(dayOnly) ? '${fmtDate(d)} – időpont egyeztetés alatt' : '${fmtDate(d)} ${fmtTime(d)}';
}
