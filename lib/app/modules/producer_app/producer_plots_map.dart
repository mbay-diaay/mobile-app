import 'dart:async';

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
import '../../services/offline.dart';
import '../../services/producer_me_service.dart';
import '../../services/session_service.dart';
import '../producer_space/my_plots.dart';
import '../producer_space/space_data.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_map.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/layout.dart';

/// Carte des parcelles producteur — même stack que [MapTab] (flutter_map, fond OpenStreetMap).
///
/// Pas de spinner plein écran bloquant : seed instantané, API en arrière-plan avec
/// délai global, empty state clair + retour toujours visible.
class ProducerPlotsMapPage extends StatefulWidget {
  const ProducerPlotsMapPage({super.key});

  @override
  State<ProducerPlotsMapPage> createState() => _ProducerPlotsMapPageState();
}

class _ProducerPlotsMapPageState extends State<ProducerPlotsMapPage> {
  /// Centre Niayes (Mboro) — aligné catalogue seed.
  static const _defaultCenter = LatLng(15.1482, -16.9614);
  static const _bootDeadline = Duration(seconds: 10);

  final _map = MapController();
  int _bootGen = 0;

  List<ProducerPlotMapPoint> points = const [];
  bool loading = false;
  String? error;
  bool seedMode = false;
  bool ready = false;
  ProducerPlotMapPoint? selected;

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  @override
  void dispose() {
    _bootGen++;
    _map.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    final gen = ++_bootGen;
    final args = Get.arguments;

    if (args is List<ProducerPlotMapPoint>) {
      _showPoints(List<ProducerPlotMapPoint>.from(args), seed: false);
      return;
    }

    final wantSeed =
        (args is Map && args['seed'] == true) || _isLocalSeedUser();
    if (wantSeed) {
      _applySeed();
      return;
    }

    // Compte API : fond de carte immédiat + délai global (plus de spinner infini).
    setState(() {
      loading = true;
      error = null;
      ready = false;
      points = const [];
    });
    if (appOffline) {
      await _showLocalPlots(gen);
      return;
    }
    try {
      await _loadApi(gen).timeout(_bootDeadline);
    } on TimeoutException {
      if (!mounted || gen != _bootGen) return;
      if (points.isEmpty) {
        await _showLocalPlots(gen);
        return;
      }
      setState(() {
        loading = false;
        ready = true;
      });
    } catch (_) {
      if (!mounted || gen != _bootGen) return;
      if (points.isEmpty) {
        await _showLocalPlots(gen);
        return;
      }
      setState(() {
        loading = false;
        ready = true;
      });
    }
  }

  Future<void> _showLocalPlots(int gen) async {
    if (!Get.isRegistered<SessionService>()) {
      if (!mounted || gen != _bootGen) return;
      setState(() {
        loading = false;
        ready = true;
        error = 'offline.neverLoaded'.tr;
      });
      return;
    }
    await Get.find<SessionService>().restoreProducerSpace();
    if (!mounted || gen != _bootGen) return;
    final local = <ProducerPlotMapPoint>[
      for (final p in Get.find<SessionService>().plotsOf(MyPlots.owner()))
        if (p.lat != null && p.lng != null)
          ProducerPlotMapPoint(
            code: p.code,
            label: p.title,
            lat: p.lat!,
            lng: p.lng!,
            ha: p.areaHa,
          ),
    ];
    _showPoints(local, seed: false);
    if (local.isEmpty && mounted) {
      final space = Get.isRegistered<ProducerSpace>()
          ? Get.find<ProducerSpace>()
          : Get.put(ProducerSpace());
      if (!space.loadedOnce.value) await space.load();
      if (!mounted || gen != _bootGen) return;
      setState(() {
        error = space.hasReadableData
            ? 'Pas encore de GPS. Le technicien doit relever vos parcelles.'
            : 'offline.neverLoaded'.tr;
      });
    }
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
    final pts = ProducerCatalog.plotMapPoints;
    setState(() {
      seedMode = true;
      loading = false;
      ready = true;
      points = pts;
      error = pts.isEmpty
          ? 'Pas encore de GPS. Le technicien doit relever vos parcelles.'
          : null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll());
  }

  void _showPoints(List<ProducerPlotMapPoint> pts, {required bool seed}) {
    setState(() {
      seedMode = seed;
      points = pts;
      loading = false;
      ready = true;
      error = pts.isEmpty
          ? 'Pas encore de GPS. Le technicien doit relever vos parcelles.'
          : null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll());
  }

  Future<void> _loadApi(int gen) async {
    if (!mounted || gen != _bootGen) return;
    setState(() {
      loading = true;
      error = null;
      seedMode = false;
    });
    try {
      final svc = Get.isRegistered<ProducerMeService>()
          ? Get.find<ProducerMeService>()
          : Get.put(ProducerMeService(), permanent: true);

      // Appels en parallèle (comme une carte qui ne bloque pas l’UI tech).
      final summaryFut = svc
          .summary()
          .then<Map<String, dynamic>?>((v) => v, onError: (_) => null);
      final statsFut = svc
          .stats()
          .then<Map<String, dynamic>?>((v) => v, onError: (_) => null);

      final settled = await Future.wait([summaryFut, statsFut]);
      if (!mounted || gen != _bootGen) return;
      final summary = settled[0];
      final stats = settled[1];

      List<Map<String, dynamic>> apiPlots = const [];
      try {
        final producerId = await svc.resolveProducerId(summary: summary);
        if (producerId != null && producerId.isNotEmpty) {
          apiPlots = await svc.plotsForProducer(producerId);
        }
      } catch (e) {
        debugPrint('[ERROR][ProducerPlotsMap.plots] $e');
      }

      if (!mounted || gen != _bootGen) return;
      final parsed = _extractPoints(summary, stats, apiPlots);
      setState(() {
        points = parsed;
        loading = false;
        ready = true;
        if (parsed.isEmpty) {
          error =
              'Pas encore de GPS. Le technicien doit relever vos parcelles.';
        } else {
          error = null;
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll());
    } on ApiException catch (e) {
      if (!mounted || gen != _bootGen) return;
      await _showLocalPlots(gen);
      if (mounted && points.isEmpty) {
        setState(() => error = e.userMessage);
      }
    } catch (_) {
      if (!mounted || gen != _bootGen) return;
      await _showLocalPlots(gen);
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
        final ha = _asNum(
            m['areaHa'] ?? m['ha'] ?? m['surfaceHa'] ?? m['declaredAreaHa']);
        out.add(ProducerPlotMapPoint(
          code: code.isEmpty ? 'Parcelle' : code,
          label: label.isEmpty ? code : label,
          lat: coords.$1,
          lng: coords.$2,
          village: m['village']?.toString() ??
              m['locality']?.toString() ??
              m['landmark']?.toString(),
          ha: ha?.toDouble(),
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
    num? lat = _asNum(m['lat'] ?? m['latitude']);
    num? lng = _asNum(m['lng'] ?? m['longitude'] ?? m['lon']);
    final centroid = m['centroid'];
    if ((lat == null || lng == null) && centroid is Map) {
      lat ??= _asNum(centroid['lat'] ?? centroid['latitude']);
      lng ??=
          _asNum(centroid['lng'] ?? centroid['longitude'] ?? centroid['lon']);
    }
    final geo = m['geometry'] ?? m['center'];
    if ((lat == null || lng == null) && geo is Map) {
      lat ??= _asNum(geo['lat'] ?? geo['latitude']);
      lng ??= _asNum(geo['lng'] ?? geo['longitude'] ?? geo['lon']);
      final coords = geo['coordinates'];
      // GeoJSON Point : [lng, lat]
      if ((lat == null || lng == null) &&
          coords is List &&
          coords.length >= 2) {
        final a = _asNum(coords[0]);
        final b = _asNum(coords[1]);
        if (a != null && b != null) {
          lng ??= a;
          lat ??= b;
        }
      }
    }
    if (lat == null || lng == null) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return (lat.toDouble(), lng.toDouble());
  }

  /// Accepte num ou string JSON (« 15.14 ») — évite le crash `String is not num?`.
  num? _asNum(dynamic v) {
    if (v == null) return null;
    if (v is num) return v;
    if (v is String) return num.tryParse(v.trim().replaceAll(',', '.'));
    return null;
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
    } catch (_) {
      // Carte pas encore prête : le cadrage sera retenté au prochain affichage.
    }
  }

  LatLng get _center {
    if (points.isNotEmpty) return LatLng(points.first.lat, points.first.lng);
    return _defaultCenter;
  }

  @override
  Widget build(BuildContext context) {
    final showEmpty = ready && points.isEmpty && !loading;
    final showMap = points.isNotEmpty;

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
                onPressed: loading ? null : () => unawaited(_boot()),
                icon: const Icon(Symbols.refresh_rounded),
              ),
          ],
        ),
        body: showEmpty
            ? EmptyState(
                icon: Symbols.map_rounded,
                title: 'Pas encore de GPS',
                subtitle: error ??
                    'Le technicien doit relever vos parcelles pour les afficher ici.',
                actionLabel: 'Retour',
                onAction: Get.back,
              )
            : showMap
                ? _buildMap(context)
                : _buildBooting(context),
      ),
    );
  }

  Widget _buildBooting(BuildContext context) {
    // Pendant le fetch API : fond de carte + pastille, pas un spinner isolé.
    return Stack(children: [
      Positioned.fill(
        child: FlutterMap(
          mapController: _map,
          options: const MapOptions(
            initialCenter: _defaultCenter,
            initialZoom: 11,
            minZoom: 5,
            maxZoom: 19,
            interactionOptions: InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
          ),
          children: [
            appTileLayer(),
          ],
        ),
      ),
      Positioned(
        left: 14,
        right: 14,
        top: 10,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
          child: Row(children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: AppColors.forest,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Chargement des parcelles GPS…',
                style: jakarta(12.5, weight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: Get.back,
              child: Text('Retour',
                  style: jakarta(12,
                      weight: FontWeight.w800, color: AppColors.forest)),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _buildMap(BuildContext context) {
    return Stack(children: [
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
            onMapReady: _fitAll,
          ),
          children: [
            appTileLayer(),
            MarkerLayer(markers: [
              for (final p in points)
                Marker(
                  point: LatLng(p.lat, p.lng),
                  width: 44,
                  height: 44,
                  child: Pressable(
                    onTap: () => setState(() => selected = p),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected?.code == p.code
                            ? AppColors.lime
                            : AppColors.forest,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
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
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                  ? 'Démo · ${points.length} parcelle(s) GPS'
                  : '${points.length} parcelle(s) avec GPS',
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(selected!.code,
                          style: jakarta(12,
                              color: AppColors.lime, weight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(selected!.label,
                          style: jakarta(16,
                              weight: FontWeight.w800, color: Colors.white)),
                      Text(
                        [
                          if (selected!.village != null) selected!.village!,
                          if (selected!.ha != null)
                            '${selected!.ha!.toStringAsFixed(2).replaceAll('.', ',')} ha',
                        ].join(' · '),
                        style: jakarta(12, color: AppColors.white(.7)),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => selected = null),
                  icon: const Icon(Symbols.close_rounded, color: Colors.white),
                ),
              ]),
            ),
          ),
        ),
    ]);
  }
}
