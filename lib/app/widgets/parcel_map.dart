import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../core/niayes.dart';
import '../data/mock_data.dart';
import '../routes/app_routes.dart';
import '../services/api_client.dart';
import '../services/api_config.dart';
import '../services/producer_repository.dart';
import '../services/producers_service.dart';
import '../services/session_service.dart';
import 'animations.dart';
import 'buttons.dart';
import 'producer_avatar.dart';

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

  /// Sans contour relevé, la carte dessine une parcelle type de cette surface.
  final double areaHa;

  /// Forme dessinée : le contour relevé, sinon une parcelle type des Niayes de même surface.
  List<LatLng> get shape => contour.isNotEmpty || areaHa <= 0
      ? contour
      : niayesParcel(center, areaHa);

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
  // Les mêmes teintes que la carte du site.
  final color = has(r'oignon|[ée]chalote|ail\b')
      ? const Color(0xFF8E5AA8) // bulbes
      : has(r'chou|laitue|salade|[ée]pinard|persil|menthe|c[ée]leri')
          ? const Color(0xFF3A7D2C) // feuilles
          : has(r'tomate|piment|poivron|aubergine|jaxatu|gombo|concombre|courgette|past[èe]que|melon|haricot vert')
              ? const Color(0xFFC4453C) // fruits-légumes
              : has(r'carotte|navet|betterave|patate|manioc|radis|pomme de terre')
                  ? const Color(0xFFA06A2C) // racines
                  : has(r'mangue|agrume|citron|orange|banane|papaye|goyave|anacarde|datte')
                      ? const Color(0xFF20704F) // arbres fruitiers
                      : has(r'mil\b|ma[ïi]s|riz|sorgho|arachide|ni[ée]b[ée]|haricot')
                          ? const Color(0xFFB8912A) // céréales et légumineuses
                          : const Color(0xFF6B7A72);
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
    final crops = parcel.crops.isNotEmpty
        ? parcel.crops
        : [if (parcel.crop.isNotEmpty) parcel.crop];
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
      decoration: const BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      padding: EdgeInsets.fromLTRB(
          14, 10, 14, 16 + MediaQuery.paddingOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                      color: AppColors.divider,
                      borderRadius: BorderRadius.circular(99)),
                ),
              ),
              _ProducerBand(
                  producer: producer,
                  searching: searching,
                  onClose: () => Get.back()),
              const SizedBox(height: 12),
              // La parcelle : culture principale, nom, état, puis ses chiffres.
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24)),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Container(
                          width: 46,
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              color: style.color.withValues(alpha: .16),
                              borderRadius: BorderRadius.circular(15)),
                          child: Text(style.emoji,
                              style: const TextStyle(fontSize: 23)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('PARCELLE',
                                    style: mono(10.5,
                                        weight: FontWeight.w700,
                                        color: AppColors.muted)),
                                Text(parcel.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: jakarta(16.5,
                                        weight: FontWeight.w800,
                                        tracking: -.01)),
                              ]),
                        ),
                        if (parcel.status.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                                color: AppColors.sage,
                                borderRadius: BorderRadius.circular(99)),
                            child: Text(_cap(parcel.status),
                                style: jakarta(11.5,
                                    weight: FontWeight.w800,
                                    color: AppColors.forest)),
                          ),
                        ],
                      ]),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                            child: _Fact(
                                icon: Symbols.square_foot_rounded,
                                label: 'Surface',
                                value: parcel.area)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _Fact(
                                icon: Symbols.location_on_rounded,
                                label: 'Village',
                                value: parcel.village.isEmpty
                                    ? '—'
                                    : parcel.village)),
                      ]),
                      if (parcel.contour.isEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                              color: AppColors.amberIconBg,
                              borderRadius: BorderRadius.circular(14)),
                          child: Row(children: [
                            const Sym(Symbols.polyline_rounded,
                                size: 18, color: AppColors.amberIcon),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                  'Contour non relevé : forme indicative',
                                  style: jakarta(12,
                                      weight: FontWeight.w700,
                                      color: AppColors.amberInk)),
                            ),
                          ]),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text('Cultures',
                          style: jakarta(12.5,
                              weight: FontWeight.w700, color: AppColors.muted)),
                      const SizedBox(height: 6),
                      if (crops.isEmpty)
                        Text('Aucune culture déclarée',
                            style: jakarta(13, weight: FontWeight.w700))
                      else
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          for (final crop in crops)
                            Builder(builder: (context) {
                              final cropLook = cropStyle(crop);
                              return Container(
                                padding: const EdgeInsets.fromLTRB(8, 5, 11, 5),
                                decoration: BoxDecoration(
                                    color:
                                        cropLook.color.withValues(alpha: .12),
                                    borderRadius: BorderRadius.circular(99)),
                                child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(cropLook.emoji,
                                          style: const TextStyle(fontSize: 14)),
                                      const SizedBox(width: 5),
                                      Text(_cap(crop),
                                          style: jakarta(12.5,
                                              weight: FontWeight.w800,
                                              color: cropLook.color)),
                                    ]),
                              );
                            }),
                        ]),
                    ]),
              ),
              if (parcel.photos.isNotEmpty) ...[
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text('PHOTOS DE LA PARCELLE · ${parcel.photos.length}',
                      style: mono(10.5,
                          weight: FontWeight.w700, color: AppColors.muted)),
                ),
                SizedBox(
                  height: 104,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: parcel.photos.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, index) => Pressable(
                      onTap: () => Get.dialog(
                        GestureDetector(
                          onTap: Get.back,
                          child: InteractiveViewer(
                              child: Image.network(parcel.photos[index],
                                  fit: BoxFit.contain)),
                        ),
                        barrierColor: const Color(0xE60A140F),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Image.network(parcel.photos[index],
                            width: 140,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                                width: 140,
                                color: AppColors.sage,
                                child: const Center(
                                    child: Sym(Symbols.image_rounded,
                                        color: AppColors.muted)))),
                      ),
                    ),
                  ),
                ),
              ],
              if (producer != null) ...[
                const SizedBox(height: 14),
                FlatButton(
                  label: 'Voir la fiche du producteur',
                  icon: Symbols.arrow_forward_rounded,
                  bg: AppColors.forest,
                  fg: Colors.white,
                  iconColor: AppColors.lime,
                  height: 54,
                  radius: 18,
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

String _cap(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Bandeau vert du producteur : photo, nom, code, coopérative et GIE.
class _ProducerBand extends StatelessWidget {
  const _ProducerBand(
      {required this.producer, required this.searching, required this.onClose});
  final Producer? producer;
  final bool searching;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final person = producer;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: AppColors.forest, borderRadius: BorderRadius.circular(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
                color: AppColors.lime, borderRadius: BorderRadius.circular(22)),
            child: person == null
                ? Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                        color: AppColors.forestLight,
                        borderRadius: BorderRadius.circular(19)),
                    child: const Center(
                        child: Sym(Symbols.person_rounded,
                            size: 30, color: AppColors.lime)),
                  )
                : ProducerAvatar(person, size: 64, radius: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 4),
              Text(
                  person?.name ??
                      (searching ? 'Chargement…' : 'Producteur inconnu'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(17,
                      weight: FontWeight.w800,
                      tracking: -.01,
                      color: Colors.white)),
              if (person != null)
                Text(
                    [
                      person.code,
                      if (person.village.isNotEmpty && person.village != '—')
                        person.village,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: jakarta(12, color: AppColors.white(.7))),
            ]),
          ),
          const SizedBox(width: 8),
          Pressable(
            onTap: onClose,
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: AppColors.white(.12),
                  borderRadius: BorderRadius.circular(12)),
              child: const Sym(Symbols.close_rounded,
                  size: 20, color: Colors.white),
            ),
          ),
        ]),
        if (person != null) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _BandTag(Symbols.apartment_rounded, producerCooperative(person),
                bg: AppColors.lime, fg: AppColors.forest),
            if (person.org.isNotEmpty && person.org != '—')
              _BandTag(Symbols.groups_rounded, person.org,
                  bg: AppColors.white(.12), fg: Colors.white),
          ]),
        ],
      ]),
    );
  }
}

class _BandTag extends StatelessWidget {
  const _BandTag(this.icon, this.label, {required this.bg, required this.fg});
  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(maxWidth: 280),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Sym(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: jakarta(11.5, weight: FontWeight.w800, color: fg)),
          ),
        ]),
      );
}

/// Chiffre de la parcelle dans une tuile sauge.
class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: AppColors.sage, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Sym(icon, size: 20, color: AppColors.forest),
          const SizedBox(width: 8),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: jakarta(11, color: AppColors.muted)),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(14, weight: FontWeight.w800)),
            ]),
          ),
        ]),
      );
}
