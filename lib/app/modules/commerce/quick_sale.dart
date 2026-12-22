import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/commerce_catalog.dart';
import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';

/// Saisie rapide d’une **vente** uniquement (PRD §3.8).
/// Autoconsommation / transformation / perte → onglet Production.
class QuickSaleController extends GetxController {
  final producers = Get.find<SessionService>().activeProducers;
  final producer = Rxn<Producer>();
  final product = TextEditingController();
  final qty = TextEditingController();
  final price = TextEditingController();
  final seller = TextEditingController();
  final unit = CommerceCatalog.saleUnits.first.obs;
  final shake = 0.obs;

  @override
  void onInit() {
    super.onInit();
    final arg = Get.arguments;
    if (arg is Producer) {
      // Même code, instance potentiellement différente → éviter crash Dropdown.
      producer.value = producers.where((p) => p.code == arg.code).firstOrNull;
    }
  }

  Producer? get selectedProducer {
    final p = producer.value;
    if (p == null) return null;
    return producers.where((x) => x.code == p.code).firstOrNull;
  }

  bool get valid =>
      producer.value != null &&
      product.text.trim().isNotEmpty &&
      (double.tryParse(qty.text.replaceAll(',', '.')) ?? 0) > 0;

  Future<void> save({bool addAnother = false}) async {
    if (!valid) {
      shake.value++;
      return;
    }
    final p = producer.value!;
    final q = double.tryParse(qty.text.replaceAll(',', '.')) ?? 0;
    final amount =
        double.tryParse(price.text.replaceAll(',', '.').replaceAll(' ', '')) ??
            0;
    final sellerName = seller.text.trim();
    final label =
        'Vente · ${p.name} · ${product.text.trim()} · ${qty.text} ${unit.value}'
        '${sellerName.isEmpty ? '' : ' · vendeur $sellerName'}';
    final confirmed = await Get.find<SessionService>().recordCommerce(
      CommerceEntry(
        kind: 'sale',
        label: label,
        producerName: p.name,
        producerCode: p.code,
        amount: amount > 0 ? amount * q : amount,
        qty: q,
        unit: unit.value,
        category: 'Vente',
        at: DateTime.now(),
      ),
      icon: Symbols.shopping_bag_rounded,
    );
    if (addAnother) {
      product.clear();
      qty.clear();
      price.clear();
      seller.clear();
      producer.refresh();
      showToast('Vente enregistrée. Saisissez la suivante',
          icon: Symbols.check_circle_rounded);
      return;
    }
    Get.offNamed(Routes.success, arguments: {
      'title': 'Vente enregistrée',
      'sub': confirmed
          ? '$label\nÉcriture non modifiable : une contre-écriture corrigera si besoin.'
          : '$label\n${'offline.commerceWait'.tr}\nÉcriture non modifiable : une contre-écriture corrigera si besoin.',
      'cta': "Retour à l'accueil",
    });
  }

  @override
  void onClose() {
    product.dispose();
    qty.dispose();
    price.dispose();
    seller.dispose();
    super.onClose();
  }
}

class QuickSaleView extends GetView<QuickSaleController> {
  const QuickSaleView({super.key});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        body: SafeArea(
          child: FillScroll(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FadeSlideIn(
                  child: Row(children: [
                    SquareIconButton(onTap: Get.back),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Nouvelle vente', style: display(22))),
                  ]),
                ),
                const SizedBox(height: 8),
                FadeSlideIn(
                  delay: Motion.stagger(1),
                  child: Text(
                      'Vente uniquement. Autoconsommation, transformation et pertes : onglet Production.',
                      style: jakarta(12, color: AppColors.muted)),
                ),
                const SizedBox(height: 14),
                FadeSlideIn(
                  delay: Motion.stagger(2),
                  child: Obx(() => DropdownButtonFormField<Producer>(
                        value: c.selectedProducer,
                        decoration: _dec('Producteur *'),
                        items: [
                          for (final p in c.producers)
                            DropdownMenuItem(value: p, child: Text(p.name)),
                        ],
                        onChanged: (p) => c.producer.value = p,
                      )),
                ),
                const SizedBox(height: 10),
                FadeSlideIn(
                  delay: Motion.stagger(3),
                  child: Shake(
                    trigger: c.shake.value,
                    child: TextField(
                      controller: c.product,
                      onChanged: (_) => c.producer.refresh(),
                      decoration: _dec('Produit / culture *'),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                FadeSlideIn(
                  delay: Motion.stagger(4),
                  child: Row(children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: c.qty,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        onChanged: (_) => c.producer.refresh(),
                        decoration: _dec('Quantité *'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Obx(() => DropdownButtonFormField<String>(
                            value: c.unit.value,
                            decoration: _dec('Unité'),
                            items: [
                              for (final u in CommerceCatalog.saleUnits)
                                DropdownMenuItem(value: u, child: Text(u)),
                            ],
                            onChanged: (u) {
                              if (u != null) c.unit.value = u;
                            },
                          )),
                    ),
                  ]),
                ),
                const SizedBox(height: 10),
                FadeSlideIn(
                  delay: Motion.stagger(5),
                  child: TextField(
                    controller: c.price,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: _dec('Prix unitaire (FCFA)'),
                  ),
                ),
                const SizedBox(height: 10),
                FadeSlideIn(
                  delay: Motion.stagger(6),
                  child: TextField(
                    controller: c.seller,
                    textCapitalization: TextCapitalization.words,
                    decoration: _dec('Vendeur (facultatif)'),
                  ),
                ),
                const Spacer(),
                const SizedBox(height: 12),
                Obx(() => OutlinedButton(
                      onPressed:
                          c.valid ? () => c.save(addAnother: true) : null,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.forest,
                        side: const BorderSide(color: AppColors.forest),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      child: Text('Enregistrer et ajouter une autre',
                          style: jakarta(13, weight: FontWeight.w700)),
                    )),
                const SizedBox(height: 10),
                Obx(() => SwipeCta(
                      label: 'Glissez pour enregistrer',
                      icon: Symbols.shopping_bag_rounded,
                      onConfirm: c.valid ? () => c.save() : null,
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none),
      );
}
