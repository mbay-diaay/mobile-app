import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/producer_catalog.dart';
import '../../services/api_client.dart';
import '../../services/offline.dart';
import '../../services/producer_me_service.dart';
import '../../services/session_service.dart';
import '../producer_space/space_data.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';

/// Arguments de navigation vers la fiche culture.
class ProducerCropArgs {
  const ProducerCropArgs({
    required this.crop,
    this.plotCode,
    this.ha,
    this.status,
    this.campaign,
    this.seed = false,
    this.plan,
    this.statsCrop,
  });

  final String crop;
  final String? plotCode;
  final double? ha;
  final String? status;
  final String? campaign;

  /// Mode catalogue seed (données riches locales).
  final bool seed;

  /// Ligne plan API brute (optionnel).
  final Map<String, dynamic>? plan;

  /// Entrée `byCrop` stats (optionnel).
  final Map<String, dynamic>? statsCrop;

  static ProducerCropArgs fromArguments(dynamic raw) {
    if (raw is ProducerCropArgs) return raw;
    if (raw is Map) {
      final ha = raw['ha'] ?? raw['areaHa'];
      return ProducerCropArgs(
        crop: '${raw['crop'] ?? raw['culture'] ?? raw['name'] ?? ''}'.trim(),
        plotCode: raw['plot']?.toString() ?? raw['plotCode']?.toString(),
        ha: ha is num ? ha.toDouble() : double.tryParse('$ha'),
        status: raw['status']?.toString() ?? raw['state']?.toString(),
        campaign:
            raw['campaign']?.toString() ?? raw['campaignName']?.toString(),
        seed: raw['seed'] == true,
        plan: raw['plan'] is Map
            ? Map<String, dynamic>.from(raw['plan'] as Map)
            : null,
        statsCrop: raw['statsCrop'] is Map
            ? Map<String, dynamic>.from(raw['statsCrop'] as Map)
            : null,
      );
    }
    return const ProducerCropArgs(crop: 'Culture');
  }
}

/// Fiche culture : SAP, phytosanitaire, récolte, charges, CA.
class ProducerCropDetailPage extends StatefulWidget {
  const ProducerCropDetailPage({super.key});

  @override
  State<ProducerCropDetailPage> createState() => _ProducerCropDetailPageState();
}

class _ProducerCropDetailPageState extends State<ProducerCropDetailPage> {
  late final ProducerCropArgs args;
  ProducerCropDetail? detail;

  /// Enrichissement API en cours — le contenu (shell) est déjà visible.
  bool refreshing = false;
  String? error;
  bool fromApi = false;
  String? sapNote;
  String? phytoNoteApi;
  Timer? _hardDeadline;

  @override
  void initState() {
    super.initState();
    args = ProducerCropArgs.fromArguments(Get.arguments);
    // Jamais de spinner plein écran : shell immédiat, puis enrichissement.
    detail = _immediateDetail();
    unawaited(_load());
  }

  @override
  void dispose() {
    _hardDeadline?.cancel();
    super.dispose();
  }

  /// Contenu affiché en <1 frame (seed catalogue ou coquille args).
  ProducerCropDetail _immediateDetail() {
    final demo = Get.isRegistered<SessionService>() &&
        Get.find<SessionService>().isDemoSeed;
    if (args.seed || demo) {
      return ProducerCatalog.cropDetailFor(
            plotCode: args.plotCode,
            crop: args.crop,
          ) ??
          _fallbackSeed();
    }
    return _minimalShell();
  }

  Future<void> _load() async {
    final demo = Get.isRegistered<SessionService>() &&
        Get.find<SessionService>().isDemoSeed;
    if (args.seed || demo) {
      if (!mounted) return;
      setState(() {
        detail = ProducerCatalog.cropDetailFor(
              plotCode: args.plotCode,
              crop: args.crop,
            ) ??
            _fallbackSeed();
        fromApi = false;
        refreshing = false;
        error = null;
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      refreshing = true;
      error = null;
    });

    // Filet de sécurité : si l’API bloque (fromStream sans timeout, etc.),
    // on coupe le bandeau « actualisation » au plus tard à 8 s.
    _hardDeadline?.cancel();
    _hardDeadline = Timer(const Duration(seconds: 8), () {
      if (!mounted || !refreshing) return;
      setState(() {
        refreshing = false;
        error ??=
            'Actualisation trop longue. Les infos de base restent affichées.';
        detail ??= _minimalShell();
      });
    });

    try {
      if (appOffline) {
        final local = await _buildFromLocal();
        if (!mounted) return;
        setState(() {
          detail = local ?? _minimalShell();
          fromApi = local != null;
          refreshing = false;
          error = local == null ? 'offline.neverLoaded'.tr : null;
        });
        return;
      }
      final built = await _buildFromApi().timeout(const Duration(seconds: 6));
      if (!mounted) return;
      setState(() {
        detail = built;
        fromApi = true;
        refreshing = false;
      });
    } on ApiException catch (e) {
      final local = await _buildFromLocal();
      if (!mounted) return;
      setState(() {
        error = local == null ? e.userMessage : null;
        detail = local ?? detail ?? _minimalShell();
        fromApi = local != null;
        refreshing = false;
      });
    } catch (_) {
      final local = await _buildFromLocal();
      if (!mounted) return;
      setState(() {
        error = local == null
            ? 'Chargement trop long ou indisponible. Voici ce que l’on sait déjà.'
            : null;
        detail = local ?? detail ?? _minimalShell();
        fromApi = local != null;
        refreshing = false;
      });
    } finally {
      _hardDeadline?.cancel();
      if (mounted && refreshing) {
        setState(() => refreshing = false);
      }
    }
  }

  ProducerCropDetail _fallbackSeed() {
    final plot =
        ProducerCatalog.plots.where((p) => p.code == args.plotCode).firstOrNull;
    return ProducerCropDetail(
      crop: args.crop.isEmpty ? (plot?.crop ?? 'Culture') : args.crop,
      plotCode: args.plotCode ?? plot?.code ?? '—',
      ha: args.ha ?? plot?.ha ?? 0,
      campaign: args.campaign ?? plot?.campaign ?? '—',
      village: plot?.village ?? '—',
      statusLabel: args.status ?? plot?.status ?? 'en cours',
      sapStages: ProducerCatalog.defaultSapStages(currentIndex: 2),
      phytoStatus: 'a_surveiller',
      phytoNote: 'Données démo partielles.',
      expectedKg: null,
      harvestedKg: null,
    );
  }

  ProducerCropDetail _minimalShell() {
    return ProducerCropDetail(
      crop: args.crop.isEmpty ? 'Culture' : args.crop,
      plotCode: args.plotCode ?? '—',
      ha: args.ha ?? 0,
      campaign: args.campaign ?? '—',
      village: '—',
      statusLabel: args.status ?? 'en cours',
      sapStages: _deriveSapStages(
        status: args.status,
        sowingMonth: args.plan?['sowingMonth'] as num?,
      ),
      phytoStatus: 'inconnu',
      phytoNote: 'Suivi phytosanitaire non fourni par l’API pour l’instant.',
      harvestedKg: _num(args.statsCrop?['harvestedKg']),
      expectedKg: _num(args.statsCrop?['expectedKg'] ??
          args.statsCrop?['kg'] ??
          args.plan?['expectedKg']),
    );
  }

  Future<ProducerSpace?> _space() async {
    final space = Get.isRegistered<ProducerSpace>()
        ? Get.find<ProducerSpace>()
        : Get.put(ProducerSpace());
    if (!space.loadedOnce.value) await space.load();
    return space;
  }

  Future<ProducerCropDetail?> _buildFromLocal() async {
    final space = await _space();
    if (space == null) return null;
    if (space.expenses.isEmpty &&
        space.sales.isEmpty &&
        space.plans.isEmpty &&
        args.plan == null) {
      return null;
    }
    final expenses = [
      for (final e in space.expenses)
        {
          'crop': e.crop,
          'label': e.label,
          'category': e.category,
          'amountFcfa': e.amount,
          'expenseDate': e.date,
        },
    ];
    final sales = [
      for (final s in space.sales)
        {
          'crop': s.crop,
          'quantityKg': s.quantityKg,
          'totalFcfa': s.total,
          'saleDate': s.date,
          'validationStatus': switch (s.state) {
            SaleState.validated => 'validée',
            SaleState.refused => 'refusée',
            SaleState.pending => 'à valider',
          },
        },
    ];
    Map<String, dynamic>? plan = args.plan;
    if (plan == null) {
      for (final p in space.plans) {
        for (final line in p.lines) {
          if (line.crop.toLowerCase() == args.crop.trim().toLowerCase()) {
            plan = {
              ...line.raw,
              'campaign': p.campaign,
              'status': p.status,
            };
            break;
          }
        }
        if (plan != null) break;
      }
    }
    return _detailFromLists(expenses, sales, stats: null, plan: plan);
  }

  Future<ProducerCropDetail> _buildFromApi() async {
    final svc = Get.isRegistered<ProducerMeService>()
        ? Get.find<ProducerMeService>()
        : Get.put(ProducerMeService(), permanent: true);

    const perCall = Duration(seconds: 4);
    List<Map<String, dynamic>> expenses = const [];
    List<Map<String, dynamic>> sales = const [];
    Map<String, dynamic>? stats;
    try {
      expenses = await svc.expenses().timeout(perCall);
    } catch (e) {
      debugPrint('[ERROR][ProducerCropDetail.expenses] $e');
    }
    try {
      sales = await svc.sales().timeout(perCall);
    } catch (e) {
      debugPrint('[ERROR][ProducerCropDetail.sales] $e');
    }
    try {
      stats = await svc.stats().timeout(perCall);
    } catch (e) {
      debugPrint('[ERROR][ProducerCropDetail.stats] $e');
    }
    if (expenses.isEmpty && sales.isEmpty && stats == null) {
      final local = await _buildFromLocal();
      if (local != null) return local;
    }

    return _detailFromLists(expenses, sales, stats: stats, plan: args.plan);
  }

  ProducerCropDetail _detailFromLists(
    List<Map<String, dynamic>> expenses,
    List<Map<String, dynamic>> sales, {
    required Map<String, dynamic>? stats,
    required Map<String, dynamic>? plan,
  }) {
    final cropKey = args.crop.trim().toLowerCase();
    final primary = cropKey.split(',').first.trim();

    bool matchCrop(dynamic raw) {
      final c = '${raw ?? ''}'.trim().toLowerCase();
      if (c.isEmpty) return false;
      return c == cropKey ||
          c == primary ||
          c.contains(primary) ||
          primary.contains(c);
    }

    final expPoints = <ProducerCropExpensePoint>[
      for (final e in expenses)
        if (matchCrop(e['crop'] ?? e['culture']))
          ProducerCropExpensePoint(
            label: '${e['label'] ?? e['category'] ?? 'Charge'}',
            when: _fmtDate(e['expenseDate'] ?? e['date'] ?? e['createdAt']),
            amountFcfa: ((e['amountFcfa'] ?? e['amount'] ?? 0) as num).round(),
            category: '${e['category'] ?? 'autre'}',
          ),
    ];

    final salePoints = <ProducerCropSalePoint>[
      for (final e in sales)
        if (matchCrop(e['crop'] ?? e['product'] ?? e['culture']))
          ProducerCropSalePoint(
            when: _fmtDate(e['saleDate'] ?? e['date'] ?? e['createdAt']),
            qtyKg: ((e['quantityKg'] ?? e['qty'] ?? 0) as num).toDouble(),
            amountFcfa: _saleTotal(e),
            status: _saleStatus(e),
          ),
    ];

    Map<String, dynamic>? byCrop = args.statsCrop;
    if (byCrop == null && stats != null) {
      byCrop = _findByCrop(stats, primary);
    }

    final ha = args.ha ??
        _num(plan?['areaHa'] ?? plan?['ha']) ??
        _num(byCrop?['areaHa'] ?? byCrop?['ha']) ??
        0;
    final expected =
        _num(plan?['expectedKg'] ?? byCrop?['expectedKg'] ?? byCrop?['kg']);
    final harvested = _num(byCrop?['harvestedKg']);
    final soldKg = salePoints.fold<double>(0, (n, s) => n + s.qtyKg);
    final harvestedEff = harvested ?? (soldKg > 0 ? soldKg : null);

    final sowing =
        plan?['sowingMonth'] as num? ?? plan?['sowing_month'] as num?;
    final stages = _deriveSapStages(
      status: args.status ??
          plan?['status']?.toString() ??
          plan?['state']?.toString(),
      sowingMonth: sowing,
      hasHarvest: harvestedEff != null && harvestedEff > 0,
    );
    sapNote =
        'Trame locale estimée à partir du plan / de la période. L’API ne publie pas encore les stades SAP.';
    phytoNoteApi =
        'État phytosanitaire non disponible côté API. Les alertes traitements arriveront avec le module agro.';

    return ProducerCropDetail(
      crop: args.crop.isEmpty ? 'Culture' : args.crop,
      plotCode: args.plotCode ?? '${plan?['plotCode'] ?? plan?['plot'] ?? '—'}',
      ha: ha,
      campaign: args.campaign ??
          '${plan?['campaignName'] ?? plan?['campaign'] ?? '—'}',
      village: '—',
      statusLabel:
          args.status ?? '${plan?['status'] ?? plan?['state'] ?? 'en cours'}',
      sapStages: stages,
      phytoStatus: 'inconnu',
      phytoNote: phytoNoteApi!,
      harvestedKg: harvestedEff,
      expectedKg: expected,
      expenses: expPoints,
      sales: salePoints,
    );
  }

  Map<String, dynamic>? _findByCrop(Map<String, dynamic> stats, String key) {
    for (final scopeKey in ['cooperative', 'personnelle', 'personal', 'all']) {
      final scope = stats[scopeKey];
      if (scope is! Map) continue;
      final byCrop = scope['byCrop'];
      if (byCrop is! List) continue;
      for (final e in byCrop) {
        if (e is! Map) continue;
        final name = '${e['crop'] ?? e['name'] ?? ''}'.trim().toLowerCase();
        if (name.isEmpty) continue;
        if (name == key || name.contains(key) || key.contains(name)) {
          return Map<String, dynamic>.from(e);
        }
      }
    }
    return null;
  }

  List<ProducerCropSapStage> _deriveSapStages({
    String? status,
    num? sowingMonth,
    bool hasHarvest = false,
  }) {
    final s = (status ?? '').toLowerCase();
    var idx = 2;
    if (hasHarvest ||
        s.contains('récolt') ||
        s.contains('recolt') ||
        s.contains('harvest')) {
      idx = 5;
    } else if (s.contains('flor') || s.contains('bulb') || s.contains('pomm')) {
      idx = 3;
    } else if (s.contains('semis') || s.contains('sow')) {
      idx = 0;
    } else if (sowingMonth != null) {
      final now = DateTime.now();
      var months = now.month - sowingMonth.round();
      if (months < 0) months += 12;
      if (months <= 0) {
        idx = 0;
      } else if (months == 1) {
        idx = 1;
      } else if (months <= 2) {
        idx = 2;
      } else if (months <= 3) {
        idx = 3;
      } else if (months <= 4) {
        idx = 4;
      } else {
        idx = 5;
      }
    }
    return ProducerCatalog.defaultSapStages(currentIndex: idx);
  }

  double? _num(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse('$v');
  }

  int _saleTotal(Map<String, dynamic> e) {
    final total = e['totalFcfa'] ?? e['amountFcfa'] ?? e['amount'];
    if (total is num) return total.round();
    final qty = e['quantityKg'] ?? e['qty'];
    final price = e['pricePerKgFcfa'];
    if (qty is num && price is num) return (qty * price).round();
    return 0;
  }

  String _saleStatus(Map<String, dynamic> e) {
    final v = '${e['validationStatus'] ?? e['status'] ?? ''}'.toLowerCase();
    if (v.contains('valid') && !v.contains('a_valider') && !v.contains('en')) {
      return 'validée';
    }
    if (v.contains('refus')) return 'refusée';
    if (v.contains('a_valider') ||
        v.contains('pending') ||
        v.contains('attente')) {
      return 'a_valider';
    }
    return v.isEmpty ? 'a_valider' : v;
  }

  String _fmtDate(dynamic raw) {
    if (raw == null) return '—';
    final s = '$raw';
    if (s.length >= 10) {
      final d = DateTime.tryParse(s.substring(0, 10));
      if (d != null) {
        const months = [
          'janv.',
          'févr.',
          'mars',
          'avr.',
          'mai',
          'juin',
          'juil.',
          'août',
          'sept.',
          'oct.',
          'nov.',
          'déc.',
        ];
        return '${d.day} ${months[d.month - 1]} ${d.year}';
      }
    }
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final d = detail;
    var i = 0;
    Widget item(Widget w) =>
        FadeSlideIn(delay: Motion.stagger(i++, base: 60, step: 50), child: w);

    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Row(children: [
                  SquareIconButton(onTap: Get.back),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      args.crop.isEmpty ? 'Fiche culture' : args.crop,
                      style: display(22),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (fromApi)
                    const Chip2(
                      label: 'API',
                      bg: AppColors.sage,
                      fg: AppColors.forest,
                    ),
                ]),
              ),
              Expanded(
                child: FillScroll(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (refreshing) ...[
                        const SizedBox(height: 8),
                        item(Row(
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.forest,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Actualisation des charges et ventes…',
                                style: jakarta(12, color: AppColors.muted),
                              ),
                            ),
                          ],
                        )),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 10),
                        item(Text(error!,
                            style: jakarta(12,
                                color: AppColors.coral, height: 1.3))),
                      ],
                      if (d != null) ...[
                        const SizedBox(height: 12),
                        item(_HeroCard(detail: d)),
                        const SizedBox(height: 16),
                        item(Text('Cycle cultural (SAP)',
                            style: jakarta(15, weight: FontWeight.w800))),
                        const SizedBox(height: 8),
                        item(_SapTimeline(stages: d.sapStages)),
                        if (sapNote != null && fromApi) ...[
                          const SizedBox(height: 8),
                          item(Text(sapNote!,
                              style: jakarta(11,
                                  color: AppColors.muted, height: 1.35))),
                        ],
                        const SizedBox(height: 16),
                        item(Text('État phytosanitaire',
                            style: jakarta(15, weight: FontWeight.w800))),
                        const SizedBox(height: 8),
                        item(_PhytoCard(
                          status: d.phytoStatus,
                          note: d.phytoNote,
                        )),
                        const SizedBox(height: 16),
                        item(Text('Récolte',
                            style: jakarta(15, weight: FontWeight.w800))),
                        const SizedBox(height: 8),
                        item(_HarvestCard(detail: d)),
                        const SizedBox(height: 16),
                        item(Row(children: [
                          Text('Charges',
                              style: jakarta(15, weight: FontWeight.w800)),
                          const Spacer(),
                          Text(_fmtFcfa(d.expensesTotalFcfa),
                              style: jakarta(13,
                                  weight: FontWeight.w800,
                                  color: AppColors.forest)),
                        ])),
                        const SizedBox(height: 8),
                        if (d.expenses.isEmpty)
                          item(_EmptyHint(
                            icon: Symbols.payments_rounded,
                            text: fromApi
                                ? 'Aucune charge liée à cette culture pour l’instant.'
                                : 'Pas de charges démo sur cette culture.',
                          ))
                        else
                          for (final (j, e) in d.expenses.indexed)
                            Padding(
                              padding: EdgeInsets.only(
                                  bottom: j < d.expenses.length - 1 ? 8 : 0),
                              child: item(_ExpenseRow(point: e)),
                            ),
                        const SizedBox(height: 16),
                        item(Row(children: [
                          Text('Chiffre d’affaires',
                              style: jakarta(15, weight: FontWeight.w800)),
                          const Spacer(),
                          Text(_fmtFcfa(d.revenueFcfa),
                              style: jakarta(13,
                                  weight: FontWeight.w800,
                                  color: AppColors.forest)),
                        ])),
                        const SizedBox(height: 8),
                        item(_RevenueSummary(detail: d)),
                        const SizedBox(height: 8),
                        if (d.sales.isEmpty)
                          item(_EmptyHint(
                            icon: Symbols.shopping_bag_rounded,
                            text: fromApi
                                ? 'Aucune vente déclarée pour cette culture.'
                                : 'Pas encore de vente sur cette culture.',
                          ))
                        else
                          for (final (j, s) in d.sales.indexed)
                            Padding(
                              padding: EdgeInsets.only(
                                  bottom: j < d.sales.length - 1 ? 8 : 0),
                              child: item(_SaleRow(point: s)),
                            ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.detail});
  final ProducerCropDetail detail;

  @override
  Widget build(BuildContext context) {
    final sap = detail.currentSap?.label ?? '—';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.sage),
      ),
      child: Row(children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: AppColors.sage,
            borderRadius: BorderRadius.circular(16),
          ),
          alignment: Alignment.center,
          child: const Sym(Symbols.eco_rounded,
              size: 26, color: AppColors.forest, fill: true),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(detail.crop,
                  style: jakarta(17, weight: FontWeight.w800, height: 1.15)),
              const SizedBox(height: 4),
              Text(
                [
                  detail.plotCode,
                  if (detail.ha > 0)
                    '${detail.ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
                  if (detail.campaign.isNotEmpty && detail.campaign != '—')
                    detail.campaign,
                ].join(' · '),
                style: jakarta(12, color: AppColors.muted),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                Chip2(
                  label: sap,
                  bg: AppColors.lime,
                  fg: AppColors.forest,
                ),
                Chip2(
                  label: detail.statusLabel,
                  bg: AppColors.sage,
                  fg: AppColors.forest,
                ),
              ]),
            ],
          ),
        ),
      ]),
    );
  }
}

class _SapTimeline extends StatelessWidget {
  const _SapTimeline({required this.stages});
  final List<ProducerCropSapStage> stages;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(children: [
        for (var i = 0; i < stages.length; i++) ...[
          _SapStep(
            stage: stages[i],
            isLast: i == stages.length - 1,
          ),
        ],
      ]),
    );
  }
}

class _SapStep extends StatelessWidget {
  const _SapStep({required this.stage, required this.isLast});
  final ProducerCropSapStage stage;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final current = stage.current;
    final done = stage.done;
    final color = current
        ? AppColors.forest
        : done
            ? AppColors.green
            : AppColors.faint;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 28,
            child: Column(children: [
              Container(
                width: current ? 22 : 16,
                height: current ? 22 : 16,
                decoration: BoxDecoration(
                  color: current
                      ? AppColors.lime
                      : done
                          ? AppColors.forest
                          : AppColors.sand,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: color,
                    width: current ? 2.5 : 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: current
                    ? const Sym(Symbols.eco_rounded,
                        size: 12, color: AppColors.forest, fill: true)
                    : done
                        ? const Sym(Symbols.check_rounded,
                            size: 10, color: Colors.white)
                        : null,
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: done || current ? AppColors.forest : AppColors.sand,
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stage.label,
                    style: jakarta(
                      current ? 15 : 13.5,
                      weight: current ? FontWeight.w800 : FontWeight.w600,
                      color: current || done ? AppColors.ink : AppColors.muted,
                    ),
                  ),
                  if (current)
                    Text('Stade actuel',
                        style: jakarta(11,
                            color: AppColors.forest, weight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PhytoCard extends StatelessWidget {
  const _PhytoCard({required this.status, required this.note});
  final String status;
  final String note;

  @override
  Widget build(BuildContext context) {
    final meta = _phytoMeta(status);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: meta.$2,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .55),
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: Sym(meta.$3, size: 22, color: meta.$1, fill: true),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(meta.$4,
                    style:
                        jakarta(14, weight: FontWeight.w800, color: meta.$1)),
                const SizedBox(height: 4),
                Text(note,
                    style: jakarta(12,
                        color: meta.$1.withValues(alpha: .85), height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// ink, bg, icon, label
  (Color, Color, IconData, String) _phytoMeta(String s) {
    switch (s) {
      case 'sain':
        return (
          AppColors.forest,
          AppColors.sage,
          Symbols.verified_rounded,
          'Sain',
        );
      case 'traite':
      case 'traité':
        return (
          AppColors.blueInk,
          AppColors.blueSoft,
          Symbols.medication_rounded,
          'Traité',
        );
      case 'alerte':
        return (
          AppColors.redInk,
          AppColors.redSoft,
          Symbols.warning_rounded,
          'Alerte',
        );
      case 'inconnu':
        return (
          AppColors.muted,
          AppColors.sand,
          Symbols.help_rounded,
          'Non renseigné',
        );
      case 'a_surveiller':
      default:
        return (
          AppColors.amberInk,
          AppColors.amberIconBg,
          Symbols.visibility_rounded,
          'À surveiller',
        );
    }
  }
}

class _HarvestCard extends StatelessWidget {
  const _HarvestCard({required this.detail});
  final ProducerCropDetail detail;

  @override
  Widget build(BuildContext context) {
    final harvested = detail.harvestedKg;
    final expected = detail.expectedKg;
    final started = harvested != null && harvested > 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: _metric(
              started ? _fmtKg(harvested) : '—',
              started ? 'Récolté' : 'Récolte pas démarrée',
            ),
          ),
          Expanded(
            child: _metric(
              expected == null ? '—' : _fmtKg(expected),
              'Prévu',
            ),
          ),
        ]),
        if (started && expected != null && expected > 0) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (harvested / expected).clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: AppColors.sage,
              color: AppColors.forest,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${((harvested / expected) * 100).clamp(0, 100).round()} % du prévu',
            style: jakarta(11, color: AppColors.muted),
          ),
        ],
      ]),
    );
  }

  Widget _metric(String value, String label) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: jakarta(18, weight: FontWeight.w800)),
          Text(label, style: jakarta(11, color: AppColors.muted)),
        ],
      );
}

class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({required this.point});
  final ProducerCropExpensePoint point;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(point.label, style: jakarta(13.5, weight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text('${point.when} · ${point.category}',
                  style: jakarta(11, color: AppColors.muted)),
            ],
          ),
        ),
        Text(_fmtFcfa(point.amountFcfa),
            style: jakarta(13, weight: FontWeight.w800)),
      ]),
    );
  }
}

class _RevenueSummary extends StatelessWidget {
  const _RevenueSummary({required this.detail});
  final ProducerCropDetail detail;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.forest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Validé', style: jakarta(11, color: AppColors.white(.7))),
              Text(_fmtFcfa(detail.revenueFcfa),
                  style: jakarta(18,
                      weight: FontWeight.w800, color: Colors.white)),
            ],
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('En attente',
                  style: jakarta(11, color: AppColors.white(.7))),
              Text(_fmtFcfa(detail.revenuePendingFcfa),
                  style: jakarta(16,
                      weight: FontWeight.w800, color: AppColors.lime)),
            ],
          ),
        ),
      ]),
    );
  }
}

class _SaleRow extends StatelessWidget {
  const _SaleRow({required this.point});
  final ProducerCropSalePoint point;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, label) = switch (point.status) {
      'validée' || 'validee' => (AppColors.sage, AppColors.forest, 'Validée'),
      'refusée' || 'refusee' => (
          AppColors.redSoft,
          AppColors.redInk,
          'Refusée'
        ),
      _ => (AppColors.amberIconBg, AppColors.amberInk, 'À valider'),
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${_fmtKg(point.qtyKg)} · ${_fmtFcfa(point.amountFcfa)}',
                  style: jakarta(13.5, weight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(point.when, style: jakarta(11, color: AppColors.muted)),
            ],
          ),
        ),
        Chip2(label: label, bg: bg, fg: fg),
      ]),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        Sym(icon, size: 22, color: AppColors.muted),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text,
              style: jakarta(12, color: AppColors.muted, height: 1.35)),
        ),
      ]),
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

String _fmtKg(num v) {
  if (v == v.roundToDouble()) return '${v.round()} kg';
  return '${v.toStringAsFixed(1).replaceAll('.', ',')} kg';
}
