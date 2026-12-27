import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../data/mock_data.dart';
import 'api_client.dart';
import 'api_config.dart';
import 'dossier_put.dart';
import 'network_service.dart';
import 'partial_patch.dart';

/// Appels API producteurs — création **uniquement** via `POST /dossiers` (choix A Aldrich).
class ProducersService extends GetxService {
  ProducersService({ApiClient? client})
      : _client = client ?? Get.find<ApiClient>();

  final ApiClient _client;

  bool get canReachServer {
    final online = Get.isRegistered<NetworkService>()
        ? Get.find<NetworkService>().online.value
        : true;
    return online && _client.accessToken != null;
  }

  /// Crée un **brouillon de dossier** ; [submit] l'envoie une fois les pièces jointes.
  /// Pas de `POST /producers` (absent prod ; stratégie dossiers seule).
  ///
  /// Retourne `{ id: dossierId, dossierId, status }` — la fiche producteur
  /// n’apparaît dans l’annuaire qu’après validation coop.
  Future<Map<String, dynamic>?> create({
    required String firstName,
    required String lastName,
    String? village,
    String? phone,
    String? cni,
    String? org,
    String? sex,
    int? age,
    String? birthDate,
    String status = 'recensé',
  }) async {
    if (!canReachServer) {
      throw const ApiException('NETWORK', 'Réseau indisponible');
    }
    final scoopId = await _scoopId();
    if (scoopId == null || scoopId.isEmpty) {
      throw const ApiException(
        'BAD_REQUEST',
        'Coopérative introuvable sur le profil. Impossible de créer le dossier.',
      );
    }
    // DossierDraftDto : firstName/lastName/sex/age/phone/cni/village/orgId/createMember.
    // Pas de notes / createdFrom / at / organisation / status.
    final draft = <String, dynamic>{
      'firstName': firstName,
      'lastName': lastName,
      'sex': (sex == 'F' || sex == 'H') ? sex : 'H',
      'age': (age != null && age > 0) ? age : null,
      'phone':
          (phone != null && phone.isNotEmpty) ? _normalizePhone(phone) : '',
      'cni': cni?.trim() ?? '',
      'village': village ?? '',
      'orgId': org ?? '',
      'createMember': status == 'membre',
      if (birthDate != null) 'birthDate': birthDate,
    };
    final created = await _client.post('/dossiers', body: {
      'scoopId': scoopId,
      'draft': draft,
    });
    final map = created is Map<String, dynamic>
        ? created
        : Map<String, dynamic>.from(created as Map? ?? {});
    final dossierId = map['id']?.toString();
    if (dossierId == null || dossierId.isEmpty) {
      throw const ApiException(
          'BAD_REQUEST', 'Le serveur n’a pas renvoyé l’id du dossier.');
    }
    return {
      'id': dossierId,
      'dossierId': dossierId,
      'code': map['code'],
      'status': map['status'] ?? 'brouillon',
    };
  }

  /// Envoie le dossier à la coopérative (champs complets et une pièce au moins).
  /// Renvoie l'identifiant de la fiche si le serveur a validé automatiquement.
  Future<String?> submit(String dossierId) async {
    final data = await _client.post('/dossiers/$dossierId/submit', body: {});
    return data is Map ? data['producerId']?.toString() : null;
  }

  Future<String?> _scoopId() async {
    final active = _client.tenantId;
    if (active != null) return active;
    try {
      final me = await _client.get('/me');
      if (me is Map && me['scoopId'] != null) return me['scoopId'].toString();
    } catch (e) {
      debugPrint('[ERROR][ProducersService._scoopId] $e');
    }
    return null;
  }

  /// Joindre une pièce au dossier (remplace l’ancien upload photo create).
  /// `POST /dossiers/:id/files` (multipart `file` + `kind`).
  Future<void> uploadDossierDocument(String dossierId, String filePath,
          {String kind = 'cni'}) =>
      _client.postFile('/dossiers/$dossierId/files', filePath,
          fields: {'kind': kind});

  /// Fiche complète (`GET /producers/:id`) ; téléphone et CNI y sont masqués.
  Future<Map<String, dynamic>> detail(String producerId) async =>
      Map<String, dynamic>.from(
          await _client.get('/producers/$producerId') as Map);

  /// Téléphone et CNI en clair (droit `producer.edit`, lecture tracée).
  Future<Map<String, dynamic>> identity(String producerId) async =>
      Map<String, dynamic>.from(
          await _client.get('/producers/$producerId/identity') as Map);

  /// Pièces de la fiche, avec un lien temporaire pour les afficher.
  Future<List<Map<String, String>>> pieces(String producerId) async {
    final data = await _client.get('/producers/$producerId/pieces');
    final rows = data is List ? data : (data is Map ? data['items'] : null);
    final found = <Map<String, String>>[];
    for (final row in (rows as List? ?? const []).whereType<Map>()) {
      final link = await _client
          .get('/producers/$producerId/pieces/${row['id']}/link') as Map;
      found.add({
        'id': '${row['id']}',
        'name': '${row['name'] ?? ''}',
        'kind': '${row['kind'] ?? ''}',
        'url': ApiConfig.absolute('${link['url']}'),
      });
    }
    return found;
  }

  /// `PATCH /producers/{id}` — `UpdateProducerDto` (fiche déjà existante).
  Future<void> update(
    String producerId, {
    String? firstName,
    String? lastName,
    String? village,
    String? phone,
    String? sex,
    int? age,
    String? status,
    String? orgId,
    String? cni,
    String? birthDate,
  }) async {
    await _client.patch('/producers/$producerId', body: {
      if (orgId != null && orgId.isNotEmpty) 'orgId': orgId,
      if (isCompleteCni(cni)) 'cni': '$cni'.replaceAll(RegExp(r'\D'), ''),
      if (birthDate != null) 'birthDate': birthDate,
      if (firstName != null) 'firstName': firstName,
      if (lastName != null) 'lastName': lastName,
      if (village != null) 'village': village,
      if (phone != null && phone.isNotEmpty && !isMaskedPhone(phone))
        'phone': _normalizePhone(phone),
      if (sex != null) 'sex': sex,
      if (age != null) 'age': age,
      if (status != null) 'status': status,
    });
  }

  /// `POST /producers/{id}/corrections`.
  Future<void> submitCorrection(
    String producerId, {
    required List<Map<String, String>> changes,
    required String motif,
  }) =>
      _client.post('/producers/$producerId/corrections', body: {
        'changes': changes,
        'motif': motif,
      });

  /// Photo producteur : `PUT /producers/{id}/photo` (multipart) — fiche déjà liée.
  Future<void> uploadPhoto(String producerId, String filePath) =>
      _client.putFile('/producers/$producerId/photo', filePath);

  /// Photo de la CNI (recto ou verso) sur une fiche existante :
  /// `POST /producers/:id/pieces` (kind = cni). Ne remplace plus la photo
  /// de profil (`PUT /producers/:id/photo`).
  Future<void> uploadCniPhoto(String producerId, String filePath,
          {String kind = 'cni'}) =>
      _client.postFile('/producers/$producerId/pieces', filePath,
          fields: {'kind': kind});

  /// Tant que la fiche n'est pas validée, l'id est celui du dossier.
  /// `POST /dossiers/:id/files`. Une fiche validée passe par `/producers`.
  Future<void> uploadPieceForFiche(String id, String filePath,
      {String kind = 'cni', bool ficheValidated = false}) async {
    if (ficheValidated) {
      await uploadCniPhoto(id, filePath, kind: kind);
      return;
    }
    try {
      final data = await _client.get('/dossiers/$id');
      final status =
          data is Map ? '${data['status'] ?? ''}'.trim().toLowerCase() : '';
      if (status == 'brouillon' ||
          status == 'complément demandé' ||
          status.isEmpty) {
        await uploadDossierDocument(id, filePath, kind: kind);
        return;
      }
      throw const ApiException(
        'DOSSIER_SUBMITTED',
        'Ce dossier est déjà soumis : les photos ne peuvent plus être ajoutées.',
        status: 409,
      );
    } on ApiException catch (e) {
      if (e.code == 'DOSSIER_SUBMITTED') rethrow;
      if (e.status == 404 ||
          e.code == 'NOT_FOUND' ||
          e.status == 403 ||
          e.code == 'FORBIDDEN') {
        await uploadCniPhoto(id, filePath, kind: kind);
        return;
      }
      rethrow;
    }
  }

  /// Soumet un dossier encore en brouillon, après reprise des photos.
  Future<void> submitIfDraft(String id, {bool ficheValidated = false}) async {
    if (ficheValidated) return;
    try {
      final data = await _client.get('/dossiers/$id');
      final status =
          data is Map ? '${data['status'] ?? ''}'.trim().toLowerCase() : '';
      if (status.isEmpty ||
          status == 'brouillon' ||
          status == 'complément demandé') {
        await submit(id);
      }
    } on ApiException catch (e) {
      if (e.status == 404 ||
          e.code == 'NOT_FOUND' ||
          e.status == 403 ||
          e.code == 'FORBIDDEN') {
        return;
      }
      rethrow;
    }
  }

  /// Retire la photo du producteur (`DELETE /producers/:id/photo`).
  Future<void> deletePhoto(String producerId) =>
      _client.request('DELETE', '/producers/$producerId/photo');

  /// Retire une pièce de la fiche (le serveur la garde, retirée, dans l'audit).
  Future<void> deletePiece(String producerId, String documentId) =>
      _client.request('DELETE', '/producers/$producerId/pieces/$documentId');

  /// Fiche déjà dans l'annuaire : les pièces vont sur `/producers`, sans lire le dossier.
  static bool looksValidated(Producer? p, String id) {
    if (p == null || p.remoteId != id) return false;
    if (p.isNew) return false;
    if (p.dossierId != null && p.dossierId == id) return false;
    final st = (p.status ?? '').trim().toLowerCase();
    if (st == 'brouillon' || st == 'complément demandé') return false;
    return st.isNotEmpty || p.code.startsWith('PR-');
  }

  static String _normalizePhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('221') && digits.length >= 12) return '+$digits';
    if (digits.length == 9) return '+221$digits';
    return raw.startsWith('+') ? raw : '+221$digits';
  }
}
