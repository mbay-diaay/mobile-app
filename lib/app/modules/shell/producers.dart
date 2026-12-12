import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../services/tenant_service.dart';
import '../../services/api_client.dart';
import '../../services/producer_repository.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import 'shell.dart';

/// 09 · Recherche producteur
class ProducersController extends GetxController {
  final session = Get.find<SessionService>();
  final query = ''.obs;

  /// Vue des fiches archivées (restaurables) au lieu des fiches actives.
  final showArchived = false.obs;

  final repo = Get.find<ProducerRepository>();

  /// Résultats de la recherche côté serveur pour [query] (fiches pas encore chargées).
  final serverResults = <Producer>[].obs;
  final searching = false.obs;
  final searchError = RxnString();

  @override
  void onInit() {
    super.onInit();
    // Attente de frappe : on interroge le serveur 400 ms après la dernière lettre.
    debounce(query, (_) => _searchServer(),
        time: const Duration(milliseconds: 400));
  }

  Future<void> _searchServer() async {
    final q = query.value.trim();
    if (q.length < 2 || showArchived.value) {
      serverResults.clear();
      searchError.value = null;
      return;
    }
    searching.value = true;
    try {
      final found = await repo.search(q);
      if (q != query.value.trim()) return; // saisie changée entre-temps
      serverResults.assignAll(found);
      searchError.value = null;
    } on ApiException catch (e) {
      debugPrint("[ERROR][ProducersController._searchServer] $e");
      searchError.value = e.userMessage;
    } finally {
      searching.value = false;
    }
  }

  /// Total annoncé par l'API, sinon le nombre de fiches chargées.
  int get total => repo.total.value ?? session.activeProducers.length;

  Future<void> refreshList() async {
    final e = await session.refreshProducers();
    if (e != null) showToast(e.userMessage, icon: Symbols.cloud_off_rounded);
    if (query.value.trim().length >= 2) await _searchServer();
  }

  List<Producer> get results {
    final q = query.value.trim().toLowerCase();
    final all = showArchived.value
        ? session.archivedProducers
        : session.activeProducers;
    if (q.isEmpty) return all;
    final local = all
        .where((p) =>
            p.name.toLowerCase().contains(q) ||
            p.village.toLowerCase().contains(q) ||
            p.code.toLowerCase().contains(q) ||
            p.phone.replaceAll(' ', '').contains(q))
        .toList();
    if (showArchived.value) return local;
    // Fiches trouvées par le serveur mais pas encore chargées (ni archivées ici).
    final known = {for (final p in session.producers) p.code};
    return [
      ...local,
      for (final p in serverResults)
        if (!known.contains(p.code)) p
    ];
  }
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
            Text('Producteurs', style: display(26, color: Colors.white)),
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
                    onChanged: (v) => controller.query.value = v,
                    style: jakarta(14, weight: FontWeight.w600),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      isCollapsed: true,
                      hintText: 'Nom, village ou téléphone',
                      hintStyle: jakarta(14, color: AppColors.muted),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Obx(() => controller.showArchived.value
                ? Text('Fiches archivées · touchez une fiche pour la restaurer',
                    style: jakarta(11,
                        weight: FontWeight.w600, color: AppColors.white(.65)))
                : Text.rich(TextSpan(
                    style: jakarta(11, color: AppColors.white(.65)),
                    children: [
                        TextSpan(
                            text: '${controller.total}',
                            style: jakarta(11,
                                weight: FontWeight.w800,
                                color: AppColors.lime)),
                        TextSpan(text: ' producteurs · SCOOP ${s.scoop}'),
                      ]))),
            // Raccourcis sous le décompte : fiches à corriger, et accès aux fiches archivées
            // (seulement s'il y en a, ou si on les consulte).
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
                        label: '$fix à corriger',
                        icon: Symbols.error_rounded,
                        onTap: () => Get.toNamed(Routes.sync)),
                  if (n > 0 || on)
                    Chip2(
                      label: on ? 'Retour aux fiches' : 'Archivées · $n',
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
          child: RefreshIndicator(
            color: AppColors.forest,
            backgroundColor: AppColors.lime,
            onRefresh: controller.refreshList,
            child: Obx(() {
              final list = controller.results;
              final searching = controller.searching.value;
              final error = controller.searchError.value;
              if (list.isEmpty) {
                // Défilable pour que « tirer pour actualiser » marche aussi sur une liste vide.
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics()),
                  children: [
                    FadeSlideIn(
                      child: Padding(
                        padding: const EdgeInsets.all(40),
                        child: Column(children: [
                          const IconTile(Symbols.person_search_rounded,
                              size: 56,
                              radius: 18,
                              bg: AppColors.sage,
                              iconSize: 28),
                          const SizedBox(height: 12),
                          Text(
                              controller.showArchived.value
                                  ? 'Aucune fiche archivée'
                                  : searching
                                      ? 'Recherche sur le serveur…'
                                      : 'Aucun producteur trouvé',
                              style: jakarta(15, weight: FontWeight.w800)),
                          Text(
                              controller.showArchived.value
                                  ? 'Les fiches archivées apparaissent ici.'
                                  : error ??
                                      'Vérifiez l\'orthographe ou créez une fiche.',
                              textAlign: TextAlign.center,
                              style: jakarta(12, color: AppColors.muted)),
                        ]),
                      ),
                    ),
                  ],
                );
              }
              return ListView.separated(
                key: ValueKey(
                    '${controller.query.value.isEmpty}|${controller.showArchived.value}'),
                physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics()),
                padding: EdgeInsets.fromLTRB(16, 12, 16, bottom + 70),
                itemCount: list.length + (searching ? 1 : 0),
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) => i == list.length
                    ? Padding(
                        padding: const EdgeInsets.all(12),
                        child: Center(
                          child: Text('Recherche sur le serveur…',
                              style: jakarta(12, color: AppColors.muted)),
                        ),
                      )
                    : FadeSlideIn(
                        delay: Motion.stagger(i % 12, step: 45, base: 120),
                        offset: const Offset(40, 0),
                        child: ProducerRow(p: list[i]),
                      ),
              );
            }),
          ),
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
  Widget build(BuildContext context) {
    final facts = [
      if (p.village.isNotEmpty && p.village != '—')
        (Symbols.location_on_rounded, p.village),
      if (p.age > 0) (Symbols.cake_rounded, '${p.age} ans'),
      if (p.sex == 'Femme' || p.sex == 'Homme')
        (
          p.sex == 'Femme' ? Symbols.female_rounded : Symbols.male_rounded,
          p.sex
        ),
    ];
    return Pressable(
      scale: .97,
      onTap: () => Get.toNamed(Routes.producer, arguments: p),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
                color: AppColors.forest.withValues(alpha: .06),
                blurRadius: 18,
                offset: const Offset(0, 6))
          ],
        ),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Hero(
              tag: 'avatar-${p.code}',
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                    color: p.tint, borderRadius: BorderRadius.circular(18)),
                alignment: Alignment.center,
                child: Text(p.initials,
                    style: jakarta(16,
                        weight: FontWeight.w800, color: AppColors.forest)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(16,
                            weight: FontWeight.w800, tracking: -.01)),
                    const SizedBox(height: 2),
                    Text(p.code,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(11.5,
                            weight: FontWeight.w600, color: AppColors.muted)),
                  ]),
            ),
            if (p.archived)
              const InfoTag(Symbols.inventory_2_rounded, 'Archivée',
                  bg: AppColors.sand, fg: AppColors.muted)
            else if (p.isNew)
              const InfoTag(Symbols.fiber_new_rounded, 'Nouveau',
                  bg: AppColors.lime, fg: AppColors.forest),
            if (trailing != null)
              Padding(padding: const EdgeInsets.only(left: 6), child: trailing),
            const SizedBox(width: 8),
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: AppColors.forest,
                  borderRadius: BorderRadius.circular(12)),
              child: const Sym(Symbols.chevron_right_rounded,
                  size: 22, color: AppColors.lime),
            ),
          ]),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 12, runSpacing: 4, children: [
              for (final (icon, label) in facts)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Sym(icon, size: 15, color: AppColors.muted),
                  const SizedBox(width: 3),
                  Text(label,
                      style: jakarta(12.5,
                          weight: FontWeight.w600, color: AppColors.inkSoft)),
                ]),
            ]),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.divider),
          ),
          Wrap(spacing: 6, runSpacing: 6, children: [
            InfoTag(Symbols.apartment_rounded, producerCooperative(p),
                bg: AppColors.forest, fg: AppColors.lime),
            InfoTag(Symbols.groups_rounded,
                p.org.isNotEmpty && p.org != '—' ? p.org : 'GIE non renseigné',
                bg: AppColors.sage, fg: AppColors.forest),
            if (p.missing.isNotEmpty)
              InfoTag(Symbols.error_rounded, 'Manque : ${p.missing.join(', ')}',
                  bg: AppColors.amberSoft, fg: AppColors.amberInk),
          ]),
        ]),
      ),
    );
  }
}

/// Coopérative du producteur : celle de sa fiche, à défaut la coopérative active.
String producerCooperative(Producer producer) {
  if (producer.scoop != null) return producer.scoop!;
  final tenantId =
      Get.isRegistered<ApiClient>() ? Get.find<ApiClient>().tenantId : null;
  final tenant = Get.isRegistered<TenantService>()
      ? Get.find<TenantService>()
          .tenants
          .firstWhereOrNull((t) => t.id == tenantId)
      : null;
  return tenant?.name ??
      (Get.isRegistered<SessionService>()
          ? Get.find<SessionService>().scoop
          : '');
}

/// Petite étiquette (coopérative, GIE) sous le nom du producteur.
class InfoTag extends StatelessWidget {
  const InfoTag(this.icon, this.label,
      {super.key, required this.bg, required this.fg});
  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) => label.isEmpty
      ? const SizedBox.shrink()
      : Container(
          constraints: const BoxConstraints(maxWidth: 200),
          padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
          decoration: BoxDecoration(
              color: bg, borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Sym(icon, size: 13, color: fg),
            const SizedBox(width: 4),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(11, weight: FontWeight.w800, color: fg)),
            ),
          ]),
        );
}
