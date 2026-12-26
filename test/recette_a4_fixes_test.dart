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

  int? failGetStatus;
  int? failPostStatus;
  bool loseReply = false;
  final saleBodies = <Map<String, dynamic>>[];
  final storedSales = <Map<String, dynamic>>[];
  final expenseBodies = <Map<String, dynamic>>[];
  final storedExpenses = <Map<String, dynamic>>[];
  final campaignBodies = <Map<String, dynamic>>[];
  final storedCampaigns = <Map<String, dynamic>>[];
  final planBodies = <Map<String, dynamic>>[];
  final storedPlans = <Map<String, dynamic>>[];
  final plotBodies = <Map<String, dynamic>>[];
  final storedTechPlots = <Map<String, dynamic>>[];
  final storedMyPlots = <Map<String, dynamic>>[];
  final dossierBodies = <Map<String, dynamic>>[];
  final storedDossiers = <Map<String, dynamic>>[];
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

  void _maybeFailGet(String path) {
    final s = failGetStatus;
    if (s == null) return;
    if (path == '/me') return;
    throw ApiException('HTTP_$s', '', status: s);
  }

  void _maybeFailPost() {
    final s = failPostStatus;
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
    if (method == 'GET') _maybeFailGet(path);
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
    if (method == 'GET' && path == '/me/expenses') {
      return {'items': storedExpenses};
    }
    if (method == 'GET' && path == '/me/campaigns') {
      return {'items': storedCampaigns};
    }
    if (method == 'GET' && path == '/me/plans') {
      return {'items': storedPlans};
    }
    if (method == 'GET' && path == '/me/plots') {
      return storedMyPlots;
    }
    if (method == 'GET' && path == '/plots') {
      final producerId = '${query?['producerId'] ?? ''}';
      final items = [
        for (final p in storedTechPlots)
          if (producerId.isEmpty || '${p['producerId']}' == producerId) p
      ];
      return {'items': items, 'total': items.length, 'pages': 1};
    }
    if (method == 'GET' && path == '/dossiers') {
      return {'items': storedDossiers};
    }
    if (method == 'GET' && path == '/me/credits') {
      return <Map<String, dynamic>>[];
    }
    if (method == 'POST' && path == '/me/sales') {
      _maybeFailPost();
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
    if (method == 'POST' && path == '/me/expenses') {
      _maybeFailPost();
      final saved = {
        'id': 'exp-srv-${++_seq}',
        ...Map<String, dynamic>.from(body as Map),
      };
      expenseBodies.add(Map<String, dynamic>.from(body));
      storedExpenses.add(saved);
      _maybeLoseReply();
      return saved;
    }
    if (method == 'POST' && path == '/me/campaigns') {
      _maybeFailPost();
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
      final id = path.split('/')[3];
      final status = '${(body as Map)['status'] ?? ''}';
      for (final c in storedCampaigns) {
        if ('${c['id']}' == id) c['status'] = status;
      }
      return {'id': id, 'status': status};
    }
    if (method == 'POST' && path == '/me/plans') {
      _maybeFailPost();
      final saved = {
        'id': 'plan-srv-${++_seq}',
        ...Map<String, dynamic>.from(body as Map),
      };
      planBodies.add(Map<String, dynamic>.from(body));
      storedPlans.add(saved);
      _maybeLoseReply();
      return saved;
    }
    if (method == 'POST' && (path == '/me/plots' || path.contains('/plots'))) {
      _maybeFailPost();
      final saved = {
        'id': 'plot-srv-${++_seq}',
        'code': 'PA-SRV-$_seq',
        'producerId':
            path.startsWith('/producers/') ? path.split('/')[2] : 'prod-A',
        ...Map<String, dynamic>.from(body as Map),
      };
      plotBodies.add(Map<String, dynamic>.from(body));
      if (path == '/me/plots') {
        storedMyPlots.add(saved);
      } else {
        storedTechPlots.add(saved);
      }
      _maybeLoseReply();
      return saved;
    }
    if (method == 'POST' && path == '/dossiers') {
      _maybeFailPost();
      final saved = {
        'id': 'dos-srv-${++_seq}',
        'status': 'brouillon',
        ...Map<String, dynamic>.from(body as Map),
      };
      dossierBodies.add(Map<String, dynamic>.from(body));
      storedDossiers.add(saved);
      _maybeLoseReply();
      return saved;
    }
    if (method == 'POST' && path.contains('/submit')) {
      return {'producerId': null};
    }
    if (method == 'PUT' && path.startsWith('/dossiers/')) {
      return {'id': path.split('/').last, 'status': 'brouillon'};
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

const _sale = {
  'crop': 'Tomate',
  'quantityKg': 40,
  'pricePerKgFcfa': 250,
  'paidFcfa': 10000,
  'saleDate': '2026-12-25',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('A4. dossier : liste 403, fiche hors ligne envoyée au retour du réseau',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);

    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Ndeye',
      'lastName': 'Seck',
      'village': 'Mboro',
      'phone': '771110000',
      'sex': 'F',
      'clientCode': 'PR-NS',
    });
    expect(api.dossierBodies, isEmpty);

    api.failGetStatus = 403;
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.dossierBodies, hasLength(1));
    expect(api.storedDossiers, hasLength(1));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'producer'),
      isEmpty,
    );
  });

  test('A4. dossier : liste 404, le premier envoi part quand même', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..failGetStatus = 404;
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Ndeye',
      'lastName': 'Seck',
      'village': 'Mboro',
      'phone': '771110000',
      'sex': 'F',
      'clientCode': 'PR-NS2',
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.dossierBodies, hasLength(1));
  });

  test('A4. liste 503 : on attend, rien n’est envoyé', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..failGetStatus = 503;
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Ndeye',
      'lastName': 'Seck',
      'village': 'Mboro',
      'phone': '771110000',
      'sex': 'F',
      'clientCode': 'PR-NS3',
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.dossierBodies, isEmpty);
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'producer'),
      isNotEmpty,
    );
  });

  test(
      'A4. dossier : réponse perdue après liste 403, saisie gardée, pas de second envoi',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..failGetStatus = 403
      ..loseReply = true;
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Ndeye',
      'lastName': 'Seck',
      'village': 'Mboro',
      'phone': '771110000',
      'sex': 'F',
      'clientCode': 'PR-NS4',
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.dossierBodies, hasLength(1));
    expect(api.storedDossiers, hasLength(1));

    await _flushReady();
    expect(api.dossierBodies, hasLength(1));
    expect(api.storedDossiers, hasLength(1));
    final pending =
        (await db.unfinishedOutbox()).where((e) => e.entity == 'producer');
    expect(pending, isNotEmpty);
    expect(
      pending.first.lastError ?? '',
      contains('sans nouvel envoi automatique'),
    );
  });

  test('A4. vente : liste 403, premier envoi, réponse perdue sans doublon',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    Get.find<NetworkService>().online.value = false;
    await space.addSale(_sale);
    expect(api.saleBodies, isEmpty);

    api.failGetStatus = 403;
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.saleBodies, hasLength(1));
    expect(api.storedSales, hasLength(1));

    Get.find<NetworkService>().online.value = false;
    api.loseReply = true;
    await space.addSale({
      ..._sale,
      'crop': 'Oignon',
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.saleBodies.where((b) => b['crop'] == 'Oignon'), hasLength(1));
    await _flushReady();
    expect(api.saleBodies.where((b) => b['crop'] == 'Oignon'), hasLength(1));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'me_sale'),
      isNotEmpty,
    );
  });

  test('A4. charge : liste 403, le premier envoi part', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    Get.find<NetworkService>().online.value = false;
    await space.addExpense({
      'crop': 'Oignon',
      'category': 'intrants',
      'label': 'Semence',
      'amountFcfa': 6400,
      'expenseDate': '2026-12-25',
    });
    api.failGetStatus = 403;
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.expenseBodies, hasLength(1));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'me_expense'),
      isEmpty,
    );
  });

  test('A4. période : liste 403, le premier envoi part', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    Get.find<NetworkService>().online.value = false;
    await space.addCampaign(
      name: 'Saison A4',
      startDate: '2026-12-01',
      endDate: '2027-03-31',
    );
    api.failGetStatus = 403;
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.campaignBodies, hasLength(1));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'me_campaign'),
      isEmpty,
    );
  });

  test('A4. plan : liste 403, le premier envoi part', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..storedCampaigns.add({
        'id': 'camp-1',
        'name': 'Saison',
        'startDate': '2026-12-01',
        'endDate': '2027-03-31',
        'status': 'en cours',
        'kind': 'personnelle',
      });
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    Get.find<NetworkService>().online.value = false;
    await space.savePlanLocal(
      campaign: 'Saison',
      campaignId: 'camp-1',
      lines: [
        {'crop': 'Oignon', 'plotId': 'plot-1', 'areaHa': 0.2},
      ],
      notes: '',
    );
    api.failGetStatus = 403;
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.planBodies, hasLength(1));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'me_plan'),
      isEmpty,
    );
  });

  test('A4. parcelle : liste 403, le premier envoi part', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final session = Get.find<SessionService>();
    final owner = MyPlots.owner();
    final plot = _surveyPlot('PA-A4', 0.25);

    Get.find<NetworkService>().online.value = false;
    await session.addPlot(owner, plot, 0.25);
    await session.sendPlot(owner, plot);
    expect(api.plotBodies, isEmpty);

    api.failGetStatus = 403;
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.plotBodies, hasLength(1));
    expect(api.storedMyPlots, hasLength(1));
  });

  test('A4. parcelle technicien : liste 403, le premier envoi part', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    const aliou = Producer(
      initials: 'AB',
      name: 'Aliou Ba',
      village: 'Mboro',
      age: 42,
      tint: AppColors.lime,
      code: 'PR-AB',
      remoteId: 'p-aliou',
    );
    session.producers.assignAll([aliou]);
    final plot = _surveyPlot('PA-A4T', 0.10);

    Get.find<NetworkService>().online.value = false;
    await session.addPlot(aliou, plot, 0.10);
    await session.sendPlot(aliou, plot);

    api.failGetStatus = 403;
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.plotBodies, hasLength(1));
  });
}
