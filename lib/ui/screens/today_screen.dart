import 'package:flutter/material.dart';

import '../../api/office_api.dart';
import '../format.dart';
import '../labels.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'order_screen.dart';

/// "Ma": the day's trips, grouped by what the office has to do with them.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key, required this.api});
  final OfficeApi api;

  @override
  State<TodayScreen> createState() => TodayScreenState();
}

class TodayScreenState extends State<TodayScreen> {
  int _dayOffset = 0;
  Future<List<Json>>? _trips;

  DateTime get _day {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).add(Duration(days: _dayOffset));
  }

  @override
  void initState() {
    super.initState();
    reload();
  }

  void reload() {
    // From local midnight to the next one, as instants (the server wants `to` after `from`).
    final from = _day.toUtc().toIso8601String();
    final to = _day.add(const Duration(days: 1)).toUtc().toIso8601String();
    setState(() => _trips = widget.api.calendar(from, to).then(_onDay));
  }

  /// The calendar returns trips touching the day; keep the ones planned to start on it.
  List<Json> _onDay(List<Json> trips) {
    final day = fmtDate(_day);
    final list = trips.where((t) {
      final start = parseTime(t['plannedStart']);
      return start == null || fmtDate(start) == day;
    }).toList()
      ..sort((a, b) => '${a['plannedStart']}'.compareTo('${b['plannedStart']}'));
    return list;
  }

  static String _group(Json t) {
    final status = '${t['status']}';
    if (status == 'CANCELLED') return 'cancelled';
    if (status == 'COMPLETED') return 'done';
    if (status == 'IN_PROGRESS') return 'moving';
    if (t['driverId'] == null || status == 'PLANNED') return 'todo';
    return 'later';
  }

  static const _groups = [
    ('todo', 'Teendő', 'nincs kiosztott sofőr'),
    ('moving', 'Úton', 'a sofőr átvette az autót'),
    ('later', 'Hátra van', 'kiosztva, még nem indult'),
    ('done', 'Kész', null),
    ('cancelled', 'Lemondva', null),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Container(
        color: AppColors.sheet000,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(children: [
          for (final (offset, text) in const [(0, 'Ma'), (1, 'Holnap'), (2, 'Holnapután')]) ...[
            _DayChip(text: text, selected: _dayOffset == offset, onTap: () {
              _dayOffset = offset;
              reload();
            }),
            const SizedBox(width: 8),
          ],
          const Spacer(),
          Text('${fmtDate(_day)} · ${weekday(_day)}', style: const TextStyle(fontSize: 13, color: AppColors.ink600, fontFeatures: tabular)),
        ]),
      ),
      const Divider(),
      Expanded(
        child: AsyncBody<List<Json>>(
          future: _trips,
          onRetry: reload,
          builder: (context, trips) {
            if (trips.isEmpty) {
              return RefreshIndicator(
                onRefresh: () async => reload(),
                child: ListView(children: const [
                  SizedBox(height: 120),
                  Center(child: Caption('Erre a napra nincs út')),
                ]),
              );
            }
            return RefreshIndicator(
              onRefresh: () async {
                reload();
                await _trips;
              },
              child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                for (final (key, title, hint) in _groups)
                  if (trips.any((t) => _group(t) == key)) ...[
                    SectionHead('$title (${trips.where((t) => _group(t) == key).length})', hint: hint),
                    for (final trip in trips.where((t) => _group(t) == key))
                      Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: TripCard(trip: trip, onOpen: () => _open(trip))),
                  ],
              ]),
            );
          },
        ),
      ),
    ]);
  }

  Future<void> _open(Json trip) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderScreen(api: widget.api, orderId: '${trip['orderId']}')));
    reload();
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({required this.text, required this.selected, required this.onTap});
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.panel900 : AppColors.sheet000,
            border: Border.all(color: selected ? AppColors.panel900 : AppColors.ruleFirm),
          ),
          child: Text(text.toUpperCase(),
              style: TextStyle(fontFamily: condensed, fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.6,
                  color: selected ? Colors.white : AppColors.ink900)),
        ),
      );
}

/// One trip of the calendar: time, plate, route, driver, status.
class TripCard extends StatelessWidget {
  const TripCard({super.key, required this.trip, required this.onOpen});
  final Json trip;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final start = parseTime(trip['plannedStart']);
    final driver = '${trip['driverName'] ?? ''}'.trim();
    final noDriver = trip['driverId'] == null;
    return Material(
      color: AppColors.sheet000,
      child: InkWell(
        onTap: onOpen,
        child: Container(
          decoration: BoxDecoration(border: Border.all(color: noDriver ? AppColors.signalAmber : AppColors.rule)),
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 58,
              child: Text(start == null ? '—' : fmtTime(start),
                  style: const TextStyle(fontFamily: condensed, fontSize: 22, fontWeight: FontWeight.w700, fontFeatures: tabular)),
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
