import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../data/mock_data.dart';
import '../routes/app_routes.dart';
import '../services/api_client.dart';
import '../services/api_config.dart';
import '../services/producer_repository.dart';
import '../services/producers_service.dart';
import '../services/session_service.dart';
import 'animations.dart';
import 'buttons.dart';

/// Une parcelle telle qu'elle est dessinée sur la carte (`PlotDto` de `GET /plots`).
class MapParcel {
  const MapParcel({
    required this.producerId,
    required this.center,
    required this.area,
    required this.name,
    this.producer,
    this.contour = const [],
    this.crop = '',
    this.crops = const [],
    this.village = '',
    this.status = '',
    this.photos = const [],
    this.areaHa = 0,
  });

  final String producerId;
  final Producer? producer;
  final LatLng center;
  final List<LatLng> contour;
  final String area;
  final String name;

  /// Culture principale (couleur et dessin), puis toutes les cultures déclarées.
  final String crop;
  final List<String> crops;
  final String village;
  final String status;
  final List<String> photos;

  /// Sans contour relevé, la carte dessine un carré de cette surface.
  final double areaHa;

  /// Forme dessinée : le contour relevé, sinon un carré de même surface autour du point.
  List<LatLng> get shape {
    if (contour.isNotEmpty || areaHa <= 0) return contour;
    final half = sqrt(areaHa * 10000) / 2;
    final dLat = half / 110540;
    final dLng = half / (111320 * cos(center.latitude * pi / 180));
    return [
      for (final (north, east) in const [(1, -1), (1, 1), (-1, 1), (-1, -1)])
        LatLng(center.latitude + north * dLat, center.longitude + east * dLng)
    ];
  }

  /// `null` si la parcelle n'a ni point ni contour.
  static MapParcel? fromApi(Map<String, dynamic> row) {
    final contour = <LatLng>[
      for (final point in row['contour'] as List? ?? const [])
        if (point is List && point.length >= 2)
          LatLng((point[0] as num).toDouble(), (point[1] as num).toDouble())
    ];
    final centroid = row['centroid'];
    LatLng? center;
    if (centroid is Map && centroid['lat'] != null && centroid['lng'] != null) {
      center = LatLng((centroid['lat'] as num).toDouble(),
          (centroid['lng'] as num).toDouble());
    } else if (contour.isNotEmpty) {
      center = LatLng(
          contour.fold(0.0, (sum, p) => sum + p.latitude) / contour.length,
          contour.fold(0.0, (sum, p) => sum + p.longitude) / contour.length);
    }
    if (center == null) return null;
    final ha = (row['areaHa'] as num?) ?? (row['declaredAreaHa'] as num?);
    final crops = <String>[
      for (final c in row['crops'] as List? ?? const [])
        if (c is Map && '${c['crop'] ?? c['cropRaw'] ?? ''}'.isNotEmpty)
          '${c['crop'] ?? c['cropRaw']}'
    ];
    final main = '${row['mainCrop'] ?? ''}';
    return MapParcel(
      producerId: '${row['producerId'] ?? ''}',
      center: center,
      contour: contour.length >= 3 ? contour : const [],
      areaHa: ha?.toDouble() ?? 0,
      area: ha == null
          ? 'Surface à confirmer'
          : '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
      name: '${row['landmark'] ?? row['village'] ?? row['code'] ?? 'Parcelle'}',
      crop: main.isNotEmpty ? main : (crops.isEmpty ? '' : crops.first),
      crops: crops,
      village: '${row['village'] ?? ''}',
      status: '${row['status'] ?? ''}',
      photos: [
        for (final photo in row['photos'] as List? ?? const [])
          if (photo is Map && photo['url'] != null)
            ApiConfig.absolute('${photo['url']}')
      ],
    );
  }
}

/// Couleur et dessin d'une culture, par famille comme sur le module SIG du site.
({Color color, String emoji}) cropStyle(String crop) {
  final name = crop.toLowerCase();
  bool has(String pattern) => RegExp(pattern).hasMatch(name);
  final color = has(r'oignon|[ée]chalote|ail\b')
      ? AppColors.purple
      : has(r'chou|laitue|salade|[ée]pinard|persil|menthe|c[ée]leri')
          ? AppColors.green
          : has(r'tomate|piment|poivron|aubergine|jaxatu|gombo|concombre|courgette|past[èe]que|melon|haricot vert')
              ? AppColors.coral
              : has(r'carotte|navet|betterave|patate|manioc|radis|pomme de terre')
                  ? AppColors.orange
                  : has(r'mangue|agrume|citron|orange|banane|papaye|goyave|anacarde|datte')
                      ? AppColors.blue
                      : has(r'mil\b|ma[ïi]s|riz|sorgho|arachide|ni[ée]b[ée]|haricot')
                          ? AppColors.amberSoft
                          : AppColors.lime;
  const drawings = [
    (r'oignon|[ée]chalote', '🧅'),
    (r'\bail\b', '🧄'),
    (r'chou|salade|laitue|[ée]pinard', '🥬'),
    (r'tomate', '🍅'),
    (r'piment', '🌶️'),
    (r'poivron', '🫑'),
    (r'aubergine|diakhatou', '🍆'),
    (r'concombre|courgette', '🥒'),
    (r'past[èe]que', '🍉'),
    (r'melon', '🍈'),
    (r'carotte|navet', '🥕'),
    (r'pomme de terre', '🥔'),
    (r'patate|manioc', '🍠'),
    (r'mangue', '🥭'),
    (r'agrume|citron|orange', '🍋'),
    (r'banane', '🍌'),
    (r'ma[ïi]s', '🌽'),
    (r'\bmil\b|riz|sorgho', '🌾'),
    (r'arachide', '🥜'),
    (r'ni[ée]b[ée]|haricot', '🫘'),
  ];
  for (final (pattern, emoji) in drawings) {
    if (has(pattern)) return (color: color, emoji: emoji);
  }
  return (color: color, emoji: '🌱');
}

void openParcel(MapParcel parcel) => Get.bottomSheet(
      ParcelSheet(parcel),
      isScrollControlled: true,
      barrierColor: const Color(0x660A140F),
    );

/// Contours des parcelles : toucher l'intérieur d'un contour ouvre sa fiche.
class ParcelLayer extends StatefulWidget {
  const ParcelLayer(this.parcels, {super.key});
  final List<MapParcel> parcels;

  @override
  State<ParcelLayer> createState() => _ParcelLayerState();
}

class _ParcelLayerState extends State<ParcelLayer> {
  final _hit = ValueNotifier<LayerHitResult<MapParcel>?>(null);

  @override
  void dispose() {
    _hit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.deferToChild,
        onTap: () {
          final touched = _hit.value?.hitValues;
          if (touched != null && touched.isNotEmpty) openParcel(touched.first);
        },
        child: PolygonLayer<MapParcel>(hitNotifier: _hit, polygons: [
          for (final parcel in widget.parcels)
            if (parcel.shape.isNotEmpty)
              Polygon(
                points: parcel.shape,
                // Forme indicative : teinte plus légère et bord en pointillés.
                pattern: parcel.contour.isEmpty
                    ? StrokePattern.dashed(segments: const [8, 6])
                    : const StrokePattern.solid(),
                color: cropStyle(parcel.crop)
                    .color
                    .withValues(alpha: parcel.contour.isEmpty ? .25 : .45),
                borderColor: AppColors.forest,
                borderStrokeWidth: 2,
                hitValue: parcel,
              ),
        ]),
      );
}

/// Dessin de la culture au centre de chaque parcelle.
class ParcelMarkers extends StatelessWidget {
  const ParcelMarkers(this.parcels, {super.key});
  final List<MapParcel> parcels;

  @override
  Widget build(BuildContext context) => MarkerLayer(markers: [
        for (final parcel in parcels)
          Marker(
            point: parcel.center,
            width: 36,
            height: 36,
            child: Pressable(
              onTap: () => openParcel(parcel),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border:
                      Border.all(color: cropStyle(parcel.crop).color, width: 3),
                ),
                child: Text(cropStyle(parcel.crop).emoji,
                    style: const TextStyle(fontSize: 17)),
              ),
            ),
          ),
      ]);
}

/// Fiche d'une parcelle : culture, surface, producteur, village, photos.
class ParcelSheet extends StatefulWidget {
  const ParcelSheet(this.parcel, {super.key});
  final MapParcel parcel;

  @override
  State<ParcelSheet> createState() => _ParcelSheetState();
}

class _ParcelSheetState extends State<ParcelSheet> {
  Producer? producer;
  bool searching = true;

  @override
  void initState() {
    super.initState();
    _findProducer();
  }

  Future<void> _findProducer() async {
    final id = widget.parcel.producerId;
    var found = widget.parcel.producer ??
        Get.find<SessionService>()
            .producers
            .firstWhereOrNull((p) => p.remoteId == id);
    if (found == null && id.isNotEmpty) {
      try {
        found = ProducerRepository.fromApiJson(
            await Get.find<ProducersService>().detail(id));
      } on ApiException catch (e) {
        debugPrint('[ERROR][ParcelSheet.findProducer] $e');
      }
    }
    if (!mounted) return;
    setState(() {
      producer = found;
      searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final parcel = widget.parcel;
    final style = cropStyle(parcel.crop);
    final rows = [
      (
        'Producteur',
        producer?.name ?? (searching ? 'Chargement…' : 'Non disponible')
      ),
      ('Surface', parcel.area),
      if (parcel.contour.isEmpty) ('Contour', 'Non relevé (forme indicative)'),
      (
        'Cultures',
        parcel.crops.isNotEmpty
            ? parcel.crops.join(', ')
            : (parcel.crop.isEmpty ? 'Aucune déclarée' : parcel.crop)
      ),
      if (parcel.village.isNotEmpty) ('Village', parcel.village),
      if (parcel.status.isNotEmpty) ('État', parcel.status),
    ];
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .75),
      decoration: const BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: style.color.withValues(alpha: .25),
                      borderRadius: BorderRadius.circular(18)),
                  child:
                      Text(style.emoji, style: const TextStyle(fontSize: 26)),
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(parcel.name,
                        style: jakarta(18,
                            weight: FontWeight.w800, tracking: -.02))),
                SquareIconButton(
                    size: 40,
                    icon: Symbols.close_rounded,
                    onTap: () => Get.back()),
              ]),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20)),
                child: Column(children: [
                  for (final (label, value) in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label,
                                style: jakarta(12.5, color: AppColors.muted)),
                            const SizedBox(width: 16),
                            Expanded(
                                child: Text(value,
                                    textAlign: TextAlign.right,
                                    style: jakarta(13.5,
                                        weight: FontWeight.w800))),
                          ]),
                    ),
                ]),
              ),
              if (parcel.photos.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 92,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: parcel.photos.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, index) => ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.network(parcel.photos[index],
                          width: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const SizedBox.shrink()),
                    ),
                  ),
                ),
              ],
              if (producer != null) ...[
                const SizedBox(height: 12),
                FlatButton(
                  label: 'Voir le producteur',
                  icon: Symbols.person_rounded,
                  bg: AppColors.forest,
                  fg: Colors.white,
                  iconColor: AppColors.lime,
                  onTap: () {
                    Get.back();
                    Get.toNamed(Routes.producer, arguments: producer);
                  },
                ),
              ],
            ]),
      ),
    );
  }
}
