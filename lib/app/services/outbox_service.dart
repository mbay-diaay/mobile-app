import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../data/local/app_database.dart';
import '../data/local/local_cipher.dart';
import '../data/models.dart';
import '../io/local_fs.dart';
import '../modules/producer_space/space_data.dart';
import 'api_client.dart';
import 'dossier_put.dart';
import 'network_service.dart';
import 'outbox_retry.dart';
import 'partial_patch.dart';
import 'producer_api_body.dart';
import 'producers_service.dart';
import 'session_service.dart';

/// Synchro réelle : file Drift → endpoints API (producteurs d’abord).
enum _LostLookup { absent, found, unsure, confirm }

/// État d'un dossier relu avant de reprendre son envoi.
enum _DossierResume { closed, open, unknown }

/// Saisie refusée par le serveur pendant un envoi de la file : l'écran
/// encore ouvert remet l'ancienne valeur, le motif s'affiche.
class OutboxRefusal {
  const OutboxRefusal(this.entity, this.operation, this.payload, this.reason);

  final String entity;
  final String operation;
  final Map<String, dynamic> payload;
  final String reason;

  /// Dossier modifié (« Mon dossier » ou dossier technicien), sinon `null`.
  String? get dossierId {
    if (entity == 'dossier' && operation == 'update') {
      return '${payload['dossierId'] ?? ''}';
    }
    if (entity == 'http' && '${payload['method']}'.toUpperCase() == 'PUT') {
      return RegExp(r'^/dossiers/([^/]+)$')
          .firstMatch('${payload['path'] ?? ''}')
          ?.group(1);
    }
    return null;
  }

  /// Fiche producteur touchée (fiche ou parcelle), sinon `null`.
  String? get producerCode => switch ((entity, operation)) {
        ('producer', 'update') => '${payload['clientCode'] ?? ''}',
        ('plot', 'update') => '${payload['ownerClientId'] ?? ''}',
        _ => null,
      };
}

/// Contenu de la ligne avant une saisie, pour la retirer si le serveur la refuse.
class _Undo {
  const _Undo(this.rowId, this.revision, this.prior);
  final int rowId;
  final int revision;

  /// `null` : rien n'attendait avant cette saisie.
  final String? prior;
}

class OutboxService extends GetxService {
  OutboxService({AppDatabase? db, ApiClient? client})
      : _db = db ?? Get.find<AppDatabase>(),
        _client = client ?? Get.find<ApiClient>();

  final AppDatabase _db;
  final ApiClient _client;
  final _uuid = const Uuid();
  final flushing = false.obs;
  final lastError = RxnString();
  final queueRefusal = Rxn<OutboxRefusal>();
  final pendingCount = 0.obs;
  final errorCount = 0.obs;
  final deadCount = 0.obs;
  Worker? _netWorker;
  Timer? _retryTimer;
  Timer? _bootFlush;
  var _closed = false;

  /// Fiches que l'écran est en train d'envoyer : la file ne les reprend pas.
  final _heldByScreen = <String>{};

  /// Nombre de saisies par identifiant d'origine : une saisie arrivée pendant
  /// un envoi empêche de marquer l'entrée envoyée avec l'ancien contenu.
  final _editRevision = <String, int>{};

  /// Un seul envoi à la fois par identifiant d'origine (file ou écran).
  final _sendLocks = <String, Future<void>>{};

  /// Dernière saisie de chaque identifiant d'origine : ce qui attendait avant.
  final _undo = <String, List<_Undo>>{};

  /// Saisies propres (numérotées) : une saisie arrivée pendant un envoi
  /// refusé repart seule, sans la valeur refusée.
  final _ownEdits = <String, List<(int, Map<String, dynamic>)>>{};

  /// Réponse du serveur à une création envoyée par [dispatchNow].
  final _created = <String, Map<String, dynamic>>{};

  int _revisionOf(String clientMutationId) =>
      _editRevision[outboxBaseId(clientMutationId)] ?? 0;

  void _noteEdit(String clientMutationId) {
    final base = outboxBaseId(clientMutationId);
    _editRevision[base] = (_editRevision[base] ?? 0) + 1;
  }

  Future<void Function()> _acquire(String clientMutationId) async {
    final base = outboxBaseId(clientMutationId);
    final previous = _sendLocks[base];
    final done = Completer<void>();
    _sendLocks[base] = done.future;
    if (previous != null) await previous;
    return () {
      done.complete();
      if (identical(_sendLocks[base], done.future)) _sendLocks.remove(base);
    };
  }

  Future<T> _serial<T>(
      String clientMutationId, Future<T> Function() body) async {
    final release = await _acquire(clientMutationId);
    try {
      return await body();
    } finally {
      release();
    }
  }

  Future<OutboxEntry?> _openRow(String clientMutationId) async =>
      (await _db.openOutboxFor(clientMutationId)).lastOrNull;

  /// Envoie maintenant tout ce qui attend pour [clientMutationId] (saisies
  /// fusionnées), après un envoi de la file déjà en cours pour la même entrée.
  /// [send] reçoit le contenu à envoyer, sans les marques internes.
  /// `false` : plus rien à envoyer (la file l'a déjà fait).
  /// Une saisie arrivée pendant l'envoi laisse l'entrée ouverte pour la suivante.
  Future<bool> sendOpen(String clientMutationId,
      Future<void> Function(Map<String, dynamic> payload) send) {
    return _serial(clientMutationId, () async {
      final row = await _openRow(clientMutationId);
      if (row == null) return false;
      final revision = _revisionOf(clientMutationId);
      final decoded = jsonDecode(row.payloadJson);
      final payload = <String, dynamic>{
        if (decoded is Map)
          for (final e in decoded.entries)
            if (!'${e.key}'.startsWith('_')) '${e.key}': e.value,
      };
      try {
        await send(payload);
      } on ApiException catch (e) {
        if (alreadyApplied(row, e)) {
          await _finishSent(row, revision);
          return true;
        }
        if (e.isRetryable) {
          scheduleRetrySoon();
        } else if (isRefusal(e)) {
          await _dropRefused(row, revision, e, keep: false);
        }
        rethrow;
      }
      await _finishSent(row, revision);
      return true;
    });
  }

  /// Envoie tout de suite une saisie de la file, par le même chemin que la
  /// file (relecture de la liste avant un renvoi de création).
  /// Renvoie la réponse du serveur pour une création, sinon `null`.
  /// Panne ou attente : la saisie reste en file ([ApiException] retryable ou
  /// [StateError] `WAIT:`). Refus : la saisie quitte la file, l'erreur remonte
  /// ([dropOnRefusal] `false` : elle reste en file, comme pour la file).
  Future<Map<String, dynamic>?> dispatchNow(String clientMutationId,
      {bool dropOnRefusal = true}) {
    return _serial(clientMutationId, () async {
      final entry = await _openRow(clientMutationId);
      if (entry == null) return _created.remove(clientMutationId);
      final revision = _revisionOf(clientMutationId);
      try {
        await _dispatch(entry);
      } on ApiException catch (e) {
        if (e.isRetryable) {
          scheduleRetrySoon();
        } else if (_looksAlreadyReceived(e) && _isLostCreate(entry)) {
          await _db.markOutbox(entry.id,
              status: 'error',
              error: 'UNSURE_ALREADY_EXISTS',
              attempts: entry.attempts + 1,
              clearNextAttempt: true);
          await _afterWrite();
          throw StateError('WAIT: UNSURE_ALREADY_EXISTS');
        } else if (dropOnRefusal && isRefusal(e)) {
          await _dropRefused(entry, revision, e, keep: false);
        }
        rethrow;
      } on StateError {
        scheduleRetrySoon();
        rethrow;
      }
      await _finishSent(entry, revision);
      return _created.remove(clientMutationId);
    });
  }

  /// Refus définitif du serveur (erreur métier 4xx) : ni panne, ni session.
  static bool isRefusal(Object e) {
    if (e is! ApiException || e.isRetryable) return false;
    const session = {
      'UNAUTHORIZED',
      'UNAUTHENTICATED',
      'REFRESH_INVALID',
      'DEVICE_REVOKED',
      'DEVICE_SIGNED_OUT',
      'TENANT_FORBIDDEN',
      'NO_API_URL',
    };
    if (session.contains(e.code)) return false;
    final s = e.status;
    return s != null && s >= 400 && s < 500 && s != 401;
  }

  /// Renvoi d'une action déjà faite (réponse perdue) : suppression dont la
  /// cible n'existe plus, annulation déjà faite, dossier déjà soumis.
  /// C'est reçu, pas refusé.
  static bool alreadyApplied(OutboxEntry entry, Object e) {
    if (e is! ApiException || e.isRetryable) return false;
    final p = _decodedPayload(entry) ?? const <String, dynamic>{};
    final http = entry.entity == 'http';
    final method = '${p['method'] ?? ''}'.toUpperCase();
    final path = '${p['path'] ?? ''}';
    final deletes = http
        ? method == 'DELETE'
        : entry.operation == 'delete' || entry.operation == 'delete_photo';
    if (deletes && _targetGone(e)) return true;
    final cancels =
        http ? path.endsWith('/cancel') : entry.operation == 'cancel';
    if (cancels && e.status == 409 && e.code.endsWith('ALREADY_CANCELLED')) {
      return true;
    }
    final submits = http
        ? path.endsWith('/submit')
        : entry.entity == 'dossier' && entry.operation == 'submit';
    return submits && e.status == 409 && e.code == 'DOSSIER_NOT_EDITABLE';
  }

  /// 404 métier (« Opération introuvable ») : la route existe, la cible non.
  /// Une route absente (« Cannot DELETE … ») reste une panne.
  static bool _targetGone(ApiException e) {
    if (e.status != 404) return false;
    final m = e.message.toLowerCase();
    if (m.startsWith('cannot ')) return false;
    return (e.code.endsWith('_NOT_FOUND') && e.code != 'NOT_FOUND') ||
        m.contains('introuvable');
  }

  /// Saisie refusée par le serveur. Elle ne reste jamais mêlée à une autre :
  /// ce qui attendait avant elle, et ce qui est arrivé pendant l'envoi,
  /// repartent sans elle. [keep] : elle reste visible dans Sync (« Corriger »,
  /// « Abandonner ») ; sinon l'écran ouvert affiche le motif et elle disparaît.
  Future<void> _dropRefused(OutboxEntry sent, int revision, ApiException e,
      {required bool keep, bool refresh = true}) async {
    final base = outboxBaseId(sent.clientMutationId);
    final undo = (_undo[base] ?? const <_Undo>[])
        .where((u) => u.rowId == sent.id && u.revision == revision)
        .lastOrNull;
    final prior = undo?.prior;
    final later = [
      for (final (rev, p)
          in _ownEdits[base] ?? const <(int, Map<String, dynamic>)>[])
        if (rev > revision) p
    ];
    final priorMap = prior == null ? null : _decodedJson(prior);
    final reopened = _foldEdits(sent.entity, sent.operation,
        [if (priorMap != null) priorMap, ...later]);
    _undo[base]?.removeWhere((u) => u.revision <= revision);
    _ownEdits[base]?.removeWhere((x) => x.$1 <= revision);
    String retag(Map<String, dynamic> p) =>
        jsonEncode(_tagged(p, accountId: sent.accountId));
    if (keep) {
      await _db.updateOutboxPayload(sent.id, sent.payloadJson);
      await _scrubSentCni(sent);
      await _db.markOutbox(sent.id,
          status: 'refused', error: e.userMessage, clearNextAttempt: true);
      if (reopened != null) {
        await _db.upsertPendingOutbox(
          clientMutationId: base,
          entity: sent.entity,
          operation: sent.operation,
          payloadJson: retag(reopened),
          accountId: sent.accountId,
        );
      }
    } else if (reopened != null) {
      await _db.updateOutboxPayload(sent.id, retag(reopened));
      await _db.markOutbox(sent.id,
          status: 'pending', attempts: 0, clearNextAttempt: true);
    } else {
      await _scrubSentCni(
          await _db.outboxByMutationId(sent.clientMutationId) ?? sent);
      await _db.markOutbox(sent.id,
          status: 'replaced', error: e.userMessage, clearNextAttempt: true);
    }
    if (reopened != null) scheduleRetrySoon();
    if (refresh) await _afterWrite();
  }

  /// Saisies successives d'une même entrée, la dernière gagnant.
  static Map<String, dynamic>? _foldEdits(
      String entity, String operation, List<Map<String, dynamic>> edits) {
    if (edits.isEmpty) return null;
    var acc = edits.first;
    for (final next in edits.skip(1)) {
      acc = (_isPartialEdit(entity, operation, next)
              ? _mergePartialEdit(entity, operation, acc, next)
              : null) ??
          next;
    }
    return acc;
  }

  static Map<String, dynamic>? _decodedJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  /// Refus venu de la file : l'écran reprend la valeur du serveur.
  Future<void> _restoreAfterRefusal(OutboxEntry entry) async {
    if (!Get.isRegistered<SessionService>()) return;
    final payload = _decodedPayload(entry);
    if (payload == null) return;
    try {
      await Get.find<SessionService>()
          .restoreAfterRefusal(entry.entity, entry.operation, payload);
    } catch (e) {
      debugPrint('[Outbox] valeur serveur non relue après refus : $e');
    }
  }

  /// Saisie refusée que l'utilisateur ne veut plus envoyer.
  Future<void> abandonRefused(String clientMutationId) async {
    final e = await _db.outboxByMutationId(clientMutationId);
    if (e == null || e.status != 'refused') return;
    await _db.markOutbox(e.id,
        status: 'replaced', error: e.lastError, clearNextAttempt: true);
    await _afterWrite();
  }

  /// Envoi direct refusé, motif déjà affiché par l'écran : la saisie ne
  /// repart pas par la file.
  Future<void> dropAfterDirectRefusal(
      String clientMutationId, String reason) async {
    final row = await _openRow(clientMutationId);
    if (row == null) return;
    await _scrubSentCni(row);
    await _db.markOutbox(row.id,
        status: 'replaced', error: reason, clearNextAttempt: true);
    await _afterWrite();
  }

  /// Une nouvelle saisie envoyée remplace les refus qu'elle corrige (mêmes
  /// champs) ; un refus sur d'autres champs reste visible dans Sync.
  Future<void> _supersedeRefused(OutboxEntry sent) async {
    final base = outboxBaseId(sent.clientMutationId);
    final refused = [
      ...await _db.refusedOutboxFor(base),
      ...await _refusedForSameRemote(sent, base),
    ];
    if (refused.isEmpty) return;
    final sentFields = editedFields(sent);
    for (final r in refused) {
      if (r.id == sent.id) continue;
      final fields = editedFields(r);
      final covered = sentFields == null ||
          (fields != null && fields.difference(sentFields).isEmpty);
      if (!covered) continue;
      await _db.markOutbox(r.id,
          status: 'replaced', error: r.lastError, clearNextAttempt: true);
    }
  }

  /// Refus de la même parcelle ou fiche sous un autre identifiant local
  /// (la fiche relue du serveur passe de « PA-1 » à l'id serveur).
  Future<List<OutboxEntry>> _refusedForSameRemote(
      OutboxEntry sent, String base) async {
    final key = switch ((sent.entity, sent.operation)) {
      ('plot', 'update') => 'plotRemoteId',
      ('producer', 'update') => 'remoteId',
      _ => null,
    };
    if (key == null) return const [];
    final remote = '${_decodedPayload(sent)?[key] ?? ''}';
    if (remote.isEmpty) return const [];
    return [
      for (final r in await _db.recentRefusedOutbox(limit: 200))
        if (r.entity == sent.entity &&
            r.operation == sent.operation &&
            outboxBaseId(r.clientMutationId) != base &&
            '${_decodedPayload(r)?[key] ?? ''}' == remote)
          r,
    ];
  }

  /// Champs touchés par une modification ; `null` : l'entrée entière.
  static Set<String>? editedFields(OutboxEntry e) {
    final payload = _decodedPayload(e);
    if (payload == null) return null;
    Set<String>? keysOf(Object? m) => m is Map
        ? {
            for (final k in m.keys)
              if (!'$k'.startsWith('_')) '$k'
          }
        : null;
    if (e.entity == 'http') {
      final method = '${payload['method'] ?? ''}'.toUpperCase();
      final path = '${payload['path'] ?? ''}';
      if (isDossierDraftPut(method, path)) {
        return keysOf(draftFromPutBody(payload['body']));
      }
      if (method == 'PATCH') return keysOf(payload['body']);
      return null;
    }
    if (e.operation != 'update') return null;
    return switch (e.entity) {
      'dossier' => keysOf(payload['draft']),
      'me_producer' || 'plot' => keysOf(payload['body']),
      'producer' => {
          for (final k in payload.keys)
            if (k != 'clientCode' && k != 'remoteId' && !k.startsWith('_')) k
        },
      _ => null,
    };
  }

  /// Saisies qu'un refus de la file garde à part, avec « Corriger » et
  /// « Abandonner » (jamais renvoyées seules).
  static bool refusableInQueue(OutboxEntry e) {
    if (e.entity == 'http') return true;
    final payload = _decodedPayload(e) ?? const <String, dynamic>{};
    if (_isPartialEdit(e.entity, e.operation, payload)) return true;
    return switch ('${e.entity}/${e.operation}') {
      'me_campaign/update' ||
      'me_campaign/status' ||
      'me_campaign/delete' ||
      'me_plan/update' ||
      'me_expense/cancel' ||
      'me_sale/cancel' ||
      'plot/delete' ||
      'plot/validate' ||
      'producer_piece/upload' ||
      'producer_piece/delete' ||
      'producer_piece/delete_photo' ||
      'me_piece/upload' ||
      'correction/create' ||
      'me_correction/create' ||
      'dossier/submit' =>
        true,
      _ => false,
    };
  }

  /// Marque [row] envoyée, sauf si une saisie est arrivée depuis [revision] :
  /// elle reste alors à envoyer, avec tout son contenu.
  Future<bool> _finishSent(OutboxEntry row, int revision,
      {int? attempts, bool refresh = true}) async {
    if (_revisionOf(row.clientMutationId) != revision) {
      final fresh = await _db.outboxByMutationId(row.clientMutationId);
      // Déjà envoyée par l'écran pendant notre envoi : notre contenu, plus
      // ancien, a pu arriver après. On renvoie le dernier (sans re-créer).
      final overtaken =
          fresh != null && fresh.status == 'sent' && _replayable(fresh);
      if (fresh != null &&
          (_mergeableStatuses.contains(fresh.status) || overtaken)) {
        await _db.markOutbox(row.id,
            status: 'pending', attempts: 0, clearNextAttempt: true);
        scheduleRetrySoon();
      }
      if (refresh) await _afterWrite();
      return false;
    }
    await _scrubSentCni(
        await _db.outboxByMutationId(row.clientMutationId) ?? row);
    await _db.markOutbox(row.id,
        status: 'sent', attempts: attempts, clearNextAttempt: true);
    final base = outboxBaseId(row.clientMutationId);
    _ownEdits.remove(base);
    _undo.remove(base);
    await _supersedeRefused(row);
    if (refresh) await _afterWrite();
    return true;
  }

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
    unawaited(scrubSentCni());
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
  static const _kSendAttempted = '_sendAttempted';
  static const _kKnownBefore = '_knownBeforeIds';
  static const _kKnownBeforeUnknown = '_knownBeforeUnknown';
  static const _kListSkipRead = '_listSkipRead';
  static const _kPostAttempted = '_postAttempted';
  static const _kCreatedId = '_createdId';
  static const _kFoundDossier = '_foundDossierId';
  static const _kRejectedDossiers = '_rejectedDossierIds';

  /// Parcelle supprimée sur le téléphone pendant que sa création attend la
  /// relecture : retrouvée, on garde son id pour la supprimer ; absente, on
  /// ne la renvoie pas.
  static const _kAbandoned = '_abandoned';

  /// Parcelle supprimée sur le téléphone avant d'avoir son id serveur.
  /// [remoteId] : la création a abouti entre-temps. [waiting] : création
  /// tentée sans réponse, gardée en file (ids dans [keep]) sans renvoi ; la
  /// suppression attendra l'id. Sinon la création n'est jamais partie.
  Future<({String? remoteId, bool waiting, Set<String> keep})>
      settlePlotCreateForDelete(String plotLocalId) async {
    String? remoteId;
    final keep = <String>{};
    for (final row in await _db.allOutboxOf('plot')) {
      if (row.operation != 'create') continue;
      if (_decodedPayload(row)?['clientId'] != plotLocalId) continue;
      await _serial(row.clientMutationId, () async {
        final fresh = await _db.outboxByMutationId(row.clientMutationId);
        if (fresh == null) return;
        final live = jsonDecode(fresh.payloadJson) as Map<String, dynamic>;
        final id = '${live['plotRemoteId'] ?? ''}';
        if (id.isNotEmpty) {
          remoteId = id;
          return;
        }
        if (!const ['pending', 'error', 'dead'].contains(fresh.status)) return;
        final posted = live.containsKey(_kPostAttempted)
            ? live[_kPostAttempted] == true
            : fresh.attempts > 0;
        if (!posted) return;
        live[_kAbandoned] = true;
        await _writePayload(fresh.clientMutationId, live);
        keep.add(fresh.clientMutationId);
      });
    }
    return (remoteId: remoteId, waiting: keep.isNotEmpty, keep: keep);
  }

  void holdForScreen(String? clientMutationId) {
    final id = (clientMutationId ?? '').trim();
    if (id.isEmpty) return;
    _heldByScreen.add(id);
  }

  void releaseFromScreen(String? clientMutationId) {
    final id = (clientMutationId ?? '').trim();
    if (id.isEmpty) return;
    _heldByScreen.remove(id);
  }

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
    final existing = await _openRow(clientMutationId) ??
        await _db.outboxByMutationId(clientMutationId);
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
    final e = await _openRow(clientMutationId) ??
        await _db.outboxByMutationId(clientMutationId);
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
    final clientCode = '${payload['clientCode'] ?? ''}'.trim();
    if (clientCode.isNotEmpty && Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().rememberKnownMembersAtCreate(clientCode);
    }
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
  /// Une modification partielle (dossier, PATCH, fiche producteur) encore en
  /// attente est fusionnée avec la nouvelle au lieu d'être remplacée.
  Future<String> enqueueOrReplace({
    required String clientMutationId,
    required String entity,
    required String operation,
    required Map<String, dynamic> payload,
  }) async {
    final open = await _db.openOutboxFor(clientMutationId);
    var merged = payload;
    final folded = <OutboxEntry>[];
    String? prior;
    if (_isPartialEdit(entity, operation, payload)) {
      Map<String, dynamic>? pending;
      for (final row in open) {
        final prev = _decodedPayload(row);
        if (prev == null) continue;
        final next = pending == null
            ? prev
            : _mergePartialEdit(entity, operation, pending, prev);
        if (next == null) continue;
        pending = next;
        folded.add(row);
      }
      if (pending != null) {
        merged =
            _mergePartialEdit(entity, operation, pending, payload) ?? payload;
        if (identical(merged, payload)) {
          folded.clear();
        } else {
          prior = jsonEncode(pending);
        }
      }
    }
    if (prior == null && open.isNotEmpty) prior = open.last.payloadJson;
    final account = await _accountForWrite(
      clientMutationId: clientMutationId,
      entity: entity,
      payload: merged,
    );
    _noteEdit(clientMutationId);
    final revision = _revisionOf(clientMutationId);
    final base = outboxBaseId(clientMutationId);
    final own = _ownEdits.putIfAbsent(base, () => []);
    own.add((revision, payload));
    if (own.length > 20) own.removeAt(0);
    await _db.upsertPendingOutbox(
      clientMutationId: clientMutationId,
      entity: entity,
      operation: operation,
      payloadJson: jsonEncode(_tagged(merged, accountId: account)),
      accountId: account,
    );
    // Anciennes lignes ouvertes déjà reprises dans la dernière.
    for (final row in folded) {
      if (row.id == open.last.id) continue;
      await _db.markOutbox(row.id, status: 'replaced', clearNextAttempt: true);
    }
    final row = await _openRow(clientMutationId);
    if (row != null) {
      final undo = _undo.putIfAbsent(base, () => []);
      undo.add(_Undo(row.id, revision, prior));
      if (undo.length > 20) undo.removeAt(0);
    }
    await _afterWrite();
    return clientMutationId;
  }

  static const _mergeableStatuses = {'pending', 'error', 'dead'};

  /// Modification partielle d'une même entité : les saisies s'additionnent.
  static bool _isPartialEdit(
      String entity, String operation, Map<String, dynamic> payload) {
    final method = '${payload['method'] ?? ''}'.toUpperCase();
    final path = '${payload['path'] ?? ''}';
    if (entity == 'http') {
      return isDossierDraftPut(method, path) || method == 'PATCH';
    }
    return operation == 'update' &&
        (entity == 'dossier' ||
            entity == 'me_producer' ||
            entity == 'producer' ||
            entity == 'plot');
  }

  /// Renvoyer le dernier contenu ne crée rien de plus (modification, statut).
  static bool _replayable(OutboxEntry row) {
    final payload = _decodedPayload(row) ?? const <String, dynamic>{};
    if (_isPartialEdit(row.entity, row.operation, payload)) return true;
    if (row.entity == 'http') {
      final method = '${payload['method'] ?? ''}'.toUpperCase();
      return payload['filePath'] == null && method == 'PUT';
    }
    return row.operation == 'update' || row.operation == 'status';
  }

  static Map<String, dynamic>? _decodedPayload(OutboxEntry row) {
    try {
      final decoded = jsonDecode(row.payloadJson);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  /// [prev] puis [next] ; `null` si elles ne visent pas la même ressource.
  static Map<String, dynamic>? _mergePartialEdit(String entity,
      String operation, Map<String, dynamic> prev, Map<String, dynamic> next) {
    Map<String, dynamic>? mapOf(Object? v) =>
        v is Map ? Map<String, dynamic>.from(v) : null;
    final fields = <String, dynamic>{
      for (final e in prev.entries)
        if (!e.key.startsWith('_')) e.key: e.value,
    };
    if (entity == 'http') {
      final method = '${next['method'] ?? ''}'.toUpperCase();
      final path = '${next['path'] ?? ''}';
      if ('${prev['path'] ?? ''}' != path) return null;
      final body = mapOf(next['body']) ?? <String, dynamic>{};
      if (isDossierDraftPut(method, path)) {
        body['draft'] = mergeDossierEditDrafts(
            draftFromPutBody(prev['body']), draftFromPutBody(body));
        return {...next, 'body': body};
      }
      return {...next, 'body': mergePatchBodies(mapOf(prev['body']), body)};
    }
    if (entity == 'dossier') {
      return {
        ...next,
        'draft': mergeDossierEditDrafts(
            mapOf(prev['draft']), mapOf(next['draft']) ?? {}),
      };
    }
    if (entity == 'me_producer') {
      return {
        ...next,
        'body': mergePatchBodies(
            mapOf(prev['body']), mapOf(next['body']) ?? const {}),
      };
    }
    if (entity == 'plot') {
      return {
        ...fields,
        ...next,
        'body': mergePatchBodies(
            mapOf(prev['body']), mapOf(next['body']) ?? const {}),
      };
    }
    // Fiche producteur : champs modifiés à plat, à côté de clientCode/remoteId.
    return {...fields, ...next};
  }

  /// Envois directs encore en file dont l'identifiant commence par [prefix]
  /// (prix, opérations…), du plus ancien au plus récent.
  Future<List<({String id, Map<String, dynamic> body})>> openHttpWrites(
      String prefix) async {
    final out = <({String id, Map<String, dynamic> body})>[];
    for (final e in await _db.unfinishedOutbox()) {
      if (e.entity != 'http' || !e.clientMutationId.startsWith(prefix)) {
        continue;
      }
      final p = _decodedPayload(e);
      if (p == null) continue;
      out.add((id: e.clientMutationId, body: _bodyMap(p)));
    }
    return out;
  }

  /// Contenu d'une entrée encore à envoyer (après fusion), sinon `null`.
  Future<Map<String, dynamic>?> openPayload(String clientMutationId) async {
    final existing = await _openRow(clientMutationId);
    if (existing == null || !_mergeableStatuses.contains(existing.status)) {
      return null;
    }
    try {
      final decoded = jsonDecode(existing.payloadJson);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  /// L'envoi a été tenté : au prochain essai, relire avant de renvoyer.
  /// On retient aussi les ids déjà sur le serveur, pour ne pas prendre
  /// une ancienne saisie pour celle qui vient de partir.
  Future<void> noteSendAttempted(String clientMutationId) async {
    try {
      final existing = await _db.outboxByMutationId(clientMutationId);
      if (existing == null) return;
      if (existing.status == 'sent' || existing.status == 'skipped') return;
      final payload = jsonDecode(existing.payloadJson) as Map<String, dynamic>;
      payload[_kSendAttempted] = true;
      payload.putIfAbsent(_kPostAttempted, () => false);
      // Relire tant que le POST n'est pas parti. Après un envoi sans liste,
      // une lecture plus tardive ne doit pas devenir la « liste d'avant ».
      if (payload[_kKnownBefore] is! List && payload[_kPostAttempted] != true) {
        await _captureKnownBefore(existing, payload);
      }
      await _writePayload(clientMutationId, payload);
    } catch (e) {
      debugPrint('[ERROR][OutboxService.noteSendAttempted] $e');
    }
  }

  /// Premier envoi possible : liste d'avant lue, ou liste refusée (403/404).
  /// Une panne (réseau, 5xx, 408, 429) laisse l'envoi en attente.
  Future<bool> knownBeforeReady(String clientMutationId) async {
    try {
      final existing = await _db.outboxByMutationId(clientMutationId);
      if (existing == null) return false;
      final payload = jsonDecode(existing.payloadJson) as Map<String, dynamic>;
      return _canPostCreate(payload);
    } catch (e) {
      debugPrint('[ERROR][OutboxService.knownBeforeReady] $e');
      return false;
    }
  }

  bool _canPostCreate(Map<String, dynamic> payload) =>
      payload[_kKnownBefore] is List || payload[_kListSkipRead] == true;

  /// 403 / 404 sur la liste : le premier envoi part quand même.
  bool _listDeniedForCreate(Object e) {
    if (e is! ApiException || e.isRetryable) return false;
    return e.status == 403 ||
        e.status == 404 ||
        e.code == 'FORBIDDEN' ||
        e.code == 'NOT_FOUND';
  }

  /// Le POST est parti : un prochain essai relit avant de renvoyer.
  Future<void> notePostAttempted(String clientMutationId) async {
    try {
      final existing = await _db.outboxByMutationId(clientMutationId);
      if (existing == null) return;
      if (existing.status == 'sent' || existing.status == 'skipped') return;
      final payload = jsonDecode(existing.payloadJson) as Map<String, dynamic>;
      if (payload[_kPostAttempted] == true) return;
      payload[_kPostAttempted] = true;
      await _writePayload(clientMutationId, payload);
    } catch (e) {
      debugPrint('[ERROR][OutboxService.notePostAttempted] $e');
    }
  }

  /// Envoi direct raté (panne) : relancer la file sans redémarrer l'app.
  void retryAfterPanne() => scheduleRetrySoon();

  Future<void> _captureKnownBefore(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    if (!_isLostCreate(entry)) return;
    try {
      payload[_kKnownBefore] = await _remoteIdsFor(entry.entity, payload);
      payload.remove(_kKnownBeforeUnknown);
      payload.remove(_kListSkipRead);
    } catch (e) {
      payload[_kKnownBeforeUnknown] = true;
      if (_listDeniedForCreate(e)) {
        payload[_kListSkipRead] = true;
      } else {
        payload.remove(_kListSkipRead);
      }
      debugPrint('[Outbox] liste avant envoi illisible : $e');
    }
  }

  /// Ids déjà présents avant le premier envoi, ou `null` si la liste n'a pas été lue.
  Future<List<String>?> knownBeforeIds(String clientMutationId) async {
    try {
      final existing = await _db.outboxByMutationId(clientMutationId);
      if (existing == null) return null;
      final payload = jsonDecode(existing.payloadJson) as Map<String, dynamic>;
      return _knownBeforeOf(payload);
    } catch (e) {
      debugPrint('[ERROR][OutboxService.knownBeforeIds] $e');
      return null;
    }
  }

  /// `null` : la liste d'avant le premier envoi n'a pas pu être lue.
  List<String>? _knownBeforeOf(Map<String, dynamic> payload) {
    if (payload[_kKnownBeforeUnknown] == true) return null;
    final raw = payload[_kKnownBefore];
    if (raw is List) return [for (final x in raw) '$x'];
    return null;
  }

  /// Lit toutes les pages. Une page incomplète ne doit pas conclure « absent ».
  Future<List<Map<String, dynamic>>> _pagedRows(String path,
      {Map<String, dynamic>? extra}) async {
    final all = <Map<String, dynamic>>[];
    const limit = 100;
    for (var page = 1; page <= 50; page++) {
      final data = await _client.get(path, query: {
        ...?extra,
        'page': page,
        'limit': limit,
      });
      if (data is List) return _asItems(data);
      final batch = _asItems(data);
      all.addAll(batch);
      var more = false;
      if (data is Map) {
        final pages = (data['pages'] as num?)?.toInt();
        final total = (data['total'] as num?)?.toInt();
        if (pages != null) {
          more = page < pages;
        } else if (total != null) {
          more = all.length < total;
        } else {
          more = batch.length >= limit;
        }
      }
      if (!more) return all;
    }
    throw StateError('WAIT: Liste serveur incomplète');
  }

  Future<List<String>> _remoteIdsFor(
      String entity, Map<String, dynamic> payload) async {
    if (entity == 'http') {
      final kind = httpCreateKind(
          '${payload['method'] ?? ''}', '${payload['path'] ?? ''}');
      if (kind == null) return const [];
      final body = _bodyMap(payload);
      return [
        for (final row in await _pagedRows(_httpListPath(kind),
            extra: _httpListQuery(kind, body)))
          if ('${row['id'] ?? ''}'.isNotEmpty) '${row['id']}',
      ];
    }
    if (entity == 'me_expense' || entity == 'me_sale') {
      final path = entity == 'me_sale' ? '/me/sales' : '/me/expenses';
      return [
        for (final row in await _pagedRows(path))
          if ('${row['id'] ?? ''}'.isNotEmpty) '${row['id']}',
      ];
    }
    if (entity == 'me_campaign') {
      return [
        for (final row in await _pagedRows('/me/campaigns'))
          if ('${row['id'] ?? ''}'.isNotEmpty) '${row['id']}',
      ];
    }
    if (entity == 'me_plan') {
      return [
        for (final row in await _pagedRows('/me/plans'))
          if ('${row['id'] ?? ''}'.isNotEmpty) '${row['id']}',
      ];
    }
    if (entity == 'plot') {
      final ownerClientId = payload['ownerClientId'] as String?;
      var ownerRemoteId = payload['ownerRemoteId'] as String?;
      if ((ownerRemoteId == null || ownerRemoteId.isEmpty) &&
          ownerClientId != null &&
          Get.isRegistered<SessionService>()) {
        ownerRemoteId = Get.find<SessionService>()
            .producers
            .firstWhereOrNull((p) => p.code == ownerClientId)
            ?.remoteId;
      }
      final remote = ownerClientId == 'MOI'
          ? _asItems(await _client.get('/me/plots'))
          : (ownerRemoteId != null && ownerRemoteId.isNotEmpty)
              ? await _pagedRows('/plots', extra: {
                  'producerId': ownerRemoteId,
                })
              : const <Map<String, dynamic>>[];
      return [
        for (final row in remote)
          if ('${row['id'] ?? ''}'.isNotEmpty) '${row['id']}',
      ];
    }
    if (entity == 'dossier' || entity == 'producer') {
      return [
        for (final row in await _pagedRows('/dossiers'))
          if ('${row['id'] ?? ''}'.isNotEmpty) '${row['id']}',
      ];
    }
    return const [];
  }

  /// Marque `sent` dès qu'un appel direct a réussi (évite le rejeu au flush).
  Future<void> markSent(String clientMutationId) async {
    try {
      bool match(OutboxEntry e) =>
          e.clientMutationId == clientMutationId ||
          e.clientMutationId.startsWith('$clientMutationId-');
      final rows = await _db.unfinishedOutbox();
      for (final e in rows) {
        if (match(e)) {
          if (e.entity == 'producer' && e.operation == 'create') {
            await _scrubProducerSecrets(e);
          }
          await _scrubSentCni(e);
          await _db.markOutbox(e.id, status: 'sent', clearNextAttempt: true);
        }
      }
      await _afterWrite();
    } catch (e) {
      debugPrint('[ERROR][OutboxService.markSent] $e');
    }
  }

  /// Une vente refusée puis corrigée sort de « Refusé » sans revenir dans
  /// « Déjà envoyé » (sinon la correction y apparaît deux fois).
  Future<void> markReplaced(String clientMutationId) async {
    try {
      bool match(OutboxEntry e) =>
          e.clientMutationId == clientMutationId ||
          e.clientMutationId.startsWith('$clientMutationId-');
      final rows = await _db.unfinishedOutbox();
      for (final e in rows) {
        if (match(e)) {
          await _db.markOutbox(e.id,
              status: 'replaced', clearNextAttempt: true);
        }
      }
      final refused = await _db.recentRefusedOutbox(limit: 200);
      for (final e in refused) {
        if (match(e)) {
          await _db.markOutbox(e.id,
              status: 'replaced', clearNextAttempt: true);
        }
      }
      final sent = await _db.recentSentOutbox(limit: 200);
      for (final e in sent) {
        if (match(e)) {
          await _db.markOutbox(e.id,
              status: 'replaced', clearNextAttempt: true);
        }
      }
      await _afterWrite();
    } catch (e) {
      debugPrint('[ERROR][OutboxService.markReplaced] $e');
    }
  }

  /// Note l'id serveur tout de suite, sans effacer les marques d'envoi.
  Future<void> rememberProducerDossier(
    String clientMutationId,
    String dossierId, {
    Map<String, dynamic> extra = const {},
  }) async {
    final existing = await _db.outboxByMutationId(clientMutationId);
    if (existing == null) return;
    if (existing.status == 'sent' || existing.status == 'skipped') return;
    final payload = jsonDecode(existing.payloadJson) as Map<String, dynamic>;
    payload['dossierId'] = dossierId;
    payload.addAll(extra);
    await _writePayload(clientMutationId, payload);
  }

  /// Réécrit le contenu d'une entrée encore ouverte (ex. dossierId après POST).
  /// Les marques internes (`_…`) absentes de [payload] sont gardées : « POST
  /// tenté », liste d'avant, id déjà créé. Pendant un envoi en cours, la
  /// saisie est notée pour que l'envoi ne marque pas l'ancien contenu envoyé.
  Future<void> updatePayload(
      String clientMutationId, Map<String, dynamic> payload) async {
    final existing = await _db.outboxByMutationId(clientMutationId);
    if (existing == null) return;
    if (existing.status == 'sent' || existing.status == 'skipped') return;
    final decoded = jsonDecode(existing.payloadJson);
    final merged = <String, dynamic>{
      if (decoded is Map)
        for (final e in decoded.entries)
          if ('${e.key}'.startsWith('_') && !payload.containsKey(e.key))
            '${e.key}': e.value,
      ...payload,
    };
    if (_sendLocks.containsKey(outboxBaseId(clientMutationId))) {
      _noteEdit(clientMutationId);
    }
    await _writePayload(clientMutationId, merged);
  }

  /// Remplace tout le contenu, marques internes comprises.
  Future<void> _writePayload(
      String clientMutationId, Map<String, dynamic> payload) async {
    final existing = await _db.outboxByMutationId(clientMutationId);
    if (existing == null) return;
    // `skipped` : anciennes lignes, encore lues pour ne pas les réécrire.
    if (existing.status == 'sent' || existing.status == 'skipped') return;
    await _db.updateOutboxPayload(existing.id,
        jsonEncode(_tagged(payload, accountId: existing.accountId)));
    await _afterWrite();
  }

  /// Modifie une création encore en file (saisie locale corrigée), après
  /// l'envoi éventuellement en cours pour la même entrée.
  /// `false` : la création est déjà partie (envoyée, ou POST tenté sans
  /// réponse) ; l'appelant envoie alors une modification séparée, pour que la
  /// relecture retrouve bien ce qui a été envoyé.
  Future<bool> editQueuedCreate(
      String clientMutationId, Map<String, dynamic> payload) {
    return _serial(clientMutationId, () async {
      final row = await _openRow(clientMutationId);
      if (row == null) return false;
      final decoded = jsonDecode(row.payloadJson);
      if (decoded is Map && decoded[_kPostAttempted] == true) return false;
      await updatePayload(row.clientMutationId, payload);
      _noteEdit(clientMutationId);
      return true;
    });
  }

  /// Création envoyée directement par l'écran, sous le verrou de l'entrée :
  /// la file ne l'envoie pas en même temps. « POST tenté » est noté avant
  /// l'appel : une réponse perdue fait relire la liste avant tout renvoi.
  /// [requireList] : sans liste d'avant lisible, rien ne part et la file
  /// reprendra. `null` sans appel si la création n'est plus en file (déjà
  /// envoyée par la file) ou ne peut pas partir maintenant.
  /// [post] ne doit pas rappeler [sendOpen], [dispatchNow] ni
  /// [editQueuedCreate] pour la même entrée.
  Future<T?> sendCreateDirect<T>(
      String clientMutationId, Future<T> Function() post,
      {bool requireList = true}) {
    return _serial(clientMutationId, () async {
      final row = await _openRow(clientMutationId);
      if (row == null) return null;
      final decoded = jsonDecode(row.payloadJson);
      // Déjà tenté sans réponse : seule la file relit la liste puis décide.
      if (decoded is Map && decoded[_kPostAttempted] == true) {
        scheduleRetrySoon();
        return null;
      }
      await noteSendAttempted(row.clientMutationId);
      if (requireList && !await knownBeforeReady(row.clientMutationId)) {
        retryAfterPanne();
        return null;
      }
      await notePostAttempted(row.clientMutationId);
      try {
        return await _client.asCreation(row.clientMutationId, post);
      } on ApiException catch (e) {
        // Refus net du serveur : rien n'a été créé, un nouvel essai peut
        // repartir sans relecture.
        if (!e.isRetryable && !_looksAlreadyReceived(e)) {
          final fresh = await _db.outboxByMutationId(row.clientMutationId);
          if (fresh != null) {
            final p = jsonDecode(fresh.payloadJson) as Map<String, dynamic>;
            p[_kPostAttempted] = false;
            await _writePayload(row.clientMutationId, p);
          }
        }
        rethrow;
      }
    });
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
  Future<String> persistCniPhoto(String tempPath, {required String side}) =>
      persistLocalPhoto(tempPath, side: side);

  /// Envoie les entrées en attente. Renvoie le nombre envoyées avec succès.
  Future<int> flush() async {
    if (_closed) return 0;
    if (flushing.value) return 0;
    if (Get.isRegistered<NetworkService>() &&
        !Get.find<NetworkService>().online.value) {
      return 0;
    }
    if (!_client.hasRemoteJwt) return 0;

    flushing.value = true;
    lastError.value = null;
    var ok = 0;
    var refusedN = 0;
    DateTime? soonestRetry;
    try {
      await _db.repairMisattributedTechnicianOutbox();
      ok += await _repairAlreadyReceived();
      ok += await _repairClosedDossiers();
      final producerSession = _producerSession;
      final account = producerSession ? _accountId : '';
      final pending = <OutboxEntry>[];
      for (final e in await _db.pendingOutbox()) {
        // Contenu illisible : clé perdue, à refaire. Si la clé n'a pas pu être
        // lue cette fois, la saisie attend le prochain lancement.
        if (e.payloadJson.isEmpty) {
          if (LocalCipher.ready) {
            await _db.markOutbox(e.id,
                status: 'dead', error: 'UNREADABLE', clearNextAttempt: true);
          }
          continue;
        }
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
      for (final listed in pending) {
        if (_heldByScreen.contains(listed.clientMutationId)) {
          continue;
        }
        // Un envoi de l'écran sur la même entrée passe d'abord ; on relit
        // ensuite la ligne (contenu fusionné, ou déjà envoyée).
        final release = await _acquire(listed.clientMutationId);
        try {
          final entry = await _db.outboxByMutationId(listed.clientMutationId);
          if (entry == null ||
              (entry.status != 'pending' && entry.status != 'error')) {
            continue;
          }
          if (entry.nextAttemptAt != null &&
              entry.nextAttemptAt!.isAfter(now)) {
            soonestRetry = _earlier(soonestRetry, entry.nextAttemptAt);
            continue;
          }
          final revision = _revisionOf(entry.clientMutationId);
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
            if (entry.entity == 'producer' && entry.operation == 'create') {
              final fresh =
                  await _db.outboxByMutationId(entry.clientMutationId) ?? entry;
              await _scrubProducerSecrets(fresh);
            }
            if (await _finishSent(entry, revision,
                attempts: attempts, refresh: false)) {
              ok++;
            }
          } catch (e) {
            debugPrint('[ERROR][OutboxService.flush] $e');
            if (await _reconcileAlreadyReceived(entry, e)) {
              await _scrubSentCni(
                  await _db.outboxByMutationId(entry.clientMutationId) ??
                      entry);
              await _db.markOutbox(entry.id,
                  status: 'sent', attempts: attempts, clearNextAttempt: true);
              ok++;
              continue;
            }
            if (await _dropSubmittedDossierPhoto(entry, e)) {
              ok++;
              continue;
            }
            if (await _dropRefusedCampaign(entry, e)) {
              lastError.value = Get.isRegistered<ProducerSpace>() &&
                      Get.find<ProducerSpace>().planNeedsPeriodNotice.value !=
                          null
                  ? 'prod.campaigns.planKeptAfterRefuse'.tr
                  : 'prod.campaigns.nameRefused'.tr;
              continue;
            }
            if (await _dropRefusedExpense(entry, e)) {
              lastError.value = Get.isRegistered<ProducerSpace>()
                  ? (Get.find<ProducerSpace>().lastExpenseRefusal.value ??
                      'prod.money.expenseRefused'.tr)
                  : 'prod.money.expenseRefused'.tr;
              continue;
            }
            if (await _dropRefusedSale(entry, e)) {
              lastError.value = Get.isRegistered<ProducerSpace>()
                  ? (Get.find<ProducerSpace>()
                          .lastSaleRefusalNotice
                          .value
                          ?.reason ??
                      'prod.money.saleRefused'.tr)
                  : 'prod.money.saleRefused'.tr;
              continue;
            }
            if (alreadyApplied(entry, e)) {
              if (await _finishSent(entry, revision,
                  attempts: attempts, refresh: false)) {
                ok++;
              }
              continue;
            }
            final msg = _readableFlushError(entry, e);
            final missingRoute = !(e is ApiException && _targetGone(e)) &&
                (OutboxRetry.isMissingWriteRoute(entry.entity, msg) ||
                    (e is ApiException &&
                        (e.code == 'NOT_FOUND' || e.status == 404) &&
                        OutboxRetry.isMissingWriteRoute(
                            entry.entity, e.toString())));
            if (!missingRoute &&
                e is ApiException &&
                isRefusal(e) &&
                refusableInQueue(entry) &&
                !(_looksAlreadyReceived(e) && _isLostCreate(entry))) {
              await _dropRefused(entry, revision, e,
                  keep: true, refresh: false);
              await _restoreAfterRefusal(entry);
              refusedN++;
              lastError.value = e.userMessage;
              queueRefusal.value = OutboxRefusal(entry.entity, entry.operation,
                  _decodedPayload(entry) ?? const {}, e.userMessage);
              continue;
            }
            final transient = missingRoute ||
                OutboxRetry.isTransient(msg) ||
                (e is ApiException && e.isRetryable);
            final nextAttempts = attempts + 1;
            if (!transient && nextAttempts >= maxAttempts) {
              await _db.markOutbox(entry.id,
                  status: 'dead',
                  error: 'attempt=$nextAttempts|$msg',
                  attempts: nextAttempts,
                  clearNextAttempt: true);
            } else {
              final wait = OutboxRetry.delayFor(nextAttempts);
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
        } finally {
          release();
        }
      }
    } finally {
      flushing.value = false;
      await refreshCounts();
      if (!_closed && Get.isRegistered<SessionService>()) {
        await Get.find<SessionService>().refreshPendingFromOutbox();
      }
      if (!_closed && Get.isRegistered<ProducerSpace>()) {
        final space = Get.find<ProducerSpace>();
        await space.absorbReconciledIds();
        if (ok > 0 || refusedN > 0 || space.error.value != null) {
          unawaited(space.load());
        }
      }
      if (!_closed) {
        soonestRetry ??= await _soonestDueRetry();
        _scheduleRetry(soonestRetry);
      }
    }
    return ok;
  }

  /// Au boot / retour réseau : les 409 déjà classés `dead` sont rapprochés
  /// s’ils correspondent à une création déjà sur le serveur.
  Future<int> _repairAlreadyReceived() async {
    var n = 0;
    for (final entry in await _db.unfinishedOutbox()) {
      if (entry.status != 'dead' && entry.status != 'error') continue;
      if (!await _db.outboxSendableBy(
        entry: entry,
        producerSession: _producerSession,
        accountId: _producerSession ? _accountId : '',
      )) {
        continue;
      }
      final err = entry.lastError ?? '';
      if (!_looksAlreadyReceived(err)) continue;
      try {
        if (await _reconcileAlreadyReceived(entry, err)) {
          await _db.markOutbox(entry.id,
              status: 'sent', clearNextAttempt: true);
          n++;
        } else {
          await _db.markOutbox(entry.id,
              status: entry.status,
              error: _readableFlushError(entry, err),
              attempts: entry.attempts);
        }
      } catch (e) {
        debugPrint('[ERROR][OutboxService.repairAlreadyReceived] $e');
      }
    }
    return n;
  }

  /// Période refusée par le serveur : on la retire de l'écran et de la file.
  Future<bool> _dropRefusedCampaign(OutboxEntry entry, Object e) async {
    if (entry.entity != 'me_campaign' || entry.operation != 'create') {
      return false;
    }
    if (e is! ApiException || e.isRetryable) return false;
    final refused = e.status == 400 ||
        e.status == 409 ||
        e.status == 422 ||
        e.code == 'VALIDATION' ||
        e.code == 'VALIDATION_ERROR' ||
        e.code == 'CAMPAIGN_EXISTS' ||
        e.code == 'BAD_REQUEST';
    if (!refused) return false;
    try {
      final payload = jsonDecode(entry.payloadJson) as Map<String, dynamic>;
      final localId = payload['localId'] as String?;
      if (localId == null || localId.isEmpty) return false;
      if (Get.isRegistered<ProducerSpace>()) {
        await Get.find<ProducerSpace>().dropRejectedCampaign(localId);
      } else {
        await _db.cancelPendingCampaign(localId);
      }
      return true;
    } catch (err) {
      debugPrint('[ERROR][OutboxService.dropRefusedCampaign] $err');
      return false;
    }
  }

  /// Vente refusée (erreur métier) : visible comme refusée, hors recettes.
  Future<bool> _dropRefusedSale(OutboxEntry entry, Object e) async {
    if (entry.entity != 'me_sale' || entry.operation != 'create') {
      return false;
    }
    if (e is! ApiException || e.isRetryable) return false;
    if (e.code == 'NOT_FOUND' || e.status == 404) return false;
    if (e.status == 401 || e.status == 403) return false;
    try {
      final payload = jsonDecode(entry.payloadJson) as Map<String, dynamic>;
      final localId = payload['localId'] as String?;
      if (localId == null || localId.isEmpty) return false;
      if (Get.isRegistered<ProducerSpace>()) {
        await Get.find<ProducerSpace>()
            .dropRejectedSale(localId, reason: e.userMessage);
      }
      await _markLocalRefused(localId, e.userMessage);
      return true;
    } catch (err) {
      debugPrint('[ERROR][OutboxService.dropRefusedSale] $err');
      return false;
    }
  }

  Future<void> _markLocalRefused(String localId, String reason) async {
    final rows = await _db.unfinishedOutbox();
    for (final e in rows) {
      if (e.clientMutationId == localId ||
          e.clientMutationId.startsWith('$localId-')) {
        await _db.markOutbox(e.id,
            status: 'refused', error: reason, clearNextAttempt: true);
      }
    }
    await _afterWrite();
  }

  /// Marque un refus métier, distinct d'un envoi réussi.
  Future<void> markRefused(String clientMutationId, String reason) =>
      _markLocalRefused(clientMutationId, reason);

  /// Remet les envois bloqués en file, puis tente un nouvel envoi.
  Future<int> retryBlocked() async {
    final rows = await _db.unfinishedOutbox();
    var n = 0;
    for (final e in rows) {
      if (e.status != 'dead' && e.status != 'error') continue;
      await _db.markOutbox(e.id,
          status: 'pending', attempts: 0, clearNextAttempt: true);
      n++;
    }
    await refreshCounts();
    if (n > 0) {
      // Un flush lancé au retour réseau peut avoir lu la file avant ce reset.
      while (flushing.value && !_closed) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await flush();
    }
    return n;
  }

  /// Charge refusée (erreur métier) : retirée des totaux, pas de second envoi.
  Future<bool> _dropRefusedExpense(OutboxEntry entry, Object e) async {
    if (entry.entity != 'me_expense' || entry.operation != 'create') {
      return false;
    }
    if (e is! ApiException || e.isRetryable) return false;
    if (e.code == 'NOT_FOUND' || e.status == 404) return false;
    if (e.status == 401 || e.status == 403) return false;
    try {
      final payload = jsonDecode(entry.payloadJson) as Map<String, dynamic>;
      final localId = payload['localId'] as String?;
      if (localId == null || localId.isEmpty) return false;
      if (Get.isRegistered<ProducerSpace>()) {
        await Get.find<ProducerSpace>()
            .dropRejectedExpense(localId, reason: e.userMessage);
      }
      await _markLocalRefused(localId, e.userMessage);
      return true;
    } catch (err) {
      debugPrint('[ERROR][OutboxService.dropRefusedExpense] $err');
      return false;
    }
  }

  bool _looksAlreadyReceived(Object e) {
    if (e is ApiException) {
      if (e.isRetryable) return false;
      return e.status == 409 ||
          e.code == 'CAMPAIGN_EXISTS' ||
          e.code == 'PLAN_EXISTS' ||
          e.code.endsWith('_EXISTS') ||
          e.code == 'CONFLICT';
    }
    final raw = e.toString();
    final m = raw.toUpperCase();
    return m.contains('CAMPAIGN_EXISTS') ||
        m.contains('PLAN_EXISTS') ||
        m.contains(' 409') ||
        m.contains('(409');
  }

  String _readableFlushError(OutboxEntry entry, Object e) {
    if (_looksAlreadyReceived(e)) {
      if (entry.entity == 'producer' || entry.entity == 'dossier') {
        return 'DOSSIER_ASK_COOP';
      }
      return 'UNSURE_ALREADY_EXISTS';
    }
    if (e is ApiException) {
      final msg = e.userMessage.trim();
      if (msg.isNotEmpty) return msg;
    }
    final raw = e.toString();
    if (raw.contains('WAIT:')) {
      return raw.replaceFirst(RegExp(r'^(Bad state:\s*)+'), '');
    }
    return raw
        .replaceFirst(RegExp(r'^(Bad state:\s*)+'), '')
        .replaceFirst('PHOTO: ', 'PHOTO: ');
  }

  Future<bool> _reconcileAlreadyReceived(OutboxEntry entry, Object e) async {
    if (!_looksAlreadyReceived(e)) return false;
    final payload = jsonDecode(entry.payloadJson) as Map<String, dynamic>;
    payload.remove(_kTenant);
    payload.remove(_kAccount);
    try {
      if (entry.entity == 'me_campaign' && entry.operation == 'create') {
        return await _reconcileCampaign(payload, e);
      }
      if (entry.entity == 'me_plan' && entry.operation == 'create') {
        return await _reconcilePlan(payload, e);
      }
      if (entry.entity == 'plot' && entry.operation == 'create') {
        return await _reconcilePlot(payload, e);
      }
      if ((entry.entity == 'me_expense' || entry.entity == 'me_sale') &&
          entry.operation == 'create') {
        return await _reconcileMeMoney(entry.entity, payload, e);
      }
      if (entry.entity == 'dossier' && entry.operation == 'create') {
        return await _reconcileDossier(payload, e);
      }
    } catch (err) {
      debugPrint('[ERROR][OutboxService.reconcile] $err');
    }
    return false;
  }

  List<Map<String, dynamic>> _asItems(dynamic data) {
    if (data is List) {
      return [
        for (final e in data)
          if (e is Map) Map<String, dynamic>.from(e),
      ];
    }
    if (data is Map && data['items'] is List) {
      return [
        for (final e in data['items'] as List)
          if (e is Map) Map<String, dynamic>.from(e),
      ];
    }
    return const [];
  }

  String _day(Object? raw) {
    final s = '$raw';
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  String? _idFromConflict(Object e) {
    if (e is! ApiException) return null;
    final d = e.details;
    if (d is Map) {
      final id = d['id'] ?? d['planId'] ?? d['campaignId'] ?? d['existingId'];
      if (id != null && '$id'.isNotEmpty) return '$id';
    }
    return null;
  }

  Future<bool> _reconcileCampaign(
      Map<String, dynamic> payload, Object e) async {
    final body = payload['body'] is Map
        ? Map<String, dynamic>.from(payload['body'] as Map)
        : payload;
    final name = '${body['name'] ?? ''}'.trim().toLowerCase();
    final start = _day(body['startDate']);
    final end = _day(body['endDate']);
    if (name.isEmpty || start.isEmpty || end.isEmpty) return false;
    final hinted = _idFromConflict(e);
    final remote = await _pagedRows('/me/campaigns');
    final matches = [
      for (final c in remote)
        if ('${c['name'] ?? ''}'.trim().toLowerCase() == name &&
            _day(c['startDate']) == start &&
            _day(c['endDate']) == end)
          c
    ];
    Map<String, dynamic>? hit;
    if (hinted != null) {
      hit = matches.cast<Map<String, dynamic>?>().firstWhere(
            (c) => '${c?['id']}' == hinted,
            orElse: () => matches.length == 1 ? matches.first : null,
          );
      hit ??= remote.cast<Map<String, dynamic>?>().firstWhere(
            (c) => '${c?['id']}' == hinted,
            orElse: () => null,
          );
    } else if (matches.length == 1) {
      hit = matches.first;
    }
    if (hit == null) return false;
    final id = '${hit['id'] ?? ''}';
    final localId = payload['localId'] as String?;
    if (id.isEmpty || localId == null) return false;
    if (Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcileLocalId(localId, id);
    }
    return true;
  }

  Future<bool> _reconcilePlan(Map<String, dynamic> payload, Object e) async {
    final body = payload['body'] is Map
        ? Map<String, dynamic>.from(payload['body'] as Map)
        : payload;
    final hinted = _idFromConflict(e);
    final remote = await _pagedRows('/me/plans');
    Map<String, dynamic>? hit;
    if (hinted != null) {
      for (final p in remote) {
        if ('${p['id']}' == hinted) hit = p;
      }
    }
    if (hit == null) {
      final campaignId = '${body['campaignId'] ?? ''}';
      final campaign = '${body['campaign'] ?? ''}';
      final matches = [
        for (final p in remote)
          if ((campaignId.isNotEmpty && '${p['campaignId']}' == campaignId) ||
              (campaign.isNotEmpty && '${p['campaign']}' == campaign))
            p
      ];
      if (matches.length == 1) hit = matches.first;
    }
    if (hit == null) return false;
    final id = '${hit['id'] ?? ''}';
    final localId = payload['id'] as String? ?? payload['localId'] as String?;
    if (id.isEmpty || localId == null) return false;
    final localLines = _planLinesOf(body['lines']);
    final remoteLines = _planLinesOf(hit['lines']);
    if (!_planLinesCovered(localLines, remoteLines)) {
      // Le plan existait déjà avec d'autres cultures : on ajoute celles
      // du producteur, on ne les efface pas.
      final merged = _mergePlanLines(remoteLines, localLines);
      await _client.patch('/me/plans/$id', body: {
        'lines': merged,
        if ('${body['notes'] ?? ''}'.trim().isNotEmpty) 'notes': body['notes'],
      });
      hit = {
        ...hit,
        'lines': merged,
      };
    }
    if (Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcileLocalId(localId, id);
    }
    if (Get.isRegistered<ProducerSpace>()) {
      final space = Get.find<ProducerSpace>();
      final i = space.plans.indexWhere((p) => p.id == localId || p.id == id);
      final mergedPlan = Plan.fromJson({
        ...hit,
        'id': id,
        'campaign': body['campaign'] ?? hit['campaign'],
        if ('${body['campaignId'] ?? ''}'.isNotEmpty)
          'campaignId': body['campaignId'],
      });
      if (i >= 0) {
        space.plans[i] = mergedPlan;
      } else {
        space.plans.insert(0, mergedPlan);
      }
      space.plans.removeWhere((p) => p.id == localId && p.id != id);
    }
    return true;
  }

  List<Map<String, dynamic>> _planLinesOf(Object? raw) => [
        for (final e in (raw is List ? raw : const []))
          if (e is Map) Map<String, dynamic>.from(e),
      ];

  String _planLineKey(Map<String, dynamic> line) =>
      '${'${line['crop'] ?? line['name'] ?? ''}'.trim().toLowerCase()}|'
      '${'${line['plotId'] ?? line['plotCode'] ?? line['plotKey'] ?? ''}'.trim()}';

  bool _planLinesCovered(
      List<Map<String, dynamic>> local, List<Map<String, dynamic>> remote) {
    if (local.isEmpty) return true;
    final remoteKeys = {for (final l in remote) _planLineKey(l)};
    return local.every((l) => remoteKeys.contains(_planLineKey(l)));
  }

  List<Map<String, dynamic>> _mergePlanLines(
    List<Map<String, dynamic>> remote,
    List<Map<String, dynamic>> local,
  ) {
    final out = [...remote];
    final keys = {for (final l in out) _planLineKey(l)};
    for (final line in local) {
      final key = _planLineKey(line);
      if (keys.add(key)) out.add(line);
    }
    return out;
  }

  Future<bool> _reconcilePlot(Map<String, dynamic> payload, Object e) async {
    final hinted = _idFromConflict(e);
    final clientId = payload['clientId'] as String? ??
        payload['clientMutationId'] as String?;
    if (hinted == null || hinted.isEmpty || clientId == null) return false;
    if (Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcilePlotCreate(
        clientId: clientId,
        remoteId: hinted,
        accountId: '${payload['_plotAccount'] ?? ''}',
      );
    }
    return true;
  }

  Future<bool> _reconcileMeMoney(
      String entity, Map<String, dynamic> payload, Object e) async {
    final localId = payload['localId'] as String?;
    if (localId == null) return false;
    final hinted = _idFromConflict(e);
    if (hinted != null && hinted.isNotEmpty) {
      if (Get.isRegistered<SessionService>()) {
        Get.find<SessionService>().reconcileLocalId(localId, hinted);
      }
      return true;
    }
    final body = payload['body'] is Map
        ? Map<String, dynamic>.from(payload['body'] as Map)
        : payload;
    final path = entity == 'me_sale' ? '/me/sales' : '/me/expenses';
    final remote = await _pagedRows(path);
    final before = _knownBeforeOf(payload);
    final claimed = _claimedMoneyIds(localId);
    final matches = [
      for (final row in remote)
        if (_sameMoney(entity, body, row) &&
            _isCandidateRemote('${row['id'] ?? ''}', before, claimed))
          row
    ];
    if (before == null || matches.length != 1) return false;
    final id = '${matches.first['id'] ?? ''}';
    if (id.isEmpty) return false;
    if (Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcileLocalId(localId, id);
    }
    return true;
  }

  bool _sameMoney(
      String entity, Map<String, dynamic> local, Map<String, dynamic> remote) {
    if (entity == 'me_sale') {
      String n(dynamic v) {
        if (v == null) return '';
        if (v is num) return '${v.round()}';
        final s = '$v'.trim();
        final parsed = num.tryParse(s);
        return parsed == null ? s : '${parsed.round()}';
      }

      num? qty(dynamic v) {
        if (v == null) return null;
        if (v is num) return v;
        return num.tryParse('$v'.trim().replaceAll(',', '.'));
      }

      String t(dynamic v) => '${v ?? ''}'.trim();
      bool sameField(String key, {bool numeric = false}) {
        if (!remote.containsKey(key) || remote[key] == null) return true;
        if (numeric) return n(local[key]) == n(remote[key]);
        return t(local[key]) == t(remote[key]);
      }

      return t(local['crop']) == t(remote['crop']) &&
          t(local['saleDate']).startsWith(_day(remote['saleDate'])) &&
          qty(local['quantityKg']) == qty(remote['quantityKg']) &&
          qty(local['quantityKg']) != null &&
          n(local['pricePerKgFcfa']) == n(remote['pricePerKgFcfa']) &&
          sameField('paidFcfa', numeric: true) &&
          sameField('buyer') &&
          sameField('channel') &&
          sameField('campaign');
    }
    return '${local['label'] ?? ''}' == '${remote['label'] ?? ''}' &&
        '${local['amountFcfa'] ?? ''}' == '${remote['amountFcfa'] ?? ''}' &&
        _day(local['expenseDate']) == _day(remote['expenseDate']) &&
        '${local['crop'] ?? ''}' == '${remote['crop'] ?? ''}' &&
        '${local['category'] ?? ''}' == '${remote['category'] ?? ''}';
  }

  Future<bool> _reconcileDossier(Map<String, dynamic> payload, Object e) async {
    final hinted = _idFromConflict(e);
    if (hinted == null || hinted.isEmpty) return false;
    final localId = payload['localId'] as String?;
    if (localId != null && Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcileLocalId(localId, hinted);
    }
    payload['dossierId'] = hinted;
    return true;
  }

  static const _lostCreateEntities = {
    'me_expense',
    'me_sale',
    'me_campaign',
    'me_plan',
    'plot',
    'dossier',
    'producer',
  };

  /// Avant un renvoi : relire la liste. Une correspondance unique évite le doublon.
  Future<_LostLookup> _lookupLostCreate(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    if (entry.entity == 'me_expense' || entry.entity == 'me_sale') {
      return _lookupLostMoney(entry.entity, payload);
    }
    if (entry.entity == 'me_campaign') {
      return _lookupLostCampaign(payload);
    }
    if (entry.entity == 'me_plan') {
      return _lookupLostPlan(payload);
    }
    if (entry.entity == 'plot') {
      return _lookupLostPlot(payload, entry.clientMutationId);
    }
    if (entry.entity == 'dossier' || entry.entity == 'producer') {
      return _lookupLostDossier(entry, payload);
    }
    if (entry.entity == 'http') return _lookupLostHttp(entry, payload);
    return _LostLookup.absent;
  }

  /// Création qu'une réponse perdue pourrait doubler au renvoi.
  static bool _isLostCreate(OutboxEntry e) {
    if (e.operation == 'create' && _lostCreateEntities.contains(e.entity)) {
      return true;
    }
    if (e.entity != 'http') return false;
    final p = _decodedPayload(e) ?? const <String, dynamic>{};
    return httpCreateKind('${p['method'] ?? ''}', '${p['path'] ?? ''}') != null;
  }

  /// Créations de l'espace technicien passées par la file « http ».
  static String? httpCreateKind(String method, String path) {
    if (method.toUpperCase() != 'POST') return null;
    return switch (path) {
      '/commercial/prices' => 'price',
      '/agronomy/operations' => 'operation',
      '/agronomy/campaigns' => 'campaign',
      '/agronomy/plans' => 'plan',
      _ => null,
    };
  }

  static String _httpListPath(String kind) => switch (kind) {
        'price' => '/commercial/prices',
        'operation' => '/agronomy/operations',
        'campaign' => '/agronomy/campaigns',
        _ => '/agronomy/plans',
      };

  /// Liste restreinte (même filtre avant l'envoi et à la relecture).
  static Map<String, String>? _httpListQuery(
      String kind, Map<String, dynamic> body) {
    String s(String k) => '${body[k] ?? ''}'.trim();
    final q = <String, String>{};
    switch (kind) {
      case 'price':
        if (s('product').isNotEmpty) q['product'] = s('product');
        final day = s('observedAt').length >= 10
            ? s('observedAt').substring(0, 10)
            : '';
        if (day.isNotEmpty) {
          q['fromDate'] = day;
          q['toDate'] = day;
        }
      case 'operation':
        if (s('planId').isNotEmpty) q['planId'] = s('planId');
        if (s('kind').isNotEmpty) q['kind'] = s('kind');
      case 'plan' || 'campaign':
        if (s('producerId').isNotEmpty) q['producerId'] = s('producerId');
    }
    return q.isEmpty ? null : q;
  }

  static Map<String, dynamic> _bodyMap(Map<String, dynamic> payload) =>
      payload['body'] is Map
          ? Map<String, dynamic>.from(payload['body'] as Map)
          : <String, dynamic>{};

  Future<_LostLookup> _lookupLostHttp(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    final kind = httpCreateKind(
        '${payload['method'] ?? ''}', '${payload['path'] ?? ''}');
    if (kind == null) return _LostLookup.absent;
    final body = _bodyMap(payload);
    final remote = await _pagedRows(_httpListPath(kind),
        extra: _httpListQuery(kind, body));
    final before = _knownBeforeOf(payload);
    final claimed = await _claimedHttpIds(kind, entry.id);
    final matches = [
      for (final row in remote)
        if (_isCandidateRemote('${row['id'] ?? ''}', before, claimed) &&
            _sameHttpCreate(kind, body, row))
          row
    ];
    if (matches.isEmpty) return _LostLookup.absent;
    if (before == null) return _LostLookup.unsure;
    if (matches.length != 1) return _LostLookup.unsure;
    final id = '${matches.first['id'] ?? ''}';
    if (id.isEmpty) return _LostLookup.unsure;
    await _rememberCreated(entry, payload, id, matches.first);
    return _LostLookup.found;
  }

  /// Identifiants serveur déjà pris par une autre création du téléphone.
  Future<Set<String>> _claimedHttpIds(String kind, int rowId) async {
    final out = <String>{};
    for (final e in await _db.allOutboxOf('http')) {
      if (e.id == rowId) continue;
      final p = _decodedPayload(e);
      if (p == null) continue;
      if (httpCreateKind('${p['method'] ?? ''}', '${p['path'] ?? ''}') !=
          kind) {
        continue;
      }
      final id = '${p[_kCreatedId] ?? ''}';
      if (id.isNotEmpty) out.add(id);
    }
    return out;
  }

  Future<void> _rememberCreated(OutboxEntry entry, Map<String, dynamic> payload,
      String id, Object? response) async {
    if (response is Map) {
      _created[entry.clientMutationId] = Map<String, dynamic>.from(response);
    }
    final next = Map<String, dynamic>.from(payload)
      ..remove('_plotAccount')
      ..[_kCreatedId] = id;
    await _writePayload(entry.clientMutationId, next);
  }

  bool _sameHttpCreate(
      String kind, Map<String, dynamic> body, Map<String, dynamic> row) {
    String t(Object? v) =>
        '${v ?? ''}'.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    num? n(Object? v) => v is num ? v : num.tryParse('${v ?? ''}');
    bool same(String key) => t(body[key]) == t(row[key]);
    bool sameIfSent(String key) =>
        !body.containsKey(key) || row[key] == null || same(key);
    bool sameNumIfSent(String key) =>
        body[key] == null || row[key] == null || n(body[key]) == n(row[key]);
    switch (kind) {
      case 'price':
        return same('product') &&
            same('market') &&
            same('unit') &&
            n(body['priceFcfa']) == n(row['priceFcfa']) &&
            _day(body['observedAt']) == _day(row['observedAt']) &&
            sameIfSent('note');
      case 'operation':
        return same('planId') &&
            (n(body['lineIndex']) ?? 0) == (n(row['lineIndex']) ?? 0) &&
            same('kind') &&
            _day(body['doneAt']) == _day(row['doneAt']) &&
            sameNumIfSent('harvestKg') &&
            sameIfSent('stepId') &&
            sameIfSent('note');
      case 'campaign':
        return same('producerId') &&
            same('name') &&
            _day(body['startDate']) == _day(row['startDate']) &&
            _day(body['endDate']) == _day(row['endDate']);
      case 'plan':
        if (!same('producerId') || !same('campaign')) return false;
        Set<String> crops(Object? lines) => {
              for (final l in lines is List ? lines : const [])
                if (l is Map) t(l['crop'])
            };
        return crops(row['lines']).containsAll(crops(body['lines']));
    }
    return false;
  }

  Future<_LostLookup> _lookupLostMoney(
      String entity, Map<String, dynamic> payload) async {
    final localId = payload['localId'] as String?;
    if (localId == null || localId.isEmpty) return _LostLookup.absent;
    final body = payload['body'] is Map
        ? Map<String, dynamic>.from(payload['body'] as Map)
        : payload;
    final path = entity == 'me_sale' ? '/me/sales' : '/me/expenses';
    final remote = await _pagedRows(path);
    final before = _knownBeforeOf(payload);
    final claimed = _claimedMoneyIds(localId);
    final matches = [
      for (final row in remote)
        if (_sameMoney(entity, body, row) &&
            _isCandidateRemote('${row['id'] ?? ''}', before, claimed))
          row
    ];
    if (matches.isEmpty) return _LostLookup.absent;
    // Liste d'avant l'envoi inconnue : une ressemblance ne suffit pas à
    // abandonner la saisie. On la garde visible.
    if (before == null) return _LostLookup.unsure;
    if (matches.length != 1) return _LostLookup.unsure;
    final id = '${matches.first['id'] ?? ''}';
    if (id.isEmpty) return _LostLookup.unsure;
    if (Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcileLocalId(localId, id);
    }
    return _LostLookup.found;
  }

  /// Une saisie n'est « déjà reçue » que si elle était absente avant le
  /// premier envoi, et qu'aucune autre saisie du téléphone ne l'a déjà prise.
  bool _isCandidateRemote(
      String id, List<String>? before, Set<String> claimed) {
    if (id.isEmpty || claimed.contains(id)) return false;
    if (before != null && before.contains(id)) return false;
    return true;
  }

  Set<String> _claimedMoneyIds(String localId) {
    if (!Get.isRegistered<SessionService>()) return {};
    return Get.find<SessionService>().remoteIdsMappedExcept(localId);
  }

  Future<_LostLookup> _lookupLostCampaign(Map<String, dynamic> payload) async {
    final body = payload['body'] is Map
        ? Map<String, dynamic>.from(payload['body'] as Map)
        : payload;
    final name = '${body['name'] ?? ''}'.trim().toLowerCase();
    final start = _day(body['startDate']);
    final end = _day(body['endDate']);
    if (name.isEmpty || start.isEmpty || end.isEmpty) {
      return _LostLookup.absent;
    }
    final remote = await _pagedRows('/me/campaigns');
    final before = _knownBeforeOf(payload);
    final localId = payload['localId'] as String?;
    final claimed = Get.isRegistered<SessionService>()
        ? Get.find<SessionService>().remoteIdsMappedExcept(localId)
        : <String>{};
    final matches = [
      for (final c in remote)
        if ('${c['name'] ?? ''}'.trim().toLowerCase() == name &&
            _day(c['startDate']) == start &&
            _day(c['endDate']) == end &&
            _isCandidateRemote('${c['id'] ?? ''}', before, claimed))
          c
    ];
    if (matches.isEmpty) return _LostLookup.absent;
    if (before == null) return _LostLookup.unsure;
    if (matches.length != 1) return _LostLookup.unsure;
    final id = '${matches.first['id'] ?? ''}';
    if (id.isEmpty || localId == null) return _LostLookup.unsure;
    if (Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcileLocalId(localId, id);
    }
    return _LostLookup.found;
  }

  Future<_LostLookup> _lookupLostPlan(Map<String, dynamic> payload) async {
    final body = payload['body'] is Map
        ? Map<String, dynamic>.from(payload['body'] as Map)
        : payload;
    final remote = await _pagedRows('/me/plans');
    var campaignId = '${body['campaignId'] ?? ''}';
    if (campaignId.startsWith('local:') && Get.isRegistered<SessionService>()) {
      campaignId =
          Get.find<SessionService>().remoteIdOf(campaignId) ?? campaignId;
    }
    final campaign = '${body['campaign'] ?? ''}';
    final before = _knownBeforeOf(payload);
    final localId = payload['id'] as String? ?? payload['localId'] as String?;
    final claimed = Get.isRegistered<SessionService>()
        ? Get.find<SessionService>().remoteIdsMappedExcept(localId)
        : <String>{};
    final matches = [
      for (final p in remote)
        if (_isCandidateRemote('${p['id'] ?? ''}', before, claimed) &&
            ((campaignId.isNotEmpty && '${p['campaignId']}' == campaignId) ||
                (campaign.isNotEmpty && '${p['campaign']}' == campaign)))
          p
    ];
    if (matches.isEmpty) return _LostLookup.absent;
    if (before == null) return _LostLookup.unsure;
    if (matches.length != 1) return _LostLookup.unsure;
    final id = '${matches.first['id'] ?? ''}';
    if (id.isEmpty || localId == null) return _LostLookup.unsure;
    final localLines = _planLinesOf(body['lines']);
    final remoteLines = _planLinesOf(matches.first['lines']);
    if (!_planLinesCovered(localLines, remoteLines)) {
      return _LostLookup.unsure;
    }
    if (Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcileLocalId(localId, id);
    }
    return _LostLookup.found;
  }

  Future<_LostLookup> _lookupLostPlot(
      Map<String, dynamic> payload, String clientMutationId) async {
    final clientId = payload['clientId'] as String? ??
        payload['clientMutationId'] as String?;
    if (clientId == null || clientId.isEmpty) return _LostLookup.absent;
    final ownerClientId = payload['ownerClientId'] as String?;
    var ownerRemoteId = payload['ownerRemoteId'] as String?;
    if ((ownerRemoteId == null || ownerRemoteId.isEmpty) &&
        ownerClientId != null &&
        Get.isRegistered<SessionService>()) {
      ownerRemoteId = Get.find<SessionService>()
          .producers
          .firstWhereOrNull((p) => p.code == ownerClientId)
          ?.remoteId;
    }
    final body = Map<String, dynamic>.from(
        payload['body'] as Map? ?? const <String, dynamic>{});
    final area = (body['areaHa'] as num?)?.toDouble();
    List<Map<String, dynamic>> remote;
    if (ownerClientId == 'MOI') {
      remote = _asItems(await _client.get('/me/plots'));
    } else if (ownerRemoteId != null && ownerRemoteId.isNotEmpty) {
      remote = await _pagedRows('/plots', extra: {
        'producerId': ownerRemoteId,
      });
    } else {
      return _LostLookup.absent;
    }
    // Ne pas traiter comme « déjà connue » une copie serveur arrivée après
    // le premier envoi (préchargement au redémarrage).
    final claimed = _claimedPlotIds(ownerClientId, clientId);
    final before = _knownBeforeOf(payload);
    if (area == null) return _LostLookup.absent;
    final sentName = '${body['name'] ?? ''}'.trim();
    final sentLandmark = '${body['landmark'] ?? ''}'.trim();
    final sentContour = body['contour'];
    final hasIdentity =
        sentName.isNotEmpty || sentLandmark.isNotEmpty || sentContour is List;
    final matches = [
      for (final row in remote)
        if (_isCandidateRemote('${row['id'] ?? ''}', before, claimed) &&
            (((row['areaHa'] as num?)?.toDouble() ??
                            (row['declaredAreaHa'] as num?)?.toDouble() ??
                            -1) -
                        area)
                    .abs() <
                0.0001 &&
            _plotRowFits(
              sentName: sentName,
              sentLandmark: sentLandmark,
              sentContour: sentContour,
              row: row,
              beforeKnown: before != null,
              hasIdentity: hasIdentity,
            ))
          row
    ];
    if (matches.isEmpty) return _LostLookup.absent;
    // Sans liste d'avant, une ressemblance ne suffit pas à rattacher
    // ni à renvoyer : la saisie reste visible.
    if (before == null) return _LostLookup.unsure;
    if (matches.length != 1) return _LostLookup.unsure;
    final id = '${matches.first['id'] ?? ''}';
    if (id.isEmpty) return _LostLookup.unsure;
    // Id gardé dans l'entrée : une suppression faite entre-temps le retrouve.
    final row = await _db.outboxByMutationId(clientMutationId);
    if (row != null) {
      final stored = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      await _writePayload(clientMutationId, {...stored, 'plotRemoteId': id});
    }
    if (Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcilePlotCreate(
        clientId: clientId,
        remoteId: id,
        accountId: _plotAccountOf(payload),
      );
    }
    return _LostLookup.found;
  }

  Future<_LostLookup> _lookupLostDossier(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    final existing = payload['dossierId']?.toString() ?? '';
    if (existing.isNotEmpty && !existing.startsWith('local:')) {
      return _LostLookup.absent;
    }
    final draft = payload['draft'] is Map
        ? Map<String, dynamic>.from(payload['draft'] as Map)
        : payload;
    final first =
        '${draft['firstName'] ?? draft['first'] ?? ''}'.trim().toLowerCase();
    final last =
        '${draft['lastName'] ?? draft['last'] ?? ''}'.trim().toLowerCase();
    final village = '${draft['village'] ?? ''}'.trim().toLowerCase();
    final phone = '${draft['phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
    if (first.isEmpty || last.isEmpty) return _LostLookup.absent;
    final remote = await _pagedRows('/dossiers');
    final before = _knownBeforeOf(payload);
    final localId =
        payload['localId'] as String? ?? payload['clientCode'] as String?;
    final claimed = Get.isRegistered<SessionService>()
        ? Get.find<SessionService>().remoteIdsMappedExcept(localId)
        : <String>{};
    final rejected = {
      for (final x in (payload[_kRejectedDossiers] as List? ?? const [])) '$x'
    }..removeWhere((s) => s.isEmpty);
    final matches = [
      for (final row in remote)
        if (_sameDossierDraft(row, first, last, village, phone) &&
            !rejected.contains('${row['id'] ?? ''}') &&
            _isCandidateRemote(
                '${row['id'] ?? ''}', before ?? const [], claimed))
          row
    ];
    if (matches.isEmpty) return _LostLookup.absent;
    if (matches.length != 1) return _LostLookup.unsure;
    final id = '${matches.first['id'] ?? ''}';
    if (id.isEmpty) return _LostLookup.unsure;
    // Liste d'avant jamais lue : le dossier retrouvé n'est pas sûr.
    // On demande au technicien, sans rattacher tout seul.
    if (before == null) {
      payload[_kFoundDossier] = id;
      await _writePayload(entry.clientMutationId, payload);
      return _LostLookup.confirm;
    }
    payload['dossierId'] = id;
    await _writePayload(entry.clientMutationId, payload);
    _linkProducerFiche(payload, id);
    return _LostLookup.found;
  }

  /// Relit `GET /dossiers` après une réponse perdue, avant de recréer.
  Future<Map<String, dynamic>?> recoverLostDossier({
    required String firstName,
    required String lastName,
    String? village,
    String? phone,
    String? mutationId,
  }) async {
    try {
      Map<String, dynamic> payload = {
        'firstName': firstName,
        'lastName': lastName,
        if (village != null) 'village': village,
        if (phone != null) 'phone': phone,
      };
      OutboxEntry? entry;
      if (mutationId != null) {
        entry = await _db.outboxByMutationId(mutationId);
        if (entry != null) {
          payload = jsonDecode(entry.payloadJson) as Map<String, dynamic>;
          payload.remove(_kTenant);
          payload.remove(_kAccount);
        }
      }
      if (entry == null) {
        return null;
      }
      final outcome = await _lookupLostDossier(entry, payload);
      if (outcome == _LostLookup.unsure || outcome == _LostLookup.confirm) {
        return null;
      }
      final id = payload['dossierId']?.toString() ?? '';
      if (id.isEmpty) return null;
      return {'id': id, 'dossierId': id, 'status': 'brouillon'};
    } catch (e) {
      debugPrint('[ERROR][OutboxService.recoverLostDossier] $e');
      return null;
    }
  }

  Set<String> _claimedPlotIds(String? ownerClientId, String clientId) {
    final claimed = <String>{};
    if (!Get.isRegistered<SessionService>() || ownerClientId == null) {
      return claimed;
    }
    for (final p
        in Get.find<SessionService>().plots[ownerClientId] ?? const <Plot>[]) {
      if (p.localId == clientId) continue;
      final id = (p.remoteId ?? '').trim();
      if (id.isEmpty) continue;
      // Une copie serveur préchargée n'est pas une autre saisie du téléphone.
      if (p.origin == 'server') continue;
      claimed.add(id);
    }
    return claimed;
  }

  /// Le nom ou le repère envoyé distingue deux relevés de même surface.
  bool _plotRowFits({
    required String sentName,
    required String sentLandmark,
    required Object? sentContour,
    required Map<String, dynamic> row,
    required bool beforeKnown,
    required bool hasIdentity,
  }) {
    if (_contourFits(sentContour, row['contour'])) return true;
    final landmark = '${row['landmark'] ?? ''}'.trim().toLowerCase();
    if (sentLandmark.isNotEmpty &&
        landmark.isNotEmpty &&
        landmark == sentLandmark.toLowerCase()) {
      return true;
    }
    if (sentName.isNotEmpty) {
      return _plotNameFits(sentName, row, beforeKnown: beforeKnown);
    }
    // Surface seule : seulement une parcelle apparue après la liste d'avant.
    return !hasIdentity && beforeKnown;
  }

  bool _contourFits(Object? sent, Object? remote) {
    if (sent is! List || remote is! List) return false;
    if (sent.length < 3 || sent.length != remote.length) return false;
    for (var i = 0; i < sent.length; i++) {
      final a = sent[i];
      final b = remote[i];
      if (a is! List || b is! List || a.length < 2 || b.length < 2) {
        return false;
      }
      if ((a[0] as num).toDouble() != (b[0] as num).toDouble() ||
          (a[1] as num).toDouble() != (b[1] as num).toDouble()) {
        return false;
      }
    }
    return true;
  }

  /// Le nom envoyé (« Parcelle PA-0038 ») distingue deux relevés de même surface.
  bool _plotNameFits(String sentName, Map<String, dynamic> row,
      {required bool beforeKnown}) {
    if (sentName.isEmpty) return false;
    final sent = sentName.trim().toLowerCase();
    final remoteName = '${row['name'] ?? ''}'.trim().toLowerCase();
    final landmark = '${row['landmark'] ?? ''}'.trim().toLowerCase();
    final code = '${row['code'] ?? ''}'.trim().toLowerCase();
    if (remoteName.isNotEmpty) return remoteName == sent;
    if (landmark.isNotEmpty && landmark == sent) return true;
    if (sent.startsWith('parcelle ') &&
        code == sent.substring('parcelle '.length)) {
      return true;
    }
    // Sans nom renvoyé, seule la liste d'avant l'envoi peut trancher.
    return beforeKnown;
  }

  bool _sameDossierDraft(Map<String, dynamic> row, String first, String last,
      String village, String phone) {
    final draft = row['draft'] is Map
        ? Map<String, dynamic>.from(row['draft'] as Map)
        : row;
    final sameName =
        '${draft['firstName'] ?? ''}'.trim().toLowerCase() == first &&
            '${draft['lastName'] ?? ''}'.trim().toLowerCase() == last;
    if (!sameName) return false;
    final rowVillage = '${draft['village'] ?? ''}'.trim().toLowerCase();
    if (village.isNotEmpty && rowVillage.isNotEmpty && rowVillage != village) {
      return false;
    }
    final rowPhone = '${draft['phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
    if (phone.isNotEmpty &&
        rowPhone.isNotEmpty &&
        !_samePhone(phone, rowPhone)) {
      return false;
    }
    return village.isNotEmpty || phone.isNotEmpty;
  }

  /// Compare les 9 derniers chiffres : le serveur préfixe souvent +221.
  bool _samePhone(String a, String b) {
    String tail(String raw) {
      final d = raw.replaceAll(RegExp(r'\D'), '');
      return d.length <= 9 ? d : d.substring(d.length - 9);
    }

    return tail(a) == tail(b);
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

  /// Premier délai de file (2 s) : un essai manqué n'attend pas le redémarrage.
  void scheduleRetrySoon() {
    if (_closed) return;
    _scheduleRetry(DateTime.now().add(OutboxRetry.delayFor(1)));
  }

  /// Entrées encore dues (ex. démarrage de période mis en file pendant le flush).
  Future<DateTime?> _soonestDueRetry() async {
    if (Get.isRegistered<NetworkService>() &&
        !Get.find<NetworkService>().online.value) {
      return null;
    }
    try {
      DateTime? soonest;
      final now = DateTime.now();
      for (final e in await _db.pendingOutbox()) {
        if (e.nextAttemptAt != null && e.nextAttemptAt!.isAfter(now)) {
          soonest = _earlier(soonest, e.nextAttemptAt);
          continue;
        }
        soonest = _earlier(soonest,
            now.add(OutboxRetry.delayFor(e.attempts <= 0 ? 1 : e.attempts)));
      }
      return soonest;
    } catch (e) {
      debugPrint('[ERROR][OutboxService._soonestDueRetry] $e');
      return null;
    }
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
    final attempted = payload.remove(_kSendAttempted) == true ||
        entry.attempts > 0 ||
        (entry.lastError ?? '').trim().isNotEmpty;
    payload['_plotAccount'] = entry.accountId;
    await _client.inTenant(tenant, () async {
      var live = payload;
      if (_isLostCreate(entry)) {
        await noteSendAttempted(entry.clientMutationId);
        final fresh = await _db.outboxByMutationId(entry.clientMutationId);
        if (fresh != null) {
          live = jsonDecode(fresh.payloadJson) as Map<String, dynamic>;
          live.remove(_kTenant);
          live.remove(_kAccount);
          live['_plotAccount'] = entry.accountId;
        }
        final posted = live.containsKey(_kPostAttempted)
            ? live[_kPostAttempted] == true
            : attempted;
        // Un POST déjà tenté se relit même sans liste d'avant : la relecture
        // demande alors confirmation au lieu de renvoyer.
        final abandoned = live[_kAbandoned] == true;
        // Supprimée sur le téléphone avant tout envoi : rien à créer.
        if (abandoned && !posted) return;
        if (!posted && !_canPostCreate(live)) {
          throw StateError('WAIT: Liste serveur pas encore lisible');
        }
        final beforeUnknown = _knownBeforeOf(live) == null;
        if (posted) {
          _LostLookup outcome;
          try {
            outcome = await _lookupLostCreate(entry, live);
          } on ApiException catch (e) {
            if (e.isRetryable) rethrow;
            // Envoi parti sans liste, et la liste reste illisible :
            // ne pas renvoyer tout seul, garder la saisie visible.
            if (beforeUnknown && _listDeniedForCreate(e)) {
              throw StateError(
                  entry.entity == 'producer' || entry.entity == 'dossier'
                      ? 'WAIT: DOSSIER_ASK_COOP'
                      : 'WAIT: UNSURE_ALREADY_EXISTS');
            }
            rethrow;
          }
          if (outcome == _LostLookup.found) {
            // Dossier déjà créé : reprendre photos puis soumission, sans
            // marquer la fiche envoyée trop tôt.
            if (entry.entity == 'producer' || entry.entity == 'dossier') {
              await _send(entry, live);
              return;
            }
            await _finishLostCreate(entry, live);
            return;
          }
          if (outcome == _LostLookup.confirm) {
            throw StateError('WAIT: DOSSIER_CONFIRM');
          }
          if (outcome == _LostLookup.unsure) {
            throw StateError(
                entry.entity == 'producer' || entry.entity == 'dossier'
                    ? 'WAIT: DOSSIER_ASK_COOP'
                    : 'WAIT: UNSURE_ALREADY_EXISTS');
          }
          // Jamais arrivée, et supprimée depuis : ne pas la recréer.
          if (abandoned) return;
        }
        await notePostAttempted(entry.clientMutationId);
        await _client.asCreation(
            entry.clientMutationId, () => _send(entry, live));
        return;
      }
      if (entry.operation == 'create') {
        await noteSendAttempted(entry.clientMutationId);
      }
      await _send(entry, live);
    });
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
      await _sendPlotCreate(entry, payload);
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
      await _sendMeExpense(payload);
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
      await _sendMeCampaign(entry, payload);
      return;
    }
    if (entry.entity == 'me_plan') {
      await _sendMePlan(entry, payload);
      return;
    }
    if (entry.entity == 'me_producer' && entry.operation == 'update') {
      await _client.patch('/me/producer',
          body: payload['body'] as Map<String, dynamic>? ?? payload);
      return;
    }
    if (entry.entity == 'me_correction' && entry.operation == 'create') {
      await _client.post('/me/corrections', body: {
        'changes': payload['changes'],
        'motif': payload['motif'],
      });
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
      if (await _dossierPhotosPending(id)) {
        throw StateError('WAIT: Photos CNI pas encore envoyées');
      }
      await _client.post('/dossiers/$id/submit', body: {});
      return;
    }
    if (entry.entity == 'http') {
      await _sendHttp(payload, entry: entry);
      return;
    }
    if (entry.entity == 'crops') {
      await _sendCrops(entry, payload);
      return;
    }
    final path = payload['path'] as String?;
    if (path != null) {
      final method = (payload['method'] as String?) ?? 'POST';
      if (isDossierDraftPut(method, path)) {
        await putDossierDraft(_client, dossierIdFromPutPath(path)!,
            draftFromPutBody(payload['body']));
        return;
      }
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
    final phone = payload['phone'] as String?;
    final cni = payload['cni'] as String?;
    await Get.find<ProducersService>().update(
      id,
      firstName: payload['firstName'] as String?,
      lastName: payload['lastName'] as String?,
      village: payload['village'] as String?,
      phone: isMaskedPhone(phone) ? null : phone,
      sex: payload['sex'] as String?,
      age: (payload['age'] as num?)?.toInt(),
      orgId: payload['orgId'] as String?,
      cni: isUnknownCni(cni) ? null : cni,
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
    final body = payload['body'] is Map
        ? Map<String, dynamic>.from(payload['body'] as Map)
        : <String, dynamic>{};
    if (body.isEmpty) return;
    await _client.patch(
      '/producers/$ownerRemoteId/plots/$plotRemoteId',
      body: body,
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
    var createOpen = false;
    if (plotRemoteId == null && plotClientId != null) {
      for (final row in await _db.allOutboxOf('plot')) {
        if (row.operation != 'create') continue;
        final p = _decodedPayload(row);
        if (p?['clientId'] != plotClientId) continue;
        final id = '${p?['plotRemoteId'] ?? ''}';
        if (id.isNotEmpty) plotRemoteId = id;
        if (const ['pending', 'error', 'dead'].contains(row.status)) {
          createOpen = true;
        }
      }
    }
    final ownerClientId = payload['ownerClientId'] as String?;
    if (ownerRemoteId == null &&
        ownerClientId != null &&
        Get.isRegistered<SessionService>()) {
      ownerRemoteId = Get.find<SessionService>()
          .producers
          .firstWhereOrNull((p) => p.code == ownerClientId)
          ?.remoteId;
    }
    if (ownerRemoteId == null || plotRemoteId == null) {
      // Création encore à relire : l'id viendra peut-être.
      if (createOpen) {
        throw StateError('WAIT: Suppression en attente d’id serveur');
      }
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
    if (!localFileExists(filePath)) {
      throw StateError('Fichier photo introuvable');
    }
    final kind = payload['kind'] as String? ?? 'cni';
    final pendingCreate = await pendingProducerCreateFor(
      clientCode: clientCode,
      remoteId: id,
    );
    if (pendingCreate != null) {
      final createPayload =
          jsonDecode(pendingCreate.payloadJson) as Map<String, dynamic>;
      final dossierId = '${createPayload['dossierId'] ?? id}'.trim();
      if (dossierId.isEmpty) {
        throw StateError('WAIT: Photo en attente de dossier ($clientCode)');
      }
      await Get.find<ProducersService>()
          .uploadDossierDocument(dossierId, filePath, kind: kind);
      return;
    }
    if (kind == 'photo') {
      await Get.find<ProducersService>().uploadPhoto(id, filePath);
    } else {
      var validated = false;
      if (Get.isRegistered<SessionService>()) {
        final owner = Get.find<SessionService>()
            .producerForAnyCode(clientCode, remoteId: id);
        validated = ProducersService.looksValidated(owner, id);
      }
      try {
        await Get.find<ProducersService>().uploadPieceForFiche(
          id,
          filePath,
          kind: kind,
          ficheValidated: validated,
        );
      } on ApiException catch (e) {
        if (_dossierClosedError(e)) return;
        rethrow;
      }
    }
  }

  Future<void> _sendMeExpense(Map<String, dynamic> payload) async {
    final raw = payload['body'] is Map
        ? Map<String, dynamic>.from(payload['body'] as Map)
        : Map<String, dynamic>.from(payload);
    raw['plotCode'] ??= payload['plotCode'];
    raw['plotClientId'] ??= payload['plotClientId'];
    raw['plotId'] ??= payload['plotId'];
    String? plotId;
    if (Get.isRegistered<ProducerSpace>()) {
      plotId = await Get.find<ProducerSpace>().resolveExpensePlotId(raw);
    } else {
      plotId = '${raw['plotId'] ?? ''}'.trim();
      if (plotId.isEmpty || plotId.startsWith('local:')) plotId = null;
    }
    if (expenseNeedsPlotId(raw, payload) &&
        (plotId == null || plotId.isEmpty)) {
      throw StateError('WAIT: Charge en attente de parcelle');
    }
    await _sendMeCreate('/me/expenses', {
      ...payload,
      'body': ownExpenseBody(raw, plotId: plotId),
    });
  }

  Future<void> _sendMeCreate(String path, Map<String, dynamic> payload) async {
    final created = await _client.post(path,
        body: payload['body'] as Map<String, dynamic>? ?? payload);
    final id = created is Map ? created['id']?.toString() : null;
    final localId = payload['localId'] as String?;
    if (id != null &&
        id.isNotEmpty &&
        localId != null &&
        Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcileLocalId(localId, id);
    }
  }

  String? _mappedRemoteId(String? localId) {
    final id = (localId ?? '').trim();
    if (id.isEmpty || !Get.isRegistered<SessionService>()) return null;
    final remote = Get.find<SessionService>().remoteIdOf(id);
    if (remote == null || remote.isEmpty || remote.startsWith('local:')) {
      return null;
    }
    return remote;
  }

  Future<void> _sendMeCampaign(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    final operation = entry.operation;
    if (operation == 'create') {
      final localId = payload['localId'] as String?;
      var id = _mappedRemoteId(localId);
      id ??= () {
        final raw = '${payload['id'] ?? ''}'.trim();
        if (raw.isEmpty || raw.startsWith('local:')) return null;
        return raw;
      }();
      if (id == null) {
        final created = await _client.post('/me/campaigns',
            body: payload['body'] as Map<String, dynamic>? ?? payload);
        id = created is Map ? created['id']?.toString() : null;
        if (id != null &&
            localId != null &&
            Get.isRegistered<SessionService>()) {
          Get.find<SessionService>().reconcileLocalId(localId, id);
        }
        if (id != null && id.isNotEmpty) {
          payload['id'] = id;
          await _writePayload(entry.clientMutationId, payload);
        }
      }
      if (payload['startNow'] == true && id != null) {
        try {
          await _client
              .patch('/me/campaigns/$id/status', body: {'status': 'en cours'});
          await _applyCampaignStatus(id, 'en cours',
              localId: payload['localId'] as String?);
        } catch (e) {
          await enqueueOrReplace(
            clientMutationId: 'me-campaign-status:$id',
            entity: 'me_campaign',
            operation: 'status',
            payload: {
              'id': id,
              'body': {'status': 'en cours'},
            },
          );
          debugPrint('[Outbox] démarrage période reporté : $e');
        }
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
      final raw = payload['body'] is Map
          ? Map<String, dynamic>.from(payload['body'] as Map)
          : payload;
      // Le nom reste dans la file pour l'écran Sync, pas dans le PATCH.
      final status = '${raw['status'] ?? payload['status'] ?? ''}';
      await _client.patch('/me/campaigns/$id/status', body: {'status': status});
      await _applyCampaignStatus(id, status);
      return;
    }
    if (operation == 'delete') {
      await _client.request('DELETE', '/me/campaigns/$id');
    }
  }

  /// Après une réponse perdue retrouvée : terminer ce que le premier envoi
  /// n'a pas pu confirmer (période « Maintenant » encore planifiée).
  Future<void> _finishLostCreate(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    if (entry.entity != 'me_campaign' || payload['startNow'] != true) return;
    final localId = payload['localId'] as String?;
    var id = localId;
    if (id != null &&
        id.startsWith('local:') &&
        Get.isRegistered<SessionService>()) {
      id = Get.find<SessionService>().remoteIdOf(id) ?? id;
    }
    if (id == null || id.startsWith('local:')) return;
    try {
      await _client
          .patch('/me/campaigns/$id/status', body: {'status': 'en cours'});
      await _applyCampaignStatus(id, 'en cours', localId: localId);
    } catch (e) {
      await enqueueOrReplace(
        clientMutationId: 'me-campaign-status:$id',
        entity: 'me_campaign',
        operation: 'status',
        payload: {
          'id': id,
          'body': {'status': 'en cours'},
        },
      );
      debugPrint('[Outbox] démarrage période reporté : $e');
    }
  }

  Future<void> _applyCampaignStatus(String id, String status,
      {String? localId}) async {
    if (status.isEmpty || !Get.isRegistered<ProducerSpace>()) return;
    final space = Get.find<ProducerSpace>();
    final i = space.campaigns.indexWhere((c) =>
        c.id == id ||
        (localId != null && c.id == localId) ||
        (Get.isRegistered<SessionService>() &&
            Get.find<SessionService>().remoteIdOf(c.id) == id));
    if (i < 0) return;
    final c = space.campaigns[i];
    space.campaigns[i] = Campaign.fromJson({
      'id': c.id,
      'name': c.name,
      'startDate': c.startDate,
      'endDate': c.endDate,
      'status': status,
      'kind': c.personal ? 'personnelle' : '',
    });
    await space.persistCampaigns();
  }

  Future<void> _sendMePlan(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    final operation = entry.operation;
    if (operation == 'create') {
      if (payload['needsPeriod'] == true) {
        throw StateError('WAIT: Plan en attente d\'une période');
      }
      final localId = payload['id'] as String? ?? payload['localId'] as String?;
      final already = _mappedRemoteId(localId) ??
          () {
            final raw = '${payload['remoteId'] ?? ''}'.trim();
            if (raw.isEmpty || raw.startsWith('local:')) return null;
            return raw;
          }();
      if (already != null) return;
      final body =
          Map<String, dynamic>.from(payload['body'] as Map? ?? payload);
      final campaignId = body['campaignId']?.toString();
      if (campaignId != null &&
          campaignId.startsWith('local:') &&
          Get.isRegistered<SessionService>()) {
        final remote = Get.find<SessionService>().remoteIdOf(campaignId);
        if (remote == null) {
          final gone = Get.isRegistered<ProducerSpace>() &&
              Get.find<ProducerSpace>()
                  .campaigns
                  .every((c) => c.id != campaignId);
          throw StateError(gone
              ? 'WAIT: Plan en attente d\'une période'
              : 'WAIT: Plan en attente de campagne');
        }
        body['campaignId'] = remote;
      }
      final created = await _client.post('/me/plans', body: body);
      final remoteId = created is Map ? created['id']?.toString() : null;
      if (remoteId != null && remoteId.isNotEmpty) {
        if (localId != null && Get.isRegistered<SessionService>()) {
          Get.find<SessionService>().reconcileLocalId(localId, remoteId);
        }
        payload['remoteId'] = remoteId;
        await _writePayload(entry.clientMutationId, payload);
      }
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
        await putDossierDraft(_client, existing, draft);
        return;
      }
      final scoopId = payload['scoopId'] as String? ?? '';
      final created = await _client
          .post('/dossiers', body: {'scoopId': scoopId, 'draft': draft});
      final id = created is Map ? created['id']?.toString() : null;
      final localId = payload['localId'] as String?;
      if (id != null) {
        payload['dossierId'] = id;
        await _writePayload(entry.clientMutationId, payload);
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
    await putDossierDraft(_client, id, draft);
  }

  Future<void> _sendHttp(Map<String, dynamic> payload,
      {OutboxEntry? entry}) async {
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
    if (isDossierDraftPut(method, path)) {
      final id = dossierIdFromPutPath(path)!;
      await putDossierDraft(_client, id, draftFromPutBody(payload['body']));
      return;
    }
    final res = await _client.request(method, path,
        body: payload['body'] as Map<String, dynamic>?);
    if (entry != null && httpCreateKind(method, path) != null) {
      final id = res is Map ? '${res['id'] ?? ''}' : '';
      if (id.isNotEmpty) {
        await _rememberCreated(entry, payload, id, res);
      } else if (res is Map) {
        _created[entry.clientMutationId] = Map<String, dynamic>.from(res);
      }
    }
  }

  /// Résout ownerRemoteId si besoin, POST plot, reconcile remoteId local.
  Future<void> _sendPlotCreate(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    var path = payload['path'] as String?;
    final ownerClientId = payload['ownerClientId'] as String?;
    var ownerRemoteId = payload['ownerRemoteId'] as String?;
    final clientId = payload['clientId'] as String?;
    final body = Map<String, dynamic>.from(
        payload['body'] as Map? ?? const <String, dynamic>{});

    // Ne pas renvoyer si l'id serveur est déjà noté dans la file.
    final existingRemote = '${payload['plotRemoteId'] ?? ''}'.trim();
    if (existingRemote.isNotEmpty) return;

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
    final data = await _client.post(path, body: plotBodyForApi(body));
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
    if (remoteId != null && remoteId.isNotEmpty) {
      payload['plotRemoteId'] = remoteId;
      await _writePayload(entry.clientMutationId, payload);
    }
  }

  /// Envoie les cultures d'une parcelle déjà connue du serveur.
  Future<void> _sendCrops(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    final ownerClientId = payload['ownerClientId'] as String?;
    var ownerRemoteId = payload['ownerRemoteId'] as String?;
    var plotRemoteId = payload['plotRemoteId'] as String?;
    final plotClientId = payload['plotClientId'] as String?;
    final plotCode = payload['plotCode'] as String?;

    // Productrice : ses propres parcelles, route `/me/crops`.
    final isMe = ownerClientId == 'MOI';

    if (Get.isRegistered<SessionService>()) {
      final session = Get.find<SessionService>();
      if (!isMe && ownerRemoteId == null && ownerClientId != null) {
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
    if ((!isMe && ownerRemoteId == null) || plotRemoteId == null) {
      throw StateError('WAIT: Cultures en attente de parcelle ($plotCode)');
    }
    final base = isMe ? '/me/crops' : '/producers/$ownerRemoteId/crops';

    const seasons = ['chn', 'cs'];
    final removed = (payload['removed'] as List? ?? const [])
        .map((e) => e.toString())
        .where((id) => id.isNotEmpty);
    // Chaque étape réussie est gardée dans l'entrée : après une coupure, la
    // reprise ne supprime ni ne recrée deux fois la même culture.
    Future<void> remember(
        void Function(Map<String, dynamic> stored) change) async {
      final row = await _db.outboxByMutationId(entry.clientMutationId);
      if (row == null) return;
      final stored = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      change(stored);
      await _writePayload(entry.clientMutationId, stored);
    }

    for (final id in removed.toList()) {
      await _client.request('DELETE', '$base/$id');
      await remember((stored) {
        stored['removed'] = [
          for (final r in stored['removed'] as List? ?? const [])
            if ('$r' != id) r
        ];
      });
    }
    final crops = payload['crops'] as List? ?? const [];
    for (var i = 0; i < crops.length; i++) {
      final c = Map<String, dynamic>.from(crops[i] as Map);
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
        final data =
            await _client.post(base, body: {...body, 'plotId': plotRemoteId});
        final created = data is Map ? '${data['id'] ?? ''}' : '';
        if (created.isEmpty) continue;
        await remember((stored) {
          final list = stored['crops'];
          if (list is! List || i >= list.length || list[i] is! Map) return;
          final same = Map<String, dynamic>.from(list[i] as Map);
          if (same['name'] != c['name'] ||
              same['season'] != c['season'] ||
              '${same['remoteId'] ?? ''}'.isNotEmpty) {
            return;
          }
          list[i] = {...same, 'remoteId': created};
        });
        if (ownerClientId != null &&
            plotCode != null &&
            Get.isRegistered<SessionService>()) {
          await Get.find<SessionService>().rememberCropRemoteId(
            ownerClientId: ownerClientId,
            plotCode: plotCode,
            season: season,
            name: '${c['name'] ?? ''}',
            variety: '${c['variety'] ?? ''}',
            remoteId: created,
          );
        }
      } else {
        await _client.patch('$base/$remoteId', body: body);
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
    if (dossierId != null && dossierId.isNotEmpty) {
      _linkProducerFiche(payload, dossierId);
      // Reprise : l'état du serveur d'abord, jamais une photo déjà reçue.
      if (await _resumeDossier(entry, payload, dossierId) ==
          _DossierResume.closed) {
        return;
      }
    }
    if (dossierId == null || dossierId.isEmpty) {
      // Photos notées sur un autre dossier (abandonné) : tout repart.
      payload.remove('uploadedSides');
      payload.remove('refusedSides');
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
      await _writePayload(entry.clientMutationId, payload);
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
    final refused = {
      for (final s in (payload['refusedSides'] as List? ?? const [])) '$s'
    };
    for (final (side, kind) in _producerSides) {
      if (uploaded.contains(side)) continue;
      final path = payload[side] as String?;
      if (path == null || path.isEmpty) continue;
      final cniSide = side == 'cniFrontPath' || side == 'cniBackPath';
      // Une photo refusée ne repart pas tant qu'elle n'a pas été reprise.
      if (cniSide && refused.contains(side)) continue;
      if (!localFileExists(path)) {
        if (cniSide) {
          throw StateError(
              'PHOTO: Photo CNI disparue. Reprenez-la sur la fiche.');
        }
        continue;
      }
      try {
        await svc.uploadDossierDocument(dossierId, path, kind: kind);
        uploaded.add(side);
        refused.remove(side);
        payload['uploadedSides'] = uploaded.toList();
        payload['refusedSides'] = refused.toList();
        await _writePayload(entry.clientMutationId, payload);
      } on ApiException catch (e) {
        if (e.isRetryable) {
          throw StateError('WAIT: Photos CNI pas encore envoyées');
        }
        // Dossier plus modifiable : déjà soumis, pas une photo refusée.
        if (_dossierClosedError(e)) {
          if (await _resumeDossier(entry, payload, dossierId) ==
              _DossierResume.closed) {
            return;
          }
          throw StateError('WAIT: Photos CNI pas encore envoyées');
        }
        if (cniSide) {
          refused.add(side);
          payload['refusedSides'] = refused.toList();
          await _writePayload(entry.clientMutationId, payload);
          continue;
        }
        rethrow;
      }
    }
    final cniMissing = [
      for (final side in ['cniFrontPath', 'cniBackPath'])
        if ((payload[side] as String?)?.isNotEmpty == true &&
            !uploaded.contains(side))
          side
    ];
    if (cniMissing.isNotEmpty ||
        refused.isNotEmpty ||
        await _dossierPhotosPending(dossierId)) {
      throw StateError(refused.isNotEmpty
          ? 'PHOTO: Photo CNI refusée. Reprenez-la sur la fiche.'
          : 'WAIT: Photos CNI pas encore envoyées');
    }
    // Submit obligatoire : un échec laisse l'entrée pending pour reprendre ici.
    try {
      await svc.submit(dossierId);
    } on ApiException catch (e) {
      if (e.status == 409 || e.code == 'DOSSIER_SUBMITTED') {
        try {
          final live = await _client.get('/dossiers/$dossierId');
          final status =
              live is Map ? '${live['status'] ?? ''}'.trim().toLowerCase() : '';
          if (status.isNotEmpty &&
              status != 'brouillon' &&
              status != 'complément demandé') {
            payload['submitted'] = true;
            await _writePayload(entry.clientMutationId, payload);
            return;
          }
        } on ApiException catch (read) {
          if (read.status == 404 ||
              read.code == 'NOT_FOUND' ||
              read.status == 403) {
            payload['submitted'] = true;
            await _writePayload(entry.clientMutationId, payload);
            return;
          }
        }
      }
      rethrow;
    }
    payload['submitted'] = true;
    await _writePayload(entry.clientMutationId, payload);
  }

  static const _producerSides = [
    ('cniFrontPath', 'cni'),
    ('cniBackPath', 'cni'),
    ('portraitPath', 'photo'),
    ('terrainPath', 'terrain'),
  ];

  static bool _dossierEditable(Object? status) {
    final s = '${status ?? ''}'.trim().toLowerCase();
    return s.isEmpty || s == 'brouillon' || s == 'complément demandé';
  }

  /// 409 « dossier plus modifiable » (soumis, en examen, validé…).
  static bool _dossierClosedError(ApiException e) =>
      e.code == 'DOSSIER_NOT_EDITABLE' ||
      e.code == 'DOSSIER_SUBMITTED' ||
      (e.status == 409 && e.userMessage.toLowerCase().contains('déjà soumis'));

  /// Photo confirmée par le serveur : elle ne repart plus à la reprise.
  Future<void> noteProducerSideUploaded(
      String clientMutationId, String side) async {
    try {
      final existing = await _db.outboxByMutationId(clientMutationId);
      if (existing == null) return;
      if (existing.status == 'sent' || existing.status == 'skipped') return;
      final payload = jsonDecode(existing.payloadJson) as Map<String, dynamic>;
      payload['uploadedSides'] = {
        for (final s in (payload['uploadedSides'] as List? ?? const [])) '$s',
        side,
      }.toList();
      payload['refusedSides'] = [
        for (final s in (payload['refusedSides'] as List? ?? const []))
          if ('$s' != side) '$s'
      ];
      await _writePayload(clientMutationId, payload);
    } catch (e) {
      debugPrint('[ERROR][OutboxService.noteProducerSideUploaded] $e');
    }
  }

  /// Reprise d'un dossier déjà créé. Plus modifiable : soumission reçue
  /// (réponse perdue), plus rien ne repart. Encore brouillon : les pièces
  /// déjà sur le serveur comptent comme envoyées.
  Future<_DossierResume> _resumeDossier(
      OutboxEntry entry, Map<String, dynamic> payload, String dossierId) async {
    final Object? live;
    try {
      live = await _client.get('/dossiers/$dossierId');
    } on ApiException catch (e) {
      if (e.isRetryable) rethrow;
      return _DossierResume.unknown;
    }
    if (live is! Map) return _DossierResume.unknown;
    if (!_dossierEditable(live['status'])) {
      payload['submitted'] = true;
      await _writePayload(entry.clientMutationId, payload);
      return _DossierResume.closed;
    }
    final List<Map<String, dynamic>> pieces;
    try {
      pieces = _asItems(await _client.get('/dossiers/$dossierId/documents'));
    } on ApiException catch (e) {
      if (e.isRetryable) rethrow;
      return _DossierResume.open;
    }
    final uploaded = {
      for (final s in (payload['uploadedSides'] as List? ?? const [])) '$s'
    };
    final refused = {
      for (final s in (payload['refusedSides'] as List? ?? const [])) '$s'
    };
    // Pièces du serveur que le téléphone n'a pas encore notées, par type.
    final extra = <String, int>{};
    for (final p in pieces) {
      final k = '${p['kind'] ?? ''}';
      extra[k] = (extra[k] ?? 0) + 1;
    }
    for (final (side, kind) in _producerSides) {
      if (uploaded.contains(side)) extra[kind] = (extra[kind] ?? 0) - 1;
    }
    var changed = false;
    for (final (side, kind) in _producerSides) {
      if (uploaded.contains(side)) continue;
      if ('${payload[side] ?? ''}'.isEmpty) continue;
      if ((extra[kind] ?? 0) <= 0) continue;
      extra[kind] = extra[kind]! - 1;
      uploaded.add(side);
      refused.remove(side);
      changed = true;
    }
    if (changed) {
      payload['uploadedSides'] = uploaded.toList();
      payload['refusedSides'] = refused.toList();
      await _writePayload(entry.clientMutationId, payload);
    }
    return _DossierResume.open;
  }

  /// Création bloquée sur « Photo CNI refusée » (ancien envoi qui a pris un
  /// 409 « déjà soumis » pour un refus) : se débloque seule si le dossier
  /// est soumis, ou repart si ses photos sont en fait sur le serveur.
  Future<int> _repairClosedDossiers() async {
    var n = 0;
    for (final entry in await _db.unfinishedOutbox()) {
      if (entry.entity != 'producer' || entry.operation != 'create') continue;
      if (entry.status != 'dead' && entry.status != 'error') continue;
      if (!(entry.lastError ?? '').contains('PHOTO:')) continue;
      if (!await _db.outboxSendableBy(
        entry: entry,
        producerSession: _producerSession,
        accountId: _producerSession ? _accountId : '',
      )) {
        continue;
      }
      try {
        final payload = jsonDecode(entry.payloadJson) as Map<String, dynamic>;
        final id = '${payload['dossierId'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        final refusedBefore = (payload['refusedSides'] as List? ?? const []);
        final outcome = await _resumeDossier(entry, payload, id);
        if (outcome == _DossierResume.closed) {
          final fresh = await _db.outboxByMutationId(entry.clientMutationId);
          await _scrubProducerSecrets(fresh ?? entry);
          await _db.markOutbox(entry.id,
              status: 'sent', clearNextAttempt: true);
          n++;
        } else if ((payload['refusedSides'] as List? ?? const []).length <
            refusedBefore.length) {
          await _db.markOutbox(entry.id,
              status: 'pending', attempts: 0, clearNextAttempt: true);
        }
      } catch (e) {
        debugPrint('[ERROR][OutboxService.repairClosedDossiers] $e');
      }
    }
    return n;
  }

  /// Après soumission confirmée : retirer n° de CNI et photos du téléphone.
  Future<void> _scrubProducerSecrets(OutboxEntry entry) async {
    try {
      final payload = jsonDecode(entry.payloadJson) as Map<String, dynamic>;
      if (payload['submitted'] != true) return;
      for (final side in [
        'cniFrontPath',
        'cniBackPath',
        'portraitPath',
        'terrainPath',
      ]) {
        final path = '${payload[side] ?? ''}';
        if (path.isNotEmpty) await deleteLocalFile(path);
        payload.remove(side);
      }
      payload.remove('cni');
      payload.remove('uploadedSides');
      payload.remove('refusedSides');
      await _db.updateOutboxPayload(entry.id, jsonEncode(payload));
    } catch (e) {
      debugPrint('[ERROR][OutboxService.scrubProducerSecrets] $e');
    }
  }

  bool _producerCreateMatches(
    Map<String, dynamic> payload, {
    String? clientCode,
    String? remoteId,
    String? mutationId,
    String? entryMutationId,
  }) {
    final codes = {
      '${payload['clientCode'] ?? ''}'.trim(),
      '${payload['dossierId'] ?? ''}'.trim(),
      '${payload['remoteId'] ?? ''}'.trim(),
    }..removeWhere((s) => s.isEmpty);
    final needles = {
      if ((clientCode ?? '').trim().isNotEmpty) clientCode!.trim(),
      if ((remoteId ?? '').trim().isNotEmpty) remoteId!.trim(),
    };
    if (mutationId != null &&
        entryMutationId != null &&
        mutationId == entryMutationId) {
      return true;
    }
    if (needles.isEmpty) return false;
    if (needles.any(codes.contains)) return true;
    if (Get.isRegistered<SessionService>()) {
      final session = Get.find<SessionService>();
      final p = session.producerForAnyCode(clientCode, remoteId: remoteId);
      if (p != null) {
        final keys = {
          p.code,
          if ((p.remoteId ?? '').isNotEmpty) p.remoteId!,
          if ((p.dossierId ?? '').isNotEmpty) p.dossierId!,
        };
        if (keys.any(codes.contains)) return true;
      }
    }
    return false;
  }

  Future<OutboxEntry?> pendingProducerCreateFor({
    String? clientCode,
    String? remoteId,
    String? mutationId,
  }) async {
    for (final e in await _db.unfinishedOutbox()) {
      if (e.entity != 'producer' || e.operation != 'create') continue;
      final payload = jsonDecode(e.payloadJson) as Map<String, dynamic>;
      if (_producerCreateMatches(
        payload,
        clientCode: clientCode,
        remoteId: remoteId,
        mutationId: mutationId,
        entryMutationId: e.clientMutationId,
      )) {
        return e;
      }
    }
    return null;
  }

  /// Remplace une photo CNI disparue ou refusée, puis relance l'envoi.
  Future<void> replaceProducerCreatePhoto({
    required String clientCode,
    required String side,
    required String path,
    String? remoteId,
    String? mutationId,
  }) async {
    for (final e in await _db.unfinishedOutbox()) {
      if (e.entity != 'producer' || e.operation != 'create') continue;
      final payload = jsonDecode(e.payloadJson) as Map<String, dynamic>;
      if (!_producerCreateMatches(
        payload,
        clientCode: clientCode,
        remoteId: remoteId,
        mutationId: mutationId,
        entryMutationId: e.clientMutationId,
      )) {
        continue;
      }
      payload[side] = path;
      final uploaded = [
        for (final s in (payload['uploadedSides'] as List? ?? const [])) '$s'
      ]..remove(side);
      payload['uploadedSides'] = uploaded;
      final refused = [
        for (final s in (payload['refusedSides'] as List? ?? const [])) '$s'
      ]..remove(side);
      payload['refusedSides'] = refused;
      payload.remove('submitted');
      await _db.updateOutboxPayload(
          e.id, jsonEncode(_tagged(payload, accountId: e.accountId)));
      await _db.markOutbox(e.id,
          status: 'pending', attempts: 0, clearNextAttempt: true);
    }
    await _afterWrite();
    retryAfterPanne();
  }

  /// Liste illisible après un envoi : l'utilisateur confirme que c'est déjà reçu.
  /// Un dossier n'est jamais marqué reçu tant que photos et soumission
  /// ne sont pas confirmées.
  Future<void> markUnsureReceived(String clientMutationId) async {
    final existing = await _db.outboxByMutationId(clientMutationId);
    if (existing != null &&
        (existing.entity == 'producer' || existing.entity == 'dossier')) {
      final payload = jsonDecode(existing.payloadJson) as Map<String, dynamic>;
      if (payload['submitted'] != true) {
        await _tryResumeDossier(existing, payload);
        return;
      }
    }
    await markSent(clientMutationId);
  }

  Future<void> _tryResumeDossier(
      OutboxEntry entry, Map<String, dynamic> payload) async {
    var id = '${payload['dossierId'] ?? ''}'.trim();
    if (id.isEmpty) {
      try {
        final found = await recoverLostDossier(
          firstName: '${payload['firstName'] ?? ''}',
          lastName: '${payload['lastName'] ?? ''}',
          village: payload['village'] as String?,
          phone: payload['phone'] as String?,
          mutationId: entry.clientMutationId,
        );
        id = '${found?['dossierId'] ?? found?['id'] ?? ''}'.trim();
      } catch (_) {
        id = '';
      }
    }
    if (id.isNotEmpty) {
      try {
        await _client.get('/dossiers/$id');
        payload['dossierId'] = id;
        await _writePayload(entry.clientMutationId, payload);
        await _db.markOutbox(entry.id,
            status: 'pending', attempts: 0, clearNextAttempt: true);
        await flush();
        return;
      } catch (_) {
        // Dossier illisible : on laisse la saisie visible.
      }
    }
    await _db.markOutbox(entry.id,
        status: 'error',
        error: 'DOSSIER_ASK_COOP',
        attempts: entry.attempts,
        clearNextAttempt: true);
    await _afterWrite();
  }

  /// Relie la fiche locale au dossier serveur (photos depuis la fiche).
  void _linkProducerFiche(Map<String, dynamic> payload, String id) {
    if (id.isEmpty || !Get.isRegistered<SessionService>()) return;
    final session = Get.find<SessionService>();
    final localId =
        payload['localId'] as String? ?? payload['clientCode'] as String?;
    if (localId != null && localId.isNotEmpty) {
      session.reconcileLocalId(localId, id);
    }
    session.reconcileProducerCreate(payload: payload, remoteId: id);
  }

  /// Le technicien reconnaît le dossier retrouvé : photos puis soumission.
  Future<void> confirmFoundDossier(String clientMutationId) async {
    final existing = await _db.outboxByMutationId(clientMutationId);
    if (existing == null) return;
    final payload = jsonDecode(existing.payloadJson) as Map<String, dynamic>;
    payload.remove(_kTenant);
    payload.remove(_kAccount);
    final id =
        '${payload[_kFoundDossier] ?? payload['dossierId'] ?? ''}'.trim();
    if (id.isEmpty) return;
    payload['dossierId'] = id;
    payload.remove(_kFoundDossier);
    await _writePayload(clientMutationId, payload);
    _linkProducerFiche(payload, id);
    await _db.markOutbox(existing.id,
        status: 'pending', attempts: 0, clearNextAttempt: true);
    await _afterWrite();
    await flush();
  }

  /// Ce n'est pas ce dossier : en créer un nouveau, sans rattacher l'ancien.
  Future<void> rejectFoundDossier(String clientMutationId) async {
    final existing = await _db.outboxByMutationId(clientMutationId);
    if (existing == null) return;
    final payload = jsonDecode(existing.payloadJson) as Map<String, dynamic>;
    payload.remove(_kTenant);
    payload.remove(_kAccount);
    final id = '${payload[_kFoundDossier] ?? ''}'.trim();
    final rejected = [
      for (final x in (payload[_kRejectedDossiers] as List? ?? const [])) '$x'
    ];
    if (id.isNotEmpty && !rejected.contains(id)) rejected.add(id);
    payload[_kRejectedDossiers] = rejected;
    payload.remove(_kFoundDossier);
    payload.remove('dossierId');
    payload[_kPostAttempted] = false;
    await _writePayload(clientMutationId, payload);
    await _db.markOutbox(existing.id,
        status: 'pending', attempts: 0, clearNextAttempt: true);
    await _afterWrite();
    await flush();
  }

  /// Liste illisible après un envoi : renvoyer volontairement la saisie.
  Future<void> forceResendUnsure(String clientMutationId) async {
    final existing = await _db.outboxByMutationId(clientMutationId);
    if (existing == null) return;
    final payload = jsonDecode(existing.payloadJson) as Map<String, dynamic>;
    payload[_kPostAttempted] = false;
    payload.remove(_kSendAttempted);
    await _writePayload(clientMutationId, payload);
    await _db.markOutbox(existing.id,
        status: 'pending', attempts: 0, clearNextAttempt: true);
    await _afterWrite();
    await flush();
  }

  Future<bool> _dossierPhotosPending(String dossierId) async {
    for (final e in await _db.unfinishedOutbox()) {
      if (e.entity != 'dossier_document' || e.operation != 'upload') continue;
      final payload = jsonDecode(e.payloadJson);
      if (payload is! Map) continue;
      if ('${payload['dossierId'] ?? ''}' == dossierId) return true;
    }
    return false;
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

  /// Après envoi : retirer le n° de CNI de la saisie, sans le recopier.
  Future<void> _scrubSentCni(OutboxEntry entry) async {
    try {
      final raw = jsonDecode(entry.payloadJson);
      if (!payloadHasCni(raw)) return;
      final cleaned = stripCniDeep(raw);
      await _db.updateOutboxPayload(entry.id, jsonEncode(cleaned));
    } catch (e) {
      debugPrint('[ERROR][OutboxService.scrubSentCni] $e');
    }
  }

  /// Au démarrage : nettoyer les saisies déjà envoyées qui gardent encore un n°.
  Future<void> scrubSentCni() async {
    try {
      if (!_db.isAlive) return;
      for (final e in await _db.allSentOutbox()) {
        await _scrubSentCni(e);
      }
    } catch (e) {
      debugPrint('[ERROR][OutboxService.scrubSentCniAll] $e');
    }
  }

  /// Photo refusée parce que le dossier est déjà soumis : plus de ligne en attente.
  Future<bool> _dropSubmittedDossierPhoto(OutboxEntry entry, Object e) async {
    final submitted = e is ApiException && _dossierClosedError(e);
    if (!submitted) return false;
    if (entry.entity != 'producer_piece' &&
        entry.entity != 'producer' &&
        entry.entity != 'dossier_document' &&
        entry.entity != 'http') {
      return false;
    }
    // Une modification de dossier refusée n'est pas une photo : motif dans Sync.
    if (entry.entity == 'http' &&
        (_decodedPayload(entry) ?? const {})['filePath'] == null) {
      return false;
    }
    lastError.value =
        'Ce dossier est déjà soumis : les photos ne peuvent plus être ajoutées.';
    await _db.markOutbox(entry.id, status: 'sent', clearNextAttempt: true);
    return true;
  }
}
