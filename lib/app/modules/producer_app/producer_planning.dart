import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../services/api_client.dart';
import '../../services/producer_me_service.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';

ProducerMeService get _me => Get.isRegistered<ProducerMeService>()
    ? Get.find<ProducerMeService>()
    : Get.put(ProducerMeService(), permanent: true);

String _today() => DateTime.now().toIso8601String().substring(0, 10);

String _inMonths(int m) {
  final d = DateTime.now().add(Duration(days: 30 * m));
  return d.toIso8601String().substring(0, 10);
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
  final name = TextEditingController(text: 'Ma campagne');
  final start = TextEditingController(text: _today());
  final end = TextEditingController(text: _inMonths(6));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    error.value = null;
    try {
      items.assignAll(await _me.campaigns());
    } on ApiException catch (e) {
      error.value = e.userMessage;
    }
  }

  Future<void> _create() async {
    if (name.text.trim().isEmpty) {
      showToast('Nom requis', icon: Symbols.error_rounded);
      return;
    }
    try {
      await _me.createCampaign(
        name: name.text.trim(),
        startDate: start.text.trim(),
        endDate: end.text.trim(),
      );
      await _load();
      showToast('Campagne créée', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  Future<void> _status(String id, String status) async {
    try {
      await _me.patchCampaignStatus(id, status);
      await _load();
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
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
          title: Text('Mes campagnes', style: display(20)),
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
                        Text('Nouvelle campagne personnelle',
                            style: jakarta(15, weight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        TextField(controller: name, decoration: _dec('Nom')),
                        const SizedBox(height: 8),
                        TextField(
                            controller: start,
                            decoration: _dec('Début (AAAA-MM-JJ)')),
                        const SizedBox(height: 8),
                        TextField(
                            controller: end,
                            decoration: _dec('Fin (AAAA-MM-JJ)')),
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
                  Text('Aucune campagne.',
                      style: jakarta(13, color: AppColors.muted))
                else
                  for (final e in items)
                    _card(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${e['name'] ?? e['id'] ?? 'Campagne'}',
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
                                  onPressed: () =>
                                      _status(e['id'].toString(), 'active'),
                                  child: Text('Démarrer',
                                      style: jakarta(12,
                                          weight: FontWeight.w700,
                                          color: AppColors.forest)),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      _status(e['id'].toString(), 'closed'),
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
  final crop = TextEditingController(text: 'Oignon');
  final area = TextEditingController(text: '1');
  final expected = TextEditingController(text: '20000');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    error.value = null;
    try {
      items.assignAll(await _me.plans());
    } on ApiException catch (e) {
      error.value = e.userMessage;
    }
  }

  Future<void> _create() async {
    final ha = double.tryParse(area.text.replaceAll(',', '.')) ?? 0;
    final kg = int.tryParse(expected.text.replaceAll(' ', '')) ?? 0;
    if (campaign.text.trim().isEmpty || crop.text.trim().isEmpty || ha <= 0) {
      showToast('Campagne, culture et surface requis',
          icon: Symbols.error_rounded);
      return;
    }
    try {
      await _me.createPlan({
        'campaign': campaign.text.trim(),
        'lines': [
          {
            'crop': crop.text.trim(),
            'areaHa': ha,
            'expectedKg': kg,
            'sowingMonth': DateTime.now().month,
          }
        ],
      });
      await _load();
      showToast('Plan enregistré', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    campaign.dispose();
    crop.dispose();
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
          title: Text('Mes plans', style: display(20)),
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
                        const SizedBox(height: 8),
                        TextField(
                            controller: campaign,
                            decoration: _dec('Campagne (nom)')),
                        const SizedBox(height: 8),
                        TextField(
                            controller: crop, decoration: _dec('Culture')),
                        const SizedBox(height: 8),
                        TextField(
                          controller: area,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: _dec('Surface (ha)'),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: expected,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration: _dec('Production prévue (kg)'),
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
                if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral))
                else if (items.isEmpty)
                  Text('Aucun plan.', style: jakarta(13, color: AppColors.muted))
                else
                  for (final e in items)
                    _card(
                      child: Text(
                        '${e['campaign'] ?? e['campaignName'] ?? '?'} · ${e['status'] ?? ''} · ${e['id'] ?? ''}',
                        style: jakarta(13, weight: FontWeight.w700),
                      ),
                    ),
              ],
            )),
      ),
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
      stats = await _me.stats();
    } on ApiException catch (e) {
      error = e.userMessage;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Mes statistiques', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
          actions: [
            IconButton(
                onPressed: _load, icon: const Icon(Symbols.refresh_rounded))
          ],
        ),
        body: loading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.forest))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (error != null)
                    Text(error!, style: jakarta(13, color: AppColors.coral))
                  else ...[
                    Text(
                      'Hectares et production prévue — campagnes coop et personnelles séparées.',
                      style: jakarta(12, color: AppColors.muted),
                    ),
                    const SizedBox(height: 12),
                    _card(
                      child: Text(
                        _pretty(stats ?? const {}),
                        style: mono(12, color: AppColors.ink),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  String _pretty(Map<String, dynamic> m) {
    final buf = StringBuffer();
    void walk(String prefix, dynamic v) {
      if (v is Map) {
        for (final e in v.entries) {
          walk(prefix.isEmpty ? '${e.key}' : '$prefix.${e.key}', e.value);
        }
      } else if (v is List) {
        buf.writeln('$prefix: ${v.length} élément(s)');
        for (var i = 0; i < v.length && i < 12; i++) {
          walk('$prefix[$i]', v[i]);
        }
      } else {
        buf.writeln('$prefix: $v');
      }
    }

    walk('', m);
    return buf.isEmpty ? 'Aucune donnée.' : buf.toString();
  }
}

/// Dossier de recensement self-service producteur.
class ProducerDossierPage extends StatefulWidget {
  const ProducerDossierPage({super.key});

  @override
  State<ProducerDossierPage> createState() => _ProducerDossierPageState();
}

class _ProducerDossierPageState extends State<ProducerDossierPage> {
  final items = <Map<String, dynamic>>[].obs;
  final error = RxnString();
  final notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    error.value = null;
    try {
      items.assignAll(await _me.dossiers());
    } on ApiException catch (e) {
      error.value = e.userMessage;
    }
  }

  Future<void> _create() async {
    try {
      final me = await Get.find<ApiClient>().get('/me');
      final scoopId = (me is Map ? me['scoopId'] : null)?.toString() ?? '';
      if (scoopId.isEmpty) {
        showToast('Coopérative introuvable sur le profil',
            icon: Symbols.error_rounded);
        return;
      }
      await _me.createDossier(
        scoopId: scoopId,
        draft: {
          'notes': notes.text.trim(),
          'createdFrom': 'producer-app',
          'at': DateTime.now().toIso8601String(),
        },
      );
      notes.clear();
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
    notes.dispose();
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
        body: Obx(() => ListView(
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
                            controller: notes,
                            maxLines: 3,
                            decoration: _dec('Notes')),
                        const SizedBox(height: 12),
                        SwipeCta(
                          label: 'Glissez pour créer',
                          icon: Symbols.folder_rounded,
                          onConfirm: _create,
                        ),
                      ]),
                ),
                const SizedBox(height: 16),
                if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral))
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
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none),
    );
