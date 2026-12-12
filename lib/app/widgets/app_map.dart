import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';

/// Centre des Niayes (Mboro), affiché tant qu'aucune position n'est connue.
const niayesCenter = LatLng(15.1482, -16.9614);

/// Fond de carte Leaflet par défaut (OpenStreetMap). Il demande du réseau : sans
/// connexion, les tracés restent visibles sur fond clair.
TileLayer appTileLayer() => TileLayer(
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'sn.mbaydiaay.mobile',
      maxNativeZoom: 19,
    );

/// Contour d'une parcelle (rempli dès 3 angles, simple trait avant).
List<Widget> plotContourLayers(List<LatLng> contour,
        {Color color = AppColors.forest, bool filled = true}) =>
    [
      if (filled && contour.length >= 3)
        PolygonLayer(polygons: [
          Polygon(
              points: contour,
              color: color.withValues(alpha: .25),
              borderColor: color,
              borderStrokeWidth: 3),
        ])
      else if (contour.length >= 2)
        PolylineLayer(polylines: [
          Polyline(points: contour, color: color, strokeWidth: 3),
        ]),
    ];

/// Carte Leaflet (flutter_map) de l'application. [fit] cadre la vue sur ces points.
class AppMap extends StatelessWidget {
  const AppMap({
    super.key,
    this.controller,
    this.fit = const [],
    this.fitPadding = const EdgeInsets.all(48),
    this.zoom = 12,
    this.layers = const [],
    this.interactive = true,
    this.onReady,
  });

  final MapController? controller;
  final List<LatLng> fit;
  final EdgeInsets fitPadding;
  final double zoom;
  final List<Widget> layers;
  final bool interactive;
  final VoidCallback? onReady;

  @override
  Widget build(BuildContext context) => FlutterMap(
        mapController: controller,
        options: MapOptions(
          initialCenter: fit.isEmpty ? niayesCenter : fit.first,
          initialZoom: zoom,
          initialCameraFit: fit.length < 2
              ? null
              : CameraFit.coordinates(
                  coordinates: fit, padding: fitPadding, maxZoom: 18),
          minZoom: 5,
          maxZoom: 20,
          backgroundColor: AppColors.mapBg,
          onMapReady: onReady,
          interactionOptions: InteractionOptions(
              flags: interactive
                  ? InteractiveFlag.all & ~InteractiveFlag.rotate
                  : InteractiveFlag.none),
        ),
        children: [
          appTileLayer(),
          ...layers,
          Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Text('© OpenStreetMap',
                  style: jakarta(9, color: AppColors.inkSoft)),
            ),
          ),
        ],
      );
}
