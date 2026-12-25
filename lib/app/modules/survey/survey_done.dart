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
import '../../widgets/confirm_sheet.dart';
import '../../widgets/layout.dart';
import '../../widgets/retry.dart';
import '../producer_space/my_plots.dart';

/// 17 · Relevé terminé : la carte, la surface, « valider » ou « reprendre ».
/// La parcelle n'est enregistrée qu'à la validation, chaque action est confirmée.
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

  /// Points générés à partir de la surface : ce n'est pas un contour relevé.
  late final bool estimated = args['estimated'] == true;

  bool get hasContour => contour.length >= 3 && !estimated;

  /// Le producteur ne valide pas sa géométrie sur le serveur : la coopérative le fait.
  bool get isProducer => owner.code == MyPlots.ownerCode;

  /// Plan par défaut ; la vue satellite montre les champs, que le plan ne dessine pas.
  bool satellite = false;

  /// Parcelle déjà envoyée (la validation a échoué ensuite) : ne pas la recréer.
  Plot? _saved;

  /// Verrou : un second glisser ne recrée pas la parcelle.
  bool _busy = false;

  void _leave() => Get.until((route) =>
      route.settings.name == Routes.shell ||
      route.settings.name == Routes.producerHome ||
      route.settings.name == Routes.producerPlanForm ||
      route.isFirst);

  Future<void> _close() async {
    if (_saved == null &&
        !await confirmSheet(
          title: 'Quitter sans enregistrer ?',
          message:
              'Cette parcelle n’est pas encore validée : elle sera perdue.',
          confirmLabel: 'Oui, quitter',
          cancelLabel: 'Non',
          destructive: true,
        )) {
      return;
    }
    _leave();
  }

  Future<void> _redo() async {
    final confirmed = await confirmSheet(
      title: 'Reprendre le relevé ?',
      message: 'Ce relevé sera effacé et vous recommencez.',
      confirmLabel: 'Oui, reprendre',
      cancelLabel: 'Non',
      icon: Symbols.replay_rounded,
      destructive: true,
    );
    if (!confirmed) return;
    final saved = _saved;
    if (saved != null) {
      final deleted = await runWithRetry(
          () => Get.find<SessionService>().deletePlot(owner, saved),
          title: 'Parcelle non effacée');
      if (!deleted) return;
    }
    Get.offNamed(Routes.survey, arguments: owner);
  }

  Future<void> _validate() async {
    if (_busy) return;
    setState(() => _busy = true);
    final area = plot.areaHa.toStringAsFixed(2).replaceAll('.', ',');
    final confirmed = await confirmSheet(
      title: 'Valider cette parcelle ?',
      message: '≈ $area ha sur la fiche de ${owner.name}.',
      confirmLabel: 'Oui, valider',
      cancelLabel: 'Non',
      icon: Symbols.verified_rounded,
    );
    if (!confirmed) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    final session = Get.find<SessionService>();
    if (_saved == null) {
      final sent = await runWithRetry(() async {
        final id = await session.sendPlot(owner, plot,
            // Points de test compris : le technicien les garde pour voir la forme sur la carte.
            contour: contour.length >= 3 && (hasContour || !isProducer)
                ? [
                    for (final point in contour)
                      [point.latitude, point.longitude]
                  ]
                : null);
        final stored = (id == null ? plot : plot.withRemoteId(id)).copyWith(
            clientId: plot.clientId ?? session.newPlotClientId(),
            origin: 'local');
        await session.addPlot(owner, stored, stored.areaHa);
        _saved = stored;
      }, title: 'Parcelle non enregistrée', acceptNetworkAsSuccess: true);
      if (!sent) {
        if (mounted) setState(() => _busy = false);
        return;
      }
    }
    if (hasContour && !isProducer) {
      final validated = await runWithRetry(
          () => session.validatePlot(owner, _saved!),
          title: 'Géométrie non validée',
          acceptNetworkAsSuccess: true);
      if (!validated) {
        if (mounted) setState(() => _busy = false);
        return;
      }
    }
    final title =
        hasContour && !isProducer ? 'Parcelle validée' : 'Parcelle enregistrée';
    showSuccess(title, owner.name);
    Get.offNamed(Routes.success,
        arguments: isProducer
            ? {
                'title': title,
                'sub':
                    'Parcelle enregistrée. Ensuite : planifier la culture, noter une charge, puis voir vos finances.',
                'cta': 'prod.survey.planCrop'.tr,
                'route': Routes.producerPlanForm,
                'args': {
                  'plotCode': (_saved ?? plot).code,
                  'plotId': (_saved ?? plot).remoteId ?? '',
                  'plotClientId': (_saved ?? plot).localId,
                },
                'showHome': true,
                'extraCta': 'prod.home.tileExpense'.tr,
                'extraRoute': Routes.producerExpenseNew,
                'extraArgs': {
                  'plotCode': (_saved ?? plot).code,
                  'plotId': (_saved ?? plot).remoteId ?? '',
                  'plotClientId': (_saved ?? plot).localId,
                },
              }
            : {
                'title': title,
                'sub': 'Continuez en ajoutant une culture.',
                'cta': 'Ajouter une culture',
                'route': Routes.crops,
                'args': {
                  'code': plot.code,
                  'owner': owner,
                  'area': plot.areaHa
                },
                'showHome': false,
              });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: StatusBarStyle(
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
                        : AppMap(
                            fit: contour,
                            satellite: satellite,
                            layers: plotContourLayers(contour,
                                color: satellite
                                    ? AppColors.lime
                                    : AppColors.forest)),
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
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Chip2(
                              label: '${owner.name} · ${plot.code}',
                              bg: Colors.white,
                              fg: AppColors.ink,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                            ),
                          ),
                        ),
                        if (contour.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          SquareIconButton(
                              size: 38,
                              icon: satellite
                                  ? Symbols.map_rounded
                                  : Symbols.satellite_alt_rounded,
                              onTap: () =>
                                  setState(() => satellite = !satellite)),
                        ],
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
                        Text('Vérifiez la parcelle', style: display(22)),
                        if (estimated)
                          Text(
                              'Points de test : le contour n’a pas été relevé.',
                              style: jakarta(12, color: AppColors.muted)),
                        const SizedBox(height: 4),
                        FadeSlideIn(
                          child: CountUp(
                            value: plot.areaHa,
                            decimals: 2,
                            prefix: '≈ ',
                            suffix: ' ha',
                            style: display(40,
                                color: AppColors.forest, height: 1.1),
                            suffixStyle: jakarta(18,
                                weight: FontWeight.w800,
                                color: AppColors.forest),
                          ),
                        ),
                        const SizedBox(height: 14),
                        SwipeCta(
                          label: estimated
                              ? 'Glissez pour enregistrer'
                              : 'Glissez pour valider',
                          busyLabel: 'Validation…',
                          icon: Symbols.verified_rounded,
                          onConfirm: _busy ? null : _validate,
                        ),
                        const SizedBox(height: 10),
                        FlatButton(
                          label: 'Reprendre le relevé',
                          icon: Symbols.replay_rounded,
                          height: 50,
                          radius: 16,
                          onTap: _redo,
                        ),
                      ]),
                ),
              ),
            ]),
          ),
        ));
  }
}
