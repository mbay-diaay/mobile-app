import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../services/api_client.dart';
import '../../services/offline.dart';
import '../../services/outbox_service.dart';
import '../../services/producer_me_service.dart';
import '../../widgets/layout.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import 'campaign_widgets.dart';
import '../../widgets/confirm_sheet.dart';
import 'money_forms.dart'
    show
        FormCaption,
        FormChoice,
        FormInputBox,
        SlashDateFormatter,
        SpaceFormScaffold;
import 'plan_form.dart';
import '../../widgets/choice_sheet.dart';
import 'producer_shell.dart' show ProducerShellController;
import '../../data/crop_cycle.dart';
import 'money_filter.dart';
import 'space_data.dart';
import 'space_widgets.dart';

String _ha(double v) => v % 1 == 0
    ? v.toStringAsFixed(0)
    : v.toStringAsFixed(2).replaceAll('.', ',');

String _runningLead(int running, int plans) {
  if (running == 1 && plans == 1) {
    return 'prod.campaigns.runningLeadOneBoth'.tr;
  }
  if (running == 1) {
    return 'prod.campaigns.runningLeadOnePeriod'.trParams({'plans': '$plans'});
  }
  if (plans == 1) {
    return 'prod.campaigns.runningLeadOnePlan'
        .trParams({'running': '$running'});
  }
  return 'prod.campaigns.runningLead'.trParams({
    'running': '$running',
    'plans': '$plans',
  });
}

/// Compte d'exploitation : charges, recettes, marge, filtrable par culture.
class _OperatingAccount extends StatefulWidget {
  const _OperatingAccount();

  @override
  State<_OperatingAccount> createState() => _OperatingAccountState();
}

class _OperatingAccountState extends State<_OperatingAccount> {
  String crop = '';

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Obx(() {
      final crops = cropsInMoney(d.expenses, d.sales);
      final filter = crop.isEmpty ? null : crop;
      final charges = expensesTotalOf(expensesForCrop(d.expenses, filter));
      final recettes = salesRevenueOf(salesForCrop(d.sales, filter));
      final marge = recettes - charges;
      return SpacePanel(
        icon: Symbols.account_balance_rounded,
        title: 'prod.campaigns.account'.tr,
        sub: 'prod.campaigns.accountSub'.tr,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (crops.isNotEmpty)
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _AccountChip(
                        label: 'prod.money.filterTotal'.tr,
                        on: crop.isEmpty,
                        onTap: () => setState(() => crop = ''),
                      ),
                      for (final c in crops)
                        _AccountChip(
                          label: cropLabel(c),
                          on: crop.toLowerCase() == c.toLowerCase(),
                          onTap: () => setState(() => crop = c),
                        ),
                    ],
                  ),
                ),
              if (crops.isNotEmpty) const SizedBox(height: 12),
              Row(children: [
                Expanded(
                    child: _AccountFig(
                        label: 'prod.money.expenses'.tr, value: fcfa(charges))),
                Expanded(
                    child: _AccountFig(
                        label: 'prod.campaigns.revenue'.tr,
                        value: fcfa(recettes))),
                Expanded(
                    child: _AccountFig(
                        label: 'prod.campaigns.margin'.tr,
                        value: fcfa(marge),
                        alert: marge < 0)),
              ]),
              const SizedBox(height: 10),
              Text(
                  crop.isEmpty
                      ? 'prod.campaigns.revenueHintAll'.tr
                      : 'prod.campaigns.revenueHintCrop'
                          .trParams({'crop': cropLabel(crop)}),
                  style: jakarta(12, color: AppColors.muted, height: 1.35)),
            ],
          ),
        ),
      );
    });
  }
}

class _AccountChip extends StatelessWidget {
  const _AccountChip(
      {required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: Motion.fast,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? AppColors.ink : Colors.white,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: AppColors.divider),
            ),
            child: Text(label,
                style: jakarta(13.5,
                    weight: FontWeight.w800,
                    color: on ? Colors.white : AppColors.inkSoft)),
          ),
        ),
      );
}

class _AccountFig extends StatelessWidget {
  const _AccountFig(
      {required this.label, required this.value, this.alert = false});
  final String label, value;
  final bool alert;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value,
              style:
                  display(18, color: alert ? AppColors.redInk : AppColors.ink)),
          Text(label, style: jakarta(11.5, color: AppColors.muted)),
        ],
      );
}

/// Onglet « Campagnes » : mes campagnes (en cours, à venir, terminées) puis
/// mes plans de culture (`/me/campaigns`, `/me/plans`).
class CampaignsTab extends StatelessWidget {
  const CampaignsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Column(children: [
      Obx(() {
        final running = d.campaigns.where((c) => c.running).length;
        return TabHeader(
          // Retour à l'accueil (d'où l'on arrive par « Voir tout » ou une carte).
          onBack: () => Get.find<ProducerShellController>().go(0),
          icon: Symbols.event_available_rounded,
          title: 'prod.campaigns.title'.tr,
          summary: d.campaigns.isEmpty
              ? 'prod.campaigns.lead'.tr
              : _runningLead(running, d.plans.length),
          loading: d.loading.value,
        );
      }),
      Expanded(
        child: RefreshIndicator(
          color: AppColors.forest,
          onRefresh: d.load,
          child: Obx(() {
            final loading = !d.loadedOnce.value && d.loading.value;
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics()),
              padding:
                  EdgeInsets.fromLTRB(16, 14, 16, spaceBottomInset(context)),
              children: [
                if (d.error.value != null) ...[
                  SpaceError(message: d.error.value!, onRetry: d.load),
                  const SizedBox(height: 12),
                ],
                if (d.notLinked.value)
                  NotLinkedCard(onRetry: d.load)
                else if (loading)
                  const SpaceSkeleton(count: 3, height: 110)
                else ...[
                  const _OperatingAccount(),
                  const SizedBox(height: 16),
                  // Les plans suivent le filtre choisi (voir _CampaignList).
                  const _CampaignList(),
                ],
              ],
            );
          }),
        ),
      ),
    ]);
  }
}

/// Cartes de campagne filtrées par état : en cours, à venir, terminées ou
/// toutes. L'API (`/me/campaigns`) n'a pas de filtre : on trie sur `status`.
class _CampaignList extends StatefulWidget {
  const _CampaignList();

  @override
  State<_CampaignList> createState() => _CampaignListState();
}

class _CampaignListState extends State<_CampaignList> {
  /// null = choix automatique (le premier filtre non vide).
  int? filter;

  /// Affichage choisi (gardé tant que l'app tourne) : cartes ou liste.
  static bool cards = true;

  static const _filters = [
    ('En cours', Symbols.play_circle_rounded),
    ('À venir', Symbols.schedule_rounded),
    ('Passées', Symbols.task_alt_rounded),
    ('Toutes', Symbols.list_rounded),
  ];

  static bool _match(int f, Campaign c) => switch (f) {
        0 => c.running,
        1 => c.status == 'planifiée',
        2 => c.status == 'clôturée',
        _ => true,
      };

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Obx(() {
      d.plans.length;
      for (final p in d.plans) {
        p.lines.length;
        p.campaignId;
      }
      final all = d.campaigns.toList();
      final counts = [
        for (var f = 0; f < _filters.length; f++)
          all.where((c) => _match(f, c)).length
      ];
      final f = filter ?? (counts[0] > 0 ? 0 : (counts[1] > 0 ? 1 : 3));
      final shown = all.where((c) => _match(f, c)).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 0, 10),
            child: Row(children: [
              Expanded(
                child: Text('prod.campaigns.period'.tr,
                    style:
                        jakarta(16, weight: FontWeight.w800, tracking: -.01)),
              ),
              if (all.isNotEmpty) ...[
                _ViewToggle(
                  cards: cards,
                  onChanged: (v) => setState(() => cards = v),
                ),
                const SizedBox(width: 8),
              ],
            ]),
          ),
          if (d.heldPlans.isNotEmpty ||
              d.planNeedsPeriodNotice.value != null) ...[
            const _PlanKeptBanner(),
            const SizedBox(height: 12),
          ],
          if (all.isEmpty) ...[
            SpaceEmpty(
              icon: Symbols.event_available_rounded,
              title: 'prod.campaigns.empty'.tr,
              text: 'prod.campaigns.emptyHint'.tr,
            ),
            const SizedBox(height: 12),
            const _CampaignActions(),
            const SizedBox(height: 14),
          ] else ...[
            _StatusSegments(
              labels: [for (final f in _filters) f.$1],
              counts: counts,
              index: f,
              onChanged: (i) => setState(() => filter = i),
            ),
            const SizedBox(height: 12),
            if (shown.isEmpty) ...[
              SpaceEmpty(
                icon: _filters[f].$2,
                title: switch (f) {
                  0 => 'Aucune période en cours',
                  1 => 'Aucune période à venir',
                  _ => 'Aucune période passée',
                },
                text: f == 0
                    ? 'Lancez votre propre période pour suivre vos cultures et vos dépenses.'
                    : 'Changez de filtre pour voir vos autres périodes.',
              ),
              const SizedBox(height: 12),
              _CampaignActions(startNow: f == 0),
              const SizedBox(height: 14),
            ] else if (!cards)
              FadeSlideIn(
                key: ValueKey('list-$f'),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppColors.divider, width: 1.2),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (final (i, c) in shown.indexed) ...[
                      if (i > 0)
                        const Divider(
                            color: AppColors.divider, height: 1, thickness: 1),
                      _CampaignRow(
                        key: ValueKey(c.id),
                        c: c,
                        // La première campagne en cours s'ouvre d'elle-même.
                        initiallyOpen: i == 0 && c.running,
                      ),
                    ],
                  ]),
                ),
              )
            else
              // Même carrousel que sur l'accueil : les cartes défilent sur le côté.
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: SizedBox(
                  height: 262,
                  child: ListView.separated(
                    key: ValueKey('cards-$f'),
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    physics: const BouncingScrollPhysics(),
                    itemCount: shown.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => FadeSlideIn(
                      delay: Motion.stagger(i, base: 60, step: 70),
                      offset: const Offset(40, 0),
                      child: SizedBox(
                        width: shown.length == 1
                            ? MediaQuery.sizeOf(context).width - 32
                            : 300,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: CampaignCard(
                            c: shown[i],
                            onTap: () => showCampaignSheet(shown[i]),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (shown.isNotEmpty) ...[
              _CampaignActions(
                  startNow: f == 0,
                  campaign: shown.firstWhereOrNull((c) => !_closed(c))?.name),
              const SizedBox(height: 14),
            ],
            // Plans des seules campagnes affichées (tous pour « Toutes »).
            if (shown.isNotEmpty)
              FadeSlideIn(
                key: ValueKey('plans-$f'),
                delay: const Duration(milliseconds: 250),
                child: _PlansPanel(
                  campaigns: f == 3 ? null : {for (final c in shown) c.name},
                  scope: switch (f) {
                    0 => 'périodes en cours',
                    1 => 'périodes à venir',
                    2 => 'périodes passées',
                    _ => null,
                  },
                ),
              ),
          ],
          const SizedBox(height: 4),
        ],
      );
    });
  }
}

/// Segment à pastille blanche qui glisse, avec le nombre de campagnes.
class _StatusSegments extends StatelessWidget {
  const _StatusSegments(
      {required this.labels,
      required this.counts,
      required this.index,
      required this.onChanged});
  final List<String> labels;
  final List<int> counts;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        height: 56,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.sand,
          borderRadius: BorderRadius.circular(20),
        ),
        child: LayoutBuilder(builder: (_, box) {
          final w = box.maxWidth / labels.length;
          return Stack(children: [
            AnimatedPositioned(
              duration: Motion.medium,
              curve: Curves.easeOutBack,
              left: w * index,
              width: w,
              top: 0,
              bottom: 0,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                        color: AppColors.ink.withValues(alpha: .08),
                        blurRadius: 10,
                        offset: const Offset(0, 3)),
                  ],
                ),
              ),
            ),
            Row(children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: Motion.fast,
                          style: jakarta(16,
                              weight: FontWeight.w800,
                              color: i == index
                                  ? AppColors.forest
                                  : AppColors.muted,
                              height: 1.1),
                          child: Text('${counts[i]}'),
                        ),
                        AnimatedDefaultTextStyle(
                          duration: Motion.fast,
                          style: jakarta(11.5,
                              weight: i == index
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color:
                                  i == index ? AppColors.ink : AppColors.muted),
                          child: Text(labels[i]),
                        ),
                      ],
                    ),
                  ),
                ),
            ]),
          ]);
        }),
      );
}

/// Bascule d'affichage : grandes cartes ou liste compacte.
class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.cards, required this.onChanged});
  final bool cards;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, bool value, String label) => Semantics(
          button: true,
          selected: cards == value,
          label: label,
          child: GestureDetector(
            onTap: () => onChanged(value),
            child: AnimatedContainer(
              duration: Motion.fast,
              width: 36,
              height: 32,
              decoration: BoxDecoration(
                color: cards == value ? AppColors.forest : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Center(
                child: Sym(icon,
                    size: 18,
                    fill: cards == value,
                    color: cards == value ? AppColors.lime : AppColors.muted),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider, width: 1.2),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        btn(Symbols.view_agenda_rounded, true, 'Cartes'),
        btn(Symbols.list_rounded, false, 'Liste'),
      ]),
    );
  }
}

// ───────────────────────────── création

bool _closed(Campaign c) => c.status == 'clôturée';

/// Fiche d'une campagne : ce qu'elle est et ce que je peux y faire.
/// Campagne personnelle : démarrer (`planifiée` → `en cours`) ou clôturer.
/// Campagne de la coopérative : lecture seule, on peut y planifier ses cultures.
Future<void> showCampaignSheet(Campaign c) async {
  final changed = await Get.bottomSheet<bool>(
    _CampaignSheet(c: c),
    isScrollControlled: true,
    barrierColor: const Color(0x8C0A140F),
  );
  if (changed == true) await Get.find<ProducerSpace>().load();
}

class _CampaignSheet extends StatelessWidget {
  const _CampaignSheet({required this.c});
  final Campaign c;

  Future<void> _setStatus(String status) async {
    try {
      final queued =
          await Get.find<ProducerSpace>().setCampaignStatus(c, status);
      closeThenToast(
          queued
              ? (status == 'en cours'
                  ? 'prod.campaigns.startRetry'.tr
                  : 'offline.kept'.tr)
              : (appOffline
                  ? 'offline.kept'.tr
                  : (status == 'en cours'
                      ? 'Période démarrée'
                      : 'Période clôturée')),
          icon:
              queued ? Symbols.cloud_off_rounded : Symbols.check_circle_rounded,
          result: true);
    } on ApiException catch (e) {
      showToast(
          status == 'en cours'
              ? 'prod.campaigns.startFailed'.trParams({'reason': e.userMessage})
              : e.userMessage,
          icon: Symbols.error_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    final plan = d.plans.firstWhereOrNull((p) => p.isFor(c));
    final (stateLabel, stateText) = switch (c.status) {
      'en cours' => (
          'En cours',
          'La période est ouverte : vos ventes, charges et cultures peuvent y être rattachées.'
        ),
      'clôturée' => (
          'Terminée',
          'La période est close : on ne peut plus y ajouter de plan.'
        ),
      _ => (
          'À venir',
          'La période n\'a pas encore commencé. Vous pouvez déjà planifier vos cultures.'
        ),
    };
    return SpaceSheet(children: [
      Row(children: [
        IconTile(c.personal ? Symbols.person_rounded : Symbols.groups_rounded,
            size: 46,
            radius: 15,
            bg: c.running ? AppColors.lime : AppColors.sage,
            fg: AppColors.forest,
            iconSize: 24,
            fill: true),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.name, style: display(22)),
              Text(
                  '${c.personal ? 'Ma période' : 'Période de la coopérative'}, $stateLabel',
                  style: jakarta(13,
                      weight: FontWeight.w700, color: AppColors.muted)),
            ],
          ),
        ),
      ]),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DetailLine('Début', dayLabel(c.startDate)),
          DetailLine('Fin', dayLabel(c.endDate)),
          DetailLine(
              'Mon plan',
              plan == null
                  ? 'Pas encore de plan'
                  : '${plan.lines.length} culture${plan.lines.length > 1 ? 's' : ''}, ${_ha(plan.areaHa)} ha'),
          const SizedBox(height: 6),
          Text(stateText,
              style: jakarta(13, color: AppColors.inkSoft, height: 1.4)),
        ]),
      ),
      if (!c.personal) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.sage,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(children: [
            const Sym(Symbols.info_rounded, size: 17, color: AppColors.forest),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  'Cette période est ouverte et fermée par votre coopérative. Vous, vous y planifiez vos cultures.',
                  style: jakarta(12.5,
                      weight: FontWeight.w600,
                      color: AppColors.forest,
                      height: 1.35)),
            ),
          ]),
        ),
      ],
      const SizedBox(height: 18),
      if (!_closed(c))
        SwipeCta.dark(
          label: plan == null
              ? 'Glissez pour planifier mes cultures'
              : 'Glissez pour modifier mon plan',
          icon: Symbols.potted_plant_rounded,
          onConfirm: () async {
            Get.back();
            await openPlanForm(campaign: c.name);
          },
        ),
      if (c.personal && c.status == 'planifiée') ...[
        const SizedBox(height: 10),
        FormChoice(
          label: 'Démarrer la période maintenant',
          icon: Symbols.play_arrow_rounded,
          on: false,
          expand: true,
          onTap: () => _setStatus('en cours'),
        ),
      ],
      if (c.personal && !_closed(c)) ...[
        const SizedBox(height: 10),
        FormChoice(
          label: 'Modifier le nom ou les dates',
          icon: Symbols.edit_rounded,
          on: false,
          expand: true,
          onTap: () async {
            Get.back();
            await showNewCampaignSheet(edit: c);
          },
        ),
      ],
      if (c.personal && c.status == 'planifiée' && plan == null) ...[
        const SizedBox(height: 10),
        FormChoice(
          label: 'Supprimer cette période',
          icon: Symbols.delete_rounded,
          on: false,
          expand: true,
          onTap: () async {
            final ok = await confirmSheet(
              title: 'Supprimer « ${c.name} » ?',
              message:
                  'Elle n\'a pas encore commencé et n\'a pas de plan : elle disparaîtra.',
              confirmLabel: 'Supprimer',
              destructive: true,
              icon: Symbols.delete_rounded,
            );
            if (!ok) return;
            try {
              await Get.find<ProducerSpace>().deleteCampaign(c);
              closeThenToast(
                  appOffline ? 'offline.kept'.tr : 'Période supprimée',
                  icon: Symbols.check_circle_rounded,
                  result: true);
            } on ApiException catch (e) {
              showToast(
                  e.code == 'CAMPAIGN_NOT_EMPTY'
                      ? 'Impossible : cette période a déjà un plan ou des données.'
                      : e.userMessage,
                  icon: Symbols.error_rounded);
            }
          },
        ),
      ],
      if (c.personal && c.running) ...[
        const SizedBox(height: 10),
        FormChoice(
          label: 'Clôturer la période (elle est finie)',
          icon: Symbols.flag_rounded,
          on: false,
          expand: true,
          onTap: () async {
            final ok = await confirmSheet(
              title: 'Clôturer « ${c.name} » ?',
              message:
                  'Elle passera dans « Passées ». Vous ne pourrez plus y ajouter de plan.',
              confirmLabel: 'Clôturer',
              icon: Symbols.flag_rounded,
            );
            if (ok) await _setStatus('clôturée');
          },
        ),
      ],
    ]);
  }
}

/// Les deux actions de l'onglet : créer une campagne, planifier ses cultures.
class _CampaignActions extends StatelessWidget {
  const _CampaignActions({this.startNow = false, this.campaign});
  final bool startNow;

  /// Campagne proposée d'office dans le plan (la première ouverte affichée).
  final String? campaign;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _ActionTile(
              icon: Symbols.potted_plant_rounded,
              title: 'Planifier mes cultures',
              sub: 'Quoi semer et quand',
              lime: true,
              onTap: () => openPlanForm(campaign: campaign),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _ActionTile(
              icon: Symbols.add_rounded,
              title: 'prod.campaigns.addPeriod'.tr,
              sub: 'prod.campaigns.addPeriodSub'.tr,
              onTap: () => showNewCampaignSheet(startNow: startNow),
            ),
          ),
        ]),
      );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile(
      {required this.icon,
      required this.title,
      required this.sub,
      required this.onTap,
      this.lime = false});
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  final bool lime;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          decoration: BoxDecoration(
            color: lime ? AppColors.lime : AppColors.forest,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon,
                  size: 42,
                  radius: 14,
                  bg: lime ? AppColors.forest : AppColors.lime,
                  fg: lime ? AppColors.lime : AppColors.forest,
                  iconSize: 23,
                  fill: true),
              const SizedBox(height: 14),
              Text(title,
                  style: jakarta(16,
                      weight: FontWeight.w800,
                      color: lime ? AppColors.forest : Colors.white,
                      tracking: -.02,
                      height: 1.15)),
              const SizedBox(height: 2),
              Text(sub,
                  style: jakarta(12,
                      weight: FontWeight.w600,
                      color: lime
                          ? AppColors.forest.withValues(alpha: .7)
                          : AppColors.white(.65))),
            ],
          ),
        ),
      );
}

/// Feuille de création d'une campagne personnelle (`POST /me/campaigns`),
/// éventuellement démarrée tout de suite (`PATCH /me/campaigns/:id/status`).
Future<void> showNewCampaignSheet(
    {bool startNow = true, Campaign? edit}) async {
  final created = await Get.to<bool>(
    () => NewCampaignSheet(startNow: startNow, edit: edit),
    transition: Transition.cupertino,
    duration: Motion.page,
  );
  if (created == true) await Get.find<ProducerSpace>().load();
}

class NewCampaignSheet extends StatefulWidget {
  const NewCampaignSheet({super.key, required this.startNow, this.edit});
  final bool startNow;

  /// Campagne à modifier (nom, dates : `PATCH /me/campaigns/:id`), sinon création.
  final Campaign? edit;

  @override
  State<NewCampaignSheet> createState() => NewCampaignSheetState();
}

class NewCampaignSheetState extends State<NewCampaignSheet> {
  late final name = TextEditingController(text: widget.edit?.name ?? '');
  late final startCtl = TextEditingController(
      text: _fmt(
          DateTime.tryParse(widget.edit?.startDate ?? '') ?? DateTime.now()));
  late final endCtl = TextEditingController(
      text: _fmt(DateTime.tryParse(widget.edit?.endDate ?? '') ??
          DateTime(DateTime.now().year, DateTime.now().month + 6,
              DateTime.now().day)));
  late bool startNow = widget.startNow;
  String? dateError;
  bool _busy = false;

  /// Champ en faute (contour rouge) : 'start', 'end' ou null.
  String? badField;

  static String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// JJ/MM/AAAA → date, ou null si incomplète ou impossible (31/02…).
  static DateTime? _parse(String v) {
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(v.trim());
    if (m == null) return null;
    final d = int.parse(m[1]!), mo = int.parse(m[2]!), y = int.parse(m[3]!);
    final date = DateTime(y, mo, d);
    if (date.day != d || date.month != mo || y < 2000 || y > 2100) return null;
    return date;
  }

  @override
  void dispose() {
    name.dispose();
    startCtl.dispose();
    endCtl.dispose();
    super.dispose();
  }

  void _check() {
    final s = _parse(startCtl.text), e = _parse(endCtl.text);
    setState(() {
      if (startCtl.text.length == 10 && s == null) {
        dateError = 'Date de début impossible (ex. 31/02 n\'existe pas)';
        badField = 'start';
      } else if (endCtl.text.length == 10 && e == null) {
        dateError = 'Date de fin impossible (ex. 31/02 n\'existe pas)';
        badField = 'end';
      } else if (s != null && e != null && !e.isAfter(s)) {
        dateError = e.isAtSameMomentAs(s)
            ? 'La fin ne peut pas être le même jour que le début'
            : 'La date de fin ne peut pas être avant la date de début';
        badField = 'end';
      } else if (s != null && e != null && e.difference(s).inDays > 731) {
        dateError = 'Une période ne peut pas durer plus de deux ans';
        badField = 'end';
      } else {
        dateError = null;
        badField = null;
      }
    });
  }

  /// Calendrier au toucher de l'icône : remplit le champ en JJ/MM/AAAA.
  Future<void> _pick(TextEditingController ctl, {required bool isEnd}) async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final start = _parse(startCtl.text);
    final current = _parse(ctl.text) ??
        (isEnd && start != null
            ? DateTime(start.year, start.month + 6, start.day)
            : now);
    final first = isEnd && start != null
        ? start.add(const Duration(days: 1))
        : DateTime(now.year - 1);
    final last = DateTime(now.year + 3, 12, 31);
    final d = await showDatePicker(
      context: context,
      initialDate: current.isBefore(first)
          ? first
          : (current.isAfter(last) ? last : current),
      firstDate: first,
      lastDate: last,
      helpText: isEnd ? 'Date de fin' : 'Date de début',
      cancelText: 'Annuler',
      confirmText: 'Choisir',
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: Theme.of(ctx).colorScheme.copyWith(
                primary: AppColors.forest,
                onPrimary: Colors.white,
                surface: AppColors.cream,
              ),
        ),
        child: child!,
      ),
    );
    if (d == null) return;
    ctl.text = _fmt(d);
    _check();
  }

  String get _duration {
    final s = _parse(startCtl.text), e = _parse(endCtl.text);
    if (s == null || e == null || !e.isAfter(s)) return '';
    final days = e.difference(s).inDays;
    final months = (days / 30.4).round();
    return days < 60 ? '$days jours' : '≈ $months mois';
  }

  /// Visible pour les tests : créer la période comme le ferait le glisser.
  Future<void> debugCreate() => _create();

  Future<void> _create() async {
    if (_busy) return;
    final n = name.text.trim();
    final start = _parse(startCtl.text), end = _parse(endCtl.text);
    if (n.isEmpty) {
      showToast('Donnez un nom à votre période', icon: Symbols.error_rounded);
      return;
    }
    if (n.length > 120) {
      showToast('Nom trop long (120 caractères au plus)',
          icon: Symbols.error_rounded);
      return;
    }
    if (start == null || end == null) {
      setState(() {
        badField = start == null ? 'start' : 'end';
        dateError = start == null
            ? 'Date de début incomplète ou impossible (JJ/MM/AAAA)'
            : 'Date de fin incomplète ou impossible (JJ/MM/AAAA)';
      });
      return;
    }
    if (!end.isAfter(start)) {
      setState(() {
        badField = 'end';
        dateError = 'La date de fin ne peut pas être avant la date de début';
      });
      return;
    }
    // Mêmes règles que l'API (`campaign-period.ts`).
    if (end.difference(start).inDays > 731) {
      setState(() {
        badField = 'end';
        dateError = 'Une période ne peut pas durer plus de deux ans';
      });
      return;
    }
    final d = Get.find<ProducerSpace>();
    final edit = widget.edit;
    if (d.campaignNameTaken(n, exceptId: edit?.id)) {
      showToast('offline.campaignNameTaken'.tr, icon: Symbols.error_rounded);
      return;
    }
    setState(() => _busy = true);
    if (edit != null) {
      try {
        if (edit.id.startsWith('local:') || appOffline) {
          final i = d.campaigns.indexWhere((c) => c.id == edit.id);
          Campaign? updated;
          if (i >= 0) {
            updated = Campaign.fromJson({
              'id': edit.id,
              'name': n,
              'startDate': isoDay(start),
              'endDate': isoDay(end),
              'status': edit.status,
              'kind': edit.personal ? 'personnelle' : '',
            });
            d.campaigns[i] = updated;
          }
          await d.persistCampaigns();
          if (edit.id.startsWith('local:') && updated != null) {
            await d.updateLocalCampaignOutbox(updated);
          } else if (Get.isRegistered<OutboxService>()) {
            await Get.find<OutboxService>().enqueueOrReplace(
              clientMutationId: 'me-campaign-update:${edit.id}',
              entity: 'me_campaign',
              operation: 'update',
              payload: {
                'id': edit.id,
                'body': {
                  'name': n,
                  'startDate': isoDay(start),
                  'endDate': isoDay(end),
                },
              },
            );
          }
          closeThenToast(appOffline ? 'offline.kept'.tr : 'Période modifiée',
              icon: Symbols.check_circle_rounded, result: true);
          return;
        }
        final i = d.campaigns.indexWhere((c) => c.id == edit.id);
        if (i >= 0) {
          d.campaigns[i] = Campaign.fromJson({
            'id': edit.id,
            'name': n,
            'startDate': isoDay(start),
            'endDate': isoDay(end),
            'status': edit.status,
            'kind': edit.personal ? 'personnelle' : '',
          });
        }
        await d.persistCampaigns();
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().enqueueOrReplace(
            clientMutationId: 'me-campaign-update:${edit.id}',
            entity: 'me_campaign',
            operation: 'update',
            payload: {
              'id': edit.id,
              'body': {
                'name': n,
                'startDate': isoDay(start),
                'endDate': isoDay(end),
              },
            },
          );
          if (await Get.find<OutboxService>()
              .mutationHeldForAccount('me-campaign-update:${edit.id}')) {
            closeThenToast('offline.awaitAccount'.tr,
                icon: Symbols.cloud_off_rounded, result: true);
            return;
          }
        }
        try {
          Future<void> send() =>
              Get.find<ProducerMeService>().updateCampaign(edit.id,
                  name: n, startDate: isoDay(start), endDate: isoDay(end));
          // Après un envoi de la file en cours pour cette période.
          if (Get.isRegistered<OutboxService>()) {
            await Get.find<OutboxService>()
                .sendOpen('me-campaign-update:${edit.id}', (_) => send());
          } else {
            await send();
          }
          closeThenToast('Période modifiée',
              icon: Symbols.check_circle_rounded, result: true);
        } on ApiException catch (e) {
          if (!e.isRetryable) {
            // Refusée : la période reprend son état d'avant cette saisie.
            if (OutboxService.isRefusal(e) && i >= 0) {
              d.campaigns[i] = edit;
              await d.persistCampaigns();
            }
            rethrow;
          }
          closeThenToast('offline.kept'.tr,
              icon: Symbols.cloud_off_rounded, result: true);
        }
      } on ApiException catch (e) {
        if (mounted) setState(() => _busy = false);
        showToast(e.userMessage, icon: Symbols.error_rounded);
      } catch (_) {
        if (mounted) setState(() => _busy = false);
        rethrow;
      }
      return;
    }
    try {
      final created = await d.addCampaign(
          name: n,
          startDate: isoDay(start),
          endDate: isoDay(end),
          startNow: startNow);
      final started = created.running;
      closeThenToast(
          appOffline
              ? 'offline.kept'.tr
              : (startNow && started
                  ? 'prod.campaigns.createdStarted'.tr
                  : startNow
                      ? 'prod.campaigns.createdNotStarted'.tr
                      : 'prod.campaigns.created'.tr),
          icon: Symbols.check_circle_rounded,
          result: true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _busy = false);
      showToast(
          d.planNeedsPeriodNotice.value != null
              ? 'prod.campaigns.planKeptAfterRefuse'.tr
              : (e.code == 'CAMPAIGN_EXISTS' || e.status == 409
                  ? 'prod.campaigns.nameRefused'.tr
                  : e.userMessage),
          icon: Symbols.error_rounded);
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      rethrow;
    }
  }

  Widget _calendar(TextEditingController ctl, bool isEnd, bool bad) =>
      GestureDetector(
        onTap: () => _pick(ctl, isEnd: isEnd),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
          child: Sym(Symbols.calendar_month_rounded,
              size: 24, color: bad ? AppColors.redInk : AppColors.forest),
        ),
      );

  @override
  Widget build(BuildContext context) => SpaceFormScaffold(
        title: widget.edit == null
            ? 'prod.campaigns.newPeriod'.tr
            : 'prod.campaigns.editPeriod'.tr,
        sub: widget.edit == null
            ? 'prod.campaigns.newPeriodSub'.tr
            : 'Changez le nom ou les dates. Votre plan reste attaché à cette période.',
        cta: widget.edit == null
            ? 'Glissez pour créer'
            : 'Glissez pour enregistrer',
        error: null,
        busy: _busy,
        problem: null,
        onConfirm: _create,
        fields: [
          const FormCaption('Comment l\'appeler ?'),
          FormInputBox(
            controller: name,
            label: 'Nom de la période',
            hint: 'Ex. Oignon contre-saison 2027',
            caps: TextCapitalization.sentences,
            autofocus: true,
          ),
          const SizedBox(height: 6),
          const _Help(
              'Un nom simple pour la retrouver : la culture et l\'année suffisent.'),
          const FormCaption('Quand commence-t-elle et quand finit-elle ?'),
          Row(children: [
            Expanded(
              child: FormInputBox(
                controller: startCtl,
                label: 'Début',
                hint: 'JJ/MM/AAAA',
                monoFont: true,
                error: badField == 'start',
                keyboard: TextInputType.number,
                formatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(8),
                  const SlashDateFormatter(),
                ],
                onChanged: (_) => _check(),
                trailing: _calendar(startCtl, false, badField == 'start'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FormInputBox(
                controller: endCtl,
                label: 'Fin',
                hint: 'JJ/MM/AAAA',
                monoFont: true,
                error: badField == 'end',
                keyboard: TextInputType.number,
                formatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(8),
                  const SlashDateFormatter(),
                ],
                onChanged: (_) => _check(),
                trailing: _calendar(endCtl, true, badField == 'end'),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          dateError != null
              ? Text(dateError!,
                  style: jakarta(13,
                      weight: FontWeight.w700, color: AppColors.redInk))
              : _Help(_duration.isEmpty
                  ? 'Tapez les chiffres (les « / » se mettent seuls) ou touchez le calendrier.'
                  : 'Durée : $_duration. Deux ans au plus.'),
          if (widget.edit == null) ...[
            const FormCaption('On la démarre quand ?'),
            Row(children: [
              Expanded(
                child: FormChoice(
                  label: 'Maintenant',
                  icon: Symbols.play_arrow_rounded,
                  on: startNow,
                  expand: true,
                  onTap: () => setState(() => startNow = true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FormChoice(
                  label: 'Plus tard',
                  icon: Symbols.schedule_rounded,
                  on: !startNow,
                  expand: true,
                  onTap: () => setState(() => startNow = false),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            _Help(startNow
                ? 'Elle sera « en cours » tout de suite : vous pourrez y rattacher vos ventes et vos charges.'
                : 'Elle restera « à venir ». Vous la démarrerez depuis sa fiche le moment venu.'),
          ],
          const SizedBox(height: 10),
          const _Help(
              'C\'est votre période personnelle : elle n\'entre pas dans les chiffres de la coopérative.'),
        ],
      );
}

/// Petite ligne d'aide sous un champ.
class _Help extends StatelessWidget {
  const _Help(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child:
            Text(text, style: jakarta(13, color: AppColors.muted, height: 1.4)),
      );
}

// ───────────────────────────── ligne de campagne

const _monthsShort = [
  'JANV', 'FÉVR', 'MARS', 'AVR', 'MAI', 'JUIN', //
  'JUIL', 'AOÛT', 'SEPT', 'OCT', 'NOV', 'DÉC',
];

String _shortDate(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return '—';
  return '${d.day} ${_monthsShort[d.month - 1].toLowerCase()}';
}

/// Ligne compacte : pavé date, nom, type et dates, état. Un tap déplie les
/// chiffres de la campagne (cultures, plans, surface, prévu / vendu).
class _CampaignRow extends StatefulWidget {
  const _CampaignRow({super.key, required this.c, this.initiallyOpen = false});
  final Campaign c;
  final bool initiallyOpen;

  @override
  State<_CampaignRow> createState() => _CampaignRowState();
}

class _CampaignRowState extends State<_CampaignRow> {
  late bool open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final d = Get.find<ProducerSpace>();
    final start = DateTime.tryParse(c.startDate);
    final end = DateTime.tryParse(c.endDate);
    final now = DateTime.now();
    var progress = 0.0;
    if (start != null && end != null && end.isAfter(start)) {
      progress =
          (now.difference(start).inMinutes / end.difference(start).inMinutes)
              .clamp(0, 1)
              .toDouble();
    }
    final (statusLabel, statusColor) = switch (c.status) {
      'en cours' => (
          end == null
              ? 'En cours'
              : 'Encore ${end.difference(now).inDays.clamp(0, 9999) + 1} j',
          AppColors.green
        ),
      'clôturée' => ('Terminée', AppColors.muted),
      _ => (
          start == null || !start.isAfter(now)
              ? 'À venir'
              : 'Dans ${start.difference(now).inDays + 1} j',
          AppColors.blueInk
        ),
    };
    final plans = d.plans.where((p) => p.isFor(c)).toList();
    final lines = [for (final p in plans) ...p.lines];
    final crops = {for (final l in lines) l.crop}.toList();
    final area = lines.fold<double>(0, (t, l) => t + l.areaHa);
    final validated =
        plans.where((p) => p.status == 'validé' || p.status == 'à jour').length;
    final expectedKg = lines.fold<double>(0, (t, l) => t + l.expectedKg);
    final soldKg = d.sales
        .where((x) => x.campaign == c.name && x.state != SaleState.refused)
        .fold<double>(0, (t, x) => t + x.quantityKg);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Pressable(
        onTap: () => setState(() => open = !open),
        child: Container(
          color: open ? AppColors.sage.withValues(alpha: .45) : Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(children: [
            // Pavé date de début
            Container(
              width: 52,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: c.running ? AppColors.forest : AppColors.cream,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Column(children: [
                Text(start == null ? '—' : _monthsShort[start.month - 1],
                    style: mono(10.5,
                        weight: FontWeight.w700,
                        color: c.running ? AppColors.lime : AppColors.muted)),
                Text(start == null ? '' : '${start.year}',
                    style: jakarta(14,
                        weight: FontWeight.w800,
                        color: c.running ? Colors.white : AppColors.ink)),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.name,
                      style:
                          jakarta(15, weight: FontWeight.w800, tracking: -.01)),
                  const SizedBox(height: 2),
                  Row(children: [
                    Sym(
                        c.personal
                            ? Symbols.person_rounded
                            : Symbols.groups_rounded,
                        size: 13,
                        color: AppColors.muted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                          '${c.personal ? 'Personnelle' : 'Coopérative'}, ${_shortDate(c.startDate)} → ${_shortDate(c.endDate)}',
                          style: jakarta(12, color: AppColors.muted)),
                    ),
                  ]),
                  if (c.running) ...[
                    const SizedBox(height: 7),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 5,
                        backgroundColor: AppColors.sand,
                        color: AppColors.forest,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(statusLabel,
                  style:
                      jakarta(12, weight: FontWeight.w800, color: statusColor)),
              const SizedBox(height: 4),
              AnimatedRotation(
                turns: open ? .5 : 0,
                duration: Motion.fast,
                child: const Sym(Symbols.expand_more_rounded,
                    size: 22, color: AppColors.faint),
              ),
            ]),
          ]),
        ),
      ),
      AnimatedSize(
        duration: Motion.medium,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: !open
            ? const SizedBox(width: double.infinity)
            : Container(
                color: AppColors.sage.withValues(alpha: .45),
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      _Fig(value: '${crops.length}', label: 'Cultures'),
                      const SizedBox(width: 6),
                      _Fig(
                          value: '$validated/${plans.length}',
                          label: 'Plans validés'),
                      const SizedBox(width: 6),
                      _Fig(value: _ha(area), label: 'Hectares'),
                    ]),
                    const SizedBox(height: 10),
                    Text(
                        crops.isEmpty
                            ? 'Aucune culture planifiée'
                            : crops.join(', '),
                        style: jakarta(13,
                            weight: FontWeight.w700,
                            color: crops.isEmpty
                                ? AppColors.muted
                                : AppColors.inkSoft)),
                    const SizedBox(height: 4),
                    Text(
                        'Prévu ${expectedKg > 0 ? '${fcfa(expectedKg, unit: false)} kg' : '—'}, Vendu ${soldKg > 0 ? '${fcfa(soldKg, unit: false)} kg' : '—'}',
                        style: jakarta(12, color: AppColors.muted)),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: _RowButton(
                          icon: Symbols.event_note_rounded,
                          label: 'Planifier',
                          onTap: () => openPlanForm(campaign: c.name),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _RowButton(
                          icon: Symbols.tune_rounded,
                          label: c.personal ? 'Démarrer / clôturer' : 'Détails',
                          dark: true,
                          onTap: () => showCampaignSheet(c),
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
      ),
    ]);
  }
}

class _Fig extends StatelessWidget {
  const _Fig({required this.value, required this.label});
  final String value, label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: display(18, color: AppColors.ink)),
              Text(label, style: jakarta(11, color: AppColors.muted)),
            ],
          ),
        ),
      );
}

class _RowButton extends StatelessWidget {
  const _RowButton(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.dark = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            color: dark ? AppColors.forest : Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Sym(icon,
                size: 18, color: dark ? AppColors.lime : AppColors.forest),
            const SizedBox(width: 6),
            Text(label,
                style: jakarta(13.5,
                    weight: FontWeight.w800,
                    color: dark ? Colors.white : AppColors.forest)),
          ]),
        ),
      );
}

// ───────────────────────────── plans

class _PlansPanel extends StatelessWidget {
  const _PlansPanel({this.campaigns, this.scope});

  /// Noms des campagnes dont on montre les plans (null = tous les plans).
  final Set<String>? campaigns;

  /// Libellé du filtre (« campagnes en cours »…), null pour tous.
  final String? scope;

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Obx(() {
      final plans = d.plans
          .where((p) =>
              p.needsPeriod ||
              campaigns == null ||
              campaigns!.contains(p.campaign))
          .toList();
      final count = plans.isEmpty
          ? 'Aucun plan'
          : '${plans.length} plan${plans.length > 1 ? 's' : ''}';
      return SpacePanel(
        icon: Symbols.event_note_rounded,
        title: 'Mes plans de culture',
        sub: scope == null ? count : '$count, $scope',
        action: PillLink(
          label: plans.isEmpty ? 'Créer' : 'Ajouter',
          onTap: () => openPlanForm(
              campaign: campaigns == null || campaigns!.isEmpty
                  ? null
                  : campaigns!.first),
        ),
        child: plans.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                    scope == null
                        ? 'Indiquez ce que vous allez cultiver, sur quelle surface et quand vous semez : votre coopérative vous accompagne mieux.'
                        : 'Pas encore de plan pour ces périodes. Touchez « Créer » pour dire quoi semer et quand.',
                    style: jakarta(13, color: AppColors.muted, height: 1.4)),
              )
            : Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final p in plans) _PlanGroup(p)],
                ),
              ),
      );
    });
  }
}

class _PlanGroup extends StatelessWidget {
  const _PlanGroup(this.p);
  final Plan p;

  @override
  Widget build(BuildContext context) {
    final validated = p.status == 'validé' || p.status == 'à jour';
    final (label, color) = validated
        ? ('validé', AppColors.forest)
        : p.status == 'brouillon'
            ? ('brouillon', AppColors.amberIcon)
            : (p.status, AppColors.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Row(children: [
            Expanded(
              child: Text(
                  '${(p.campaign.isEmpty ? 'Plan' : p.campaign).toUpperCase()}, ${_ha(p.areaHa)} HA',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mono(10,
                      weight: FontWeight.w700, color: AppColors.muted)),
            ),
            Text(label,
                style: jakarta(11, weight: FontWeight.w800, color: color)),
          ]),
        ),
        for (final (j, l) in p.lines.indexed) ...[
          if (j > 0)
            const Divider(
                color: AppColors.divider,
                height: 1,
                thickness: 1,
                indent: 66,
                endIndent: 16),
          Pressable(
            onTap: () => openPlanForm(campaign: p.campaign),
            child: Container(
              color: Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                const IconTile(Symbols.potted_plant_rounded,
                    size: 40, radius: 13, bg: AppColors.sage, iconSize: 21),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.crop,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: jakarta(14, weight: FontWeight.w800)),
                      Text(
                          [
                            l.sowingMonth.isNotEmpty
                                ? 'Semis ${monthLabel(l.sowingMonth)}'
                                : 'Mois de semis non indiqué',
                            if (l.plotCode.isNotEmpty) l.plotCode,
                          ].join(uiSep),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: jakarta(12, color: AppColors.muted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${_ha(l.areaHa)} ha',
                      style: mono(12.5,
                          weight: FontWeight.w700, color: AppColors.forest)),
                  if ((l.sowingDate.isNotEmpty || l.sowingMonth.isNotEmpty) &&
                      estimateHarvestDate(
                              DateTime.tryParse(l.sowingDate) ??
                                  DateTime.tryParse('${l.sowingMonth}-01') ??
                                  DateTime.now(),
                              l.crop) !=
                          null)
                    Text(
                        'Récolte ${dayLabel(isoDayCycle(estimateHarvestDate(DateTime.tryParse(l.sowingDate) ?? DateTime.tryParse('${l.sowingMonth}-01') ?? DateTime.now(), l.crop)!))}',
                        style: jakarta(11, color: AppColors.muted)),
                  if (l.expectedKg > 0)
                    Text('${fcfa(l.expectedKg, unit: false)} kg prévus',
                        style: jakarta(11, color: AppColors.muted)),
                ]),
              ]),
            ),
          ),
        ],
      ],
    );
  }
}

/// Plan gardé après refus de période : rattacher ou renommer.
class _PlanKeptBanner extends StatelessWidget {
  const _PlanKeptBanner();

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    return Obx(() {
      final held = d.heldPlans;
      if (held.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, plan) in held.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            SpaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('prod.campaigns.planKeptAfterRefuse'.tr,
                      style: jakarta(13.5, color: AppColors.ink, height: 1.4)),
                  if (plan.lines.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(plan.lines.map((l) => l.crop).join(', '),
                        style: jakarta(13,
                            weight: FontWeight.w700, color: AppColors.forest)),
                  ],
                  const SizedBox(height: 10),
                  _RowButton(
                    icon: Symbols.link_rounded,
                    label: 'prod.campaigns.reattachPlan'.tr,
                    dark: true,
                    onTap: () => _reattachHeldPlan(d, plan),
                  ),
                  const SizedBox(height: 8),
                  _RowButton(
                    icon: Symbols.edit_rounded,
                    label: 'prod.campaigns.renamePeriod'.tr,
                    onTap: () => showNewCampaignSheet(startNow: false),
                  ),
                ],
              ),
            ),
          ],
        ],
      );
    });
  }
}

Future<void> _reattachHeldPlan(ProducerSpace d, Plan plan) async {
  final open = [
    for (final c in d.campaigns)
      if (c.status != 'clôturée') c
  ];
  if (open.isEmpty) {
    await showNewCampaignSheet(startNow: false);
    return;
  }
  final picked = await showChoiceSheet(
    title: 'prod.campaigns.pickPeriod'.tr,
    items: [
      for (final c in open)
        ChoiceItem(
          id: c.id,
          label: c.name,
          subtitle: c.personal
              ? 'prod.campaigns.periodMine'.tr
              : 'prod.campaigns.periodCoop'.tr,
        ),
    ],
  );
  if (picked == null) return;
  final period = open.firstWhereOrNull((c) => c.id == picked);
  if (period == null) return;
  try {
    await d.reattachPlan(plan, period);
    showToast('prod.campaigns.planReattached'.tr,
        icon: Symbols.check_circle_rounded);
  } on ApiException catch (e) {
    showToast(
        e.code == 'PLAN_EXISTS'
            ? 'prod.campaigns.planExists'.tr
            : e.userMessage,
        icon: Symbols.error_rounded);
  } catch (_) {
    showToast('prod.campaigns.reattachFailed'.tr, icon: Symbols.error_rounded);
  }
}
