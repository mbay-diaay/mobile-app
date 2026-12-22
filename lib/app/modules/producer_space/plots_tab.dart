import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/offline.dart';
import '../../services/producer_me_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import 'my_plots.dart';
import 'space_data.dart';
import 'space_tiles.dart';
import 'space_widgets.dart';

String _ha(double v) => v % 1 == 0
    ? v.toStringAsFixed(0)
    : v.toStringAsFixed(2).replaceAll('.', ',');

// ───────────────────────────── données

class _Registered {
  const _Registered(
      {this.id = '',
      required this.code,
      required this.title,
      required this.place,
      required this.ha,
      required this.crops});
  final String id, code, title, place;
  final double ha;
  final List<String> crops;
}

/// Parcelles déjà enregistrées pour ma fiche : `GET /plots?producerId=` si le
/// compte y a droit, sinon celles citées dans mes plans de culture.
class _PlotsData extends GetxController {
  final d = Get.find<ProducerSpace>();
  final fromApi = Rxn<List<_Registered>>();
  final loading = true.obs;
  final fromCache = false.obs;

  @override
  void onInit() {
    super.onInit();
    load();
    ever(d.producerId, (_) => load());
    // Une parcelle envoyée depuis le téléphone apparaît côté serveur.
    ever(Get.find<SessionService>().plots, (_) => load());
  }

  /// Enregistrées sur le serveur, sans celles déjà listées « sur ce
  /// téléphone » (une parcelle relevée ici puis envoyée garde son id).
  List<_Registered> get registered {
    final local = {
      for (final p in MyPlots.list())
        if (p.remoteId != null) p.remoteId!
    };
    return [
      for (final r in fromApi.value ?? _fromPlans())
        if (r.id.isEmpty || !local.contains(r.id)) r
    ];
  }

  Future<void> load() async {
    try {
      if (appOffline) {
        fromApi.value = [
          for (final p in MyPlots.list())
            _Registered(
              id: p.remoteId ?? '',
              code: p.code,
              title: p.title,
              place: '',
              ha: p.areaHa,
              crops: p.crops.isEmpty ? const [] : p.crops.split(', '),
            ),
        ];
        fromCache.value = true;
        return;
      }
      final me = Get.isRegistered<ProducerMeService>()
          ? Get.find<ProducerMeService>()
          : Get.put(ProducerMeService(), permanent: true);
      final items = await me.myPlots();
      await Get.find<SessionService>().persistServerMyPlots(items);
      double num0(dynamic v) =>
          v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
      fromApi.value = [
        for (final m in items)
          _Registered(
            id: '${m['id'] ?? ''}',
            code: '${m['code'] ?? m['id'] ?? ''}',
            title: '${m['landmark'] ?? ''}'.trim().isNotEmpty
                ? '${m['landmark']}'.trim()
                : 'Parcelle ${m['number'] ?? m['code'] ?? ''}'.trim(),
            place: '${m['village'] ?? ''}'.trim(),
            ha: num0(
                m['cultivatedAreaHa'] ?? m['declaredAreaHa'] ?? m['areaHa']),
            crops: [
              for (final c in (m['crops'] as List? ?? const []))
                if (c is Map && '${c['name'] ?? c['crop'] ?? ''}'.isNotEmpty)
                  '${c['name'] ?? c['crop']}'
            ],
          ),
      ];
      fromCache.value = false;
    } on ApiException catch (e) {
      debugPrint('[PlotsTab] /me/plots indisponible : ${e.code}');
      fromApi.value = [
        for (final p in MyPlots.list())
          _Registered(
            id: p.remoteId ?? '',
            code: p.code,
            title: p.title,
            place: '',
            ha: p.areaHa,
            crops: p.crops.isEmpty ? const [] : p.crops.split(', '),
          ),
      ];
      fromCache.value = true;
    } finally {
      loading.value = false;
    }
  }

  List<_Registered> _fromPlans() {
    final by = <String, ({double ha, Set<String> crops})>{};
    for (final p in d.plans) {
      for (final l in p.lines) {
        final code = l.plotCode.trim();
        if (code.isEmpty) continue;
        final cur = by[code];
        by[code] = (
          ha: (cur?.ha ?? 0) + l.areaHa,
          crops: {...?cur?.crops, l.crop},
        );
      }
    }
    return [
      for (final e in by.entries)
        _Registered(
            code: e.key,
            title: e.key,
            place: '',
            ha: e.value.ha,
            crops: e.value.crops.toList()),
    ];
  }
}

// ───────────────────────────── onglet

/// Onglet « Parcelles », construit comme l'accueil : en-tête à compteurs,
/// actions, puis les listes (enregistrées au préalable, relevées ici).
class PlotsTab extends StatelessWidget {
  const PlotsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final d = Get.find<ProducerSpace>();
    final data = Get.isRegistered<_PlotsData>()
        ? Get.find<_PlotsData>()
        : Get.put(_PlotsData());
    return Column(children: [
      const _Header(),
      Expanded(
        child: RefreshIndicator(
          color: AppColors.forest,
          onRefresh: () async {
            await d.load();
            await data.load();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics()),
            padding: EdgeInsets.fromLTRB(16, 14, 16, spaceBottomInset(context)),
            children: [
              Obx(() {
                final session = Get.isRegistered<SessionService>()
                    ? Get.find<SessionService>()
                    : null;
                if (session == null || !session.unconfirmedProducerData.value) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                        color: AppColors.amberSoft,
                        borderRadius: BorderRadius.circular(20)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('offline.confirmMineHint'.tr,
                            style: jakarta(13,
                                weight: FontWeight.w700,
                                color: AppColors.amberInk)),
                        const SizedBox(height: 8),
                        Pressable(
                          onTap: () =>
                              session.confirmUnattributedProducerData(),
                          child: Text('offline.confirmMine'.tr,
                              style: jakarta(13,
                                  weight: FontWeight.w800,
                                  color: AppColors.forest)),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              const FadeSlideIn(
                delay: Duration(milliseconds: 200),
                scale: .92,
                child: _SurveyCta(),
              ),
              const SizedBox(height: 10),
              const _SecondaryActions(),
              const SizedBox(height: 18),
              Obx(() {
                if (!data.fromCache.value) return const SizedBox.shrink();
                final empty = data.registered.isEmpty;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                      empty ? 'offline.neverLoaded'.tr : 'offline.cacheHint'.tr,
                      style: jakarta(13, color: AppColors.muted)),
                );
              }),
              const FadeSlideIn(
                delay: Duration(milliseconds: 420),
                child: _RegisteredPlots(),
              ),
              const SizedBox(height: 14),
              const FadeSlideIn(
                delay: Duration(milliseconds: 500),
                child: MyPlotsPanel(),
              ),
            ],
          ),
        ),
      ),
    ]);
  }
}

// ───────────────────────────── en-tête

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    final data = Get.find<_PlotsData>();
    return DarkHeader(
      child: Obx(() {
        s.plots.length; // dépendance réactive
        Get.find<ProducerSpace>().plans.length;
        final mine = MyPlots.list();
        final reg = data.registered;
        final area = mine.fold<double>(0, (t, p) => t + p.areaHa) +
            reg.fold<double>(0, (t, p) => t + p.ha);
        return Column(children: [
          Row(children: [
            const IconTile(Symbols.pentagon_rounded,
                size: 38,
                radius: 13,
                bg: AppColors.lime,
                fg: AppColors.forest,
                iconSize: 21,
                fill: true),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('prod.plots.title'.tr,
                        style: jakarta(16,
                            weight: FontWeight.w800,
                            color: Colors.white,
                            tracking: -.02)),
                    Text('prod.plotsLead'.tr,
                        style: jakarta(11, color: AppColors.white(.6))),
                  ]),
            ),
            if (data.loading.value)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: AppColors.lime),
              ),
          ]),
          const SizedBox(height: 14),
          IntrinsicHeight(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SpaceStat(
                count: reg.length,
                active: reg.isNotEmpty,
                label: reg.length > 1 ? 'enregistrées' : 'enregistrée',
                i: 0,
              ),
              const SizedBox(width: 6),
              SpaceStat(
                count: mine.length,
                active: mine.isNotEmpty,
                label: 'sur ce téléphone',
                i: 1,
              ),
              const SizedBox(width: 6),
              SpaceStat(
                text: _ha(area),
                active: area > 0,
                label: 'hectares',
                i: 2,
              ),
            ]),
          ),
        ]);
      }),
    );
  }
}

// ───────────────────────────── actions

/// Action principale : grand bouton citron, texte clair et flèche.
class _SurveyCta extends StatelessWidget {
  const _SurveyCta();

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: MyPlots.survey,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
          decoration: BoxDecoration(
            color: AppColors.lime,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Row(children: [
            const IconTile(Symbols.my_location_rounded,
                size: 54,
                radius: 18,
                bg: AppColors.forest,
                fg: AppColors.lime,
                iconSize: 28,
                fill: true),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Relever une parcelle',
                      style: jakarta(19,
                          weight: FontWeight.w800,
                          color: AppColors.forest,
                          tracking: -.02)),
                  const SizedBox(height: 2),
                  Text('Faites le tour du champ, la surface se calcule au GPS',
                      style: jakarta(12.5,
                          weight: FontWeight.w600,
                          color: AppColors.forest.withValues(alpha: .75),
                          height: 1.3)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const NudgeX(
              child: Sym(Symbols.arrow_forward_rounded,
                  size: 26, color: AppColors.forest),
            ),
          ]),
        ),
      );
}

/// Deux actions secondaires lisibles : icône, titre et une ligne d'explication.
class _SecondaryActions extends StatelessWidget {
  const _SecondaryActions();

  @override
  Widget build(BuildContext context) {
    final items = [
      (
        Symbols.map_rounded,
        'Carte de\nmes champs',
        'Voir où ils sont',
        () => Get.toNamed(Routes.producerPlotsMap),
        TileVariant.forest,
      ),
      (
        Symbols.folder_shared_rounded,
        'Mon\ndossier',
        'Mes informations',
        () => Get.toNamed(Routes.producerDossier),
        TileVariant.amber,
      ),
    ];
    return IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, it) in items.indexed) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: FadeSlideIn(
            delay: Motion.stagger(i, base: 280, step: 60),
            scale: .9,
            child: _ActionCard(
                icon: it.$1,
                title: it.$2,
                sub: it.$3,
                onTap: it.$4,
                variant: it.$5),
          ),
        ),
      ],
    ]));
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard(
      {required this.icon,
      required this.title,
      required this.sub,
      required this.onTap,
      required this.variant});
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  final TileVariant variant;

  @override
  Widget build(BuildContext context) {
    final dark = variant == TileVariant.forest;
    final (iconBg, iconFg) = switch (variant) {
      TileVariant.forest => (AppColors.lime, AppColors.forest),
      TileVariant.amber => (AppColors.amberIconBg, AppColors.amberIcon),
      _ => (AppColors.sage, AppColors.forest),
    };
    return Pressable(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 132),
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
        decoration: BoxDecoration(
          color: dark ? AppColors.forest : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border:
              dark ? null : Border.all(color: AppColors.divider, width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(icon,
                size: 38,
                radius: 13,
                bg: iconBg,
                fg: iconFg,
                iconSize: 20,
                fill: true),
            const SizedBox(height: 14),
            const Spacer(),
            Text(title,
                style: jakarta(14,
                    weight: FontWeight.w800,
                    color: dark ? Colors.white : AppColors.ink,
                    height: 1.15)),
            const SizedBox(height: 3),
            Text(sub,
                style: jakarta(11,
                    color: dark ? AppColors.white(.65) : AppColors.muted)),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────────── listes

class _RegisteredPlots extends StatelessWidget {
  const _RegisteredPlots();

  @override
  Widget build(BuildContext context) {
    final data = Get.find<_PlotsData>();
    return Obx(() {
      Get.find<ProducerSpace>().plans.length; // dépendance réactive
      final list = data.registered;
      final total = list.fold<double>(0, (t, p) => t + p.ha);
      return SpacePanel(
        icon: Symbols.verified_rounded,
        title: 'Enregistrées au préalable',
        sub: data.loading.value
            ? 'Chargement…'
            : list.isEmpty
                ? 'Par votre technicien ou la coopérative'
                : '${list.length} parcelle${list.length > 1 ? 's' : ''}${total > 0 ? ', ${_ha(total)} ha' : ''}',
        child: list.isEmpty
            ? const _NoneRegistered()
            : Column(children: [
                for (final (i, p) in list.indexed) ...[
                  if (i > 0)
                    const Divider(
                        color: AppColors.divider,
                        height: 1,
                        thickness: 1,
                        indent: 66,
                        endIndent: 16),
                  _RegisteredRow(p),
                ],
              ]),
      );
    });
  }
}

class _RegisteredRow extends StatelessWidget {
  const _RegisteredRow(this.p);
  final _Registered p;

  @override
  Widget build(BuildContext context) {
    final sub = [
      if (p.place.isNotEmpty) p.place,
      if (p.crops.isNotEmpty) p.crops.map(cropLabel).join(', '),
    ].join(uiSep);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(children: [
        const IconTile(Symbols.pentagon_rounded,
            size: 40,
            radius: 13,
            bg: AppColors.forest,
            fg: AppColors.lime,
            iconSize: 20,
            fill: true),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.title, style: jakarta(14, weight: FontWeight.w800)),
              Text(sub.isEmpty ? p.code : sub,
                  style: jakarta(12, color: AppColors.muted)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (p.ha > 0)
          Text('${_ha(p.ha)} ha',
              style:
                  mono(12.5, weight: FontWeight.w700, color: AppColors.forest)),
      ]),
    );
  }
}

class _NoneRegistered extends StatelessWidget {
  const _NoneRegistered();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Row(children: [
          const IconTile(Symbols.cloud_off_rounded,
              size: 40, radius: 13, bg: AppColors.sand, iconSize: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Aucune parcelle enregistrée au préalable',
                    style: jakarta(14, weight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(
                    'Les parcelles relevées par votre technicien apparaîtront ici.',
                    style: jakarta(12.5, color: AppColors.muted, height: 1.35)),
              ],
            ),
          ),
        ]),
      );
}
