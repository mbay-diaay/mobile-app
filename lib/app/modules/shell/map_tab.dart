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
class MapTab extends StatefulWidget {
  const MapTab({super.key});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  static const _defaultCenter = LatLng(14.7167, -17.4677); // Dakar
  final _map = MapController();
  Position? _pos;
  String? _gpsLabel;

  @override
  void initState() {
    super.initState();
    unawaited(_locate(move: true));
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
    final plots = _plotsWithGps(s);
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
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'sn.mbaydiaay.mobile',
                maxNativeZoom: 19,
              ),
              MarkerLayer(markers: [
                for (final p in plots)
                  Marker(
                    point: LatLng(p.lat!, p.lng!),
                    width: 36,
                    height: 36,
                    child: const Icon(Symbols.agriculture_rounded,
                        color: AppColors.forest, size: 28),
                  ),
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
                'Leaflet · OpenStreetMap · ${plots.length} parcelle(s) GPS',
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
