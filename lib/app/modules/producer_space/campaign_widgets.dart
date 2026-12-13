import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../routes/app_routes.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import 'producer_shell.dart';
import 'space_data.dart';
import 'space_widgets.dart';

/// « Mes campagnes » : carrousel des campagnes en cours (puis à venir), avec
/// l'avancement, les cultures prévues et l'argent de chaque campagne.
class CampaignCarousel extends StatelessWidget {
  const CampaignCarousel(
      {super.key, this.title = 'Mes campagnes', this.onCardTap});

  final String title;

  /// Tap sur une carte (par défaut : onglet Campagnes).
  final ValueChanged<Campaign>? onCardTap;

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    final shell = Get.find<ProducerShellController>();
    return Obx(() {
      final running = d.campaigns.where((c) => c.running).toList();
      final upcoming =
          d.campaigns.where((c) => c.status == 'planifiée').toList();
      final shown = [...running, ...upcoming];
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 0, 10),
              child: Row(children: [
                Text(title,
                    style:
                        jakarta(16, weight: FontWeight.w800, tracking: -.01)),
                const SizedBox(width: 8),
                if (running.isNotEmpty)
                  Chip2(
                    label: '${running.length} en cours',
                    bg: AppColors.lime,
                    fg: AppColors.forest,
                    size: 11,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  ),
                const Spacer(),
                PillLink(label: 'prod.home.seeAll'.tr, onTap: () => shell.go(3)),
              ]),
            ),
            if (shown.isEmpty)
              _NoCampaign(onTap: () async {
                await Get.toNamed(Routes.producerCampaigns);
                await d.load();
              })
            else
              SizedBox(
                height: 262,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  physics: const BouncingScrollPhysics(),
                  itemCount: shown.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => FadeSlideIn(
                    delay: Motion.stagger(i, base: 450, step: 70),
                    offset: const Offset(40, 0),
                    child: SizedBox(
                      width: shown.length == 1
                          ? MediaQuery.sizeOf(context).width - 32
                          : 300,
                      // Hauteur naturelle de la carte (pas étirée).
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: CampaignCard(
                          c: shown[i],
                          onTap: () => onCardTap != null
                              ? onCardTap!(shown[i])
                              : shell.go(3),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }
}

/// Carte de campagne (même dessin que les campagnes du site) : haut vert
/// forêt avec statut, type, avancement et dates ; bas blanc avec 3 chiffres,
/// les cultures prévues, puis prévu / vendu en kg.
class CampaignCard extends StatelessWidget {
  const CampaignCard({super.key, required this.c, required this.onTap});
  final Campaign c;
  final VoidCallback onTap;

  static String _date(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const m = [
      'janv.',
      'févr.',
      'mars',
      'avr.',
      'mai',
      'juin',
      'juil.',
      'août',
      'sept.',
      'oct.',
      'nov.',
      'déc.',
    ];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month - 1]} ${d.year}';
  }

  static String _num(double v) => v % 1 == 0
      ? fcfa(v, unit: false)
      : v.toStringAsFixed(1).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    final s = Get.find<SessionService>();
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

    final start = DateTime.tryParse(c.startDate);
    final end = DateTime.tryParse(c.endDate);
    var progress = 0.0;
    if (start != null && end != null && end.isAfter(start)) {
      progress = (DateTime.now().difference(start).inMinutes /
              end.difference(start).inMinutes)
          .clamp(0, 1)
          .toDouble();
    }
    final coop = (s.profile.value?.scoopName ?? s.scoop).trim();
    final (statusBg, statusFg) = switch (c.status) {
      'en cours' => (AppColors.lime, AppColors.forest),
      'clôturée' => (AppColors.sand, AppColors.inkSoft),
      _ => (AppColors.blueSoft, AppColors.blueInk),
    };

    return Pressable(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.divider, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // ── haut vert forêt (compact)
          Container(
            color: AppColors.forest,
            child: Stack(children: [
              Positioned(
                right: -14,
                bottom: -18,
                child: Transform.rotate(
                  angle: -.35,
                  child: Sym(Symbols.eco_rounded,
                      size: 72, fill: true, color: AppColors.white(.06)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text(c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: jakarta(15.5,
                                weight: FontWeight.w800,
                                color: Colors.white,
                                tracking: -.02)),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusBg,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(c.status.isEmpty ? '—' : c.status,
                            style: jakarta(11,
                                weight: FontWeight.w800, color: statusFg)),
                      ),
                    ]),
                    const SizedBox(height: 7),
                    Row(children: [
                      Sym(
                          c.personal
                              ? Symbols.person_rounded
                              : Symbols.groups_rounded,
                          size: 14,
                          color: AppColors.lime),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                            c.personal
                                ? 'Campagne personnelle'
                                : (coop.isEmpty ? 'Coopérative' : coop),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: jakarta(12,
                                weight: FontWeight.w700,
                                color: AppColors.lime)),
                      ),
                    ]),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: progress),
                        duration: const Duration(milliseconds: 1000),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, __) => LinearProgressIndicator(
                          value: v,
                          minHeight: 6,
                          backgroundColor: AppColors.white(.16),
                          color: AppColors.lime,
                        ),
                      ),
                    ),
                    const SizedBox(height: 9),
                    Row(children: [
                      Text('${(progress * 100).round()} % écoulé',
                          style: jakarta(11.5,
                              weight: FontWeight.w800, color: Colors.white)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                            '${_date(c.startDate)} → ${_date(c.endDate)}',
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: jakarta(11.5,
                                weight: FontWeight.w600,
                                color: AppColors.white(.8))),
                      ),
                    ]),
                  ],
                ),
              ),
            ]),
          ),
          // ── bas blanc (compact) : 3 chiffres, puis prévu / vendu
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
            child: Row(children: [
              _CampStat(value: '${crops.length}', label: 'Cultures'),
              const SizedBox(width: 8),
              _CampStat(
                  value: '$validated/${plans.length}', label: 'Plans validés'),
              const SizedBox(width: 8),
              _CampStat(value: _num(area), label: 'Hectares'),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Row(children: [
              Expanded(
                child: Text(
                    crops.isEmpty
                        ? 'Aucune culture planifiée'
                        : crops.join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: jakarta(12,
                        weight:
                            crops.isEmpty ? FontWeight.w500 : FontWeight.w700,
                        color: crops.isEmpty
                            ? AppColors.muted
                            : AppColors.inkSoft)),
              ),
              const SizedBox(width: 8),
              Text(
                  'Prévu ${expectedKg > 0 ? _num(expectedKg) : '—'}, Vendu ${soldKg > 0 ? _num(soldKg) : '—'} kg',
                  style: jakarta(11.5,
                      weight: FontWeight.w700, color: AppColors.muted)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _CampStat extends StatelessWidget {
  const _CampStat({required this.value, required this.label});
  final String value, label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(11, 10, 8, 10),
          decoration: BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: display(17, color: AppColors.ink)),
              ),
              const SizedBox(height: 3),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(10.5,
                      weight: FontWeight.w600, color: AppColors.muted)),
            ],
          ),
        ),
      );
}

class _NoCampaign extends StatelessWidget {
  const _NoCampaign({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.divider, width: 1.2),
          ),
          child: Row(children: [
            const IconTile(Symbols.calendar_add_on_rounded,
                size: 46, radius: 15, bg: AppColors.sage, iconSize: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Aucune campagne en cours',
                        style: jakarta(15, weight: FontWeight.w800)),
                    Text(
                        'Votre coopérative ouvre les campagnes officielles. Vous pouvez aussi créer la vôtre.',
                        style: jakarta(12.5,
                            color: AppColors.muted, height: 1.35)),
                  ]),
            ),
            const SizedBox(width: 8),
            const Sym(Symbols.add_circle_rounded,
                size: 26, fill: true, color: AppColors.forest),
          ]),
        ),
      );
}
