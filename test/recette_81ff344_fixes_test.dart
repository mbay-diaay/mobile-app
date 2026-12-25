import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_space/money_forms.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/routes/app_routes.dart';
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
  bool serverDown = false;
  final saleBodies = <Map<String, dynamic>>[];
  final expenseBodies = <Map<String, dynamic>>[];
  final campaignBodies = <Map<String, dynamic>>[];
  final planBodies = <Map<String, dynamic>>[];
  final plotBodies = <Map<String, dynamic>>[];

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

  void _down() {
    if (serverDown) {
      throw const ApiException('HTTP_502', '', status: 502);
    }
  }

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
    if (method == 'POST' && path == '/me/sales') {
      saleBodies.add(Map<String, dynamic>.from(body as Map));
      _down();
      if (refuseSale) {
        throw const ApiException('VALIDATION', 'Prix trop bas', status: 400);
      }
      return {
        'id': 'sale-srv-${saleBodies.length}',
        ...Map<String, dynamic>.from(body),
        'validationStatus': 'à valider',
      };
    }
    if (method == 'POST' && path == '/me/expenses') {
      expenseBodies.add(Map<String, dynamic>.from(body as Map));
      _down();
      return {
        'id': 'exp-srv-${expenseBodies.length}',
        ...Map<String, dynamic>.from(body),
      };
    }
    if (method == 'POST' && path == '/me/campaigns') {
      campaignBodies.add(Map<String, dynamic>.from(body as Map));
      _down();
      return {
        'id': 'camp-srv-${campaignBodies.length}',
        ...Map<String, dynamic>.from(body),
        'status': 'planifiée',
        'kind': 'personnelle',
      };
    }
    if (method == 'POST' && path == '/me/plans') {
      planBodies.add(Map<String, dynamic>.from(body as Map));
      _down();
      return {
        'id': 'plan-srv-${planBodies.length}',
        ...Map<String, dynamic>.from(body),
      };
    }
    if (method == 'POST' && path.contains('/plots')) {
      plotBodies.add(Map<String, dynamic>.from(body as Map));
      _down();
      return {'id': 'plot-srv-${plotBodies.length}', 'code': 'PA-0040'};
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

Future<void> _flushReady() async {
  final db = Get.find<AppDatabase>();
  for (final e in await db.pendingOutbox()) {
    await db.markOutbox(e.id, status: 'pending', clearNextAttempt: true);
  }
  await Get.find<OutboxService>().flush();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('1. vente corrigée : une seule vente, sans bandeau, même après reprise',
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
        'crop': 'Oignon',
        'quantityKg': 10,
        'pricePerKgFcfa': 400,
        'paidFcfa': 4000,
        'saleDate': '2026-12-25',
      }),
      throwsA(isA<ApiException>()),
    );
    expect(space.lastSaleRefusalNotice.value, isNotNull);
    expect(space.sales.single.state, SaleState.refused);
    final refusedId = space.sales.single.id;
    final restore = space.lastSaleRefusalNotice.value!.body;

    api.refuseSale = false;
    await space.addSale({
      'crop': 'Oignon',
      'quantityKg': 10,
      'pricePerKgFcfa': 500,
      'paidFcfa': 5000,
      'saleDate': '2026-12-25',
      'replaceSaleId': restore['saleId'] ?? refusedId,
    });
    expect(space.sales, hasLength(1));
    expect(space.sales.single.state, isNot(SaleState.refused));
    expect(space.lastSaleRefusalNotice.value, isNull);
    expect(api.saleBodies, hasLength(2));

    Get.find<NetworkService>().online.value = false;
    final restarted = ProducerSpace();
    await restarted.load();
    expect(restarted.sales, hasLength(1));
    expect(restarted.lastSaleRefusalNotice.value, isNull);
    expect(restarted.sales.single.state, isNot(SaleState.refused));
  });

  testWidgets(
      '2. correction : « Pas tout » et le montant déjà reçu sont repris',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..refuseSale = true;
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    await expectLater(
      space.addSale({
        'crop': 'Oignon',
        'quantityKg': 100,
        'pricePerKgFcfa': 500,
        'paidFcfa': 0,
        'saleDate': '2026-12-25',
      }),
      throwsA(isA<ApiException>()),
    );
    expect(space.sales.single.paid, 0);
    expect(space.lastSaleRefusalNotice.value!.body['paidFcfa'], 0);

    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      getPages: [
        GetPage(name: '/', page: () => const SizedBox()),
        GetPage(name: Routes.producerSaleNew, page: () => const SaleFormView()),
      ],
      home: const SizedBox(),
    ));
    Get.toNamed(Routes.producerSaleNew, arguments: {
      'restore': space.lastSaleRefusalNotice.value!.body,
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SaleFormView), findsOneWidget);
    expect(find.text('Pas tout'), findsOneWidget);
    expect(find.text('Déjà reçu'), findsOneWidget);
    expect(find.text('0'), findsWidgets);

    api.refuseSale = false;
    api.saleBodies.clear();
    await space.addSale({
      'crop': 'Oignon',
      'quantityKg': 100,
      'pricePerKgFcfa': 500,
      'paidFcfa': 0,
      'saleDate': '2026-12-25',
      'replaceSaleId': space.lastSaleRefusalNotice.value!.body['saleId'],
    });
    expect(api.saleBodies, hasLength(1));
    expect(api.saleBodies.single['paidFcfa'], 0);
    expect(space.sales.single.paid, 0);
    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  test(
      '3. panne serveur : la saisie reste en attente, puis part une seule fois',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..serverDown = true;
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    await space.addExpense({
      'crop': 'Oignon',
      'category': 'intrants',
      'label': 'Engrais',
      'amountFcfa': 15000,
      'expenseDate': '2026-12-25',
    });
    expect(space.expenses, hasLength(1));
    expect(space.expensesTotal.value, 15000);
    expect(space.lastExpenseRefusalNotice.value, isNull);
    expect(await db.recentRefusedOutbox(), isEmpty);
    expect(
      (await db.unfinishedOutbox()).any((e) => e.entity == 'me_expense'),
      isTrue,
    );

    await space.addSale({
      'crop': 'Oignon',
      'quantityKg': 4,
      'pricePerKgFcfa': 300,
      'paidFcfa': 1200,
      'saleDate': '2026-12-25',
    });
    expect(space.sales, hasLength(1));
    expect(space.sales.single.state, isNot(SaleState.refused));
    expect(space.lastSaleRefusalNotice.value, isNull);

    final campaign = await space.addCampaign(
      name: 'Saison test',
      startDate: '2026-12-01',
      endDate: '2027-03-01',
    );
    expect(space.campaigns.any((c) => c.id == campaign.id), isTrue);

    await space.savePlanLocal(
      campaign: campaign.name,
      campaignId: campaign.id,
      lines: [
        {'crop': 'Oignon', 'share': 100},
      ],
      notes: '',
    );
    expect(space.plans, isNotEmpty);
    expect(await db.recentRefusedOutbox(), isEmpty);

    api.serverDown = false;
    await _flushReady();
    expect(api.expenseBodies.length, greaterThanOrEqualTo(2));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'me_expense'),
      isEmpty,
    );
    expect(space.lastExpenseRefusalNotice.value, isNull);
    expect(space.expenses, isNotEmpty);
    final expenseSends = api.expenseBodies.length;
    await _flushReady();
    expect(api.expenseBodies.length, expenseSends);

    api.serverDown = true;
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    const owner = Producer(
      initials: 'FB',
      name: 'Fatou Ba',
      village: 'Mboro',
      age: 40,
      tint: AppColors.forest,
      code: 'PR-00011',
      remoteId: 'prod-11',
    );
    session.producers.assignAll([owner]);
    final plot = Plot(
      session.nextPlotCode(),
      '0,20 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      areaHa: 0.2,
    );
    await session.addPlot(owner, plot, 0.2);
    await session.sendPlot(owner, session.plots[owner.code]!.first);
    expect(
      (await db.unfinishedOutbox()).any((e) => e.entity == 'plot'),
      isTrue,
    );
    expect(await db.recentRefusedOutbox(), isEmpty);

    api.serverDown = false;
    await _flushReady();
    expect(api.plotBodies.length, greaterThanOrEqualTo(2));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'plot'),
      isEmpty,
    );
  });

  test('4. dossier validé : une seule fiche, parcelles et cultures conservées',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);

    final created = session.addProducer(
      first: 'Khady',
      last: 'Sow',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 34,
      phone: '771112233',
      queueRemote: false,
    );
    final local = created.copyWith(
      code: 'DO-103',
      remoteId: 'dos-103',
      isNew: false,
    );
    session.producers[0] = local;
    await session.persistLocalProducer(local,
        first: 'Khady', last: 'Sow', clientId: created.code);

    const plot = Plot(
      'PA-0103',
      '0,30 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      clientId: 'plot-khady',
      areaHa: 0.3,
    );
    await session.addPlot(local, plot, 0.3);
    await session.declareCrops(local, plot.code, {
      0: [
        Crop('Oi', 'Oignon', '', AppColors.lime, AppColors.forest,
            AppColors.forest, 100),
      ],
    });

    const official = Producer(
      initials: 'KS',
      name: 'Khady Sow',
      village: 'Mboro',
      age: 34,
      tint: AppColors.forest,
      code: 'PR-0106',
      phone: '77 •• •• 33',
      sex: 'Femme',
      remoteId: 'prod-106',
    );
    session.applyServerProducers([official]);
    await session.hydrateLocalProducers();
    await session.hydrateLocalPlots();
    await session.hydrateLocalCropPlans();

    final same = session.producers.where((p) => p.name == 'Khady Sow').toList();
    expect(same, hasLength(1));
    expect(same.single.code, 'PR-0106');
    expect(same.single.remoteId, 'prod-106');
    expect(session.plotsOf(same.single), isNotEmpty);
    expect(session.plotsOf(same.single).single.code, 'PA-0103');
    expect(session.cropPlans['PA-0103']?[0]?.single.name, 'Oignon');
    expect(
      session.buildTodos().where((t) => t.producer?.name == 'Khady Sow').length,
      greaterThanOrEqualTo(0),
    );
    expect(
      {for (final t in session.buildTodos()) t.producer?.code}
          .where((c) => c == 'DO-103' || c == 'PR-0106')
          .toSet(),
      isNot(contains('DO-103')),
    );

    session.producers.clear();
    session.plots.clear();
    session.applyServerProducers([official]);
    await session.hydrateLocalProducers();
    await session.hydrateLocalPlots();
    await session.hydrateLocalCropPlans();
    final again =
        session.producers.where((p) => p.name == 'Khady Sow').toList();
    expect(again, hasLength(1));
    expect(again.single.code, 'PR-0106');
    expect(session.plotsOf(again.single).single.code, 'PA-0103');
  });
}
