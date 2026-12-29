import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/partial_patch.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  final patches = <Map<String, dynamic>>[];
  final paths = <String>[];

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
  Future<dynamic> request(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    if (method == 'PATCH') {
      paths.add(path);
      patches.add(
          body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{});
      return {'ok': true};
    }
    if (method == 'GET' && path == '/me') {
      return {
        'id': 'tech-1',
        'name': 'Fatou Sarr',
        'role': 'technicien',
        'scoopId': 'scoop-1',
      };
    }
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

const _owner = Producer(
  initials: 'AD',
  name: 'Awa Diop',
  village: 'Mboro',
  age: 30,
  tint: AppColors.lime,
  code: 'PR-1',
  phone: '+221 77 111 00 01',
  sex: 'Femme',
  remoteId: 'rid-1',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fiche producteur : seul l’âge modifié part, pas le village', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    session.producers.assignAll([_owner]);

    await session.saveProducerEdit(
      _owner,
      first: 'Awa',
      last: 'Diop',
      village: 'Mboro',
      org: _owner.org,
      sex: 'Femme',
      age: 31,
      phone: '77 111 00 01',
      original: {
        'firstName': 'Awa',
        'lastName': 'Diop',
        'village': 'Mboro',
        'phone': '77 111 00 01',
        'sex': 'F',
        'age': 30,
        'orgId': '',
        'cni': '',
        'birthDate': '',
      },
    );

    expect(api.paths, ['/producers/rid-1']);
    expect(api.patches.single.keys.toSet(), {'age'});
    expect(api.patches.single['age'], 31);
    expect(api.patches.single.containsKey('village'), isFalse);
    expect(api.patches.single.containsKey('firstName'), isFalse);
    expect(api.patches.single.containsKey('phone'), isFalse);
  });

  test('fiche producteur : téléphone masqué et CNI incomplète jamais renvoyés',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    const masked = Producer(
      initials: 'AD',
      name: 'Awa Diop',
      village: 'Mboro',
      age: 30,
      tint: AppColors.lime,
      code: 'PR-1',
      phone: '77 •• •• 01',
      sex: 'Femme',
      remoteId: 'rid-1',
    );
    session.producers.assignAll([masked]);

    await session.saveProducerEdit(
      masked,
      first: 'Awa',
      last: 'Diop',
      village: 'Mboro',
      org: masked.org,
      sex: 'Femme',
      age: 32,
      phone: '77 •• •• 01',
      cni: '*********0000',
      original: {
        'firstName': 'Awa',
        'lastName': 'Diop',
        'village': 'Mboro',
        'phone': '77 •• •• 01',
        'sex': 'F',
        'age': 30,
        'cni': '*********0000',
      },
    );

    expect(api.patches.single.keys.toSet(), {'age'});
    expect(api.patches.single.containsKey('phone'), isFalse);
    expect(api.patches.single.containsKey('cni'), isFalse);

    final patch = buildProducerEditPatch(
      original: {
        'firstName': 'Awa',
        'village': 'Mboro',
        'phone': '77 •• •• 01',
        'cni': '',
        'age': 30,
      },
      typed: {
        'firstName': 'Awa',
        'village': 'Mboro',
        'phone': '77 •• •• 01',
        'cni': '12',
        'age': 30,
      },
    );
    expect(patch.containsKey('phone'), isFalse);
    expect(patch.containsKey('cni'), isFalse);
  });

  test('parcelle : le PATCH n’envoie que le nom si la surface n’a pas changé',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    session.producers.assignAll([_owner]);
    const plot = Plot(
      'PA-1',
      '0,40 ha',
      'Cultures à déclarer',
      'Enregistrée',
      AppColors.lime,
      AppColors.forest,
      remoteId: 'plot-r1',
      clientId: 'PA-1',
      areaHa: 0.4,
      label: 'Nord',
    );
    session.plots[_owner.code] = [plot];

    await session.updatePlot(_owner, plot, name: 'Sud', areaHa: 0.4);

    expect(api.paths, ['/producers/rid-1/plots/plot-r1']);
    expect(api.patches.single.keys.toSet(), {'name'});
    expect(api.patches.single['name'], 'Sud');
    expect(api.patches.single.containsKey('areaHa'), isFalse);

    api.patches.clear();
    api.paths.clear();
    const renamed = Plot(
      'PA-1',
      '0,40 ha',
      'Cultures à déclarer',
      'Enregistrée',
      AppColors.lime,
      AppColors.forest,
      remoteId: 'plot-r1',
      clientId: 'PA-1',
      areaHa: 0.4,
      label: 'Sud',
    );
    session.plots[_owner.code] = [renamed];
    await session.updatePlot(_owner, renamed, name: 'Sud', areaHa: 0.55);
    expect(api.patches.single.keys.toSet(), {'areaHa'});
    expect(api.patches.single['areaHa'], 0.55);
    expect(api.patches.single.containsKey('name'), isFalse);
  });

  test('profil : PATCH /me n’envoie que les champs modifiés', () {
    final onlyAge = buildProfilePatch(
      name0: 'Fatou Sarr',
      name: 'Fatou Sarr',
      phone0: '77 111 00 01',
      phone: '77 111 00 01',
      sex0: 'F',
      sex: 'F',
      age0: 30,
      age: 31,
    );
    expect(onlyAge.keys.toSet(), {'age'});
    expect(onlyAge['age'], 31);
    expect(onlyAge.containsKey('name'), isFalse);
    expect(onlyAge.containsKey('phone'), isFalse);
    expect(onlyAge.containsKey('sex'), isFalse);

    final onlyName = buildProfilePatch(
      name0: 'Fatou Sarr',
      name: 'Fatou Ndiaye',
      phone0: '77 111 00 01',
      phone: '77 111 00 01',
      sex0: 'F',
      sex: 'F',
      age0: 30,
      age: 30,
    );
    expect(onlyName.keys.toSet(), {'name'});
    expect(onlyName['name'], 'Fatou Ndiaye');

    final maskedPhone = buildProfilePatch(
      name0: 'Fatou Sarr',
      name: 'Fatou Sarr',
      phone0: '77 •• •• 01',
      phone: '77 •• •• 01',
      sex0: 'F',
      sex: 'F',
      age0: 30,
      age: 30,
    );
    expect(maskedPhone, isEmpty);
  });

  test('parcelle : le mobile envoie name et/ou areaHa selon le changement', () {
    expect(
      buildPlotEditPatch(name0: 'Nord', area0: 0.4, name: 'Sud', areaHa: 0.4)
          .keys
          .toSet(),
      {'name'},
    );
    expect(
      buildPlotEditPatch(name0: 'Nord', area0: 0.4, name: 'Nord', areaHa: 0.5)
          .keys
          .toSet(),
      {'areaHa'},
    );
  });
}
