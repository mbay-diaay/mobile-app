import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/phone_sn.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/offline.dart';
import '../producer_space/space_data.dart';
import '../../services/producer_me_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/choice_sheet.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/layout.dart';
import 'producer_form_fields.dart';

ProducerMeService get _me => Get.isRegistered<ProducerMeService>()
    ? Get.find<ProducerMeService>()
    : Get.put(ProducerMeService(), permanent: true);

String _today() => isoDate(DateTime.now());

String _inMonths(int m) {
  final now = DateTime.now();
  return isoDate(DateTime(now.year, now.month + m, now.day));
}

/// Campagnes personnelles + coop (`GET/POST /me/campaigns`).
class ProducerCampaignsPage extends StatefulWidget {
  const ProducerCampaignsPage({super.key});

  @override
  State<ProducerCampaignsPage> createState() => _ProducerCampaignsPageState();
}

class _ProducerCampaignsPageState extends State<ProducerCampaignsPage> {
  final items = <Map<String, dynamic>>[].obs;
  final error = RxnString();
  final name = TextEditingController(text: 'Ma période');
  final start = TextEditingController(text: _today());
  final end = TextEditingController(text: _inMonths(6));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<ProducerSpace> _space() async {
    final space = Get.isRegistered<ProducerSpace>()
        ? Get.find<ProducerSpace>()
        : Get.put(ProducerSpace());
    if (!space.loadedOnce.value) await space.load();
    return space;
  }

  Future<bool> _applyLocalCampaigns() async {
    final space = await _space();
    if (space.campaigns.isEmpty) {
      if (!space.hasReadableData) return false;
      items.clear();
      error.value = null;
      return true;
    }
    items.assignAll([
      for (final c in space.campaigns)
        {
          'id': c.id,
          'name': c.name,
          'startDate': c.startDate,
          'endDate': c.endDate,
          'status': c.status,
          'kind': c.personal ? 'personnelle' : '',
        },
    ]);
    error.value = null;
    return true;
  }

  Future<void> _load() async {
    error.value = null;
    if (appOffline) {
      if (!await _applyLocalCampaigns()) {
        error.value = 'offline.neverLoaded'.tr;
      }
      return;
    }
    try {
      items.assignAll(await _me.campaigns());
    } on ApiException catch (e) {
      if (!await _applyLocalCampaigns()) error.value = e.userMessage;
    }
  }

  Future<void> _create() async {
    if (name.text.trim().isEmpty) {
      showToast('Nom requis', icon: Symbols.error_rounded);
      return;
    }
    try {
      final space = Get.isRegistered<ProducerSpace>()
          ? Get.find<ProducerSpace>()
          : Get.put(ProducerSpace());
      await space.addCampaign(
        name: name.text.trim(),
        startDate: start.text.trim(),
        endDate: end.text.trim(),
        startNow: true,
      );
      await _load();
      showToast(appOffline ? 'offline.kept'.tr : 'Période créée',
          icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  Future<void> _status(Map<String, dynamic> e, String status) async {
    try {
      final space = Get.isRegistered<ProducerSpace>()
          ? Get.find<ProducerSpace>()
          : Get.put(ProducerSpace());
      final kept = await space.setCampaignStatus(
        Campaign.fromJson({
          'id': e['id'],
          'name': e['name'],
          'startDate': e['startDate'],
          'endDate': e['endDate'],
          'status': e['status'],
          'kind': e['kind'],
        }),
        status,
      );
      await _load();
      showToast(kept ? 'offline.kept'.tr : 'Statut mis à jour',
          icon: Symbols.check_circle_rounded);
    } on ApiException catch (err) {
      showToast(err.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    name.dispose();
    start.dispose();
    end.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Planifier mes cultures', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: Obx(() => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _card(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Nouvelle période',
                            style: jakarta(15, weight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        TextField(
                            controller: name,
                            decoration: producerFieldDecoration('Nom')),
                        const SizedBox(height: 8),
                        TextField(
                            controller: start,
                            decoration:
                                producerFieldDecoration('Début (AAAA-MM-JJ)')),
                        const SizedBox(height: 8),
                        TextField(
                            controller: end,
                            decoration:
                                producerFieldDecoration('Fin (AAAA-MM-JJ)')),
                        const SizedBox(height: 12),
                        SwipeCta(
                          label: 'Glissez pour créer',
                          icon: Symbols.calendar_month_rounded,
                          onConfirm: _create,
                        ),
                      ]),
                ),
                const SizedBox(height: 16),
                if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral))
                else if (items.isEmpty)
                  Text('Aucune période.',
                      style: jakarta(13, color: AppColors.muted))
                else
                  for (final e in items)
                    _card(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${e['name'] ?? e['id'] ?? 'Période'}',
                              style: jakarta(14, weight: FontWeight.w800),
                            ),
                            Text(
                              '${e['kind'] ?? ''} · ${e['status'] ?? ''} · ${e['startDate'] ?? ''} → ${e['endDate'] ?? ''}',
                              style: jakarta(12, color: AppColors.muted),
                            ),
                            if (e['id'] != null &&
                                (e['kind']?.toString().contains('perso') ==
                                        true ||
                                    e['kind'] == 'personal'))
                              Row(children: [
                                TextButton(
                                  onPressed: () => _status(e, 'en cours'),
                                  child: Text('Démarrer',
                                      style: jakarta(12,
                                          weight: FontWeight.w700,
                                          color: AppColors.forest)),
                                ),
                                TextButton(
                                  onPressed: () => _status(e, 'clôturée'),
                                  child: Text('Clôturer',
                                      style: jakarta(12,
                                          weight: FontWeight.w700,
                                          color: AppColors.coral)),
                                ),
                              ]),
                          ]),
                    ),
              ],
            )),
      ),
    );
  }
}

/// Plans d’exploitation (`GET/POST /me/plans`).
class ProducerPlansPage extends StatefulWidget {
  const ProducerPlansPage({super.key});

  @override
  State<ProducerPlansPage> createState() => _ProducerPlansPageState();
}

class _ProducerPlansPageState extends State<ProducerPlansPage> {
  final items = <Map<String, dynamic>>[].obs;
  final error = RxnString();
  final campaign = TextEditingController();
  final crop = ''.obs;
  final area = TextEditingController();
  final expected = TextEditingController();
  DateTime sowingDate = DateTime.now();

  DateTime? get harvestEstimate => estimateHarvestDate(sowingDate, crop.value);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<bool> _applyLocalPlans() async {
    final space = Get.isRegistered<ProducerSpace>()
        ? Get.find<ProducerSpace>()
        : Get.put(ProducerSpace());
    if (!space.loadedOnce.value) await space.load();
    if (space.plans.isEmpty) {
      if (!space.hasReadableData) return false;
      items.clear();
      error.value = null;
      return true;
    }
    items.assignAll([
      for (final p in space.plans)
        {
          'id': p.id,
          'campaign': p.campaign,
          'status': p.status,
          'lines': [for (final l in p.lines) l.raw],
        },
    ]);
    error.value = null;
    return true;
  }

  Future<void> _load() async {
    error.value = null;
    if (appOffline) {
      if (!await _applyLocalPlans()) {
        error.value = 'offline.neverLoaded'.tr;
      }
      return;
    }
    try {
      items.assignAll(await _me.plans());
    } on ApiException catch (e) {
      if (!await _applyLocalPlans()) error.value = e.userMessage;
    }
  }

  Future<void> _pickSowing() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: sowingDate,
      firstDate: DateTime(DateTime.now().year - 1),
      lastDate: DateTime(DateTime.now().year + 2),
      helpText: 'Date de semis',
      cancelText: 'Annuler',
      confirmText: 'Choisir',
    );
    if (picked != null) setState(() => sowingDate = picked);
  }

  Future<void> _create() async {
    final ha = double.tryParse(area.text.replaceAll(',', '.')) ?? 0;
    final kg = int.tryParse(expected.text.replaceAll(' ', '')) ?? 0;
    final cropName = crop.value.trim();
    if (campaign.text.trim().isEmpty || cropName.isEmpty || ha <= 0) {
      showToast('Période, culture et surface requis',
          icon: Symbols.error_rounded);
      return;
    }
    try {
      final sowingMonth = isoMonth(sowingDate);
      final space = Get.isRegistered<ProducerSpace>()
          ? Get.find<ProducerSpace>()
          : Get.put(ProducerSpace());
      await space.savePlanLocal(
        campaign: campaign.text.trim(),
        lines: [
          {
            'crop': cropName,
            'areaHa': ha,
            'expectedKg': kg,
            // Contrat API : YYYY-MM (pas un entier de mois).
            'sowingMonth': sowingMonth,
          }
        ],
        notes: '',
      );
      area.clear();
      expected.clear();
      await _load();
      showToast(
        appOffline
            ? 'offline.kept'.tr
            : harvestEstimate == null
                ? 'Plan enregistré'
                : 'Plan enregistré, récolte estimée ${formatProducerDate(harvestEstimate!)}',
        icon: Symbols.check_circle_rounded,
      );
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    campaign.dispose();
    area.dispose();
    expected.dispose();
    super.dispose();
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
          title: Text('Planifier mes cultures', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: Obx(() => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _card(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Nouveau plan',
                            style: jakarta(15, weight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(
                          'Choisissez une culture et la date de semis. La récolte estimée se calcule automatiquement.',
                          style:
                              jakarta(12, color: AppColors.muted, height: 1.35),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                            controller: campaign,
                            decoration:
                                producerFieldDecoration('Période (nom)')),
                        const SizedBox(height: 8),
                        Obx(() => ProducerCropPicker(
                              value: crop.value,
                              onChanged: (v) {
                                crop.value = v;
                                setState(() {});
                              },
                            )),
                        const SizedBox(height: 8),
                        Pressable(
                          onTap: _pickSowing,
                          child: InputDecorator(
                            decoration: producerFieldDecoration(
                              'Date de semis',
                              suffixIcon:
                                  const Icon(Symbols.calendar_month_rounded),
                            ),
                            child: Text(
                              formatProducerDate(sowingDate),
                              style: jakarta(15, weight: FontWeight.w700),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.sage,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(children: [
                            const Icon(Symbols.agriculture_rounded,
                                color: AppColors.forest, size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Récolte estimée',
                                      style:
                                          jakarta(11, color: AppColors.muted)),
                                  Text(
                                    crop.value.trim().isEmpty
                                        ? 'Choisissez d’abord une culture'
                                        : harvestEstimate == null
                                            ? 'Durée inconnue : pas de date de récolte proposée'
                                            : '${formatProducerDate(harvestEstimate!)} , +${harvestMonthsForCrop(crop.value)} mois',
                                    style: jakarta(14, weight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: area,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: producerFieldDecoration('Surface (ha)'),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: expected,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration:
                              producerFieldDecoration('Production prévue (kg)'),
                        ),
                        const SizedBox(height: 12),
                        SwipeCta(
                          label: 'Glissez pour planifier',
                          icon: Symbols.agriculture_rounded,
                          onConfirm: _create,
                        ),
                      ]),
                ),
                const SizedBox(height: 16),
                Text('Plans enregistrés',
                    style: jakarta(15, weight: FontWeight.w800)),
                const SizedBox(height: 8),
                if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral))
                else if (items.isEmpty)
                  const EmptyState(
                    title: 'Aucun plan',
                    subtitle:
                        'Planifiez une culture ci-dessus pour la retrouver ici avec sa période de semis.',
                    icon: Symbols.agriculture_rounded,
                  )
                else
                  for (final e in items) _planCard(e),
              ],
            )),
      ),
    );
  }

  Widget _planCard(Map<String, dynamic> e) {
    final campaignName =
        '${e['campaign'] ?? e['campaignName'] ?? 'Période'}'.trim();
    final status = '${e['status'] ?? ''}'.trim();
    final lines = e['lines'];
    final crops = <String>[];
    if (lines is List) {
      for (final line in lines) {
        if (line is! Map) continue;
        final c = '${line['crop'] ?? line['culture'] ?? ''}'.trim();
        final sow = '${line['sowingMonth'] ?? ''}'.trim();
        if (c.isEmpty) continue;
        crops.add(sow.isEmpty ? c : '$c · semis $sow');
      }
    }
    if (crops.isEmpty) {
      final c = '${e['crop'] ?? e['culture'] ?? ''}'.trim();
      if (c.isNotEmpty) crops.add(c);
    }
    return _card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          [campaignName, if (status.isNotEmpty) status].join(' · '),
          style: jakarta(14, weight: FontWeight.w800),
        ),
        if (crops.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final line in crops)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(line, style: jakarta(12.5, color: AppColors.muted)),
            ),
        ],
      ]),
    );
  }
}

/// Statistiques producteur (`GET /me/stats`).
class ProducerStatsPage extends StatefulWidget {
  const ProducerStatsPage({super.key});

  @override
  State<ProducerStatsPage> createState() => _ProducerStatsPageState();
}

class _ProducerStatsPageState extends State<ProducerStatsPage> {
  Map<String, dynamic>? stats;
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (appOffline) {
        stats = await _localStats();
        if (stats == null) error = 'offline.neverLoaded'.tr;
      } else {
        stats = await _me.stats().timeout(const Duration(seconds: 12));
      }
    } on ApiException catch (e) {
      stats = await _localStats();
      if (stats == null) error = e.userMessage;
    } catch (_) {
      stats = await _localStats();
      if (stats == null) {
        error = 'Impossible de charger les statistiques.';
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<Map<String, dynamic>?> _localStats() async {
    final space = Get.isRegistered<ProducerSpace>()
        ? Get.find<ProducerSpace>()
        : Get.put(ProducerSpace());
    if (!space.loadedOnce.value) await space.load();
    if (space.plans.isEmpty && space.campaigns.isEmpty) {
      if (!space.hasReadableData) return null;
      return {
        'personnelle': {
          'areaHa': 0,
          'expectedKg': 0,
          'plans': 0,
          'campaigns': 0,
          'byCrop': <Map<String, dynamic>>[],
        },
      };
    }
    final byCrop = <String, List<double>>{};
    var area = 0.0;
    var kg = 0.0;
    for (final plan in space.plans) {
      for (final line in plan.lines) {
        area += line.areaHa;
        kg += line.expectedKg;
        final row = byCrop.putIfAbsent(line.crop, () => [0, 0]);
        row[0] += line.areaHa;
        row[1] += line.expectedKg;
      }
    }
    return {
      'personnelle': {
        'areaHa': area,
        'expectedKg': kg.round(),
        'plans': space.plans.length,
        'campaigns': space.campaigns.length,
        'byCrop': [
          for (final e in byCrop.entries)
            {
              'crop': e.key,
              'areaHa': e.value[0],
              'expectedKg': e.value[1].round(),
            },
        ],
      },
    };
  }

  @override
  Widget build(BuildContext context) {
    final coop = _scopeMap(stats, 'cooperative');
    final perso = _scopeMap(stats, 'personnelle');
    final persoAlt = _scopeMap(stats, 'personal');
    final persoMerged = perso.isNotEmpty ? perso : persoAlt;
    final cropRows = [
      ..._cropRows(coop, scopeLabel: 'Coopérative'),
      ..._cropRows(persoMerged, scopeLabel: 'Personnel'),
    ];
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          leading: IconButton(
            onPressed: Get.back,
            icon: const Icon(Symbols.arrow_back_rounded),
          ),
          title: Text('Mes statistiques', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
          actions: [
            IconButton(
                onPressed: loading ? null : _load,
                icon: const Icon(Symbols.refresh_rounded))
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
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (error != null)
                    Text(error!, style: jakarta(13, color: AppColors.coral))
                  else ...[
                    Text(
                      'Vue claire de vos hectares et de la production. Coopérative et personnel séparés.',
                      style: jakarta(13, color: AppColors.muted, height: 1.35),
                    ),
                    const SizedBox(height: 14),
                    _StatsScopeCard(
                      title: 'Périodes coopérative',
                      accent: AppColors.forest,
                      data: coop,
                    ),
                    const SizedBox(height: 12),
                    _StatsScopeCard(
                      title: 'Périodes personnelles',
                      accent: AppColors.lime,
                      darkText: true,
                      data: persoMerged,
                    ),
                    if (cropRows.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Text('Détail par culture',
                          style: jakarta(16, weight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      for (final row in cropRows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _card(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: AppColors.sage,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  alignment: Alignment.center,
                                  child: const Icon(Symbols.eco_rounded,
                                      color: AppColors.forest, size: 20),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(row.crop,
                                          style: jakarta(14,
                                              weight: FontWeight.w800)),
                                      const SizedBox(height: 2),
                                      Text(row.scope,
                                          style: jakarta(11,
                                              color: AppColors.muted)),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          if (row.ha != null)
                                            _statChip('${row.ha} ha'),
                                          if (row.kg != null)
                                            _statChip('${row.kg} kg prévus'),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ] else ...[
                      const SizedBox(height: 16),
                      const EmptyState(
                        title: 'Pas encore de détail par culture',
                        subtitle:
                            'Dès que des plans ou surfaces sont renseignés, le détail apparaîtra ici.',
                        icon: Symbols.bar_chart_rounded,
                      ),
                    ],
                  ],
                ],
              ),
      ),
    );
  }

  Map<String, dynamic> _scopeMap(Map<String, dynamic>? root, String key) {
    final raw = root?[key];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }

  List<_CropStatRow> _cropRows(
    Map<String, dynamic> data, {
    required String scopeLabel,
  }) {
    final byCrop = data['byCrop'];
    if (byCrop is! List || byCrop.isEmpty) return const [];
    final out = <_CropStatRow>[];
    for (final e in byCrop.take(12)) {
      if (e is! Map) continue;
      final crop = '${e['crop'] ?? e['name'] ?? ''}'.trim();
      if (crop.isEmpty) continue;
      final ha = e['areaHa'] ?? e['ha'];
      final kg = e['expectedKg'] ?? e['kg'];
      out.add(_CropStatRow(
        crop: crop,
        scope: scopeLabel,
        ha: ha == null ? null : _fmtNum(ha),
        kg: kg == null ? null : _fmtNum(kg),
      ));
    }
    return out;
  }

  Widget _statChip(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.sage,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(text, style: jakarta(11.5, weight: FontWeight.w700)),
      );
}

class _CropStatRow {
  const _CropStatRow({
    required this.crop,
    required this.scope,
    this.ha,
    this.kg,
  });
  final String crop;
  final String scope;
  final String? ha;
  final String? kg;
}

class _StatsScopeCard extends StatelessWidget {
  const _StatsScopeCard({
    required this.title,
    required this.accent,
    required this.data,
    this.darkText = false,
  });

  final String title;
  final Color accent;
  final Map<String, dynamic> data;
  final bool darkText;

  @override
  Widget build(BuildContext context) {
    final ink = darkText ? AppColors.ink : Colors.white;
    final muted = darkText ? AppColors.muted : AppColors.white(.72);
    final area = data['areaHa'];
    final expected = data['expectedKg'];
    final harvested = data['harvestedKg'];
    final yieldKgHa = data['yieldKgHa'];
    final campaigns = data['campaigns'];
    final plans =
        data['plans'] is Map ? (data['plans'] as Map)['total'] : data['plans'];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: jakarta(15, weight: FontWeight.w800, color: ink)),
        const SizedBox(height: 12),
        Row(children: [
          _kpi(ink, muted, _fmtNum(area), 'Hectares'),
          _kpi(ink, muted, _fmtNum(expected), 'Prévu (kg)'),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          _kpi(ink, muted, _fmtNum(harvested), 'Récolté (kg)'),
          _kpi(
            ink,
            muted,
            yieldKgHa == null ? '—' : _fmtNum(yieldKgHa),
            'Rendement kg/ha',
          ),
        ]),
        const SizedBox(height: 10),
        Text(
          '${_fmtNum(campaigns)} ${_asCount(campaigns) == 1 ? 'période' : 'périodes'}, ${_fmtNum(plans)} ${_asCount(plans) == 1 ? 'plan' : 'plans'}',
          style: jakarta(12, color: muted),
        ),
      ]),
    );
  }

  Widget _kpi(Color ink, Color muted, String value, String label) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: jakarta(22, weight: FontWeight.w800, color: ink)),
          const SizedBox(height: 2),
          Text(label, style: jakarta(11.5, color: muted)),
        ]),
      );
}

String _fmtNum(dynamic v) {
  if (v == null) return '0';
  if (v is num) {
    if (v == v.roundToDouble()) return '${v.round()}';
    return v.toStringAsFixed(1).replaceAll('.', ',');
  }
  return '$v';
}

int _asCount(dynamic v) {
  if (v is num) return v.round();
  return int.tryParse('$v') ?? 0;
}

/// Dossier de recensement self-service producteur (`DossierDraftDto`).
class ProducerDossierPage extends StatefulWidget {
  const ProducerDossierPage({super.key});

  @override
  State<ProducerDossierPage> createState() => _ProducerDossierPageState();
}

class _ProducerDossierPageState extends State<ProducerDossierPage> {
  final items = <Map<String, dynamic>>[].obs;
  final error = RxnString();
  final first = TextEditingController();
  final last = TextEditingController();
  final phone = TextEditingController();
  final cni = TextEditingController();
  final village = TextEditingController();
  final age = TextEditingController();
  final sex = ''.obs;
  final orgId = ''.obs;
  final createMember = true.obs;
  final orgs = <PublicOrganisation>[].obs;
  String scoopId = '';
  bool prefilling = true;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    prefilling = true;
    await Future.wait([_load(), _prefill()]);
    if (mounted) setState(() => prefilling = false);
  }

  Future<void> _load() async {
    error.value = null;
    try {
      items.assignAll(await _me.dossiers());
    } on ApiException catch (e) {
      error.value = e.userMessage;
    }
  }

  Future<void> _prefill() async {
    try {
      final me = await Get.find<ApiClient>().get('/me');
      if (me is! Map) return;
      scoopId = '${me['scoopId'] ?? ''}';
      first.text = '${me['firstName'] ?? ''}'.trim();
      last.text = '${me['lastName'] ?? ''}'.trim();
      if (first.text.isEmpty && last.text.isEmpty) {
        final name = '${me['name'] ?? ''}'.trim();
        if (name.isNotEmpty) {
          final parts = name.split(RegExp(r'\s+'));
          first.text = parts.first;
          if (parts.length > 1) last.text = parts.sublist(1).join(' ');
        }
      }
      final ph = '${me['phone'] ?? ''}'.trim();
      if (ph.isNotEmpty) phone.text = PhoneSn.format(ph);
      final sx = '${me['sex'] ?? ''}'.trim();
      if (sx == 'F' || sx == 'H') sex.value = sx;
      final a = me['age'];
      if (a is num && a > 0) age.text = '${a.round()}';
      final knownOrg = '${me['organisationId'] ?? me['orgId'] ?? ''}'.trim();
      if (scoopId.isNotEmpty) {
        try {
          orgs.assignAll(
              await Get.find<AuthService>().listPublicOrganisations(scoopId));
        } catch (e) {
          debugPrint('[ERROR][ProducerPlanning.orgs] $e');
        }
      }
      if (knownOrg.isNotEmpty) {
        orgId.value = knownOrg;
      } else if (orgs.length == 1) {
        orgId.value = orgs.first.id;
      }
    } catch (e) {
      debugPrint('[ERROR][ProducerPlanning.prefill] $e');
    }
  }

  String? get _selectedOrgName {
    final id = orgId.value;
    for (final o in orgs) {
      if (o.id == id) return o.name;
    }
    return id.isEmpty ? null : id;
  }

  Future<void> _pickOrg() async {
    if (orgs.isEmpty) {
      showToast('Aucune organisation pour cette coopérative',
          icon: Symbols.error_rounded);
      return;
    }
    final id = await showChoiceSheet(
      title: 'Organisation',
      selectedId: orgId.value,
      items: [for (final o in orgs) ChoiceItem(id: o.id, label: o.name)],
    );
    if (id != null) orgId.value = id;
  }

  Future<void> _create() async {
    if (scoopId.isEmpty) {
      showToast('Coopérative introuvable sur le profil',
          icon: Symbols.error_rounded);
      return;
    }
    final f = first.text.trim();
    final l = last.text.trim();
    if (f.isEmpty || l.isEmpty) {
      showToast('Prénom et nom requis', icon: Symbols.error_rounded);
      return;
    }
    if (sex.value != 'F' && sex.value != 'H') {
      showToast('Indiquez le sexe (F ou H)', icon: Symbols.error_rounded);
      return;
    }
    if (!PhoneSn.isValid(phone.text)) {
      showToast('Téléphone sénégalais invalide', icon: Symbols.error_rounded);
      return;
    }
    if (cni.text.trim().isEmpty) {
      showToast('CNI requise', icon: Symbols.error_rounded);
      return;
    }
    if (village.text.trim().isEmpty) {
      showToast('Village requis', icon: Symbols.error_rounded);
      return;
    }
    if (orgId.value.isEmpty) {
      showToast('Choisissez une organisation', icon: Symbols.error_rounded);
      return;
    }
    final ageVal = int.tryParse(age.text.trim());
    try {
      // DossierDraftDto strict : pas de notes / createdFrom / at.
      await _me.createDossier(
        scoopId: scoopId,
        draft: {
          'firstName': f,
          'lastName': l,
          'sex': sex.value,
          'age': ageVal,
          'phone': PhoneSn.forApi(phone.text),
          'cni': cni.text.trim(),
          'village': village.text.trim(),
          'orgId': orgId.value,
          'createMember': createMember.value,
        },
      );
      await _load();
      showToast('Brouillon créé', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  Future<void> _submit(String id) async {
    try {
      await _me.submitDossier(id);
      await _load();
      showToast('Dossier soumis', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    first.dispose();
    last.dispose();
    phone.dispose();
    cni.dispose();
    village.dispose();
    age.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Mon dossier', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: prefilling
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.forest))
            : Obx(() => ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _card(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Nouveau brouillon',
                                style: jakarta(15, weight: FontWeight.w800)),
                            const SizedBox(height: 8),
                            TextField(
                                controller: first, decoration: _dec('Prénom')),
                            const SizedBox(height: 8),
                            TextField(
                                controller: last, decoration: _dec('Nom')),
                            const SizedBox(height: 8),
                            Text('Sexe',
                                style: jakarta(12, color: AppColors.muted)),
                            const SizedBox(height: 6),
                            Obx(() => Row(children: [
                                  for (final v in const ['F', 'H']) ...[
                                    Expanded(
                                      child: ChoiceChip(
                                        label:
                                            Text(v == 'F' ? 'Femme' : 'Homme'),
                                        selected: sex.value == v,
                                        onSelected: (_) => sex.value = v,
                                        selectedColor: AppColors.lime,
                                      ),
                                    ),
                                    if (v == 'F') const SizedBox(width: 8),
                                  ],
                                ])),
                            const SizedBox(height: 8),
                            TextField(
                              controller: phone,
                              keyboardType: TextInputType.phone,
                              decoration: _dec('Téléphone'),
                              onChanged: (v) {
                                final f = PhoneSn.format(v);
                                if (f != v) {
                                  phone.value = TextEditingValue(
                                    text: f,
                                    selection: TextSelection.collapsed(
                                        offset: f.length),
                                  );
                                }
                              },
                            ),
                            const SizedBox(height: 8),
                            TextField(controller: cni, decoration: _dec('CNI')),
                            const SizedBox(height: 8),
                            TextField(
                                controller: village,
                                decoration: _dec('Village')),
                            const SizedBox(height: 8),
                            TextField(
                              controller: age,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly
                              ],
                              decoration: _dec('Âge (optionnel)'),
                            ),
                            const SizedBox(height: 8),
                            Obx(() => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text('Organisation',
                                      style:
                                          jakarta(13, weight: FontWeight.w700)),
                                  subtitle: Text(
                                    _selectedOrgName ?? 'Choisir…',
                                    style: jakarta(12, color: AppColors.muted),
                                  ),
                                  trailing:
                                      const Icon(Symbols.expand_more_rounded),
                                  onTap: _pickOrg,
                                )),
                            Obx(() => SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text('Créer aussi un membre',
                                      style:
                                          jakarta(13, weight: FontWeight.w700)),
                                  value: createMember.value,
                                  activeThumbColor: AppColors.forest,
                                  onChanged: (v) => createMember.value = v,
                                )),
                            const SizedBox(height: 8),
                            SwipeCta(
                              label: 'Glissez pour créer',
                              icon: Symbols.folder_rounded,
                              onConfirm: _create,
                            ),
                          ]),
                    ),
                    const SizedBox(height: 16),
                    if (error.value != null)
                      Text(error.value!,
                          style: jakarta(13, color: AppColors.coral))
                    else if (items.isEmpty)
                      const EmptyState(
                        title: 'Aucun dossier',
                        subtitle:
                            'Créez un brouillon avec vos informations d’identité pour le transmettre à la coopérative.',
                        icon: Symbols.folder_rounded,
                      )
                    else
                      for (final e in items)
                        _card(
                          child: Row(children: [
                            Expanded(
                              child: Text(
                                '${e['id'] ?? '?'} · ${e['status'] ?? 'brouillon'}',
                                style: jakarta(13, weight: FontWeight.w700),
                              ),
                            ),
                            if (e['id'] != null &&
                                (e['status'] == 'draft' ||
                                    e['status'] == 'brouillon' ||
                                    e['status'] == null))
                              TextButton(
                                onPressed: () => _submit(e['id'].toString()),
                                child: Text('Soumettre',
                                    style: jakarta(12,
                                        weight: FontWeight.w700,
                                        color: AppColors.forest)),
                              ),
                          ]),
                        ),
                  ],
                )),
      ),
    );
  }
}

Widget _card({required Widget child}) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: child,
    );

InputDecoration _dec(String label) => InputDecoration(
      labelText: label,
      filled: true,
      fillColor: AppColors.sage,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    );
