import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../routes/app_routes.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import 'campaign_widgets.dart';
import 'money_tab.dart';
import 'my_plots.dart';
import 'producer_shell.dart';
import 'fiche_complete.dart';
import 'space_data.dart';
import 'space_tiles.dart';
import 'space_widgets.dart';
import 'unconfirmed_panel.dart';

/// Accueil du producteur, dans le style de l'accueil d'origine : en-tête
/// compact avec 3 compteurs, grille de 4 tuiles, puis l'historique groupé
/// par jour. Tout vient de l'API (`/me/summary`, `/me/expenses`, `/me/sales`).
class ProducerHomeTab extends StatelessWidget {
  const ProducerHomeTab({super.key});

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Column(children: [
      const _Header(),
      Expanded(
        child: RefreshIndicator(
          color: AppColors.forest,
          onRefresh: d.load,
          child: Obx(() {
            final loading = !d.loadedOnce.value && d.loading.value;
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics()),
              padding:
                  EdgeInsets.fromLTRB(16, 14, 16, spaceBottomInset(context)),
              children: [
                if (d.error.value != null) ...[
                  SpaceError(message: d.error.value!, onRetry: d.load),
                  const SizedBox(height: 12),
                ],
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: UnconfirmedProducerBanner(compact: true),
                ),
                Obx(() {
                  final session = Get.find<SessionService>();
                  final n = session.pending.length;
                  if (n == 0) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Pressable(
                      onTap: () => Get.toNamed(Routes.sync),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                            color: AppColors.amberSoft,
                            borderRadius: BorderRadius.circular(20)),
                        child: Text(
                            'prod.home.syncPending'.trParams({'n': '$n'}),
                            style: jakarta(13,
                                weight: FontWeight.w700,
                                color: AppColors.amberInk)),
                      ),
                    ),
                  );
                }),
                if (d.notLinked.value) ...[
                  // Sans fiche producteur, l'API refuse tout (`NOT_LINKED`) :
                  // on bloque l'accueil et on pousse vers le dossier.
                  const FadeSlideIn(child: _DossierGate()),
                  const SizedBox(height: 14),
                  const _LockedTiles(),
                ] else ...[
                  if (d.ficheMissing.isNotEmpty) ...[
                    const FadeSlideIn(child: _FicheAlert()),
                    const SizedBox(height: 14),
                  ],
                  const _Tiles(),
                  const SizedBox(height: 14),
                  if (!loading) const _Notices(),
                  if (!loading) const CampaignCarousel(),
                  const SizedBox(height: 4),
                  if (loading)
                    const SpaceSkeleton(count: 3, height: 64)
                  else
                    const _History(),
                ],
              ],
            );
          }),
        ),
      ),
    ]);
  }
}

String _headerDate(DateTime d) => localizedLongDate(d);

// ───────────────────────────── en-tête

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    final s = Get.find<SessionService>();
    final shell = Get.find<ProducerShellController>();
    return DarkHeader(
      child: Obx(() {
        final me = s.profile.value ?? s.producerUser.value;
        final full = d.producerName.value.isNotEmpty
            ? d.producerName.value
            : (me?.name ?? '');
        final parts =
            full.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty);
        final first = parts.isEmpty ? '' : parts.first;
        final initials = parts.isEmpty
            ? '?'
            : (parts.length == 1
                    ? parts.first[0]
                    : '${parts.first[0]}${parts.last[0]}')
                .toUpperCase();
        final coop = me?.scoopName ?? s.scoop;
        // final running = d.campaigns.where((c) => c.running).length;
        return Column(children: [
          Row(children: [
            Pressable(
              onTap: () => shell.go(4),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: AppColors.lime,
                    borderRadius: BorderRadius.circular(13)),
                alignment: Alignment.center,
                child: Text(initials,
                    style: jakarta(13,
                        weight: FontWeight.w800, color: AppColors.forest)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        first.isEmpty
                            ? 'prod.home.hello'.tr
                            : '${'prod.home.hello'.tr} $first',
                        style: jakarta(16,
                            weight: FontWeight.w800,
                            color: Colors.white,
                            tracking: -.02)),
                    Text(
                        uiJoin([
                          _headerDate(DateTime.now()),
                          if (coop.isNotEmpty) coop,
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(11, color: AppColors.white(.6))),
                  ]),
            ),
            if (d.loading.value)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: AppColors.lime),
              )
            else
              PulseDot(
                  color: d.error.value == null
                      ? AppColors.green
                      : AppColors.orange,
                  size: 8),
          ]),
          const SizedBox(height: 14),
          Obx(() => !s.offlineExpired.value
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('offline.expired'.tr,
                      style: jakarta(12.5,
                          color: AppColors.white(.85), height: 1.35)),
                )),
          IntrinsicHeight(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SpaceStat(
                text: fcfaShort(d.salesPaid.value),
                active: d.salesPaid.value > 0,
                label: 'prod.home.salesPaid'.tr,
                i: 0,
              ),
              const SizedBox(width: 6),
              SpaceStat(
                text: fcfaShort(d.expensesTotal.value),
                active: d.expensesTotal.value > 0,
                label: 'prod.home.charges'.tr,
                i: 1,
              ),
              const SizedBox(width: 6),
              SpaceStat(
                count: d.salesPending.value,
                active: d.salesPending.value > 0,
                label: d.salesPending.value > 1
                    ? 'prod.home.salesPending'.tr
                    : 'prod.home.salePending'.tr,
                i: 2,
              ),
              // Compteur « campagnes en cours » mis de côté (à réactiver au besoin) :
              // const SizedBox(width: 6),
              // SpaceStat(
              // count: running,
              // active: running > 0,
              // label: running > 1 ? 'campagnes en cours' : 'campagne en cours',
              // i: 3,
              // ),
            ]),
          ),
        ]);
      }),
    );
  }
}

// ───────────────────────────── tuiles

class _Tiles extends StatelessWidget {
  const _Tiles();

  @override
  Widget build(BuildContext context) {
    final shell = Get.find<ProducerShellController>();
    final d = Get.find<ProducerSpace>();
    final tiles = [
      SpaceTile(
        icon: Symbols.storefront_rounded,
        title: 'prod.home.tileSale'.tr,
        variant: TileVariant.lime,
        onTap: () => Get.toNamed(Routes.producerSaleNew),
      ),
      SpaceTile(
        icon: Symbols.receipt_long_rounded,
        title: 'prod.home.tileExpense'.tr,
        variant: TileVariant.forest,
        onTap: () => Get.toNamed(Routes.producerExpenseNew),
      ),
      SpaceTile(
        icon: Symbols.my_location_rounded,
        title: 'prod.home.tileSurvey'.tr,
        variant: TileVariant.white,
        onTap: MyPlots.survey,
      ),
      SpaceTile(
        icon: Symbols.payments_rounded,
        title: 'prod.home.tileMoney'.tr,
        variant: TileVariant.amber,
        badge: d.salesPending,
        onTap: () => shell.openMoney(1),
      ),
    ];
    return GridView(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        mainAxisExtent: 150,
      ),
      children: [
        for (final (i, t) in tiles.indexed)
          FadeSlideIn(
              delay: Motion.stagger(i, base: 220, step: 70),
              scale: .85,
              child: t),
      ],
    );
  }
}

// ───────────────────────────── bandeaux (refus, crédit)

class _Notices extends StatelessWidget {
  const _Notices();

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    final shell = Get.find<ProducerShellController>();
    return Obx(() {
      final refused = d.salesRefused.value;
      final credit = d.creditsBalance.value;
      return Column(children: [
        if (refused > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _Banner(
              icon: Symbols.cancel_rounded,
              bg: AppColors.redSoft,
              ink: AppColors.redInk,
              title: refused > 1
                  ? 'prod.home.salesRefused'.trParams({'n': '$refused'})
                  : 'prod.home.saleRefused'.tr,
              sub: 'prod.home.saleRefusedSub'.tr,
              onTap: () => shell.openMoney(1),
            ),
          ),
        if (credit > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _Banner(
              icon: Symbols.account_balance_wallet_rounded,
              bg: AppColors.blueBg,
              ink: AppColors.blueInk,
              title: 'prod.home.creditDue'.trParams({'amount': fcfa(credit)}),
              sub: 'prod.home.creditDueSub'.tr,
              onTap: () => shell.openMoney(2),
            ),
          ),
      ]);
    });
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.bg,
    required this.ink,
    required this.title,
    required this.sub,
    required this.onTap,
  });

  final IconData icon;
  final Color bg, ink;
  final String title, sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FadeSlideIn(
        delay: const Duration(milliseconds: 500),
        child: Pressable(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: bg, borderRadius: BorderRadius.circular(24)),
            child: Row(children: [
              IconTile(icon,
                  size: 48, radius: 16, bg: ink, fg: bg, iconSize: 24),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style:
                              jakarta(15, weight: FontWeight.w800, color: ink)),
                      const SizedBox(height: 2),
                      Text(sub, style: jakarta(12.5, color: ink)),
                    ]),
              ),
              NudgeX(
                  child:
                      Sym(Symbols.arrow_forward_rounded, size: 24, color: ink)),
            ]),
          ),
        ),
      );
}

// ───────────────────────────── dossier obligatoire

/// Carte bloquante : le compte n'a pas encore de fiche producteur.
/// Fiche liée mais incomplète (`missing` de `GET /me/producer`) : on le dit
/// et on mène à « Compléter ma fiche ».
class _FicheAlert extends StatelessWidget {
  const _FicheAlert();

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Obx(() {
      final missing = d.ficheMissing.toList();
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
              color: AppColors.amberInk.withValues(alpha: .35), width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Breathing(
                child: IconTile(Symbols.priority_high_rounded,
                    size: 50,
                    radius: 17,
                    bg: AppColors.amberIconBg,
                    fg: AppColors.amberInk,
                    iconSize: 26,
                    fill: true),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text('prod.home.ficheIncomplete'.tr,
                    style:
                        jakarta(18, weight: FontWeight.w800, tracking: -.02)),
              ),
            ]),
            const SizedBox(height: 10),
            Text(
                'prod.home.ficheMissing'.trParams({
                  'fields': missing.map(ficheFieldLabel).join(', '),
                }),
                style: jakarta(13.5, color: AppColors.inkSoft, height: 1.4)),
            const SizedBox(height: 16),
            SwipeCta.dark(
              label: 'prod.home.swipeFiche'.tr,
              icon: Symbols.badge_rounded,
              onConfirm: openFicheComplete,
            ),
          ],
        ),
      );
    });
  }
}

class _DossierGate extends StatelessWidget {
  const _DossierGate();

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Obx(() {
      final st = d.dossierStatus.value;
      final (title, text, cta, icon, bg, fg) = switch (st) {
        'soumis' || 'en examen' => (
            'prod.home.dossierExamTitle'.tr,
            'prod.home.dossierExamText'.tr,
            'prod.home.dossierExamCta'.tr,
            Symbols.hourglass_top_rounded,
            AppColors.blueSoft,
            AppColors.blueInk,
          ),
        'complément demandé' => (
            'prod.home.dossierFixTitle'.tr,
            'prod.home.dossierFixText'.tr,
            'prod.home.dossierFixCta'.tr,
            Symbols.edit_note_rounded,
            AppColors.amberIconBg,
            AppColors.amberInk,
          ),
        'refusé' => (
            'prod.home.dossierRefusedTitle'.tr,
            'prod.home.dossierRefusedText'.tr,
            'prod.home.dossierRefusedCta'.tr,
            Symbols.block_rounded,
            AppColors.redSoft,
            AppColors.redInk,
          ),
        'approuvé' => (
            'prod.home.dossierApprovedTitle'.tr,
            'prod.home.dossierApprovedText'.tr,
            'prod.home.dossierExamCta'.tr,
            Symbols.verified_rounded,
            AppColors.lime,
            AppColors.forest,
          ),
        'brouillon' => (
            'prod.home.dossierDraftTitle'.tr,
            'prod.home.dossierDraftText'.tr,
            'prod.home.dossierDraftCta'.tr,
            Symbols.priority_high_rounded,
            AppColors.redSoft,
            AppColors.redInk,
          ),
        _ => (
            'prod.home.dossierMissingTitle'.tr,
            'prod.home.dossierMissingText'.tr,
            'prod.home.dossierMissingCta'.tr,
            Symbols.priority_high_rounded,
            AppColors.redSoft,
            AppColors.redInk,
          ),
      };
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: fg.withValues(alpha: .35), width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Breathing(
                child: IconTile(icon,
                    size: 50,
                    radius: 17,
                    bg: bg,
                    fg: fg,
                    iconSize: 26,
                    fill: true),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title,
                    style:
                        jakarta(18, weight: FontWeight.w800, tracking: -.02)),
              ),
            ]),
            const SizedBox(height: 10),
            Text(text,
                style: jakarta(13.5, color: AppColors.inkSoft, height: 1.4)),
            const SizedBox(height: 16),
            SwipeCta.dark(
              label: 'prod.home.swipeCta'.trParams({'cta': cta}),
              icon: Symbols.folder_shared_rounded,
              onConfirm: () async {
                await Get.toNamed(Routes.producerDossier);
                await d.load();
              },
            ),
          ],
        ),
      );
    });
  }
}

/// Tuiles grisées : visibles mais inactives tant que le dossier n'est pas validé.
class _LockedTiles extends StatelessWidget {
  const _LockedTiles();

  @override
  Widget build(BuildContext context) => Stack(children: [
        const IgnorePointer(
          child: Opacity(opacity: .32, child: _Tiles()),
        ),
        Positioned.fill(
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.ink,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Sym(Symbols.lock_rounded,
                    size: 16, fill: true, color: AppColors.lime),
                const SizedBox(width: 6),
                Text('prod.home.locked'.tr,
                    style: jakarta(12.5,
                        weight: FontWeight.w800, color: Colors.white)),
              ]),
            ),
          ),
        ),
      ]);
}

// ───────────────────────────── historique

/// Charges et ventes mêlées, groupées par jour, de la plus récente à la plus ancienne.
class _History extends StatelessWidget {
  const _History();

  static const _max = 5;

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    final shell = Get.find<ProducerShellController>();
    return Obx(() {
      final items = <_Item>[
        for (final e in d.expenses) _Item.expense(e),
        for (final s in d.sales) _Item.sale(s),
      ]..sort((a, b) => b.date.compareTo(a.date));
      final shown = items.take(_max);
      final groups = <String, List<_Item>>{};
      for (final it in shown) {
        final label = dayLabel(it.date);
        groups
            .putIfAbsent(
                '${label[0].toUpperCase()}${label.substring(1)}', () => [])
            .add(it);
      }
      final at = d.lastLoad.value;
      var i = 0;
      return FadeSlideIn(
        delay: const Duration(milliseconds: 600),
        child: Container(
          margin: const EdgeInsets.only(top: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppColors.divider, width: 1.2),
          ),
          clipBehavior: Clip.antiAlias,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Bandeau de titre, en vert sauge pour se détacher des tuiles.
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              color: AppColors.sage,
              child: Row(children: [
                const IconTile(Symbols.menu_book_rounded,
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
                        Text('prod.home.ledger'.tr,
                            style: jakarta(16,
                                weight: FontWeight.w800,
                                color: AppColors.forest,
                                tracking: -.01)),
                        Text(
                            items.isEmpty
                                ? 'prod.home.ledgerEmptySub'.tr
                                : items.length > _max
                                    ? 'prod.home.ledgerLast'.trParams({
                                        'n': '$_max',
                                        'total': '${items.length}',
                                      })
                                    : (items.length > 1
                                            ? 'prod.home.ledgerCountPl'
                                            : 'prod.home.ledgerCount')
                                        .trParams({'n': '${items.length}'}),
                            style: jakarta(12,
                                color: AppColors.forest.withValues(alpha: .7))),
                      ]),
                ),
                if (items.length > _max)
                  PillLink(onTap: () => shell.openMoney(0)),
              ]),
            ),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(18),
                child: Text('prod.home.ledgerHint'.tr,
                    style: jakarta(13, color: AppColors.muted, height: 1.4)),
              ),
            for (final MapEntry(key: day, value: list) in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Row(children: [
                  Text(day.toUpperCase(),
                      style: mono(10,
                          weight: FontWeight.w700, color: AppColors.muted)),
                  const SizedBox(width: 6),
                  Text('${list.length}',
                      style: mono(10, color: AppColors.faint)),
                ]),
              ),
              for (final (j, it) in list.indexed) ...[
                if (j > 0)
                  const Divider(
                      color: AppColors.divider,
                      height: 1,
                      thickness: 1,
                      indent: 66,
                      endIndent: 16),
                FadeSlideIn(
                  delay: Motion.stagger(++i, step: 50, base: 650),
                  offset: const Offset(30, 0),
                  child: LedgerRow(expense: it.expense, sale: it.sale),
                ),
              ],
            ],
            if (at != null)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: AppColors.divider)),
                ),
                child:
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Sym(Symbols.cloud_done_rounded,
                      size: 14, color: AppColors.gray),
                  const SizedBox(width: 6),
                  Text(
                      (d.fromCache.value
                              ? 'prod.home.fromCache'
                              : 'prod.home.fromServer')
                          .trParams({
                        'time':
                            '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
                      }),
                      style: mono(10, color: AppColors.gray)),
                ]),
              ),
          ]),
        ),
      );
    });
  }
}

class _Item {
  _Item.expense(Expense e)
      : date = e.date,
        expense = e,
        sale = null;
  _Item.sale(Sale s)
      : date = s.date,
        sale = s,
        expense = null;

  final String date;
  final Expense? expense;
  final Sale? sale;
}
