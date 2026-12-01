import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';

/// One suggestion: what shows, and the value handed back on pick.
class Suggestion<T> {
  const Suggestion({required this.title, this.subtitle, required this.value});
  final String title;
  final String? subtitle;
  final T value;
}

/// A text field that offers matches while typing (a plate the service knows, a person met before).
/// Typing on without picking keeps the text as it is.
class SuggestField<T> extends StatefulWidget {
  const SuggestField({
    super.key,
    required this.controller,
    required this.search,
    required this.onPicked,
    required this.decoration,
    this.minLength = 2,
    this.style,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.onEdited,
  });
  final TextEditingController controller;
  final Future<List<Suggestion<T>>> Function(String) search;
  final void Function(T) onPicked;
  final InputDecoration decoration;
  final int minLength;
  final TextStyle? style;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final void Function(String)? onEdited;

  @override
  State<SuggestField<T>> createState() => _SuggestFieldState<T>();
}

class _SuggestFieldState<T> extends State<SuggestField<T>> {
  Timer? _debounce;
  List<Suggestion<T>> _options = const [];
  final _focus = FocusNode();
  String _picked = '';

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
    widget.onEdited?.call(text);
    _debounce?.cancel();
    if (text.trim().length < widget.minLength || text == _picked) {
      setState(() => _options = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final q = text.trim();
      try {
        final found = await widget.search(q);
        if (mounted && widget.controller.text.trim() == q && _focus.hasFocus) setState(() => _options = found.take(6).toList());
      } catch (_) {}
    });
  }

  void _pick(Suggestion<T> s) {
    _picked = s.title;
    widget.controller.text = s.title;
    setState(() => _options = const []);
    _focus.unfocus();
    widget.onPicked(s.value);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: widget.controller,
        focusNode: _focus,
        onChanged: _changed,
        style: widget.style,
        keyboardType: widget.keyboardType,
        textCapitalization: widget.textCapitalization,
        decoration: widget.decoration,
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
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(o.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (o.subtitle != null && o.subtitle!.isNotEmpty) Text(o.subtitle!, style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
                  ]),
                ),
              ),
          ]),
        ),
    ]);
  }
}
