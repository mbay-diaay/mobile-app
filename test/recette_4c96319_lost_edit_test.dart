import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/tech/tech_field_pages.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/dossier_put.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/offline.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:mbay_diaay/app/widgets/buttons.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Numéro fictif (13 chiffres), jamais un vrai numéro de recette.
const _fakeCni = '1999999999999';

/// Serveur factice : les écritures s'additionnent comme sur l'API.
/// [gatePath] retient une écriture « en vol » jusqu'à [release].
class _Server extends ApiClient {
  _Server() : super(baseUrl: 'http://offline.test');

  final state = <String, Map<String, dynamic>>{};
  final dossier = <String, dynamic>{
    'id': 'dos-rama',
    'status': 'brouillon',
    'createdAt': '2026-12-01T10:00:00Z',
    'draft': <String, dynamic>{
      'firstName': 'Rama',
      'lastName': 'Sy',
      'age': 30,
      'phone': '771110001',
      'village': 'Mboro',
      'cni': _fakeCni,
    },
  };
  final writes = <String>[];
  int failWrites = 0;
  bool Function(Map<String, dynamic> body)? failWhen;
  String? gatePath;
  Completer<void>? _gate;
  Completer<void> _held = Completer<void>();
  Completer<void> reached = Completer<void>();

  void holdNextWrite(String path) {
    gatePath = path;
    _held = Completer<void>();
    _gate = _held;
    reached = Completer<void>();
  }

  void release() {
    if (!_held.isCompleted) _held.complete();
  }

  Map<String, dynamic> get draft =>
      Map<String, dynamic>.from(dossier['draft'] as Map);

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

  Map<String, dynamic> _public() {
    final copy = Map<String, dynamic>.from(dossier);
    final d = draft;
    final s = '${d['cni'] ?? ''}';
    if (s.length >= 4) d['cni'] = '*********${s.substring(s.length - 4)}';
    copy['draft'] = d;
    return copy;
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
    final map =
        body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{};
    if (method != 'GET') {
      if (path == gatePath && _gate != null) {
        final gate = _gate!;
        _gate = null;
        gatePath = null;
        reached.complete();
        await gate.future;
      }
      if (failWrites > 0) {
        failWrites--;
        throw const ApiException('HTTP_503', '', status: 503);
      }
      if (failWhen != null && failWhen!(map)) {
        failWhen = null;
        throw const ApiException('HTTP_503', '', status: 503);
      }
      writes.add('$method $path');
    }
    if (method == 'GET' && path == '/me') {
      return {
        'id': 'tech-1',
        'name': 'Issa Technicien',
        'role': 'technicien',
        'scoopId': 'scoop-1',
      };
    }
    if (method == 'GET' && path.endsWith('/documents')) {
      return {'items': <Map<String, dynamic>>[]};
    }
    if (method == 'GET' && path == '/dossiers/dos-rama') return _public();
    if (method == 'GET' && path == '/dossiers') {
      return {
        'items': [_public()]
      };
    }
    if (method == 'PUT' && path == '/dossiers/dos-rama') {
      final next = {
        ...draft,
        ...Map<String, dynamic>.from(map['draft'] as Map? ?? const {}),
      };
      if (!isCompleteCni(next['cni'])) next['cni'] = draft['cni'];
      dossier['draft'] = next;
      return _public();
    }
    if (method == 'PATCH') {
      state[path] = {...?state[path], ...map};
      return {'ok': true};
    }
    return {'ok': true};
  }
}

Future<void> _boot(_Server api, AppDatabase db) async {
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

Future<void> _idle() async {
  final outbox = Get.find<OutboxService>();
  for (var i = 0; i < 200 && outbox.flushing.value; i++) {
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
  await Get.find<OutboxService>().flush();
  await _idle();
}

Future<void> _goOnline() async {
  Get.find<NetworkService>().online.value = true;
  await Future<void>.delayed(Duration.zero);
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

const _plot = Plot(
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

/// Une entité modifiable, enregistrée comme le fait son écran.
class _Spec {
  const _Spec({
    required this.name,
    required this.mutationId,
    required this.writePath,
    required this.setup,
    required this.save,
    required this.earlier,
    required this.a,
    required this.b,
    required this.expectBoth,
  });

  final String name;
  final String mutationId;
  final String writePath;
  final Future<void> Function() setup;
  final Future<void> Function(Map<String, dynamic> change) save;

  /// Modification déjà envoyée avant la coupure (ligne d'origine « sent »).
  final Map<String, dynamic> earlier;

  /// A : gardée pendant la coupure. B : enregistrée au retour du serveur.
  /// B change aussi un champ de A : la valeur de B doit gagner.
  final Map<String, dynamic> a;
  final Map<String, dynamic> b;
  final void Function(_Server api) expectBoth;
}

OutboxService get _outbox => Get.find<OutboxService>();

/// Comme `_queueWrite` (fiche dossier technicien).
Future<void> _techDossierSave(Map<String, dynamic> change) async {
  const id = 'dossier-edit:dos-rama';
  await _outbox.enqueueOrReplace(
    clientMutationId: id,
    entity: 'http',
    operation: 'put',
    payload: {
      'method': 'PUT',
      'path': '/dossiers/dos-rama',
      'body': {
        'draft': {...change, '_cniUnknown': true},
        'firstName': 'Rama',
        'lastName': 'Sy',
      },
    },
  );
  if (appOffline) return;
  try {
    await _outbox.sendOpen(id, (open) async {
      await putDossierDraft(
          Get.find<ApiClient>(), 'dos-rama', draftFromPutBody(open['body']));
    });
  } on ApiException catch (e) {
    if (!e.isRetryable) rethrow;
  }
}

/// Comme `_DossierController.save` (« Mon dossier » du producteur).
Future<void> _myDossierSave(Map<String, dynamic> change) async {
  const id = 'dossier-update:dos-rama';
  await _outbox.enqueueOrReplace(
    clientMutationId: id,
    entity: 'dossier',
    operation: 'update',
    payload: {
      'dossierId': 'dos-rama',
      'draft': {...change, '_cniUnknown': true},
      'firstName': 'Rama',
      'lastName': 'Sy',
    },
  );
  if (appOffline || await _outbox.mutationHeldForAccount(id)) return;
  try {
    await _outbox.sendOpen(id, (open) async {
      await putDossierDraft(Get.find<ApiClient>(), 'dos-rama',
          Map<String, dynamic>.from(open['draft'] as Map));
    });
  } on ApiException catch (e) {
    if (!e.isRetryable) rethrow;
  }
}

/// Comme `EditProfileView._save` (profil).
Future<void> _profileSave(Map<String, dynamic> change) async {
  const id = 'profile-patch';
  await _outbox.enqueueOrReplace(
    clientMutationId: id,
    entity: 'http',
    operation: 'patch',
    payload: {'method': 'PATCH', 'path': '/me', 'body': change},
  );
  if (appOffline) return;
  try {
    await _outbox.sendOpen(id, (open) async {
      await Get.find<ApiClient>()
          .patch('/me', body: Map<String, dynamic>.from(open['body'] as Map));
    });
  } on ApiException catch (e) {
    if (!e.isRetryable) rethrow;
  }
}

/// Le vrai chemin de la fiche producteur (`saveProducerEdit`).
Future<void> _producerSave(Map<String, dynamic> change) async {
  final session = Get.find<SessionService>();
  final cur = session.producers.first;
  final parts = cur.name.split(' ');
  final first = parts.first;
  final last = parts.skip(1).join(' ');
  await session.saveProducerEdit(
    cur,
    first: first,
    last: change['lastName'] as String? ?? last,
    village: change['village'] as String? ?? cur.village,
    org: cur.org,
    sex: cur.sex,
    age: change['age'] as int? ?? cur.age,
    phone: '77 111 00 01',
    original: {
      'firstName': first,
      'lastName': last,
      'village': cur.village,
      'phone': '77 111 00 01',
      'sex': 'F',
      'age': cur.age,
      'orgId': '',
      'cni': '',
      'birthDate': '',
    },
  );
}

/// Le vrai chemin de la parcelle (`updatePlot`).
Future<void> _plotSave(Map<String, dynamic> change) async {
  final session = Get.find<SessionService>();
  final owner = session.producers.first;
  final cur = session.plots[owner.code]!.first;
  await session.updatePlot(
    owner,
    cur,
    name: change['name'] as String? ?? cur.title,
    areaHa: (change['areaHa'] as num?)?.toDouble() ?? cur.areaHa,
  );
}

Future<void> _asProducer() async {
  final session = Get.find<SessionService>();
  await session.setAppRole(AppRole.producer);
  await session.adoptProducerAccount('prod-rama');
  await session.saveProducerUser(const AuthUser(
    id: 'prod-rama',
    email: 'rama@test',
    name: 'Rama Sy',
    role: 'producteur',
  ));
}

Future<void> _withOwner() async {
  final session = Get.find<SessionService>();
  session.producers.assignAll([_owner]);
  session.plots[_owner.code] = [_plot];
}

void _expectDossier(_Server api) {
  final d = api.draft;
  expect(d['phone'], '771110009', reason: 'A (téléphone) perdue');
  expect(d['village'], 'Thies', reason: 'B (village) perdue');
  expect(d['age'], 48, reason: 'B doit gagner sur A pour l’âge');
  expect(d['cni'], _fakeCni, reason: 'CNI du serveur gardée');
}

final _specs = <_Spec>[
  _Spec(
    name: 'dossier technicien',
    mutationId: 'dossier-edit:dos-rama',
    writePath: '/dossiers/dos-rama',
    setup: () async {},
    save: _techDossierSave,
    earlier: {'age': 31},
    a: {'age': 47, 'phone': '771110009'},
    b: {'age': 48, 'village': 'Thies'},
    expectBoth: _expectDossier,
  ),
  const _Spec(
    name: '« Mon dossier » producteur',
    mutationId: 'dossier-update:dos-rama',
    writePath: '/dossiers/dos-rama',
    setup: _asProducer,
    save: _myDossierSave,
    earlier: {'age': 31},
    a: {'age': 47, 'phone': '771110009'},
    b: {'age': 48, 'village': 'Thies'},
    expectBoth: _expectDossier,
  ),
  _Spec(
    name: 'fiche producteur',
    mutationId: 'producer-update:PR-1',
    writePath: '/producers/rid-1',
    setup: _withOwner,
    save: _producerSave,
    earlier: {'age': 31},
    a: {'age': 47, 'lastName': 'Diop Ndiaye'},
    b: {'age': 48, 'village': 'Thies'},
    expectBoth: (api) {
      final s = api.state['/producers/rid-1']!;
      expect(s['lastName'], 'Diop Ndiaye', reason: 'A (nom) perdue');
      expect(s['village'], 'Thies', reason: 'B (village) perdue');
      expect(s['age'], 48, reason: 'B doit gagner sur A pour l’âge');
    },
  ),
  _Spec(
    name: 'parcelle',
    mutationId: 'plot-update:PA-1',
    writePath: '/producers/rid-1/plots/plot-r1',
    setup: _withOwner,
    save: _plotSave,
    earlier: {'name': 'Est'},
    a: {'name': 'Sud', 'areaHa': 0.45},
    b: {'areaHa': 0.55},
    expectBoth: (api) {
      final s = api.state['/producers/rid-1/plots/plot-r1']!;
      expect(s['name'], 'Sud', reason: 'A (nom) perdue');
      expect(s['areaHa'], 0.55, reason: 'B doit gagner sur A pour la surface');
    },
  ),
  _Spec(
    name: 'profil',
    mutationId: 'profile-patch',
    writePath: '/me',
    setup: () async {},
    save: _profileSave,
    earlier: {'age': 31},
    a: {'age': 47, 'sex': 'H'},
    b: {'age': 48, 'phone': '+221770003344'},
    expectBoth: (api) {
      final s = api.state['/me']!;
      expect(s['sex'], 'H', reason: 'A (sexe) perdue');
      expect(s['phone'], '+221770003344', reason: 'B (téléphone) perdue');
      expect(s['age'], 48, reason: 'B doit gagner sur A pour l’âge');
    },
  ),
];

/// Une modification déjà envoyée, puis A gardée pendant une coupure.
Future<void> _earlierSentThenAKept(_Spec spec, AppDatabase db) async {
  await spec.save(spec.earlier);
  await _idle();
  final base = await db.outboxByMutationId(spec.mutationId);
  expect(base?.status, 'sent', reason: 'la première modification est partie');
  Get.find<NetworkService>().online.value = false;
  await spec.save(spec.a);
  expect(await db.openOutboxFor(spec.mutationId), hasLength(1));
}

Future<void> _expectNothingLeft(_Spec spec, AppDatabase db) async {
  expect(await db.openOutboxFor(spec.mutationId), isEmpty,
      reason: 'plus rien en attente pour ${spec.name}');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final spec in _specs) {
    group('${spec.name} : A gardée, B enregistrée au retour du serveur', () {
      late AppDatabase db;
      late _Server api;

      setUp(() async {
        db = AppDatabase(NativeDatabase.memory());
        api = _Server();
        await _boot(api, db);
        await spec.setup();
      });
      tearDown(() => _close(db));

      test('(a) réseau revenu, A encore en attente dans la file', () async {
        await _earlierSentThenAKept(spec, db);
        // A attend son prochain essai : la file ne l'a pas encore envoyée.
        for (final e in await db.openOutboxFor(spec.mutationId)) {
          await db.markOutbox(e.id,
              status: 'pending',
              nextAttemptAt: DateTime.now().add(const Duration(hours: 1)));
        }
        await _goOnline();
        await _idle();

        await spec.save(spec.b);

        spec.expectBoth(api);
        await _expectNothingLeft(spec, db);
      });

      test('(b) B enregistrée pendant que la file envoie A', () async {
        await _earlierSentThenAKept(spec, db);
        api.holdNextWrite(spec.writePath);
        await _goOnline();
        await api.reached.future.timeout(const Duration(seconds: 2));
        final before = api.writes.length;

        final saving = spec.save(spec.b);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(api.writes.length, before,
            reason: 'B attend la fin de l’envoi de A');
        final open = await db.openOutboxFor(spec.mutationId);
        expect(open, hasLength(1));
        final queued = jsonEncode(jsonDecode(open.single.payloadJson));
        for (final v in [...spec.a.values, ...spec.b.values]) {
          if (spec.b.values.contains(v) ||
              !spec.b.keys.any((k) => spec.a[k] == v)) {
            expect(queued, contains('$v'),
                reason: 'la ligne en attente contient A + B');
          }
        }

        api.release();
        await saving;
        await _drain();

        spec.expectBoth(api);
        await _expectNothingLeft(spec, db);
      });

      test('(c) juste après une erreur serveur sur l’envoi direct de A',
          () async {
        await spec.save(spec.earlier);
        await _idle();
        api.failWrites = 1;
        await spec.save(spec.a);
        expect(await db.openOutboxFor(spec.mutationId), hasLength(1));

        await spec.save(spec.b);

        spec.expectBoth(api);
        await _expectNothingLeft(spec, db);
      });

      test('(c) juste après une erreur serveur de la file sur A', () async {
        await _earlierSentThenAKept(spec, db);
        api.failWrites = 1;
        await _goOnline();
        await _idle();
        final open = await db.openOutboxFor(spec.mutationId);
        expect(open, hasLength(1));
        expect(open.single.nextAttemptAt, isNotNull,
            reason: 'A attend son prochain essai');

        await spec.save(spec.b);

        spec.expectBoth(api);
        await _expectNothingLeft(spec, db);
      });
    });
  }

  group('dossier technicien : cas limites', () {
    late AppDatabase db;
    late _Server api;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      api = _Server();
      await _boot(api, db);
    });
    tearDown(() => _close(db));

    test('B échoue après l’envoi de A : A + B restent en file, puis partent',
        () async {
      final spec = _specs.first;
      await _earlierSentThenAKept(spec, db);
      api.holdNextWrite(spec.writePath);
      api.failWhen =
          (body) => '${(body['draft'] as Map?)?['village'] ?? ''}' == 'Thies';
      await _goOnline();
      await api.reached.future.timeout(const Duration(seconds: 2));
      final saving = spec.save(spec.b);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      api.release();
      await saving;
      await _idle();

      final open = await db.openOutboxFor(spec.mutationId);
      expect(open, hasLength(1), reason: 'A + B gardées après l’échec de B');
      final draft = draftFromPutBody(
          (jsonDecode(open.single.payloadJson) as Map)['body']);
      expect(draft['phone'], '771110009');
      expect(draft['village'], 'Thies');

      await _drain();
      _expectDossier(api);
      await _expectNothingLeft(spec, db);
    });

    test('anciennes lignes en double (build précédent) : regroupées en une',
        () async {
      final spec = _specs.first;
      await spec.save(spec.earlier);
      Get.find<NetworkService>().online.value = false;
      for (final (i, change) in [
        {'phone': '771110009'},
        {'age': 47},
      ].indexed) {
        await db.enqueueOutbox(
          clientMutationId: '${spec.mutationId}-170000000000$i',
          entity: 'http',
          operation: 'put',
          payloadJson: jsonEncode({
            'method': 'PUT',
            'path': '/dossiers/dos-rama',
            'body': {
              'draft': {...change, '_cniUnknown': true}
            },
          }),
        );
      }
      expect(await db.openOutboxFor(spec.mutationId), hasLength(2));

      await spec.save(spec.b);
      final open = await db.openOutboxFor(spec.mutationId);
      expect(open, hasLength(1));
      final draft = draftFromPutBody(
          (jsonDecode(open.single.payloadJson) as Map)['body']);
      expect(draft['phone'], '771110009');
      expect(draft['village'], 'Thies');
      expect(draft['age'], 48);

      await _goOnline();
      await _drain();
      _expectDossier(api);
    });

    test('un autre dossier ou une autre entrée ne sont pas regroupés', () {
      expect(outboxBaseId('dossier-edit:dos-rama-1700000000000'),
          'dossier-edit:dos-rama');
      expect(outboxBaseId('9b2f6c1e-1d2a-4c3b-9a8e-123456789012'),
          '9b2f6c1e-1d2a-4c3b-9a8e-123456789012');
      expect(
          outboxBaseId('producer-update:PR-0002'), 'producer-update:PR-0002');
    });
  });

  testWidgets(
      'écran dossier technicien : A en attente, B par la feuille, les deux sur le serveur',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _Server();
    await _boot(api, db);
    final spec = _specs.first;
    await tester.runAsync(() async {
      await _earlierSentThenAKept(spec, db);
      for (final e in await db.openOutboxFor(spec.mutationId)) {
        await db.markOutbox(e.id,
            status: 'pending',
            nextAttemptAt: DateTime.now().add(const Duration(hours: 1)));
      }
    });
    Get.find<NetworkService>().online.value = true;

    await tester.pumpWidget(GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      home: const TechDossierDetailPage(id: 'dos-rama'),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('Modifier'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Ordre des champs : prénom, nom, téléphone, village, CNI, âge.
    await tester.enterText(find.byType(TextField).at(3), 'Thies');
    await tester.pump();
    final cta = find.byType(SwipeCta);
    await tester.ensureVisible(cta.last);
    await tester.pump(const Duration(milliseconds: 300));
    final box = tester.getRect(cta.last);
    await tester.dragFrom(
        Offset(box.left + 30, box.center.dy), Offset(box.width - 40, 0));
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }

    final d = api.draft;
    expect(d['phone'], '771110009', reason: 'A gardée pendant la coupure');
    expect(d['village'], 'Thies');
    expect(d['age'], 47);
    expect(await tester.runAsync(() => db.openOutboxFor(spec.mutationId)),
        isEmpty);

    Get.closeAllSnackbars();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    Get.find<OutboxService>().onClose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
