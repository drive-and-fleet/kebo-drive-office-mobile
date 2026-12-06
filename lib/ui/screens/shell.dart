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
  var _overview = GlobalKey<OverviewScreenState>();
  var _requests = GlobalKey<RequestsScreenState>();
  /// Bumped when the platform admin picks another service: the tabs load again in that scope.
  int _gen = 0;

  /// Platform admin: whose office to see. "Minden" = the platform admin's own, full view;
  /// a service = exactly what that service's admin sees.
  Future<void> _pickService() async {
    final session = widget.session;
    List<Json> services;
    try {
      services = await _api.allServices();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    if (!mounted) return;
    final picked = await showModalBottomSheet<Json>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: ListView(shrinkWrap: true, children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Melyik sofőrszolgálat szerepében dolgozol?', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            ListTile(
              leading: Icon(session.actAsId == null ? Icons.radio_button_checked : Icons.radio_button_off),
              title: const Text('Minden sofőrszolgálat'),
              subtitle: const Text('Rendszeradmin nézet: minden fuvar látszik'),
              onTap: () => Navigator.pop(ctx, <String, dynamic>{}),
            ),
            const Divider(height: 1),
            for (final s in services)
              ListTile(
                leading: Icon(session.actAsId == '${s['id']}' ? Icons.radio_button_checked : Icons.radio_button_off),
                title: Text('${s['name']}'),
                subtitle: const Text('Pontosan azt látod, amit a szolgálat adminja'),
                onTap: () => Navigator.pop(ctx, s),
              ),
          ]),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final id = picked['id'] == null ? null : '${picked['id']}';
    if (id == session.actAsId) return;
    await session.setActAs(id, picked['name'] as String?);
    _api.serviceOrgId = null;
    if (!mounted) return;
    setState(() {
      _gen++;
      _inbox = 0;
      _overview = GlobalKey<OverviewScreenState>();
      _requests = GlobalKey<RequestsScreenState>();
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 60,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (session.isPlatformAdmin)
            InkWell(
              onTap: _pickService,
              child: Row(children: [
                Flexible(child: Text((session.actAsName ?? 'Minden sofőrszolgálat').toUpperCase(), overflow: TextOverflow.ellipsis)),
                const Icon(Icons.arrow_drop_down, color: Colors.white),
              ]),
            )
          else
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
      body: IndexedStack(key: ValueKey(_gen), index: _tab, children: [
        OverviewScreen(key: _overview, api: _api),
        // Working as a service, the new-order form is that service's own (no service choice).
        NewOrderScreen(
            api: _api,
            platformAdmin: widget.session.isPlatformAdmin && widget.session.actAsId == null,
            ownOrgId: widget.session.actAsId ?? widget.session.organizationId),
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
