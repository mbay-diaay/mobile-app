import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

int _ts() => DateTime.utc(2026, 12, 1).millisecondsSinceEpoch ~/ 1000;

/// Base v5 dont la migration v6 a été coupée : colonnes `account_id` déjà
/// ajoutées, tables pas encore recréées, `user_version` resté à 5.
void _createInterruptedV5(String path) {
  final sql = sqlite3.open(path);
  sql.execute('PRAGMA user_version = 5');
  sql.execute('''
CREATE TABLE local_producers (
  client_id TEXT NOT NULL,
  remote_id TEXT NULL,
  code TEXT NOT NULL,
  first_name TEXT NOT NULL,
  last_name TEXT NOT NULL,
  village TEXT NOT NULL DEFAULT '',
  phone TEXT NOT NULL DEFAULT '',
  sex TEXT NOT NULL DEFAULT '',
  org TEXT NOT NULL DEFAULT '',
  age INTEGER NOT NULL DEFAULT 0,
  is_new INTEGER NOT NULL DEFAULT 0 CHECK (is_new IN (0, 1)),
  archived INTEGER NOT NULL DEFAULT 0 CHECK (archived IN (0, 1)),
  updated_at INTEGER NOT NULL,
  tenant_id TEXT NOT NULL DEFAULT '',
  PRIMARY KEY (client_id)
)''');
  sql.execute('''
CREATE TABLE outbox_entries (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  client_mutation_id TEXT NOT NULL,
  entity TEXT NOT NULL,
  operation TEXT NOT NULL,
  payload_json TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending',
  last_error TEXT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  next_attempt_at INTEGER NULL,
  account_id TEXT NOT NULL DEFAULT ''
)''');
  sql.execute('''
CREATE TABLE local_commerce (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  label TEXT NOT NULL,
  producer_name TEXT NOT NULL,
  producer_code TEXT NOT NULL DEFAULT '',
  amount REAL NOT NULL DEFAULT 0.0,
  qty REAL NOT NULL DEFAULT 0.0,
  unit TEXT NOT NULL DEFAULT '',
  category TEXT NOT NULL DEFAULT '',
  at INTEGER NOT NULL,
  tenant_id TEXT NOT NULL DEFAULT ''
)''');
  sql.execute('''
CREATE TABLE local_plots (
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
  PRIMARY KEY (client_id)
)''');
  sql.execute('''
CREATE TABLE local_crop_plans (
  plot_code TEXT NOT NULL,
  season INTEGER NOT NULL,
  crops_json TEXT NOT NULL DEFAULT '[]',
  owner_client_id TEXT NOT NULL DEFAULT '',
  sync_status TEXT NOT NULL DEFAULT 'pending',
  tenant_id TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (plot_code, season, tenant_id)
)''');
  final t = _ts();
  sql.execute(
      "INSERT INTO local_plots (client_id, owner_client_id, code, area_ha, status, sync_status, tenant_id, updated_at) "
      "VALUES ('PA-1', 'PR-1', 'PA-1', 0.3, 'Relevée', 'pending', 'scoop-1', $t)");
  for (final id in ['plot-1', 'sale-1', 'crops:PA-1']) {
    sql.execute(
        "INSERT INTO outbox_entries (client_mutation_id, entity, operation, payload_json, status, created_at, updated_at) "
        "VALUES ('$id', 'plot', 'create', '{\"clientId\":\"PA-1\"}', 'pending', $t, $t)");
  }
  sql.dispose();
}

void main() {
  test('I3. migration coupée puis rejouée : ouverture sans erreur ni perte',
      () async {
    final dir = await Directory.systemTemp.createTemp('mig-5bbd87c');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/app.sqlite';
    _createInterruptedV5(path);

    final db = AppDatabase(NativeDatabase(File(path)));
    final open = await db.unfinishedOutbox();
    expect(open.map((e) => e.clientMutationId).toSet(),
        {'plot-1', 'sale-1', 'crops:PA-1'});
    final plot = await db.plotByClientId('PA-1', accountId: '');
    expect(plot, isNotNull);
    expect(plot!.origin, isNotEmpty);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, db.schemaVersion);
    await db.close();
  });

  test('I3. le compactage unique ne se fait pas à l\'ouverture', () async {
    final dir = await Directory.systemTemp.createTemp('vac-5bbd87c');
    addTearDown(() => dir.delete(recursive: true));
    final db = AppDatabase(NativeDatabase(File('${dir.path}/app.sqlite')));
    await db.unfinishedOutbox();
    Future<Object?> marker() async =>
        (await db.customSelect('PRAGMA application_id').getSingle())
            .data
            .values
            .single;
    expect(await marker(), 0);
    expect(await db.compactOnce(), isTrue);
    expect(await marker(), isNot(0));
    expect(await db.compactOnce(), isTrue);
    await db.close();
  });
}
