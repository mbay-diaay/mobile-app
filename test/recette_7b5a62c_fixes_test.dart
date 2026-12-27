import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/account/edit_profile.dart';
import 'package:mbay_diaay/app/modules/producer/new_producer.dart';
import 'package:mbay_diaay/app/modules/tech/tech_field_pages.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/dossier_put.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/read_cache.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:mbay_diaay/app/widgets/buttons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// Numéro fictif (13 chiffres), jamais un vrai numéro de recette.
const _fakeCni = '1999999999999';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  bool offline = false;
  bool maskCniOnGet = false;
  final storedDossiers = <Map<String, dynamic>>[];
  final puts = <Map<String, dynamic>>[];
  final patches = <String, List<Map<String, dynamic>>>{};
  Map<String, dynamic> producerDetail = {};
  Map<String, dynamic> producerIdentity = {};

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

  Map<String, dynamic> _public(Map<String, dynamic> d) {
    final copy = Map<String, dynamic>.from(d);
    final draft = Map<String, dynamic>.from(copy['draft'] as Map? ?? {});
    if (maskCniOnGet && '${draft['cni'] ?? ''}'.length >= 4) {
      final s = '${draft['cni']}';
      draft['cni'] = '*********${s.substring(s.length - 4)}';
    }
    copy['draft'] = draft;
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
    if (offline) throw const ApiException('NETWORK', 'hors ligne');
    if (method == 'GET' && path == '/me') {
      return {
        'id': 'tech-1',
        'name': 'Issa Technicien',
        'role': 'technicien',
        'scoopId': 'scoop-1',
      };
    }
    if (method == 'GET' && path == '/organisations') {
      return {
        'items': [
          {'id': 'org-1', 'name': 'GIE Mboro', 'village': 'Mboro'},
        ],
      };
    }
    if (method == 'GET' && path.endsWith('/identity')) return producerIdentity;
    if (method == 'GET' && path.startsWith('/producers/')) {
      return producerDetail;
    }
    if (method == 'GET' && path.startsWith('/dossiers/')) {
      final id = path.split('/')[2];
      for (final d in storedDossiers) {
        if ('${d['id']}' == id) return _public(d);
      }
      throw const ApiException('NOT_FOUND', '', status: 404);
    }
    if (method == 'GET' && path == '/dossiers') {
      return {
        'items': [for (final d in storedDossiers) _public(d)]
      };
    }
    if (method == 'PUT' && path.startsWith('/dossiers/')) {
      final id = path.split('/')[2];
      final draft = Map<String, dynamic>.from(
          (body as Map?)?['draft'] as Map? ?? const {});
      puts.add(draft);
      for (final d in storedDossiers) {
        if ('${d['id']}' == id) {
          final prev = Map<String, dynamic>.from(d['draft'] as Map? ?? {});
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
    if (method == 'PATCH') {
      patches.putIfAbsent(path, () => []).add(
          body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{});
      return {'ok': true};
    }
    return {'ok': true};
  }
}

Future<void> _boot(_FakeApi api, AppDatabase db) async {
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

Map<String, dynamic> _rama() => {
      'id': 'dos-rama',
      'status': 'brouillon',
      'createdAt': '2026-12-01T10:00:00Z',
      'draft': {
        'firstName': 'Rama',
        'lastName': 'Sy',
        'age': 30,
        'phone': '771110001',
        'village': 'Mboro',
        'cni': _fakeCni,
      },
    };

Future<void> _queueTechEdit(Map<String, dynamic> typed,
    {required Map<String, dynamic> draft}) {
  final next = buildDossierEditDraft(
    draft: draft,
    typed: {...draft, 'cni': '', ...typed},
    cniUnknown: true,
  );
  return Get.find<OutboxService>().enqueueOrReplace(
    clientMutationId: 'dossier-edit:dos-rama',
    entity: 'http',
    operation: 'put',
    payload: {
      'method': 'PUT',
      'path': '/dossiers/dos-rama',
      'body': {'draft': next, 'firstName': 'Rama', 'lastName': 'Sy'},
    },
  );
}

Future<void> _swipeLast(WidgetTester tester) async {
  final cta = find.byType(SwipeCta);
  expect(cta, findsWidgets);
  await tester.ensureVisible(cta.last);
  await tester.pump(const Duration(milliseconds: 300));
  final box = tester.getRect(cta.last);
  await tester.dragFrom(
      Offset(box.left + 30, box.center.dy), Offset(box.width - 40, 0));
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _clearToasts(WidgetTester tester) async {
  Get.closeAllSnackbars();
  await tester.pump();
  await tester.pump(const Duration(seconds: 4));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. deux modifications de dossier hors ligne de suite', () {
    test('la seconde se fusionne avec la première (âge puis village)', () {
      final merged = mergeDossierEditDrafts(
        {'age': 47, '_cniUnknown': true},
        {'village': 'Thies', '_cniUnknown': true},
      );
      expect(merged['age'], 47);
      expect(merged['village'], 'Thies');
      expect(merged.containsKey('cni'), isFalse);

      // Une CNI saisie la première fois n'est pas perdue si le champ reste vide.
      final keepCni = mergeDossierEditDrafts(
        {'cni': _fakeCni},
        {'village': 'Thies', '_cniUnknown': true},
      );
      expect(keepCni['cni'], _fakeCni);
      expect(keepCni.containsKey('_cniUnknown'), isFalse);

      // Une valeur plus récente l'emporte.
      expect(
          mergeDossierEditDrafts({'age': 47}, {'age': 48})['age'], equals(48));
    });

    test('technicien : âge puis village hors ligne, les deux sur le serveur',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      final api = _FakeApi()..maskCniOnGet = true;
      await _boot(api, db);
      api.storedDossiers.add(_rama());
      Get.find<NetworkService>().online.value = false;
      final base = Map<String, dynamic>.from(_rama()['draft'] as Map)
        ..remove('cni');

      await _queueTechEdit({'age': 47}, draft: base);
      await _queueTechEdit({'village': 'Thies'}, draft: {...base, 'age': 47});

      final rows = [
        for (final e in await db.unfinishedOutbox())
          if (e.clientMutationId.startsWith('dossier-edit:')) e
      ];
      expect(rows, hasLength(1));
      final queued = draftFromPutBody(
          (jsonDecode(rows.single.payloadJson) as Map)['body']);
      expect(queued['age'], 47);
      expect(queued['village'], 'Thies');

      Get.find<NetworkService>().online.value = true;
      await _flushReady();
      final stored = api.storedDossiers.single['draft'] as Map;
      expect(stored['age'], 47);
      expect(stored['village'], 'Thies');
      expect(isCompleteCni(stored['cni']), isTrue);
      for (final put in api.puts) {
        expect(put.containsKey('cni') && !isCompleteCni(put['cni']), isFalse);
      }
    });

    test('« Mon dossier » du producteur : les deux modifications partent',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      final api = _FakeApi();
      await _boot(api, db);
      final session = Get.find<SessionService>();
      await session.setAppRole(AppRole.producer);
      await session.adoptProducerAccount('prod-rama');
      await session.saveProducerUser(const AuthUser(
        id: 'prod-rama',
        email: 'rama@test',
        name: 'Rama Sy',
        role: 'producteur',
      ));
      api.storedDossiers.add(_rama());
      Get.find<NetworkService>().online.value = false;
      final outbox = Get.find<OutboxService>();
      for (final change in [
        {'age': 47, '_cniUnknown': true},
        {'village': 'Thies', '_cniUnknown': true},
      ]) {
        await outbox.enqueueOrReplace(
          clientMutationId: 'dossier-update:dos-rama',
          entity: 'dossier',
          operation: 'update',
          payload: {
            'dossierId': 'dos-rama',
            'draft': change,
            'firstName': 'Rama',
            'lastName': 'Sy',
          },
        );
      }
      final open = await outbox.openPayload('dossier-update:dos-rama');
      expect((open!['draft'] as Map)['age'], 47);
      expect((open['draft'] as Map)['village'], 'Thies');

      Get.find<NetworkService>().online.value = true;
      await _flushReady();
      final stored = api.storedDossiers.single['draft'] as Map;
      expect(stored['age'], 47);
      expect(stored['village'], 'Thies');
    });

    testWidgets(
        'feuille « Modifier le dossier » : se ferme, message, nouvelles valeurs',
        (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      final api = _FakeApi()..offline = true;
      await _boot(api, db);
      Get.find<NetworkService>().online.value = false;
      await ReadCache.save('tech_dossier_dos-rama', {
        'dossier': _rama(),
        'pieces': <Map<String, dynamic>>[],
      });

      await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('fr', 'SN'),
        home: const TechDossierDetailPage(id: 'dos-rama'),
      ));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('30 ans'), findsOneWidget);

      Future<void> edit(int field, String value) async {
        await tester.tap(find.text('Modifier'));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Modifier le dossier'), findsOneWidget);
        await tester.enterText(find.byType(TextField).at(field), value);
        await tester.pump();
        await _swipeLast(tester);
        expect(find.text('Modifier le dossier'), findsNothing);
        expect(find.text('offline.kept'.tr), findsOneWidget);
      }

      // Ordre des champs : prénom, nom, téléphone, village, CNI, âge.
      await edit(5, '47');
      expect(find.text('47 ans'), findsOneWidget);
      // Le message du premier enregistrement est encore affiché.
      await edit(3, 'Thies');
      expect(find.text('47 ans'), findsOneWidget);
      expect(find.text('Thies'), findsWidgets);

      final open =
          await Get.find<OutboxService>().openPayload('dossier-edit:dos-rama');
      final draft = draftFromPutBody(open!['body']);
      expect(draft['age'], 47);
      expect(draft['village'], 'Thies');
      expect(payloadHasCni(open), isFalse);

      await _clearToasts(tester);
      Get.find<OutboxService>().onClose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    test('PATCH en attente (profil, fiche producteur) : fusionné, pas remplacé',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => _close(db));
      final api = _FakeApi();
      await _boot(api, db);
      Get.find<NetworkService>().online.value = false;
      final outbox = Get.find<OutboxService>();
      for (final body in [
        {'firstName': 'Issa'},
        {'phone': '+221770003344'},
      ]) {
        await outbox.enqueueOrReplace(
          clientMutationId: 'profile-patch',
          entity: 'http',
          operation: 'patch',
          payload: {'method': 'PATCH', 'path': '/me', 'body': body},
        );
      }
      final open = await outbox.openPayload('profile-patch');
      expect(open!['body'], {'firstName': 'Issa', 'phone': '+221770003344'});

      for (final body in [
        {'village': 'Mboro'},
        {'age': 41},
      ]) {
        await outbox.enqueueOrReplace(
          clientMutationId: 'me-producer',
          entity: 'me_producer',
          operation: 'update',
          payload: {'body': body},
        );
      }
      final fiche = await outbox.openPayload('me-producer');
      expect(fiche!['body'], {'village': 'Mboro', 'age': 41});
    });
  });

  group('2. fiche producteur avec téléphone masqué', () {
    const modou = Producer(
      initials: 'MF',
      name: 'Modou Fall',
      village: 'Kayar',
      age: 55,
      tint: AppColors.lime,
      code: 'PR-0002',
      phone: '77 02** ** **',
      sex: 'Homme',
      remoteId: 'rid-2',
    );

    for (final online in [false, true]) {
      for (final mask in ['*', '•']) {
        testWidgets(
            'âge enregistré, téléphone masqué par « $mask » '
            '(${online ? 'en ligne' : 'hors ligne'})', (tester) async {
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(() => _close(db));
          final api = _FakeApi()
            ..offline = !online
            ..producerDetail = {
              'firstName': 'Modou',
              'lastName': 'Fall',
              'village': 'Kayar',
              'sex': 'H',
              'age': 55,
              'orgId': 'org-1',
            }
            ..producerIdentity = {
              'phone': '77 02$mask$mask $mask$mask $mask$mask',
              'cni': '$mask$mask$mask$mask$mask$mask$mask${mask}9999',
            };
          await _boot(api, db);
          Get.find<NetworkService>().online.value = online;
          final p = modou.copyWith(phone: '77 02$mask$mask $mask$mask');
          final session = Get.find<SessionService>();
          session.producers.assignAll([p]);

          await tester.pumpWidget(GetMaterialApp(
            translations: AppTranslations(),
            locale: const Locale('fr', 'SN'),
            home: const SizedBox(),
          ));
          Get.routing.args = p;
          final c = Get.put(NewProducerController());
          for (var i = 0; i < 20 && c.loadingRecord.value; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(c.loadingRecord.value, isFalse);
          expect(c.phone.text, isEmpty);
          expect(c.cni.text, isEmpty);
          expect(c.phoneMasked.value, isNotEmpty);

          c.age.text = '56';
          await tester.pump();
          expect(c.invalid, isEmpty);
          expect(c.canSave, isTrue);
          await c.save();
          await tester.pump(const Duration(milliseconds: 300));

          final saved = session.producers.single;
          expect(saved.age, 56);
          expect(saved.phone, isNot('—'));
          expect(saved.missing, isNot(contains('téléphone')));
          expect(saved.missing, isNot(contains('CNI')));
          if (online) {
            final sent = api.patches['/producers/rid-2']!.single;
            expect(sent.keys.toSet(), {'age'});
          } else {
            final open = await Get.find<OutboxService>()
                .openPayload('producer-update:PR-0002');
            expect(open!['age'], 56);
            expect(open.containsKey('phone'), isFalse);
            expect(open.containsKey('cni'), isFalse);
          }
          await _clearToasts(tester);
          Get.delete<NewProducerController>();
          Get.find<OutboxService>().onClose();
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 2));
        });
      }
    }
  });

  testWidgets(
      '3. profil : 12/03/1990 → 14/03/1990, même âge, date gardée et page fermée',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..offline = true;
    await _boot(api, db);
    Get.find<NetworkService>().online.value = false;
    final session = Get.find<SessionService>();
    final born = DateTime(1990, 3, 12);
    final now = DateTime.now();
    final age = now.year -
        born.year -
        (now.month < 3 || (now.month == 3 && now.day < 14) ? 1 : 0);
    session.profile.value = AuthUser(
      id: 'tech-1',
      email: 'tel-1@technicien.mbaydiaay.local',
      name: 'Issa Technicien',
      role: 'technicien',
      phone: '+221770003344',
      sex: 'H',
      age: age,
    );
    await session.saveBirthDate(born);

    await tester.pumpWidget(GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      home: const SizedBox(),
    ));
    await tester.pump();
    Get.to(() => const EditProfileView());
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(EditProfileView), findsOneWidget);
    final day = find.widgetWithText(TextField, '12');
    expect(day, findsOneWidget);
    await tester.enterText(day, '14');
    await tester.pump();
    await _swipeLast(tester);
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(EditProfileView), findsNothing);
    expect(find.text('Date de naissance enregistrée'), findsOneWidget);
    expect(await session.readBirthDate(), DateTime(1990, 3, 14));
    expect(
        (await db.unfinishedOutbox())
            .where((e) => e.clientMutationId == 'profile-patch'),
        isEmpty);
    await _clearToasts(tester);
    Get.find<OutboxService>().onClose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  test(
      '4. PUT /dossiers/{id} : CNI masquée par le serveur jamais renvoyée '
      '(champ omis, dépendance API documentée)', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi()..maskCniOnGet = true;
    await _boot(api, db);
    api.storedDossiers.add(_rama());
    final merged = await mergeDossierDraftForPut(
        api, 'dos-rama', {'age': 47, '_cniUnknown': true});
    expect(merged['age'], 47);
    expect(merged['village'], 'Mboro');
    expect(merged.containsKey('cni'), isFalse);
    expect(merged.keys.where((k) => k.startsWith('_')), isEmpty);
  });

  group('5. CNI effacée de la base locale', () {
    String marker() => 'CNI-$_fakeCni-REPERE';

    bool fileHas(String path, String needle) =>
        latin1.decode(File(path).readAsBytesSync()).contains(needle);

    test('secure_delete actif : une ligne effacée ne reste pas dans le fichier',
        () async {
      final dir = await Directory.systemTemp.createTemp('secure-del');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/base.sqlite';
      final db = AppDatabase(NativeDatabase(File(path)));
      final on = await db.customSelect('PRAGMA secure_delete').getSingle();
      expect(on.data.values.first, 1);
      await db.enqueueOutbox(
        clientMutationId: 'cni-test',
        entity: 'producer',
        operation: 'create',
        payloadJson: jsonEncode({'cni': marker()}),
      );
      final row = (await db.outboxByMutationId('cni-test'))!;
      await db.updateOutboxPayload(row.id, jsonEncode({'cni': ''}));
      await db.close();
      expect(fileHas(path, marker()), isFalse);
    });

    test(
        'VACUUM une fois : une base plus ancienne est nettoyée après le '
        'démarrage', () async {
      final dir = await Directory.systemTemp.createTemp('vacuum-once');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/base.sqlite';
      // Base créée puis remplie comme avant le correctif (sans secure_delete).
      final first = AppDatabase(NativeDatabase(File(path)));
      await first.customSelect('SELECT 1').get();
      await first.close();
      final old = raw.sqlite3.open(path);
      old.execute('PRAGMA secure_delete = OFF');
      old.execute('PRAGMA application_id = 0');
      old.execute(
        'INSERT INTO outbox_entries (client_mutation_id, entity, operation, '
        'payload_json, status, created_at, updated_at, attempts, account_id) '
        "VALUES ('old', 'producer', 'create', ?, 'sent', 0, 0, 0, '')",
        [
          jsonEncode({'cni': marker()})
        ],
      );
      old.execute(
          "DELETE FROM outbox_entries WHERE client_mutation_id = 'old'");
      old.dispose();
      expect(fileHas(path, marker()), isTrue);

      final reopened = AppDatabase(NativeDatabase(File(path)));
      await reopened.customSelect('SELECT 1').get();
      expect(await reopened.compactOnce(), isTrue);
      final id =
          await reopened.customSelect('PRAGMA application_id').getSingle();
      expect(id.data.values.first, isNot(0));
      await reopened.close();
      expect(fileHas(path, marker()), isFalse);
    });
  });

  test(
      'Détail. Sync : une seule ligne « Modification · Modou Fall », '
      'retirée après l’envoi', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _close(db));
    final api = _FakeApi();
    await _boot(api, db);
    final session = Get.find<SessionService>();
    const modou = Producer(
      initials: 'MF',
      name: 'Modou Fall',
      village: 'Kayar',
      age: 55,
      tint: AppColors.lime,
      code: 'PR-0002',
      phone: '77 02** ** **',
      sex: 'Homme',
      remoteId: 'rid-2',
    );
    session.producers.assignAll([modou]);
    Get.find<NetworkService>().online.value = false;
    await session.saveProducerEdit(
      modou,
      first: 'Modou',
      last: 'Fall',
      village: 'Kayar',
      org: '',
      sex: 'Homme',
      age: 56,
      phone: '77 02** ** **',
      original: {
        'firstName': 'Modou',
        'lastName': 'Fall',
        'village': 'Kayar',
        'phone': '',
        'sex': 'H',
        'age': 55,
      },
    );
    await session.refreshPendingFromOutbox();
    final labels = [for (final p in session.pending) p.label];
    expect(labels.where((l) => l.contains('Modou Fall')), hasLength(1));
    expect(labels, contains('Modification · Modou Fall'));

    Get.find<NetworkService>().online.value = true;
    await _flushReady();
    await session.refreshPendingFromOutbox();
    expect(
        session.pending.where((p) => p.label.contains('Modou Fall')), isEmpty);
    expect(api.patches['/producers/rid-2']!.last['age'], 56);
  });
}
