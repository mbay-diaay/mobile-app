import 'package:get/get.dart';

import 'api_client.dart';

/// Routes technicien hors annuaire (dossiers, prix, opérations) — spec application-mobile.
class TechnicianApiService extends GetxService {
  TechnicianApiService({ApiClient? client})
      : _client = client ?? Get.find<ApiClient>();

  final ApiClient _client;

  Future<List<Map<String, dynamic>>> dossiers({
    int page = 1,
    int limit = 50,
    String? status,
    String? q,
  }) async {
    final data = await _client.get('/dossiers', query: {
      'page': page,
      'limit': limit,
      if (status != null) 'status': status,
      if (q != null && q.isNotEmpty) 'q': q,
    });
    return _items(data);
  }

  Future<Map<String, dynamic>> createDossier({
    required String scoopId,
    required Map<String, dynamic> draft,
  }) async {
    final data = await _client.post('/dossiers', body: {
      'scoopId': scoopId,
      'draft': draft,
    });
    return Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>> submitDossier(String id) async {
    final data = await _client.post('/dossiers/$id/submit', body: {});
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  Future<List<Map<String, dynamic>>> prices({int page = 1}) async {
    final data = await _client.get('/commercial/prices', query: {
      'page': page,
      'limit': 50,
    });
    return _items(data);
  }

  Future<List<Map<String, dynamic>>> latestPrices() async {
    final data = await _client.get('/commercial/prices/latest');
    return _items(data);
  }

  Future<Map<String, dynamic>> createPrice(Map<String, dynamic> body) async {
    final data = await _client.post('/commercial/prices', body: body);
    return Map<String, dynamic>.from(data as Map);
  }

  Future<void> cancelPrice(String id, {required String reason}) async {
    await _client
        .post('/commercial/prices/$id/cancel', body: {'reason': reason});
  }

  Future<List<Map<String, dynamic>>> operations({int page = 1}) async {
    final data = await _client.get('/agronomy/operations', query: {
      'page': page,
      'limit': 50,
    });
    return _items(data);
  }

  Future<List<Map<String, dynamic>>> upcoming() async {
    final data = await _client.get('/agronomy/upcoming');
    return _items(data);
  }

  Future<Map<String, dynamic>> createOperation(
      Map<String, dynamic> body) async {
    final data = await _client.post('/agronomy/operations', body: body);
    return Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>> createAssistedCampaign({
    required String producerId,
    required String name,
    required String startDate,
    required String endDate,
  }) async {
    final data = await _client.post('/agronomy/campaigns', body: {
      'producerId': producerId,
      'name': name,
      'startDate': startDate,
      'endDate': endDate,
    });
    return Map<String, dynamic>.from(data as Map);
  }

  List<Map<String, dynamic>> _items(dynamic data) {
    if (data is List) {
      return [for (final e in data) Map<String, dynamic>.from(e as Map)];
    }
    if (data is Map && data['items'] is List) {
      return [
        for (final e in data['items'] as List)
          Map<String, dynamic>.from(e as Map)
      ];
    }
    return const [];
  }
}
