import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../api/api_client.dart';
import '../../api/office_api.dart';
import '../format.dart';
import '../labels.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// A photo taken for the protocol, uploaded when the protocol is saved.
class _Shot {
  _Shot(this.bytes, this.name, this.takenAt);
  final Uint8List bytes;
  final String name;
  final DateTime takenAt;
}

/// Irodai jegyzőkönyv: when the driver's app cannot record the protocol on site, the office
/// records it on the same form – fields, general note and photos straight from the camera.
/// Closing the pickup protocol starts the trip, closing the hand-over one ends it (as the
/// driver's would). A protocol the driver closes later supersedes it.
class OfficeProtocolScreen extends StatefulWidget {
  const OfficeProtocolScreen({super.key, required this.api, required this.orderId, required this.legKey, required this.type});
  final OfficeApi api;
  final String orderId;
  final String legKey;

  /// PICKUP or DROPOFF.
  final String type;

  @override
  State<OfficeProtocolScreen> createState() => _OfficeProtocolScreenState();
}

class _OfficeProtocolScreenState extends State<OfficeProtocolScreen> {
  late Future<Json> _context = widget.api.inspectionContext(widget.orderId, widget.legKey);
  Json? _form;
  final Map<String, dynamic> _values = {};
  final _note = TextEditingController();
  final List<_Shot> _shots = [];
  final _picker = ImagePicker();
  bool _saving = false;
  String? _progress;

  bool get _pickup => widget.type == 'PICKUP';
  String get _title => _pickup ? 'ÁTVÉTELI JEGYZŐKÖNYV' : 'LEADÁSI JEGYZŐKÖNYV';

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// The form's fields for this protocol (a field may be for the pickup, the hand-over or both).
  List<Json> _fields(Json form) => ((form['fields'] as List?) ?? const [])
      .cast<Map>()
      .map((f) => Map<String, dynamic>.from(f))
      .where((f) {
        final phase = '${(f['binding'] as Map?)?['phase'] ?? 'BOTH'}';
        return phase == 'BOTH' || phase == widget.type;
      })
      .toList();

  static Json _def(Json field) => Map<String, dynamic>.from(field['definition'] as Map);
  static bool _required(Json field) {
    final r = (field['binding'] as Map?)?['required'];
    return r == true || r == 1;
  }

  Future<void> _shoot(ImageSource source) async {
    try {
      final files = source == ImageSource.camera
          ? [?await _picker.pickImage(source: source, imageQuality: 85, maxWidth: 2560, maxHeight: 2560)]
          : await _picker.pickMultiImage(imageQuality: 85, maxWidth: 2560, maxHeight: 2560);
      for (final f in files) {
        final bytes = await f.readAsBytes();
        final taken = source == ImageSource.camera ? DateTime.now() : (await f.lastModified());
        if (!mounted) return;
        setState(() => _shots.add(_Shot(bytes, f.name.isEmpty ? 'foto.jpg' : f.name, taken)));
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A fotó nem készült el (kamera vagy galéria nem elérhető).')));
    }
  }

  List<Json> _payload(Json form) {
    final out = <Json>[];
    for (final field in _fields(form)) {
      final def = _def(field);
      final id = '${def['id']}';
      // A switch is always a value: off is "nem" (a required one is answered either way).
      final raw = def['dataType'] == 'BOOLEAN' ? _values[id] == true : _values[id];
      if (raw == null || (raw is String && raw.trim().isEmpty) || (raw is Set && raw.isEmpty)) continue;
      switch (def['dataType']) {
        case 'NUMBER':
          out.add({'fieldDefinitionId': id, 'valueNumber': '$raw'.replaceAll(',', '.').trim()});
        case 'BOOLEAN':
          out.add({'fieldDefinitionId': id, 'valueBoolean': raw == true});
        case 'DATE':
          out.add({'fieldDefinitionId': id, 'valueDate': isoDay(raw as DateTime)});
        case 'DATETIME':
          out.add({'fieldDefinitionId': id, 'valueDatetime': (raw as DateTime).toUtc().toIso8601String()});
        case 'SINGLE_SELECT':
          out.add({'fieldDefinitionId': id, 'optionIds': ['$raw']});
        case 'MULTI_SELECT':
          out.add({'fieldDefinitionId': id, 'optionIds': (raw as Set<String>).toList()});
        default:
          out.add({'fieldDefinitionId': id, 'valueText': '$raw'.trim()});
      }
    }
    return out;
  }

  String? _missing(Json form) {
    for (final field in _fields(form)) {
      final def = _def(field);
      if (!_required(field)) continue;
      final raw = _values['${def['id']}'];
      final empty = raw == null || (raw is String && raw.trim().isEmpty) || (raw is Set && raw.isEmpty);
      if (empty && def['dataType'] != 'BOOLEAN') return 'Kötelező mező: ${def['name']}';
    }
    return null;
  }

  Future<void> _save({required bool close}) async {
    final form = _form;
    if (form == null) return;
    final values = _payload(form);
    if (!values.any((v) => v['valueBoolean'] == null) && _note.text.trim().isEmpty && _shots.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tölts ki legalább egy mezőt, a megjegyzést, vagy készíts fotót.')));
      return;
    }
    if (close) {
      final missing = _missing(form);
      if (missing != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(missing)));
        return;
      }
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_pickup ? 'Átvételi jegyzőkönyv lezárása' : 'Leadási jegyzőkönyv lezárása'),
          content: Text('${_pickup ? 'A lezárással az út elindul' : 'A lezárással az út teljesül'}, és a jegyzőkönyv '
              'a beállítások szerint e-mailben is kimegy („Iroda által készült jegyzőkönyv”). Ha a sofőr később a saját appjában is lezárja, az övé lesz az érvényes.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('MÉGSE')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('LEZÁRÁS')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() {
      _saving = true;
      _progress = 'Mentés…';
    });
    try {
      final id = await widget.api.createInspection(widget.orderId, widget.legKey, widget.type, '${(form['form'] as Map)['id']}');
      await widget.api.saveInspectionValues(id, values, _note.text.trim().isEmpty ? null : _note.text.trim());
      // The photos go up before the closing, so the PDF made at the closing has them.
      for (var i = 0; i < _shots.length; i++) {
        if (mounted) setState(() => _progress = 'Fotó feltöltése ${i + 1}/${_shots.length}…');
        await widget.api.attachInspectionPhoto(id, _shots[i].bytes, _shots[i].name, _shots[i].takenAt);
      }
      if (mounted) setState(() => _shots.clear());
      if (close) await widget.api.completeInspection(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(close ? 'Jegyzőkönyv lezárva.' : 'Jegyzőkönyv piszkozatként mentve.')));
      if (close) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _progress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: AsyncBody<Json>(
        future: _context,
        onRetry: () => setState(() => _context = widget.api.inspectionContext(widget.orderId, widget.legKey)),
        builder: (context, ctx) {
          final forms = ((ctx['forms'] as List?) ?? const []).cast<Map>().map((f) => Map<String, dynamic>.from(f)).toList();
          final orderForm = ctx['orderFormTypeId']?.toString();
          _form ??= forms.isEmpty ? null : forms.firstWhere((f) => '${(f['form'] as Map)['id']}' == orderForm, orElse: () => forms.first);
          final vehicle = Map<String, dynamic>.from((ctx['vehicle'] as Map?) ?? const {});
          final leg = Map<String, dynamic>.from((ctx['leg'] as Map?) ?? const {});
          final noDriver = ctx['assignedDriverId'] == null;
          final form = _form;
          return Stack(children: [
            Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                  Container(
                    color: AppColors.sheet000,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Row(children: [
                      PlateTag('${vehicle['registrationNumber'] ?? '—'}'),
                      const SizedBox(width: 10),
                      Expanded(child: Text('${leg['sequenceNo']}. út · ${_pickup ? 'átvétel' : 'leadás'}', style: const TextStyle(fontWeight: FontWeight.w600))),
                    ]),
                  ),
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    padding: const EdgeInsets.all(10),
                    color: AppColors.tintBlue,
                    child: const Text(
                      'Irodai jegyzőkönyv: akkor rögzítsd, ha a sofőr appja nem tudja. A jegyzőkönyv a kiosztott sofőré, '
                      'a PDF-en „Iroda által készült jegyzőkönyv” áll. Sérülést és aláírást csak a sofőr appja rögzít.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                  if (noDriver)
                    _warn('Előbb rendelj sofőrt az úthoz: a jegyzőkönyv mindig a teljesítő sofőrhöz tartozik.')
                  else if (forms.isEmpty)
                    _warn('Ehhez a sofőrszolgálathoz nincs aktív jegyzőkönyv-típus (Beállítások a webes felületen).')
                  else if (form != null) ...[
                    if (forms.length > 1) ...[
                      const SectionHead('Jegyzőkönyv-típus'),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: DropdownButtonFormField<String>(
                          initialValue: '${(form['form'] as Map)['id']}',
                          isExpanded: true,
                          decoration: const InputDecoration(),
                          items: [for (final f in forms) DropdownMenuItem(value: '${(f['form'] as Map)['id']}', child: Text('${(f['form'] as Map)['name']}'))],
                          onChanged: (v) => setState(() {
                            _form = forms.firstWhere((f) => '${(f['form'] as Map)['id']}' == v);
                            _values.clear();
                          }),
                        ),
                      ),
                    ],
                    const SectionHead('Adatok'),
                    Container(
                      color: AppColors.sheet000,
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final field in _fields(form))
                          Padding(
                            key: ValueKey('${(form['form'] as Map)['id']}-${_def(field)['id']}'),
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _field(field),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: TextField(controller: _note, maxLines: 3, decoration: const InputDecoration(labelText: 'Általános megjegyzés')),
                        ),
                      ]),
                    ),
                    SectionHead('Fotók (${_shots.length})', hint: 'mentéskor töltődnek fel'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                            onPressed: _saving ? null : () => _shoot(ImageSource.camera),
                            icon: const Icon(Icons.photo_camera_outlined),
                            label: const Text('FOTÓ'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                            onPressed: _saving ? null : () => _shoot(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library_outlined),
                            label: const Text('GALÉRIÁBÓL'),
                          ),
                        ),
                      ]),
                    ),
                    if (_shots.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                        child: GridView.count(
                          crossAxisCount: 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                          children: [
                            for (final shot in _shots)
                              Stack(fit: StackFit.expand, children: [
                                Image.memory(shot.bytes, fit: BoxFit.cover),
                                Positioned(
                                  top: 2,
                                  right: 2,
                                  child: Material(
                                    color: const Color(0xCC0C1820),
                                    child: InkWell(
                                      onTap: _saving ? null : () => setState(() => _shots.remove(shot)),
                                      child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close, size: 18, color: Colors.white)),
                                    ),
                                  ),
                                ),
                              ]),
                          ],
                        ),
                      ),
                  ],
                ]),
              ),
              if (!noDriver && form != null)
                SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    decoration: const BoxDecoration(color: AppColors.sheet000, border: Border(top: BorderSide(color: AppColors.rule))),
                    child: Row(children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                          onPressed: _saving ? null : () => _save(close: false),
                          child: const Text('PISZKOZAT'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                          onPressed: _saving ? null : () => _save(close: true),
                          icon: const Icon(Icons.lock_outline),
                          label: const Text('LEZÁRÁS'),
                        ),
                      ),
                    ]),
                  ),
                ),
            ]),
            if (_saving)
              ColoredBox(
                color: const Color(0x99FFFFFF),
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const CircularProgressIndicator(),
                    if (_progress != null) ...[const SizedBox(height: 12), Text(_progress!, style: const TextStyle(fontWeight: FontWeight.w600))],
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }

  Widget _warn(String text) => Container(
        margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        padding: const EdgeInsets.all(10),
        color: AppColors.tintAmber,
        child: Text(text, style: const TextStyle(color: AppColors.signalAmber, fontWeight: FontWeight.w600)),
      );

  Widget _field(Json field) {
    final def = _def(field);
    final id = '${def['id']}';
    final unit = '${def['unit'] ?? ''}'.trim();
    final label = '${def['name']}${unit.isNotEmpty ? ' ($unit)' : ''}${_required(field) ? ' *' : ''}';
    final options = ((field['options'] as List?) ?? const []).cast<Map>();
    switch (def['dataType']) {
      case 'BOOLEAN':
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: _values[id] == true,
          onChanged: (v) => setState(() => _values[id] = v),
        );
      case 'SINGLE_SELECT':
        return DropdownButtonFormField<String>(
          initialValue: _values[id] as String?,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [for (final o in options) DropdownMenuItem(value: '${o['id']}', child: Text('${o['label']}'))],
          onChanged: (v) => setState(() => _values[id] = v),
        );
      case 'MULTI_SELECT':
        final selected = (_values[id] as Set<String>?) ?? <String>{};
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Caption(label),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final o in options)
              FilterChip(
                shape: const RoundedRectangleBorder(side: BorderSide(color: AppColors.ruleFirm)),
                label: Text('${o['label']}'),
                selected: selected.contains('${o['id']}'),
                onSelected: (yes) => setState(() {
                  final next = {...selected};
                  yes ? next.add('${o['id']}') : next.remove('${o['id']}');
                  _values[id] = next;
                }),
              ),
          ]),
        ]);
      case 'DATE':
      case 'DATETIME':
        final withTime = def['dataType'] == 'DATETIME';
        final value = _values[id] as DateTime?;
        return InkWell(
          onTap: () async {
            final now = DateTime.now();
            final day = await showDatePicker(context: context, initialDate: value ?? now, firstDate: DateTime(now.year - 2), lastDate: DateTime(now.year + 5));
            if (day == null || !mounted) return;
            if (!withTime) {
              setState(() => _values[id] = day);
              return;
            }
            final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(value ?? now));
            if (time == null) return;
            setState(() => _values[id] = DateTime(day.year, day.month, day.day, time.hour, time.minute));
          },
          child: InputDecorator(
            decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.event)),
            child: Text(value == null ? 'Válassz' : (withTime ? '${fmtDate(value)} ${fmtTime(value)}' : fmtDate(value))),
          ),
        );
      case 'NUMBER':
        return TextFormField(
          initialValue: _values[id] as String?,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label),
          onChanged: (v) => _values[id] = v,
        );
      default:
        return TextFormField(
          initialValue: _values[id] as String?,
          decoration: InputDecoration(labelText: label),
          onChanged: (v) => _values[id] = v,
        );
    }
  }
}
