import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../routes/app_routes.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/layout.dart';
import '../../widgets/photo_hero.dart';

/// Choix du profil : diaporama de photos plein écran (fondu + zoom lent),
/// titre en bas et deux grands boutons. Producteur en citron (action
/// principale), technicien en verre dépoli. Crédits photos : `photo_hero.dart`.
class RoleGateController extends GetxController {
  final slide = 0.obs;
  Timer? _timer;

  @override
  void onInit() {
    super.onInit();
    _timer = Timer.periodic(HeroPhoto.slideDuration, (_) {
      slide.value = (slide.value + 1) % HeroPhoto.all.length;
    });
  }

  @override
  void onClose() {
    _timer?.cancel();
    super.onClose();
  }

  Future<void> choose(AppRole role) async {
    final session = Get.find<SessionService>();
    await session.setAppRole(role);
    if (role == AppRole.technician && session.activated.value) {
      // Déjà activé (ex. après « Changer de rôle ») → PIN, pas l’écran téléphone.
      Get.offAllNamed(Routes.unlock);
      return;
    }
    Get.toNamed(Routes.authIntent, arguments: role);
  }
}

class RoleGateView extends GetView<RoleGateController> {
  const RoleGateView({super.key});

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: AppColors.forestDeep,
        body: Stack(fit: StackFit.expand, children: [
          PhotoBackdrop(photos: HeroPhoto.all, index: controller.slide),
          const HeroScrim(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FadeSlideIn(
                    offset: const Offset(0, -12),
                    child: Row(children: [
                      const BrandLogo(
                        variant: BrandLogoVariant.inverse,
                        size: 34,
                        wordmark: true,
                      ),
                      const Spacer(),
                      PhotoDots(
                          count: HeroPhoto.all.length, index: controller.slide),
                    ]),
                  ),
                  const Spacer(),
                  FadeSlideIn(
                    delay: Motion.stagger(1),
                    child: HeroEyebrow('role.eyebrow'.tr),
                  ),
                  const SizedBox(height: 14),
                  FadeSlideIn(
                    delay: Motion.stagger(2),
                    child: Text(
                      'role.headline'.tr,
                      style: display(36, color: Colors.white, height: 1.04),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FadeSlideIn(
                    delay: Motion.stagger(3),
                    child: Text(
                      'role.lead'.tr,
                      style:
                          jakarta(15, color: AppColors.white(.78), height: 1.4),
                    ),
                  ),
                  const SizedBox(height: 26),
                  FadeSlideIn(
                    delay: Motion.stagger(4),
                    child: HeroCta(
                      primary: true,
                      icon: Symbols.agriculture_rounded,
                      title: 'role.producerCta'.tr,
                      hint: 'role.producerHint'.tr,
                      onTap: () => controller.choose(AppRole.producer),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FadeSlideIn(
                    delay: Motion.stagger(5),
                    child: HeroCta(
                      primary: false,
                      icon: Symbols.engineering_rounded,
                      title: 'role.techCta'.tr,
                      hint: 'role.techHint'.tr,
                      onTap: () => controller.choose(AppRole.technician),
                    ),
                  ),
                  const SizedBox(height: 40),
                  FadeSlideIn(
                    delay: Motion.stagger(6),
                    child: const Center(child: _SupportBadge()),
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// « Projet soutenu par CRADESC » : emblème sur pastille blanche (le logo est
/// prévu pour fond clair), texte à côté.
class _SupportBadge extends StatelessWidget {
  const _SupportBadge();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${'role.supportedBy'.tr} CRADESC',
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 42,
          height: 42,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .25),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Image.asset('assets/brand/cradesc-embleme.png',
              fit: BoxFit.contain),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'role.supportedBy'.tr.toUpperCase(),
              style: jakarta(10.5,
                  weight: FontWeight.w700,
                  color: AppColors.white(.6),
                  tracking: .12),
            ),
            const SizedBox(height: 2),
            Text(
              'CRADESC',
              style: jakarta(16,
                  weight: FontWeight.w800, color: Colors.white, tracking: .06),
            ),
          ],
        ),
      ]),
    );
  }
}
