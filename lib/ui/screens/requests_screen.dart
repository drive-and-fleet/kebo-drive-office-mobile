import 'package:flutter/material.dart';

import '../../api/office_api.dart';
import '../format.dart';
import '../labels.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'order_screen.dart';

/// "Igények": the fleets' order requests waiting for the office (accept / reject on the order).
/// Quote requests of the website are handled on the web; here only their number shows.
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key, required this.api, required this.onCount});
  final OfficeApi api;
  /// The number of open items, for the tab's badge.
  final void Function(int) onCount;

  @override
  State<RequestsScreen> createState() => RequestsScreenState();
}

class RequestsScreenState extends State<RequestsScreen> {
  Future<(List<Json>, int)>? _data;

  @override
  void initState() {
    super.initState();
    reload();
  }

  void reload() {
    setState(() => _data = () async {
          final orders = await widget.api.orders(status: 'REQUESTED');
          final quotes = await widget.api.unseenQuoteRequests().catchError((_) => 0);
          widget.onCount(orders.length + quotes);
          return (orders, quotes);
        }());
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<(List<Json>, int)>(
      future: _data,
      onRetry: reload,
      builder: (context, data) {
        final (orders, quotes) = data;
        return RefreshIndicator(
          onRefresh: () async {
            reload();
            await _data;
          },
          child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            if (quotes > 0)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                padding: const EdgeInsets.all(12),
                color: AppColors.tintAmber,
                child: Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    color: AppColors.signalAmber,
                    child: Text('$quotes', style: const TextStyle(fontFamily: condensed, fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('új ajánlatkérés a weboldalról – a webes felületen kezelhető.')),
                ]),
              ),
            SectionHead('Fuvarigények (${orders.length})', hint: 'a flottakezelők kérései, elfogadásra várnak'),
            if (orders.isEmpty)
              const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 4), child: Text('Nincs elfogadásra váró fuvarigény.', style: TextStyle(color: AppColors.ink600))),
            for (final o in orders)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Material(
                  color: AppColors.sheet000,
                  child: InkWell(
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderScreen(api: widget.api, orderId: '${o['id']}')));
                      reload();
                    },
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(border: Border.all(color: AppColors.signalAmber)),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              PlateTag('${o['plates'] ?? '—'}'.split(',').first.trim()),
                              const SizedBox(width: 8),
                              Expanded(child: Text('${o['fleetName'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis)),
                            ]),
                            const SizedBox(height: 4),
                            Text('${o['orderNo']} · ${o['vehicleCount']} autó', style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
                            Text('Indulás: ${fmtDateTime(o['firstStart'])}', style: const TextStyle(fontSize: 13, color: AppColors.ink600)),
                          ]),
                        ),
                        const StatusPlate('REQUESTED'),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }
}
