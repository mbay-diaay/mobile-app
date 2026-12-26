part of 'tech_field_pages.dart';

// ───────────────────────────── Aider un producteur à planifier
// GET /agronomy/campaigns · POST /agronomy/campaigns (campagne personnelle,
// producerId) · POST /agronomy/plans (plan pour le producteur)

const _assistCrops = [
  'Oignon',
  'Pomme de terre',
  'Tomate',
  'Chou',
  'Carotte',
  'Piment',
  'Aubergine',
  'Navet',
];

const _monthNames = [
  'Janvier',
  'Février',
  'Mars',
  'Avril',
  'Mai',
  'Juin',
  'Juillet',
  'Août',
  'Septembre',
  'Octobre',
  'Novembre',
  'Décembre',
];

class TechAssistPlanPage extends StatefulWidget {
  const TechAssistPlanPage({super.key});

  @override
  State<TechAssistPlanPage> createState() => _TechAssistPlanPageState();
}

class _TechAssistPlanPageState extends State<TechAssistPlanPage> {
  List<Map<String, dynamic>> _campaigns = [];
  List<Map<String, dynamic>> _scoops = [];
  String? _error;
  bool _loading = true;
  bool _fromCache = false;

  Producer? _producer;
  Map<String, dynamic>? _campaign;
  final _lines = <Map<String, dynamic>>[];
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    _producer = Get.arguments is Producer ? Get.arguments as Producer : null;
    _load();
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      if (appOffline) {
        final cached = await ReadCache.load('tech_assist');
        if (cached is Map) {
          _campaigns = _mapsOf(cached['campaigns'])
              .where((c) => _s(c['status']) != 'clôturée')
              .toList();
          _scoops = _mapsOf(cached['scoops']);
          _fromCache = true;
        }
        return;
      }
      final r = await Future.wait([_tech.agroCampaigns(), _tech.scoops()]);
      _campaigns = r[0].where((c) => _s(c['status']) != 'clôturée').toList();
      _scoops = r[1];
      _fromCache = false;
      await ReadCache.save('tech_assist', {
        'campaigns': r[0],
        'scoops': _scoops,
      });
    } on ApiException catch (e) {
      final cached = await ReadCache.load('tech_assist');
      if (cached is Map) {
        _campaigns = _mapsOf(cached['campaigns'])
            .where((c) => _s(c['status']) != 'clôturée')
            .toList();
        _scoops = _mapsOf(cached['scoops']);
        _fromCache = true;
        _error = null;
      } else {
        _error = e.isRetryable ? null : e.userMessage;
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String get _scoopId {
    if (_s(_campaign?['scoopId']).isNotEmpty) return _s(_campaign!['scoopId']);
    if (_myScoopId().isNotEmpty) return _myScoopId();
    return _scoops.isEmpty ? '' : _s(_scoops.first['id']);
  }

  Future<void> _pickProducer() async {
    final list = Get.find<SessionService>()
        .activeProducers
        .where((p) => (p.remoteId ?? '').isNotEmpty)
        .toList();
    final o = await _pick(
      title: 'Quel producteur ?',
      empty: 'Annuaire vide : actualisez la liste des producteurs.',
      options: [
        for (final p in list)
          _Option(p.remoteId!, p.name,
              sub: [p.village, p.code].where((e) => e.isNotEmpty).join(' · '),
              data: p),
      ],
    );
    if (o != null) setState(() => _producer = o.data as Producer);
  }

  Future<void> _pickCampaign() async {
    final o = await _pick(
      title: 'Quelle campagne ?',
      options: [
        const _Option('new', '+ Nouvelle campagne personnelle',
            sub: 'Propre au producteur, hors des chiffres de la coopérative'),
        for (final c in _campaigns)
          _Option(_s(c['id']), _s(c['name']),
              sub:
                  '${_date(c['startDate'])} → ${_date(c['endDate'])} · ${_s(c['status'])}',
              data: c),
      ],
    );
    if (o == null) return;
    if (o.id == 'new') {
      await _newCampaign();
    } else {
      setState(() => _campaign = o.data as Map<String, dynamic>);
    }
  }

  Future<void> _newCampaign() async {
    if (_producer == null) {
      showToast('Choisissez d\'abord le producteur.',
          icon: Symbols.info_rounded);
      return;
    }
    final now = DateTime.now();
    final name = TextEditingController(text: 'Campagne ${now.year}');
    var start = _today();
    var end =
        now.add(const Duration(days: 180)).toIso8601String().substring(0, 10);
    final created = await _sheet<Map<String, dynamic>>(
      title: 'Campagne personnelle',
      sub: 'Pour ${_producer!.name}.',
      builder: (context, setState) => Column(children: [
        _Field(
            label: 'Nom', controller: name, onChanged: (_) => setState(() {})),
        _PickButton(
          label: 'Début',
          value: _date(start),
          placeholder: '',
          icon: Symbols.calendar_month_rounded,
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: DateTime.parse(start),
              firstDate: DateTime(now.year - 1),
              lastDate: DateTime(now.year + 2),
            );
            if (d != null) {
              setState(() => start = d.toIso8601String().substring(0, 10));
            }
          },
        ),
        _PickButton(
          label: 'Fin',
          value: _date(end),
          placeholder: '',
          icon: Symbols.calendar_month_rounded,
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: DateTime.parse(end),
              firstDate: DateTime.parse(start),
              lastDate: DateTime(now.year + 3),
            );
            if (d != null) {
              setState(() => end = d.toIso8601String().substring(0, 10));
            }
          },
        ),
        const SizedBox(height: 6),
        SwipeCta.dark(
          label: 'Glissez pour créer la campagne',
          busyLabel: 'Création…',
          onConfirm: name.text.trim().length < 2
              ? null
              : () async {
                  final body = {
                    'producerId': _producer!.remoteId!,
                    'name': name.text.trim(),
                    'startDate': start,
                    'endDate': end,
                  };
                  final mutationId = 'assist-camp:${const Uuid().v4()}';
                  if (Get.isRegistered<OutboxService>()) {
                    await Get.find<OutboxService>().enqueueOrReplace(
                      clientMutationId: mutationId,
                      entity: 'http',
                      operation: 'post',
                      payload: {
                        'method': 'POST',
                        'path': '/agronomy/campaigns',
                        'body': body,
                      },
                    );
                  }
                  if (appOffline) {
                    showToast('offline.kept'.tr,
                        icon: Symbols.cloud_off_rounded);
                    Get.back(result: {
                      ...body,
                      'id': 'local:$mutationId',
                      'status': 'planifiée',
                    });
                    return;
                  }
                  try {
                    final c = await _tech.createAssistedCampaign(
                      producerId: _producer!.remoteId!,
                      name: name.text.trim(),
                      startDate: start,
                      endDate: end,
                    );
                    if (Get.isRegistered<OutboxService>()) {
                      await Get.find<OutboxService>().markSent(mutationId);
                    }
                    Get.back(result: c);
                  } on ApiException catch (e) {
                    if (e.isRetryable) {
                      showToast('offline.kept'.tr,
                          icon: Symbols.cloud_off_rounded);
                      Get.back(result: {
                        ...body,
                        'id': 'local:$mutationId',
                        'status': 'planifiée',
                      });
                      return;
                    }
                    _toastError(e);
                  }
                },
        ),
      ]),
    );
    _disposeLater([name]);
    if (created != null) {
      _toastOk('Campagne créée');
      setState(() {
        _campaigns.insert(0, created);
        _campaign = created;
      });
    }
  }

  Future<void> _addLine({int? index}) async {
    final old = index == null ? null : _lines[index];
    var crop = _s(old?['crop']);
    var month = (old?['sowingMonth'] as String?) ?? '';
    final area = TextEditingController(
        text: old == null ? '' : _s(old['areaHa']).replaceAll('.', ','));
    final expected =
        TextEditingController(text: old == null ? '' : _s(old['expectedKg']));
    final other =
        TextEditingController(text: _assistCrops.contains(crop) ? '' : crop);
    final line = await _sheet<Map<String, dynamic>>(
      title: index == null ? 'Ajouter une culture' : 'Modifier la culture',
      builder: (context, setState) {
        final ha = double.tryParse(area.text.replaceAll(',', '.')) ?? 0;
        final name = other.text.trim().isNotEmpty ? other.text.trim() : crop;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Choices(
              label: 'Culture',
              options: _assistCrops,
              value: crop,
              onChanged: (v) => setState(() {
                crop = v;
                other.clear();
              }),
            ),
            _Field(
              label: 'Autre culture',
              controller: other,
              hint: 'Saisir une culture',
              onChanged: (_) => setState(() {}),
            ),
            _Field(
              label: 'Surface',
              controller: area,
              hint: '0,5',
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              suffix: 'ha',
              big: true,
              onChanged: (_) => setState(() {}),
            ),
            _Choices(
              label: 'Mois de semis',
              options: _monthNames,
              value: month.isEmpty
                  ? null
                  : _monthNames[int.parse(month.substring(5)) - 1],
              onChanged: (v) => setState(() {
                final m = _monthNames.indexOf(v) + 1;
                final now = DateTime.now();
                final y = m < now.month ? now.year + 1 : now.year;
                month = '$y-${m.toString().padLeft(2, '0')}';
              }),
            ),
            _Field(
              label: 'Objectif de production (facultatif)',
              controller: expected,
              hint: '0',
              keyboard: TextInputType.number,
              suffix: 'kg',
            ),
            const SizedBox(height: 6),
            SwipeCta.dark(
              label: 'Glissez pour valider',
              onConfirm: name.isEmpty || ha <= 0
                  ? null
                  : () => Get.back(result: {
                        'crop': name,
                        'areaHa': ha,
                        if (month.isNotEmpty) 'sowingMonth': month,
                        if ((int.tryParse(expected.text) ?? 0) > 0)
                          'expectedKg': int.parse(expected.text),
                      }),
            ),
          ],
        );
      },
    );
    _disposeLater([area, expected, other]);
    if (line == null) return;
    setState(() {
      if (index == null) {
        _lines.add(line);
      } else {
        _lines[index] = line;
      }
    });
  }

  Future<void> _create() async {
    if (_scoopId.isEmpty) {
      showToast('Coopérative introuvable pour ce plan.',
          icon: Symbols.error_rounded);
      return;
    }
    try {
      final body = {
        'scoopId': _scoopId,
        'producerId': _producer!.remoteId,
        'producerName': _producer!.name,
        'campaign': _s(_campaign!['name']),
        'lines': _lines,
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      };
      final ok = await _queueHttp(
        mutationId: 'assist-plan:${const Uuid().v4()}',
        method: 'POST',
        path: '/agronomy/plans',
        body: body,
      );
      if (!ok) return;
      HapticFeedback.mediumImpact();
      Get.back();
      _toastOk(
          appOffline ? 'offline.kept'.tr : 'Plan créé pour ${_producer!.name}');
    } on ApiException catch (e) {
      _toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = _producer != null && _campaign != null && _lines.isNotEmpty;
    final area = _lines.fold<num>(0, (s, l) => s + _n(l['areaHa']));
    return _ToolPage(
      title: 'Aider à planifier',
      sub: 'Préparez le plan d\'exploitation d\'un producteur avec lui.',
      onRefresh: _load,
      stats: [
        _HeadStat(_lines.length, 'cultures', accent: true),
        _HeadStat(area.round(), 'hectares'),
      ],
      children: [
        if (_fromCache)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('offline.cacheHint'.tr,
                style: jakarta(13, color: AppColors.muted)),
          )
        else if (appOffline && _campaigns.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('offline.neverLoaded'.tr,
                style: jakarta(13, color: AppColors.muted)),
          ),
        if (_loading)
          const _Loading(count: 3)
        else if (_error != null)
          _Message(
            icon: Symbols.cloud_off_rounded,
            title: 'Impossible de charger les campagnes',
            sub: _error,
            error: true,
            actionLabel: 'Réessayer',
            onAction: _load,
          )
        else ...[
          _Step(
            n: 1,
            title: 'Producteur',
            done: _producer != null,
            child: _PickButton(
              label: '',
              value: _producer?.name,
              placeholder: 'Choisir le producteur',
              icon: Symbols.person_search_rounded,
              onTap: _pickProducer,
            ),
          ),
          _Step(
            n: 2,
            title: 'Campagne',
            done: _campaign != null,
            child: _PickButton(
              label: '',
              value: _campaign == null
                  ? null
                  : '${_s(_campaign!['name'])}${_s(_campaign!['producerId']).isEmpty ? '' : ' · personnelle'}',
              placeholder: 'Choisir ou créer une campagne',
              icon: Symbols.calendar_month_rounded,
              onTap: _pickCampaign,
            ),
          ),
          _Step(
            n: 3,
            title: 'Cultures',
            done: _lines.isNotEmpty,
            child: Column(children: [
              for (final (i, l) in _lines.indexed)
                _Card(
                  onTap: () => _addLine(index: i),
                  child: _Row(
                    icon: Symbols.eco_rounded,
                    title: '${_s(l['crop'])} · ${_ha(_n(l['areaHa']))}',
                    sub: [
                      if (l['sowingMonth'] != null)
                        'semis ${_monthNames[int.parse(_s(l['sowingMonth']).substring(5)) - 1].toLowerCase()}',
                      if (l['expectedKg'] != null)
                        'objectif ${_int(_n(l['expectedKg']))} kg',
                    ].join(' · '),
                    trailing: Pressable(
                      onTap: () => setState(() => _lines.removeAt(i)),
                      child: const Sym(Symbols.close_rounded,
                          size: 22, color: AppColors.muted),
                    ),
                  ),
                ),
              Pressable(
                onTap: _addLine,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: AppColors.sage,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Sym(Symbols.add_rounded,
                          size: 22, color: AppColors.forest),
                      const SizedBox(width: 6),
                      Text('Ajouter une culture',
                          style: jakarta(15,
                              weight: FontWeight.w800,
                              color: AppColors.forest)),
                    ],
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 6),
          _Field(
            label: 'Remarques (facultatif)',
            controller: _notes,
            hint: 'Ce que vous avez convenu avec le producteur',
            maxLines: 3,
          ),
          const SizedBox(height: 6),
          SwipeCta.dark(
            label: 'Glissez pour créer le plan',
            busyLabel: 'Création…',
            icon: Symbols.task_alt_rounded,
            onConfirm: ready ? _create : null,
          ),
          if (!ready) ...[
            const SizedBox(height: 8),
            Text(
                'Choisissez le producteur, la campagne et au moins une culture.',
                textAlign: TextAlign.center,
                style: jakarta(13, color: AppColors.muted)),
          ],
        ],
      ],
    );
  }
}

/// Étape numérotée du formulaire.
class _Step extends StatelessWidget {
  const _Step({
    required this.n,
    required this.title,
    required this.done,
    required this.child,
  });

  final int n;
  final String title;
  final bool done;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeSlideIn(
        offset: Offset.zero,
        delay: Motion.stagger(n, base: 40, step: 60),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                AnimatedContainer(
                  duration: Motion.medium,
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: done ? AppColors.forest : AppColors.sand,
                    shape: BoxShape.circle,
                  ),
                  child: done
                      ? const Sym(Symbols.check_rounded,
                          size: 18, color: AppColors.lime)
                      : Text('$n',
                          style: jakarta(14,
                              weight: FontWeight.w800, color: AppColors.ink)),
                ),
                const SizedBox(width: 10),
                Text(title,
                    style: jakarta(17,
                        weight: FontWeight.w800, color: AppColors.ink)),
              ]),
              const SizedBox(height: 4),
              child,
            ],
          ),
        ),
      );
}
