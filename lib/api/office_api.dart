import 'api_client.dart';

typedef Json = Map<String, dynamic>;

List<Json> _list(dynamic v) => ((v as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

/// The fleet-admin-api calls the office app makes (the same ones as the web admin).
class OfficeApi {
  OfficeApi(this.api);
  final ApiClient api;

  // ── orders ──
  /// The trips planned between two instants, for the overview (as the web's Előjegyzések).
  Future<List<Json>> calendar(DateTime from, DateTime to) async => _list(await api.get('/api/v1/orders/calendar',
      query: {'from': from.toUtc().toIso8601String(), 'to': to.toUtc().toIso8601String()}));

  Future<Json> order(String id) async => Map<String, dynamic>.from(await api.get('/api/v1/orders/$id') as Map);
  Future<List<Json>> orders({String? status}) async => _list(await api.get('/api/v1/orders', query: {'status': status}));
  Future<Json> documentation(String id) async => Map<String, dynamic>.from(await api.get('/api/v1/orders/$id/documentation') as Map);

  Future<Json> createOrder(Json body) async => Map<String, dynamic>.from(await api.post('/api/v1/orders', body: body) as Map);
  Future<void> accept(String id) => api.post('/api/v1/orders/$id/accept');
  Future<void> reject(String id, String reason) => api.post('/api/v1/orders/$id/reject', body: {'reason': reason});

  // ── drivers ──
  Future<List<Json>> drivers() async => _list(await api.get('/api/v1/directory/drivers'));
  Future<void> assign(String orderId, String legKey, String driverId) =>
      api.post('/api/v1/orders/$orderId/legs/$legKey/assign', body: {'driverId': driverId});
  Future<void> unassign(String orderId, String legKey) => api.post('/api/v1/orders/$orderId/legs/$legKey/unassign');

  // ── what a new order needs ──
  /// The service's fleet companies (its partners).
  Future<List<Json>> fleets() async =>
      _list(await api.get('/api/v1/directory/partners')).where((p) => p['type'] == 'FLEET_COMPANY' && p['status'] == 'ACTIVE').toList()
        ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
  Future<List<Json>> stopTypes() async => _list(await api.get('/api/v1/configuration/stop-types'));
  /// What each stop type does (first / middle / last allowed, the driver waits).
  Future<List<Json>> stopBehaviors() async => _list(await api.get('/api/v1/configuration/stop-behaviors'));
  /// The cars the service has carried (for recognising a plate).
  Future<List<Json>> serviceVehicles() async => _list(await api.get('/api/v1/service-vehicles'));
  /// People met before (contacts of earlier orders and the address book).
  Future<List<Json>> people(String q) async => _list(await api.get('/api/v1/known/people', query: {'q': q}));
  /// The contacts met earlier at one address.
  Future<List<Json>> placeContacts(String address) async => _list(await api.get('/api/v1/known/place-contacts', query: {'address': address}));
  /// A car the service has carried before: its make, model and user fill the form.
  Future<Json?> vehicle(String plate) async {
    final v = await api.get('/api/v1/service-vehicles/lookup', query: {'plate': plate});
    return v is Map ? Map<String, dynamic>.from(v) : null;
  }

  Future<List<Json>> suggest(String q) async {
    final r = await api.get('/api/v1/geo/suggest', query: {'q': q});
    return r is Map ? _list(r['items']) : const [];
  }

  /// The places met before (company name, address, point, contacts).
  Future<List<Json>> places(String q) async {
    final r = await api.get('/api/v1/known/places', query: {'q': q});
    return r is List ? _list(r) : const [];
  }

  /// Driving time in seconds between two points (null: no route or not set up).
  Future<int?> driveSeconds(double fromLat, double fromLon, double toLat, double toLon, DateTime departAt) async {
    final r = await api.get('/api/v1/geo/route', query: {
      'fromLat': '$fromLat', 'fromLon': '$fromLon', 'toLat': '$toLat', 'toLon': '$toLon',
      'departAt': departAt.toUtc().toIso8601String(),
    });
    final route = r is Map ? r['route'] : null;
    return route is Map ? (route['durationSeconds'] as num?)?.round() : null;
  }

  // ── incoming ──
  Future<int> unseenQuoteRequests() async {
    final r = await api.get('/api/v1/quote-requests/unseen-count');
    return r is Map ? ((r['count'] as num?)?.toInt() ?? 0) : 0;
  }
}
