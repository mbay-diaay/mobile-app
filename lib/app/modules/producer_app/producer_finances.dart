import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../data/producer_catalog.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/offline.dart';
import '../../services/producer_me_service.dart';
import '../producer_space/space_data.dart';
import '../../widgets/animations.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/layout.dart';

/// Mes finances : dépenses, ventes, par culture — « comprendre mon argent ».
class ProducerFinancesPage extends StatefulWidget {
  const ProducerFinancesPage({super.key});

  @override
  State<ProducerFinancesPage> createState() => _ProducerFinancesPageState();
}

class _ProducerFinancesPageState extends State<ProducerFinancesPage> {
  bool loading = true;
  String? error;
  bool seedMode = false;

  int validated = 0;
  int pending = 0;
  int expenses = 0;
  String? campaign;
  List<ProducerCropFinanceRow> byCrop = const [];
  List<_MoneyLine> expenseLines = const [];
  List<_MoneyLine> saleLines = const [];

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final args = Get.arguments;
    if (args is Map && args['seed'] == true) {
      setState(() {
        seedMode = true;
        validated = ProducerCatalog.demoRevenueValidatedFcfa;
        pending = ProducerCatalog.demoRevenuePendingFcfa;
        expenses = ProducerCatalog.demoExpensesFcfa;
        campaign = ProducerCatalog.demoCampaignLabel;
        byCrop = ProducerCatalog.financeByCrop;
        expenseLines = [
          for (final d in ProducerCatalog.cropDetails)
            for (final e in d.expenses)
              _MoneyLine(
                title: e.label,
                sub: '${d.crop} · ${e.when} · ${e.category}',
                amount: e.amountFcfa,
                tone: _MoneyTone.out,
              ),
        ];
        saleLines = [
          for (final d in ProducerCatalog.cropDetails)
            for (final s in d.sales)
              _MoneyLine(
                title: d.crop,
                sub:
                    '${s.when} · ${s.qtyKg.toStringAsFixed(0)} kg · ${_saleStatusFr(s.status)}',
                amount: s.amountFcfa,
                tone: s.status.contains('valid')
                    ? _MoneyTone.inOk
                    : _MoneyTone.inPending,
              ),
        ];
        loading = false;
      });
      return;
    }
    await _loadApi();
  }

  Future<void> _loadApi() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (appOffline) {
        if (await _applyLocalMoney()) return;
        if (!mounted) return;
        setState(() {
          loading = false;
          error = 'offline.neverLoaded'.tr;
        });
        return;
      }
      final svc = Get.isRegistered<ProducerMeService>()
          ? Get.find<ProducerMeService>()
          : Get.put(ProducerMeService(), permanent: true);

      Map<String, dynamic>? summary;
      List<Map<String, dynamic>> expenseItems = const [];
      List<Map<String, dynamic>> saleItems = const [];
      var moneyFailed = false;
      try {
        summary = await svc.summary().timeout(const Duration(seconds: 12));
      } catch (e) {
        moneyFailed = true;
        debugPrint('[ERROR][ProducerFinances.summary] $e');
      }
      try {
        expenseItems =
            await svc.expenses().timeout(const Duration(seconds: 12));
      } catch (e) {
        moneyFailed = true;
        debugPrint('[ERROR][ProducerFinances.expenses] $e');
      }
      try {
        saleItems = await svc.sales().timeout(const Duration(seconds: 12));
      } catch (e) {
        moneyFailed = true;
        debugPrint('[ERROR][ProducerFinances.sales] $e');
      }
      if (moneyFailed ||
          (summary == null && expenseItems.isEmpty && saleItems.isEmpty)) {
        if (await _applyLocalMoney()) return;
        if (!mounted) return;
        setState(() {
          loading = false;
          error = appOffline
              ? 'offline.neverLoaded'.tr
              : 'Impossible de charger vos finances (délai ou réseau).';
        });
        return;
      }

      final fromSummaryValidated =
          (summary?['salesValidatedTotal'] as num?)?.round() ?? 0;
      final fromSummaryPending =
          (summary?['salesPendingTotal'] as num?)?.round() ?? 0;
      final fromSummaryExpenses =
          (summary?['expensesTotal'] as num?)?.round() ?? 0;

      final aggregated = _aggregateByCrop(expenseItems, saleItems);
      var v = 0, p = 0, e = 0;
      for (final r in aggregated) {
        v += r.revenueValidatedFcfa;
        p += r.revenuePendingFcfa;
        e += r.expensesFcfa;
      }

      if (!mounted) return;
      setState(() {
        validated = fromSummaryValidated > 0 ? fromSummaryValidated : v;
        pending = fromSummaryPending > 0 ? fromSummaryPending : p;
        expenses = fromSummaryExpenses > 0 ? fromSummaryExpenses : e;
        campaign = summary?['campaign']?.toString() ??
            summary?['campaignName']?.toString() ??
            summary?['currentCampaign']?.toString();
        byCrop = aggregated;
        expenseLines = _expenseLinesOf(expenseItems);
        saleLines = _saleLinesOf(saleItems);
        loading = false;
      });
    } on ApiException catch (ex) {
      if (await _applyLocalMoney()) return;
      if (!mounted) return;
      setState(() {
        error = ex.userMessage;
        loading = false;
      });
    } catch (_) {
      if (await _applyLocalMoney()) return;
      if (!mounted) return;
      setState(() {
        error = 'Impossible de charger vos finances (délai ou réseau).';
        loading = false;
      });
    }
  }

  Future<bool> _applyLocalMoney() async {
    final space = Get.isRegistered<ProducerSpace>()
        ? Get.find<ProducerSpace>()
        : Get.put(ProducerSpace());
    if (!space.loadedOnce.value) await space.load();
    if (space.expenses.isEmpty && space.sales.isEmpty) return false;
    final expenseItems = [
      for (final e in space.expenses)
        {
          'id': e.id,
          'crop': e.crop,
          'campaign': e.campaign,
          'category': e.category,
          'label': e.label,
          'amountFcfa': e.amount,
          'expenseDate': e.date,
        },
    ];
    final saleItems = [
      for (final s in space.sales)
        {
          'id': s.id,
          'crop': s.crop,
          'campaign': s.campaign,
          'quantityKg': s.quantityKg,
          'pricePerKgFcfa': s.pricePerKg,
          'totalFcfa': s.total,
          'saleDate': s.date,
          'validationStatus': switch (s.state) {
            SaleState.validated => 'validée',
            SaleState.refused => 'refusée',
            SaleState.pending => 'à valider',
          },
        },
    ];
    final aggregated = _aggregateByCrop(expenseItems, saleItems);
    var v = 0, p = 0, e = 0;
    for (final r in aggregated) {
      v += r.revenueValidatedFcfa;
      p += r.revenuePendingFcfa;
      e += r.expensesFcfa;
    }
    if (!mounted) return true;
    setState(() {
      validated = space.salesPaid.value > 0 ? space.salesPaid.value : v;
      pending = space.salesPending.value > 0 ? space.salesPending.value : p;
      expenses = space.expensesTotal.value > 0 ? space.expensesTotal.value : e;
      byCrop = aggregated;
      expenseLines = _expenseLinesOf(expenseItems);
      saleLines = _saleLinesOf(saleItems);
      error = null;
      loading = false;
    });
    return true;
  }

  List<_MoneyLine> _expenseLinesOf(List<Map<String, dynamic>> items) {
    final out = <_MoneyLine>[];
    for (final e in items) {
      final status =
          '${e['status'] ?? e['validationStatus'] ?? ''}'.toLowerCase();
      if (status.contains('annul') || status.contains('cancel')) continue;
      final amount = ((e['amountFcfa'] ?? e['amount'] ?? 0) as num).round();
      final crop = '${e['crop'] ?? e['culture'] ?? ''}'.trim();
      final cat = '${e['category'] ?? ''}'.trim();
      final when =
          '${e['expenseDate'] ?? e['date'] ?? e['createdAt'] ?? ''}'.trim();
      out.add(_MoneyLine(
        title: '${e['label'] ?? e['category'] ?? 'Dépense'}',
        sub: [
          if (crop.isNotEmpty) crop,
          if (cat.isNotEmpty) cat,
          if (when.isNotEmpty) when,
        ].join(' · '),
        amount: amount,
        tone: _MoneyTone.out,
      ));
    }
    return out;
  }

  List<_MoneyLine> _saleLinesOf(List<Map<String, dynamic>> items) {
    final out = <_MoneyLine>[];
    for (final s in items) {
      final status =
          '${s['validationStatus'] ?? s['status'] ?? ''}'.toLowerCase();
      if (status.contains('annul') || status.contains('cancel')) continue;
      final amount = _saleAmount(s);
      final crop =
          '${s['crop'] ?? s['product'] ?? s['culture'] ?? 'Vente'}'.trim();
      final qty = s['quantityKg'] ?? s['qtyKg'] ?? s['qty'];
      final when =
          '${s['saleDate'] ?? s['date'] ?? s['createdAt'] ?? ''}'.trim();
      out.add(_MoneyLine(
        title: crop.isEmpty ? 'Vente' : crop,
        sub: [
          if (when.isNotEmpty) when,
          if (qty != null) '$qty kg',
          _saleStatusFr(status),
        ].join(' · '),
        amount: amount,
        tone: status.contains('valid') && !status.contains('a_valider')
            ? _MoneyTone.inOk
            : status.contains('refus')
                ? _MoneyTone.out
                : _MoneyTone.inPending,
      ));
    }
    return out;
  }

  List<ProducerCropFinanceRow> _aggregateByCrop(
    List<Map<String, dynamic>> expenses,
    List<Map<String, dynamic>> sales,
  ) {
    final map = <String, _Acc>{};
    String keyOf(dynamic raw) {
      final s = '${raw ?? ''}'.trim();
      return s.isEmpty ? 'Non classé' : s;
    }

    for (final e in expenses) {
      final crop = keyOf(e['crop'] ?? e['culture']);
      final amount = ((e['amountFcfa'] ?? e['amount'] ?? 0) as num).round();
      final status =
          '${e['status'] ?? e['validationStatus'] ?? ''}'.toLowerCase();
      if (status.contains('annul') || status.contains('cancel')) continue;
      (map[crop] ??= _Acc()).expenses += amount;
      final camp = e['campaign']?.toString() ?? e['campaignName']?.toString();
      if (camp != null && camp.isNotEmpty) {
        map[crop]!.campaign ??= camp;
      }
    }
    for (final s in sales) {
      final crop = keyOf(s['crop'] ?? s['product'] ?? s['culture']);
      final amount = _saleAmount(s);
      final status =
          '${s['validationStatus'] ?? s['status'] ?? ''}'.toLowerCase();
      if (status.contains('annul') ||
          status.contains('cancel') ||
          status.contains('refus')) {
        continue;
      }
      final acc = map[crop] ??= _Acc();
      if (status.contains('valid') && !status.contains('a_valider')) {
        acc.validated += amount;
      } else {
        acc.pending += amount;
      }
      final camp = s['campaign']?.toString() ?? s['campaignName']?.toString();
      if (camp != null && camp.isNotEmpty) acc.campaign ??= camp;
    }

    final rows = [
      for (final e in map.entries)
        ProducerCropFinanceRow(
          crop: e.key,
          expensesFcfa: e.value.expenses,
          revenueValidatedFcfa: e.value.validated,
          revenuePendingFcfa: e.value.pending,
          campaign: e.value.campaign,
        ),
    ];
    rows.sort((a, b) => (b.revenueValidatedFcfa + b.revenuePendingFcfa)
        .compareTo(a.revenueValidatedFcfa + a.revenuePendingFcfa));
    return rows;
  }

  int _saleAmount(Map<String, dynamic> s) {
    final direct = s['amountFcfa'] ?? s['amount'] ?? s['totalFcfa'];
    if (direct is num) return direct.round();
    final qty = s['quantityKg'] ?? s['qtyKg'] ?? s['qty'];
    final price = s['pricePerKgFcfa'] ?? s['pricePerKg'] ?? s['unitPrice'];
    if (qty is num && price is num) {
      return (qty.toDouble() * price.toDouble()).round();
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final net = validated - expenses;
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          leading: IconButton(
            onPressed: Get.back,
            icon: const Icon(Symbols.arrow_back_rounded),
          ),
          title: Text('Comprendre mon argent', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
          actions: [
            if (!seedMode)
              IconButton(
                onPressed: loading ? null : _loadApi,
                icon: const Icon(Symbols.refresh_rounded),
              ),
          ],
        ),
        body: loading
            ? Column(
                children: [
                  const Expanded(
                    child: Center(
                      child: CircularProgressIndicator(color: AppColors.forest),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                    child: Text(
                      'Chargement… Vous pouvez revenir en arrière.',
                      textAlign: TextAlign.center,
                      style: jakarta(12.5, color: AppColors.muted),
                    ),
                  ),
                ],
              )
            : error != null &&
                    byCrop.isEmpty &&
                    validated == 0 &&
                    expenseLines.isEmpty
                ? EmptyState(
                    icon: Symbols.account_balance_wallet_rounded,
                    title: 'Finances indisponibles',
                    subtitle: error,
                    actionLabel: 'Réessayer',
                    onAction: _loadApi,
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      FadeSlideIn(
                        child: Text(
                          seedMode
                              ? 'Aperçu démo. Dépenses, ventes et solde par culture ($campaign).'
                              : 'Dépenses effectuées, ventes encaissées ou en attente, culture par culture.',
                          style: jakarta(12.5, color: AppColors.muted),
                        ),
                      ),
                      const SizedBox(height: 14),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 60),
                        child: _MoneyOverview(
                          validated: validated,
                          pending: pending,
                          expenses: expenses,
                          net: net,
                          campaign: campaign,
                        ),
                      ),
                      const SizedBox(height: 18),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 90),
                        child: Text('Dépenses effectuées',
                            style: jakarta(16, weight: FontWeight.w800)),
                      ),
                      const SizedBox(height: 8),
                      if (expenseLines.isEmpty)
                        const _SoftEmpty(
                          text: 'Aucune dépense enregistrée pour l’instant.',
                        )
                      else
                        for (final (i, line) in expenseLines.indexed)
                          FadeSlideIn(
                            delay: Duration(milliseconds: 100 + i * 30),
                            child: _MoneyLineCard(line: line),
                          ),
                      const SizedBox(height: 18),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 120),
                        child: Text('Rentrées / ventes',
                            style: jakarta(16, weight: FontWeight.w800)),
                      ),
                      const SizedBox(height: 8),
                      if (saleLines.isEmpty)
                        const _SoftEmpty(
                          text: 'Aucune vente déclarée pour l’instant.',
                        )
                      else
                        for (final (i, line) in saleLines.indexed)
                          FadeSlideIn(
                            delay: Duration(milliseconds: 130 + i * 30),
                            child: _MoneyLineCard(line: line),
                          ),
                      const SizedBox(height: 18),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 150),
                        child: Text('Par culture',
                            style: jakarta(16, weight: FontWeight.w800)),
                      ),
                      const SizedBox(height: 8),
                      if (byCrop.isEmpty)
                        const EmptyState(
                          icon: Symbols.eco_rounded,
                          title: 'Pas encore de ventilation',
                          subtitle:
                              'Les dépenses et ventes rattachées à une culture apparaîtront ici.',
                        )
                      else
                        for (final (i, row) in byCrop.indexed)
                          Padding(
                            padding: EdgeInsets.only(
                                bottom: i < byCrop.length - 1 ? 10 : 0),
                            child: FadeSlideIn(
                              delay: Duration(milliseconds: 160 + i * 40),
                              child: _CropFinanceCard(
                                row: row,
                                onTap: () => Get.toNamed(
                                  Routes.producerCrop,
                                  arguments: {
                                    'crop': row.crop,
                                    if (row.campaign != null)
                                      'campaign': row.campaign,
                                    'seed': seedMode,
                                  },
                                ),
                              ),
                            ),
                          ),
                      const SizedBox(height: 18),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 220),
                        child: Text('Aller plus loin',
                            style: jakarta(16, weight: FontWeight.w800)),
                      ),
                      const SizedBox(height: 8),
                      _LinkRow(
                        icon: Symbols.eco_rounded,
                        title: 'Mes cultures',
                        onTap: () => Get.toNamed(
                          Routes.producerCrops,
                          arguments: {'seed': seedMode},
                        ),
                      ),
                      _LinkRow(
                        icon: Symbols.map_rounded,
                        title: 'Carte des parcelles',
                        onTap: () => Get.toNamed(
                          Routes.producerPlotsMap,
                          arguments: {'seed': seedMode},
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

String _saleStatusFr(String status) {
  final s = status.toLowerCase();
  if (s.contains('refus')) return 'refusée';
  if (s.contains('valid') && !s.contains('a_valider')) return 'validée';
  return 'en attente';
}

class _Acc {
  int expenses = 0;
  int validated = 0;
  int pending = 0;
  String? campaign;
}

enum _MoneyTone { out, inOk, inPending }

class _MoneyLine {
  const _MoneyLine({
    required this.title,
    required this.sub,
    required this.amount,
    required this.tone,
  });
  final String title;
  final String sub;
  final int amount;
  final _MoneyTone tone;
}

class _MoneyOverview extends StatelessWidget {
  const _MoneyOverview({
    required this.validated,
    required this.pending,
    required this.expenses,
    required this.net,
    this.campaign,
  });

  final int validated;
  final int pending;
  final int expenses;
  final int net;
  final String? campaign;

  @override
  Widget build(BuildContext context) {
    final totalCa = validated + pending;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.forest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Symbols.payments_rounded, color: AppColors.lime, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Ce que j’ai gagné',
                style: jakarta(14,
                    weight: FontWeight.w700, color: AppColors.white(.75))),
          ),
          if (campaign != null && campaign!.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.white(.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(campaign!,
                  style: jakarta(11,
                      weight: FontWeight.w700, color: AppColors.lime)),
            ),
        ]),
        const SizedBox(height: 10),
        Text(_fmtFcfa(validated),
            style: jakarta(28,
                weight: FontWeight.w800, color: Colors.white, tracking: -.02)),
        Text('Ventes validées · total annoncé ${_fmtFcfa(totalCa)}',
            style: jakarta(12, color: AppColors.white(.65))),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: _MiniStat(
              label: 'Ventes validées',
              value: _fmtFcfa(validated),
              tint: AppColors.lime,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _MiniStat(
              label: 'Ventes en attente',
              value: _fmtFcfa(pending),
              tint: AppColors.amberSoft,
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: _MiniStat(
              label: 'Dépenses effectuées',
              value: _fmtFcfa(expenses),
              tint: AppColors.white(.9),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _MiniStat(
              label: 'Reste (validé − dépenses)',
              value: _fmtFcfa(net),
              tint: net >= 0 ? AppColors.lime : AppColors.coral,
            ),
          ),
        ]),
        if (totalCa > 0) ...[
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 10,
              child: Row(children: [
                Expanded(
                  flex: validated <= 0 ? 0 : validated,
                  child: Container(color: AppColors.lime),
                ),
                Expanded(
                  flex: pending <= 0 ? 0 : pending,
                  child: Container(color: AppColors.amberSoft),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Part validée ${_pct(validated, totalCa)} · encore en attente ${_pct(pending, totalCa)}',
            style: jakarta(11, color: AppColors.white(.6)),
          ),
        ],
      ]),
    );
  }

  String _pct(int part, int total) {
    if (total <= 0) return '0 %';
    return '${((part / total) * 100).round()} %';
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.tint,
  });
  final String label;
  final String value;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.white(.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: jakarta(14, weight: FontWeight.w800, color: tint)),
        const SizedBox(height: 2),
        Text(label, style: jakarta(10.5, color: AppColors.white(.65))),
      ]),
    );
  }
}

class _MoneyLineCard extends StatelessWidget {
  const _MoneyLineCard({required this.line});
  final _MoneyLine line;

  @override
  Widget build(BuildContext context) {
    final sign = line.tone == _MoneyTone.out ? '−' : '+';
    final color = switch (line.tone) {
      _MoneyTone.out => AppColors.coral,
      _MoneyTone.inOk => AppColors.forest,
      _MoneyTone.inPending => AppColors.amberInk,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.sage),
      ),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(line.title, style: jakarta(14, weight: FontWeight.w800)),
              if (line.sub.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(line.sub, style: jakarta(11.5, color: AppColors.muted)),
              ],
            ],
          ),
        ),
        Text('$sign ${_fmtFcfa(line.amount)}',
            style: jakarta(13, weight: FontWeight.w800, color: color)),
      ]),
    );
  }
}

class _SoftEmpty extends StatelessWidget {
  const _SoftEmpty({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.sage),
      ),
      child: Text(text, style: jakarta(13, color: AppColors.muted)),
    );
  }
}

class _CropFinanceCard extends StatelessWidget {
  const _CropFinanceCard({required this.row, required this.onTap});
  final ProducerCropFinanceRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.sage),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child:
                  Text(row.crop, style: jakarta(15, weight: FontWeight.w800)),
            ),
            Text(
              row.netFcfa >= 0
                  ? '+ ${_fmtFcfa(row.netFcfa)}'
                  : _fmtFcfa(row.netFcfa),
              style: jakarta(13,
                  weight: FontWeight.w800,
                  color: row.netFcfa >= 0 ? AppColors.forest : AppColors.coral),
            ),
          ]),
          if (row.campaign != null && row.campaign!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(row.campaign!, style: jakarta(11, color: AppColors.muted)),
          ],
          const SizedBox(height: 10),
          Row(children: [
            _chip('Dépenses', _fmtFcfa(row.expensesFcfa)),
            const SizedBox(width: 6),
            _chip('Validé', _fmtFcfa(row.revenueValidatedFcfa)),
            const SizedBox(width: 6),
            _chip('En attente', _fmtFcfa(row.revenuePendingFcfa)),
          ]),
        ]),
      ),
    );
  }

  Widget _chip(String label, String value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.sage,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(12, weight: FontWeight.w800)),
              Text(label, style: jakarta(10, color: AppColors.muted)),
            ],
          ),
        ),
      );
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.title,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.sage),
          ),
          child: Row(children: [
            Icon(icon, color: AppColors.forest, size: 22),
            const SizedBox(width: 10),
            Expanded(
                child:
                    Text(title, style: jakarta(14, weight: FontWeight.w700))),
            const Icon(Symbols.chevron_right_rounded, color: AppColors.muted),
          ]),
        ),
      ),
    );
  }
}

String _fmtFcfa(num v) {
  final n = v.round().toString();
  final buf = StringBuffer();
  for (var i = 0; i < n.length; i++) {
    final fromEnd = n.length - i;
    buf.write(n[i]);
    if (fromEnd > 1 && fromEnd % 3 == 1) buf.write('\u202f');
  }
  return '$buf F';
}
