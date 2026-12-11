part of 'tech_field_pages.dart';

// ───────────────────────────── Accueil technicien : « Mes outils de terrain »
// Raccourcis vers chaque outil, avec des pastilles chiffrées (opérations en
// retard, alertes, dossiers à compléter) chargées en arrière-plan.

class _Tool {
  const _Tool(this.icon, this.title, this.sub, this.route, this.bg, this.fg,
      {this.badgeKey});
  final IconData icon;
  final String title;
  final String sub;
  final String route;
  final Color bg;
  final Color fg;
  final String? badgeKey;
}

const _tools = [
  _Tool(Symbols.agriculture_rounded, 'Opérations', 'À faire et réalisées',
      Routes.techOperations, AppColors.lime, AppColors.forest,
      badgeKey: 'late'),
  _Tool(Symbols.folder_shared_rounded, 'Dossiers', 'Recensement',
      Routes.techDossiers, AppColors.blueBg, AppColors.blueInk,
      badgeKey: 'dossiers'),
  _Tool(Symbols.sell_rounded, 'Prix du marché', 'Relever, comparer',
      Routes.techPrices, AppColors.amberIconBg, AppColors.amberIcon),
  _Tool(Symbols.notifications_rounded, 'Alertes', 'À surveiller',
      Routes.techAlerts, AppColors.redSoft, AppColors.redInk,
      badgeKey: 'alerts'),
  _Tool(Symbols.eco_rounded, 'Suivi agronomique', 'Plans, production',
      Routes.techAgro, AppColors.sage, AppColors.forest),
  _Tool(
      Symbols.edit_calendar_rounded,
      'Aider à planifier',
      'Plan d\'un producteur',
      Routes.techAssist,
      AppColors.purpleSoft,
      AppColors.purpleInk),
  _Tool(Symbols.hub_rounded, 'Mon périmètre', 'Coopératives et GIE',
      Routes.techPerimeter, AppColors.sand, AppColors.inkSoft),
];

/// Section à placer dans l'accueil technicien.
class TechToolsSection extends StatefulWidget {
  const TechToolsSection({super.key});

  @override
  State<TechToolsSection> createState() => _TechToolsSectionState();
}

class _TechToolsSectionState extends State<TechToolsSection> {
  final _badges = <String, int>{};

  @override
  void initState() {
    super.initState();
    _loadBadges();
  }

  /// Chaque compteur est indépendant : une route refusée (droit manquant,
  /// hors ligne) n'empêche pas les autres.
  Future<void> _loadBadges() async {
    if (Get.find<SessionService>().isDemoSeed) return;
    Future<void> one(String key, Future<int> Function() f) async {
      try {
        final v = await f();
        if (mounted) setState(() => _badges[key] = v);
      } catch (e) {
        debugPrint('[TechTools] $key : $e');
      }
    }

    await Future.wait([
      one('late',
          () async => _n((await _tech.upcomingPage(limit: 1))['late']).toInt()),
      one('alerts',
          () async => _n((await _tech.alertsPage())['total']).toInt()),
      one('dossiers', () async {
        final l = await _tech.dossiers(limit: 100);
        return l.where((d) => _editable(_s(d['status']))).length;
      }),
    ]);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text('Mes outils de terrain',
                style:
                    jakarta(17, weight: FontWeight.w800, color: AppColors.ink)),
          ),
          GridView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 128,
            ),
            itemCount: _tools.length,
            itemBuilder: (_, i) {
              final t = _tools[i];
              final badge = t.badgeKey == null ? 0 : (_badges[t.badgeKey] ?? 0);
              return FadeSlideIn(
                delay: Motion.stagger(i, base: 300, step: 50),
                scale: .9,
                child: Pressable(
                  onTap: () => Get.toNamed(t.route),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          IconTile(t.icon,
                              size: 44,
                              radius: 14,
                              bg: t.bg,
                              fg: t.fg,
                              iconSize: 23),
                          const Spacer(),
                          AnimatedScale(
                            scale: badge > 0 ? 1 : 0,
                            duration: Motion.medium,
                            curve: Curves.easeOutBack,
                            child: Container(
                              constraints: const BoxConstraints(minWidth: 26),
                              height: 26,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 7),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: AppColors.red,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text('$badge',
                                  style: jakarta(13,
                                      weight: FontWeight.w800,
                                      color: Colors.white)),
                            ),
                          ),
                        ]),
                        const Spacer(),
                        Text(t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: jakarta(16,
                                weight: FontWeight.w800, color: AppColors.ink)),
                        Text(t.sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: jakarta(13, color: AppColors.muted)),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      );
}
