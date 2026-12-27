import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/offline.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _closed = ApiException('DOSSIER_NOT_EDITABLE',
    "Ce dossier n'est plus modifiable : il est entre les mains de la coopérative",
    status: 409);

/// Serveur factice des dossiers : pièces comptées comme sur l'API (6 au plus).
class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://offline.test');

  final dossiers = <String, Map<String, dynamic>>{};
  final pieces = <String, List<Map<String, dynamic>>>{};

  /// `lose` : soumission enregistrée, réponse 502. `fail` : 503, rien d'enregistré.
  String? submitFault;
  bool loseNextFile = false;
  bool failNextFile = false;
  bool closeBeforeNextFile = false;

  /// Photo illisible : refusée à chaque envoi.
  String? badFile;
  var submits = 0;
  var files = 0;
  var _seq = 0;
  var _doc = 0;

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

  static bool _editable(Map<String, dynamic> d) =>
      d['status'] == 'brouillon' || d['status'] == 'complément demandé';

  Map<String, dynamic> _view(String id) => {
        ...dossiers[id]!,
        'documentIds': [for (final p in pieces[id]!) p['id']],
      };

  Map<String, dynamic> _dossier(String path) {
    final id = path.split('/')[2];
    final d = dossiers[id];
    if (d == null) throw const ApiException('NOT_FOUND', '', status: 404);
    return d;
  }

  @override
  Future<dynamic> postFile(String path, String filePath,
      {String field = 'file', Map<String, String> fields = const {}}) async {
    files++;
    final d = _dossier(path);
    if (closeBeforeNextFile) {
      closeBeforeNextFile = false;
      d['status'] = 'soumis';
    }
    if (!_editable(d)) throw _closed;
    if (failNextFile) {
      failNextFile = false;
      throw const ApiException('HTTP_503', '', status: 503);
    }
    if (filePath == badFile) {
      throw const ApiException('FILE_CONTENT',
          'Le contenu du fichier ne correspond pas à son format',
          status: 400);
    }
    final list = pieces[d['id']]!;
    if (list.length >= 6) {
      throw const ApiException('DOSSIER_PIECES_LIMIT', '6 pièces au plus',
          status: 409);
    }
    list.add({'id': 'doc-${++_doc}', 'kind': fields['kind']});
    if (loseNextFile) {
      loseNextFile = false;
      throw const ApiException('HTTP_502', '', status: 502);
    }
    return {'piece': list.last};
  }

  @override
  Future<dynamic> request(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    if (appOffline) throw const ApiException('NETWORK', 'hors ligne');
    if (method == 'GET' && path == '/me') {
      return {'id': 'tech-1', 'role': 'technicien', 'scoopId': 'scoop-1'};
    }
    if (method == 'GET' && path == '/dossiers') {
      return {
        'items': [for (final id in dossiers.keys) _view(id)]
      };
    }
    if (method == 'POST' && path == '/dossiers') {
      final id = 'dos-${++_seq}';
      final draft = body is Map && body['draft'] is Map
          ? Map<String, dynamic>.from(body['draft'] as Map)
          : <String, dynamic>{};
      dossiers[id] = {
        'id': id,
        'code': 'DO-$_seq',
        'status': 'brouillon',
        'draft': draft,
        ...draft,
      };
      pieces[id] = [];
      return _view(id);
    }
    if (path.startsWith('/dossiers/')) {
      final d = _dossier(path);
      final id = '${d['id']}';
      if (method == 'GET' && path.endsWith('/documents')) return pieces[id];
      if (method == 'GET') return _view(id);
      if (method == 'POST' && path.endsWith('/submit')) {
        submits++;
        if (!_editable(d)) throw _closed;
        final fault = submitFault;
        submitFault = null;
        if (fault == 'fail') {
          throw const ApiException('HTTP_503', '', status: 503);
        }
        d['status'] = 'soumis';
        if (fault == 'lose') {
          throw const ApiException('HTTP_502', '', status: 502);
        }
        return {..._view(id), 'producerId': null};
      }
    }
    return {'ok': true};
  }
}

Future<void> _boot(_Api api, AppDatabase db) async {
  Get.testMode = true;
  Get.reset();
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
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
  await session.setAppRole(AppRole.technician);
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

OutboxService get _outbox => Get.find<OutboxService>();

SessionService get _session => Get.find<SessionService>();

Future<void> _idle() async {
  for (var i = 0; i < 200 && _outbox.flushing.value; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// La file reprend tout ce qui reste (sans attendre les délais d'essai).
Future<void> _drain() async {
  await _idle();
  final db = Get.find<AppDatabase>();
  for (final e in await db.unfinishedOutbox()) {
    await db.markOutbox(e.id, status: 'pending', clearNextAttempt: true);
  }
  await _outbox.flush();
  await _idle();
}

/// Redémarrage : la file repart de la base, sans rien en mémoire.
Future<void> _restart(_Api api, AppDatabase db) async {
  _outbox.onClose();
  Get.delete<OutboxService>(force: true);
  Get.put(OutboxService(db: db, client: api), permanent: true);
}

var _photoSeq = 0;

Future<String> _photo(String name) async {
  final dir = await Directory.systemTemp.createTemp('cni-72b');
  return (File('${dir.path}/$name-${_photoSeq++}.jpg')
        ..writeAsBytesSync([1, 2, 3]))
      .path;
}

Future<Map<String, String>> _photos({bool four = false}) async => {
      'cniFrontPath': await _photo('recto'),
      'cniBackPath': await _photo('verso'),
      if (four) 'portraitPath': await _photo('portrait'),
      if (four) 'terrainPath': await _photo('terrain'),
    };

const _kinds = {
  'cniFrontPath': 'cni',
  'cniBackPath': 'cni',
  'portraitPath': 'photo',
  'terrainPath': 'terrain',
};

Future<String> _queued(String first, String last, Map<String, String> photos) {
  final p = _session.addProducer(
    first: first,
    last: last,
    village: 'Mboro',
    org: 'Coop',
    sex: 'Femme',
    age: 30,
    phone: '771110301',
    queueRemote: false,
  );
  return _outbox.enqueueProducerCreate({
    'firstName': first,
    'lastName': last,
    'village': 'Mboro',
    'phone': '771110301',
    'sex': 'F',
    'age': 30,
    'cni': '1999999999999',
    'clientCode': p.code,
    ...photos,
  });
}

/// Comme `NewProducerController` en ligne : dossier, photos une à une
/// (chacune notée dès que le serveur la confirme), puis soumission.
Future<String> _createOnline(
    String first, String last, Map<String, String> photos) async {
  final id = await _queued(first, last, photos);
  final api = Get.find<ProducersService>();
  _outbox.holdForScreen(id);
  try {
    await _outbox.noteSendAttempted(id);
    final remote = await api.create(
        firstName: first, lastName: last, village: 'Mboro', sex: 'F');
    final serverId = '${remote!['dossierId']}';
    await _outbox.notePostAttempted(id);
    await _outbox.rememberProducerDossier(id, serverId, extra: photos);
    var photoFailed = false;
    for (final e in photos.entries) {
      try {
        await api.uploadDossierDocument(serverId, e.value,
            kind: _kinds[e.key]!);
        await _outbox.noteProducerSideUploaded(id, e.key);
      } on ApiException {
        photoFailed = true;
      }
    }
    if (!photoFailed) {
      try {
        await api.submit(serverId);
        await _outbox
            .rememberProducerDossier(id, serverId, extra: {'submitted': true});
        await _outbox.markSent(id);
      } on ApiException catch (e) {
        if (!e.isRetryable) rethrow;
      }
    }
  } finally {
    _outbox.releaseFromScreen(id);
  }
  return id;
}

/// « Tout est envoyé » : rien en attente, aucune photo à reprendre.
Future<void> _allSent(AppDatabase db, String id) async {
  expect((await db.outboxByMutationId(id))?.status, 'sent');
  expect(await db.unfinishedOutbox(), isEmpty);
  await _outbox.refreshCounts();
  expect(_outbox.errorCount.value, 0);
  await _session.refreshPendingFromOutbox();
  expect(_session.pending.where((p) => p.photoIssue), isEmpty,
      reason: 'photo à reprendre');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late _Api api;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    api = _Api();
    await _boot(api, db);
  });
  tearDown(() => _close(db));

  group('cas A : soumission reçue, réponse perdue', () {
    test('Ndeye Diouf : soumis, 2 photos, rien ne repart', () async {
      api.submitFault = 'lose';
      final id = await _createOnline('Ndeye', 'Diouf', await _photos());
      expect(api.dossiers.values.single['status'], 'soumis');
      expect(api.files, 2);

      await _drain();

      expect(api.files, 2, reason: 'photos déjà reçues renvoyées');
      expect(api.pieces.values.single, hasLength(2));
      expect(api.submits, 1);
      await _allSent(db, id);
    });

    test('après redémarrage : même résultat', () async {
      api.submitFault = 'lose';
      final id = await _createOnline('Ndeye', 'Diouf', await _photos());
      await _restart(api, db);

      await _drain();

      expect(api.files, 2);
      expect(api.pieces.values.single, hasLength(2));
      await _allSent(db, id);
    });

    for (final status in ['error', 'dead']) {
      test(
          'ligne bloquée « Photo CNI refusée » par l’ancien build ($status) : '
          'se débloque seule', () async {
        api.submitFault = 'lose';
        final photos = await _photos();
        final id = await _createOnline('Aby', 'Seck', photos);
        await _idle();
        // L'ancien build : photos jamais notées, 409 compté « refusée ».
        final row = (await db.outboxByMutationId(id))!;
        final payload = jsonDecode(row.payloadJson) as Map<String, dynamic>
          ..remove('uploadedSides')
          ..['refusedSides'] = ['cniFrontPath', 'cniBackPath'];
        await db.updateOutboxPayload(row.id, jsonEncode(payload));
        await db.markOutbox(row.id,
            status: status,
            error:
                'attempt=5|PHOTO: Photo CNI refusée. Reprenez-la sur la fiche.',
            attempts: 5,
            nextAttemptAt: DateTime.now().add(const Duration(hours: 1)));

        await _outbox.flush();
        await _idle();

        expect(api.files, 2);
        await _allSent(db, id);
      });
    }

    test('409 « plus modifiable » sur une photo : relu, marqué envoyé',
        () async {
      api.failNextFile = true;
      final photos = await _photos();
      final id = await _createOnline('Mame', 'Gaye', photos);
      expect(api.pieces.values.single, hasLength(1));
      // Soumis entre-temps (autre appareil) : la photo prend un 409.
      api.closeBeforeNextFile = true;

      await _drain();

      expect(api.files, 3);
      await _allSent(db, id);
      expect(await db.recentRefusedOutbox(), isEmpty);
    });
  });

  group('cas B : soumission ratée, rien d’enregistré', () {
    test('Nafi Cisse : soumis avec 2 photos, pas 4', () async {
      api.submitFault = 'fail';
      final id = await _createOnline('Nafi', 'Cisse', await _photos());
      expect(api.dossiers.values.single['status'], 'brouillon');

      await _drain();

      expect(api.dossiers.values.single['status'], 'soumis');
      expect(api.pieces.values.single, hasLength(2));
      expect(api.submits, 2);
      await _allSent(db, id);
    });

    test('Yacine Thiam, 4 photos : 4 pièces, pas 8', () async {
      api.submitFault = 'fail';
      final id =
          await _createOnline('Yacine', 'Thiam', await _photos(four: true));

      await _drain();

      expect(api.pieces.values.single, hasLength(4));
      expect(api.pieces.values.single.map((p) => p['kind']),
          containsAll(['cni', 'photo', 'terrain']));
      await _allSent(db, id);
    });

    test('photo reçue mais réponse perdue à l’écran : pas renvoyée', () async {
      final photos = await _photos();
      api.loseNextFile = true;
      final id = await _createOnline('Coumba', 'Fall', photos);
      expect(api.pieces.values.single, hasLength(2));

      await _drain();

      expect(api.pieces.values.single, hasLength(2), reason: 'pièce en double');
      expect(api.files, 2);
      expect(api.dossiers.values.single['status'], 'soumis');
      await _allSent(db, id);
    });
  });

  test('photo vraiment illisible : « Reprendre la photo » reste proposé',
      () async {
    final photos = await _photos();
    api.badFile = photos['cniBackPath'];
    final id = await _createOnline('Fatou', 'Ba', photos);

    await _drain();

    final row = (await db.outboxByMutationId(id))!;
    expect(row.lastError, contains('PHOTO: Photo CNI refusée'));
    expect(api.dossiers.values.single['status'], 'brouillon');
    await _session.refreshPendingFromOutbox();
    expect(_session.pending.where((p) => p.photoIssue), hasLength(1));

    final again = await _photo('verso-bis');
    await _outbox.replaceProducerCreatePhoto(
      clientCode: '${jsonDecode(row.payloadJson)['clientCode']}',
      side: 'cniBackPath',
      path: again,
      mutationId: id,
    );
    await _drain();

    expect(api.pieces.values.single, hasLength(2));
    expect(api.dossiers.values.single['status'], 'soumis');
    await _allSent(db, id);
  });

  test('Khady Mbaye : créé hors ligne, soumission à réponse perdue', () async {
    Get.find<NetworkService>().online.value = false;
    final id = await _queued('Khady', 'Mbaye', await _photos());
    Get.find<NetworkService>().online.value = true;
    api.submitFault = 'lose';
    await _idle();

    await _drain();
    await _drain();

    expect(api.dossiers, hasLength(1));
    expect(api.pieces.values.single, hasLength(2));
    expect(api.dossiers.values.single['status'], 'soumis');
    expect(api.submits, 1);
    await _allSent(db, id);
  });

  group('autres envois de pièces', () {
    Future<void> asProducer() async {
      await _session.setAppRole(AppRole.producer);
      await _session.adoptProducerAccount('prod-awa');
      await _session.saveProducerUser(const AuthUser(
        id: 'prod-awa',
        email: 'awa@test',
        name: 'Awa Diop',
        role: 'producteur',
      ));
    }

    Future<String> submittedDossier() async {
      final created = await api.request('POST', '/dossiers', body: {
        'draft': {'firstName': 'Awa'}
      }) as Map;
      final id = '${created['id']}';
      api.dossiers[id]!['status'] = 'soumis';
      return id;
    }

    test('« Mon dossier » : 409 « plus modifiable » en file, pas un refus',
        () async {
      await asProducer();
      final id = await submittedDossier();
      Get.find<NetworkService>().online.value = false;
      await _outbox.enqueueOrReplace(
        clientMutationId: 'dossier-doc:$id:cni',
        entity: 'dossier_document',
        operation: 'upload',
        payload: {'dossierId': id, 'path': await _photo('cni'), 'kind': 'cni'},
      );
      Get.find<NetworkService>().online.value = true;
      await _idle();

      await _drain();

      expect(
          (await db.outboxByMutationId('dossier-doc:$id:cni'))?.status, 'sent');
      expect(await db.unfinishedOutbox(), isEmpty);
      expect(await db.recentRefusedOutbox(), isEmpty);
    });

    test('pièce du dossier technicien : 409 « plus modifiable », pas un refus',
        () async {
      final id = await submittedDossier();
      Get.find<NetworkService>().online.value = false;
      await _outbox.enqueueOrReplace(
        clientMutationId: 'tech-doc:$id:1',
        entity: 'http',
        operation: 'post',
        payload: {
          'method': 'POST',
          'path': '/dossiers/$id/files',
          'filePath': await _photo('piece'),
          'fields': {'kind': 'cni'},
        },
      );
      Get.find<NetworkService>().online.value = true;
      await _idle();

      await _drain();

      expect(await db.unfinishedOutbox(), isEmpty);
      expect(await db.recentRefusedOutbox(), isEmpty);
    });

    test('photo refusée à l’envoi direct : ne repart pas par la file',
        () async {
      await asProducer();
      final id = await submittedDossier();
      const mutation = 'dossier-doc:x:cni';
      await _outbox.enqueueOrReplace(
        clientMutationId: mutation,
        entity: 'dossier_document',
        operation: 'upload',
        payload: {'dossierId': id, 'path': await _photo('cni'), 'kind': 'cni'},
      );
      await _outbox.dropAfterDirectRefusal(mutation, _closed.userMessage);
      final before = api.files;

      await _drain();

      expect(api.files, before);
      expect(await db.unfinishedOutbox(), isEmpty);
    });
  });
}
