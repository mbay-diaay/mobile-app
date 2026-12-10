import 'package:get/get.dart';

import 'api_client.dart';

/// Contrat producteur `/me/*` (spec application-mobile).
class ProducerMeService extends GetxService {
  ProducerMeService({ApiClient? client})
      : _client = client ?? Get.find<ApiClient>();

  final ApiClient _client;

  Future<Map<String, dynamic>> summary() async {
    final data = await _client.get('/me/summary');
    return Map<String, dynamic>.from(data as Map);
  }

  Future<List<Map<String, dynamic>>> expenses({String? campaign}) async {
    final data = await _client.get('/me/expenses', query: {
      if (campaign != null && campaign.isNotEmpty) 'campaign': campaign,
    });
    return _items(data);
  }

  Future<Map<String, dynamic>> createExpense(Map<String, dynamic> body) async {
    final data = await _client.post('/me/expenses', body: body);
    return Map<String, dynamic>.from(data as Map);
  }

  Future<void> cancelExpense(String id, {required String reason}) async {
    await _client.post('/me/expenses/$id/cancel', body: {'reason': reason});
  }

  Future<List<Map<String, dynamic>>> sales() async {
    final data = await _client.get('/me/sales');
    return _items(data);
  }

  Future<Map<String, dynamic>> createSale(Map<String, dynamic> body) async {
    final data = await _client.post('/me/sales', body: body);
    return Map<String, dynamic>.from(data as Map);
  }

  Future<void> cancelSale(String id, {required String reason}) async {
    await _client.post('/me/sales/$id/cancel', body: {'reason': reason});
  }

  Future<List<Map<String, dynamic>>> credits() async {
    final data = await _client.get('/me/credits');
    return _items(data);
  }

  Future<List<Map<String, dynamic>>> campaigns() async {
    final data = await _client.get('/me/campaigns');
    return _items(data);
  }

  Future<Map<String, dynamic>> createCampaign({
    required String name,
    required String startDate,
    required String endDate,
  }) async {
    final data = await _client.post('/me/campaigns', body: {
      'name': name,
      'startDate': startDate,
      'endDate': endDate,
    });
    return Map<String, dynamic>.from(data as Map);
  }

  Future<void> patchCampaignStatus(String id, String status) async {
    await _client
        .patch('/me/campaigns/$id/status', body: {'status': status});
  }

  Future<List<Map<String, dynamic>>> plans({String? campaignScope}) async {
    final data = await _client.get('/me/plans', query: {
      if (campaignScope != null && campaignScope.isNotEmpty)
        'campaignScope': campaignScope,
    });
    return _items(data);
  }

  Future<Map<String, dynamic>> createPlan(Map<String, dynamic> body) async {
    final data = await _client.post('/me/plans', body: body);
    return Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>> patchPlan(
      String id, Map<String, dynamic> body) async {
    final data = await _client.patch('/me/plans/$id', body: body);
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  Future<Map<String, dynamic>> stats() async {
    final data = await _client.get('/me/stats');
    return Map<String, dynamic>.from(data as Map);
  }

  /// Parcelles liées au producteur (`GET /plots?producerId=`), si l’id est connu.
  Future<List<Map<String, dynamic>>> plotsForProducer(String producerId) async {
    if (producerId.trim().isEmpty) return const [];
    final data = await _client.get('/plots', query: {
      'producerId': producerId.trim(),
      'limit': 200,
      'page': 1,
    });
    return _items(data);
  }

  /// Résout un éventuel `producerId` depuis `/me` ou un résumé déjà chargé.
  Future<String?> resolveProducerId({Map<String, dynamic>? summary}) async {
    String? pick(Map? m) {
      if (m == null) return null;
      for (final k in [
        'producerId',
        'producer_id',
        'linkedProducerId',
        'ficheId',
      ]) {
        final v = '${m[k] ?? ''}'.trim();
        if (v.isNotEmpty) return v;
      }
      final nested = m['producer'];
      if (nested is Map) {
        final id = '${nested['id'] ?? nested['producerId'] ?? ''}'.trim();
        if (id.isNotEmpty) return id;
      }
      return null;
    }

    final fromSummary = pick(summary);
    if (fromSummary != null) return fromSummary;
    try {
      final me = await _client.get('/me');
      if (me is Map) return pick(Map<String, dynamic>.from(me));
    } catch (_) {}
    return null;
  }

  /// Dossiers du producteur (même contrat `/dossiers`, périmètre serveur).
  Future<List<Map<String, dynamic>>> dossiers() async {
    final data = await _client.get('/dossiers', query: {'page': 1, 'limit': 50});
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

  Future<void> uploadDossierDocument(String id, String filePath) async {
    await _client.postFile('/dossiers/$id/documents', filePath);
  }

  List<Map<String, dynamic>> _items(dynamic data) {
    if (data is List) {
      return [
        for (final e in data) Map<String, dynamic>.from(e as Map),
      ];
    }
    if (data is Map && data['items'] is List) {
      return [
        for (final e in data['items'] as List)
          Map<String, dynamic>.from(e as Map),
      ];
    }
    return const [];
  }
}
