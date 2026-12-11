import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/layout.dart';
import '../capture/capture_tour.dart';

/// Écran de démarrage (ajouté : absent du PDF).
class SplashController extends GetxController {
  @override
  void onReady() {
    super.onReady();
    final session = Get.find<SessionService>();
    Future.delayed(const Duration(milliseconds: 2600), () {
      // Pack captures équipe : seed démo + enchaînement d’écrans.
      if (CaptureTour.enabled) {
        unawaited(CaptureTour.run());
        return;
      }
      final role = session.appRole.value;
      // Producteur d’abord : jamais le PIN technicien, même si activated est vrai.
      if (role == AppRole.producer) {
        final api =
            Get.isRegistered<ApiClient>() ? Get.find<ApiClient>() : null;
        final persisted = session.producerUser.value;
        // Exige un jeton réel (API ou local:) — pas seulement le profil persisté.
        final hasSession = api?.accessToken != null;
        if (!hasSession && persisted != null) {
          unawaited(session.clearProducerUser());
        }
        // Pas connecté → toujours le choix du rôle au démarrage.
        if (!hasSession) {
          SessionService.safeOffAllNamed(Routes.roleGate);
          return;
        }
        SessionService.safeOffAllNamed(
          Routes.producerHome,
          arguments: persisted ??
              const AuthUser(
                id: 'local-producer',
                email: '',
                name: 'Producteur',
                role: 'producteur',
              ),
        );
        return;
      }
      if (session.activated.value) {
        // Seed déjà posé au cold start (main) : quiet + nav post-frame.
        if (session.isDemoSeed) {
          unawaited(session.ensureLocalSeedSession(quiet: true).then((_) {
            SessionService.safeOffAllNamed(
                session.locked ? Routes.blocked : Routes.unlock);
          }));
          return;
        }
        // PIN illisible → reconnexion (échec fermé, pas 1234).
        if (session.pinMissing.value) {
          SessionService.safeOffAllNamed(Routes.phone,
              arguments: {'reconnect': true});
          return;
        }
        if (session.locked) {
          SessionService.safeOffAllNamed(Routes.blocked);
          return;
        }
        SessionService.safeOffAllNamed(Routes.unlock);
        return;
      }
      // Pas connecté (technicien non activé ou aucun rôle) → choix du rôle,
      // même si un rôle avait été choisi lors d’une visite précédente.
      SessionService.safeOffAllNamed(Routes.roleGate);
    });
  }
}

class SplashView extends GetView<SplashController> {
  const SplashView({super.key});

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(gradient: AppColors.forestGradient),
          child: Stack(children: [
            // Grands cercles concentriques qui s'ouvrent derrière le logo.
            for (var i = 0; i < 3; i++)
              Center(
                child: FadeSlideIn(
                  delay: Duration(milliseconds: 150 + i * 160),
                  duration: const Duration(milliseconds: 1400),
                  offset: Offset.zero,
                  scale: .3,
                  curve: Motion.smooth,
                  child: Container(
                    width: 180.0 + i * 120,
                    height: 180.0 + i * 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                          color:
                              AppColors.lime.withValues(alpha: .14 - i * .04),
                          width: 1.5),
                    ),
                  ),
                ),
              ),
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const FadeSlideIn(
                  offset: Offset.zero,
                  scale: .2,
                  duration: Duration(milliseconds: 1100),
                  curve: Curves.elasticOut,
                  child: BrandLogo.tile(size: 96),
                ),
                const SizedBox(height: 28),
                const FadeSlideIn(
                  delay: Duration(milliseconds: 450),
                  child: BrandLogo(
                    variant: BrandLogoVariant.inverse,
                    size: 44,
                    wordmark: true,
                  ),
                ),
                const SizedBox(height: 8),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 600),
                  child: Text('Recensement des producteurs · Niayes',
                      style: jakarta(13, color: AppColors.white(.65))),
                ),
              ]),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 64,
              child: FadeSlideIn(
                delay: const Duration(milliseconds: 900),
                child: Column(children: [
                  const _LoadingBar(),
                  const SizedBox(height: 14),
                  Text('MBAY DIAAY · v0.1.0',
                      style: mono(10,
                          weight: FontWeight.w700, color: AppColors.lime)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _LoadingBar extends StatelessWidget {
  const _LoadingBar();

  @override
  Widget build(BuildContext context) => Container(
        width: 120,
        height: 6,
        decoration: BoxDecoration(
            color: AppColors.white(.12),
            borderRadius: BorderRadius.circular(3)),
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1600),
          curve: Curves.easeInOutCubic,
          builder: (_, v, __) => FractionallySizedBox(
            widthFactor: v,
            child: Container(
                decoration: BoxDecoration(
                    color: AppColors.lime,
                    borderRadius: BorderRadius.circular(3))),
          ),
        ),
      );
}
