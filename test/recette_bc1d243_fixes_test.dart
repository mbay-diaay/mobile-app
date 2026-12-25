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

  bool loseExpenseReply = false;
  final expenseBodies = <Map<String, dynamic>>[];
  final storedExpenses = <Map<String, dynamic>>[];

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
    if (method == 'GET' && path == '/me/expenses') {
      return {'items': storedExpenses};
    }
    if (method == 'GET' &&
        (path == '/me/summary' ||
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
    if (method == 'POST' && path == '/me/expenses') {
      final saved = {
        'id': 'exp-srv-${expenseBodies.length + 1}',
        ...Map<String, dynamic>.from(body as Map),
      };
      expenseBodies.add(Map<String, dynamic>.from(body));
      storedExpenses.add(saved);
      if (loseExpenseReply) {
        loseExpenseReply = false;
        throw const ApiException('HTTP_502', '', status: 502);
      }
      return saved;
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

Future<void> _flushReady() async {
  final db = Get.find<AppDatabase>();
  for (final e in await db.pendingOutbox()) {
    await db.markOutbox(e.id, status: 'pending', clearNextAttempt: true);
  }
  await Get.find<OutboxService>().flush();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      '1. homonymes : deux Awa Gueye restent distinctes, chacune garde sa parcelle',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);

    const existing = Producer(
      initials: 'AG',
      name: 'Awa Gueye',
      village: 'Thiès',
      age: 55,
      tint: AppColors.forest,
      code: 'PR-0960',
      phone: '—',
      sex: 'Femme',
      remoteId: 'p-960',
    );
    const existingPlot = Plot(
      'PA-0960',
      '0,10 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      clientId: 'plot-awa-thies',
      areaHa: 0.1,
    );
    session.producers.assignAll([existing]);
    await session.persistLocalProducer(existing, first: 'Awa', last: 'Gueye');
    await session.addPlot(existing, existingPlot, 0.1);

    final created = session.addProducer(
      first: 'Awa',
      last: 'Gueye',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 30,
      phone: '771112233',
      queueRemote: false,
    );
    const newPlot = Plot(
      'PA-0040',
      '0,40 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      clientId: 'plot-awa-mboro',
      areaHa: 0.4,
    );
    await session.addPlot(created, newPlot, 0.4);

    session.applyServerProducers([existing]);
    await session.hydrateLocalProducers();
    await session.hydrateLocalPlots();

    final awas = session.producers.where((p) => p.name == 'Awa Gueye').toList();
    expect(awas, hasLength(2));
    final oldAwa = awas.firstWhere((p) => p.remoteId == 'p-960');
    final newAwa = awas.firstWhere((p) => p.code == created.code);
    expect(session.plotsOf(oldAwa).single.areaHa, closeTo(0.1, 0.001));
    expect(session.plotsOf(newAwa).single.areaHa, closeTo(0.4, 0.001));

    const officialNew = Producer(
      initials: 'AG',
      name: 'Awa Gueye',
      village: 'Mboro',
      age: 30,
      tint: AppColors.forest,
      code: 'PR-0961',
      phone: '77 •• •• 33',
      sex: 'Femme',
      remoteId: 'p-961',
      dossierId: null,
    );
    session.applyServerProducers([existing, officialNew]);
    await session.hydrateLocalProducers();
    await session.hydrateLocalPlots();

    final after =
        session.producers.where((p) => p.name == 'Awa Gueye').toList();
    expect(after, hasLength(2));
    final oldAfter = after.firstWhere((p) => p.remoteId == 'p-960');
    final newAfter = after.firstWhere((p) => p.remoteId == 'p-961');
    expect(session.plotsOf(oldAfter).single.areaHa, closeTo(0.1, 0.001));
    expect(session.plotsOf(newAfter).single.areaHa, closeTo(0.4, 0.001));

    const oldModou = Producer(
      initials: 'MF',
      name: 'Modou Fall',
      village: 'Thiès',
      age: 50,
      tint: AppColors.forest,
      code: 'PR-0700',
      phone: '—',
      sex: 'Homme',
      remoteId: 'p-700',
    );
    session.producers.add(oldModou);
    final newModou = session.addProducer(
      first: 'Modou',
      last: 'Fall',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 25,
      phone: '772223344',
      queueRemote: false,
    );
    session.applyServerProducers([existing, officialNew, oldModou]);
    await session.hydrateLocalProducers();
    final modous =
        session.producers.where((p) => p.name == 'Modou Fall').toList();
    expect(modous, hasLength(2));
    expect(modous.any((p) => p.code == newModou.code), isTrue);
    expect(modous.any((p) => p.remoteId == 'p-700'), isTrue);
  });

  test('2. réponse perdue : la charge de 6 400 F n’est pas renvoyée', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..loseExpenseReply = true;
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.producer);
    await session.adoptProducerAccount('prod-A');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: 'producteur',
    ));
    final space = ProducerSpace();
    Get.put(space);

    await space.addExpense({
      'crop': 'Oignon',
      'category': 'intrants',
      'label': 'Semence',
      'amountFcfa': 6400,
      'expenseDate': '2026-12-25',
    });
    expect(api.expenseBodies, hasLength(1));
    expect(api.storedExpenses, hasLength(1));
    expect(
      (await db.unfinishedOutbox()).any((e) => e.entity == 'me_expense'),
      isTrue,
    );

    await _flushReady();
    expect(api.expenseBodies, hasLength(1));
    expect(api.storedExpenses, hasLength(1));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'me_expense'),
      isEmpty,
    );
    expect(space.expenses.where((e) => e.amount == 6400), hasLength(1));
  });
}
