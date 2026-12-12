import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/modules/shell/producers.dart';

void main() {
  testWidgets('la carte montre la coopérative, le GIE et ce qui manque',
      (tester) async {
    tester.view.physicalSize = const Size(960, 1600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final producer = MockData.producers.first.copyWith(
      name: 'Aminata Ndiaye Diop Fall',
      scoop: 'SCOOP des producteurs maraîchers de Mboro et environs',
      org: 'GIE And Liggey Keur Djibi Souké',
      missing: ['CNI', 'téléphone'],
    );
    await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
            body: ProducerRow(p: producer, trailing: const Text('9 h')))));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('SCOOP des producteurs'), findsOneWidget);
    expect(find.text('GIE And Liggey Keur Djibi Souké'), findsOneWidget);
    expect(find.text('Manque : CNI, téléphone'), findsOneWidget);
  });
}
