import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/modules/producer/new_producer.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/network_service.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Session extends SessionService {
  @override
  bool get isDemoSeed => true;
}

/// Serveur injoignable : le formulaire se rabat sur sa liste gardée.
class _OfflineClient extends ApiClient {
  _OfflineClient() : super(baseUrl: 'http://localhost');

  @override
  Future<dynamic> get(String path,
          {Map<String, dynamic>? query, bool auth = true}) async =>
      throw const ApiException('NETWORK', 'hors ligne');
}

class _Network extends NetworkService {
  @override
  void onInit() {}
}

void main() {
  // Nom de GIE long et police un peu agrandie : le champ grandit au lieu de déborder.
  testWidgets(
      'formulaire nouveau producteur sans débordement avec un long nom de GIE',
      (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final overflows = <String>[];
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      overflows.add('${details.exception}');
      report?.call(details);
    };
    addTearDown(() => FlutterError.onError = report);
    SharedPreferences.setMockInitialValues({});
    Get.put<SessionService>(_Session());
    Get.put<NetworkService>(_Network());
    Get.put<ApiClient>(_OfflineClient());
    Get.put(NewProducerController()).org.value =
        'GIE des maraîchères de Notto Gouye Diama et environs';
    await tester.pumpWidget(GetMaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(
                size: Size(360, 800), textScaler: TextScaler.linear(1.2)),
            child: const NewProducerView())));
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('Notto Gouye'), findsOneWidget);
    // Le champ GIE contient tout le nom : il dépasse les 62 px de base.
    final name = find.textContaining('Notto Gouye');
    final field =
        find.ancestor(of: name, matching: find.byType(Container)).first;
    expect(tester.getSize(field).height,
        greaterThanOrEqualTo(tester.getSize(name).height + 20));
    expect(overflows, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    Get.reset();
  });
}
