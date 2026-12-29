import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/core/app_theme.dart';
import 'package:mbay_diaay/app/data/crop_catalog.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer/new_producer.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/modules/shell/profile.dart';
import 'package:mbay_diaay/app/modules/survey/crops.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/locale_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:mbay_diaay/app/services/tenant_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  int? failGetStatus;
  bool loseReply = false;
  bool refusePatchName = true;
  final saleBodies = <Map<String, dynamic>>[];
  final storedSales = <Map<String, dynamic>>[];
  final storedCampaigns = <Map<String, dynamic>>[];
  final storedPlans = <Map<String, dynamic>>[];
  final storedDossiers = <Map<String, dynamic>>[];
  final dossierBodies = <Map<String, dynamic>>[];
  final statusPatches = <Map<String, dynamic>>[];
  final uploaded = <String>[];
  var submits = 0;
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

  @override
  Future<dynamic> postFile(String path, String filePath,
      {String field = 'file', Map<String, String> fields = const {}}) async {
    uploaded.add('$path|$filePath|${fields['kind']}');
    return {'ok': true};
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
        'id': 'tech-1',
        'name': 'Fatou',
        'role': 'technicien',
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
    if (method == 'GET' && path == '/dossiers') {
      return {'items': storedDossiers};
    }
    if (method == 'POST' && path == '/dossiers') {
      final saved = {
        'id': 'dos-srv-${++_seq}',
        'status': 'brouillon',
        ...Map<String, dynamic>.from(body as Map),
      };
      dossierBodies.add(Map<String, dynamic>.from(body));
      storedDossiers.add(saved);
      if (loseReply) {
        loseReply = false;
        throw const ApiException('HTTP_502', '', status: 502);
      }
      return saved;
    }
    if (method == 'POST' && path.contains('/submit')) {
      submits++;
      final id = path.split('/')[2];
      for (final d in storedDossiers) {
        if ('${d['id']}' == id) d['status'] = 'soumis';
      }
      return {'producerId': null};
    }
    if (method == 'POST' && path == '/me/sales') {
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
    if (method == 'PATCH' &&
        path.contains('/me/campaigns/') &&
        path.endsWith('/status')) {
      final map = Map<String, dynamic>.from(body as Map);
      statusPatches.add(map);
      if (refusePatchName && map.keys.any((k) => k != 'status')) {
        throw const ApiException('VALIDATION', 'property name should not exist',
            status: 400);
      }
      final id = path.split('/')[3];
      final status = '${map['status'] ?? ''}';
      for (final c in storedCampaigns) {
        if ('${c['id']}' == id) c['status'] = status;
      }
      return {'id': id, 'status': status};
    }
    if (method == 'POST' && path == '/me/plans') {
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
  Get.put(AuthService(), permanent: true);
  Get.put(OutboxService(db: db, client: api), permanent: true);
  Get.put(TenantService(), permanent: true);
  Get.put(await LocaleService().init(), permanent: true);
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
  for (final e in await db.unfinishedOutbox()) {
    await db.markOutbox(e.id, status: 'pending', clearNextAttempt: true);
  }
  await outbox.flush();
}

Future<(String, String)> _twoPhotos() async {
  final dir = await Directory.systemTemp.createTemp('cni-r');
  final front = File('${dir.path}/front.jpg')..writeAsBytesSync([1, 2, 3]);
  final back = File('${dir.path}/back.jpg')..writeAsBytesSync([4, 5, 6]);
  return (front.path, back.path);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('R1. réponse perdue : un dossier, 2 photos, soumis', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..loseReply = true;
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Awa',
      'lastName': 'Diop',
      'village': 'Mboro',
      'phone': '771110001',
      'sex': 'F',
      'cni': '1234567890123',
      'clientCode': 'PR-R1',
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    Get.find<NetworkService>().online.value = true;
    await Get.find<OutboxService>().flush();
    await _flushReady();
    expect(api.dossierBodies, hasLength(1));
    expect(api.storedDossiers, hasLength(1));
    expect(api.uploaded, hasLength(2));
    expect(api.submits, 1);
    expect(api.storedDossiers.single['status'], 'soumis');
  });

  test('R1. après redémarrage, le dossier retrouvé est soumis', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..loseReply = true;
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Awa',
      'lastName': 'Fall',
      'village': 'Mboro',
      'phone': '771110002',
      'sex': 'F',
      'clientCode': 'PR-R1B',
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.storedDossiers, hasLength(1));
    Get.find<OutboxService>().onClose();
    Get.delete<OutboxService>();
    Get.put(OutboxService(db: db, client: api), permanent: true);
    await _flushReady();
    expect(api.dossierBodies, hasLength(1));
    expect(api.uploaded, hasLength(2));
    expect(api.submits, 1);
  });

  test('R2. PATCH statut n’envoie que status, le nom reste en file', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    api.storedCampaigns.add({
      'id': 'camp-1',
      'name': 'Piment hiver',
      'startDate': '2026-12-01',
      'endDate': '2027-03-01',
      'status': 'planifiée',
      'kind': 'personnelle',
    });
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'me-campaign-status:camp-1',
      entity: 'me_campaign',
      operation: 'status',
      payload: {
        'id': 'camp-1',
        'name': 'Piment hiver',
        'body': {'status': 'en cours', 'name': 'Piment hiver'},
      },
    );
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(
      Get.find<SessionService>()
          .pending
          .any((e) => e.label.contains('Piment hiver')),
      isTrue,
    );
    await _flushReady();
    expect(api.statusPatches, isNotEmpty);
    expect(api.statusPatches.last.keys, ['status']);
    expect(api.storedCampaigns.single['status'], 'en cours');
  });

  test('C3. pas « En ligne » si le serveur ne répond pas', () {
    expect(
      producerCreateNetworkLabel(netOnline: true, serverReachable: false),
      contains('Serveur injoignable'),
    );
    expect(
      producerCreateNetworkLabel(netOnline: true, serverReachable: true),
      contains('En ligne'),
    );
  });

  test('C4/R3. photo CNI disparue : pas de soumission, message clair',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Awa',
      'lastName': 'Sarr',
      'village': 'Mboro',
      'phone': '771110003',
      'sex': 'F',
      'clientCode': 'PR-R3',
      'cniFrontPath': '/tmp/mbay-cni-missing-front.jpg',
      'cniBackPath': '/tmp/mbay-cni-missing-back.jpg',
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.submits, 0);
    final pending = await db.unfinishedOutbox();
    expect(pending, isNotEmpty);
    expect(pending.first.lastError ?? '', contains('PHOTO:'));
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(
      Get.find<SessionService>().pending.any((e) => e.photoIssue),
      isTrue,
    );
  });

  test('C4. le dossier n’est soumis qu’après les photos CNI', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Awa',
      'lastName': 'Ndiaye',
      'village': 'Mboro',
      'phone': '771110004',
      'sex': 'F',
      'clientCode': 'PR-C4',
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.uploaded, hasLength(2));
    expect(api.submits, 1);
  });

  test('C7. une vente corrigée n’apparaît pas deux fois dans Déjà envoyé',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'sale-old',
      entity: 'me_sale',
      operation: 'create',
      payload: {
        'localId': 'sale-old',
        'body': {
          'crop': 'Tomate',
          'quantityKg': 10,
          'pricePerKgFcfa': 200,
          'saleDate': '2026-12-25',
        },
      },
    );
    await Get.find<OutboxService>().markSent('sale-old');
    await Get.find<OutboxService>().markReplaced('sale-old');
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'sale-new',
      entity: 'me_sale',
      operation: 'create',
      payload: {
        'localId': 'sale-new',
        'body': {
          'crop': 'Tomate',
          'quantityKg': 11,
          'pricePerKgFcfa': 200,
          'saleDate': '2026-12-25',
        },
      },
    );
    await Get.find<OutboxService>().markSent('sale-new');
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(Get.find<SessionService>().recentSent, hasLength(1));
  });

  testWidgets('C1/R4. hors réseau, Envoyer avant reste sur le profil',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await _close(db);
    });
    final api = _FakeApi();
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Awa',
      'lastName': 'Ba',
      'village': 'Mboro',
      'phone': '771110005',
      'clientCode': 'PR-C1',
    });
    Get.find<NetworkService>().online.value = false;
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.light,
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      home: const Scaffold(body: ProfileTab()),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.scrollUntilVisible(find.text('Se déconnecter'), 300);
    await tester.tap(find.text('Se déconnecter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Envoyer avant'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Pas de réseau, envoi impossible'), findsOneWidget);
    expect(find.text('Se déconnecter ?'), findsNothing);
    expect(find.text('Se déconnecter'), findsWidgets);
    await tester.pump(const Duration(seconds: 3));
    Get.closeAllSnackbars();
    await tester.pumpAndSettle();
  });

  test('R5. rapprochement coop même si la fiche n’est plus Nouveau', () async {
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
      isNew: false,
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
    expect(session.producers.single.code, 'PR-88');
    expect(session.producers.single.village, 'Mboro Baol');
  });

  test('R6. 10,2 kg et 10,4 kg ne sont pas la même vente', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    api.storedSales.add({
      'id': 'sale-other',
      'crop': 'Tomate',
      'quantityKg': 10.2,
      'pricePerKgFcfa': 475,
      'paidFcfa': 4845,
      'buyer': 'Marché',
      'channel': 'local',
      'campaign': 'Piment',
      'saleDate': '2026-12-25',
    });
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    await space.addSale({
      'crop': 'Tomate',
      'quantityKg': 10.4,
      'pricePerKgFcfa': 475,
      'paidFcfa': 4940,
      'buyer': 'Marché',
      'channel': 'local',
      'campaign': 'Piment',
      'saleDate': '2026-12-25',
    });
    await _flushReady();
    expect(api.storedSales.where((s) => s['quantityKg'] == 10.4), hasLength(1));
    expect(api.storedSales.where((s) => s['id'] == 'sale-other'), hasLength(1));
  });

  test('R7. l’année de saison reste celle de la culture', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    await _boot(_FakeApi(), db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    const owner = Producer(
      initials: 'NS',
      name: 'Ndeye Seck',
      village: 'Mboro',
      age: 32,
      tint: AppColors.forest,
      code: 'PR-R7',
    );
    session.producers.assignAll([owner]);
    final crop = CropCatalog.byName('Tomate')!.toCrop(100, 'Roma')
      ..seasonYear = 2026;
    await session.declareCrops(owner, 'PA-R7', {
      0: [crop],
    });
    session.cropSeasonYears['PA-R7']![0] = 2026;
    session.cropPlans.clear();
    session.cropSeasonYears.clear();
    await session.hydrateLocalCropPlans();
    expect(session.cropSeasonYear('PA-R7', 0), 2026);
    expect(cropSeasonLabelsFor(2026).first, 'Campagne horticole 2026');
  });

  test('R8. après une panne, le dossier repart sans fermer l’app', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..loseReply = true;
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Awa',
      'lastName': 'Sy',
      'village': 'Mboro',
      'phone': '771110007',
      'sex': 'F',
      'clientCode': 'PR-R8',
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.storedDossiers, hasLength(1));
    Get.find<OutboxService>().retryAfterPanne();
    await _flushReady();
    expect(api.dossierBodies, hasLength(1));
    expect(api.submits, 1);
  });

  test('R9. liste 403 et réponse perdue : actions Envoyer / Déjà reçue',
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
      'clientCode': 'PR-R9',
    });
    Get.find<NetworkService>().online.value = true;
    await Get.find<OutboxService>().flush();
    await _flushReady();
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(
      Get.find<SessionService>().pending.any((e) => e.unsure),
      isFalse,
    );
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'producer'),
      isNotEmpty,
    );
    final id = (await db.unfinishedOutbox())
        .firstWhere((e) => e.entity == 'producer')
        .clientMutationId;
    await Get.find<OutboxService>().markUnsureReceived(id);
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'producer'),
      isNotEmpty,
    );
    expect(api.storedDossiers.single['status'], 'brouillon');
  });

  test('R11. un plan déjà présent n’avale pas celui du producteur', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    api.storedPlans.add({
      'id': 'plan-coop',
      'campaign': 'Oignon avril',
      'campaignId': 'camp-coop',
      'lines': [
        {'crop': 'Oignon', 'areaHa': 0.1}
      ],
    });
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    space.campaigns.add(Campaign.fromJson({
      'id': 'camp-coop',
      'name': 'Oignon avril',
      'startDate': '2026-12-01',
      'endDate': '2027-04-01',
      'status': 'en cours',
      'kind': 'personnelle',
    }));
    api.loseReply = true;
    await space.savePlanLocal(
      campaign: 'Oignon avril',
      campaignId: 'camp-coop',
      lines: [
        {'crop': 'Oignon', 'areaHa': 0.3}
      ],
      notes: '',
    );
    expect(api.storedPlans, hasLength(2));
    expect(api.storedPlans.any((p) => p['id'] == 'plan-coop'), isTrue);
    expect(
      api.storedPlans.any((p) {
        final lines = p['lines'];
        if (lines is! List || lines.isEmpty) return false;
        return ((lines.first as Map)['areaHa'] as num) >= 0.29;
      }),
      isTrue,
    );
    expect(
      space.plans.any((p) => p.lines.any((l) => l.areaHa >= 0.29)),
      isTrue,
    );
    expect(
      space.plans.any(
          (p) => p.id == 'plan-coop' && p.lines.any((l) => l.areaHa < 0.2)),
      isFalse,
    );
  });

  test('B6. après soumission, CNI et photos quittent le téléphone', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    Get.find<NetworkService>().online.value = false;
    final mutation = await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Awa',
      'lastName': 'Sow',
      'village': 'Mboro',
      'phone': '771110006',
      'sex': 'F',
      'cni': '1987654321098',
      'clientCode': 'PR-B6',
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.submits, 1);
    expect(File(photos.$1).existsSync(), isFalse);
    expect(File(photos.$2).existsSync(), isFalse);
    final sent = await db.outboxByMutationId(mutation);
    final payload = jsonDecode(sent!.payloadJson) as Map<String, dynamic>;
    expect(payload.containsKey('cni'), isFalse);
    expect(payload.containsKey('cniFrontPath'), isFalse);
  });
}
