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
  bool _fromCache = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      if (appOffline) {
        final cached = await ReadCache.load('tech_alerts');
        if (cached is Map) {
          _page = Map<String, dynamic>.from(cached);
          _fromCache = true;
        } else {
          _page = {};
          _fromCache = false;
        }
        return;
      }
      _page = await _tech.alertsPage();
      _fromCache = false;
      await ReadCache.save('tech_alerts', _page);
    } on ApiException catch (e) {
      final cached = await ReadCache.load('tech_alerts');
      if (cached is Map) {
        _page = Map<String, dynamic>.from(cached);
        _fromCache = true;
        _error = null;
      } else {
        _error = e.isRetryable ? null : e.userMessage;
      }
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
        if (_fromCache)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('offline.cacheHint'.tr,
                style: jakarta(13, color: AppColors.muted)),
          ),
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
          _Message(
            icon: Symbols.notifications_off_rounded,
            title: 'Aucune alerte',
            sub: (appOffline || _fromCache) && _page.isEmpty
                ? 'offline.neverLoaded'.tr
                : 'Tout est à jour dans votre périmètre.',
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
