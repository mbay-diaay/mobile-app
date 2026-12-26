import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/dossier_put.dart';
import 'package:mbay_diaay/app/services/locale_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/read_cache.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:mbay_diaay/app/services/tenant_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  int? failGetDossierStatus;
  bool refuseCni = false;
  final uploaded = <String>[];
  final puts = <Map<String, dynamic>>[];
  final storedDossiers = <Map<String, dynamic>>[];
  final producerPieces = <String>[];
  var submits = 0;
  var dossierGets = 0;
  var _seq = 200;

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
  Future<dynamic> postFile(String path, String filePath,
      {String field = 'file', Map<String, String> fields = const {}}) async {
    uploaded.add('$path|$filePath|${fields['kind']}');
    if (path.startsWith('/producers/') && path.endsWith('/pieces')) {
      producerPieces.add(path);
    }
    if (refuseCni && path.contains('/files')) {
      throw const ApiException('PHOTO_REFUSED', 'Photo CNI refusée',
          status: 400);
    }
    if (path.contains('/dossiers/') && path.endsWith('/files')) {
      final id = path.split('/')[2];
      for (final d in storedDossiers) {
        if ('${d['id']}' == id && '${d['status']}' == 'soumis') {
          throw const ApiException(
            'DOSSIER_SUBMITTED',
            'Ce dossier est déjà soumis : les photos ne peuvent plus être ajoutées.',
            status: 409,
          );
        }
      }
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
    if (method == 'GET' && path == '/dossiers') {
      return {'items': storedDossiers};
    }
    if (method == 'GET' && path.startsWith('/dossiers/')) {
      dossierGets++;
      final denied = failGetDossierStatus;
      if (denied != null) {
        throw ApiException('HTTP_$denied', '', status: denied);
      }
      final id = path.split('/')[2];
      for (final d in storedDossiers) {
        if ('${d['id']}' == id) return Map<String, dynamic>.from(d);
      }
      throw const ApiException('NOT_FOUND', '', status: 404);
    }
    if (method == 'POST' && path == '/dossiers') {
      _seq++;
      final draft = body is Map && body['draft'] is Map
          ? Map<String, dynamic>.from(body['draft'] as Map)
          : <String, dynamic>{};
      final saved = {
        'id': 'dos-$_seq',
        'code': 'DO-$_seq',
        'status': 'brouillon',
        'draft': draft,
      };
      storedDossiers.add(saved);
      return saved;
    }
    if (method == 'PUT' && path.startsWith('/dossiers/')) {
      final id = path.split('/')[2];
      final draft = body is Map && body['draft'] is Map
          ? Map<String, dynamic>.from(body['draft'] as Map)
          : <String, dynamic>{};
      puts.add(draft);
      for (final d in storedDossiers) {
        if ('${d['id']}' == id) {
          d['draft'] = draft;
          return d;
        }
      }
      throw const ApiException('NOT_FOUND', '', status: 404);
    }
    if (method == 'POST' && path.contains('/submit')) {
      submits++;
      final id = path.split('/')[2];
      for (final d in storedDossiers) {
        if ('${d['id']}' == id) {
          if ('${d['status']}' == 'soumis') {
            throw const ApiException('CONFLICT', 'déjà soumis', status: 409);
          }
          d['status'] = 'soumis';
        }
      }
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
  final dir = await Directory.systemTemp.createTemp('cni-4a5');
  final front = File('${dir.path}/front.jpg')..writeAsBytesSync([1, 2, 3]);
  final back = File('${dir.path}/back.jpg')..writeAsBytesSync([4, 5, 6]);
  return (front.path, back.path);
}

String _serverCni(_FakeApi api) {
  final draft = api.storedDossiers.single['draft'];
  if (draft is Map) return '${draft['cni'] ?? ''}';
  return '';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('P1. hors ligne, âge modifié : le PUT relit et garde la CNI serveur',
      () async {
    const secret = '1999999999999';
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    api.storedDossiers.add({
      'id': 'dos-rama',
      'status': 'brouillon',
      'draft': {
        'firstName': 'Rama',
        'lastName': 'Sy',
        'age': 30,
        'cni': secret,
        'village': 'Mboro',
      },
    });
    await ReadCache.save('tech_dossier_dos-rama', {
      'dossier': api.storedDossiers.single,
      'pieces': [],
    });
    final cached =
        ReadCache.withoutCni(await ReadCache.load('tech_dossier_dos-rama'))
            as Map;
    expect(payloadHasCni(cached), isFalse);

    final next = buildDossierEditDraft(
      draft:
          Map<String, dynamic>.from((cached['dossier'] as Map)['draft'] as Map),
      typed: {
        'firstName': 'Rama',
        'lastName': 'Sy',
        'age': 31,
        'cni': '',
        'village': 'Mboro',
      },
      cniUnknown: true,
    );
    expect('${next['cni'] ?? ''}', isEmpty);
    expect(next['_cniUnknown'], isTrue);

    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'dossier-edit:dos-rama',
      entity: 'http',
      operation: 'put',
      payload: {
        'method': 'PUT',
        'path': '/dossiers/dos-rama',
        'body': {'draft': next},
      },
    );
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.dossierGets, greaterThan(0));
    expect(api.puts, isNotEmpty);
    expect('${api.puts.last['cni'] ?? ''}', isNotEmpty);
    expect(api.puts.last['age'], 31);
    expect(_serverCni(api), isNotEmpty);
    expect(api.storedDossiers.single['draft']['age'], 31);
  });

  test('P1b. formulaire hors ligne : un champ absent n’écrase pas le serveur',
      () async {
    final kept = buildDossierEditDraft(
      draft: {'firstName': 'Awa', 'age': 20},
      typed: {'firstName': 'Awa', 'age': 21, 'cni': '', 'phone': ''},
      cniUnknown: true,
    );
    expect(kept.containsKey('cni'), isFalse);
    expect(kept['_cniUnknown'], isTrue);
    expect(kept['age'], 21);
  });

  test(
      'P2. reprise du recto seul : l’ancien verso ne part pas, pas de soumission',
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
      first: 'Coumba',
      last: 'Sarr',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 28,
      phone: '771110301',
      queueRemote: false,
    );
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Coumba',
      'lastName': 'Sarr',
      'village': 'Mboro',
      'phone': '771110301',
      'sex': 'F',
      'clientCode': created.code,
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    expect(api.submits, 0);
    final dossierId = '${api.storedDossiers.single['id']}';
    api.refuseCni = false;
    api.uploaded.clear();
    final again = await _twoPhotos();
    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: created.code,
      side: 'cniFrontPath',
      path: again.$1,
      remoteId: dossierId,
    );
    await _flushReady();
    expect(api.uploaded.where((u) => u.contains(photos.$2)), isEmpty);
    expect(api.uploaded.where((u) => u.contains(again.$1)), isNotEmpty);
    expect(api.submits, 0);
    expect(api.storedDossiers.single['status'], 'brouillon');

    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: created.code,
      side: 'cniBackPath',
      path: again.$2,
      remoteId: dossierId,
    );
    await _flushReady();
    expect(api.uploaded.where((u) => u.contains(again.$2)), isNotEmpty);
    expect(api.submits, 1);
    expect(api.storedDossiers.single['status'], 'soumis');
    expect(await db.unfinishedOutbox(), isEmpty);
  });

  test('P2b. verso encore refusé : rien n’est soumis, pas de ligne fantôme',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..refuseCni = true;
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Binta',
      'lastName': 'Sy',
      'village': 'Mboro',
      'phone': '771110302',
      'sex': 'F',
      'clientCode': 'PR-BINTA',
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    api.uploaded.clear();
    final again = await _twoPhotos();
    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: 'PR-BINTA',
      side: 'cniFrontPath',
      path: again.$1,
    );
    await _flushReady();
    expect(api.submits, 0);
    expect(api.uploaded.where((u) => u.contains(photos.$2)), isEmpty);
  });

  test('P2c. dossier déjà soumis : plus de ligne en attente', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    api.storedDossiers.add({
      'id': 'dos-soumis',
      'status': 'soumis',
      'draft': {'firstName': 'Awa', 'lastName': 'Ba'},
    });
    final photos = await _twoPhotos();
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'producer-piece:PR-AWA:back',
      entity: 'producer_piece',
      operation: 'upload',
      payload: {
        'remoteId': 'dos-soumis',
        'clientCode': 'PR-AWA',
        'filePath': photos.$2,
        'kind': 'cni',
      },
    );
    await _flushReady();
    expect(await db.unfinishedOutbox(), isEmpty);
    expect(api.uploaded.where((u) => u.contains('/producers/')), isEmpty);
  });

  test('P3. après modification envoyée, plus de CNI dans la file', () async {
    const secret = '1999999999999';
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    api.storedDossiers.add({
      'id': 'dos-edit',
      'status': 'brouillon',
      'draft': {
        'firstName': 'Awa',
        'lastName': 'Ba',
        'age': 22,
        'cni': secret,
      },
    });
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'dossier-edit:dos-edit',
      entity: 'http',
      operation: 'put',
      payload: {
        'method': 'PUT',
        'path': '/dossiers/dos-edit',
        'body': {
          'draft': {
            'firstName': 'Awa',
            'lastName': 'Ba',
            'age': 23,
            'cni': secret,
          },
        },
      },
    );
    await _flushReady();
    final sent = await db.allSentOutbox();
    expect(sent, isNotEmpty);
    for (final e in sent) {
      expect(payloadHasCni(jsonDecode(e.payloadJson)), isFalse);
    }

    await db.enqueueOutbox(
      clientMutationId: 'old-cni',
      entity: 'http',
      operation: 'put',
      payloadJson: jsonEncode({
        'method': 'PUT',
        'path': '/dossiers/dos-edit',
        'body': {
          'draft': {'cni': secret, 'age': 23},
        },
      }),
    );
    final old = await db.outboxByMutationId('old-cni');
    await db.markOutbox(old!.id, status: 'sent');
    await Get.find<OutboxService>().scrubSentCni();
    final cleaned = await db.outboxByMutationId('old-cni');
    expect(payloadHasCni(jsonDecode(cleaned!.payloadJson)), isFalse);
  });

  test('P4. fiche validée : photo sans lire /dossiers, même si 403', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..failGetDossierStatus = 403;
    await _boot(api, db);
    final photos = await _twoPhotos();
    await Get.find<ProducersService>().uploadPieceForFiche(
      'prod-0112',
      photos.$1,
      ficheValidated: true,
    );
    expect(api.dossierGets, 0);
    expect(api.producerPieces, ['/producers/prod-0112/pieces']);

    api.producerPieces.clear();
    api.uploaded.clear();
    await Get.find<ProducersService>()
        .uploadPieceForFiche('prod-0112', photos.$2);
    expect(api.producerPieces, ['/producers/prod-0112/pieces']);
  });

  test('Détail. Ce n’est pas lui : la ligne CNI ne reste pas en attente',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    session.addProducer(
      first: 'Rama',
      last: 'Sy',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 30,
      phone: '771110303',
      cniPhotos: true,
      queueRemote: false,
    );
    expect(
      session.pending.any((p) => p.label.startsWith('CNI recto + verso')),
      isTrue,
    );
    await session.refreshPendingFromOutbox();
    expect(
      session.pending.any((p) => p.label.startsWith('CNI recto + verso')),
      isFalse,
    );
  });

  test('P4b. fiche annuaire reconnue comme validée', () {
    const p = Producer(
      initials: 'MF',
      name: 'Modou Fall',
      village: 'Mboro',
      age: 40,
      tint: Color(0xFF0F3D2A),
      code: 'PR-0112',
      remoteId: 'prod-0112',
      status: 'recensé',
    );
    expect(ProducersService.looksValidated(p, 'prod-0112'), isTrue);
  });
}
