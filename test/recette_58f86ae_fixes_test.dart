import 'dart:io';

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
  bool refuseCni = false;
  bool planExists = false;
  final uploaded = <String>[];
  final plotPosts = <String>[];
  final storedDossiers = <Map<String, dynamic>>[];
  final storedPlans = <Map<String, dynamic>>[];
  final storedCampaigns = <Map<String, dynamic>>[];
  final patchedPlans = <Map<String, dynamic>>[];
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
    if (refuseCni && path.contains('/files')) {
      throw const ApiException('PHOTO_REFUSED', 'Photo CNI refusée',
          status: 400);
    }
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
      return {'items': <Map<String, dynamic>>[]};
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
    if (method == 'GET' && path.startsWith('/dossiers/')) {
      final id = path.split('/')[2];
      return storedDossiers.cast<Map<String, dynamic>?>().firstWhere(
            (d) => '${d?['id']}' == id,
            orElse: () => {'id': id, 'status': 'brouillon'},
          );
    }
    if (method == 'POST' && path == '/dossiers') {
      final draft = body is Map && body['draft'] is Map
          ? Map<String, dynamic>.from(body['draft'] as Map)
          : <String, dynamic>{};
      final saved = {
        'id': 'dos-110',
        'code': 'DO-110',
        'status': 'brouillon',
        'draft': draft,
        ...draft,
      };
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
    if (method == 'POST' && path.contains('/plots')) {
      plotPosts.add(path);
      return {'id': 'plot-srv-${++_seq}'};
    }
    if (method == 'POST' && path == '/me/plans') {
      if (planExists && storedPlans.isNotEmpty) {
        throw ApiException(
          'PLAN_EXISTS',
          'Un plan existe déjà pour cette période.',
          status: 409,
          details: {'id': storedPlans.first['id']},
        );
      }
      final saved = {
        'id': 'plan-srv-${++_seq}',
        ...Map<String, dynamic>.from(body as Map),
      };
      storedPlans.add(saved);
      return saved;
    }
    if (method == 'PATCH' && path.startsWith('/me/plans/')) {
      final id = path.split('/')[3];
      final map = Map<String, dynamic>.from(body as Map);
      patchedPlans.add({'id': id, ...map});
      for (final p in storedPlans) {
        if ('${p['id']}' == id) {
          p['lines'] = map['lines'] ?? p['lines'];
        }
      }
      return {'id': id, ...map};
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
      return {'ok': true};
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
  final dir = await Directory.systemTemp.createTemp('cni-58');
  final front = File('${dir.path}/front.jpg')..writeAsBytesSync([1, 2, 3]);
  final back = File('${dir.path}/back.jpg')..writeAsBytesSync([4, 5, 6]);
  return (front.path, back.path);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'P1. homonymes Modou Fall : PR-0002 Kayar 51 ans reste distinct du nouveau Mboro 30 ans',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);

    const existing = Producer(
      initials: 'MF',
      name: 'Modou Fall',
      village: 'Kayar',
      age: 51,
      tint: AppColors.forest,
      code: 'PR-0002',
      phone: '77 *** ** 02',
      sex: 'Homme',
      remoteId: 'p-2',
    );
    session.producers.assignAll([existing]);
    await session.persistLocalProducer(existing, first: 'Modou', last: 'Fall');

    Get.find<NetworkService>().online.value = false;
    final created = session.addProducer(
      first: 'Modou',
      last: 'Fall',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 30,
      phone: '770001102',
      queueRemote: false,
    );
    session.rememberDistinctProducers(created, existing);
    const plot = Plot(
      'PA-0400',
      '0,40 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      clientId: 'plot-modou-mboro',
      areaHa: 0.4,
    );
    await session.sendPlot(created, plot);

    session.applyServerProducers([existing]);
    await session.hydrateLocalProducers();
    await session.hydrateLocalPlots();

    final modous =
        session.producers.where((p) => p.name == 'Modou Fall').toList();
    expect(modous, hasLength(2));
    final oldModou = modous.firstWhere((p) => p.remoteId == 'p-2');
    final newModou = modous.firstWhere((p) => p.code == created.code);
    expect(oldModou.village, 'Kayar');
    expect(oldModou.age, 51);
    expect(oldModou.sex, 'Homme');
    expect(newModou.village, 'Mboro');
    expect(newModou.age, 30);
    expect(newModou.sex, 'Femme');
    expect(session.plotsOf(oldModou), isEmpty);
    expect(session.plotsOf(newModou).single.areaHa, closeTo(0.4, 0.001));

    Get.find<NetworkService>().online.value = true;
    await session.sendPlot(newModou, session.plotsOf(newModou).single);
    await _flushReady();
    expect(api.plotPosts.where((p) => p.contains('/producers/p-2/')), isEmpty);
  });

  test(
      'P1. correction coopérative village/sexe/âge sans doublon, Awa Gueye sans téléphone OK',
      () async {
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
    expect(session.producers.single.age, 33);
    expect(session.producers.single.sex, 'Homme');

    const awaOld = Producer(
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
    session.producers.assignAll([awaOld]);
    final awaNew = session.addProducer(
      first: 'Awa',
      last: 'Gueye',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 30,
      phone: '771112233',
      queueRemote: false,
    );
    session.applyServerProducers([awaOld]);
    await session.hydrateLocalProducers();
    final awas = session.producers.where((p) => p.name == 'Awa Gueye').toList();
    expect(awas, hasLength(2));
    expect(awas.any((p) => p.remoteId == 'p-960'), isTrue);
    expect(awas.any((p) => p.code == awaNew.code), isTrue);
  });

  test('P2. PLAN_EXISTS Panne A : le chou du producteur n’est pas effacé',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..planExists = true;
    api.storedCampaigns.add({
      'id': 'camp-panne-a',
      'name': 'Panne A',
      'startDate': '2026-12-01',
      'endDate': '2027-04-01',
      'status': 'en cours',
      'kind': 'personnelle',
    });
    api.storedPlans.add({
      'id': 'plan-oignon',
      'campaign': 'Panne A',
      'campaignId': 'camp-panne-a',
      'lines': [
        {'crop': 'Oignon', 'areaHa': 0.2}
      ],
    });
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);
    space.campaigns.add(Campaign.fromJson(api.storedCampaigns.single));
    Get.find<NetworkService>().online.value = false;
    await space.savePlanLocal(
      campaign: 'Panne A',
      campaignId: 'camp-panne-a',
      lines: [
        {'crop': 'Chou', 'areaHa': 0.3}
      ],
      notes: '',
    );
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(
      api.storedPlans.single['lines'].toString(),
      contains('Chou'),
    );
    expect(
      api.storedPlans.single['lines'].toString(),
      contains('Oignon'),
    );
    expect(
      space.plans.any((p) => p.lines.any((l) => l.crop == 'Chou')),
      isTrue,
    );
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(
      Get.find<SessionService>()
          .pending
          .where((e) => e.label.toLowerCase().contains('chou')),
      isEmpty,
    );
  });

  test('P3. Reprendre la photo Mame Diop : DO-110, photos dossier, soumission',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..refuseCni = true;
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    Get.find<NetworkService>().online.value = false;
    final created = session.addProducer(
      first: 'Mame',
      last: 'Diop',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 28,
      phone: '771234567',
      queueRemote: false,
    );
    final mutation = await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Mame',
      'lastName': 'Diop',
      'village': 'Mboro',
      'phone': '771234567',
      'sex': 'F',
      'age': 28,
      'clientCode': created.code,
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.submits, 0);
    await session.refreshPendingFromOutbox();
    expect(session.pending.any((e) => e.photoIssue), isTrue);
    expect(
      session.pending.any((e) => (e.label).contains('Bad state:')),
      isFalse,
    );
    final found = await session.producerForPhotoIssue(
      clientCode: created.code,
      mutationId: mutation,
    );
    expect(found, isNotNull);
    expect(found!.name, 'Mame Diop');
    expect(
      session.producers
          .any((p) => p.code == 'DO-110' || p.remoteId == 'dos-110'),
      isTrue,
    );

    api.refuseCni = false;
    final again = await _twoPhotos();
    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: 'DO-110',
      side: 'cniFrontPath',
      path: again.$1,
      remoteId: 'dos-110',
      mutationId: mutation,
    );
    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: found.code,
      side: 'cniBackPath',
      path: again.$2,
      remoteId: 'dos-110',
    );
    await _flushReady();
    expect(api.uploaded.where((u) => u.contains('/producers/')), isEmpty);
    expect(api.uploaded.where((u) => u.contains('/dossiers/dos-110/files')),
        isNotEmpty);
    expect(api.submits, 1);
    expect(api.storedDossiers.single['status'], 'soumis');
  });

  test('P4. Déjà reçue Sokhna Fall : dossier incomplet, pas de marquage reçu',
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
      'firstName': 'Sokhna',
      'lastName': 'Fall',
      'village': 'Mboro',
      'phone': '771110099',
      'sex': 'F',
      'clientCode': 'PR-SOKHNA',
    });
    Get.find<NetworkService>().online.value = true;
    await Get.find<OutboxService>().flush();
    await _flushReady();
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(
      Get.find<SessionService>().pending.any((e) => e.unsure),
      isFalse,
    );
    expect(api.storedDossiers, hasLength(1));
    expect(api.storedDossiers.single['status'], 'brouillon');
    final id = (await db.unfinishedOutbox())
        .firstWhere((e) => e.entity == 'producer')
        .clientMutationId;
    await Get.find<OutboxService>().markUnsureReceived(id);
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(
      Get.find<SessionService>().recentSent.where(
            (e) => e.label.contains('Sokhna'),
          ),
      isEmpty,
    );
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'producer'),
      isNotEmpty,
    );
    expect(api.storedDossiers.single['status'], 'brouillon');
    expect(api.submits, 0);
  });

  test('S1. photos depuis la fiche : plus de lignes Saisie sans nom', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    await _boot(_FakeApi(), db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    const mame = Producer(
      initials: 'MD',
      name: 'Mame Diop',
      village: 'Mboro',
      age: 28,
      tint: AppColors.forest,
      code: 'DO-110',
      remoteId: 'dos-110',
    );
    session.producers.assignAll([mame]);
    final photos = await _twoPhotos();
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'producer-piece:DO-110:front',
      entity: 'producer_piece',
      operation: 'upload',
      payload: {
        'remoteId': 'dos-110',
        'clientCode': 'DO-110',
        'filePath': photos.$1,
        'kind': 'cni',
      },
    );
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'producer-piece:DO-110:back',
      entity: 'producer_piece',
      operation: 'upload',
      payload: {
        'remoteId': 'dos-110',
        'clientCode': 'DO-110',
        'filePath': photos.$2,
        'kind': 'cni',
      },
    );
    await session.refreshPendingFromOutbox();
    expect(session.pending.where((e) => e.label == 'Saisie'), isEmpty);
    expect(
      session.pending.where((e) => e.label.contains('Mame Diop')),
      hasLength(2),
    );
  });

  test('S2. période créée puis démarrée : une seule ligne Déjà envoyé',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    await _boot(_FakeApi(), db);
    await _loginProducer();
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'local:periode-1',
      entity: 'me_campaign',
      operation: 'create',
      payload: {
        'localId': 'local:periode-1',
        'body': {
          'name': 'Panne A',
          'startDate': '2026-12-01',
          'endDate': '2027-04-01',
        },
      },
    );
    await Get.find<OutboxService>().markSent('local:periode-1');
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'me-campaign-status:camp-panne-a',
      entity: 'me_campaign',
      operation: 'status',
      payload: {
        'id': 'camp-panne-a',
        'name': 'Panne A',
        'body': {'status': 'en cours'},
      },
    );
    await Get.find<OutboxService>().markSent('me-campaign-status:camp-panne-a');
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(
      Get.find<SessionService>()
          .recentSent
          .where((e) => e.label.contains('Panne A')),
      hasLength(1),
    );
  });

  test('S3. Wolof : boutons Envoyer / Déjà reçue via code, pas une phrase FR',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    Get.locale = const Locale('wo', 'SN');
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'sale-wo-1',
      entity: 'me_sale',
      operation: 'create',
      payload: {
        'localId': 'sale-wo-1',
        '_postAttempted': true,
        '_knownBeforeUnknown': true,
        '_listSkipRead': true,
        'body': {
          'crop': 'Tomate',
          'quantityKg': 8,
          'pricePerKgFcfa': 200,
          'saleDate': '2026-12-25',
        },
      },
    );
    final row = await db.outboxByMutationId('sale-wo-1');
    await db.markOutbox(row!.id,
        status: 'error', error: 'attempt=1|UNSURE_ALREADY_EXISTS');
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(
      Get.find<SessionService>().pending.any((e) => e.unsure),
      isTrue,
    );
    expect(
      Get.find<SessionService>().pending.any(
            (e) => e.label.contains('sans nouvel envoi automatique'),
          ),
      isFalse,
    );
  });
}
