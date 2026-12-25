import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_space/campaigns_tab.dart';
import 'package:mbay_diaay/app/modules/producer_space/money_forms.dart';
import 'package:mbay_diaay/app/modules/producer_space/money_tab.dart';
import 'package:mbay_diaay/app/modules/producer_space/my_plots.dart';
import 'package:mbay_diaay/app/modules/producer_space/plan_form.dart';
import 'package:mbay_diaay/app/modules/producer_space/producer_shell.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/modules/sync/success.dart';
import 'package:mbay_diaay/app/routes/app_routes.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:mbay_diaay/app/widgets/buttons.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  bool refuseName = false;
  bool refuseExpense = false;
  bool planExists = false;
  final planBodies = <Map<String, dynamic>>[];
  final campaigns = <Map<String, dynamic>>[];
  final plans = <Map<String, dynamic>>[];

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
      return {'ok': true};
    }
    if (method == 'POST' && path == '/me/expenses') {
      if (refuseExpense) {
        throw const ApiException(
          'EXPENSE_REFUSED',
          'Montant trop élevé pour cette culture',
          status: 400,
        );
      }
      return {
        'id': 'exp-srv-1',
        ...Map<String, dynamic>.from(body as Map),
      };
    }
    if (method == 'POST' && path == '/me/plans') {
      planBodies.add(Map<String, dynamic>.from(body as Map));
      if (planExists) {
        throw const ApiException(
          'PLAN_EXISTS',
          'Un plan existe déjà pour cette période',
          status: 409,
        );
      }
      final created = {
        'id': 'plan-srv-${planBodies.length}',
        ...Map<String, dynamic>.from(body),
      };
      plans.add(created);
      return created;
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

Future<void> _swipe(WidgetTester tester) async {
  final cta = find.byType(SwipeCta);
  expect(cta, findsWidgets);
  await tester.drag(cta.first, const Offset(600, 0));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _popSheet(WidgetTester tester) async {
  final navs = find.byType(Navigator);
  if (navs.evaluate().isEmpty) return;
  final nav = tester.state<NavigatorState>(navs.first);
  if (nav.canPop()) nav.pop();
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Widget _app({required Widget home}) => GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      getPages: [
        GetPage(name: '/', page: () => home),
        GetPage(
            name: Routes.producerPlanForm, page: () => const PlanFormView()),
        GetPage(name: Routes.success, page: () => const SuccessView()),
        GetPage(
            name: Routes.producerExpenseNew,
            page: () => const ExpenseFormView()),
      ],
      home: home,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      '1. rattacher un plan gardé : choix de période, erreur, reprise après redémarrage',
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
    Get.put(ProducerShellController());
    space.loadedOnce.value = true;
    Get.find<NetworkService>().online.value = false;

    final first = await space.addCampaign(
      name: 'Oignon local',
      startDate: '2026-12-01',
      endDate: '2027-06-01',
    );
    await space.savePlanLocal(
      campaign: first.name,
      campaignId: first.id,
      lines: [
        {'crop': 'Oignon', 'areaHa': 0.2},
      ],
      notes: 'Premier',
    );
    final second = await space.addCampaign(
      name: 'Tomate locale',
      startDate: '2026-12-01',
      endDate: '2027-06-01',
    );
    await space.savePlanLocal(
      campaign: second.name,
      campaignId: second.id,
      lines: [
        {'crop': 'Tomate', 'areaHa': 0.1},
      ],
      notes: 'Second',
    );

    api.refuseName = true;
    Get.find<NetworkService>().online.value = true;
    await tester.runAsync(_flushIdle);
    expect(space.heldPlans, hasLength(2));

    api.campaigns.addAll([
      {
        'id': 'camp-coop',
        'name': 'Saison coopérative',
        'startDate': '2026-11-01',
        'endDate': '2027-05-01',
        'status': 'en cours',
      },
      {
        'id': 'camp-mine',
        'name': 'Ma saison suivante',
        'startDate': '2027-01-01',
        'endDate': '2027-06-01',
        'status': 'planifiée',
        'kind': 'personnelle',
      },
    ]);
    space.campaigns.addAll([
      for (final c in api.campaigns) Campaign.fromJson(c),
    ]);
    await tester.runAsync(space.load);

    await tester.pumpWidget(_app(home: const CampaignsTab()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('prod.campaigns.reattachPlan'.tr), findsNWidgets(2));

    await tester.tap(find.text('prod.campaigns.reattachPlan'.tr).first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('prod.campaigns.pickPeriod'.tr), findsOneWidget);
    expect(find.text('Saison coopérative'), findsWidgets);
    expect(find.text('Ma saison suivante'), findsWidgets);
    expect(api.planBodies, isEmpty);

    api.planExists = true;
    await tester.tap(find.text('Ma saison suivante').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('prod.campaigns.planExists'.tr), findsOneWidget);
    expect(space.heldPlans, isNotEmpty);

    api.planExists = false;
    await tester.pump(const Duration(seconds: 3));
    await tester
        .ensureVisible(find.text('prod.campaigns.reattachPlan'.tr).first);
    await tester.tap(find.text('prod.campaigns.reattachPlan'.tr).first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Ma saison suivante').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('prod.campaigns.planReattached'.tr), findsOneWidget);
    expect(space.heldPlans, hasLength(1));

    await tester.pump(const Duration(seconds: 3));
    Get.delete<ProducerSpace>();
    Get.find<NetworkService>().online.value = false;
    final space2 = ProducerSpace();
    Get.put(space2);
    await tester.runAsync(space2.load);
    expect(space2.heldPlans, isNotEmpty);
    expect(space2.planNeedsPeriodNotice.value, isNotNull);

    await tester.pumpWidget(_app(home: const CampaignsTab()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CampaignsTab), findsOneWidget);
    expect(find.text('prod.campaigns.reattachPlan'.tr), findsWidgets);
    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
      '2. charge refusée au retour du réseau : message, correction et renvoi',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    Get.put(ProducerShellController());
    space.loadedOnce.value = true;

    Get.find<NetworkService>().online.value = false;
    await space.addExpense({
      'crop': 'Oignon',
      'category': 'intrants',
      'label': 'Engrais',
      'amountFcfa': 15000,
      'expenseDate': '2026-12-08',
    });
    expect(space.expenses, hasLength(1));

    api.refuseExpense = true;
    Get.find<NetworkService>().online.value = true;
    await tester.runAsync(_flushIdle);
    expect(space.expenses, isEmpty);
    expect(space.lastExpenseRefusalNotice.value, isNotNull);
    expect(space.lastExpenseRefusalNotice.value!.amount, 15000);
    expect(space.lastExpenseRefusalNotice.value!.crop, 'Oignon');
    expect(space.lastExpenseRefusalNotice.value!.reason,
        contains('Montant trop élevé'));

    await tester.pumpWidget(_app(home: const Scaffold(body: MoneyTab())));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining(fcfa(15000)), findsWidgets);
    expect(find.textContaining('Oignon'), findsWidgets);
    expect(find.textContaining('Montant trop élevé'), findsWidgets);
    expect(find.text('prod.money.expenseCorrect'.tr), findsOneWidget);

    await tester.tap(find.text('prod.money.expenseCorrect'.tr));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ExpenseFormView), findsOneWidget);
    expect(find.text('15000'), findsWidgets);

    api.refuseExpense = false;
    await space.addExpense({
      'crop': 'Oignon',
      'category': 'intrants',
      'label': 'Engrais',
      'amountFcfa': 12000,
      'expenseDate': '2026-12-08',
    });
    expect(space.expenses, hasLength(1));
    expect(space.expenses.first.amount, 12000);
    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('3. parcelle choisie après le relevé, via le bouton de succès',
      (tester) async {
    Future<void> scenario({
      required bool formOpen,
      required bool online,
    }) async {
      final db = AppDatabase(NativeDatabase.memory());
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
      Get.find<NetworkService>().online.value = online;
      final session = Get.find<SessionService>();
      await session.bumpPlotSeqFromStore();
      final plot = _surveyed(session, 'Nord');
      await session.addPlot(MyPlots.owner(), plot, plot.areaHa);

      final successArgs = {
        'title': 'Parcelle enregistrée',
        'sub': 'Ensuite : planifier la culture.',
        'cta': 'prod.survey.planCrop'.tr,
        'route': Routes.producerPlanForm,
        'args': {
          'plotCode': plot.code,
          'plotId': plot.remoteId ?? '',
          'plotClientId': plot.localId,
        },
        'showHome': true,
      };

      if (formOpen) {
        await tester.pumpWidget(_app(home: const PlanFormView()));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(PlanFormView), findsOneWidget);
        Get.to(() => const SuccessView(), arguments: successArgs);
      } else {
        await tester.pumpWidget(_app(home: const SizedBox()));
        await tester.pump();
        Get.to(() => const SuccessView(), arguments: successArgs);
      }
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SuccessView), findsOneWidget);
      await _swipe(tester);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(PlanFormView), findsOneWidget);
      final state = tester.state<PlanFormViewState>(find.byType(PlanFormView));
      expect(state.debugSelectedPlotKey, 'local:${plot.localId}');
      expect(find.text('Ajouter une culture'), findsOneWidget);
      expect(find.text('Corriger la culture'), findsNothing);
      expect(find.textContaining('0,2'), findsWidgets);
      expect(find.textContaining('Libre'), findsWidgets);

      await _popSheet(tester);
      if (Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().onClose();
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await _closeGet(db);
    }

    await scenario(formOpen: true, online: true);
    await scenario(formOpen: true, online: false);
    await scenario(formOpen: false, online: true);
    await scenario(formOpen: false, online: false);
  });

  test(
      '4. plotClientId connu : le code PA ne relie pas la parcelle coopérative',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    final session = Get.find<SessionService>();
    await session.bumpPlotSeqFromStore();
    final surveyed = _surveyed(session, 'Nord');
    await session.addPlot(MyPlots.owner(), surveyed, surveyed.areaHa);
    final coop = Plot(
      surveyed.code,
      '1,00 ha',
      'Oignon',
      'Validée',
      AppColors.blueSoft,
      AppColors.blueInk,
      remoteId: 'coop-plot-1',
      clientId: 'coop-client-1',
      areaHa: 1,
      origin: 'server',
      label: 'Parcelle ${surveyed.code}',
    );
    await session.addPlot(MyPlots.owner(), coop, coop.areaHa);

    final resolved = await space.resolveExpensePlotId({
      'plotCode': surveyed.code,
      'plotClientId': surveyed.localId,
    });
    expect(resolved, isNull);

    final byCodeOnly = await space.resolveExpensePlotId({
      'plotCode': surveyed.code,
    });
    expect(byCodeOnly, 'coop-plot-1');

    space.campaigns.add(Campaign.fromJson({
      'id': 'camp-1',
      'name': 'Oignon 2027',
      'startDate': '2026-12-01',
      'endDate': '2027-06-01',
      'status': 'planifiée',
      'kind': 'personnelle',
    }));
  });

  testWidgets('4b. applySurveyedPlot ignore le code si plotClientId est connu',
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
    final surveyed = _surveyed(session, 'Nord');
    await session.addPlot(MyPlots.owner(), surveyed, surveyed.areaHa);
    await session.addPlot(
      MyPlots.owner(),
      Plot(
        surveyed.code,
        '1,00 ha',
        'Oignon',
        'Validée',
        AppColors.blueSoft,
        AppColors.blueInk,
        remoteId: 'coop-plot-1',
        clientId: 'coop-client-1',
        areaHa: 1,
        origin: 'server',
        label: 'Parcelle ${surveyed.code}',
      ),
      1,
    );

    await tester.pumpWidget(_app(home: const PlanFormView()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final state = tester.state<PlanFormViewState>(find.byType(PlanFormView));
    PlanFormHold.offerSurveyedPlot({
      'plotCode': surveyed.code,
      'plotClientId': surveyed.localId,
      'plotId': '',
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(state.debugSelectedPlotKey, 'local:${surveyed.localId}');
    expect(state.debugSelectedPlotKey, isNot('coop-plot-1'));
    await _popSheet(tester);
    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  test('file : un plan en attente espace les essais avec le backoff', () async {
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
      notes: '',
    );
    api.refuseName = true;
    Get.find<NetworkService>().online.value = true;
    await _flushIdle();
    final first = (await db.unfinishedOutbox())
        .firstWhere((e) => e.entity == 'me_plan' && e.status != 'sent');
    expect(first.attempts, greaterThanOrEqualTo(1));
    expect(first.nextAttemptAt, isNotNull);
    final wait1 = first.nextAttemptAt!.difference(DateTime.now());
    expect(wait1.inMilliseconds, greaterThan(500));

    await _flushIdle();
    final still = (await db.unfinishedOutbox())
        .firstWhere((e) => e.entity == 'me_plan' && e.status != 'sent');
    expect(still.attempts, first.attempts);

    await Future<void>.delayed(const Duration(seconds: 3));
    await _flushIdle();
    final second = (await db.unfinishedOutbox())
        .firstWhere((e) => e.entity == 'me_plan' && e.status != 'sent');
    expect(second.attempts, greaterThan(first.attempts));
    expect(second.nextAttemptAt, isNotNull);
    expect(
      second.nextAttemptAt!.difference(first.nextAttemptAt!),
      greaterThan(const Duration(seconds: 1)),
    );
  });
}
