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
import '../../widgets/filter_chips.dart';
import '../../widgets/layout.dart';
import 'producers.dart' show InfoTag, producerCooperative;
import 'shell.dart';

/// 22 · À compléter, avec filtres Tout / Dossiers / Parcelles / Cultures.
class TodoController extends GetxController {
  final session = Get.find<SessionService>();
  final filter = 0.obs;

  /// Tâches groupées par personne, selon le filtre choisi.
  List<List<TodoItem>> get items {
    final groups = _grouped(session.todos);
    return [
      for (final g in groups)
        if (matches(filter.value, g)) g
    ];
  }

  /// 0 tout, 1 dossiers, 2 parcelles à relever, 3 cultures à déclarer.
  static bool matches(int filter, List<TodoItem> tasks) => switch (filter) {
        1 => tasks.any((t) => !t.isPlot),
        2 => tasks.any((t) => t.isPlot && t.plot == null),
        3 => tasks.any((t) => t.plot != null),
        _ => true,
      };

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
            final groups = TodoController._grouped(s.todos);
            int count(int filter) =>
                groups.where((g) => TodoController.matches(filter, g)).length;
            return FilterChips(
              onDark: true,
              items: [
                ('Tout', count(0)),
                ('Dossiers', count(1)),
                ('Parcelles', count(2)),
                ('Cultures', count(3)),
              ],
              index: controller.filter.value,
              onChanged: (i) => controller.filter.value = i,
            );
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
              return FadeSlideIn(
                delay: Motion.stagger(i.clamp(0, 8), step: 55, base: 100),
                offset: const Offset(0, 30),
                child: Pressable(
                  scale: .97,
                  onTap: () => controller.open(tasks),
                  child: _TodoCard(tasks),
                ),
              );
            },
          );
        }),
      ),
    ]);
  }
}

/// Une personne et ce qui reste à faire : dossier, parcelle, cultures.
class _TodoCard extends StatelessWidget {
  const _TodoCard(this.tasks);
  final List<TodoItem> tasks;

  @override
  Widget build(BuildContext context) {
    final producer = tasks.first.producer;
    final record = tasks.where((t) => !t.isPlot && t.plot == null).firstOrNull;
    final survey = tasks.where((t) => t.isPlot && t.plot == null).firstOrNull;
    final crops = tasks.where((t) => t.plot != null).toList();
    final steps = [
      (
        Symbols.folder_shared_rounded,
        'Dossier',
        record == null ? _Step.done : _Step.todo
      ),
      (
        Symbols.pentagon_rounded,
        'Parcelle',
        survey == null ? _Step.done : _Step.todo
      ),
      (
        Symbols.potted_plant_rounded,
        'Cultures',
        survey != null
            ? _Step.waiting
            : crops.isEmpty
                ? _Step.done
                : _Step.todo
      ),
    ];
    final details = [
      if (record != null) record.subtitle,
      if (survey != null) 'Aucune parcelle relevée',
      if (crops.isNotEmpty)
        crops.length == 1
            ? 'Cultures à déclarer sur ${crops.first.plot!.title}'
            : 'Cultures à déclarer sur ${crops.length} parcelles',
    ];
    return Container(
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
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: producer?.tint ?? AppColors.sage,
                borderRadius: BorderRadius.circular(16)),
            child: Text(producer?.initials ?? '?',
                style: jakarta(15,
                    weight: FontWeight.w800, color: AppColors.forest)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(producer?.name ?? tasks.first.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(16, weight: FontWeight.w800, tracking: -.01)),
              Text(
                  producer == null
                      ? tasks.first.subtitle
                      : [
                          if (producer.village.isNotEmpty &&
                              producer.village != '—')
                            producer.village,
                          producer.code,
                        ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(12, color: AppColors.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
                color: AppColors.amberSoft,
                borderRadius: BorderRadius.circular(99)),
            child: Text(
                details.length > 1 ? '${details.length} à faire' : '1 à faire',
                style: jakarta(11,
                    weight: FontWeight.w800, color: AppColors.amberInk)),
          ),
          const SizedBox(width: 8),
          const _GoChevron(),
        ]),
        if (producer != null) ...[
          const SizedBox(height: 12),
          Row(children: [
            for (final (i, step) in steps.indexed) ...[
              if (i > 0)
                Container(
                    width: 10,
                    height: 2,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    color: steps[i - 1].$3 == _Step.done
                        ? AppColors.forest
                        : AppColors.divider),
              Expanded(
                  child: _StepBadge(
                      icon: step.$1, label: step.$2, state: step.$3)),
            ],
          ]),
          const SizedBox(height: 10),
          for (final line in details)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(children: [
                const Sym(Symbols.arrow_right_rounded,
                    size: 18, color: AppColors.amberInk),
                Expanded(
                  child: Text(line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(12.5,
                          weight: FontWeight.w600, color: AppColors.inkSoft)),
                ),
              ]),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.divider),
          ),
          Wrap(spacing: 6, runSpacing: 6, children: [
            InfoTag(Symbols.apartment_rounded, producerCooperative(producer),
                bg: AppColors.forest, fg: AppColors.lime),
            if (producer.org.isNotEmpty && producer.org != '—')
              InfoTag(Symbols.groups_rounded, producer.org,
                  bg: AppColors.sage, fg: AppColors.forest),
          ]),
        ],
      ]),
    );
  }
}

enum _Step { done, todo, waiting }

/// Étape du parcours d'un producteur : faite (forêt), à faire (orange), en attente (grise).
class _StepBadge extends StatelessWidget {
  const _StepBadge(
      {required this.icon, required this.label, required this.state});
  final IconData icon;
  final String label;
  final _Step state;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (state) {
      _Step.done => (AppColors.forest, AppColors.lime),
      _Step.todo => (AppColors.amberSoft, AppColors.amberInk),
      _Step.waiting => (AppColors.sand, AppColors.muted),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Sym(state == _Step.done ? Symbols.check_rounded : icon,
            size: 15, color: fg),
      ),
      const SizedBox(width: 5),
      Flexible(
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: jakarta(11.5,
                weight: FontWeight.w800,
                color:
                    state == _Step.waiting ? AppColors.muted : AppColors.ink)),
      ),
    ]);
  }
}
