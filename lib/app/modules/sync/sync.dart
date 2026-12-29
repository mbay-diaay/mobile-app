import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/models.dart';
import '../../routes/app_routes.dart';
import '../../services/network_service.dart';
import '../../services/outbox_service.dart';
import '../../services/session_service.dart';
import '../producer/producer_detail.dart' show ProducerDetailController;
import '../producer_space/unconfirmed_panel.dart';
import '../tech/tech_field_pages.dart' show TechDossierDetailPage;
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import '../../widgets/local_paging.dart';

/// 20 · Synchronisation hors ligne (à corriger) — 21 · envoi en cours.
class SyncController extends GetxController
    with GetSingleTickerProviderStateMixin {
  final net = Get.find<NetworkService>();
  final session = Get.find<SessionService>();
  late final AnimationController send = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 3600));
  final sent = false.obs;
  var _lastFlushed = 0;
  late final Worker _w;

  /// Fenêtres locales (pas de loader infini quand shown ≥ total).
  final toFixPaging = LocalPaging(pageSize: 30, animCap: 8);
  final pendingPaging = LocalPaging(pageSize: 30, animCap: 8);
  Worker? _toFixReset;
  Worker? _pendingReset;

  @override
  void onInit() {
    super.onInit();
    send.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        // Ne vide la file UI que si le flush a vraiment envoyé quelque chose.
        session.markSent(flushed: _lastFlushed);
        sent.value = _lastFlushed > 0;
      }
    });
    _w = ever(net.online, (_) => _maybeSend());
    _toFixReset = ever(session.toFix, (_) => toFixPaging.reset());
    _pendingReset = ever(session.pending, (_) => pendingPaging.reset());
    unawaited(session.refreshPendingFromOutbox());
  }

  @override
  void onReady() {
    super.onReady();
    _maybeSend();
  }

  Future<void> _maybeSend() async {
    if (net.online.value && session.pending.isNotEmpty && !send.isAnimating) {
      _lastFlushed = 0;
      if (Get.isRegistered<OutboxService>()) {
        _lastFlushed = await Get.find<OutboxService>().flush();
      }
      // Animation « envoyé » seulement si au moins une mutation est partie.
      if (_lastFlushed > 0) {
        Future.delayed(
            const Duration(milliseconds: 500), () => send.forward(from: 0));
      }
    } else if (!net.online.value) {
      send.stop();
    }
  }

  /// Nombre d'éléments déjà envoyés selon l'avancement.
  int sentCount(int total) => (send.value * total).floor();

  @override
  void onClose() {
    _w.dispose();
    _toFixReset?.dispose();
    _pendingReset?.dispose();
    send.dispose();
    super.onClose();
  }
}

class SyncView extends GetView<SyncController> {
  const SyncView({super.key});

  @override
  Widget build(BuildContext context) {
    final s = controller.session;
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        body: Column(children: [
          DarkHeader(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
            child: Obx(() {
              final online = controller.net.online.value;
              final sent = controller.sent.value;
              final outbox = Get.isRegistered<OutboxService>()
                  ? Get.find<OutboxService>()
                  : null;
              final errors = (outbox?.errorCount.value ?? 0) +
                  (outbox?.deadCount.value ?? 0);
              final (
                IconData icon,
                Color bg,
                Color fg,
                String title,
                String sub
              ) = errors > 0
                  ? (
                      Symbols.error_rounded,
                      AppColors.coral,
                      AppColors.maroon,
                      'sync.errorsTitle'.tr,
                      (outbox?.deadCount.value ?? 0) > 0
                          ? 'sync.deadHint'.tr
                          : 'sync.retryHint'.tr
                    )
                  : sent || (online && s.pending.isEmpty)
                      ? (
                          Symbols.cloud_done_rounded,
                          AppColors.lime,
                          AppColors.forest,
                          'sync.allSent'.tr,
                          'sync.allSentSub'.tr
                        )
                      : online
                          ? (
                              Symbols.cloud_sync_rounded,
                              AppColors.lime,
                              AppColors.forest,
                              'sync.sending'.tr,
                              'sync.sendingSub'.tr
                            )
                          : (
                              Symbols.cloud_off_rounded,
                              AppColors.white(.1),
                              Colors.white,
                              '${s.toFix.length} élément${s.toFix.length > 1 ? 's' : ''} à corriger',
                              'sync.offlineWait'.tr
                            );
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      SquareIconButton.onDark(onTap: Get.back),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Text('sync.title'.tr,
                              style: jakarta(13,
                                  weight: FontWeight.w700,
                                  color: Colors.white))),
                      Chip2(
                        label: online
                            ? 'offline.networkOn'.tr
                            : 'offline.network'.tr,
                        icon: online
                            ? Symbols.wifi_rounded
                            : Symbols.wifi_off_rounded,
                        bg: AppColors.white(.1),
                        fg: Colors.white,
                        // Masqué : le toucher basculait en hors ligne simulé.
                        // La pastille affiche seulement l'état réel du réseau.
                        // onTap: () {
                        //   controller.net.toggle();
                        //   showToast(
                        //     controller.net.online.value
                        //         ? 'offline.toastOn'.tr
                        //         : 'offline.toastOff'.tr,
                        //     icon: controller.net.online.value
                        //         ? Symbols.wifi_rounded
                        //         : Symbols.wifi_off_rounded,
                        //   );
                        // },
                      ),
                    ]),
                    const SizedBox(height: 14),
                    AnimatedSwitcher(
                      duration: Motion.medium,
                      transitionBuilder: (w, a) => FadeTransition(
                        opacity: a,
                        child: ScaleTransition(
                            scale: Tween(begin: .9, end: 1.0).animate(a),
                            child: w),
                      ),
                      child: Row(key: ValueKey(title), children: [
                        online && !sent && s.pending.isNotEmpty
                            ? Spin(
                                child: IconTile(icon,
                                    size: 60,
                                    radius: 20,
                                    bg: bg,
                                    fg: fg,
                                    iconSize: 32))
                            : FadeSlideIn(
                                scale: .3,
                                offset: Offset.zero,
                                curve: Curves.elasticOut,
                                duration: const Duration(milliseconds: 1000),
                                child: IconTile(icon,
                                    size: 60,
                                    radius: 20,
                                    bg: bg,
                                    fg: fg,
                                    iconSize: 32),
                              ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(title,
                                    style: jakarta(22,
                                        weight: FontWeight.w800,
                                        color: Colors.white,
                                        tracking: -.03,
                                        height: 1.1)),
                                const SizedBox(height: 4),
                                Text(sub,
                                    style: jakarta(12,
                                        color: AppColors.white(.7))),
                              ]),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 14),
                    AnimatedSwitcher(
                      duration: Motion.medium,
                      child: online
                          ? AnimatedBuilder(
                              key: const ValueKey('bar'),
                              animation: controller.send,
                              builder: (_, __) => ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: sent ? 1 : controller.send.value,
                                  minHeight: 8,
                                  backgroundColor: AppColors.white(.12),
                                  color: AppColors.lime,
                                ),
                              ),
                            )
                          : Container(
                              key: const ValueKey('off'),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                  color: AppColors.white(.08),
                                  borderRadius: BorderRadius.circular(14)),
                              child: Row(children: [
                                const Sym(Symbols.schedule_send_rounded,
                                    size: 16, color: AppColors.lime),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                      "L'envoi partira tout seul quand le réseau reviendra.",
                                      style: jakarta(11, color: Colors.white)),
                                ),
                              ]),
                            ),
                    ),
                  ]);
            }),
          ),
          Expanded(
            child: Obx(() {
              final issues = s.toFix.toList();
              final pending = s.pending.toList();
              final sentItems = s.recentSent.toList();
              final refusedItems = s.recentRefused.toList();
              final online = controller.net.online.value;
              final outbox = Get.isRegistered<OutboxService>()
                  ? Get.find<OutboxService>()
                  : null;
              final errorN = (outbox?.errorCount.value ?? 0) +
                  (outbox?.deadCount.value ?? 0);
              final fixPage = controller.toFixPaging;
              final pendPage = controller.pendingPaging;
              final visibleIssues = fixPage.visibleOf(issues);
              final visiblePending = pendPage.visibleOf(pending);
              final fixMore = fixPage.hasMore(issues.length);
              final pendMore = pendPage.hasMore(pending.length);

              return ListView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                    16, 14, 16, 16 + MediaQuery.paddingOf(context).bottom),
                children: [
                  if (s.appRole.value == AppRole.producer &&
                      s.showUnconfirmedBanner) ...[
                    const FadeSlideIn(
                      child: Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: UnconfirmedProducerBanner(),
                      ),
                    ),
                  ],
                  if (errorN > 0) ...[
                    FadeSlideIn(
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                            color: AppColors.redSoft,
                            borderRadius: BorderRadius.circular(20)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(children: [
                              const IconTile(Symbols.error_rounded,
                                  size: 36,
                                  radius: 12,
                                  bg: AppColors.coral,
                                  fg: AppColors.maroon,
                                  iconSize: 18),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                    (outbox?.deadCount.value ?? 0) > 0
                                        ? 'sync.deadHint'.tr
                                        : 'sync.retryHint'.tr,
                                    style: jakarta(12.5,
                                        weight: FontWeight.w700,
                                        color: AppColors.maroon)),
                              ),
                            ]),
                            if ((outbox?.deadCount.value ?? 0) > 0 ||
                                (outbox?.errorCount.value ?? 0) > 0) ...[
                              const SizedBox(height: 10),
                              Pressable(
                                onTap: () async {
                                  if (outbox == null) return;
                                  await outbox.retryBlocked();
                                  await s.refreshPendingFromOutbox();
                                },
                                child: Container(
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                      color: AppColors.forest,
                                      borderRadius: BorderRadius.circular(12)),
                                  child: Text('common.retry'.tr,
                                      style: jakarta(13,
                                          weight: FontWeight.w800,
                                          color: Colors.white)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (issues.isNotEmpty) ...[
                    _SectionTitle(
                        count: issues.length,
                        label: issues.length > fixPage.pageSize
                            ? 'À corriger · ${visibleIssues.length}/${issues.length}'
                            : 'sync.toFix'.tr,
                        bg: AppColors.coral,
                        fg: AppColors.maroon),
                    const SizedBox(height: 8),
                    for (final (i, issue) in visibleIssues.indexed)
                      FadeSlideIn(
                        key: ValueKey(issue.title),
                        delay: i >= fixPage.animCap
                            ? Duration.zero
                            : Motion.stagger(i, base: 200, step: 80),
                        offset: const Offset(-40, 0),
                        child: Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _IssueCard(issue: issue)),
                      ),
                    if (fixMore || fixPage.loadingMore.value)
                      PagedListFooter(
                        hasMore: fixMore,
                        loading: fixPage.loadingMore.value,
                        onLoadMore: () => fixPage.loadMore(issues.length),
                      ),
                    const SizedBox(height: 4),
                  ],
                  if (pending.isEmpty)
                    FadeSlideIn(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20)),
                        child: Row(children: [
                          const IconTile(Symbols.done_all_rounded,
                              size: 40, radius: 13),
                          const SizedBox(width: 12),
                          Expanded(
                              child: Text('sync.empty'.tr,
                                  style: jakarta(13, weight: FontWeight.w700))),
                        ]),
                      ),
                    )
                  else ...[
                    _SectionTitle(
                        count: pending.length,
                        label: pending.length > pendPage.pageSize
                            ? 'sync.pendingCount'.trParams({
                                'shown': '${visiblePending.length}',
                                'total': '${pending.length}',
                              })
                            : 'sync.pendingShort'.tr,
                        bg: AppColors.amberSoft,
                        fg: AppColors.amberInk),
                    const SizedBox(height: 8),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 350),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 2),
                        decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20)),
                        child: AnimatedBuilder(
                          animation: controller.send,
                          builder: (_, __) {
                            final done = online
                                ? controller.sentCount(pending.length)
                                : 0;
                            return Column(children: [
                              for (final (i, it) in visiblePending.indexed)
                                _PendingRow(
                                    item: it,
                                    last: i == visiblePending.length - 1 &&
                                        !pendMore,
                                    state: !online ? 0 : (i < done ? 2 : 1),
                                    onSendAnyway: it.unsure &&
                                            it.mutationId != null &&
                                            outbox != null
                                        ? () async {
                                            await outbox.forceResendUnsure(
                                                it.mutationId!);
                                            await s.refreshPendingFromOutbox();
                                          }
                                        : null,
                                    onAlreadyReceived: it.unsure &&
                                            it.mutationId != null &&
                                            outbox != null
                                        ? () async {
                                            await outbox.markUnsureReceived(
                                                it.mutationId!);
                                            await s.refreshPendingFromOutbox();
                                          }
                                        : null,
                                    onRetakePhoto: it.photoIssue
                                        ? () async {
                                            final found =
                                                await s.producerForPhotoIssue(
                                              clientCode: it.clientCode,
                                              mutationId: it.mutationId,
                                            );
                                            if (found != null) {
                                              Get.toNamed(Routes.producer,
                                                  arguments: found);
                                            }
                                          }
                                        : null,
                                    onConfirmDossier: it.dossierConfirm &&
                                            it.mutationId != null &&
                                            outbox != null
                                        ? () async {
                                            await outbox.confirmFoundDossier(
                                                it.mutationId!);
                                            await s.refreshPendingFromOutbox();
                                          }
                                        : null,
                                    onRejectDossier: it.dossierConfirm &&
                                            it.mutationId != null &&
                                            outbox != null
                                        ? () async {
                                            await outbox.rejectFoundDossier(
                                                it.mutationId!);
                                            await s.refreshPendingFromOutbox();
                                          }
                                        : null),
                            ]);
                          },
                        ),
                      ),
                    ),
                    if (pendMore || pendPage.loadingMore.value)
                      PagedListFooter(
                        hasMore: pendMore,
                        loading: pendPage.loadingMore.value,
                        onLoadMore: () => pendPage.loadMore(pending.length),
                      ),
                  ],
                  if (refusedItems.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _SectionTitle(
                        count: refusedItems.length,
                        label: 'sync.refusedSection'.tr,
                        bg: AppColors.coral,
                        fg: AppColors.maroon),
                    const SizedBox(height: 8),
                    FadeSlideIn(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 2),
                        decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20)),
                        child: Column(children: [
                          for (final (i, it) in refusedItems.indexed)
                            _PendingRow(
                                item: it,
                                last: i == refusedItems.length - 1,
                                state: 3,
                                onFix: it.refusedEdit && it.fixTarget != null
                                    ? () => _openFix(s, it.fixTarget!)
                                    : null,
                                onAbandon: it.refusedEdit &&
                                        it.mutationId != null &&
                                        outbox != null
                                    ? () async {
                                        await outbox
                                            .abandonRefused(it.mutationId!);
                                        await s.refreshPendingFromOutbox();
                                      }
                                    : null),
                        ]),
                      ),
                    ),
                  ],
                  if (sentItems.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _SectionTitle(
                        count: sentItems.length,
                        label: 'sync.sentSection'.tr,
                        bg: AppColors.lime,
                        fg: AppColors.forest),
                    const SizedBox(height: 8),
                    FadeSlideIn(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 2),
                        decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20)),
                        child: Column(children: [
                          for (final (i, it) in sentItems.indexed)
                            _PendingRow(
                                item: it,
                                last: i == sentItems.length - 1,
                                state: 2),
                        ]),
                      ),
                    ),
                  ],
                ],
              );
            }),
          ),
        ]),
      ),
    );
  }
}

/// Ouvre l'écran où corriger une saisie refusée par le serveur.
void _openFix(SessionService s, String target) {
  final sep = target.indexOf(':');
  final kind = sep < 0 ? target : target.substring(0, sep);
  final arg = sep < 0 ? '' : target.substring(sep + 1);
  switch (kind) {
    case 'producer' || 'producerPlots':
      final p = s.producerForAnyCode(arg);
      if (p == null) return;
      Get.toNamed(Routes.producer, arguments: p);
      // Parcelle refusée : la fiche s'ouvre sur l'onglet Parcelles.
      if (kind == 'producerPlots') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (Get.isRegistered<ProducerDetailController>()) {
            Get.find<ProducerDetailController>().tab.value = 1;
          }
        });
      }
    case 'dossier':
      Get.to(() => TechDossierDetailPage(id: arg));
    case 'prices':
      Get.toNamed(Routes.techPrices);
    case 'operations':
      Get.toNamed(Routes.techOperations);
    case 'assist':
      Get.toNamed(Routes.techAssist);
    case 'profile':
      Get.toNamed(Routes.accountEdit);
    case 'settings':
      Get.toNamed(Routes.accountSettings);
    case 'fiche':
      Get.toNamed(Routes.accountFiche);
    case 'myDossier':
      Get.toNamed(Routes.producerDossier);
    case 'myPlots':
      Get.toNamed(Routes.producerPlotsMap);
    case 'campaigns':
      Get.toNamed(Routes.producerCampaigns);
    case 'plans':
      Get.toNamed(Routes.producerPlans);
    case 'finances':
      Get.toNamed(Routes.producerFinances);
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(
      {required this.count,
      required this.label,
      required this.bg,
      required this.fg});
  final int count;
  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
          constraints: const BoxConstraints(minWidth: 22),
          height: 22,
          decoration:
              BoxDecoration(color: bg, borderRadius: BorderRadius.circular(11)),
          alignment: Alignment.center,
          child: Text('$count',
              style: jakarta(11, weight: FontWeight.w800, color: fg)),
        ),
        const SizedBox(width: 6),
        Text(label, style: jakarta(12, weight: FontWeight.w800)),
      ]);
}

class _IssueCard extends StatelessWidget {
  const _IssueCard({required this.issue});
  final SyncIssue issue;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconTile(issue.icon,
              size: 36,
              radius: 12,
              bg: AppColors.redSoft,
              fg: AppColors.redInk,
              iconSize: 18),
          const SizedBox(width: 10),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(issue.title, style: jakarta(13, weight: FontWeight.w800)),
              Text('Fiche · ${issue.owner}',
                  style: jakarta(11, color: AppColors.muted)),
              const SizedBox(height: 3),
              Text(issue.detail, style: jakarta(11)),
            ]),
          ),
          const SizedBox(width: 6),
          Pressable(
            onTap: () => Get.toNamed(Routes.fix, arguments: issue),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                  color: AppColors.forest,
                  borderRadius: BorderRadius.circular(10)),
              child: Text('Corriger',
                  style: jakarta(11,
                      weight: FontWeight.w800, color: AppColors.lime)),
            ),
          ),
        ]),
      );
}

/// state : 0 = en attente (hors ligne), 1 = en cours, 2 = envoyé.
class _PendingRow extends StatelessWidget {
  const _PendingRow({
    required this.item,
    required this.last,
    required this.state,
    this.onSendAnyway,
    this.onAlreadyReceived,
    this.onRetakePhoto,
    this.onConfirmDossier,
    this.onRejectDossier,
    this.onFix,
    this.onAbandon,
  });
  final PendingItem item;
  final bool last;
  final int state;
  final Future<void> Function()? onSendAnyway;
  final Future<void> Function()? onAlreadyReceived;
  final VoidCallback? onRetakePhoto;
  final Future<void> Function()? onConfirmDossier;
  final Future<void> Function()? onRejectDossier;
  final VoidCallback? onFix;
  final Future<void> Function()? onAbandon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
            border: last
                ? null
                : const Border(bottom: BorderSide(color: AppColors.divider))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Sym(item.icon, size: 18, color: AppColors.muted),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(item.label,
                      style: jakarta(12, weight: FontWeight.w600))),
              AnimatedSwitcher(
                duration: Motion.medium,
                transitionBuilder: (w, a) => ScaleTransition(
                    scale: CurvedAnimation(parent: a, curve: Curves.elasticOut),
                    child: w),
                child: switch (state) {
                  3 => const Icon(Symbols.cancel_rounded,
                      key: ValueKey(3),
                      size: 18,
                      color: AppColors.coral,
                      fill: 1),
                  2 => const Icon(Symbols.check_circle_rounded,
                      key: ValueKey(2),
                      size: 18,
                      color: AppColors.green,
                      fill: 1),
                  1 => const Spin(
                      key: ValueKey(1),
                      child: Icon(Symbols.progress_activity_rounded,
                          size: 18, color: AppColors.forest)),
                  _ => const Icon(Symbols.schedule_rounded,
                      key: ValueKey(0), size: 18, color: AppColors.gray),
                },
              ),
            ]),
            if (onSendAnyway != null ||
                onAlreadyReceived != null ||
                onRetakePhoto != null ||
                onConfirmDossier != null ||
                onRejectDossier != null ||
                onFix != null ||
                onAbandon != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  if (onSendAnyway != null)
                    Pressable(
                      onTap: () => onSendAnyway!(),
                      child: Text('offline.sendAnyway'.tr,
                          style: jakarta(12,
                              weight: FontWeight.w800,
                              color: AppColors.forest)),
                    ),
                  if (onAlreadyReceived != null)
                    Pressable(
                      onTap: () => onAlreadyReceived!(),
                      child: Text('offline.markReceived'.tr,
                          style: jakarta(12,
                              weight: FontWeight.w700,
                              color: AppColors.inkSoft)),
                    ),
                  if (onRetakePhoto != null)
                    Pressable(
                      onTap: onRetakePhoto,
                      child: Text('offline.retakeCni'.tr,
                          style: jakarta(12,
                              weight: FontWeight.w800,
                              color: AppColors.forest)),
                    ),
                  if (onConfirmDossier != null)
                    Pressable(
                      onTap: () => onConfirmDossier!(),
                      child: Text('offline.dossierThisOne'.tr,
                          style: jakarta(12,
                              weight: FontWeight.w800,
                              color: AppColors.forest)),
                    ),
                  if (onRejectDossier != null)
                    Pressable(
                      onTap: () => onRejectDossier!(),
                      child: Text('offline.dossierNotThis'.tr,
                          style: jakarta(12,
                              weight: FontWeight.w700,
                              color: AppColors.inkSoft)),
                    ),
                  if (onFix != null)
                    Pressable(
                      onTap: onFix,
                      child: Text('Corriger',
                          style: jakarta(12,
                              weight: FontWeight.w800,
                              color: AppColors.forest)),
                    ),
                  if (onAbandon != null)
                    Pressable(
                      onTap: () => onAbandon!(),
                      child: Text('Abandonner',
                          style: jakarta(12,
                              weight: FontWeight.w700,
                              color: AppColors.inkSoft)),
                    ),
                ],
              ),
            ],
          ],
        ),
      );
}
