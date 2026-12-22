import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/core/app_theme.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_space/money_forms.dart';

Future<void> _pumpPicker(
  WidgetTester tester, {
  required Locale locale,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(360 * 2, 800 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await Get.deleteAll(force: true);
  final today = DateTime.now();
  await tester.pumpWidget(GetMaterialApp(
    theme: AppTheme.light,
    translations: AppTranslations(),
    locale: locale,
    fallbackLocale: const Locale('fr', 'SN'),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(360, 800),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SizedBox(
          width: 360,
          child: FormDatePicker(
            value: DateTime(today.year, today.month, today.day),
            onChanged: (_) {},
          ),
        ),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('puces FR a 360 px sans overflow, Aujourd\'hui entier',
      (tester) async {
    final overflows = <String>[];
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      overflows.add('${details.exception}');
      report?.call(details);
    };
    addTearDown(() => FlutterError.onError = report);

    await _pumpPicker(tester, locale: const Locale('fr', 'SN'));

    expect(find.text('Aujourd\'hui'), findsOneWidget);
    expect(find.text('Hier'), findsOneWidget);
    final todayChip = find.ancestor(
        of: find.text('Aujourd\'hui'),
        matching: find.byType(AnimatedContainer));
    expect(tester.getSize(todayChip).width, greaterThan(66));
    expect(tester.getSize(find.text('Aujourd\'hui')).width,
        lessThanOrEqualTo(tester.getSize(todayChip).width));
    expect(overflows, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('puces WO a 360 px sans overflow', (tester) async {
    await _pumpPicker(tester, locale: const Locale('wo', 'SN'));
    expect(find.text('Tey'), findsOneWidget);
    expect(find.text('Démb'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('puces FR police agrandie sans overflow', (tester) async {
    await _pumpPicker(tester, locale: const Locale('fr', 'SN'), textScale: 1.6);
    expect(find.text('Aujourd\'hui'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
