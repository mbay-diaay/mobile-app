import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app/core/app_theme.dart';
import 'app/i18n/app_translations.dart';
import 'app/modules/activation/phone.dart';
import 'app/routes/app_pages.dart';
import 'app/routes/app_routes.dart';
import 'app/data/local/app_database.dart';
import 'app/services/api_client.dart';
import 'app/services/api_config.dart';
import 'app/widgets/layout.dart' show showToast;
import 'app/widgets/web_api_banner.dart';
import 'app/services/auth_service.dart';
import 'app/services/locale_service.dart';
import 'app/services/local_producer_auth.dart';
import 'app/services/network_service.dart';
import 'app/services/outbox_service.dart';
import 'app/services/quality_service.dart';
import 'app/services/account_service.dart';
import 'app/services/producer_me_service.dart';
import 'app/services/producer_repository.dart';
import 'app/services/producers_service.dart';
import 'app/services/session_service.dart';
import 'app/services/tenant_service.dart';
import 'app/services/technician_api_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  Get.put(NetworkService(), permanent: true);
  Get.put(AppDatabase(), permanent: true);
  await Get.putAsync(() => LocaleService().init(), permanent: true);
  await Get.putAsync(() => SessionService().init(), permanent: true);
  await Get.putAsync(() => ApiClient().init(), permanent: true);
  Get.put(AuthService(), permanent: true);
  Get.put(TenantService(), permanent: true);
  Get.put(LocalProducerAuth(), permanent: true);
  Get.put(ProducerRepository(), permanent: true);
  Get.put(ProducersService(), permanent: true);
  Get.put(ProducerMeService(), permanent: true);
  Get.put(TechnicianApiService(), permanent: true);
  Get.put(AccountService(), permanent: true);
  Get.put(OutboxService(), permanent: true);
  // Refus venu de la file : le motif s'affiche sur l'écran ouvert.
  ever<OutboxRefusal?>(Get.find<OutboxService>().queueRefusal, (r) {
    if (r != null) showToast(r.reason, icon: Symbols.error_rounded);
  });
  Get.put(QualityService(), permanent: true);
  final session = Get.find<SessionService>();
  final role = session.appRole.value;
  // Jetons orphelins (iOS garde le trousseau) : purge seulement hors parcours
  // producteur. Le producteur n’a pas de completeActivation — ses jetons doivent
  // survivre au cold start.
  if (role != AppRole.producer && !session.activated.value) {
    await Get.find<ApiClient>().clearTokens();
  }
  // Session refusée par l'API : retour au parcours du rôle courant.
  var sessionExpiryHandling = false;
  Get.find<ApiClient>().onSessionExpired = () {
    final api = Get.find<ApiClient>();
    final session = Get.find<SessionService>();
    // Seed / session locale : JAMAIS d’expulsion (vérifier AVANT tout clearTokens amont).
    // Uniquement jeton `local:` — un flag démo orphelin ne doit pas re-seed
    // et bloquer l’API après une vraie connexion.
    if (api.isLocalSession) {
      debugPrint(
          '[SESSION] IGNORE onSessionExpired (seed/local) → ré-assert tokens');
      // Tokens seulement — pas de assignAll Rx pendant un frame de navigation.
      unawaited(session.ensureLocalSeedSession(quiet: true));
      return;
    }

    if (sessionExpiryHandling) {
      debugPrint('[SESSION] IGNORE onSessionExpired (verrou multi-401)');
      return;
    }
    sessionExpiryHandling = true;
    Future<void>.delayed(const Duration(seconds: 3), () {
      sessionExpiryHandling = false;
    });

    debugPrint(
        '[SESSION] ACCEPT onSessionExpired → Reconnexion (route=${Get.currentRoute})');

    final r = session.appRole.value;
    if (r == AppRole.producer) {
      unawaited(() async {
        await session.rememberProducerAccount();
        await session.clearProducerUser();
      }());
      if (Get.currentRoute == Routes.producerLogin ||
          Get.currentRoute == Routes.producerWelcome ||
          Get.currentRoute == Routes.authIntent) {
        return;
      }
      _safeOffAll(Routes.authIntent, arguments: AppRole.producer);
      return;
    }
    if (Get.currentRoute == Routes.phone) {
      if (Get.isRegistered<PhoneController>()) {
        final phone = Get.find<PhoneController>();
        phone.reconnect = true;
        phone.modeLocked = true;
        phone.mode.value = LoginMode.password;
        // Bandeau session distinct de l’erreur de saisie (ne disparaît pas à la frappe).
        phone.sessionBanner.value = 'Votre session a expiré. Reconnectez-vous.';
        phone.error.value = null;
      }
      return;
    }
    _safeOffAll(Routes.phone, arguments: {'reconnect': true});
  };
  // Cold start seed : e-mail Fatou / flag démo → jeton local obligatoire.
  if (session.isDemoSeed) {
    debugPrint('[SESSION] cold start seed → ensureLocalSeedSession');
    await session.ensureLocalSeedSession();
  }
  // Annuaire local : technicien API uniquement (jamais en seed).
  if (session.activated.value &&
      role != AppRole.producer &&
      !session.isDemoSeed) {
    await session.restoreProducers();
  }
  if (role == AppRole.producer) {
    await session.restoreProducerSpace();
  }
  runApp(const MbayDiaayApp());
  // Compactage unique, une fois l'app affichée (jamais à l'ouverture).
  Timer(const Duration(seconds: 30),
      () => unawaited(Get.find<AppDatabase>().compactOnce()));
}

/// Navigation hors du frame courant — évite le crash InheritedWidget
/// `_dependents.isEmpty` avec GetX `offAllNamed`.
void _safeOffAll(String route, {Object? arguments}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    Get.offAllNamed(route, arguments: arguments);
  });
  // Force une image : sinon le callback n'est jamais appelé sur un écran statique.
  WidgetsBinding.instance.ensureVisualUpdate();
}

class MbayDiaayApp extends StatelessWidget {
  const MbayDiaayApp({super.key});

  @override
  Widget build(BuildContext context) {
    final locale = Get.find<LocaleService>();
    // Pas d’Obx autour de GetMaterialApp : reconstruire le navigator entier
    // pendant un Get.offAllNamed provoque
    // `_dependents.isEmpty` (InheritedWidget encore écouté au dispose).
    // Le changement de langue passe par Get.updateLocale (LocaleService).
    return GetMaterialApp(
      title: 'Mbay Diaay',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      translations: AppTranslations(),
      locale: locale.locale,
      fallbackLocale: const Locale('fr', 'SN'),
      initialRoute: Routes.splash,
      getPages: AppPages.pages,
      // Route inconnue : on le dit au lieu de ne rien faire (ex. nouvelle route
      // ajoutée sans redémarrage complet de l'app).
      unknownRoute: GetPage(
        name: '/introuvable',
        page: () => const _UnknownRouteView(),
      ),
      defaultTransition: Transition.cupertino,
      transitionDuration: Motion.page,
      builder: (context, child) {
        final page = child ?? const SizedBox.shrink();
        if (!ApiConfig.apiMissing) return page;
        return Column(children: [
          const SafeArea(bottom: false, child: ApiMissingBanner()),
          Expanded(child: page),
        ]);
      },
    );
  }
}

/// Écran affiché quand une route n'existe pas dans la table des pages.
class _UnknownRouteView extends StatelessWidget {
  const _UnknownRouteView();

  @override
  Widget build(BuildContext context) {
    debugPrint(
        '[ROUTE] introuvable : ${Get.previousRoute} → ${Get.currentRoute}');
    return Scaffold(
      appBar: AppBar(leading: const BackButton()),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Text(
            'Cet écran n’est pas encore chargé.\n'
            'Relancez complètement l’application (hot restart).',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
