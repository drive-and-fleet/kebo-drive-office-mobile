import 'package:flutter/material.dart';

import '../../api/office_api.dart';
import '../format.dart';
import '../theme.dart';
import 'address_field.dart';
import 'suggest_field.dart';

/// The stop types and what they do (`stop-types` + `stop-behaviors`), with the web's rules:
/// first / middle / last allowed; at a middle stop where the driver does not wait the car is
/// left, and the next trip starts at its own time (plannedTo).
class StopRules {
  StopRules(List<Json> types, List<Json> behaviors)
      : _all = types,
        types = types.where((t) => t['status'] == 'ACTIVE').toList()..sort((a, b) => ((a['sortOrder'] ?? 0) as num).compareTo((b['sortOrder'] ?? 0) as num)),
        _behaviors = {for (final b in behaviors) '${b['code']}': b};

  /// The active types, in order: what can be chosen.
  final List<Json> types;
  final List<Json> _all;
  final Map<String, Json> _behaviors;

  Json? typeById(String? id) {
    for (final t in _all) {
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

  /// What the drop-down offers, as on the web: the first stop the starting types, every later stop
  /// any type that may be in the middle or at the end (a middle-only type on the last stop adds the next one).
  List<Json> typesFor(int index, int count) => types.where((t) {
        final r = ruleOf('${t['id']}');
        if (r == null || r['status'] == 'INACTIVE') return false;
        return index == 0 ? _flag(r, 'allowFirst') : _flag(r, 'allowMiddle') || _flag(r, 'allowLast');
      }).toList();
  bool driverWaits(String? typeId) => _flag(ruleOf(typeId), 'driverWaits');

  /// A middle stop where the driver does not wait: the car is left and taken on later.
  bool leavesCar(String? typeId, int index, int count) => index > 0 && index < count - 1 && !driverWaits(typeId);

  String? firstId(bool Function(Json rule) match) {
    for (final t in types) {
      final r = _behaviors['${t['behavior']}'];
      if (r != null && r['status'] != 'INACTIVE' && match(r)) return '${t['id']}';
    }
    return null;
  }

  String? get pickupId => firstId((r) => _flag(r, 'allowFirst'));
  String? get dropoffId => firstId((r) => _flag(r, 'allowLast') && !_flag(r, 'allowFirst'));
  String? get waitId => firstId((r) => _flag(r, 'driverWaits') && _flag(r, 'allowMiddle'));
  String? get middleId => firstId((r) => _flag(r, 'allowMiddle'));

  /// A middle stop where the car is left and taken on later (not waited for).
  String? get laterId => firstId((r) => _flag(r, 'allowMiddle') && !_flag(r, 'allowLast') && !_flag(r, 'driverWaits'));

  Json? _ruleFor(String? typeId, String? behavior) => ruleOf(typeId) ?? _behaviors['$behavior'];

  /// The colour of a stop's number, as on the web: start blue, waiting amber, left for later
  /// violet, end green; grey while the type is not chosen.
  Color colorOf(String? typeId, int index, int count, {String? behavior}) {
    final r = _ruleFor(typeId, behavior);
    if (r == null) return AppColors.ink600;
    if (_flag(r, 'driverWaits')) return AppColors.signalAmber;
    if (index > 0 && index < count - 1) return AppColors.signalViolet;
    if (index == 0 || (_flag(r, 'allowFirst') && !_flag(r, 'allowMiddle') && !_flag(r, 'allowLast'))) return AppColors.signalBlue;
    return AppColors.signalGreen;
  }

  /// When the service has no saved order types: the usual shapes, from the active stop types.
  List<Json> builtInTemplates() => [
        if (pickupId != null && dropoffId != null) {'name': 'Egyszerű (A → B)', 'stopTypeIds': [pickupId, dropoffId], 'returnToStart': false},
        if (pickupId != null && waitId != null && dropoffId != null)
          {'name': 'Körfuvar (megvárja)', 'stopTypeIds': [pickupId, waitId, dropoffId], 'returnToStart': true},
        if (pickupId != null && laterId != null && dropoffId != null)
          {'name': 'Leadás, később vissza', 'stopTypeIds': [pickupId, laterId, dropoffId], 'returnToStart': true},
      ];

  String nameOf(EditStop s) => '${typeById(s.typeId)?['name'] ?? s.typeName ?? '?'}';

  /// The problem with the route in words (as the web says it), or null.
  String? problem(List<EditStop> stops) {
    if (stops.length < 2) return 'Legalább két megálló kell.';
    for (var i = 0; i < stops.length; i++) {
      final s = stops[i];
      final n = i + 1;
      if (!isEmailOrEmpty(s.contactEmail.text)) return 'A(z) $n. megálló e-mail címe érvénytelen.';
      if (typeById(s.typeId) == null) return 'A(z) $n. megálló típusa nincs kiválasztva.';
      if (!allowed(s.typeId, i, stops.length)) {
        final name = nameOf(s);
        if (i == stops.length - 1 && driverWaits(s.typeId)) return 'A(z) „$name” után is kell egy megálló, ahová a sofőr továbbviszi az autót.';
        if (i == 0) return 'A(z) „$name” nem lehet az első megálló.';
        if (i == stops.length - 1) return 'A(z) „$name” nem lehet az utolsó megálló.';
        return 'A(z) „$name” nem lehet köztes megálló ($n.).';
      }
      if (s.address.text.trim().isEmpty) return 'Add meg a(z) $n. megálló címét.';
      if (leavesCar(s.typeId, i, stops.length) && s.leaveAt == null) return 'Add meg, mikor viszik tovább az autót a(z) $n. megállóból.';
    }
    if (stops.first.at == null) return 'Add meg a felvétel időpontját.';
    return null;
  }

  /// When the car leaves stop [i]: the pickup time at the first, the agreed pickup-again time
  /// where it was left, otherwise its arrival.
  DateTime? departureOf(List<EditStop> stops, int i) {
    final s = stops[i];
    if (i == 0) return s.at;
    return leavesCar(s.typeId, i, stops.length) ? s.leaveAt : s.at;
  }
}

/// A stop a started or done trip touches (route edit of an order under way): its place, type and
/// arrival stay; `departed` – a trip already left from it – its pick-up-again time too;
/// `contactLocked` – a protocol was made there – its contact too. Same as the web and the server.
class StopLock {
  StopLock({required this.legNo, required this.done, required this.departed, required this.contactLocked});
  final int legNo;
  final bool done;
  final bool departed;
  bool contactLocked;

  String get text => 'A(z) $legNo. út ${done ? 'már teljesült' : 'már elindult'}: a megálló helye, típusa'
      '${departed ? ' és ideje' : ' és érkezési ideje'} nem módosítható. '
      '${contactLocked ? 'A jegyzőkönyv már elkészült, így a kapcsolattartó sem; a megjegyzés javítható.' : 'A kapcsolattartó és a megjegyzés javítható.'}';
}

/// One stop of the route form (a new order's or an existing route's).
class EditStop {
  EditStop({this.typeId}) {
    _watchContactName();
  }

  /// An existing stop of the route, as the order detail sends it.
  factory EditStop.fromJson(Json j) {
    double? num(dynamic v) => v == null ? null : double.tryParse('$v');
    final s = EditStop(typeId: j['stopTypeId']?.toString())
      ..stopKey = j['stopKey']?.toString()
      ..typeName = j['stopTypeName']?.toString()
      ..behavior = j['stopType']?.toString()
      ..at = parseTime(j['plannedFrom'])
      ..leaveAt = parseTime(j['plannedTo'])
      ..leaveDayOnly = isFlag(j['plannedToTbd'])
      ..estimated = j['plannedEstimated'] == true || j['plannedEstimated'] == 1
      ..lat = num(j['latitude'])
      ..lng = num(j['longitude']);
    s.company.text = '${j['companyName'] ?? ''}';
    s.address.text = '${j['addressLine'] ?? ''}';
    s.contactName.text = '${j['contactName'] ?? ''}';
    s.contactPhone.text = '${j['contactPhone'] ?? ''}';
    s.contactEmail.text = '${j['contactEmail'] ?? ''}';
    s.notes.text = '${j['notes'] ?? ''}';
    s._pointAddress = s.address.text;
    return s;
  }

  String? stopKey;
  String? typeId;
  String? typeName;
  String? behavior;
  final company = TextEditingController();
  final address = TextEditingController();
  final contactName = TextEditingController();
  final contactPhone = TextEditingController();
  /// Where the stop's protocol goes (handover / receiving contact).
  final contactEmail = TextEditingController();
  final notes = TextEditingController();
  double? lat;
  double? lng;
  String _pointAddress = '';

  /// The phone (and e-mail) were filled in from a known person of this name. If the
  /// name is then changed by hand, they belonged to somebody else: they are cleared.
  String? _contactFilledFor;

  void _watchContactName() {
    contactName.addListener(() {
      final filledFor = _contactFilledFor;
      if (filledFor != null && contactName.text.trim() != filledFor) {
        _contactFilledFor = null;
        contactPhone.clear();
        contactEmail.clear();
      }
    });
  }

  /// A known contact picked (suggestion, earlier contact at the address, saved place).
  void fillContact({required String name, String? phone, String? email}) {
    _contactFilledFor = null;
    contactName.text = name;
    contactPhone.text = phone ?? '';
    if (email != null && email.isNotEmpty) contactEmail.text = email;
    _contactFilledFor = name.trim().isEmpty ? null : name.trim();
  }

  /// The point was picked in this edit: only then is it sent (an unchanged address keeps its stored point).
  bool pickedNow = false;

  /// First stop: the pickup time. Later stops: the arrival (estimated when [estimated]).
  DateTime? at;
  bool estimated = false;

  /// A stop where the car is left: when it is taken on again.
  DateTime? leaveAt;
  /// Only the day of [leaveAt] is known ("időpont egyeztetés alatt"): it stands at the day's start.
  bool leaveDayOnly = false;
  String? etaNote;
  List<Json> knownContacts = const [];

  /// The map point belongs to the address as it is now (typing a new one drops it).
  bool get hasPoint => lat != null && lng != null && address.text.trim() == _pointAddress.trim();

  void setPoint(double? latitude, double? longitude) {
    lat = latitude;
    lng = longitude;
    _pointAddress = address.text;
    pickedNow = true;
  }

  void copyPlaceFrom(EditStop other) {
    company.text = other.company.text;
    address.text = other.address.text;
    contactName.text = other.contactName.text;
    contactPhone.text = other.contactPhone.text;
    contactEmail.text = other.contactEmail.text;
    lat = other.lat;
    lng = other.lng;
    _pointAddress = other._pointAddress;
    pickedNow = other.hasPoint;
    knownContacts = other.knownContacts;
  }

  void dispose() {
    for (final c in [company, address, contactName, contactPhone, contactEmail, notes]) {
      c.dispose();
    }
  }
}

/// Empty, or a plausible e-mail address.
bool isEmailOrEmpty(String v) => v.trim().isEmpty || RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v.trim());

String? _blank(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
String _iso(DateTime d) => d.toUtc().toIso8601String();

/// The stops and legs as the API takes them (new order: `vehicles[].stops/legs`, route edit: the PUT body).
/// [legKeyOf] gives the key of an existing trip between two existing stops, so it keeps its protocols.
(List<Json>, List<Json>) routeBody(List<EditStop> stops, StopRules rules, {String? Function(String? fromKey, String? toKey)? legKeyOf}) {
  final count = stops.length;
  final body = <Json>[];
  for (var i = 0; i < count; i++) {
    final s = stops[i];
    final type = rules.typeById(s.typeId);
    final leaves = rules.leavesCar(s.typeId, i, count);
    body.add({
      'stopKey': ?s.stopKey,
      'sequenceNo': i + 1,
      'stopType': ?(type?['behavior']?.toString() ?? s.behavior),
      'stopTypeId': ?s.typeId,
      'addressLine': s.address.text.trim(),
      'companyName': ?_blank(s.company),
      'contactName': ?_blank(s.contactName),
      'contactPhone': ?_blank(s.contactPhone),
      'contactEmail': ?_blank(s.contactEmail),
      'notes': ?_blank(s.notes),
      if (s.at != null) 'plannedFrom': _iso(s.at!),
      if (s.at != null) 'plannedEstimated': i > 0 && s.estimated,
      if (leaves && s.leaveAt != null) 'plannedTo': _iso(s.leaveAt!),
      if (leaves && s.leaveAt != null) 'plannedToTbd': s.leaveDayOnly,
      if (s.pickedNow && s.hasPoint) ...{'latitude': s.lat, 'longitude': s.lng, 'positionSource': 'SUGGEST'},
    });
  }
  final legs = <Json>[
    for (var i = 0; i < count - 1; i++)
      {
        'legKey': ?legKeyOf?.call(stops[i].stopKey, stops[i + 1].stopKey),
        'sequenceNo': i + 1,
        'fromStopSequenceNo': i + 1,
        'toStopSequenceNo': i + 2,
        if (rules.departureOf(stops, i) != null) 'plannedStart': _iso(rules.departureOf(stops, i)!),
        if (stops[i + 1].at != null && !_dayOnlyDeparture(rules, stops, i)) 'plannedEnd': _iso(stops[i + 1].at!),
        'plannedTimeTbd': _dayOnlyDeparture(rules, stops, i),
      }
  ];
  return (body, legs);
}

/// The route as on the web's editor: a summary line, one card per stop (type for its position,
/// place, contact, arrival estimate, pick-up-again time), "+ Megálló" and "Vissza ide".
/// Edits [stops] in place; [locks] (by stop key) keep what a started trip already used.
class RouteEditor extends StatefulWidget {
  const RouteEditor({super.key, required this.api, required this.rules, required this.stops, this.locks = const {}, this.onChanged, this.templates});
  final OfficeApi api;
  /// Saved order types (Beállítások → Megrendeléstípusok) offered above the stops, as on the web's
  /// new order; null: none offered (route edit). Empty: the usual shapes from the stop types.
  final List<Json>? templates;
  final StopRules rules;
  final List<EditStop> stops;
  final Map<String, StopLock> locks;
  final VoidCallback? onChanged;

  @override
  State<RouteEditor> createState() => _RouteEditorState();
}

class _RouteEditorState extends State<RouteEditor> {
  int _estimateRun = 0;

  List<EditStop> get _stops => widget.stops;
  StopRules get _rules => widget.rules;
  StopLock? _lock(EditStop s) => s.stopKey == null ? null : widget.locks[s.stopKey];

  void _changed() {
    setState(() {});
    widget.onChanged?.call();
  }

  void _add({bool back = false}) {
    final rules = _rules;
    final last = _stops.last;
    final next = EditStop(typeId: rules.dropoffId);
    if (back) next.copyPlaceFrom(_stops.first);
    _stops.add(next);
    // The old last stop is now in the middle: a round trip waits there, else keep it if it may stay.
    if (_lock(last) == null) {
      final index = _stops.length - 2;
      if (back && rules.waitId != null) {
        last.typeId = rules.waitId;
      } else if (!rules.allowed(last.typeId, index, _stops.length)) {
        last.typeId = rules.middleId;
      }
    }
    _changed();
    _estimate();
  }

  /// A type that cannot end the route picked on the last stop (waiting, leaving the car for later):
  /// the route goes on – a closing stop is added, back to the pick-up place as it usually is.
  void _afterTypeChange(int i) {
    final rules = _rules;
    if (i != _stops.length - 1 || i == 0 || rules.allowed(_stops[i].typeId, i, _stops.length)) return;
    final next = EditStop(typeId: rules.dropoffId);
    if (rules.driverWaits(_stops[i].typeId) || rules.leavesCar(_stops[i].typeId, i, _stops.length + 1)) next.copyPlaceFrom(_stops.first);
    _stops.add(next);
  }

  /// A saved order type picked: the stops get its types in order. What was typed for the first stops
  /// stays (by position); when it goes back to the start, the last stop gets the pick-up's place.
  void _applyTemplate(Json t) {
    final ids = ((t['stopTypeIds'] as List?) ?? const []).map((e) => '$e').toList();
    if (ids.length < 2 || ids.any((id) => _rules.typeById(id) == null)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ez a megrendeléstípus egy már nem létező megállótípusra hivatkozik. Javítsd a weben a Beállításokban.')));
      return;
    }
    final back = t['returnToStart'] == true || t['returnToStart'] == 1;
    final old = List<EditStop>.of(_stops);
    _stops.clear();
    for (var i = 0; i < ids.length; i++) {
      final kept = i < old.length && !(back && i == ids.length - 1 && i > 0 && old[i].address.text.trim().isEmpty) ? old[i] : null;
      final stop = kept ?? EditStop();
      stop.typeId = ids[i];
      if (kept == null && back && i == ids.length - 1) stop.copyPlaceFrom(_stops.first);
      _stops.add(stop);
    }
    for (final s in old) {
      if (!_stops.contains(s)) s.dispose();
    }
    _changed();
    _estimate();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${t['name']}: a megállók elkészültek${back ? ', a visszaérkezés a felvétel címére szól (átírható)' : ''}.')));
  }

  Widget _templateChips() {
    final list = widget.templates!.isEmpty ? _rules.builtInTemplates() : widget.templates!;
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Megrendeléstípus – egy koppintással kész az útvonal váza:', style: TextStyle(fontSize: 13, color: AppColors.ink600)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in list)
            ActionChip(
              avatar: Icon(t['returnToStart'] == true || t['returnToStart'] == 1 ? Icons.sync_alt : Icons.arrow_forward, size: 18, color: AppColors.signalBlue),
              label: Text('${t['name']}'),
              shape: const RoundedRectangleBorder(side: BorderSide(color: AppColors.ruleFirm)),
              backgroundColor: AppColors.sheet000,
              onPressed: () => _applyTemplate(t),
            ),
        ]),
      ]),
    );
  }

  void _remove(int i) {
    _stops.removeAt(i).dispose();
    final last = _stops.length - 1;
    if (_lock(_stops[last]) == null && !_rules.allowed(_stops[last].typeId, last, _stops.length)) _stops[last].typeId = _rules.dropoffId;
    _changed();
    _estimate();
  }

  /// No stop may be moved into or out of the locked start of the route.
  bool _canMove(int i, int dir) {
    final j = i + dir;
    return i > 0 && j >= 1 && j < _stops.length && _lock(_stops[i]) == null && _lock(_stops[j]) == null;
  }

  void _move(int i, int dir) {
    if (!_canMove(i, dir)) return;
    final s = _stops.removeAt(i);
    _stops.insert(i + dir, s);
    _changed();
    _estimate();
  }

  /// Arrivals, stop by stop: departure + driving time rounded up to 5 minutes (as on the web).
  /// A locked stop keeps its arrival; a stop that cannot be estimated keeps what it had.
  Future<void> _estimate() async {
    final run = ++_estimateRun;
    for (var i = 1; i < _stops.length; i++) {
      final prev = _stops[i - 1];
      final stop = _stops[i];
      if (_lock(stop) != null) continue;
      // Only the day of the pickup-again is known: no arrival can be estimated from it.
      if (_dayOnlyDeparture(_rules, _stops, i - 1)) {
        if (stop.estimated) {
          stop.at = null;
          stop.estimated = false;
          stop.etaNote = null;
          _changed();
        }
        continue;
      }
      final departure = _rules.departureOf(_stops, i - 1);
      if (departure == null || !prev.hasPoint || !stop.hasPoint) continue;
      try {
        final secs = await widget.api.driveSeconds(prev.lat!, prev.lng!, stop.lat!, stop.lng!, departure);
        if (!mounted || run != _estimateRun) return;
        if (secs != null) {
          stop.at = departure.add(Duration(minutes: ((secs / 60) / 5).ceil() * 5));
          stop.estimated = true;
          stop.etaNote = 'kb. ${(secs / 60).round()} perc út a forgalommal';
        }
      } catch (_) {}
      if (!mounted || run != _estimateRun) return;
      _changed();
    }
  }

  Future<DateTime?> _pickDateTime(DateTime? current) async {
    final now = DateTime.now();
    final base = current ?? DateTime(now.year, now.month, now.day, now.hour + 1);
    final first = base.isBefore(now) ? base : DateTime(now.year, now.month, now.day);
    final day = await showDatePicker(context: context, initialDate: base, firstDate: first, lastDate: now.add(const Duration(days: 400)));
    if (day == null || !mounted) return null;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (time == null) return null;
    return DateTime(day.year, day.month, day.day, time.hour, time.minute);
  }

  @override
  Widget build(BuildContext context) {
    final lastLocked = _lock(_stops.last) != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.templates != null) _templateChips(),
      _summary(),
      for (var i = 0; i < _stops.length; i++) ...[
        if (i > 0) _legDivider(i),
        Padding(key: ObjectKey(_stops[i]), padding: const EdgeInsets.symmetric(horizontal: 12), child: _stopCard(i)),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => _add(), icon: const Icon(Icons.add), label: const Text('MEGÁLLÓ'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: lastLocked ? null : () => _add(back: true), icon: const Icon(Icons.u_turn_left), label: const Text('VISSZA IDE'))),
        ]),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: Text('„Vissza ide”: körfuvar – a sofőr az előző megállóban megvárja az autót, és visszaviszi a felvétel helyére.',
            style: TextStyle(fontSize: 13, color: AppColors.ink600)),
      ),
    ]);
  }

  /// "1. Felvétel · Schiller → 2. Leadás · …" as on the web's route editor.
  Widget _summary() => Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        padding: const EdgeInsets.all(10),
        color: AppColors.tintBlue,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < _stops.length; i++)
            Text(
              '${i == 0 ? '' : '→ '}${i + 1}. ${_rules.nameOf(_stops[i])}'
              '${_stops[i].company.text.trim().isNotEmpty ? ' · ${_stops[i].company.text.trim()}' : _stops[i].address.text.trim().isNotEmpty ? ' · ${_stops[i].address.text.trim()}' : ''}'
              '${_stops[i].at != null ? ' · ${i > 0 && _stops[i].estimated ? '~' : ''}${fmtTime(_stops[i].at!)}' : ''}',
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

  Widget _stopCard(int i) {
    final rules = _rules;
    final s = _stops[i];
    final count = _stops.length;
    final lock = _lock(s);
    final allowedTypes = rules.typesFor(i, count);
    final valid = allowedTypes.any((t) => '${t['id']}' == s.typeId);
    final leaves = rules.leavesCar(s.typeId, i, count);
    final contactLocked = lock?.contactLocked ?? false;
    return Container(
      decoration: BoxDecoration(color: AppColors.sheet000, border: Border.all(color: lock != null ? AppColors.ruleFirm : AppColors.rule)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: AppColors.sheet100,
          child: Row(children: [
            Container(
              width: 40,
              height: 48,
              color: rules.colorOf(s.typeId, i, count),
              alignment: Alignment.center,
              child: Text('${i + 1}', style: const TextStyle(fontFamily: condensed, fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: lock != null
                  ? Row(children: [
                      Flexible(
                        child: Text(rules.nameOf(s).toUpperCase(),
                            overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: condensed, fontSize: 16, fontWeight: FontWeight.w700)),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.lock_outline, size: 16, color: AppColors.ink600),
                    ])
                  : DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: valid ? s.typeId : null,
                        isExpanded: true,
                        hint: const Text('Válassz típust', style: TextStyle(color: AppColors.signalRed)),
                        style: const TextStyle(fontFamily: condensed, fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink900),
                        items: [for (final t in allowedTypes) DropdownMenuItem(value: '${t['id']}', child: Text('${t['name']}'.toUpperCase(), overflow: TextOverflow.ellipsis))],
                        onChanged: (v) {
                          s.typeId = v;
                          _afterTypeChange(i);
                          _changed();
                          _estimate();
                        },
                      ),
                    ),
            ),
            if (i > 0) ...[
              IconButton(tooltip: 'Feljebb', onPressed: _canMove(i, -1) ? () => _move(i, -1) : null, icon: const Icon(Icons.arrow_upward, size: 20)),
              IconButton(tooltip: 'Lejjebb', onPressed: _canMove(i, 1) ? () => _move(i, 1) : null, icon: const Icon(Icons.arrow_downward, size: 20)),
              IconButton(tooltip: 'Törlés', onPressed: count > 2 && lock == null ? () => _remove(i) : null, icon: const Icon(Icons.delete_outline, size: 20)),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (lock != null) ...[
              _gap(Container(
                padding: const EdgeInsets.all(10),
                color: AppColors.sheet050,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.lock_outline, size: 18, color: AppColors.ink600),
                  const SizedBox(width: 8),
                  Expanded(child: Text(lock.text, style: const TextStyle(fontSize: 13, color: AppColors.ink600))),
                ]),
              )),
              _gap(_Facts([
                if (s.company.text.trim().isNotEmpty) ('Hely', s.company.text.trim()),
                ('Cím', s.address.text.trim()),
                if (s.at != null) (i == 0 ? 'Felvétel' : 'Érkezés', '${i > 0 && s.estimated ? '~ ' : ''}${fmtDateTime(s.at)}'),
                if (lock.departed && leaves && s.leaveAt != null) ('Továbbindulás', fmtDateTime(s.leaveAt)),
              ])),
            ] else ...[
              if (i == 0)
                _gap(TimeBox(
                  label: 'Felvétel időpontja',
                  value: s.at,
                  onTap: () async {
                    final d = await _pickDateTime(s.at);
                    if (d == null) return;
                    s.at = d;
                    _changed();
                    _estimate();
                  },
                )),
              _gap(AddressField(
                api: widget.api,
                controller: s.address,
                onPicked: (p) {
                  if (p.companyName != null && s.company.text.trim().isEmpty) s.company.text = p.companyName!;
                  s.setPoint(p.lat, p.lng);
                  if (!contactLocked) {
                    if (s.contactName.text.trim().isEmpty && s.contactPhone.text.trim().isEmpty && p.contactName != null) {
                      s.fillContact(name: p.contactName!, phone: p.contactPhone);
                    } else {
                      if (s.contactName.text.trim().isEmpty && p.contactName != null) s.contactName.text = p.contactName!;
                      if (s.contactPhone.text.trim().isEmpty && p.contactPhone != null) s.contactPhone.text = p.contactPhone!;
                    }
                  }
                  _changed();
                  widget.api.placeContacts(p.address).then((list) {
                    if (mounted) setState(() => s.knownContacts = list);
                  }).catchError((_) {});
                  _estimate();
                },
              )),
              _gap(TextField(controller: s.company, decoration: const InputDecoration(labelText: 'Cég / hely neve'), onChanged: (_) => _changed())),
            ],
            if (contactLocked)
              _gap(_Facts([
                ('Kapcsolattartó', [s.contactName.text.trim(), s.contactPhone.text.trim(), s.contactEmail.text.trim()].where((x) => x.isNotEmpty).join(' · ').ifEmpty('—')),
              ]))
            else ...[
              if (s.knownContacts.isNotEmpty)
                _gap(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Caption('Korábbi kapcsolattartók ezen a címen (${s.knownContacts.length})'),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final c in s.knownContacts.take(8))
                      ActionChip(
                        shape: const RoundedRectangleBorder(side: BorderSide(color: AppColors.ruleFirm)),
                        label: Text('${c['name']}'),
                        onPressed: () => setState(() => s.fillContact(name: '${c['name'] ?? ''}', phone: '${c['phone'] ?? ''}', email: '${c['email'] ?? ''}')),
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
                    onPicked: (p) => setState(() => s.fillContact(name: '${p['name'] ?? s.contactName.text}', phone: '${p['phone'] ?? ''}', email: '${p['email'] ?? ''}')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: TextField(controller: s.contactPhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefon'))),
              ])),
              _gap(TextField(
                controller: s.contactEmail,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: InputDecoration(labelText: i == 0 ? 'Átadó e-mail (ide megy a jegyzőkönyv)' : 'Átvevő e-mail (ide megy a jegyzőkönyv)'),
              )),
            ],
            if (i > 0 && lock == null && s.at != null)
              _gap(Container(
                padding: const EdgeInsets.all(10),
                color: AppColors.tintAmber,
                child: Text(
                    '${s.estimated ? 'Érkezés: ~ ' : 'Érkezés: '}${fmtDate(s.at!)} ${fmtTime(s.at!)}${s.estimated ? ' ±30 p' : ''}${s.etaNote != null ? ' · ${s.etaNote}' : ''}',
                    style: const TextStyle(color: AppColors.signalAmber, fontWeight: FontWeight.w600)),
              )),
            if (leaves && !(lock?.departed ?? false))
              _gap(TimeBox(
                label: 'Továbbindulás (mikor viszik tovább az autót)',
                value: s.leaveAt,
                color: AppColors.signalViolet,
                onTap: () async {
                  final d = await _pickDateTime(s.leaveAt ?? s.at);
                  if (d == null) return;
                  // A picked time is exact; with "csak a nap ismert" only its day counts.
                  s.leaveAt = s.leaveDayOnly ? DateTime(d.year, d.month, d.day) : d;
                  _changed();
                  _estimate();
                },
              )),
            if (leaves && !(lock?.departed ?? false))
              _gap(CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: s.leaveDayOnly,
                title: const Text('Csak a nap ismert (időpont egyeztetés alatt)'),
                onChanged: (v) {
                  s.leaveDayOnly = v ?? false;
                  final d = s.leaveAt;
                  if (d != null) s.leaveAt = s.leaveDayOnly ? DateTime(d.year, d.month, d.day) : DateTime(d.year, d.month, d.day, 8);
                  _changed();
                  _estimate();
                },
              )),
            if (rules.driverWaits(s.typeId) && i > 0 && i < count - 1)
              _gap(const Text('A sofőr itt megvárja az autót, és továbbviszi.', style: TextStyle(fontSize: 13, color: AppColors.ink600))),
            _gap(TextField(controller: s.notes, decoration: const InputDecoration(labelText: 'Megjegyzés a megállóhoz (opcionális)'))),
          ]),
        ),
      ]),
    );
  }

  Widget _gap(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 10), child: w);
}

/// The trip leaves a stop where the car was left and only the day of that is known.
bool _dayOnlyDeparture(StopRules rules, List<EditStop> stops, int i) =>
    i > 0 && rules.leavesCar(stops[i].typeId, i, stops.length) && stops[i].leaveDayOnly && stops[i].leaveAt != null;

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Read-only facts of a locked stop.
class _Facts extends StatelessWidget {
  const _Facts(this.rows);
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (name, value) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 110, child: Padding(padding: const EdgeInsets.only(top: 2), child: Caption(name))),
              Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600))),
            ]),
          ),
      ]);
}

/// A date-and-time field that opens the pickers.
class TimeBox extends StatelessWidget {
  const TimeBox({super.key, required this.label, required this.value, required this.onTap, this.color = AppColors.ink900});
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
