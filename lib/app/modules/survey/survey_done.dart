import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_map.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import '../../widgets/retry.dart';
import '../producer_space/my_plots.dart';

/// 17 · Relevé terminé : la carte, la surface et une seule action.
/// Technicien : glisser valide la géométrie, puis ouvre les cultures.
/// Producteur (ou parcelle sans contour) : glisser ouvre les cultures.
class SurveyDoneView extends StatefulWidget {
  const SurveyDoneView({super.key});

  @override
  State<SurveyDoneView> createState() => _SurveyDoneViewState();
}

class _SurveyDoneViewState extends State<SurveyDoneView> {
  late final Map args = (Get.arguments as Map?) ?? {};
  late final Producer owner =
      (args['owner'] as Producer?) ?? MockData.producers[8];
  late final Plot plot = args['plot'] as Plot;

  /// Angles de la parcelle ; vide pour une saisie longueur × largeur.
  late final List<LatLng> contour =
      (args['contour'] as List<LatLng>?) ?? const [];

  /// Points générés à partir de la surface : rien à valider.
  late final bool estimated = args['estimated'] == true;

  bool get canValidate =>
      owner.code != MyPlots.ownerCode && contour.length >= 3 && !estimated;

  void _close() => Get.until((route) =>
      route.settings.name == Routes.shell ||
      route.settings.name == Routes.producerHome ||
      route.settings.name == Routes.producerPlanForm ||
      route.isFirst);

  Future<void> _next() async {
    if (canValidate) {
      final ok = await runWithRetry(
          () => Get.find<SessionService>().validatePlot(owner, plot),
          title: 'Géométrie non validée');
      if (!ok) return;
    }
    Get.offNamed(Routes.crops, arguments: {
      'code': plot.code,
      'owner': owner,
      'area': plot.areaHa,
    });
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: Column(children: [
          Expanded(
            child: Stack(children: [
              Positioned.fill(
                child: contour.isEmpty
                    ? const ColoredBox(
                        color: AppColors.forest,
                        child: Center(
                            child: Sym(Symbols.square_foot_rounded,
                                size: 72, color: AppColors.lime)),
                      )
                    : AppMap(fit: contour, layers: plotContourLayers(contour)),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                  child: Row(children: [
                    SquareIconButton(
                        size: 38,
                        icon: Symbols.close_rounded,
                        onTap: _close),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Chip2(
                        label: '${owner.name} · ${plot.code}',
                        bg: Colors.white,
                        fg: AppColors.ink,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Parcelle enregistrée', style: display(22)),
                    const SizedBox(height: 4),
                    FadeSlideIn(
                      child: CountUp(
                        value: plot.areaHa,
                        decimals: 2,
                        prefix: '≈ ',
                        suffix: ' ha',
                        style: display(40, color: AppColors.forest, height: 1.1),
                        suffixStyle: jakarta(18,
                            weight: FontWeight.w800, color: AppColors.forest),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      canValidate
                          ? 'Vérifiez le contour sur la carte, puis validez.'
                          : 'Ajoutez maintenant les cultures de la parcelle.',
                      style: jakarta(13, color: AppColors.muted),
                    ),
                    const SizedBox(height: 14),
                    SwipeCta(
                      label: canValidate
                          ? 'Glissez pour valider la géométrie'
                          : 'Glissez pour ajouter les cultures',
                      busyLabel: 'Validation…',
                      icon: canValidate
                          ? Symbols.verified_rounded
                          : Symbols.potted_plant_rounded,
                      onConfirm: _next,
                    ),
                  ]),
            ),
          ),
        ]),
      ),
    );
  }
}
