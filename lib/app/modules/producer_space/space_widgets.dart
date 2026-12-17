import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../widgets/animations.dart';
import '../../widgets/layout.dart';
import '../../widgets/buttons.dart';
import 'space_data.dart';

/// Marge basse réservée à la barre de menu flottante du producteur.
double spaceBottomInset(BuildContext context) => 90 + navBottom(context);

/// Distance entre le bas de l'écran et la barre de menu : collée au-dessus de
/// la barre d'accueil de l'iPhone (pas toute la marge système), 10 px sinon.
double navBottom(BuildContext context) {
  final pad = MediaQuery.paddingOf(context).bottom;
  return pad > 0 ? pad * .55 : 10;
}

/// Titre de section : texte + action facultative à droite.
class SpaceSection extends StatelessWidget {
  const SpaceSection(this.title, {super.key, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(children: [
          Expanded(
            child: Text(title,
                style: jakarta(19,
                    weight: FontWeight.w800,
                    color: AppColors.ink,
                    tracking: -.02)),
          ),
          if (action != null)
            Pressable(
              onTap: onAction,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Text(action!,
                      style: jakarta(14,
                          weight: FontWeight.w800, color: AppColors.forest)),
                  const Sym(Symbols.chevron_right_rounded,
                      size: 20, color: AppColors.forest),
                ]),
              ),
            ),
        ]),
      );
}

/// Carte blanche très arrondie.
class SpaceCard extends StatelessWidget {
  const SpaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color = Colors.white,
    this.onTap,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(26),
      ),
      child: child,
    );
    return onTap == null ? box : Pressable(onTap: onTap, child: box);
  }
}

/// Pastille d'état (couleurs douces).
class StatePill extends StatelessWidget {
  const StatePill(this.label,
      {super.key, required this.bg, required this.fg, this.icon});

  final String label;
  final Color bg;
  final Color fg;
  final IconData? icon;

  factory StatePill.sale(SaleState s) => switch (s) {
        SaleState.pending => StatePill('sale.pendingPill'.tr,
            bg: AppColors.amberIconBg,
            fg: AppColors.amberInk,
            icon: Symbols.hourglass_top_rounded),
        SaleState.validated => StatePill('sale.validatedPill'.tr,
            bg: AppColors.sage,
            fg: AppColors.forest,
            icon: Symbols.check_circle_rounded),
        SaleState.refused => StatePill('sale.refusedPill'.tr,
            bg: AppColors.redSoft,
            fg: AppColors.redInk,
            icon: Symbols.cancel_rounded),
      };

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Sym(icon!, size: 15, color: fg, fill: true),
            const SizedBox(width: 4),
          ],
          Text(label, style: jakarta(12.5, weight: FontWeight.w800, color: fg)),
        ]),
      );
}

/// État vide : grande icône, titre, texte, action facultative.
class SpaceEmpty extends StatelessWidget {
  const SpaceEmpty({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => FadeSlideIn(
        child: SpaceCard(
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 24),
          child: Column(children: [
            IconTile(icon,
                size: 64, radius: 22, bg: AppColors.sage, iconSize: 32),
            const SizedBox(height: 14),
            Text(title,
                textAlign: TextAlign.center,
                style:
                    jakarta(18, weight: FontWeight.w800, color: AppColors.ink)),
            const SizedBox(height: 6),
            Text(text,
                textAlign: TextAlign.center,
                style: jakarta(14, color: AppColors.muted, height: 1.5)),
            if (action != null) ...[
              const SizedBox(height: 16),
              Pressable(
                onTap: onAction,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.forest,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(action!,
                      style: jakarta(15,
                          weight: FontWeight.w800, color: AppColors.lime)),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// Bandeau d'erreur avec « Réessayer ».
class SpaceError extends StatelessWidget {
  const SpaceError({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.redSoft,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(children: [
          const Sym(Symbols.cloud_off_rounded,
              size: 22, color: AppColors.redInk),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message,
                style: jakarta(14,
                    weight: FontWeight.w700, color: AppColors.redInk)),
          ),
          Pressable(
            onTap: onRetry,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text('common.retry'.tr,
                  style: jakarta(13,
                      weight: FontWeight.w800, color: AppColors.redInk)),
            ),
          ),
        ]),
      );
}

/// Compte pas encore relié à une fiche (`404 NOT_LINKED`).
class NotLinkedCard extends StatelessWidget {
  const NotLinkedCard({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SpaceEmpty(
        icon: Symbols.link_off_rounded,
        title: 'prod.home.notLinkedTitle'.tr,
        text: 'prod.home.notLinkedText'.tr,
        action: 'prod.home.notLinkedRetry'.tr,
        onAction: onRetry,
      );
}

/// Squelette de chargement (cartes pâles qui pulsent).
class SpaceSkeleton extends StatefulWidget {
  const SpaceSkeleton({super.key, this.count = 3, this.height = 86});
  final int count;
  final double height;

  @override
  State<SpaceSkeleton> createState() => _SpaceSkeletonState();
}

class _SpaceSkeletonState extends State<SpaceSkeleton>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: .45, end: 1.0).animate(_c),
        child: Column(children: [
          for (var i = 0; i < widget.count; i++)
            Container(
              height: widget.height,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .7),
                borderRadius: BorderRadius.circular(24),
              ),
            ),
        ]),
      );
}

/// Feuille de bas d'écran crème avec poignée.
class SpaceSheet extends StatelessWidget {
  const SpaceSheet({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .88),
        padding: EdgeInsets.fromLTRB(
            18,
            10,
            18,
            18 +
                MediaQuery.viewInsetsOf(context).bottom +
                MediaQuery.paddingOf(context).bottom),
        decoration: const BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                      color: AppColors.handle,
                      borderRadius: BorderRadius.circular(9)),
                ),
              ),
              ...children,
            ],
          ),
        ),
      );
}

/// Ligne « libellé : valeur » dans une feuille de détail.
class DetailLine extends StatelessWidget {
  const DetailLine(this.label, this.value, {super.key, this.strong = false});
  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 120,
            child: Text(label, style: jakarta(14, color: AppColors.muted)),
          ),
          Expanded(
            child: Text(value,
                textAlign: TextAlign.right,
                style: jakarta(strong ? 17 : 15,
                    weight: FontWeight.w800, color: AppColors.ink)),
          ),
        ]),
      );
}

/// Demande un motif d'annulation (obligatoire pour l'API). Renvoie le motif.
Future<String?> askCancelReason({
  required String title,
  required String message,
}) =>
    Get.bottomSheet<String>(
      _CancelReasonSheet(title: title, message: message),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );

class _CancelReasonSheet extends StatefulWidget {
  const _CancelReasonSheet({required this.title, required this.message});
  final String title;
  final String message;

  @override
  State<_CancelReasonSheet> createState() => _CancelReasonSheetState();
}

class _CancelReasonSheetState extends State<_CancelReasonSheet> {
  static const _presets = [
    'Erreur de saisie',
    'Montant faux',
    'Saisie en double',
    'Vente annulée',
  ];
  final _text = TextEditingController();
  String? _preset;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String get _reason =>
      _text.text.trim().isNotEmpty ? _text.text.trim() : (_preset ?? '');

  @override
  Widget build(BuildContext context) => SpaceSheet(children: [
        Text(widget.title, style: display(24, color: AppColors.ink)),
        const SizedBox(height: 6),
        Text(widget.message,
            style: jakarta(14, color: AppColors.muted, height: 1.5)),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in _presets)
            Pressable(
              onTap: () => setState(() => _preset = p),
              child: AnimatedContainer(
                duration: Motion.fast,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: _preset == p ? AppColors.forest : Colors.white,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(p,
                    style: jakarta(14,
                        weight: FontWeight.w700,
                        color: _preset == p ? Colors.white : AppColors.ink)),
              ),
            ),
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
          ),
          child: TextField(
            controller: _text,
            maxLines: 2,
            minLines: 1,
            textCapitalization: TextCapitalization.sentences,
            style: jakarta(15, weight: FontWeight.w600, color: AppColors.ink),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: 'Ou écrivez le motif',
              hintStyle: jakarta(15, color: AppColors.faint),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(
            child: Pressable(
              onTap: Get.back,
              child: Container(
                height: 54,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.sand,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text('Garder',
                    style: jakarta(15,
                        weight: FontWeight.w800, color: AppColors.ink)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Pressable(
              onTap:
                  _reason.length < 3 ? null : () => Get.back(result: _reason),
              child: AnimatedOpacity(
                duration: Motion.fast,
                opacity: _reason.length < 3 ? .4 : 1,
                child: Container(
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.red,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text('Annuler la saisie',
                      style: jakarta(15,
                          weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ),
          ),
        ]),
      ]);
}

/// Bloc blanc à bandeau sauge (même style que « Mon carnet »).
class SpacePanel extends StatelessWidget {
  const SpacePanel({
    super.key,
    required this.icon,
    required this.title,
    required this.sub,
    required this.child,
    this.action,
  });

  /// Bouton à droite du bandeau (ex. [PillLink]).
  final Widget? action;

  final IconData icon;
  final String title, sub;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: AppColors.divider, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              color: AppColors.sage,
              child: Row(children: [
                IconTile(icon,
                    size: 38,
                    radius: 12,
                    bg: AppColors.forest,
                    fg: AppColors.lime,
                    iconSize: 20,
                    fill: true),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: jakarta(16,
                              weight: FontWeight.w800,
                              color: AppColors.forest,
                              tracking: -.01)),
                      Text(sub,
                          style: jakarta(12,
                              color: AppColors.forest.withValues(alpha: .7))),
                    ],
                  ),
                ),
                if (action != null) action!,
              ]),
            ),
            child,
          ],
        ),
      );
}

/// Petit bouton pilule blanc avec flèche (« Tout voir », « Gérer »…).
class PillLink extends StatelessWidget {
  const PillLink({super.key, required this.onTap, this.label = 'Tout voir'});
  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label,
                style: jakarta(12.5,
                    weight: FontWeight.w800, color: AppColors.forest)),
            const SizedBox(width: 4),
            Container(
              width: 20,
              height: 20,
              decoration: const BoxDecoration(
                  color: AppColors.forest, shape: BoxShape.circle),
              child: const Sym(Symbols.arrow_forward_rounded,
                  size: 14, color: AppColors.lime),
            ),
          ]),
        ),
      );
}

/// En-tête vert compact des onglets (icône citron, titre, résumé, chargement).
class TabHeader extends StatelessWidget {
  const TabHeader(
      {super.key,
      required this.icon,
      required this.title,
      required this.summary,
      this.loading = false,
      this.bottom,
      this.onBack});
  final IconData icon;
  final String title, summary;
  final bool loading;

  /// Flèche de retour à gauche du titre (onglet ouvert depuis l'accueil).
  final VoidCallback? onBack;

  /// Contenu facultatif sous le titre (ex. boutons).
  final Widget? bottom;

  @override
  Widget build(BuildContext context) => DarkHeader(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (onBack != null) ...[
              SquareIconButton.onDark(onTap: onBack, size: 38),
              const SizedBox(width: 10),
            ],
            IconTile(icon,
                size: 38,
                radius: 13,
                bg: AppColors.lime,
                fg: AppColors.forest,
                iconSize: 21,
                fill: true),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: jakarta(16,
                          weight: FontWeight.w800,
                          color: Colors.white,
                          tracking: -.02)),
                  Text(summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(11, color: AppColors.white(.6))),
                ],
              ),
            ),
            if (loading)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: AppColors.lime),
              ),
          ]),
          if (bottom != null) ...[
            const SizedBox(height: 14),
            bottom!,
          ],
        ]),
      );
}
