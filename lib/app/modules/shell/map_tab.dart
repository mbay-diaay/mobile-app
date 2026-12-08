import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../core/mapbox_config.dart';
import '../../data/mock_data.dart' show Plot;
import '../../routes/app_routes.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/layout.dart';
import '../../widgets/map_canvas.dart';
import 'shell.dart';

/// 13 · Carte — contours issus des parcelles session (lat/lng) + GPS appareil.
class MapTab extends StatefulWidget {
  const MapTab({super.key});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  static const _view = Size(324, 704);
  Position? _pos;
  String? _gpsLabel;

  @override
  void initState() {
    super.initState();
    unawaited(_locate());
  }

  Future<void> _locate() async {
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
    } catch (_) {
      if (mounted) setState(() => _gpsLabel = 'GPS indisponible');
    }
  }

  List<PlotShape> _shapesFromSession(SessionService s) {
    final plots = <Plot>[];
    for (final list in s.plots.values) {
      plots.addAll(list);
    }
    final withGps = plots.where((p) => p.lat != null && p.lng != null).toList();
    if (withGps.isEmpty) {
      // Pas de points API : conserver un plan de travail lisible + marqueur GPS.
      return const [
        PlotShape(
            [Offset(30, 200), Offset(120, 180), Offset(135, 260), Offset(45, 282)],
            fill: Color(0x730F3D2A),
            stroke: AppColors.forest),
      ];
    }

    final lats = withGps.map((p) => p.lat!).toList();
    final lngs = withGps.map((p) => p.lng!).toList();
    if (_pos != null) {
      lats.add(_pos!.latitude);
      lngs.add(_pos!.longitude);
    }
    final minLat = lats.reduce((a, b) => a < b ? a : b);
    final maxLat = lats.reduce((a, b) => a > b ? a : b);
    final minLng = lngs.reduce((a, b) => a < b ? a : b);
    final maxLng = lngs.reduce((a, b) => a > b ? a : b);
    final dLat = (maxLat - minLat).abs() < 1e-6 ? 0.002 : (maxLat - minLat);
    final dLng = (maxLng - minLng).abs() < 1e-6 ? 0.002 : (maxLng - minLng);

    Offset project(double lat, double lng) {
      final x = ((lng - minLng) / dLng) * (_view.width - 40) + 20;
      final y = (1 - (lat - minLat) / dLat) * (_view.height - 80) + 40;
      return Offset(x, y);
    }

    final shapes = <PlotShape>[];
    for (final p in withGps) {
      final c = project(p.lat!, p.lng!);
      final r = 18.0;
      shapes.add(PlotShape([
        Offset(c.dx - r, c.dy - r),
        Offset(c.dx + r, c.dy - r),
        Offset(c.dx + r, c.dy + r),
        Offset(c.dx - r, c.dy + r),
      ], fill: const Color(0x730F3D2A), stroke: AppColors.forest));
    }
    if (_pos != null) {
      final c = project(_pos!.latitude, _pos!.longitude);
      shapes.add(PlotShape([
        Offset(c.dx - 8, c.dy),
        Offset(c.dx, c.dy - 8),
        Offset(c.dx + 8, c.dy),
        Offset(c.dx, c.dy + 8),
      ], fill: AppColors.lime, stroke: AppColors.maroon));
    }
    return shapes;
  }

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    final bottom = ShellView.bottomInset(context);
    final shapes = _shapesFromSession(s);
    return StatusBarStyle(
      dark: false,
      child: Stack(children: [
        const MapGridBackground(),
        Positioned.fill(
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 3,
            child: AnimatedPlots(
                shapes: shapes,
                viewBox: _view,
                duration: const Duration(milliseconds: 1600)),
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
                  onTap: _locate,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                MapboxConfig.enabled
                    ? 'Tuiles Mapbox prêtes (MAPBOX_TOKEN) · plots GPS session.'
                    : 'Parcelles session (lat/lng) · GPS. Tuiles Mapbox : token Aldrich via --dart-define=MAPBOX_TOKEN (voir docs/STORE_ET_ALDRICH.md).',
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
                onTap: _locate,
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
