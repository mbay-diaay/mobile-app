import 'package:drift/drift.dart';

import 'local_cipher.dart';

/// Producteurs en cache local (annuaire + créations hors ligne).
class LocalProducers extends Table {
  TextColumn get clientId => text()();
  TextColumn get remoteId => text().nullable()();
  TextColumn get code => text()();
  TextColumn get firstName => text().map(const EncryptedText())();
  TextColumn get lastName => text().map(const EncryptedText())();
  TextColumn get village =>
      text().map(const EncryptedText()).withDefault(const Constant(''))();
  TextColumn get phone =>
      text().map(const EncryptedText()).withDefault(const Constant(''))();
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
  TextColumn get payloadJson => text().map(const EncryptedText())();
  TextColumn get status => text().withDefault(
      const Constant('pending'))(); // pending | sent | error | dead
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  /// Tentatives d'envoi déjà faites (backoff + plafond).
  IntColumn get attempts => integer().withDefault(const Constant(0))();

  /// Prochain essai autorisé (null = tout de suite).
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();

  /// Compte producteur propriétaire de la mutation. Vide = technicien / legacy.
  TextColumn get accountId => text().withDefault(const Constant(''))();
}

/// Parcelles relevées hors ligne (contour GPS inclus) — survivre au kill app.
class LocalPlots extends Table {
  TextColumn get clientId => text()();
  TextColumn get ownerClientId => text()();
  TextColumn get ownerRemoteId => text().nullable()();
  TextColumn get remoteId => text().nullable()();
  TextColumn get code => text()();
  RealColumn get areaHa => real().withDefault(const Constant(0.0))();
  // Position chiffrée. Les anciennes bases gardent une colonne REAL : SQLite y
  // accepte le texte chiffré, donc pas de table à recréer.
  TextColumn get lat => text().nullable().map(const EncryptedCoordinate())();
  TextColumn get lng => text().nullable().map(const EncryptedCoordinate())();
  TextColumn get contourJson =>
      text().map(const EncryptedText()).withDefault(const Constant('[]'))();
  TextColumn get status => text().withDefault(const Constant(''))();
  IntColumn get statusBg => integer().withDefault(const Constant(0))();
  IntColumn get statusInk => integer().withDefault(const Constant(0))();
  TextColumn get crops => text().withDefault(const Constant(''))();
  TextColumn get label => text().map(const EncryptedText()).nullable()();

  /// pending | syncing | synced | error
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  TextColumn get tenantId => text().withDefault(const Constant(''))();
  DateTimeColumn get updatedAt => dateTime()();

  /// Compte producteur (parcelles `MOI`). Vide = technicien / legacy.
  TextColumn get accountId => text().withDefault(const Constant(''))();

  /// `local` = relevée sur ce téléphone ; `server` = déjà enregistrée (coop / technicien).
  TextColumn get origin => text().withDefault(const Constant('local'))();

  @override
  Set<Column> get primaryKey => {clientId, accountId};
}

/// Journal local ventes / charges / récoltes / destinations (MO production).
class LocalCommerce extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => text()(); // sale | expense | harvest | destination
  TextColumn get label => text().map(const EncryptedText())();
  TextColumn get producerName => text().map(const EncryptedText())();
  TextColumn get producerCode => text().withDefault(const Constant(''))();
  RealColumn get amount => real().withDefault(const Constant(0.0))();
  RealColumn get qty => real().withDefault(const Constant(0.0))();
  TextColumn get unit => text().withDefault(const Constant(''))();
  TextColumn get category => text().withDefault(const Constant(''))();
  DateTimeColumn get at => dateTime()();

  /// Coopérative dans laquelle l'écriture a été faite.
  TextColumn get tenantId => text().withDefault(const Constant(''))();
}

/// Cultures déclarées par parcelle et par saison (survit au kill app).
class LocalCropPlans extends Table {
  TextColumn get plotCode => text()();
  IntColumn get season => integer()();
  TextColumn get cropsJson => text().withDefault(const Constant('[]'))();
  TextColumn get ownerClientId => text().withDefault(const Constant(''))();

  /// pending | synced
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  TextColumn get tenantId => text().withDefault(const Constant(''))();
  DateTimeColumn get updatedAt => dateTime()();

  /// Compte producteur. Vide = technicien / legacy.
  TextColumn get accountId => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {plotCode, season, tenantId, accountId};
}
