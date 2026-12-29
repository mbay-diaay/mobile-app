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
import 'package:mbay_diaay/app/modules/shell/map_tab.dart';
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
  final campaignPatches = <Map<String, dynamic>>[];
  final plotBodies = <Map<String, dynamic>>[];
  final storedTechPlots = <Map<String, dynamic>>[];
  final storedMyPlots = <Map<String, dynamic>>[];
  final cropBodies = <Map<String, dynamic>>[];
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
      final id = path.split('/')[3];
      final status = '${(body as Map)['status'] ?? ''}';
      campaignPatches.add({'id': id, 'status': status});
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
    if (method == 'POST' && path.contains('/crops')) {
      cropBodies.add({
        'path': path,
        ...Map<String, dynamic>.from(body as Map),
      });
      return {'id': 'crop-srv-${++_seq}'};
    }
    if (method == 'POST' && path == '/dossiers') {
      _maybeFail();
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      '1A. panne 503 : deux ventes identiques de tomate arrivent toutes les deux',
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
    expect(space.sales.where((s) => s.crop == 'Tomate'), hasLength(2));
    expect(api.storedSales, isEmpty);

    api.failStatus = null;
    await _flushReady();
    expect(api.storedSales, hasLength(2));
    expect(api.saleBodies, hasLength(2));
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'me_sale'),
      isEmpty,
    );
  });

  test('1B. parcelle Aliou : un second 0,10 ha n’est pas pris pour l’ancienne',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..storedTechPlots.add({
        'id': 'plot-old',
        'code': 'PA-0001',
        'name': 'Parcelle PA-0001',
        'producerId': 'p-aliou',
        'areaHa': 0.10,
      });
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

    Get.find<NetworkService>().online.value = false;
    final plot = _surveyPlot('PA-0038', 0.10);
    await session.addPlot(aliou, plot, 0.10);
    await session.sendPlot(aliou, plot);
    await session.declareCrops(aliou, plot.code, {
      0: [
        Crop('Aub', 'Aubergine', '', AppColors.lime, AppColors.forest,
            AppColors.forest, 100),
      ],
    });
    await session.sendCrops(aliou, plot.code);

    api.failStatus = 503;
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.storedTechPlots, hasLength(1));

    api.failStatus = null;
    await _flushReady();
    await _flushReady();
    expect(api.storedTechPlots, hasLength(2));
    expect(
      api.storedTechPlots.any((p) => p['name'] == 'Parcelle PA-0038'),
      isTrue,
    );
    expect(api.cropBodies, isNotEmpty);
    expect(api.cropBodies.last['plotId'], isNot('plot-old'));
    expect(
      session.plotsOf(aliou).where((p) => p.areaHa == 0.10).length,
      greaterThanOrEqualTo(1),
    );
  });

  test(
      '2. parcelle productrice : une seule après réponse perdue et redémarrage',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..loseReply = true;
    await _boot(api, db);
    await _loginProducer();
    final session = Get.find<SessionService>();
    final space = ProducerSpace();
    Get.put(space);
    final owner = MyPlots.owner();
    final plot = _surveyPlot('PA-MOI1', 0.30);
    await session.addPlot(owner, plot, 0.30);
    await session.sendPlot(owner, plot);
    expect(api.storedMyPlots, hasLength(1));
    expect(api.plotBodies, hasLength(1));

    await space.prefetchMyPlots();
    await _flushReady();
    expect(api.plotBodies, hasLength(1));
    expect(api.storedMyPlots, hasLength(1));
    expect(session.plotsOf(owner), hasLength(1));
  });

  test('2. dossier : une réponse perdue ne recrée pas Coumba Ba', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..loseReply = true;
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);

    final mutationId = await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Coumba',
      'lastName': 'Ba',
      'village': 'Mboro',
      'phone': '771112233',
      'sex': 'F',
      'clientCode': 'PR-CB',
    });
    await Get.find<OutboxService>().noteSendAttempted(mutationId);
    await expectLater(
      Get.find<ProducersService>().create(
        firstName: 'Coumba',
        lastName: 'Ba',
        village: 'Mboro',
        phone: '771112233',
        sex: 'F',
      ),
      throwsA(isA<ApiException>()),
    );
    expect(api.storedDossiers, hasLength(1));
    expect(api.dossierBodies, hasLength(1));

    final recovered = await Get.find<OutboxService>().recoverLostDossier(
      firstName: 'Coumba',
      lastName: 'Ba',
      village: 'Mboro',
      phone: '771112233',
      mutationId: mutationId,
    );
    expect(recovered, isNotNull);
    expect(api.dossierBodies, hasLength(1));

    await _flushReady();
    expect(api.dossierBodies, hasLength(1));
    expect(api.storedDossiers, hasLength(1));
  });

  test('2. période Maintenant : après réponse perdue elle finit en cours',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..loseReply = true;
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    await space.addCampaign(
      name: 'Saison test',
      startDate: '2026-12-01',
      endDate: '2027-03-31',
      startNow: true,
    );
    expect(api.storedCampaigns, hasLength(1));
    expect(api.campaignBodies, hasLength(1));

    await _flushReady();
    expect(api.campaignBodies, hasLength(1));
    expect(api.storedCampaigns, hasLength(1));
    expect(api.storedCampaigns.single['status'], 'en cours');
    expect(
      space.campaigns.any((c) => c.name == 'Saison test' && c.running),
      isTrue,
    );
  });

  test('carte : le total en ligne ne compte pas deux fois les mêmes parcelles',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..storedTechPlots.addAll([
        for (var i = 1; i <= 6; i++)
          {
            'id': 'plot-$i',
            'producerId': 'p-10',
            'code': 'PA-00$i',
            'areaHa': 0.2,
            'contour': <List<double>>[],
          }
      ]);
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
    session.plots['PR-10'] = [
      for (var i = 1; i <= 6; i++)
        Plot(
          'PA-00$i',
          '0,20 ha',
          '',
          'Enregistrée',
          AppColors.sage,
          AppColors.forest,
          remoteId: 'plot-$i',
          clientId: 'local-$i',
          areaHa: 0.2,
          origin: 'local',
        ),
      for (var i = 1; i <= 4; i++)
        Plot(
          'PA-00$i',
          '0,20 ha',
          '',
          'Enregistrée',
          AppColors.sage,
          AppColors.forest,
          remoteId: 'plot-$i',
          clientId: 'srv-plot-$i',
          areaHa: 0.2,
          origin: 'server',
        ),
    ];

    final map = MapController();
    Get.put(map);
    await map.loadAll();
    expect(map.knownPlots.value, 6);
  });
}
