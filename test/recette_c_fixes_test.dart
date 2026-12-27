import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/i18n/messages_fr.dart';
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
  var refuseSale = false;
  final saleBodies = <Map<String, dynamic>>[];
  final storedSales = <Map<String, dynamic>>[];
  final storedCampaigns = <Map<String, dynamic>>[];
  final storedPlans = <Map<String, dynamic>>[];
  var _seq = 0;
  var salePosts = 0;
  var planPosts = 0;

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
    throw ApiException('HTTP_$s', s == 503 ? 'Indisponible' : '', status: s);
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
      return {'items': <Map<String, dynamic>>[]};
    }
    if (method == 'GET' && path == '/me/campaigns') {
      return {'items': storedCampaigns};
    }
    if (method == 'GET' && path == '/me/plans') {
      return {'items': storedPlans};
    }
    if (method == 'GET' && path == '/me/plots') {
      return <Map<String, dynamic>>[];
    }
    if (method == 'GET' && path == '/me/credits') {
      return <Map<String, dynamic>>[];
    }
    if (method == 'POST' && path == '/me/sales') {
      salePosts++;
      final s = failPostStatus;
      if (s != null) {
        throw ApiException('HTTP_$s', '', status: s);
      }
      if (refuseSale) {
        throw const ApiException('VALIDATION', 'Montant incohérent',
            status: 400);
      }
      final saved = {
        'id': 'sale-srv-${++_seq}',
        ...Map<String, dynamic>.from(body as Map),
        'validationStatus': 'à valider',
      };
      saleBodies.add(Map<String, dynamic>.from(body));
      storedSales.add(saved);
      if (loseReply) {
        loseReply = false;
        throw const ApiException('HTTP_502', '', status: 502);
      }
      return saved;
    }
    if (method == 'POST' && path == '/me/campaigns') {
      final saved = {
        'id': 'camp-srv-${++_seq}',
        ...Map<String, dynamic>.from(body as Map),
        'status': 'planifiée',
        'kind': 'personnelle',
      };
      storedCampaigns.add(saved);
      return saved;
    }
    if (method == 'POST' && path == '/me/plans') {
      planPosts++;
      final saved = {
        'id': 'plan-srv-${++_seq}',
        ...Map<String, dynamic>.from(body as Map),
      };
      storedPlans.add(saved);
      if (loseReply) {
        loseReply = false;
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('C2/C10. textes de déconnexion et pluriels', () {
    expect(messagesFr['prod.logoutAnyway'], 'Se déconnecter sans envoyer');
    expect(
        messagesFr['prod.logoutNoNetwork'], 'Pas de réseau, envoi impossible');
    expect(messagesFr['prod.logoutUnsentSub'], isNot(contains('saisie(s)')));
    expect(messagesFr['prod.campaigns.runningLead'],
        isNot(contains('période(s)')));
    expect(
        messagesFr['prod.campaigns.runningLead'], isNot(contains('plan(s)')));
    expect(messagesFr['prod.campaigns.runningLeadOneBoth'],
        '1 période en cours, 1 plan');
    expect(
      messagesFr['prod.money.saleRefusedDetail'],
      isNot(contains('@reason.')),
    );
  });

  test('C5/C6. validation : plus de badge Nouveau, pas de doublon', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    await _boot(_FakeApi(), db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    const local = Producer(
      initials: 'NS',
      name: 'Ndeye Seck',
      village: 'Mboro',
      age: 32,
      tint: AppColors.forest,
      code: 'DO-1',
      phone: '+221 77 111 00 00',
      sex: 'Femme',
      isNew: true,
      remoteId: 'dos-1',
    );
    const official = Producer(
      initials: 'NS',
      name: 'Ndeye Seck',
      village: 'Mboro Baol',
      age: 33,
      tint: AppColors.forest,
      code: 'PR-88',
      phone: '+221 77 111 00 00',
      sex: 'Homme',
      isNew: false,
      remoteId: 'prod-88',
    );
    session.producers.assignAll([local]);
    session.applyServerProducers([official]);
    expect(session.producers, hasLength(1));
    expect(session.producers.single.isNew, isFalse);
    expect(session.producers.single.village, 'Mboro Baol');
    expect(session.producers.single.code, 'PR-88');
  });

  test('C8. une période en file garde son nom', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    final created = await space.addCampaign(
      name: 'Piment hiver',
      startDate: '2026-12-01',
      endDate: '2027-03-01',
    );
    Get.find<NetworkService>().online.value = false;
    await space.setCampaignStatus(created, 'en cours');
    await Get.find<SessionService>().refreshPendingFromOutbox();
    final labels = [
      for (final e in Get.find<SessionService>().pending) e.label
    ];
    expect(labels.any((l) => l.contains('Piment hiver')), isTrue);
    expect(labels.where((l) => l.trim() == 'Période'), isEmpty);
  });

  test('C9. plan hors ligne : la période retrouve ses cultures', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    await _boot(_FakeApi(), db);
    await _loginProducer();
    Get.find<NetworkService>().online.value = false;
    final space = ProducerSpace();
    Get.put(space);
    final period = await space.addCampaign(
      name: 'Tomate mars',
      startDate: '2026-12-01',
      endDate: '2027-03-01',
    );
    await space.savePlanLocal(
      campaign: period.name,
      campaignId: period.id,
      lines: [
        {'crop': 'Tomate', 'areaHa': 0.2}
      ],
      notes: '',
    );
    expect(space.plans.where((p) => p.isFor(period)).single.lines, isNotEmpty);
  });

  test('C12. réponse perdue : un seul plan à l’écran', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    final period = await space.addCampaign(
      name: 'Oignon avril',
      startDate: '2026-12-01',
      endDate: '2027-04-01',
    );
    api.loseReply = true;
    await space.savePlanLocal(
      campaign: period.name,
      campaignId: period.id,
      lines: [
        {'crop': 'Oignon', 'areaHa': 0.3}
      ],
      notes: '',
    );
    await space.load();
    expect(api.storedPlans, hasLength(1));
    expect(space.plans, hasLength(1));
  });

  test('C13. le bandeau Indisponible part dès qu’une lecture réussit',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    api.failGetStatus = 503;
    await space.load();
    expect(space.error.value, isNotNull);
    api.failGetStatus = null;
    await space.load();
    expect(space.error.value, isNull);
  });

  test('C14. une vente au montant reçu différent n’est pas la même', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    api.storedSales.add({
      'id': 'sale-other',
      'crop': 'Tomate',
      'quantityKg': 12,
      'pricePerKgFcfa': 475,
      'paidFcfa': 0,
      'buyer': 'Marché',
      'channel': 'local',
      'campaign': 'Piment',
      'saleDate': '2026-12-25',
    });
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    api.failPostStatus = 503;
    await space.addSale({
      'crop': 'Tomate',
      'quantityKg': 12,
      'pricePerKgFcfa': 475,
      'paidFcfa': 5700,
      'buyer': 'Marché',
      'channel': 'local',
      'campaign': 'Piment',
      'saleDate': '2026-12-25',
    });
    api.failPostStatus = null;
    await _flushReady();
    expect(
      api.storedSales.where((s) => s['paidFcfa'] == 5700),
      hasLength(1),
    );
    expect(api.storedSales.where((s) => s['id'] == 'sale-other'), hasLength(1));
  });
}
