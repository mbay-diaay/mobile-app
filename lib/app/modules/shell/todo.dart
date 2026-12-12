import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import 'shell.dart';

/// 22 · À compléter, avec filtres Tout / Fiches / Parcelles.
class TodoController extends GetxController {
  final session = Get.find<SessionService>();
  final filter = 0.obs;

  /// Tâches groupées par personne, selon le filtre choisi.
  List<List<TodoItem>> get items {
    final groups = _grouped(session.todos);
    return switch (filter.value) {
      1 => [
          for (final g in groups)
            if (g.any((t) => !t.isPlot)) g
        ],
      2 => [
          for (final g in groups)
            if (g.any((t) => t.isPlot)) g
        ],
      _ => groups,
    };
  }

  static List<List<TodoItem>> _grouped(List<TodoItem> todos) {
    final groups = <String, List<TodoItem>>{};
    for (final todo in todos) {
      (groups[todo.groupKey] ??= []).add(todo);
    }
    return groups.values.toList();
  }

  @override
  void onReady() {
    super.onReady();
    if (!session.isDemoSeed) session.loadMissingPlots();
  }

  /// Fait choisir la tâche à la personne, puis ouvre son écran.
  Future<void> open(List<TodoItem> tasks) async {
    if (tasks.first.producer == null) return;
    final picked = await Get.bottomSheet<TodoItem>(
      _TaskSheet(tasks: tasks),
      isScrollControlled: true,
      barrierColor: const Color(0x8C0A140F),
      enterBottomSheetDuration: const Duration(milliseconds: 380),
    );
    if (picked == null) return;
    final p = picked.producer!;
    final plot = picked.plot;
    if (plot != null) {
      await Get.toNamed(Routes.crops,
          arguments: {'code': plot.code, 'owner': p, 'area': plot.areaHa});
    } else if (picked.isPlot && session.can('plot.survey')) {
      await Get.toNamed(Routes.survey, arguments: p);
    } else if (!picked.isPlot && session.can('producer.edit')) {
      await Get.toNamed(Routes.newProducer, arguments: p);
    } else {
      await Get.toNamed(Routes.producer, arguments: p);
    }
  }
}

/// Les tâches d'une personne : on en choisit une.
class _TaskSheet extends StatelessWidget {
  const _TaskSheet({required this.tasks});
  final List<TodoItem> tasks;

  @override
  Widget build(BuildContext context) => Container(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .8),
        decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: EdgeInsets.fromLTRB(
            16, 20, 16, 12 + MediaQuery.paddingOf(context).bottom),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tasks.first.producer!.name, style: display(20)),
                        Text('Que voulez-vous compléter ?',
                            style: jakarta(13, color: AppColors.muted)),
                      ]),
                ),
                SquareIconButton(icon: Symbols.close_rounded, onTap: Get.back),
              ]),
              const SizedBox(height: 14),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    for (final (index, task) in tasks.indexed)
                      FadeSlideIn(
                        delay: Motion.stagger(index, step: 60),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Pressable(
                            scale: .97,
                            onTap: () => Get.back(result: task),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(22)),
                              child: Row(children: [
                                IconTile(task.icon,
                                    size: 48,
                                    radius: 16,
                                    bg: task.bg,
                                    fg: task.ink,
                                    iconSize: 24),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(task.title,
                                            style: jakarta(15,
                                                weight: FontWeight.w800)),
                                        Text(task.subtitle,
                                            style: jakarta(12.5,
                                                color: AppColors.muted)),
                                      ]),
                                ),
                                const SizedBox(width: 8),
                                const _GoChevron(),
                              ]),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ]),
      );
}

/// Chevron bien visible : carré vert, flèche citron.
class _GoChevron extends StatelessWidget {
  const _GoChevron();

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: AppColors.forest, borderRadius: BorderRadius.circular(12)),
        child: const Sym(Symbols.chevron_right_rounded,
            size: 24, color: AppColors.lime),
      );
}

class TodoTab extends GetView<TodoController> {
  const TodoTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    List<String> tabLabels() {
      final groups = TodoController._grouped(s.todos);
      final records = groups.where((g) => g.any((t) => !t.isPlot)).length;
      final plots = groups.where((g) => g.any((t) => t.isPlot)).length;
      return [
        'Tout · ${groups.length}',
        'Dossiers · $records',
        'Parcelles · $plots'
      ];
    }

    return Column(children: [
      DarkHeader(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text('À compléter',
                    style: display(26, color: Colors.white))),
            Obx(() => s.toFix.isEmpty
                ? const SizedBox.shrink()
                : Chip2(
                    label: '${s.toFix.length} à corriger',
                    icon: Symbols.error_rounded,
                    onTap: () => Get.toNamed(Routes.sync))),
          ]),
          const SizedBox(height: 8),
          Text('Touchez un producteur pour choisir quoi compléter.',
              style: jakarta(12, color: AppColors.white(.7))),
          const SizedBox(height: 12),
          Obx(() {
            final labels = tabLabels();
            return Wrap(spacing: 6, runSpacing: 6, children: [
              for (var i = 0; i < labels.length; i++)
                Chip2(
                  label: labels[i],
                  bg: controller.filter.value == i
                      ? AppColors.lime
                      : AppColors.white(.1),
                  fg: controller.filter.value == i
                      ? AppColors.forest
                      : Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  onTap: () => controller.filter.value = i,
                ),
            ]);
          }),
        ]),
      ),
      Expanded(
        child: Obx(() {
          final list = controller.items;
          if (list.isEmpty) {
            return FadeSlideIn(
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Column(children: [
                  const IconTile(Symbols.task_alt_rounded,
                      size: 56, radius: 18, bg: AppColors.sage, iconSize: 28),
                  const SizedBox(height: 12),
                  Text('Rien à compléter',
                      style: jakarta(15, weight: FontWeight.w800)),
                  Text('Les fiches incomplètes apparaîtront ici.',
                      textAlign: TextAlign.center,
                      style: jakarta(12, color: AppColors.muted)),
                ]),
              ),
            );
          }
          return ListView.separated(
            key: ValueKey(controller.filter.value),
            physics: const BouncingScrollPhysics(),
            padding:
                EdgeInsets.fromLTRB(16, 12, 16, ShellView.bottomInset(context)),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final tasks = list[i];
              final name = tasks.first.producer?.name ?? tasks.first.title;
              return FadeSlideIn(
                delay: Motion.stagger(i.clamp(0, 8), step: 55, base: 100),
                offset: const Offset(0, 30),
                child: Pressable(
                  scale: .97,
                  onTap: () => controller.open(tasks),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24)),
                    child: Row(children: [
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name,
                                  style: jakarta(16,
                                      weight: FontWeight.w800, tracking: -.01)),
                              const SizedBox(height: 8),
                              Wrap(spacing: 6, runSpacing: 6, children: [
                                for (final task in tasks)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                        color: task.bg,
                                        borderRadius:
                                            BorderRadius.circular(99)),
                                    child: Text(
                                        tasks.first.producer == null
                                            ? task.subtitle
                                            : task.title,
                                        style: jakarta(11.5,
                                            weight: FontWeight.w800,
                                            color: task.ink)),
                                  ),
                              ]),
                            ]),
                      ),
                      const SizedBox(width: 8),
                      const _GoChevron(),
                    ]),
                  ),
                ),
              );
            },
          );
        }),
      ),
    ]);
  }
}
