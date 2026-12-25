import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer/new_producer.dart';
import 'package:mbay_diaay/app/modules/producer_space/money_forms.dart';
import 'package:mbay_diaay/app/modules/producer_space/my_plots.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/modules/shell/map_tab.dart';
import 'package:mbay_diaay/app/modules/shell/producers.dart';
import 'package:mbay_diaay/app/routes/app_routes.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producer_repository.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:mbay_diaay/app/widgets/buttons.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  bool refuseSale = false;
  bool failPlots = false;
  final saleBodies = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> myPlots = [];
  List<Map<String, dynamic>> techPlots = [];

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
    if (method == 'GET' && path == '/me/plots') {
      if (failPlots) {
        throw const ApiException('HTTP_502', '', status: 502);
      }
      return myPlots;
    }
    if (method == 'GET' && path == '/plots') {
      return {
        'items': techPlots,
        'total': techPlots.length,
        'pages': 1,
      };
    }
    if (method == 'GET' &&
        (path == '/me/summary' ||
            path == '/me/expenses' ||
            path == '/me/sales' ||
            path == '/me/credits' ||
            path == '/me/plans' ||
            path == '/me/campaigns' ||
            path == '/me/producer')) {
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
  Get.put(ProducerRepository(), permanent: true);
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

Future<void> _swipe(WidgetTester tester) async {
  final cta = find.byType(SwipeCta);
  expect(cta, findsWidgets);
  await tester.drag(cta.first, const Offset(600, 0));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('1. alerte doublon : le vrai téléphone masqué de la fiche', () {
    expect(duplicatePhoneLabel('77 •• •• 41'), 'tél. 77 •• •• 41');
    expect(duplicatePhoneLabel('+221 76 777 10 66'), 'tél. •• •• 66');
    expect(duplicatePhoneLabel('—'), 'tél. inconnu');
  });

  testWidgets('1b. alerte doublon : le téléphone affiché n\'est plus « …28 »',
      (tester) async {
    const found = Producer(
      initials: 'AB',
      name: 'Aliou Ba',
      village: 'Mboro',
      age: 42,
      tint: AppColors.forest,
      code: 'PR-1',
      phone: '77 •• •• 41',
    );
    await tester.pumpWidget(const GetMaterialApp(
      home: Scaffold(body: PossibleDuplicateSheet(p: found)),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('tél. 77 •• •• 41'), findsOneWidget);
    expect(find.textContaining('…28'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  test('2. même nom, village différent : l\'alerte prévient sans fusionner',
      () {
    const mboro = Producer(
      initials: 'AB',
      name: 'Aliou Ba',
      village: 'Mboro',
      age: 42,
      tint: AppColors.forest,
      code: 'PR-1',
      phone: '77 •• •• 41',
    );
    const thies = Producer(
      initials: 'AB',
      name: 'Aliou Ba',
      village: 'Thiès',
      age: 38,
      tint: AppColors.lime,
      code: 'PR-2',
      phone: '76 •• •• 12',
    );
    final hit = findPossibleDuplicate(
      [mboro, thies],
      name: 'Aliou Ba',
      village: 'Kayar',
    );
    expect(hit, isNotNull);
    expect(hit!.code, 'PR-1');
    expect(
      findPossibleDuplicate([mboro, thies], name: 'Aliou Ba', village: 'Thiès')!
          .code,
      'PR-2',
    );
    expect(
      findPossibleDuplicate([mboro], name: 'Fatou Diop', village: 'Mboro'),
      isNull,
    );
  });

  testWidgets(
      '3. vente refusée puis renvoyée depuis le formulaire : une seule vente',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..refuseSale = true;
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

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
      'restore': {
        'crop': 'Oignon',
        'quantityKg': 10,
        'pricePerKgFcfa': 400,
        'paidFcfa': 4000,
        'saleDate': '2026-12-25',
      },
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SaleFormView), findsOneWidget);

    await _swipe(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SaleFormView), findsOneWidget);
    expect(space.sales, hasLength(1));
    expect(space.sales.single.state, SaleState.refused);

    api.refuseSale = false;
    await _swipe(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(space.sales, hasLength(1));
    expect(space.sales.single.state, isNot(SaleState.refused));
    expect(api.saleBodies, hasLength(2));

    Get.closeAllSnackbars();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  test('4. sync : une vente corrigée et acceptée sort de « Refusé »', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..refuseSale = true;
    await _boot(api, db);
    await _loginProducer();
    final session = Get.find<SessionService>();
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
    await session.refreshPendingFromOutbox();
    expect(session.recentRefused, isNotEmpty);
    final refusedId = space.sales.single.id;

    api.refuseSale = false;
    await space.addSale({
      'crop': 'Oignon',
      'quantityKg': 10,
      'pricePerKgFcfa': 500,
      'paidFcfa': 5000,
      'saleDate': '2026-12-25',
      'replaceSaleId': refusedId,
    });
    await session.refreshPendingFromOutbox();
    expect(space.sales, hasLength(1));
    expect(space.sales.single.state, isNot(SaleState.refused));
    expect(session.recentRefused, isEmpty);
    expect(await db.recentRefusedOutbox(), isEmpty);
  });

  test(
      '5. producteur : les parcelles sont chargées dès la connexion, même sans ouvrir l\'onglet',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..myPlots = [
        {
          'id': 'plot-1',
          'code': 'PA-0018',
          'landmark': 'Nord',
          'areaHa': 0.4,
        }
      ];
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    await space.load();
    expect(
      MyPlots.registered().any((p) => p.remoteId == 'plot-1'),
      isTrue,
    );

    Get.find<NetworkService>().online.value = false;
    Get.find<SessionService>().plots.remove('MOI');
    await space.load();
    expect(
      MyPlots.registered().any((p) => p.remoteId == 'plot-1'),
      isTrue,
    );

    Get.find<NetworkService>().online.value = true;
    api.failPlots = true;
    Get.find<SessionService>().plots.remove('MOI');
    await space.prefetchMyPlots();
    expect(
      MyPlots.registered().any((p) => p.remoteId == 'plot-1'),
      isTrue,
    );
  });

  test(
      '6. liste producteurs : le compteur inclut les fiches pas encore validées',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    const official = Producer(
      initials: 'FD',
      name: 'Fatou Diop',
      village: 'Mboro',
      age: 40,
      tint: AppColors.forest,
      code: 'PR-10',
      remoteId: 'p-10',
    );
    const pending = Producer(
      initials: 'AB',
      name: 'Aliou Ba',
      village: 'Mboro',
      age: 42,
      tint: AppColors.lime,
      code: 'PR-11',
      isNew: true,
    );
    session.producers.assignAll([pending, official]);
    Get.find<ProducerRepository>().total.value = 1;
    final controller = ProducersController();
    Get.put(controller);
    expect(controller.total, 2);
  });

  test('7. carte : les parcelles sans GPS sont comptées', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..techPlots = [
        {
          'id': 'plot-decl',
          'producerId': 'p-10',
          'code': 'PA-0040',
          'areaHa': 0.2,
          'contour': <List<double>>[],
        }
      ];
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    const owner = Producer(
      initials: 'FD',
      name: 'Fatou Diop',
      village: 'Mboro',
      age: 40,
      tint: AppColors.forest,
      code: 'PR-10',
      remoteId: 'p-10',
    );
    session.producers.assignAll([owner]);
    const plot = Plot(
      'PA-0040',
      '0,20 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      clientId: 'plot-decl-local',
      areaHa: 0.2,
    );
    await session.addPlot(owner, plot, 0.2);

    final map = MapController();
    Get.put(map);
    await map.loadAll();
    expect(map.parcels, isEmpty);
    expect(map.knownPlots.value, greaterThanOrEqualTo(1));
    expect(map.emptyMapMessage, isNot(contains('Aucune parcelle relevée')));
    expect(map.emptyMapMessage, contains('sans position GPS'));
  });
}
