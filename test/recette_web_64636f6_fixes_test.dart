import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_space/campaigns_tab.dart';
import 'package:mbay_diaay/app/modules/producer_space/money_tab.dart';
import 'package:mbay_diaay/app/modules/producer_space/my_plots.dart';
import 'package:mbay_diaay/app/modules/producer_space/plan_form.dart';
import 'package:mbay_diaay/app/modules/producer_space/plots_tab.dart';
import 'package:mbay_diaay/app/modules/producer_space/producer_shell.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_api_body.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  bool failStatus = false;
  final plotBodies = <Map<String, dynamic>>[];
  final campaigns = <Map<String, dynamic>>[];
  final plans = <Map<String, dynamic>>[];
  final sales = <Map<String, dynamic>>[];
  var statusPatches = 0;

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
    if (method == 'GET' && path == '/me/campaigns') return campaigns;
    if (method == 'GET' && path == '/me/plans') return plans;
    if (method == 'GET' &&
        (path == '/me/summary' ||
            path == '/me/expenses' ||
            path == '/me/sales' ||
            path == '/me/credits' ||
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
      if (path == '/me/sales') return sales;
      return <Map<String, dynamic>>[];
    }
    if (method == 'POST' && path == '/me/campaigns') {
      final created = {
        'id': 'camp-srv-${campaigns.length + 1}',
        'name': (body as Map)['name'],
        'startDate': body['startDate'],
        'endDate': body['endDate'],
        'status': 'planifiée',
        'kind': 'personnelle',
      };
      campaigns.add(created);
      return created;
    }
    if (method == 'PATCH' && path.contains('/status')) {
      statusPatches++;
      if (failStatus) {
        throw const ApiException('NETWORK', 'Pas de réseau', status: 0);
      }
      final id = path.split('/')[3];
      final i = campaigns.indexWhere((c) => c['id'] == id);
      if (i >= 0) campaigns[i] = {...campaigns[i], 'status': 'en cours'};
      return {'ok': true, 'status': 'en cours'};
    }
    if (method == 'POST' && path == '/me/plans') {
      final created = {
        'id': 'plan-srv-${plans.length + 1}',
        ...Map<String, dynamic>.from(body as Map),
      };
      plans.add(created);
      return created;
    }
    if (method == 'POST' && path == '/me/plots') {
      plotBodies.add(Map<String, dynamic>.from(body as Map));
      return {'id': 'plot-srv-${plotBodies.length}'};
    }
    if (method == 'POST') return {'id': 'srv-1'};
    return {'ok': true};
  }
}

Future<void> _boot(_FakeApi api, AppDatabase db) async {
  Get.testMode = false;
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
}

Future<void> _loginProducer() async {
  final session = Get.find<SessionService>();
  await session.setAppRole(AppRole.producer);
  await session.adoptProducerAccount('prod-A');
  await session.saveProducerUser(const AuthUser(
    id: 'prod-A',
    email: 'a@test',
    name: 'Awa',
    role: AuthUser.producerRole,
  ));
}

Future<void> _flushIdle() async {
  final outbox = Get.find<OutboxService>();
  for (var i = 0; i < 40 && outbox.flushing.value; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  await outbox.flush();
  for (var i = 0; i < 40 && outbox.flushing.value; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _closeGet(AppDatabase db) async {
  if (Get.isRegistered<NetworkService>()) {
    Get.find<NetworkService>().onClose();
  }
  if (Get.isRegistered<OutboxService>()) {
    Get.find<OutboxService>().onClose();
  }
  Get.reset();
  await db.close();
}

void _setOnline(bool online) {
  final net = Get.find<NetworkService>();
  net.simulatedOffline.value = !online;
  net.online.value = online;
}

Future<void> _finishUi(WidgetTester tester, AppDatabase db) async {
  await tester.pump(const Duration(seconds: 3));
  if (Get.isSnackbarOpen) {
    Get.closeAllSnackbars();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
  if (Get.isRegistered<OutboxService>()) {
    Get.find<OutboxService>().onClose();
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  await db.close();
  Get.reset();
}

void _ignoreOverflow() {
  final report = FlutterError.onError;
  FlutterError.onError = (details) {
    if ('${details.exception}'.contains('overflowed')) return;
    report?.call(details);
  };
  addTearDown(() => FlutterError.onError = report);
}

Widget _app({required Widget home}) => GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      home: home,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('saisie déclarée : le corps n\'envoie pas de centroid inventé', () {
    expect(
      plotBodyForApi({
        'mode': 'declaree',
        'areaHa': 0.2,
        'centroid': {'lat': 15.14, 'lng': -16.885},
        'clientId': 'local-1',
      }),
      {'mode': 'declaree', 'areaHa': 0.2},
    );
  });

  test('POST /me/plots sans GPS : seulement mode et areaHa', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final session = Get.find<SessionService>();
    await session.bumpPlotSeqFromStore();
    final plot = Plot(
      session.nextPlotCode(),
      '0,20 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      clientId: session.newPlotClientId(),
      areaHa: 0.2,
      lat: 15.14,
      lng: -16.885,
    );
    await session.sendPlot(MyPlots.owner(), plot);
    expect(api.plotBodies, hasLength(1));
    expect(api.plotBodies.single.keys.toSet(), {'mode', 'areaHa'});
    expect(api.plotBodies.single['mode'], 'declaree');
    expect(api.plotBodies.single.containsKey('centroid'), isFalse);
  });

  Future<void> planCloseScenario(WidgetTester tester,
      {required bool online}) async {
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    _ignoreOverflow();
    final db = AppDatabase(NativeDatabase.memory());
    final api = _FakeApi();
    api.campaigns.add({
      'id': 'camp-1',
      'name': 'Oignon 2027',
      'startDate': '2026-12-01',
      'endDate': '2027-06-01',
      'status': 'en cours',
      'kind': 'personnelle',
    });
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    await tester.runAsync(space.load);
    space.campaigns.assignAll([
      Campaign.fromJson(api.campaigns.first),
    ]);
    _setOnline(online);
    final session = Get.find<SessionService>();
    await session.bumpPlotSeqFromStore();
    final plot = Plot(
      session.nextPlotCode(),
      '0,20 ha',
      'Cultures à déclarer',
      'Relevée',
      AppColors.blueSoft,
      AppColors.blueInk,
      clientId: session.newPlotClientId(),
      areaHa: 0.2,
      label: 'Nord',
    );
    await session.addPlot(MyPlots.owner(), plot, plot.areaHa);

    await tester.pumpWidget(_app(home: const Scaffold(body: Text('retour'))));
    await tester.pump();
    Get.to(() => const PlanFormView(campaign: 'Oignon 2027'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PlanFormView), findsOneWidget);
    expect(find.text('Pour quelle période ?'), findsOneWidget);
    expect(find.text('Pour quelle saison ?'), findsNothing);

    final state = tester.state<PlanFormViewState>(find.byType(PlanFormView));
    state.debugAddLine(
      crop: 'Oignon',
      areaHa: 0.2,
      plotKey: plot.remoteId ?? 'local:${plot.localId}',
      plotTitle: 'Nord',
    );
    state.debugGo(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(state.debugSave);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(PlanFormView), findsNothing);
    expect(find.text('retour'), findsOneWidget);
    expect(
      find.text(online ? 'Plan enregistré' : 'offline.kept'.tr,
          skipOffstage: false),
      findsOneWidget,
    );

    await _finishUi(tester, db);
  }

  testWidgets('plan enregistré : la page se ferme, en ligne', (tester) async {
    await planCloseScenario(tester, online: true);
  });

  testWidgets('plan enregistré : la page se ferme, hors ligne', (tester) async {
    await planCloseScenario(tester, online: false);
  });

  Future<void> periodCloseScenario(WidgetTester tester,
      {required bool online}) async {
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    _ignoreOverflow();
    final db = AppDatabase(NativeDatabase.memory());
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    await tester.runAsync(space.load);
    _setOnline(online);

    await tester.pumpWidget(_app(home: const Scaffold(body: Text('retour'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final opened = showNewCampaignSheet(startNow: false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(NewCampaignSheet), findsOneWidget);
    expect(
        find.text('Glissez pour créer', skipOffstage: false), findsOneWidget);
    final state =
        tester.state<NewCampaignSheetState>(find.byType(NewCampaignSheet));
    state.name.text = 'Oignon 2027';
    await tester.runAsync(state.debugCreate);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await opened;

    expect(find.byType(NewCampaignSheet), findsNothing);
    expect(find.text('retour'), findsOneWidget);
    expect(
      find.text(online ? 'prod.campaigns.created'.tr : 'offline.kept'.tr,
          skipOffstage: false),
      findsOneWidget,
    );

    await _finishUi(tester, db);
  }

  testWidgets('période créée : la page se ferme, en ligne', (tester) async {
    await periodCloseScenario(tester, online: true);
  });

  testWidgets('période créée : la page se ferme, hors ligne', (tester) async {
    await periodCloseScenario(tester, online: false);
  });

  test('démarrage de période : échec, message de file, puis en cours tout seul',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    api.campaigns.add({
      'id': 'camp-1',
      'name': 'Oignon 2027',
      'startDate': '2026-12-01',
      'endDate': '2027-06-01',
      'status': 'planifiée',
      'kind': 'personnelle',
    });
    space.campaigns.add(Campaign.fromJson(api.campaigns.first));

    api.failStatus = true;
    final queued =
        await space.setCampaignStatus(space.campaigns.first, 'en cours');
    expect(queued, isTrue);
    expect(space.campaigns.first.status, 'en cours');
    final pending = (await db.unfinishedOutbox())
        .where((e) => e.entity == 'me_campaign' && e.operation == 'status');
    expect(pending, isNotEmpty);

    api.failStatus = false;
    await Future<void>.delayed(const Duration(seconds: 3));
    await _flushIdle();
    expect(api.statusPatches, greaterThanOrEqualTo(2));
    expect(
      space.campaigns.firstWhere((c) => c.id == 'camp-1').status,
      'en cours',
    );
    final left = (await db.unfinishedOutbox())
        .where((e) => e.clientMutationId == 'me-campaign-status:camp-1');
    expect(left, isEmpty);
  });

  testWidgets(
      'parcelle relevée ici : le plan garde le nom, la surface et l\'origine',
      (tester) async {
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    space.campaigns.add(Campaign.fromJson({
      'id': 'camp-1',
      'name': 'Oignon 2027',
      'startDate': '2026-12-01',
      'endDate': '2027-06-01',
      'status': 'en cours',
      'kind': 'personnelle',
    }));
    final session = Get.find<SessionService>();
    await session.bumpPlotSeqFromStore();
    final plot = Plot(
      session.nextPlotCode(),
      '0,25 ha',
      'Cultures à déclarer',
      'Relevée',
      AppColors.blueSoft,
      AppColors.blueInk,
      clientId: session.newPlotClientId(),
      areaHa: 0.25,
      label: 'Nord',
    );
    await session.addPlot(MyPlots.owner(), plot, plot.areaHa);
    await session.sendPlot(MyPlots.owner(), plot);
    await session.persistServerMyPlots([
      {
        'id': 'plot-srv-1',
        'code': 'P-3',
        'landmark': '',
        'areaHa': 0.25,
        'crops': [
          {'name': 'Oignon'}
        ],
      }
    ]);
    space.plans.add(Plan.fromJson({
      'id': 'plan-1',
      'campaign': 'Oignon 2027',
      'campaignId': 'camp-1',
      'status': 'brouillon',
      'lines': [
        {
          'crop': 'Oignon',
          'areaHa': 0.25,
          'plotId': 'plot-srv-1',
          'plotCode': ''
        }
      ],
    }));
    Get.find<NetworkService>().online.value = false;

    await tester.pumpWidget(_app(home: const PlanFormView()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final state = tester.state<PlanFormViewState>(find.byType(PlanFormView));
    final mine = state.debugPlotChoices.where((p) => p.phone).toList();
    expect(mine, isNotEmpty);
    expect(mine.first.title, 'Nord');
    expect(mine.first.ha, 0.25);
    expect(
      state.debugPlotChoices.any((p) =>
          !p.phone && (p.title == 'Parcelle' || p.title.contains('P-3'))),
      isFalse,
    );

    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('hors ligne : cultures de la coopérative déjà en cache',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    Get.put(ProducerSpace());
    Get.put(ProducerShellController());
    final session = Get.find<SessionService>();
    await session.persistServerMyPlots([
      {
        'id': 'coop-1',
        'code': 'PA-0018',
        'landmark': 'Parcelle coop',
        'areaHa': 0.4,
        'crops': [
          {'name': 'Tomate'},
          {'name': 'Oignon'},
        ],
      }
    ]);
    Get.find<NetworkService>().online.value = false;

    await tester.pumpWidget(_app(home: const Scaffold(body: PlotsTab())));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Tomate'), findsWidgets);
    expect(find.textContaining('Oignon'), findsWidgets);
    expect(find.text('Cultures à déclarer'), findsNothing);

    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('ventes : le nombre exclut la vente refusée comme le montant',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    Get.put(ProducerShellController());
    api.sales.addAll([
      {
        'id': 's1',
        'crop': 'Oignon',
        'quantityKg': 100,
        'pricePerKgFcfa': 500,
        'totalFcfa': 50000,
        'validationStatus': 'validée',
        'saleDate': '2026-12-01',
      },
      {
        'id': 's2',
        'crop': 'Oignon',
        'quantityKg': 130,
        'pricePerKgFcfa': 500,
        'totalFcfa': 65000,
        'validationStatus': 'validée',
        'saleDate': '2026-12-02',
      },
      {
        'id': 's3',
        'crop': 'Oignon',
        'quantityKg': 40,
        'pricePerKgFcfa': 500,
        'totalFcfa': 20000,
        'validationStatus': 'refusée',
        'saleDate': '2026-12-03',
      },
    ]);
    await tester.runAsync(space.load);
    Get.find<ProducerShellController>().moneyTab.value = 1;

    await tester.pumpWidget(_app(home: const Scaffold(body: MoneyTab())));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Ventes'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('2 ventes'), findsOneWidget);
    expect(find.textContaining('3 ventes'), findsNothing);
    expect(find.textContaining('115'), findsWidgets);

    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
