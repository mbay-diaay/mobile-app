import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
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
import '../../widgets/app_map.dart';
import 'home.dart' show pickProducerForSurvey;
import 'shell.dart';

/// 13 · Carte des parcelles. L'API ne garde qu'un point par parcelle (`lat`, `lng`) :
/// chaque parcelle est un repère sur la carte satellite.
class MapController extends GetxController {
  final session = Get.find<SessionService>();
  final loading = false.obs;
  final loaded = 0.obs;
  final toLoad = 0.obs;
  final map = fm.MapController();
  bool mapReady = false;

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
      recenter();
    }
  }

  /// Parcelles géolocalisées, avec leur producteur.
  List<(Producer, Plot)> get located => [
        for (final p in session.activeProducers)
          for (final pl in session.plotsOf(p))
            if (pl.lat != null && pl.lng != null) (p, pl)
      ];

  List<LatLng> get positions =>
      [for (final (_, plot) in located) LatLng(plot.lat!, plot.lng!)];

  /// Cadre la carte sur toutes les parcelles.
  void recenter() {
    final points = positions;
    if (!mapReady || points.isEmpty) return;
    if (points.length == 1) {
      map.move(points.first, 16);
      return;
    }
    map.fitCamera(fm.CameraFit.coordinates(
        coordinates: points,
        padding: const EdgeInsets.fromLTRB(40, 150, 40, 180),
        maxZoom: 17));
  }

  @override
  void onClose() {
    map.dispose();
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
        Positioned.fill(
          child: Obx(() {
            final items = controller.located;
            return AppMap(
              controller: controller.map,
              onReady: () {
                controller.mapReady = true;
                controller.recenter();
              },
              layers: [
                fm.MarkerLayer(markers: [
                  for (final (producer, plot) in items)
                    fm.Marker(
                      point: LatLng(plot.lat!, plot.lng!),
                      width: 44,
                      height: 44,
                      alignment: Alignment.topCenter,
                      child: Pressable(
                        onTap: () =>
                            Get.toNamed(Routes.producer, arguments: producer),
                        child: Tooltip(
                          message:
                              '${plot.title} · ${plot.area}\n${producer.name}',
                          child: const Sym(Symbols.location_on_rounded,
                              size: 44, color: AppColors.lime, fill: true),
                        ),
                      ),
                    ),
                ]),
              ],
            );
          }),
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
          child: SquareIconButton(
              size: 42,
              icon: Symbols.center_focus_strong_rounded,
              onTap: controller.recenter),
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
