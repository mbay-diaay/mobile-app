import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  final files = <String>[];
  final calls = <String>[];

  @override
  bool get hasRemoteJwt => true;

  @override
  bool get isLocalSession => false;

  @override
  String? get accessToken => 'jwt-test';

  @override
  Future<dynamic> putFile(String path, String filePath,
      {String field = 'file'}) async {
    files.add('PUT $path $filePath');
    return {'ok': true};
  }

  @override
  Future<dynamic> postFile(String path, String filePath,
      {String field = 'file', Map<String, String> fields = const {}}) async {
    files.add('POST $path $filePath ${fields['kind']}');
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
    calls.add('$method $path');
    return {'ok': true};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('photo d’opération et pièce de dossier restent en file puis partent',
      () async {
    Get.reset();
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = _FakeApi();
    Get.put(NetworkService(), permanent: true);
    Get.find<NetworkService>().online.value = false;
    final outbox = OutboxService(db: db, client: api);
    Get.put(outbox, permanent: true);

    final dir = await Directory.systemTemp.createTemp('mbay-tech-file');
    addTearDown(() => dir.delete(recursive: true));
    final photo = File('${dir.path}/op.jpg')..writeAsBytesSync([1, 2, 3]);
    final piece = File('${dir.path}/cni.jpg')..writeAsBytesSync([4, 5, 6]);

    await outbox.enqueueOrReplace(
      clientMutationId: 'op-photo:op-1:a',
      entity: 'http',
      operation: 'put',
      payload: {
        'method': 'PUT',
        'path': '/agronomy/operations/op-1/photos',
        'filePath': photo.path,
      },
    );
    await outbox.enqueueOrReplace(
      clientMutationId: 'tech-doc:dos-1:b',
      entity: 'http',
      operation: 'post',
      payload: {
        'method': 'POST',
        'path': '/dossiers/dos-1/files',
        'filePath': piece.path,
        'fields': {'kind': 'cni'},
      },
    );

    expect(await outbox.flush(), 0);
    expect(api.files, isEmpty);
    final kept = await db.outboxByMutationId('op-photo:op-1:a');
    expect(kept, isNotNull);
    expect(kept!.status, 'pending');
    expect(File(photo.path).existsSync(), isTrue);

    Get.find<NetworkService>().online.value = true;
    await outbox.flush();
    if (api.files.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await outbox.flush();
    }
    expect(api.files, [
      'PUT /agronomy/operations/op-1/photos ${photo.path}',
      'POST /dossiers/dos-1/files ${piece.path} cni',
    ]);
    expect((await db.outboxByMutationId('op-photo:op-1:a'))!.status, 'sent');
    expect((await db.outboxByMutationId('tech-doc:dos-1:b'))!.status, 'sent');
  });

  test('suppression de période et profil restent en file hors ligne', () async {
    Get.reset();
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = _FakeApi();
    Get.put(NetworkService(), permanent: true);
    Get.find<NetworkService>().simulatedOffline.value = true;
    Get.find<NetworkService>().online.value = false;
    final outbox = OutboxService(db: db, client: api);
    Get.put(outbox, permanent: true);

    await outbox.enqueueOrReplace(
      clientMutationId: 'me-campaign-del:camp-1',
      entity: 'me_campaign',
      operation: 'delete',
      payload: {'id': 'camp-1'},
    );
    await outbox.enqueueOrReplace(
      clientMutationId: 'profile-patch',
      entity: 'http',
      operation: 'patch',
      payload: {
        'method': 'PATCH',
        'path': '/me',
        'body': {'name': 'Awa Ndiaye'},
      },
    );

    expect(await outbox.flush(), 0);
    expect((await db.outboxByMutationId('me-campaign-del:camp-1'))!.status,
        'pending');
    expect((await db.outboxByMutationId('profile-patch'))!.status, 'pending');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((await db.outboxByMutationId('profile-patch'))!.status, 'pending');
  });

  test('correction de fiche et préférences restent en file puis partent',
      () async {
    Get.reset();
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final api = _FakeApi();
    Get.put(NetworkService(), permanent: true);
    Get.find<NetworkService>().simulatedOffline.value = true;
    Get.find<NetworkService>().online.value = false;
    final session = SessionService();
    await session.init();
    session.appRole.value = AppRole.producer;
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: AuthUser.producerRole,
    ));
    Get.put<SessionService>(session, permanent: true);
    final outbox = OutboxService(db: db, client: api);
    Get.put(outbox, permanent: true);

    await outbox.enqueueGeneric(
      entity: 'me_correction',
      operation: 'create',
      payload: {
        'changes': [
          {'field': 'Village', 'from': 'Mboro', 'to': 'Thiès'},
        ],
        'motif': 'Village mal saisi lors de la visite',
      },
      clientMutationId: 'me-correction:1',
    );
    await outbox.enqueueOrReplace(
      clientMutationId: 'profile-prefs',
      entity: 'http',
      operation: 'put',
      payload: {
        'method': 'PUT',
        'path': '/users/me/preferences',
        'body': {'locale': 'fr'},
      },
    );

    expect(await outbox.flush(), 0);
    expect((await db.outboxByMutationId('me-correction:1'))!.status, 'pending');
    expect((await db.outboxByMutationId('profile-prefs'))!.status, 'pending');

    Get.find<NetworkService>().simulatedOffline.value = false;
    Get.find<NetworkService>().online.value = true;
    await outbox.flush();
    if (api.calls.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await outbox.flush();
    }
    expect(api.calls, contains('POST /me/corrections'));
    expect(api.calls, contains('PUT /users/me/preferences'));
    expect((await db.outboxByMutationId('me-correction:1'))!.status, 'sent');
    expect((await db.outboxByMutationId('profile-prefs'))!.status, 'sent');
  });
}
