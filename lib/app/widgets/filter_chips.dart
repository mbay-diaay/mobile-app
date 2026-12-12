import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../core/app_theme.dart';
import 'animations.dart';

/// Filtres en pastilles défilantes : un libellé et son nombre dans une bulle.
/// Sur fond vert ([onDark]), la pastille choisie passe en citron.
class FilterChips extends StatelessWidget {
  const FilterChips({
    super.key,
    required this.items,
    required this.index,
    required this.onChanged,
    this.onDark = false,
  });

  /// Libellé et nombre (null : pas de bulle).
  final List<(String, int?)> items;
  final int index;
  final ValueChanged<int> onChanged;
  final bool onDark;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final on = i == index;
            final (label, count) = items[i];
            final background = on
                ? (onDark ? AppColors.lime : AppColors.forest)
                : (onDark ? AppColors.white(.1) : Colors.white);
            final text = on
                ? (onDark ? AppColors.forest : Colors.white)
                : (onDark ? Colors.white : AppColors.ink);
            final bubble = on
                ? (onDark ? AppColors.forest : AppColors.lime)
                : (onDark ? AppColors.white(.14) : AppColors.sage);
            final bubbleText = on
                ? (onDark ? AppColors.lime : AppColors.forest)
                : (onDark ? Colors.white : AppColors.forest);
            return Pressable(
              onTap: () {
                HapticFeedback.selectionClick();
                onChanged(i);
              },
              child: AnimatedContainer(
                duration: Motion.fast,
                padding: EdgeInsets.fromLTRB(14, 0, count == null ? 14 : 6, 0),
                decoration: BoxDecoration(
                    color: background, borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(label,
                      style: jakarta(13, weight: FontWeight.w800, color: text)),
                  if (count != null) ...[
                    const SizedBox(width: 6),
                    AnimatedContainer(
                      duration: Motion.fast,
                      constraints: const BoxConstraints(minWidth: 26),
                      height: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          color: bubble,
                          borderRadius: BorderRadius.circular(99)),
                      child: Text('$count',
                          style: jakarta(11.5,
                              weight: FontWeight.w800, color: bubbleText)),
                    ),
                  ],
                ]),
              ),
            );
          },
        ),
      );
}
