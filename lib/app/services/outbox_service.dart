import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/local/app_database.dart';
import 'api_client.dart';
import 'network_service.dart';
import 'producers_service.dart';
import 'session_service.dart';

/// Synchro réelle : file Drift → endpoints API (producteurs d’abord).
class OutboxService extends GetxService {
  OutboxService({AppDatabase? db, ApiClient? client})
      : _db = db ?? Get.find<AppDatabase>(),
        _client = client ?? Get.find<ApiClient>();

  final AppDatabase _db;
  final ApiClient _client;
  final _uuid = const Uuid();
  final flushing = false.obs;
  final lastError = RxnString();
  Worker? _netWorker;

  static const maxAttempts = 5;

  @override
  void onInit() {
    super.onInit();
    // Flush au retour réseau + au démarrage (pas seulement l’écran Sync).
    if (Get.isRegistered<NetworkService>()) {
      _netWorker = ever(Get.find<NetworkService>().online, (online) {
        if (online == true) unawaited(flush());
      });
    }
    unawaited(Future<void>.delayed(const Duration(seconds: 2), flush));
  }

  @override
  void onClose() {
    _netWorker?.dispose();
    super.onClose();
  }

  static const _kTenant = '_tenant';

  /// Retient la coopérative de la saisie : l'envoi partira vers elle, même si
  /// une autre est affichée au retour du réseau.
  Map<String, dynamic> _tagged(Map<String, dynamic> payload) => {
        if (_client.tenantId != null) _kTenant: _client.tenantId,
        ...payload,
      };

  Future<String> enqueueProducerCreate(Map<String, dynamic> payload) async {
    final id = _uuid.v4();
    await _db.enqueueOutbox(
      clientMutationId: id,
      entity: 'producer',
      operation: 'create',
      payloadJson: jsonEncode(_tagged(payload)),
    );
    return id;
  }

  Future<String> enqueueGeneric({
    required String entity,
    required String operation,
    required Map<String, dynamic> payload,
    String? clientMutationId,
  }) async {
    final id = clientMutationId ?? _uuid.v4();
    await _db.enqueueOutbox(
      clientMutationId: id,
      entity: entity,
      operation: operation,
      payloadJson: jsonEncode(_tagged(payload)),
    );
    return id;
  }

  /// Copie une photo CNI hors du cache temporaire vers le stockage app.
  Future<String> persistCniPhoto(String tempPath,
      {required String side}) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'cni'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final dest = File(
        p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}_$side.jpg'));
    await File(tempPath).copy(dest.path);
    return dest.path;
  }

  /// Envoie les entrées en attente. Renvoie le nombre envoyées avec succès.
  Future<int> flush() async {
    if (flushing.value) return 0;
    if (Get.isRegistered<NetworkService>() &&
        !Get.find<NetworkService>().online.value) {
      return 0;
    }
    // Session locale / seed : pas d’API réelle.
    if (_client.isLocalSession || _client.protectSeedSession) return 0;
    if (!_client.hasRemoteJwt) return 0;

    flushing.value = true;
    lastError.value = null;
    var ok = 0;
    try {
      final pending = await _db.pendingOutbox();
      // Producteurs d'abord (les plots dépendent de ownerRemoteId).
      pending.sort((a, b) {
        int rank(OutboxEntry e) {
          if (e.entity == 'producer' && e.operation == 'create') return 0;
          if (e.entity == 'plot' && e.operation == 'create') return 1;
          if (e.entity == 'plot' && e.operation == 'validate') return 2;
          return 3;
        }

        final c = rank(a).compareTo(rank(b));
        return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
      });
      for (final entry in pending) {
        final attempts = _attemptsOf(entry);
        if (attempts >= maxAttempts) {
          await _db.markOutbox(entry.id,
              status: 'dead', error: 'Trop de tentatives ($attempts)');
          continue;
        }
        try {
          await _dispatch(entry);
          await _db.markOutbox(entry.id, status: 'sent');
          ok++;
        } catch (e) {
          debugPrint('[ERROR][OutboxService.flush] $e');
          final msg = e.toString();
          // Création fiche = dossiers (choix A) : on rejoue les erreurs.
          // Seules les routes commerce legacy encore absentes restent skipped.
          final isProducerCreate =
              entry.entity == 'producer' && entry.operation == 'create';
          final isLegacyMissing = !isProducerCreate &&
              (msg.contains('NOT_FOUND') || msg.contains('404')) &&
              (msg.contains('/commerce/') || msg.contains('commerce'));
          if (isLegacyMissing) {
            await _db.markOutbox(entry.id, status: 'skipped', error: msg);
          } else {
            await _db.markOutbox(
              entry.id,
              status: 'error',
              error: 'attempt=${attempts + 1}|$msg',
            );
          }
          lastError.value = msg;
        }
      }
    } finally {
      flushing.value = false;
    }
    return ok;
  }

  int _attemptsOf(OutboxEntry entry) {
    final err = entry.lastError ?? '';
    final m = RegExp(r'attempt=(\d+)').firstMatch(err);
    if (m != null) return int.tryParse(m.group(1)!) ?? 0;
    return entry.status == 'error' ? 1 : 0;
  }

  Future<void> _dispatch(OutboxEntry entry) async {
    final payload = jsonDecode(entry.payloadJson) as Map<String, dynamic>;
    final tenant = payload.remove(_kTenant) as String?;
    await _client.inTenant(tenant, () => _send(entry, payload));
  }

  Future<void> _send(OutboxEntry entry, Map<String, dynamic> payload) async {
    if (entry.entity == 'producer' && entry.operation == 'create') {
      // Choix A : POST /dossiers (+ submit), jamais POST /producers.
      final svc = Get.find<ProducersService>();
      final created = await svc.create(
        firstName: payload['firstName'] as String? ??
            payload['first'] as String? ??
            '',
        lastName:
            payload['lastName'] as String? ?? payload['last'] as String? ?? '',
        village: payload['village'] as String?,
        phone: payload['phone'] as String?,
        cni: payload['cni'] as String?,
        org: payload['org'] as String?,
        sex: payload['sex'] as String?,
        age: payload['age'] as int?,
        birthDate: payload['birthDate'] as String?,
      );
      final dossierId =
          created?['dossierId']?.toString() ?? created?['id']?.toString();
      if (dossierId == null) {
        throw StateError('Création dossier sans id serveur');
      }
      if (Get.isRegistered<SessionService>()) {
        Get.find<SessionService>().reconcileProducerCreate(
          payload: payload,
          remoteId: dossierId,
          code:
              created?['code']?.toString() ?? payload['clientCode']?.toString(),
        );
      }
      for (final (side, kind) in [
        ('cniFrontPath', 'cni'),
        ('cniBackPath', 'cni'),
        ('portraitPath', 'photo'),
        ('terrainPath', 'terrain'),
      ]) {
        final path = payload[side] as String?;
        if (path == null || path.isEmpty) continue;
        if (!File(path).existsSync()) continue;
        try {
          await svc.uploadDossierDocument(dossierId, path, kind: kind);
        } catch (e) {
          // Le dossier existe déjà : seule la pièce est rejouée, pas de doublon.
          await enqueueGeneric(
            entity: 'dossier_document',
            operation: 'upload',
            payload: {'dossierId': dossierId, 'path': path, 'kind': kind},
          );
        }
      }
      try {
        await svc.submit(dossierId);
      } catch (e) {
        // Reste en brouillon : à terminer depuis « Dossiers ».
        debugPrint('[ERROR][OutboxService.submit] $e');
      }
      return;
    }
    if (entry.entity == 'producer_photo' && entry.operation == 'upload') {
      // Legacy : photo sur fiche déjà liée.
      final producerId = payload['producerId'] as String?;
      final path = payload['path'] as String?;
      if (producerId == null || path == null) {
        throw StateError('Photo CNI incomplete');
      }
      await Get.find<ProducersService>().uploadPhoto(producerId, path);
      return;
    }
    if (entry.entity == 'dossier_document' && entry.operation == 'upload') {
      final dossierId = payload['dossierId'] as String?;
      final path = payload['path'] as String?;
      if (dossierId == null || path == null) {
        throw StateError('Pièce dossier incomplete');
      }
      await Get.find<ProducersService>().uploadDossierDocument(dossierId, path,
          kind: payload['kind'] as String? ?? 'cni');
      return;
    }
    if (entry.entity == 'plot' && entry.operation == 'create') {
      await _sendPlotCreate(payload);
      return;
    }
    if (entry.entity == 'plot' && entry.operation == 'validate') {
      final path = payload['path'] as String?;
      if (path == null) throw StateError('Validate plot sans path');
      await _client.post(path,
          body: payload['body'] as Map<String, dynamic>? ?? const {});
      return;
    }
    final path = payload['path'] as String?;
    if (path != null) {
      await _client.post(path,
          body: payload['body'] as Map<String, dynamic>? ?? payload);
      return;
    }
    throw StateError(
        'Mutation non supportée : ${entry.entity}/${entry.operation}');
  }

  /// Résout ownerRemoteId si besoin, POST plot, reconcile remoteId local.
  Future<void> _sendPlotCreate(Map<String, dynamic> payload) async {
    var path = payload['path'] as String?;
    final ownerClientId = payload['ownerClientId'] as String?;
    var ownerRemoteId = payload['ownerRemoteId'] as String?;
    final clientId = payload['clientId'] as String?;
    final body = Map<String, dynamic>.from(
        payload['body'] as Map? ?? const <String, dynamic>{});

    if (path == null && ownerClientId == 'MOI') {
      path = '/me/plots';
    }
    if ((path == null || ownerRemoteId == null) &&
        ownerClientId != null &&
        ownerClientId != 'MOI' &&
        Get.isRegistered<SessionService>()) {
      final owner = Get.find<SessionService>()
          .producers
          .firstWhereOrNull((p) => p.code == ownerClientId);
      ownerRemoteId ??= owner?.remoteId;
      if (ownerRemoteId != null) {
        path ??= '/producers/$ownerRemoteId/plots';
        await _db.setPlotOwnerRemote(ownerClientId, ownerRemoteId);
      }
    }
    if (path == null) {
      // Fiche pas encore sync : on reporte (reste pending).
      throw StateError(
          'Plot en attente de fiche producteur ($ownerClientId)');
    }
    if (!body.containsKey('clientMutationId')) {
      body['clientMutationId'] = payload['clientMutationId'] ?? clientId;
    }
    final data = await _client.post(path, body: body);
    final remoteId = data is Map ? data['id']?.toString() : null;
    if (remoteId != null &&
        clientId != null &&
        Get.isRegistered<SessionService>()) {
      Get.find<SessionService>()
          .reconcilePlotCreate(clientId: clientId, remoteId: remoteId);
    }
  }
}
