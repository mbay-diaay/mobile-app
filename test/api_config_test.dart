import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/api_config.dart';
import 'package:mbay_diaay/app/widgets/web_api_banner.dart';

void main() {
  group('adresse du serveur sans API_URL', () {
    test('APK de test (debug, profile) : jamais la production', () {
      expect(ApiConfig.resolve(env: '', web: false, release: false), '');
    });

    test('web : jamais la production, même en release', () {
      expect(ApiConfig.resolve(env: '', web: true, release: true), '');
      expect(ApiConfig.resolve(env: '', web: true, release: false), '');
    });

    test('release mobile (clé du store) : la production', () {
      expect(ApiConfig.resolve(env: '', web: false, release: true),
          ApiConfig.productionBaseUrl);
    });

    test('API_URL fourni : toujours retenu', () {
      const test = 'https://serveur-de-test.example/v1';
      for (final web in [true, false]) {
        for (final release in [true, false]) {
          expect(
              ApiConfig.resolve(env: test, web: web, release: release), test);
        }
      }
    });
  });

  group('build de test courant (debug, sans API_URL)', () {
    test('aucune adresse : bandeau, et aucun appel ne part', () async {
      expect(ApiConfig.baseUrl, isEmpty);
      expect(ApiConfig.apiMissing, isTrue);
      await expectLater(
        ApiClient().get('/me'),
        throwsA(
            isA<ApiException>().having((e) => e.code, 'code', 'NO_API_URL')),
      );
    });

    testWidgets('le bandeau explique quoi faire', (tester) async {
      await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('fr', 'SN'),
        home: const Scaffold(body: ApiMissingBanner()),
      ));
      expect(find.textContaining('serveur de test'), findsOneWidget);
    });
  });
}
