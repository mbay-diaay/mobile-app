import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';

/// Compteurs de l'en-tête vert et grandes tuiles d'action, partagés par
/// l'accueil et l'onglet Parcelles.

/// Compteur de l'en-tête (chiffre citron + libellé).
class SpaceStat extends StatelessWidget {
  const SpaceStat({
    super.key,
    required this.label,
    required this.i,
    required this.active,
    this.text,
    this.count,
  });

  final String label;
  final int i;
  final bool active;
  final String? text;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final style = jakarta(26,
        weight: FontWeight.w800,
        color: active ? AppColors.lime : AppColors.white(.4),
        height: 1);
    return Expanded(
      child: FadeSlideIn(
        delay: Motion.stagger(i, base: 250, step: 90),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: AppColors.white(.08),
              borderRadius: BorderRadius.circular(20)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: count != null
                  ? CountUp(value: count!.toDouble(), style: style)
                  : Text(text ?? '0', style: style),
            ),
            const SizedBox(height: 6),
            Text(label, style: jakarta(11.5, color: AppColors.white(.75))),
          ]),
        ),
      ),
    );
  }
}

/// Couleurs des tuiles d'action.
enum TileVariant { lime, forest, white, amber }

/// Grande tuile d'action (icône en haut, titre en bas, badge facultatif).
class SpaceTile extends StatelessWidget {
  const SpaceTile({
    super.key,
    required this.icon,
    required this.title,
    required this.variant,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final TileVariant variant;
  final VoidCallback onTap;
  final RxInt? badge;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, iconBg, iconFg) = switch (variant) {
      TileVariant.lime => (
          AppColors.lime,
          AppColors.forest,
          AppColors.forest,
          AppColors.lime
        ),
      TileVariant.forest => (
          AppColors.forest,
          Colors.white,
          AppColors.lime,
          AppColors.forest
        ),
      TileVariant.white => (
          Colors.white,
          AppColors.ink,
          AppColors.sage,
          AppColors.forest
        ),
      TileVariant.amber => (
          Colors.white,
          AppColors.ink,
          AppColors.amberIconBg,
          AppColors.amberIcon
        ),
    };
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(26)),
        child: Stack(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IconTile(icon,
                size: 50,
                radius: 16,
                bg: iconBg,
                fg: iconFg,
                iconSize: 26,
                fill: variant == TileVariant.forest ||
                    variant == TileVariant.lime),
            const Spacer(),
            Text(title,
                style: jakarta(18,
                    weight: FontWeight.w800,
                    color: fg,
                    tracking: -.02,
                    height: 1.1)),
          ]),
          if (badge != null)
            Positioned(
              top: 0,
              right: 0,
              child: Obx(() => badge!.value == 0
                  ? const SizedBox.shrink()
                  : Breathing(
                      amount: .1,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 30),
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                            color: AppColors.coral,
                            borderRadius: BorderRadius.circular(15)),
                        alignment: Alignment.center,
                        child: Text('${badge!.value}',
                            style: jakarta(14,
                                weight: FontWeight.w800,
                                color: AppColors.maroon)),
                      ),
                    )),
            ),
        ]),
      ),
    );
  }
}
