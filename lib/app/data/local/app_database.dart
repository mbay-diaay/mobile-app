import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import 'local_cipher.dart';
import 'tables.dart';

part 'app_database.g.dart';

/// Identifiant d'origine d'une ligne d'outbox : retire le suffixe
/// `-<horodatage ms>` d'une reprise (13 chiffres, jamais un segment d'uuid).
String outboxBaseId(String clientMutationId) =>
    clientMutationId.replaceFirst(RegExp(r'-\d{13}$'), '');

@DriftDatabase(tables: [
  LocalProducers,
  OutboxEntries,
  LocalCommerce,
  LocalPlots,
  LocalCropPlans,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ??
            driftDatabase(
              name: 'mbay_diaay_tech',
              web: DriftWebOptions(
                sqlite3Wasm: Uri.parse('sqlite3.wasm'),
                driftWorker: Uri.parse('drift_worker.js'),
              ),
            ));

  var _alive = true;
  bool get isAlive => _alive;

  @override
  Future<void> close() {
    _alive = false;
    return super.close();
  }

  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        beforeOpen: (details) async {
          await _secureDelete();
          // Valeurs encore en clair (écrites avant le chiffrement, ou sans
          // clé) : chiffrées à l'ouverture. Sans effet quand tout l'est.
          if (!details.wasCreated) await sealExistingRows();
          await repairMisattributedTechnicianOutbox();
        },
        // Tout ou rien, et rejouable : une migration coupée (app tuée,
        // batterie) laisse `user_version` à l'ancienne valeur ; la suivante
        // repasse sur ce qui est déjà fait sans erreur ni perte.
        onUpgrade: (m, from, to) => transaction(() async {
          if (from < 2) {
            await m.createTable(localCommerce);
          } else if (from < 3) {
            await _addColumnOnce(m, localCommerce, localCommerce.tenantId);
          }
          if (from < 3) {
            await _addColumnOnce(m, localProducers, localProducers.tenantId);
          }
          if (from < 4) {
            await m.createTable(localPlots);
          }
          if (from < 5) {
            await m.createTable(localCropPlans);
            await _addColumnOnce(m, outboxEntries, outboxEntries.attempts);
            await _addColumnOnce(m, outboxEntries, outboxEntries.nextAttemptAt);
          }
          if (from < 6) {
            await _addColumnOnce(m, outboxEntries, outboxEntries.accountId);
            // Tables déjà présentes avant v6 : ajouter accountId puis recréer
            // pour appliquer les nouvelles clés primaires.
            if (from >= 4) {
              await _addColumnOnce(m, localPlots, localPlots.accountId);
              await _recreateLocalPlotsV6();
            }
            if (from >= 5) {
              await _addColumnOnce(m, localCropPlans, localCropPlans.accountId);
              await _recreateLocalCropPlansV6();
            }
          }
          if (from < 7 && from >= 4) {
            await _addColumnOnce(m, localPlots, localPlots.origin);
          }
          if (from < 8) await sealExistingRows();
        }),
      );

  /// Chiffre les données personnelles encore en clair (noms, téléphones,
  /// villages, position et contour des parcelles,
  /// file d'envoi, journal ventes / charges), sans toucher à ce qui l'est déjà.
  /// Seules les lignes à chiffrer sont lues : rapide quand tout l'est.
  Future<void> sealExistingRows() async {
    if (!LocalCipher.ready) return;
    Future<void> seal(
        String table, String idColumn, List<String> columns) async {
      final plain = columns
          .map((c) => "($c <> '' AND $c NOT LIKE '${LocalCipher.sqlPattern}')")
          .join(' OR ');
      final rows = await customSelect(
        'SELECT $idColumn AS id, ${columns.join(', ')} FROM $table '
        'WHERE $plain',
      ).get();
      for (final row in rows) {
        final sets = <String>[];
        final values = <Variable>[];
        for (final column in columns) {
          // Coordonnées d'une ancienne base : nombres, pas du texte.
          final value = row.data[column]?.toString();
          if (value == null || value.isEmpty || LocalCipher.isSealed(value)) {
            continue;
          }
          sets.add('$column = ?');
          values.add(Variable<String>(LocalCipher.seal(value)));
        }
        if (sets.isEmpty) continue;
        await customUpdate(
          'UPDATE $table SET ${sets.join(', ')} WHERE $idColumn = ?',
          variables: [...values, Variable(row.data['id'])],
          updates: {},
        );
      }
    }

    await seal('local_producers', 'client_id',
        ['first_name', 'last_name', 'phone', 'village']);
    await seal('local_plots', 'rowid', ['lat', 'lng', 'contour_json', 'label']);
    await seal('outbox_entries', 'id', ['payload_json']);
    await seal('local_commerce', 'id', ['label', 'producer_name']);
  }

  Future<List<Map<String, Object?>>> _tableInfo(String table) async => [
        for (final r in await customSelect('PRAGMA table_info("$table")').get())
          r.data
      ];

  Future<void> _addColumnOnce(
      Migrator m, TableInfo table, GeneratedColumn column) async {
    final info = await _tableInfo(table.actualTableName);
    if (info.any((c) => c['name'] == column.name)) return;
    await m.addColumn(table, column);
  }

  /// Clé primaire déjà passée à `account_id` (recréation v6 déjà faite).
  Future<bool> _keyedByAccount(String table) async {
    final info = await _tableInfo(table);
    return info
        .any((c) => c['name'] == 'account_id' && ((c['pk'] as int?) ?? 0) > 0);
  }

  /// Marque (en-tête `application_id`) d'une base déjà compactée une fois.
  /// Pas de table ni de migration : `user_version` reste à drift.
  static const _vacuumedMarker = 0x4D444431;

  /// Données effacées remplies de zéros (CNI retirée après envoi).
  /// Un échec (ex. stockage web) n'empêche jamais l'ouverture.
  Future<void> _secureDelete() async {
    try {
      await customStatement('PRAGMA secure_delete = ON');
    } catch (e) {
      debugPrint('[ERROR][AppDatabase.secureDelete] $e');
    }
  }

  /// `VACUUM` unique pour vider l'espace libre des bases plus anciennes, hors
  /// ouverture (lancé après le démarrage) : une grosse base ne retarde ni ne
  /// bloque l'ouverture. `true` si la base est déjà compactée ou vient de
  /// l'être.
  Future<bool> compactOnce() async {
    if (!_alive) return false;
    try {
      final row = await customSelect('PRAGMA application_id').getSingleOrNull();
      final id = row?.data.values.firstOrNull;
      if (id == _vacuumedMarker) return true;
      await customStatement('VACUUM');
      await customStatement('PRAGMA application_id = $_vacuumedMarker');
      return true;
    } catch (e) {
      debugPrint('[ERROR][AppDatabase.compactOnce] $e');
      return false;
    }
  }

  Future<void> _recreateLocalPlotsV6() async {
    if (await _keyedByAccount('local_plots')) return;
    await customStatement('DROP TABLE IF EXISTS local_plots_v6');
    await customStatement('''
CREATE TABLE local_plots_v6 (
  client_id TEXT NOT NULL,
  owner_client_id TEXT NOT NULL,
  owner_remote_id TEXT NULL,
  remote_id TEXT NULL,
  code TEXT NOT NULL,
  area_ha REAL NOT NULL DEFAULT 0.0,
  lat REAL NULL,
  lng REAL NULL,
  contour_json TEXT NOT NULL DEFAULT '[]',
  status TEXT NOT NULL DEFAULT '',
  status_bg INTEGER NOT NULL DEFAULT 0,
  status_ink INTEGER NOT NULL DEFAULT 0,
  crops TEXT NOT NULL DEFAULT '',
  label TEXT NULL,
  sync_status TEXT NOT NULL DEFAULT 'pending',
  tenant_id TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL,
  account_id TEXT NOT NULL DEFAULT '',
  PRIMARY KEY (client_id, account_id)
)''');
    await customStatement('''
INSERT INTO local_plots_v6 (
  client_id, owner_client_id, owner_remote_id, remote_id, code, area_ha,
  lat, lng, contour_json, status, status_bg, status_ink, crops, label,
  sync_status, tenant_id, updated_at, account_id
)
SELECT
  client_id, owner_client_id, owner_remote_id, remote_id, code, area_ha,
  lat, lng, contour_json, status, status_bg, status_ink, crops, label,
  sync_status, tenant_id, updated_at, IFNULL(account_id, '')
FROM local_plots''');
    await customStatement('DROP TABLE local_plots');
    await customStatement('ALTER TABLE local_plots_v6 RENAME TO local_plots');
  }

  Future<void> _recreateLocalCropPlansV6() async {
    if (await _keyedByAccount('local_crop_plans')) return;
    await customStatement('DROP TABLE IF EXISTS local_crop_plans_v6');
    await customStatement('''
CREATE TABLE local_crop_plans_v6 (
  plot_code TEXT NOT NULL,
  season INTEGER NOT NULL,
  crops_json TEXT NOT NULL DEFAULT '[]',
  owner_client_id TEXT NOT NULL DEFAULT '',
  sync_status TEXT NOT NULL DEFAULT 'pending',
  tenant_id TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL,
  account_id TEXT NOT NULL DEFAULT '',
  PRIMARY KEY (plot_code, season, tenant_id, account_id)
)''');
    await customStatement('''
INSERT INTO local_crop_plans_v6 (
  plot_code, season, crops_json, owner_client_id, sync_status,
  tenant_id, updated_at, account_id
)
SELECT
  plot_code, season, crops_json, owner_client_id, sync_status,
  tenant_id, updated_at, IFNULL(account_id, '')
FROM local_crop_plans''');
    await customStatement('DROP TABLE local_crop_plans');
    await customStatement(
        'ALTER TABLE local_crop_plans_v6 RENAME TO local_crop_plans');
  }

  Future<List<OutboxEntry>> pendingOutbox() => (select(outboxEntries)
        ..where((t) => t.status.equals('pending') | t.status.equals('error'))
        ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
      .get();

  /// Entrées encore à traiter, y compris celles en backoff ou mortes.
  Future<List<OutboxEntry>> unfinishedOutbox() => (select(outboxEntries)
        ..where((t) =>
            t.status.equals('pending') |
            t.status.equals('error') |
            t.status.equals('dead'))
        ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
      .get();

  /// Contenu des saisies dont les photos servent encore : pas envoyées, ou
  /// refusées depuis moins de 7 jours (à corriger).
  Future<List<String>> payloadsKeepingPhotos() async {
    final limit = DateTime.now().subtract(const Duration(days: 7));
    final rows = await (select(outboxEntries)
          ..where((t) =>
              t.status.isNotIn(['sent', 'refused']) |
              (t.status.equals('refused') &
                  t.updatedAt.isBiggerThanValue(limit))))
        .get();
    return [for (final e in rows) e.payloadJson];
  }

  /// Dernières mutations déjà reçues par le serveur, pour l’écran Sync.
  Future<List<OutboxEntry>> recentSentOutbox({int limit = 20}) =>
      (select(outboxEntries)
            ..where((t) => t.status.equals('sent'))
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
            ..limit(limit))
          .get();

  /// Toutes les saisies terminées (envoyées, remplacées, refusées), pour
  /// retirer une CNI restante.
  Future<List<OutboxEntry>> allSentOutbox() => (select(outboxEntries)
        ..where((t) =>
            t.status.equals('sent') |
            t.status.equals('replaced') |
            t.status.equals('refused')))
      .get();

  Future<OutboxEntry?> outboxByMutationId(String clientMutationId) =>
      (select(outboxEntries)
            ..where((t) => t.clientMutationId.equals(clientMutationId)))
          .getSingleOrNull();

  /// Lignes encore à envoyer pour [clientMutationId] : la ligne elle-même, ou
  /// sa reprise `id-<horodatage>` créée une fois l'originale envoyée.
  /// Les plus anciennes d'abord.
  Future<List<OutboxEntry>> openOutboxFor(String clientMutationId) async {
    final rows = await (select(outboxEntries)
          ..where((t) =>
              (t.clientMutationId.equals(clientMutationId) |
                  t.clientMutationId.like('$clientMutationId-%')) &
              t.status.isIn(const ['pending', 'error', 'dead']))
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    return [
      for (final e in rows)
        if (outboxBaseId(e.clientMutationId) == clientMutationId) e,
    ];
  }

  /// Saisies refusées par le serveur pour [clientMutationId] (et ses reprises).
  Future<List<OutboxEntry>> refusedOutboxFor(String clientMutationId) async {
    final rows = await (select(outboxEntries)
          ..where((t) =>
              (t.clientMutationId.equals(clientMutationId) |
                  t.clientMutationId.like('$clientMutationId-%')) &
              t.status.equals('refused')))
        .get();
    return [
      for (final e in rows)
        if (outboxBaseId(e.clientMutationId) == clientMutationId) e,
    ];
  }

  /// Toutes les lignes, quel que soit leur état (ids serveur déjà rattachés).
  Future<List<OutboxEntry>> allOutboxOf(String entity) =>
      (select(outboxEntries)..where((t) => t.entity.equals(entity))).get();

  Future<void> enqueueOutbox({
    required String clientMutationId,
    required String entity,
    required String operation,
    required String payloadJson,
    String accountId = '',
  }) {
    final now = DateTime.now();
    return into(outboxEntries).insert(
      OutboxEntriesCompanion.insert(
        clientMutationId: clientMutationId,
        entity: entity,
        operation: operation,
        payloadJson: payloadJson,
        createdAt: now,
        updatedAt: now,
        accountId: Value(accountId),
      ),
    );
  }

  /// Met à jour une mutation encore ouverte, sinon l'insère.
  Future<void> upsertPendingOutbox({
    required String clientMutationId,
    required String entity,
    required String operation,
    required String payloadJson,
    String accountId = '',
  }) async {
    final open = await openOutboxFor(clientMutationId);
    final existing = open.isNotEmpty
        ? open.last
        : await outboxByMutationId(clientMutationId);
    if (existing == null) {
      await enqueueOutbox(
        clientMutationId: clientMutationId,
        entity: entity,
        operation: operation,
        payloadJson: payloadJson,
        accountId: accountId,
      );
      return;
    }
    // `skipped` : anciennes lignes déjà en base, encore lues pour ne pas les rejouer.
    // `refused` : la saisie refusée reste à part, jamais mêlée à la nouvelle.
    if (existing.status == 'sent' ||
        existing.status == 'skipped' ||
        existing.status == 'refused') {
      await enqueueOutbox(
        clientMutationId:
            '$clientMutationId-${DateTime.now().millisecondsSinceEpoch}',
        entity: entity,
        operation: operation,
        payloadJson: payloadJson,
        accountId: accountId,
      );
      return;
    }
    await (update(outboxEntries)..where((t) => t.id.equals(existing.id))).write(
      OutboxEntriesCompanion(
        payloadJson: Value(payloadJson),
        status: const Value('pending'),
        lastError: const Value(null),
        nextAttemptAt: const Value(null),
        updatedAt: Value(DateTime.now()),
        // Toujours écrire le compte résolu : vide = rester sans propriétaire.
        accountId: Value(accountId),
      ),
    );
  }

  Future<void> markOutbox(
    int id, {
    required String status,
    String? error,
    int? attempts,
    DateTime? nextAttemptAt,
    bool clearNextAttempt = false,
  }) {
    return (update(outboxEntries)..where((t) => t.id.equals(id))).write(
      OutboxEntriesCompanion(
        status: Value(status),
        lastError: Value(error),
        attempts: attempts == null ? const Value.absent() : Value(attempts),
        nextAttemptAt: clearNextAttempt
            ? const Value(null)
            : (nextAttemptAt == null
                ? const Value.absent()
                : Value(nextAttemptAt)),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Met à jour le JSON d'une entrée encore ouverte (reprise de dossier, etc.).
  Future<void> updateOutboxPayload(int id, String payloadJson) {
    return (update(outboxEntries)..where((t) => t.id.equals(id))).write(
      OutboxEntriesCompanion(
        payloadJson: Value(payloadJson),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> upsertProducer(LocalProducersCompanion row) =>
      into(localProducers).insertOnConflictUpdate(row);

  /// Fiches de la coopérative [tenantId] (toutes si aucune n'est choisie).
  Future<List<LocalProducer>> allProducers({String? tenantId}) {
    final query = select(localProducers);
    if (tenantId != null) query.where((t) => t.tenantId.equals(tenantId));
    return query.get();
  }

  /// Rattache à [tenantId] ce qui a été saisi avant le choix d'une coopérative.
  Future<void> adoptUntagged(String tenantId) async {
    await (update(localProducers)..where((t) => t.tenantId.equals('')))
        .write(LocalProducersCompanion(tenantId: Value(tenantId)));
    await (update(localCommerce)..where((t) => t.tenantId.equals('')))
        .write(LocalCommerceCompanion(tenantId: Value(tenantId)));
    await (update(localPlots)..where((t) => t.tenantId.equals('')))
        .write(LocalPlotsCompanion(tenantId: Value(tenantId)));
    await (update(localCropPlans)..where((t) => t.tenantId.equals('')))
        .write(LocalCropPlansCompanion(tenantId: Value(tenantId)));
  }

  /// Fiche envoyée alors qu'une autre coopérative était affichée.
  Future<void> markProducerSent(String code, String remoteId) =>
      (update(localProducers)..where((t) => t.code.equals(code))).write(
          LocalProducersCompanion(
              remoteId: Value(remoteId), isNew: const Value(false)));

  Future<int> insertCommerce(LocalCommerceCompanion row) =>
      into(localCommerce).insert(row);

  Future<List<LocalCommerceData>> allCommerce({String? tenantId}) {
    final query = select(localCommerce)
      ..orderBy([(t) => OrderingTerm.desc(t.at)]);
    if (tenantId != null) query.where((t) => t.tenantId.equals(tenantId));
    return query.get();
  }

  Future<void> upsertPlot(LocalPlotsCompanion row) =>
      into(localPlots).insertOnConflictUpdate(row);

  Future<List<LocalPlot>> allPlots({String? tenantId, String? accountId}) {
    final query = select(localPlots)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    if (tenantId != null) query.where((t) => t.tenantId.equals(tenantId));
    if (accountId != null) {
      // Technicien (accountId vide) : jamais les parcelles MOI.
      // Producteur : ses parcelles MOI, plus les parcelles technicien.
      if (accountId.isEmpty) {
        query.where((t) => t.ownerClientId.equals('MOI').not());
      } else {
        query.where((t) =>
            t.ownerClientId.equals('MOI').not() |
            t.accountId.equals(accountId));
      }
    }
    return query.get();
  }

  Future<List<LocalPlot>> plotsForOwner(String ownerClientId,
      {String? tenantId, String? accountId, bool includeUnassigned = false}) {
    final query = select(localPlots)
      ..where((t) => t.ownerClientId.equals(ownerClientId))
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    if (tenantId != null) query.where((t) => t.tenantId.equals(tenantId));
    if (accountId != null) {
      if (includeUnassigned && ownerClientId == 'MOI') {
        query.where(
            (t) => t.accountId.equals(accountId) | t.accountId.equals(''));
      } else {
        query.where((t) => t.accountId.equals(accountId));
      }
    }
    return query.get();
  }

  Future<LocalPlot?> plotByClientId(String clientId,
      {String? accountId}) async {
    final query = select(localPlots)..where((t) => t.clientId.equals(clientId));
    if (accountId != null) {
      query.where((t) => t.accountId.equals(accountId));
    }
    final rows = await query.get();
    if (rows.length == 1) return rows.single;
    return null;
  }

  /// Parcelle du compte, sinon la ligne `MOI` encore sans propriétaire.
  Future<LocalPlot?> plotByClientIdForAccount(String clientId,
      {required String accountId}) async {
    final owned = await plotByClientId(clientId, accountId: accountId);
    if (owned != null) return owned;
    if (accountId.isEmpty) return null;
    final legacy = await plotByClientId(clientId, accountId: '');
    if (legacy != null && legacy.ownerClientId == 'MOI') return legacy;
    return null;
  }

  Future<LocalPlot?> plotByCode(String code, {String? accountId}) async {
    final query = select(localPlots)..where((t) => t.code.equals(code));
    if (accountId != null) {
      query.where((t) => t.accountId.equals(accountId));
    }
    final rows = await query.get();
    if (rows.length == 1) return rows.single;
    return null;
  }

  Future<List<LocalPlot>> plotsWithClientId(String clientId) =>
      (select(localPlots)..where((t) => t.clientId.equals(clientId))).get();

  Future<List<LocalPlot>> plotsWithCode(String code) =>
      (select(localPlots)..where((t) => t.code.equals(code))).get();

  Future<void> markPlotSent(String clientId, String remoteId,
      {String? accountId}) {
    final q = update(localPlots)..where((t) => t.clientId.equals(clientId));
    if (accountId != null) q.where((t) => t.accountId.equals(accountId));
    return q.write(
      LocalPlotsCompanion(
        remoteId: Value(remoteId),
        syncStatus: const Value('synced'),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> setPlotSyncStatus(String clientId, String status,
      {String? accountId}) {
    final q = update(localPlots)..where((t) => t.clientId.equals(clientId));
    if (accountId != null) q.where((t) => t.accountId.equals(accountId));
    return q.write(
      LocalPlotsCompanion(
        syncStatus: Value(status),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> setPlotOwnerRemote(String ownerClientId, String ownerRemoteId) =>
      (update(localPlots)..where((t) => t.ownerClientId.equals(ownerClientId)))
          .write(LocalPlotsCompanion(
        ownerRemoteId: Value(ownerRemoteId),
        updatedAt: Value(DateTime.now()),
      ));

  /// Après validation du dossier : les parcelles suivent le code officiel.
  Future<void> reassignPlotOwner({
    required String fromOwner,
    required String toOwner,
    String? ownerRemoteId,
  }) =>
      (update(localPlots)..where((t) => t.ownerClientId.equals(fromOwner)))
          .write(LocalPlotsCompanion(
        ownerClientId: Value(toOwner),
        ownerRemoteId:
            ownerRemoteId == null ? const Value.absent() : Value(ownerRemoteId),
        updatedAt: Value(DateTime.now()),
      ));

  Future<void> deletePlot(String clientId, {String? accountId}) {
    final q = delete(localPlots)..where((t) => t.clientId.equals(clientId));
    if (accountId != null) q.where((t) => t.accountId.equals(accountId));
    return q.go();
  }

  /// Parcelles et cultures d'un propriétaire (ex. `MOI` d'un compte).
  Future<void> deletePlotsForOwner(String ownerClientId,
      {String? accountId}) async {
    final rows = await plotsForOwner(ownerClientId, accountId: accountId);
    for (final r in rows) {
      await deleteCropPlans(r.code, accountId: r.accountId);
      await deletePlot(r.clientId, accountId: r.accountId);
    }
  }

  static const _producerOnlyEntities = {
    'me_expense',
    'me_sale',
    'me_campaign',
    'me_plan',
    'me_producer',
    'me_piece',
    'dossier',
    'me_correction',
  };

  Map<String, dynamic>? _payloadMap(String payloadJson) {
    try {
      final m = jsonDecode(payloadJson);
      if (m is Map) return Map<String, dynamic>.from(m);
    } catch (_) {
      // Payload illisible : on ignore cette ligne, sans bloquer la file.
    }
    return null;
  }

  /// Profil du compte connecté (`PATCH /me`), technicien ou producteur.
  bool _isOwnProfilePatch(OutboxEntry e) {
    if (e.entity != 'http') return false;
    final m = _payloadMap(e.payloadJson);
    final path = '${m?['path'] ?? ''}';
    return path == '/me' || path == '/users/me/preferences';
  }

  /// Mutation producteur : `/me/*`, dossier d'adhésion, parcelle ou cultures MOI.
  /// Les cultures technicien et les pièces d'une création de fiche restent technicien.
  Future<bool> isProducerScopedOutbox(OutboxEntry e) async {
    if (_producerOnlyEntities.contains(e.entity)) return true;
    final m = _payloadMap(e.payloadJson);
    if (e.entity == 'plot') {
      if (m?['ownerClientId'] == 'MOI') return true;
      final path = '${m?['path'] ?? ''}';
      if (path.startsWith('/me/')) return true;
      final clientId = '${m?['plotClientId'] ?? m?['clientId'] ?? ''}'.trim();
      final plotCode = '${m?['plotCode'] ?? ''}'.trim();
      if (clientId.isEmpty && plotCode.isEmpty) return false;
      final rows = <LocalPlot>[
        if (clientId.isNotEmpty) ...await plotsWithClientId(clientId),
        if (plotCode.isNotEmpty) ...await plotsWithCode(plotCode),
      ];
      final tech = rows.where((r) => r.ownerClientId != 'MOI');
      final moi = rows.where((r) => r.ownerClientId == 'MOI');
      if (tech.isNotEmpty && moi.isEmpty) return false;
      if (moi.isNotEmpty && tech.isEmpty) return true;
      return false;
    }
    if (e.entity == 'crops') {
      final owner = '${m?['ownerClientId'] ?? ''}'.trim();
      if (owner == 'MOI') return true;
      if (owner.isNotEmpty) return false;
      final plotCode = '${m?['plotCode'] ?? m?['plotClientId'] ?? ''}'.trim();
      if (plotCode.isEmpty) return false;
      final plans = await cropPlansForPlot(plotCode);
      final planTech = plans.where((r) => r.ownerClientId != 'MOI');
      final planMoi = plans.where((r) => r.ownerClientId == 'MOI');
      if (planTech.isNotEmpty && planMoi.isEmpty) return false;
      if (planMoi.isNotEmpty && planTech.isEmpty) return true;
      final plots = await plotsWithCode(plotCode);
      final tech = plots.where((r) => r.ownerClientId != 'MOI');
      final moi = plots.where((r) => r.ownerClientId == 'MOI');
      if (tech.isNotEmpty && moi.isEmpty) return false;
      if (moi.isNotEmpty && tech.isEmpty) return true;
      return false;
    }
    if (e.entity == 'dossier_document') {
      if (e.clientMutationId.startsWith('dossier-doc:')) return true;
      final tagged = '${m?['_account'] ?? ''}';
      return tagged.isNotEmpty;
    }
    return false;
  }

  String? producerAccountHint(OutboxEntry e) {
    if (e.accountId.isNotEmpty) return e.accountId;
    final m = _payloadMap(e.payloadJson);
    for (final k in ['_account', 'accountId', 'userId', 'producerUserId']) {
      final tagged = '${m?[k] ?? ''}'.trim();
      if (tagged.isNotEmpty) return tagged;
    }
    return null;
  }

  /// Visible pour le rôle courant. Les lignes producteur sans propriétaire
  /// restent visibles côté producteur, sans être envoyées.
  Future<bool> outboxVisibleTo({
    required OutboxEntry entry,
    required bool producerSession,
    required String accountId,
  }) async {
    if (_isOwnProfilePatch(entry)) return true;
    final producerScoped = await isProducerScopedOutbox(entry);
    if (!producerSession) return !producerScoped;
    if (!producerScoped) return false;
    return entry.accountId.isEmpty || entry.accountId == accountId;
  }

  /// Envoyable sous le JWT courant. Une ligne producteur sans compte attribué
  /// ne part sous aucun JWT.
  Future<bool> outboxSendableBy({
    required OutboxEntry entry,
    required bool producerSession,
    required String accountId,
  }) async {
    if (_isOwnProfilePatch(entry)) {
      if (!producerSession) return entry.accountId.isEmpty;
      return accountId.isNotEmpty &&
          (entry.accountId.isEmpty || entry.accountId == accountId);
    }
    final producerScoped = await isProducerScopedOutbox(entry);
    if (!producerSession) {
      return !producerScoped && entry.accountId.isEmpty;
    }
    if (!producerScoped || accountId.isEmpty) return false;
    if (entry.accountId == accountId) return true;
    final hint = producerAccountHint(entry);
    return hint == accountId;
  }

  /// Attribue seulement les lignes dont le payload prouve le compte.
  /// Un identifiant unique mémorisé après coup n'est pas une preuve.
  Future<void> stampProducerAccount(String accountId) async {
    if (accountId.isEmpty) return;
    final open = await unfinishedOutbox();
    for (final e in open) {
      if (e.accountId.isNotEmpty) continue;
      if (!await isProducerScopedOutbox(e)) continue;
      final hint = producerAccountHint(e);
      if (hint != accountId) continue;
      await (update(outboxEntries)..where((t) => t.id.equals(e.id)))
          .write(OutboxEntriesCompanion(accountId: Value(accountId)));
    }
  }

  /// Après confirmation explicite : attribue les saisies producteur sans preuve.
  /// Une ligne dont le payload prouve un autre compte n'est jamais attribuée.
  Future<void> confirmUnattributedProducerData(String accountId) async {
    if (accountId.isEmpty) return;
    final open = await unfinishedOutbox();
    for (final e in open) {
      if (e.accountId.isNotEmpty) continue;
      if (!await isProducerScopedOutbox(e)) continue;
      final hint = producerAccountHint(e);
      if (hint != null && hint != accountId) continue;
      await (update(outboxEntries)..where((t) => t.id.equals(e.id)))
          .write(OutboxEntriesCompanion(accountId: Value(accountId)));
    }
    await (update(localPlots)
          ..where(
              (t) => t.ownerClientId.equals('MOI') & t.accountId.equals('')))
        .write(LocalPlotsCompanion(accountId: Value(accountId)));
    await (update(localCropPlans)
          ..where(
              (t) => t.ownerClientId.equals('MOI') & t.accountId.equals('')))
        .write(LocalCropPlansCompanion(accountId: Value(accountId)));
  }

  /// Répare un stamp trop large (v6 / `5d97641`) : une ligne technicien
  /// taguée d'un compte producteur redevient envoyable par le technicien.
  Future<void> repairMisattributedTechnicianOutbox() async {
    final rows = await select(outboxEntries).get();
    for (final e in rows) {
      if (e.accountId.isEmpty) continue;
      // Contenu illisible (clé absente) : rien ne prouve une erreur de compte.
      if (e.payloadJson.isEmpty) continue;
      if (await isProducerScopedOutbox(e)) continue;
      await (update(outboxEntries)..where((t) => t.id.equals(e.id)))
          .write(const OutboxEntriesCompanion(accountId: Value('')));
    }
  }

  /// Ligne producteur sans compte, confirmable par [accountId].
  /// Une preuve payload d'un autre compte n'est pas confirmable ici.
  Future<bool> isConfirmableUnattributed(
      OutboxEntry e, String accountId) async {
    if (e.accountId.isNotEmpty) return false;
    if (!await isProducerScopedOutbox(e)) return false;
    final hint = producerAccountHint(e);
    return hint == null || hint == accountId;
  }

  Future<bool> hasUnattributedProducerData({String? accountId}) async {
    for (final e in await unfinishedOutbox()) {
      if (accountId == null || accountId.isEmpty) {
        if (e.accountId.isEmpty && await isProducerScopedOutbox(e)) return true;
      } else if (await isConfirmableUnattributed(e, accountId)) {
        return true;
      }
    }
    final plots = await (select(localPlots)
          ..where(
              (t) => t.ownerClientId.equals('MOI') & t.accountId.equals('')))
        .get();
    if (plots.isNotEmpty) return true;
    final crops = await (select(localCropPlans)
          ..where(
              (t) => t.ownerClientId.equals('MOI') & t.accountId.equals('')))
        .get();
    return crops.isNotEmpty;
  }

  /// Parcelle `MOI` encore sans compte, pour [clientId] ou [code].
  Future<bool> moiPlotUnassigned(String id) async {
    if (id.isEmpty) return false;
    final byId = await plotByClientId(id, accountId: '');
    if (byId != null && byId.ownerClientId == 'MOI') return true;
    final byCode = await plotByCode(id, accountId: '');
    return byCode != null && byCode.ownerClientId == 'MOI';
  }

  Future<bool> moiCropsUnassigned(String plotCode) async {
    if (plotCode.isEmpty) return false;
    final plans = await cropPlansForPlot(plotCode);
    return plans.any((p) => p.ownerClientId == 'MOI' && p.accountId.isEmpty);
  }

  Future<void> deleteProducerRow(String code) => (delete(localProducers)
        ..where((t) => t.code.equals(code) | t.clientId.equals(code)))
      .go();

  /// Ancienne ligne créée avec le code serveur comme clé, après un premier enregistrement local.
  Future<void> deleteProducerClientId(String clientId) =>
      (delete(localProducers)..where((t) => t.clientId.equals(clientId))).go();

  Future<List<OutboxEntry>> recentRefusedOutbox({int limit = 20}) =>
      (select(outboxEntries)
            ..where((t) => t.status.equals('refused'))
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
            ..limit(limit))
          .get();

  /// Annule les mutations encore ouvertes dont le payload contient [needle]
  /// (ex. parcelle jamais envoyée, puis supprimée), sauf celles de [except].
  Future<int> cancelPendingContaining(String needle,
      {Set<String> except = const {}}) async {
    // Contenu chiffré : la recherche se fait après lecture, pas en SQL.
    final ids = [
      for (final e in await (select(outboxEntries)
            ..where((t) =>
                t.clientMutationId.isNotIn(except) &
                (t.status.equals('pending') | t.status.equals('error'))))
          .get())
        if (e.payloadJson.contains(needle)) e.id
    ];
    if (ids.isEmpty) return 0;
    return (update(outboxEntries)..where((t) => t.id.isIn(ids)))
        .write(OutboxEntriesCompanion(
      status: const Value('sent'),
      lastError: const Value('annulé localement'),
      updatedAt: Value(DateTime.now()),
    ));
  }

  /// Annule seulement les envois de période, sans toucher aux plans.
  Future<int> cancelPendingCampaign(String localId) async {
    final ids = [
      for (final e in await (select(outboxEntries)
            ..where((t) =>
                t.entity.equals('me_campaign') &
                (t.status.equals('pending') | t.status.equals('error'))))
          .get())
        if (e.payloadJson.contains(localId)) e.id
    ];
    if (ids.isEmpty) return 0;
    return (update(outboxEntries)..where((t) => t.id.isIn(ids)))
        .write(OutboxEntriesCompanion(
      status: const Value('refused'),
      lastError: const Value('période refusée'),
      updatedAt: Value(DateTime.now()),
    ));
  }

  Future<void> upsertCropPlan(LocalCropPlansCompanion row) =>
      into(localCropPlans).insertOnConflictUpdate(row);

  Future<List<LocalCropPlan>> allCropPlans(
      {String? tenantId, String? accountId}) {
    final query = select(localCropPlans);
    if (tenantId != null) query.where((t) => t.tenantId.equals(tenantId));
    if (accountId != null) {
      if (accountId.isEmpty) {
        query.where((t) => t.ownerClientId.equals('MOI').not());
      } else {
        // Producteur : ses cultures MOI, les cultures technicien, et les
        // plans MOI encore sans propriétaire (en attente de confirmation).
        query.where((t) =>
            t.ownerClientId.equals('MOI').not() |
            t.accountId.equals(accountId) |
            (t.ownerClientId.equals('MOI') & t.accountId.equals('')));
      }
    }
    return query.get();
  }

  Future<List<LocalCropPlan>> cropPlansForPlot(String plotCode,
      {String? tenantId}) {
    final query = select(localCropPlans)
      ..where((t) => t.plotCode.equals(plotCode));
    if (tenantId != null) query.where((t) => t.tenantId.equals(tenantId));
    return query.get();
  }

  Future<Set<String>> pendingCropPlotCodes({String? tenantId}) async {
    final rows = await allCropPlans(tenantId: tenantId);
    return {
      for (final r in rows)
        if (r.syncStatus != 'synced') r.plotCode,
    };
  }

  Future<void> markCropPlansSynced(String plotCode,
      {String? tenantId, String? accountId}) {
    final q = update(localCropPlans)..where((t) => t.plotCode.equals(plotCode));
    if (tenantId != null) q.where((t) => t.tenantId.equals(tenantId));
    if (accountId != null) q.where((t) => t.accountId.equals(accountId));
    return q.write(LocalCropPlansCompanion(
      syncStatus: const Value('synced'),
      updatedAt: Value(DateTime.now()),
    ));
  }

  Future<void> deleteCropPlans(String plotCode,
      {String? tenantId, String? accountId}) {
    final q = delete(localCropPlans)..where((t) => t.plotCode.equals(plotCode));
    if (tenantId != null) q.where((t) => t.tenantId.equals(tenantId));
    if (accountId != null) q.where((t) => t.accountId.equals(accountId));
    return q.go();
  }

  /// Saisies non envoyées du compte qui part ([mine]) et des autres comptes
  /// du téléphone ([others]).
  Future<({int mine, int others})> unsentByOwner({
    required bool producerSession,
    required String accountId,
  }) async {
    var mine = 0;
    var others = 0;
    for (final e in await unfinishedOutbox()) {
      if (await outboxSendableBy(
          entry: e, producerSession: producerSession, accountId: accountId)) {
        mine++;
      } else {
        others++;
      }
    }
    return (mine: mine, others: others);
  }

  /// Efface les données du compte qui part. Les saisies des autres comptes
  /// restent en file : elles ne partent que sous leur propre compte.
  /// Renvoie le nombre de saisies non envoyées gardées.
  Future<int> clearAccount({
    required bool producerSession,
    required String accountId,
  }) async {
    var kept = 0;
    for (final e in await select(outboxEntries).get()) {
      if (await outboxSendableBy(
          entry: e, producerSession: producerSession, accountId: accountId)) {
        await (delete(outboxEntries)..where((t) => t.id.equals(e.id))).go();
      } else if (const ['pending', 'error', 'dead'].contains(e.status)) {
        kept++;
      }
    }
    if (producerSession) {
      if (accountId.isNotEmpty) {
        await (delete(localPlots)..where((t) => t.accountId.equals(accountId)))
            .go();
        await (delete(localCropPlans)
              ..where((t) => t.accountId.equals(accountId)))
            .go();
      } else {
        await (delete(localPlots)
              ..where((t) =>
                  t.accountId.equals('') & t.ownerClientId.equals('MOI')))
            .go();
        await (delete(localCropPlans)
              ..where((t) =>
                  t.accountId.equals('') & t.ownerClientId.equals('MOI')))
            .go();
      }
      return kept;
    }
    await delete(localProducers).go();
    await delete(localCommerce).go();
    await (delete(localPlots)
          ..where((t) =>
              t.accountId.equals('') & t.ownerClientId.equals('MOI').not()))
        .go();
    await (delete(localCropPlans)
          ..where((t) =>
              t.accountId.equals('') & t.ownerClientId.equals('MOI').not()))
        .go();
    return kept;
  }
}
