import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import 'money_filter.dart';
import 'producer_shell.dart';
import 'space_data.dart';
import 'space_widgets.dart';

String _reasonSentence(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return t;
  return t.endsWith('.') ? t : '$t.';
}

/// Onglet « Finance » : mes charges, mes ventes (avec leur état), mes crédits.
class MoneyTab extends StatelessWidget {
  const MoneyTab({super.key});

  @override
  Widget build(BuildContext context) {
    final shell = Get.find<ProducerShellController>();
    final d = Get.find<ProducerSpace>();
    return Column(children: [
      DarkHeader(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('prod.money.title'.tr,
                style: display(30, color: Colors.white)),
            const SizedBox(height: 4),
            Obx(() {
              final crop =
                  shell.moneyCrop.value.isEmpty ? null : shell.moneyCrop.value;
              final spent = expensesTotalOf(expensesForCrop(d.expenses, crop));
              final paid = salesPaidOf(salesForCrop(d.sales, crop));
              return Text(
                'prod.money.summary'.trParams({
                  'paid': fcfa(paid),
                  'spent': fcfa(spent),
                }),
                style: jakarta(14,
                    weight: FontWeight.w600, color: AppColors.white(.75)),
              );
            }),
            const SizedBox(height: 16),
            Obx(() => _Segments(
                  index: shell.moneyTab.value,
                  labels: [
                    'prod.money.expenses'.tr,
                    'prod.money.sales'.tr,
                    'prod.money.credits'.tr,
                  ],
                  onChanged: (i) {
                    HapticFeedback.selectionClick();
                    shell.moneyTab.value = i;
                  },
                )),
            Obx(() {
              if (shell.moneyTab.value == 2) return const SizedBox.shrink();
              final crops = cropsInMoney(d.expenses, d.sales);
              if (crops.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _CropFilterRow(
                  crops: crops,
                  selected: shell.moneyCrop.value,
                  onChanged: (v) => shell.moneyCrop.value = v,
                ),
              );
            }),
          ],
        ),
      ),
      Expanded(
        child: Obx(() {
          final i = shell.moneyTab.value;
          return AnimatedSwitcher(
            duration: Motion.medium,
            switchInCurve: Motion.smooth,
            child: KeyedSubtree(
              key: ValueKey(i),
              child: switch (i) {
                0 => const _ExpensesList(),
                1 => const _SalesList(),
                _ => const _CreditsList(),
              },
            ),
          );
        }),
      ),
    ]);
  }
}

/// Pastilles Total + cultures, pour filtrer charges et ventes.
class _CropFilterRow extends StatelessWidget {
  const _CropFilterRow({
    required this.crops,
    required this.selected,
    required this.onChanged,
  });

  final List<String> crops;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _FilterChip(
            label: 'prod.money.filterTotal'.tr,
            on: selected.isEmpty,
            onTap: () => onChanged(''),
          ),
          for (final c in crops)
            _FilterChip(
              label: cropLabel(c),
              on: selected.toLowerCase() == c.toLowerCase(),
              onTap: () => onChanged(c),
            ),
        ],
      ),
    );
  }
}

/// Sélecteur à 3 segments sur fond forêt.
class _Segments extends StatelessWidget {
  const _Segments(
      {required this.index, required this.labels, required this.onChanged});

  final int index;
  final List<String> labels;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        height: 50,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.white(.1),
          borderRadius: BorderRadius.circular(18),
        ),
        child: LayoutBuilder(builder: (_, c) {
          final w = c.maxWidth / labels.length;
          return Stack(children: [
            AnimatedPositioned(
              duration: Motion.medium,
              curve: Curves.easeOutCubic,
              left: w * index,
              width: w,
              top: 0,
              bottom: 0,
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.lime,
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            Row(children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(i),
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: Motion.fast,
                        style: jakarta(15,
                            weight: FontWeight.w800,
                            color: i == index
                                ? AppColors.forest
                                : AppColors.white(.8)),
                        child: Text(labels[i]),
                      ),
                    ),
                  ),
                ),
            ]),
          ]);
        }),
      );
}

/// Squelette commun : tirer pour rafraîchir, erreurs, compte non relié.
class _ListFrame extends StatelessWidget {
  const _ListFrame({
    required this.isEmpty,
    required this.empty,
    required this.children,
    this.top,
  });

  final bool isEmpty;
  final Widget empty;
  final List<Widget> children;
  final Widget? top;

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return RefreshIndicator(
      color: AppColors.forest,
      onRefresh: d.load,
      child: Obx(() {
        final body = <Widget>[
          if (d.error.value != null) ...[
            SpaceError(message: d.error.value!, onRetry: d.load),
            const SizedBox(height: 12),
          ],
          if (d.notLinked.value)
            NotLinkedCard(onRetry: d.load)
          else if (!d.loadedOnce.value && d.loading.value)
            const SpaceSkeleton(count: 5)
          else ...[
            if (top != null) top!,
            if (isEmpty) empty else ...children,
          ],
        ];
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics()),
          padding: EdgeInsets.fromLTRB(16, 16, 16, spaceBottomInset(context)),
          children: body,
        );
      }),
    );
  }
}

/// Gros bouton d'ajout en tête de liste.
class _AddButton extends StatelessWidget {
  const _AddButton(
      {required this.label, required this.onTap, this.dark = false});

  final String label;
  final VoidCallback onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Pressable(
          onTap: onTap,
          child: Container(
            height: 60,
            decoration: BoxDecoration(
              color: dark ? AppColors.forest : AppColors.lime,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Sym(Symbols.add_circle_rounded,
                    size: 26,
                    fill: true,
                    color: dark ? AppColors.lime : AppColors.forest),
                const SizedBox(width: 10),
                Text(label,
                    style: jakarta(17,
                        weight: FontWeight.w800,
                        color: dark ? Colors.white : AppColors.forest)),
              ],
            ),
          ),
        ),
      );
}

// ── Charges ──────────────────────────────────────────────────────────────────

/// Refus d'une charge au retour du réseau : montant, culture, raison, correction.
class _ExpenseRefusalBanner extends StatelessWidget {
  const _ExpenseRefusalBanner();

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Obx(() {
      final notice = d.lastExpenseRefusalNotice.value;
      if (notice == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: SpaceCard(
          color: AppColors.redSoft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  'prod.money.expenseRefusedDetail'.trParams({
                    'amount': fcfa(notice.amount),
                    'crop': notice.crop.isEmpty
                        ? 'prod.money.expenseRefusedCropUnknown'.tr
                        : notice.crop,
                    'reason': _reasonSentence(notice.reason),
                  }),
                  style: jakarta(13.5,
                      weight: FontWeight.w700,
                      color: AppColors.redInk,
                      height: 1.4)),
              const SizedBox(height: 10),
              Pressable(
                onTap: () {
                  Get.toNamed(Routes.producerExpenseNew, arguments: {
                    'restore': notice.body,
                    if ('${notice.body['plotCode'] ?? ''}'.trim().isNotEmpty)
                      'plotCode': notice.body['plotCode'],
                    if ('${notice.body['plotClientId'] ?? ''}'
                        .trim()
                        .isNotEmpty)
                      'plotClientId': notice.body['plotClientId'],
                    if ('${notice.body['plotId'] ?? ''}'.trim().isNotEmpty)
                      'plotId': notice.body['plotId'],
                  });
                },
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.forest,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text('prod.money.expenseCorrect'.tr,
                      style: jakarta(13.5,
                          weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
              const SizedBox(height: 8),
              Pressable(
                onTap: d.clearExpenseRefusal,
                child: Text('prod.money.expenseDismiss'.tr,
                    textAlign: TextAlign.center,
                    style: jakarta(13,
                        weight: FontWeight.w700, color: AppColors.redInk)),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class _ExpensesList extends StatelessWidget {
  const _ExpensesList();

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    final shell = Get.find<ProducerShellController>();
    return Obx(() {
      final crop = shell.moneyCrop.value.isEmpty ? null : shell.moneyCrop.value;
      final all = d.expenses.toList();
      final list = expensesForCrop(all, crop);
      final total = expensesTotalOf(list);
      return _ListFrame(
        isEmpty: all.isEmpty,
        top: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _ExpenseRefusalBanner(),
            _AddButton(
              label: 'prod.home.tileExpense'.tr,
              onTap: () => Get.toNamed(Routes.producerExpenseNew),
            ),
          ],
        ),
        empty: SpaceEmpty(
          icon: Symbols.receipt_long_rounded,
          title: 'prod.money.noExpenseTitle'.tr,
          text: 'prod.money.noExpenseText'.tr,
        ),
        children: [
          if (list.isEmpty)
            SpaceEmpty(
              icon: Symbols.eco_rounded,
              title: 'prod.money.filterEmptyTitle'.tr,
              text: 'prod.money.filterEmptyText'.tr,
            )
          else ...[
            FadeSlideIn(child: _Breakdown(list, total: total)),
            const SizedBox(height: 14),
            FadeSlideIn(
              delay: Motion.stagger(1),
              child: LedgerCard(
                icon: Symbols.receipt_long_rounded,
                title: 'prod.money.allExpenses'.tr,
                sub: (list.length > 1
                        ? 'prod.money.expenseCountPl'
                        : 'prod.money.expenseCount')
                    .trParams({
                  'n': '${list.length}',
                  'total': fcfa(total),
                }),
                rows: [for (final e in list) LedgerRow(expense: e)],
                dates: [for (final e in list) e.date],
              ),
            ),
          ],
        ],
      );
    });
  }
}

/// Couleurs des catégories dans « Où va mon argent ».
const _palette = [
  AppColors.forest,
  AppColors.orange,
  AppColors.blue,
  AppColors.purple,
  AppColors.coral,
  AppColors.gray,
];

/// « Où va mon argent » : barre empilée par catégorie + légende.
class _Breakdown extends StatelessWidget {
  const _Breakdown(this.list, {required this.total});
  final List<Expense> list;
  final int total;

  @override
  Widget build(BuildContext context) {
    final byCat = <String, int>{};
    for (final e in list) {
      byCat[e.category] = (byCat[e.category] ?? 0) + e.amount;
    }
    var cats = byCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    // 5 catégories au plus, le reste regroupé.
    if (cats.length > 5) {
      final rest = cats.skip(4).fold<int>(0, (s, c) => s + c.value);
      cats = [...cats.take(4), MapEntry('__autres', rest)];
    }
    final sum = cats.fold<int>(0, (s, c) => s + c.value);
    String label(String k) =>
        k == '__autres' ? 'Autres' : expenseCategoryLabel(k);
    return SpacePanel(
      icon: Symbols.donut_large_rounded,
      title: 'Où va mon argent',
      sub: 'Total des charges : ${fcfa(total > 0 ? total : sum)}',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(children: [
          // Barre empilée : chaque catégorie prend sa part de la largeur.
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 14,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (_, t, __) => Row(children: [
                  for (final (i, c) in cats.indexed)
                    Expanded(
                      flex: (c.value * 1000 * t).round().clamp(1, 1 << 30),
                      child: Container(
                        margin: EdgeInsets.only(
                            right: i == cats.length - 1 ? 0 : 2),
                        color: _palette[i % _palette.length],
                      ),
                    ),
                  Expanded(
                    flex: (sum * 1000 * (1 - t)).round().clamp(0, 1 << 30),
                    child: const ColoredBox(color: AppColors.sand),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final (i, c) in cats.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: _palette[i % _palette.length],
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(label(c.key),
                      style: jakarta(14,
                          weight: FontWeight.w700, color: AppColors.inkSoft)),
                ),
                Text('${sum == 0 ? 0 : (c.value * 100 / sum).round()} %',
                    style: mono(11.5,
                        weight: FontWeight.w700, color: AppColors.muted)),
                const SizedBox(width: 12),
                SizedBox(
                  width: 96,
                  child: Text(fcfa(c.value),
                      textAlign: TextAlign.right,
                      style: mono(12.5,
                          weight: FontWeight.w700, color: AppColors.ink)),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// Liste groupée par jour dans un seul bloc (charges ou ventes).
class LedgerCard extends StatelessWidget {
  const LedgerCard({
    super.key,
    required this.icon,
    required this.title,
    required this.sub,
    required this.rows,
    required this.dates,
  });

  final IconData icon;
  final String title, sub;
  final List<Widget> rows;

  /// Date (AAAA-MM-JJ) de chaque ligne, dans le même ordre que [rows].
  final List<String> dates;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Widget>>{};
    for (var k = 0; k < rows.length; k++) {
      final l = dayLabel(dates[k]);
      groups
          .putIfAbsent('${l[0].toUpperCase()}${l.substring(1)}', () => [])
          .add(rows[k]);
    }
    var i = 0;
    return SpacePanel(
      icon: icon,
      title: title,
      sub: sub,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.all(18),
                child: Text('Rien dans cette liste.',
                    style: jakarta(13, color: AppColors.muted)),
              ),
            for (final MapEntry(key: day, value: list) in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Row(children: [
                  Text(day.toUpperCase(),
                      style: mono(10,
                          weight: FontWeight.w700, color: AppColors.muted)),
                  const SizedBox(width: 6),
                  Text('· ${list.length}',
                      style: mono(10, color: AppColors.faint)),
                ]),
              ),
              for (final (j, r) in list.indexed) ...[
                if (j > 0)
                  const Divider(
                      color: AppColors.divider,
                      height: 1,
                      thickness: 1,
                      indent: 66,
                      endIndent: 16),
                FadeSlideIn(
                  delay:
                      Motion.stagger((++i).clamp(0, 10), step: 40, base: 120),
                  offset: const Offset(30, 0),
                  child: r,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Ligne compacte d'une charge ou d'une vente (carnet, listes).
class LedgerRow extends StatelessWidget {
  const LedgerRow({super.key, this.expense, this.sale})
      : assert(expense != null || sale != null);

  final Expense? expense;
  final Sale? sale;

  @override
  Widget build(BuildContext context) {
    final e = expense;
    final s = sale;
    final (icon, bg, fg) = e != null
        ? (_categoryIcon(e.category), AppColors.sand, AppColors.inkSoft)
        : (
            Symbols.storefront_rounded,
            s!.state == SaleState.refused ? AppColors.redSoft : AppColors.sage,
            s.state == SaleState.refused ? AppColors.redInk : AppColors.forest,
          );
    final title = e != null
        ? (e.label.isEmpty
            ? expenseCategoryLabel(e.category)
            : displayFreeLabel(e.label))
        : 'prod.money.saleTitle'.trParams({'crop': cropLabel(s!.crop)});
    final sub = e != null
        ? uiJoin([
            expenseCategoryLabel(e.category),
            if (e.crop.isNotEmpty) cropLabel(e.crop),
          ])
        : uiJoin([
            _kg(s!.quantityKg),
            if (s.buyer.isNotEmpty) s.buyer,
          ]);
    final amount = e != null ? '−${fcfa(e.amount)}' : '+${fcfa(s!.total)}';
    final amountColor = e != null
        ? AppColors.redInk
        : (s!.state == SaleState.refused ? AppColors.faint : AppColors.forest);
    return Pressable(
      onTap: () => e != null ? showExpenseDetail(e) : showSaleDetail(s!),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        color: Colors.transparent,
        child: Column(children: [
          Row(children: [
            IconTile(icon, size: 40, radius: 13, bg: bg, fg: fg, iconSize: 21),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(14, weight: FontWeight.w800)),
                    Text(sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(12, color: AppColors.muted)),
                  ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(amount,
                  style:
                      mono(12.5, weight: FontWeight.w700, color: amountColor)),
              if (s != null) ...[
                const SizedBox(height: 3),
                _MiniState(s.state),
              ],
            ]),
          ]),
          if (s != null &&
              s.state == SaleState.refused &&
              s.refusalReason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 52, top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                    'prod.money.motif'.trParams({'reason': s.refusalReason}),
                    style: jakarta(12,
                        weight: FontWeight.w700, color: AppColors.redInk)),
              ),
            ),
        ]),
      ),
    );
  }
}

/// État d'une vente en tout petit (texte coloré, sans pastille).
class _MiniState extends StatelessWidget {
  const _MiniState(this.s);
  final SaleState s;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (s) {
      SaleState.pending => ('sale.pending'.tr, AppColors.amberIcon),
      SaleState.validated => ('sale.validated'.tr, AppColors.forest),
      SaleState.refused => ('sale.refused'.tr, AppColors.redInk),
    };
    return Text(label,
        style: jakarta(11, weight: FontWeight.w800, color: color));
  }
}

IconData _categoryIcon(String c) => switch (c) {
      'intrants' => Symbols.compost_rounded,
      "main-d'œuvre" => Symbols.engineering_rounded,
      'transport' => Symbols.local_shipping_rounded,
      'irrigation' => Symbols.water_drop_rounded,
      'location de matériel' => Symbols.agriculture_rounded,
      'foncier' => Symbols.landscape_rounded,
      'amortissement' => Symbols.build_rounded,
      'frais financiers' => Symbols.account_balance_rounded,
      _ => Symbols.receipt_long_rounded,
    };

IconData expenseIcon(String c) => _categoryIcon(c);

Future<void> showExpenseDetail(Expense e) => Get.bottomSheet<void>(
      SpaceSheet(children: [
        Row(children: [
          IconTile(_categoryIcon(e.category),
              size: 52, radius: 18, bg: AppColors.sand, iconSize: 26),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(expenseCategoryLabel(e.category),
                    style: jakarta(13,
                        weight: FontWeight.w700, color: AppColors.muted)),
                Text(
                    e.label.isEmpty
                        ? 'prod.money.expense'.tr
                        : displayFreeLabel(e.label),
                    style: display(22, color: AppColors.ink)),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 16),
        Center(
          child: Text('−${fcfa(e.amount)}',
              style: display(36, color: AppColors.redInk)),
        ),
        const SizedBox(height: 10),
        SpaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(children: [
            DetailLine('prod.money.date'.tr, dayLabel(e.date)),
            if (e.crop.isNotEmpty)
              DetailLine('prod.money.crop'.tr, cropLabel(e.crop)),
            if (e.campaign.isNotEmpty)
              DetailLine('prod.money.campaign'.tr, e.campaign),
            if (e.plotCode.isNotEmpty)
              DetailLine('prod.money.plot'.tr, e.plotCode),
            DetailLine('prod.money.enteredBy'.tr,
                e.mine ? 'prod.money.byMe'.tr : 'prod.money.byCoop'.tr),
          ]),
        ),
        const SizedBox(height: 16),
        if (e.mine)
          _DangerButton(
            label: 'prod.money.cancelExpense'.tr,
            onTap: () async {
              final reason = await askCancelReason(
                title: 'prod.money.cancelExpenseTitle'.tr,
                message: 'prod.money.cancelExpenseMsg'.tr,
              );
              if (reason == null) return;
              try {
                await Get.find<ProducerSpace>().cancelExpense(e, reason);
                Get.back();
                showToast('prod.money.expenseCancelled'.tr,
                    icon: Symbols.check_circle_rounded);
              } on ApiException catch (err) {
                showToast(err.userMessage, icon: Symbols.error_rounded);
              }
            },
          )
        else
          Text(
            'prod.money.expenseCoopOnly'.tr,
            textAlign: TextAlign.center,
            style: jakarta(13.5, color: AppColors.muted, height: 1.45),
          ),
      ]),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );

class _DangerButton extends StatelessWidget {
  const _DangerButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          height: 56,
          decoration: BoxDecoration(
            color: AppColors.redSoft,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Sym(Symbols.undo_rounded,
                  size: 22, color: AppColors.redInk),
              const SizedBox(width: 8),
              Text(label,
                  style: jakarta(16,
                      weight: FontWeight.w800, color: AppColors.redInk)),
            ],
          ),
        ),
      );
}

/// Refus d'une vente à l'envoi : montant, culture, raison, correction.
class _SaleRefusalBanner extends StatelessWidget {
  const _SaleRefusalBanner();

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Obx(() {
      final notice = d.lastSaleRefusalNotice.value;
      if (notice == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: SpaceCard(
          color: AppColors.redSoft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  'prod.money.saleRefusedDetail'.trParams({
                    'amount': fcfa(notice.amount),
                    'crop': notice.crop.isEmpty
                        ? 'prod.money.expenseRefusedCropUnknown'.tr
                        : notice.crop,
                    'reason': _reasonSentence(notice.reason),
                  }),
                  style: jakarta(13.5,
                      weight: FontWeight.w700,
                      color: AppColors.redInk,
                      height: 1.4)),
              const SizedBox(height: 10),
              Pressable(
                onTap: () {
                  Get.toNamed(Routes.producerSaleNew, arguments: {
                    'restore': notice.body,
                  });
                },
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.forest,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text('prod.money.expenseCorrect'.tr,
                      style: jakarta(13.5,
                          weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
              const SizedBox(height: 8),
              Pressable(
                onTap: d.clearSaleRefusal,
                child: Text('prod.money.expenseDismiss'.tr,
                    textAlign: TextAlign.center,
                    style: jakarta(13,
                        weight: FontWeight.w700, color: AppColors.redInk)),
              ),
            ],
          ),
        ),
      );
    });
  }
}

// ── Ventes ───────────────────────────────────────────────────────────────────

class _SalesList extends StatefulWidget {
  const _SalesList();

  @override
  State<_SalesList> createState() => _SalesListState();
}

class _SalesListState extends State<_SalesList> {
  /// null = toutes.
  SaleState? _filter;

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    final shell = Get.find<ProducerShellController>();
    return Obx(() {
      final crop = shell.moneyCrop.value.isEmpty ? null : shell.moneyCrop.value;
      final byCrop = salesForCrop(d.sales, crop);
      final all = d.sales.toList();
      final list = _filter == null
          ? byCrop
          : byCrop.where((s) => s.state == _filter).toList();
      int n(SaleState s) => byCrop.where((x) => x.state == s).length;
      return _ListFrame(
        isEmpty: all.isEmpty,
        top: Column(children: [
          const _SaleRefusalBanner(),
          _AddButton(
            label: 'prod.money.addSale'.tr,
            dark: true,
            onTap: () => Get.toNamed(Routes.producerSaleNew),
          ),
          if (all.isNotEmpty)
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _FilterChip(
                      label: 'prod.money.filterAll'
                          .trParams({'n': '${all.length}'}),
                      on: _filter == null,
                      onTap: () => setState(() => _filter = null)),
                  _FilterChip(
                      label: 'prod.money.filterPending'
                          .trParams({'n': '${n(SaleState.pending)}'}),
                      on: _filter == SaleState.pending,
                      onTap: () => setState(() => _filter = SaleState.pending)),
                  _FilterChip(
                      label: 'prod.money.filterValidated'
                          .trParams({'n': '${n(SaleState.validated)}'}),
                      on: _filter == SaleState.validated,
                      onTap: () =>
                          setState(() => _filter = SaleState.validated)),
                  _FilterChip(
                      label: 'prod.money.filterRefused'
                          .trParams({'n': '${n(SaleState.refused)}'}),
                      on: _filter == SaleState.refused,
                      onTap: () => setState(() => _filter = SaleState.refused)),
                ],
              ),
            ),
          const SizedBox(height: 12),
        ]),
        empty: SpaceEmpty(
          icon: Symbols.storefront_rounded,
          title: 'prod.money.noSaleTitle'.tr,
          text: 'prod.money.noSaleText'.tr,
        ),
        children: [
          if (list.isEmpty)
            SpaceEmpty(
              icon: Symbols.eco_rounded,
              title: 'prod.money.filterEmptyTitle'.tr,
              text: 'prod.money.filterEmptyText'.tr,
            )
          else
            FadeSlideIn(
              child: LedgerCard(
                icon: Symbols.storefront_rounded,
                title: switch (_filter) {
                  SaleState.pending => 'prod.money.salesPendingTitle'.tr,
                  SaleState.validated => 'prod.money.salesValidatedTitle'.tr,
                  SaleState.refused => 'prod.money.salesRefusedTitle'.tr,
                  null => 'prod.money.allSales'.tr,
                },
                sub: () {
                  final counted = _filter == SaleState.refused
                      ? list
                      : [
                          for (final s in list)
                            if (s.state != SaleState.refused) s
                        ];
                  final total = _filter == SaleState.refused
                      ? counted.fold<int>(0, (t, x) => t + x.total)
                      : salesRevenueOf(list);
                  return (counted.length > 1
                          ? 'prod.money.saleCountPl'
                          : 'prod.money.saleCount')
                      .trParams({
                    'n': '${counted.length}',
                    'total': fcfa(total),
                  });
                }(),
                rows: [for (final x in list) LedgerRow(sale: x)],
                dates: [for (final x in list) x.date],
              ),
            ),
        ],
      );
    });
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip(
      {required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: Motion.fast,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? AppColors.ink : Colors.white,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(label,
                style: jakarta(13.5,
                    weight: FontWeight.w800,
                    color: on ? Colors.white : AppColors.inkSoft)),
          ),
        ),
      );
}

String _kg(double v) =>
    '${v == v.roundToDouble() ? fcfa(v, unit: false) : v.toStringAsFixed(1)} kg';

Future<void> showSaleDetail(Sale s) => Get.bottomSheet<void>(
      SpaceSheet(children: [
        Row(children: [
          Expanded(
            child: Text('${cropLabel(s.crop)}, ${_kg(s.quantityKg)}',
                style: display(22, color: AppColors.ink)),
          ),
          StatePill.sale(s.state),
        ]),
        const SizedBox(height: 14),
        Center(
          child: Text('+${fcfa(s.total)}',
              style: display(36,
                  color: s.state == SaleState.refused
                      ? AppColors.faint
                      : AppColors.forest)),
        ),
        const SizedBox(height: 4),
        Center(
          child: Text(
              s.state == SaleState.pending
                  ? 'En attente de validation par votre coopérative'
                  : s.state == SaleState.refused
                      ? 'Refusée : elle ne compte pas dans vos totaux'
                      : 'Validée : elle compte dans vos totaux',
              style: jakarta(13.5, color: AppColors.muted)),
        ),
        if (s.state == SaleState.refused && s.refusalReason.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.redSoft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text('Motif du refus : ${s.refusalReason}',
                style: jakarta(14.5,
                    weight: FontWeight.w700, color: AppColors.redInk)),
          ),
        ],
        const SizedBox(height: 12),
        SpaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(children: [
            DetailLine('Date', dayLabel(s.date)),
            DetailLine('Prix au kilo', fcfa(s.pricePerKg)),
            DetailLine('Déjà payé', fcfa(s.paid)),
            if (s.unpaid > 0) DetailLine('Reste à payer', fcfa(s.unpaid)),
            if (s.buyer.isNotEmpty) DetailLine('Acheteur', s.buyer),
            DetailLine('Circuit', saleChannelLabel(s.channel)),
            if (s.campaign.isNotEmpty) DetailLine('Période', s.campaign),
          ]),
        ),
        const SizedBox(height: 16),
        if (s.state == SaleState.pending && s.mine)
          _DangerButton(
            label: 'Retirer cette vente',
            onTap: () async {
              final reason = await askCancelReason(
                title: 'Retirer la vente ?',
                message:
                    'Possible tant que la coopérative ne l\'a pas validée. Indiquez pourquoi.',
              );
              if (reason == null) return;
              try {
                await Get.find<ProducerSpace>().cancelSale(s, reason);
                Get.back();
                showToast('Vente retirée', icon: Symbols.check_circle_rounded);
              } on ApiException catch (err) {
                showToast(err.userMessage, icon: Symbols.error_rounded);
              }
            },
          ),
      ]),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );

// ── Crédits ──────────────────────────────────────────────────────────────────

class _CreditsList extends StatelessWidget {
  const _CreditsList();

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Obx(() {
      final list = d.credits.toList();
      return _ListFrame(
        isEmpty: list.isEmpty,
        top: list.isEmpty
            ? null
            : FadeSlideIn(
                child: SpaceCard(
                  color: AppColors.forest,
                  child: Row(children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Reste à rembourser',
                              style: jakarta(14,
                                  weight: FontWeight.w700,
                                  color: AppColors.white(.75))),
                          const SizedBox(height: 4),
                          CountUp(
                            value: d.creditsBalance.value.toDouble(),
                            suffix: ' F',
                            style: display(32, color: AppColors.lime),
                          ),
                        ],
                      ),
                    ),
                    const IconTile(Symbols.account_balance_wallet_rounded,
                        size: 56, radius: 18, iconSize: 28),
                  ]),
                ),
              ),
        empty: SpaceEmpty(
          icon: Symbols.account_balance_wallet_rounded,
          title: 'prod.money.noCreditTitle'.tr,
          text: 'prod.money.noCreditText'.tr,
        ),
        children: [
          const SpaceSection('Mes crédits'),
          for (var i = 0; i < list.length; i++)
            FadeSlideIn(
              delay: Motion.stagger(i, base: 60, step: 40),
              child: _CreditCard(list[i]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: Text(
                'Les crédits sont gérés par votre coopérative : vous les consultez ici, sans pouvoir les modifier.',
                textAlign: TextAlign.center,
                style: jakarta(13, color: AppColors.muted, height: 1.45)),
          ),
        ],
      );
    });
  }
}

class _CreditFig extends StatelessWidget {
  const _CreditFig(
      {required this.label, required this.value, this.alert = false});
  final String label, value;
  final bool alert;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style:
                  jakarta(12, weight: FontWeight.w700, color: AppColors.muted)),
          Text(value,
              style:
                  display(18, color: alert ? AppColors.redInk : AppColors.ink)),
        ],
      );
}

class _CreditCard extends StatelessWidget {
  const _CreditCard(this.c);
  final Credit c;

  @override
  Widget build(BuildContext context) {
    final late = c.status == 'en retard';
    final done = c.status == 'soldé';
    final upcoming = c.schedule
        .where((e) => (DateTime.tryParse(e.$1) ?? DateTime(0))
            .isAfter(DateTime.now().subtract(const Duration(days: 1))))
        .take(3)
        .toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SpaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(c.purpose.isEmpty ? 'Crédit' : c.purpose,
                    style: jakarta(17,
                        weight: FontWeight.w800, color: AppColors.ink)),
              ),
              StatePill(
                done ? 'Soldé' : (late ? 'En retard' : 'En cours'),
                bg: done
                    ? AppColors.sage
                    : (late ? AppColors.redSoft : AppColors.blueBg),
                fg: done
                    ? AppColors.forest
                    : (late ? AppColors.redInk : AppColors.blueInk),
              ),
            ]),
            const SizedBox(height: 4),
            Text(
                'Accordé le ${dayLabel(c.grantedAt)}${c.rateProvided && c.ratePct > 0 ? ', ${c.ratePct.toStringAsFixed(c.ratePct % 1 == 0 ? 0 : 1)} %' : ''}',
                style: jakarta(13, color: AppColors.muted)),
            const SizedBox(height: 4),
            Text(
                c.interests == null
                    ? 'prod.money.creditInterestMissing'.tr
                    : (c.interestsEstimated
                        ? 'prod.money.creditInterestEstimate'
                            .trParams({'amount': fcfa(c.interests!)})
                        : 'prod.money.creditInterest'
                            .trParams({'amount': fcfa(c.interests!)})),
                style: jakarta(13, color: AppColors.muted)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: _CreditFig(
                    label: 'prod.money.creditGranted'.tr,
                    value: fcfa(c.amount)),
              ),
              Expanded(
                child: _CreditFig(
                    label: 'prod.money.creditRepaid'.tr, value: fcfa(c.repaid)),
              ),
              Expanded(
                child: _CreditFig(
                    label: 'prod.money.creditLeft'.tr,
                    value: fcfa(c.remaining),
                    alert: late),
              ),
            ]),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Text('${(c.progress * 100).round()} % remboursé',
                  style: jakarta(13,
                      weight: FontWeight.w800, color: AppColors.forest)),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: c.progress),
                duration: const Duration(milliseconds: 1000),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => LinearProgressIndicator(
                  value: v,
                  minHeight: 10,
                  backgroundColor: AppColors.sand,
                  color: late ? AppColors.red : AppColors.forest,
                ),
              ),
            ),
            if (upcoming.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('Prochaines échéances',
                  style: jakarta(13,
                      weight: FontWeight.w800, color: AppColors.inkSoft)),
              const SizedBox(height: 6),
              for (final (date, amount) in upcoming)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    const Sym(Symbols.event_rounded,
                        size: 18, color: AppColors.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(dayLabel(date),
                          style: jakarta(14, color: AppColors.inkSoft)),
                    ),
                    Text(fcfa(amount),
                        style: jakarta(14,
                            weight: FontWeight.w800, color: AppColors.ink)),
                  ]),
                ),
            ] else if (c.nextDueAt.isNotEmpty && !done) ...[
              const SizedBox(height: 10),
              Text('Prochaine échéance : ${dayLabel(c.nextDueAt)}',
                  style: jakarta(13.5,
                      weight: FontWeight.w700, color: AppColors.inkSoft)),
            ],
          ],
        ),
      ),
    );
  }
}
