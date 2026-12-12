import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/widgets/filter_chips.dart';

void main() {
  testWidgets('les filtres montrent le nombre et suivent le choix',
      (tester) async {
    var chosen = 0;
    await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
                builder: (context, setState) => FilterChips(
                      items: const [('Tout', 12), ('Dossiers', 3)],
                      index: chosen,
                      onChanged: (i) => setState(() => chosen = i),
                    )))));
    expect(find.text('12'), findsOneWidget);
    await tester.tap(find.text('Dossiers'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(chosen, 1);
    expect(tester.takeException(), isNull);
  });
}
