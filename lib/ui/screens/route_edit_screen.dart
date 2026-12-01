import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/office_api.dart';
import '../labels.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/route_editor.dart';

const _started = ['IN_PROGRESS', 'COMPLETED'];

/// "Útvonal szerkesztése" of one car of an order, as on the web: saving writes a new version of
/// the route (the agreed plan stays in the history). The stops a started or done trip touches
/// keep their place, type and times; where a protocol was made, the contact too.
class RouteEditScreen extends StatefulWidget {
  const RouteEditScreen({super.key, required this.api, required this.orderId, required this.vehicle});
  final OfficeApi api;
  final String orderId;
  final Json vehicle;

  @override
  State<RouteEditScreen> createState() => _RouteEditScreenState();
}

class _RouteEditScreenState extends State<RouteEditScreen> {
  late Future<StopRules> _setup = _load();
  late final List<Json> _legs = ((widget.vehicle['legs'] as List?) ?? const []).cast<Json>();
  late final List<EditStop> _stops = (((widget.vehicle['stops'] as List?) ?? const []).cast<Json>().toList()
        ..sort((a, b) => (a['sequenceNo'] as num).compareTo(b['sequenceNo'] as num)))
      .map(EditStop.fromJson)
      .toList();
  final Map<String, StopLock> _locks = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final leg in _legs) {
      final from = leg['fromStopKey']?.toString();
      final to = leg['toStopKey']?.toString();
      if (!_started.contains(leg['status']) || from == null || to == null) continue;
      final no = (leg['sequenceNo'] as num).toInt();
      final done = leg['status'] == 'COMPLETED';
      // The pick-up protocol is made at the start, the hand-over one at the end of a done trip.
      _locks[from] = StopLock(legNo: no, done: done, departed: true, contactLocked: true);
      final existing = _locks[to];
      if (existing == null) {
        _locks[to] = StopLock(legNo: no, done: done, departed: false, contactLocked: done);
      } else if (done) {
        existing.contactLocked = true;
      }
    }
  }

  @override
  void dispose() {
    for (final s in _stops) {
      s.dispose();
    }
    super.dispose();
  }

  Future<StopRules> _load() async {
    final r = await Future.wait([widget.api.stopTypes(), widget.api.stopBehaviors()]);
    return StopRules(r[0], r[1]);
  }

  String? _legKeyOf(String? from, String? to) {
    if (from == null || to == null) return null;
    for (final l in _legs) {
      if (l['fromStopKey'] == from && l['toStopKey'] == to) return l['legKey']?.toString();
    }
    return null;
  }

  Future<void> _save(StopRules rules) async {
    final problem = rules.problem(_stops);
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    final (stops, legs) = routeBody(_stops, rules, legKeyOf: _legKeyOf);
    // A trip that is no longer between the same two stops gets a new key; tell before its driver loses it.
    final dropped = _legs.where((l) => l['status'] != 'CANCELLED' && !legs.any((n) => n['legKey'] == l['legKey'])).toList();
    if (dropped.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Változó utak'),
          content: Text('${dropped.map((l) => '${l['sequenceNo']}. út').join(', ')} helyett új út jön létre '
              '(más megállók között). A régi út sofőrkiosztása nem öröklődik. Mented?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('MÉGSE')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('MENTÉS')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _saving = true);
    try {
      await widget.api.replaceRoute(widget.orderId, '${widget.vehicle['id']}', {'stops': stops, 'legs': legs});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Az útvonal új verziója mentve.')));
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ÚTVONAL SZERKESZTÉSE')),
      body: AsyncBody<StopRules>(
        future: _setup,
        onRetry: () => setState(() => _setup = _load()),
        builder: (context, rules) => Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              Container(
                color: AppColors.sheet000,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Row(children: [
                  PlateTag('${widget.vehicle['registrationNumber'] ?? '—'}'),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      [widget.vehicle['make'], widget.vehicle['model']].where((p) => p != null && '$p'.isNotEmpty).join(' · '),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ]),
              ),
              if (_locks.isNotEmpty)
                Container(
                  margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  padding: const EdgeInsets.all(10),
                  color: AppColors.sheet050,
                  child: const Text('Az elindult vagy teljesült utak megállói zárolva vannak; az utánuk következő útvonal szabadon módosítható.',
                      style: TextStyle(fontSize: 13, color: AppColors.ink600)),
                ),
              SectionHead('Útvonal (${_stops.length} megálló, ${_stops.length - 1} út)'),
              RouteEditor(api: widget.api, rules: rules, stops: _stops, locks: _locks, onChanged: () => setState(() {})),
            ]),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: const BoxDecoration(color: AppColors.sheet000, border: Border(top: BorderSide(color: AppColors.rule))),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _saving ? null : () => _save(rules),
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
                label: const Text('ÚTVONAL MENTÉSE'),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
