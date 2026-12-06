import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../config/app_config.dart';

/// An organisation the user may sign in to (when there are several).
class OrgChoice {
  const OrgChoice(this.id, this.name);
  final String id;
  final String name;
}

/// The signed-in office user: the token (kept in the secure store), roles and names for the header.
class Session extends ChangeNotifier {
  Session(this.api, {FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage() {
    api.onUnauthorized = () => signOut(expired: true);
  }

  final ApiClient api;
  final FlutterSecureStorage _storage;
  static const _tokenKey = 'ff_iroda_token';
  static const _actAsKey = 'ff_iroda_act_as';

  /// Only the driver service's office and the platform admin use this app.
  static const officeRoles = {'SERVICE_ADMIN', 'PLATFORM_ADMIN'};

  String? userName;
  String? organizationName;
  String? organizationId;
  Set<String> roles = {};
  bool expired = false;

  bool get isSignedIn => api.token != null;
  bool get isPlatformAdmin => roles.contains('PLATFORM_ADMIN');

  /// The driver service a platform admin works as (id and name); null = all services.
  String? actAsId;
  String? actAsName;

  /// Platform admin only: work as [id]'s admin (same orders, drivers, requests), or null for all.
  Future<void> setActAs(String? id, String? name) async {
    actAsId = id;
    actAsName = id == null ? null : name;
    api.actAsService = id;
    try {
      if (id == null) {
        await _storage.delete(key: _actAsKey);
      } else {
        await _storage.write(key: _actAsKey, value: jsonEncode({'id': id, 'name': name}));
      }
    } catch (_) {}
    notifyListeners();
  }

  /// The last chosen service comes back after a restart (platform admin only).
  Future<void> _restoreActAs() async {
    if (!isPlatformAdmin) return;
    try {
      final raw = await _storage.read(key: _actAsKey);
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      actAsId = '${m['id']}';
      actAsName = m['name'] as String?;
      api.actAsService = actAsId;
    } catch (_) {}
  }

  /// On start: a stored, still valid token signs the user in without the password.
  Future<void> restore() async {
    String? stored;
    if (AppConfig.preview && Uri.base.queryParameters['token'] != null) {
      api.token = Uri.base.queryParameters['token'];
      await _loadProfile(api.token!);
      await _restoreActAs();
      notifyListeners();
      return;
    }
    try {
      stored = await _storage.read(key: _tokenKey);
    } catch (_) {
      stored = null;
    }
    if (stored == null || _expiresSoon(stored)) return;
    api.token = stored;
    try {
      await _loadProfile(stored);
      await _restoreActAs();
    } on ApiException catch (e) {
      if (!e.isOffline) {
        await signOut();
        return;
      }
    }
    notifyListeners();
  }

  /// Signs in; returns the organisations to choose from when the user belongs to several.
  Future<List<OrgChoice>?> signIn(String email, String password, {String? organizationId}) async {
    final result = await api.post('/api/v1/auth/login', body: {
      'email': email.trim(),
      'password': password,
      'organizationId': ?organizationId,
    }) as Map<String, dynamic>;
    final orgs = result['organizations'];
    if (orgs is List) {
      return orgs.map((o) => OrgChoice('${o['organizationId']}', '${o['organizationName'] ?? ''}')).toList();
    }
    final token = '${result['accessToken']}';
    final tokenRoles = {...((result['principal']?['roles'] as List?) ?? const []).map((r) => '$r')};
    if (tokenRoles.intersection(officeRoles).isEmpty) {
      throw const ApiException(403, 'Az FF Iroda a sofőrszolgálatok irodájának szól. Ezzel a fiókkal a webes felületet használd.');
    }
    api.token = token;
    await _loadProfile(token);
    await _restoreActAs();
    expired = false;
    try {
      await _storage.write(key: _tokenKey, value: token);
    } catch (_) {
      // Without a secure store the session lasts until the app closes.
    }
    notifyListeners();
    return null;
  }

  Future<void> changePassword(String current, String next) =>
      api.post('/api/v1/auth/change-password', body: {'currentPassword': current, 'newPassword': next});

  Future<void> signOut({bool expired = false}) async {
    if (api.token == null && !expired) return;
    api.token = null;
    userName = null;
    organizationName = null;
    organizationId = null;
    roles = {};
    actAsId = null;
    actAsName = null;
    api.actAsService = null;
    this.expired = expired;
    try {
      await _storage.delete(key: _tokenKey);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _loadProfile(String token) async {
    final claims = _claims(token);
    roles = {...(claims['roles'] as List? ?? const []).map((r) => '$r')};
    organizationId = claims['organizationId']?.toString();
    final me = await api.get('/api/v1/auth/me') as Map<String, dynamic>;
    final name = [me['lastName'], me['firstName']].where((p) => p != null && '$p'.trim().isNotEmpty).join(' ');
    userName = name.isEmpty ? (me['email'] as String?) : name;
    organizationName = me['organizationName'] as String?;
  }

  static Map<String, dynamic> _claims(String token) {
    try {
      final part = token.split('.')[1];
      return jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(part)))) as Map<String, dynamic>;
    } catch (_) {
      return const {};
    }
  }

  /// A token that expires within ten minutes is not worth restoring.
  static bool _expiresSoon(String token) {
    final exp = _claims(token)['exp'];
    if (exp is! num) return true;
    return DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000).isBefore(DateTime.now().add(const Duration(minutes: 10)));
  }
}
