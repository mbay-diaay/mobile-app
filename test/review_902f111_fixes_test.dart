import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/modules/producer_space/my_plots.dart';
import 'package:mbay_diaay/app/modules/producer_space/space_data.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/auth_service.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/outbox_service.dart';
import 'package:mbay_diaay/app/services/producer_me_service.dart';
import 'package:mbay_diaay/app/services/producers_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://offline.test');

  bool refuseName = false;
  bool failStart = false;
  final campaigns = <Map<String, dynamic>>[];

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
            path == '/me/producer' ||
            path == '/me/plots')) {
      if (path == '/me/summary') {
        return {
          'producer': {'producerName': 'Awa', 'producerId': 'prod-A'},
        };
      }
      if (path == '/me/producer') {
        return {'village': 'Mboro', 'missing': <String>[]};
      }
      return <Map<String, dynamic>>[];
    }
    if (method == 'POST' && path == '/me/campaigns') {
      if (refuseName) {
        throw const ApiException(
          'VALIDATION',
          'Nom de période refusé',
          status: 400,
        );
      }
      final created = {
        'id': 'camp-srv-${campaigns.length + 1}',
        'name': (body as Map)['name'],
        'startDate': body['startDate'],
        'endDate': body['endDate'],
        'status': 'planifiée',
        'kind': 'personnelle',
      };
      campaigns.add(created);
      return created;
    }
    if (method == 'PATCH' && path.contains('/status')) {
      if (failStart) {
        throw const ApiException('START_FAILED', 'Démarrage impossible',
            status: 500);
      }
      return {'ok': true};
    }
    if (method == 'POST') return {'id': 'srv-1'};
    return {'ok': true};
  }
}

Future<void> _boot(_FakeApi api, AppDatabase db) async {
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
}

Future<void> _loginProducer() async {
  final session = Get.find<SessionService>();
  await session.setAppRole(AppRole.producer);
  await session.adoptProducerAccount('prod-A');
  await session.saveProducerUser(const AuthUser(
    id: 'prod-A',
    email: 'a@test',
    name: 'Awa',
    role: AuthUser.producerRole,
  ));
}

Plot _surveyed(SessionService session, String label) {
  return Plot(
    session.nextPlotCode(),
    '0,20 ha',
    'Cultures à déclarer',
    'Relevée',
    AppColors.blueSoft,
    AppColors.blueInk,
    clientId: session.newPlotClientId(),
    areaHa: 0.2,
    label: label,
  );
}

Future<void> _closeGet(AppDatabase db) async {
  if (Get.isRegistered<NetworkService>()) {
    Get.find<NetworkService>().onClose();
  }
  if (Get.isRegistered<OutboxService>()) {
    Get.find<OutboxService>().onClose();
  }
  Get.reset();
  await db.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('deux relevés séparés par un redémarrage donnent deux parcelles',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    Get.find<NetworkService>().online.value = false;

    final owner = MyPlots.owner();
    var session = Get.find<SessionService>();
    await session.bumpPlotSeqFromStore();
    final first = _surveyed(session, 'Nord');
    await session.addPlot(owner, first, first.areaHa);

    // Redémarrage simulé : nouveau SessionService, même Drift.
    Get.delete<SessionService>(force: true);
    session = SessionService();
    await session.init();
    Get.put<SessionService>(session, permanent: true);
    await session.restoreProducerSpace();
    await session.bumpPlotSeqFromStore();

    final second = _surveyed(session, 'Sud');
    expect(second.localId, isNot(first.localId));
    expect(second.code, isNot(first.code));
    await session.addPlot(MyPlots.owner(), second, second.areaHa);

    final rows = await db.plotsForOwner('MOI',
        accountId: 'prod-A', includeUnassigned: true);
    expect(rows, hasLength(2));
    expect(rows.map((r) => r.clientId).toSet(), hasLength(2));
    expect(MyPlots.list(), hasLength(2));
  });

  test('une parcelle serveur reste classée serveur après persistance',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi();
    await _boot(api, db);
    await _loginProducer();
    final session = Get.find<SessionService>();

    await session.addPlot(
      MyPlots.owner(),
      Plot(
        session.nextPlotCode(),
        '0,30 ha',
        'Cultures à déclarer',
        'Relevée',
        AppColors.blueSoft,
        AppColors.blueInk,
        clientId: session.newPlotClientId(),
        areaHa: 0.3,
      ),
      0.3,
    );
    await session.persistServerMyPlots([
      {
        'id': 'plot-srv',
        'code': 'PA-SRV',
        'landmark': 'Coop',
        'areaHa': 0.4,
      }
    ]);

    expect(MyPlots.list().any((p) => p.remoteId == 'plot-srv'), isFalse);
    expect(MyPlots.registered().any((p) => p.remoteId == 'plot-srv'), isTrue);
    expect(MyPlots.list(), hasLength(1));
    expect(MyPlots.registered().single.origin, 'server');
  });

  test('une période refusée disparaît de l écran et de la file', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi()..refuseName = true;
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    await expectLater(
      space.addCampaign(
        name: 'Nom interdit',
        startDate: '2026-12-01',
        endDate: '2027-06-01',
      ),
      throwsA(isA<ApiException>()),
    );
    expect(space.campaigns.where((c) => c.name == 'Nom interdit'), isEmpty);
    final pending =
        (await db.unfinishedOutbox()).where((e) => e.entity == 'me_campaign');
    expect(pending, isEmpty);

    await space.load();
    expect(space.campaigns.where((c) => c.name == 'Nom interdit'), isEmpty);
  });

  test('un démarrage échoué n est pas annoncé comme réussi', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => _closeGet(db));
    final api = _FakeApi()..failStart = true;
    await _boot(api, db);
    await _loginProducer();
    final space = ProducerSpace();
    Get.put(space);

    final created = await space.addCampaign(
      name: 'Oignon 2027',
      startDate: '2026-12-01',
      endDate: '2027-06-01',
      startNow: true,
    );
    expect(created.running, isFalse);
    expect(created.status, isNot('en cours'));
    final startRetry = (await db.unfinishedOutbox())
        .where((e) => e.entity == 'me_campaign' && e.operation == 'status');
    expect(startRetry, isNotEmpty);

    await space.load();
    final again = space.campaigns.firstWhere((c) => c.name == 'Oignon 2027');
    expect(again.running, isFalse);
  });
}
