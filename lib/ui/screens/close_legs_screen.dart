import 'package:flutter/material.dart';

import '../../api/office_api.dart';
import '../format.dart';
import '../labels.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// What the window was opened for: the whole order, or one trip as failed / cancelled.
enum CloseMode { order, fail, cancel }

/// One open trip and the office's decision on it.
class _Row {
  _Row(this.leg, this.vehicle, this.outcome, this.billable, this.anchor);
  final Json leg;
  final Json vehicle;
  String outcome; // CANCELLED | FAILED
  bool? billable; // a cancelled trip: must be chosen (null = not yet)
  final bool anchor;
  bool get started => leg['status'] == 'IN_PROGRESS';
}

const _open = ['PLANNED', 'ASSIGNED', 'IN_PROGRESS'];

/// "Megrendelés lemondása" / "Meghiúsult…" / "Lemondás…", as on the web: every still open trip
/// gets its own line – cancelled or failed, and for a cancelled one whether it is billable.
/// A failed trip is always billable. Pops true when something was closed.
class CloseLegsScreen extends StatefulWidget {
  const CloseLegsScreen({super.key, required this.api, required this.order, required this.vehicles, required this.mode, this.anchor});
  final OfficeApi api;
  final Json order;
  final List<Json> vehicles;
  final CloseMode mode;
  /// The trip whose button opened the window (null for the whole order).
  final Json? anchor;

  @override
  State<CloseLegsScreen> createState() => _CloseLegsScreenState();
}

class _CloseLegsScreenState extends State<CloseLegsScreen> {
  final _reason = TextEditingController();
  late final List<(Json, List<Json>, List<_Row>)> _groups; // car, its completed trips, its open trips
  bool _saving = false;

  bool get _wholeOrder => widget.mode == CloseMode.order;

  @override
  void initState() {
    super.initState();
    final anchorKey = widget.anchor?['legKey'];
    final cars = _wholeOrder
        ? widget.vehicles
        : widget.vehicles.where((v) => ((v['legs'] as List?) ?? const []).any((l) => (l as Map)['legKey'] == anchorKey)).toList();
    _groups = [
      for (final v in cars)
        () {
          final legs = ((v['legs'] as List?) ?? const []).cast<Json>().toList()
            ..sort((a, b) => (a['sequenceNo'] as num).compareTo(b['sequenceNo'] as num));
          final rows = legs.where((l) => _open.contains(l['status'])).map((l) {
            final isAnchor = l['legKey'] == anchorKey;
            final outcome = l['status'] == 'IN_PROGRESS' || (isAnchor && widget.mode == CloseMode.fail) ? 'FAILED' : 'CANCELLED';
            return _Row(l, v, outcome, _defaultBillable(outcome, isAnchor), isAnchor);
          }).toList();
          return (v, legs.where((l) => l['status'] == 'COMPLETED').toList(), rows);
        }(),
    ].where((g) => g.$3.isNotEmpty).toList();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  /// The chosen trip and every trip of an order cancel must be declared; the car's other trips
  /// after a trip's button default to "not billable" (still changeable).
  bool? _defaultBillable(String outcome, bool anchor) => outcome == 'FAILED' ? true : (anchor || _wholeOrder) ? null : false;

  List<_Row> get _rows => [for (final g in _groups) ...g.$3];
  bool get _hasFailed => _rows.any((r) => r.outcome == 'FAILED');

  String get _title {
    if (_wholeOrder) return 'MEGRENDELÉS LEMONDÁSA';
    final n = '${widget.anchor?['sequenceNo']}. ÚT';
    return widget.mode == CloseMode.fail ? '$n – MEGHIÚSULT' : '$n – LEMONDÁS';
  }

  /// Late by the fleet's window: inside it a cancellation is normally billed.
  bool _late(Json leg) {
    final start = parseTime(leg['plannedStart']);
    final hours = (widget.order['lateCancelWindowHours'] as num?) ?? 0;
    return start != null && DateTime.now().isAfter(start.subtract(Duration(minutes: (hours * 60).round())));
  }

  String? get _problem {
    for (final r in _rows) {
      if (r.outcome == 'CANCELLED' && r.billable == null) return 'A(z) ${r.leg['sequenceNo']}. útnál válaszd ki, hogy számlázandó-e.';
    }
    if (_hasFailed && _reason.text.trim().isEmpty) return 'Meghiúsult útnál írd be az okát (pl. lemerült akku, nincs üzemanyag).';
    return null;
  }

  String get _summary {
    final rows = _rows;
    final done = _groups.fold<int>(0, (n, g) => n + g.$2.length);
    final failed = rows.where((r) => r.outcome == 'FAILED').length;
    final billed = rows.where((r) => r.outcome == 'CANCELLED' && r.billable == true).length;
    final free = rows.where((r) => r.outcome == 'CANCELLED' && r.billable == false).length;
    final parts = [
      if (failed > 0) '$failed meghiúsult',
      if (billed > 0) '$billed lemondott, számlázandó',
      if (free > 0) '$free lemondott, nem számlázandó',
      if (done > 0) '$done teljesített',
    ];
    return 'Számlázandó összesen: ${failed + billed + done} út${parts.isEmpty ? '' : ' (${parts.join(', ')})'}.';
  }

  Future<void> _execute() async {
    final problem = _problem;
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    final rows = _rows;
    final failed = rows.where((r) => r.outcome == 'FAILED').length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_title),
        content: Text('${rows.length} út lezárása: $failed meghiúsult, ${rows.length - failed} lemondva.\n\n$_summary\n\nBiztosan?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('MÉGSE')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.signalRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('VÉGREHAJTÁS'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final decisions = [
      for (final r in rows) {'legKey': '${r.leg['legKey']}', 'outcome': r.outcome, if (r.outcome == 'CANCELLED') 'billable': r.billable == true},
    ];
    final reason = _reason.text.trim();
    final orderId = '${widget.order['id']}';
    setState(() => _saving = true);
    try {
      if (_wholeOrder) {
        await widget.api.cancelOrder(orderId, reason, decisions);
      } else {
        await widget.api.closeLegs(orderId, '${widget.anchor!['legKey']}', reason, decisions);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failed > 0 ? 'Lezárva: a meghiúsult és a lemondott utak rögzítve.' : 'Az utak lemondva.')));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _legText(Json leg, Json vehicle) {
    final stops = ((vehicle['stops'] as List?) ?? const []).cast<Json>();
    String name(dynamic key) {
      for (final s in stops) {
        if (s['stopKey'] == key) {
          final company = '${s['companyName'] ?? ''}'.trim();
          return company.isNotEmpty ? company : '${s['addressLine'] ?? '—'}';
        }
      }
      return '—';
    }

    return '${leg['sequenceNo']}. út · ${name(leg['fromStopKey'])} → ${name(leg['toStopKey'])}';
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        Container(
          color: AppColors.sheet000,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Text(
            _wholeOrder
                ? 'Minden még nyitott út külön sorban: lemondva vagy meghiúsult, lemondásnál a számlázás is. A meghiúsult út mindig számlázandó.'
                : 'Az autó többi még nyitott útja is lezárul. A meghiúsult út mindig számlázandó.',
            style: const TextStyle(fontSize: 14, color: AppColors.ink600),
          ),
        ),
        if (_groups.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('Nincs nyitott út.')),
        for (final (vehicle, done, rows) in _groups) ...[
          SectionHead('${vehicle['registrationNumber'] ?? '—'}'),
          for (final leg in done)
            Container(
              color: AppColors.sheet050,
              margin: const EdgeInsets.only(bottom: 2),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_legText(leg, vehicle), style: const TextStyle(color: AppColors.ink600)),
                const Text('teljesítve – számlázandó', style: TextStyle(fontSize: 13, color: AppColors.ink600)),
              ]),
            ),
          for (final r in rows) _rowCard(r),
        ],
        const SectionHead('Ok'),
        Container(
          color: AppColors.sheet000,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: TextField(
            controller: _reason,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: _hasFailed ? 'Ok (kötelező)' : 'Ok',
              hintText: _hasFailed ? 'pl. lemerült akku, nem volt benne üzemanyag' : 'pl. a flottakezelő telefonon lemondta',
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Text(_summary, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        if (problem != null)
          Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Text(problem, style: const TextStyle(color: AppColors.signalAmber))),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: AppColors.signalRed),
            onPressed: _saving || _groups.isEmpty ? null : _execute,
            icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.block),
            label: const Text('VÉGREHAJTÁS'),
          ),
        ),
      ]),
    );
  }

  Widget _rowCard(_Row r) {
    final pickup = r.leg['pickupInspection'] as Map?;
    final pickupDone = pickup != null && ['COMPLETED', 'SYNCED'].contains(pickup['status']);
    final driver = '${r.leg['driverName'] ?? ''}'.trim();
    Widget choice(String text, bool selected, VoidCallback? onTap) => ChoiceChip(
          label: Text(text),
          selected: selected,
          onSelected: onTap == null ? null : (_) => onTap(),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      decoration: BoxDecoration(
        color: AppColors.sheet000,
        border: Border(left: BorderSide(color: r.anchor ? AppColors.signalRed : Colors.transparent, width: 4)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(_legText(r.leg, r.vehicle), style: const TextStyle(fontWeight: FontWeight.w700))),
          StatusPlate('${r.leg['status']}'),
        ]),
        if (driver.isNotEmpty) Text(driver, style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
        if (pickupDone)
          Text('átvételi jegyzőkönyv kész: ${fmtDateTime(pickup['completedAt'] ?? pickup['startedAt'])}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.signalAmber)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          // A started trip can only fail: it is not cancelled any more.
          choice('Lemondva', r.outcome == 'CANCELLED', r.started ? null : () => setState(() {
                r.outcome = 'CANCELLED';
                r.billable = _defaultBillable('CANCELLED', r.anchor);
              })),
          choice('Meghiúsult', r.outcome == 'FAILED', () => setState(() {
                r.outcome = 'FAILED';
                r.billable = true;
              })),
        ]),
        const SizedBox(height: 6),
        if (r.outcome == 'FAILED')
          const Text('Számlázandó (meghiúsult)', style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.signalRed))
        else ...[
          Wrap(spacing: 8, runSpacing: 4, children: [
            choice('Számlázandó', r.billable == true, () => setState(() => r.billable = true)),
            choice('Nem számlázandó', r.billable == false, () => setState(() => r.billable = false)),
          ]),
          if (_late(r.leg))
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('késői lemondás (a flottakezelőnél beállított határidőn belül)', style: TextStyle(fontSize: 13, color: AppColors.signalAmber)),
            ),
        ],
      ]),
    );
  }
}
