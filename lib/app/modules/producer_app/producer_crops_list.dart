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

/// Liste complète des cultures (« Mes cultures ») — seed ou plans / stats API.
class ProducerCropsListPage extends StatefulWidget {
  const ProducerCropsListPage({super.key});

  @override
  State<ProducerCropsListPage> createState() => _ProducerCropsListPageState();
}

class _ProducerCropsListPageState extends State<ProducerCropsListPage> {
  bool loading = true;
  String? error;
  bool seedMode = false;
  List<_CropListItem> items = const [];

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
        items = [
          for (final c in ProducerCatalog.cropsInProgress)
            _CropListItem(
              crop: c.crop,
              detail:
                  '${c.plot} · ${c.ha.toStringAsFixed(2).replaceAll('.', ',')} ha · ${c.status}',
              plot: c.plot,
              ha: c.ha,
              status: c.status,
              seed: true,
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
      final svc = Get.isRegistered<ProducerMeService>()
          ? Get.find<ProducerMeService>()
          : Get.put(ProducerMeService(), permanent: true);
      List<Map<String, dynamic>> plans = const [];
      Map<String, dynamic>? stats;
      if (!appOffline) {
        try {
          plans = await svc.plans().timeout(const Duration(seconds: 12));
        } catch (e) {
          debugPrint('[ERROR][ProducerCropsList.plans] $e');
        }
        try {
          stats = await svc.stats().timeout(const Duration(seconds: 12));
        } catch (e) {
          debugPrint('[ERROR][ProducerCropsList.stats] $e');
        }
      }
      if (plans.isEmpty) plans = await _localPlans();
      final built = _fromPlans(plans);
      if (!mounted) return;
      setState(() {
        items = built.isNotEmpty ? built : _fromStats(stats);
        if (items.isEmpty) {
          error ??=
              'Aucune culture trouvée dans vos plans. Créez un plan ou réessayez.';
        }
        loading = false;
      });
    } on ApiException catch (e) {
      final local = _fromPlans(await _localPlans());
      if (!mounted) return;
      setState(() {
        items = local;
        error = local.isEmpty ? e.userMessage : null;
        loading = false;
      });
    } catch (_) {
      final local = _fromPlans(await _localPlans());
      if (!mounted) return;
      setState(() {
        items = local;
        error = local.isEmpty
            ? 'Impossible de charger les cultures (délai dépassé ou réseau).'
            : null;
        loading = false;
      });
    }
  }

  Future<List<Map<String, dynamic>>> _localPlans() async {
    final space = Get.isRegistered<ProducerSpace>()
        ? Get.find<ProducerSpace>()
        : Get.put(ProducerSpace());
    if (!space.loadedOnce.value) await space.load();
    return [
      for (final p in space.plans)
        {
          'id': p.id,
          'campaign': p.campaign,
          'status': p.status,
          'lines': [for (final l in p.lines) l.raw],
        },
    ];
  }

  List<_CropListItem> _fromPlans(List<Map<String, dynamic>> plans) {
    final out = <_CropListItem>[];
    for (final p in plans) {
      final campaign = '${p['campaignName'] ?? p['campaign'] ?? ''}'.trim();
      final status = '${p['status'] ?? p['state'] ?? 'en cours'}';
      final lines = p['lines'];
      final entries = <Map<String, dynamic>>[];
      if (lines is List && lines.isNotEmpty) {
        for (final line in lines) {
          if (line is Map) entries.add(Map<String, dynamic>.from(line));
        }
      } else {
        entries.add(p);
      }
      for (final line in entries) {
        final crop =
            '${line['crop'] ?? line['culture'] ?? line['name'] ?? p['crop'] ?? p['culture'] ?? p['name'] ?? ''}'
                .trim();
        if (crop.isEmpty) continue;
        final ha = line['areaHa'] ??
            line['ha'] ??
            line['surfaceHa'] ??
            p['areaHa'] ??
            p['ha'] ??
            p['surfaceHa'];
        final plot =
            '${line['plotCode'] ?? line['plot'] ?? p['plotCode'] ?? p['plot'] ?? ''}'
                .trim();
        final sowing =
            '${line['sowingMonth'] ?? p['sowingMonth'] ?? ''}'.trim();
        final merged = Map<String, dynamic>.from(p)..addAll(line);
        out.add(_CropListItem(
          crop: crop,
          detail: [
            if (plot.isNotEmpty) plot,
            if (ha is num) '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
            if (campaign.isNotEmpty) campaign,
            if (sowing.isNotEmpty) 'semis $sowing',
            status,
          ].join(' · '),
          plot: plot.isEmpty ? null : plot,
          ha: ha is num ? ha.toDouble() : null,
          status: status,
          campaign: campaign.isEmpty ? null : campaign,
          plan: merged,
          seed: false,
        ));
      }
    }
    return out;
  }

  List<_CropListItem> _fromStats(Map<String, dynamic>? stats) {
    if (stats == null) return const [];
    final out = <_CropListItem>[];
    for (final key in ['cooperative', 'personnelle', 'personal']) {
      final scope = stats[key];
      if (scope is! Map) continue;
      final byCrop = scope['byCrop'];
      if (byCrop is! List) continue;
      for (final e in byCrop) {
        if (e is! Map) continue;
        final crop = '${e['crop'] ?? e['name'] ?? ''}'.trim();
        if (crop.isEmpty) continue;
        final ha = e['areaHa'] ?? e['ha'];
        final kg = e['expectedKg'] ?? e['kg'];
        out.add(_CropListItem(
          crop: crop,
          detail: [
            if (ha is num) '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
            if (kg is num) '${kg.round()} kg prévus',
            key == 'cooperative' ? 'coopérative' : 'personnel',
          ].join(' · '),
          ha: ha is num ? ha.toDouble() : null,
          statsCrop: Map<String, dynamic>.from(e),
          seed: false,
        ));
      }
    }
    return out;
  }

  void _open(_CropListItem item) {
    Get.toNamed(Routes.producerCrop, arguments: {
      'crop': item.crop,
      if (item.plot != null) 'plot': item.plot,
      if (item.ha != null) 'ha': item.ha,
      if (item.status != null) 'status': item.status,
      if (item.campaign != null) 'campaign': item.campaign,
      if (item.plan != null) 'plan': item.plan,
      if (item.statsCrop != null) 'statsCrop': item.statsCrop,
      'seed': item.seed,
    });
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          leading: IconButton(
            onPressed: Get.back,
            icon: const Icon(Symbols.arrow_back_rounded),
          ),
          title: Text('Mes cultures', style: display(20)),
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
                      'Chargement de vos cultures…\nVous pouvez revenir en arrière à tout moment.',
                      textAlign: TextAlign.center,
                      style:
                          jakarta(12.5, color: AppColors.muted, height: 1.35),
                    ),
                  ),
                ],
              )
            : items.isEmpty
                ? EmptyState(
                    icon: Symbols.eco_rounded,
                    title: 'Aucune culture pour l’instant',
                    subtitle: error ??
                        'Vos plans de culture apparaîtront ici dès qu’ils seront saisis.',
                    actionLabel: seedMode ? 'Retour' : 'Planifier une culture',
                    onAction: seedMode
                        ? Get.back
                        : () => Get.toNamed(Routes.producerPlans),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    itemCount: items.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      if (i == 0) {
                        return Text(
                          seedMode
                              ? 'Aperçu démo. Touchez une culture pour la fiche (cycle, charges, CA).'
                              : '${items.length} culture(s). Touchez pour ouvrir la fiche.',
                          style: jakarta(12.5, color: AppColors.muted),
                        );
                      }
                      final item = items[i - 1];
                      return FadeSlideIn(
                        delay: Duration(milliseconds: 40 + i * 40),
                        child: Pressable(
                          onTap: () => _open(item),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: AppColors.sage),
                            ),
                            child: Row(children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: AppColors.sage,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                alignment: Alignment.center,
                                child: const Icon(Symbols.eco_rounded,
                                    color: AppColors.forest, size: 22),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(item.crop,
                                        style: jakarta(15,
                                            weight: FontWeight.w800)),
                                    const SizedBox(height: 2),
                                    Text(item.detail,
                                        style: jakarta(12,
                                            color: AppColors.muted)),
                                  ],
                                ),
                              ),
                              const Icon(Symbols.chevron_right_rounded,
                                  color: AppColors.muted),
                            ]),
                          ),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}

class _CropListItem {
  const _CropListItem({
    required this.crop,
    required this.detail,
    required this.seed,
    this.plot,
    this.ha,
    this.status,
    this.campaign,
    this.plan,
    this.statsCrop,
  });

  final String crop;
  final String detail;
  final bool seed;
  final String? plot;
  final double? ha;
  final String? status;
  final String? campaign;
  final Map<String, dynamic>? plan;
  final Map<String, dynamic>? statsCrop;
}
