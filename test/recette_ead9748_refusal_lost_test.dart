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
import 'package:mbay_diaay/app/modules/producer/producer_detail.dart';
import 'package:mbay_diaay/app/modules/sync/sync.dart';
import 'package:mbay_diaay/app/modules/tech/tech_field_pages.dart';
import 'package:mbay_diaay/app/routes/app_routes.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/dossier_put.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/offline.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/quality_service.dart';
import 'package:mbay_diaay/app/services/read_cache.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Numéro fictif (13 chiffres), jamais un vrai numéro de recette.
const _fakeCni = '1999999999999';

/// Motif renvoyé par le serveur factice pour une valeur interdite.
const _refusal =
    ApiException('VALIDATION', 'Valeur non autorisée', status: 422);

/// Chemins des créations relues avant un renvoi.
const _createPaths = [
  '/commercial/prices',
  '/agronomy/operations',
  '/agronomy/campaigns',
  '/agronomy/plans',
];

/// Serveur factice : les écritures s'additionnent comme sur l'API.
/// Toute écriture contenant « Interdit » est refusée tant que [refuse] vaut vrai.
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
  final lists = {for (final p in _createPaths) p: <Map<String, dynamic>>[]};
  final writes = <String>[];
  final bodies = <String>[];
  final applied = <String>{};
  bool refuse = true;
  bool loseNextResponse = false;
  bool listDenied = false;
  var _ids = 0;
  String? gatePath;
  Completer<void>? _gate;
  Completer<void> reached = Completer<void>();

  /// Retient la prochaine écriture sur [path] jusqu'à [release].
  void holdNextWrite(String path) {
    gatePath = path;
    _gate = Completer<void>();
    reached = Completer<void>();
  }

  void release() => _gate?.complete();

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

  bool _keep(String path, Map<String, dynamic> row, Map<String, dynamic>? q) {
    String s(Object? v) => '${v ?? ''}'.toLowerCase();
    if (q == null) return true;
    for (final e in q.entries) {
      final want = s(e.value);
      final ok = switch (e.key) {
        'product' => s(row['product']).contains(want),
        'fromDate' => s(row['observedAt']).compareTo(want) >= 0,
        'toDate' => s(row['observedAt']).substring(0, 10).compareTo(want) <= 0,
        'planId' || 'kind' || 'producerId' => s(row[e.key]) == want,
        _ => true,
      };
      if (!ok) return false;
    }
    return true;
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
        gatePath = null;
        reached.complete();
        await gate.future;
        _gate = null;
      }
      if (refuse && jsonEncode(map).contains('Interdit')) throw _refusal;
      writes.add('$method $path');
      bodies.add(jsonEncode(map));
    }
    if (method == 'GET' && path == '/me') {
      return {
        'id': 'tech-1',
        'name': 'Issa Technicien',
        'role': 'technicien',
        'scoopId': 'scoop-1',
      };
    }
    if (method == 'GET' && path == '/producers/rid-1') {
      return {
        'id': 'rid-1',
        'firstName': 'Awa',
        'lastName': 'Diop',
        'village': 'Mboro',
        'age': 30,
        'sex': 'F',
        ...?state['/producers/rid-1'],
      };
    }
    if (method == 'GET' && path == '/plots') {
      return {
        'items': [
          {
            'id': 'plot-r1',
            'code': 'PA-1',
            'areaHa': state['/producers/rid-1/plots/plot-r1']?['areaHa'] ?? 0.4,
            'landmark': 'Nord',
          }
        ],
        'total': 1,
      };
    }
    if (lists.containsKey(path)) {
      final rows = lists[path]!;
      if (method == 'GET') {
        if (listDenied) {
          throw const ApiException('FORBIDDEN', '', status: 403);
        }
        final found = [
          for (final r in rows)
            if (_keep(path, r, query)) r
        ];
        return {'items': found, 'total': found.length};
      }
      final row = {...map, 'id': 'srv-${++_ids}'};
      rows.add(row);
      if (loseNextResponse) {
        loseNextResponse = false;
        throw const ApiException('HTTP_502', '', status: 502);
      }
      return row;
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
    if (method == 'DELETE' ||
        path.endsWith('/cancel') ||
        path.endsWith('/submit')) {
      final key = '$method $path';
      if (applied.contains(key)) {
        if (method == 'DELETE') {
          throw const ApiException(
              'OPERATION_NOT_FOUND', 'Opération introuvable',
              status: 404);
        }
        if (path.endsWith('/submit')) {
          throw const ApiException(
              'DOSSIER_NOT_EDITABLE', 'Ce dossier n’est plus modifiable',
              status: 409);
        }
        throw const ApiException(
            'PRICE_ALREADY_CANCELLED', 'Ce relevé est déjà annulé',
            status: 409);
      }
      applied.add(key);
      if (loseNextResponse) {
        loseNextResponse = false;
        throw const ApiException('HTTP_502', '', status: 502);
      }
      return {'ok': true};
    }
    if (method == 'PATCH' && applied.contains('DELETE $path')) {
      throw const ApiException('OPERATION_NOT_FOUND', 'Opération introuvable',
          status: 404);
    }
    if (method == 'PATCH') {
      state[path] = {...?state[path], ...map};
      return {'ok': true};
    }
    return {'ok': true};
  }
}

Future<void> _boot(_Server api, AppDatabase db,
    {Map<String, Object> prefs = const {}}) async {
  Get.testMode = true;
  Get.reset();
  SharedPreferences.setMockInitialValues(prefs);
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

void _offline() => Get.find<NetworkService>().online.value = false;

Future<void> _goOnline() async {
  Get.find<NetworkService>().online.value = true;
  await Future<void>.delayed(Duration.zero);
  await _idle();
}

/// L'écran affiche le motif ; un refus n'est pas une erreur du test.
Future<void> _saveRefused(Future<void> Function() save) async {
  try {
    await save();
  } on ApiException catch (e) {
    if (!OutboxService.isRefusal(e)) rethrow;
  }
}

/// Fiche ouverte par « Corriger » : propriétaire et onglet affichés.
class _OwnerPage extends GetView<ProducerDetailController> {
  const _OwnerPage();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Obx(() => Text(
            '${controller.p.value.name} · onglet ${controller.tab.value}')),
      );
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
  org: 'GIE Ndiaye',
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

OutboxService get _outbox => Get.find<OutboxService>();

SessionService get _session => Get.find<SessionService>();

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

/// Comme `EditProfileView._save` (cette saisie seule dans la file).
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
  final cur = _session.producers.first;
  final parts = cur.name.split(' ');
  final first = parts.first;
  final last = parts.skip(1).join(' ');
  await _session.saveProducerEdit(
    cur,
    first: change['first'] as String? ?? first,
    last: last,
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
  final owner = _session.producers.first;
  final cur = _session.plots[owner.code]!.first;
  await _session.updatePlot(
    owner,
    cur,
    name: change['name'] as String? ?? cur.title,
    areaHa: (change['areaHa'] as num?)?.toDouble() ?? cur.areaHa,
  );
}

Future<void> _asProducer() async {
  await _session.setAppRole(AppRole.producer);
  await _session.adoptProducerAccount('prod-rama');
  await _session.saveProducerUser(const AuthUser(
    id: 'prod-rama',
    email: 'rama@test',
    name: 'Rama Sy',
    role: 'producteur',
  ));
}

Future<void> _withOwner() async {
  _session.producers.assignAll([_owner]);
  _session.plots[_owner.code] = [_plot];
}

/// Une entité modifiable : [bad] est refusée par le serveur, [next] est valide.
class _Spec {
  const _Spec({
    required this.name,
    required this.setup,
    required this.save,
    required this.bad,
    required this.next,
    required this.earlier,
    required this.serverHasNext,
    required this.serverHasEarlier,
    this.localUnchanged,
  });

  final String name;
  final Future<void> Function() setup;
  final Future<void> Function(Map<String, dynamic> change) save;
  final Map<String, dynamic> bad;
  final Map<String, dynamic> next;

  /// Saisie valide qui attendait déjà dans la file.
  final Map<String, dynamic> earlier;
  final void Function(_Server api) serverHasNext;
  final void Function(_Server api) serverHasEarlier;

  /// L'écran ne montre pas la valeur refusée.
  final void Function()? localUnchanged;
}

void _dossierHas(_Server api, String key, Object value) {
  expect(api.draft[key], value);
  expect(api.draft['village'], 'Mboro', reason: 'village refusé envoyé');
  expect(api.draft['cni'], _fakeCni);
}

final _specs = <_Spec>[
  _Spec(
    name: 'dossier technicien',
    setup: () async {},
    save: _techDossierSave,
    bad: {'village': 'Interdit'},
    next: {'age': 61},
    earlier: {'age': 47},
    serverHasNext: (api) => _dossierHas(api, 'age', 61),
    serverHasEarlier: (api) => _dossierHas(api, 'age', 47),
  ),
  _Spec(
    name: '« Mon dossier » producteur',
    setup: _asProducer,
    save: _myDossierSave,
    bad: {'village': 'Interdit'},
    next: {'age': 61},
    earlier: {'age': 47},
    serverHasNext: (api) => _dossierHas(api, 'age', 61),
    serverHasEarlier: (api) => _dossierHas(api, 'age', 47),
  ),
  _Spec(
    name: 'fiche producteur',
    setup: _withOwner,
    save: _producerSave,
    bad: {'village': 'Interdit'},
    next: {'age': 61},
    earlier: {'age': 47},
    serverHasNext: (api) {
      final s = api.state['/producers/rid-1']!;
      expect(s['age'], 61);
      expect(s.containsKey('village'), isFalse, reason: 'village refusé');
    },
    serverHasEarlier: (api) {
      final s = api.state['/producers/rid-1']!;
      expect(s['age'], 47);
      expect(s.containsKey('village'), isFalse, reason: 'village refusé');
    },
    localUnchanged: () {
      final p = _session.producers.first;
      expect(p.village, 'Mboro', reason: 'la fiche montre la valeur refusée');
      expect(p.org, 'GIE Ndiaye');
    },
  ),
  _Spec(
    name: 'parcelle',
    setup: _withOwner,
    save: _plotSave,
    bad: {'name': 'Interdit'},
    next: {'areaHa': 0.61},
    earlier: {'areaHa': 0.47},
    serverHasNext: (api) {
      final s = api.state['/producers/rid-1/plots/plot-r1']!;
      expect(s['areaHa'], 0.61);
      expect(s['name'], isNot('Interdit'));
    },
    serverHasEarlier: (api) {
      final s = api.state['/producers/rid-1/plots/plot-r1']!;
      expect(s['areaHa'], 0.47);
      expect(s['name'], isNot('Interdit'));
    },
    localUnchanged: () {
      final pl = _session.plots['PR-1']!.first;
      expect(pl.title, isNot(contains('Interdit')));
    },
  ),
  _Spec(
    name: 'profil',
    setup: () async {},
    save: _profileSave,
    bad: {'name': 'Interdit'},
    next: {'age': 61},
    earlier: {'age': 47},
    serverHasNext: (api) {
      final s = api.state['/me']!;
      expect(s['age'], 61);
      expect(s.containsKey('name'), isFalse, reason: 'nom refusé envoyé');
    },
    serverHasEarlier: (api) {
      final s = api.state['/me']!;
      expect(s['age'], 47);
      expect(s.containsKey('name'), isFalse, reason: 'nom refusé envoyé');
    },
  ),
];

/// Plus rien en file, et rien ne repart une fois le refus levé.
Future<void> _nothingLater(_Server api, AppDatabase db) async {
  expect(await db.unfinishedOutbox(), isEmpty, reason: 'rien en attente');
  api.refuse = false;
  final before = api.writes.length;
  await _drain();
  expect(api.writes.length, before, reason: 'la valeur refusée est repartie');
  expect(api.bodies.where((b) => b.contains('Interdit')), isEmpty);
}

/// Création comme `_queueCreate` (prix, opération, campagne, plan).
Future<String> _create(
    String id, String path, Map<String, dynamic> body) async {
  await _outbox.enqueueGeneric(
    clientMutationId: id,
    entity: 'http',
    operation: 'post',
    payload: {'method': 'POST', 'path': path, 'body': body},
  );
  try {
    await _outbox.dispatchNow(id);
  } on ApiException catch (e) {
    if (!e.isRetryable) rethrow;
  } on StateError {
    // Gardée : la file réessaie.
  }
  return id;
}

final _today = DateTime.now().toIso8601String().substring(0, 10);

Map<String, dynamic> get _onion => {
      'scoopId': 'scoop-1',
      'product': 'Oignon',
      'market': 'Thiaroye',
      'unit': 'kg',
      'priceFcfa': 540,
      'observedAt': _today,
    };

const _sowing = {
  'planId': 'plan-1',
  'lineIndex': 0,
  'kind': 'semis',
  'doneAt': '2026-12-20',
};

const _campaign = {
  'producerId': 'rid-1',
  'name': 'Campagne 2027',
  'startDate': '2027-01-01',
  'endDate': '2027-06-30',
};

const _plan = {
  'scoopId': 'scoop-1',
  'producerId': 'rid-1',
  'producerName': 'Awa Diop',
  'campaign': 'Campagne 2027',
  'lines': [
    {'crop': 'Oignon', 'areaHa': 0.5},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final spec in _specs) {
    group('${spec.name} : valeur refusée', () {
      late AppDatabase db;
      late _Server api;

      setUp(() async {
        db = AppDatabase(NativeDatabase.memory());
        api = _Server();
        await _boot(api, db);
        await spec.setup();
      });
      tearDown(() => _close(db));

      test('refus feuille ouverte, puis âge seul : l’âge arrive, rien après',
          () async {
        await _saveRefused(() => spec.save(spec.bad));
        expect(await db.unfinishedOutbox(), isEmpty,
            reason: 'la valeur refusée ne reste pas en file');
        spec.localUnchanged?.call();

        await spec.save(spec.next);

        spec.serverHasNext(api);
        spec.localUnchanged?.call();
        await _nothingLater(api, db);
      });

      test('refus feuille ouverte : la saisie valide qui attendait reste',
          () async {
        _offline();
        await spec.save(spec.earlier);
        // A attend son prochain essai : la file ne l'a pas encore envoyée.
        for (final e in await db.unfinishedOutbox()) {
          await db.markOutbox(e.id,
              status: 'pending',
              nextAttemptAt: DateTime.now().add(const Duration(hours: 1)));
        }
        await _goOnline();

        await _saveRefused(() => spec.save(spec.bad));
        final open = await db.unfinishedOutbox();
        expect(open, hasLength(1), reason: 'la saisie valide est gardée');
        expect(open.single.payloadJson, isNot(contains('Interdit')));

        await _drain();
        spec.serverHasEarlier(api);
        await _nothingLater(api, db);
      });

      test('refus depuis la file : motif dans Sync, jamais mêlé à la suite',
          () async {
        _offline();
        await spec.save(spec.bad);
        await _goOnline();
        await _drain();

        expect(await db.unfinishedOutbox(), isEmpty);
        final refused = await db.recentRefusedOutbox();
        expect(refused, hasLength(1));
        expect(refused.single.lastError, _refusal.userMessage);
        await _session.refreshPendingFromOutbox();
        final item = _session.recentRefused.single;
        expect(item.refusedEdit, isTrue,
            reason: '« Corriger » / « Abandonner »');
        expect(item.fixTarget, isNotNull);
        expect(item.label, contains(_refusal.userMessage));
        spec.localUnchanged?.call();

        await spec.save(spec.next);
        await _drain();
        spec.serverHasNext(api);
        await _nothingLater(api, db);

        // Autre champ : le refus reste visible jusqu'à « Abandonner ».
        expect((await db.recentRefusedOutbox()), hasLength(1));
        await _outbox.abandonRefused(item.mutationId!);
        await _session.refreshPendingFromOutbox();
        expect(_session.recentRefused, isEmpty);
      });
    });
  }

  group('refus depuis la file : cas limites', () {
    late AppDatabase db;
    late _Server api;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      api = _Server();
      await _boot(api, db);
    });
    tearDown(() => _close(db));

    test('le même champ corrigé et envoyé remplace le refus', () async {
      _offline();
      await _techDossierSave({'village': 'Interdit'});
      await _goOnline();
      await _drain();
      expect(await db.recentRefusedOutbox(), hasLength(1));

      await _techDossierSave({'village': 'Thies'});

      expect(api.draft['village'], 'Thies');
      expect(await db.recentRefusedOutbox(), isEmpty,
          reason: 'le refus corrigé quitte Sync');
    });

    test('âge saisi pendant que la file envoie le village refusé : part seul',
        () async {
      _offline();
      await _techDossierSave({'village': 'Interdit'});
      api.holdNextWrite('/dossiers/dos-rama');
      Get.find<NetworkService>().online.value = true;
      await api.reached.future.timeout(const Duration(seconds: 2));

      final saving = _techDossierSave({'age': 61});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      api.release();
      await saving;
      await _drain();

      expect(api.draft['age'], 61);
      expect(api.draft['village'], 'Mboro');
      expect(api.bodies.where((b) => b.contains('Interdit')), isEmpty);
      expect(await db.recentRefusedOutbox(), hasLength(1));
      expect((await db.recentRefusedOutbox()).single.payloadJson,
          isNot(contains('61')),
          reason: 'le refus ne garde que la saisie refusée');
      await _nothingLater(api, db);
    });

    test('âge saisi pendant l’envoi direct du village refusé : part seul',
        () async {
      api.holdNextWrite('/me');
      final refusing = _saveRefused(() => _profileSave({'name': 'Interdit'}));
      await api.reached.future.timeout(const Duration(seconds: 2));
      final saving = _profileSave({'age': 61});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      api.release();
      await refusing;
      await saving;
      await _drain();

      expect(api.state['/me']?['age'], 61);
      expect(api.state['/me']?.containsKey('name'), isFalse);
      await _nothingLater(api, db);
    });

    test('Réessayer ne renvoie pas une saisie refusée', () async {
      _offline();
      await _profileSave({'name': 'Interdit'});
      await _goOnline();
      await _drain();
      await _outbox.retryBlocked();
      await _drain();
      expect((await db.recentRefusedOutbox()), hasLength(1));
      expect(await db.unfinishedOutbox(), isEmpty);
    });
  });

  group('réponse perdue : une seule création', () {
    late AppDatabase db;
    late _Server api;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      api = _Server();
      await _boot(api, db);
      api.refuse = false;
    });
    tearDown(() => _close(db));

    for (final (name, path, body) in [
      ('prix', '/commercial/prices', _onion),
      ('opération', '/agronomy/operations', _sowing),
      ('campagne', '/agronomy/campaigns', _campaign),
      ('plan', '/agronomy/plans', _plan),
    ]) {
      test('$name : 502 alors que le serveur a enregistré', () async {
        api.loseNextResponse = true;
        final id = await _create('$name:1', path, Map.of(body));
        expect(api.lists[path], hasLength(1));
        expect((await db.outboxByMutationId(id))?.status, isNot('sent'));

        await _drain();

        expect(api.lists[path], hasLength(1), reason: 'doublon créé');
        expect((await db.outboxByMutationId(id))?.status, 'sent');
      });
    }

    test('deux prix identiques voulus : les deux restent', () async {
      await _create('price:a', '/commercial/prices', _onion);
      await _create('price:b', '/commercial/prices', _onion);
      await _drain();
      expect(api.lists['/commercial/prices'], hasLength(2));
    });

    test('deux prix identiques, le premier perdu : deux, pas trois', () async {
      api.loseNextResponse = true;
      await _create('price:a', '/commercial/prices', _onion);
      await _create('price:b', '/commercial/prices', _onion);
      await _drain();
      expect(api.lists['/commercial/prices'], hasLength(2));
      expect((await db.outboxByMutationId('price:a'))?.status, 'sent');
      final ids = [
        for (final id in ['price:a', 'price:b'])
          (jsonDecode((await db.outboxByMutationId(id))!.payloadJson)
              as Map)['_createdId']
      ];
      expect(ids.toSet(), hasLength(2),
          reason: 'jamais deux saisies sur le même enregistrement');
    });

    test('liste refusée (403) : le premier envoi part quand même', () async {
      api.listDenied = true;
      final id = await _create('price:a', '/commercial/prices', _onion);
      expect(api.lists['/commercial/prices'], hasLength(1));
      expect((await db.outboxByMutationId(id))?.status, 'sent');
    });

    test('liste refusée et réponse perdue : choix laissé à l’utilisateur',
        () async {
      api.listDenied = true;
      api.loseNextResponse = true;
      final id = await _create('price:a', '/commercial/prices', _onion);
      await _drain();
      expect(api.lists['/commercial/prices'], hasLength(1));
      final row = await db.outboxByMutationId(id);
      expect(row?.lastError, contains('UNSURE_ALREADY_EXISTS'));
      await _session.refreshPendingFromOutbox();
      expect(_session.pending.where((p) => p.unsure), hasLength(1));
    });

    test('cas incertain (deux pareils sur le serveur) : choix, puis Déjà reçu',
        () async {
      api.loseNextResponse = true;
      final id = await _create('price:a', '/commercial/prices', _onion);
      // Le même relevé saisi ailleurs pendant ce temps.
      api.lists['/commercial/prices']!.add({..._onion, 'id': 'srv-other'});
      await _drain();
      expect((await db.outboxByMutationId(id))?.lastError,
          contains('UNSURE_ALREADY_EXISTS'));
      await _outbox.markUnsureReceived(id);
      await _drain();
      expect(api.lists['/commercial/prices'], hasLength(2));
      expect((await db.outboxByMutationId(id))?.status, 'sent');
    });

    for (final (name, id, method, path) in [
      (
        'annulation de prix',
        'price-cancel:srv-9',
        'POST',
        '/commercial/prices/srv-9/cancel'
      ),
      (
        'suppression d’opération',
        'op-del:srv-9',
        'DELETE',
        '/agronomy/operations/srv-9'
      ),
      (
        'soumission de dossier',
        'dossier-submit:dos-rama',
        'POST',
        '/dossiers/dos-rama/submit'
      ),
    ]) {
      test('$name : réponse perdue, le renvoi « déjà fait » vaut reçu',
          () async {
        await _outbox.enqueueOrReplace(
          clientMutationId: id,
          entity: 'http',
          operation: method.toLowerCase(),
          payload: {
            'method': method,
            'path': path,
            if (method == 'POST') 'body': {'reason': 'Erreur de saisie'},
          },
        );
        api.loseNextResponse = true;
        try {
          await _outbox.sendOpen(id, (open) async {
            await api.request(method, path,
                body: open['body'] is Map ? open['body'] as Map : null);
          });
        } on ApiException catch (e) {
          expect(e.isRetryable, isTrue);
        }
        await _drain();

        expect(api.writes.where((w) => w == '$method $path'), hasLength(2));
        expect((await db.outboxByMutationId(id))?.status, 'sent');
        expect(await db.recentRefusedOutbox(), isEmpty,
            reason: 'pas un refus dans Sync');
      });
    }

    test('note sur une opération supprimée : refus visible, pas bloqué',
        () async {
      api.applied.add('DELETE /agronomy/operations/srv-9');
      _offline();
      await _outbox.enqueueOrReplace(
        clientMutationId: 'op-note:srv-9',
        entity: 'http',
        operation: 'patch',
        payload: {
          'method': 'PATCH',
          'path': '/agronomy/operations/srv-9',
          'body': {'note': 'Levée correcte'},
        },
      );
      await _goOnline();
      await _drain();

      expect(await db.unfinishedOutbox(), isEmpty,
          reason: 'ne tourne pas en file pour toujours');
      final refused = await db.recentRefusedOutbox();
      expect(refused.single.lastError, 'Opération introuvable');
    });

    test('refus à la création : rien ne reste en file', () async {
      api.refuse = true;
      await expectLater(
          _create('price:a', '/commercial/prices',
              {..._onion, 'market': 'Interdit'}),
          throwsA(isA<ApiException>()));
      expect(await db.unfinishedOutbox(), isEmpty);
    });
  });

  group('fiche producteur hors ligne', () {
    late AppDatabase db;
    late _Server api;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      api = _Server();
      await _boot(api, db, prefs: {
        'producer_record_cache_rid-1': jsonEncode({
          'values': {
            'firstName': 'Awa',
            'lastName': 'Diop',
            'village': 'Mboro',
            'age': 51,
            'sex': 'F',
            'orgId': 'org-1',
          },
          'pieces': [],
          'org': 'GIE Ndiaye',
        }),
      });
      await _withOwner();
      _offline();
    });
    tearDown(() => _close(db));

    test('âge changé hors ligne : la fiche montre 59, GIE gardé, message',
        () async {
      final out = await _session.saveProducerEditOutcome(
        _owner,
        first: 'Awa',
        last: 'Diop',
        village: 'Mboro',
        org: '',
        sex: 'Femme',
        age: 59,
        phone: '77 111 00 01',
        original: {
          'firstName': 'Awa',
          'lastName': 'Diop',
          'village': 'Mboro',
          'phone': '77 111 00 01',
          'sex': 'F',
          'age': 51,
          'orgId': 'org-1',
        },
      );
      expect(out.kept, isTrue, reason: '« gardé sur le téléphone »');
      expect(out.refused, isNull);
      expect(out.producer.age, 59);
      expect(out.producer.org, 'GIE Ndiaye', reason: 'GIE connu perdu');

      final c = ProducerDetailController();
      c.p.value = out.producer;
      await c.loadRecord();
      expect(c.record.value?['age'], 59, reason: 'la fiche montre 51');
      expect(c.orgName.value, 'GIE Ndiaye');
    });
  });

  group('refus depuis la file, page restée ouverte', () {
    late AppDatabase db;
    late _Server api;
    final seen = <OutboxRefusal>[];
    Worker? watch;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      api = _Server();
      await _boot(api, db);
      seen.clear();
      watch = ever<OutboxRefusal?>(_outbox.queueRefusal, (r) {
        if (r != null) seen.add(r);
      });
    });
    tearDown(() async {
      watch?.dispose();
      await _close(db);
    });

    /// Saisie faite serveur en panne, refusée quand il revient.
    Future<OutboxRefusal> refusedLater(Future<void> Function() save) async {
      _offline();
      await save();
      await _goOnline();
      await _drain();
      expect(seen, hasLength(1), reason: 'aucun motif pour l’écran ouvert');
      expect(seen.single.reason, _refusal.userMessage);
      return seen.single;
    }

    test('« Mon dossier » : la page est visée et le village revient', () async {
      await _asProducer();
      final r =
          await refusedLater(() => _myDossierSave({'village': 'Interdit'}));
      expect(r.dossierId, 'dos-rama', reason: 'la page ne se recharge pas');
      expect(api.draft['village'], 'Mboro');
    });

    test('dossier technicien : la page est visée et le village revient',
        () async {
      final r =
          await refusedLater(() => _techDossierSave({'village': 'Interdit'}));
      expect(r.dossierId, 'dos-rama', reason: 'la page ne se recharge pas');
      expect(api.draft['village'], 'Mboro');
    });

    test('fiche producteur ouverte : « Mboro » revient tout de suite',
        () async {
      await _withOwner();
      final c = ProducerDetailController();
      c.p.value = _session.producers.first;

      final r = await refusedLater(() async {
        await _producerSave({'village': 'Interdit'});
        c.p.value = _session.producers.first;
        expect(c.p.value.village, 'Interdit');
      });
      expect(r.producerCode, 'PR-1');
      await c.onQueueRefusal(r);

      expect(c.p.value.village, 'Mboro', reason: 'la page garde « Interdit »');
      expect(c.record.value?['village'], 'Mboro');
    });

    test('prénom refusé, fiche ouverte : nom et initiales reviennent partout',
        () async {
      await _withOwner();
      _session.visit(_session.producers.first);
      final c = ProducerDetailController();
      c.p.value = _session.producers.first;

      final r = await refusedLater(() async {
        await _producerSave({'first': 'Interdit'});
        c.p.value = _session.producers.first;
        expect(c.p.value.name, 'Interdit Diop');
        expect(c.p.value.initials, 'ID');
      });
      await c.onQueueRefusal(r);

      expect(c.p.value.name, 'Awa Diop');
      expect(c.p.value.initials, 'AD', reason: 'le rond affiche encore « ID »');
      expect(_session.producers.first.initials, 'AD', reason: 'liste');
      expect(_session.recent.first.initials, 'AD', reason: 'récents');
    });

    test('initiales : suivent le nom, sauf « MOI » ou initiales données', () {
      expect(_owner.copyWith(name: 'Modou Fall').initials, 'MF');
      expect(_owner.copyWith(name: 'Rama Sy Ndiaye').initials, 'RN');
      expect(_owner.copyWith(name: 'Rama').initials, 'R');
      expect(_owner.copyWith(village: 'Thies').initials, 'AD');
      expect(
          _owner.copyWith(name: 'Modou Fall', initials: 'XY').initials, 'XY');
      expect(
          _owner.copyWith(initials: 'MOI').copyWith(name: 'Rama Sy').initials,
          'MOI');
      expect(Producer.initialsOf('  '), '?');
    });

    test('parcelle : la fiche du propriétaire est visée, nom d’origine',
        () async {
      await _withOwner();
      final r = await refusedLater(() => _plotSave({'name': 'Interdit'}));
      expect(r.producerCode, 'PR-1');
      expect(_session.plots['PR-1']!.first.title, isNot(contains('Interdit')));
    });

    test('profil : l’ancien nom revient, l’âge en attente reste', () async {
      Get.put(AuthService(client: api), permanent: true);
      await _session.saveProfile(const AuthUser(
          id: 'tech-1',
          email: 'issa@test',
          name: 'Issa Technicien',
          role: 'technicien'));
      final r = await refusedLater(() async {
        await _profileSave({'name': 'Interdit'});
        await _session.saveProfile(const AuthUser(
            id: 'tech-1',
            email: 'issa@test',
            name: 'Interdit',
            role: 'technicien'));
      });
      expect(r.entity, 'http');
      expect(_session.profile.value?.name, 'Issa Technicien');
    });
  });

  group('« Corriger » sur une parcelle refusée', () {
    late AppDatabase db;
    late _Server api;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      api = _Server();
      await _boot(api, db);
      Get.put(QualityService(), permanent: true);
      await _withOwner();
    });
    tearDown(() => _close(db));

    testWidgets('ouvre la fiche du propriétaire sur Parcelles', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        _offline();
        await _plotSave({'name': 'Interdit'});
        await _goOnline();
        await _drain();
        await _session.refreshPendingFromOutbox();
        _offline();
      });
      expect(_session.recentRefused.single.fixTarget, 'producerPlots:PR-1');

      await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('fr', 'SN'),
        initialRoute: Routes.sync,
        getPages: [
          GetPage(
              name: Routes.sync,
              page: () => const SyncView(),
              binding: BindingsBuilder.put(() => SyncController())),
          GetPage(
              name: Routes.producer,
              page: () => const _OwnerPage(),
              binding: BindingsBuilder.put(() => ProducerDetailController())),
        ],
      ));
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await settle();
      await tester.tap(find.text('Corriger'));
      await settle();

      expect(find.text('Awa Diop · onglet 1'), findsOneWidget,
          reason: 'pas la fiche du propriétaire, ou pas sur Parcelles');

      // La parcelle corrigée et envoyée : le refus quitte Sync.
      await tester.runAsync(() async {
        await _goOnline();
        await _plotSave({'name': 'Parcelle Nord'});
        await _drain();
        await _session.refreshPendingFromOutbox();
      });
      expect(_session.recentRefused, isEmpty);
      expect(api.state['/producers/rid-1/plots/plot-r1']?['name'],
          'Parcelle Nord');

      Get.find<OutboxService>().onClose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
    });
  });

  group('libellés Sync et écrans hors ligne', () {
    late AppDatabase db;
    late _Server api;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      api = _Server();
      await _boot(api, db);
      _offline();
    });
    tearDown(() => _close(db));

    test('Prix, Opération, Profil, Campagne, Plan', () async {
      await _create('price:a', '/commercial/prices', _onion);
      await _create('op:a', '/agronomy/operations', _sowing);
      await _create('assist-camp:a', '/agronomy/campaigns', _campaign);
      await _create('assist-plan:a', '/agronomy/plans', _plan);
      await _profileSave({'age': 40});
      await _session.refreshPendingFromOutbox();
      final labels = [for (final p in _session.pending) p.label];
      expect(
          labels,
          containsAll([
            'Prix · Oignon',
            'Opération · Semis',
            'Campagne · Campagne 2027',
            'Plan · Campagne 2027',
            'Profil',
          ]));
      expect(labels.where((l) => l.startsWith('Saisie')), isEmpty);
    });

    testWidgets(
        'prix : en attente d’envoi, annulation en attente sans re-annuler',
        (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await ReadCache.save('tech_prices', {
          'latest': [],
          'history': [
            {
              'id': 'srv-9',
              'product': 'Tomate',
              'market': 'Thiaroye',
              'unit': 'kg',
              'priceFcfa': 300,
              'observedAt': _today,
            }
          ],
          'total': 1,
        });
        await _create('price:a', '/commercial/prices', _onion);
        await _outbox.enqueueOrReplace(
          clientMutationId: 'price-cancel:srv-9',
          entity: 'http',
          operation: 'post',
          payload: {
            'method': 'POST',
            'path': '/commercial/prices/srv-9/cancel',
            'body': {'reason': 'erreur'},
          },
        );
      });
      await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('fr', 'SN'),
        home: const TechPricesPage(),
      ));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('en attente d\'envoi'), findsWidgets);
      await tester.tap(find.text('Historique'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Annulation en attente d\'envoi'), findsOneWidget);
      expect(find.textContaining('touchez pour annuler'), findsNothing);
      expect(find.textContaining('Oignon'), findsWidgets);
      Get.find<OutboxService>().onClose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('opérations : la saisie hors ligne apparaît en attente',
        (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await _create('op:a', '/agronomy/operations', _sowing);
      });
      await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('fr', 'SN'),
        home: const TechOperationsPage(),
      ));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('Réalisées'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('en attente d\'envoi'), findsOneWidget);
      expect(find.textContaining('Semis'), findsOneWidget);
      Get.find<OutboxService>().onClose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
