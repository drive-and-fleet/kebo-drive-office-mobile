import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/office_api.dart';
import '../../auth/session.dart';
import '../../config/app_config.dart';
import '../theme.dart';
import 'order_screen.dart';
import 'new_order_screen.dart';
import 'overview_screen.dart';
import 'requests_screen.dart';

/// The signed-in app: the web's dark top bar (service name + FlottaFuvar) and three tabs, "Új fuvar" in the middle.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.session});
  final Session session;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  late final OfficeApi _api = OfficeApi(widget.session.api);

  @override
  void initState() {
    super.initState();
    // Design preview only: open an order straight from the page URL (`?order=`).
    final order = AppConfig.preview ? Uri.base.queryParameters['order'] : null;
    if (order != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) =>
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrderScreen(api: _api, orderId: order))));
    }
  }

  int _inbox = 0;
  final _overview = GlobalKey<OverviewScreenState>();
  final _requests = GlobalKey<RequestsScreenState>();

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 60,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text((session.organizationName ?? 'FlottaFuvar').toUpperCase(), overflow: TextOverflow.ellipsis),
          Row(children: [
            const Text('FlottaFuvar · Iroda', style: TextStyle(fontFamily: sans, fontSize: 12, letterSpacing: 0.2, fontWeight: FontWeight.w400, color: AppColors.panelDim)),
            if (AppConfig.isTeszt) ...[const SizedBox(width: 8), const TestTag()],
          ]),
        ]),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Fiók',
            icon: const Icon(Icons.account_circle_outlined),
            onSelected: (value) {
              if (value == 'password') _changePassword();
              if (value == 'logout') session.signOut();
            },
            itemBuilder: (context) => [
              PopupMenuItem(enabled: false, child: Text(session.userName ?? '', style: const TextStyle(color: AppColors.ink900, fontWeight: FontWeight.w600))),
              const PopupMenuItem(value: 'password', child: Text('Jelszó módosítása')),
              const PopupMenuItem(value: 'logout', child: Text('Kilépés')),
            ],
          ),
        ],
      ),
      body: IndexedStack(index: _tab, children: [
        OverviewScreen(key: _overview, api: _api),
        NewOrderScreen(api: _api, platformAdmin: widget.session.isPlatformAdmin, ownOrgId: widget.session.organizationId),
        RequestsScreen(key: _requests, api: _api, onCount: (n) {
          if (mounted && n != _inbox) setState(() => _inbox = n);
        }),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          setState(() => _tab = i);
          if (i == 0) _overview.currentState?.reload();
          if (i == 2) _requests.currentState?.reload();
        },
        destinations: [
          const NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'ÁTTEKINTÉS'),
          const NavigationDestination(icon: Icon(Icons.add_circle_outline, size: 30), selectedIcon: Icon(Icons.add_circle, size: 30), label: 'ÚJ FUVAR'),
          NavigationDestination(
            icon: Badge(isLabelVisible: _inbox > 0, label: Text('$_inbox'), backgroundColor: AppColors.signalAmber, child: const Icon(Icons.inbox_outlined)),
            selectedIcon: Badge(isLabelVisible: _inbox > 0, label: Text('$_inbox'), backgroundColor: AppColors.signalAmber, child: const Icon(Icons.inbox)),
            label: 'IGÉNYEK',
          ),
        ],
      ),
    );
  }

  Future<void> _changePassword() async {
    final current = TextEditingController();
    final next = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Jelszó módosítása'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: current, obscureText: true, decoration: const InputDecoration(labelText: 'Jelenlegi jelszó')),
          const SizedBox(height: 12),
          TextField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'Új jelszó (legalább 10 karakter)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Mégse')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Mentés')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.session.changePassword(current.text, next.text);
      messenger.showSnackBar(const SnackBar(content: Text('A jelszó megváltozott.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.statusCode == 401 ? 'A jelenlegi jelszó nem helyes.' : e.message)));
    }
  }
}
