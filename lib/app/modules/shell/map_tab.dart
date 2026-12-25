import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../core/niayes.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/offline.dart';
import '../../services/session_service.dart';
import '../../services/tenant_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import '../../widgets/app_map.dart';
import '../../widgets/parcel_map.dart';
import '../../widgets/tenant_avatar.dart';
import 'home.dart' show pickProducerForSurvey;
import 'shell.dart';

/// 13 · Carte des parcelles : contour et culture de chaque parcelle, comme le module SIG du site.
/// Toucher une parcelle ouvre sa fiche.
class MapController extends GetxController {
  final session = Get.find<SessionService>();
  final loading = false.obs;
  final loaded = 0.obs;
  final toLoad = 0.obs;
  final parcels = <MapParcel>[].obs;

  /// Parcelles connues, y compris celles sans GPS (non dessinées).
  final knownPlots = 0.obs;
  final map = fm.MapController();
  final satellite = false.obs;
  bool mapReady = false;
  String? _tenant;

  @override
  void onReady() {
    super.onReady();
    loadAll();
  }

  /// Parcelles du périmètre (`GET /plots`, 100 par page). Hors ligne, la dernière liste lue reste affichée.
  Future<void> loadAll() async {
    if (loading.value) return;
    if (session.isDemoSeed) {
      _assignLocalParcels();
      recenter();
      return;
    }
    if (appOffline) {
      _assignLocalParcels();
      recenter();
      return;
    }
    final api = Get.find<ApiClient>();
    final tenant = api.tenantId;
    if (tenant != _tenant) {
      parcels.clear();
      knownPlots.value = 0;
    }
    _tenant = tenant;
    final first = parcels.isEmpty;
    loading.value = true;
    loaded.value = 0;
    toLoad.value = 0;
    try {
      final found = <MapParcel>[];
      var apiRows = 0;
      var pages = 1;
      for (var page = 1; page <= pages && page <= 20; page++) {
        final data =
            await api.get('/plots', query: {'limit': 100, 'page': page})
                as Map<String, dynamic>;
        pages = (data['pages'] as num?)?.toInt() ?? 1;
        toLoad.value = (data['total'] as num?)?.toInt() ?? 0;
        for (final row in data['items'] as List? ?? const []) {
          loaded.value++;
          apiRows++;
          final parcel = MapParcel.fromApi(row as Map<String, dynamic>);
          if (parcel != null) found.add(parcel);
        }
      }
      if (tenant != api.tenantId) return;
      parcels.assignAll(found);
      final apiKnown = toLoad.value > 0 ? toLoad.value : apiRows;
      // En ligne, le total serveur fait foi. On n'ajoute que les relevés
      // encore sans id, pour ne pas compter deux fois la même parcelle.
      knownPlots.value = apiKnown + _pendingLocalPlotCount();
      // Au premier chargement seulement : ensuite la vue choisie est gardée.
      if (first) recenter();
    } on ApiException catch (e) {
      debugPrint('[ERROR][MapController.loadAll] $e');
      // Échec réseau même « en ligne » : repli sur les parcelles Drift.
      _assignLocalParcels();
      if (knownPlots.value == 0) {
        showToast('offline.neverLoaded'.tr, icon: Symbols.cloud_off_rounded);
      } else {
        showToast('offline.cacheHint'.tr, icon: Symbols.cloud_off_rounded);
        recenter();
      }
    } finally {
      loading.value = false;
    }
  }

  int _localPlotCount() {
    var n = 0;
    final seen = <String>{};
    for (final p in session.activeProducers) {
      for (final plot in session.plotsOf(p)) {
        final key = (plot.remoteId != null && plot.remoteId!.isNotEmpty)
            ? 'r:${plot.remoteId}'
            : 'l:${plot.localId}';
        if (seen.add(key)) n++;
      }
    }
    return n;
  }

  int _pendingLocalPlotCount() {
    var n = 0;
    for (final p in session.activeProducers) {
      for (final plot in session.plotsOf(p)) {
        if (plot.remoteId == null || plot.remoteId!.isEmpty) n++;
      }
    }
    return n;
  }

  void _assignLocalParcels() {
    parcels.assignAll([
      for (final p in session.activeProducers)
        for (final plot in session.plotsOf(p))
          if (plot.lat != null && plot.lng != null)
            MapParcel(
                producerId: p.code,
                producer: p,
                center: LatLng(plot.lat!, plot.lng!),
                area: plot.area,
                name: plot.title,
                crop: plot.crops),
    ]);
    knownPlots.value = _localPlotCount();
  }

  /// Message de la carte vide : aucune parcelle, ou seulement sans GPS.
  String get emptyMapMessage {
    if (loading.value) {
      return 'Chargement des parcelles… ${loaded.value}/${toLoad.value}';
    }
    if (knownPlots.value > 0) {
      final n = knownPlots.value;
      return n == 1
          ? '1 parcelle sans position GPS, non affichée sur la carte.'
          : '$n parcelles sans position GPS, non affichées sur la carte.';
    }
    return 'Aucune parcelle relevée pour le moment.';
  }

  /// Parcelles dont le point est ailleurs que dans les Niayes (relevé fait loin du champ).
  int get outside => parcels.where((p) => !inNiayes(p.center)).length;

  /// Cadre la carte sur les parcelles des Niayes ; sans elles, sur la zone.
  void recenter() {
    if (!mapReady) return;
    final here = [
      for (final parcel in parcels)
        if (inNiayes(parcel.center)) parcel
    ];
    if (here.isEmpty) {
      map.move(niayesCenter, 11);
    } else if (here.length == 1) {
      map.move(here.first.center, 15);
    } else {
      map.fitCamera(fm.CameraFit.coordinates(coordinates: [
        for (final parcel in here) ...[...parcel.shape, parcel.center]
      ], padding: const EdgeInsets.fromLTRB(40, 150, 40, 180), maxZoom: 15));
    }
  }

  void zoom(double step) {
    if (!mapReady) return;
    map.move(map.camera.center, (map.camera.zoom + step).clamp(5, 19));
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
            final items = controller.parcels.toList();
            return AppMap(
              controller: controller.map,
              satellite: controller.satellite.value,
              onReady: () {
                controller.mapReady = true;
                controller.recenter();
              },
              layers: [
                ParcelLayer(items),
                ParcelMarkers(items),
              ],
            );
          }),
        ),
        Obx(() {
          controller.knownPlots.value;
          final empty = controller.parcels.isEmpty;
          if (!empty) {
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
                  controller.emptyMapMessage,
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
                offset: Offset.zero,
                child: Container(
                  height: 62,
                  padding: const EdgeInsets.only(left: 10, right: 8),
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
                    // On travaille dans une coopérative : la carte dit laquelle.
                    Obx(() {
                      final tenantId = Get.find<ApiClient>().tenantId;
                      final tenant = Get.isRegistered<TenantService>()
                          ? Get.find<TenantService>()
                              .tenants
                              .firstWhereOrNull((t) => t.id == tenantId)
                          : null;
                      final name =
                          tenant?.name ?? s.profile.value?.scoopName ?? s.scoop;
                      return Expanded(
                        child: Row(children: [
                          if (name.isNotEmpty) ...[
                            TenantAvatar(
                                name: name, logoUrl: tenant?.logoUrl, size: 40),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('map.title'.tr,
                                      style: jakarta(11,
                                          weight: FontWeight.w700,
                                          color: AppColors.lime)),
                                  Text(
                                      name.isEmpty ? 'Votre coopérative' : name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: jakarta(17,
                                          weight: FontWeight.w800,
                                          color: Colors.white,
                                          tracking: -.02)),
                                ]),
                          ),
                        ]),
                      );
                    }),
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
                      label: controller.loading.value
                          ? 'Actualisation…'
                          : '${controller.knownPlots.value} parcelles',
                      dot: const _Swatch(AppColors.forest),
                      bg: Colors.white,
                      fg: AppColors.ink,
                      size: 10)),
                ),
                Obx(() => controller.outside == 0
                    ? const SizedBox.shrink()
                    : Chip2(
                        label: '${controller.outside} hors des Niayes',
                        bg: AppColors.amberSoft,
                        fg: AppColors.amberInk,
                        size: 10)),
              ]),
            ]),
          ),
        ),
        Positioned(
          right: 14,
          top: MediaQuery.paddingOf(context).top + 158,
          child: Column(children: [
            SquareIconButton(
                size: 42,
                icon: Symbols.add_rounded,
                onTap: () => controller.zoom(1)),
            const SizedBox(height: 8),
            SquareIconButton(
                size: 42,
                icon: Symbols.remove_rounded,
                onTap: () => controller.zoom(-1)),
            const SizedBox(height: 8),
            SquareIconButton(
                size: 42,
                icon: Symbols.center_focus_strong_rounded,
                onTap: controller.recenter),
            const SizedBox(height: 8),
            Obx(() => SquareIconButton(
                size: 42,
                icon: controller.satellite.value
                    ? Symbols.map_rounded
                    : Symbols.satellite_alt_rounded,
                onTap: controller.satellite.toggle)),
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
