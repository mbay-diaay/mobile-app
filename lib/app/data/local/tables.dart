import 'package:drift/drift.dart';

/// Producteurs en cache local (annuaire + créations hors ligne).
class LocalProducers extends Table {
  TextColumn get clientId => text()();
  TextColumn get remoteId => text().nullable()();
  TextColumn get code => text()();
  TextColumn get firstName => text()();
  TextColumn get lastName => text()();
  TextColumn get village => text().withDefault(const Constant(''))();
  TextColumn get phone => text().withDefault(const Constant(''))();
  TextColumn get sex => text().withDefault(const Constant(''))();
  TextColumn get org => text().withDefault(const Constant(''))();
  IntColumn get age => integer().withDefault(const Constant(0))();
  BoolColumn get isNew => boolean().withDefault(const Constant(false))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime()();

  /// Coopérative à laquelle la fiche appartient.
  TextColumn get tenantId => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {clientId};
}

/// File d’attente des mutations à envoyer (MO-40).
class OutboxEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get clientMutationId => text()();
  TextColumn get entity =>
      text()(); // producer | plot | crop | commerce | correction
  TextColumn get operation => text()(); // create | update | validate
  TextColumn get payloadJson => text()();
  TextColumn get status =>
      text().withDefault(const Constant('pending'))(); // pending | sent | error
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// Journal local ventes / charges / récoltes / destinations (MO production).
class LocalCommerce extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => text()(); // sale | expense | harvest | destination
  TextColumn get label => text()();
  TextColumn get producerName => text()();
  TextColumn get producerCode => text().withDefault(const Constant(''))();
  RealColumn get amount => real().withDefault(const Constant(0.0))();
  RealColumn get qty => real().withDefault(const Constant(0.0))();
  TextColumn get unit => text().withDefault(const Constant(''))();
  TextColumn get category => text().withDefault(const Constant(''))();
  DateTimeColumn get at => dateTime()();

  /// Coopérative dans laquelle l'écriture a été faite.
  TextColumn get tenantId => text().withDefault(const Constant(''))();
}
