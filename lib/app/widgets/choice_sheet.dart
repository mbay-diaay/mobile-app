import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../core/app_theme.dart';
import 'animations.dart';
import 'buttons.dart';

/// Entrée d’une feuille de choix (coopérative, GIE…).
class ChoiceItem {
  const ChoiceItem(
      {required this.id, required this.label, this.subtitle, this.leading});
  final String id;
  final String label;
  final String? subtitle;

  /// Vignette à gauche (logo, initiales…).
  final Widget? leading;
}

/// Feuille pleine largeur pour remplacer les dropdowns serrés.
Future<String?> showChoiceSheet({
  required String title,
  required List<ChoiceItem> items,
  String? selectedId,
  String? emptyHint,
}) {
  return Get.bottomSheet<String>(
    _ChoiceSheet(
      title: title,
      items: items,
      selectedId: selectedId,
      emptyHint: emptyHint,
    ),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
  );
}

class _ChoiceSheet extends StatelessWidget {
  const _ChoiceSheet({
    required this.title,
    required this.items,
    this.selectedId,
    this.emptyHint,
  });

  final String title;
  final List<ChoiceItem> items;
  final String? selectedId;
  final String? emptyHint;

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * .72;
    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: const BoxDecoration(
        color: AppColors.cream,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.handle,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 16, 8),
              child: Row(children: [
                Expanded(
                  child:
                      Text(title, style: jakarta(18, weight: FontWeight.w800)),
                ),
                IconButton(
                  onPressed: Get.back,
                  icon: const Icon(Symbols.close_rounded),
                  color: AppColors.muted,
                ),
              ]),
            ),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                child: Text(
                  emptyHint ?? 'Aucune option disponible.',
                  style: jakarta(14, color: AppColors.muted),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final it = items[i];
                    final selected = it.id == selectedId;
                    return Pressable(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Get.back(result: it.id);
                      },
                      child: AnimatedContainer(
                        duration: Motion.fast,
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: selected ? AppColors.forest : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: selected ? AppColors.forest : AppColors.sage,
                            width: 1.5,
                          ),
                        ),
                        child: Row(children: [
                          if (it.leading != null) ...[
                            it.leading!,
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(it.label,
                                    style: jakarta(15,
                                        weight: FontWeight.w700,
                                        color: selected
                                            ? Colors.white
                                            : AppColors.ink)),
                                if (it.subtitle != null) ...[
                                  const SizedBox(height: 2),
                                  Text(it.subtitle!,
                                      style: jakarta(12,
                                          color: selected
                                              ? AppColors.white(.7)
                                              : AppColors.muted)),
                                ],
                              ],
                            ),
                          ),
                          if (selected)
                            const Sym(Symbols.check_circle_rounded,
                                color: AppColors.lime, size: 22),
                        ]),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Champ « sélecteur » qui ouvre [showChoiceSheet] (pleine largeur).
class ChoiceField extends StatelessWidget {
  const ChoiceField({
    super.key,
    required this.label,
    required this.placeholder,
    required this.valueLabel,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final String placeholder;
  final String? valueLabel;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final has = valueLabel != null && valueLabel!.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label,
            style: jakarta(11,
                weight: FontWeight.w700,
                tracking: .06,
                color: AppColors.muted)),
        const SizedBox(height: 10),
        Pressable(
          onTap: enabled ? onTap : null,
          child: AnimatedOpacity(
            duration: Motion.fast,
            opacity: enabled ? 1 : .5,
            child: Container(
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.forest, width: 2),
              ),
              child: Row(children: [
                const Sym(Symbols.apartment_rounded,
                    size: 22, color: AppColors.forest),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    has ? valueLabel! : placeholder,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: jakarta(15,
                        weight: FontWeight.w700,
                        color: has ? AppColors.ink : AppColors.muted),
                  ),
                ),
                const Sym(Symbols.expand_more_rounded,
                    size: 22, color: AppColors.muted),
              ]),
            ),
          ),
        ),
      ],
    );
  }
}
