import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/office_api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/address_field.dart';
import '../widgets/common.dart';
import '../widgets/suggest_field.dart';
import 'order_screen.dart';

/// The stop types and what they do (`stop-types` + `stop-behaviors`), with the web's rules:
/// first / middle / last allowed; at a middle stop where the driver does not wait the car is
/// left, and the next trip starts at its own time (plannedTo).
class StopRules {
  StopRules(List<Json> types, List<Json> behaviors)
      : types = types.where((t) => t['status'] == 'ACTIVE').toList()..sort((a, b) => ((a['sortOrder'] ?? 0) as num).compareTo((b['sortOrder'] ?? 0) as num)),
        _behaviors = {for (final b in behaviors) '${b['code']}': b};
  final List<Json> types;
  final Map<String, Json> _behaviors;

  Json? typeById(String? id) {
    for (final t in types) {
      if ('${t['id']}' == id) return t;
    }
    return null;
  }

  Json? ruleOf(String? typeId) => _behaviors['${typeById(typeId)?['behavior']}'];
  bool _flag(Json? rule, String key) => rule != null && (rule[key] == true || rule[key] == 1);

  bool allowed(String? typeId, int index, int count) {
    final r = ruleOf(typeId);
    if (r == null) return false;
    if (index == 0) return _flag(r, 'allowFirst');
    if (index == count - 1) return _flag(r, 'allowLast');
    return _flag(r, 'allowMiddle');
  }

  List<Json> typesFor(int index, int count) => types.where((t) => allowed('${t['id']}', index, count)).toList();
  bool driverWaits(String? typeId) => _flag(ruleOf(typeId), 'driverWaits');

  /// A middle stop where the driver does not wait: the car is left and taken on later.
  bool leavesCar(String? typeId, int index, int count) => index > 0 && index < count - 1 && !driverWaits(typeId);

  String? firstId(bool Function(Json rule) match) {
    for (final t in types) {
      final r = _behaviors['${t['behavior']}'];
      if (r != null && match(r)) return '${t['id']}';
    }
    return null;
  }

  String? get pickupId => firstId((r) => _flag(r, 'allowFirst'));
  String? get dropoffId => firstId((r) => _flag(r, 'allowLast') && !_flag(r, 'allowFirst'));
  String? get waitId => firstId((r) => _flag(r, 'driverWaits') && _flag(r, 'allowMiddle'));
  String? get middleId => firstId((r) => _flag(r, 'allowMiddle'));
}

/// One stop of the form.
class _Stop {
  _Stop({this.typeId});
  String? typeId;
  final company = TextEditingController();
  final address = TextEditingController();
  final contactName = TextEditingController();
  final contactPhone = TextEditingController();
  double? lat;
  double? lng;
  DateTime? at; // first stop: the pickup time
  DateTime? leaveAt; // a stop where the car is left: when it is taken on again
  DateTime? eta; // computed arrival
  String? etaNote;
  List<Json> knownContacts = const [];

  bool get hasPoint => lat != null && lng != null;

  void copyPlaceFrom(_Stop other) {
    company.text = other.company.text;
    address.text = other.address.text;
    contactName.text = other.contactName.text;
    contactPhone.text = other.contactPhone.text;
    lat = other.lat;
    lng = other.lng;
    knownContacts = other.knownContacts;
  }

  void dispose() {
    for (final c in [company, address, contactName, contactPhone]) {
      c.dispose();
    }
  }
}

/// "Új fuvar": the car and its route – any number of stops, as on the web. Recorded by the
/// office, so the order is accepted at once and a driver can be assigned right after.
class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({super.key, required this.api});
  final OfficeApi api;

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  late Future<(List<Json>, StopRules)> _setup = _loadSetup();
  StopRules? _rules;
  List<Json> _vehicles = const [];
  String? _fleetId;
  final _plate = TextEditingController();
  final _make = TextEditingController();
  final _model = TextEditingController();
  final _userName = TextEditingController();
  final _userPhone = TextEditingController();
  final _notes = TextEditingController();
  List<_Stop> _stops = [];
  bool _sendConfirmation = false;
  bool _saving = false;
  int _estimateRun = 0;

  Future<(List<Json>, StopRules)> _loadSetup() async {
    final r = await Future.wait([widget.api.fleets(), widget.api.stopTypes(), widget.api.stopBehaviors()]);
    final rules = StopRules(r[1], r[2]);
    _rules = rules;
    widget.api.serviceVehicles().then((v) => _vehicles = v).catchError((_) => <Json>[]);
    if (_stops.isEmpty) _stops = [_Stop(typeId: rules.pickupId), _Stop(typeId: rules.dropoffId)];
    return (r[0], rules);
  }

  // ── the car ──

  static String _norm(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();

  Future<List<Suggestion<Json>>> _searchPlate(String q) async {
    final key = _norm(q);
    return _vehicles
        .where((v) => _norm('${v['registrationNumber']}').contains(key))
        .take(6)
        .map((v) => Suggestion(
              title: '${v['registrationNumber']}',
              subtitle: [v['make'], v['model'], v['userName']].where((p) => p != null && '$p'.isNotEmpty).join(' · '),
              value: v,
            ))
        .toList();
  }

  void _takeVehicle(Json v) {
    setState(() {
      _make.text = '${v['make'] ?? ''}';
      _model.text = '${v['model'] ?? ''}';
      _userName.text = '${v['userName'] ?? ''}';
      _userPhone.text = '${v['userPhone'] ?? ''}';
    });
  }

  // ── the route ──

  void _add({bool back = false}) {
    final rules = _rules!;
    setState(() {
      final last = _stops.last;
      final next = _Stop(typeId: rules.dropoffId);
      if (back) next.copyPlaceFrom(_stops.first);
      _stops.add(next);
      // The old last stop is now in the middle: a round trip waits there, else keep it if it may stay.
      final index = _stops.length - 2;
      if (back && rules.waitId != null) {
        last.typeId = rules.waitId;
      } else if (!rules.allowed(last.typeId, index, _stops.length)) {
        last.typeId = rules.middleId;
      }
    });
    _estimate();
  }

  void _remove(int i) {
    final rules = _rules!;
    setState(() {
      _stops.removeAt(i).dispose();
      final last = _stops.length - 1;
      if (!rules.allowed(_stops[last].typeId, last, _stops.length)) _stops[last].typeId = rules.dropoffId;
    });
    _estimate();
  }

  void _move(int i, int dir) {
    final j = i + dir;
    if (i < 1 || j < 1 || j >= _stops.length) return;
    setState(() {
      final s = _stops.removeAt(i);
      _stops.insert(j, s);
    });
    _estimate();
  }

  /// Arrivals, stop by stop: departure + driving time rounded up to 5 minutes (as on the web).
  /// The car leaves the first stop at the pickup time, a waiting stop on arrival, and a stop
  /// where it was left at the agreed pickup-again time.
  Future<void> _estimate() async {
    final run = ++_estimateRun;
    final rules = _rules;
    if (rules == null) return;
    DateTime? departure = _stops.first.at;
    for (var i = 1; i < _stops.length; i++) {
      final prev = _stops[i - 1];
      final stop = _stops[i];
      DateTime? eta;
      String? note;
      if (departure != null && prev.hasPoint && stop.hasPoint) {
        try {
          final secs = await widget.api.driveSeconds(prev.lat!, prev.lng!, stop.lat!, stop.lng!, departure);
          if (run != _estimateRun) return;
          if (secs != null) {
            eta = departure.add(Duration(minutes: ((secs / 60) / 5).ceil() * 5));
            note = 'kb. ${(secs / 60).round()} perc út a forgalommal';
          }
        } catch (_) {}
      }
      if (!mounted || run != _estimateRun) return;
      setState(() {
        stop.eta = eta;
        stop.etaNote = note;
      });
      departure = rules.leavesCar(stop.typeId, i, _stops.length) ? stop.leaveAt : eta;
    }
  }

  Future<DateTime?> _pickDateTime(DateTime? current) async {
    final now = DateTime.now();
    final base = current ?? DateTime(now.year, now.month, now.day, now.hour + 1);
    final day = await showDatePicker(context: context, initialDate: base, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 400)));
    if (day == null || !mounted) return null;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (time == null) return null;
    return DateTime(day.year, day.month, day.day, time.hour, time.minute);
  }

  // ── saving ──

  String? _problem() {
    final rules = _rules!;
    if (_fleetId == null) return 'Válaszd ki a flottakezelőt.';
    if (_plate.text.trim().isEmpty) return 'Add meg a rendszámot.';
    if (_stops.length < 2) return 'Legalább két megálló kell.';
    for (var i = 0; i < _stops.length; i++) {
      final s = _stops[i];
      final n = i + 1;
      if (s.typeId == null) return 'A(z) $n. megálló típusa nincs kiválasztva.';
      if (!rules.allowed(s.typeId, i, _stops.length)) {
        final name = rules.typeById(s.typeId)?['name'];
        if (i == _stops.length - 1 && rules.driverWaits(s.typeId)) return 'A(z) „$name” után is kell egy megálló, ahová a sofőr továbbviszi az autót.';
        return 'A(z) „$name” nem lehet a(z) $n. megálló.';
      }
      if (s.address.text.trim().isEmpty) return 'Add meg a(z) $n. megálló címét.';
      if (rules.leavesCar(s.typeId, i, _stops.length) && s.leaveAt == null) return 'Add meg, mikor viszik tovább az autót a(z) $n. megállóból.';
    }
    if (_stops.first.at == null) return 'Add meg a felvétel időpontját.';
    return null;
  }

  Future<void> _save() async {
    final rules = _rules!;
    final problem = _problem();
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    String? blank(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    String iso(DateTime d) => d.toUtc().toIso8601String();
    final count = _stops.length;
    final stops = <Json>[];
    final departures = <DateTime?>[];
    for (var i = 0; i < count; i++) {
      final s = _stops[i];
      final type = rules.typeById(s.typeId)!;
      final arrival = i == 0 ? s.at : s.eta;
      final leaves = rules.leavesCar(s.typeId, i, count);
      departures.add(i == 0 ? s.at : (leaves ? s.leaveAt : s.eta));
      stops.add({
        'sequenceNo': i + 1,
        'stopType': '${type['behavior']}',
        'stopTypeId': '${type['id']}',
        'addressLine': s.address.text.trim(),
        'companyName': ?blank(s.company),
        'contactName': ?blank(s.contactName),
        'contactPhone': ?blank(s.contactPhone),
        if (arrival != null) 'plannedFrom': iso(arrival),
        if (i > 0 && arrival != null) 'plannedEstimated': true,
        if (leaves && s.leaveAt != null) 'plannedTo': iso(s.leaveAt!),
        if (s.hasPoint) ...{'latitude': s.lat, 'longitude': s.lng, 'positionSource': 'SUGGEST'},
      });
    }
    final legs = [
      for (var i = 0; i < count - 1; i++)
        {
          'sequenceNo': i + 1,
          'fromStopSequenceNo': i + 1,
          'toStopSequenceNo': i + 2,
          if (departures[i] != null) 'plannedStart': iso(departures[i]!),
          if (_stops[i + 1].eta != null) 'plannedEnd': iso(_stops[i + 1].eta!),
        }
    ];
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
    final rules = _rules!;
    setState(() {
      for (final c in [_plate, _make, _model, _userName, _userPhone, _notes]) {
        c.clear();
      }
      for (final s in _stops) {
        s.dispose();
      }
      _stops = [_Stop(typeId: rules.pickupId), _Stop(typeId: rules.dropoffId)];
      _sendConfirmation = false;
    });
  }

  // ── the form ──

  @override
  Widget build(BuildContext context) {
    return AsyncBody<(List<Json>, StopRules)>(
      future: _setup,
      onRetry: () => setState(() => _setup = _loadSetup()),
      builder: (context, setup) {
        final (fleets, rules) = setup;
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
                SuggestField<Json>(
                  controller: _plate,
                  minLength: 2,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(fontFamily: condensed, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 1.5),
                  decoration: const InputDecoration(labelText: 'Rendszám', hintText: 'kezdd el gépelni – az ismert autókat felajánlja'),
                  search: _searchPlate,
                  onPicked: _takeVehicle,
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
              SectionHead('Útvonal (${_stops.length} megálló, ${_stops.length - 1} út)'),
              _summary(rules),
              for (var i = 0; i < _stops.length; i++) ...[
                if (i > 0) _legDivider(i),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _stopCard(i, rules)),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Row(children: [
                  Expanded(child: OutlinedButton.icon(onPressed: () => _add(), icon: const Icon(Icons.add), label: const Text('MEGÁLLÓ'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(onPressed: () => _add(back: true), icon: const Icon(Icons.u_turn_left), label: const Text('VISSZA IDE'))),
                ]),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Text('„Vissza ide”: körfuvar – a sofőr az előző megállóban megvárja az autót, és visszaviszi a felvétel helyére.',
                    style: TextStyle(fontSize: 13, color: AppColors.ink600)),
              ),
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
                onPressed: _saving ? null : _save,
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
                label: const Text('FUVAR RÖGZÍTÉSE'),
              ),
            ),
          ),
        ]);
      },
    );
  }

  /// "1. Felvétel · Schiller → 2. Leadás · …" as on the web's route editor.
  Widget _summary(StopRules rules) => Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        padding: const EdgeInsets.all(10),
        color: AppColors.tintBlue,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < _stops.length; i++)
            Text(
              '${i == 0 ? '' : '→ '}${i + 1}. ${rules.typeById(_stops[i].typeId)?['name'] ?? '?'}'
              '${_stops[i].company.text.trim().isNotEmpty ? ' · ${_stops[i].company.text.trim()}' : _stops[i].address.text.trim().isNotEmpty ? ' · ${_stops[i].address.text.trim()}' : ''}'
              '${i == 0 && _stops[i].at != null ? ' · ${fmtTime(_stops[i].at!)}' : _stops[i].eta != null ? ' · ~${fmtTime(_stops[i].eta!)}' : ''}',
              style: const TextStyle(fontSize: 13),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ]),
      );

  Widget _legDivider(int i) => Padding(
        padding: const EdgeInsets.only(left: 26),
        child: Container(
          decoration: const BoxDecoration(border: Border(left: BorderSide(color: AppColors.ruleFirm, width: 2))),
          padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
          child: Text('$i. ÚT', style: const TextStyle(fontFamily: condensed, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: AppColors.signalBlue)),
        ),
      );

  Widget _stopCard(int i, StopRules rules) {
    final s = _stops[i];
    final count = _stops.length;
    final allowedTypes = rules.typesFor(i, count);
    final valid = allowedTypes.any((t) => '${t['id']}' == s.typeId);
    final leaves = rules.leavesCar(s.typeId, i, count);
    return Container(
      decoration: BoxDecoration(color: AppColors.sheet000, border: Border.all(color: AppColors.rule)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: AppColors.sheet100,
          child: Row(children: [
            Container(
              width: 40,
              height: 48,
              color: AppColors.panel900,
              alignment: Alignment.center,
              child: Text('${i + 1}', style: const TextStyle(fontFamily: condensed, fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: valid ? s.typeId : null,
                  isExpanded: true,
                  hint: const Text('Válassz típust', style: TextStyle(color: AppColors.signalRed)),
                  style: const TextStyle(fontFamily: condensed, fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink900),
                  items: [for (final t in allowedTypes) DropdownMenuItem(value: '${t['id']}', child: Text('${t['name']}'.toUpperCase(), overflow: TextOverflow.ellipsis))],
                  onChanged: (v) {
                    setState(() => s.typeId = v);
                    _estimate();
                  },
                ),
              ),
            ),
            if (i > 0) ...[
              IconButton(tooltip: 'Feljebb', onPressed: i > 1 ? () => _move(i, -1) : null, icon: const Icon(Icons.arrow_upward, size: 20)),
              IconButton(tooltip: 'Lejjebb', onPressed: i < count - 1 ? () => _move(i, 1) : null, icon: const Icon(Icons.arrow_downward, size: 20)),
              IconButton(tooltip: 'Törlés', onPressed: count > 2 ? () => _remove(i) : null, icon: const Icon(Icons.delete_outline, size: 20)),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (i == 0)
              _gap(_TimeBox(
                label: 'Felvétel időpontja',
                value: s.at,
                onTap: () async {
                  final d = await _pickDateTime(s.at);
                  if (d == null) return;
                  setState(() => s.at = d);
                  _estimate();
                },
              )),
            _gap(AddressField(
              api: widget.api,
              controller: s.address,
              onPicked: (p) {
                setState(() {
                  if (p.companyName != null && s.company.text.trim().isEmpty) s.company.text = p.companyName!;
                  s.lat = p.lat;
                  s.lng = p.lng;
                  if (s.contactName.text.trim().isEmpty && p.contactName != null) s.contactName.text = p.contactName!;
                  if (s.contactPhone.text.trim().isEmpty && p.contactPhone != null) s.contactPhone.text = p.contactPhone!;
                });
                widget.api.placeContacts(p.address).then((list) {
                  if (mounted) setState(() => s.knownContacts = list);
                }).catchError((_) {});
                _estimate();
              },
            )),
            _gap(TextField(controller: s.company, decoration: const InputDecoration(labelText: 'Cég / hely neve'), onChanged: (_) => setState(() {}))),
            if (s.knownContacts.isNotEmpty)
              _gap(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Caption('Korábbi kapcsolattartók ezen a címen (${s.knownContacts.length})'),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final c in s.knownContacts.take(8))
                    ActionChip(
                      shape: const RoundedRectangleBorder(side: BorderSide(color: AppColors.ruleFirm)),
                      label: Text('${c['name']}'),
                      onPressed: () => setState(() {
                        s.contactName.text = '${c['name'] ?? ''}';
                        s.contactPhone.text = '${c['phone'] ?? ''}';
                      }),
                    ),
                ]),
              ])),
            _gap(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                flex: 3,
                child: SuggestField<Json>(
                  controller: s.contactName,
                  decoration: const InputDecoration(labelText: 'Kapcsolattartó'),
                  search: (q) async => (await widget.api.people(q))
                      .map((p) => Suggestion(
                            title: '${p['name']}',
                            subtitle: [p['phone'], p['email'], p['companyName']].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                            value: p,
                          ))
                      .toList(),
                  onPicked: (p) => setState(() => s.contactPhone.text = '${p['phone'] ?? ''}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: TextField(controller: s.contactPhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefon'))),
            ])),
            if (i > 0 && s.eta != null)
              _gap(Container(
                padding: const EdgeInsets.all(10),
                color: AppColors.tintAmber,
                child: Text('Érkezés: ~ ${fmtDate(s.eta!)} ${fmtTime(s.eta!)} ±30 p · ${s.etaNote ?? ''}',
                    style: const TextStyle(color: AppColors.signalAmber, fontWeight: FontWeight.w600)),
              )),
            if (leaves)
              _gap(_TimeBox(
                label: 'Továbbindulás (mikor viszik tovább az autót)',
                value: s.leaveAt,
                color: AppColors.signalViolet,
                onTap: () async {
                  final d = await _pickDateTime(s.leaveAt ?? s.eta);
                  if (d == null) return;
                  setState(() => s.leaveAt = d);
                  _estimate();
                },
              )),
            if (rules.driverWaits(s.typeId) && i > 0 && i < count - 1)
              _gap(const Text('A sofőr itt megvárja az autót, és továbbviszi.', style: TextStyle(fontSize: 13, color: AppColors.ink600))),
          ]),
        ),
      ]),
    );
  }

  Widget _gap(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 10), child: w);
}

class _TimeBox extends StatelessWidget {
  const _TimeBox({required this.label, required this.value, required this.onTap, this.color = AppColors.ink900});
  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.event)),
          child: Text(value == null ? 'Válassz napot és időt' : '${fmtDate(value!)} ${fmtTime(value!)} · ${weekday(value!)}',
              style: TextStyle(fontWeight: value == null ? FontWeight.w400 : FontWeight.w700, color: value == null ? AppColors.ink600 : color)),
        ),
      );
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
