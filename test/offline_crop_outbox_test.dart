import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/local/crop_plan_codec.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/services/outbox_retry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('codec cultures : aller-retour Drift', () {
    final crop = Crop('To', 'Tomate', 'Roma', AppColors.lime, AppColors.forest,
        AppColors.forest, 60,
        quantity: 12, unit: 'kg')
      ..remoteId = 'c1';
    final back = cropFromJson(cropToJson(crop));
    expect(back.name, 'Tomate');
    expect(back.variety, 'Roma');
    expect(back.share, 60);
    expect(back.quantity, 12);
    expect(back.remoteId, 'c1');
  });

  test('backoff outbox : croissant puis plafonné', () {
    expect(OutboxRetry.delayFor(0), Duration.zero);
    expect(OutboxRetry.delayFor(1), const Duration(seconds: 2));
    expect(OutboxRetry.delayFor(2), const Duration(seconds: 4));
    expect(OutboxRetry.delayFor(8), const Duration(seconds: 60));
    expect(OutboxRetry.isTransient('ApiException NETWORK hors ligne'), isTrue);
    expect(OutboxRetry.isTransient('WAIT: parcelle'), isTrue);
    expect(OutboxRetry.isTransient('VALIDATION_ERROR'), isFalse);
    expect(
        OutboxRetry.isLegacyCommerceMissing(
            'commerce', '404 NOT_FOUND /commerce/entries'),
        isFalse);
    expect(
        OutboxRetry.isMissingWriteRoute(
            'commerce', '404 NOT_FOUND /commerce/entries'),
        isTrue);
    expect(OutboxRetry.isMissingWriteRoute('crops', '404 NOT_FOUND /crops'),
        isTrue);
    expect(OutboxRetry.isTransient('WAIT: Cultures producteur'), isTrue);
  });

  test('Drift v5 : cultures et parcelle producteur survivent', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await db.upsertPlot(LocalPlotsCompanion.insert(
      clientId: 'PA-0099',
      ownerClientId: 'MOI',
      code: 'PA-0099',
      areaHa: const Value(0.25),
      contourJson: const Value('[[14.7,-17.4],[14.71,-17.4],[14.71,-17.41]]'),
      updatedAt: DateTime.now(),
    ));
    await db.upsertCropPlan(LocalCropPlansCompanion.insert(
      plotCode: 'PA-0099',
      season: 0,
      cropsJson: Value(jsonEncode([
        {
          'short': 'To',
          'name': 'Tomate',
          'variety': 'Roma',
          'share': 100,
        }
      ])),
      ownerClientId: const Value('MOI'),
      updatedAt: DateTime.now(),
    ));

    final plots = await db.plotsForOwner('MOI');
    expect(plots, hasLength(1));
    expect(plots.first.areaHa, 0.25);
    expect(plots.first.contourJson, contains('14.7'));

    final plans = await db.cropPlansForPlot('PA-0099');
    expect(plans, hasLength(1));
    expect(plans.first.syncStatus, 'pending');
    final crops =
        cropsFromJsonList(jsonDecode(plans.first.cropsJson) as List<dynamic>);
    expect(crops.single.name, 'Tomate');
    expect(crops.single.share, 100);

    await db.markCropPlansSynced('PA-0099');
    expect((await db.cropPlansForPlot('PA-0099')).first.syncStatus, 'synced');

    await db.clearAccount(producerSession: true, accountId: '');
    expect(await db.allPlots(), isEmpty);
    expect(await db.allCropPlans(), isEmpty);
  });

  test('outbox : upsert, backoff et compteurs pending/error/dead', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await db.enqueueOutbox(
      clientMutationId: 'crops:PA-0099',
      entity: 'crops',
      operation: 'sync',
      payloadJson: '{"plotCode":"PA-0099"}',
    );
    await db.upsertPendingOutbox(
      clientMutationId: 'crops:PA-0099',
      entity: 'crops',
      operation: 'sync',
      payloadJson: '{"plotCode":"PA-0099","v":2}',
    );
    final pending = await db.pendingOutbox();
    expect(pending, hasLength(1));
    expect(pending.first.payloadJson, contains('"v":2'));

    await db.markOutbox(pending.first.id,
        status: 'error',
        error: 'attempt=1|VALIDATION',
        attempts: 1,
        nextAttemptAt: DateTime.now().add(const Duration(seconds: 4)));
    final err = (await db.unfinishedOutbox()).first;
    expect(err.status, 'error');
    expect(err.attempts, 1);
    expect(err.nextAttemptAt, isNotNull);

    await db.markOutbox(err.id,
        status: 'dead', error: 'Trop de tentatives (5)', attempts: 5);
    expect((await db.unfinishedOutbox()).first.status, 'dead');
    expect(await db.pendingOutbox(), isEmpty);
  });

  test('ordre de flush : producteur, parcelle, cultures', () {
    int rank(String entity, String op) {
      if (entity == 'producer' && op == 'create') return 0;
      if (entity == 'plot' && op == 'create') return 1;
      if (entity == 'plot' && op == 'validate') return 2;
      if (entity == 'crops') return 3;
      return 4;
    }

    final items = [
      ('crops', 'sync'),
      ('plot', 'create'),
      ('producer', 'create'),
      ('commerce', 'create'),
    ]..sort((a, b) => rank(a.$1, a.$2).compareTo(rank(b.$1, b.$2)));
    expect(items.map((e) => e.$1).toList(),
        ['producer', 'plot', 'crops', 'commerce']);
  });
}
