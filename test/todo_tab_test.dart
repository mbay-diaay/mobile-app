import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/shell/todo.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Session sans serveur.
class _Session extends SessionService {
  @override
  bool get isDemoSeed => true;
}

void main() {
  testWidgets('Toucher une personne fait choisir la tâche', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await Get.deleteAll(force: true);
    final session = Get.put<SessionService>(_Session());
    session.usingDemoCatalog.value = false;
    final sample = MockData.producers.first;
    session.producers.assignAll([
      sample.copyWith(missing: ['CNI'])
    ]);
    session.plots.clear();
    Get.put(TodoController());

    await tester.pumpWidget(GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('fr', 'SN'),
      fallbackLocale: const Locale('fr', 'SN'),
      home: const Scaffold(body: TodoTab()),
    ));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text(sample.name));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(tester.takeException(), isNull);
    expect(find.text('todo.pick'.tr), findsOneWidget);
    // Sur la carte et dans la feuille de choix.
    expect(find.text('Manque : CNI'), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    await Get.deleteAll(force: true);
  });
}
