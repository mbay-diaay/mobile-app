import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../services/producer_me_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import 'space_widgets.dart';

/// Parcelles relevées par le producteur lui-même, avec les écrans du relevé
/// technicien (`survey` → `survey_done` → `crops`).
///
/// L'API ne permet pas encore au producteur d'enregistrer une parcelle
/// (`POST /producers/:id/plots` demande `producer.read`) : tout reste sur le
/// téléphone. La fiche « propriétaire » n'a donc pas de `remoteId`, ce qui
/// empêche `SessionService.sendPlot` d'appeler le serveur.
class MyPlots {
  MyPlots._();

  /// Clé locale des parcelles du producteur dans `SessionService.plots`.
  static const ownerCode = 'MOI';
  static const _kPlots = 'producer_space.my_plots';
  static const _kCrops = 'producer_space.my_crops';

  /// Fiche « moi » passée aux écrans de relevé.
  static Producer owner() {
    final s = Get.find<SessionService>();
    final me = s.profile.value ?? s.producerUser.value;
    final name = (me?.name ?? '').trim();
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final initials = parts.take(2).map((p) => p[0].toUpperCase()).join();
    return Producer(
      initials: initials.isEmpty ? 'MOI' : initials,
      name: name.isEmpty ? 'Moi' : name,
      village: '',
      age: me?.age ?? 0,
      tint: AppColors.lime,
      code: ownerCode,
      phone: me?.phone ?? '',
      org: me?.scoopName ?? '',
    );
  }

  /// Parcelles du producteur (avec les cultures déclarées).
  static List<Plot> list() => Get.find<SessionService>().plotsOf(owner());

  static bool _ready = false;

  /// Recharge les parcelles gardées sur le téléphone puis les enregistre à
  /// chaque changement. À appeler une fois à l'ouverture de l'espace.
  static Future<void> init() async {
    if (_ready) return;
    _ready = true;
    final s = Get.find<SessionService>();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kPlots);
    if (raw != null && (s.plots[ownerCode] ?? const []).isEmpty) {
      try {
        final items = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
        s.plots[ownerCode] = [for (final j in items) _fromJson(j)];
      } catch (e) {
        debugPrint('[ERROR][MyPlots.init] $e');
      }
    }
    final rawCrops = prefs.getString(_kCrops);
    if (rawCrops != null) {
      try {
        final m = (jsonDecode(rawCrops) as Map).cast<String, dynamic>();
        m.forEach((code, seasons) {
          if (s.cropPlans.containsKey(code)) return;
          s.cropPlans[code] = {
            for (final e in (seasons as Map).entries)
              int.parse(e.key as String): [
                for (final c in (e.value as List).cast<Map<String, dynamic>>())
                  _cropFromJson(c)
              ],
          };
        });
      } catch (e) {
        debugPrint('[ERROR][MyPlots.init.crops] $e');
      }
    }
    ever(s.plots, (_) {
      final mine = s.plots[ownerCode] ?? const <Plot>[];
      prefs.setString(_kPlots, jsonEncode([for (final p in mine) _toJson(p)]));
    });
    ever(s.cropPlans, (_) {
      final codes = {
        for (final p in s.plots[ownerCode] ?? const <Plot>[]) p.code
      };
      prefs.setString(
          _kCrops,
          jsonEncode({
            for (final code in codes)
              if (s.cropPlans[code] != null)
                code: {
                  for (final e in s.cropPlans[code]!.entries)
                    '${e.key}': [for (final c in e.value) _cropToJson(c)],
                },
          }));
    });
    unawaited(syncPending());
  }

  static bool _syncing = false;

  /// Envoie à l'API (`POST /me/plots`) les parcelles restées sur le téléphone
  /// (relevées hors ligne ou avant l'ouverture de la route), puis garde leur id.
  static Future<void> syncPending() async {
    if (_syncing) return;
    _syncing = true;
    try {
      final s = Get.find<SessionService>();
      final me = Get.isRegistered<ProducerMeService>()
          ? Get.find<ProducerMeService>()
          : Get.put(ProducerMeService(), permanent: true);
      for (final p in [...s.plots[ownerCode] ?? const <Plot>[]]) {
        if (p.remoteId != null || p.areaHa <= 0) continue;
        try {
          final id =
              await me.createMyPlot(areaHa: p.areaHa, lat: p.lat, lng: p.lng);
          if (id == null) continue;
          final list = [...s.plots[ownerCode] ?? const <Plot>[]];
          final i = list.indexWhere((x) => x.code == p.code);
          if (i >= 0) list[i] = list[i].withRemoteId(id);
          s.plots[ownerCode] = list;
        } catch (e) {
          // Pas de réseau ou compte non lié : on réessaiera à la prochaine ouverture.
          debugPrint('[MyPlots.syncPending] ${p.code} : $e');
          break;
        }
      }
    } finally {
      _syncing = false;
    }
  }

  static Map<String, dynamic> _toJson(Plot p) => {
        'code': p.code,
        'area': p.area,
        'crops': p.crops,
        'status': p.status,
        'areaHa': p.areaHa,
        'lat': p.lat,
        'lng': p.lng,
        'label': p.label,
        'remoteId': p.remoteId,
      };

  static Map<String, dynamic> _cropToJson(Crop c) => {
        'short': c.short,
        'name': c.name,
        'variety': c.variety,
        'tint': c.tint.toARGB32(),
        'ink': c.ink.toARGB32(),
        'bar': c.bar.toARGB32(),
        'share': c.share,
        'quantity': c.quantity,
        'unit': c.unit,
      };

  static Crop _cropFromJson(Map<String, dynamic> j) => Crop(
        (j['short'] as String?) ?? '',
        (j['name'] as String?) ?? '',
        (j['variety'] as String?) ?? '',
        Color((j['tint'] as num?)?.toInt() ?? 0xFFE8F0E0),
        Color((j['ink'] as num?)?.toInt() ?? 0xFF1F3D2B),
        Color((j['bar'] as num?)?.toInt() ?? 0xFF1F3D2B),
        (j['share'] as num?)?.toInt() ?? 0,
        quantity: (j['quantity'] as num?)?.toDouble() ?? 0,
        unit: (j['unit'] as String?) ?? 'kg',
      );

  static Plot _fromJson(Map<String, dynamic> j) {
    final status = (j['status'] as String?) ?? 'Relevée';
    final (bg, ink) = statusColors(status);
    return Plot(
      (j['code'] as String?) ?? '—',
      (j['area'] as String?) ?? '',
      (j['crops'] as String?) ?? '—',
      status,
      bg,
      ink,
      areaHa: (j['areaHa'] as num?)?.toDouble() ?? 0,
      lat: (j['lat'] as num?)?.toDouble(),
      lng: (j['lng'] as num?)?.toDouble(),
      label: j['label'] as String?,
      remoteId: j['remoteId'] as String?,
    );
  }

  static (Color, Color) statusColors(String status) => switch (status) {
        'Surface déclarée' => (AppColors.amberIconBg, AppColors.amberInk),
        _ => (AppColors.blueSoft, AppColors.blueInk),
      };

  /// Lance le relevé GPS d'une nouvelle parcelle.
  static Future<void> survey() async {
    await init();
    await Get.toNamed(Routes.survey, arguments: owner());
  }

  /// Déclare (ou modifie) les cultures d'une parcelle déjà relevée.
  static Future<void> declareCrops(Plot p) async => Get.toNamed(Routes.crops,
      arguments: {'code': p.code, 'owner': owner(), 'area': p.areaHa});
}

String _ha(double v) => v % 1 == 0
    ? v.toStringAsFixed(0)
    : v.toStringAsFixed(2).replaceAll('.', ',');

/// Bloc « Mes parcelles » de l'onglet Cultures : liste des parcelles relevées
/// sur ce téléphone + bouton pour en relever une nouvelle.
class MyPlotsPanel extends StatefulWidget {
  const MyPlotsPanel({super.key});

  @override
  State<MyPlotsPanel> createState() => _MyPlotsPanelState();
}

class _MyPlotsPanelState extends State<MyPlotsPanel> {
  @override
  void initState() {
    super.initState();
    MyPlots.init();
  }

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    return Obx(() {
      s.plots.length; // dépendance réactive
      s.cropPlans.length;
      final plots = MyPlots.list();
      final total = plots.fold<double>(0, (t, p) => t + p.areaHa);
      return SpacePanel(
        icon: Symbols.pentagon_rounded,
        title: 'Relevées sur ce téléphone',
        sub: plots.isEmpty
            ? 'Pas encore envoyées à la coopérative'
            : '${plots.length} parcelle${plots.length > 1 ? 's' : ''} · ${_ha(total)} ha',
        action: plots.isEmpty
            ? null
            : const PillLink(label: 'Relever', onTap: MyPlots.survey),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plots.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                    'Aucune parcelle relevée pour l\'instant. Touchez « Relever une parcelle » en haut.',
                    style: jakarta(12.5, color: AppColors.muted, height: 1.4)),
              )
            else ...[
              for (final (i, p) in plots.indexed) ...[
                if (i > 0)
                  const Divider(
                      color: AppColors.divider,
                      height: 1,
                      thickness: 1,
                      indent: 66,
                      endIndent: 16),
                _PlotRow(p),
              ],
              const Divider(color: AppColors.divider, height: 1, thickness: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Row(children: [
                  const Sym(Symbols.smartphone_rounded,
                      size: 15, color: AppColors.faint),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                        'Gardées sur ce téléphone · envoi à la coopérative bientôt',
                        style: jakarta(11.5, color: AppColors.muted)),
                  ),
                ]),
              ),
            ],
          ],
        ),
      );
    });
  }
}

class _PlotRow extends StatelessWidget {
  const _PlotRow(this.p);
  final Plot p;

  @override
  Widget build(BuildContext context) {
    final hasCrops = p.crops.isNotEmpty && p.crops != '—';
    return Pressable(
      onTap: () => MyPlots.declareCrops(p),
      child: Container(
        color: Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          const IconTile(Symbols.pentagon_rounded,
              size: 40, radius: 13, bg: AppColors.sage, iconSize: 21),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(p.title,
                        style: jakarta(14, weight: FontWeight.w800)),
                  ),
                  const SizedBox(width: 6),
                  Text(p.status,
                      style: jakarta(10.5,
                          weight: FontWeight.w800, color: p.statusInk)),
                ]),
                const SizedBox(height: 1),
                Text(hasCrops ? p.crops : 'Touchez pour déclarer les cultures',
                    style: jakarta(12,
                        weight: hasCrops ? FontWeight.w600 : FontWeight.w500,
                        color:
                            hasCrops ? AppColors.inkSoft : AppColors.amberInk)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(p.areaHa > 0 ? '${_ha(p.areaHa)} ha' : p.area,
              style:
                  mono(12.5, weight: FontWeight.w700, color: AppColors.forest)),
          const SizedBox(width: 4),
          const Sym(Symbols.chevron_right_rounded,
              size: 20, color: AppColors.faint),
        ]),
      ),
    );
  }
}
