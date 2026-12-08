import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../services/api_client.dart';
import '../../services/technician_api_service.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';

TechnicianApiService get _tech => Get.isRegistered<TechnicianApiService>()
    ? Get.find<TechnicianApiService>()
    : Get.put(TechnicianApiService(), permanent: true);

/// Prix du marché — `GET/POST /commercial/prices`.
class TechPricesPage extends StatefulWidget {
  const TechPricesPage({super.key});

  @override
  State<TechPricesPage> createState() => _TechPricesPageState();
}

class _TechPricesPageState extends State<TechPricesPage> {
  final items = <Map<String, dynamic>>[].obs;
  final error = RxnString();
  final product = TextEditingController(text: 'Oignon');
  final market = TextEditingController(text: 'Thiaroye');
  final price = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    error.value = null;
    try {
      items.assignAll(await _tech.latestPrices());
      if (items.isEmpty) items.assignAll(await _tech.prices());
    } on ApiException catch (e) {
      error.value = e.userMessage;
    }
  }

  Future<void> _create() async {
    final p = int.tryParse(price.text.replaceAll(' ', '')) ?? 0;
    if (product.text.trim().isEmpty || market.text.trim().isEmpty || p <= 0) {
      showToast('Produit, marché et prix requis', icon: Symbols.error_rounded);
      return;
    }
    try {
      await _tech.createPrice({
        'product': product.text.trim(),
        'market': market.text.trim(),
        'unit': 'kg',
        'priceFcfa': p,
        'observedAt': DateTime.now().toIso8601String().substring(0, 10),
      });
      price.clear();
      await _load();
      showToast('Prix enregistré', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    product.dispose();
    market.dispose();
    price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Prix du marché', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: Obx(() => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18)),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Relevé terrain',
                            style: jakarta(15, weight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        TextField(
                            controller: product, decoration: _dec('Produit')),
                        const SizedBox(height: 8),
                        TextField(
                            controller: market, decoration: _dec('Marché')),
                        const SizedBox(height: 8),
                        TextField(
                          controller: price,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration: _dec('Prix (FCFA / kg)'),
                        ),
                        const SizedBox(height: 12),
                        SwipeCta(
                          label: 'Glissez pour enregistrer',
                          icon: Symbols.sell_rounded,
                          onConfirm: _create,
                        ),
                      ]),
                ),
                const SizedBox(height: 16),
                if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral))
                else if (items.isEmpty)
                  Text('Aucun prix relevé.',
                      style: jakarta(13, color: AppColors.muted))
                else
                  for (final e in items)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16)),
                      child: Text(
                        '${e['product'] ?? '?'} · ${e['market'] ?? ''} · ${e['priceFcfa'] ?? e['price'] ?? 0} F',
                        style: jakarta(13, weight: FontWeight.w700),
                      ),
                    ),
              ],
            )),
      ),
    );
  }
}

/// Opérations agronomiques + à venir.
class TechOperationsPage extends StatefulWidget {
  const TechOperationsPage({super.key});

  @override
  State<TechOperationsPage> createState() => _TechOperationsPageState();
}

class _TechOperationsPageState extends State<TechOperationsPage> {
  final upcoming = <Map<String, dynamic>>[].obs;
  final ops = <Map<String, dynamic>>[].obs;
  final error = RxnString();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    error.value = null;
    try {
      upcoming.assignAll(await _tech.upcoming());
      ops.assignAll(await _tech.operations());
    } on ApiException catch (e) {
      error.value = e.userMessage;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Opérations culture', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: Obx(() => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral)),
                Text('À venir / en retard',
                    style: jakarta(16, weight: FontWeight.w800)),
                const SizedBox(height: 8),
                if (upcoming.isEmpty)
                  Text('Rien à signaler.',
                      style: jakarta(12, color: AppColors.muted))
                else
                  for (final e in upcoming.take(20))
                    _row(
                        '${e['kind'] ?? e['step'] ?? 'Opération'} · ${e['producerName'] ?? e['planId'] ?? ''}'),
                const SizedBox(height: 18),
                Text('Récentes', style: jakarta(16, weight: FontWeight.w800)),
                const SizedBox(height: 8),
                if (ops.isEmpty)
                  Text('Aucune opération enregistrée.',
                      style: jakarta(12, color: AppColors.muted))
                else
                  for (final e in ops.take(30))
                    _row(
                        '${e['kind'] ?? '?'} · ${e['doneAt'] ?? ''} · ${e['id'] ?? ''}'),
              ],
            )),
      ),
    );
  }

  Widget _row(String t) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Text(t, style: jakarta(13, weight: FontWeight.w600)),
      );
}

/// Dossiers de recensement.
class TechDossiersPage extends StatefulWidget {
  const TechDossiersPage({super.key});

  @override
  State<TechDossiersPage> createState() => _TechDossiersPageState();
}

class _TechDossiersPageState extends State<TechDossiersPage> {
  final items = <Map<String, dynamic>>[].obs;
  final error = RxnString();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    error.value = null;
    try {
      items.assignAll(await _tech.dossiers());
    } on ApiException catch (e) {
      error.value = e.userMessage;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Dossiers', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: Obx(() => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Création via « Nouveau producteur » reste locale tant que le brouillon dossier API n’est pas lié au formulaire complet.',
                  style: jakarta(12, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral))
                else if (items.isEmpty)
                  Text('Aucun dossier.',
                      style: jakarta(13, color: AppColors.muted))
                else
                  for (final e in items)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16)),
                      child: Text(
                        '${e['id'] ?? '?'} · ${e['status'] ?? 'brouillon'}',
                        style: jakarta(13, weight: FontWeight.w700),
                      ),
                    ),
              ],
            )),
      ),
    );
  }
}

InputDecoration _dec(String label) => InputDecoration(
      labelText: label,
      filled: true,
      fillColor: AppColors.sage,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none),
    );
