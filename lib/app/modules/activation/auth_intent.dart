import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../routes/app_routes.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/layout.dart';
import '../../widgets/photo_hero.dart';
import 'phone.dart';

/// Nouveau compte vs déjà inscrit — oriente technicien et producteur.
/// Même langage visuel que le choix du rôle : photo plein écran + grands boutons.
enum AuthIntent { first, returning }

class AuthIntentController extends GetxController {
  late final AppRole role;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    if (args is AppRole) {
      role = args;
    } else if (args is Map && args['role'] is AppRole) {
      role = args['role'] as AppRole;
    } else {
      role = Get.find<SessionService>().appRole.value ?? AppRole.technician;
    }
  }

  Future<void> choose(AuthIntent intent) async {
    final session = Get.find<SessionService>();
    await session.setAppRole(role);
    if (role == AppRole.technician) {
      Get.toNamed(
        Routes.phone,
        arguments: {
          'mode':
              intent == AuthIntent.first ? LoginMode.first : LoginMode.password,
        },
      );
      return;
    }
    Get.toNamed(
      intent == AuthIntent.first
          ? Routes.producerRegister
          : Routes.producerLogin,
    );
  }

  Future<void> backToRole() async {
    await Get.find<SessionService>().clearAppRole();
    // Ouvert depuis le choix du rôle : on y revient en glissant vers la droite.
    if (Get.key.currentState?.canPop() ?? false) {
      Get.back();
    } else {
      Get.offAllNamed(Routes.roleGate);
    }
  }
}

class AuthIntentView extends GetView<AuthIntentController> {
  const AuthIntentView({super.key});

  @override
  Widget build(BuildContext context) {
    final isTech = controller.role == AppRole.technician;
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: AppColors.forestDeep,
        body: Stack(fit: StackFit.expand, children: [
          PhotoBackdrop(photos: [
            isTech ? HeroPhoto.farmerWalking : HeroPhoto.farmerBasket,
          ]),
          const HeroScrim(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FadeSlideIn(
                    offset: const Offset(0, -12),
                    child: HeroGlassButton(
                      icon: Symbols.arrow_back_rounded,
                      semanticLabel: 'common.changeRole'.tr,
                      onTap: controller.backToRole,
                    ),
                  ),
                  const Spacer(),
                  FadeSlideIn(
                    delay: Motion.stagger(1),
                    child: HeroEyebrow('role.eyebrow'.tr),
                  ),
                  const SizedBox(height: 14),
                  // Le rôle choisi, en grand.
                  FadeSlideIn(
                    delay: Motion.stagger(2),
                    child: Text(
                      isTech ? 'role.tech'.tr : 'role.producer'.tr,
                      style: display(40, color: Colors.white, height: 1.02),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FadeSlideIn(
                    delay: Motion.stagger(3),
                    child: Text(
                      isTech ? 'intent.leadTech'.tr : 'intent.leadProd'.tr,
                      style:
                          jakarta(15, color: AppColors.white(.78), height: 1.4),
                    ),
                  ),
                  const SizedBox(height: 26),
                  FadeSlideIn(
                    delay: Motion.stagger(4),
                    child: HeroCta(
                      primary: true,
                      icon: Symbols.person_add_rounded,
                      title: 'intent.first'.tr,
                      hint: isTech
                          ? 'intent.firstTechSub'.tr
                          : 'intent.firstProdSub'.tr,
                      hintLines: 2,
                      onTap: () => controller.choose(AuthIntent.first),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FadeSlideIn(
                    delay: Motion.stagger(5),
                    child: HeroCta(
                      primary: false,
                      title: 'intent.returning'.tr,
                      hint: isTech
                          ? 'intent.returningTechSub'.tr
                          : 'intent.returningProdSub'.tr,
                      hintLines: 2,
                      onTap: () => controller.choose(AuthIntent.returning),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
