import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_client.dart';
import '../theme.dart';

/// Loading / error / content for an online screen, with retry (the office app has no offline copy).
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.future, required this.builder, required this.onRetry});
  final Future<T>? future;
  final Widget Function(BuildContext, T) builder;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return ErrorPanel(error: snap.error!, onRetry: onRetry);
          return builder(context, snap.data as T);
        },
      );
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final offline = error is ApiException && (error as ApiException).isOffline;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(offline ? Icons.wifi_off : Icons.error_outline, size: 40, color: AppColors.ink600),
          const SizedBox(height: 12),
          Caption(offline ? 'Nincs kapcsolat' : 'Hiba'),
          const SizedBox(height: 6),
          Text(error is ApiException ? '$error' : 'Váratlan hiba történt.', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('ÚJRA')),
        ]),
      ),
    );
  }
}

/// A white sheet with a rule border, the web's panel.
class Sheet extends StatelessWidget {
  const Sheet({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color = AppColors.sheet000, this.border = AppColors.rule});
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final Color border;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(color: color, border: Border.all(color: border)),
        child: child,
      );
}

/// A section head like the web's "UTAK" bar: caption on a firm rule.
class SectionHead extends StatelessWidget {
  const SectionHead(this.title, {super.key, this.hint});
  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Caption(title, color: AppColors.ink900),
          if (hint != null) ...[
            const SizedBox(width: 10),
            Expanded(child: Text(hint!, style: const TextStyle(fontSize: 13, color: AppColors.ink600), overflow: TextOverflow.ellipsis)),
          ],
        ]),
      );
}

/// Phone, navigation and e-mail open the phone's own apps.
Future<void> openUri(BuildContext context, Uri uri) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) messenger.showSnackBar(const SnackBar(content: Text('Nem sikerült megnyitni.')));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('Nem sikerült megnyitni.')));
  }
}

Uri telUri(String phone) => Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^0-9+]'), ''));

/// Navigation to a stop: by its map point when known, else by its address.
Uri mapsUri({String? lat, String? lng, String? address}) {
  final q = (lat != null && lng != null && lat.isNotEmpty && lng.isNotEmpty) ? '$lat,$lng' : (address ?? '');
  return Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': q});
}

void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error is ApiException ? '$error' : 'Hiba történt.')));
}
