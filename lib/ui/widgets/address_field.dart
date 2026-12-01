import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/office_api.dart';
import '../theme.dart';

/// A place picked for a stop: name, address, map point and contact (from the known places).
class PickedPlace {
  PickedPlace({this.companyName, required this.address, this.lat, this.lng, this.contactName, this.contactPhone, this.contactEmail});
  final String? companyName;
  final String address;
  final double? lat;
  final double? lng;
  final String? contactName;
  final String? contactPhone;
  final String? contactEmail;
}

/// Address input with suggestions: the places met before first (with their contact), then the
/// map search – as the web's stop editor. Typing only (no pick) keeps the text; the server looks it up.
class AddressField extends StatefulWidget {
  const AddressField({super.key, required this.api, required this.controller, required this.onPicked, this.label = 'Cím'});
  final OfficeApi api;
  final TextEditingController controller;
  final void Function(PickedPlace) onPicked;
  final String label;

  @override
  State<AddressField> createState() => _AddressFieldState();
}

class _AddressFieldState extends State<AddressField> {
  Timer? _debounce;
  List<PickedPlace> _options = const [];
  bool _loading = false;
  final _focus = FocusNode();
  String _lastPicked = '';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) setState(() => _options = const []);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _debounce?.cancel();
    if (text.trim().length < 3 || text == _lastPicked) {
      setState(() => _options = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(text.trim()));
  }

  Future<void> _search(String q) async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        widget.api.places(q).catchError((_) => <Json>[]),
        widget.api.suggest(q).catchError((_) => <Json>[]),
      ]);
      if (!mounted || widget.controller.text.trim() != q) return;
      double? num_(dynamic v) => v == null ? null : double.tryParse('$v');
      final known = results[0].take(4).map((p) => PickedPlace(
            companyName: (p['companyName'] as String?)?.trim().isEmpty == true ? null : p['companyName'] as String?,
            address: '${p['addressLine']}',
            lat: num_(p['latitude']),
            lng: num_(p['longitude']),
            contactName: p['contactName'] as String?,
            contactPhone: p['contactPhone'] as String?,
            contactEmail: p['contactEmail'] as String?,
          ));
      final map = results[1].take(5).map((s) => PickedPlace(address: '${s['label']}', lat: num_(s['latitude']), lng: num_(s['longitude'])));
      setState(() => _options = [...known, ...map]);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _pick(PickedPlace p) {
    _lastPicked = p.address;
    widget.controller.text = p.address;
    setState(() => _options = const []);
    _focus.unfocus();
    widget.onPicked(p);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: widget.controller,
        focusNode: _focus,
        onChanged: _changed,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: 'irányítószám, település, utca, házszám vagy cégnév',
          suffixIcon: _loading ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))) : null,
        ),
      ),
      if (_options.isNotEmpty)
        Container(
          decoration: BoxDecoration(color: AppColors.sheet000, border: Border.all(color: AppColors.ruleFirm)),
          child: Column(children: [
            for (final o in _options)
              InkWell(
                onTap: () => _pick(o),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.rule))),
                  child: Row(children: [
                    Icon(o.companyName != null ? Icons.history : Icons.place_outlined, size: 18, color: AppColors.ink600),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (o.companyName != null) Text(o.companyName!, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(o.address),
                        if (o.contactName != null) Text(o.contactName!, style: const TextStyle(fontSize: 12, color: AppColors.ink600)),
                      ]),
                    ),
                  ]),
                ),
              ),
          ]),
        ),
    ]);
  }
}
