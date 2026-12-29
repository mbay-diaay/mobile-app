import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/models.dart';
import 'package:mbay_diaay/app/modules/survey/survey_done.dart';
import 'package:mbay_diaay/app/widgets/buttons.dart';

import 'support/sample_data.dart';

void main() {
  Future<void> open(WidgetTester tester, List<LatLng> contour) async {
    tester.view.physicalSize = const Size(1125, 2001);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // Les tests n'ont pas de réseau : on ignore les seules tuiles de carte non chargées.
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      if (!'${details.exception}'.contains('openstreetmap')) {
        report?.call(details);
      }
    };
    addTearDown(() => FlutterError.onError = report);
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
    Get.to(() => const SurveyDoneView(), arguments: {
      'owner': SampleData.producers.first,
      'plot': const Plot('PA-0001', '0,50 ha', '—', 'Relevée',
          AppColors.blueSoft, AppColors.blueInk,
          areaHa: .5),
      'contour': contour,
    });
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
  }

  testWidgets('Contour relevé : valider ou reprendre, avec confirmation',
      (tester) async {
    await open(tester, const [
      LatLng(15.148, -16.961),
      LatLng(15.149, -16.961),
      LatLng(15.149, -16.960),
    ]);
    expect(tester.takeException(), isNull);
    expect(find.byType(SwipeCta), findsOneWidget);
    expect(find.text('Glissez pour valider'), findsOneWidget);
    expect(find.text('Plus tard'), findsNothing);
    await tester.tap(find.text('Reprendre le relevé'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Reprendre le relevé ?'), findsOneWidget);
    await tester.tap(find.text('Non'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Reprendre le relevé ?'), findsNothing);
    expect(find.text('Glissez pour valider'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Sans contour : on valide aussi avant les cultures',
      (tester) async {
    await open(tester, const []);
    expect(tester.takeException(), isNull);
    expect(find.text('Glissez pour valider'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
