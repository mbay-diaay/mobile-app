import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../data/commerce_catalog.dart';
import '../../data/mock_data.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import 'shell.dart';

/// Ouvre la feuille récolte (raccourci fiche producteur).
Future<void> openHarvestSheet({Producer? producer}) =>
    _HarvestSheet.open(prefill: producer);

/// Onglet Production : récoltes, destinations hors vente, évolution CA / charges.
class ProductionTab extends StatelessWidget {
  const ProductionTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    return Column(children: [
      DarkHeader(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Production',
              style: display(28, color: Colors.white)),
          const SizedBox(height: 4),
          Text(
            'Récoltes, destinations (hors vente) et évolution du chiffre d’affaires.',
            style: jakarta(12.5, color: AppColors.white(.7)),
          ),
          const SizedBox(height: 14),
          Obx(() {
            final sales = s.salesTotal;
            final expenses = s.expensesTotal;
            final delta = sales - expenses;
            return Row(children: [
              _kpi('CA ventes', '${_fmt(sales)} F', AppColors.lime),
              const SizedBox(width: 8),
              _kpi('Charges', '${_fmt(expenses)} F', AppColors.amberSoft),
              const SizedBox(width: 8),
              _kpi(
                delta >= 0 ? 'Excédent' : 'Déficit',
                '${_fmt(delta.abs())} F',
                delta >= 0 ? AppColors.green : AppColors.coral,
              ),
            ]);
          }),
        ]),
      ),
      Expanded(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding:
              EdgeInsets.fromLTRB(16, 14, 16, ShellView.bottomInset(context)),
          children: [
            Row(children: [
              Expanded(
                child: _ActionTile(
                  icon: Symbols.agriculture_rounded,
                  title: 'Saisir une récolte',
                  sub: 'Aide producteur · quantités',
                  onTap: () => _HarvestSheet.open(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ActionTile(
                  icon: Symbols.swap_horiz_rounded,
                  title: 'Destination',
                  sub: 'Autoconso · transf. · perte',
                  forest: true,
                  onTap: () => _DestinationSheet.open(),
                ),
              ),
            ]),
            const SizedBox(height: 18),
            const _PeriodEvolutionCard(),
            const SizedBox(height: 18),
            Text('Récoltes', style: jakarta(16, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            Obx(() {
              final list = s.harvests;
              if (list.isEmpty) {
                return _empty(
                    'Aucune récolte saisie',
                    'Le technicien peut noter ici les quantités pour le producteur.');
              }
              return Column(children: [
                for (final e in list.take(12))
                  _entryCard(e, Symbols.agriculture_rounded),
              ]);
            }),
            const SizedBox(height: 18),
            Text('Journal récent',
                style: jakarta(16, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            Obx(() {
              final list = s.commerceLedger;
              if (list.isEmpty) {
                return _empty('Journal vide',
                    'Ventes, charges, récoltes et destinations s’affichent ici.');
              }
              return Column(children: [
                for (final e in list.take(20))
                  _entryCard(
                    e,
                    e.kind == 'expense'
                        ? Symbols.payments_rounded
                        : e.kind == 'harvest'
                            ? Symbols.agriculture_rounded
                            : e.kind == 'destination'
                                ? Symbols.swap_horiz_rounded
                                : Symbols.shopping_bag_rounded,
                  ),
              ]);
            }),
          ],
        ),
      ),
    ]);
  }

  static String _fmt(double v) {
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)} M';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(v >= 10000 ? 0 : 1)} k';
    return v.toStringAsFixed(v % 1 == 0 ? 0 : 0);
  }

  static Widget _kpi(String label, String value, Color tint) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
              color: AppColors.white(.1),
              borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value,
                style: jakarta(15, weight: FontWeight.w800, color: tint)),
            const SizedBox(height: 2),
            Text(label, style: jakarta(10, color: AppColors.white(.65))),
          ]),
        ),
      );

  static Widget _legendDot(Color c, String label) => Row(children: [
        Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: jakarta(11, color: AppColors.muted)),
      ]);

  static Widget _empty(String title, String sub) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: jakarta(14, weight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(sub, style: jakarta(12, color: AppColors.muted)),
        ]),
      );

  static Widget _entryCard(CommerceEntry e, IconData icon) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          IconTile(icon, size: 42, radius: 13, iconSize: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(13, weight: FontWeight.w700)),
                  Text(e.producerName,
                      style: jakarta(11, color: AppColors.muted)),
                ]),
          ),
          if (e.qty > 0)
            Text('${e.qty.toStringAsFixed(e.qty % 1 == 0 ? 0 : 1)} ${e.unit}',
                style: jakarta(12, weight: FontWeight.w800)),
        ]),
      );
}

class _PeriodEvolutionCard extends StatefulWidget {
  const _PeriodEvolutionCard();

  @override
  State<_PeriodEvolutionCard> createState() => _PeriodEvolutionCardState();
}

class _PeriodEvolutionCardState extends State<_PeriodEvolutionCard> {
  String period = 'week';

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text('Évolution',
              style: jakarta(16, weight: FontWeight.w800)),
        ),
        _PeriodChip(
          label: 'Semaine',
          selected: period == 'week',
          onTap: () => setState(() => period = 'week'),
        ),
        const SizedBox(width: 6),
        _PeriodChip(
          label: 'Mois',
          selected: period == 'month',
          onTap: () => setState(() => period = 'month'),
        ),
      ]),
      const SizedBox(height: 8),
      Obx(() {
        final _ = s.commerceLedger.length;
        final series = s.commerceSeries(period: period);
        final salesSum = series.fold<double>(0, (a, e) => a + e.sales);
        final expSum = series.fold<double>(0, (a, e) => a + e.expenses);
        final maxBar = [
          ...series.map((e) => e.sales),
          ...series.map((e) => e.expenses),
          1.0,
        ].reduce((a, b) => a > b ? a : b);
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(20)),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 120,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final b in series)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1),
                            child: _DayBars(
                              sales: b.sales,
                              expenses: b.expenses,
                              max: maxBar,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  ProductionTab._legendDot(AppColors.forest, 'Ventes'),
                  const SizedBox(width: 12),
                  ProductionTab._legendDot(AppColors.orange, 'Charges'),
                  const Spacer(),
                  Text(
                    '${ProductionTab._fmt(salesSum)} / ${ProductionTab._fmt(expSum)} F',
                    style: jakarta(12, weight: FontWeight.w800),
                  ),
                ]),
                const SizedBox(height: 8),
                Text(
                  salesSum == 0 && expSum == 0
                      ? 'Pas encore de saisie sur cette période.'
                      : (salesSum >= expSum
                          ? 'Les ventes couvrent les charges sur la période.'
                          : 'Les charges dépassent les ventes — à surveiller.'),
                  style: jakarta(12, color: AppColors.muted),
                ),
              ]),
        );
      }),
    ]);
  }
}

class _PeriodChip extends StatelessWidget {
  const _PeriodChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.forest : Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(label,
              style: jakarta(11,
                  weight: FontWeight.w700,
                  color: selected ? Colors.white : AppColors.forest)),
        ),
      );
}

class _DayBars extends StatelessWidget {
  const _DayBars({
    required this.sales,
    required this.expenses,
    required this.max,
  });
  final double sales;
  final double expenses;
  final double max;

  @override
  Widget build(BuildContext context) {
    final sh = max <= 0 ? 0.0 : (sales / max).clamp(0.0, 1.0);
    final eh = max <= 0 ? 0.0 : (expenses / max).clamp(0.0, 1.0);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Container(
            height: 8 + 100 * sh,
            decoration: BoxDecoration(
              color: AppColors.forest,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
        const SizedBox(width: 1),
        Expanded(
          child: Container(
            height: 8 + 100 * eh,
            decoration: BoxDecoration(
              color: AppColors.orange,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
    this.forest = false,
  });
  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;
  final bool forest;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: forest ? AppColors.forest : AppColors.lime,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Sym(icon,
                size: 26,
                color: forest ? AppColors.lime : AppColors.forest),
            const SizedBox(height: 10),
            Text(title,
                style: jakarta(14,
                    weight: FontWeight.w800,
                    color: forest ? Colors.white : AppColors.ink)),
            const SizedBox(height: 2),
            Text(sub,
                style: jakarta(11,
                    color: forest
                        ? AppColors.white(.7)
                        : AppColors.forest.withValues(alpha: .75))),
          ]),
        ),
      );
}

class _HarvestSheet {
  static Future<void> open({Producer? prefill}) async {
    final session = Get.find<SessionService>();
    final list = session.activeProducers;
    Producer? initial;
    if (prefill != null) {
      initial = list.where((p) => p.code == prefill.code).firstOrNull;
    }
    initial ??= list.isEmpty ? null : list.first;
    final producer = Rxn<Producer>(initial);
    final product = TextEditingController();
    final qty = TextEditingController();
    final unit = CommerceCatalog.saleUnits.first.obs;

    await Get.bottomSheet(
      Container(
        decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                      child: Container(
                          width: 40,
                          height: 5,
                          decoration: BoxDecoration(
                              color: AppColors.handle,
                              borderRadius: BorderRadius.circular(3)))),
                  const SizedBox(height: 12),
                  Text('Saisir une récolte', style: display(22)),
                  const SizedBox(height: 6),
                  Text(
                      'Le technicien note pour le producteur (quantité + unité).',
                      style: jakarta(12, color: AppColors.muted)),
                  const SizedBox(height: 12),
                  if (list.isEmpty)
                    Text('Aucun producteur dans l’annuaire.',
                        style: jakarta(13, color: AppColors.coral))
                  else
                    Obx(() {
                      final selected = producer.value == null
                          ? null
                          : list
                              .where((p) => p.code == producer.value!.code)
                              .firstOrNull;
                      return DropdownButtonFormField<Producer>(
                        value: selected,
                        decoration: _dec('Producteur'),
                        items: [
                          for (final p in list)
                            DropdownMenuItem(value: p, child: Text(p.name)),
                        ],
                        onChanged: (p) => producer.value = p,
                      );
                    }),
                  const SizedBox(height: 10),
                  TextField(
                      controller: product,
                      decoration: _dec('Culture / produit')),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: qty,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        decoration: _dec('Quantité'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Obx(() => DropdownButtonFormField<String>(
                            value: unit.value,
                            decoration: _dec('Unité'),
                            items: [
                              for (final u in CommerceCatalog.saleUnits)
                                DropdownMenuItem(value: u, child: Text(u)),
                            ],
                            onChanged: (u) {
                              if (u != null) unit.value = u;
                            },
                          )),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  SwipeCta(
                    label: 'Glissez pour enregistrer',
                    icon: Symbols.agriculture_rounded,
                    onConfirm: () {
                      final p = producer.value;
                      final q =
                          double.tryParse(qty.text.replaceAll(',', '.')) ?? 0;
                      if (p == null ||
                          product.text.trim().isEmpty ||
                          q <= 0) {
                        showToast('Producteur, produit et quantité requis',
                            icon: Symbols.error_rounded);
                        return;
                      }
                      final label =
                          'Récolte · ${p.name} · ${product.text.trim()} · ${qty.text} ${unit.value}';
                      session.recordCommerce(
                        CommerceEntry(
                          kind: 'harvest',
                          label: label,
                          producerName: p.name,
                          producerCode: p.code,
                          amount: 0,
                          qty: q,
                          unit: unit.value,
                          category: 'Récolte',
                          at: DateTime.now(),
                        ),
                        icon: Symbols.agriculture_rounded,
                      );
                      Get.back();
                      showToast('Récolte enregistrée',
                          icon: Symbols.check_circle_rounded);
                    },
                  ),
                ]),
          ),
        ),
      ),
      isScrollControlled: true,
    );
    product.dispose();
    qty.dispose();
  }

  static InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none),
      );
}

class _DestinationSheet {
  static Future<void> open({Producer? prefill}) async {
    final session = Get.find<SessionService>();
    final list = session.activeProducers;
    Producer? initial;
    if (prefill != null) {
      initial = list.where((p) => p.code == prefill.code).firstOrNull;
    }
    initial ??= list.isEmpty ? null : list.first;
    final producer = Rxn<Producer>(initial);
    final product = TextEditingController();
    final qty = TextEditingController();
    final dest = CommerceCatalog.productionDestinations.first.obs;
    final unit = CommerceCatalog.saleUnits.first.obs;

    await Get.bottomSheet(
      Container(
        decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                      child: Container(
                          width: 40,
                          height: 5,
                          decoration: BoxDecoration(
                              color: AppColors.handle,
                              borderRadius: BorderRadius.circular(3)))),
                  const SizedBox(height: 12),
                  Text('Destination (hors vente)', style: display(22)),
                  const SizedBox(height: 6),
                  Text(
                      'Autoconsommation, transformation ou perte — plus dans l’écran Vente.',
                      style: jakarta(12, color: AppColors.muted)),
                  const SizedBox(height: 12),
                  Obx(() => Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final d
                              in CommerceCatalog.productionDestinations)
                            Chip2(
                              label: d,
                              bg: dest.value == d
                                  ? AppColors.lime
                                  : Colors.white,
                              fg: AppColors.forest,
                              onTap: () => dest.value = d,
                            ),
                        ],
                      )),
                  const SizedBox(height: 12),
                  if (list.isEmpty)
                    Text('Aucun producteur dans l’annuaire.',
                        style: jakarta(13, color: AppColors.coral))
                  else
                    Obx(() {
                      final selected = producer.value == null
                          ? null
                          : list
                              .where((p) => p.code == producer.value!.code)
                              .firstOrNull;
                      return DropdownButtonFormField<Producer>(
                        value: selected,
                        decoration: _HarvestSheet._dec('Producteur'),
                        items: [
                          for (final p in list)
                            DropdownMenuItem(value: p, child: Text(p.name)),
                        ],
                        onChanged: (p) => producer.value = p,
                      );
                    }),
                  const SizedBox(height: 10),
                  TextField(
                      controller: product,
                      decoration: _HarvestSheet._dec('Produit')),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: qty,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: _HarvestSheet._dec('Quantité'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Obx(() => DropdownButtonFormField<String>(
                            value: unit.value,
                            decoration: _HarvestSheet._dec('Unité'),
                            items: [
                              for (final u in CommerceCatalog.saleUnits)
                                DropdownMenuItem(value: u, child: Text(u)),
                            ],
                            onChanged: (u) {
                              if (u != null) unit.value = u;
                            },
                          )),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  SwipeCta(
                    label: 'Glissez pour enregistrer',
                    icon: Symbols.swap_horiz_rounded,
                    onConfirm: () {
                      final p = producer.value;
                      final q =
                          double.tryParse(qty.text.replaceAll(',', '.')) ?? 0;
                      if (p == null ||
                          product.text.trim().isEmpty ||
                          q <= 0) {
                        showToast('Champs incomplets',
                            icon: Symbols.error_rounded);
                        return;
                      }
                      final label =
                          '${dest.value} · ${p.name} · ${product.text.trim()} · ${qty.text} ${unit.value}';
                      session.recordCommerce(
                        CommerceEntry(
                          kind: 'destination',
                          label: label,
                          producerName: p.name,
                          producerCode: p.code,
                          amount: 0,
                          qty: q,
                          unit: unit.value,
                          category: dest.value,
                          at: DateTime.now(),
                        ),
                        icon: Symbols.swap_horiz_rounded,
                      );
                      Get.back();
                      showToast('${dest.value} enregistrée',
                          icon: Symbols.check_circle_rounded);
                    },
                  ),
                ]),
          ),
        ),
      ),
      isScrollControlled: true,
    );
    product.dispose();
    qty.dispose();
  }
}
