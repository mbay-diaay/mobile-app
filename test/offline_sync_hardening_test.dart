import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/modules/producer_space/dossier_page.dart';
import 'package:mbay_diaay/app/modules/producer_space/my_plots.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeApiClient extends ApiClient {
  FakeApiClient() : super(baseUrl: 'http://offline.test');

  final calls = <String>[];
  bool networkDown = false;
  int dossierPosts = 0;
  bool failSubmit = false;
  Map<String, dynamic> plotsPage = {
    'items': <Map<String, dynamic>>[],
    'pages': 1,
  };
  final mePlans = <Map<String, dynamic>>[];

  @override
  bool get hasRemoteJwt => true;

  @override
  bool get isLocalSession => false;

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
    if (networkDown) {
      throw const ApiException('NETWORK', 'hors ligne');
    }
    if (method == 'POST' && path == '/dossiers') {
      dossierPosts++;
      return {'id': 'dos-1', 'status': 'brouillon'};
    }
    if (method == 'POST' && path.endsWith('/submit')) {
      if (failSubmit) {
        throw const ApiException('NETWORK', 'submit coupe');
      }
      return {'producerId': 'prod-1'};
    }
    if (method == 'GET' && path == '/plots') {
      return plotsPage;
    }
    if (method == 'GET' && path == '/me') {
      return {'scoopId': 'scoop-1'};
    }
    if (method == 'POST' && path.contains('/validate')) {
      return {'ok': true};
    }
    if (method == 'PATCH') return {'ok': true};
    if (method == 'GET' && path == '/me/producer') {
      return {
        'village': 'Mboro',
        'phone': '77',
        'missing': <String>[],
      };
    }
    if (method == 'GET' && (path == '/me/summary' || path == '/me/stats')) {
      return {
        'producer': {'producerName': 'Awa', 'producerId': 'prod-A'},
      };
    }
    if (method == 'GET' &&
        (path == '/me/expenses' ||
            path == '/me/sales' ||
            path == '/me/credits' ||
            path == '/me/campaigns' ||
            path == '/me/plans')) {
      if (path == '/me/plans') return mePlans;
      return <Map<String, dynamic>>[];
    }
    if (method == 'GET' && path == '/me/plots') {
      return [
        {
          'id': 'plot-srv',
          'code': 'PA-SRV',
          'landmark': 'Nord',
          'areaHa': 0.4,
        }
      ];
    }
    if (method == 'POST' && path == '/me/plans') {
      final created = {
        'id': 'plan-srv',
        'campaign': 'Hivernage',
        'lines': <Map<String, dynamic>>[],
      };
      mePlans
        ..clear()
        ..add(created);
      return created;
    }
    if (method == 'POST') return {'id': 'srv-1'};
    return {'ok': true};
  }
}

Future<void> _boot(FakeApiClient api, AppDatabase db) async {
  Get.testMode = true;
  Get.reset();
  addTearDown(Get.reset);
  SharedPreferences.setMockInitialValues({});
  Get.put<AppDatabase>(db, permanent: true);
  Get.put<ApiClient>(api, permanent: true);
  Get.put(NetworkService(), permanent: true);
  Get.find<NetworkService>().online.value = true;
  final session = SessionService();
  await session.init();
  Get.put<SessionService>(session, permanent: true);
  Get.put(ProducersService(client: api), permanent: true);
  Get.put(OutboxService(db: db, client: api), permanent: true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(Get.reset);

  test('cold start : édition de fiche pending survit à l’hydratation',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    final session = Get.find<SessionService>();

    session.producers.assignAll([
      const Producer(
        initials: 'AD',
        name: 'Awa Diop',
        village: 'Mboro',
        age: 30,
        tint: AppColors.lime,
        code: 'PR-1',
        remoteId: 'rid-1',
      ),
    ]);
    await db.upsertProducer(LocalProducersCompanion.insert(
      clientId: 'PR-1',
      code: 'PR-1',
      firstName: 'Awa',
      lastName: 'Diop',
      village: const Value('Notto'),
      remoteId: const Value('rid-1'),
      tenantId: const Value('scoop-1'),
      updatedAt: DateTime.now(),
    ));
    await db.enqueueOutbox(
      clientMutationId: 'producer-update:PR-1',
      entity: 'producer',
      operation: 'update',
      payloadJson: jsonEncode({'clientCode': 'PR-1', 'village': 'Notto'}),
    );

    session.applyServerProducers([
      const Producer(
        initials: 'AD',
        name: 'Awa Diop',
        village: 'Mboro',
        age: 30,
        tint: AppColors.lime,
        code: 'PR-1',
        remoteId: 'rid-1',
      ),
    ]);
    await session.hydrateLocalProducers();
    expect(session.producers.single.village, 'Notto');
  });

  test('cold start : archivage local survit à l’hydratation', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    final session = Get.find<SessionService>();

    const fiche = Producer(
      initials: 'AD',
      name: 'Awa Diop',
      village: 'Mboro',
      age: 30,
      tint: AppColors.lime,
      code: 'PR-1',
      remoteId: 'rid-1',
    );
    session.producers.assignAll([fiche]);
    await session.archiveProducer(fiche);
    expect(session.producers.single.archived, isTrue);

    session.producers.assignAll([fiche]);
    session.applyServerProducers([fiche]);
    await session.hydrateLocalProducers();
    expect(session.producers.single.archived, isTrue);
  });

  test('cold start : update parcelle pending n’est pas écrasée par le GET',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    api.plotsPage = {
      'items': [
        {
          'id': 'plot-r1',
          'code': 'PA-1',
          'areaHa': 0.2,
          'landmark': 'Ancien',
        }
      ],
      'pages': 1,
    };
    await _boot(api, db);
    final session = Get.find<SessionService>();
    const owner = Producer(
      initials: 'AD',
      name: 'Awa Diop',
      village: 'Mboro',
      age: 30,
      tint: AppColors.lime,
      code: 'PR-1',
      remoteId: 'rid-1',
    );
    session.producers.assignAll([owner]);
    await db.upsertPlot(LocalPlotsCompanion.insert(
      clientId: 'PA-1',
      ownerClientId: 'PR-1',
      code: 'PA-1',
      remoteId: const Value('plot-r1'),
      areaHa: const Value(0.9),
      label: const Value('Nord'),
      syncStatus: const Value('pending'),
      tenantId: const Value('scoop-1'),
      updatedAt: DateTime.now(),
    ));
    await db.enqueueOutbox(
      clientMutationId: 'plot-update:PA-1',
      entity: 'plot',
      operation: 'update',
      payloadJson: jsonEncode({
        'plotClientId': 'PA-1',
        'plotRemoteId': 'plot-r1',
        'body': {'name': 'Nord', 'areaHa': 0.9},
      }),
    );

    await session.loadPlots(owner);
    expect(session.plots['PR-1']!.single.areaHa, 0.9);
    expect(session.plots['PR-1']!.single.label, 'Nord');
    expect((await db.plotByClientId('PA-1'))!.syncStatus, 'pending');
  });

  test('flush réel : succès, retry réseau, WAIT, sent, pas de double envoi',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    final outbox = Get.find<OutboxService>();
    final session = Get.find<SessionService>();
    session.appRole.value = AppRole.producer;
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: AuthUser.producerRole,
    ));

    await outbox.enqueueOrReplace(
      clientMutationId: 'me-exp-1',
      entity: 'me_expense',
      operation: 'create',
      payload: {
        'body': {'amountFcfa': 1000}
      },
    );
    expect(await outbox.flush(), 1);
    expect((await db.unfinishedOutbox()), isEmpty);
    final postsAfterFirst = api.calls.where((c) => c == 'POST /me/expenses');
    expect(postsAfterFirst, hasLength(1));
    expect(await outbox.flush(), 0);
    expect(api.calls.where((c) => c == 'POST /me/expenses'), hasLength(1));

    await outbox.enqueueOrReplace(
      clientMutationId: 'me-sale-1',
      entity: 'me_sale',
      operation: 'create',
      payload: {
        'body': {'quantityKg': 2}
      },
    );
    api.networkDown = true;
    expect(await outbox.flush(), 0);
    expect((await db.unfinishedOutbox()).single.status, 'pending');
    api.networkDown = false;
    // Backoff : on force nextAttemptAt dans le passé.
    final sale = (await db.unfinishedOutbox()).single;
    await db.markOutbox(sale.id,
        status: 'pending', clearNextAttempt: true, attempts: 0);
    expect(await outbox.flush(), 1);

    session.appRole.value = AppRole.technician;
    await outbox.enqueueOrReplace(
      clientMutationId: 'plot-validate:PA-WAIT',
      entity: 'plot',
      operation: 'validate',
      payload: {
        'plotClientId': 'PA-WAIT',
        'ownerClientId': 'PR-1',
        'body': <String, dynamic>{},
      },
    );
    expect(await outbox.flush(), 0);
    final wait = (await db.unfinishedOutbox())
        .firstWhere((e) => e.clientMutationId == 'plot-validate:PA-WAIT');
    expect(wait.lastError, contains('WAIT:'));
    expect(wait.status, 'pending');
  });

  test('succès en ligne : markSent empêche le rejeu', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    final outbox = Get.find<OutboxService>();
    await outbox.enqueueOrReplace(
      clientMutationId: 'corr-online',
      entity: 'correction',
      operation: 'create',
      payload: {
        'remoteId': 'rid-1',
        'changes': [
          {'field': 'village', 'from': 'A', 'to': 'B'}
        ],
        'motif': 'test motif long',
      },
    );
    await api.post('/producers/rid-1/corrections', body: {});
    await outbox.markSent('corr-online');
    expect(await outbox.flush(), 0);
    expect(api.calls.where((c) => c.contains('/corrections')), hasLength(1));
  });

  test('dossier créé sans submit : reprise sans second POST /dossiers',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    final outbox = Get.find<OutboxService>();
    api.failSubmit = true;
    await outbox.enqueueProducerCreate({
      'firstName': 'Awa',
      'lastName': 'Diop',
      'clientCode': 'PR-NEW',
    });
    expect(await outbox.flush(), 0);
    expect(api.dossierPosts, 1);
    final pending = await db.unfinishedOutbox();
    expect(pending, isNotEmpty);
    expect(pending.first.payloadJson, contains('dos-1'));

    api.failSubmit = false;
    final row = pending.first;
    await db.markOutbox(row.id,
        status: 'pending', clearNextAttempt: true, attempts: 0);
    expect(await outbox.flush(), 1);
    expect(api.dossierPosts, 1);
    expect(api.calls.where((c) => c.contains('/submit')), hasLength(2));
  });

  test('validate enfilé même sans remoteId', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    const owner = Producer(
      initials: 'AD',
      name: 'Awa Diop',
      village: 'Mboro',
      age: 30,
      tint: AppColors.lime,
      code: 'PR-1',
    );
    const plot = Plot(
      'PA-LOC',
      '0,20 ha',
      'Cultures',
      'Relevée',
      AppColors.blueSoft,
      AppColors.blueInk,
      clientId: 'PA-LOC',
      areaHa: 0.2,
    );
    session.plots['PR-1'] = [plot];
    await session.validatePlot(owner, plot);
    final rows = await db.unfinishedOutbox();
    expect(rows, isNotEmpty);
    expect(rows.single.operation, 'validate');
    expect(rows.single.clientMutationId, 'plot-validate:PA-LOC');
  });

  test(
      'changement de compte : l’outbox du précédent ne part pas sous le nouveau JWT',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    final outbox = Get.find<OutboxService>();
    session.appRole.value = AppRole.producer;
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: AuthUser.producerRole,
    ));
    await outbox.enqueueOrReplace(
      clientMutationId: 'me-exp-A',
      entity: 'me_expense',
      operation: 'create',
      payload: {
        'body': {'amountFcfa': 500}
      },
    );
    expect((await db.unfinishedOutbox()).single.accountId, 'prod-A');

    await session.adoptProducerAccount('prod-B');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-B',
      email: 'b@test',
      name: 'Bineta',
      role: AuthUser.producerRole,
    ));
    api.calls.clear();
    expect(await outbox.flush(), 0);
    expect(api.calls.where((c) => c.contains('/me/expenses')), isEmpty);
    expect((await db.unfinishedOutbox()).single.accountId, 'prod-A');

    await session.adoptProducerAccount('prod-A');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: AuthUser.producerRole,
    ));
    expect(await outbox.flush(), 1);
    expect(api.calls.where((c) => c == 'POST /me/expenses'), hasLength(1));
  });

  test('GET dossiers garde un brouillon local', () {
    final merged = mergeDossierLists(
      [
        Dossier({'id': 'local:abc', 'status': 'brouillon'})
      ],
      [
        Dossier({'id': 'dos-1', 'status': 'soumis'})
      ],
      {'local:abc'},
    );
    expect(merged.map((d) => d.id), ['local:abc', 'dos-1']);
  });

  test('création dossier en ligne : pas de doublon local + serveur', () {
    final merged = mergeDossierLists(
      [
        Dossier({'id': 'dos-1', 'status': 'brouillon'})
      ],
      [
        Dossier({'id': 'dos-1', 'status': 'brouillon'})
      ],
      {'local:abc'},
    );
    expect(merged.map((d) => d.id), ['dos-1']);
  });

  test('GET annuaire en ligne applique le serveur si l’outbox est sent',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    session.producers.assignAll([
      const Producer(
        initials: 'AD',
        name: 'Awa Diop',
        village: 'Notto',
        age: 30,
        tint: AppColors.lime,
        code: 'PR-1',
        remoteId: 'rid-1',
      ),
    ]);
    await db.upsertProducer(LocalProducersCompanion.insert(
      clientId: 'PR-1',
      code: 'PR-1',
      firstName: 'Awa',
      lastName: 'Diop',
      village: const Value('Notto'),
      remoteId: const Value('rid-1'),
      tenantId: const Value('scoop-1'),
      updatedAt: DateTime.now(),
    ));
    await db.enqueueOutbox(
      clientMutationId: 'producer-update:PR-1',
      entity: 'producer',
      operation: 'update',
      payloadJson: jsonEncode({'clientCode': 'PR-1', 'village': 'Notto'}),
    );
    final row = (await db.unfinishedOutbox()).single;
    await db.markOutbox(row.id, status: 'sent');

    session.applyServerProducers([
      const Producer(
        initials: 'AD',
        name: 'Awa Diop',
        village: 'Mboro',
        age: 30,
        tint: AppColors.lime,
        code: 'PR-1',
        remoteId: 'rid-1',
      ),
    ]);
    await session.hydrateLocalProducers();
    expect(session.producers.single.village, 'Mboro');
  });

  test('loadFiche garde un me_producer pending', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    Get.put(ProducerMeService(), permanent: true);
    final session = Get.find<SessionService>();
    session.appRole.value = AppRole.producer;
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: AuthUser.producerRole,
    ));
    final space = ProducerSpace();
    space.fiche.assignAll({'village': 'Notto', 'phone': '77'});
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'me-producer',
      entity: 'me_producer',
      operation: 'update',
      payload: {
        'body': {'village': 'Notto'}
      },
    );
    await space.loadFiche();
    expect(space.fiche['village'], 'Notto');
  });

  test('pas de doublon de plan après envoi', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    Get.put(ProducerMeService(), permanent: true);
    final session = Get.find<SessionService>();
    session.appRole.value = AppRole.producer;
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: AuthUser.producerRole,
    ));
    final space = ProducerSpace();
    await space.savePlanLocal(
      campaign: 'Hivernage',
      lines: [
        {'crop': 'Mil', 'areaHa': 0.2, 'plotCode': 'PA-1'}
      ],
      notes: '',
    );
    expect(space.plans.where((p) => p.id.startsWith('local:')), isEmpty);
    expect(space.plans.where((p) => p.id == 'plan-srv'), hasLength(1));
  });

  test('GET /me/plots relu hors ligne depuis Drift', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = FakeApiClient();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    session.appRole.value = AppRole.producer;
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: AuthUser.producerRole,
    ));
    await session.persistServerMyPlots([
      {
        'id': 'plot-srv',
        'code': 'PA-SRV',
        'landmark': 'Nord',
        'areaHa': 0.4,
      }
    ]);
    session.plots.remove('MOI');
    Get.find<NetworkService>().online.value = false;
    await session.restoreProducerSpace();
    expect(
        MyPlots.registered()
            .any((p) => p.remoteId == 'plot-srv' || p.code == 'PA-SRV'),
        isTrue);
    expect(
        MyPlots.list()
            .any((p) => p.remoteId == 'plot-srv' || p.code == 'PA-SRV'),
        isFalse);
  });
}
