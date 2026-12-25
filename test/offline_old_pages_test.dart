import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_app/producer_crop_detail.dart';
import 'package:mbay_diaay/app/modules/producer_app/producer_crops_list.dart';
import 'package:mbay_diaay/app/modules/producer_app/producer_finances.dart';
import 'package:mbay_diaay/app/modules/producer_app/producer_form_fields.dart';
import 'package:mbay_diaay/app/modules/producer_app/producer_planning.dart';
import 'package:mbay_diaay/app/modules/producer_app/producer_plots_map.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/modules/tech/tech_field_pages.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/read_cache.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:mbay_diaay/app/services/technician_api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  final calls = <String>[];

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
    throw const ApiException('NETWORK', 'hors ligne', status: 0);
  }
}

Future<void> _boot(_FakeApi api, AppDatabase db) async {
  Get.testMode = true;
  Get.reset();
  SharedPreferences.setMockInitialValues({});
  Get.put<AppDatabase>(db, permanent: true);
  Get.put<ApiClient>(api, permanent: true);
  Get.put(NetworkService(), permanent: true);
  final net = Get.find<NetworkService>();
  net.simulatedOffline.value = true;
  net.online.value = false;
  final session = SessionService();
  await session.init();
  Get.put<SessionService>(session, permanent: true);
  Get.put(ProducersService(client: api), permanent: true);
  Get.put(ProducerMeService(client: api), permanent: true);
  Get.put(TechnicianApiService(client: api), permanent: true);
  Get.put(OutboxService(db: db, client: api), permanent: true);
  Get.addTranslations(AppTranslations().keys);
  Get.locale = const Locale('fr', 'SN');
}

Future<void> _loginProducer() async {
  final session = Get.find<SessionService>();
  session.appRole.value = AppRole.producer;
  await session.adoptProducerAccount('prod-A');
  await session.saveProducerUser(const AuthUser(
    id: 'prod-A',
    email: 'a@test',
    name: 'Awa',
    role: AuthUser.producerRole,
  ));
}

Widget _app(Widget home) => GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      home: home,
    );

Future<void> _finish(WidgetTester tester, AppDatabase db) async {
  await tester.pump(const Duration(seconds: 3));
  if (Get.isRegistered<OutboxService>()) {
    Get.find<OutboxService>().onClose();
  }
  if (Get.isRegistered<NetworkService>()) {
    Get.find<NetworkService>().onClose();
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  await db.close();
  Get.reset();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('finances hors ligne relisent les charges du snapshot',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    space.loadedOnce.value = true;
    space.expenses.add(Expense.fromJson({
      'id': 'local:exp-1',
      'crop': 'oignon',
      'campaign': 'Saison',
      'category': 'Intrants',
      'label': 'Engrais hors ligne',
      'amountFcfa': 12000,
      'expenseDate': '2026-12-20',
    }));
    space.expensesTotal.value = 12000;
    Get.put(space);

    await tester.pumpWidget(_app(const ProducerFinancesPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Engrais hors ligne'), findsOneWidget);
    expect(api.calls, isEmpty);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await _finish(tester, db);
  });

  testWidgets('cultures hors ligne relisent les plans locaux', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    space.loadedOnce.value = true;
    space.plans.add(Plan.fromJson({
      'id': 'local:plan-1',
      'campaign': 'Saison',
      'status': 'brouillon',
      'lines': [
        {
          'crop': 'tomate',
          'areaHa': 0.4,
          'expectedKg': 800,
          'plotCode': 'PA-1',
        }
      ],
    }));
    Get.put(space);

    await tester.pumpWidget(_app(const ProducerCropsListPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('tomate'), findsOneWidget);
    expect(api.calls, isEmpty);

    await _finish(tester, db);
  });

  testWidgets('statistiques hors ligne se reconstruisent depuis les plans',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    space.loadedOnce.value = true;
    space.plans.add(Plan.fromJson({
      'id': 'local:plan-1',
      'campaign': 'Saison',
      'status': 'brouillon',
      'lines': [
        {
          'crop': 'oignon',
          'areaHa': 1.5,
          'expectedKg': 2400,
        }
      ],
    }));
    Get.put(space);

    await tester.pumpWidget(_app(const ProducerStatsPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('oignon'), findsOneWidget);
    expect(find.text('2400 kg prévus'), findsOneWidget);
    expect(api.calls, isEmpty);

    await _finish(tester, db);
  });

  testWidgets('carte hors ligne affiche la parcelle Drift déjà connue',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    await db.upsertPlot(LocalPlotsCompanion.insert(
      clientId: 'PA-MAP',
      ownerClientId: 'MOI',
      code: 'PA-MAP',
      tenantId: const Value('scoop-1'),
      accountId: const Value('prod-A'),
      areaHa: const Value(0.3),
      lat: const Value(15.15),
      lng: const Value(-16.96),
      label: const Value('Parcelle nord'),
      updatedAt: DateTime.now(),
    ));

    await tester.pumpWidget(_app(const ProducerPlotsMapPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('1 parcelle(s) avec GPS'), findsOneWidget);
    expect(api.calls, isEmpty);

    await _finish(tester, db);
  });

  testWidgets('périmètre hors ligne relit le cache de la dernière lecture',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final api = _FakeApi();
    await _boot(api, db);
    await ReadCache.save('tech_perimeter', {
      'stats': {'total': 4, 'women': 2, 'men': 2, 'validated': 3},
      'scoops': [
        {'id': 's1', 'name': 'SCOOP Cache', 'commune': 'Mboro'}
      ],
      'orgs': <Map<String, dynamic>>[],
    });

    await tester.pumpWidget(_app(const TechPerimeterPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('SCOOP Cache'), findsOneWidget);
    expect(api.calls, isEmpty);

    await _finish(tester, db);
  });

  testWidgets('fiche culture hors ligne relit la charge locale',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    space.loadedOnce.value = true;
    space.expenses.add(Expense.fromJson({
      'id': 'local:exp-crop',
      'crop': 'oignon',
      'campaign': 'Saison',
      'category': 'Intrants',
      'label': 'Semence hors ligne',
      'amountFcfa': 4500,
      'expenseDate': '2026-12-21',
    }));
    Get.put(space);

    await tester.pumpWidget(GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      getPages: [
        GetPage(
          name: '/crop',
          page: () => const ProducerCropDetailPage(),
        ),
      ],
      home: const SizedBox(),
    ));
    Get.toNamed('/crop', arguments: {'crop': 'oignon'});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('Semence hors ligne'), findsOneWidget);
    expect(api.calls, isEmpty);

    await _finish(tester, db);
  });

  testWidgets(
      'anciennes pages périodes et plans hors ligne relisent le snapshot',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    space.loadedOnce.value = true;
    space.campaigns.add(Campaign.fromJson({
      'id': 'local:camp-1',
      'name': 'Saison locale',
      'startDate': '2026-12-01',
      'endDate': '2027-06-01',
      'status': 'planifiée',
      'kind': 'personnelle',
    }));
    space.plans.add(Plan.fromJson({
      'id': 'local:plan-1',
      'campaign': 'Saison locale',
      'status': 'brouillon',
      'lines': [
        {'crop': 'oignon', 'areaHa': 0.5, 'expectedKg': 900},
      ],
    }));
    Get.put(space);

    await tester.pumpWidget(_app(const ProducerCampaignsPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Saison locale'), findsOneWidget);

    await tester.pumpWidget(_app(const ProducerPlansPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pump();
    expect(find.textContaining('oignon'), findsWidgets);
    expect(api.calls, isEmpty);

    await _finish(tester, db);
  });

  testWidgets(
      'listes vides déjà lues ne redemandent pas une reconnexion hors ligne',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    space.loadedOnce.value = true;
    space.lastLoad.value = DateTime(2026, 12, 25);
    Get.put(space);

    await tester.pumpWidget(_app(const ProducerCampaignsPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Aucune période.'), findsOneWidget);
    expect(find.textContaining('Aucune lecture'), findsNothing);

    await tester.pumpWidget(_app(const ProducerPlansPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.textContaining('Aucune lecture'), findsNothing);

    await tester.pumpWidget(_app(const ProducerStatsPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Aucune lecture'), findsNothing);

    await tester.pumpWidget(_app(const ProducerPlotsMapPage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.textContaining('Pas encore de GPS'), findsWidgets);
    expect(find.textContaining('Aucune lecture'), findsNothing);
    expect(api.calls, isEmpty);

    await _finish(tester, db);
  });

  test('sélecteur de culture hors ligne lit les plans locaux', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    space.loadedOnce.value = true;
    space.plans.add(Plan.fromJson({
      'id': 'local:plan-1',
      'campaign': 'Saison',
      'status': 'brouillon',
      'lines': [
        {'crop': 'tomate', 'areaHa': 0.2, 'expectedKg': 300},
      ],
    }));
    Get.put(space);

    expect(await loadProducerCropOptions(), ['tomate']);
    expect(api.calls, isEmpty);
    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    if (Get.isRegistered<NetworkService>()) {
      Get.find<NetworkService>().onClose();
    }
    Get.reset();
  });
}
