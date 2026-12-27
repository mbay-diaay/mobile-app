part of 'tech_field_pages.dart';

// ───────────────────────────── Suivi agronomique (lecture)
// GET /agronomy/campaigns · /plans · /calendars · /production · /rotation

class TechAgroBrowsePage extends StatefulWidget {
  const TechAgroBrowsePage({super.key});

  @override
  State<TechAgroBrowsePage> createState() => _TechAgroBrowsePageState();
}

class _TechAgroBrowsePageState extends State<TechAgroBrowsePage> {
  List<Map<String, dynamic>> _campaigns = [];
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _calendars = [];
  List<Map<String, dynamic>> _production = [];
  List<Map<String, dynamic>> _rotation = [];
  String? _error;
  bool _loading = true;
  bool _fromCache = false;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _applyAgroCache() async {
    final cached = await ReadCache.load('tech_agro');
    if (cached is Map) {
      _campaigns = _mapsOf(cached['campaigns']);
      _plans = _mapsOf(cached['plans']);
      _calendars = _mapsOf(cached['calendars']);
      _production = _mapsOf(cached['production']);
      _rotation = _mapsOf(cached['rotation']);
      _fromCache = true;
    } else {
      _campaigns = [];
      _plans = [];
      _calendars = [];
      _production = [];
      _rotation = [];
      _fromCache = false;
    }
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      if (appOffline) {
        await _applyAgroCache();
        return;
      }
      final r = await Future.wait([
        _tech.agroCampaigns(),
        _tech.plansWhere(),
        _tech.agroCalendars(),
        _tech.agroProduction(),
        _tech.agroRotation(),
      ]);
      _campaigns = r[0];
      _plans = r[1];
      _calendars = r[2];
      _production = r[3];
      _rotation = r[4];
      _fromCache = false;
      await ReadCache.save('tech_agro', {
        'campaigns': _campaigns,
        'plans': _plans,
        'calendars': _calendars,
        'production': _production,
        'rotation': _rotation,
      });
    } on ApiException catch (e) {
      await _applyAgroCache();
      if (!_fromCache) _error = e.isRetryable ? null : e.userMessage;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  num get _area => _plans.fold<num>(
      0,
      (s, p) =>
          s +
          (p['lines'] as List? ?? const [])
              .fold<num>(0, (a, l) => a + _n((l as Map)['areaHa'])));

  @override
  Widget build(BuildContext context) {
    return _ToolPage(
      title: 'Suivi agronomique',
      sub: 'Campagnes, plans d\'exploitation, calendriers et production.',
      onRefresh: _load,
      stats: [
        _HeadStat(
            _loading
                ? null
                : _campaigns.where((c) => _s(c['status']) == 'en cours').length,
            _campaigns.where((c) => _s(c['status']) == 'en cours').length == 1
                ? 'campagne en cours'
                : 'campagnes en cours',
            accent: true),
        _HeadStat(_loading ? null : _plans.length,
            _plans.length == 1 ? 'plan' : 'plans'),
        _HeadStat(_loading ? null : _area.round(), 'hectares prévus'),
      ],
      children: [
        _Tabs(
          labels: const [
            'Campagnes',
            'Plans',
            'Production',
            'Assolement',
            'Calendriers',
          ],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        const SizedBox(height: 14),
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
            title: 'Impossible de charger le suivi',
            sub: _error,
            error: true,
            actionLabel: 'Réessayer',
            onAction: _load,
          )
        else
          ...switch (_tab) {
            0 => _campaignList(),
            1 => _planList(),
            2 => _productionList(),
            3 => _rotationList(),
            _ => _calendarList(),
          },
      ],
    );
  }

  List<Widget> _empty(String title) => [
        _Message(
          icon: Symbols.eco_rounded,
          title: title,
          sub: appOffline && !_fromCache ? 'offline.neverLoaded'.tr : null,
        ),
      ];

  Widget _stagger(int i, Widget child) => FadeSlideIn(
      offset: Offset.zero,
      delay: Motion.stagger(i.clamp(0, 8), base: 60, step: 40),
      child: child);

  List<Widget> _campaignList() {
    if (_campaigns.isEmpty) return _empty('Aucune campagne');
    return [
      for (final (i, c) in _campaigns.indexed)
        _stagger(
          i,
          _Card(
            child: _Row(
              icon: Symbols.calendar_month_rounded,
              title: _s(c['name']),
              sub:
                  '${_date(c['startDate'])} → ${_date(c['endDate'])}${_s(c['producerId']).isEmpty ? '' : ' · personnelle'}',
              trailing: _Pill.status(_s(c['status'])),
            ),
          ),
        ),
    ];
  }

  List<Widget> _planList() {
    if (_plans.isEmpty) return _empty('Aucun plan d\'exploitation');
    return [
      for (final (i, p) in _plans.indexed)
        _stagger(
          i,
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Row(
                  icon: Symbols.yard_rounded,
                  title: _s(p['producerName']),
                  sub:
                      '${_s(p['campaign'])}${_s(p['campaignScope']) == 'personnelle' ? ' · personnelle' : ''}',
                  trailing: _Pill.status(_s(p['status'])),
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final l in (p['lines'] as List? ?? const []))
                    _Pill('${_s((l as Map)['crop'])} · ${_ha(_n(l['areaHa']))}',
                        bg: AppColors.sage, fg: AppColors.forest),
                ]),
              ],
            ),
          ),
        ),
    ];
  }

  List<Widget> _productionList() {
    if (_production.isEmpty) return _empty('Pas encore de production');
    return [
      for (final (i, r) in _production.indexed)
        _stagger(
          i,
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Row(
                  icon: Symbols.shopping_basket_rounded,
                  title: '${_s(r['crop'])} · ${_s(r['producerName'])}',
                  sub:
                      '${_s(r['campaign'])} · ${_ha(_n(r['areaHa']))}${_s(r['plotCode']).isEmpty ? '' : ' · ${_s(r['plotCode'])}'}',
                ),
                const SizedBox(height: 12),
                _ProgressBar(
                  done: _n(r['harvestedKg']),
                  target: _n(r['expectedKg']),
                  label:
                      '${_int(_n(r['harvestedKg']))} kg récoltés sur ${_int(_n(r['expectedKg']))} kg prévus',
                ),
              ],
            ),
          ),
        ),
    ];
  }

  List<Widget> _rotationList() {
    if (_rotation.isEmpty) return _empty('Aucun assolement');
    final byCampaign = <String, List<Map<String, dynamic>>>{};
    for (final r in _rotation) {
      byCampaign.putIfAbsent(_s(r['campaign']), () => []).add(r);
    }
    var i = 0;
    return [
      for (final e in byCampaign.entries) ...[
        _Caption(e.key),
        _stagger(
          i++,
          _Card(
            child: Column(children: [
              for (final r in e.value)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ProgressBar(
                    done: _n(r['sharePct']),
                    target: 100,
                    title: _s(r['crop']),
                    label:
                        '${_ha(_n(r['areaHa']))} · ${_n(r['producers']).toInt()} producteur(s) · ${_n(r['sharePct'])} %',
                  ),
                ),
            ]),
          ),
        ),
      ],
    ];
  }

  List<Widget> _calendarList() {
    if (_calendars.isEmpty) return _empty('Aucun calendrier cultural');
    return [
      for (final (i, c) in _calendars.indexed)
        _stagger(
          i,
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Row(
                  icon: Symbols.event_note_rounded,
                  title: '${_s(c['crop'])} · version ${_s(c['version'])}',
                  sub: '${(c['steps'] as List? ?? const []).length} étapes',
                  trailing: _Pill.status(_s(c['status'])),
                ),
                const SizedBox(height: 10),
                for (final st in (c['steps'] as List? ?? const []))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      Sym(_opIcon(_s((st as Map)['kind'])),
                          size: 18, color: AppColors.forest),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_cap(_s(st['kind'])),
                            style: jakarta(14,
                                weight: FontWeight.w700,
                                color: AppColors.inkSoft)),
                      ),
                      Text(
                          'J+${_n(st['offsetDays']).toInt()} · ${_n(st['durationDays']).toInt()} j',
                          style: mono(12, color: AppColors.muted)),
                    ]),
                  ),
              ],
            ),
          ),
        ),
    ];
  }
}

/// Barre de progression arrondie avec titre et légende.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.done,
    required this.target,
    required this.label,
    this.title,
  });

  final num done;
  final num target;
  final String label;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final f = target <= 0 ? 0.0 : (done / target).clamp(0, 1).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(title!,
                style:
                    jakarta(15, weight: FontWeight.w800, color: AppColors.ink)),
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: Stack(children: [
            Container(height: 12, color: AppColors.sage),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: f),
              duration: Motion.slow,
              curve: Motion.smooth,
              builder: (_, v, __) => FractionallySizedBox(
                widthFactor: v,
                child: Container(
                  height: 12,
                  decoration: BoxDecoration(
                    color: AppColors.forest,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        Text(label, style: jakarta(13, color: AppColors.muted)),
      ],
    );
  }
}
