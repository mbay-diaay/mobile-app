import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/core/app_theme.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/modules/activation/auth_intent.dart';
import 'package:mbay_diaay/app/modules/activation/role_gate.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:mbay_diaay/app/widgets/floating_nav.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tailles cibles Q&A (portrait téléphone + fenêtre macOS).
const _sizes = <Size>[
  Size(375, 667), // iPhone SE
  Size(360, 800), // Pixel étroit
  Size(420, 900), // fenêtre macOS étroite
  Size(1024, 768), // desktop
];

Future<void> _settleAnimations(WidgetTester tester) async {
  // FadeSlideIn pose des Timers (Motion.stagger) — les consommer avant dispose.
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required Size size,
  required Widget home,
  required VoidCallback bindings,
}) async {
  SharedPreferences.setMockInitialValues({});
  await Get.deleteAll(force: true);
  bindings();
  tester.view.physicalSize = Size(size.width * 2, size.height * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(() async {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    await Get.deleteAll(force: true);
  });

  await tester.pumpWidget(GetMaterialApp(
    theme: AppTheme.light,
    translations: AppTranslations(),
    locale: const Locale('fr', 'SN'),
    fallbackLocale: const Locale('fr', 'SN'),
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: home,
    ),
  ));
  await tester.pump();
  await _settleAnimations(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Responsive · RoleGate', () {
    for (final size in _sizes) {
      testWidgets(
          'pas d’exception layout ${size.width.toInt()}×${size.height.toInt()}',
          (tester) async {
        await _pumpScreen(
          tester,
          size: size,
          home: const RoleGateView(),
          bindings: () {
            Get.put(SessionService());
            Get.put(RoleGateController());
          },
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(RoleGateView), findsOneWidget);
        expect(find.byType(Scaffold), findsWidgets);
        // Le diaporama RoleGate pose un Timer.periodic : l’annuler avant dispose.
        await Get.delete<RoleGateController>(force: true);
        await tester.pump();
      });
    }
  });

  group('Responsive · AuthIntent', () {
    for (final size in const [Size(375, 667), Size(420, 900)]) {
      testWidgets(
          'affiche ${size.width.toInt()}×${size.height.toInt()}',
          (tester) async {
        await _pumpScreen(
          tester,
          size: size,
          home: const AuthIntentView(),
          bindings: () {
            Get.put(SessionService());
            Get.put(AuthIntentController());
          },
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(AuthIntentView), findsOneWidget);
      });
    }
  });

  group('Responsive · FloatingNavBar', () {
    testWidgets('6 onglets tech SE / Pixel', (tester) async {
      for (final size in const [Size(375, 667), Size(360, 800)]) {
        tester.view.physicalSize = Size(size.width * 2, size.height * 2);
        tester.view.devicePixelRatio = 2;
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: size.width - 32,
                child: FloatingNavBar(
                  index: 0,
                  onTap: (_) {},
                  icons: FloatingNavBar.technicianIcons,
                ),
              ),
            ),
          ),
        ));
        await _settleAnimations(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(FloatingNavBar), findsOneWidget);
      }
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('5 onglets producteur SE', (tester) async {
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 2;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 375 - 32,
              child: FloatingNavBar(
                index: 0,
                onTap: (_) {},
                icons: FloatingNavBar.producerIcons,
              ),
            ),
          ),
        ),
      ));
      await _settleAnimations(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
