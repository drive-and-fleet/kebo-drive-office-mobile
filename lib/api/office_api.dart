import 'api_client.dart';

typedef Json = Map<String, dynamic>;

/// The fleet-admin-api calls the office app makes (the same ones as the web admin).
class OfficeApi {
  OfficeApi(this.api);
  final ApiClient api;

  /// The trips planned between two days (inclusive), for "Ma".
  Future<List<Json>> calendar(String from, String to) async =>
      ((await api.get('/api/v1/orders/calendar', query: {'from': from, 'to': to})) as List).cast<Json>();

  Future<Json> order(String id) async => (await api.get('/api/v1/orders/$id')) as Json;

  Future<List<Json>> orders({String? status}) async =>
      ((await api.get('/api/v1/orders', query: {'status': status})) as List).cast<Json>();

  /// The drivers of the signed-in service (active ones can be assigned).
  Future<List<Json>> drivers() async => ((await api.get('/api/v1/directory/drivers')) as List).cast<Json>();

  Future<void> assign(String orderId, String legKey, String driverId) =>
      api.post('/api/v1/orders/$orderId/legs/$legKey/assign', body: {'driverId': driverId});

  Future<void> unassign(String orderId, String legKey) =>
      api.post('/api/v1/orders/$orderId/legs/$legKey/unassign', body: const {});
}
