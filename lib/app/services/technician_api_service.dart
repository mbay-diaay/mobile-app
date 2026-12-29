import 'package:get/get.dart';

import 'api_client.dart';
import 'api_config.dart';
import 'dossier_put.dart';

/// Routes technicien hors annuaire (dossiers, prix, opérations, agro) — spec application-mobile.
class TechnicianApiService extends GetxService {
  TechnicianApiService({ApiClient? client})
      : _client = client ?? Get.find<ApiClient>();

  final ApiClient _client;

  // ── Dossiers ──────────────────────────────────────────────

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

  Future<Map<String, dynamic>> dossier(String id) async {
    final data = await _client.get('/dossiers/$id');
    return Map<String, dynamic>.from(data as Map);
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

  Future<Map<String, dynamic>> updateDossier(
    String id,
    Map<String, dynamic> draft,
  ) async {
    final data = await putDossierDraft(_client, id, draft);
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  Future<Map<String, dynamic>> submitDossier(String id) async {
    final data = await _client.post('/dossiers/$id/submit', body: {});
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  /// Dépose une pièce dans le dossier : `POST /dossiers/:id/files`
  /// (multipart `file` + `kind` = cni, photo ou justificatif).
  /// `POST /dossiers/:id/documents` attend l'id d'une pièce déjà déposée.
  Future<void> uploadDossierDocument(String id, String filePath,
      {String kind = 'cni'}) async {
    await _client
        .postFile('/dossiers/$id/files', filePath, fields: {'kind': kind});
  }

  /// Pièce (CNI, photo, justificatif) sur une fiche existante de mon
  /// périmètre : `POST /producers/:id/pieces`.
  Future<void> uploadProducerPiece(String producerId, String filePath,
      {String kind = 'cni'}) async {
    await _client.postFile('/producers/$producerId/pieces', filePath,
        fields: {'kind': kind});
  }

  /// Pièces d'une fiche (`GET /producers/:id/pieces`).
  Future<List<Map<String, dynamic>>> producerPieces(String producerId) async {
    final data = await _client.get('/producers/$producerId/pieces');
    final list = data is List
        ? data
        : (data is Map && data['items'] is List ? data['items'] as List : []);
    return [
      for (final e in list)
        if (e is Map) Map<String, dynamic>.from(e)
    ];
  }

  /// Pièces du dossier : type et nom (`GET /dossiers/:id/documents`).
  Future<List<Map<String, dynamic>>> dossierPieces(String id) async =>
      _items(await _client.get('/dossiers/$id/documents'));

  /// Lien temporaire d'une pièce ; l'ouverture est tracée par le serveur.
  Future<String> dossierPieceLink(String id, String documentId) async {
    final data = await _client.get('/dossiers/$id/documents/$documentId/link')
        as Map<String, dynamic>;
    return ApiConfig.absolute('${data['url']}');
  }

  Future<void> deleteDossierDocument(String id, String documentId) async {
    await _client.request('DELETE', '/dossiers/$id/documents/$documentId');
  }

  // ── Prix ──────────────────────────────────────────────────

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

  // ── Opérations ────────────────────────────────────────────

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

  Future<Map<String, dynamic>> patchOperation(
      String id, Map<String, dynamic> body) async {
    final data = await _client.patch('/agronomy/operations/$id', body: body);
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  Future<void> deleteOperation(String id) async {
    await _client.request('DELETE', '/agronomy/operations/$id');
  }

  Future<void> uploadOperationPhoto(String id, String filePath) async {
    await _client.putFile('/agronomy/operations/$id/photos', filePath);
  }

  /// [slot] = `name` de la photo dans `operation.photos`.
  Future<void> deleteOperationPhoto(String id, String slot) async {
    await _client.request('DELETE',
        '/agronomy/operations/$id/photos/${Uri.encodeComponent(slot)}');
  }

  // ── Aide planification ────────────────────────────────────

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

  Future<Map<String, dynamic>> createAssistedPlan(
      Map<String, dynamic> body) async {
    final data = await _client.post('/agronomy/plans', body: body);
    return Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>> patchAssistedPlan(
      String id, Map<String, dynamic> body) async {
    final data = await _client.patch('/agronomy/plans/$id', body: body);
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  // ── Lectures agro + alertes + périmètre ───────────────────

  Future<List<Map<String, dynamic>>> agroCampaigns() async {
    return _items(await _client.get('/agronomy/campaigns', query: {
      'page': 1,
      'limit': 50,
    }));
  }

  Future<List<Map<String, dynamic>>> agroCalendars() async {
    return _items(await _client.get('/agronomy/calendars', query: {
      'page': 1,
      'limit': 50,
    }));
  }

  Future<List<Map<String, dynamic>>> agroPlans() async {
    return _items(await _client.get('/agronomy/plans', query: {
      'page': 1,
      'limit': 50,
    }));
  }

  Future<List<Map<String, dynamic>>> agroRotation() async {
    return _items(await _client.get('/agronomy/rotation'));
  }

  Future<List<Map<String, dynamic>>> agroProduction() async {
    return _items(await _client.get('/agronomy/production'));
  }

  Future<List<Map<String, dynamic>>> alerts() async {
    return _items(await _client.get('/alerts'));
  }

  Future<Map<String, dynamic>> producersStats() async {
    final data = await _client.get('/producers/stats');
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  Future<Map<String, dynamic>> statsOverview() async {
    final data = await _client.get('/stats/overview');
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  Future<List<Map<String, dynamic>>> scoops() async {
    return _items(
        await _client.get('/scoops', query: {'page': 1, 'limit': 50}));
  }

  Future<Map<String, dynamic>> scoop(String id) async {
    final data = await _client.get('/scoops/$id');
    return Map<String, dynamic>.from(data as Map);
  }

  Future<List<Map<String, dynamic>>> organisations({String? scoopId}) async {
    return _items(await _client.get('/organisations', query: {
      'page': 1,
      'limit': 50,
      if (scoopId != null) 'scoopId': scoopId,
    }));
  }

  Future<Map<String, dynamic>> organisation(String id) async {
    final data = await _client.get('/organisations/$id');
    return Map<String, dynamic>.from(data as Map);
  }

  /// `GET /agronomy/upcoming` complet : `items` + compteurs `late`, `due`, `soon`.
  Future<Map<String, dynamic>> upcomingPage({int limit = 100}) async {
    final data = await _client
        .get('/agronomy/upcoming', query: {'page': 1, 'limit': limit});
    return _map(data);
  }

  /// `GET /alerts` complet : `items` + `counts`.
  Future<Map<String, dynamic>> alertsPage({String? type}) async {
    final data = await _client.get('/alerts', query: {
      'page': 1,
      'limit': 100,
      if (type != null) 'type': type,
    });
    return _map(data);
  }

  /// Plans d'exploitation filtrés (`status`, `producerId`, `campaign`).
  Future<List<Map<String, dynamic>>> plansWhere({
    String? status,
    String? producerId,
    String? campaign,
    int limit = 100,
  }) async {
    return _items(await _client.get('/agronomy/plans', query: {
      'page': 1,
      'limit': limit,
      if (status != null) 'status': status,
      if (producerId != null) 'producerId': producerId,
      if (campaign != null) 'campaign': campaign,
    }));
  }

  /// Relevés de prix (historique, annulés inclus) avec total.
  /// Nombre de plans de culture du périmètre (`total` de `GET /agronomy/plans`).
  Future<int> plansTotal() async {
    final data = _map(
        await _client.get('/agronomy/plans', query: {'page': 1, 'limit': 1}));
    return (data['total'] as num?)?.toInt() ??
        (data['items'] as List? ?? const []).length;
  }

  Future<Map<String, dynamic>> pricesPage(
      {int page = 1, int limit = 50}) async {
    return _map(await _client
        .get('/commercial/prices', query: {'page': page, 'limit': limit}));
  }

  /// Parcelles du périmètre (`GET /plots`), filtre producteur facultatif.
  Future<List<Map<String, dynamic>>> plots({String? producerId}) async {
    return _items(await _client.get('/plots', query: {
      'page': 1,
      'limit': 100,
      if (producerId != null) 'producerId': producerId,
    }));
  }

  Map<String, dynamic> _map(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};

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
