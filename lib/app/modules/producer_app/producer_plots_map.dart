import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../data/producer_catalog.dart';
import '../../data/producer_seed.dart';
import '../../services/api_client.dart';
import '../../services/producer_me_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/layout.dart';

/// Carte OSM des parcelles du producteur (seed GPS ou coords API si présentes).
class ProducerPlotsMapPage extends StatefulWidget {
  const ProducerPlotsMapPage({super.key});

  @override
  State<ProducerPlotsMapPage> createState() => _ProducerPlotsMapPageState();
}

class _ProducerPlotsMapPageState extends State<ProducerPlotsMapPage> {
  final _map = MapController();

  List<ProducerPlotMapPoint> points = const [];
  bool loading = true;
  String? error;
  bool seedMode = false;
  ProducerPlotMapPoint? selected;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final args = Get.arguments;
    if (args is Map && args['seed'] == true) {
      _applySeed();
      return;
    }
    if (args is List<ProducerPlotMapPoint>) {
      setState(() {
        points = List<ProducerPlotMapPoint>.from(args);
        loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll());
      return;
    }
    // Compte seed / aperçu sans argument explicite → catalogue GPS local.
    if (_isLocalSeedUser()) {
      _applySeed();
      return;
    }
    await _loadApi();
  }

  bool _isLocalSeedUser() {
    try {
      final session = Get.find<SessionService>();
      final id = session.producerUser.value?.id ?? '';
      return id == ProducerSeed.id ||
          id == 'seed-producer-push' ||
          id == 'preview';
    } catch (_) {
      return false;
    }
  }

  void _applySeed() {
    setState(() {
      seedMode = true;
      points = ProducerCatalog.plotMapPoints;
      loading = false;
      error = points.isEmpty ? 'Les parcelles démo n’ont pas de coordonnées.' : null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll());
  }

  Future<void> _loadApi() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final svc = Get.isRegistered<ProducerMeService>()
          ? Get.find<ProducerMeService>()
          : Get.put(ProducerMeService(), permanent: true);
      Map<String, dynamic>? summary;
      Map<String, dynamic>? stats;
      List<Map<String, dynamic>> apiPlots = const [];
      try {
        summary = await svc.summary().timeout(const Duration(seconds: 12));
      } catch (_) {}
      try {
        stats = await svc.stats().timeout(const Duration(seconds: 12));
      } catch (_) {}
      try {
        final producerId = await svc
            .resolveProducerId(summary: summary)
            .timeout(const Duration(seconds: 8));
        if (producerId != null && producerId.isNotEmpty) {
          apiPlots = await svc
              .plotsForProducer(producerId)
              .timeout(const Duration(seconds: 12));
        }
      } catch (_) {}

      final parsed = _extractPoints(summary, stats, apiPlots);
      if (!mounted) return;
      setState(() {
        points = parsed;
        loading = false;
        if (parsed.isEmpty) {
          error =
              'Aucune parcelle avec GPS pour l’instant. Dès qu’un relevé est lié à votre fiche, elle apparaîtra ici.';
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll());
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        error = e.userMessage;
        loading = false;
        points = const [];
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        error =
            'Impossible de charger la carte (délai dépassé ou réseau).';
        loading = false;
        points = const [];
      });
    }
  }

  List<ProducerPlotMapPoint> _extractPoints(
    Map<String, dynamic>? summary,
    Map<String, dynamic>? stats,
    List<Map<String, dynamic>> apiPlots,
  ) {
    final out = <ProducerPlotMapPoint>[];
    void absorb(dynamic raw) {
      if (raw is! List) return;
      for (final e in raw) {
        if (e is! Map) continue;
        final m = Map<String, dynamic>.from(e);
        final coords = _coordsOf(m);
        if (coords == null) continue;
        final code =
            '${m['code'] ?? m['plotCode'] ?? m['id'] ?? 'Parcelle'}'.trim();
        final label =
            '${m['crop'] ?? m['culture'] ?? m['label'] ?? m['name'] ?? m['landmark'] ?? code}'
                .trim();
        final ha = m['areaHa'] ?? m['ha'] ?? m['surfaceHa'] ?? m['declaredAreaHa'];
        out.add(ProducerPlotMapPoint(
          code: code.isEmpty ? 'Parcelle' : code,
          label: label.isEmpty ? code : label,
          lat: coords.$1,
          lng: coords.$2,
          village: m['village']?.toString() ??
              m['locality']?.toString() ??
              m['landmark']?.toString(),
          ha: ha is num ? ha.toDouble() : null,
        ));
      }
    }

    absorb(apiPlots);
    if (summary != null) {
      absorb(summary['plots']);
      absorb(summary['plotSummaries']);
      absorb(summary['parcels']);
    }
    if (stats != null) {
      absorb(stats['plots']);
      for (final key in ['cooperative', 'personnelle', 'personal', 'all']) {
        final scope = stats[key];
        if (scope is Map) absorb(scope['plots']);
      }
    }
    final seen = <String>{};
    return [
      for (final p in out)
        if (seen.add(p.code)) p,
    ];
  }

  (double, double)? _coordsOf(Map<String, dynamic> m) {
    num? lat = m['lat'] as num? ?? m['latitude'] as num?;
    num? lng = m['lng'] as num? ?? m['longitude'] as num? ?? m['lon'] as num?;
    final centroid = m['centroid'];
    if ((lat == null || lng == null) && centroid is Map) {
      lat ??= centroid['lat'] as num? ?? centroid['latitude'] as num?;
      lng ??= centroid['lng'] as num? ??
          centroid['longitude'] as num? ??
          centroid['lon'] as num?;
    }
    final geo = m['geometry'] ?? m['center'];
    if ((lat == null || lng == null) && geo is Map) {
      lat ??= geo['lat'] as num? ?? geo['latitude'] as num?;
      lng ??= geo['lng'] as num? ??
          geo['longitude'] as num? ??
          geo['lon'] as num?;
      final coords = geo['coordinates'];
      // GeoJSON Point : [lng, lat]
      if ((lat == null || lng == null) && coords is List && coords.length >= 2) {
        final a = coords[0];
        final b = coords[1];
        if (a is num && b is num) {
          lng ??= a;
          lat ??= b;
        }
      }
    }
    if (lat == null || lng == null) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return (lat.toDouble(), lng.toDouble());
  }

  void _fitAll() {
    if (points.isEmpty) return;
    try {
      if (points.length == 1) {
        _map.move(LatLng(points.first.lat, points.first.lng), 15);
        return;
      }
      final bounds = LatLngBounds.fromPoints([
        for (final p in points) LatLng(p.lat, p.lng),
      ]);
      _map.fitCamera(
        CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(48)),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          leading: IconButton(
            onPressed: Get.back,
            icon: const Icon(Symbols.arrow_back_rounded),
          ),
          title: Text('Carte des parcelles', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
          actions: [
            if (!seedMode)
              IconButton(
                onPressed: loading ? null : _loadApi,
                icon: const Icon(Symbols.refresh_rounded),
              ),
          ],
        ),
        body: loading
            ? Column(
                children: [
                  const Expanded(
                    child: Center(
                      child:
                          CircularProgressIndicator(color: AppColors.forest),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                    child: Text(
                      'Chargement de la carte… Vous pouvez revenir en arrière.',
                      textAlign: TextAlign.center,
                      style: jakarta(12.5, color: AppColors.muted),
                    ),
                  ),
                ],
              )
            : points.isEmpty
                ? EmptyState(
                    icon: Symbols.map_rounded,
                    title: 'Aucune position GPS',
                    subtitle: error ??
                        (seedMode
                            ? 'Les parcelles démo n’ont pas de coordonnées.'
                            : 'L’API ne fournit pas encore de coordonnées pour vos parcelles.'),
                    actionLabel: 'Retour',
                    onAction: Get.back,
                  )
                : Stack(children: [
                    Positioned.fill(
                      child: FlutterMap(
                        mapController: _map,
                        options: MapOptions(
                          initialCenter: LatLng(
                              points.first.lat, points.first.lng),
                          initialZoom: 13,
                          minZoom: 5,
                          maxZoom: 19,
                          interactionOptions: const InteractionOptions(
                            flags: InteractiveFlag.all &
                                ~InteractiveFlag.rotate,
                          ),
                          onMapReady: _fitAll,
                        ),
                        children: [
                          TileLayer(
                            urlTemplate:
                                'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'sn.mbaydiaay.mobile',
                            maxNativeZoom: 19,
                          ),
                          MarkerLayer(markers: [
                            for (final p in points)
                              Marker(
                                point: LatLng(p.lat, p.lng),
                                width: 44,
                                height: 44,
                                child: Pressable(
                                  onTap: () =>
                                      setState(() => selected = p),
                                  child: Container(
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: selected?.code == p.code
                                          ? AppColors.lime
                                          : AppColors.forest,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: Colors.white, width: 2),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x33000000),
                                          blurRadius: 8,
                                          offset: Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      Symbols.agriculture_rounded,
                                      size: 22,
                                      color: selected?.code == p.code
                                          ? AppColors.forest
                                          : AppColors.lime,
                                    ),
                                  ),
                                ),
                              ),
                          ]),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 14,
                      right: 14,
                      top: 10,
                      child: FadeSlideIn(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x22000000),
                                blurRadius: 12,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Text(
                            seedMode
                                ? 'Démo · ${points.length} parcelle(s) GPS · OpenStreetMap'
                                : '${points.length} parcelle(s) avec GPS · OpenStreetMap',
                            style: jakarta(12, weight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                    if (selected != null)
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: 24 + MediaQuery.paddingOf(context).bottom,
                        child: FadeSlideIn(
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppColors.forest,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(selected!.code,
                                        style: jakarta(12,
                                            color: AppColors.lime,
                                            weight: FontWeight.w700)),
                                    const SizedBox(height: 2),
                                    Text(selected!.label,
                                        style: jakarta(16,
                                            weight: FontWeight.w800,
                                            color: Colors.white)),
                                    Text(
                                      [
                                        if (selected!.village != null)
                                          selected!.village!,
                                        if (selected!.ha != null)
                                          '${selected!.ha!.toStringAsFixed(2).replaceAll('.', ',')} ha',
                                      ].join(' · '),
                                      style: jakarta(12,
                                          color: AppColors.white(.7)),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () =>
                                    setState(() => selected = null),
                                icon: const Icon(Symbols.close_rounded,
                                    color: Colors.white),
                              ),
                            ]),
                          ),
                        ),
                      ),
                  ]),
      ),
    );
  }
}
