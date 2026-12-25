import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:maps_toolkit/maps_toolkit.dart' as geo;
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/niayes.dart';
import '../../core/app_theme.dart';
import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../services/parcel_sample.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_map.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';

/// Repère local du relevé : 3 unités = 1 m.
/// Les mesures affichées (distances, surface) sont, elles, calculées sur la sphère
/// terrestre par maps_toolkit, à partir des coordonnées GPS des angles.
const double _unitsPerMeter = 3;

String _fmtM(double m) => m < 10
    ? '${m.toStringAsFixed(1).replaceAll('.', ',')} m'
    : '${m.round()} m';

/// 14 · 15 · 16a · 16 — relevé d'une parcelle, façon app « Mesures » d'iPhone.
///
/// La caméra arrière s'affiche en plein écran avec un réticule central : le
/// technicien marche jusqu'à chaque angle du champ, le vise et touche « + ».
/// Les angles sont posés au GPS réel (la réalité augmentée dérive sur des
/// hectares) ; la distance depuis le dernier angle s'affiche en direct.
/// L'onglet « Plan » montre le contour vu du dessus. Près du premier angle, le
/// réticule s'y aimante pour fermer. Signal faible (écran 15) : moyenne de
/// 5 mesures ; contour qui se croise (écran 16) : détecté à la pose.
class SurveyController extends GetxController {
  final Producer owner = (Get.arguments as Producer?) ?? MockData.producers[8];
  final String plotCode = Get.find<SessionService>().nextPlotCode();
  final String plotClientId = Get.find<SessionService>().newPlotClientId();

  final points = <Offset>[].obs;
  final cursor = Offset.zero.obs;
  final accuracy = 99.0.obs; // en mètres
  final locating = true.obs;
  final closed = false.obs;
  final crossed = false.obs;
  final crossPoint = Rxn<Offset>();
  final measuring = 0.obs; // 0 = inactif, 1..5 = mesure en cours

  /// Relevé automatique : les points se posent seuls en marchant le long du champ.
  final autoTrack = false.obs;
  static const _autoStepUnits = 8.0 * _unitsPerMeter; // un point tous les 8 m

  /// Localisation impossible (service coupé, accès refusé…) : message à l'écran.
  final gpsProblem = RxnString();
  bool _serviceOff = false;

  /// Vue plein écran : caméra (par défaut) ou plan vu du dessus.
  final showPlan = false.obs;
  final cameraOk = true.obs;

  /// Nombre d'angles conservés si l'on reprend après un croisement.
  int crossedAt = 0;

  static const weakAbove = 8.0; // m
  static const _snapUnits = 12.0; // 4 m

  StreamSubscription<Position>? _gps;
  Position? _origin;
  double _lat0 = 0, _lng0 = 0;
  final _samples = <Offset>[];

  bool get weak => accuracy.value > weakAbove;

  /// Première position GPS reçue : le repère local est ancré sur la carte.
  bool get located => _origin != null;
  bool get snapping =>
      points.length >= 3 &&
      !closed.value &&
      !crossed.value &&
      (cursor.value - points.first).distance < _snapUnits;
  bool get canAdd =>
      gpsProblem.value == null &&
      !locating.value &&
      !crossed.value &&
      !closed.value &&
      !weak &&
      measuring.value == 0;
  bool get canFinish =>
      points.length >= 3 && !crossed.value && !weak && measuring.value == 0;

  /// Repère local → latitude/longitude (inverse de [_onFix]).
  geo.LatLng _geo(Offset u) {
    final m = u / _unitsPerMeter;
    return geo.LatLng(_lat0 - m.dy / 110540,
        _lng0 + m.dx / (111320 * math.cos(_lat0 * math.pi / 180)));
  }

  /// Distance réelle en mètres entre deux positions.
  double meters(Offset a, Offset b) =>
      geo.SphericalUtil.computeDistanceBetween(_geo(a), _geo(b)).toDouble();

  /// Point central du contour (moyenne des angles), seul repère que l'API enregistre.
  geo.LatLng? get _center {
    if (points.isEmpty) return null;
    final g = points.map(_geo).toList();
    return geo.LatLng(g.fold(0.0, (a, p) => a + p.latitude) / g.length,
        g.fold(0.0, (a, p) => a + p.longitude) / g.length);
  }

  /// Surface en hectares, sur la sphère terrestre.
  double get area => points.length < 3
      ? 0
      : geo.SphericalUtil.computeArea(points.map(_geo).toList()) / 10000;

  /// Distance (m) entre la position et le premier angle.
  double get toFirst => points.isEmpty ? 0 : meters(cursor.value, points.first);

  /// Périmètre en mètres (contour fermé dès 3 angles).
  double get perimeter {
    if (points.length < 2) return 0;
    final path = points.map(_geo).toList();
    if (points.length >= 3) path.add(path.first);
    return geo.SphericalUtil.computeLength(path).toDouble();
  }

  /// Pas de caméra (simulateur, accès refusé) : on reste sur le plan.
  void cameraUnavailable() {
    if (!cameraOk.value) return;
    cameraOk.value = false;
    showPlan.value = true;
    showToast('Caméra indisponible · affichage du plan',
        icon: Symbols.no_photography_rounded);
  }

  /// Méthode choisie au départ : 0 caméra, 1 plan, null = écran de choix.
  /// (La saisie manuelle n'est pas un mode : elle ouvre sa fiche puis enregistre.)
  final mode = Rxn<int>();

  /// Retour à l'écran de choix (par exemple quand le GPS est inutilisable).
  void backToPicker() {
    _gps?.cancel();
    gpsProblem.value = null;
    clear();
    mode.value = null;
  }

  /// Choix du départ. Caméra et plan démarrent le GPS ; la saisie manuelle ouvre sa fiche
  /// et, si on l'abandonne, on reste sur l'écran de choix.
  Future<void> choose(int m) async {
    if (m == 2) return openManual();
    showPlan.value = m == 1;
    mode.value = m;
    startGps();
  }

  // ───────── GPS

  /// Réglages GPS par plateforme : précision maximale, une position par seconde.
  static LocationSettings get _locationSettings =>
      switch (defaultTargetPlatform) {
        TargetPlatform.android => AndroidSettings(
            accuracy: LocationAccuracy.best,
            intervalDuration: const Duration(seconds: 1)),
        TargetPlatform.iOS => AppleSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            activityType: ActivityType.fitness,
            pauseLocationUpdatesAutomatically: false,
          ),
        _ => const LocationSettings(accuracy: LocationAccuracy.best),
      };

  Future<void> startGps() async {
    gpsProblem.value = null;
    locating.value = true;
    try {
      _serviceOff = !await Geolocator.isLocationServiceEnabled();
      if (_serviceOff) {
        return _problem('La localisation du téléphone est désactivée.');
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return _problem("Mbay Diaay n'a pas accès à la position du téléphone.");
      }
    } catch (e) {
      debugPrint("[ERROR][Survey.startGps] $e");
      return _problem('GPS indisponible sur ce téléphone.');
    }
    if (isClosed) return;
    await _gps?.cancel();
    _gps = Geolocator.getPositionStream(locationSettings: _locationSettings)
        .listen(_onFix,
            onError: (_) => _problem('Le signal GPS a été interrompu.'));
  }

  void _problem(String message) {
    locating.value = false;
    measuring.value = 0;
    _samples.clear();
    gpsProblem.value = message;
  }

  /// Ouvre les réglages de localisation (service coupé) ou ceux de l'app (accès refusé).
  Future<void> openSettings() => _serviceOff
      ? Geolocator.openLocationSettings()
      : Geolocator.openAppSettings();

  /// Position GPS → repère local en unités (x vers l'est, y vers le sud).
  void _onFix(Position p) {
    final o = _origin ??= p;
    _lat0 = o.latitude;
    _lng0 = o.longitude;
    final dx = (p.longitude - o.longitude) *
        111320 *
        math.cos(o.latitude * math.pi / 180);
    final dy = -(p.latitude - o.latitude) * 110540;
    final w = Offset(dx, dy) * _unitsPerMeter;
    cursor.value = w;
    accuracy.value = p.accuracy;
    locating.value = false;
    gpsProblem.value = null;
    if (autoTrack.value) _trackStep();
    if (measuring.value > 0) {
      _samples.add(w);
      if (_samples.length >= 5) {
        final avg =
            _samples.reduce((a, b) => a + b) / _samples.length.toDouble();
        _samples.clear();
        measuring.value = 0;
        showToast('Moyenne de 5 mesures enregistrée',
            icon: Symbols.my_location_rounded);
        _place(avg);
      } else {
        measuring.value = _samples.length + 1;
      }
    }
  }

  // ───────── Actions

  void toggleAutoTrack() {
    if (closed.value || crossed.value) return;
    autoTrack.value = !autoTrack.value;
    HapticFeedback.selectionClick();
    showToast(
        autoTrack.value
            ? 'Faites le tour du champ : les points se posent seuls.'
            : 'Relevé automatique arrêté.',
        icon: Symbols.directions_walk_rounded);
    if (autoTrack.value) _trackStep();
  }

  /// Un point tous les 8 m parcourus ; de retour au départ, le contour se ferme.
  void _trackStep() {
    if (weak || closed.value || crossed.value) return;
    if (points.isEmpty) return _place(cursor.value);
    final walkedBack = points.length >= 4 &&
        (cursor.value - points.first).distance < _snapUnits;
    if (walkedBack) {
      _close();
    } else if ((cursor.value - points.last).distance >= _autoStepUnits) {
      _place(cursor.value);
    }
    if (closed.value || crossed.value) autoTrack.value = false;
  }

  void addPoint() {
    if (!canAdd) return;
    if (snapping) return _close();
    _place(cursor.value);
  }

  void _place(Offset p) {
    final hit =
        points.length >= 2 ? _crossing(points.last, p, closing: false) : null;
    points.add(p);
    if (hit != null) return _markCrossed(points.length - 1, hit);
    HapticFeedback.mediumImpact();
  }

  void _close() {
    final hit = _crossing(points.last, points.first, closing: true);
    if (hit != null) return _markCrossed(points.length, hit);
    closed.value = true;
    HapticFeedback.heavyImpact();
  }

  void _markCrossed(int keep, Offset at) {
    crossedAt = keep;
    crossPoint.value = at;
    crossed.value = true;
    HapticFeedback.heavyImpact();
  }

  /// Premier croisement du segment [a, b] avec les côtés déjà tracés (hors côtés voisins).
  Offset? _crossing(Offset a, Offset b, {required bool closing}) {
    final n = points.length;
    for (var i = 0; i < n - 2; i++) {
      if (closing && i == 0) continue;
      final x = _intersect(a, b, points[i], points[i + 1]);
      if (x != null) return x;
    }
    return null;
  }

  static Offset? _intersect(Offset p, Offset p2, Offset q, Offset q2) {
    final r = p2 - p, s = q2 - q;
    final den = r.dx * s.dy - r.dy * s.dx;
    if (den.abs() < 1e-9) return null;
    final qp = q - p;
    final t = (qp.dx * s.dy - qp.dy * s.dx) / den;
    final u = (qp.dx * r.dy - qp.dy * r.dx) / den;
    const e = 1e-6;
    if (t <= e || t >= 1 - e || u <= e || u >= 1 - e) return null;
    return p + r * t;
  }

  /// Signal faible : 5 positions GPS, puis l'angle est posé à leur moyenne.
  void measureFive() {
    if (measuring.value > 0 || gpsProblem.value != null) return;
    _samples.clear();
    measuring.value = 1;
  }

  void undo() {
    if (crossed.value) return resume();
    if (closed.value) {
      closed.value = false;
      return;
    }
    if (points.isEmpty) return;
    points.removeLast();
    HapticFeedback.lightImpact();
  }

  void clear() {
    _samples.clear();
    measuring.value = 0;
    points.clear();
    closed.value = false;
    crossed.value = false;
    crossPoint.value = null;
  }

  void resume() {
    points.assignAll(points.take(crossedAt).toList());
    crossed.value = false;
    crossPoint.value = null;
    closed.value = false;
  }

  /// Saisie directe longueur × largeur, si la caméra ou le GPS manque.
  Future<void> openManualSize() => _manualSize();

  /// Saisie manuelle (secours sans GPS) : longueur × largeur en mètres, pour un
  /// champ rectangulaire. La parcelle est marquée « Surface déclarée ».
  Future<void> openManual() async {
    final mode = await Get.bottomSheet<String>(
      const _ModeSheet(),
      barrierColor: const Color(0x8C0A140F),
      enterBottomSheetDuration: const Duration(milliseconds: 380),
    );
    if (mode == 'points') return _manualPoints();
    if (mode == 'size') return _manualSize();
  }

  /// Saisie de points : latitude et longitude de chaque angle (« Me localiser » remplit
  /// avec le GPS). La surface est calculée sur la sphère à partir de ces points.
  Future<void> _manualPoints() async {
    final entry =
        await Get.bottomSheet<({List<geo.LatLng> points, bool estimated})>(
      const _PointsSheet(),
      isScrollControlled: true,
      barrierColor: const Color(0x8C0A140F),
      enterBottomSheetDuration: const Duration(milliseconds: 420),
    );
    if (entry == null || entry.points.length < 3) return;
    final pts = entry.points;
    final ha = geo.SphericalUtil.computeArea(pts) / 10000;
    final lat = pts.fold(0.0, (a, p) => a + p.latitude) / pts.length;
    final lng = pts.fold(0.0, (a, p) => a + p.longitude) / pts.length;
    final plot = Plot(
        plotCode,
        '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
        'Cultures à déclarer',
        entry.estimated ? 'Surface estimée' : 'Points saisis',
        entry.estimated ? AppColors.amberSoft : AppColors.blueSoft,
        entry.estimated ? AppColors.amberInk : AppColors.blueInk,
        areaHa: ha,
        lat: lat,
        lng: lng,
        clientId: plotClientId);
    // Points générés : ce n'est pas un contour relevé, seuls la surface et le centre partiront.
    _showDone(plot, contour: pts, estimated: entry.estimated);
  }

  /// Saisie de la longueur et de la largeur (champ rectangulaire).
  Future<void> _manualSize() async {
    final size = await Get.bottomSheet<Size>(
      const _ManualSheet(),
      isScrollControlled: true,
      barrierColor: const Color(0x8C0A140F),
      enterBottomSheetDuration: const Duration(milliseconds: 420),
    );
    if (size == null) return;
    final l = size.width, w = size.height;
    final ha = l * w / 10000;
    final plot = Plot(
        plotCode,
        '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
        'Cultures à déclarer',
        'Surface déclarée',
        AppColors.amberSoft,
        AppColors.amberInk,
        areaHa: ha,
        clientId: plotClientId);
    // Sans GPS, on dessine une forme locale : aucune position inventée n'est gardée.
    final fix = _origin;
    final corners = await _testCorners(
        ha, fix == null ? null : LatLng(fix.latitude, fix.longitude));
    _showDone(
        fix == null
            ? plot
            : plot.copyWith(
                lat: corners.fold<double>(0, (sum, c) => sum + c.latitude) /
                    corners.length,
                lng: corners.fold<double>(0, (sum, c) => sum + c.longitude) /
                    corners.length),
        contour: [for (final c in corners) geo.LatLng(c.latitude, c.longitude)],
        estimated: true);
  }

  /// Ouvre l'écran de vérification. Rien n'est enregistré avant la validation.
  void _showDone(Plot plot,
      {List<geo.LatLng> contour = const [], bool estimated = false}) {
    Get.offNamed(Routes.surveyDone, arguments: {
      'owner': owner,
      'plot': plot,
      'contour': [
        for (final point in contour) LatLng(point.latitude, point.longitude)
      ],
      'estimated': estimated,
    });
  }

  Future<void> finish() async {
    if (!canFinish) return;
    if (!closed.value) {
      final hit = _crossing(points.last, points.first, closing: true);
      if (hit != null) return _markCrossed(points.length, hit);
    }
    final ha = area;
    final plot = Plot(
        plotCode,
        '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
        'Cultures à déclarer',
        'Relevée',
        AppColors.blueSoft,
        AppColors.blueInk,
        areaHa: ha,
        lat: _center?.latitude,
        lng: _center?.longitude,
        clientId: plotClientId);
    _showDone(plot, contour: points.map(_geo).toList());
  }

  /// Consigne affichée en haut, comme « Déplacez l'iPhone… » dans Mesures.
  (IconData, String) get hint {
    final n = points.length;
    if (gpsProblem.value != null) {
      return (Symbols.location_off_rounded, 'Position indisponible');
    }
    if (locating.value) {
      return (Symbols.satellite_alt_rounded, 'Recherche du signal GPS…');
    }
    if (crossed.value) {
      return (Symbols.warning_rounded, 'Le contour se croise');
    }
    if (closed.value) {
      return (
        Symbols.check_circle_rounded,
        'Contour fermé · touchez ✓ pour enregistrer'
      );
    }
    if (measuring.value > 0) {
      return (
        Symbols.my_location_rounded,
        'Mesure ${measuring.value} / 5… restez immobile'
      );
    }
    if (weak) {
      return (
        Symbols.gps_off_rounded,
        'GPS imprécis (± ${accuracy.value.round()} m)'
      );
    }
    if (snapping) {
      return (Symbols.join_rounded, 'Touchez + pour fermer le contour');
    }
    if (n == 0) {
      return (Symbols.flag_rounded, 'Au premier angle, touchez +');
    }
    return (
      Symbols.directions_walk_rounded,
      "Allez à l'angle ${n + 1}, puis touchez +"
    );
  }

  @override
  void onClose() {
    _gps?.cancel();
    super.onClose();
  }
}

// ───────────────────────────── Vue

class SurveyView extends GetView<SurveyController> {
  const SurveyView({super.key});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final top = MediaQuery.paddingOf(context).top;
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: _ground,
        body: Stack(children: [
          // Caméra en direct (par défaut) ou plan vu du dessus.
          Positioned.fill(
            child: Obx(() => AnimatedSwitcher(
                  duration: Motion.medium,
                  child: c.mode.value == null
                      ? const SizedBox.shrink(key: ValueKey('none'))
                      : c.showPlan.value
                          ? _PlanMap(key: const ValueKey('plan'), c: c)
                          : _CameraView(key: const ValueKey('cam'), c: c),
                )),
          ),
          // Haut : fermer · précision GPS · effacer, puis la consigne.
          Positioned(
            top: top + 8,
            left: 14,
            right: 14,
            child: FadeSlideIn(
              offset: Offset.zero,
              child: Column(children: [
                Row(children: [
                  _Glass(
                      onTap: Get.back,
                      child: const Sym(Symbols.close_rounded,
                          color: Colors.white)),
                  const Spacer(),
                  Obx(() => _Glass(
                        pill: true,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          PulseDot(
                              color: c.locating.value || c.weak
                                  ? AppColors.orange
                                  : AppColors.green,
                              size: 7),
                          const SizedBox(width: 6),
                          Text(
                              c.locating.value
                                  ? 'GPS…'
                                  : 'GPS ± ${c.accuracy.value.round()} m',
                              style: jakarta(12,
                                  weight: FontWeight.w700,
                                  color: Colors.white)),
                        ]),
                      )),
                  const Spacer(),
                  Obx(() => Visibility(
                        visible: c.points.isNotEmpty,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: _Glass(
                          onTap: c.undo,
                          child: const Sym(Symbols.undo_rounded,
                              color: Colors.white),
                        ),
                      )),
                ]),
                const SizedBox(height: 14),
                Obx(() {
                  final (icon, text) = c.hint;
                  return AnimatedSwitcher(
                    duration: Motion.medium,
                    transitionBuilder: (w, a) => FadeTransition(
                      opacity: a,
                      child: ScaleTransition(
                          scale: Tween(begin: .9, end: 1.0).animate(a),
                          child: w),
                    ),
                    child: _Glass(
                      key: ValueKey(text),
                      pill: true,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Sym(icon,
                            size: 18,
                            color: c.weak || c.crossed.value
                                ? AppColors.orange
                                : AppColors.lime),
                        const SizedBox(width: 8),
                        Flexible(
                            child: Text(text,
                                style: jakarta(14,
                                    weight: FontWeight.w700,
                                    color: Colors.white))),
                      ]),
                    ),
                  );
                }),
              ]),
            ),
          ),
          // Bas : mesures, puis annuler · + · terminer (ou le panneau « contour croisé »).
          Align(
            alignment: Alignment.bottomCenter,
            child: Obx(() => AnimatedSwitcher(
                  duration: Motion.medium,
                  child: c.gpsProblem.value != null
                      ? _GpsProblem(key: const ValueKey('gps'), c: c)
                      : c.crossed.value
                          ? _CrossedSheet(key: const ValueKey('x'), c: c)
                          : _Controls(key: const ValueKey('ok'), c: c),
                )),
          ),
          // Écran de choix de la méthode, tant que rien n'est choisi.
          Positioned.fill(
            child: Obx(() => AnimatedSwitcher(
                  duration: Motion.medium,
                  child: c.mode.value == null
                      ? _ModePicker(key: const ValueKey('pick'), c: c)
                      : const SizedBox.shrink(key: ValueKey('done')),
                )),
          ),
        ]),
      ),
    );
  }
}

const _ground = Color(0xFF0B1611);

/// Vue « plan » : carte avec le contour relevé et la position, suivie en direct.
class _PlanMap extends StatefulWidget {
  const _PlanMap({super.key, required this.c});
  final SurveyController c;

  @override
  State<_PlanMap> createState() => _PlanMapState();
}

class _PlanMapState extends State<_PlanMap> {
  final _map = MapController();
  late final Worker _follow;
  bool _ready = false;

  LatLng _at(Offset position) {
    final point = widget.c._geo(position);
    return LatLng(point.latitude, point.longitude);
  }

  @override
  void initState() {
    super.initState();
    _follow = ever<Offset>(widget.c.cursor, (_) => _center());
  }

  void _center() {
    if (_ready && widget.c.located) _map.move(_at(widget.c.cursor.value), 19);
  }

  @override
  void dispose() {
    _follow.dispose();
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final c = widget.c;
        final corners = [for (final point in c.points) _at(point)];
        final position = c.cursor.value;
        final here = !c.locating.value && c.located ? _at(position) : null;
        final color = c.crossed.value ? AppColors.coral : AppColors.lime;
        return AppMap(
          controller: _map,
          zoom: 19,
          onReady: () {
            _ready = true;
            _center();
          },
          layers: [
            ...plotContourLayers(corners,
                color: color, filled: corners.length >= 3),
            MarkerLayer(markers: [
              for (final corner in corners)
                Marker(
                    point: corner,
                    width: 14,
                    height: 14,
                    child: const DecoratedBox(
                        decoration: BoxDecoration(
                            color: Colors.white, shape: BoxShape.circle))),
              if (here != null)
                Marker(
                    point: here,
                    width: 22,
                    height: 22,
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: AppColors.forest,
                            shape: BoxShape.circle,
                            border: Border.all(color: color, width: 4)))),
            ]),
          ],
        );
      });
}

/// Bas de l'écran : surface et périmètre, puis annuler · + · terminer.
class _Controls extends StatelessWidget {
  const _Controls({super.key, required this.c});
  final SurveyController c;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 0, 20, 18 + MediaQuery.paddingOf(context).bottom),
        child: Obx(() {
          final n = c.points.length;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            if (c.weak) ...[
              FadeSlideIn(
                scale: .9,
                child: FlatButton(
                  label: c.measuring.value == 0
                      ? 'Mesurer 5 fois et faire la moyenne'
                      : 'Mesure ${c.measuring.value} / 5…',
                  icon: Symbols.replay_5_rounded,
                  bg: AppColors.amberSoft,
                  fg: AppColors.amberInk,
                  height: 46,
                  radius: 23,
                  size: 13,
                  weight: FontWeight.w800,
                  onTap: c.measureFive,
                ),
              ),
              const SizedBox(height: 14),
            ],
            // Mesures du contour.
            if (n >= 3)
              CountUp(
                value: c.area,
                decimals: 2,
                prefix: '≈ ',
                suffix: ' ha',
                duration: const Duration(milliseconds: 500),
                style: display(34, color: Colors.white, height: 1),
                suffixStyle: jakarta(16,
                    weight: FontWeight.w700, color: AppColors.white(.7)),
              ),
            const SizedBox(height: 4),
            Text(
              n == 0
                  ? 'Aucun angle · ${c.plotCode}'
                  : '$n angle${n > 1 ? 's' : ''} · périmètre ${_fmtM(c.perimeter)}',
              style: jakarta(12,
                  weight: FontWeight.w600, color: AppColors.white(.65)),
            ),
            const SizedBox(height: 12),
            // Le relevé automatique se choisit avant le premier angle.
            if (c.autoTrack.value || n == 0) ...[
              FlatButton(
                label: c.autoTrack.value
                    ? 'Arrêter le relevé automatique'
                    : 'Relevé automatique en marchant',
                icon: c.autoTrack.value
                    ? Symbols.pause_rounded
                    : Symbols.directions_walk_rounded,
                bg: c.autoTrack.value ? AppColors.lime : AppColors.white(.12),
                fg: c.autoTrack.value ? AppColors.forest : Colors.white,
                height: 46,
                radius: 23,
                size: 13,
                weight: FontWeight.w800,
                onTap: c.toggleAutoTrack,
              ),
              const SizedBox(height: 14),
            ],
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _Shutter(
                  enabled: c.canAdd, snapping: c.snapping, onTap: c.addPoint),
              if (n >= 3) ...[
                const SizedBox(width: 28),
                Pressable(
                  onTap: c.canFinish ? c.finish : null,
                  child: AnimatedContainer(
                    duration: Motion.medium,
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color:
                          c.canFinish ? AppColors.lime : AppColors.white(.12),
                    ),
                    child: Sym(Symbols.check_rounded,
                        size: 30,
                        color: c.canFinish
                            ? AppColors.forest
                            : AppColors.white(.35)),
                  ),
                ),
              ],
            ]),
          ]);
        }),
      );
}

/// Gros bouton rond « + », façon déclencheur de Mesures.
class _Shutter extends StatelessWidget {
  const _Shutter(
      {required this.enabled, required this.snapping, required this.onTap});
  final bool enabled;
  final bool snapping;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: enabled ? onTap : null,
        scale: .88,
        child: AnimatedOpacity(
          duration: Motion.fast,
          opacity: enabled ? 1 : .4,
          child: Container(
            width: 80,
            height: 80,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3.5)),
            child: AnimatedContainer(
              duration: Motion.fast,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: snapping ? AppColors.lime : Colors.white),
              child: AnimatedSwitcher(
                duration: Motion.fast,
                child: Icon(
                  snapping ? Symbols.join_rounded : Symbols.add_rounded,
                  key: ValueKey(snapping),
                  size: 34,
                  weight: 600,
                  color: AppColors.forest,
                ),
              ),
            ),
          ),
        ),
      );
}

/// Pastille ou bouton rond en verre dépoli sombre.
class _Glass extends StatelessWidget {
  const _Glass(
      {super.key,
      required this.child,
      this.onTap,
      this.pill = false,
      this.padding});
  final Widget child;
  final VoidCallback? onTap;
  final bool pill;
  static const size = 40.0;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        scale: .9,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              width: pill ? null : size,
              height: pill ? null : size,
              padding: pill
                  ? (padding ??
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 9))
                  : null,
              alignment: pill ? null : Alignment.center,
              color: const Color(0x66000000),
              child: child,
            ),
          ),
        ),
      );
}

/// 16 · Le contour se croise : panneau rouge sombre.
class _CrossedSheet extends StatelessWidget {
  const _CrossedSheet({super.key, required this.c});
  final SurveyController c;

  @override
  Widget build(BuildContext context) => FadeSlideIn(
        offset: const Offset(0, 120),
        duration: const Duration(milliseconds: 650),
        curve: Motion.emphasized,
        child: Container(
          decoration: const BoxDecoration(
              color: AppColors.maroon,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
          padding: EdgeInsets.fromLTRB(
              16, 20, 16, 16 + MediaQuery.paddingOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Shake(
                trigger: 1,
                child: IconTile(Symbols.warning_rounded,
                    bg: AppColors.coral,
                    fg: AppColors.maroon,
                    iconSize: 24,
                    fill: true),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Le contour se croise',
                          style: jakarta(20,
                              weight: FontWeight.w800,
                              color: Colors.white,
                              tracking: -.02)),
                      const SizedBox(height: 4),
                      Text(
                        "Deux traits se coupent après l'angle ${c.crossedAt}. Retournez à l'angle ${c.crossedAt} et refaites le tour dans l'ordre.",
                        style: jakarta(12,
                            color: AppColors.white(.75), height: 1.45),
                      ),
                    ]),
              ),
            ]),
            const SizedBox(height: 12),
            FlatButton(
              label: "Reprendre après l'angle ${c.crossedAt}",
              icon: Symbols.undo_rounded,
              bg: AppColors.coral,
              fg: AppColors.maroon,
              height: 58,
              size: 15,
              weight: FontWeight.w800,
              onTap: c.resume,
            ),
            const SizedBox(height: 12),
            FlatButton(
              label: 'Tout recommencer',
              bg: Colors.transparent,
              fg: Colors.white,
              border: AppColors.white(.3),
              height: 48,
              radius: 16,
              onTap: c.clear,
            ),
          ]),
        ),
      );
}

/// Viseur caméra : flux arrière en direct, réticule au centre et distance au
/// dernier angle. Qualité moyenne pour rester fluide
/// sur les téléphones anciens ; sans caméra, l'écran passe sur le plan.
class _CameraView extends StatefulWidget {
  const _CameraView({super.key, required this.c});
  final SurveyController c;

  @override
  State<_CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<_CameraView> with WidgetsBindingObserver {
  CameraController? _cam;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  Future<void> _start() async {
    if (_starting) return;
    _starting = true;
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere(
          (x) => x.lensDirection == CameraLensDirection.back,
          orElse: () => cams.first);
      final cam =
          CameraController(back, ResolutionPreset.medium, enableAudio: false);
      await cam.initialize();
      if (!mounted) {
        await cam.dispose();
        return;
      }
      setState(() => _cam = cam);
    } catch (e) {
      debugPrint("[ERROR][Survey._CameraView._start] $e");
      // Pas de caméra (simulateur) ou accès refusé.
      if (mounted) widget.c.cameraUnavailable();
    } finally {
      _starting = false;
    }
  }

  Future<void> _stop() async {
    final cam = _cam;
    if (mounted) setState(() => _cam = null);
    await cam?.dispose();
  }

  /// La caméra est libérée quand l'app passe en arrière-plan, reprise au retour.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _stop();
    } else if (state == AppLifecycleState.resumed && _cam == null) {
      _start();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cam?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    final c = widget.c;
    return Stack(fit: StackFit.expand, children: [
      if (cam == null || !cam.value.isInitialized)
        const ColoredBox(color: _ground)
      else
        // Remplit l'écran sans déformer (l'aperçu est fourni en paysage).
        ClipRect(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: cam.value.previewSize?.height ?? 720,
              height: cam.value.previewSize?.width ?? 1280,
              child: CameraPreview(cam),
            ),
          ),
        ),
      // Voiles haut et bas pour garder les textes lisibles en plein soleil.
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, .22, .55, 1],
            colors: [
              Color(0x99000000),
              Color(0x00000000),
              Color(0x00000000),
              Color(0xCC000000)
            ],
          ),
        ),
      ),
      // Réticule et distance en direct, au centre comme dans Mesures.
      Align(alignment: const Alignment(0, -.08), child: _CameraReticle(c: c)),
    ]);
  }
}

/// Réticule du viseur caméra, avec la distance depuis le dernier angle et,
/// dès 3 angles, la distance jusqu'au premier (pour revenir fermer le contour).
class _CameraReticle extends StatelessWidget {
  const _CameraReticle({required this.c});
  final SurveyController c;

  @override
  Widget build(BuildContext context) => Obx(() {
        final n = c.points.length;
        final snap = c.snapping;
        final active = !c.closed.value && !c.crossed.value;
        final color =
            snap ? AppColors.lime : (c.weak ? AppColors.orange : Colors.white);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          // Distance depuis le dernier angle.
          AnimatedOpacity(
            duration: Motion.fast,
            opacity: active && n > 0 ? 1 : 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(99),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x55000000),
                      blurRadius: 10,
                      offset: Offset(0, 3))
                ],
              ),
              child: Text(
                  n == 0 ? '' : _fmtM(c.meters(c.cursor.value, c.points.last)),
                  style: jakarta(17,
                      weight: FontWeight.w800, color: AppColors.ink)),
            ),
          ),
          const SizedBox(height: 14),
          AnimatedScale(
            duration: Motion.medium,
            curve: Curves.elasticOut,
            scale: snap ? 1.2 : 1,
            child: AnimatedOpacity(
              duration: Motion.fast,
              opacity: active ? 1 : .25,
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: snap ? AppColors.lime.withValues(alpha: .25) : null,
                  border: Border.all(color: color, width: 2.5),
                  boxShadow: const [
                    BoxShadow(color: Color(0x66000000), blurRadius: 8)
                  ],
                ),
                alignment: Alignment.center,
                child: Container(
                    width: 7,
                    height: 7,
                    decoration:
                        BoxDecoration(shape: BoxShape.circle, color: color)),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Retour au premier angle.
          AnimatedOpacity(
            duration: Motion.fast,
            opacity: active && n >= 3 ? 1 : 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                  color: const Color(0x8C000000),
                  borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Sym(Symbols.flag_rounded,
                    size: 14, color: AppColors.lime),
                const SizedBox(width: 5),
                Text(n >= 3 ? '1er angle à ${_fmtM(c.toFirst)}' : '',
                    style: jakarta(12,
                        weight: FontWeight.w700, color: Colors.white)),
              ]),
            ),
          ),
        ]);
      });
}

/// Localisation impossible : on explique et on propose d'ouvrir les réglages.
class _GpsProblem extends StatelessWidget {
  const _GpsProblem({super.key, required this.c});
  final SurveyController c;

  @override
  Widget build(BuildContext context) => FadeSlideIn(
        offset: const Offset(0, 120),
        duration: const Duration(milliseconds: 650),
        curve: Motion.emphasized,
        child: Container(
          decoration: const BoxDecoration(
              color: AppColors.cream,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
          padding: EdgeInsets.fromLTRB(
              16, 20, 16, 16 + MediaQuery.paddingOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const IconTile(Symbols.location_off_rounded,
                  bg: AppColors.amberSoft,
                  fg: AppColors.amberInk,
                  iconSize: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Position indisponible',
                          style: jakarta(18,
                              weight: FontWeight.w800, tracking: -.02)),
                      const SizedBox(height: 4),
                      Obx(() => Text(
                            '${c.gpsProblem.value ?? ''} Le relevé a besoin du GPS pour mesurer la parcelle.',
                            style: jakarta(12.5,
                                color: AppColors.muted, height: 1.45),
                          )),
                    ]),
              ),
            ]),
            const SizedBox(height: 14),
            FlatButton(
              label: 'Ouvrir les réglages',
              icon: Symbols.settings_rounded,
              bg: AppColors.forest,
              fg: Colors.white,
              iconColor: AppColors.lime,
              height: 54,
              size: 15,
              weight: FontWeight.w800,
              onTap: c.openSettings,
            ),
            const SizedBox(height: 10),
            FlatButton(
                label: 'Réessayer',
                icon: Symbols.refresh_rounded,
                height: 48,
                radius: 16,
                onTap: c.startGps),
            const SizedBox(height: 10),
            FlatButton(
              label: 'Saisir longueur et largeur',
              icon: Symbols.edit_note_rounded,
              bg: AppColors.lime,
              fg: AppColors.forest,
              height: 48,
              radius: 16,
              onTap: c.openManualSize,
            ),
            const SizedBox(height: 10),
            FlatButton(
              label: 'Choisir une autre méthode',
              icon: Symbols.swap_horiz_rounded,
              bg: AppColors.sage,
              fg: AppColors.forest,
              height: 48,
              radius: 16,
              onTap: c.backToPicker,
            ),
          ]),
        ),
      );
}

/// Saisie manuelle : longueur × largeur (en mètres). Fonctionne hors ligne et
/// sans GPS ; la surface se calcule au fil de la frappe.
class _ManualSheet extends StatefulWidget {
  const _ManualSheet();

  @override
  State<_ManualSheet> createState() => _ManualSheetState();
}

class _ManualSheetState extends State<_ManualSheet> {
  final _length = TextEditingController();
  final _width = TextEditingController();

  static double? _parse(String s) {
    final v = double.tryParse(s.trim().replaceAll(',', '.'));
    return v != null && v > 0 && v <= 10000 ? v : null;
  }

  double? get _l => _parse(_length.text);
  double? get _w => _parse(_width.text);
  bool get _ok => _l != null && _w != null;

  @override
  void initState() {
    super.initState();
    _length.addListener(() => setState(() {}));
    _width.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _length.dispose();
    _width.dispose();
    super.dispose();
  }

  Widget _field(String label, TextEditingController c,
          {bool autofocus = false}) =>
      Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: jakarta(10,
                    weight: FontWeight.w700, color: AppColors.muted)),
            TextField(
              controller: c,
              autofocus: autofocus,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                LengthLimitingTextInputFormatter(7)
              ],
              style: jakarta(24, weight: FontWeight.w800),
              decoration: InputDecoration(
                border: InputBorder.none,
                isCollapsed: true,
                suffixText: 'm',
                suffixStyle: jakarta(16,
                    weight: FontWeight.w700, color: AppColors.muted),
                hintText: '0',
                hintStyle: jakarta(24,
                    weight: FontWeight.w800, color: AppColors.faint),
              ),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = _l, w = _w;
    final ha = _ok ? l! * w! / 10000 : 0.0;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: EdgeInsets.fromLTRB(
            16, 20, 16, 16 + MediaQuery.paddingOf(context).bottom),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const IconTile(Symbols.straighten_rounded,
                    bg: AppColors.sage, fg: AppColors.forest, iconSize: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Saisir les dimensions',
                            style: jakarta(18,
                                weight: FontWeight.w800, tracking: -.02)),
                        Text('Champ rectangulaire · sans GPS ni réseau',
                            style: jakarta(12, color: AppColors.muted)),
                      ]),
                ),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                _field('LONGUEUR', _length, autofocus: true),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text('×',
                      style: jakarta(22,
                          weight: FontWeight.w700, color: AppColors.muted)),
                ),
                _field('LARGEUR', _width),
              ]),
              const SizedBox(height: 14),
              AnimatedContainer(
                duration: Motion.medium,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                    color: _ok ? AppColors.lime : AppColors.sage,
                    borderRadius: BorderRadius.circular(18)),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      _ok
                          ? 'Périmètre ${_fmtM(2 * (l! + w!))}'
                          : 'Entrez les deux mesures',
                      style: jakarta(12.5,
                          weight: FontWeight.w600, color: AppColors.forest),
                    ),
                  ),
                  if (_ok)
                    CountUp(
                      value: ha,
                      decimals: 2,
                      suffix: ' ha',
                      duration: const Duration(milliseconds: 400),
                      style: jakarta(24,
                          weight: FontWeight.w800,
                          tracking: -.02,
                          color: AppColors.forest),
                    ),
                ]),
              ),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                    child: FlatButton(
                        label: 'Annuler',
                        height: 50,
                        radius: 16,
                        onTap: Get.back)),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: AnimatedOpacity(
                    duration: Motion.fast,
                    opacity: _ok ? 1 : .45,
                    child: FlatButton(
                      label: 'Enregistrer',
                      icon: Symbols.check_rounded,
                      iconColor: AppColors.lime,
                      bg: AppColors.forest,
                      fg: Colors.white,
                      height: 50,
                      radius: 16,
                      weight: FontWeight.w800,
                      onTap: _ok ? () => Get.back(result: Size(l!, w!)) : null,
                    ),
                  ),
                ),
              ]),
            ]),
      ),
    );
  }
}

/// Choix du mode de saisie manuelle : dimensions du champ ou points GPS.
class _ModeSheet extends StatelessWidget {
  const _ModeSheet();

  Widget _tile(
          IconData icon, Color bg, String title, String sub, String result) =>
      Pressable(
        scale: .98,
        onTap: () => Get.back(result: result),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(20)),
          child: Row(children: [
            IconTile(icon, bg: bg, fg: AppColors.forest),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: jakarta(14, weight: FontWeight.w700)),
                    Text(sub, style: jakarta(12, color: AppColors.muted)),
                  ]),
            ),
            const Sym(Symbols.chevron_right_rounded,
                size: 22, color: AppColors.faint),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: EdgeInsets.fromLTRB(
            16, 18, 16, 16 + MediaQuery.paddingOf(context).bottom),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text('Saisir la parcelle à la main',
                    style:
                        jakarta(16, weight: FontWeight.w800, tracking: -.01)),
              ),
              _tile(
                  Symbols.pin_drop_rounded,
                  AppColors.lime,
                  'Points GPS',
                  'Latitude et longitude de chaque angle · surface calculée',
                  'points'),
              const SizedBox(height: 8),
              _tile(Symbols.straighten_rounded, AppColors.sage, 'Dimensions',
                  'Longueur × largeur d\'un champ rectangulaire', 'size'),
            ]),
      );
}

/// Une ligne de la saisie par points : latitude, longitude et « Me localiser ».
class _PointRow {
  final lat = TextEditingController();
  final lng = TextEditingController();
  bool locating = false;

  static double? _num(String s, double max) {
    final v = double.tryParse(s.trim().replaceAll(',', '.'));
    return v != null && v.abs() <= max ? v : null;
  }

  geo.LatLng? get point {
    final a = _num(lat.text, 90), o = _num(lng.text, 180);
    return a == null || o == null ? null : geo.LatLng(a, o);
  }

  void dispose() {
    lat.dispose();
    lng.dispose();
  }
}

/// Ouvre la feuille de saisie des points dans les tests de mise en page.
@visibleForTesting
Widget pointsSheetForTest() => const _PointsSheet();

/// Saisie des angles de la parcelle par latitude/longitude. Au moins 3 points, dans l'ordre
/// du tour du champ. « Me localiser » remplit le point avec la position GPS actuelle ; la
/// surface se calcule au fil de la saisie.
class _PointsSheet extends StatefulWidget {
  const _PointsSheet();

  @override
  State<_PointsSheet> createState() => _PointsSheetState();
}

class _PointsSheetState extends State<_PointsSheet> {
  final _rows = [_PointRow(), _PointRow(), _PointRow()];
  final _size = TextEditingController();
  bool _generating = false;

  /// Vrai tant que les points viennent de « Générer » sans retouche.
  bool _estimated = false;

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    _size.dispose();
    super.dispose();
  }

  /// Un point commencé mais illisible bloque ; une ligne vide est ignorée.
  bool get _partial => _rows.any((r) =>
      r.point == null &&
      (r.lat.text.trim().isNotEmpty || r.lng.text.trim().isNotEmpty));

  List<geo.LatLng>? get _points {
    final pts = [
      for (final r in _rows)
        if (r.point != null) r.point!
    ];
    return _partial || pts.length < 3 ? null : pts;
  }

  double get _ha {
    final pts = _points;
    return pts == null || pts.length < 3
        ? 0
        : geo.SphericalUtil.computeArea(pts) / 10000;
  }

  bool get _ok => _points != null && _ha > 0;

  Future<Position?> _position() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        showToast('Activez la localisation du téléphone.',
            icon: Symbols.location_off_rounded);
        return null;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        showToast("Accès à la position refusé. Autorisez-le dans les réglages.",
            icon: Symbols.block_rounded);
        return null;
      }
      final p = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.best,
              timeLimit: Duration(seconds: 20)));
      if (p.accuracy > SurveyController.weakAbove) {
        showToast(
            'Signal faible (±${p.accuracy.round()} m) · réessayez à découvert.',
            icon: Symbols.signal_cellular_alt_1_bar_rounded);
      }
      return p;
    } on TimeoutException {
      showToast('Position introuvable. Réessayez à découvert.',
          icon: Symbols.location_searching_rounded);
    } catch (e) {
      debugPrint("[ERROR][Survey._position] $e");
      showToast('Position indisponible sur ce téléphone.',
          icon: Symbols.location_off_rounded);
    }
    return null;
  }

  Future<void> _locate(_PointRow r) async {
    setState(() => r.locating = true);
    final p = await _position();
    if (!mounted) return;
    setState(() {
      r.locating = false;
      if (p == null) return;
      r.lat.text = p.latitude.toStringAsFixed(6);
      r.lng.text = p.longitude.toStringAsFixed(6);
      _estimated = false;
    });
  }

  /// Angles d'un champ vraisemblable de la surface annoncée, autour de la position.
  Future<void> _generate() async {
    final ha = double.tryParse(_size.text.trim().replaceAll(',', '.'));
    if (ha == null || ha <= 0 || ha > 1000) {
      showToast('Indiquez d’abord la surface en hectares.',
          icon: Symbols.straighten_rounded);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _generating = true);
    final p = await _position();
    final here = p == null ? null : LatLng(p.latitude, p.longitude);
    final corners = await _testCorners(ha, here);
    if (!mounted) return;
    setState(() {
      _generating = false;
      while (_rows.length > corners.length) {
        _rows.removeLast().dispose();
      }
      while (_rows.length < corners.length) {
        _rows.add(_PointRow());
      }
      for (final (i, corner) in corners.indexed) {
        _rows[i].lat.text = corner.latitude.toStringAsFixed(6);
        _rows[i].lng.text = corner.longitude.toStringAsFixed(6);
      }
      _estimated = true;
    });
  }

  Widget _generator() => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Générer les points',
              style: jakarta(13, weight: FontWeight.w800)),
          Text('À partir d’un vrai contour de la base, à la surface saisie.',
              style: jakarta(11.5, color: AppColors.muted)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                    color: AppColors.sage,
                    borderRadius: BorderRadius.circular(14)),
                child: TextField(
                  controller: _size,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    LengthLimitingTextInputFormatter(7)
                  ],
                  style: jakarta(15, weight: FontWeight.w800),
                  decoration: InputDecoration(
                      border: InputBorder.none,
                      isCollapsed: true,
                      hintText: 'Surface',
                      suffixText: 'ha',
                      hintStyle: jakarta(15,
                          weight: FontWeight.w700, color: AppColors.muted)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            // FlatButton remplit sa largeur : il en faut une fixe dans une ligne.
            SizedBox(
              width: 140,
              child: FlatButton(
                label: _generating ? 'Recherche…' : 'Générer',
                icon: Symbols.auto_fix_high_rounded,
                bg: AppColors.lime,
                fg: AppColors.forest,
                height: 44,
                radius: 14,
                weight: FontWeight.w800,
                onTap: _generating ? null : _generate,
              ),
            ),
          ]),
        ]),
      );

  Widget _coord(String label, TextEditingController c) => Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(14)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: jakarta(9.5,
                    weight: FontWeight.w700, color: AppColors.muted)),
            TextField(
              controller: c,
              onChanged: (_) => setState(() => _estimated = false),
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]')),
                LengthLimitingTextInputFormatter(12)
              ],
              style: jakarta(15, weight: FontWeight.w800),
              decoration: InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  hintText: '0.000000',
                  hintStyle: jakarta(15,
                      weight: FontWeight.w800, color: AppColors.faint)),
            ),
          ]),
        ),
      );

  Widget _row(int i) {
    final r = _rows[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: AppColors.sage, borderRadius: BorderRadius.circular(20)),
      child: Column(children: [
        Row(children: [
          Text('Point ${i + 1}', style: jakarta(13, weight: FontWeight.w800)),
          const Spacer(),
          Pressable(
            onTap: r.locating ? null : () => _locate(r),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                  color: AppColors.forest,
                  borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                r.locating
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: AppColors.lime))
                    : const Sym(Symbols.my_location_rounded,
                        size: 16, color: AppColors.lime),
                const SizedBox(width: 6),
                Text(r.locating ? 'Recherche…' : 'Me localiser',
                    style: jakarta(12,
                        weight: FontWeight.w700, color: Colors.white)),
              ]),
            ),
          ),
          if (_rows.length > 3) ...[
            const SizedBox(width: 6),
            Pressable(
              onTap: () => setState(() => _rows.removeAt(i).dispose()),
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Sym(Symbols.close_rounded,
                    size: 18, color: AppColors.muted),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 8),
        Row(children: [
          _coord('LATITUDE', r.lat),
          const SizedBox(width: 8),
          _coord('LONGITUDE', r.lng),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pts = _points;
    final ha = _ha;
    final perimeter = pts == null
        ? 0.0
        : geo.SphericalUtil.computeLength([...pts, pts.first]).toDouble();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .88),
        decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: EdgeInsets.fromLTRB(
            16, 20, 16, 16 + MediaQuery.paddingOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const IconTile(Symbols.pin_drop_rounded,
                bg: AppColors.lime, fg: AppColors.forest, iconSize: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Saisir les points',
                        style: jakarta(18,
                            weight: FontWeight.w800, tracking: -.02)),
                    Text('3 points minimum, en faisant le tour du champ',
                        style: jakarta(12, color: AppColors.muted)),
                  ]),
            ),
          ]),
          const SizedBox(height: 14),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                _generator(),
                for (var i = 0; i < _rows.length; i++) _row(i),
                if (_rows.length < 12)
                  Pressable(
                    onTap: () => setState(() => _rows.add(_PointRow())),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                          border: Border.all(color: AppColors.faint),
                          borderRadius: BorderRadius.circular(16)),
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Sym(Symbols.add_rounded,
                                size: 18, color: AppColors.forest),
                            const SizedBox(width: 6),
                            Text('Ajouter un point',
                                style: jakarta(13,
                                    weight: FontWeight.w700,
                                    color: AppColors.forest)),
                          ]),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AnimatedContainer(
            duration: Motion.medium,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
                color: _ok ? AppColors.lime : AppColors.sage,
                borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              Expanded(
                child: Text(
                  _ok
                      ? '${_estimated ? 'Surface estimée' : 'Surface calculée'} · périmètre ${_fmtM(perimeter)}'
                      : _partial
                          ? 'Un point est incomplet'
                          : pts == null
                              ? 'Remplissez au moins 3 points'
                              : 'Les points ne forment pas une surface',
                  style: jakarta(12.5,
                      weight: FontWeight.w600, color: AppColors.forest),
                ),
              ),
              if (_ok)
                CountUp(
                  value: ha,
                  decimals: 2,
                  suffix: ' ha',
                  duration: const Duration(milliseconds: 400),
                  style: jakarta(24,
                      weight: FontWeight.w800,
                      tracking: -.02,
                      color: AppColors.forest),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          SwipeCta.dark(
            label: 'Glissez pour enregistrer',
            busyLabel: 'Enregistrement…',
            onConfirm: _ok
                ? () => Get.back(result: (points: pts!, estimated: _estimated))
                : null,
          ),
        ]),
      ),
    );
  }
}

/// Écran d'accueil du relevé : trois façons de relever la parcelle.
class _ModePicker extends StatelessWidget {
  const _ModePicker({super.key, required this.c});
  final SurveyController c;

  Widget _option(int i, IconData icon, Color bg, String title, String text,
          {String? tag}) =>
      FadeSlideIn(
        delay: Motion.stagger(i, base: 180, step: 70),
        offset: const Offset(0, 26),
        child: Pressable(
          scale: .97,
          onTap: () => c.choose(i),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(24)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              IconTile(icon,
                  size: 48,
                  radius: 16,
                  bg: bg,
                  fg: AppColors.forest,
                  iconSize: 26),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Flexible(
                          child: Text(title,
                              style: jakarta(16,
                                  weight: FontWeight.w800, tracking: -.01)),
                        ),
                        if (tag != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                                color: AppColors.lime,
                                borderRadius: BorderRadius.circular(99)),
                            child: Text(tag,
                                style: jakarta(10,
                                    weight: FontWeight.w800,
                                    color: AppColors.forest)),
                          ),
                        ],
                      ]),
                      const SizedBox(height: 4),
                      Text(text,
                          style: jakarta(12.5,
                              color: AppColors.muted, height: 1.35)),
                    ]),
              ),
              const SizedBox(width: 6),
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Sym(Symbols.chevron_right_rounded,
                    size: 22, color: AppColors.faint),
              ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: _ground,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FadeSlideIn(
                offset: Offset.zero,
                child: _Glass(
                    onTap: Get.back,
                    child:
                        const Sym(Symbols.close_rounded, color: Colors.white)),
              ),
              const SizedBox(height: 24),
              FadeSlideIn(
                delay: const Duration(milliseconds: 80),
                child: Text('Comment relever\nla parcelle ?',
                    style: display(30, color: Colors.white, height: 1.1)),
              ),
              const SizedBox(height: 8),
              FadeSlideIn(
                delay: const Duration(milliseconds: 140),
                child: Text('Producteur · ${c.owner.name}',
                    style: jakarta(13, color: AppColors.white(.7))),
              ),
              const SizedBox(height: 22),
              _option(0, Symbols.photo_camera_rounded, AppColors.lime, 'Caméra',
                  "Visez chaque angle avec l'appareil photo et touchez +. Position GPS réelle.",
                  tag: 'Recommandé'),
              const SizedBox(height: 10),
              _option(1, Symbols.map_rounded, AppColors.sage, 'Plan',
                  'Marchez le long du champ et posez les angles sur un plan vu du dessus.'),
              const SizedBox(height: 10),
              _option(
                  2,
                  Symbols.edit_note_rounded,
                  AppColors.amberSoft,
                  'Saisie manuelle',
                  'Entrez les coordonnées de chaque angle, ou la longueur et la largeur du champ.'),
            ]),
          ),
        ),
      );
}

/// Angles d'essai : un vrai contour de la base ; à défaut, une forme inventée, et on le dit.
Future<List<LatLng>> _testCorners(double hectares, LatLng? here) async {
  final real = await realParcel(hectares, around: here);
  if (real != null) return real;
  showToast('Aucun contour réel disponible : forme inventée.',
      icon: Symbols.info_rounded);
  return niayesParcel(
      here != null && inNiayes(here) ? here : niayesCenter, hectares);
}
