import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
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

  int? failGetStatus;
  bool loseReply = false;
  bool refuseCni = false;
  Completer<void>? holdFiles;
  final uploaded = <String>[];
  final storedDossiers = <Map<String, dynamic>>[];
  var submits = 0;
  var _seq = 106;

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
    final hold = holdFiles;
    if (hold != null) await hold.future;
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
    if (method == 'GET' && path == '/dossiers') {
      return {'items': storedDossiers};
    }
    if (method == 'GET' && path.startsWith('/dossiers/')) {
      final id = path.split('/')[2];
      for (final d in storedDossiers) {
        if ('${d['id']}' == id) return d;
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
  final dir = await Directory.systemTemp.createTemp('cni-59');
  final front = File('${dir.path}/front.jpg')..writeAsBytesSync([1, 2, 3]);
  final back = File('${dir.path}/back.jpg')..writeAsBytesSync([4, 5, 6]);
  return (front.path, back.path);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'P1. Astou Kane : dossierId noté avant les photos, un seul dossier malgré un autre envoi',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..refuseCni = true;
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    final outbox = Get.find<OutboxService>();

    await outbox.enqueueGeneric(
      entity: 'plot',
      operation: 'create',
      payload: {
        'clientId': 'plot-attente',
        'ownerClientId': 'PR-ATTENTE',
        'body': {'areaHa': 0.2},
      },
    );

    Get.find<NetworkService>().online.value = false;
    final created = session.addProducer(
      first: 'Astou',
      last: 'Kane',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 29,
      phone: '771110201',
      queueRemote: false,
    );
    final mutation = await outbox.enqueueProducerCreate({
      'firstName': 'Astou',
      'lastName': 'Kane',
      'village': 'Mboro',
      'phone': '771110201',
      'sex': 'F',
      'age': 29,
      'clientCode': created.code,
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    Get.find<NetworkService>().online.value = true;
    outbox.holdForScreen(mutation);
    await outbox.noteSendAttempted(mutation);
    final remote = await Get.find<ProducersService>().create(
      firstName: 'Astou',
      lastName: 'Kane',
      village: 'Mboro',
      phone: '771110201',
      sex: 'F',
      age: 29,
    );
    final dossierId = '${remote!['dossierId']}';
    await outbox.notePostAttempted(mutation);
    await outbox.rememberProducerDossier(mutation, dossierId, extra: {
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    session.producers[session.producers
        .indexWhere((p) => p.code == created.code)] = created.copyWith(
      remoteId: dossierId,
      code: '${remote['code']}',
      isNew: false,
    );

    await outbox.flush();
    expect(api.storedDossiers, hasLength(1));
    expect(api.storedDossiers.single['code'], 'DO-107');

    outbox.releaseFromScreen(mutation);
    await _flushReady();
    expect(api.storedDossiers, hasLength(1));
    expect(
      api.storedDossiers.where((d) =>
          '${d['draft']?['lastName']}' == 'Kane' ||
          '${d['lastName']}' == 'Kane'),
      hasLength(1),
    );
  });

  test('P1b. Penda Faye : photos lentes, toujours un seul dossier', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final hold = Completer<void>();
    final api = _FakeApi()..holdFiles = hold;
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    final outbox = Get.find<OutboxService>();
    Get.find<NetworkService>().online.value = false;
    final created = session.addProducer(
      first: 'Penda',
      last: 'Faye',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 31,
      phone: '771110202',
      queueRemote: false,
    );
    final mutation = await outbox.enqueueProducerCreate({
      'firstName': 'Penda',
      'lastName': 'Faye',
      'village': 'Mboro',
      'phone': '771110202',
      'sex': 'F',
      'clientCode': created.code,
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    Get.find<NetworkService>().online.value = true;
    outbox.holdForScreen(mutation);
    await outbox.noteSendAttempted(mutation);
    final remote = await Get.find<ProducersService>().create(
      firstName: 'Penda',
      lastName: 'Faye',
      village: 'Mboro',
      phone: '771110202',
      sex: 'F',
    );
    await outbox.notePostAttempted(mutation);
    await outbox
        .rememberProducerDossier(mutation, '${remote!['dossierId']}', extra: {
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    final upload = Get.find<ProducersService>().uploadDossierDocument(
      '${remote['dossierId']}',
      photos.$1,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await outbox.flush();
    expect(api.storedDossiers, hasLength(1));
    hold.complete();
    await upload;
    outbox.releaseFromScreen(mutation);
    await _flushReady();
    expect(api.storedDossiers, hasLength(1));
  });

  test(
      'P2. reprise recto puis verso : /dossiers/files, pas /producers, dossier soumis',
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
      first: 'Astou',
      last: 'Kane',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 29,
      phone: '771110203',
      queueRemote: false,
    );
    final mutation = await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Astou',
      'lastName': 'Kane',
      'village': 'Mboro',
      'phone': '771110203',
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
    final fiche = created.copyWith(
      remoteId: dossierId,
      code: '${api.storedDossiers.single['code']}',
      isNew: false,
    );
    final idx = session.producers.indexWhere((p) =>
        p.code == created.code ||
        p.remoteId == dossierId ||
        p.code == fiche.code);
    if (idx >= 0) {
      session.producers[idx] = fiche;
    } else {
      session.producers.add(fiche);
    }

    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: fiche.code,
      side: 'cniFrontPath',
      path: again.$1,
      remoteId: dossierId,
      mutationId: mutation,
    );
    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: fiche.code,
      side: 'cniBackPath',
      path: again.$2,
      remoteId: dossierId,
    );
    await _flushReady();
    expect(api.uploaded.where((u) => u.contains('/producers/')), isEmpty);
    expect(
      api.uploaded.where((u) => u.contains('/dossiers/$dossierId/files')),
      isNotEmpty,
    );
    expect(api.submits, 1);
    expect(api.storedDossiers.single['status'], 'soumis');
  });

  test('P2b. dossier déjà soumis : message clair, pas /producers', () async {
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
    try {
      await Get.find<ProducersService>()
          .uploadPieceForFiche('dos-soumis', photos.$1);
      fail('devait refuser');
    } on ApiException catch (e) {
      expect(e.code, 'DOSSIER_SUBMITTED');
      expect(e.userMessage, contains('déjà soumis'));
    }
    expect(api.uploaded.where((u) => u.contains('/producers/')), isEmpty);
  });

  test('P3. Sokhna Fall : liste relue, deux choix, confirmation sans doublon',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..failGetStatus = 403
      ..loseReply = true;
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Sokhna',
      'lastName': 'Fall',
      'village': 'Mboro',
      'phone': '771110099',
      'sex': 'F',
      'clientCode': 'PR-SOKHNA',
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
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
    expect(api.submits, 0);

    api.failGetStatus = null;
    await _flushReady();
    await Get.find<SessionService>().refreshPendingFromOutbox();
    expect(
      Get.find<SessionService>().pending.any((e) => e.dossierConfirm),
      isTrue,
    );
    expect(api.storedDossiers, hasLength(1));
    expect(api.submits, 0);

    final id = (await db.unfinishedOutbox())
        .firstWhere((e) => e.entity == 'producer')
        .clientMutationId;
    await Get.find<OutboxService>().confirmFoundDossier(id);
    await _flushReady();
    expect(api.storedDossiers, hasLength(1));
    expect(api.submits, 1);
    expect(api.storedDossiers.single['status'], 'soumis');
    expect(api.uploaded.where((u) => u.contains('/producers/')), isEmpty);
  });

  test('P3b. Ce n’est pas lui : nouveau dossier, fiche unique côté téléphone',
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
    await _flushReady();
    api.failGetStatus = null;
    await _flushReady();
    final id = (await db.unfinishedOutbox())
        .firstWhere((e) => e.entity == 'producer')
        .clientMutationId;
    await Get.find<OutboxService>().rejectFoundDossier(id);
    await _flushReady();
    expect(api.storedDossiers, hasLength(2));
    final payload = jsonDecode((await db.outboxByMutationId(id))?.payloadJson ??
        (await db.recentSentOutbox())
            .firstWhere((e) => e.clientMutationId == id)
            .payloadJson) as Map;
    expect('${payload['dossierId']}', api.storedDossiers.last['id']);
    expect('${payload['dossierId']}', isNot(api.storedDossiers.first['id']));
  });

  test('P4. cache Dossiers : le n° n’est plus enregistré', () async {
    SharedPreferences.setMockInitialValues({});
    const dummy = '1999999999999';
    await ReadCache.save('tech_dossiers', [
      {
        'id': 'dos-1',
        'status': 'soumis',
        'cni': dummy,
        'draft': {'firstName': 'Awa', 'lastName': 'Ba', 'cni': dummy},
      }
    ]);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getKeys().any((k) => (prefs.getString(k) ?? '').contains(dummy)),
      isFalse,
    );
    await prefs.setString(
      'read_cache_tech_dossiers_scoop-1',
      jsonEncode([
        {
          'id': 'dos-old',
          'draft': {'cni': dummy},
        }
      ]),
    );
    await ReadCache.scrubStoredDossierCni();
    expect(
      prefs.getKeys().any((k) => (prefs.getString(k) ?? '').contains(dummy)),
      isFalse,
    );
    final cleaned = ReadCache.withoutCni([
      {
        'id': 'dos-1',
        'draft': {'cni': dummy, 'firstName': 'Awa'},
      }
    ]);
    expect(jsonEncode(cleaned).contains(dummy), isFalse);
  });
}
