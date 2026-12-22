import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/services/outbox_retry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('édition fiche et parcelle : file locale survit', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await db.upsertProducer(LocalProducersCompanion.insert(
      clientId: 'PR-1',
      code: 'PR-1',
      firstName: 'Awa',
      lastName: 'Diop',
      village: const Value('Mboro'),
      updatedAt: DateTime.now(),
    ));
    await db.enqueueOutbox(
      clientMutationId: 'producer-update:PR-1',
      entity: 'producer',
      operation: 'update',
      payloadJson: jsonEncode({
        'clientCode': 'PR-1',
        'firstName': 'Awa',
        'village': 'Notto',
      }),
    );
    await db.upsertPlot(LocalPlotsCompanion.insert(
      clientId: 'PA-1',
      ownerClientId: 'PR-1',
      code: 'PA-1',
      areaHa: const Value(0.4),
      updatedAt: DateTime.now(),
    ));
    await db.enqueueOutbox(
      clientMutationId: 'plot-update:PA-1',
      entity: 'plot',
      operation: 'update',
      payloadJson: jsonEncode({
        'plotClientId': 'PA-1',
        'body': {'name': 'Nord', 'areaHa': 0.4},
      }),
    );

    expect((await db.allProducers()).single.village, 'Mboro');
    expect(await db.pendingOutbox(), hasLength(2));
    expect((await db.plotsForOwner('PR-1')).single.areaHa, 0.4);
  });

  test('suppression parcelle jamais envoyée : outbox annulée', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.enqueueOutbox(
      clientMutationId: 'plot-create-1',
      entity: 'plot',
      operation: 'create',
      payloadJson: '{"clientId":"PA-DEL"}',
    );
    expect(await db.pendingOutbox(), hasLength(1));
    await db.deletePlot('PA-DEL');
    final n = await db.cancelPendingContaining('PA-DEL');
    expect(n, 1);
    expect(await db.pendingOutbox(), isEmpty);
  });

  test('cultures producteur : 404 reste une attente, pas un skip', () {
    expect(
        OutboxRetry.isMissingWriteRoute(
            'crops', 'WAIT: Cultures producteur /me/crops'),
        isFalse);
    expect(
        OutboxRetry.isTransient(
            'WAIT: Cultures producteur gardées en local (route /me/crops absente)'),
        isTrue);
    expect(OutboxRetry.isLegacyCommerceMissing('commerce', '404'), isFalse);
  });

  test('commerce, charges et ventes : 404 ne skip plus', () {
    expect(
        OutboxRetry.isMissingWriteRoute(
            'commerce', 'ApiException(NOT_FOUND, 404, )'),
        isTrue);
    expect(
        OutboxRetry.isMissingWriteRoute(
            'me_expense', 'HTTP_404 NOT_FOUND /me/expenses'),
        isTrue);
    expect(
        OutboxRetry.isMissingWriteRoute('me_sale', '404 NOT_FOUND /me/sales'),
        isTrue);
  });

  test('correction et dossier : mutations restent pending', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.enqueueOutbox(
      clientMutationId: 'corr-1',
      entity: 'correction',
      operation: 'create',
      payloadJson: '{"clientCode":"PR-1","motif":"tel"}',
    );
    await db.enqueueOutbox(
      clientMutationId: 'local:dossier',
      entity: 'dossier',
      operation: 'create',
      payloadJson: '{"draft":{"firstName":"Awa"}}',
    );
    await db.enqueueOutbox(
      clientMutationId: 'me-plan:local:1',
      entity: 'me_plan',
      operation: 'create',
      payloadJson: '{"body":{"campaign":"Hivernage"}}',
    );
    final rows = await db.unfinishedOutbox();
    expect(rows.map((e) => e.entity),
        containsAll(['correction', 'dossier', 'me_plan']));
    expect(rows.every((e) => e.status == 'pending'), isTrue);
  });

  test('archive fiche : flag persisté Drift', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.upsertProducer(LocalProducersCompanion.insert(
      clientId: 'PR-2',
      code: 'PR-2',
      firstName: 'Aliou',
      lastName: 'Ba',
      archived: const Value(true),
      updatedAt: DateTime.now(),
    ));
    expect((await db.allProducers()).single.archived, isTrue);
  });

  test('ordre de flush : update fiche avant parcelle', () {
    int rank(String entity, String op) {
      if (entity == 'producer' && op == 'create') return 0;
      if (entity == 'producer' && op == 'update') return 1;
      if (entity == 'plot' && op == 'create') return 2;
      if (entity == 'plot' && (op == 'update' || op == 'validate')) return 3;
      if (entity == 'crops') return 4;
      return 7;
    }

    final items = [
      ('crops', 'sync'),
      ('plot', 'create'),
      ('producer', 'update'),
      ('producer', 'create'),
    ]..sort((a, b) => rank(a.$1, a.$2).compareTo(rank(b.$1, b.$2)));
    expect(items.map((e) => '${e.$1}/${e.$2}').toList(), [
      'producer/create',
      'producer/update',
      'plot/create',
      'crops/sync',
    ]);
  });
}
