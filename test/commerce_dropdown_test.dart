import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/data/commerce_catalog.dart';
import 'package:mbay_diaay/app/data/models.dart';
import 'package:mbay_diaay/app/modules/commerce/quick_expense.dart';
import 'package:mbay_diaay/app/modules/commerce/quick_sale.dart';
import 'package:mbay_diaay/app/services/session_service.dart';

import 'support/sample_data.dart';

void main() {
  tearDown(Get.reset);

  testWidgets(
      'Dropdown Producer : valeur résolue par code (évite value not in items)',
      (tester) async {
    final list = SampleData.producers.take(3).toList();
    final arg = list.first.copyWith(name: list.first.name);
    // Identité différente, même code.
    expect(identical(arg, list.first), isFalse);
    expect(arg.code, list.first.code);

    final selected = list.where((p) => p.code == arg.code).firstOrNull;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DropdownButtonFormField<Producer>(
          value: selected,
          items: [
            for (final p in list)
              DropdownMenuItem(value: p, child: Text(p.name)),
          ],
          onChanged: (_) {},
        ),
      ),
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(selected, same(list.first));
  });

  testWidgets(
      'Dropdown Production (unités + destinations) : valeurs catalogue dans items',
      (tester) async {
    final unit = CommerceCatalog.saleUnits.first;
    final dest = CommerceCatalog.productionDestinations.first;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          DropdownButtonFormField<String>(
            value: unit,
            items: [
              for (final u in CommerceCatalog.saleUnits)
                DropdownMenuItem(value: u, child: Text(u)),
            ],
            onChanged: (_) {},
          ),
          DropdownButtonFormField<String>(
            value: dest,
            items: [
              for (final d in CommerceCatalog.productionDestinations)
                DropdownMenuItem(value: d, child: Text(d)),
            ],
            onChanged: (_) {},
          ),
        ]),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test('QuickSaleController.selectedProducer aligne l’instance catalogue', () {
    final session = SessionService();
    final catalog = SampleData.producers.take(3).toList();
    session.producers.assignAll(catalog);
    Get.put<SessionService>(session);

    final c = QuickSaleController();
    Get.put(c);
    final arg = catalog.first.copyWith(name: catalog.first.name);
    c.producer.value = c.producers.where((p) => p.code == arg.code).firstOrNull;

    expect(c.selectedProducer, same(catalog.first));
    expect(identical(c.selectedProducer, arg), isFalse);
  });

  test('QuickExpenseController : détail toujours dans options catégorie', () {
    final session = SessionService();
    session.producers.assignAll(SampleData.producers.take(2).toList());
    Get.put<SessionService>(session);
    final c = QuickExpenseController();
    Get.put(c);

    c.category.value = 'Intrants';
    c.detail.value = CommerceCatalog.inputs.first;
    expect(c.selectedDetail, CommerceCatalog.inputs.first);

    c.category.value = 'Main-d’œuvre';
    // ever() remet le détail au premier de la liste.
    expect(c.detailOptions, CommerceCatalog.labor);
    expect(c.selectedDetail, isNotNull);

    c.category.value = 'Autre';
    expect(c.detailOptions, CommerceCatalog.otherExpenseDetails);
    expect(c.selectedDetail, isNotNull);

    // Valeur orpheline → null (évite crash dropdown).
    c.detail.value = '___pas_dans_liste___';
    expect(c.selectedDetail, isNull);
  });

  test('CommerceCatalog unités / destinations non vides', () {
    expect(CommerceCatalog.saleUnits, isNotEmpty);
    expect(CommerceCatalog.inputs, isNotEmpty);
    expect(CommerceCatalog.labor, isNotEmpty);
    expect(CommerceCatalog.productionDestinations.length, 3);
  });
}
