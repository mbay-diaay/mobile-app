import 'package:flutter/foundation.dart';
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

  Future<List<Map<String, dynamic>>> expenses(
      {String? campaign, int limit = 100}) async {
    final data = await _client.get('/me/expenses', query: {
      'page': 1,
      'limit': limit,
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

  Future<List<Map<String, dynamic>>> sales({int limit = 100}) async {
    final data =
        await _client.get('/me/sales', query: {'page': 1, 'limit': limit});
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
    final data =
        await _client.get('/me/credits', query: {'page': 1, 'limit': 100});
    return _items(data);
  }

  Future<List<Map<String, dynamic>>> campaigns() async {
    final data =
        await _client.get('/me/campaigns', query: {'page': 1, 'limit': 100});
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
    return _asMap(data);
  }

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map) {
      final m = Map<String, dynamic>.from(data);
      if (_strId(m['id']).isEmpty) {
        for (final k in ['campaign', 'item', 'data']) {
          if (m[k] is Map) return Map<String, dynamic>.from(m[k] as Map);
        }
      }
      return m;
    }
    return {};
  }

  String _strId(dynamic v) => v == null ? '' : '$v'.trim();

  Future<void> patchCampaignStatus(String id, String status) async {
    await _client.patch('/me/campaigns/$id/status', body: {'status': status});
  }

  /// Renomme ma campagne ou change ses dates (`PATCH /me/campaigns/:id`).
  Future<void> updateCampaign(String id,
      {String? name, String? startDate, String? endDate}) async {
    await _client.patch('/me/campaigns/$id', body: {
      if (name != null) 'name': name,
      if (startDate != null) 'startDate': startDate,
      if (endDate != null) 'endDate': endDate,
    });
  }

  /// Supprime ma campagne « planifiée » sans plan (`409 CAMPAIGN_NOT_EMPTY`).
  Future<void> deleteCampaign(String id) async {
    await _client.request('DELETE', '/me/campaigns/$id');
  }

  Future<List<Map<String, dynamic>>> plans({String? campaignScope}) async {
    final data = await _client.get('/me/plans', query: {
      'page': 1,
      'limit': 100,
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

  // ── Ma fiche (`/me/producer`)

  /// Ma fiche : CNI et téléphone masqués, `cniSet`, `missing` (champs
  /// obligatoires manquants : cni, phone, age, village, orgId…) et `pieces`.
  Future<Map<String, dynamic>> myProducer() async {
    final data = await _client.get('/me/producer');
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  /// Je complète ma fiche : phone, village, age, birthDate, et cni seulement
  /// si elle manque (`409 CNI_ALREADY_SET` sinon). Appliqué tout de suite.
  Future<Map<String, dynamic>> patchMyProducer(
      Map<String, dynamic> body) async {
    final data = await _client.patch('/me/producer', body: body);
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  /// Photo de ma CNI (ou justificatif) sur ma fiche (multipart `file` + `kind`).
  Future<void> uploadMyPiece(String filePath, {required String kind}) async {
    await _client
        .postFile('/me/producer/pieces', filePath, fields: {'kind': kind});
  }

  /// Demande de correction de ma fiche (motif ≥ 10 caractères).
  Future<void> submitMyCorrection({
    required List<({String field, String from, String to})> changes,
    required String motif,
  }) async {
    await _client.post('/me/corrections', body: {
      'changes': [
        for (final c in changes) {'field': c.field, 'from': c.from, 'to': c.to}
      ],
      'motif': motif,
    });
  }

  /// Mes demandes de correction (en attente, approuvée, refusée).
  Future<List<Map<String, dynamic>>> myCorrections() async {
    final data =
        await _client.get('/me/corrections', query: {'page': 1, 'limit': 50});
    return _items(data);
  }

  // ── Mes parcelles (`/me/plots`)

  /// Mes parcelles : id, code, repère, village, surface, mode, cultures.
  Future<List<Map<String, dynamic>>> myPlots() async {
    final data = await _client.get('/me/plots');
    return _items(data);
  }

  /// J'enregistre une parcelle relevée : `gps` (contour [lat, lng], 3 points
  /// au moins) ou `declaree` (surface annoncée). Renvoie l'id serveur.
  Future<String?> createMyPlot({
    required double areaHa,
    List<List<double>>? contour,
    double? lat,
    double? lng,
    String landmark = '',
  }) async {
    final gps = contour != null && contour.length >= 3;
    final data = await _client.post('/me/plots', body: {
      'mode': gps ? 'gps' : 'declaree',
      'areaHa': double.parse(areaHa.clamp(0.01, 1000).toStringAsFixed(4)),
      if (gps && lat != null && lng != null)
        'centroid': {'lat': lat, 'lng': lng},
      if (gps) 'contour': contour,
      if (landmark.trim().isNotEmpty) 'landmark': landmark.trim(),
    });
    if (data is! Map) return null;
    final id = data['id'] ?? (data['plot'] is Map ? data['plot']['id'] : null);
    return id?.toString();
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
    } catch (e) {
      debugPrint('[ERROR][ProducerMeService.resolveProducerId] $e');
    }
    return null;
  }

  /// Dossiers du producteur (même contrat `/dossiers`, périmètre serveur).
  Future<List<Map<String, dynamic>>> dossiers() async {
    final data =
        await _client.get('/dossiers', query: {'page': 1, 'limit': 50});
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

  /// Modifie un brouillon (ou un dossier en « complément demandé ») :
  /// `PUT /dossiers/:id` avec les seuls champs changés.
  Future<Map<String, dynamic>> updateDossier(
      String id, Map<String, dynamic> draft) async {
    final data =
        await _client.request('PUT', '/dossiers/$id', body: {'draft': draft});
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  Future<Map<String, dynamic>> submitDossier(String id) async {
    final data = await _client.post('/dossiers/$id/submit', body: {});
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  /// Ancien nom : dépose une CNI via `POST /dossiers/:id/files`.
  Future<void> uploadDossierDocument(String id, String filePath) =>
      uploadDossierPiece(id, filePath, kind: 'cni');

  /// Dépose une pièce dans son dossier, sans technicien :
  /// `POST /dossiers/:id/files` (multipart `file` + `kind` = cni, photo ou
  /// justificatif ; PDF ou image, 5 Mo au plus, 6 pièces par dossier).
  Future<void> uploadDossierPiece(String id, String filePath,
      {required String kind}) async {
    await _client
        .postFile('/dossiers/$id/files', filePath, fields: {'kind': kind});
  }

  /// Pièces du dossier (`GET /dossiers/:id/documents`).
  Future<List<Map<String, dynamic>>> dossierPieces(String id) async {
    final data = await _client.get('/dossiers/$id/documents');
    return _items(data);
  }

  /// Lien signé (5 minutes) pour ouvrir une pièce.
  Future<String?> dossierPieceLink(String id, String documentId) async {
    final data = await _client.get('/dossiers/$id/documents/$documentId/link');
    return data is Map ? data['url'] as String? : null;
  }

  List<Map<String, dynamic>> _items(dynamic data) {
    if (data is List) {
      return [
        for (final e in data)
          if (e is Map) Map<String, dynamic>.from(e),
      ];
    }
    if (data is Map) {
      for (final k in [
        'items',
        'data',
        'campaigns',
        'plots',
        'credits',
        'plans',
        'expenses',
        'sales',
      ]) {
        if (data[k] is List) {
          return [
            for (final e in data[k] as List)
              if (e is Map) Map<String, dynamic>.from(e),
          ];
        }
      }
    }
    return const [];
  }
}
