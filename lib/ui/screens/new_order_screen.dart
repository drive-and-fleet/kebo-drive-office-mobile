import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/office_api.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/route_editor.dart';
import '../widgets/suggest_field.dart';
import 'order_screen.dart';

/// "Új fuvar": the car and its route – any number of stops, as on the web. Recorded by the
/// office, so the order is accepted at once and a driver can be assigned right after.
class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({super.key, required this.api, this.platformAdmin = false, this.ownOrgId});
  final OfficeApi api;
  /// A platform admin picks the driver service first (as on the web); a service's office works for its own.
  final bool platformAdmin;
  final String? ownOrgId;

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  late Future<(List<Json>, StopRules)> _setup = _loadSetup();
  StopRules? _rules;
  List<Json> _vehicles = const [];
  Future<void>? _vehiclesLoading;
  List<Json> _services = const [];
  List<Json> _templates = const [];
  String? _serviceId;
  String? _fleetId;
  final _plate = TextEditingController();
  final _make = TextEditingController();
  final _model = TextEditingController();
  final _userName = TextEditingController();
  final _userPhone = TextEditingController();
  final _userEmail = TextEditingController();
  final _notes = TextEditingController();
  List<EditStop> _stops = [];
  /// Extra fields of the service–fleet pair (e.g. Engedélyszám, MTR fuvar), with their values.
  List<Json> _orderFields = const [];
  final Map<String, TextEditingController> _fieldText = {};
  final Map<String, bool?> _fieldBool = {};
  bool _sendConfirmation = false;
  bool _saving = false;
  /// Bumped by a reset, so every field (drop-downs and the route editor too) starts fresh.
  int _gen = 0;

  Future<(List<Json>, StopRules)> _loadSetup() async {
    final r = await Future.wait([
      widget.api.fleets(),
      widget.api.stopTypes(),
      widget.api.stopBehaviors(),
      if (widget.platformAdmin) widget.api.services(),
    ]);
    final rules = StopRules(r[1], r[2]);
    _rules = rules;
    if (widget.platformAdmin) {
      _services = r[3];
      if (_serviceId == null && _services.length == 1) _serviceId = '${_services.first['id']}';
      widget.api.serviceOrgId = _serviceId;
    }
    _loadVehicles();
    _loadConfirmationDefault();
    widget.api.routeTemplates().then<void>((t) {
      if (mounted) setState(() => _templates = t);
    }, onError: (Object _) {});
    if (_stops.isEmpty) _stops = [EditStop(typeId: rules.pickupId), EditStop(typeId: rules.dropoffId)];
    return (r[0], rules);
  }

  /// The service's car registry (the plates it has carried), as the web's plate field.
  Future<void> _loadVehicles() {
    if (widget.platformAdmin && _serviceId == null) {
      _vehicles = const [];
      return _vehiclesLoading = Future.value();
    }
    return _vehiclesLoading = widget.api.serviceVehicles().then<void>((v) {
      _vehicles = v;
    }, onError: (Object _) {});
  }

  /// As on the web: the confirmation e-mail is on when the service's e-mail settings say so.
  void _loadConfirmationDefault() {
    final service = widget.platformAdmin ? _serviceId : widget.ownOrgId;
    if (service == null) return;
    widget.api.emailSettings(service).then<void>((s) {
      if (mounted && s != null) setState(() => _sendConfirmation = s['notifyOrderConfirmation'] != false);
    }, onError: (Object _) {});
  }

  void _pickService(String? id) {
    setState(() => _serviceId = id);
    widget.api.serviceOrgId = id;
    _loadVehicles();
    _loadConfirmationDefault();
    _loadOrderFields();
  }

  void _pickFleet(String? id) {
    setState(() => _fleetId = id);
    _loadOrderFields();
  }

  /// The pair's extra fields; another pair keeps only the values of its own fields.
  void _loadOrderFields() {
    final service = widget.platformAdmin ? _serviceId : widget.ownOrgId;
    final fleet = _fleetId;
    if (service == null || fleet == null) {
      setState(() => _orderFields = const []);
      return;
    }
    widget.api.orderFields(service, fleet).then<void>((fields) {
      if (!mounted || fleet != _fleetId) return;
      setState(() => _orderFields = fields);
    }, onError: (Object _) {
      if (mounted) setState(() => _orderFields = const []);
    });
  }

  TextEditingController _textOf(String fieldId) => _fieldText.putIfAbsent(fieldId, TextEditingController.new);

  /// The filled-in extra fields as the API takes them (empty ones are left out).
  List<Json> _customFields() {
    final out = <Json>[];
    for (final f in _orderFields) {
      final id = '${f['id']}';
      if ('${f['fieldType']}' == 'BOOLEAN') {
        final value = _fieldBool[id];
        if (value != null) out.add({'fieldId': id, 'value': value});
      } else {
        final text = _textOf(id).text.trim();
        if (text.isNotEmpty) out.add({'fieldId': id, 'value': text});
      }
    }
    return out;
  }

  @override
  void dispose() {
    for (final c in _fieldText.values) {
      c.dispose();
    }
    super.dispose();
  }

  // ── the car ──

  static String _norm(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();

  Future<List<Suggestion<Json>>> _searchPlate(String q) async {
    final key = _norm(q);
    // Typed before the registry arrived (or it failed): wait for it / ask again.
    if (_vehicles.isEmpty) await (_vehiclesLoading ?? _loadVehicles());
    if (_vehicles.isEmpty && (!widget.platformAdmin || _serviceId != null)) await _loadVehicles();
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
      _userEmail.text = '${v['userEmail'] ?? ''}';
    });
  }

  // ── saving ──

  String? _problem() {
    if (widget.platformAdmin && _serviceId == null) return 'Válassz sofőrszolgálatot.';
    if (_fleetId == null) return 'Válaszd ki a flottakezelőt.';
    if (_plate.text.trim().isEmpty) return 'Add meg a rendszámot.';
    if (!isEmailOrEmpty(_userEmail.text)) return 'A használó e-mail címe érvénytelen.';
    return _rules!.problem(_stops);
  }

  Future<void> _save() async {
    final rules = _rules!;
    final problem = _problem();
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    String? blank(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final (stops, legs) = routeBody(_stops, rules);
    final body = <String, dynamic>{
      'fleetOrgId': _fleetId,
      if (widget.platformAdmin) 'serviceOrgId': _serviceId,
      'notes': ?blank(_notes),
      'sendConfirmation': _sendConfirmation,
      if (_customFields().isNotEmpty) 'customFields': _customFields(),
      'vehicles': [
        {
          'registrationNumber': _plate.text.trim().toUpperCase(),
          'make': ?blank(_make),
          'model': ?blank(_model),
          'userName': ?blank(_userName),
          'userPhone': ?blank(_userPhone),
          'userEmail': ?blank(_userEmail),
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

  /// "Újrakezdés": the whole form back to empty (asks first when something is filled in).
  Future<void> _startOver() async {
    final filled = _fleetId != null ||
        [_plate, _make, _model, _userName, _userPhone, _userEmail, _notes].any((c) => c.text.trim().isNotEmpty) ||
        _stops.length > 2 ||
        _stops.any((s) => s.address.text.trim().isNotEmpty || s.company.text.trim().isNotEmpty || s.at != null);
    if (filled) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Újrakezdés'),
          content: const Text('Minden beírt adat törlődik: flottakezelő, autó, útvonal, megjegyzés. Újrakezded?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('MÉGSE')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.signalRed),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('TÖRLÉS'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    _reset();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Az űrlap kiürítve.')));
  }

  void _reset() {
    final rules = _rules!;
    setState(() {
      _gen++;
      _fleetId = null;
      if (widget.platformAdmin && _services.length != 1) {
        _serviceId = null;
        widget.api.serviceOrgId = null;
        _vehicles = const [];
      }
      for (final c in [_plate, _make, _model, _userName, _userPhone, _userEmail, _notes, ..._fieldText.values]) {
        c.clear();
      }
      _fieldBool.clear();
      _orderFields = const [];
      // The old fields are still on screen in this frame: dispose their controllers after it.
      final old = _stops;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final s in old) {
          s.dispose();
        }
      });
      _stops = [EditStop(typeId: rules.pickupId), EditStop(typeId: rules.dropoffId)];
    });
    _loadConfirmationDefault();
  }

  // ── the form ──

  @override
  Widget build(BuildContext context) {
    return AsyncBody<(List<Json>, StopRules)>(
      future: _setup,
      onRetry: () => setState(() => _setup = _loadSetup()),
      builder: (context, setup) {
        final (fleets, rules) = setup;
        return ListView(key: ValueKey(_gen), padding: const EdgeInsets.only(bottom: 24), children: [
              Container(
                color: AppColors.sheet000,
                padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                child: Row(children: [
                  const Expanded(child: Text('Új fuvar rögzítése', style: TextStyle(fontWeight: FontWeight.w600))),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: AppColors.signalRed),
                    onPressed: _saving ? null : _startOver,
                    icon: const Icon(Icons.restart_alt, size: 20),
                    label: const Text('ÚJRAKEZDÉS'),
                  ),
                ]),
              ),
              const SectionHead('Megrendelő és autó'),
              _Block(children: [
                if (widget.platformAdmin)
                  DropdownButtonFormField<String>(
                    initialValue: _serviceId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Sofőrszolgálat'),
                    items: [for (final f in _services) DropdownMenuItem(value: '${f['id']}', child: Text('${f['name']}', overflow: TextOverflow.ellipsis))],
                    onChanged: _pickService,
                  ),
                DropdownButtonFormField<String>(
                  initialValue: _fleetId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Flottakezelő'),
                  items: [for (final f in fleets) DropdownMenuItem(value: '${f['id']}', child: Text('${f['name']}', overflow: TextOverflow.ellipsis))],
                  onChanged: _pickFleet,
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
                TextField(
                  controller: _userEmail,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'Használó e-mail (opcionális)'),
                ),
              ]),
              if (_orderFields.isNotEmpty) ...[
                const SectionHead('További adatok'),
                _Block(children: [
                  for (final f in _orderFields)
                    if ('${f['fieldType']}' == 'BOOLEAN')
                      DropdownButtonFormField<bool?>(
                        initialValue: _fieldBool['${f['id']}'],
                        decoration: InputDecoration(labelText: '${f['label']}'),
                        items: const [
                          DropdownMenuItem<bool?>(value: null, child: Text('Nincs megadva')),
                          DropdownMenuItem<bool?>(value: true, child: Text('Igen')),
                          DropdownMenuItem<bool?>(value: false, child: Text('Nem')),
                        ],
                        onChanged: (v) => setState(() => _fieldBool['${f['id']}'] = v),
                      )
                    else
                      TextField(controller: _textOf('${f['id']}'), decoration: InputDecoration(labelText: '${f['label']}')),
                ]),
              ],
              SectionHead('Útvonal (${_stops.length} megálló, ${_stops.length - 1} út)'),
              RouteEditor(api: widget.api, rules: rules, stops: _stops, templates: _templates, onChanged: () => setState(() {})),
              const SectionHead('Megjegyzés'),
              _Block(children: [
                TextField(
                  controller: _notes,
                  minLines: 3,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Megjegyzés a fuvarhoz',
                    hintText: 'Amit a fuvarról tudni kell (opcionális)',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    alignLabelWithHint: true,
                  ),
                ),
              ]),
              const SectionHead('Visszaigazolás'),
              _Block(children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _sendConfirmation,
                  onChanged: (v) => setState(() => _sendConfirmation = v ?? false),
                  title: const Text('Megrendelés-visszaigazolás küldése e-mailben'),
                  subtitle: const Text('A flottakezelő céges címére megy, PDF-fel. Alapból az e-mail beállítások szerint.'),
                ),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _saving ? null : _save,
                  icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
                  label: const Text('FUVAR RÖGZÍTÉSE'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44), foregroundColor: AppColors.signalRed),
                  onPressed: _saving ? null : _startOver,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('ÚJRAKEZDÉS – ŰRLAP TÖRLÉSE'),
                ),
              ),
            ]);
      },
    );
  }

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
