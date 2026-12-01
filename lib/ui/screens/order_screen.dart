import 'package:flutter/material.dart';

import '../../api/office_api.dart';
import '../format.dart';
import '../labels.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// "Fuvar részletei": the order, its cars, the route and its trips – with driver assignment.
class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.api, required this.orderId});
  final OfficeApi api;
  final String orderId;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  Future<Json>? _order;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() => setState(() => _order = widget.api.order(widget.orderId));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('FUVAR RÉSZLETEI'),
        actions: [IconButton(tooltip: 'Frissítés', onPressed: _reload, icon: const Icon(Icons.refresh))],
      ),
      body: Stack(children: [
        AsyncBody<Json>(
          future: _order,
          onRetry: _reload,
          builder: (context, data) => RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _order;
            },
            child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
              _Header(order: data['order'] as Json),
              for (final vehicle in ((data['vehicles'] as List?) ?? const []).cast<Json>())
                _VehicleSection(
                  vehicle: vehicle,
                  order: data['order'] as Json,
                  onAssign: (leg) => _assign(leg),
                  onUnassign: (leg) => _unassign(leg),
                ),
            ]),
          ),
        ),
        if (_busy) const ColoredBox(color: Color(0x66FFFFFF), child: Center(child: CircularProgressIndicator())),
      ]),
    );
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      _reload();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _assign(Json leg) async {
    final driver = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _DriverPicker(api: widget.api, currentId: leg['driverId']?.toString()),
    );
    if (driver == null) return;
    final name = '${driver['lastName'] ?? ''} ${driver['firstName'] ?? ''}'.trim();
    await _run(() => widget.api.assign(widget.orderId, '${leg['legKey']}', '${driver['id']}'), '$name kiosztva a(z) ${leg['sequenceNo']}. útra.');
  }

  Future<void> _unassign(Json leg) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sofőr levétele'),
        content: Text('Leveszed ${leg['driverName'] ?? 'a sofőrt'} a(z) ${leg['sequenceNo']}. útról?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('MÉGSE')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('LEVÉTEL')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => widget.api.unassign(widget.orderId, '${leg['legKey']}'), 'A sofőr lekerült az útról.');
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.order});
  final Json order;

  @override
  Widget build(BuildContext context) {
    final notes = '${order['notes'] ?? ''}'.trim();
    return Container(
      color: AppColors.sheet000,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${order['orderNo'] ?? ''}', style: const TextStyle(fontFamily: condensed, fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
        const SizedBox(height: 6),
        StatusPlate('${order['status']}'),
        const SizedBox(height: 12),
        _Fact('Flottakezelő', '${order['fleetOrgName'] ?? '—'}'),
        _Fact('Jegyzőkönyv-típus', '${order['formTypeName'] ?? '—'}'),
        _Fact('Rögzítve', fmtDateTime(order['requestedAt'])),
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            color: AppColors.tintAmber,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Caption('Megjegyzés'), const SizedBox(height: 4), Text(notes)]),
          ),
        ],
      ]),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.name, this.value);
  final String name;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Caption(name)),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
        ]),
      );
}

class _VehicleSection extends StatelessWidget {
  const _VehicleSection({required this.vehicle, required this.order, required this.onAssign, required this.onUnassign});
  final Json vehicle;
  final Json order;
  final void Function(Json leg) onAssign;
  final void Function(Json leg) onUnassign;

  @override
  Widget build(BuildContext context) {
    final stops = ((vehicle['stops'] as List?) ?? const []).cast<Json>().toList()
      ..sort((a, b) => (a['sequenceNo'] as num).compareTo(b['sequenceNo'] as num));
    final legs = ((vehicle['legs'] as List?) ?? const []).cast<Json>().toList()
      ..sort((a, b) => (a['sequenceNo'] as num).compareTo(b['sequenceNo'] as num));
    final model = [vehicle['make'], vehicle['model']].where((p) => p != null && '$p'.isNotEmpty).join(' · ');
    final user = [vehicle['userName'], vehicle['userPhone'], vehicle['userEmail']].where((p) => p != null && '$p'.isNotEmpty).join(' · ');
    Json? stopOf(String? key) => _first(stops.where((s) => s['stopKey'] == key));
    final orderOpen = ['ACCEPTED', 'IN_PROGRESS'].contains(order['status']);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 12),
      Container(
        color: AppColors.tintBlue,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PlateTag('${vehicle['registrationNumber'] ?? '—'}', large: true),
          if (model.isNotEmpty) ...[const SizedBox(height: 6), Text(model, style: const TextStyle(fontWeight: FontWeight.w600))],
        ]),
      ),
      if (user.isNotEmpty)
        Container(
          color: AppColors.sheet000,
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Caption('Használó'), const SizedBox(height: 2), Text(user)])),
            if ('${vehicle['userPhone'] ?? ''}'.isNotEmpty)
              IconButton(tooltip: 'Hívás', icon: const Icon(Icons.phone_outlined), onPressed: () => openUri(context, telUri('${vehicle['userPhone']}'))),
          ]),
        ),
      const SectionHead('Útvonal'),
      for (var i = 0; i < stops.length; i++) ...[
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _StopCard(stop: stops[i], index: i)),
        if (i < stops.length - 1)
          _LegConnector(leg: _first(legs.where((l) => l['fromStopKey'] == stops[i]['stopKey'] && l['toStopKey'] == stops[i + 1]['stopKey']))),
      ],
      const SectionHead('Utak', hint: 'sofőr, időpontok, jegyzőkönyvek'),
      for (final leg in legs)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: _LegCard(
            leg: leg,
            from: stopOf(leg['fromStopKey']?.toString()),
            to: stopOf(leg['toStopKey']?.toString()),
            canAssign: orderOpen && ['PLANNED', 'ASSIGNED'].contains(leg['status']),
            onAssign: () => onAssign(leg),
            onUnassign: () => onUnassign(leg),
          ),
        ),
    ]);
  }
}

Json? _first(Iterable<Json> items) => items.isEmpty ? null : items.first;

String placeName(Json? stop) {
  if (stop == null) return '—';
  final company = '${stop['companyName'] ?? ''}'.trim();
  return company.isNotEmpty ? company : '${stop['addressLine'] ?? '—'}';
}

class _StopCard extends StatelessWidget {
  const _StopCard({required this.stop, required this.index});
  final Json stop;
  final int index;

  @override
  Widget build(BuildContext context) {
    final estimated = stop['plannedEstimated'] == true || stop['plannedEstimated'] == 1;
    final contact = [stop['contactName'], stop['contactPhone'], stop['contactEmail']].where((p) => p != null && '$p'.isNotEmpty).join(' · ');
    final notes = '${stop['notes'] ?? ''}'.trim();
    final phone = '${stop['contactPhone'] ?? ''}';
    return Container(
      decoration: BoxDecoration(color: AppColors.sheet000, border: Border.all(color: AppColors.rule)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 30,
          height: 30,
          color: AppColors.panel900,
          alignment: Alignment.center,
          child: Text('${index + 1}', style: const TextStyle(fontFamily: condensed, fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Caption('${stop['stopTypeName'] ?? label('${stop['stopType']}')}'),
              const SizedBox(height: 4),
              if (stop['plannedFrom'] != null)
                Text.rich(TextSpan(children: [
                  TextSpan(text: '${estimated ? '~ ' : ''}${fmtDateTime(stop['plannedFrom'])}'),
                  if (estimated) const TextSpan(text: '  ±30 p', style: TextStyle(fontSize: 12)),
                ]), style: TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular, color: estimated ? AppColors.signalAmber : AppColors.ink900)),
              if (stop['plannedTo'] != null)
                Text('tovább: ${fmtDateTime(stop['plannedTo'])}', style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.signalViolet, fontFeatures: tabular)),
              const SizedBox(height: 4),
              if ('${stop['companyName'] ?? ''}'.trim().isNotEmpty) Text('${stop['companyName']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${stop['addressLine'] ?? '—'}'),
              if (contact.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(contact, style: const TextStyle(fontSize: 13))),
              if (notes.isNotEmpty) Text('„$notes”', style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
              Row(children: [
                TextButton.icon(
                  onPressed: () => openUri(context, mapsUri(lat: stop['latitude']?.toString(), lng: stop['longitude']?.toString(), address: stop['addressLine']?.toString())),
                  icon: const Icon(Icons.place_outlined, size: 20),
                  label: const Text('Térkép'),
                ),
                if (phone.isNotEmpty)
                  TextButton.icon(onPressed: () => openUri(context, telUri(phone)), icon: const Icon(Icons.phone_outlined, size: 20), label: const Text('Hívás')),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Between two stops: "1. ÚT", its status and driver, as on the web's route.
class _LegConnector extends StatelessWidget {
  const _LegConnector({required this.leg});
  final Json? leg;

  @override
  Widget build(BuildContext context) {
    final l = leg;
    return Padding(
      padding: const EdgeInsets.only(left: 26),
      child: Container(
        decoration: const BoxDecoration(border: Border(left: BorderSide(color: AppColors.ruleFirm, width: 2))),
        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
        child: l == null
            ? const SizedBox(height: 8)
            : Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${l['sequenceNo']}. ÚT', style: const TextStyle(fontFamily: condensed, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: AppColors.signalBlue)),
                StatusPlate('${l['status']}'),
                Text('${l['driverName'] ?? 'nincs sofőr'}'.trim(), style: const TextStyle(fontSize: 13)),
              ]),
      ),
    );
  }
}

class _LegCard extends StatelessWidget {
  const _LegCard({required this.leg, required this.from, required this.to, required this.canAssign, required this.onAssign, required this.onUnassign});
  final Json leg;
  final Json? from;
  final Json? to;
  final bool canAssign;
  final VoidCallback onAssign;
  final VoidCallback onUnassign;

  @override
  Widget build(BuildContext context) {
    final hasDriver = leg['driverId'] != null;
    final estimated = to?['plannedEstimated'] == true || to?['plannedEstimated'] == 1;
    return Sheet(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('${leg['sequenceNo']}. út', style: const TextStyle(fontFamily: condensed, fontSize: 18, fontWeight: FontWeight.w700)),
          const Spacer(),
          StatusPlate('${leg['status']}'),
        ]),
        const SizedBox(height: 4),
        Text('${placeName(from)} → ${placeName(to)}', style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _PlanActual(title: 'Felvétel', planned: fmtDateTime(leg['plannedStart']), actual: leg['actualStart'] == null ? '—' : fmtAfter(leg['plannedStart'], leg['actualStart']))),
          Expanded(
            child: _PlanActual(
              title: 'Leadás',
              planned: '${estimated ? '~ ' : ''}${fmtDateTime(leg['plannedEnd'])}',
              actual: leg['actualEnd'] != null ? fmtAfter(leg['plannedEnd'], leg['actualEnd']) : (leg['actualStart'] != null ? 'úton' : '—'),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _Protocol(title: 'Átvételi jkv.', inspection: leg['pickupInspection'] as Json?)),
          Expanded(child: _Protocol(title: 'Leadási jkv.', inspection: leg['dropoffInspection'] as Json?)),
        ]),
        const SizedBox(height: 10),
        const Caption('Sofőr'),
        const SizedBox(height: 2),
        hasDriver
            ? Text('${leg['driverName']}'.trim(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))
            : const Text('Nincs sofőr', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.signalAmber)),
        if (leg['status'] == 'CANCELLED' && '${leg['cancellationReason'] ?? ''}'.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('Lemondás oka: ${leg['cancellationReason']}', style: const TextStyle(color: AppColors.signalRed))),
        if (canAssign) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: onAssign,
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: Text(hasDriver ? 'MÁSIK SOFŐR' : 'SOFŐR KIOSZTÁSA'),
              ),
            ),
            if (hasDriver && leg['status'] == 'ASSIGNED') ...[
              const SizedBox(width: 8),
              OutlinedButton(onPressed: onUnassign, child: const Text('LEVÉTEL')),
            ],
          ]),
        ],
      ]),
    );
  }
}

class _PlanActual extends StatelessWidget {
  const _PlanActual({required this.title, required this.planned, required this.actual});
  final String title;
  final String planned;
  final String actual;

  @override
  Widget build(BuildContext context) {
    Widget line(String tag, String value) => Row(children: [
          SizedBox(width: 38, child: Text(tag, style: const TextStyle(fontFamily: condensed, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: AppColors.ink600))),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 14, fontFeatures: tabular))),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Caption(title),
      const SizedBox(height: 2),
      line('TERV', planned),
      line('TÉNY', actual),
    ]);
  }
}

class _Protocol extends StatelessWidget {
  const _Protocol({required this.title, required this.inspection});
  final String title;
  final Json? inspection;

  @override
  Widget build(BuildContext context) {
    final i = inspection;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Caption(title),
      const SizedBox(height: 4),
      if (i == null)
        const Text('—', style: TextStyle(color: AppColors.ink600))
      else
        Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          StatusPlate('${i['status']}'),
          Text(i['createdVia'] == 'ADMIN' ? 'Iroda' : 'Sofőr', style: const TextStyle(fontSize: 13)),
        ]),
    ]);
  }
}

/// The service's active drivers, searchable.
class _DriverPicker extends StatefulWidget {
  const _DriverPicker({required this.api, required this.currentId});
  final OfficeApi api;
  final String? currentId;

  @override
  State<_DriverPicker> createState() => _DriverPickerState();
}

class _DriverPickerState extends State<_DriverPicker> {
  late Future<List<Json>> _drivers = _load();
  String _query = '';

  Future<List<Json>> _load() async {
    final all = await widget.api.drivers();
    final mine = all.where((d) => '${d['belongsToMyService']}' == '1' || d['belongsToMyService'] == true).where((d) => d['status'] == 'ACTIVE').toList();
    mine.sort((a, b) => _name(a).compareTo(_name(b)));
    return mine;
  }

  static String _name(Json d) => '${d['lastName'] ?? ''} ${d['firstName'] ?? ''}'.trim();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 8), child: Caption('Sofőr kiosztása', color: AppColors.ink900)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              decoration: const InputDecoration(labelText: 'Keresés névre', prefixIcon: Icon(Icons.search)),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: AsyncBody<List<Json>>(
              future: _drivers,
              onRetry: () => setState(() => _drivers = _load()),
              builder: (context, drivers) {
                final shown = drivers.where((d) => _query.isEmpty || _name(d).toLowerCase().contains(_query)).toList();
                if (shown.isEmpty) return const Center(child: Text('Nincs ilyen aktív sofőr.'));
                return ListView.separated(
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (context, i) {
                    final d = shown[i];
                    final current = '${d['id']}' == widget.currentId;
                    return ListTile(
                      title: Text(_name(d), style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${d['email'] ?? ''}'),
                      trailing: current ? const StatusPlate('ASSIGNED', text: 'Jelenlegi') : const Icon(Icons.chevron_right),
                      enabled: !current,
                      onTap: () => Navigator.pop(context, d),
                    );
                  },
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}
