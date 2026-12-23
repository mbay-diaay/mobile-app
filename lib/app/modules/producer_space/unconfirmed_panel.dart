import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';

/// Liste des saisies sans compte, avec confirmation ou refus.
class UnconfirmedProducerPanel extends StatelessWidget {
  const UnconfirmedProducerPanel({
    super.key,
    required this.items,
    required this.onConfirm,
    required this.onDecline,
  });

  final List<UnconfirmedProducerItem> items;
  final Future<void> Function() onConfirm;
  final Future<void> Function() onDecline;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: AppColors.amberSoft, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('offline.confirmMineHint'.tr,
              style: jakarta(13,
                  weight: FontWeight.w700, color: AppColors.amberInk)),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _UnconfirmedRow(item: items[i]),
            ],
          ],
          const SizedBox(height: 12),
          Pressable(
            onTap: () => onConfirm(),
            child: Text('offline.confirmMine'.tr,
                style: jakarta(13,
                    weight: FontWeight.w800, color: AppColors.forest)),
          ),
          const SizedBox(height: 8),
          Pressable(
            onTap: () => onDecline(),
            child: Text('offline.confirmNotMine'.tr,
                style: jakarta(13,
                    weight: FontWeight.w700, color: AppColors.amberInk)),
          ),
        ],
      ),
    );
  }
}

class _UnconfirmedRow extends StatelessWidget {
  const _UnconfirmedRow({required this.item});
  final UnconfirmedProducerItem item;

  @override
  Widget build(BuildContext context) {
    final type = 'offline.type.${item.typeKey}'.tr;
    final related = item.related.trim();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
          color: AppColors.cream, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(type,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: jakarta(11,
                  weight: FontWeight.w800, color: AppColors.forest)),
          const SizedBox(height: 2),
          Text(item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  jakarta(13, weight: FontWeight.w700, color: AppColors.ink)),
          if (item.amountLabel.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(item.amountLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: jakarta(12,
                    weight: FontWeight.w700, color: AppColors.inkSoft)),
          ],
          const SizedBox(height: 2),
          Text(
              related.isEmpty ? item.dateLabel : '${item.dateLabel} · $related',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: jakarta(11, color: AppColors.muted)),
        ],
      ),
    );
  }
}

/// Branche le panneau sur la session producteur.
/// [compact] : accueil, sans le détail (le détail reste sur Sync).
class UnconfirmedProducerBanner extends StatelessWidget {
  const UnconfirmedProducerBanner({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<SessionService>()) return const SizedBox.shrink();
    final session = Get.find<SessionService>();
    return Obx(() {
      if (session.appRole.value != AppRole.producer) {
        return const SizedBox.shrink();
      }
      if (session.showDeclinedUnconfirmed) {
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: AppColors.amberSoft,
              borderRadius: BorderRadius.circular(20)),
          child: Text('offline.confirmDeclined'.tr,
              style: jakarta(13,
                  weight: FontWeight.w700, color: AppColors.amberInk)),
        );
      }
      if (!session.showUnconfirmedBanner || session.unconfirmedItems.isEmpty) {
        return const SizedBox.shrink();
      }
      if (compact) {
        return UnconfirmedProducerPanel(
          items: const [],
          onConfirm: session.confirmUnattributedProducerData,
          onDecline: session.declineUnattributedProducerData,
        );
      }
      return UnconfirmedProducerPanel(
        items: session.unconfirmedItems.toList(),
        onConfirm: session.confirmUnattributedProducerData,
        onDecline: session.declineUnattributedProducerData,
      );
    });
  }
}
