import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../auth/session.dart';
import '../../config/app_config.dart';
import '../theme.dart';

/// Sign-in with the same account as the web admin.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.session});
  final Session session;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.session.expired) _error = 'A munkamenet lejárt, jelentkezz be újra.';
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit({String? organizationId}) async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Add meg az e-mail-címet és a jelszót.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final orgs = await widget.session.signIn(_email.text, _password.text, organizationId: organizationId);
      if (orgs != null && mounted) {
        final chosen = await showModalBottomSheet<OrgChoice>(
          context: context,
          builder: (context) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 8), child: Caption('Melyik szervezetbe lépsz be?')),
              for (final org in orgs)
                ListTile(title: Text(org.name), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.pop(context, org)),
            ]),
          ),
        );
        if (chosen != null) {
          await _submit(organizationId: chosen.id);
          return;
        }
      }
    } on ApiException catch (e) {
      setState(() => _error = e.statusCode == 401 ? 'Hibás e-mail-cím vagy jelszó.' : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.panel900,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // Az FF Iroda logó (FlottaFuvar jel + felirat), a sötét panelen a fehér változat.
                Align(
                  alignment: Alignment.centerLeft,
                  child: Image.asset('assets/brand/ff-iroda-logo-white.png', height: 34, semanticLabel: 'FF Iroda'),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  const Text('Iroda – a sofőrszolgálat mobilon', style: TextStyle(fontSize: 15, color: AppColors.panelDim)),
                  if (AppConfig.isTeszt) ...[const SizedBox(width: 8), const TestTag()],
                ]),
                const SizedBox(height: 24),
                Container(
                  color: AppColors.sheet000,
                  padding: const EdgeInsets.all(20),
                  child: AutofillGroup(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const Caption('Bejelentkezés'),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.username, AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: 'E-mail-cím'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _password,
                        obscureText: _hide,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: 'Jelszó',
                          suffixIcon: IconButton(
                            tooltip: _hide ? 'Jelszó mutatása' : 'Jelszó elrejtése',
                            icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            onPressed: () => setState(() => _hide = !_hide),
                          ),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: AppColors.tintRed, border: Border.all(color: AppColors.signalRed)),
                          child: Text(_error!, style: const TextStyle(color: AppColors.signalRed)),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : () => _submit(),
                        child: _busy
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                            : const Text('BELÉPÉS'),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Ugyanazzal a fiókkal, mint a webes felületen. Elfelejtett jelszó: app.flottafuvar.hu',
                    style: TextStyle(fontSize: 13, color: AppColors.panelDim)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
