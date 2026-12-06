import 'package:flutter/material.dart';

import '../../api/office_api.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// "Autó adatai": the office corrects the car's data after recording (plate, make, user,
/// e-mails, note), as on the web. The server logs every changed field and updates the car
/// registry too. Pops true when saved.
class VehicleEditScreen extends StatefulWidget {
  const VehicleEditScreen({super.key, required this.api, required this.orderId, required this.vehicle});
  final OfficeApi api;
  final String orderId;
  final Json vehicle;

  @override
  State<VehicleEditScreen> createState() => _VehicleEditScreenState();
}

class _VehicleEditScreenState extends State<VehicleEditScreen> {
  static const _fields = ['registrationNumber', 'make', 'model', 'color', 'userName', 'userPhone', 'userEmail', 'extraEmail', 'notes'];
  late final Map<String, TextEditingController> _c = {
    for (final f in _fields) f: TextEditingController(text: '${widget.vehicle[f] ?? ''}'),
  };
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  Future<void> _save() async {
    final plate = _c['registrationNumber']!.text.trim().toUpperCase();
    String? problem;
    if (plate.isEmpty) problem = 'A rendszám nem lehet üres.';
    for (final f in ['userEmail', 'extraEmail']) {
      final v = _c[f]!.text.trim();
      if (v.isNotEmpty && !_email.hasMatch(v)) problem = 'Hibás e-mail cím: $v';
    }
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    final body = {for (final f in _fields) f: _c[f]!.text.trim()}..['registrationNumber'] = plate;
    setState(() => _saving = true);
    try {
      final changed = await widget.api.updateVehicle(widget.orderId, '${widget.vehicle['id']}', body);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(changed > 0 ? 'Mentve ($changed változás, naplózva). A gépjármű-nyilvántartás is frissült.' : 'Nem volt változás.')));
      Navigator.of(context).pop(changed > 0);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String key, String label, {TextInputType? type, TextCapitalization caps = TextCapitalization.none, int lines = 1, TextStyle? style}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: _c[key],
          keyboardType: type,
          textCapitalization: caps,
          minLines: lines,
          maxLines: lines == 1 ? 1 : lines + 2,
          style: style,
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AUTÓ ADATAI')),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        const SectionHead('Autó'),
        Container(
          color: AppColors.sheet000,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
          child: Column(children: [
            _field('registrationNumber', 'Rendszám',
                caps: TextCapitalization.characters,
                style: const TextStyle(fontFamily: condensed, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
            Row(children: [
              Expanded(child: _field('make', 'Gyártmány', caps: TextCapitalization.words)),
              const SizedBox(width: 8),
              Expanded(child: _field('model', 'Típus', caps: TextCapitalization.words)),
            ]),
            _field('color', 'Szín', caps: TextCapitalization.sentences),
          ]),
        ),
        const SectionHead('Használó és értesítés'),
        Container(
          color: AppColors.sheet000,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
          child: Column(children: [
            _field('userName', 'Használó neve', caps: TextCapitalization.words),
            _field('userPhone', 'Használó telefonja', type: TextInputType.phone),
            _field('userEmail', 'Használó e-mail címe', type: TextInputType.emailAddress),
            _field('extraEmail', 'További e-mail cím (jegyzőkönyvekhez)', type: TextInputType.emailAddress),
          ]),
        ),
        const SectionHead('Megjegyzés'),
        Container(
          color: AppColors.sheet000,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
          child: _field('notes', 'Megjegyzés az autóhoz', caps: TextCapitalization.sentences, lines: 3),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Text('Minden módosítás naplózódik, és a gépjármű-nyilvántartás is frissül.', style: TextStyle(fontSize: 13, color: AppColors.ink600)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _saving ? null : _save,
            icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
            label: const Text('MENTÉS'),
          ),
        ),
      ]),
    );
  }
}
