import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [LocalProducers, OutboxEntries, LocalCommerce])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'mbay_diaay_tech'));

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(localCommerce);
          } else if (from < 3) {
            await m.addColumn(localCommerce, localCommerce.tenantId);
          }
          if (from < 3) {
            await m.addColumn(localProducers, localProducers.tenantId);
          }
        },
      );

  Future<List<OutboxEntry>> pendingOutbox() => (select(outboxEntries)
        ..where((t) => t.status.equals('pending') | t.status.equals('error'))
        ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
      .get();

  Future<void> enqueueOutbox({
    required String clientMutationId,
    required String entity,
    required String operation,
    required String payloadJson,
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
      ),
    );
  }

  Future<void> markOutbox(int id, {required String status, String? error}) {
    return (update(outboxEntries)..where((t) => t.id.equals(id))).write(
      OutboxEntriesCompanion(
        status: Value(status),
        lastError: Value(error),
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

  Future<void> clearAll() async {
    await delete(outboxEntries).go();
    await delete(localProducers).go();
    await delete(localCommerce).go();
  }
}
