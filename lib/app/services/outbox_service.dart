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
import 'outbox_retry.dart';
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
  final pendingCount = 0.obs;
  final errorCount = 0.obs;
  final deadCount = 0.obs;
  Worker? _netWorker;
  Timer? _retryTimer;

  static const maxAttempts = OutboxRetry.maxAttempts;

  @override
  void onInit() {
    super.onInit();
    // Flush au retour réseau + au démarrage (pas seulement l’écran Sync).
    if (Get.isRegistered<NetworkService>()) {
      _netWorker = ever(Get.find<NetworkService>().online, (online) {
        if (online == true) unawaited(flush());
      });
    }
    unawaited(refreshCounts());
    unawaited(Future<void>.delayed(const Duration(seconds: 2), flush));
  }

  @override
  void onClose() {
    _netWorker?.dispose();
    _retryTimer?.cancel();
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
    await refreshCounts();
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
    await refreshCounts();
    return id;
  }

  /// Une seule entrée ouverte par identifiant stable (ex. cultures d'une parcelle).
  Future<String> enqueueOrReplace({
    required String clientMutationId,
    required String entity,
    required String operation,
    required Map<String, dynamic> payload,
  }) async {
    await _db.upsertPendingOutbox(
      clientMutationId: clientMutationId,
      entity: entity,
      operation: operation,
      payloadJson: jsonEncode(_tagged(payload)),
    );
    await refreshCounts();
    return clientMutationId;
  }

  Future<void> refreshCounts() async {
    try {
      final rows = await _db.unfinishedOutbox();
      pendingCount.value = rows
          .where((e) => e.status == 'pending' || e.status == 'error')
          .length;
      errorCount.value = rows.where((e) => e.status == 'error').length;
      deadCount.value = rows.where((e) => e.status == 'dead').length;
    } catch (e) {
      debugPrint('[ERROR][OutboxService.refreshCounts] $e');
    }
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
    DateTime? soonestRetry;
    try {
      final pending = await _db.pendingOutbox();
      // Producteurs d'abord, puis parcelles, puis cultures (dépendent du plot).
      pending.sort((a, b) {
        int rank(OutboxEntry e) {
          if (e.entity == 'producer' && e.operation == 'create') return 0;
          if (e.entity == 'plot' && e.operation == 'create') return 1;
          if (e.entity == 'plot' && e.operation == 'validate') return 2;
          if (e.entity == 'crops') return 3;
          return 4;
        }

        final c = rank(a).compareTo(rank(b));
        return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
      });
      final now = DateTime.now();
      for (final entry in pending) {
        if (entry.nextAttemptAt != null && entry.nextAttemptAt!.isAfter(now)) {
          soonestRetry = _earlier(soonestRetry, entry.nextAttemptAt);
          continue;
        }
        final attempts =
            entry.attempts > 0 ? entry.attempts : _attemptsOf(entry);
        if (attempts >= maxAttempts && entry.status == 'error') {
          await _db.markOutbox(entry.id,
              status: 'dead',
              error: 'Trop de tentatives ($attempts)',
              attempts: attempts);
          continue;
        }
        try {
          await _dispatch(entry);
          await _db.markOutbox(entry.id,
              status: 'sent', attempts: attempts, clearNextAttempt: true);
          ok++;
        } catch (e) {
          debugPrint('[ERROR][OutboxService.flush] $e');
          final msg = e.toString();
          if (OutboxRetry.isLegacyCommerceMissing(entry.entity, msg)) {
            await _db.markOutbox(entry.id, status: 'skipped', error: msg);
            continue;
          }
          final transient = OutboxRetry.isTransient(msg) ||
              (e is ApiException && e.isNetwork);
          final nextAttempts = transient ? attempts : attempts + 1;
          if (!transient && nextAttempts >= maxAttempts) {
            await _db.markOutbox(entry.id,
                status: 'dead',
                error: 'attempt=$nextAttempts|$msg',
                attempts: nextAttempts,
                clearNextAttempt: true);
          } else {
            final wait =
                OutboxRetry.delayFor(transient ? attempts + 1 : nextAttempts);
            final nextAt = DateTime.now().add(wait);
            await _db.markOutbox(
              entry.id,
              status: transient ? 'pending' : 'error',
              error: 'attempt=$nextAttempts|$msg',
              attempts: nextAttempts,
              nextAttemptAt: nextAt,
            );
            soonestRetry = _earlier(soonestRetry, nextAt);
          }
          lastError.value = msg;
        }
      }
    } finally {
      flushing.value = false;
      await refreshCounts();
      if (Get.isRegistered<SessionService>()) {
        unawaited(Get.find<SessionService>().refreshPendingFromOutbox());
      }
      _scheduleRetry(soonestRetry);
    }
    return ok;
  }

  DateTime? _earlier(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isBefore(b) ? a : b;
  }

  void _scheduleRetry(DateTime? at) {
    _retryTimer?.cancel();
    if (at == null) return;
    final wait = at.difference(DateTime.now());
    _retryTimer = Timer(wait.isNegative ? Duration.zero : wait, () {
      unawaited(flush());
    });
  }

  int _attemptsOf(OutboxEntry entry) {
    if (entry.attempts > 0) return entry.attempts;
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
    if (entry.entity == 'crops') {
      await _sendCrops(payload);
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
          'WAIT: Plot en attente de fiche producteur ($ownerClientId)');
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

  /// Envoie les cultures d'une parcelle déjà connue du serveur.
  Future<void> _sendCrops(Map<String, dynamic> payload) async {
    final ownerClientId = payload['ownerClientId'] as String?;
    var ownerRemoteId = payload['ownerRemoteId'] as String?;
    var plotRemoteId = payload['plotRemoteId'] as String?;
    final plotClientId = payload['plotClientId'] as String?;
    final plotCode = payload['plotCode'] as String?;

    if (ownerClientId == 'MOI') {
      // Pas de route d'écriture cultures producteur dans le contrat mobile.
      throw StateError(
          'WAIT: Cultures producteur gardées en local (route API absente)');
    }

    if (Get.isRegistered<SessionService>()) {
      final session = Get.find<SessionService>();
      if (ownerRemoteId == null && ownerClientId != null) {
        ownerRemoteId = session.producers
            .firstWhereOrNull((p) => p.code == ownerClientId)
            ?.remoteId;
      }
      if (plotRemoteId == null && ownerClientId != null && plotCode != null) {
        plotRemoteId = session.plots[ownerClientId]
            ?.firstWhereOrNull(
                (p) => p.code == plotCode || p.localId == plotClientId)
            ?.remoteId;
      }
    }
    if (plotRemoteId == null && plotClientId != null) {
      plotRemoteId = (await _db.plotByClientId(plotClientId))?.remoteId;
    }
    if (plotRemoteId == null && plotCode != null) {
      plotRemoteId = (await _db.plotByCode(plotCode))?.remoteId;
    }
    if (ownerRemoteId == null || plotRemoteId == null) {
      throw StateError('WAIT: Cultures en attente de parcelle ($plotCode)');
    }

    const seasons = ['chn', 'cs'];
    final removed = (payload['removed'] as List? ?? const [])
        .map((e) => e.toString())
        .where((id) => id.isNotEmpty);
    for (final id in removed) {
      await _client.request('DELETE', '/producers/$ownerRemoteId/crops/$id');
    }
    final crops = payload['crops'] as List? ?? const [];
    for (final raw in crops) {
      final c = Map<String, dynamic>.from(raw as Map);
      final season = (c['season'] as num?)?.toInt() ?? 0;
      final body = {
        'name': c['name'],
        if ((c['variety'] as String?)?.isNotEmpty ?? false)
          'variety': c['variety'],
        'season': seasons[season.clamp(0, 1)],
        'sharePct': c['sharePct'] ?? c['share'],
      };
      final remoteId = c['remoteId'] as String?;
      if (remoteId == null || remoteId.isEmpty) {
        await _client.post('/producers/$ownerRemoteId/crops',
            body: {...body, 'plotId': plotRemoteId});
      } else {
        await _client.patch('/producers/$ownerRemoteId/crops/$remoteId',
            body: body);
      }
    }
    if (plotCode != null && Get.isRegistered<SessionService>()) {
      await Get.find<SessionService>().markCropsSynced(plotCode);
    }
  }
}
