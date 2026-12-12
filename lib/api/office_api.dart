import 'api_client.dart';

typedef Json = Map<String, dynamic>;

List<Json> _list(dynamic v) => ((v as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

/// The fleet-admin-api calls the office app makes (the same ones as the web admin).
class OfficeApi {
  OfficeApi(this.api);
  final ApiClient api;

  /// The driver service the address book and car registry calls are for. Only a platform admin
  /// sets it (they choose the service on the new-order form); a service's own office leaves it null.
  String? serviceOrgId;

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
  /// The driver services (for a platform admin's new order).
  Future<List<Json>> services() async =>
      _list(await api.get('/api/v1/directory/partners')).where((p) => p['type'] == 'DRIVER_SERVICE' && p['status'] == 'ACTIVE').toList()
        ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
  /// Every active driver service, for the platform admin's service picker (always the full list).
  Future<List<Json>> allServices() async =>
      _list(await api.get('/api/v1/directory/partners', asSelf: true)).where((p) => p['type'] == 'DRIVER_SERVICE' && p['status'] == 'ACTIVE').toList()
        ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
  /// A service's e-mail settings (whether an order confirmation goes out by default).
  Future<Json?> emailSettings(String serviceId) async {
    final v = await api.get('/api/v1/email/settings/$serviceId');
    return v is Map ? Map<String, dynamic>.from(v) : null;
  }
  /// The saved order types (Beállítások → Megrendeléstípusok): stop types in order, maybe back to the start.
  Future<List<Json>> routeTemplates() async =>
      _list(await api.get('/api/v1/configuration/route-templates')).where((t) => (t['status'] ?? 'ACTIVE') == 'ACTIVE').toList()
        ..sort((a, b) => ((a['sortOrder'] ?? 0) as num).compareTo((b['sortOrder'] ?? 0) as num));
  Future<List<Json>> stopTypes() async => _list(await api.get('/api/v1/configuration/stop-types'));
  /// Extra order fields of one driver service – fleet pair (e.g. Engedélyszám, MTR fuvar).
  Future<List<Json>> orderFields(String serviceOrgId, String fleetOrgId) async =>
      _list(await api.get('/api/v1/configuration/order-fields', query: {'serviceOrgId': serviceOrgId, 'fleetOrgId': fleetOrgId}));
  /// What each stop type does (first / middle / last allowed, the driver waits).
  Future<List<Json>> stopBehaviors() async => _list(await api.get('/api/v1/configuration/stop-behaviors'));
  /// The cars the service has carried (for recognising a plate).
  Future<List<Json>> serviceVehicles() async => _list(await api.get('/api/v1/service-vehicles', query: {'serviceOrgId': serviceOrgId}));
  /// People met before (contacts of earlier orders and the address book).
  Future<List<Json>> people(String q) async => _list(await api.get('/api/v1/known/people', query: {'q': q, 'serviceOrgId': serviceOrgId}));
  /// The contacts met earlier at one address.
  Future<List<Json>> placeContacts(String address) async => _list(await api.get('/api/v1/known/place-contacts', query: {'address': address, 'serviceOrgId': serviceOrgId}));
  /// A car the service has carried before: its make, model and user fill the form.
  Future<Json?> vehicle(String plate) async {
    final v = await api.get('/api/v1/service-vehicles/lookup', query: {'plate': plate, 'serviceOrgId': serviceOrgId});
    return v is Map ? Map<String, dynamic>.from(v) : null;
  }

  Future<List<Json>> suggest(String q) async {
    final r = await api.get('/api/v1/geo/suggest', query: {'q': q});
    return r is Map ? _list(r['items']) : const [];
  }

  /// The places met before (company name, address, point, contacts).
  Future<List<Json>> places(String q) async {
    final r = await api.get('/api/v1/known/places', query: {'q': q, 'serviceOrgId': serviceOrgId});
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

  /// The statuses the order may move to now (the web's buttons come from the same table).
  Future<List<String>> transitions(String id) async => _list(await api.get('/api/v1/orders/$id/transitions')).map((t) => '${t['toStatus']}').toList();
  /// A new version of one car's route (the server keeps the locked stops of started trips).
  Future<void> replaceRoute(String orderId, String orderVehicleId, Json body) => api.put('/api/v1/orders/$orderId/vehicles/$orderVehicleId/route', body: body);
  /// Cancels the order: one decision per open trip (`legKey`, `outcome` CANCELLED|FAILED, `billable` for a cancelled one).
  Future<void> cancelOrder(String id, String reason, List<Json> decisions) =>
      api.post('/api/v1/orders/$id/cancel', body: {'reason': ?(reason.isEmpty ? null : reason), 'decisions': decisions});
  /// "Meghiúsult…" / "Lemondás…" on one trip; the car's other open trips are decided too.
  Future<void> closeLegs(String orderId, String legKey, String reason, List<Json> decisions) =>
      api.post('/api/v1/orders/$orderId/legs/$legKey/close', body: {'reason': ?(reason.isEmpty ? null : reason), 'decisions': decisions});
  /// "Készre jelentés" (service-review) and "Teljesítés lezárása" (complete).
  Future<void> statusAction(String id, String endpoint) => api.post('/api/v1/orders/$id/$endpoint');
  /// The car's data after recording (plate, user, e-mails, note); returns how many fields changed.
  Future<int> updateVehicle(String orderId, String orderVehicleId, Json body) async {
    final r = await api.put('/api/v1/orders/$orderId/vehicles/$orderVehicleId', body: body);
    return r is Map ? ((r['changed'] as num?)?.toInt() ?? 0) : 0;
  }

  /// A generated document again by e-mail: to the given address, or (empty) to its usual recipients.
  Future<List<String>> sendDocument(String orderId, String documentId, String? to) async {
    final r = await api.post('/api/v1/email/orders/$orderId/documents/$documentId/send', body: {'to': ?to});
    return r is Map ? ((r['to'] as List?) ?? const []).map((e) => '$e').toList() : const [];
  }

  /// Where the trip's car is (polled while the order is open).
  Future<Json> tracking(String orderId, String legKey) async => Map<String, dynamic>.from(await api.get('/api/v1/orders/$orderId/legs/$legKey/tracking') as Map);

  // ── office protocol (when the driver's app cannot record it) ──
  Future<Json> inspectionContext(String orderId, String legKey) async =>
      Map<String, dynamic>.from(await api.get('/api/v1/orders/$orderId/legs/$legKey/inspection-context') as Map);
  /// Creates the office draft (or returns the open one).
  Future<String> createInspection(String orderId, String legKey, String type, String formTypeId) async {
    final r = await api.post('/api/v1/orders/$orderId/legs/$legKey/inspections', body: {'inspectionType': type, 'formTypeId': formTypeId});
    return '${(r as Map)['id']}';
  }

  Future<void> saveInspectionValues(String id, List<Json> values, String? generalNote) =>
      api.put('/api/v1/inspections/$id/values', body: {'values': values, 'generalNote': generalNote});
  Future<void> attachInspectionPhoto(String id, List<int> bytes, String filename, DateTime takenAt) =>
      api.postFile('/api/v1/inspections/$id/office-photos', field: 'file', bytes: bytes, filename: filename, fields: {'takenAt': takenAt.toUtc().toIso8601String()});
  Future<void> completeInspection(String id) => api.post('/api/v1/inspections/$id/complete');

  // ── incoming ──
  Future<int> unseenQuoteRequests() async {
    final r = await api.get('/api/v1/quote-requests/unseen-count');
    return r is Map ? ((r['count'] as num?)?.toInt() ?? 0) : 0;
  }
}
