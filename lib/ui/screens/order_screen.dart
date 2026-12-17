import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/office_api.dart';
import '../format.dart';
import '../labels.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/route_editor.dart' show StopRules;
import 'close_legs_screen.dart';
import 'office_protocol_screen.dart';
import 'protocol_screen.dart';
import 'route_edit_screen.dart';
import 'vehicle_edit_screen.dart';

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
    Future.wait([widget.api.stopTypes(), widget.api.stopBehaviors()]).then<void>((r) {
      if (mounted) setState(() => _rules = StopRules(r[0], r[1]));
    }, onError: (Object _) {});
  }

  String? _status;
  List<String> _transitions = const [];
  /// The stop types, for the colour of the stop numbers (grey until they arrive).
  StopRules? _rules;

  /// The order as last loaded (the close window works on it).
  Json? _data;
  /// Bumped on every reload, so the documents list loads again too.
  int _gen = 0;

  void _reload() {
    _gen++;
    setState(() => _order = widget.api.order(widget.orderId).then((o) {
          if (mounted) {
            setState(() {
              _status = '${(o['order'] as Map?)?['status']}';
              _data = o;
            });
          }
          return o;
        }));
    widget.api.transitions(widget.orderId).then((t) {
      if (mounted) setState(() => _transitions = t);
    }).catchError((_) {});
  }

  /// "Megrendelés lemondása" (mode order) or one trip's "Meghiúsult…" / "Lemondás…".
  Future<void> _close(CloseMode mode, [Json? anchor]) async {
    final data = _data;
    if (data == null) return;
    await _push(CloseLegsScreen(
      api: widget.api,
      order: data['order'] as Json,
      vehicles: ((data['vehicles'] as List?) ?? const []).cast<Json>(),
      mode: mode,
      anchor: anchor,
    ));
  }

  /// "Készre jelentés" / "Teljesítés lezárása", as the web's status buttons.
  Future<void> _statusAction(String endpoint) async {
    final review = endpoint == 'service-review';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(review ? 'Készre jelentés' : 'Teljesítés lezárása'),
        content: Text(review
            ? 'A fuvar szolgálati ellenőrzésre kerül. Folytatod?'
            : 'A fuvar lezárul: utána a jegyzőkönyvek, az útvonal és a sofőrök már nem módosíthatók. Lezárod?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('MÉGSE')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: review ? AppColors.signalBlue : AppColors.signalGreen),
            onPressed: () => Navigator.pop(context, true),
            child: Text(review ? 'KÉSZRE JELENTÉS' : 'LEZÁRÁS'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => widget.api.statusAction(widget.orderId, endpoint), review ? 'Készre jelentve.' : 'A fuvar lezárva.');
  }

  Future<void> _push(Widget screen) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => screen));
    if (changed == true && mounted) _reload();
  }

  Future<void> _accept() => _run(() => widget.api.accept(widget.orderId), 'A fuvarigény elfogadva. Jöhet a sofőr kiosztása.');

  Future<void> _reject() async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Fuvarigény elutasítása'),
        content: TextField(controller: reason, maxLines: 3, decoration: const InputDecoration(labelText: 'Indoklás (a flottakezelő látja)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('MÉGSE')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.signalRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('ELUTASÍTÁS'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => widget.api.reject(widget.orderId, reason.text.trim()), 'A fuvarigény elutasítva.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('FUVAR RÉSZLETEI'),
        actions: [
          IconButton(tooltip: 'Frissítés', onPressed: _reload, icon: const Icon(Icons.refresh)),
          if (_transitions.contains('CANCELLED') && _data != null)
            PopupMenuButton<String>(
              tooltip: 'Továbbiak',
              onSelected: (v) {
                if (v == 'cancel') _close(CloseMode.order);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'cancel', child: Text('Megrendelés lemondása…', style: TextStyle(color: AppColors.signalRed))),
              ],
            ),
        ],
      ),
      bottomNavigationBar: _status == 'REQUESTED'
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: const BoxDecoration(color: AppColors.sheet000, border: Border(top: BorderSide(color: AppColors.rule))),
                child: Row(children: [
                  Expanded(child: OutlinedButton(onPressed: _busy ? null : _reject, child: const Text('ELUTASÍTÁS'))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: AppColors.signalGreen),
                      onPressed: _busy ? null : _accept,
                      child: const Text('ELFOGADÁS'),
                    ),
                  ),
                ]),
              ),
            )
          : _statusBar(),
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
                  api: widget.api,
                  rules: _rules,
                  vehicle: vehicle,
                  order: data['order'] as Json,
                  onAssign: (leg) => _assign(leg),
                  onUnassign: (leg) => _unassign(leg),
                  onFail: (leg) => _close(CloseMode.fail, leg),
                  onCancel: (leg) => _close(CloseMode.cancel, leg),
                  onEditVehicle: () => _push(VehicleEditScreen(api: widget.api, orderId: widget.orderId, vehicle: vehicle)),
                  onEditRoute: () => _push(RouteEditScreen(api: widget.api, orderId: widget.orderId, vehicle: vehicle)),
                  onProtocol: (leg, type) => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => ProtocolScreen(api: widget.api, orderId: widget.orderId, legKey: '${leg['legKey']}', type: type))),
                  onRecord: (leg, type) => _push(OfficeProtocolScreen(api: widget.api, orderId: widget.orderId, legKey: '${leg['legKey']}', type: type)),
                ),
              _Documents(key: ValueKey(_gen), api: widget.api, orderId: widget.orderId),
            ]),
          ),
        ),
        if (_busy) const ColoredBox(color: Color(0x66FFFFFF), child: Center(child: CircularProgressIndicator())),
      ]),
    );
  }

  /// "Készre jelentés" / "Teljesítés lezárása" when the server allows them now.
  Widget? _statusBar() {
    final review = _transitions.contains('READY_FOR_SERVICE_REVIEW');
    final complete = _transitions.contains('COMPLETED');
    if (!review && !complete) return null;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: const BoxDecoration(color: AppColors.sheet000, border: Border(top: BorderSide(color: AppColors.rule))),
        child: Row(children: [
          if (review)
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : () => _statusAction('service-review'),
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('KÉSZRE JELENTÉS'),
              ),
            ),
          if (review && complete) const SizedBox(width: 10),
          if (complete)
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.signalGreen),
                onPressed: _busy ? null : () => _statusAction('complete'),
                icon: const Icon(Icons.task_alt),
                label: const Text('TELJESÍTÉS LEZÁRÁSA'),
              ),
            ),
        ]),
      ),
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
  const _VehicleSection({
    required this.api,
    required this.rules,
    required this.vehicle,
    required this.order,
    required this.onAssign,
    required this.onUnassign,
    required this.onFail,
    required this.onCancel,
    required this.onEditVehicle,
    required this.onEditRoute,
    required this.onProtocol,
    required this.onRecord,
  });
  final OfficeApi api;
  final StopRules? rules;
  final Json vehicle;
  final Json order;
  final void Function(Json leg) onAssign;
  final void Function(Json leg) onUnassign;
  final void Function(Json leg, String type) onProtocol;
  final void Function(Json leg, String type) onRecord;
  final void Function(Json leg) onFail;
  final void Function(Json leg) onCancel;
  final VoidCallback onEditVehicle;
  final VoidCallback onEditRoute;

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
    final routeEditable = ['REQUESTED', 'ACCEPTED', 'IN_PROGRESS'].contains(order['status']);
    // As on the web: a closed order or a cancelled trip takes no new protocol.
    final protocolsOpen = ['ACCEPTED', 'IN_PROGRESS', 'READY_FOR_SERVICE_REVIEW'].contains(order['status']);
    // As on the web: trips are closed by hand while the order is accepted, under way or waiting for review.
    final closable = ['ACCEPTED', 'IN_PROGRESS', 'READY_FOR_SERVICE_REVIEW'].contains(order['status']);
    final vehicleEditable = ['REQUESTED', 'ACCEPTED', 'IN_PROGRESS', 'READY_FOR_SERVICE_REVIEW'].contains(order['status']);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 12),
      Container(
        color: AppColors.tintBlue,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PlateTag('${vehicle['registrationNumber'] ?? '—'}', large: true),
              if (model.isNotEmpty) ...[const SizedBox(height: 6), Text(model, style: const TextStyle(fontWeight: FontWeight.w600))],
              if ('${vehicle['color'] ?? ''}'.trim().isNotEmpty) Text('${vehicle['color']}', style: const TextStyle(fontSize: 13)),
              if ('${vehicle['notes'] ?? ''}'.trim().isNotEmpty) Text('„${vehicle['notes']}”', style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
            ]),
          ),
          if (vehicleEditable)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 10), backgroundColor: AppColors.sheet000),
              onPressed: onEditVehicle,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('AUTÓ ADATAI'),
            ),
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
      _BandHead('Útvonal', '${stops.length} megálló'),
      if (!routeEditable) const SizedBox(height: 12),
      if (routeEditable)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: onEditRoute,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('ÚTVONAL SZERKESZTÉSE'),
          ),
        ),
      for (var i = 0; i < stops.length; i++) ...[
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _StopCard(
          stop: stops[i],
          index: i,
          color: rules?.colorOf(stops[i]['stopTypeId']?.toString(), i, stops.length, behavior: stops[i]['stopType']?.toString()) ?? AppColors.panel900,
        )),
        if (i < stops.length - 1)
          _LegConnector(leg: _first(legs.where((l) => l['fromStopKey'] == stops[i]['stopKey'] && l['toStopKey'] == stops[i + 1]['stopKey']))),
      ],
      const SizedBox(height: 28),
      _BandHead('Utak', '${legs.length} út · sofőr, időpontok, jegyzőkönyvek'),
      const SizedBox(height: 12),
      for (final leg in legs)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: _LegCard(
            leg: leg,
            from: stopOf(leg['fromStopKey']?.toString()),
            to: stopOf(leg['toStopKey']?.toString()),
            canAssign: orderOpen && ['PLANNED', 'ASSIGNED'].contains(leg['status']),
            canFail: closable && ['PLANNED', 'ASSIGNED', 'IN_PROGRESS'].contains(leg['status']),
            canCancel: closable && ['PLANNED', 'ASSIGNED'].contains(leg['status']),
            canRecord: protocolsOpen && leg['status'] != 'CANCELLED' && '${leg['driverName'] ?? ''}'.trim().isNotEmpty,
            tracking: leg['status'] == 'IN_PROGRESS' ? _Tracking(api: api, orderId: '${order['id']}', legKey: '${leg['legKey']}') : null,
            onAssign: () => onAssign(leg),
            onUnassign: () => onUnassign(leg),
            onFail: () => onFail(leg),
            onCancel: () => onCancel(leg),
            onProtocol: (type) => onProtocol(leg, type),
            onRecord: (type) => onRecord(leg, type),
          ),
        ),
    ]);
  }
}

/// The status a trip shows: a failed one reads "Meghiúsult", not "Lemondva" (as on the web).
String legStatus(Json leg) {
  final failed = leg['failed'] == true || leg['failed'] == 1 || '${leg['failed']}' == '1';
  return leg['status'] == 'CANCELLED' && failed ? 'DELIVERY_FAILED' : '${leg['status']}';
}

Json? _first(Iterable<Json> items) => items.isEmpty ? null : items.first;

String placeName(Json? stop) {
  if (stop == null) return '—';
  final company = '${stop['companyName'] ?? ''}'.trim();
  return company.isNotEmpty ? company : '${stop['addressLine'] ?? '—'}';
}

/// A section of the order on a dark band, so the route and the trips never run together.
class _BandHead extends StatelessWidget {
  const _BandHead(this.title, this.hint);
  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 16),
        color: AppColors.panel900,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(title.toUpperCase(), style: const TextStyle(fontFamily: condensed, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: Colors.white)),
          const SizedBox(width: 10),
          Expanded(child: Text(hint, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xFFB7C3CC)))),
        ]),
      );
}

class _StopCard extends StatelessWidget {
  const _StopCard({required this.stop, required this.index, required this.color});
  final Json stop;
  final int index;
  final Color color;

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
          color: color,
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
                Text('tovább: ${fmtPlanned(stop['plannedTo'], stop['plannedToTbd'])}', style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.signalViolet, fontFeatures: tabular)),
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
                StatusPlate(legStatus(l)),
                Text('${l['driverName'] ?? 'nincs sofőr'}'.trim(), style: const TextStyle(fontSize: 13)),
              ]),
      ),
    );
  }
}

class _LegCard extends StatelessWidget {
  const _LegCard({
    required this.leg,
    required this.from,
    required this.to,
    required this.canAssign,
    required this.canFail,
    required this.canCancel,
    required this.canRecord,
    required this.tracking,
    required this.onAssign,
    required this.onUnassign,
    required this.onFail,
    required this.onCancel,
    required this.onProtocol,
    required this.onRecord,
  });
  final Json leg;
  final Json? from;
  final Json? to;
  final bool canAssign;
  final bool canFail;
  final bool canCancel;
  final bool canRecord;
  final Widget? tracking;
  final VoidCallback onAssign;
  final VoidCallback onUnassign;
  final VoidCallback onFail;
  final VoidCallback onCancel;
  final void Function(String type) onProtocol;
  final void Function(String type) onRecord;

  @override
  Widget build(BuildContext context) {
    final driver = '${leg['driverName'] ?? ''}'.trim();
    final estimated = to?['plannedEstimated'] == true || to?['plannedEstimated'] == 1;
    final started = leg['actualStart'] != null;
    final pickup = leg['pickupInspection'] as Map?;
    final dropoff = leg['dropoffInspection'] as Map?;
    return Container(
      decoration: BoxDecoration(color: AppColors.sheet000, border: Border.all(color: AppColors.rule)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Head: "1. út" and status on the sheet-100 band, the route under it.
        Container(
          color: AppColors.sheet100,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(children: [
            Text('${leg['sequenceNo']}. ÚT', style: const TextStyle(fontFamily: condensed, fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
            const Spacer(),
            StatusPlate(legStatus(leg)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Line(caption: 'Honnan', value: placeName(from)),
            _Line(caption: 'Hová', value: placeName(to)),
            _Line(
              caption: 'Sofőr',
              child: driver.isEmpty
                  ? const Text('Nincs sofőr', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.signalAmber))
                  : Text(driver, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
        // Times: a small table, planned against actual.
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Table(
            columnWidths: const {0: FixedColumnWidth(84), 1: FlexColumnWidth(), 2: FlexColumnWidth()},
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            border: const TableBorder(horizontalInside: BorderSide(color: AppColors.rule)),
            children: [
              const TableRow(children: [SizedBox(), _Th('Terv'), _Th('Tény')]),
              TableRow(children: [
                const _Th('Felvétel', left: true),
                _Td(fmtPlanned(leg['plannedStart'], leg['plannedTimeTbd'])),
                _Td(started ? fmtAfter(leg['plannedStart'], leg['actualStart']) : '—'),
              ]),
              TableRow(children: [
                const _Th('Leadás', left: true),
                _Td(isFlag(leg['plannedTimeTbd']) ? '—' : '${estimated ? '~ ' : ''}${fmtDateTime(leg['plannedEnd'])}', color: estimated ? AppColors.signalAmber : null),
                _Td(leg['actualEnd'] != null ? fmtAfter(leg['plannedEnd'], leg['actualEnd']) : (started ? 'úton' : '—')),
              ]),
            ],
          ),
        ),
        ?tracking,
        const Divider(),
        _ProtocolRow(title: 'Átvételi jegyzőkönyv', inspection: pickup, onOpen: () => onProtocol('PICKUP'), onRecord: canRecord ? () => onRecord('PICKUP') : null),
        const Divider(),
        _ProtocolRow(title: 'Leadási jegyzőkönyv', inspection: dropoff, onOpen: () => onProtocol('DROPOFF'), onRecord: canRecord ? () => onRecord('DROPOFF') : null),
        if (leg['status'] == 'CANCELLED' && '${leg['cancellationReason'] ?? ''}'.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Text('${legStatus(leg) == 'DELIVERY_FAILED' ? 'Meghiúsulás' : 'Lemondás'} oka: ${leg['cancellationReason']}', style: const TextStyle(color: AppColors.signalRed)),
          ),
        if (canAssign)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onAssign,
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  label: Text(driver.isEmpty ? 'SOFŐR KIOSZTÁSA' : 'MÁSIK SOFŐR'),
                ),
              ),
              if (driver.isNotEmpty && leg['status'] == 'ASSIGNED') ...[
                const SizedBox(width: 8),
                OutlinedButton(onPressed: onUnassign, child: const Text('LEVÉTEL')),
              ],
            ]),
          ),
        if (canFail || canCancel)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 12, 0),
            child: Wrap(spacing: 4, children: [
              if (canFail)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: AppColors.signalRed),
                  onPressed: onFail,
                  icon: const Icon(Icons.report_outlined, size: 18),
                  label: const Text('MEGHIÚSULT…'),
                ),
              if (canCancel)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: AppColors.signalRed),
                  onPressed: onCancel,
                  icon: const Icon(Icons.block, size: 18),
                  label: const Text('LEMONDÁS…'),
                ),
            ]),
          ),
        const SizedBox(height: 8),
      ]),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.caption, this.value, this.child});
  final String caption;
  final String? value;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 72, child: Padding(padding: const EdgeInsets.only(top: 2), child: Caption(caption))),
          Expanded(child: child ?? Text(value ?? '—', style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );
}

class _Th extends StatelessWidget {
  const _Th(this.text, {this.left = false});
  final String text;
  final bool left;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(text.toUpperCase(),
            style: TextStyle(fontFamily: condensed, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: left ? AppColors.ink900 : AppColors.ink600)),
      );
}

class _Td extends StatelessWidget {
  const _Td(this.text, {this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(text, style: TextStyle(fontSize: 14, fontFeatures: tabular, fontWeight: FontWeight.w500, color: color)),
      );
}

class _ProtocolRow extends StatelessWidget {
  const _ProtocolRow({required this.title, required this.inspection, required this.onOpen, this.onRecord});
  final String title;
  final Map? inspection;
  final VoidCallback onOpen;

  /// The office may record it now (no closed protocol of this kind yet).
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) {
    final i = inspection;
    final done = i != null && i['status'] == 'COMPLETED';
    final record = done ? null : onRecord;
    final officeDraft = i != null && i['status'] == 'DRAFT' && i['createdVia'] == 'ADMIN';
    return InkWell(
      onTap: done ? onOpen : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(children: [
          Expanded(child: Caption(title, color: AppColors.ink900)),
          if (i == null)
            const Text('még nincs', style: TextStyle(color: AppColors.ink600))
          else ...[
            StatusPlate('${i['status']}'),
            const SizedBox(width: 6),
            Text(i['createdVia'] == 'ADMIN' ? 'Iroda' : 'Sofőr', style: const TextStyle(fontSize: 13)),
          ],
          if (record != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 10)),
                onPressed: record,
                child: Text(officeDraft ? 'FOLYTATÁS' : 'RÖGZÍTÉS'),
              ),
            )
          else
            SizedBox(width: 32, child: done ? const Icon(Icons.chevron_right, color: AppColors.signalBlue) : null),
        ]),
      ),
    );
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

/// "Helyzet" of a trip under way: the car's last position, the expected arrival and the share link
/// (as on the web). Polls every 30 s while the order is open.
class _Tracking extends StatefulWidget {
  const _Tracking({required this.api, required this.orderId, required this.legKey});
  final OfficeApi api;
  final String orderId;
  final String legKey;

  @override
  State<_Tracking> createState() => _TrackingState();
}

class _TrackingState extends State<_Tracking> {
  Json? _view;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final v = await widget.api.tracking(widget.orderId, widget.legKey);
      if (mounted) setState(() => _view = v);
    } catch (_) {/* nothing shown; the order itself reports errors */}
  }

  static String _ago(dynamic iso) {
    final d = parseTime(iso);
    if (d == null) return '—';
    final minutes = DateTime.now().difference(d).inMinutes;
    return minutes < 1 ? 'most' : minutes < 60 ? '$minutes perce' : '${fmtTime(d)}-kor';
  }

  static String _minutes(num seconds) {
    final m = (seconds / 60).round();
    return m < 60 ? '$m perc' : '${m ~/ 60} óra ${m % 60} perc';
  }

  @override
  Widget build(BuildContext context) {
    final v = _view;
    if (v == null) return const SizedBox.shrink();
    final last = v['last'] as Map?;
    final eta = v['eta'] as Map?;
    final active = v['active'] == true;
    final link = v['link']?.toString();
    if (last == null && !active) {
      if (v['sharingEnabled'] == false) {
        return const Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text('A helyzetmegosztás ki van kapcsolva (webes Beállítások → Fuvarszervezés).', style: TextStyle(fontSize: 13, color: AppColors.ink600)),
        );
      }
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(10),
      color: AppColors.tintGreen,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Caption('Helyzet', color: AppColors.signalGreen),
        const SizedBox(height: 4),
        if (last == null)
          const Text('Még nem érkezett helyzetadat a sofőr telefonjáról.')
        else
          Text('${active ? 'Frissítve' : 'Utolsó pont'}: ${_ago(last['recordedAt'])}', style: const TextStyle(fontWeight: FontWeight.w600)),
        if (active && eta != null)
          Text('Várható érkezés: kb. ${fmtTime(parseTime(eta['arriveAt'])!)} (${_minutes(eta['seconds'] as num)})',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, fontFeatures: tabular))
        else if (active && v['etaUnavailable'] != null)
          Text('Érkezés nem becsülhető – ${v['etaUnavailable']}', style: const TextStyle(color: AppColors.signalAmber)),
        Wrap(spacing: 4, children: [
          if (last != null)
            TextButton.icon(
              onPressed: () => openUri(context, mapsUri(lat: '${last['latitude']}', lng: '${last['longitude']}')),
              icon: const Icon(Icons.map_outlined, size: 20),
              label: const Text('Térképen'),
            ),
          if (active && link != null)
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A követő link a vágólapon.')));
              },
              icon: const Icon(Icons.link, size: 20),
              label: const Text('Követő link'),
            ),
        ]),
      ]),
    );
  }
}

/// "Dokumentumok": the order's generated PDFs (protocols, confirmation, summary) – open them,
/// or send one again by e-mail, as on the web. Download links are signed for five minutes, so
/// opening fetches a fresh one.
class _Documents extends StatefulWidget {
  const _Documents({super.key, required this.api, required this.orderId});
  final OfficeApi api;
  final String orderId;

  @override
  State<_Documents> createState() => _DocumentsState();
}

class _DocumentsState extends State<_Documents> {
  List<Json>? _docs;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<List<Json>> _load() async {
    try {
      final d = await widget.api.documentation(widget.orderId);
      final docs = ((d['documents'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (mounted) setState(() => _docs = docs);
      return docs;
    } catch (_) {
      // Documentation is optional: a missing one must not blank the order.
      if (mounted) setState(() => _docs = const []);
      return const [];
    }
  }

  Future<void> _open(Json doc) async {
    final fresh = await _load();
    final url = fresh.where((d) => '${d['id']}' == '${doc['id']}').map((d) => d['downloadUrl']).firstOrNull;
    if (!mounted) return;
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A PDF most nem érhető el.')));
      return;
    }
    await openUri(context, Uri.parse('$url'));
  }

  Future<void> _send(Json doc) async {
    final type = '${doc['documentType']}';
    final hint = type == 'ORDER_SUMMARY_PDF'
        ? 'üresen: a flottakezelő szervezeti e-mail címe'
        : type == 'ORDER_CONFIRMATION_PDF'
            ? 'üresen: a levél küldője, ha levélből jött, különben a flottakezelő címe'
            : 'üresen: a szokásos címzettek (kapcsolattartó, használó, további cím)';
    final to = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Dokumentum küldése'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${doc['title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text('A PDF csatolva megy ki a sofőrszolgálat levelezőszerveréről – akkor is, ha korábban már kiment.',
              style: TextStyle(fontSize: 13, color: AppColors.ink600)),
          const SizedBox(height: 10),
          TextField(
            controller: to,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(labelText: 'Címzett', hintText: 'e-mail cím', helperText: hint, helperMaxLines: 3, floatingLabelBehavior: FloatingLabelBehavior.always),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('MÉGSE')),
          FilledButton.icon(onPressed: () => Navigator.pop(context, true), icon: const Icon(Icons.send, size: 18), label: const Text('KÜLDÉS')),
        ],
      ),
    );
    if (ok != true) return;
    final address = to.text.trim();
    try {
      final sentTo = await widget.api.sendDocument(widget.orderId, '${doc['id']}', address.isEmpty ? null : address);
      messenger.showSnackBar(SnackBar(content: Text('A küldés elindult${sentTo.isEmpty ? '' : ' ide: ${sentTo.join(', ')}'}.')));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final docs = _docs;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _BandHead('Dokumentumok', docs == null ? 'betöltés…' : '${docs.length} PDF'),
      if (docs != null && docs.isEmpty)
        const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text('Még nincs dokumentum.', style: TextStyle(color: AppColors.ink600))),
      for (final d in docs ?? const <Json>[])
        Container(
          color: AppColors.sheet000,
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${d['title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(fmtDateTime(d['generatedAt']), style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
              ]),
            ),
            IconButton(tooltip: 'PDF megnyitása', onPressed: () => _open(d), icon: const Icon(Icons.picture_as_pdf_outlined, color: AppColors.signalBlue)),
            IconButton(tooltip: 'Küldés e-mailben', onPressed: () => _send(d), icon: const Icon(Icons.forward_to_inbox_outlined, color: AppColors.signalBlue)),
          ]),
        ),
    ]);
  }
}
