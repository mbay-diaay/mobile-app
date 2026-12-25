import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/producer_me_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/layout.dart';
import 'producer_form_fields.dart';

/// Valeurs exactes `OwnExpenseDto.category` (OpenAPI) — labels UI séparés.
const _expenseCategories = <(String, String)>[
  ('intrants', 'Intrants'),
  ("main-d'œuvre", 'Main-d’œuvre'),
  ('transport', 'Transport'),
  ('irrigation', 'Irrigation'),
  ('location de matériel', 'Location de matériel'),
  ('autre', 'Autre'),
  ('amortissement', 'Amortissement'),
  ('frais financiers', 'Frais financiers'),
  ('foncier', 'Foncier'),
];

/// Accueil API producteur : `GET /me/summary` (+ NOT_LINKED).
class ProducerMeHomeTab extends StatefulWidget {
  const ProducerMeHomeTab({super.key, required this.bottom});
  final double bottom;

  @override
  State<ProducerMeHomeTab> createState() => _ProducerMeHomeTabState();
}

class _ProducerMeHomeTabState extends State<ProducerMeHomeTab> {
  Map<String, dynamic>? summary;
  Map<String, dynamic>? stats;
  List<Map<String, dynamic>> plans = const [];
  String? error;
  bool loading = true;
  bool notLinked = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
      notLinked = false;
    });
    try {
      final svc = Get.isRegistered<ProducerMeService>()
          ? Get.find<ProducerMeService>()
          : Get.put(ProducerMeService(), permanent: true);
      summary = await svc.summary();
      try {
        stats = await svc.stats();
      } catch (_) {
        stats = null;
      }
      try {
        plans = await svc.plans();
      } catch (_) {
        plans = const [];
      }
    } on ApiException catch (e) {
      if (e.code == 'NOT_LINKED' || e.status == 404) {
        notLinked = true;
        error = e.userMessage.isEmpty
            ? 'Votre compte n’est pas encore relié à une fiche producteur. Attendez la validation de la coopérative.'
            : e.userMessage;
      } else {
        error = e.userMessage;
      }
    } catch (e) {
      error = 'Impossible de charger le récapitulatif.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      DarkHeader(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Mon espace', style: display(28, color: Colors.white)),
          const SizedBox(height: 4),
          Text('Chiffre d’affaires, superficie et cultures en cours.',
              style: jakarta(12.5, color: AppColors.white(.7))),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          color: AppColors.forest,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 14, 16, widget.bottom),
            children: [
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(
                      child:
                          CircularProgressIndicator(color: AppColors.forest)),
                )
              else if (error != null) ...[
                _card(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(notLinked ? 'Fiche en attente' : 'Erreur',
                            style: jakarta(16, weight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        Text(error!,
                            style: jakarta(13, color: AppColors.muted)),
                        const SizedBox(height: 12),
                        TextButton(
                            onPressed: _load,
                            child: Text('Réessayer',
                                style: jakarta(13,
                                    weight: FontWeight.w700,
                                    color: AppColors.forest))),
                      ]),
                ),
              ] else ...[
                _heroMetrics(summary ?? const {}, stats),
                const SizedBox(height: 14),
                Row(children: [
                  Text('Mes cultures',
                      style: jakarta(16, weight: FontWeight.w800)),
                  const Spacer(),
                  Pressable(
                    onTap: () => Get.toNamed(Routes.producerCrops),
                    child: Text('Tout voir',
                        style: jakarta(12,
                            weight: FontWeight.w700, color: AppColors.forest)),
                  ),
                ]),
                const SizedBox(height: 8),
                ..._cropFrame(),
                const SizedBox(height: 10),
                SwipeCta.dark(
                  label: 'Glissez pour ouvrir Mes cultures',
                  onConfirm: () async => Get.toNamed(Routes.producerCrops),
                ),
                const SizedBox(height: 14),
                Text('Mon argent', style: jakarta(16, weight: FontWeight.w800)),
                const SizedBox(height: 8),
                _kpiGrid(summary ?? const {}),
                const SizedBox(height: 14),
                Text('Actions', style: jakarta(16, weight: FontWeight.w800)),
                const SizedBox(height: 8),
                _ActionTile(
                  icon: Symbols.account_balance_wallet_rounded,
                  title: 'Mes finances',
                  forest: true,
                  onTap: () => Get.toNamed(Routes.producerFinances),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _ActionTile(
                      icon: Symbols.map_rounded,
                      title: 'Carte GPS',
                      onTap: () => Get.toNamed(Routes.producerPlotsMap,
                          arguments: const {'seed': false}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ActionTile(
                      icon: Symbols.eco_rounded,
                      title: 'Cultures',
                      forest: true,
                      onTap: () => Get.toNamed(Routes.producerCrops),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _ActionTile(
                      icon: Symbols.payments_rounded,
                      title: 'Dépenses',
                      onTap: () => Get.to(() => const ProducerExpensesPage()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ActionTile(
                      icon: Symbols.shopping_bag_rounded,
                      title: 'Ventes',
                      forest: true,
                      onTap: () => Get.to(() => const ProducerSalesPage()),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                _ActionTile(
                  icon: Symbols.credit_card_rounded,
                  title: 'Mes crédits',
                  onTap: () => Get.to(() => const ProducerCreditsPage()),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _ActionTile(
                      icon: Symbols.calendar_month_rounded,
                      title: 'prod.me.planCrops'.tr,
                      onTap: () => Get.toNamed(Routes.producerCampaigns),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ActionTile(
                      icon: Symbols.agriculture_rounded,
                      title: 'Plans',
                      forest: true,
                      onTap: () => Get.toNamed(Routes.producerPlans),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _ActionTile(
                      icon: Symbols.bar_chart_rounded,
                      title: 'Stats',
                      onTap: () => Get.toNamed(Routes.producerStats),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ActionTile(
                      icon: Symbols.folder_rounded,
                      title: 'Dossier',
                      forest: true,
                      onTap: () => Get.toNamed(Routes.producerDossier),
                    ),
                  ),
                ]),
              ],
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _heroMetrics(Map<String, dynamic> s, Map<String, dynamic>? st) {
    final ca = (s['salesValidatedTotal'] as num?) ?? 0;
    final pending = (s['salesPendingTotal'] as num?) ?? 0;
    final area = _totalAreaHa(st);
    return Column(children: [
      Row(children: [
        Expanded(
          child: _HeroTile(
            icon: Symbols.payments_rounded,
            title: 'Chiffre d’affaires',
            value: _fmtFcfaHome(ca),
            sub: pending > 0
                ? '+ ${_fmtFcfaHome(pending)} encore en attente'
                : 'Ventes déjà validées',
            lime: true,
            onTap: () => Get.toNamed(Routes.producerFinances),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _HeroTile(
            icon: Symbols.square_foot_rounded,
            title: 'Superficie',
            value: area == null
                ? '—'
                : '${area.toStringAsFixed(2).replaceAll('.', ',')} ha',
            sub: 'Voir la carte GPS',
            lime: false,
            onTap: () => Get.toNamed(Routes.producerPlotsMap,
                arguments: const {'seed': false}),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Comprendre mon argent',
              style: jakarta(13, weight: FontWeight.w800)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_fmtFcfaHome(ca),
                        style: jakarta(15, weight: FontWeight.w800)),
                    Text('Ventes validées',
                        style: jakarta(11, color: AppColors.muted)),
                  ]),
            ),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_fmtFcfaHome(pending),
                        style: jakarta(15, weight: FontWeight.w800)),
                    Text('Ventes en attente',
                        style: jakarta(11, color: AppColors.muted)),
                  ]),
            ),
            Pressable(
              onTap: () => Get.toNamed(Routes.producerFinances),
              child: Text('Détail',
                  style: jakarta(12,
                      weight: FontWeight.w700, color: AppColors.forest)),
            ),
          ]),
        ]),
      ),
    ]);
  }

  double? _totalAreaHa(Map<String, dynamic>? st) {
    if (st == null) return null;
    double sum = 0;
    var found = false;
    for (final key in ['cooperative', 'personnelle', 'personal', 'all']) {
      final scope = st[key];
      if (scope is! Map) continue;
      final ha = scope['areaHa'] ?? scope['ha'];
      if (ha is num) {
        sum += ha.toDouble();
        found = true;
      }
    }
    final top = st['areaHa'] ?? st['ha'];
    if (top is num) {
      sum = top.toDouble();
      found = true;
    }
    return found ? sum : null;
  }

  List<Widget> _cropFrame() {
    final fromPlans = <Widget>[];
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
        final merged = Map<String, dynamic>.from(p)..addAll(line);
        fromPlans.add(Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _CropRow(
            crop: crop,
            detail: [
              if (ha is num) '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
              if (campaign.isNotEmpty) campaign,
              status,
            ].join(' · '),
            onTap: () => Get.toNamed(Routes.producerCrop, arguments: {
              'crop': crop,
              'ha': ha is num ? ha : null,
              'status': status,
              'campaign': campaign,
              'plot': line['plotCode'] ??
                  line['plot'] ??
                  p['plotCode'] ??
                  p['plot'],
              'plan': merged,
              'seed': false,
            }),
          ),
        ));
      }
    }
    if (fromPlans.isNotEmpty) return fromPlans;

    final fromStats = <Widget>[];
    for (final key in ['cooperative', 'personnelle', 'personal']) {
      final scope = stats?[key];
      if (scope is! Map) continue;
      final byCrop = scope['byCrop'];
      if (byCrop is! List) continue;
      for (final e in byCrop) {
        if (e is! Map) continue;
        final crop = '${e['crop'] ?? e['name'] ?? ''}'.trim();
        if (crop.isEmpty) continue;
        final ha = e['areaHa'] ?? e['ha'];
        final kg = e['expectedKg'] ?? e['kg'];
        fromStats.add(Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _CropRow(
            crop: crop,
            detail: [
              if (ha is num) '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
              if (kg is num) '${kg.round()} kg prévus',
              key == 'cooperative' ? 'coop' : 'perso',
            ].join(' · '),
            onTap: () => Get.toNamed(Routes.producerCrop, arguments: {
              'crop': crop,
              'ha': ha is num ? ha : null,
              'statsCrop': Map<String, dynamic>.from(e),
              'seed': false,
            }),
          ),
        ));
      }
    }
    if (fromStats.isNotEmpty) return fromStats;

    return [
      EmptyState(
        icon: Symbols.eco_rounded,
        title: 'Aucune culture en cours',
        subtitle:
            'Vos plans de culture et surfaces apparaîtront ici dès qu’ils seront saisis.',
        actionLabel: 'Voir les plans',
        onAction: () => Get.toNamed(Routes.producerPlans),
      ),
    ];
  }

  Widget _kpiGrid(Map<String, dynamic> s) {
    num n(String k) => (s[k] as num?) ?? 0;
    return Column(children: [
      Row(children: [
        _kpi('Dépenses effectuées', _fmtFcfaHome(n('expensesTotal'))),
        const SizedBox(width: 8),
        _kpi('Ventes en attente', _fmtFcfaHome(n('salesPendingTotal'))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        _kpi('Crédit à rembourser', _fmtFcfaHome(n('creditsDue'))),
        const SizedBox(width: 8),
        _kpi('Ventes validées', _fmtFcfaHome(n('salesValidatedTotal'))),
      ]),
    ]);
  }

  Widget _kpi(String label, String value) => Expanded(
        child: _card(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: jakarta(16, weight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(label, style: jakarta(11, color: AppColors.muted)),
          ]),
        ),
      );

  Widget _card({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: child,
      );
}

String _fmtFcfaHome(num v) {
  final n = v.round().toString();
  final buf = StringBuffer();
  for (var i = 0; i < n.length; i++) {
    final fromEnd = n.length - i;
    buf.write(n[i]);
    if (fromEnd > 1 && fromEnd % 3 == 1) buf.write('\u202f');
  }
  return '$buf F';
}

class _HeroTile extends StatelessWidget {
  const _HeroTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.sub,
    required this.lime,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final String sub;
  final bool lime;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = lime ? AppColors.lime : AppColors.forest;
    final fg = lime ? AppColors.forest : Colors.white;
    final muted =
        lime ? AppColors.forest.withValues(alpha: .7) : AppColors.white(.7);
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 140,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Sym(icon,
                size: 26,
                color: lime ? AppColors.forest : AppColors.lime,
                fill: true),
            const Spacer(),
            Text(title,
                style: jakarta(12, weight: FontWeight.w700, color: muted)),
            const SizedBox(height: 2),
            Text(value,
                style: jakarta(18,
                    weight: FontWeight.w800, color: fg, height: 1.1)),
            Text(sub, style: jakarta(11, color: muted)),
          ],
        ),
      ),
    );
  }
}

class _CropRow extends StatelessWidget {
  const _CropRow({
    required this.crop,
    required this.detail,
    required this.onTap,
  });

  final String crop;
  final String detail;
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
        ),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.sage,
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: const Sym(Symbols.eco_rounded,
                size: 22, color: AppColors.forest, fill: true),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(crop, style: jakarta(14, weight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(detail, style: jakarta(11, color: AppColors.muted)),
              ],
            ),
          ),
          const Sym(Symbols.chevron_right_rounded,
              size: 20, color: AppColors.muted),
        ]),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.forest = false,
  });
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool forest;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: forest ? AppColors.forest : AppColors.lime,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(children: [
            Sym(icon,
                size: 22, color: forest ? AppColors.lime : AppColors.forest),
            const SizedBox(width: 10),
            Expanded(
              child: Text(title,
                  style: jakarta(14,
                      weight: FontWeight.w800,
                      color: forest ? Colors.white : AppColors.ink)),
            ),
          ]),
        ),
      );
}

/// Liste + saisie charges `GET/POST /me/expenses`.
class ProducerExpensesPage extends StatefulWidget {
  const ProducerExpensesPage({super.key});

  @override
  State<ProducerExpensesPage> createState() => _ProducerExpensesPageState();
}

class _ProducerExpensesPageState extends State<ProducerExpensesPage> {
  final items = <Map<String, dynamic>>[].obs;
  final busy = false.obs;
  final error = RxnString();
  final crop = ''.obs;
  final label = TextEditingController();
  final amount = TextEditingController();

  /// Valeur enum API (`main-d'œuvre`, …), pas le libellé affiché.
  final category = 'intrants'.obs;

  ProducerMeService get _svc => Get.isRegistered<ProducerMeService>()
      ? Get.find<ProducerMeService>()
      : Get.put(ProducerMeService(), permanent: true);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    busy.value = true;
    error.value = null;
    try {
      items.assignAll(await _svc.expenses());
    } on ApiException catch (e) {
      error.value = e.userMessage;
    } finally {
      busy.value = false;
    }
  }

  Future<void> _create() async {
    final cropName = crop.value.trim();
    final amt = int.tryParse(amount.text.replaceAll(' ', '')) ?? 0;
    if (cropName.isEmpty) {
      showToast('Choisissez une culture', icon: Symbols.error_rounded);
      return;
    }
    if (label.text.trim().isEmpty || amt <= 0) {
      showToast('Libellé et montant requis', icon: Symbols.error_rounded);
      return;
    }
    busy.value = true;
    try {
      await _svc.createExpense({
        'crop': cropName,
        'category': category.value,
        'label': label.text.trim(),
        'amountFcfa': amt,
        'expenseDate': DateTime.now().toIso8601String().substring(0, 10),
      });
      label.clear();
      amount.clear();
      await _load();
      showToast('Dépense enregistrée', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    } finally {
      busy.value = false;
    }
  }

  Future<void> _cancel(String id) async {
    try {
      await _svc.cancelExpense(id, reason: 'Erreur de saisie');
      await _load();
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    label.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: Get.back,
            icon: const Icon(Symbols.arrow_back_rounded),
          ),
          title: Text('Mes dépenses', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        backgroundColor: AppColors.cream,
        body: Obx(() => ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _formCard(),
                const SizedBox(height: 16),
                if (busy.value && items.isEmpty)
                  const Center(
                      child: CircularProgressIndicator(color: AppColors.forest))
                else if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral))
                else if (items.isEmpty)
                  const EmptyState(
                    title: 'Aucune dépense saisie',
                    subtitle:
                        'Enregistrez vos dépenses (intrants, main-d’œuvre, transport…) pour comprendre votre argent.',
                    icon: Symbols.payments_rounded,
                  )
                else
                  for (final e in items)
                    _line(
                      title: '${e['label'] ?? e['category'] ?? 'Dépense'}',
                      sub:
                          '${e['amountFcfa'] ?? e['amount'] ?? 0} F · ${_expenseCategoryLabel((e['category'] ?? '').toString())} · ${e['crop'] ?? ''}',
                      onCancel: e['id'] != null
                          ? () => _cancel(e['id'].toString())
                          : null,
                    ),
              ],
            )),
      ),
    );
  }

  Widget _formCard() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Nouvelle dépense', style: jakarta(15, weight: FontWeight.w800)),
          const SizedBox(height: 10),
          Obx(() => ProducerCropPicker(
                value: crop.value,
                onChanged: (v) => crop.value = v,
              )),
          const SizedBox(height: 8),
          Obx(() => DropdownButtonFormField<String>(
                value: category.value,
                decoration: producerFieldDecoration('Catégorie'),
                items: [
                  for (final c in _expenseCategories)
                    DropdownMenuItem(value: c.$1, child: Text(c.$2)),
                ],
                onChanged: (v) {
                  if (v != null) category.value = v;
                },
              )),
          const SizedBox(height: 8),
          TextField(
              controller: label,
              decoration: producerFieldDecoration('Libellé')),
          const SizedBox(height: 8),
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: producerFieldDecoration('Montant (FCFA)'),
          ),
          const SizedBox(height: 12),
          SwipeCta(
            label: 'Glissez pour enregistrer',
            icon: Symbols.payments_rounded,
            onConfirm: _create,
          ),
        ]),
      );
}

/// Ventes producteur avec statut de validation.
class ProducerSalesPage extends StatefulWidget {
  const ProducerSalesPage({super.key});

  @override
  State<ProducerSalesPage> createState() => _ProducerSalesPageState();
}

class _ProducerSalesPageState extends State<ProducerSalesPage> {
  final items = <Map<String, dynamic>>[].obs;
  final busy = false.obs;
  final error = RxnString();
  final crop = ''.obs;
  final qty = TextEditingController();
  final pricePerKg = TextEditingController();

  ProducerMeService get _svc => Get.isRegistered<ProducerMeService>()
      ? Get.find<ProducerMeService>()
      : Get.put(ProducerMeService(), permanent: true);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    busy.value = true;
    error.value = null;
    try {
      items.assignAll(await _svc.sales());
    } on ApiException catch (e) {
      error.value = e.userMessage;
    } finally {
      busy.value = false;
    }
  }

  Future<void> _create() async {
    final cropName = crop.value.trim();
    final q = double.tryParse(qty.text.replaceAll(',', '.').trim()) ?? 0;
    final price = int.tryParse(pricePerKg.text.replaceAll(' ', '')) ?? 0;
    if (cropName.isEmpty) {
      showToast('Choisissez une culture', icon: Symbols.error_rounded);
      return;
    }
    if (q < 0.01) {
      showToast('Quantité minimale : 0,01 kg', icon: Symbols.error_rounded);
      return;
    }
    if (price < 1) {
      showToast('Prix au kg requis (FCFA)', icon: Symbols.error_rounded);
      return;
    }
    busy.value = true;
    try {
      // OwnSaleDto : crop, quantityKg, pricePerKgFcfa, saleDate — pas product/qty/unit/amountFcfa.
      await _svc.createSale({
        'crop': cropName,
        'quantityKg': q,
        'pricePerKgFcfa': price,
        'saleDate': DateTime.now().toIso8601String().substring(0, 10),
      });
      qty.clear();
      pricePerKg.clear();
      await _load();
      showToast('Vente envoyée (à valider)',
          icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    } finally {
      busy.value = false;
    }
  }

  Future<void> _cancel(String id) async {
    try {
      await _svc.cancelSale(id, reason: 'Erreur de saisie');
      await _load();
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    qty.dispose();
    pricePerKg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: Get.back,
            icon: const Icon(Symbols.arrow_back_rounded),
          ),
          title: Text('Mes ventes', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        backgroundColor: AppColors.cream,
        body: Obx(() => ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18)),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Nouvelle vente',
                            style: jakarta(15, weight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        Obx(() => ProducerCropPicker(
                              value: crop.value,
                              onChanged: (v) => crop.value = v,
                            )),
                        const SizedBox(height: 8),
                        TextField(
                            controller: qty,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration:
                                producerFieldDecoration('Quantité (kg)')),
                        const SizedBox(height: 8),
                        TextField(
                          controller: pricePerKg,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration:
                              producerFieldDecoration('Prix au kg (FCFA)'),
                        ),
                        const SizedBox(height: 12),
                        SwipeCta(
                          label: 'Glissez pour envoyer',
                          icon: Symbols.shopping_bag_rounded,
                          onConfirm: _create,
                        ),
                      ]),
                ),
                const SizedBox(height: 16),
                if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral))
                else if (items.isEmpty)
                  const EmptyState(
                    title: 'Aucune vente',
                    subtitle:
                        'Déclarez une vente (culture, quantité, prix au kg). Elle partira en validation coopérative.',
                    icon: Symbols.shopping_bag_rounded,
                  )
                else
                  for (final e in items)
                    _line(
                      title: '${e['crop'] ?? e['product'] ?? 'Vente'}',
                      sub: _saleSub(e),
                      onCancel: (e['validationStatus'] == 'a_valider' ||
                                  e['validationStatus'] == 'pending' ||
                                  e['status'] == 'a_valider') &&
                              e['id'] != null
                          ? () => _cancel(e['id'].toString())
                          : null,
                    ),
              ],
            )),
      ),
    );
  }

  String _saleSub(Map<String, dynamic> e) {
    final qtyVal = e['quantityKg'] ?? e['qty'];
    final price = e['pricePerKgFcfa'];
    final total = e['totalFcfa'] ??
        e['amountFcfa'] ??
        e['amount'] ??
        (qtyVal is num && price is num ? (qtyVal * price).round() : null);
    final parts = <String>[
      if (qtyVal != null) '$qtyVal kg',
      if (price != null) '$price F/kg',
      if (total != null) '$total F',
      _statusLabel(e),
    ];
    return parts.join(' · ');
  }

  String _statusLabel(Map<String, dynamic> e) {
    final s = (e['validationStatus'] ?? e['status'] ?? '').toString();
    final reason = e['refusalReason']?.toString();
    if (s.contains('refus')) {
      return 'Refusée${reason == null || reason.isEmpty ? '' : ' · $reason'}';
    }
    if (s.contains('valid')) return 'Validée';
    return 'À valider';
  }
}

class ProducerCreditsPage extends StatefulWidget {
  const ProducerCreditsPage({super.key});

  @override
  State<ProducerCreditsPage> createState() => _ProducerCreditsPageState();
}

class _ProducerCreditsPageState extends State<ProducerCreditsPage> {
  List<Map<String, dynamic>> items = [];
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
      final svc = Get.isRegistered<ProducerMeService>()
          ? Get.find<ProducerMeService>()
          : Get.put(ProducerMeService(), permanent: true);
      items = await svc.credits();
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
        appBar: AppBar(
          title: Text('Mes crédits', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        backgroundColor: AppColors.cream,
        body: loading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.forest))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (error != null)
                    Text(error!, style: jakarta(13, color: AppColors.coral))
                  else if (items.isEmpty)
                    const EmptyState(
                      title: 'Aucun crédit en cours',
                      subtitle:
                          'Quand votre coopérative vous accorde un crédit, le montant restant dû apparaîtra ici.',
                      icon: Symbols.account_balance_wallet_rounded,
                    )
                  else
                    for (final e in items)
                      _line(
                        title:
                            '${e['label'] ?? e['product'] ?? e['crop'] ?? 'Crédit'}',
                        sub:
                            'Reste ${e['remainingFcfa'] ?? e['due'] ?? e['amountFcfa'] ?? 0} F',
                      ),
                ],
              ),
      ),
    );
  }
}

String _expenseCategoryLabel(String value) {
  for (final c in _expenseCategories) {
    if (c.$1 == value) return c.$2;
  }
  return value.isEmpty ? '—' : value;
}

Widget _line({
  required String title,
  required String sub,
  VoidCallback? onCancel,
}) =>
    Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: jakarta(14, weight: FontWeight.w700)),
            Text(sub, style: jakarta(12, color: AppColors.muted)),
          ]),
        ),
        if (onCancel != null)
          TextButton(
            onPressed: onCancel,
            child: Text('Annuler',
                style: jakarta(12,
                    weight: FontWeight.w700, color: AppColors.coral)),
          ),
      ]),
    );
