import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../services/network_service.dart';
import '../../services/outbox_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import 'space_widgets.dart';

/// Parcelles relevées par le producteur lui-même, avec les écrans du relevé
/// technicien (`survey` → `survey_done` → `crops`).
///
/// Source de vérité : Drift (`local_plots` + `local_crop_plans`), plus
/// SharedPreferences. L'envoi parcelle passe par `POST /me/plots` via l'outbox.
/// Les cultures producteur restent locales tant qu'aucune route `/me/crops`
/// n'est au contrat.
class MyPlots {
  MyPlots._();

  /// Clé locale des parcelles du producteur dans `SessionService.plots`.
  static const ownerCode = 'MOI';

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

  /// Parcelles relevées sur ce téléphone (avec les cultures déclarées).
  static List<Plot> list() => [
        for (final p in Get.find<SessionService>().plotsOf(owner()))
          if (p.surveyedHere) p
      ];

  /// Parcelles déjà enregistrées à la coopérative, gardées sur le téléphone.
  static List<Plot> registered() => [
        for (final p in Get.find<SessionService>().plotsOf(owner()))
          if (!p.surveyedHere) p
      ];

  static bool _ready = false;

  /// Recharge les parcelles Drift (et migre l'ancien cache prefs une fois).
  static Future<void> init() async {
    if (_ready) return;
    _ready = true;
    final s = Get.find<SessionService>();
    await s.restoreProducerSpace();
    unawaited(syncPending());
  }

  static bool _syncing = false;

  /// Envoie les parcelles restées sur le téléphone via l'outbox (`POST /me/plots`).
  static Future<void> syncPending() async {
    if (_syncing) return;
    _syncing = true;
    try {
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().flush();
      }
    } catch (e) {
      debugPrint('[MyPlots.syncPending] $e');
    } finally {
      _syncing = false;
    }
  }

  /// Lance le relevé GPS d'une nouvelle parcelle.
  static Future<void> survey() async {
    await init();
    await Get.find<SessionService>().bumpPlotSeqFromStore();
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
        title: 'prod.plots.localTitle'.tr,
        sub: plots.isEmpty
            ? 'prod.plots.localEmptySub'.tr
            : '${plots.length} parcelle${plots.length > 1 ? 's' : ''}, ${_ha(total)} ha',
        action: plots.isEmpty
            ? null
            : const PillLink(label: 'Relever', onTap: MyPlots.survey),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plots.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('prod.plots.localEmpty'.tr,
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
                    child: Text(_localSendHint(plots),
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

String _localSendHint(List<Plot> plots) {
  final pending = plots.where((p) => p.remoteId == null).length;
  if (pending == 0) return 'prod.plots.localSent'.tr;
  if (pending < plots.length) return 'prod.plots.localPartial'.tr;
  final offline = Get.isRegistered<NetworkService>() &&
      !Get.find<NetworkService>().online.value;
  return offline ? 'prod.plots.localKept'.tr : 'prod.plots.localSending'.tr;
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
