import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/mock_data.dart' show Plot;
import '../../routes/app_routes.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/layout.dart';
import 'shell.dart';

/// 13 · Carte Leaflet (`flutter_map`) + tuiles OSM + GPS / parcelles session.
///
/// Garde-fou perf : markers **filtrés au viewport** (+ plafond) — jamais 3 k
/// markers montés d’un coup. Au zoom bas, regroupement grille simple.
class MapTab extends StatefulWidget {
  const MapTab({super.key});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  static const _defaultCenter = LatLng(14.7167, -17.4677); // Dakar
  /// Plafond dur de markers individuels (au-delà → clusters / cap).
  static const _maxMarkers = 200;
  final _map = MapController();
  Position? _pos;
  String? _gpsLabel;
  LatLngBounds? _bounds;
  double _zoom = 13;
  Timer? _moveDebounce;

  @override
  void initState() {
    super.initState();
    unawaited(_locate(move: true));
  }

  @override
  void dispose() {
    _moveDebounce?.cancel();
    super.dispose();
  }

  Future<void> _locate({bool move = false}) async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        setState(() => _gpsLabel = 'GPS refusé');
        return;
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (!mounted) return;
      setState(() {
        _pos = p;
        _gpsLabel =
            'GPS ±${p.accuracy.round()} m · ${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}';
      });
      if (move) {
        _map.move(LatLng(p.latitude, p.longitude), 15);
      }
    } catch (_) {
      if (mounted) setState(() => _gpsLabel = 'GPS indisponible');
    }
  }

  List<Plot> _plotsWithGps(SessionService s) {
    final out = <Plot>[];
    for (final list in s.plots.values) {
      for (final p in list) {
        if (p.lat != null && p.lng != null) out.add(p);
      }
    }
    return out;
  }

  /// Parcelles dans le viewport (légère marge) — cœur du garde-fou.
  List<Plot> _inViewport(List<Plot> all) {
    final b = _bounds;
    if (b == null) {
      // Avant 1er event caméra : ne pas monter toute la flotte.
      return all.length <= _maxMarkers ? all : all.take(_maxMarkers).toList();
    }
    final padLat = (b.north - b.south).abs() * 0.05;
    final padLng = (b.east - b.west).abs() * 0.05;
    final expanded = LatLngBounds(
      LatLng(b.south - padLat, b.west - padLng),
      LatLng(b.north + padLat, b.east + padLng),
    );
    return [
      for (final p in all)
        if (expanded.contains(LatLng(p.lat!, p.lng!))) p
    ];
  }

  /// Zoom bas → clusters grille ; zoom haut → markers individuels (plafonnés).
  List<Marker> _buildMarkers(List<Plot> inView) {
    if (inView.isEmpty) return const [];

    // Clustering grille quand trop de points ou zoom trop bas.
    if (_zoom < 12 || inView.length > _maxMarkers) {
      return _clusterMarkers(inView);
    }
    final capped = inView.length > _maxMarkers
        ? inView.take(_maxMarkers).toList()
        : inView;
    return [
      for (final p in capped)
        Marker(
          point: LatLng(p.lat!, p.lng!),
          width: 36,
          height: 36,
          child: const Icon(Symbols.agriculture_rounded,
              color: AppColors.forest, size: 28),
        ),
    ];
  }

  List<Marker> _clusterMarkers(List<Plot> plots) {
    // Cellules ~ plus grossières à faible zoom.
    final cell = _zoom < 9 ? 0.2 : (_zoom < 11 ? 0.08 : 0.03);
    final buckets = <String, List<Plot>>{};
    for (final p in plots) {
      final kx = (p.lat! / cell).floor();
      final ky = (p.lng! / cell).floor();
      (buckets['$kx:$ky'] ??= []).add(p);
    }
    final markers = <Marker>[];
    var emitted = 0;
    for (final entry in buckets.entries) {
      if (emitted >= _maxMarkers) break;
      final group = entry.value;
      if (group.length == 1) {
        final p = group.first;
        markers.add(Marker(
          point: LatLng(p.lat!, p.lng!),
          width: 36,
          height: 36,
          child: const Icon(Symbols.agriculture_rounded,
              color: AppColors.forest, size: 28),
        ));
      } else {
        var lat = 0.0, lng = 0.0;
        for (final p in group) {
          lat += p.lat!;
          lng += p.lng!;
        }
        lat /= group.length;
        lng /= group.length;
        final n = group.length;
        markers.add(Marker(
          point: LatLng(lat, lng),
          width: 44,
          height: 44,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.lime,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.forest, width: 2),
              boxShadow: [
                BoxShadow(
                  color: AppColors.forest.withValues(alpha: .25),
                  blurRadius: 8,
                ),
              ],
            ),
            child: Text(
              n > 99 ? '99+' : '$n',
              style:
                  jakarta(12, weight: FontWeight.w800, color: AppColors.forest),
            ),
          ),
        ));
      }
      emitted++;
    }
    return markers;
  }

  void _onCamera(MapCamera camera, bool hasGesture) {
    _moveDebounce?.cancel();
    _moveDebounce = Timer(const Duration(milliseconds: 80), () {
      if (!mounted) return;
      setState(() {
        _bounds = camera.visibleBounds;
        _zoom = camera.zoom;
      });
    });
  }

  LatLng get _center {
    if (_pos != null) return LatLng(_pos!.latitude, _pos!.longitude);
    final s = Get.find<SessionService>();
    final plots = _plotsWithGps(s);
    if (plots.isNotEmpty) {
      return LatLng(plots.first.lat!, plots.first.lng!);
    }
    return _defaultCenter;
  }

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    final bottom = ShellView.bottomInset(context);
    final allGps = _plotsWithGps(s);
    final inView = _inViewport(allGps);
    final markers = _buildMarkers(inView);
    final capped = inView.length > _maxMarkers || _zoom < 12;
    return StatusBarStyle(
      dark: false,
      child: Stack(children: [
        Positioned.fill(
          child: FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: 13,
              minZoom: 5,
              maxZoom: 19,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onPositionChanged: _onCamera,
              onMapReady: () {
                try {
                  final cam = _map.camera;
                  setState(() {
                    _bounds = cam.visibleBounds;
                    _zoom = cam.zoom;
                  });
                } catch (_) {}
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'sn.mbaydiaay.mobile',
                maxNativeZoom: 19,
              ),
              MarkerLayer(markers: [
                ...markers,
                if (_pos != null)
                  Marker(
                    point: LatLng(_pos!.latitude, _pos!.longitude),
                    width: 40,
                    height: 40,
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.lime,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.forest, width: 2),
                      ),
                      child: const Icon(Symbols.my_location_rounded,
                          color: AppColors.forest, size: 20),
                    ),
                  ),
              ]),
            ],
          ),
        ),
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
              FadeSlideIn(
                delay: Motion.stagger(0, base: 150),
                child: Chip2(
                  label: _gpsLabel ?? 'GPS…',
                  icon: Symbols.my_location_rounded,
                  bg: Colors.white,
                  fg: AppColors.ink,
                  size: 10,
                  onTap: () => _locate(move: true),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                capped
                    ? 'Leaflet · ${inView.length}/${allGps.length} dans la vue · clusters (zoomez)'
                    : 'Leaflet · OpenStreetMap · ${inView.length}/${allGps.length} parcelle(s) GPS',
                style: jakarta(11, color: AppColors.muted),
              ),
            ]),
          ),
        ),
        Positioned(
          right: 14,
          top: MediaQuery.paddingOf(context).top + 150,
          child: Column(children: [
            FadeSlideIn(
              delay: Motion.stagger(0, base: 400),
              offset: const Offset(40, 0),
              child: Pressable(
                onTap: () => _locate(move: true),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Symbols.my_location_rounded,
                      color: AppColors.forest),
                ),
              ),
            ),
            const SizedBox(height: 6),
            FadeSlideIn(
              delay: Motion.stagger(1, base: 400),
              offset: const Offset(40, 0),
              child: Pressable(
                onTap: () => Get.toNamed(Routes.survey),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.lime,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Symbols.add_location_alt_rounded,
                      color: AppColors.forest),
                ),
              ),
            ),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: bottom - 20,
          child: const SizedBox.shrink(),
        ),
      ]),
    );
  }
}
