import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/local/local_cipher.dart';

/// Données personnelles chiffrées dans la base du téléphone (AES-256-GCM).
void main() {
  final key = List<int>.generate(32, (i) => i * 7 % 256);

  tearDown(LocalCipher.reset);

  Future<String> raw(AppDatabase db, String sql) async =>
      '${(await db.customSelect(sql).getSingle()).data.values.first}';

  Future<void> seedPlain(AppDatabase db) async {
    await db.upsertProducer(LocalProducersCompanion.insert(
      clientId: 'P-1',
      code: 'P-1',
      firstName: 'Awa',
      lastName: 'Diop',
      phone: const Value('771234567'),
      updatedAt: DateTime(2026, 12, 29),
    ));
    await db.enqueueOutbox(
      clientMutationId: 'producer:P-1',
      entity: 'producer',
      operation: 'create',
      payloadJson: '{"clientId":"PA-9","cni":"1234567890123"}',
    );
    await db.insertCommerce(LocalCommerceCompanion.insert(
      kind: 'sale',
      label: 'Oignon 50 kg',
      producerName: 'Awa Diop',
      at: DateTime(2026, 12, 29),
    ));
  }

  test('avec la clé : rien de lisible dans le fichier, tout lisible dans l’app',
      () async {
    LocalCipher.useKey(key);
    final db = AppDatabase(NativeDatabase.memory());
    await seedPlain(db);

    for (final sql in [
      'SELECT first_name FROM local_producers',
      'SELECT last_name FROM local_producers',
      'SELECT phone FROM local_producers',
      'SELECT payload_json FROM outbox_entries',
      'SELECT label FROM local_commerce',
      'SELECT producer_name FROM local_commerce',
    ]) {
      final v = await raw(db, sql);
      expect(v.startsWith(LocalCipher.prefix), isTrue, reason: sql);
    }
    final p = (await db.allProducers()).single;
    expect('${p.firstName} ${p.lastName} ${p.phone}', 'Awa Diop 771234567');
    expect((await db.pendingOutbox()).single.payloadJson, contains('PA-9'));
    expect((await db.allCommerce()).single.producerName, 'Awa Diop');
    await db.close();
  });

  test('recherche dans la file chiffrée : annulation par contenu', () async {
    LocalCipher.useKey(key);
    final db = AppDatabase(NativeDatabase.memory());
    await seedPlain(db);
    await db.enqueueOutbox(
      clientMutationId: 'me-campaign:L-1',
      entity: 'me_campaign',
      operation: 'create',
      payloadJson: '{"localId":"L-1"}',
    );

    expect(await db.cancelPendingContaining('PA-9'), 1);
    expect(await db.cancelPendingCampaign('L-1'), 1);
    expect(await db.pendingOutbox(), isEmpty);
    await db.close();
  });

  test('base v7 en clair : chiffrée à la mise à jour, sans perte', () async {
    final dir = await Directory.systemTemp.createTemp('mbay_cipher');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/app.sqlite');

    // Ancienne version : pas de clé, valeurs en clair, schéma 7.
    var db = AppDatabase(NativeDatabase(file));
    await seedPlain(db);
    await db.customStatement('PRAGMA user_version = 7');
    expect(await raw(db, 'SELECT first_name FROM local_producers'), 'Awa');
    await db.close();

    LocalCipher.useKey(key);
    db = AppDatabase(NativeDatabase(file));
    final p = (await db.allProducers()).single;
    expect(p.firstName, 'Awa');
    expect(await raw(db, 'PRAGMA user_version'), '8');
    expect(
        (await raw(db, 'SELECT first_name FROM local_producers'))
            .startsWith(LocalCipher.prefix),
        isTrue);
    expect(
        (await raw(db, 'SELECT payload_json FROM outbox_entries'))
            .contains('1234567890123'),
        isFalse,
        reason: 'CNI de la file plus lisible dans le fichier');
    expect((await db.pendingOutbox()).single.payloadJson,
        contains('1234567890123'));
    await db.close();

    // Réouverture : rien n'est chiffré deux fois.
    db = AppDatabase(NativeDatabase(file));
    expect((await db.allProducers()).single.lastName, 'Diop');
    expect((await db.allCommerce()).single.label, 'Oignon 50 kg');
    await db.close();
  });
}
