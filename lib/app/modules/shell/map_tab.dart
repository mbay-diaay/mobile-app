import 'dart:math' as math;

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
import '../../widgets/map_canvas.dart';
import 'home.dart' show pickProducerForSurvey;
import 'shell.dart';

/// 13 · Carte des parcelles. L'API ne garde qu'un point par parcelle (`lat`, `lng`) :
/// chaque parcelle est un repère, placé à l'échelle sur le quadrillage.
class MapController extends GetxController {
  final session = Get.find<SessionService>();
  final loading = false.obs;
  final loaded = 0.obs;
  final toLoad = 0.obs;
  final transform = TransformationController();

  @override
  void onReady() {
    super.onReady();
    loadAll();
  }

  /// Lit les parcelles des fiches pas encore ouvertes (4 à la fois).
  Future<void> loadAll() async {
    if (loading.value) return;
    final todo = [
      for (final p in session.activeProducers)
        if (p.remoteId != null && !session.plots.containsKey(p.code)) p
    ];
    if (todo.isEmpty) return;
    loading.value = true;
    loaded.value = 0;
    toLoad.value = todo.length;
    try {
      for (var i = 0; i < todo.length; i += 4) {
        await Future.wait([
          for (final p in todo.skip(i).take(4))
            session.loadPlots(p).catchError((Object e) {
              debugPrint('[ERROR][MapController.loadAll] ${p.code} $e');
            }).whenComplete(() => loaded.value++),
        ]);
      }
    } finally {
      loading.value = false;
    }
  }

  /// Parcelles géolocalisées, avec leur producteur.
  List<(Producer, Plot)> get located => [
        for (final p in session.activeProducers)
          for (final pl in session.plotsOf(p))
            if (pl.lat != null && pl.lng != null) (p, pl)
      ];

  void recenter() => transform.value = Matrix4.identity();

  @override
  void onClose() {
    transform.dispose();
    super.onClose();
  }
}

class MapTab extends GetView<MapController> {
  const MapTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    final bottom = ShellView.bottomInset(context);
    return StatusBarStyle(
      dark: false,
      child: Stack(children: [
        const MapGridBackground(),
        Positioned.fill(
          child: InteractiveViewer(
            transformationController: controller.transform,
            minScale: 1,
            maxScale: 6,
            child: Obx(() => _Markers(
                  items: controller.located,
                  top: MediaQuery.paddingOf(context).top + 130,
                  bottom: bottom + 90,
                )),
          ),
        ),
        Obx(() {
          final empty = controller.located.isEmpty;
          if (!empty && !controller.loading.value) {
            return const SizedBox.shrink();
          }
          return Center(
            child: FadeSlideIn(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 40),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20)),
                child: Text(
                  controller.loading.value
                      ? 'Chargement des parcelles… ${controller.loaded.value}/${controller.toLoad.value}'
                      : 'Aucune parcelle géolocalisée pour le moment.',
                  textAlign: TextAlign.center,
                  style: jakarta(13, weight: FontWeight.w700),
                ),
              ),
            ),
          );
        }),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FadeSlideIn(
                offset: const Offset(0, -40),
                child: Container(
                  height: 54,
                  padding: const EdgeInsets.only(left: 16, right: 8),
                  decoration: BoxDecoration(
                    color: AppColors.forest,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 20,
                          offset: Offset(0, 8))
                    ],
                  ),
                  child: Row(children: [
                    Expanded(
                        child: Text('Carte',
                            style: jakarta(20,
                                weight: FontWeight.w800,
                                color: Colors.white,
                                tracking: -.02))),
                    Obx(() => s.toFix.isEmpty
                        ? const SizedBox.shrink()
                        : Chip2(
                            label: '${s.toFix.length} à corriger',
                            icon: Symbols.error_rounded,
                            onTap: () => Get.toNamed(Routes.sync))),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                FadeSlideIn(
                  delay: Motion.stagger(0, base: 150),
                  scale: .6,
                  offset: const Offset(0, -10),
                  child: const Chip2(
                      label: 'Hors ligne',
                      icon: Symbols.offline_pin_rounded,
                      bg: AppColors.lime,
                      fg: AppColors.forest,
                      size: 10),
                ),
                FadeSlideIn(
                  delay: Motion.stagger(1, base: 150),
                  scale: .6,
                  offset: const Offset(0, -10),
                  child: Obx(() => Chip2(
                      label: '${controller.located.length} parcelles',
                      dot: const _Swatch(AppColors.forest),
                      bg: Colors.white,
                      fg: AppColors.ink,
                      size: 10)),
                ),
              ]),
            ]),
          ),
        ),
        Positioned(
          right: 14,
          top: MediaQuery.paddingOf(context).top + 150,
          child: Column(children: [
            for (final (i, icon) in const [
              Symbols.my_location_rounded,
              Symbols.layers_rounded
            ].indexed) ...[
              if (i > 0) const SizedBox(height: 6),
              FadeSlideIn(
                delay: Motion.stagger(i, base: 400),
                offset: const Offset(40, 0),
                child: Pressable(
                  onTap: () => i == 0
                      ? controller.recenter()
                      : showToast('Fond de carte : satellite (hors ligne)',
                          icon: icon),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x26000000),
                            blurRadius: 12,
                            offset: Offset(0, 4))
                      ],
                    ),
                    child: Icon(icon, size: 22),
                  ),
                ),
              ),
            ],
          ]),
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: bottom,
          child: FadeSlideIn(
            delay: const Duration(milliseconds: 500),
            offset: const Offset(0, 60),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                      color: AppColors.forest.withValues(alpha: .35),
                      blurRadius: 24,
                      offset: const Offset(0, 10))
                ],
              ),
              child: const SwipeCta(
                label: 'Glissez pour relever une parcelle',
                icon: Symbols.location_on_rounded,
                // La page s'empile par-dessus : on ne l'attend pas, la poignée repart une fois recouverte.
                onConfirm: pickProducerForSurvey,
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
      width: 9,
      height: 9,
      decoration:
          BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)));
}

/// Repères des parcelles, projetés (équirectangulaire) dans la zone visible.
class _Markers extends StatelessWidget {
  const _Markers(
      {required this.items, required this.top, required this.bottom});
  final List<(Producer, Plot)> items;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        if (items.isEmpty) return const SizedBox.expand();
        var minLat = 90.0, maxLat = -90.0, minLng = 180.0, maxLng = -180.0;
        for (final (_, pl) in items) {
          minLat = pl.lat! < minLat ? pl.lat! : minLat;
          maxLat = pl.lat! > maxLat ? pl.lat! : maxLat;
          minLng = pl.lng! < minLng ? pl.lng! : minLng;
          maxLng = pl.lng! > maxLng ? pl.lng! : maxLng;
        }
        const side = 40.0;
        final w = box.maxWidth - 2 * side, h = box.maxHeight - top - bottom;
        // Même échelle sur les deux axes (1° de longitude rétrécit avec la latitude).
        final k = math.cos((minLat + maxLat) / 2 * math.pi / 180);
        final spanX = math.max((maxLng - minLng) * k, 1e-6);
        final spanY = math.max(maxLat - minLat, 1e-6);
        final scale = math.min(w / spanX, h / spanY);
        final ox = side + (w - spanX * scale) / 2;
        final oy = top + (h - spanY * scale) / 2;
        return Stack(children: [
          for (final (i, (p, pl)) in items.indexed)
            Positioned(
              left: ox + (pl.lng! - minLng) * k * scale - 18,
              top: oy + (maxLat - pl.lat!) * scale - 40,
              child: FadeSlideIn(
                delay: Motion.stagger(i % 20, base: 200, step: 40),
                scale: .4,
                offset: const Offset(0, -20),
                child: Pressable(
                  onTap: () => Get.toNamed(Routes.producer, arguments: p),
                  child: Tooltip(
                    message: '${pl.title} · ${pl.area}\n${p.name}',
                    child: const Sym(Symbols.location_on_rounded,
                        size: 40, color: AppColors.forest, fill: true),
                  ),
                ),
              ),
            ),
        ]);
      });
}
