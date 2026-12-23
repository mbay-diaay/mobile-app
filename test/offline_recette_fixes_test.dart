import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_theme.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/modules/shell/profile.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/locale_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:mbay_diaay/app/services/tenant_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  final calls = <String>[];
  bool campaignConflict = false;
  List<Map<String, dynamic>> campaigns = [];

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
    calls.add('$method $path');
    if (method == 'GET' && path == '/me') {
      return {
        'id': 'prod-A',
        'name': 'Awa',
        'role': 'producteur',
        'scoopId': 'scoop-1',
      };
    }
    if (method == 'GET' && path == '/me/campaigns') return campaigns;
    if (method == 'GET' &&
        (path == '/me/summary' ||
            path == '/me/expenses' ||
            path == '/me/sales' ||
            path == '/me/credits' ||
            path == '/me/plans' ||
            path == '/me/producer')) {
      if (path == '/me/summary') {
        return {
          'producer': {'producerName': 'Awa', 'producerId': 'prod-A'},
          'expensesFcfa': 305734,
        };
      }
      if (path == '/me/producer') {
        return {'village': 'Mboro', 'missing': <String>[]};
      }
      return <Map<String, dynamic>>[];
    }
    if (method == 'POST' && path == '/me/campaigns') {
      if (campaignConflict) {
        throw const ApiException(
          'CAMPAIGN_EXISTS',
          'Une campagne porte déjà ce nom',
          status: 409,
        );
      }
      return {
        'id': 'camp-srv',
        'name': (body as Map)['name'],
        'startDate': body['startDate'],
        'endDate': body['endDate'],
        'status': 'planifiée',
        'kind': 'personnelle',
      };
    }
    if (method == 'POST') return {'id': 'srv-1'};
    if (method == 'PATCH') return {'ok': true};
    return {'ok': true};
  }
}

Future<void> _boot(_FakeApi api, AppDatabase db,
    {Map<String, Object> prefs = const {}}) async {
  Get.testMode = true;
  Get.reset();
  SharedPreferences.setMockInitialValues(prefs);
  Get.put<AppDatabase>(db, permanent: true);
  Get.put<ApiClient>(api, permanent: true);
  Get.put(NetworkService(), permanent: true);
  Get.find<NetworkService>().online.value = true;
  final session = SessionService();
  await session.init();
  Get.put<SessionService>(session, permanent: true);
  Get.put(ProducersService(client: api), permanent: true);
  Get.put(ProducerMeService(client: api), permanent: true);
  Get.put(AuthService(), permanent: true);
  Get.put(OutboxService(db: db, client: api), permanent: true);
  Get.put(TenantService(), permanent: true);
  Get.put(await LocaleService().init(), permanent: true);
  Get.addTranslations(AppTranslations().keys);
  Get.locale = const Locale('fr', 'SN');
}

Future<void> _loginProducer() async {
  final session = Get.find<SessionService>();
  session.appRole.value = AppRole.producer;
  await session.adoptProducerAccount('prod-A');
  await session.saveProducerUser(const AuthUser(
    id: 'prod-A',
    email: 'a@test',
    name: 'Awa',
    role: AuthUser.producerRole,
  ));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(Get.reset);

  test('double soumission d’une création de campagne : une seule entrée',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      if (Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().onClose();
      }
      await db.close();
    });
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    Get.find<NetworkService>().online.value = false;
    final space = ProducerSpace();
    Get.put(space);

    final results = await Future.wait([
      space
          .addCampaign(
            name: 'Recette campagne unique',
            startDate: '2026-12-23',
            endDate: '2027-06-23',
          )
          .then((_) => true, onError: (_) => false),
      space
          .addCampaign(
            name: 'Recette campagne unique',
            startDate: '2026-12-23',
            endDate: '2027-06-23',
          )
          .then((_) => true, onError: (_) => false),
    ]);
    expect(results.where((ok) => ok), hasLength(1));
    expect(space.campaigns.where((c) => c.name == 'Recette campagne unique'),
        hasLength(1));
    final creates = (await db.unfinishedOutbox())
        .where((e) => e.entity == 'me_campaign' && e.operation == 'create');
    expect(creates, hasLength(1));
  });

  test('409 CAMPAIGN_EXISTS : entrée rapprochée et marquée envoyée', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      if (Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().onClose();
      }
      await db.close();
    });
    final api = _FakeApi()
      ..campaignConflict = true
      ..campaigns = [
        {
          'id': 'camp-srv-9',
          'name': 'Recette 23 dec hors ligne',
          'startDate': '2026-12-23',
          'endDate': '2027-06-23',
          'status': 'planifiée',
          'kind': 'personnelle',
        }
      ];
    await _boot(api, db);
    await _loginProducer();
    await Get.find<OutboxService>().enqueueGeneric(
      entity: 'me_campaign',
      operation: 'create',
      payload: {
        'localId': 'local:camp-dup',
        'body': {
          'name': 'Recette 23 dec hors ligne',
          'startDate': '2026-12-23',
          'endDate': '2027-06-23',
        },
      },
      clientMutationId: 'local:camp-dup',
    );
    await Get.find<OutboxService>().flush();
    expect((await db.outboxByMutationId('local:camp-dup'))?.status, 'sent');
    expect(
        Get.find<SessionService>().remoteIdOf('local:camp-dup'), 'camp-srv-9');
  });

  test('entrée dead CAMPAIGN_EXISTS rapprochée au flush suivant', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      if (Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().onClose();
      }
      await db.close();
    });
    final api = _FakeApi()
      ..campaigns = [
        {
          'id': 'camp-srv-dead',
          'name': 'Recette 23 dec hors ligne',
          'startDate': '2026-12-23',
          'endDate': '2027-06-23',
        }
      ];
    await _boot(api, db);
    await _loginProducer();
    await db.enqueueOutbox(
      clientMutationId: 'local:camp-dead',
      entity: 'me_campaign',
      operation: 'create',
      payloadJson: jsonEncode({
        '_account': 'prod-A',
        'localId': 'local:camp-dead',
        'body': {
          'name': 'Recette 23 dec hors ligne',
          'startDate': '2026-12-23',
          'endDate': '2027-06-23',
        },
      }),
      accountId: 'prod-A',
    );
    final row = await db.outboxByMutationId('local:camp-dead');
    await db.markOutbox(row!.id,
        status: 'dead',
        error:
            'attempt=5|ApiException(CAMPAIGN_EXISTS, 409, Une campagne porte déjà ce nom)',
        attempts: 5);
    await Get.find<OutboxService>().flush();
    expect((await db.outboxByMutationId('local:camp-dead'))?.status, 'sent');
  });

  test('charge locale déjà reçue n’est pas recomptée avec sa copie serveur',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      if (Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().onClose();
      }
      await db.close();
    });
    final api = _FakeApi();
    final snap = jsonEncode({
      'summary': {
        'producer': {'producerName': 'Awa', 'producerId': 'prod-A'},
        'expensesFcfa': 305734,
      },
      'expenses': [
        {
          'id': 'srv-1250',
          'amountFcfa': 1250,
          'category': 'intrants',
          'crop': 'Tomate',
          'label': 'Intrants',
          'expenseDate': '2026-12-23',
        },
        {
          'id': 'local:exp-1250',
          'amountFcfa': 1250,
          'category': 'intrants',
          'crop': 'Tomate',
          'label': 'Intrants',
          'expenseDate': '2026-12-23',
        },
        {
          'id': 'local:exp-8888',
          'amountFcfa': 8888,
          'category': 'autre',
          'crop': 'Tomate',
          'label': 'RECETTE-2312-CHARGE',
          'expenseDate': '2026-12-23',
        },
      ],
      'sales': <Map<String, dynamic>>[],
      'credits': <Map<String, dynamic>>[],
      'plans': <Map<String, dynamic>>[],
      'campaigns': <Map<String, dynamic>>[],
    });
    await _boot(api, db, prefs: {
      'producer_space_snapshot_v1_prod-A': snap,
    });
    await _loginProducer();
    await db.enqueueOutbox(
      clientMutationId: 'local:exp-8888',
      entity: 'me_expense',
      operation: 'create',
      payloadJson: jsonEncode({
        '_account': 'prod-A',
        'localId': 'local:exp-8888',
        'body': {
          'label': 'RECETTE-2312-CHARGE',
          'amountFcfa': 8888,
          'expenseDate': '2026-12-23',
          'crop': 'Tomate',
          'category': 'autre',
        },
      }),
      accountId: 'prod-A',
    );
    Get.find<NetworkService>().online.value = false;
    final space = ProducerSpace();
    await space.load();
    expect(space.expenses.where((e) => e.amount == 1250), hasLength(1));
    expect(space.expenses.any((e) => e.label == 'RECETTE-2312-CHARGE'), isTrue);
    expect(space.expensesTotal.value, 1250 + 8888);
  });

  test('total finance hors ligne après relance égal à la somme des charges',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      if (Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().onClose();
      }
      await db.close();
    });
    final api = _FakeApi();
    final snap = jsonEncode({
      'summary': {
        'producer': {'producerName': 'Awa', 'producerId': 'prod-A'},
        'expensesFcfa': 305734,
        'salesFcfa': 0,
        'salesPaidFcfa': 0,
        'salesPending': 0,
        'salesRefused': 0,
      },
      'expenses': [
        for (var i = 0; i < 9; i++)
          {
            'id': 'exp-$i',
            'amountFcfa': 33970,
            'category': 'intrants',
            'crop': 'Tomate',
            'expenseDate': '2026-12-01',
          },
        {
          'id': 'local:exp-1250',
          'amountFcfa': 1250,
          'category': 'intrants',
          'crop': 'Tomate',
          'label': 'Recette total local',
          'expenseDate': '2026-12-23',
        },
      ],
      'sales': <Map<String, dynamic>>[],
      'credits': <Map<String, dynamic>>[],
      'plans': <Map<String, dynamic>>[],
      'campaigns': <Map<String, dynamic>>[],
    });
    await _boot(api, db, prefs: {
      'producer_space_snapshot_v1_prod-A': snap,
    });
    await _loginProducer();
    Get.find<NetworkService>().online.value = false;
    final space = ProducerSpace();
    await space.load();
    expect(space.expenses, hasLength(10));
    expect(space.expensesTotal.value, 9 * 33970 + 1250);
    expect(space.expensesTotal.value, isNot(305734));
  });

  testWidgets('accès à la file depuis le profil producteur', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      if (Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().onClose();
      }
      await db.close();
    });
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.light,
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      home: const ProfileTab(),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Synchronisation'), findsOneWidget);
    if (Get.isRegistered<OutboxService>()) {
      Get.find<OutboxService>().onClose();
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
