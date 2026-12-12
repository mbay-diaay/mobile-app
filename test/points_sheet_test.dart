import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/modules/survey/survey.dart';

void main() {
  testWidgets('La saisie des points s’affiche sans erreur de mise en page',
      (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Align(
                alignment: Alignment.bottomCenter,
                child: pointsSheetForTest()))));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    expect(find.text('Générer'), findsOneWidget);
  });
}
