import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/models.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  final calls = <String>[];

  @override
  bool get hasRemoteJwt => true;

  @override
  String? get accessToken => 'jwt-test';

  @override
  String? get tenantId => 'scoop-1';

  @override
  Future<T> inTenant<T>(String? id, Future<T> Function() run) => run();

  @override
  Future<dynamic> request(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    calls.add('$method $path');
    if (method == 'POST') return {'id': 'srv-1'};
    if (method == 'PATCH') return {'ok': true};
    return {'ok': true};
  }
}

int _ts() => DateTime.utc(2026, 12, 1).millisecondsSinceEpoch ~/ 1000;

String _json(Map<String, dynamic> m) => jsonEncode(m).replaceAll("'", "''");

void _createV5(String path) {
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
  next_attempt_at INTEGER NULL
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
      "INSERT INTO local_producers (client_id, remote_id, code, first_name, last_name, village, updated_at, tenant_id) "
      "VALUES ('PR-1', 'rid-1', 'PR-1', 'Awa', 'Diop', 'Mboro', $t, 'scoop-1')");
  sql.execute(
      "INSERT INTO local_plots (client_id, owner_client_id, owner_remote_id, remote_id, code, area_ha, status, sync_status, tenant_id, updated_at) "
      "VALUES ('PA-TECH', 'PR-1', 'rid-1', 'plot-tech', 'PA-TECH', 0.3, 'Relevée', 'pending', 'scoop-1', $t)");
  sql.execute(
      "INSERT INTO local_plots (client_id, owner_client_id, code, area_ha, status, sync_status, tenant_id, updated_at) "
      "VALUES ('PA-MOI', 'MOI', 'PA-MOI', 0.2, 'Relevée', 'pending', 'scoop-1', $t)");
  sql.execute(
      "INSERT INTO local_crop_plans (plot_code, season, crops_json, owner_client_id, sync_status, tenant_id, updated_at) "
      "VALUES ('PA-TECH', 0, '[{\"name\":\"Mil\",\"share\":100}]', 'PR-1', 'pending', 'scoop-1', $t)");
  sql.execute(
      "INSERT INTO local_crop_plans (plot_code, season, crops_json, owner_client_id, sync_status, tenant_id, updated_at) "
      "VALUES ('PA-MOI', 0, '[{\"name\":\"Arachide\",\"share\":100}]', 'MOI', 'pending', 'scoop-1', $t)");
  sql.execute(
      "INSERT INTO outbox_entries (client_mutation_id, entity, operation, payload_json, status, created_at, updated_at) VALUES "
      "('producer-update:PR-1', 'producer', 'update', '${_json({
        'clientCode': 'PR-1',
        'remoteId': 'rid-1',
        'village': 'Notto'
      })}', 'pending', $t, $t)");
  sql.execute(
      "INSERT INTO outbox_entries (client_mutation_id, entity, operation, payload_json, status, created_at, updated_at) VALUES "
      "('plot-tech', 'plot', 'create', '${_json({
        'clientId': 'PA-TECH',
        'ownerClientId': 'PR-1',
        'ownerRemoteId': 'rid-1',
        'path': '/producers/rid-1/plots',
        'body': {'areaHa': 0.3}
      })}', 'pending', $t, $t)");
  sql.execute(
      "INSERT INTO outbox_entries (client_mutation_id, entity, operation, payload_json, status, created_at, updated_at) VALUES "
      "('crops:PA-TECH', 'crops', 'sync', '${_json({
        'plotCode': 'PA-TECH',
        'plotClientId': 'PA-TECH',
        'ownerClientId': 'PR-1',
        'ownerRemoteId': 'rid-1',
        'plotRemoteId': 'plot-tech',
        'crops': [
          {'name': 'Mil', 'sharePct': 100, 'season': 0}
        ]
      })}', 'pending', $t, $t)");
  sql.execute(
      "INSERT INTO outbox_entries (client_mutation_id, entity, operation, payload_json, status, created_at, updated_at) VALUES "
      "('fiche-doc', 'dossier_document', 'upload', '${_json({
        'dossierId': 'dos-tech',
        'path': '/tmp/mbay-missing-cni.jpg',
        'kind': 'cni'
      })}', 'pending', $t, $t)");
  sql.execute(
      "INSERT INTO outbox_entries (client_mutation_id, entity, operation, payload_json, status, created_at, updated_at) VALUES "
      "('me-exp-legacy', 'me_expense', 'create', '${_json({
        'body': {'amountFcfa': 500}
      })}', 'pending', $t, $t)");
  sql.execute(
      "INSERT INTO outbox_entries (client_mutation_id, entity, operation, payload_json, status, created_at, updated_at) VALUES "
      "('crops:PA-MOI', 'crops', 'sync', '${_json({
        'plotCode': 'PA-MOI',
        'ownerClientId': 'MOI',
        'crops': []
      })}', 'pending', $t, $t)");
  sql.execute(
      "INSERT INTO outbox_entries (client_mutation_id, entity, operation, payload_json, status, created_at, updated_at) VALUES "
      "('dossier-doc:local:1:cni', 'dossier_document', 'upload', '${_json({
        'dossierId': 'local:1',
        'path': '/tmp/mbay-missing-prod.jpg',
        'kind': 'cni'
      })}', 'pending', $t, $t)");
  sql.dispose();
}

void _createV4(String path) {
  final sql = sqlite3.open(path);
  sql.execute('PRAGMA user_version = 4');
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
  updated_at INTEGER NOT NULL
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
  PRIMARY KEY (client_id)
)''');
  final t = _ts();
  sql.execute(
      "INSERT INTO local_producers (client_id, code, first_name, last_name, village, updated_at, tenant_id) "
      "VALUES ('PR-4', 'PR-4', 'Bineta', 'Fall', 'Notto', $t, 'scoop-1')");
  sql.execute(
      "INSERT INTO local_plots (client_id, owner_client_id, code, area_ha, tenant_id, updated_at) "
      "VALUES ('PA-4', 'PR-4', 'PA-4', 0.5, 'scoop-1', $t)");
  sql.dispose();
}

void _createV3(String path) {
  final sql = sqlite3.open(path);
  sql.execute('PRAGMA user_version = 3');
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
  updated_at INTEGER NOT NULL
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
  final t = _ts();
  sql.execute(
      "INSERT INTO local_producers (client_id, code, first_name, last_name, village, updated_at, tenant_id) "
      "VALUES ('PR-3', 'PR-3', 'Moussa', 'Ba', 'Mboro', $t, 'scoop-1')");
  sql.dispose();
}

Future<AppDatabase> _openMigrated(File file) async {
  final db = AppDatabase(NativeDatabase(file));
  addTearDown(() async {
    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    Get.reset();
    await db.close();
  });
  await db.customSelect('SELECT 1').get();
  return db;
}

Future<void> _boot(_FakeApi api, AppDatabase db,
    {Map<String, Object> prefs = const {}}) async {
  Get.testMode = true;
  Get.reset();
  SharedPreferences.setMockInitialValues(prefs);
  Get.put<AppDatabase>(db, permanent: true);
  Get.put<ApiClient>(api, permanent: true);
  Get.put(NetworkService(), permanent: true);
  Get.find<NetworkService>().online.value = true;
  final session = SessionService();
  await session.init();
  Get.put<SessionService>(session, permanent: true);
  Get.put(ProducersService(client: api), permanent: true);
  Get.put(OutboxService(db: db, client: api), permanent: true);
  Get.addTranslations(AppTranslations().keys);
  Get.locale = const Locale('fr', 'SN');
}

Future<void> _loginProducer(String id, {String name = 'Bineta'}) async {
  final session = Get.find<SessionService>();
  session.appRole.value = AppRole.producer;
  await session.adoptProducerAccount(id);
  await session.saveProducerUser(AuthUser(
    id: id,
    email: '${id.toLowerCase()}@test',
    name: name,
    role: AuthUser.producerRole,
  ));
}

Future<void> _seedUnowned(
  AppDatabase db, {
  required String clientMutationId,
  required String entity,
  required String operation,
  required Map<String, dynamic> payload,
}) {
  return db.enqueueOutbox(
    clientMutationId: clientMutationId,
    entity: entity,
    operation: operation,
    payloadJson: jsonEncode(payload),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    Get.reset();
  });

  test(
      'migration v5 vers v6 : données, stamp, technicien, isolation producteur',
      () async {
    final dir = await Directory.systemTemp.createTemp('mbay-v5-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/mbay.sqlite');
    _createV5(file.path);

    final db = await _openMigrated(file);
    expect(db.schemaVersion, 8);

    final producers = await db.allProducers(tenantId: 'scoop-1');
    expect(producers, hasLength(1));
    expect(producers.single.village, 'Mboro');

    final techPlots = await db.allPlots(tenantId: 'scoop-1', accountId: '');
    expect(techPlots.map((p) => p.clientId), contains('PA-TECH'));
    expect(techPlots.any((p) => p.ownerClientId == 'MOI'), isFalse);

    final techCrops = await db.allCropPlans(tenantId: 'scoop-1', accountId: '');
    expect(techCrops.map((c) => c.plotCode), contains('PA-TECH'));
    expect(techCrops.any((c) => c.ownerClientId == 'MOI'), isFalse);

    final moiBefore = await db.plotsForOwner('MOI', tenantId: 'scoop-1');
    expect(moiBefore, hasLength(1));
    expect(moiBefore.single.accountId, '');
    expect((await db.cropPlansForPlot('PA-MOI')).single.ownerClientId, 'MOI');

    final api = _FakeApi();
    await _boot(api, db, prefs: {'producer_last_id': 'prod-A'});
    final session = Get.find<SessionService>();
    final outbox = Get.find<OutboxService>();

    session.appRole.value = AppRole.technician;
    api.calls.clear();
    expect(await outbox.flush(), greaterThan(0));
    expect(api.calls.any((c) => c.contains('/me/expenses')), isFalse);
    expect(api.calls.any((c) => c.contains('/producers/rid-1/plots')), isTrue);
    expect(api.calls.any((c) => c.contains('/producers/rid-1/crops')), isTrue);

    expect((await db.outboxByMutationId('me-exp-legacy'))?.status, 'pending');
    expect((await db.outboxByMutationId('crops:PA-TECH'))?.accountId, '');
    expect((await db.outboxByMutationId('fiche-doc'))?.accountId, '');
    expect(
        await db.isProducerScopedOutbox(
            (await db.outboxByMutationId('crops:PA-TECH'))!),
        isFalse);
    expect(
        await db.isProducerScopedOutbox(
            (await db.outboxByMutationId('fiche-doc'))!),
        isFalse);

    session.appRole.value = AppRole.producer;
    await session.adoptProducerAccount('prod-A');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: AuthUser.producerRole,
    ));
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, '');
    expect((await db.outboxByMutationId('crops:PA-MOI'))?.accountId, '');
    expect((await db.outboxByMutationId('crops:PA-TECH'))?.accountId, '');
    expect((await db.outboxByMutationId('fiche-doc'))?.accountId, '');
    expect((await db.plotsForOwner('MOI')).single.accountId, '');
    api.calls.clear();
    expect(await outbox.flush(), 0);
    expect(api.calls.where((c) => c.contains('/me/expenses')), isEmpty);

    await session.confirmUnattributedProducerData();
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, 'prod-A');
    expect((await db.outboxByMutationId('crops:PA-MOI'))?.accountId, 'prod-A');
    expect(
        (await db.plotsForOwner('MOI', accountId: 'prod-A')).single.accountId,
        'prod-A');
    expect((await db.cropPlansForPlot('PA-MOI')).single.accountId, 'prod-A');

    // Cultures de la productrice : en attente de sa parcelle, puis envoyées
    // par `/me/crops` dès que la parcelle a son identifiant serveur.
    api.calls.clear();
    await outbox.flush();
    expect(api.calls.where((c) => c.contains('crops')), isEmpty);
    await db.markPlotSent('PA-MOI', 'srv-plot', accountId: 'prod-A');
    final row = (await db.outboxByMutationId('crops:PA-MOI'))!;
    await db.updateOutboxPayload(
        row.id,
        jsonEncode({
          'plotCode': 'PA-MOI',
          'ownerClientId': 'MOI',
          'removed': ['old-1'],
          'crops': [
            {'name': 'Arachide', 'season': 0, 'sharePct': 100},
            {'name': 'Oignon', 'season': 1, 'sharePct': 100, 'remoteId': 'c-2'},
          ],
        }));
    await outbox.dispatchNow('crops:PA-MOI', dropOnRefusal: false);
    expect(api.calls, [
      'DELETE /me/crops/old-1',
      'POST /me/crops',
      'PATCH /me/crops/c-2',
    ]);
    expect((await db.outboxByMutationId('crops:PA-MOI'))?.status, 'sent');

    await session.adoptProducerAccount('prod-B');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-B',
      email: 'b@test',
      name: 'Bineta',
      role: AuthUser.producerRole,
    ));
    api.calls.clear();
    expect(await outbox.flush(), 0);
    expect(api.calls.where((c) => c.contains('/me/')), isEmpty);
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, 'prod-A');

    await outbox.refreshCounts();
    expect(outbox.pendingCount.value, 0);

    session.appRole.value = AppRole.technician;
    api.calls.clear();
    expect(
        await db.outboxSendableBy(
          entry: (await db.outboxByMutationId('crops:PA-TECH'))!,
          producerSession: false,
          accountId: '',
        ),
        isTrue);
  });

  test('cold start producteur : stamp des lignes legacy sans nouveau login',
      () async {
    final dir = await Directory.systemTemp.createTemp('mbay-v5-cold-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/mbay.sqlite');
    _createV5(file.path);
    final db = await _openMigrated(file);

    final api = _FakeApi();
    await _boot(api, db, prefs: {
      'producer_user_id': 'prod-A',
      'producer_last_id': 'prod-A',
      'app_role': 'producer',
    });
    final session = Get.find<SessionService>();
    expect(session.producerAccountId, 'prod-A');
    await session.restoreProducerSpace();
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, '');
    expect(
        (await db.plotsForOwner('MOI',
            accountId: 'prod-A', includeUnassigned: true)),
        isNotEmpty);
    expect(session.plots['MOI'] ?? const [], isNotEmpty);
    expect(session.cropPlans['PA-MOI'] ?? const {}, isNotEmpty);
    expect((await db.outboxByMutationId('crops:PA-TECH'))?.accountId, '');
    await session.confirmUnattributedProducerData();
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, 'prod-A');
  });

  test('plusieurs comptes connus : lignes producteur legacy restent sans envoi',
      () async {
    final dir = await Directory.systemTemp.createTemp('mbay-v5-multi-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/mbay.sqlite');
    _createV5(file.path);
    final db = await _openMigrated(file);

    final api = _FakeApi();
    await _boot(api, db, prefs: {
      'producer_known_ids_v1': ['prod-A', 'prod-B'],
      'producer_last_id': 'prod-A',
    });
    final session = Get.find<SessionService>();
    final outbox = Get.find<OutboxService>();

    session.appRole.value = AppRole.producer;
    await session.adoptProducerAccount('prod-B');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-B',
      email: 'b@test',
      name: 'Bineta',
      role: AuthUser.producerRole,
    ));
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, '');
    api.calls.clear();
    expect(await outbox.flush(), 0);
    expect(api.calls.where((c) => c.contains('/me/expenses')), isEmpty);
    await outbox.refreshCounts();
    expect(outbox.pendingCount.value, greaterThan(0));
  });

  test('plotByClientId : deux comptes, même clientId, pas d’exception',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.upsertPlot(LocalPlotsCompanion.insert(
      clientId: 'PA-X',
      ownerClientId: 'PR-1',
      code: 'PA-X',
      updatedAt: DateTime.now(),
    ));
    await db.upsertPlot(LocalPlotsCompanion.insert(
      clientId: 'PA-X',
      ownerClientId: 'MOI',
      code: 'PA-X',
      accountId: const Value('prod-A'),
      updatedAt: DateTime.now(),
    ));
    expect(await db.plotByClientId('PA-X'), equals(null));
    expect((await db.plotByClientId('PA-X', accountId: ''))?.ownerClientId,
        'PR-1');
    expect(
        (await db.plotByClientId('PA-X', accountId: 'prod-A'))?.ownerClientId,
        'MOI');
  });

  test('migration v4 vers v6 sans double addColumn', () async {
    final dir = await Directory.systemTemp.createTemp('mbay-v4-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/mbay.sqlite');
    _createV4(file.path);
    final db = await _openMigrated(file);
    expect(db.schemaVersion, 8);
    final producers = await db.allProducers(tenantId: 'scoop-1');
    expect(producers.single.code, 'PR-4');
    final plots = await db.allPlots(tenantId: 'scoop-1', accountId: '');
    expect(plots.single.clientId, 'PA-4');
    expect(plots.single.accountId, '');
  });

  test('migration v3 vers v6 sans double addColumn', () async {
    final dir = await Directory.systemTemp.createTemp('mbay-v3-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/mbay.sqlite');
    _createV3(file.path);
    final db = await _openMigrated(file);
    expect(db.schemaVersion, 8);
    expect((await db.allProducers(tenantId: 'scoop-1')).single.code, 'PR-3');
    expect(await db.allPlots(tenantId: 'scoop-1'), isEmpty);
  });

  test(
      'v5 : dernier compte B seul mémorisé, saisie de A non envoyée ni attribuée à B',
      () async {
    final dir = await Directory.systemTemp.createTemp('mbay-v5-last-b-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/mbay.sqlite');
    _createV5(file.path);
    final db = await _openMigrated(file);

    final api = _FakeApi();
    await _boot(api, db, prefs: {'producer_last_id': 'prod-B'});
    final session = Get.find<SessionService>();
    final outbox = Get.find<OutboxService>();

    session.appRole.value = AppRole.producer;
    await session.adoptProducerAccount('prod-B');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-B',
      email: 'b@test',
      name: 'Bineta',
      role: AuthUser.producerRole,
    ));
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, '');
    api.calls.clear();
    expect(await outbox.flush(), 0);
    expect(api.calls.where((c) => c.contains('/me/expenses')), isEmpty);

    await session.adoptProducerAccount('prod-A');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: AuthUser.producerRole,
    ));
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, '');
    api.calls.clear();
    expect(await outbox.flush(), 0);
    expect(api.calls.where((c) => c.contains('/me/expenses')), isEmpty);
  });

  test('v6 : culture technicien mal taguée redevient envoyable', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.upsertPlot(LocalPlotsCompanion.insert(
      clientId: 'PA-TECH',
      ownerClientId: 'PR-1',
      ownerRemoteId: const Value('rid-1'),
      remoteId: const Value('plot-tech'),
      code: 'PA-TECH',
      updatedAt: DateTime.now(),
    ));
    await db.enqueueOutbox(
      clientMutationId: 'crops:PA-TECH',
      entity: 'crops',
      operation: 'sync',
      payloadJson: jsonEncode({
        'plotCode': 'PA-TECH',
        'plotClientId': 'PA-TECH',
        'ownerClientId': 'PR-1',
        'ownerRemoteId': 'rid-1',
        'plotRemoteId': 'plot-tech',
        'crops': [
          {'name': 'Mil', 'sharePct': 100, 'season': 0}
        ],
      }),
      accountId: 'prod-A',
    );
    expect((await db.outboxByMutationId('crops:PA-TECH'))?.accountId, 'prod-A');

    final api = _FakeApi();
    await _boot(api, db);
    Get.find<SessionService>().appRole.value = AppRole.technician;
    api.calls.clear();
    expect(await Get.find<OutboxService>().flush(), greaterThan(0));
    expect(api.calls.any((c) => c.contains('/producers/rid-1/crops')), isTrue);
    expect((await db.outboxByMutationId('crops:PA-TECH'))?.accountId, '');
    expect((await db.outboxByMutationId('crops:PA-TECH'))?.status, 'sent');
  });

  test('même clientId : seul le compte concerné est marqué envoyé', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.upsertPlot(LocalPlotsCompanion.insert(
      clientId: 'PA-X',
      ownerClientId: 'PR-1',
      code: 'PA-X',
      syncStatus: const Value('pending'),
      updatedAt: DateTime.now(),
    ));
    await db.upsertPlot(LocalPlotsCompanion.insert(
      clientId: 'PA-X',
      ownerClientId: 'MOI',
      code: 'PA-X',
      accountId: const Value('prod-A'),
      syncStatus: const Value('pending'),
      updatedAt: DateTime.now(),
    ));
    await db.markPlotSent('PA-X', 'plot-a', accountId: 'prod-A');
    expect((await db.plotByClientId('PA-X', accountId: 'prod-A'))?.syncStatus,
        'synced');
    expect((await db.plotByClientId('PA-X', accountId: 'prod-A'))?.remoteId,
        'plot-a');
    expect((await db.plotByClientId('PA-X', accountId: ''))?.syncStatus,
        'pending');
    expect((await db.plotByClientId('PA-X', accountId: ''))?.remoteId, isNull);
  });

  test(
      'confirmation : une ligne dont le payload prouve A n’est pas attribuée à B',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.enqueueOutbox(
      clientMutationId: 'me-exp-A',
      entity: 'me_expense',
      operation: 'create',
      payloadJson: jsonEncode({
        '_account': 'prod-A',
        'body': {'amountFcfa': 500},
      }),
    );
    final api = _FakeApi();
    await _boot(api, db, prefs: {'producer_last_id': 'prod-B'});
    final session = Get.find<SessionService>();
    session.appRole.value = AppRole.producer;
    await session.adoptProducerAccount('prod-B');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-B',
      email: 'b@test',
      name: 'Bineta',
      role: AuthUser.producerRole,
    ));
    expect((await db.outboxByMutationId('me-exp-A'))?.accountId, '');
    await session.confirmUnattributedProducerData();
    expect((await db.outboxByMutationId('me-exp-A'))?.accountId, '');
    api.calls.clear();
    expect(await Get.find<OutboxService>().flush(), 0);
    expect(api.calls.where((c) => c.contains('/me/expenses')), isEmpty);
  });

  test(
      'B retouche parcelle et cultures MOI legacy : rien n’est attribué ni envoyé avant confirmation',
      () async {
    final dir = await Directory.systemTemp.createTemp('mbay-v5-edit-b-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/mbay.sqlite');
    _createV5(file.path);
    final db = await _openMigrated(file);

    final api = _FakeApi();
    await _boot(api, db, prefs: {'producer_last_id': 'prod-B'});
    final session = Get.find<SessionService>();
    session.appRole.value = AppRole.producer;
    await session.adoptProducerAccount('prod-B');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-B',
      email: 'b@test',
      name: 'Bineta',
      role: AuthUser.producerRole,
    ));
    await session.restoreProducerSpace();
    expect(session.plots['MOI'] ?? const [], isNotEmpty);

    const owner = Producer(
      initials: 'MOI',
      name: 'Moi',
      village: '',
      age: 0,
      tint: AppColors.lime,
      code: 'MOI',
    );
    final plot = session.plots['MOI']!.first;
    await session.updatePlot(owner, plot, name: 'Parcelle B', areaHa: 0.4);
    await session.declareCrops(owner, plot.code, {
      0: [
        Crop('Ar', 'Arachide', '', AppColors.lime, AppColors.forest,
            AppColors.forest, 100)
      ],
    });
    await session.sendCrops(owner, plot.code);

    expect((await db.plotsForOwner('MOI')).single.accountId, '');
    expect((await db.cropPlansForPlot('PA-MOI')).single.accountId, '');
    expect(
        (await db.outboxByMutationId('plot-update:${plot.localId}'))?.accountId,
        '');
    expect((await db.outboxByMutationId('crops:PA-MOI'))?.accountId, '');
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, '');
    api.calls.clear();
    expect(await Get.find<OutboxService>().flush(), 0);
    expect(api.calls.where((c) => c.contains('/me/')), isEmpty);

    await session.confirmUnattributedProducerData();
    expect(
        (await db.plotsForOwner('MOI', accountId: 'prod-B')).single.accountId,
        'prod-B');
    expect((await db.cropPlansForPlot('PA-MOI')).single.accountId, 'prod-B');
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, 'prod-B');
    expect(
        (await db.outboxByMutationId('plot-update:${plot.localId}'))?.accountId,
        'prod-B');
    expect(api.calls.any((c) => c.contains('/me/expenses')), isTrue);
  });

  test('A confirme une ligne dont le payload prouve B : refusée', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.enqueueOutbox(
      clientMutationId: 'me-exp-B',
      entity: 'me_expense',
      operation: 'create',
      payloadJson: jsonEncode({
        '_account': 'prod-B',
        'body': {'amountFcfa': 800},
      }),
    );
    final api = _FakeApi();
    await _boot(api, db, prefs: {'producer_last_id': 'prod-A'});
    final session = Get.find<SessionService>();
    session.appRole.value = AppRole.producer;
    await session.adoptProducerAccount('prod-A');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: AuthUser.producerRole,
    ));
    await session.confirmUnattributedProducerData();
    expect((await db.outboxByMutationId('me-exp-B'))?.accountId, '');
    api.calls.clear();
    expect(await Get.find<OutboxService>().flush(), 0);
    expect(api.calls.where((c) => c.contains('/me/expenses')), isEmpty);
  });

  test('saisie neuve de B part sans confirmation', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = _FakeApi();
    await _boot(api, db, prefs: {'producer_last_id': 'prod-B'});
    final session = Get.find<SessionService>();
    session.appRole.value = AppRole.producer;
    await session.adoptProducerAccount('prod-B');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-B',
      email: 'b@test',
      name: 'Bineta',
      role: AuthUser.producerRole,
    ));
    await Get.find<OutboxService>().enqueueGeneric(
      entity: 'me_expense',
      operation: 'create',
      payload: {
        'body': {'amountFcfa': 250},
      },
      clientMutationId: 'me-exp-B-new',
    );
    expect((await db.outboxByMutationId('me-exp-B-new'))?.accountId, 'prod-B');
    api.calls.clear();
    expect(await Get.find<OutboxService>().flush(), greaterThan(0));
    expect(api.calls.any((c) => c.contains('/me/expenses')), isTrue);
    expect((await db.outboxByMutationId('me-exp-B-new'))?.status, 'sent');
  });

  test('refus : rien envoyé, rien supprimé', () async {
    final dir = await Directory.systemTemp.createTemp('mbay-v5-decline-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/mbay.sqlite');
    _createV5(file.path);
    final db = await _openMigrated(file);
    final api = _FakeApi();
    await _boot(api, db, prefs: {'producer_last_id': 'prod-B'});
    await _loginProducer('prod-B');
    final session = Get.find<SessionService>();
    await session.refreshUnconfirmedProducerData();
    expect(session.unconfirmedProducerData.value, isTrue);
    final before = (await db.unfinishedOutbox()).length;
    expect(before, greaterThan(0));

    await session.declineUnattributedProducerData();
    expect(session.showDeclinedUnconfirmed, isTrue);
    expect(session.showUnconfirmedBanner, isFalse);
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, '');
    expect((await db.outboxByMutationId('me-exp-legacy'))?.status, 'pending');
    expect((await db.unfinishedOutbox()).length, before);
    api.calls.clear();
    expect(await Get.find<OutboxService>().flush(), 0);
    expect(api.calls, isEmpty);
    expect((await db.outboxByMutationId('me-exp-legacy'))?.status, 'pending');
    expect((await db.unfinishedOutbox()).length, before);

    Get.locale = const Locale('fr', 'SN');
    expect('offline.confirmDeclined'.tr,
        'Ces saisies restent en attente. Elles ne seront pas envoyées.');
    Get.locale = const Locale('wo', 'SN');
    expect('offline.confirmDeclined'.tr,
        'Bind yii dinañu xaar. Duñu leen yónnee.');
  });

  test(
      'retouche dossier, charge, vente, campagne, fiche et pièce sans compte : reste sans compte, non envoyé',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await _seedUnowned(db,
        clientMutationId: 'dossier-update:dos-1',
        entity: 'dossier',
        operation: 'update',
        payload: {
          'dossierId': 'dos-1',
          'draft': {'firstName': 'Awa'},
        });
    await _seedUnowned(db,
        clientMutationId: 'me-exp-legacy',
        entity: 'me_expense',
        operation: 'create',
        payload: {
          'body': {'amountFcfa': 500},
        });
    await _seedUnowned(db,
        clientMutationId: 'me-sale-legacy',
        entity: 'me_sale',
        operation: 'create',
        payload: {
          'body': {'quantityKg': 10, 'pricePerKgFcfa': 200},
        });
    await _seedUnowned(db,
        clientMutationId: 'me-campaign-update:camp-1',
        entity: 'me_campaign',
        operation: 'update',
        payload: {
          'id': 'camp-1',
          'body': {'name': 'Hivernage'},
        });
    await _seedUnowned(db,
        clientMutationId: 'me-producer',
        entity: 'me_producer',
        operation: 'update',
        payload: {
          'body': {'village': 'Mboro'},
        });
    await _seedUnowned(db,
        clientMutationId: 'me-piece:cni',
        entity: 'me_piece',
        operation: 'upload',
        payload: {
          'filePath': '/tmp/mbay-missing-cni.jpg',
          'kind': 'cni',
        });

    final api = _FakeApi();
    await _boot(api, db, prefs: {'producer_last_id': 'prod-B'});
    await _loginProducer('prod-B');
    final outbox = Get.find<OutboxService>();

    await outbox.enqueueOrReplace(
      clientMutationId: 'dossier-update:dos-1',
      entity: 'dossier',
      operation: 'update',
      payload: {
        'dossierId': 'dos-1',
        'draft': {'firstName': 'Bineta'},
      },
    );
    await outbox.enqueueOrReplace(
      clientMutationId: 'me-exp-legacy',
      entity: 'me_expense',
      operation: 'create',
      payload: {
        'body': {'amountFcfa': 750},
      },
    );
    await outbox.enqueueOrReplace(
      clientMutationId: 'me-sale-legacy',
      entity: 'me_sale',
      operation: 'create',
      payload: {
        'body': {'quantityKg': 12, 'pricePerKgFcfa': 220},
      },
    );
    await outbox.enqueueOrReplace(
      clientMutationId: 'me-campaign-update:camp-1',
      entity: 'me_campaign',
      operation: 'update',
      payload: {
        'id': 'camp-1',
        'body': {'name': 'Saison sèche'},
      },
    );
    await outbox.enqueueOrReplace(
      clientMutationId: 'me-producer',
      entity: 'me_producer',
      operation: 'update',
      payload: {
        'body': {'village': 'Notto'},
      },
    );
    await outbox.enqueueOrReplace(
      clientMutationId: 'me-piece:cni',
      entity: 'me_piece',
      operation: 'upload',
      payload: {
        'filePath': '/tmp/mbay-missing-cni-2.jpg',
        'kind': 'cni',
      },
    );

    for (final id in [
      'dossier-update:dos-1',
      'me-exp-legacy',
      'me-sale-legacy',
      'me-campaign-update:camp-1',
      'me-producer',
      'me-piece:cni',
    ]) {
      expect((await db.outboxByMutationId(id))?.accountId, '', reason: id);
      expect((await db.outboxByMutationId(id))?.status, 'pending', reason: id);
      expect(await outbox.mutationHeldForAccount(id), isTrue, reason: id);
    }
    api.calls.clear();
    expect(await outbox.flush(), 0);
    expect(api.calls.where((c) => c.contains('/me/')), isEmpty);
    expect(api.calls.where((c) => c.contains('dossier')), isEmpty);
  });

  test(
      'saisie neuve du producteur pendant que des lignes legacy sont visibles : part sans confirmation',
      () async {
    final dir =
        await Directory.systemTemp.createTemp('mbay-v5-new-while-legacy-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/mbay.sqlite');
    _createV5(file.path);
    final db = await _openMigrated(file);
    final api = _FakeApi();
    await _boot(api, db, prefs: {'producer_last_id': 'prod-B'});
    await _loginProducer('prod-B');
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, '');

    await Get.find<OutboxService>().enqueueGeneric(
      entity: 'me_expense',
      operation: 'create',
      payload: {
        'body': {'amountFcfa': 250},
      },
      clientMutationId: 'me-exp-B-new',
    );
    expect((await db.outboxByMutationId('me-exp-B-new'))?.accountId, 'prod-B');
    api.calls.clear();
    expect(await Get.find<OutboxService>().flush(), greaterThan(0));
    expect(api.calls.any((c) => c.contains('/me/expenses')), isTrue);
    expect((await db.outboxByMutationId('me-exp-B-new'))?.status, 'sent');
    expect((await db.outboxByMutationId('me-exp-legacy'))?.accountId, '');
    expect((await db.outboxByMutationId('me-exp-legacy'))?.status, 'pending');
  });

  test('saisie neuve du technicien part sans confirmation', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = _FakeApi();
    await _boot(api, db);
    Get.find<SessionService>().appRole.value = AppRole.technician;
    await Get.find<OutboxService>().enqueueGeneric(
      entity: 'plot',
      operation: 'create',
      payload: {
        'clientId': 'PA-NEW',
        'ownerClientId': 'PR-1',
        'ownerRemoteId': 'rid-1',
        'path': '/producers/rid-1/plots',
        'body': {'areaHa': 0.5},
      },
      clientMutationId: 'plot-tech-new',
    );
    expect((await db.outboxByMutationId('plot-tech-new'))?.accountId, '');
    api.calls.clear();
    expect(await Get.find<OutboxService>().flush(), greaterThan(0));
    expect(api.calls.any((c) => c.contains('/producers/rid-1/plots')), isTrue);
    expect((await db.outboxByMutationId('plot-tech-new'))?.status, 'sent');
  });

  test('libellés Sync traduits en WO', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer('prod-B');
    final outbox = Get.find<OutboxService>();
    await outbox.enqueueGeneric(
      entity: 'me_expense',
      operation: 'create',
      payload: {
        'body': {'amountFcfa': 500},
      },
      clientMutationId: 'me-exp-wo',
    );
    await outbox.enqueueGeneric(
      entity: 'me_sale',
      operation: 'create',
      payload: {
        'body': {'quantityKg': 8, 'pricePerKgFcfa': 250},
      },
      clientMutationId: 'me-sale-wo',
    );
    await outbox.enqueueGeneric(
      entity: 'plot',
      operation: 'create',
      payload: {
        'clientId': 'PA-WO',
        'ownerClientId': 'MOI',
        'path': '/me/plots',
        'body': {'areaHa': 0.3, 'name': 'Tool B'},
      },
      clientMutationId: 'plot-wo',
    );

    Get.locale = const Locale('wo', 'SN');
    final session = Get.find<SessionService>();
    await session.refreshPendingFromOutbox();
    final labels = session.pending.map((p) => p.label).join(' | ');
    expect(labels, contains('Njëg'));
    expect(labels, contains('Jaay'));
    expect(labels, contains('Tool'));
    expect(labels, isNot(contains('Vente')));
    expect(labels, isNot(contains('Parcelle')));
  });

  test('sendPlot d’une parcelle MOI sans compte : pas de POST', () async {
    final dir = await Directory.systemTemp.createTemp('mbay-v5-sendplot-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/mbay.sqlite');
    _createV5(file.path);
    final db = await _openMigrated(file);
    final api = _FakeApi();
    await _boot(api, db, prefs: {'producer_last_id': 'prod-B'});
    await _loginProducer('prod-B');
    final session = Get.find<SessionService>();
    await session.restoreProducerSpace();
    const owner = Producer(
      initials: 'MOI',
      name: 'Moi',
      village: '',
      age: 0,
      tint: AppColors.lime,
      code: 'MOI',
    );
    final plot = session.plots['MOI']!.first;
    api.calls.clear();
    final remote = await session.sendPlot(owner, plot);
    expect(remote, isNull);
    expect(api.calls.where((c) => c.contains('/me/plots')), isEmpty);
    expect((await db.plotsForOwner('MOI')).single.accountId, '');
    final created = (await db.pendingOutbox()).where((e) =>
        e.entity == 'plot' &&
        e.operation == 'create' &&
        e.payloadJson.contains('PA-MOI'));
    expect(created, isNotEmpty);
    expect(created.every((e) => e.accountId.isEmpty), isTrue);
  });
}
