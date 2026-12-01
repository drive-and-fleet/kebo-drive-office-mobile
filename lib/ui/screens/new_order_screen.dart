import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/office_api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/address_field.dart';
import '../widgets/common.dart';
import 'order_screen.dart';

/// One stop of the form: place, address, map point and contact.
class _StopForm {
  final company = TextEditingController();
  final address = TextEditingController();
  final contactName = TextEditingController();
  final contactPhone = TextEditingController();
  double? lat;
  double? lng;

  void take(PickedPlace p) {
    if (p.companyName != null && company.text.trim().isEmpty) company.text = p.companyName!;
    lat = p.lat;
    lng = p.lng;
    if (contactName.text.trim().isEmpty && p.contactName != null) contactName.text = p.contactName!;
    if (contactPhone.text.trim().isEmpty && p.contactPhone != null) contactPhone.text = p.contactPhone!;
  }

  bool get hasPoint => lat != null && lng != null;
  void clear() {
    for (final c in [company, address, contactName, contactPhone]) {
      c.clear();
    }
    lat = null;
    lng = null;
  }
}

/// "Új fuvar": a car from A to B (optionally back again) – recorded by the office, so it is accepted
/// at once, and a driver can be assigned right after. Several stops: the route editor (next step).
class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({super.key, required this.api});
  final OfficeApi api;

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  late Future<(List<Json>, List<Json>)> _setup = _loadSetup();
  String? _fleetId;
  final _plate = TextEditingController();
  final _make = TextEditingController();
  final _model = TextEditingController();
  final _userName = TextEditingController();
  final _userPhone = TextEditingController();
  final _notes = TextEditingController();
  final _pickup = _StopForm();
  final _dropoff = _StopForm();
  DateTime? _when;
  bool _roundTrip = false;
  bool _sendConfirmation = false;
  bool _saving = false;
  String? _arrivalNote;
  DateTime? _arrival;
  String _lookedUp = '';

  Future<(List<Json>, List<Json>)> _loadSetup() async {
    final r = await Future.wait([widget.api.fleets(), widget.api.stopTypes()]);
    return (r[0], r[1]);
  }

  Future<void> _lookupPlate() async {
    final plate = _plate.text.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    if (plate.length < 5 || plate == _lookedUp) return;
    _lookedUp = plate;
    try {
      final v = await widget.api.vehicle(plate);
      if (v == null || !mounted) return;
      setState(() {
        if (_make.text.isEmpty) _make.text = '${v['make'] ?? ''}';
        if (_model.text.isEmpty) _model.text = '${v['model'] ?? ''}';
        if (_userName.text.isEmpty) _userName.text = '${v['userName'] ?? ''}';
        if (_userPhone.text.isEmpty) _userPhone.text = '${v['userPhone'] ?? ''}';
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ismert autó: az adatai kitöltve.')));
    } catch (_) {}
  }

  Future<void> _pickWhen() async {
    final now = DateTime.now();
    final base = _when ?? DateTime(now.year, now.month, now.day, now.hour + 1);
    final day = await showDatePicker(context: context, initialDate: base, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 400)));
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (time == null) return;
    setState(() => _when = DateTime(day.year, day.month, day.day, time.hour, time.minute));
    _estimate();
  }

  /// The arrival at the drop-off: departure + driving time rounded up to 5 minutes (as on the web).
  Future<void> _estimate() async {
    setState(() {
      _arrival = null;
      _arrivalNote = null;
    });
    final when = _when;
    if (when == null || !_pickup.hasPoint || !_dropoff.hasPoint) return;
    try {
      final secs = await widget.api.driveSeconds(_pickup.lat!, _pickup.lng!, _dropoff.lat!, _dropoff.lng!, when);
      if (secs == null || !mounted) return;
      final minutes = ((secs / 60) / 5).ceil() * 5;
      setState(() {
        _arrival = when.add(Duration(minutes: minutes));
        _arrivalNote = 'kb. ${(secs / 60).round()} perc út a forgalommal';
      });
    } catch (_) {}
  }

  String? _problem() {
    if (_fleetId == null) return 'Válaszd ki a flottakezelőt.';
    if (_plate.text.trim().isEmpty) return 'Add meg a rendszámot.';
    if (_pickup.address.text.trim().isEmpty) return 'Add meg a felvétel címét.';
    if (_when == null) return 'Add meg a felvétel időpontját.';
    if (_dropoff.address.text.trim().isEmpty) return 'Add meg a leadás címét.';
    return null;
  }

  Future<void> _save(List<Json> stopTypes) async {
    final problem = _problem();
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    Json? typeOf(String behavior) {
      for (final t in stopTypes) {
        if (t['behavior'] == behavior && t['status'] == 'ACTIVE') return t;
      }
      return null;
    }

    Json stop(int seq, _StopForm f, String behavior, {DateTime? at, bool estimated = false}) {
      final t = typeOf(behavior);
      String? blank(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
      return {
        'sequenceNo': seq,
        'stopType': behavior,
        if (t != null) 'stopTypeId': '${t['id']}',
        'addressLine': f.address.text.trim(),
        'companyName': ?blank(f.company),
        'contactName': ?blank(f.contactName),
        'contactPhone': ?blank(f.contactPhone),
        if (at != null) 'plannedFrom': at.toUtc().toIso8601String(),
        if (at != null && estimated) 'plannedEstimated': true,
        if (f.hasPoint) ...{'latitude': f.lat, 'longitude': f.lng, 'positionSource': 'SUGGEST'},
      };
    }

    final when = _when!;
    final arrival = _arrival;
    final back = arrival == null ? null : arrival.add(arrival.difference(when));
    final stops = <Json>[
      stop(1, _pickup, 'PICKUP', at: when),
      stop(2, _dropoff, _roundTrip ? 'WAIT' : 'DROPOFF', at: arrival, estimated: true),
      if (_roundTrip) stop(3, _pickup, 'DROPOFF', at: back, estimated: true),
    ];
    final legs = <Json>[
      {'sequenceNo': 1, 'fromStopSequenceNo': 1, 'toStopSequenceNo': 2, 'plannedStart': when.toUtc().toIso8601String(), if (arrival != null) 'plannedEnd': arrival.toUtc().toIso8601String()},
      if (_roundTrip)
        {'sequenceNo': 2, 'fromStopSequenceNo': 2, 'toStopSequenceNo': 3, if (arrival != null) 'plannedStart': arrival.toUtc().toIso8601String(), if (back != null) 'plannedEnd': back.toUtc().toIso8601String()},
    ];
    String? blank(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final body = <String, dynamic>{
      'fleetOrgId': _fleetId,
      'notes': ?blank(_notes),
      'sendConfirmation': _sendConfirmation,
      'vehicles': [
        {
          'registrationNumber': _plate.text.trim().toUpperCase(),
          'make': ?blank(_make),
          'model': ?blank(_model),
          'userName': ?blank(_userName),
          'userPhone': ?blank(_userPhone),
          'stops': stops,
          'legs': legs,
        }
      ],
    };
    setState(() => _saving = true);
    try {
      final created = await widget.api.createOrder(body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Fuvar rögzítve. Jöhet a sofőr kiosztása.')));
      _reset();
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderScreen(api: widget.api, orderId: '${created['id']}')));
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _reset() {
    setState(() {
      for (final c in [_plate, _make, _model, _userName, _userPhone, _notes]) {
        c.clear();
      }
      _pickup.clear();
      _dropoff.clear();
      _when = null;
      _arrival = null;
      _arrivalNote = null;
      _roundTrip = false;
      _sendConfirmation = false;
      _lookedUp = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<(List<Json>, List<Json>)>(
      future: _setup,
      onRetry: () => setState(() => _setup = _loadSetup()),
      builder: (context, setup) {
        final (fleets, stopTypes) = setup;
        return Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              const SectionHead('Megrendelő és autó'),
              _Block(children: [
                DropdownButtonFormField<String>(
                  initialValue: _fleetId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Flottakezelő'),
                  items: [for (final f in fleets) DropdownMenuItem(value: '${f['id']}', child: Text('${f['name']}', overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => setState(() => _fleetId = v),
                ),
                Focus(
                  onFocusChange: (has) => has ? null : _lookupPlate(),
                  child: TextField(
                    controller: _plate,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Rendszám', hintText: 'pl. ABC123'),
                    style: const TextStyle(fontFamily: condensed, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 1.5),
                    onSubmitted: (_) => _lookupPlate(),
                  ),
                ),
                Row(children: [
                  Expanded(child: TextField(controller: _make, decoration: const InputDecoration(labelText: 'Gyártmány'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _model, decoration: const InputDecoration(labelText: 'Típus'))),
                ]),
                Row(children: [
                  Expanded(child: TextField(controller: _userName, decoration: const InputDecoration(labelText: 'Használó (opcionális)'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _userPhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefon'))),
                ]),
              ]),
              const SectionHead('1. Felvétel'),
              _Block(children: [
                InkWell(
                  onTap: _pickWhen,
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Felvétel időpontja', suffixIcon: Icon(Icons.event)),
                    child: Text(_when == null ? 'Válassz napot és időt' : '${fmtDate(_when!)} ${fmtTime(_when!)} · ${weekday(_when!)}',
                        style: TextStyle(fontWeight: _when == null ? FontWeight.w400 : FontWeight.w700, color: _when == null ? AppColors.ink600 : AppColors.ink900)),
                  ),
                ),
                ..._stopFields(_pickup),
              ]),
              SectionHead(_roundTrip ? '2. Cél (a sofőr megvárja)' : '2. Leadás'),
              _Block(children: [
                ..._stopFields(_dropoff),
                if (_arrival != null)
                  Container(
                    padding: const EdgeInsets.all(10),
                    color: AppColors.tintAmber,
                    child: Text('Érkezés: ~ ${fmtDateTime(_arrival!.toIso8601String())} ±30 p · $_arrivalNote',
                        style: const TextStyle(color: AppColors.signalAmber, fontWeight: FontWeight.w600)),
                  ),
              ]),
              _Block(children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _roundTrip,
                  onChanged: (v) => setState(() => _roundTrip = v),
                  title: const Text('Visszaút a felvétel helyére', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('Körfuvar: a sofőr a célnál megvárja, majd visszaviszi az autót.'),
                ),
                if (_roundTrip)
                  Text('3. Leadás: ${_pickup.address.text.isEmpty ? 'a felvétel címe' : _pickup.address.text}', style: const TextStyle(color: AppColors.ink600)),
                const Text('Több megálló, más megállótípus: az útvonal a mentés után szerkeszthető.', style: TextStyle(fontSize: 13, color: AppColors.ink600)),
              ]),
              const SectionHead('Egyéb'),
              _Block(children: [
                TextField(controller: _notes, maxLines: 3, decoration: const InputDecoration(labelText: 'Megjegyzés a fuvarhoz')),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _sendConfirmation,
                  onChanged: (v) => setState(() => _sendConfirmation = v),
                  title: const Text('Visszaigazolás küldése a flottakezelőnek'),
                ),
              ]),
            ]),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: const BoxDecoration(color: AppColors.sheet000, border: Border(top: BorderSide(color: AppColors.rule))),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _saving ? null : () => _save(stopTypes),
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
                label: const Text('FUVAR RÖGZÍTÉSE'),
              ),
            ),
          ),
        ]);
      },
    );
  }

  List<Widget> _stopFields(_StopForm f) => [
        AddressField(
          api: widget.api,
          controller: f.address,
          onPicked: (p) {
            setState(() => f.take(p));
            _estimate();
          },
        ),
        TextField(controller: f.company, decoration: const InputDecoration(labelText: 'Cég / hely neve')),
        Row(children: [
          Expanded(child: TextField(controller: f.contactName, decoration: const InputDecoration(labelText: 'Kapcsolattartó'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: f.contactPhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefon'))),
        ]),
      ];
}

/// A white block of form fields with even spacing.
class _Block extends StatelessWidget {
  const _Block({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        color: AppColors.sheet000,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        margin: const EdgeInsets.only(bottom: 2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 10), child: c),
        ]),
      );
}
