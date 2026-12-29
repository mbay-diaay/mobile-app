import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/local/local_cipher.dart';
import 'package:mbay_diaay/app/data/local/sealed_prefs.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Coffre du téléphone : peut ne pas répondre ([failures] fois).
class _Vault extends AppSecureStorage {
  _Vault({this.value, this.failures = 0});
  String? value;
  int failures;
  int writes = 0;

  @override
  Future<String?> readOrThrow({required String key}) async {
    if (failures > 0) {
      failures--;
      throw Exception('coffre muet');
    }
    return value;
  }

  @override
  Future<void> write({required String key, required String? value}) async {
    writes++;
    this.value = value;
  }
}

class _Api extends ApiClient {
  @override
  bool get hasRemoteJwt => true;

  @override
  String? get accessToken => 'jwt-test';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final key = List<int>.generate(32, (i) => i * 7 % 256);
  final otherKey = List<int>.generate(32, (i) => i * 11 % 256);

  tearDown(() {
    LocalCipher.reset();
    Get.reset();
  });

  group('clé', () {
    test('créée une seule fois, puis relue', () async {
      final vault = _Vault();
      await LocalCipher.init(vault);
      final sealed = LocalCipher.seal('Awa');
      LocalCipher.reset();
      await LocalCipher.init(vault);
      expect(vault.writes, 1);
      expect(LocalCipher.open(sealed), 'Awa');
    });

    test('coffre lent à répondre : on réessaie, la clé est gardée', () async {
      final vault = _Vault(value: base64Encode(key), failures: 2);
      await LocalCipher.init(vault);
      expect(LocalCipher.keyBytes, key);
      expect(vault.writes, 0);
    });

    test('coffre muet : la clé existante n’est jamais remplacée', () async {
      final vault = _Vault(value: base64Encode(key), failures: 3);
      await LocalCipher.init(vault);
      expect(LocalCipher.ready, isFalse);
      expect(vault.writes, 0);
      expect(vault.value, base64Encode(key));
    });

    test('sans clé, une valeur chiffrée ne s’affiche pas telle quelle', () {
      LocalCipher.useKey(key);
      final sealed = LocalCipher.seal('Awa');
      LocalCipher.reset();
      expect(LocalCipher.open(sealed), '');
    });
  });

  group('préférences', () {
    test('anciens caches en clair : chiffrés au démarrage, relus pareil',
        () async {
      final directory = jsonEncode([
        // Assez gros pour passer par le calcul en arrière-plan.
        for (var i = 0; i < 2000; i++)
          {'code': 'PR-$i', 'firstName': 'Awa', 'lastName': 'Diop'}
      ]);
      expect(directory.length, greaterThan(60000));
      SharedPreferences.setMockInitialValues({
        'producers_cache_scoop-1': directory,
        'producers_cache_last_key': 'producers_cache_scoop-1',
        'read_cache_plots_scoop-1': '[{"lat":14.9}]',
        'account_email': 'tech@test',
        'app_role': 'technician',
        'activated': true,
      });
      LocalCipher.useKey(key);
      final prefs = await SharedPreferences.getInstance();
      await prefs.sealExistingPrefs();

      for (final k in [
        'producers_cache_scoop-1',
        'read_cache_plots_scoop-1',
        'account_email',
      ]) {
        expect(prefs.getString(k), startsWith(LocalCipher.prefix), reason: k);
      }
      expect(await prefs.getSealed('producers_cache_scoop-1'), directory);
      expect(prefs.readSealed('account_email'), 'tech@test');
      // Réglages techniques inchangés.
      expect(prefs.getString('producers_cache_last_key'),
          'producers_cache_scoop-1');
      expect(prefs.getString('app_role'), 'technician');
      expect(prefs.getBool('activated'), isTrue);

      final before = prefs.getString('account_email');
      await prefs.sealExistingPrefs();
      expect(prefs.getString('account_email'), before);
    });

    test('clé perdue : comme s’il n’y avait pas de cache', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      LocalCipher.useKey(key);
      await prefs.setSealed('read_cache_x', '[1]');
      LocalCipher.useKey(otherKey);
      expect(await prefs.getSealed('read_cache_x'), isNull);
    });
  });

  group('parcelles', () {
    Future<void> seedPlot(AppDatabase db) =>
        db.upsertPlot(LocalPlotsCompanion.insert(
          clientId: 'PA-1',
          ownerClientId: 'P-1',
          code: 'PA-1',
          lat: const Value(14.912345),
          lng: const Value(-17.012345),
          contourJson: const Value('[[14.912345,-17.012345]]'),
          label: const Value('Champ du puits'),
          updatedAt: DateTime(2026, 12, 29),
        ));

    Future<Map<String, Object?>> raw(AppDatabase db) async => (await db
            .customSelect('SELECT lat, lng, contour_json, label '
                'FROM local_plots')
            .getSingle())
        .data;

    Future<void> expectReadable(AppDatabase db) async {
      final plot = (await db.allPlots()).single;
      expect(plot.lat, 14.912345);
      expect(plot.lng, -17.012345);
      expect(plot.contourJson, '[[14.912345,-17.012345]]');
      expect(plot.label, 'Champ du puits');
    }

    test('position, contour et nom illisibles dans le fichier', () async {
      LocalCipher.useKey(key);
      final db = AppDatabase(NativeDatabase.memory());
      await seedPlot(db);
      for (final v in (await raw(db)).values) {
        expect('$v', startsWith(LocalCipher.prefix));
      }
      await expectReadable(db);
      await db.close();
    });

    test('ancienne base (coordonnées en nombres) : chiffrée sans perte',
        () async {
      final dir = await Directory.systemTemp.createTemp('mbay_plots');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/app.sqlite');
      var db = AppDatabase(NativeDatabase(file));
      await seedPlot(db);
      // Table telle que créée par les versions précédentes : lat / lng REAL.
      final create = (await db
              .customSelect("SELECT sql FROM sqlite_master "
                  "WHERE name = 'local_plots'")
              .getSingle())
          .read<String>('sql')
          .replaceFirst('"lat" TEXT', '"lat" REAL')
          .replaceFirst('"lng" TEXT', '"lng" REAL')
          .replaceFirst('"local_plots"', '"old_plots"');
      await db.customStatement(create);
      await db
          .customStatement('INSERT INTO old_plots SELECT * FROM local_plots');
      await db.customStatement('DROP TABLE local_plots');
      await db.customStatement('ALTER TABLE old_plots RENAME TO local_plots');
      expect((await raw(db))['lat'], 14.912345);
      await expectReadable(db);
      await db.close();

      LocalCipher.useKey(key);
      db = AppDatabase(NativeDatabase(file));
      await expectReadable(db);
      for (final v in (await raw(db)).values) {
        expect('$v', startsWith(LocalCipher.prefix));
      }
      // Nouvelle écriture dans l'ancienne table.
      await seedPlot(db);
      await expectReadable(db);
      await db.close();
    });
  });

  group('saisie en attente illisible', () {
    late AppDatabase db;
    late OutboxService outbox;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      LocalCipher.useKey(key);
      db = AppDatabase(NativeDatabase.memory());
      await db.enqueueOutbox(
        clientMutationId: 'me-sale:1',
        entity: 'me_sale',
        operation: 'create',
        payloadJson: '{"crop":"Oignon"}',
      );
      Get.put(db);
      Get.put<ApiClient>(_Api());
      outbox = OutboxService();
    });
    tearDown(() => db.close());

    test('clé perdue : bloquée et signalée, jamais envoyée vide', () async {
      LocalCipher.useKey(otherKey);
      await outbox.flush();
      final row = (await db.unfinishedOutbox()).single;
      expect(row.status, 'dead');
      expect(row.lastError, 'UNREADABLE');
    });

    test('coffre muet : la saisie attend, intacte', () async {
      LocalCipher.reset();
      await outbox.flush();
      LocalCipher.useKey(key);
      final row = (await db.unfinishedOutbox()).single;
      expect(row.status, 'pending');
      expect(row.payloadJson, '{"crop":"Oignon"}');
    });
  });
}
