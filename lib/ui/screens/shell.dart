import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../api/office_api.dart';
import '../../auth/session.dart';
import '../../config/app_config.dart';
import '../theme.dart';
import 'order_screen.dart';
import 'today_screen.dart';

/// The signed-in app: the web's dark top bar (service name + FlottaFuvar) and four tabs.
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

  static const _tabs = [
    (Icons.today_outlined, Icons.today, 'MA'),
    (Icons.inbox_outlined, Icons.inbox, 'IGÉNYEK'),
    (Icons.add_box_outlined, Icons.add_box, 'ÚJ FUVAR'),
    (Icons.local_shipping_outlined, Icons.local_shipping, 'FUVAROK'),
  ];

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
        TodayScreen(api: _api),
        for (final tab in _tabs.skip(1)) _Placeholder(title: tab.$3),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          for (final tab in _tabs) NavigationDestination(icon: Icon(tab.$1), selectedIcon: Icon(tab.$2), label: tab.$3),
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

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Caption(title),
          const SizedBox(height: 8),
          const Text('Hamarosan', style: TextStyle(color: AppColors.ink600)),
        ]),
      );
}
