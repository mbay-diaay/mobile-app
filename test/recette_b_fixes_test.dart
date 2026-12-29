import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/producer_seed.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/modules/survey/crops.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('B1. 5xx, 408 et 429 sont des pannes, pas des refus', () {
    expect(const ApiException('HTTP_503', '', status: 503).isRetryable, isTrue);
    expect(const ApiException('HTTP_502', '', status: 502).isRetryable, isTrue);
    expect(const ApiException('HTTP_408', '', status: 408).isRetryable, isTrue);
    expect(const ApiException('HTTP_429', '', status: 429).isRetryable, isTrue);
    expect(const ApiException('NETWORK', 'coupure').isRetryable, isTrue);
    expect(
        const ApiException('FORBIDDEN', '', status: 403).isRetryable, isFalse);
    expect(
        const ApiException('VALIDATION', '', status: 400).isRetryable, isFalse);
  });

  test('B5. le seed producteur n’expose plus de mot de passe', () {
    expect(ProducerSeed.phone, isNotEmpty);
    expect(ProducerSeed.id, 'seed-producer');
  });

  test('B7. les saisons suivent l’année courante', () {
    final year = DateTime.now().year;
    expect(cropSeasonLabels(), [
      'Campagne horticole $year',
      'Contre-saison $year',
    ]);
    expect(cropSeasonShortLabels(), [
      'Horticole $year',
      'Contre-saison $year',
    ]);
  });

  test('B3. réponse perdue : la vente de la page 2 n’est pas renvoyée',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() async {
      if (Get.isRegistered<NetworkService>()) {
        Get.find<NetworkService>().onClose();
      }
      if (Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().onClose();
      }
      Get.reset();
      await db.close();
    });
    final api = _PagedSalesApi();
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
    Get.put(ProducerMeService(client: api), permanent: true);
    Get.put(OutboxService(db: db, client: api), permanent: true);
    Get.addTranslations(AppTranslations().keys);
    Get.locale = const Locale('fr', 'SN');
    await session.setAppRole(AppRole.producer);
    await session.adoptProducerAccount('prod-A');
    await session.saveProducerUser(const AuthUser(
      id: 'prod-A',
      email: 'a@test',
      name: 'Awa',
      role: 'producteur',
    ));
    final space = ProducerSpace();
    Get.put(space);

    api.loseReply = true;
    await space.addSale({
      'crop': 'Tomate',
      'quantityKg': 12,
      'pricePerKgFcfa': 300,
      'paidFcfa': 3600,
      'saleDate': '2026-12-25',
    });
    expect(api.salePosts, 1);
    expect(api.storedSales, hasLength(101));

    final outbox = Get.find<OutboxService>();
    for (var i = 0; i < 40 && outbox.flushing.value; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    for (final e in await db.pendingOutbox()) {
      await db.markOutbox(e.id, status: 'pending', clearNextAttempt: true);
    }
    await outbox.flush();
    expect(api.salePosts, 1);
    expect(
      api.storedSales.where((s) => s['crop'] == 'Tomate'),
      hasLength(1),
    );
  });
}

class _PagedSalesApi extends ApiClient {
  _PagedSalesApi() : super(baseUrl: 'http://offline.test') {
    for (var i = 0; i < 100; i++) {
      storedSales.add({
        'id': 'sale-old-$i',
        'crop': 'Oignon',
        'quantityKg': 1,
        'pricePerKgFcfa': 100,
        'saleDate': '2026-01-01',
      });
    }
  }

  bool loseReply = false;
  int salePosts = 0;
  final storedSales = <Map<String, dynamic>>[];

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
    if (method == 'GET' && path == '/me') {
      return {
        'id': 'prod-A',
        'role': 'producteur',
        'scoopId': 'scoop-1',
      };
    }
    if (method == 'GET' && path == '/me/sales') {
      final page = (query?['page'] as num?)?.toInt() ?? 1;
      final limit = (query?['limit'] as num?)?.toInt() ?? 100;
      final start = (page - 1) * limit;
      final slice = start >= storedSales.length
          ? const <Map<String, dynamic>>[]
          : storedSales.sublist(
              start,
              start + limit > storedSales.length
                  ? storedSales.length
                  : start + limit,
            );
      final pages = (storedSales.length / limit).ceil().clamp(1, 999);
      return {
        'items': slice,
        'page': page,
        'pages': pages,
        'total': storedSales.length,
      };
    }
    if (method == 'GET' &&
        (path == '/me/expenses' ||
            path == '/me/credits' ||
            path == '/me/plans' ||
            path == '/me/campaigns')) {
      return {'items': <Map<String, dynamic>>[], 'pages': 1, 'total': 0};
    }
    if (method == 'GET' && path == '/me/summary') {
      return {
        'producer': {'producerName': 'Awa', 'producerId': 'prod-A'},
      };
    }
    if (method == 'GET' && path == '/me/producer') {
      return {'village': 'Mboro', 'missing': <String>[]};
    }
    if (method == 'POST' && path == '/me/sales') {
      salePosts++;
      final saved = {
        'id': 'sale-new',
        ...Map<String, dynamic>.from(body as Map),
        'validationStatus': 'à valider',
      };
      storedSales.add(saved);
      if (loseReply) {
        loseReply = false;
        throw const ApiException('HTTP_502', '', status: 502);
      }
      return saved;
    }
    if (method == 'POST') return {'id': 'srv-1'};
    return {'ok': true};
  }
}
