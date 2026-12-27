import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer/new_producer.dart';
import 'package:mbay_diaay/app/modules/producer_space/dossier_page.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/routes/app_routes.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/read_cache.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _lost = ApiException('HTTP_502', '', status: 502);
const _down = ApiException('HTTP_503', '', status: 503);
const _cni = '1999999999999';

/// Serveur factice : dossiers, parcelles, cultures et périodes.
class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://offline.test');

  String role = 'technicien';

  final dossiers = <String, Map<String, dynamic>>{};
  var dossierPosts = 0;
  var submits = 0;

  /// Création enregistrée, réponse perdue (502).
  bool loseNextDossier = false;

  /// Lectures de `GET /dossiers` refusées (503) juste après une réponse perdue.
  int listDownAfterLoss = 0;
  var _listDown = 0;

  final plots = <Map<String, dynamic>>[];
  final plotPosts = <Map<String, dynamic>>[];
  final deletedPlots = <String>[];
  bool loseNextPlot = false;
  bool failNextPlot = false;

  /// Retient le prochain `POST` de parcelle jusqu'à ce qu'on le relâche.
  Completer<void>? plotGate;
  final plotGateHit = Completer<void>();

  final crops = <Map<String, dynamic>>[];
  var cropPosts = 0;
  int? failCropPostNumber;

  final campaigns = <Map<String, dynamic>>[];
  var campaignPosts = 0;
  bool loseNextCampaign = false;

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

  @override
  Future<dynamic> postFile(String path, String filePath,
          {String field = 'file',
          Map<String, String> fields = const {}}) async =>
      {
        'piece': {'id': 'doc-${++_seq}'}
      };

  @override
  Future<dynamic> request(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    if (method == 'GET' && path == '/me') {
      return role == 'technicien'
          ? {'id': 'tech-1', 'role': 'technicien', 'scoopId': 'scoop-1'}
          : {
              'id': 'prod-A',
              'name': 'Penda Sarr',
              'role': 'producteur',
              'scoopId': 'scoop-1',
            };
    }
    if (method == 'GET' && path == '/organisations') {
      return {
        'items': [
          {'id': 'org-1', 'name': 'GIE Test', 'village': 'Mboro'}
        ]
      };
    }
    if (method == 'GET' && path == '/dossiers') {
      if (_listDown > 0) {
        _listDown--;
        throw _down;
      }
      return {'items': dossiers.values.toList()};
    }
    if (method == 'POST' && path == '/dossiers') {
      dossierPosts++;
      final id = 'dos-${++_seq}';
      final draft = Map<String, dynamic>.from(
          (body as Map)['draft'] as Map? ?? const <String, dynamic>{});
      dossiers[id] = {
        'id': id,
        'code': 'DO-$_seq',
        'status': 'brouillon',
        'draft': draft,
        ...draft,
      };
      if (loseNextDossier) {
        loseNextDossier = false;
        _listDown = listDownAfterLoss;
        throw _lost;
      }
      return dossiers[id];
    }
    if (path.startsWith('/dossiers/')) {
      final id = path.split('/')[2];
      final d = dossiers[id];
      if (d == null) throw const ApiException('NOT_FOUND', '', status: 404);
      if (method == 'POST' && path.endsWith('/submit')) {
        submits++;
        d['status'] = 'soumis';
        return {...d, 'producerId': null};
      }
      if (method == 'GET' && path.endsWith('/documents')) return [];
      return d;
    }
    if (method == 'GET' && path == '/plots') {
      return {'items': plots, 'total': plots.length};
    }
    if (method == 'POST' &&
        path.startsWith('/producers/') &&
        path.endsWith('/plots')) {
      if (failNextPlot) {
        failNextPlot = false;
        throw _down;
      }
      final gate = plotGate;
      if (gate != null) {
        if (!plotGateHit.isCompleted) plotGateHit.complete();
        await gate.future;
      }
      final saved = {
        'id': 'plot-srv-${++_seq}',
        'producerId': path.split('/')[2],
        ...Map<String, dynamic>.from(body as Map),
      };
      plotPosts.add(saved);
      plots.add(saved);
      if (loseNextPlot) {
        loseNextPlot = false;
        throw _lost;
      }
      return saved;
    }
    if (method == 'DELETE' && path.contains('/plots/')) {
      final id = path.split('/').last;
      deletedPlots.add(id);
      plots.removeWhere((p) => p['id'] == id);
      return {'ok': true};
    }
    if (method == 'POST' && path.endsWith('/crops')) {
      cropPosts++;
      if (failCropPostNumber == cropPosts) throw _down;
      final saved = {
        'id': 'crop-srv-${++_seq}',
        ...Map<String, dynamic>.from(body as Map),
      };
      crops.add(saved);
      return saved;
    }
    if (method == 'PATCH' && path.contains('/crops/')) return {'ok': true};
    if (method == 'GET' && path == '/me/campaigns') {
      return {'items': campaigns};
    }
    if (method == 'POST' && path == '/me/campaigns') {
      campaignPosts++;
      final saved = {
        'id': 'camp-srv-${++_seq}',
        ...Map<String, dynamic>.from(body as Map),
        'status': 'planifiée',
        'kind': 'personnelle',
      };
      campaigns.add(saved);
      if (loseNextCampaign) {
        loseNextCampaign = false;
        throw _lost;
      }
      return saved;
    }
    if (method == 'PATCH' && path.startsWith('/me/campaigns/')) {
      final id = path.split('/')[3];
      final c = campaigns.firstWhere((x) => x['id'] == id);
      c.addAll(Map<String, dynamic>.from(body as Map));
      return c;
    }
    if (method == 'GET' &&
        (path == '/me/summary' ||
            path == '/me/producer' ||
            path.startsWith('/me/'))) {
      return {'items': <Map<String, dynamic>>[]};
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
  if (api.role == 'technicien') {
    await session.setAppRole(AppRole.technician);
  } else {
    await session.setAppRole(AppRole.producer);
    await session.adoptProducerAccount('prod-A');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'p@test',
      name: 'Penda Sarr',
      role: 'producteur',
    ));
  }
  Get.find<NetworkService>().online.value = true;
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
  for (var round = 0; round < 3; round++) {
    await _idle();
    final db = Get.find<AppDatabase>();
    for (final e in await db.unfinishedOutbox()) {
      await db.markOutbox(e.id, status: 'pending', clearNextAttempt: true);
    }
    await _outbox.flush();
    await _idle();
  }
}

Future<Map<String, dynamic>> _raw(String clientMutationId) async {
  final row =
      await Get.find<AppDatabase>().outboxByMutationId(clientMutationId);
  return jsonDecode(row!.payloadJson) as Map<String, dynamic>;
}

const _owner = Producer(
  initials: 'KM',
  name: 'Khady Mbaye',
  village: 'Mboro',
  age: 40,
  tint: AppColors.lime,
  code: 'PR-0001',
  phone: '77 111 03 01',
  sex: 'Femme',
  remoteId: 'rid-1',
);

Plot _plot(String code, {String? remoteId}) => Plot(
      code,
      '0,42 ha',
      'Cultures à déclarer',
      'Surface déclarée',
      AppColors.amberSoft,
      AppColors.amberInk,
      clientId: 'cid-$code',
      areaHa: 0.42,
      remoteId: remoteId,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('B1. création technicien : réponse perdue, relecture impossible', () {
    testWidgets('un seul dossier, retrouvé puis soumis par la file',
        (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      final api = _Api();
      await _boot(api, db);
      await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('fr', 'SN'),
        home: const SizedBox(),
        getPages: [
          GetPage(name: Routes.success, page: () => const SizedBox()),
        ],
      ));
      final c = Get.put(NewProducerController());
      await tester.pump(const Duration(milliseconds: 200));
      c.orgs.assignAll([
        {'id': 'org-1', 'name': 'GIE Test', 'village': 'Mboro'}
      ]);
      c.first.text = 'Astou';
      c.last.text = 'Diop';
      c.sex.value = 0;
      c.age.text = '30';
      c.phone.text = '771110301';
      c.cni.text = _cni;
      c.org.value = 'GIE Test';
      c.village.value = 'Mboro';

      api.loseNextDossier = true;
      api.listDownAfterLoss = 1;
      await tester.runAsync(c.save);
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.dossierPosts, 1);

      await tester.runAsync(_drain);
      expect(api.dossiers, hasLength(1));
      expect(api.dossierPosts, 1);
      expect(api.dossiers.values.single['status'], 'soumis');
      expect(
        (await db.unfinishedOutbox()).where((e) => e.entity == 'producer'),
        isEmpty,
      );
      Get.delete<NewProducerController>();
      _outbox.onClose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  });

  test('B2. dossier producteur : réponse perdue, un seul dossier', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _Api()..role = 'producteur';
    await _boot(api, db);
    final c = Get.put(MyDossierController());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    c.scoopId = 'scoop-1';

    api.loseNextDossier = true;
    final msg = await c.save({
      'firstName': 'Penda',
      'lastName': 'Sarr',
      'village': 'Mboro',
      'phone': '771110302',
    });
    expect(msg, 'offline.kept'.tr);
    expect(api.dossierPosts, 1);

    await _drain();
    expect(api.dossiers, hasLength(1));
    expect(api.dossierPosts, 1);
    expect(
      (await db.unfinishedOutbox()).where((e) => e.entity == 'dossier'),
      isEmpty,
    );
    Get.delete<MyDossierController>();
  });

  group('I1. envois directs sous le verrou de l\'entrée', () {
    test('parcelle : la file attend l\'envoi de l\'écran, une seule parcelle',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      final api = _Api();
      await _boot(api, db);
      _session.producers.assignAll([_owner]);
      final plot = _plot('PA-0101');
      await _session.addPlot(_owner, plot, 0.42);

      api.plotGate = Completer<void>();
      final sending = _session.sendPlot(_owner, plot);
      await api.plotGateHit.future;
      // La file passe pendant que l'écran attend la réponse.
      final db0 = Get.find<AppDatabase>();
      for (final e in await db0.unfinishedOutbox()) {
        await db0.markOutbox(e.id, status: 'pending', clearNextAttempt: true);
      }
      final flushing = _outbox.flush();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      api.plotGate!.complete();
      final id = await sending;
      await flushing;
      await _drain();

      expect(id, isNotNull);
      expect(api.plotPosts, hasLength(1));
      expect(
        (await db.unfinishedOutbox()).where((e) => e.entity == 'plot'),
        isEmpty,
      );
    });
  });

  group('I4. parcelle supprimée avant d\'avoir son id serveur', () {
    test('création reçue (réponse perdue) : supprimée aussi sur le serveur',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      final api = _Api();
      await _boot(api, db);
      _session.producers.assignAll([_owner]);
      final plot = _plot('PA-0102');
      await _session.addPlot(_owner, plot, 0.42);

      api.loseNextPlot = true;
      expect(await _session.sendPlot(_owner, plot), isNull);
      expect(api.plots, hasLength(1));

      final local = _session.plotsOf(_owner).single;
      expect(local.remoteId, isNull);
      await _session.deletePlot(_owner, local);
      await _drain();

      expect(api.plotPosts, hasLength(1));
      expect(api.deletedPlots, ['plot-srv-1']);
      expect(api.plots, isEmpty);
      expect(_session.plotsOf(_owner), isEmpty);
      expect(
        (await db.unfinishedOutbox()).where((e) => e.entity == 'plot'),
        isEmpty,
      );
    });

    test('création jamais arrivée : ni recréée, ni supprimée', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      final api = _Api();
      await _boot(api, db);
      _session.producers.assignAll([_owner]);
      final plot = _plot('PA-0103');
      await _session.addPlot(_owner, plot, 0.42);

      api.failNextPlot = true;
      expect(await _session.sendPlot(_owner, plot), isNull);
      expect(api.plots, isEmpty);

      await _session.deletePlot(_owner, _session.plotsOf(_owner).single);
      await _drain();

      expect(api.plotPosts, isEmpty);
      expect(api.deletedPlots, isEmpty);
      expect(
        (await db.unfinishedOutbox()).where((e) => e.entity == 'plot'),
        isEmpty,
      );
    });
  });

  group('I11. contenu modifié d\'une création en file', () {
    test('updatePayload garde « POST tenté » et la liste d\'avant', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      final api = _Api()..role = 'producteur';
      await _boot(api, db);
      await _outbox.enqueueGeneric(
        entity: 'me_campaign',
        operation: 'create',
        payload: {
          'localId': 'local:c1',
          'body': {'name': 'A'}
        },
        clientMutationId: 'local:c1',
      );
      await _outbox.noteSendAttempted('local:c1');
      await _outbox.notePostAttempted('local:c1');
      await _outbox.updatePayload('local:c1', {
        'localId': 'local:c1',
        'body': {'name': 'B'}
      });
      final raw = await _raw('local:c1');
      expect(raw['_postAttempted'], isTrue);
      expect(raw['_knownBeforeIds'], isA<List>());
      expect((raw['body'] as Map)['name'], 'B');
    });

    test('période renommée après une réponse perdue : une seule, renommée',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      final api = _Api()..role = 'producteur';
      await _boot(api, db);
      final space = ProducerSpace();
      Get.put(space);

      api.loseNextCampaign = true;
      final c = await space.addCampaign(
        name: 'Hivernage',
        startDate: '2027-06-01',
        endDate: '2027-10-31',
        startNow: false,
      );
      expect(api.campaigns, hasLength(1));
      expect(c.id, startsWith('local:'));

      final renamed = Campaign.fromJson({
        'id': c.id,
        'name': 'Hivernage 2027',
        'startDate': c.startDate,
        'endDate': c.endDate,
        'status': c.status,
        'kind': 'personnelle',
      });
      await space.updateLocalCampaignOutbox(renamed);
      await _drain();

      expect(api.campaignPosts, 1);
      expect(api.campaigns, hasLength(1));
      expect(api.campaigns.single['name'], 'Hivernage 2027');
      expect(await db.unfinishedOutbox(), isEmpty);
    });
  });

  test(
      'I2. cultures : après une coupure, la reprise ne recrée pas les déjà créées',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _Api();
    await _boot(api, db);
    _session.producers.assignAll([_owner]);
    final plot = _plot('PA-0104', remoteId: 'plot-r4');
    _session.plots[_owner.code] = [plot];

    Crop crop(String name, int share) => Crop(name.substring(0, 2), name, '',
        AppColors.lime, AppColors.forest, AppColors.forest, share);
    await _session.declareCrops(_owner, 'PA-0104', {
      0: [crop('Oignon', 60), crop('Tomate', 40)],
    });
    api.failCropPostNumber = 2;
    await _session.sendCrops(_owner, 'PA-0104');
    expect(api.crops, hasLength(1));

    await _drain();
    expect(api.crops, hasLength(2));
    expect(api.cropPosts, 3);
    expect(
      _session.cropPlans['PA-0104']![0]!.every((c) => c.remoteId != null),
      isTrue,
    );
    expect(await db.unfinishedOutbox(), isEmpty);
  });

  group('I5. changement de compte : seules les saisies du compte qui part', () {
    Future<void> seed(AppDatabase db) async {
      Get.find<NetworkService>().online.value = false;
      await db.enqueueOutbox(
        clientMutationId: 'producer-create:tech',
        entity: 'producer',
        operation: 'create',
        payloadJson: jsonEncode({'firstName': 'Astou'}),
      );
      await db.enqueueOutbox(
        clientMutationId: 'me-expense:A',
        entity: 'me_expense',
        operation: 'create',
        payloadJson: jsonEncode({'label': 'Engrais'}),
        accountId: 'prod-A',
      );
      await db.enqueueOutbox(
        clientMutationId: 'me-sale:B',
        entity: 'me_sale',
        operation: 'create',
        payloadJson: jsonEncode({'label': 'Oignons'}),
        accountId: 'prod-B',
      );
    }

    Future<List<String>> left(AppDatabase db) async => [
          for (final e in await db.unfinishedOutbox()) e.clientMutationId
        ]..sort();

    test('déconnexion technicien : les saisies des producteurs restent',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      await _boot(_Api(), db);
      await seed(db);

      final unsent = await _session.unsentByOwner();
      expect(unsent.mine, 1);
      expect(unsent.others, 2);

      await _session.revoke();
      expect(await left(db), ['me-expense:A', 'me-sale:B']);
    });

    test('déconnexion producteur A : B et le technicien restent en file',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      await _boot(_Api()..role = 'producteur', db);
      await seed(db);
      await (await SharedPreferences.getInstance())
          .setString('account_email', 'tech@test');

      final unsent = await _session.unsentByOwner();
      expect(unsent.mine, 1);
      expect(unsent.others, 2);

      await _session.revoke();
      expect(await left(db), ['me-sale:B', 'producer-create:tech']);
      // Le technicien qui revient retrouve ses saisies sans confirmation ;
      // un autre technicien devra confirmer leur perte.
      final tech = await _session.technicianLeftovers();
      expect(tech.count, 1);
      expect(tech.email, 'tech@test');
    });
  });

  group('I6. fiche gardée hors ligne sans n° de CNI', () {
    const key = 'producer_record_cache_rid-1';
    String record() => jsonEncode({
          'values': {'firstName': 'Khady', 'phone': '771110301', 'cni': _cni},
          'pieces': <Object>[],
          'org': 'GIE Test',
        });

    test('un cache déjà écrit perd la CNI et garde le reste', () async {
      SharedPreferences.setMockInitialValues({key: record()});
      await ReadCache.scrubStoredDossierCni();
      final raw = (await SharedPreferences.getInstance()).getString(key)!;
      expect(raw, isNot(contains(_cni)));
      final values = (jsonDecode(raw) as Map)['values'] as Map;
      expect(values['phone'], '771110301');
      expect(values['firstName'], 'Khady');
    });

    test('révocation : les fiches gardées sont effacées', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      await _boot(_Api(), db);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, record());
      await _session.revoke();
      expect(prefs.getString(key), isNull);
    });
  });

  test(
      'I7. révocation : photos de CNI effacées, sauf celles d\'une saisie '
      'gardée', () async {
    final docs = await Directory.systemTemp.createTemp('docs');
    addTearDown(() => docs.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => docs.path);
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final dir = await Directory('${docs.path}/cni').create();
    final mine = File('${dir.path}/1_front.jpg')..writeAsStringSync('x');
    final kept = File('${dir.path}/2_cni.jpg')..writeAsStringSync('x');

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    await _boot(_Api(), db);
    Get.find<NetworkService>().online.value = false;
    await db.enqueueOutbox(
      clientMutationId: 'me-piece:cni',
      entity: 'me_piece',
      operation: 'upload',
      payloadJson: jsonEncode({'filePath': kept.path, 'kind': 'cni'}),
      accountId: 'prod-B',
    );

    await _session.revoke();
    expect(mine.existsSync(), isFalse);
    expect(kept.existsSync(), isTrue);
  });
}
