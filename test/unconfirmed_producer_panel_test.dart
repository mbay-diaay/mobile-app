import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/core/app_theme.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/producer_space/unconfirmed_panel.dart';
import 'package:mbay_diaay/app/services/session_service.dart';

Future<void> _pump(
  WidgetTester tester, {
  required Locale locale,
}) async {
  tester.view.physicalSize = const Size(360 * 2, 800 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await Get.deleteAll(force: true);
  await tester.pumpWidget(GetMaterialApp(
    theme: AppTheme.light,
    translations: AppTranslations(),
    locale: locale,
    fallbackLocale: const Locale('fr', 'SN'),
    home: MediaQuery(
      data: const MediaQueryData(size: Size(360, 800)),
      child: Scaffold(
        body: SizedBox(
          width: 360,
          child: UnconfirmedProducerPanel(
            items: const [
              UnconfirmedProducerItem(
                typeKey: 'expense',
                typeLabel: 'Charge',
                title: '500 FCFA',
                amountLabel: '500 FCFA',
                dateLabel: '01/12/2026',
                related: '',
                fingerprint: 'outbox:me-exp-legacy',
              ),
            ],
            onConfirm: () async {},
            onDecline: () async {},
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

  testWidgets('confirmation FR : type, montant et date d’une charge, 360 px',
      (tester) async {
    final overflows = <String>[];
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      overflows.add(details.exceptionAsString());
      report?.call(details);
    };
    addTearDown(() => FlutterError.onError = report);

    await _pump(tester, locale: const Locale('fr', 'SN'));
    expect(find.text('Charge'), findsOneWidget);
    expect(find.text('500 FCFA'), findsWidgets);
    expect(find.text('01/12/2026'), findsOneWidget);
    expect(find.text('Ces saisies sont les miennes'), findsOneWidget);
    expect(find.text('Ce ne sont pas mes saisies'), findsOneWidget);
    expect(overflows.where((e) => e.contains('overflowed')), isEmpty);
  });

  testWidgets('confirmation WO : type, montant et date d’une charge, 360 px',
      (tester) async {
    final overflows = <String>[];
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      overflows.add(details.exceptionAsString());
      report?.call(details);
    };
    addTearDown(() => FlutterError.onError = report);

    await _pump(tester, locale: const Locale('wo', 'SN'));
    expect(find.text('Charge'), findsOneWidget);
    expect(find.text('500 FCFA'), findsWidgets);
    expect(find.text('01/12/2026'), findsOneWidget);
    expect(find.text('Bind yii sama yoon lañu'), findsOneWidget);
    expect(find.text('Bind yii du sama yoon'), findsOneWidget);
    expect(overflows.where((e) => e.contains('overflowed')), isEmpty);
  });
}
