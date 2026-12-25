import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_space/my_plots.dart';
import 'package:mbay_diaay/app/modules/producer_space/plan_form.dart';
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

  bool refuseName = false;
  bool refuseExpense = false;
  bool holdPlots = false;
  final expenseBodies = <Map<String, dynamic>>[];
  final plotBodies = <Map<String, dynamic>>[];
  final campaigns = <Map<String, dynamic>>[];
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
    if (method == 'GET' &&
        (path == '/me/summary' ||
            path == '/me/expenses' ||
            path == '/me/sales' ||
            path == '/me/credits' ||
            path == '/me/plans' ||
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
    if (method == 'POST' && path == '/me/campaigns') {
      if (refuseName) {
        throw const ApiException(
          'VALIDATION',
          'Nom de période refusé',
          status: 400,
        );
      }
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
      return {'ok': true};
    }
    if (method == 'POST' && path == '/me/plots') {
      plotBodies.add(Map<String, dynamic>.from(body as Map));
      if (holdPlots) {
        throw const ApiException('NETWORK', 'Pas de connexion');
      }
      return {'id': 'plot-srv-${plotBodies.length}'};
    }
    if (method == 'POST' && path == '/me/expenses') {
      expenseBodies.add(Map<String, dynamic>.from(body as Map));
      if (refuseExpense) {
        throw const ApiException(
          'VALIDATION',
          'Charge refusée',
          status: 400,
        );
      }
      return {
        'id': 'exp-srv-${expenseBodies.length}',
        ...Map<String, dynamic>.from(body),
      };
    }
    if (method == 'POST' && path == '/me/plans') {
      return {'id': 'plan-srv-1', ...(body as Map)};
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

Plot _surveyed(SessionService session, String label) {
  return Plot(
    session.nextPlotCode(),
    '0,20 ha',
    'Cultures à déclarer',
    'Relevée',
    AppColors.blueSoft,
    AppColors.blueInk,
    clientId: session.newPlotClientId(),
    areaHa: 0.2,
    label: label,
  );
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('charge envoyée avec plotId seulement, en attente sans id parcelle',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi()..holdPlots = true;
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    final session = Get.find<SessionService>();
    Get.find<NetworkService>().online.value = false;
    await session.bumpPlotSeqFromStore();
    final plot = _surveyed(session, 'Nord');
    await session.addPlot(MyPlots.owner(), plot, plot.areaHa);

    await space.addExpense({
      'crop': 'Oignon',
      'category': 'intrants',
      'label': 'Engrais',
      'amountFcfa': 15000,
      'expenseDate': '2026-12-08',
      'plotCode': plot.code,
      'plotClientId': plot.localId,
    });
    expect(space.expenses, hasLength(1));
    expect(api.expenseBodies, isEmpty);

    Get.find<NetworkService>().online.value = true;
    await _flushIdle();
    expect(api.expenseBodies, isEmpty);
    final waiting = (await db.unfinishedOutbox())
        .where((e) => e.entity == 'me_expense' && e.status != 'sent');
    expect(waiting, isNotEmpty);

    api.holdPlots = false;
    final remote = await session.sendPlot(MyPlots.owner(), plot);
    expect(remote, isNotNull);
    await Future<void>.delayed(const Duration(seconds: 3));
    await _flushIdle();
    expect(api.expenseBodies, isNotEmpty);
    expect(api.expenseBodies.last.containsKey('plotCode'), isFalse);
    expect(api.expenseBodies.last['plotId'], isNotEmpty);
    expect(api.expenseBodies.last.keys, isNot(contains('plotCode')));
    if (api.plotBodies.isNotEmpty) {
      expect(api.plotBodies.last.containsKey('clientId'), isFalse);
      expect(api.plotBodies.last.containsKey('clientMutationId'), isFalse);
    }
  });

  test('charge refusée retirée des totaux, sans doublon au nouvel essai',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi()..refuseExpense = true;
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    await expectLater(
      space.addExpense({
        'crop': 'Oignon',
        'category': 'intrants',
        'label': 'Semences',
        'amountFcfa': 8000,
        'expenseDate': '2026-12-08',
      }),
      throwsA(isA<ApiException>()),
    );
    expect(space.expenses, isEmpty);
    expect(space.expensesTotal.value, 0);

    api.refuseExpense = false;
    await space.addExpense({
      'crop': 'Oignon',
      'category': 'intrants',
      'label': 'Semences',
      'amountFcfa': 8000,
      'expenseDate': '2026-12-08',
    });
    expect(space.expenses.where((e) => e.label == 'Semences'), hasLength(1));
    expect(space.expensesTotal.value, 8000);
  });

  test('plan conservé après refus de période, sans marquage envoyé', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    Get.find<NetworkService>().online.value = false;

    final created = await space.addCampaign(
      name: 'Oignon local',
      startDate: '2026-12-01',
      endDate: '2027-06-01',
    );
    await space.savePlanLocal(
      campaign: created.name,
      campaignId: created.id,
      lines: [
        {'crop': 'Oignon', 'areaHa': 0.2},
      ],
      notes: 'Brouillon',
    );
    expect(space.plans, isNotEmpty);

    api.refuseName = true;
    Get.find<NetworkService>().online.value = true;
    await _flushIdle();

    expect(space.campaigns.where((c) => c.name == 'Oignon local'), isEmpty);
    expect(space.plans.where((p) => p.campaign == 'Oignon local'), isNotEmpty);
    expect(space.plans.first.needsPeriod, isTrue);
    final planOutbox = (await db.unfinishedOutbox())
        .where((e) => e.entity == 'me_plan' && e.status != 'sent');
    expect(planOutbox, isNotEmpty);

    await space.load();
    expect(space.plans.where((p) => p.campaign == 'Oignon local'), isNotEmpty);
  });

  test('startNow false donne une période planifiée', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    final created = await space.addCampaign(
      name: 'Tomate plus tard',
      startDate: '2027-01-01',
      endDate: '2027-06-01',
      startNow: false,
    );
    expect(created.status, 'planifiée');
    expect(created.running, isFalse);
    expect(api.statusPatches, 0);
  });

  testWidgets(
      'retour au formulaire de plan avec la parcelle choisie et les lignes',
      (tester) async {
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
      'status': 'planifiée',
      'kind': 'personnelle',
    }));
    final session = Get.find<SessionService>();
    await session.bumpPlotSeqFromStore();
    final plot = _surveyed(session, 'Nord');
    await session.addPlot(MyPlots.owner(), plot, plot.areaHa);

    await tester.pumpWidget(GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      home: const PlanFormView(),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));

    final state = tester.state<PlanFormViewState>(find.byType(PlanFormView));
    state.debugAddLine(crop: 'Oignon', areaHa: 0.2, plotTitle: 'Déjà saisie');
    await tester.pump();
    expect(state.debugLineCount, 1);
    expect(find.byType(PlanFormView), findsOneWidget);

    PlanFormHold.offerSurveyedPlot({
      'plotCode': plot.code,
      'plotClientId': plot.localId,
      'plotId': '',
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(PlanFormView), findsOneWidget);
    expect(state.debugLineCount, 1);
    expect(state.debugSelectedPlotKey, 'local:${plot.localId}');
    if (Get.isBottomSheetOpen ?? false) Get.back<void>();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
