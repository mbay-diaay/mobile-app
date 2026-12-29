import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/dossier_put.dart';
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
  bool maskCniOnGet = false;
  final uploaded = <String>[];
  final puts = <Map<String, dynamic>>[];
  final storedDossiers = <Map<String, dynamic>>[];
  var submits = 0;
  var _seq = 300;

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

  Map<String, dynamic> _publicDossier(Map<String, dynamic> d) {
    final copy = Map<String, dynamic>.from(d);
    if (!maskCniOnGet) return copy;
    final draft = copy['draft'] is Map
        ? Map<String, dynamic>.from(copy['draft'] as Map)
        : <String, dynamic>{};
    final digits = '${draft['cni'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
    if (digits.length >= 4) {
      draft['cni'] = '*********${digits.substring(digits.length - 4)}';
    }
    copy['draft'] = draft;
    return copy;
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
    if (method == 'GET' && path == '/dossiers') {
      return {
        'items': [for (final d in storedDossiers) _publicDossier(d)]
      };
    }
    if (method == 'GET' && path.startsWith('/dossiers/')) {
      final id = path.split('/')[2];
      for (final d in storedDossiers) {
        if ('${d['id']}' == id) return _publicDossier(d);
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
    if (method == 'PUT' && path.startsWith('/dossiers/')) {
      final id = path.split('/')[2];
      final draft = body is Map && body['draft'] is Map
          ? Map<String, dynamic>.from(body['draft'] as Map)
          : <String, dynamic>{};
      puts.add(Map<String, dynamic>.from(draft));
      for (final d in storedDossiers) {
        if ('${d['id']}' == id) {
          final prev = d['draft'] is Map
              ? Map<String, dynamic>.from(d['draft'] as Map)
              : <String, dynamic>{};
          final next = {...prev, ...draft};
          if (!isCompleteCni(draft['cni']) && isCompleteCni(prev['cni'])) {
            next['cni'] = prev['cni'];
          }
          d['draft'] = next;
          return d;
        }
      }
      throw const ApiException('NOT_FOUND', '', status: 404);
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
  final dir = await Directory.systemTemp.createTemp('cni-18f');
  final front = File('${dir.path}/front.jpg')..writeAsBytesSync([1, 2, 3]);
  final back = File('${dir.path}/back.jpg')..writeAsBytesSync([4, 5, 6]);
  return (front.path, back.path);
}

bool _putSentIncompleteCni(Map<String, dynamic> put) {
  if (!put.containsKey('cni')) return false;
  return !isCompleteCni(put['cni']) && '${put['cni'] ?? ''}'.trim().isNotEmpty;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('P1. hors ligne, âge modifié : village et téléphone coopérative restent',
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
        'phone': '771110001',
        'village': 'Mboro',
        'cni': secret,
      },
    });
    final next = buildDossierEditDraft(
      draft: {
        'firstName': 'Rama',
        'lastName': 'Sy',
        'age': 30,
        'phone': '771110001',
        'village': 'Mboro',
      },
      typed: {
        'firstName': 'Rama',
        'lastName': 'Sy',
        'age': 31,
        'phone': '771110001',
        'cni': '',
        'village': 'Mboro',
      },
      cniUnknown: true,
    );
    expect(next.containsKey('village'), isFalse);
    expect(next.containsKey('phone'), isFalse);
    expect(next['age'], 31);

    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'dossier-edit:dos-rama',
      entity: 'http',
      operation: 'put',
      payload: {
        'method': 'PUT',
        'path': '/dossiers/dos-rama',
        'body': {
          'draft': next,
          'firstName': 'Rama',
          'lastName': 'Sy',
        },
      },
    );
    api.storedDossiers.single['draft'] = {
      'firstName': 'Rama',
      'lastName': 'Sy',
      'age': 30,
      'phone': '772220002',
      'village': 'Kayar',
      'cni': secret,
    };
    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    final draft = api.storedDossiers.single['draft'] as Map;
    expect(draft['age'], 31);
    expect(draft['village'], 'Kayar');
    expect(draft['phone'], '772220002');
    expect(isCompleteCni(draft['cni']), isTrue);
  });

  test('P1b. formulaire producteur : seulement les champs modifiés', () {
    final next = buildDossierEditDraft(
      draft: {
        'firstName': 'Awa',
        'lastName': 'Ba',
        'age': 20,
        'village': 'Mboro',
        'phone': '771110010',
        'sex': 'F',
      },
      typed: {
        'firstName': 'Awa',
        'lastName': 'Ba',
        'age': 21,
        'village': 'Mboro',
        'phone': '771110010',
        'sex': 'F',
        'cni': '',
      },
      cniUnknown: true,
    );
    expect(next.keys.where((k) => !k.startsWith('_')).toList(), ['age']);
    expect(next['age'], 21);
  });

  test(
      'P2. CNI masquée : le numéro complet reste, rien d’incomplet n’est envoyé',
      () async {
    const secret = '1999999999999';
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..maskCniOnGet = true;
    await _boot(api, db);
    await Get.find<SessionService>().setAppRole(AppRole.technician);
    api.storedDossiers.add({
      'id': 'dos-cni',
      'status': 'brouillon',
      'draft': {
        'firstName': 'Awa',
        'lastName': 'Ba',
        'age': 22,
        'cni': secret,
        'village': 'Mboro',
      },
    });
    final live = await api.get('/dossiers/dos-cni') as Map;
    final shown = (live['draft'] as Map)['cni'];
    expect(isCompleteCni(shown), isFalse);
    expect(isUnknownCni(shown), isTrue);

    final next = buildDossierEditDraft(
      draft: Map<String, dynamic>.from(live['draft'] as Map),
      typed: {
        'firstName': 'Awa',
        'lastName': 'Ba',
        'age': 23,
        'cni': '$shown',
        'village': 'Mboro',
      },
      cniUnknown: false,
    );
    expect(next.containsKey('cni'), isFalse);
    expect(next['_cniUnknown'], isTrue);
    expect(next['age'], 23);

    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'dossier-edit:dos-cni',
      entity: 'http',
      operation: 'put',
      payload: {
        'method': 'PUT',
        'path': '/dossiers/dos-cni',
        'body': {'draft': next},
      },
    );
    await _flushReady();
    expect(api.puts, isNotEmpty);
    expect(_putSentIncompleteCni(api.puts.last), isFalse);
    final stored = api.storedDossiers.single['draft'] as Map;
    expect(stored['age'], 23);
    expect(isCompleteCni(stored['cni']), isTrue);
  });

  test(
      'P3. Sokhna : confirmation relie la fiche, photo refusée reprise, dossier soumis',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..failGetStatus = 403
      ..loseReply = true
      ..refuseCni = true;
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    final created = session.addProducer(
      first: 'Sokhna',
      last: 'Fall',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 27,
      phone: '771110099',
      queueRemote: false,
    );
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Sokhna',
      'lastName': 'Fall',
      'village': 'Mboro',
      'phone': '771110099',
      'sex': 'F',
      'clientCode': created.code,
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    Get.find<NetworkService>().online.value = true;
    await Get.find<OutboxService>().flush();
    await _flushReady();
    api.failGetStatus = null;
    await _flushReady();
    await session.refreshPendingFromOutbox();
    expect(session.pending.any((e) => e.dossierConfirm), isTrue);

    final id = (await db.unfinishedOutbox())
        .firstWhere((e) => e.entity == 'producer')
        .clientMutationId;
    await Get.find<OutboxService>().confirmFoundDossier(id);
    await _flushReady();
    final linked = session.producerForAnyCode(created.code);
    expect(linked?.remoteId, isNotEmpty);
    expect(api.submits, 0);
    expect(api.storedDossiers.single['status'], 'brouillon');

    api.refuseCni = false;
    final again = await _twoPhotos();
    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: created.code,
      side: 'cniFrontPath',
      path: again.$1,
      remoteId: linked!.remoteId,
    );
    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: created.code,
      side: 'cniBackPath',
      path: again.$2,
      remoteId: linked.remoteId,
    );
    await _flushReady();
    expect(api.submits, 1);
    expect(api.storedDossiers.single['status'], 'soumis');
  });

  test(
      'P3b. réponse perdue retrouvée seule : fiche reliée, photo refusée reprise',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()
      ..loseReply = true
      ..refuseCni = true;
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    final photos = await _twoPhotos();
    final created = session.addProducer(
      first: 'Sokhna',
      last: 'Fall',
      village: 'Mboro',
      org: 'Coop',
      sex: 'Femme',
      age: 27,
      phone: '771110088',
      queueRemote: false,
    );
    await Get.find<OutboxService>().enqueueProducerCreate({
      'firstName': 'Sokhna',
      'lastName': 'Fall',
      'village': 'Mboro',
      'phone': '771110088',
      'sex': 'F',
      'clientCode': created.code,
      'cniFrontPath': photos.$1,
      'cniBackPath': photos.$2,
    });
    await Get.find<OutboxService>().flush();
    await _flushReady();
    await _flushReady();
    final linked = session.producerForAnyCode(created.code);
    expect(linked?.remoteId, isNotEmpty);
    expect(api.submits, 0);
    expect(api.storedDossiers, hasLength(1));

    api.refuseCni = false;
    final again = await _twoPhotos();
    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: created.code,
      side: 'cniFrontPath',
      path: again.$1,
      remoteId: linked!.remoteId,
    );
    await Get.find<OutboxService>().replaceProducerCreatePhoto(
      clientCode: created.code,
      side: 'cniBackPath',
      path: again.$2,
      remoteId: linked.remoteId,
    );
    await _flushReady();
    expect(api.submits, 1);
    expect(api.storedDossiers.single['status'], 'soumis');
  });

  test(
      'P4. CNI absente : 13 chiffres en ligne, texte hors ligne seulement téléphone',
      () {
    expect(cniFormHint(fromPhone: false), '13 chiffres');
    expect(cniFormHint(fromPhone: true), 'N° CNI non affiché hors ligne');
    expect(cniFicheMissingLabel(fromPhone: false), '—');
    expect(
        cniFicheMissingLabel(fromPhone: true), 'N° CNI non affiché hors ligne');
  });

  test('Détail. Sync : modification de dossier sous « Dossier · Rama Sy »',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    Get.find<NetworkService>().online.value = false;
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: 'dossier-edit:dos-rama',
      entity: 'http',
      operation: 'put',
      payload: {
        'method': 'PUT',
        'path': '/dossiers/dos-rama',
        'body': {
          'draft': {'age': 31},
          'firstName': 'Rama',
          'lastName': 'Sy',
        },
      },
    );
    await session.refreshPendingFromOutbox();
    expect(
      session.pending.any((p) => p.label.startsWith('Dossier · Rama Sy')),
      isTrue,
    );
    expect(
      session.pending.any((p) => p.label.startsWith('Saisie')),
      isFalse,
    );
  });
}
