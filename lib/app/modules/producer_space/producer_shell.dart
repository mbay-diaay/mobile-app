import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import '../shell/profile.dart';
import 'campaigns_tab.dart';
import 'home_tab.dart';
import 'money_tab.dart';
import 'plots_tab.dart';
import 'space_data.dart';
import 'space_widgets.dart';

/// Espace producteur : 4 onglets (Accueil, Argent, Cultures, Profil).
///
/// Distinct de l'espace technicien (`ShellView`) : le producteur ne voit que
/// sa propre fiche, ses charges, ses ventes, ses crédits et ses cultures.
class ProducerShellController extends GetxController {
  final tab = 0.obs;

  /// Sous-onglet de « Finance » : 0 charges, 1 ventes, 2 crédits.
  final moneyTab = 0.obs;

  /// Filtre culture des finances : vide = Total (tout).
  final moneyCrop = ''.obs;
  int direction = 1;

  void go(int i) {
    if (i == tab.value) return;
    HapticFeedback.selectionClick();
    direction = i > tab.value ? 1 : -1;
    tab.value = i;
  }

  /// Ouvre « Finance » sur un sous-onglet (depuis l'accueil).
  void openMoney(int sub) {
    moneyTab.value = sub;
    go(1);
  }
}

class ProducerShellBinding extends Bindings {
  @override
  void dependencies() {
    Get.put(ProducerShellController());
    Get.put(ProducerSpace());
  }
}

class ProducerShellView extends GetView<ProducerShellController> {
  const ProducerShellView({super.key});

  Widget _tab(int i) => switch (i) {
        0 => const ProducerHomeTab(),
        1 => const MoneyTab(),
        2 => const PlotsTab(),
        3 => const CampaignsTab(),
        _ => const ProfileTab(),
      };

  @override
  Widget build(BuildContext context) {
    // Le profil partagé lit le rôle pour masquer PIN et verrouillage.
    Get.find<SessionService>();
    // Retour système (Android, geste iOS) : depuis un autre onglet on revient
    // à l'Accueil au lieu de quitter l'espace producteur.
    return Obx(() => PopScope(
          canPop: controller.tab.value == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) controller.go(0);
          },
          child: _scaffold(context),
        ));
  }

  Widget _scaffold(BuildContext context) {
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: Stack(children: [
          Obx(() {
            final i = controller.tab.value;
            final dir = controller.direction;
            return AnimatedSwitcher(
              duration: Motion.medium,
              switchInCurve: Motion.smooth,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, a) {
                final incoming = child.key == ValueKey(i);
                return FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(
                            begin: Offset(incoming ? .08 * dir : -.08 * dir, 0),
                            end: Offset.zero)
                        .animate(a),
                    child: child,
                  ),
                );
              },
              child: KeyedSubtree(key: ValueKey(i), child: _tab(i)),
            );
          }),
          Positioned(
            left: 14,
            right: 14,
            bottom: navBottom(context),
            child: Obx(() => _ProducerNavBar(
                  index: controller.tab.value,
                  onTap: controller.go,
                  pending: Get.find<ProducerSpace>().salesPending.value,
                )),
          ),
        ]),
      ),
    );
  }
}

/// Barre de menu du producteur : icône + libellé, pastille citron qui glisse.
class _ProducerNavBar extends StatelessWidget {
  const _ProducerNavBar(
      {required this.index, required this.onTap, required this.pending});

  final int index;
  final ValueChanged<int> onTap;
  final int pending;

  static const _icons = [
    Symbols.home_rounded,
    Symbols.payments_rounded,
    Symbols.pentagon_rounded,
    Symbols.event_available_rounded,
    Symbols.person_rounded,
  ];

  static const _labelKeys = [
    'shell.home',
    'shell.finance',
    'shell.plots',
    'shell.campaigns',
    'shell.profile',
  ];

  @override
  Widget build(BuildContext context) {
    final labels = [for (final k in _labelKeys) k.tr];
    return FadeSlideIn(
      offset: const Offset(0, 90),
      delay: Motion.stagger(2, base: 180, step: 40),
      duration: Motion.slow,
      child: Container(
        height: 74,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
                color: AppColors.ink.withValues(alpha: .35),
                blurRadius: 24,
                offset: const Offset(0, 10)),
          ],
        ),
        child: LayoutBuilder(builder: (_, c) {
          final w = c.maxWidth / _icons.length;
          return Stack(children: [
            AnimatedPositioned(
              duration: Motion.medium,
              curve: Curves.easeOutBack,
              left: w * index,
              width: w,
              top: 0,
              bottom: 0,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: AppColors.lime,
                  borderRadius: BorderRadius.circular(22),
                ),
              ),
            ),
            Row(children: [
              for (var i = 0; i < _icons.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == index,
                    label: labels[i],
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(i),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Stack(clipBehavior: Clip.none, children: [
                            Sym(_icons[i],
                                size: 24,
                                fill: i == index,
                                color: i == index
                                    ? AppColors.forest
                                    : AppColors.white(.7)),
                            if (i == 1 && pending > 0)
                              Positioned(
                                right: -9,
                                top: -5,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: AppColors.orange,
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(
                                        color: AppColors.ink, width: 2),
                                  ),
                                  child: Text('$pending',
                                      style: jakarta(10,
                                          weight: FontWeight.w800,
                                          color: AppColors.ink)),
                                ),
                              ),
                          ]),
                          const SizedBox(height: 3),
                          Text(labels[i],
                              maxLines: 1,
                              overflow: TextOverflow.fade,
                              softWrap: false,
                              style: jakarta(10.5,
                                  weight: FontWeight.w800,
                                  color: i == index
                                      ? AppColors.forest
                                      : AppColors.white(.7))),
                        ],
                      ),
                    ),
                  ),
                ),
            ]),
          ]);
        }),
      ),
    );
  }
}
