part of 'tech_field_pages.dart';

// ───────────────────────────── Accueil technicien : « Mes outils de terrain »
// Raccourcis vers chaque outil : une pastille rouge pour ce qui presse
// (opérations en retard, dossiers à compléter, alertes) et, sous le titre, le
// même chiffre que l'en-tête de la page. Tout est chargé en arrière-plan.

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
];

/// Section à placer dans l'accueil technicien.
class TechToolsSection extends StatefulWidget {
  const TechToolsSection({super.key});

  @override
  State<TechToolsSection> createState() => _TechToolsSectionState();
}

class _TechToolsSectionState extends State<TechToolsSection> {
  final _badges = <String, int>{};

  /// Ligne chiffrée sous le titre de chaque outil (clé : route).
  final _subs = <String, String>{};

  @override
  void initState() {
    super.initState();
    _loadBadges();
  }

  /// Chaque compteur est indépendant : une route refusée (droit manquant,
  /// hors ligne) n'empêche pas les autres.
  Future<void> _loadBadges() async {
    if (Get.find<SessionService>().isDemoSeed) return;
    Future<void> one(String route, Future<void> Function() load) async {
      try {
        await load();
        if (mounted) setState(() {});
      } catch (e) {
        debugPrint('[TechTools] $route : $e');
      }
    }

    String plural(int count, String one, String many) =>
        '$count ${count > 1 ? many : one}';

    await Future.wait([
      one(Routes.techOperations, () async {
        final page = await _tech.upcomingPage(limit: 1);
        final late = _n(page['late']).toInt();
        _badges['late'] = late;
        _subs[Routes.techOperations] =
            '${_n(page['due']).toInt()} à faire · $late en retard';
      }),
      one(Routes.techDossiers, () async {
        // Même chiffre que « à compléter » dans la page : fiches + dossiers modifiables.
        final records = await Get.find<ProducerRepository>().incompleteCount();
        final list = await _tech.dossiers(limit: 100);
        final count =
            records + list.where((d) => _editable(_s(d['status']))).length;
        _badges['dossiers'] = count;
        _subs[Routes.techDossiers] = '$count à compléter';
      }),
      one(Routes.techPrices, () async {
        final total = _n((await _tech.pricesPage(limit: 1))['total']).toInt();
        _subs[Routes.techPrices] = plural(total, 'relevé', 'relevés');
      }),
      one(Routes.techAlerts, () async {
        final page = await _tech.alertsPage();
        final total = _n(page['total']).toInt();
        _badges['alerts'] = total;
        _subs[Routes.techAlerts] = plural(total, 'alerte', 'alertes');
      }),
      one(Routes.techAgro, () async {
        final total = await _tech.plansTotal();
        _subs[Routes.techAgro] =
            plural(total, 'plan de culture', 'plans de culture');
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
                offset: Offset.zero,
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
                        Text(_subs[t.route] ?? t.sub,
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
