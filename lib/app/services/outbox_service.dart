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
  Timer? _bootFlush;
  var _closed = false;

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
    _bootFlush = Timer(const Duration(seconds: 2), () {
      unawaited(flush());
    });
  }

  @override
  void onClose() {
    _closed = true;
    _netWorker?.dispose();
    _retryTimer?.cancel();
    _bootFlush?.cancel();
    super.onClose();
  }

  static const _kTenant = '_tenant';
  static const _kAccount = '_account';

  /// Compte producteur courant, vide pour le technicien.
  String get _accountId {
    if (!Get.isRegistered<SessionService>()) return '';
    final s = Get.find<SessionService>();
    if (s.appRole.value != AppRole.producer) return '';
    return s.producerAccountId;
  }

  bool get _producerSession =>
      Get.isRegistered<SessionService>() &&
      Get.find<SessionService>().appRole.value == AppRole.producer;

  /// Retient la coopérative de la saisie : l'envoi partira vers elle, même si
  /// une autre est affichée au retour du réseau.
  /// [accountId] vide : ne pas tamponner `_account` (donnée encore sans compte).
  Map<String, dynamic> _tagged(Map<String, dynamic> payload,
          {required String accountId}) =>
      {
        if (_client.tenantId != null) _kTenant: _client.tenantId,
        if (accountId.isNotEmpty) _kAccount: accountId,
        ...payload,
      };

  /// Compte à écrire. Une retouche de donnée encore sans compte reste vide.
  Future<String> _accountForWrite({
    required String clientMutationId,
    required String entity,
    required Map<String, dynamic> payload,
  }) async {
    if (!_producerSession) return '';
    final existing = await _db.outboxByMutationId(clientMutationId);
    if (existing != null &&
        existing.status != 'sent' &&
        existing.status != 'skipped') {
      if (existing.accountId.isNotEmpty) return existing.accountId;
      if (await _db.isProducerScopedOutbox(existing)) return '';
    }
    if (await _touchesUnassignedProducerData(
        entity, payload, clientMutationId)) {
      return '';
    }
    return _accountId;
  }

  Future<bool> _touchesUnassignedProducerData(
    String entity,
    Map<String, dynamic> payload,
    String clientMutationId,
  ) async {
    for (final id in [
      '${payload['plotClientId'] ?? ''}',
      '${payload['clientId'] ?? ''}',
      '${payload['plotCode'] ?? ''}',
    ]) {
      final key = id.trim();
      if (key.isEmpty) continue;
      if (await _db.moiPlotUnassigned(key) ||
          await _db.moiCropsUnassigned(key)) {
        return true;
      }
    }
    for (final related in [
      clientMutationId,
      '${payload['localId'] ?? ''}',
      '${payload['dossierId'] ?? ''}',
      '${payload['id'] ?? ''}',
    ]) {
      final key = related.trim();
      if (key.isEmpty) continue;
      final row = await _db.outboxByMutationId(key);
      if (row != null &&
          row.accountId.isEmpty &&
          await _db.isProducerScopedOutbox(row)) {
        return true;
      }
    }
    if (entity == 'me_producer') {
      final row = await _db.outboxByMutationId('me-producer');
      if (row != null && row.accountId.isEmpty) return true;
    }
    return false;
  }

  /// Entrée producteur encore sans compte : garder en local, ne pas envoyer.
  Future<bool> mutationHeldForAccount(String clientMutationId) async {
    if (!_producerSession) return false;
    final e = await _db.outboxByMutationId(clientMutationId);
    if (e == null) return false;
    return e.accountId.isEmpty && await _db.isProducerScopedOutbox(e);
  }

  Future<void> _afterWrite() async {
    if (_closed) return;
    await refreshCounts();
    if (Get.isRegistered<SessionService>()) {
      final session = Get.find<SessionService>();
      await session.refreshUnconfirmedProducerData();
      await session.refreshPendingFromOutbox();
    }
  }

  Future<String> enqueueProducerCreate(Map<String, dynamic> payload) async {
    final id = _uuid.v4();
    final account = await _accountForWrite(
      clientMutationId: id,
      entity: 'producer',
      payload: payload,
    );
    await _db.enqueueOutbox(
      clientMutationId: id,
      entity: 'producer',
      operation: 'create',
      payloadJson: jsonEncode(_tagged(payload, accountId: account)),
      accountId: account,
    );
    await _afterWrite();
    return id;
  }

  Future<String> enqueueGeneric({
    required String entity,
    required String operation,
    required Map<String, dynamic> payload,
    String? clientMutationId,
  }) async {
    final id = clientMutationId ?? _uuid.v4();
    final account = await _accountForWrite(
      clientMutationId: id,
      entity: entity,
      payload: payload,
    );
    await _db.enqueueOutbox(
      clientMutationId: id,
      entity: entity,
      operation: operation,
      payloadJson: jsonEncode(_tagged(payload, accountId: account)),
      accountId: account,
    );
    await _afterWrite();
    return id;
  }

  /// Une seule entrée ouverte par identifiant stable (ex. cultures d'une parcelle).
  Future<String> enqueueOrReplace({
    required String clientMutationId,
    required String entity,
    required String operation,
    required Map<String, dynamic> payload,
  }) async {
    final account = await _accountForWrite(
      clientMutationId: clientMutationId,
      entity: entity,
      payload: payload,
    );
    await _db.upsertPendingOutbox(
      clientMutationId: clientMutationId,
      entity: entity,
      operation: operation,
      payloadJson: jsonEncode(_tagged(payload, accountId: account)),
      accountId: account,
    );
    await _afterWrite();
    return clientMutationId;
  }

  /// Marque `sent` dès qu'un appel direct a réussi (évite le rejeu au flush).
  Future<void> markSent(String clientMutationId) async {
    try {
      final rows = await _db.unfinishedOutbox();
      for (final e in rows) {
        if (e.clientMutationId == clientMutationId ||
            e.clientMutationId.startsWith('$clientMutationId-')) {
          await _db.markOutbox(e.id, status: 'sent', clearNextAttempt: true);
        }
      }
      await _afterWrite();
    } catch (e) {
      debugPrint('[ERROR][OutboxService.markSent] $e');
    }
  }

  /// Réécrit le payload d'une entrée encore ouverte (ex. dossierId après POST).
  Future<void> updatePayload(
      String clientMutationId, Map<String, dynamic> payload) async {
    final existing = await _db.outboxByMutationId(clientMutationId);
    if (existing == null) return;
    // `skipped` : anciennes lignes, encore lues pour ne pas les réécrire.
    if (existing.status == 'sent' || existing.status == 'skipped') return;
    await _db.updateOutboxPayload(existing.id,
        jsonEncode(_tagged(payload, accountId: existing.accountId)));
    await _afterWrite();
  }

  Future<void> refreshCounts() async {
    if (_closed || !_db.isAlive) return;
    try {
      final rows = await _db.unfinishedOutbox();
      final producerSession = _producerSession;
      final account = producerSession ? _accountId : '';
      final visible = <OutboxEntry>[];
      for (final e in rows) {
        if (await _db.outboxVisibleTo(
          entry: e,
          producerSession: producerSession,
          accountId: account,
        )) {
          visible.add(e);
        }
      }
      pendingCount.value = visible
          .where((e) => e.status == 'pending' || e.status == 'error')
          .length;
      errorCount.value = visible.where((e) => e.status == 'error').length;
      deadCount.value = visible.where((e) => e.status == 'dead').length;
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
    if (_closed) return 0;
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
      await _db.repairMisattributedTechnicianOutbox();
      final producerSession = _producerSession;
      final account = producerSession ? _accountId : '';
      final pending = <OutboxEntry>[];
      for (final e in await _db.pendingOutbox()) {
        if (await _db.outboxSendableBy(
          entry: e,
          producerSession: producerSession,
          accountId: account,
        )) {
          pending.add(e);
        }
      }
      // Producteurs d'abord, puis parcelles, puis cultures (dépendent du plot).
      pending.sort((a, b) {
        int rank(OutboxEntry e) {
          if (e.entity == 'producer' && e.operation == 'create') return 0;
          if (e.entity == 'producer' && e.operation == 'update') return 1;
          if (e.entity == 'plot' && e.operation == 'create') return 2;
          if (e.entity == 'plot' &&
              (e.operation == 'update' || e.operation == 'validate')) {
            return 3;
          }
          if (e.entity == 'crops') return 4;
          if (e.entity == 'me_campaign') return 5;
          if (e.entity == 'me_plan') return 6;
          return 7;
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
        if (!await _db.outboxSendableBy(
          entry: entry,
          producerSession: _producerSession,
          accountId: _producerSession ? _accountId : '',
        )) {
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
          final missingRoute = OutboxRetry.isMissingWriteRoute(
                  entry.entity, msg) ||
              (e is ApiException &&
                  (e.code == 'NOT_FOUND' || e.status == 404) &&
                  OutboxRetry.isMissingWriteRoute(entry.entity, e.toString()));
          final transient = missingRoute ||
              OutboxRetry.isTransient(msg) ||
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
      if (!_closed && Get.isRegistered<SessionService>()) {
        await Get.find<SessionService>().refreshPendingFromOutbox();
      }
      if (!_closed) _scheduleRetry(soonestRetry);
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
    payload.remove(_kAccount);
    payload['_plotAccount'] = entry.accountId;
    await _client.inTenant(tenant, () => _send(entry, payload));
  }

  String _plotAccountOf(Map<String, dynamic> payload) =>
      '${payload['_plotAccount'] ?? ''}';

  Future<void> _send(OutboxEntry entry, Map<String, dynamic> payload) async {
    if (entry.entity == 'producer' && entry.operation == 'create') {
      await _sendProducerCreate(entry, payload);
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
      await _sendPlotValidate(payload);
      return;
    }
    if (entry.entity == 'plot' && entry.operation == 'update') {
      await _sendPlotUpdate(payload);
      return;
    }
    if (entry.entity == 'plot' && entry.operation == 'delete') {
      await _sendPlotDelete(payload);
      return;
    }
    if (entry.entity == 'producer' && entry.operation == 'update') {
      await _sendProducerUpdate(payload);
      return;
    }
    if (entry.entity == 'correction' && entry.operation == 'create') {
      await _sendCorrection(payload);
      return;
    }
    if (entry.entity == 'producer_piece' && entry.operation == 'upload') {
      await _sendProducerPiece(payload);
      return;
    }
    if (entry.entity == 'producer_piece' &&
        (entry.operation == 'delete' || entry.operation == 'delete_photo')) {
      await _sendProducerPieceDelete(entry.operation, payload);
      return;
    }
    if (entry.entity == 'me_expense' && entry.operation == 'create') {
      await _sendMeCreate('/me/expenses', payload);
      return;
    }
    if (entry.entity == 'me_expense' && entry.operation == 'cancel') {
      await _sendMeCancel('/me/expenses', payload);
      return;
    }
    if (entry.entity == 'me_sale' && entry.operation == 'create') {
      await _sendMeCreate('/me/sales', payload);
      return;
    }
    if (entry.entity == 'me_sale' && entry.operation == 'cancel') {
      await _sendMeCancel('/me/sales', payload);
      return;
    }
    if (entry.entity == 'me_campaign') {
      await _sendMeCampaign(entry.operation, payload);
      return;
    }
    if (entry.entity == 'me_plan') {
      await _sendMePlan(entry.operation, payload);
      return;
    }
    if (entry.entity == 'me_producer' && entry.operation == 'update') {
      await _client.patch('/me/producer',
          body: payload['body'] as Map<String, dynamic>? ?? payload);
      return;
    }
    if (entry.entity == 'me_piece' && entry.operation == 'upload') {
      final path = payload['filePath'] as String?;
      if (path == null) throw StateError('Pièce fiche incomplete');
      await _client.postFile('/me/producer/pieces', path,
          fields: {'kind': payload['kind'] as String? ?? 'cni'});
      return;
    }
    if (entry.entity == 'dossier' &&
        (entry.operation == 'create' || entry.operation == 'update')) {
      await _sendDossier(entry, payload);
      return;
    }
    if (entry.entity == 'dossier' && entry.operation == 'submit') {
      var id = payload['dossierId'] as String?;
      if (id != null &&
          id.startsWith('local:') &&
          Get.isRegistered<SessionService>()) {
        id = Get.find<SessionService>().remoteIdOf(id) ?? id;
      }
      if (id == null || id.startsWith('local:')) {
        throw StateError('WAIT: Dossier pas encore créé sur le serveur');
      }
      await _client.post('/dossiers/$id/submit', body: {});
      return;
    }
    if (entry.entity == 'http') {
      await _sendHttp(payload);
      return;
    }
    if (entry.entity == 'crops') {
      await _sendCrops(payload);
      return;
    }
    final path = payload['path'] as String?;
    if (path != null) {
      final method = (payload['method'] as String?) ?? 'POST';
      await _client.request(method, path,
          body: payload['body'] as Map<String, dynamic>? ?? payload);
      return;
    }
    throw StateError(
        'Mutation non supportée : ${entry.entity}/${entry.operation}');
  }

  Future<void> _sendProducerUpdate(Map<String, dynamic> payload) async {
    var id = payload['remoteId'] as String?;
    final clientCode = payload['clientCode'] as String?;
    if ((id == null || id.isEmpty) &&
        clientCode != null &&
        Get.isRegistered<SessionService>()) {
      id = Get.find<SessionService>()
          .producers
          .firstWhereOrNull((p) => p.code == clientCode)
          ?.remoteId;
    }
    if (id == null || id.isEmpty) {
      throw StateError('WAIT: Modification en attente de fiche ($clientCode)');
    }
    await Get.find<ProducersService>().update(
      id,
      firstName: payload['firstName'] as String?,
      lastName: payload['lastName'] as String?,
      village: payload['village'] as String?,
      phone: payload['phone'] as String?,
      sex: payload['sex'] as String?,
      age: payload['age'] as int?,
      orgId: payload['orgId'] as String?,
      cni: payload['cni'] as String?,
      birthDate: payload['birthDate'] as String?,
    );
  }

  Future<void> _sendPlotUpdate(Map<String, dynamic> payload) async {
    var ownerRemoteId = payload['ownerRemoteId'] as String?;
    var plotRemoteId = payload['plotRemoteId'] as String?;
    final ownerClientId = payload['ownerClientId'] as String?;
    final plotClientId = payload['plotClientId'] as String?;
    if (Get.isRegistered<SessionService>()) {
      final session = Get.find<SessionService>();
      ownerRemoteId ??= session.producers
          .firstWhereOrNull((p) => p.code == ownerClientId)
          ?.remoteId;
    }
    if (plotRemoteId == null && plotClientId != null) {
      plotRemoteId = (await _db.plotByClientId(plotClientId,
              accountId: _plotAccountOf(payload)))
          ?.remoteId;
    }
    if (ownerRemoteId == null || plotRemoteId == null) {
      throw StateError('WAIT: Modification parcelle en attente d’ids serveur');
    }
    await _client.patch(
      '/producers/$ownerRemoteId/plots/$plotRemoteId',
      body: payload['body'] as Map<String, dynamic>? ?? const {},
    );
  }

  Future<void> _sendPlotDelete(Map<String, dynamic> payload) async {
    var ownerRemoteId = payload['ownerRemoteId'] as String?;
    var plotRemoteId = payload['plotRemoteId'] as String?;
    final plotClientId = payload['plotClientId'] as String?;
    if (plotRemoteId == null && plotClientId != null) {
      plotRemoteId = (await _db.plotByClientId(plotClientId,
              accountId: _plotAccountOf(payload)))
          ?.remoteId;
    }
    if (ownerRemoteId == null || plotRemoteId == null) {
      // Jamais partie au serveur : rien à supprimer côté API.
      return;
    }
    await _client.request(
        'DELETE', '/producers/$ownerRemoteId/plots/$plotRemoteId');
  }

  Future<void> _sendCorrection(Map<String, dynamic> payload) async {
    var id = payload['remoteId'] as String?;
    final clientCode = payload['clientCode'] as String?;
    if ((id == null || id.isEmpty) &&
        clientCode != null &&
        Get.isRegistered<SessionService>()) {
      id = Get.find<SessionService>()
          .producers
          .firstWhereOrNull((p) => p.code == clientCode)
          ?.remoteId;
    }
    if (id == null || id.isEmpty) {
      throw StateError('WAIT: Correction en attente de fiche ($clientCode)');
    }
    await _client.post('/producers/$id/corrections', body: {
      'changes': payload['changes'],
      'motif': payload['motif'],
    });
  }

  Future<void> _sendProducerPiece(Map<String, dynamic> payload) async {
    var id = payload['remoteId'] as String?;
    final clientCode = payload['clientCode'] as String?;
    final filePath = payload['filePath'] as String?;
    if ((id == null || id.isEmpty) &&
        clientCode != null &&
        Get.isRegistered<SessionService>()) {
      id = Get.find<SessionService>()
          .producers
          .firstWhereOrNull((p) => p.code == clientCode)
          ?.remoteId;
    }
    if (id == null || filePath == null) {
      throw StateError('WAIT: Photo en attente de fiche ($clientCode)');
    }
    if (!File(filePath).existsSync()) {
      throw StateError('Fichier photo introuvable');
    }
    final kind = payload['kind'] as String? ?? 'cni';
    if (kind == 'photo') {
      await Get.find<ProducersService>().uploadPhoto(id, filePath);
    } else {
      await Get.find<ProducersService>()
          .uploadCniPhoto(id, filePath, kind: kind);
    }
  }

  Future<void> _sendMeCreate(String path, Map<String, dynamic> payload) async {
    await _client.post(path,
        body: payload['body'] as Map<String, dynamic>? ?? payload);
  }

  Future<void> _sendMeCampaign(
      String operation, Map<String, dynamic> payload) async {
    if (operation == 'create') {
      final created = await _client.post('/me/campaigns',
          body: payload['body'] as Map<String, dynamic>? ?? payload);
      final id = created is Map ? created['id']?.toString() : null;
      final localId = payload['localId'] as String?;
      if (id != null && localId != null && Get.isRegistered<SessionService>()) {
        Get.find<SessionService>().reconcileLocalId(localId, id);
      }
      if (payload['startNow'] == true && id != null) {
        await _client
            .patch('/me/campaigns/$id/status', body: {'status': 'en cours'});
      }
      return;
    }
    var id = payload['id'] as String? ?? payload['localId'] as String?;
    if (id != null &&
        id.startsWith('local:') &&
        Get.isRegistered<SessionService>()) {
      id = Get.find<SessionService>().remoteIdOf(id) ?? id;
    }
    if (id == null || id.startsWith('local:')) {
      throw StateError('WAIT: Campagne pas encore créée sur le serveur');
    }
    if (operation == 'update') {
      await _client.patch('/me/campaigns/$id',
          body: payload['body'] as Map<String, dynamic>? ?? const {});
      return;
    }
    if (operation == 'status') {
      await _client.patch('/me/campaigns/$id/status',
          body: payload['body'] as Map<String, dynamic>? ?? const {});
    }
  }

  Future<void> _sendMePlan(
      String operation, Map<String, dynamic> payload) async {
    if (operation == 'create') {
      final body =
          Map<String, dynamic>.from(payload['body'] as Map? ?? payload);
      final campaignId = body['campaignId']?.toString();
      if (campaignId != null &&
          campaignId.startsWith('local:') &&
          Get.isRegistered<SessionService>()) {
        final remote = Get.find<SessionService>().remoteIdOf(campaignId);
        if (remote == null) {
          throw StateError('WAIT: Plan en attente de campagne');
        }
        body['campaignId'] = remote;
      }
      await _client.post('/me/plans', body: body);
      return;
    }
    var id = payload['id'] as String?;
    if (id != null &&
        id.startsWith('local:') &&
        Get.isRegistered<SessionService>()) {
      id = Get.find<SessionService>().remoteIdOf(id) ?? id;
    }
    if (id == null || id.startsWith('local:')) {
      throw StateError('WAIT: Plan pas encore créé sur le serveur');
    }
    await _client.patch('/me/plans/$id',
        body: payload['body'] as Map<String, dynamic>? ?? const {});
  }

  Future<void> _sendDossier(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    final draft = Map<String, dynamic>.from(payload['draft'] as Map? ?? {});
    if (entry.operation == 'create') {
      final existing = payload['dossierId']?.toString();
      if (existing != null &&
          existing.isNotEmpty &&
          !existing.startsWith('local:')) {
        await _client
            .request('PUT', '/dossiers/$existing', body: {'draft': draft});
        return;
      }
      final scoopId = payload['scoopId'] as String? ?? '';
      final created = await _client
          .post('/dossiers', body: {'scoopId': scoopId, 'draft': draft});
      final id = created is Map ? created['id']?.toString() : null;
      final localId = payload['localId'] as String?;
      if (id != null) {
        payload['dossierId'] = id;
        await updatePayload(entry.clientMutationId, payload);
        if (localId != null && Get.isRegistered<SessionService>()) {
          Get.find<SessionService>().reconcileLocalId(localId, id);
        }
      }
      return;
    }
    var id = payload['dossierId'] as String?;
    if (id != null &&
        id.startsWith('local:') &&
        Get.isRegistered<SessionService>()) {
      id = Get.find<SessionService>().remoteIdOf(id) ?? id;
    }
    if (id == null || id.startsWith('local:')) {
      throw StateError('WAIT: Dossier pas encore créé sur le serveur');
    }
    await _client.request('PUT', '/dossiers/$id', body: {'draft': draft});
  }

  Future<void> _sendHttp(Map<String, dynamic> payload) async {
    final method = (payload['method'] as String?) ?? 'POST';
    final path = payload['path'] as String?;
    if (path == null) throw StateError('HTTP outbox sans path');
    final filePath = payload['filePath'] as String?;
    if (filePath != null) {
      if (method == 'PUT') {
        await _client.putFile(path, filePath,
            field: payload['field'] as String? ?? 'file');
      } else {
        await _client.postFile(path, filePath,
            field: payload['field'] as String? ?? 'file',
            fields: {
              for (final e in (payload['fields'] as Map? ?? const {}).entries)
                '${e.key}': '${e.value}',
            });
      }
      return;
    }
    await _client.request(method, path,
        body: payload['body'] as Map<String, dynamic>?);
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
      Get.find<SessionService>().reconcilePlotCreate(
        clientId: clientId,
        remoteId: remoteId,
        accountId: _plotAccountOf(payload),
      );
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
      // Pas de route d'écriture cultures producteur : reste en file (WAIT).
      throw StateError(
          'WAIT: Cultures producteur gardées en local (route /me/crops absente)');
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
      plotRemoteId = (await _db.plotByClientId(plotClientId,
              accountId: _plotAccountOf(payload)))
          ?.remoteId;
    }
    if (plotRemoteId == null && plotCode != null) {
      plotRemoteId =
          (await _db.plotByCode(plotCode, accountId: _plotAccountOf(payload)))
              ?.remoteId;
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

  /// Création fiche : reprend au dossier déjà créé (upload / submit), sans
  /// second `POST /dossiers`.
  Future<void> _sendProducerCreate(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    final svc = Get.find<ProducersService>();
    var dossierId = payload['dossierId']?.toString();
    if (dossierId == null || dossierId.isEmpty) {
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
      dossierId =
          created?['dossierId']?.toString() ?? created?['id']?.toString();
      if (dossierId == null || dossierId.isEmpty) {
        throw StateError('Création dossier sans id serveur');
      }
      payload['dossierId'] = dossierId;
      await updatePayload(entry.clientMutationId, payload);
      if (Get.isRegistered<SessionService>()) {
        Get.find<SessionService>().reconcileProducerCreate(
          payload: payload,
          remoteId: dossierId,
          code:
              created?['code']?.toString() ?? payload['clientCode']?.toString(),
        );
      }
    }
    final uploaded = {
      for (final s in (payload['uploadedSides'] as List? ?? const [])) '$s'
    };
    for (final (side, kind) in [
      ('cniFrontPath', 'cni'),
      ('cniBackPath', 'cni'),
      ('portraitPath', 'photo'),
      ('terrainPath', 'terrain'),
    ]) {
      if (uploaded.contains(side)) continue;
      final path = payload[side] as String?;
      if (path == null || path.isEmpty) continue;
      if (!File(path).existsSync()) continue;
      try {
        await svc.uploadDossierDocument(dossierId, path, kind: kind);
        uploaded.add(side);
        payload['uploadedSides'] = uploaded.toList();
        await updatePayload(entry.clientMutationId, payload);
      } catch (e) {
        await enqueueGeneric(
          entity: 'dossier_document',
          operation: 'upload',
          payload: {'dossierId': dossierId, 'path': path, 'kind': kind},
        );
      }
    }
    // Submit obligatoire : un échec laisse l'entrée pending pour reprendre ici.
    await svc.submit(dossierId);
  }

  Future<void> _sendPlotValidate(Map<String, dynamic> payload) async {
    var path = payload['path'] as String?;
    var ownerRemoteId = payload['ownerRemoteId'] as String?;
    var plotRemoteId = payload['plotRemoteId'] as String?;
    final ownerClientId = payload['ownerClientId'] as String?;
    final plotClientId =
        payload['plotClientId'] as String? ?? payload['clientId'] as String?;
    if (Get.isRegistered<SessionService>()) {
      final session = Get.find<SessionService>();
      ownerRemoteId ??= session.producers
          .firstWhereOrNull((p) => p.code == ownerClientId)
          ?.remoteId;
      if (plotRemoteId == null &&
          ownerClientId != null &&
          plotClientId != null) {
        plotRemoteId = session.plots[ownerClientId]
            ?.firstWhereOrNull(
                (p) => p.localId == plotClientId || p.code == plotClientId)
            ?.remoteId;
      }
    }
    if (plotRemoteId == null && plotClientId != null) {
      plotRemoteId = (await _db.plotByClientId(plotClientId,
              accountId: _plotAccountOf(payload)))
          ?.remoteId;
    }
    if (path == null && ownerRemoteId != null && plotRemoteId != null) {
      path = '/producers/$ownerRemoteId/plots/$plotRemoteId/validate';
    }
    if (path == null) {
      throw StateError('WAIT: Validation en attente d’ids serveur');
    }
    await _client.post(path,
        body: payload['body'] as Map<String, dynamic>? ?? const {});
  }

  Future<void> _sendMeCancel(String base, Map<String, dynamic> payload) async {
    var id = payload['id'] as String? ?? payload['localId'] as String?;
    if (id != null &&
        id.startsWith('local:') &&
        Get.isRegistered<SessionService>()) {
      id = Get.find<SessionService>().remoteIdOf(id) ?? id;
    }
    if (id == null || id.startsWith('local:')) {
      throw StateError('WAIT: Annulation en attente d’id serveur');
    }
    await _client
        .post('$base/$id/cancel', body: {'reason': payload['reason'] ?? ''});
  }

  Future<void> _sendProducerPieceDelete(
      String operation, Map<String, dynamic> payload) async {
    var id = payload['remoteId'] as String?;
    final clientCode = payload['clientCode'] as String?;
    if ((id == null || id.isEmpty) &&
        clientCode != null &&
        Get.isRegistered<SessionService>()) {
      id = Get.find<SessionService>()
          .producers
          .firstWhereOrNull((p) => p.code == clientCode)
          ?.remoteId;
    }
    if (id == null || id.isEmpty) {
      throw StateError('WAIT: Retrait photo en attente de fiche ($clientCode)');
    }
    if (operation == 'delete_photo') {
      await Get.find<ProducersService>().deletePhoto(id);
      return;
    }
    final pieceId = payload['pieceId'] as String?;
    if (pieceId == null || pieceId.isEmpty) {
      throw StateError('Pièce à retirer incomplète');
    }
    await Get.find<ProducersService>().deletePiece(id, pieceId);
  }
}
