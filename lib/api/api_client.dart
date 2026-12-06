import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

/// An API error with a sentence the office can read (the server already sends Hungarian ones).
class ApiException implements Exception {
  const ApiException(this.statusCode, this.message, {this.body});
  final int statusCode;
  final String message;
  final dynamic body;

  bool get isOffline => statusCode == 0;
  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

/// JSON over HTTPS to the fleet-admin-api, with the signed-in user's token.
/// The office app works online only: no local database, a clear error when there is no network.
class ApiClient {
  ApiClient(this.baseUrl, {http.Client? client}) : _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;

  /// The current access token; null before sign-in.
  String? token;

  /// A platform admin working as one driver service (the service picker): the server then
  /// answers exactly as to that service's admin. Null: their own, all-seeing view.
  String? actAsService;

  /// Called on a 401 (the token expired or was revoked): the app goes back to the sign-in screen.
  void Function()? onUnauthorized;

  static const requestTimeout = Duration(seconds: 30);

  Uri uri(String path, [Map<String, String?> query = const {}]) {
    // A relative base ("/backend") is the web preview's own origin.
    final absolute = baseUrl.startsWith('/') ? '${Uri.base.origin}$baseUrl' : baseUrl;
    final base = absolute.endsWith('/') ? absolute.substring(0, absolute.length - 1) : absolute;
    final clean = path.startsWith('/') ? path : '/$path';
    final params = {for (final e in query.entries) if (e.value != null && e.value!.isNotEmpty) e.key: e.value!};
    return Uri.parse('$base$clean').replace(queryParameters: params.isEmpty ? null : params);
  }

  /// [asSelf]: without the service picker's scope (the platform admin's own, full view).
  Future<dynamic> get(String path, {Map<String, String?> query = const {}, bool asSelf = false}) =>
      _send('GET', uri(path, query), asSelf: asSelf);
  Future<dynamic> post(String path, {Object? body}) => _send('POST', uri(path), body: body ?? const {});
  Future<dynamic> put(String path, {Object? body}) => _send('PUT', uri(path), body: body ?? const {});
  Future<dynamic> delete(String path) => _send('DELETE', uri(path));

  /// One file as multipart/form-data (a photo), with plain text fields beside it.
  Future<dynamic> postFile(String path, {required String field, required List<int> bytes, required String filename, Map<String, String> fields = const {}}) {
    final request = http.MultipartRequest('POST', uri(path));
    request.fields.addAll(fields);
    request.files.add(http.MultipartFile.fromBytes(field, bytes, filename: filename, contentType: MediaType('image', 'jpeg')));
    return _send('POST', request.url, prepared: request, timeout: const Duration(seconds: 120));
  }

  Future<dynamic> _send(String method, Uri target, {Object? body, http.BaseRequest? prepared, Duration timeout = requestTimeout, bool asSelf = false}) async {
    try {
      final http.BaseRequest request;
      if (prepared != null) {
        request = prepared;
      } else {
        final plain = http.Request(method, target);
        if (body != null) {
          plain.headers['Content-Type'] = 'application/json; charset=utf-8';
          plain.body = jsonEncode(body);
        }
        request = plain;
      }
      request.headers['Accept'] = 'application/json';
      final bearer = token;
      if (bearer != null && bearer.isNotEmpty) request.headers['Authorization'] = 'Bearer $bearer';
      final actAs = actAsService;
      if (!asSelf && actAs != null && actAs.isNotEmpty) request.headers['X-Act-As-Service'] = actAs;
      final streamed = await _client.send(request).timeout(timeout);
      final response = await http.Response.fromStream(streamed).timeout(timeout);
      dynamic decoded;
      if (response.body.isNotEmpty) {
        try {
          decoded = jsonDecode(utf8.decode(response.bodyBytes));
        } catch (_) {
          decoded = response.body;
        }
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final raw = decoded is Map ? decoded['message'] : null;
        final message = raw is List ? raw.join(', ') : (raw?.toString() ?? 'Hiba történt (HTTP ${response.statusCode}).');
        if (response.statusCode == 401 && bearer != null) onUnauthorized?.call();
        throw ApiException(response.statusCode, message, body: decoded);
      }
      return decoded;
    } on TimeoutException {
      throw const ApiException(0, 'A szerver nem válaszolt időben. Ellenőrizd az internetkapcsolatot.');
    } on SocketException {
      throw const ApiException(0, 'Nincs kapcsolat a szerverrel. Ellenőrizd az internetkapcsolatot.');
    } on http.ClientException {
      throw const ApiException(0, 'Nincs kapcsolat a szerverrel. Ellenőrizd az internetkapcsolatot.');
    }
  }
}
