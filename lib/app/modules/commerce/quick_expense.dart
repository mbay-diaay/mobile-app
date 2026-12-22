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

/// Saisie rapide d’une charge (PRD §3.8) — listes intrants / main-d’œuvre / autres.
class QuickExpenseController extends GetxController {
  final producers = Get.find<SessionService>().activeProducers;
  final producer = Rxn<Producer>();
  final category = 'Intrants'.obs;
  final detail = ''.obs;
  final amount = TextEditingController();
  final note = TextEditingController();
  final shake = 0.obs;

  static const categories = [
    'Intrants',
    'Main-d’œuvre',
    'Transport',
    'Irrigation',
    'Location matériel',
    'Autre',
  ];

  List<String> get detailOptions => switch (category.value) {
        'Intrants' => CommerceCatalog.inputs,
        'Main-d’œuvre' => CommerceCatalog.labor,
        'Autre' => CommerceCatalog.otherExpenseDetails,
        _ => const <String>[],
      };

  bool get needsDetail => detailOptions.isNotEmpty;

  @override
  void onInit() {
    super.onInit();
    final arg = Get.arguments;
    if (arg is Producer) {
      producer.value = producers.where((p) => p.code == arg.code).firstOrNull;
    }
    ever(category, (_) {
      detail.value = detailOptions.isNotEmpty ? detailOptions.first : '';
    });
    if (detailOptions.isNotEmpty) detail.value = detailOptions.first;
  }

  Producer? get selectedProducer {
    final p = producer.value;
    if (p == null) return null;
    return producers.where((x) => x.code == p.code).firstOrNull;
  }

  String? get selectedDetail =>
      detailOptions.contains(detail.value) ? detail.value : null;

  bool get valid {
    if (producer.value == null) return false;
    if ((double.tryParse(
                amount.text.replaceAll(',', '.').replaceAll(' ', '')) ??
            0) <=
        0) {
      return false;
    }
    if (needsDetail && detail.value.trim().isEmpty) return false;
    if (detail.value == 'Autre (préciser)' && note.text.trim().isEmpty) {
      return false;
    }
    return true;
  }

  Future<void> save({bool addAnother = false}) async {
    if (!valid) {
      shake.value++;
      return;
    }
    final p = producer.value!;
    final amt =
        double.tryParse(amount.text.replaceAll(',', '.').replaceAll(' ', '')) ??
            0;
    final detailLabel = detail.value.isEmpty
        ? category.value
        : (detail.value == 'Autre (préciser)'
            ? note.text.trim()
            : detail.value);
    final label =
        'Charge · ${p.name} · ${category.value} · $detailLabel · ${amount.text} FCFA';
    final confirmed = await Get.find<SessionService>().recordCommerce(
      CommerceEntry(
        kind: 'expense',
        label: label,
        producerName: p.name,
        producerCode: p.code,
        amount: amt,
        category: '${category.value} · $detailLabel',
        at: DateTime.now(),
      ),
      icon: Symbols.payments_rounded,
    );
    if (addAnother) {
      amount.clear();
      note.clear();
      producer.refresh();
      showToast('Charge enregistrée. Continuez la saisie',
          icon: Symbols.check_circle_rounded);
      return;
    }
    Get.offNamed(Routes.success, arguments: {
      'title': 'Charge enregistrée',
      'sub': confirmed
          ? '$label\nÉcriture non modifiable : correction par contre-écriture seulement.'
          : '$label\n${'offline.commerceWait'.tr}\nÉcriture non modifiable : correction par contre-écriture seulement.',
      'cta': "Retour à l'accueil",
    });
  }

  @override
  void onClose() {
    amount.dispose();
    note.dispose();
    super.onClose();
  }
}

class QuickExpenseView extends GetView<QuickExpenseController> {
  const QuickExpenseView({super.key});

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
                    Expanded(
                        child: Text('Nouvelle charge', style: display(22))),
                  ]),
                ),
                const SizedBox(height: 8),
                FadeSlideIn(
                  delay: Motion.stagger(1),
                  child: Text(
                      'Choisissez la catégorie, précisez (intrant / main-d’œuvre / autre), puis le montant. « Enregistrer et ajouter » évite de revenir en arrière.',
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
                const SizedBox(height: 12),
                FadeSlideIn(
                  delay: Motion.stagger(3),
                  child: Obx(() => Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final cat in QuickExpenseController.categories)
                            Chip2(
                              label: cat,
                              bg: c.category.value == cat
                                  ? AppColors.lime
                                  : Colors.white,
                              fg: AppColors.forest,
                              onTap: () => c.category.value = cat,
                            ),
                        ],
                      )),
                ),
                Obx(() {
                  if (!c.needsDetail) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: FadeSlideIn(
                      delay: Motion.stagger(4),
                      child: DropdownButtonFormField<String>(
                        value: c.selectedDetail,
                        decoration: _dec(c.category.value == 'Autre'
                            ? 'Précisez *'
                            : 'Détail ${c.category.value.toLowerCase()} *'),
                        items: [
                          for (final d in c.detailOptions)
                            DropdownMenuItem(value: d, child: Text(d)),
                        ],
                        onChanged: (d) {
                          if (d != null) c.detail.value = d;
                        },
                      ),
                    ),
                  );
                }),
                Obx(() {
                  final showNote = c.category.value == 'Autre' ||
                      c.detail.value == 'Autre (préciser)' ||
                      c.detail.value.startsWith('Autre');
                  if (!showNote) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: TextField(
                      controller: c.note,
                      onChanged: (_) => c.producer.refresh(),
                      textCapitalization: TextCapitalization.sentences,
                      decoration: _dec('Précisez (carburant, restau…) *'),
                    ),
                  );
                }),
                const SizedBox(height: 12),
                FadeSlideIn(
                  delay: Motion.stagger(5),
                  child: Shake(
                    trigger: c.shake.value,
                    child: TextField(
                      controller: c.amount,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9., ]')),
                      ],
                      onChanged: (_) => c.producer.refresh(),
                      decoration: _dec('Montant (FCFA) *'),
                    ),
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
                      icon: Symbols.payments_rounded,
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
