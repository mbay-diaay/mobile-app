import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/data/models.dart';
import 'package:mbay_diaay/app/modules/producer/producer_detail.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sample_data.dart';

/// Session sans serveur : un technicien qui peut modifier, sans les alertes.
class _Session extends SessionService {
  @override
  bool can(String permission) =>
      permission != 'alert.manage' && permission != 'quality.review';

  @override
  Future<void> loadPlots(Producer p) async {}
}

void main() {
  for (final width in [360.0, 430.0]) {
    testWidgets('fiche producteur lisible en ${width.toInt()} px',
        (tester) async {
      tester.view.physicalSize = Size(width * 3, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      Get.put<SessionService>(_Session());
      Get.put(ProducerDetailController(producer: SampleData.producers[5]));
      await tester.pumpWidget(const GetMaterialApp(home: ProducerDetailView()));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      expect(find.text('Coopérative'), findsWidgets);
      expect(find.text('GIE'), findsWidgets);
      expect(find.text('Modifier'), findsOneWidget);
      expect(find.text('IDENTITÉ'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
      Get.reset();
    });
  }
}
