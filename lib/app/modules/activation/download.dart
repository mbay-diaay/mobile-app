import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../routes/app_routes.dart';
import '../../routes/slide_push_transition.dart';
import '../../services/api_client.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import '../../widgets/ring_progress.dart';
import '../lock/unlock.dart';
import 'phone.dart';

/// 04 · Activation · téléchargement réel de l’annuaire (plus de compteurs fictifs).
///
/// Piège historique : `done` était calculé hors `Obx` à partir de `loading`.
/// Quand l’API finissait après l’animation (anneau déjà à 100 %), ni
/// `AnimatedBuilder` ni `Obx` ne se reconstruisaient → CTA invisible à jamais
/// (« Réseau actif · synchronisation… » figé).
class DownloadController extends GetxController
    with GetSingleTickerProviderStateMixin {
  late final AnimationController progress;
  final loading = true.obs;
  final error = RxnString();
  final producerCount = 0.obs;
  final plotCount = 0.obs;

  /// Sortie de secours si l’annuaire bloque (session invalide, timeout…).
  final canExitToLogin = false.obs;

  /// CTA visible même si le sync traîne (anneau à 100 % + watchdog).
  final showContinue = false.obs;

  Timer? _uiWatchdog;
  Timer? _hardDeadline;
  var _finished = false;

  /// Budget sync réseau (court : l’utilisateur ne doit pas attendre 20 s+).
  static const _budget = Duration(seconds: 18);

  /// Dès que l’anneau atteint 100 %, on force l’UI « prêt » sous ce délai.
  static const _afterRing = Duration(milliseconds: 1500);

  @override
  void onInit() {
    super.onInit();
    progress = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1800));
    progress.addStatusListener(_onProgressStatus);
  }

  void _onProgressStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _uiWatchdog?.cancel();
    _uiWatchdog = Timer(_afterRing, () {
      if (isClosed || _finished) return;
      // Anneau à 100 % depuis 1,5 s : ne plus cacher le CTA derrière loading.
      showContinue.value = true;
      if (loading.value) {
        debugPrint(
            '[Download] watchdog UI — sync encore en cours, CTA forcé');
        error.value ??=
            'Synchronisation lente. Vous pouvez continuer ; l’annuaire se complétera plus tard.';
      }
    });
  }

  @override
  void onReady() {
    super.onReady();
    _run();
  }

  Future<void> _run() async {
    _finished = false;
    loading.value = true;
    error.value = null;
    canExitToLogin.value = false;
    showContinue.value = false;
    _uiWatchdog?.cancel();
    _hardDeadline?.cancel();
    progress.forward(from: 0);

    final session = Get.find<SessionService>();
    final api = Get.find<ApiClient>();
    // Jamais de MockData ici : annuaire API / cache uniquement.
    session.usingDemoCatalog.value = false;
    unawaited(session.clearDemoSeedFlag());

    // Sans JWT distant : on ne devrait pas être ici (ex. après inscription
    // en attente). Évite une boucle « Préparation… » sans fin.
    if (!api.hasRemoteJwt && !api.isLocalSession) {
      debugPrint('[Download] pas de session API — sortie vers connexion');
      _markReady(
        err:
            'Compte pas encore activé ou session manquante. Revenez à la connexion.',
        exitLogin: true,
      );
      return;
    }

    // Filet absolu : même si Future.timeout rate / hang Dart bizarre.
    _hardDeadline = Timer(_budget + const Duration(seconds: 2), () {
      if (isClosed || _finished) return;
      debugPrint('[Download] hard deadline — forcer fin UI');
      _markReady(
        err:
            'Téléchargement trop long. Vous pourrez réessayer ou revenir à la connexion.',
        exitLogin: true,
      );
    });

    try {
      await _syncCatalog(session).timeout(_budget, onTimeout: () {
        debugPrint('[Download] timeout ${_budget.inSeconds}s');
        if (error.value == null) {
          error.value =
              'Téléchargement trop long. Vous pourrez réessayer ou revenir à la connexion.';
        }
        canExitToLogin.value = true;
      });
    } catch (e) {
      debugPrint('[ERROR][Download._run] $e');
      error.value =
          'Téléchargement incomplet. Vous pourrez réessayer plus tard.';
      canExitToLogin.value = true;
    } finally {
      if (!_finished) {
        await _markReady();
      }
    }
  }

  Future<void> _syncCatalog(SessionService session) async {
    // Annuaire seul — les parcelles se chargent à l’ouverture des fiches.
    // (Avant : jusqu’à 4 × GET /plots à 6 s → hang UX même avec budget 25 s.)
    ApiException? err;
    try {
      err = await session
          .refreshProducers()
          .timeout(const Duration(seconds: 15), onTimeout: () {
        debugPrint('[Download] refreshProducers timeout 15s');
        return const ApiException(
          'NETWORK',
          'Délai dépassé sur l’annuaire',
        );
      });
    } on TimeoutException {
      err = const ApiException('NETWORK', 'Délai dépassé sur l’annuaire');
    }

    if (isClosed) return;

    if (err != null && session.producers.isEmpty) {
      error.value = err.userMessage;
      canExitToLogin.value = true;
    } else if (err != null) {
      error.value =
          'Annuaire partiel (${err.userMessage}). Vous pouvez continuer.';
    }

    producerCount.value = session.activeProducers.length;
    // Pas d’attente plots ici : estimation 0, hydratation lazy ensuite.
    plotCount.value = 0;
  }

  /// Termine l’état « sync » et garantit anneau à 100 % + CTA.
  Future<void> _markReady({String? err, bool exitLogin = false}) async {
    if (_finished && err == null) return;
    _finished = true;
    _hardDeadline?.cancel();
    _uiWatchdog?.cancel();
    if (err != null) error.value = err;
    if (exitLogin) canExitToLogin.value = true;
    loading.value = false;
    showContinue.value = true;
    await _ensureProgressDone();
  }

  Future<void> _ensureProgressDone() async {
    if (isClosed) return;
    if (progress.value < 1) {
      await progress.animateTo(1,
          duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
    }
  }

  Future<void> finish() async {
    await Get.find<SessionService>().completeActivation();
    Get.offAll(
      () => const UnlockView(),
      routeName: Routes.unlock,
      binding: BindingsBuilder.put(() => UnlockController()),
      opaque: true,
      transition: Transition.rightToLeft,
      curve: SlidePushTransition.curve,
      duration: Motion.page,
    );
  }

  /// Sortie claire si l’étape 4 bloque (inscription en attente, erreur API…).
  void exitToLogin() {
    SessionService.safeOffAllNamed(
      Routes.phone,
      arguments: {'mode': LoginMode.password},
    );
  }

  Future<void> retry() => _run();

  @override
  void onClose() {
    _uiWatchdog?.cancel();
    _hardDeadline?.cancel();
    progress.removeStatusListener(_onProgressStatus);
    progress.dispose();
    super.onClose();
  }
}

class DownloadView extends GetView<DownloadController> {
  const DownloadView({super.key});

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: AnimatedBuilder(
              animation: controller.progress,
              builder: (_, __) {
                final p = controller.progress.value;
                // Obx DOIT lire loading / showContinue : sinon, fin d’API après
                // l’animation → aucun rebuild → CTA jamais affiché.
                return Obx(() {
                  final loading = controller.loading.value;
                  final showCta = controller.showContinue.value || !loading;
                  final done = p >= 1 && showCta;
                  final nProd = controller.producerCount.value;
                  final nPlot = controller.plotCount.value;
                  final err = controller.error.value;
                  final exitLogin = controller.canExitToLogin.value;
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const FadeSlideIn(
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                StepLabel(4, onDark: false),
                                StepIndicator(step: 4, onDark: false),
                              ]),
                        ),
                        const SizedBox(height: 16),
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 80),
                          scale: .9,
                          child:
                              _HeroCard(p: p, done: done, error: err != null),
                        ),
                        const SizedBox(height: 16),
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 200),
                          child: _Item(
                            icon: Symbols.groups_rounded,
                            title: 'Producteurs de la SCOOP',
                            sub: done
                                ? (nProd == 0
                                    ? 'Aucune fiche pour l’instant'
                                    : '$nProd fiche${nProd > 1 ? 's' : ''} synchronisée${nProd > 1 ? 's' : ''}')
                                : 'Téléchargement de l’annuaire…',
                            value: done ? 1 : (p * 0.7).clamp(0.0, 0.95),
                          ),
                        ),
                        const SizedBox(height: 8),
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 270),
                          child: _Item(
                            icon: Symbols.pentagon_rounded,
                            title: 'Parcelles',
                            sub: done
                                ? (nPlot == 0
                                    ? 'Parcelles disponibles à l’ouverture des fiches'
                                    : '$nPlot parcelle${nPlot > 1 ? 's' : ''} chargée${nPlot > 1 ? 's' : ''}')
                                : 'Préparation…',
                            value: done ? 1 : (p * 0.4).clamp(0.0, 0.9),
                          ),
                        ),
                        const SizedBox(height: 8),
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 340),
                          child: _Item(
                            icon: Symbols.lock_rounded,
                            title: 'Session sécurisée',
                            sub: 'PIN local · jetons API dans le trousseau',
                            value: done ? 1 : (p * 0.9).clamp(0.0, 0.95),
                          ),
                        ),
                        if (err != null) ...[
                          const SizedBox(height: 12),
                          Text(err,
                              textAlign: TextAlign.center,
                              style: jakarta(12,
                                  color: AppColors.coral,
                                  weight: FontWeight.w600)),
                        ],
                        const Spacer(),
                        AnimatedSwitcher(
                          duration: Motion.medium,
                          child: done
                              ? Column(
                                  key: ValueKey(exitLogin ? 'exit' : 'go'),
                                  children: [
                                    if (exitLogin) ...[
                                      SwipeCta(
                                          label: 'Glissez vers la connexion',
                                          onConfirm: () async =>
                                              controller.exitToLogin()),
                                      const SizedBox(height: 12),
                                      FlatButton(
                                        label: 'Réessayer le téléchargement',
                                        bg: Colors.transparent,
                                        fg: AppColors.forest,
                                        border: AppColors.sage,
                                        onTap: controller.retry,
                                      ),
                                    ] else
                                      SwipeCta(
                                          label: 'Glissez pour continuer',
                                          onConfirm: controller.finish),
                                  ],
                                )
                              : Row(
                                  key: const ValueKey('net'),
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const PulseDot(color: AppColors.green),
                                    const SizedBox(width: 4),
                                    Text('Réseau actif · synchronisation…',
                                        style: jakarta(12,
                                            weight: FontWeight.w600,
                                            color: AppColors.muted)),
                                  ],
                                ),
                        ),
                      ]);
                });
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.p, required this.done, this.error = false});
  final double p;
  final bool done;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
            color: AppColors.forest, borderRadius: BorderRadius.circular(28)),
        child: Row(children: [
          RingProgress(
            value: p,
            size: 112,
            thickness: 12,
            color: error ? AppColors.coral : AppColors.lime,
            track: AppColors.white(.12),
            inner: AppColors.forest,
            child: AnimatedSwitcher(
              duration: Motion.medium,
              child: done
                  ? Icon(
                      error ? Symbols.warning_rounded : Symbols.check_rounded,
                      key: ValueKey(error ? 'warn' : 'ok'),
                      size: 48,
                      color: error ? AppColors.coral : AppColors.lime,
                      weight: 700)
                  : Column(
                      key: const ValueKey('p'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                          Text.rich(TextSpan(children: [
                            TextSpan(
                                text: '${(p * 100).round()}',
                                style: display(30,
                                    color: Colors.white, height: 1)),
                            TextSpan(
                                text: '%',
                                style: display(16, color: Colors.white)),
                          ])),
                        ]),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  done
                      ? (error ? 'Téléchargement partiel' : 'Téléphone prêt')
                      : 'Préparation du téléphone',
                  style: jakarta(20,
                      weight: FontWeight.w800,
                      color: Colors.white,
                      tracking: -.02,
                      height: 1.1)),
              const SizedBox(height: 6),
              Text(
                done
                    ? (error
                        ? 'Annuaire incomplet — réessayez ou reconnectez-vous.'
                        : 'Données de votre SCOOP synchronisées.')
                    : 'Récupération de l’annuaire sur le serveur…',
                style: jakarta(12, color: AppColors.white(.7), height: 1.4),
              ),
            ]),
          ),
        ]),
      );
}

class _Item extends StatelessWidget {
  const _Item(
      {required this.icon,
      required this.title,
      required this.sub,
      required this.value});
  final IconData icon;
  final String title;
  final String sub;
  final double value;

  @override
  Widget build(BuildContext context) {
    final done = value >= 1;
    final active = value > 0 && !done;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: active ? AppColors.forest : AppColors.sage, width: 1.2),
      ),
      child: Row(children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: done ? AppColors.lime : AppColors.sage,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Sym(done ? Symbols.check_rounded : icon,
              size: 22, color: AppColors.forest),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: jakarta(14, weight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(sub, style: jakarta(12, color: AppColors.muted)),
              if (active) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: value,
                    minHeight: 4,
                    backgroundColor: AppColors.sage,
                    color: AppColors.forest,
                  ),
                ),
              ],
            ],
          ),
        ),
      ]),
    );
  }
}
