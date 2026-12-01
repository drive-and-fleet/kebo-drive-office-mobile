import 'package:flutter/material.dart';

import '../../api/office_api.dart';
import '../format.dart';
import '../labels.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'order_screen.dart';

/// "Igények": what came in and waits on the office – order requests of the fleets (accept /
/// reject on the order), e-mails from partners, and quote requests from the website.
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key, required this.api, required this.onCount});
  final OfficeApi api;
  /// The number of open items, for the tab's badge.
  final void Function(int) onCount;

  @override
  State<RequestsScreen> createState() => RequestsScreenState();
}

typedef _Inbox = (List<Json>, List<Json>, List<Json>);

class RequestsScreenState extends State<RequestsScreen> {
  Future<_Inbox>? _data;

  @override
  void initState() {
    super.initState();
    reload();
  }

  void reload() {
    setState(() => _data = () async {
          final results = await Future.wait([
            widget.api.orders(status: 'REQUESTED'),
            widget.api.inboundEmails().catchError((_) => <Json>[]),
            widget.api.quoteRequests().catchError((_) => <Json>[]),
          ]);
          final orders = results[0];
          final mails = results[1].where((m) => m['dismissedAt'] == null && '${m['orderNos'] ?? ''}'.isEmpty).toList();
          final quotes = results[2];
          widget.onCount(orders.length + mails.length + quotes.where((q) => q['seenAt'] == null).length);
          return (orders, mails, quotes);
        }());
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<_Inbox>(
      future: _data,
      onRetry: reload,
      builder: (context, data) {
        final (orders, mails, quotes) = data;
        return RefreshIndicator(
          onRefresh: () async {
            reload();
            await _data;
          },
          child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            SectionHead('Fuvarigények (${orders.length})', hint: 'a flottakezelők kérései, elfogadásra várnak'),
            if (orders.isEmpty) const _Empty('Nincs elfogadásra váró fuvarigény.'),
            for (final o in orders)
              _Tile(
                title: '${o['plates'] ?? '—'} · ${o['fleetName'] ?? ''}',
                lines: [
                  '${o['orderNo']} · ${o['vehicleCount']} autó',
                  'Indulás: ${fmtDateTime(o['firstStart'])}',
                ],
                trailing: const StatusPlate('REQUESTED'),
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderScreen(api: widget.api, orderId: '${o['id']}')));
                  reload();
                },
              ),
            SectionHead('Bejövő e-mailek (${mails.length})', hint: 'partnerektől, még rendeléshez nem kötve'),
            if (mails.isEmpty) const _Empty('Nincs feldolgozatlan levél.'),
            for (final m in mails)
              _Tile(
                title: '${m['subject'] ?? '(nincs tárgy)'}',
                lines: [
                  '${m['fromName'] ?? m['fromAddress'] ?? ''}${m['fleetName'] != null ? ' · ${m['fleetName']}' : ''}',
                  fmtDateTime(m['receivedAt']),
                ],
                trailing: (m['attachmentCount'] ?? 0) > 0 ? const Icon(Icons.attach_file, color: AppColors.ink600) : null,
                onTap: () => _openMail(m),
              ),
            SectionHead('Ajánlatkérések (${quotes.length})', hint: 'a weboldalról'),
            if (quotes.isEmpty) const _Empty('Nincs ajánlatkérés.'),
            for (final q in quotes)
              _Tile(
                title: '${q['companyName'] ?? ''} · ${q['contactName'] ?? ''}',
                lines: [
                  '${q['fromPlace'] ?? '?'} → ${q['toPlace'] ?? '?'}',
                  fmtDateTime(q['createdAt']),
                ],
                trailing: q['seenAt'] == null ? const StatusPlate('REQUESTED', text: 'Új') : null,
                onTap: () => _openQuote(q),
              ),
          ]),
        );
      },
    );
  }

  Future<void> _openMail(Json m) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _Sheet(
        title: '${m['subject'] ?? '(nincs tárgy)'}',
        child: FutureBuilder<Json>(
          future: widget.api.inboundEmail('${m['id']}'),
          builder: (context, snap) {
            if (!snap.hasData) return snap.hasError ? Text('${snap.error}') : const Center(child: CircularProgressIndicator());
            final d = snap.data!;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${m['fromName'] ?? ''} <${m['fromAddress'] ?? ''}>', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(fmtDateTime(m['receivedAt']), style: const TextStyle(color: AppColors.ink600)),
              const SizedBox(height: 12),
              SelectableText('${d['body'] ?? d['fullBody'] ?? ''}'),
              const SizedBox(height: 12),
              const Text('A levélből fuvart a webes felületen lehet felvenni (Bejövő levelek).', style: TextStyle(fontSize: 13, color: AppColors.ink600)),
              if ('${m['fromAddress'] ?? ''}'.isNotEmpty) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => openUri(context, Uri(scheme: 'mailto', path: '${m['fromAddress']}', query: 'subject=Re: ${m['subject'] ?? ''}')),
                  icon: const Icon(Icons.reply),
                  label: const Text('VÁLASZ E-MAILBEN'),
                ),
              ],
            ]);
          },
        ),
      ),
    );
  }

  Future<void> _openQuote(Json q) async {
    if (q['seenAt'] == null) {
      widget.api.quoteSeen('${q['id']}').then((_) => reload()).catchError((_) {});
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _Sheet(
        title: 'Ajánlatkérés',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (k, v) in [
            ('Cég', q['companyName']),
            ('Kapcsolattartó', q['contactName']),
            ('E-mail', q['email']),
            ('Telefon', q['phone']),
            ('Honnan', q['fromPlace']),
            ('Hová', q['toPlace']),
            ('Autók száma', q['vehicleCount']),
            ('Időpont', q['requestedTime']),
            ('Gyakoriság', q['frequency']),
            ('Megjegyzés', q['notes']),
            ('Beérkezett', fmtDateTime(q['createdAt'])),
          ])
            if (v != null && '$v'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 120, child: Caption(k)),
                  Expanded(child: Text('$v')),
                ]),
              ),
          const SizedBox(height: 8),
          Row(children: [
            if ('${q['phone'] ?? ''}'.isNotEmpty)
              Expanded(child: OutlinedButton.icon(onPressed: () => openUri(context, telUri('${q['phone']}')), icon: const Icon(Icons.phone_outlined), label: const Text('HÍVÁS'))),
            if ('${q['phone'] ?? ''}'.isNotEmpty && '${q['email'] ?? ''}'.isNotEmpty) const SizedBox(width: 8),
            if ('${q['email'] ?? ''}'.isNotEmpty)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => openUri(context, Uri(scheme: 'mailto', path: '${q['email']}', query: 'subject=Ajánlat – FlottaFuvar')),
                  icon: const Icon(Icons.mail_outline),
                  label: const Text('E-MAIL'),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 4), child: Text(text, style: const TextStyle(color: AppColors.ink600)));
}

class _Tile extends StatelessWidget {
  const _Tile({required this.title, required this.lines, required this.onTap, this.trailing});
  final String title;
  final List<String> lines;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Material(
          color: AppColors.sheet000,
          child: InkWell(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(border: Border.all(color: AppColors.rule)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
                    for (final l in lines) Text(l, style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
                  ]),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ]),
            ),
          ),
        ),
      );
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: const TextStyle(fontFamily: condensed, fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              child,
            ]),
          ),
        ),
      );
}
