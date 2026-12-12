part of 'tech_field_pages.dart';

// ───────────────────────────── Alertes en cours
// GET /alerts (items : type, title, detail, dueDate, late ; counts)

class TechAlertsPage extends StatefulWidget {
  const TechAlertsPage({super.key});

  @override
  State<TechAlertsPage> createState() => _TechAlertsPageState();
}

class _TechAlertsPageState extends State<TechAlertsPage> {
  Map<String, dynamic> _page = {};
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      _page = await _tech.alertsPage();
    } on ApiException catch (e) {
      _error = e.userMessage;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final e in (_page['items'] as List? ?? const []))
        Map<String, dynamic>.from(e as Map)
    ];
    final counts = _page['counts'] is Map ? _page['counts'] as Map : const {};
    return _ToolPage(
      title: 'Alertes',
      sub: 'Ce qui demande votre attention dans votre périmètre.',
      onRefresh: _load,
      stats: [
        _HeadStat(_loading ? null : _n(counts['late']), 'en retard',
            accent: true),
        _HeadStat(_loading ? null : _n(counts['operation']), 'opérations'),
        _HeadStat(_loading ? null : _n(_page['total']), 'au total'),
      ],
      children: [
        if (_loading)
          const _Loading()
        else if (_error != null)
          _Message(
            icon: Symbols.cloud_off_rounded,
            title: 'Impossible de charger les alertes',
            sub: _error,
            error: true,
            actionLabel: 'Réessayer',
            onAction: _load,
          )
        else if (items.isEmpty)
          const _Message(
            icon: Symbols.notifications_off_rounded,
            title: 'Aucune alerte',
            sub: 'Tout est à jour dans votre périmètre.',
          )
        else
          for (final (i, a) in items.indexed)
            FadeSlideIn(
              offset: Offset.zero,
              delay: Motion.stagger(i.clamp(0, 8), base: 60, step: 40),
              child: _Card(
                onTap: _s(a['type']) == 'operation'
                    ? () => Get.toNamed(Routes.techOperations)
                    : null,
                child: _Row(
                  icon: switch (_s(a['type'])) {
                    'operation' => Symbols.agriculture_rounded,
                    'credit' => Symbols.payments_rounded,
                    'stock' => Symbols.inventory_2_rounded,
                    _ => Symbols.notifications_rounded,
                  },
                  iconBg: a['late'] == true
                      ? AppColors.redSoft
                      : AppColors.amberIconBg,
                  iconFg: a['late'] == true
                      ? AppColors.redInk
                      : AppColors.amberIcon,
                  title: _s(a['title']),
                  sub: [
                    _s(a['detail']),
                    if (a['dueDate'] != null) 'échéance ${_date(a['dueDate'])}',
                  ].where((e) => e.isNotEmpty).join(' · '),
                  trailing: a['late'] == true
                      ? const _Pill('en retard',
                          bg: AppColors.redSoft, fg: AppColors.redInk)
                      : null,
                ),
              ),
            ),
      ],
    );
  }
}
