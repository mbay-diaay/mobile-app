import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  bool refuseSale = false;
  final plotBodies = <Map<String, dynamic>>[];
  final saleBodies = <Map<String, dynamic>>[];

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
    if (method == 'GET' && path == '/me') {
      return {
        'id': 'prod-A',
        'name': 'Awa',
        'role': 'producteur',
        'scoopId': 'scoop-1',
      };
    }
    if (method == 'GET' &&
        (path == '/me/summary' ||
            path == '/me/expenses' ||
            path == '/me/sales' ||
            path == '/me/credits' ||
            path == '/me/plans' ||
            path == '/me/campaigns' ||
            path == '/me/producer' ||
            path == '/me/plots')) {
      if (path == '/me/summary') {
        return {
          'producer': {'producerName': 'Awa', 'producerId': 'prod-A'},
        };
      }
      if (path == '/me/producer') {
        return {'village': 'Mboro', 'missing': <String>[]};
      }
      return <Map<String, dynamic>>[];
    }
    if (method == 'POST' && path.contains('/plots')) {
      plotBodies.add(Map<String, dynamic>.from(body as Map));
      return {'id': 'plot-srv-${plotBodies.length}', 'code': 'PA-0040'};
    }
    if (method == 'POST' && path == '/me/sales') {
      saleBodies.add(Map<String, dynamic>.from(body as Map));
      if (refuseSale) {
        throw const ApiException('VALIDATION', 'Prix trop bas', status: 400);
      }
      return {
        'id': 'sale-srv-${saleBodies.length}',
        ...Map<String, dynamic>.from(body),
        'validationStatus': 'à valider',
      };
    }
    if (method == 'POST') return {'id': 'srv-1'};
    return {'ok': true};
  }
}

Future<void> _boot(_FakeApi api, AppDatabase db) async {
  Get.testMode = true;
  Get.reset();
  SharedPreferences.setMockInitialValues({});
  Get.put<AppDatabase>(db, permanent: true);
  Get.put<ApiClient>(api, permanent: true);
  Get.put(NetworkService(), permanent: true);
  Get.find<NetworkService>().online.value = true;
  final session = SessionService();
  await session.init();
  Get.put<SessionService>(session, permanent: true);
  Get.put(ProducersService(client: api), permanent: true);
  Get.put(ProducerMeService(client: api), permanent: true);
  Get.put(OutboxService(db: db, client: api), permanent: true);
  Get.addTranslations(AppTranslations().keys);
  Get.locale = const Locale('fr', 'SN');
}

Future<void> _close(AppDatabase db) async {
  if (Get.isRegistered<NetworkService>()) {
    Get.find<NetworkService>().onClose();
  }
  if (Get.isRegistered<OutboxService>()) {
    Get.find<OutboxService>().onClose();
  }
  Get.reset();
  await db.close();
}

Future<void> _loginProducer() async {
  final session = Get.find<SessionService>();
  await session.setAppRole(AppRole.producer);
  await session.adoptProducerAccount('prod-A');
  await session.saveProducerUser(const AuthUser(
    id: 'prod-A',
    email: 'a@test',
    name: 'Awa',
    role: 'producteur',
  ));
  Get.find<NetworkService>().online.value = true;
}

const _owner = Producer(
  initials: 'FB',
  name: 'Fatou Ba',
  village: 'Mboro',
  age: 40,
  tint: AppColors.forest,
  code: 'PR-00011',
  remoteId: 'prod-11',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('1. saisie sans GPS : ni contour, ni lat, ni lng', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);

    final plot = Plot(
      session.nextPlotCode(),
      '0,20 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      areaHa: 0.2,
    );
    await session.sendPlot(_owner, plot);
    expect(api.plotBodies, isNotEmpty);
    final body = api.plotBodies.last;
    expect(body.containsKey('contour'), isFalse);
    expect(body.containsKey('lat'), isFalse);
    expect(body.containsKey('lng'), isFalse);
    expect(body['areaHa'], 0.2);
  });

  test(
      '2. deux producteurs hors ligne gardent des codes distincts après reprise',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    Get.find<NetworkService>().online.value = false;

    final first = session.addProducer(
      first: 'Awa',
      last: 'Diop',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      queueRemote: false,
    );
    await session.persistLocalProducer(first, first: 'Awa', last: 'Diop');
    await session.bumpProducerSeqFromStore();

    final restarted = SessionService();
    await restarted.init();
    await restarted.hydrateLocalProducers();
    await restarted.bumpProducerSeqFromStore();
    final secondCode = restarted.nextProducerCode();
    expect(first.code, isNot(secondCode));
    expect(restarted.producers.where((p) => p.code == first.code), isNotEmpty);
  });

  test('technicien hors ligne : parcelle et cultures restent après reprise',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    session.producers.assignAll([_owner]);
    Get.find<NetworkService>().online.value = false;

    final plot = Plot(
      session.nextPlotCode(),
      '0,25 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      areaHa: 0.25,
    );
    final remote = await session.sendPlot(_owner, plot);
    expect(remote, isNull);
    expect(api.plotBodies, isEmpty);

    await session.declareCrops(_owner, plot.code, {
      0: [
        Crop('To', 'Tomate', '', AppColors.lime, AppColors.forest,
            AppColors.forest, 100),
      ],
    });
    await session.sendCrops(_owner, plot.code);
    expect(
      (await db.unfinishedOutbox()).any((e) => e.entity == 'plot'),
      isTrue,
    );
    expect(
      (await db.unfinishedOutbox()).any((e) => e.entity == 'crops'),
      isTrue,
    );

    session.plots.clear();
    session.cropPlans.clear();
    await session.hydrateLocalPlots();
    await session.hydrateLocalCropPlans();
    expect(session.plots[_owner.code], isNotEmpty);
    expect(session.plots[_owner.code]!.single.areaHa, closeTo(0.25, 0.001));
    expect(session.cropPlans[plot.code]?[0]?.single.name, 'Tomate');
  });

  test('3. producteur créé en ligne : une seule fiche après relecture locale',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);

    final local = session.addProducer(
      first: 'Awa',
      last: 'Diop',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      phone: '771112233',
      queueRemote: false,
    );
    await session.persistLocalProducer(local, first: 'Awa', last: 'Diop');
    session.reconcileProducerCreate(
      payload: {
        'firstName': 'Awa',
        'lastName': 'Diop',
        'phone': '771112233',
        'clientCode': local.code,
      },
      remoteId: 'dos-1',
      code: 'DO-100',
    );
    await session.persistLocalProducer(
      session.producers.firstWhere((p) => p.remoteId == 'dos-1'),
      first: 'Awa',
      last: 'Diop',
      clientId: local.code,
    );
    session.applyServerProducers([
      const Producer(
        initials: 'AD',
        name: 'Awa Diop',
        village: 'Mboro',
        age: 0,
        tint: AppColors.forest,
        code: 'DO-100',
        phone: '+221 771112233',
        remoteId: 'dos-1',
      ),
    ]);
    await session.hydrateLocalProducers();
    final same = session.producers
        .where((p) => p.name == 'Awa Diop' || p.remoteId == 'dos-1')
        .toList();
    expect(same, hasLength(1));
    expect(same.single.code, 'DO-100');
  });

  test('4. vente refusée : plus à valider, hors recettes, envoi réessayable',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..refuseSale = true;
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    await expectLater(
      space.addSale({
        'crop': 'Tomate',
        'quantityKg': 10,
        'pricePerKgFcfa': 500,
        'saleDate': '2026-12-25',
      }),
      throwsA(isA<ApiException>()),
    );
    expect(space.sales, hasLength(1));
    expect(space.sales.single.state, SaleState.refused);
    expect(space.sales.single.refusalReason, isNotEmpty);
    expect(space.salesTotal.value, 0);
    expect(space.lastSaleRefusalNotice.value?.reason, isNotEmpty);

    final refused = await db.recentRefusedOutbox();
    expect(refused, isNotEmpty);

    api.refuseSale = false;
    Get.find<NetworkService>().online.value = false;
    await space.addSale({
      'crop': 'Oignon',
      'quantityKg': 3,
      'pricePerKgFcfa': 200,
      'saleDate': '2026-12-25',
    });
    final pendingSale =
        (await db.unfinishedOutbox()).firstWhere((e) => e.entity == 'me_sale');
    await db.markOutbox(pendingSale.id,
        status: 'dead', error: 'Trop de tentatives', attempts: 8);
    Get.find<NetworkService>().online.value = true;
    final retried = await Get.find<OutboxService>().retryBlocked();
    expect(retried, greaterThan(0));
    final after = await db.outboxByMutationId(pendingSale.clientMutationId);
    expect(after?.status, isNot('dead'));
    expect(api.saleBodies.length, greaterThan(1));
  });

  test('5. déconnexion : le nombre de saisies non envoyées est connu',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    Get.find<NetworkService>().online.value = false;
    final space = ProducerSpace();
    Get.put(space);
    await space.addSale({
      'crop': 'Oignon',
      'quantityKg': 4,
      'pricePerKgFcfa': 300,
      'saleDate': '2026-12-25',
    });
    final open = await db.unfinishedOutbox();
    expect(open.where((e) => e.entity == 'me_sale'), isNotEmpty);
    expect(
      'prod.logoutConfirmUnsent'.trParams({'n': '${open.length}'}),
      contains('${open.length}'),
    );
  });

  test('6. sync : refus à part, parcelle nommée par son code', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..refuseSale = true;
    await _boot(api, db);
    await _loginProducer();
    final session = Get.find<SessionService>();
    final space = ProducerSpace();
    Get.put(space);

    const plot = Plot(
      'PA-0040',
      '0,20 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      areaHa: 0.2,
      clientId: '6b1356ad-5502-aaaa',
    );
    await session.sendPlot(MyPlotsOwner.owner, plot);

    try {
      await space.addSale({
        'crop': 'Tomate',
        'quantityKg': 2,
        'pricePerKgFcfa': 100,
        'saleDate': '2026-12-25',
      });
    } on ApiException {
      // Refus attendu.
    }
    await session.refreshPendingFromOutbox();
    expect(session.recentSent.any((e) => e.label.contains('Refusé')), isFalse);
    expect(
      session.recentSent
          .any((e) => e.label.contains('Tomate') || e.label.contains('Vente')),
      isFalse,
    );
    expect(session.recentRefused, isNotEmpty);
    expect(
      session.recentSent.any((e) => e.label.contains('6b1356ad')),
      isFalse,
    );
    expect(
      [...session.pending, ...session.recentSent]
          .any((e) => e.label.contains('PA-0040')),
      isTrue,
    );
  });
}

/// Propriétaire producteur, même code que l'espace connecté.
abstract final class MyPlotsOwner {
  static const owner = Producer(
    initials: 'MOI',
    name: 'Moi',
    village: 'Mboro',
    age: 0,
    tint: AppColors.forest,
    code: 'MOI',
  );
}
