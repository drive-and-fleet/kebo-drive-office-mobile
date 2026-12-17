import 'package:flutter/material.dart';

import '../../api/office_api.dart';
import '../format.dart';
import '../labels.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'order_screen.dart';

enum CalView { day, week, month }

const _months = ['január', 'február', 'március', 'április', 'május', 'június', 'július', 'augusztus', 'szeptember', 'október', 'november', 'december'];
const _wdShort = ['H', 'K', 'Sze', 'Cs', 'P', 'Szo', 'V'];
const _wdLong = ['Hétfő', 'Kedd', 'Szerda', 'Csütörtök', 'Péntek', 'Szombat', 'Vasárnap'];

DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
DateTime _weekStart(DateTime d) => _addDays(_dayOf(d), -(d.weekday - 1));

/// "Áttekintés": the trips of a day, a week or a month – as the web's Előjegyzések –
/// in time order or grouped by driver; every trip opens its order.
class OverviewScreen extends StatefulWidget {
  const OverviewScreen({super.key, required this.api});
  final OfficeApi api;

  @override
  State<OverviewScreen> createState() => OverviewScreenState();
}

class OverviewScreenState extends State<OverviewScreen> {
  CalView _view = CalView.day;
  DateTime _anchor = _dayOf(DateTime.now());
  bool _byDriver = false;
  Future<List<Json>>? _trips;

  @override
  void initState() {
    super.initState();
    reload();
  }

  (DateTime, DateTime) get _range => switch (_view) {
        CalView.day => (_anchor, _addDays(_anchor, 1)),
        CalView.week => (_weekStart(_anchor), _addDays(_weekStart(_anchor), 7)),
        CalView.month => (_weekStart(DateTime(_anchor.year, _anchor.month, 1)), _addDays(_weekStart(DateTime(_anchor.year, _anchor.month, 1)), 42)),
      };

  void reload() {
    final (from, to) = _range;
    setState(() => _trips = widget.api.calendar(from, to).then((list) {
          final inRange = list.where((t) {
            final s = parseTime(t['plannedStart']);
            return s != null && !s.isBefore(from) && s.isBefore(to);
          }).toList()
            ..sort((a, b) => '${a['plannedStart']}'.compareTo('${b['plannedStart']}'));
          return inRange;
        }));
  }

  void _step(int dir) {
    _anchor = switch (_view) {
      CalView.day => _addDays(_anchor, dir),
      CalView.week => _addDays(_anchor, 7 * dir),
      CalView.month => DateTime(_anchor.year, _anchor.month + dir, 1),
    };
    reload();
  }

  void _setView(CalView v, [DateTime? day]) {
    _view = v;
    if (day != null) _anchor = day;
    reload();
  }

  String get _title {
    final a = _anchor;
    switch (_view) {
      case CalView.day:
        return '${a.year}. ${_months[a.month - 1]} ${a.day}., ${weekday(a)}';
      case CalView.week:
        final s = _weekStart(a);
        final e = _addDays(s, 6);
        return s.month == e.month
            ? '${s.year}. ${_months[s.month - 1]} ${s.day}–${e.day}.'
            : '${_months[s.month - 1]} ${s.day}. – ${_months[e.month - 1]} ${e.day}.';
      case CalView.month:
        return '${a.year}. ${_months[a.month - 1]}';
    }
  }

  Future<void> _open(Json trip) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderScreen(api: widget.api, orderId: '${trip['orderId']}')));
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final today = _dayOf(DateTime.now());
    final showsToday = switch (_view) {
      CalView.day => _anchor == today,
      CalView.week => _weekStart(_anchor) == _weekStart(today),
      CalView.month => _anchor.year == today.year && _anchor.month == today.month,
    };
    return Column(children: [
      Container(
        color: AppColors.sheet000,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            for (final (v, text) in const [(CalView.day, 'Nap'), (CalView.week, 'Hét'), (CalView.month, 'Hónap')])
              Expanded(child: _Segment(text: text, selected: _view == v, onTap: () => _setView(v))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            _IconBox(icon: Icons.chevron_left, tooltip: 'Előző', onTap: () => _step(-1)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(_title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: condensed, fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 6),
            _IconBox(icon: Icons.chevron_right, tooltip: 'Következő', onTap: () => _step(1)),
            const SizedBox(width: 6),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(52, 40), padding: const EdgeInsets.symmetric(horizontal: 10)),
              onPressed: showsToday ? null : () => _setView(_view, today),
              child: const Text('MA'),
            ),
          ]),
        ]),
      ),
      const Divider(),
      Expanded(
        child: AsyncBody<List<Json>>(
          future: _trips,
          onRetry: reload,
          builder: (context, trips) {
            final unstaffed = trips.where(_unstaffed).length;
            final head = Container(
              color: AppColors.sheet050,
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
              child: Row(children: [
                Expanded(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '${trips.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    const TextSpan(text: ' út'),
                    if (unstaffed > 0) ...[
                      const TextSpan(text: ' · '),
                      TextSpan(text: '$unstaffed sofőr nélkül', style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.signalAmber)),
                    ],
                  ])),
                ),
                if (_view != CalView.month)
                  InkWell(
                    onTap: () => setState(() => _byDriver = !_byDriver),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(_byDriver ? Icons.check_box : Icons.check_box_outline_blank, size: 20, color: AppColors.signalBlue),
                        const SizedBox(width: 6),
                        const Text('Sofőr szerint', style: TextStyle(fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ),
              ]),
            );
            final Widget body = switch (_view) {
              CalView.month => _MonthGrid(anchor: _anchor, trips: trips, onDay: (d) => _setView(CalView.day, d)),
              _ when _byDriver => _ByDriver(trips: trips, showDay: _view == CalView.week, onOpen: _open),
              CalView.week => _Week(start: _weekStart(_anchor), trips: trips, onOpen: _open, onDay: (d) => _setView(CalView.day, d)),
              CalView.day => _DayList(trips: trips, onOpen: _open),
            };
            return RefreshIndicator(
              onRefresh: () async {
                reload();
                await _trips;
              },
              child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                head,
                if (trips.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Center(child: Text('Ebben az időszakban nincs út.'))) else body,
              ]),
            );
          },
        ),
      ),
    ]);
  }
}

bool _unstaffed(Json t) => '${t['driverName'] ?? ''}'.trim().isEmpty && t['status'] != 'CANCELLED';

class _Segment extends StatelessWidget {
  const _Segment({required this.text, required this.selected, required this.onTap});
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.panel900 : AppColors.sheet000,
            border: Border.all(color: selected ? AppColors.panel900 : AppColors.ruleFirm),
          ),
          child: Text(text.toUpperCase(),
              style: TextStyle(fontFamily: condensed, fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: selected ? Colors.white : AppColors.ink900)),
        ),
      );
}

class _IconBox extends StatelessWidget {
  const _IconBox({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(border: Border.all(color: AppColors.ruleFirm)),
            child: Icon(icon),
          ),
        ),
      );
}

class _DayList extends StatelessWidget {
  const _DayList({required this.trips, required this.onOpen});
  final List<Json> trips;
  final void Function(Json) onOpen;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Column(children: [
          for (final t in trips) Padding(padding: const EdgeInsets.only(bottom: 8), child: TripCard(trip: t, onOpen: () => onOpen(t))),
        ]),
      );
}

class _Week extends StatelessWidget {
  const _Week({required this.start, required this.trips, required this.onOpen, required this.onDay});
  final DateTime start;
  final List<Json> trips;
  final void Function(Json) onOpen;
  final void Function(DateTime) onDay;

  @override
  Widget build(BuildContext context) {
    final today = _dayOf(DateTime.now());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < 7; i++)
        Builder(builder: (context) {
          final day = _addDays(start, i);
          final list = trips.where((t) => _dayOf(parseTime(t['plannedStart'])!) == day).toList();
          final gaps = list.where(_unstaffed).length;
          final isToday = day == today;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
              onTap: () => onDay(day),
              child: Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                color: isToday ? AppColors.tintBlue : null,
                child: Row(children: [
                  Text('${_wdLong[i].toUpperCase()} ', style: const TextStyle(fontFamily: condensed, fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
                  Text('${two(day.month)}.${two(day.day)}.', style: const TextStyle(fontFeatures: tabular, color: AppColors.ink600)),
                  if (isToday) ...[const SizedBox(width: 8), const StatusPlate('ACCEPTED', text: 'Ma')],
                  const Spacer(),
                  Text(list.isEmpty ? 'nincs út' : '${list.length} út', style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
                  if (gaps > 0) Text(' · $gaps sofőr nélkül', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.signalAmber)),
                ]),
              ),
            ),
            for (final t in list)
              Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: TripCard(trip: t, onOpen: () => onOpen(t))),
          ]);
        }),
    ]);
  }
}

/// Grouped by driver: "Nincs sofőr" first, then the drivers by name.
class _ByDriver extends StatelessWidget {
  const _ByDriver({required this.trips, required this.showDay, required this.onOpen});
  final List<Json> trips;
  final bool showDay;
  final void Function(Json) onOpen;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Json>>{};
    for (final t in trips) {
      final name = '${t['driverName'] ?? ''}'.trim();
      groups.putIfAbsent(name, () => []).add(t);
    }
    final names = groups.keys.toList()
      ..sort((a, b) => a.isEmpty ? -1 : b.isEmpty ? 1 : a.compareTo(b));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final name in names) ...[
        Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(children: [
            Icon(Icons.person_outline, size: 20, color: name.isEmpty ? AppColors.signalAmber : AppColors.ink600),
            const SizedBox(width: 6),
            Expanded(
              child: Text(name.isEmpty ? 'NINCS SOFŐR' : name.toUpperCase(),
                  style: TextStyle(fontFamily: condensed, fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.8,
                      color: name.isEmpty ? AppColors.signalAmber : AppColors.ink900)),
            ),
            Text('${groups[name]!.length} út', style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
          ]),
        ),
        for (final t in groups[name]!)
          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: TripCard(trip: t, showDay: showDay, onOpen: () => onOpen(t))),
      ],
    ]);
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.anchor, required this.trips, required this.onDay});
  final DateTime anchor;
  final List<Json> trips;
  final void Function(DateTime) onDay;

  @override
  Widget build(BuildContext context) {
    final start = _weekStart(DateTime(anchor.year, anchor.month, 1));
    final today = _dayOf(DateTime.now());
    final byDay = <DateTime, List<Json>>{};
    for (final t in trips) {
      byDay.putIfAbsent(_dayOf(parseTime(t['plannedStart'])!), () => []).add(t);
    }
    final weeks = <List<DateTime>>[];
    for (var w = 0; w < 6; w++) {
      final row = [for (var i = 0; i < 7; i++) _addDays(start, w * 7 + i)];
      if (w > 3 && row.first.month != anchor.month) break;
      weeks.add(row);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Column(children: [
        Row(children: [
          for (final w in _wdShort)
            Expanded(child: Center(child: Text(w.toUpperCase(), style: const TextStyle(fontFamily: condensed, fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink600)))),
        ]),
        const SizedBox(height: 4),
        for (final row in weeks)
          Row(children: [
            for (final d in row)
              Expanded(
                child: InkWell(
                  onTap: () => onDay(d),
                  child: _MonthCell(day: d, trips: byDay[d] ?? const [], outside: d.month != anchor.month, today: d == today),
                ),
              ),
          ]),
        const SizedBox(height: 10),
        const Text('Koppints egy napra a napi nézethez.', style: TextStyle(fontSize: 13, color: AppColors.ink600)),
      ]),
    );
  }
}

class _MonthCell extends StatelessWidget {
  const _MonthCell({required this.day, required this.trips, required this.outside, required this.today});
  final DateTime day;
  final List<Json> trips;
  final bool outside;
  final bool today;

  @override
  Widget build(BuildContext context) {
    final gaps = trips.where(_unstaffed).length;
    return Container(
      height: 74,
      margin: const EdgeInsets.all(1.5),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: outside ? AppColors.sheet050 : AppColors.sheet000,
        border: Border.all(color: today ? AppColors.signalBlue : AppColors.rule, width: today ? 2 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${day.day}', style: TextStyle(fontFamily: condensed, fontSize: 16, fontWeight: FontWeight.w700, color: outside ? AppColors.ink400 : AppColors.ink900)),
        const Spacer(),
        if (trips.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 1),
            color: AppColors.tintBlue,
            child: Text('${trips.length} út', textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: condensed, fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.signalBlue)),
          ),
        if (gaps > 0)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 2),
            color: AppColors.signalAmber,
            child: Text('$gaps nincs', textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: condensed, fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
      ]),
    );
  }
}

/// One trip of the calendar: time, plate, route, driver, status.
class TripCard extends StatelessWidget {
  const TripCard({super.key, required this.trip, required this.onOpen, this.showDay = false});
  final Json trip;
  final VoidCallback onOpen;
  final bool showDay;

  @override
  Widget build(BuildContext context) {
    final start = parseTime(trip['plannedStart']);
    final driver = '${trip['driverName'] ?? ''}'.trim();
    final noDriver = _unstaffed(trip);
    return Material(
      color: AppColors.sheet000,
      child: InkWell(
        onTap: onOpen,
        child: Container(
          decoration: BoxDecoration(border: Border.all(color: noDriver ? AppColors.signalAmber : AppColors.rule)),
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 60,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (showDay && start != null)
                  Text('${_wdShort[start.weekday - 1]} ${two(start.day)}.', style: const TextStyle(fontSize: 12, color: AppColors.ink600)),
                if (isFlag(trip['plannedTimeTbd']))
                  const Text('egész nap', style: TextStyle(fontFamily: condensed, fontSize: 16, fontWeight: FontWeight.w700))
                else
                  Text(start == null ? '—' : fmtTime(start),
                      style: const TextStyle(fontFamily: condensed, fontSize: 22, fontWeight: FontWeight.w700, fontFeatures: tabular)),
              ]),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  PlateTag('${trip['registrationNumber'] ?? '—'}'),
                  const SizedBox(width: 8),
                  Text('${trip['sequenceNo']}. út', style: const TextStyle(fontFamily: condensed, fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink600)),
                  const Spacer(),
                  StatusPlate('${trip['status']}'),
                ]),
                const SizedBox(height: 6),
                Text('${trip['fromLabel'] ?? '—'} → ${trip['toLabel'] ?? '—'}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text('${trip['fleetName'] ?? ''} · ${trip['orderNo'] ?? ''}', style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
                const SizedBox(height: 4),
                noDriver
                    ? const Text('Nincs sofőr', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.signalAmber))
                    : Text(driver, style: const TextStyle(fontSize: 14)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
