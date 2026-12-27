import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_space/my_plots.dart';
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

  int? failStatus;
  bool loseReply = false;
  final saleBodies = <Map<String, dynamic>>[];
  final storedSales = <Map<String, dynamic>>[];
  final campaignBodies = <Map<String, dynamic>>[];
  final storedCampaigns = <Map<String, dynamic>>[];
  final storedMyPlots = <Map<String, dynamic>>[];
  final plotBodies = <Map<String, dynamic>>[];
  var _seq = 0;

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

  void _maybeFail() {
    final s = failStatus;
    if (s != null) {
      throw ApiException('HTTP_$s', '', status: s);
    }
  }

  void _maybeLoseReply() {
    if (!loseReply) return;
    loseReply = false;
    throw const ApiException('HTTP_502', '', status: 502);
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
    if (method == 'GET') _maybeFail();
    if (method == 'GET' && path == '/me/summary') {
      return {
        'producer': {'producerName': 'Awa', 'producerId': 'prod-A'},
      };
    }
    if (method == 'GET' && path == '/me/producer') {
      return {'village': 'Mboro', 'missing': <String>[]};
    }
    if (method == 'GET' && path == '/me/sales') {
      return {'items': storedSales};
    }
    if (method == 'GET' && path == '/me/campaigns') {
      return {'items': storedCampaigns};
    }
    if (method == 'GET' && path == '/me/plots') {
      return storedMyPlots;
    }
    if (method == 'GET' &&
        (path == '/me/expenses' ||
            path == '/me/credits' ||
            path == '/me/plans')) {
      return <Map<String, dynamic>>[];
    }
    if (method == 'POST' && path == '/me/sales') {
      _maybeFail();
      final saved = {
        'id': 'sale-srv-${++_seq}',
        ...Map<String, dynamic>.from(body as Map),
        'validationStatus': 'à valider',
      };
      saleBodies.add(Map<String, dynamic>.from(body));
      storedSales.add(saved);
      _maybeLoseReply();
      return saved;
    }
    if (method == 'POST' && path == '/me/campaigns') {
      _maybeFail();
      final saved = {
        'id': 'camp-srv-${++_seq}',
        ...Map<String, dynamic>.from(body as Map),
        'status': 'planifiée',
        'kind': 'personnelle',
      };
      campaignBodies.add(Map<String, dynamic>.from(body));
      storedCampaigns.add(saved);
      _maybeLoseReply();
      return saved;
    }
    if (method == 'PATCH' &&
        path.contains('/me/campaigns/') &&
        path.endsWith('/status')) {
      _maybeFail();
      final id = path.split('/')[3];
      final status = '${(body as Map)['status'] ?? ''}';
      for (final c in storedCampaigns) {
        if ('${c['id']}' == id) c['status'] = status;
      }
      return {'id': id, 'status': status};
    }
    if (method == 'POST' && (path == '/me/plots' || path.contains('/plots'))) {
      _maybeFail();
      final saved = {
        'id': 'plot-srv-${++_seq}',
        'code': 'PA-SRV-$_seq',
        'producerId': 'prod-A',
        ...Map<String, dynamic>.from(body as Map),
      };
      plotBodies.add(Map<String, dynamic>.from(body));
      storedMyPlots.add(saved);
      _maybeLoseReply();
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
  final outbox = Get.find<OutboxService>();
  for (var i = 0; i < 40 && outbox.flushing.value; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  final db = Get.find<AppDatabase>();
  for (final e in await db.pendingOutbox()) {
    await db.markOutbox(e.id, status: 'pending', clearNextAttempt: true);
  }
  await outbox.flush();
}

Plot _surveyPlot(String code, double ha) => Plot(
      code,
      '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      clientId: 'cid-$code',
      areaHa: ha,
    );

const _navet = {
  'crop': 'Navet',
  'quantityKg': 12,
  'pricePerKgFcfa': 833,
  'paidFcfa': 10000,
  'saleDate': '2026-12-25',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('A1. navet 12 kg avant puis pendant la panne : les deux ventes arrivent',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    await space.addSale(_navet);
    expect(api.storedSales, hasLength(1));

    api.failStatus = 503;
    await space.addSale(_navet);
    expect(api.storedSales, hasLength(1));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'me_sale'),
      isNotEmpty,
    );

    api.failStatus = null;
    await _flushReady();
    expect(api.storedSales, hasLength(2));
    expect(api.saleBodies, hasLength(2));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'me_sale'),
      isEmpty,
    );

    await space.load();
    expect(space.sales.where((s) => s.crop == 'Navet'), hasLength(2));
  });

  test('A1. deux ventes identiques pendant la panne : les deux arrivent',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..failStatus = 503;
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    const sale = {
      'crop': 'Tomate',
      'quantityKg': 40,
      'pricePerKgFcfa': 250,
      'paidFcfa': 10000,
      'saleDate': '2026-12-25',
    };
    await space.addSale(sale);
    await space.addSale(sale);
    expect(api.storedSales, isEmpty);

    api.failStatus = null;
    await _flushReady();
    expect(api.storedSales, hasLength(2));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'me_sale'),
      isEmpty,
    );
  });

  test(
      'A2. après une panne, sans redémarrer, les saisies repartent et Maintenant finit en cours',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    await Future<void>.delayed(const Duration(seconds: 3));
    final space = ProducerSpace();
    Get.put(space);

    api.failStatus = 503;
    await space.addSale(_navet);
    await space.addCampaign(
      name: 'Saison test',
      startDate: '2026-12-01',
      endDate: '2027-03-31',
      startNow: true,
    );
    expect(api.storedSales, isEmpty);
    expect(api.storedCampaigns, isEmpty);

    api.failStatus = null;
    await Future<void>.delayed(const Duration(seconds: 4));
    expect(api.storedSales, hasLength(1));
    expect(api.storedCampaigns, hasLength(1));
    expect(api.storedCampaigns.single['status'], 'en cours');
    expect(
      space.campaigns.any((c) => c.name == 'Saison test' && c.running),
      isTrue,
    );
    expect(await db.unfinishedOutbox(), isEmpty);
  });

  test(
      'A3. parcelle productrice : une autre de même surface ne bloque pas l\'envoi',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..storedMyPlots.add({
        'id': 'plot-old',
        'code': 'PA-0001',
        'areaHa': 0.30,
        'producerId': 'prod-A',
      });
    await _boot(api, db);
    await _loginProducer();
    final session = Get.find<SessionService>();
    final space = ProducerSpace();
    Get.put(space);
    await space.prefetchMyPlots();
    final owner = MyPlots.owner();

    api.failStatus = 503;
    final plot = _surveyPlot('PA-0039', 0.30);
    await session.addPlot(owner, plot, 0.30);
    await session.sendPlot(owner, plot);
    expect(api.storedMyPlots, hasLength(1));

    api.failStatus = null;
    await space.prefetchMyPlots();
    await _flushReady();
    expect(api.plotBodies, hasLength(1));
    expect(api.storedMyPlots, hasLength(2));
    expect(
      session.plotsOf(owner).where((p) => p.areaHa == 0.30),
      hasLength(2),
    );
    expect(
      session
          .plotsOf(owner)
          .any((p) => p.code == 'PA-0039' && p.remoteId != null),
      isTrue,
    );
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'plot'),
      isEmpty,
    );
  });

  test(
      'A3. parcelle productrice : réponse perdue, une seule, la bonne, même surface qu\'une ancienne',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..storedMyPlots.add({
        'id': 'plot-old',
        'code': 'PA-0001',
        'areaHa': 0.30,
        'producerId': 'prod-A',
      })
      ..loseReply = true;
    await _boot(api, db);
    await _loginProducer();
    final session = Get.find<SessionService>();
    final space = ProducerSpace();
    Get.put(space);
    await space.prefetchMyPlots();
    final owner = MyPlots.owner();
    final plot = _surveyPlot('PA-0039', 0.30);
    await session.addPlot(owner, plot, 0.30);
    await session.sendPlot(owner, plot);
    expect(api.storedMyPlots, hasLength(2));

    await space.prefetchMyPlots();
    await _flushReady();
    expect(api.plotBodies, hasLength(1));
    expect(api.storedMyPlots, hasLength(2));
    final mine = session.plotsOf(owner);
    expect(mine.where((p) => p.remoteId == 'plot-old'), hasLength(1));
    expect(mine.where((p) => p.code == 'PA-0039'), hasLength(1));
    expect(
      mine.where((p) => p.remoteId != null && p.remoteId != 'plot-old'),
      hasLength(1),
    );
  });
}
