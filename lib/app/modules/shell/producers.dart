import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../services/network_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/layout.dart';
import '../../widgets/local_paging.dart';
import 'shell.dart';

/// 09 · Recherche producteur
///
/// Pagination **UI locale** (fenêtre + scroll infini) pour 2–3 k fiches sans jank.
/// L’annuaire reste en mémoire (`SessionService`) ; `paging.loadMoreRemote` est le
/// point d’extension pour un vrai paging serveur (voir `ProducerRepository.fetchPage`).
class ProducersController extends GetxController {
  final session = Get.find<SessionService>();
  final query = ''.obs;
  final searchCtrl = TextEditingController();

  /// Vue des fiches archivées (restaurables) au lieu des fiches actives.
  final showArchived = false.obs;

  /// Fenêtre locale + garde-fou fin de page (`remoteHasMore`, pas de loader infini).
  final paging = LocalPaging(pageSize: 40, animCap: 12);

  Worker? _pagingReset;

  /// Total affiché = annuaire réel (API / seed), hors archivées.
  int get total => session.activeProducers.length;

  @override
  void onInit() {
    super.onInit();
    // Recherche / filtre archivées → repartir du haut de liste.
    _pagingReset = everAll([query, showArchived], (_) => paging.reset());
  }

  @override
  void onClose() {
    _pagingReset?.dispose();
    searchCtrl.dispose();
    super.onClose();
  }

  void clearQuery() {
    searchCtrl.clear();
    query.value = '';
  }

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll(RegExp(r'[éèêë]'), 'e')
      .replaceAll(RegExp(r'[àâä]'), 'a')
      .replaceAll(RegExp(r'[ôö]'), 'o')
      .replaceAll(RegExp(r'[ùûü]'), 'u')
      .replaceAll(RegExp(r'[îï]'), 'i')
      .replaceAll('ç', 'c');

  /// Résultats filtrés (recherche + actives/archivées) — liste complète en mémoire.
  List<Producer> get results {
    final raw = query.value.trim();
    final q = _norm(raw);
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    final all = showArchived.value
        ? session.archivedProducers
        : session.activeProducers;
    if (q.isEmpty && digits.isEmpty) return all;
    return all.where((p) {
      final name = _norm(p.name);
      final village = _norm(p.village);
      final code = _norm(p.code);
      final phone = p.phone.replaceAll(RegExp(r'\D'), '');
      final hitText = q.isNotEmpty &&
          (name.contains(q) || village.contains(q) || code.contains(q));
      final hitPhone = digits.isNotEmpty && phone.contains(digits);
      return hitText || hitPhone;
    }).toList();
  }

  Future<void> loadMore() => paging.loadMore(results.length);
}

class ProducersTab extends GetView<ProducersController> {
  const ProducersTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    final bottom = ShellView.bottomInset(context);
    return Stack(children: [
      Column(children: [
        DarkHeader(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('producers.title'.tr, style: display(26, color: Colors.white)),
            const SizedBox(height: 12),
            Container(
              height: 50,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(18)),
              child: Row(children: [
                const Sym(Symbols.search_rounded, color: AppColors.forest),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: controller.searchCtrl,
                    onChanged: (v) => controller.query.value = v,
                    style: jakarta(14, weight: FontWeight.w600),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      isCollapsed: true,
                      hintText: 'producers.search'.tr,
                      hintStyle: jakarta(14, color: AppColors.muted),
                    ),
                  ),
                ),
                Obx(() => controller.query.value.isEmpty
                    ? const SizedBox.shrink()
                    : GestureDetector(
                        onTap: controller.clearQuery,
                        child: const Sym(Symbols.close_rounded,
                            size: 20, color: AppColors.muted),
                      )),
              ]),
            ),
            const SizedBox(height: 12),
            Obx(() {
              final filtered = controller.results;
              final shown = controller.paging.visibleOf(filtered).length;
              if (controller.showArchived.value) {
                return Text('producers.archived'.tr,
                    style: jakarta(11,
                        weight: FontWeight.w600, color: AppColors.white(.65)));
              }
              final countLabel = filtered.length > controller.paging.pageSize
                  ? 'producers.countPaged'.trParams({
                      'shown': '$shown',
                      'count': '${filtered.length}',
                      'scoop': s.scoop,
                    })
                  : 'producers.count'.trParams({
                      'count': '${filtered.length}',
                      'scoop': s.scoop,
                    });
              return Text(
                countLabel,
                style: jakarta(11,
                    weight: FontWeight.w600, color: AppColors.white(.65)),
              );
            }),
            Obx(() {
              final fix = s.toFix.length;
              final n = s.archivedProducers.length;
              final on = controller.showArchived.value;
              if (fix == 0 && n == 0 && !on) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  if (fix > 0)
                    Chip2(
                        label: 'producers.fix'.trParams({'count': '$fix'}),
                        icon: Symbols.error_rounded,
                        onTap: () => Get.toNamed(Routes.sync)),
                  if (n > 0 || on)
                    Chip2(
                      label: on
                          ? 'producers.backList'.tr
                          : 'producers.archivedChip'.trParams({'count': '$n'}),
                      icon: on
                          ? Symbols.arrow_back_rounded
                          : Symbols.inventory_2_rounded,
                      bg: on ? AppColors.lime : AppColors.white(.12),
                      fg: on ? AppColors.forest : Colors.white,
                      onTap: () => controller.showArchived.toggle(),
                    ),
                ]),
              );
            }),
          ]),
        ),
        Expanded(
          child: Obx(() {
            final filtered = controller.results;
            if (filtered.isEmpty) {
              final offline = !Get.find<NetworkService>().online.value;
              final archived = controller.showArchived.value;
              return EmptyState(
                offline: offline && !archived,
                icon: Symbols.person_search_rounded,
                title: archived
                    ? 'producers.noneArchived'.tr
                    : (offline
                        ? 'Annuaire indisponible hors ligne'
                        : 'producers.empty'.tr),
                subtitle: archived
                    ? 'producers.noneArchivedHint'.tr
                    : (offline
                        ? 'Réessayez le réseau pour rafraîchir le cache local.'
                        : 'producers.emptyHint'.tr),
                actionLabel: offline && !archived
                    ? 'Réessayer le réseau'
                    : (archived ? null : 'Nouveau producteur'),
                onAction: offline && !archived
                    ? () {
                        final net = Get.find<NetworkService>();
                        if (!net.online.value) net.toggle();
                        showToast(
                          net.online.value
                              ? 'offline.toastOn'.tr
                              : 'Hors ligne (simulation active)',
                          icon: net.online.value
                              ? Symbols.wifi_rounded
                              : Symbols.wifi_off_rounded,
                        );
                        Get.find<SessionService>().refreshProducers();
                      }
                    : () => Get.toNamed(Routes.newProducer),
              );
            }
            // Toucher visibleCount / loadingMore / remoteHasMore pour Obx.
            final paging = controller.paging;
            final visible = paging.visibleOf(filtered);
            final hasMore = paging.hasMore(filtered.length);
            final footer = hasMore || paging.loadingMore.value;
            return ListView.separated(
              key: ValueKey(
                  '${controller.query.value}|${controller.showArchived.value}'),
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 12, 16, bottom + 70),
              itemCount: visible.length + (footer ? 1 : 0),
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                if (i >= visible.length) {
                  return PagedListFooter(
                    hasMore: hasMore,
                    loading: paging.loadingMore.value,
                    onLoadMore: controller.loadMore,
                  );
                }
                final row = ProducerRow(p: visible[i]);
                // Animations d’entrée plafonnées : au-delà, rendu immédiat (perf).
                if (i >= paging.animCap) return row;
                return FadeSlideIn(
                  delay: Motion.stagger(i, step: 45, base: 120),
                  offset: const Offset(40, 0),
                  child: row,
                );
              },
            );
          }),
        ),
      ]),
      Positioned(
        right: 20,
        bottom: bottom,
        child: FadeSlideIn(
          delay: const Duration(milliseconds: 500),
          scale: 0,
          offset: Offset.zero,
          curve: Curves.elasticOut,
          duration: const Duration(milliseconds: 1000),
          child: Pressable(
            onTap: () => Get.toNamed(Routes.newProducer),
            child: Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: AppColors.lime,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                      color: AppColors.forest.withValues(alpha: .35),
                      blurRadius: 24,
                      offset: const Offset(0, 10))
                ],
              ),
              child: const Icon(Symbols.person_add_rounded,
                  size: 28, color: AppColors.forest),
            ),
          ),
        ),
      ),
    ]);
  }
}

class ProducerRow extends StatelessWidget {
  const ProducerRow({super.key, required this.p, this.trailing});
  final Producer p;

  /// Information affichée avant le chevron (heure d'enregistrement…).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Pressable(
        scale: .97,
        onTap: () => Get.toNamed(Routes.producer, arguments: p),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(24)),
          child: Row(children: [
            Hero(
              tag: 'avatar-${p.code}',
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                    color: p.tint, borderRadius: BorderRadius.circular(16)),
                alignment: Alignment.center,
                child: Text(p.initials,
                    style: jakarta(15,
                        weight: FontWeight.w800, color: AppColors.forest)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name,
                        style: jakarta(15,
                            weight: FontWeight.w800, tracking: -.01)),
                    const SizedBox(height: 2),
                    Text(p.subtitle,
                        style: jakarta(12.5, color: AppColors.muted)),
                  ]),
            ),
            if (p.archived)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Chip2(
                    label: 'producers.chipArchived'.tr,
                    icon: Symbols.inventory_2_rounded,
                    bg: AppColors.sand,
                    fg: AppColors.muted,
                    size: 10,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3)),
              )
            else if (p.isNew)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Chip2(
                    label: 'producers.chipNew'.tr,
                    bg: AppColors.lime,
                    fg: AppColors.forest,
                    size: 10,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3)),
              ),
            if (trailing != null)
              Padding(
                  padding: const EdgeInsets.only(right: 4), child: trailing),
            const Sym(Symbols.chevron_right_rounded,
                size: 24, color: AppColors.faint),
          ]),
        ),
      );
}
