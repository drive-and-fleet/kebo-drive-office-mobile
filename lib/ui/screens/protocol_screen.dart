import 'package:flutter/material.dart';

import '../../api/office_api.dart';
import '../format.dart';
import '../labels.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// A finished protocol of a trip, read-only: fields, damages, photos, signatures and its PDF.
class ProtocolScreen extends StatefulWidget {
  const ProtocolScreen({super.key, required this.api, required this.orderId, required this.legKey, required this.type});
  final OfficeApi api;
  final String orderId;
  final String legKey;
  final String type; // PICKUP / DROPOFF

  @override
  State<ProtocolScreen> createState() => _ProtocolScreenState();
}

class _ProtocolScreenState extends State<ProtocolScreen> {
  late Future<(Json, Json?, Json?)?> _data = _load();

  /// The protocol (with its car) and its PDF from the order's documentation.
  Future<(Json, Json?, Json?)?> _load() async {
    final doc = await widget.api.documentation(widget.orderId);
    for (final v in ((doc['vehicles'] as List?) ?? const []).cast<Map>()) {
      final matches = ((v['inspections'] as List?) ?? const [])
          .cast<Map>()
          .where((i) => i['legKey'] == widget.legKey && i['inspectionType'] == widget.type)
          .toList();
      if (matches.isEmpty) continue;
      final inspection = Map<String, dynamic>.from(matches.last);
      final pdf = ((doc['documents'] as List?) ?? const [])
          .cast<Map>()
          .where((d) => d['documentType'] == 'INSPECTION_PDF' && '${d['inspectionId']}' == '${inspection['id']}' && d['downloadUrl'] != null)
          .map((d) => Map<String, dynamic>.from(d))
          .lastOrNullSafe;
      return (inspection, Map<String, dynamic>.from(v), pdf);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.type == 'PICKUP' ? 'ÁTVÉTELI JKV.' : 'LEADÁSI JKV.')),
      body: AsyncBody<(Json, Json?, Json?)?>(
        future: _data,
        onRetry: () => setState(() => _data = _load()),
        builder: (context, found) {
          if (found == null) return const Center(child: Text('Ehhez az úthoz még nincs elkészült jegyzőkönyv.'));
          final (i, vehicle, pdf) = found;
          final values = ((i['values'] as List?) ?? const []).cast<Map>();
          final damages = ((i['damages'] as List?) ?? const []).cast<Map>();
          final photos = ((i['photos'] as List?) ?? const []).cast<Map>();
          final signatures = ((i['signatures'] as List?) ?? const []).cast<Map>();
          final general = photos.where((p) => p['damageId'] == null).toList();
          final note = '${i['generalNote'] ?? ''}'.trim();
          return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            Container(
              color: AppColors.sheet000,
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  PlateTag('${vehicle?['registrationNumber'] ?? '—'}', large: true),
                  const SizedBox(width: 10),
                  Expanded(child: Text(label(widget.type), style: const TextStyle(fontFamily: condensed, fontSize: 20, fontWeight: FontWeight.w700))),
                ]),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  if (i['createdVia'] == 'ADMIN') const StatusPlate('PLANNED', text: 'Iroda által készült'),
                  if (((i['corrections'] as List?) ?? const []).isNotEmpty)
                    StatusPlate('REQUESTED', text: 'Javítva ${(i['corrections'] as List).length}×'),
                ]),
                const SizedBox(height: 6),
                Text('${i['performedByName'] ?? (i['createdVia'] == 'ADMIN' ? 'Iroda' : 'Sofőr')} · lezárva ${fmtDateTime(i['completedAt'])}',
                    style: const TextStyle(color: AppColors.ink600)),
                if (pdf != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => openUri(context, Uri.parse('${pdf['downloadUrl']}')),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('PDF MEGNYITÁSA'),
                  ),
                ],
              ]),
            ),
            const SectionHead('Adatok'),
            Container(
              color: AppColors.sheet000,
              child: Column(children: [
                for (final v in values)
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.rule))),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(flex: 5, child: Text('${v['name']}', style: const TextStyle(color: AppColors.ink600))),
                      const SizedBox(width: 10),
                      Expanded(flex: 5, child: Text(_value(v), style: const TextStyle(fontWeight: FontWeight.w600))),
                    ]),
                  ),
                if (values.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Nincs kitöltött mező.')),
              ]),
            ),
            if (note.isNotEmpty) ...[
              const SectionHead('Általános megjegyzés'),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Sheet(child: Text(note))),
            ],
            SectionHead('Sérülések (${damages.length})'),
            if (damages.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text('Nincs rögzített sérülés.')),
            for (final (n, d) in damages.indexed)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Sheet(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('#${n + 1} ${d['damageType'] ?? 'Sérülés'}${d['location'] != null ? ' · ${d['location']}' : ''}${d['severity'] != null ? ' · ${d['severity']}' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (d['isPreexisting'] == 1 || d['isPreexisting'] == true) const Text('korábban is meglévő', style: TextStyle(color: AppColors.ink600)),
                    if ('${d['description'] ?? ''}'.isNotEmpty) Text('${d['description']}'),
                    const SizedBox(height: 6),
                    _Photos(photos: photos.where((p) => '${p['damageId']}' == '${d['id']}').toList()),
                  ]),
                ),
              ),
            SectionHead('Fotók (${general.length})'),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _Photos(photos: general)),
            SectionHead('Aláírások (${signatures.length})'),
            if (signatures.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(i['signatureWaiver'] == 'USER_ABSENT'
                    ? 'Nincs aláírás: a használó nincs jelen.'
                    : i['signatureWaiver'] == 'NOT_POSSIBLE'
                        ? 'Nincs aláírás: az átvételi ponton nincs lehetőség aláírásra.'
                        : 'Nincs aláírás.'),
              ),
            for (final s in signatures)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Sheet(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${s['signerName'] ?? ''} · ${s['signerRole'] == 'HANDOVER' ? 'Átadó' : s['signerRole'] == 'RECEIVER' ? 'Átvevő' : '${s['signerRole'] ?? ''}'}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(fmtDateTime(s['signedAt']), style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
                    const SizedBox(height: 6),
                    if (s['downloadUrl'] != null)
                      Container(
                        height: 120,
                        width: double.infinity,
                        color: AppColors.sheet050,
                        child: Image.network('${s['downloadUrl']}', fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox()),
                      ),
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }

  static String _value(Map v) {
    if (v['optionLabels'] != null && '${v['optionLabels']}'.isNotEmpty) return '${v['optionLabels']}';
    if (v['valueBoolean'] != null) return (v['valueBoolean'] == true || v['valueBoolean'] == 1) ? 'Igen' : 'Nem';
    if (v['valueNumber'] != null) {
      final n = num.tryParse('${v['valueNumber']}');
      final text = n == null ? '${v['valueNumber']}' : (n == n.roundToDouble() ? n.toInt().toString() : n.toString().replaceAll('.', ','));
      return '$text${v['unit'] != null ? ' ${v['unit']}' : ''}';
    }
    if (v['valueDatetime'] != null) return fmtDateTime(v['valueDatetime']);
    if (v['valueDate'] != null) return '${v['valueDate']}';
    return '${v['valueText'] ?? '—'}';
  }
}

extension<T> on Iterable<T> {
  T? get lastOrNullSafe => isEmpty ? null : last;
}

class _Photos extends StatelessWidget {
  const _Photos({required this.photos});
  final List<Map> photos;

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) return const Text('Nincs fotó.', style: TextStyle(color: AppColors.ink600));
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final p in photos)
        GestureDetector(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PhotoView(url: '${p['downloadUrl']}', title: '${p['photoType'] ?? 'Fotó'}'.trim()))),
          child: Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(border: Border.all(color: AppColors.rule), color: AppColors.sheet100),
            child: Image.network('${p['downloadUrl']}', fit: BoxFit.cover,
                loadingBuilder: (_, child, progress) => progress == null ? child : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined)),
          ),
        ),
    ]);
  }
}

class _PhotoView extends StatelessWidget {
  const _PhotoView({required this.url, required this.title});
  final String url;
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: Text(title.toUpperCase())),
        body: InteractiveViewer(maxScale: 5, child: Center(child: Image.network(url, fit: BoxFit.contain))),
      );
}
