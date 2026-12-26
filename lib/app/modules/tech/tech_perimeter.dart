part of 'tech_field_pages.dart';

// ───────────────────────────── Mon périmètre
// GET /producers/stats · GET /scoops · GET /organisations

class TechPerimeterPage extends StatefulWidget {
  const TechPerimeterPage({super.key});

  @override
  State<TechPerimeterPage> createState() => _TechPerimeterPageState();
}

class _TechPerimeterPageState extends State<TechPerimeterPage> {
  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _scoops = [];
  List<Map<String, dynamic>> _orgs = [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _applyPerimeterCache() async {
    final cached = await ReadCache.load('tech_perimeter');
    if (cached is Map) {
      _stats = cached['stats'] is Map
          ? Map<String, dynamic>.from(cached['stats'] as Map)
          : {};
      _scoops = _mapsOf(cached['scoops']);
      _orgs = _mapsOf(cached['orgs']);
      _error = null;
    } else {
      _stats = {};
      _scoops = [];
      _orgs = [];
      _error = 'offline.neverLoaded'.tr;
    }
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      if (appOffline) {
        await _applyPerimeterCache();
        return;
      }
      final r = await Future.wait([
        _tech.producersStats(),
        _tech.scoops(),
        _tech.organisations(),
      ]);
      _stats = r[0] as Map<String, dynamic>;
      _scoops = r[1] as List<Map<String, dynamic>>;
      _orgs = r[2] as List<Map<String, dynamic>>;
      await ReadCache.save('tech_perimeter', {
        'stats': _stats,
        'scoops': _scoops,
        'orgs': _orgs,
      });
    } on ApiException catch (e) {
      await _applyPerimeterCache();
      if (_error != null && !e.isRetryable) _error = e.userMessage;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openScoop(Map<String, dynamic> sc) {
    final orgs = _orgs.where((o) => _s(o['scoopId']) == _s(sc['id'])).toList();
    _sheet<void>(
      title: _s(sc['name']),
      sub:
          '${_s(sc['commune'])}${_s(sc['region']).isEmpty ? '' : ' · ${_s(sc['region'])}'} · ${orgs.length} GIE',
      builder: (context, setState) => Column(children: [
        if (orgs.isEmpty)
          const _Message(
              icon: Symbols.groups_rounded, title: 'Aucun GIE suivi ici'),
        for (final o in orgs)
          _Card(
            child: _Row(
              icon: Symbols.groups_rounded,
              title: _s(o['name']),
              sub: [_s(o['type']), _s(o['village'])]
                  .where((e) => e.isNotEmpty)
                  .join(' · '),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _n(_stats['total']);
    final women = _n(_stats['women']);
    final men = _n(_stats['men']);
    return _ToolPage(
      title: 'Mon périmètre',
      sub: 'Les coopératives et les GIE que vous suivez.',
      onRefresh: _load,
      stats: [
        _HeadStat(_loading ? null : total, 'producteurs', accent: true),
        _HeadStat(_loading ? null : _scoops.length, 'coopératives'),
        _HeadStat(_loading ? null : _orgs.length, 'GIE'),
      ],
      children: [
        if (_loading)
          const _Loading()
        else if (_error != null)
          _Message(
            icon: Symbols.cloud_off_rounded,
            title: 'Impossible de charger le périmètre',
            sub: _error,
            error: true,
            actionLabel: 'Réessayer',
            onAction: _load,
          )
        else ...[
          const _Caption('Producteurs'),
          FadeSlideIn(
            offset: Offset.zero,
            child: _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(child: _Big(women, 'femmes', AppColors.purple)),
                    Expanded(child: _Big(men, 'hommes', AppColors.forest)),
                    Expanded(
                        child: _Big(
                            _n(_stats['youth']), 'jeunes', AppColors.orange)),
                  ]),
                  const SizedBox(height: 14),
                  if (women + men > 0)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: Row(children: [
                        Expanded(
                          flex: women.round().clamp(1, 1 << 30),
                          child: Container(height: 12, color: AppColors.purple),
                        ),
                        Expanded(
                          flex: men.round().clamp(1, 1 << 30),
                          child: Container(height: 12, color: AppColors.forest),
                        ),
                      ]),
                    ),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    _Pill('${_int(_n(_stats['validated']))} validés',
                        bg: AppColors.sage,
                        fg: AppColors.forest,
                        icon: Symbols.verified_rounded),
                    _Pill('${_int(_n(_stats['toCheck']))} à vérifier',
                        bg: AppColors.amberIconBg,
                        fg: AppColors.amberInk,
                        icon: Symbols.pending_rounded),
                    _Pill('${_int(_n(_stats['members']))} membres',
                        bg: AppColors.blueBg,
                        fg: AppColors.blueInk,
                        icon: Symbols.badge_rounded),
                    if (_n(_stats['handicap']) > 0)
                      _Pill(
                          '${_int(_n(_stats['handicap']))} en situation de handicap',
                          bg: AppColors.sand,
                          fg: AppColors.inkSoft,
                          icon: Symbols.accessible_rounded),
                  ]),
                ],
              ),
            ),
          ),
          const _Caption('Coopératives'),
          if (_scoops.isEmpty)
            const _Message(
                icon: Symbols.apartment_rounded, title: 'Aucune coopérative')
          else
            for (final (i, sc) in _scoops.indexed)
              FadeSlideIn(
                offset: Offset.zero,
                delay: Motion.stagger(i.clamp(0, 8), base: 80, step: 40),
                child: _Card(
                  onTap: () => _openScoop(sc),
                  child: _Row(
                    icon: Symbols.apartment_rounded,
                    title: _s(sc['name']),
                    sub:
                        '${_s(sc['code'])} · ${_s(sc['commune'])} · ${_orgs.where((o) => _s(o['scoopId']) == _s(sc['id'])).length} GIE',
                    trailing: const Sym(Symbols.chevron_right_rounded,
                        size: 24, color: AppColors.faint),
                  ),
                ),
              ),
        ],
      ],
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.value, this.label, this.color);
  final num value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CountUp(value: value.toDouble(), style: display(28, color: color)),
          Text(label,
              style:
                  jakarta(13, weight: FontWeight.w700, color: AppColors.muted)),
        ],
      );
}
