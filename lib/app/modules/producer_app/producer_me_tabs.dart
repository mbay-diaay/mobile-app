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
          Text('Charges, ventes et crédits de votre fiche.',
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
                      child: CircularProgressIndicator(color: AppColors.forest)),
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
                _kpiGrid(summary ?? const {}),
                const SizedBox(height: 14),
                Text('Actions', style: jakarta(16, weight: FontWeight.w800)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: _ActionTile(
                      icon: Symbols.payments_rounded,
                      title: 'Charges',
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
                  icon: Symbols.account_balance_wallet_rounded,
                  title: 'Mes crédits',
                  onTap: () => Get.to(() => const ProducerCreditsPage()),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _ActionTile(
                      icon: Symbols.calendar_month_rounded,
                      title: 'Campagnes',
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

  Widget _kpiGrid(Map<String, dynamic> s) {
    num n(String k) => (s[k] as num?) ?? 0;
    return Column(children: [
      Row(children: [
        _kpi('Charges', '${n('expensesTotal').round()} F'),
        const SizedBox(width: 8),
        _kpi('Ventes validées', '${n('salesValidatedTotal').round()} F'),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        _kpi('Ventes en attente', '${n('salesPendingTotal').round()} F'),
        const SizedBox(width: 8),
        _kpi('Reste dû', '${n('creditsDue').round()} F'),
      ]),
    ]);
  }

  Widget _kpi(String label, String value) => Expanded(
        child: _card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
                size: 22,
                color: forest ? AppColors.lime : AppColors.forest),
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
  final crop = TextEditingController(text: 'Oignon');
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
    final amt = int.tryParse(amount.text.replaceAll(' ', '')) ?? 0;
    if (label.text.trim().isEmpty || amt <= 0) {
      showToast('Libellé et montant requis', icon: Symbols.error_rounded);
      return;
    }
    busy.value = true;
    try {
      await _svc.createExpense({
        'crop': crop.text.trim(),
        'category': category.value,
        'label': label.text.trim(),
        'amountFcfa': amt,
        'expenseDate': DateTime.now().toIso8601String().substring(0, 10),
      });
      label.clear();
      amount.clear();
      await _load();
      showToast('Charge enregistrée', icon: Symbols.check_circle_rounded);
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
    crop.dispose();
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
          title: Text('Mes charges', style: display(20)),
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
                    title: 'Aucune charge saisie',
                    subtitle:
                        'Enregistrez vos dépenses (intrants, main-d’œuvre, transport…) pour suivre votre compte d’exploitation.',
                    icon: Symbols.payments_rounded,
                  )
                else
                  for (final e in items)
                    _line(
                      title: '${e['label'] ?? e['category'] ?? 'Charge'}',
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Nouvelle charge', style: jakarta(15, weight: FontWeight.w800)),
          const SizedBox(height: 10),
          TextField(
              controller: crop,
              decoration: _dec('Culture')),
          const SizedBox(height: 8),
          Obx(() => DropdownButtonFormField<String>(
                value: category.value,
                decoration: _dec('Catégorie'),
                items: [
                  for (final c in _expenseCategories)
                    DropdownMenuItem(value: c.$1, child: Text(c.$2)),
                ],
                onChanged: (v) {
                  if (v != null) category.value = v;
                },
              )),
          const SizedBox(height: 8),
          TextField(controller: label, decoration: _dec('Libellé')),
          const SizedBox(height: 8),
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: _dec('Montant (FCFA)'),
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
  final crop = TextEditingController(text: 'Oignon');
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
    final cropName = crop.text.trim();
    final q = double.tryParse(qty.text.replaceAll(',', '.').trim()) ?? 0;
    final price = int.tryParse(pricePerKg.text.replaceAll(' ', '')) ?? 0;
    if (cropName.isEmpty) {
      showToast('Indiquez la culture', icon: Symbols.error_rounded);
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
    crop.dispose();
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
                        TextField(
                            controller: crop, decoration: _dec('Culture')),
                        const SizedBox(height: 8),
                        TextField(
                            controller: qty,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: _dec('Quantité (kg)')),
                        const SizedBox(height: 8),
                        TextField(
                          controller: pricePerKg,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration: _dec('Prix au kg (FCFA)'),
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
        (qtyVal is num && price is num
            ? (qtyVal * price).round()
            : null);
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
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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

InputDecoration _dec(String label) => InputDecoration(
      labelText: label,
      filled: true,
      fillColor: AppColors.sage,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none),
    );
