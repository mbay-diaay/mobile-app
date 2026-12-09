import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import 'animations.dart';
import 'buttons.dart';

/// État vide / hors ligne : une phrase + une action optionnelle.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = Symbols.inbox_rounded,
    this.actionLabel,
    this.onAction,
    this.offline = false,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    return FadeSlideIn(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconTile(
              offline ? Symbols.wifi_off_rounded : icon,
              size: 56,
              radius: 18,
              bg: offline ? AppColors.amberIconBg : AppColors.sage,
              fg: offline ? AppColors.amberIcon : AppColors.forest,
              iconSize: 28,
            ),
            const SizedBox(height: 14),
            Text(title,
                textAlign: TextAlign.center,
                style: jakarta(16, weight: FontWeight.w800)),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(subtitle!,
                  textAlign: TextAlign.center,
                  style: jakarta(13, color: AppColors.muted, height: 1.4)),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              Pressable(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onAction!();
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.forest,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(actionLabel!,
                      style: jakarta(13,
                          weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
