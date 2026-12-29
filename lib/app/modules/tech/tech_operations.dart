part of 'tech_field_pages.dart';

// ───────────────────────────── Opérations de culture
// GET /agronomy/upcoming · GET /agronomy/operations · GET /agronomy/plans
// POST /agronomy/operations · PATCH/DELETE :id · PUT/DELETE :id/photos

const _opKinds = [
  'préparation du sol',
  'semis',
  'repiquage',
  'fertilisation',
  'irrigation',
  'désherbage',
  'traitement',
  'récolte',
];

IconData _opIcon(String kind) => switch (kind) {
      'préparation du sol' => Symbols.agriculture_rounded,
      'semis' => Symbols.grass_rounded,
      'repiquage' => Symbols.potted_plant_rounded,
      'fertilisation' => Symbols.compost_rounded,
      'irrigation' => Symbols.water_drop_rounded,
      'désherbage' => Symbols.yard_rounded,
      'traitement' => Symbols.sanitizer_rounded,
      'récolte' => Symbols.shopping_basket_rounded,
      _ => Symbols.event_note_rounded,
    };

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

class TechOperationsPage extends StatefulWidget {
  const TechOperationsPage({super.key});

  @override
  State<TechOperationsPage> createState() => _TechOperationsPageState();
}

class _TechOperationsPageState extends State<TechOperationsPage> {
  Map<String, dynamic> _upcoming = {};
  List<Map<String, dynamic>> _ops = [];
  Map<String, Map<String, dynamic>> _plans = {};
  String? _error;
  bool _loading = true;
  bool _fromCache = false;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _applyOpsCache() async {
    final cached = await ReadCache.load('tech_operations');
    if (cached is Map) {
      _upcoming = Map<String, dynamic>.from(cached['upcoming'] as Map? ?? {});
      _ops = _mapsOf(cached['ops']);
      _plans = {for (final p in _mapsOf(cached['plans'])) _s(p['id']): p};
      _fromCache = true;
    } else {
      _upcoming = {};
      _ops = [];
      _plans = {};
      _fromCache = false;
    }
  }

  Future<void> _saveOpsCache() => ReadCache.save('tech_operations', {
        'upcoming': _upcoming,
        'ops': [
          for (final o in _ops)
            if (o['_pending'] != true) o
        ],
        'plans': _plans.values.toList(),
      });

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      if (appOffline) {
        await _applyOpsCache();
        return;
      }
      final r = await Future.wait([
        _tech.upcomingPage(),
        _tech.operations(),
        _tech.plansWhere(),
      ]);
      _upcoming = r[0] as Map<String, dynamic>;
      _ops = r[1] as List<Map<String, dynamic>>;
      _plans = {
        for (final p in r[2] as List<Map<String, dynamic>>) _s(p['id']): p
      };
      _fromCache = false;
      await ReadCache.save('tech_operations', {
        'upcoming': _upcoming,
        'ops': _ops,
        'plans': _plans.values.toList(),
      });
    } on ApiException catch (e) {
      await _applyOpsCache();
      if (!_fromCache) _error = e.isRetryable ? null : e.userMessage;
    } finally {
      await _withPending();
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Opérations notées encore sur le téléphone, en tête des réalisées.
  Future<void> _withPending() async {
    if (!Get.isRegistered<OutboxService>()) return;
    final outbox = Get.find<OutboxService>();
    final deleted = {
      for (final d in await outbox.openHttpWrites('op-del:'))
        d.id.substring('op-del:'.length)
    };
    _ops = [
      for (final c in (await outbox.openHttpWrites('op:')).reversed)
        {...c.body, 'id': 'local:${c.id}', '_pending': true},
      for (final op in _ops)
        if (!deleted.contains(_s(op['id']))) op,
    ];
  }

  List<Map<String, dynamic>> get _steps => [
        for (final e in (_upcoming['items'] as List? ?? const []))
          Map<String, dynamic>.from(e as Map)
      ];

  String _planLabel(String planId, int line) {
    final p = _plans[planId];
    if (p == null) {
      return 'Plan ${planId.length > 6 ? planId.substring(0, 6) : planId}';
    }
    final lines = p['lines'] as List? ?? const [];
    final crop = line < lines.length ? _s((lines[line] as Map)['crop']) : '';
    return [_s(p['producerName']), crop].where((e) => e.isNotEmpty).join(' · ');
  }

  /// Formulaire d'opération ; [prefill] = étape du calendrier (upcoming).
  Future<void> _new({Map<String, dynamic>? prefill}) async {
    final usable =
        _plans.values.where((p) => _s(p['status']) != 'brouillon').toList();
    Map<String, dynamic>? plan =
        prefill == null ? null : _plans[_s(prefill['planId'])];
    var line = prefill == null ? 0 : _n(prefill['lineIndex']).toInt();
    var kind = prefill == null ? 'semis' : _s(prefill['kind']);
    var doneAt = _today();
    final harvest = TextEditingController();
    final note = TextEditingController();
    final saved = await _sheet<bool>(
      title: prefill == null ? 'Noter une opération' : 'Opération faite',
      sub: prefill == null
          ? 'Sur un plan d\'exploitation validé.'
          : _s(prefill['advice']).isEmpty
              ? null
              : _s(prefill['advice']),
      builder: (context, setState) {
        final lines = plan?['lines'] as List? ?? const [];
        final ok = plan != null &&
            (kind != 'récolte' || (int.tryParse(harvest.text) ?? 0) > 0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _PickButton(
              label: 'Plan (producteur · campagne)',
              value: plan == null
                  ? null
                  : '${_s(plan!['producerName'])} · ${_s(plan!['campaign'])}',
              placeholder: usable.isEmpty
                  ? 'Aucun plan validé dans votre périmètre'
                  : 'Choisir un plan',
              onTap: () async {
                final o = await _pick(
                  title: 'Choisir un plan',
                  empty: 'Aucun plan validé dans votre périmètre.',
                  options: [
                    for (final p in usable)
                      _Option(_s(p['id']), _s(p['producerName']),
                          sub:
                              '${_s(p['campaign'])} · ${(p['lines'] as List? ?? const []).length} culture(s)',
                          data: p),
                  ],
                );
                if (o != null) {
                  setState(() {
                    plan = o.data as Map<String, dynamic>;
                    line = 0;
                  });
                }
              },
            ),
            if (lines.length > 1)
              _Choices(
                label: 'Culture',
                options: [
                  for (final (i, l) in lines.indexed)
                    '${i + 1}. ${_s((l as Map)['crop'])}'
                ],
                value: '${line + 1}. ${_s((lines[line] as Map)['crop'])}',
                onChanged: (v) =>
                    setState(() => line = int.parse(v.split('.').first) - 1),
              ),
            _Choices(
              label: 'Type d\'opération',
              options: [for (final k in _opKinds) _cap(k)],
              value: _cap(kind),
              onChanged: (v) => setState(() => kind = v.toLowerCase()),
            ),
            if (kind == 'récolte')
              _Field(
                label: 'Quantité récoltée',
                controller: harvest,
                hint: '0',
                keyboard: TextInputType.number,
                suffix: 'kg',
                big: true,
                onChanged: (_) => setState(() {}),
              ),
            _DateButton(
              label: 'Faite le',
              value: doneAt,
              onChanged: (v) => setState(() => doneAt = v),
            ),
            _Field(
              label: 'Note (facultatif)',
              controller: note,
              hint: 'Produit utilisé, dose, observation…',
              maxLines: 3,
            ),
            const SizedBox(height: 6),
            SwipeCta.dark(
              label: 'Glissez pour enregistrer',
              busyLabel: 'Enregistrement…',
              onConfirm: ok
                  ? () async {
                      try {
                        final (w, _) = await _queueCreate(
                          mutationId: 'op:${const Uuid().v4()}',
                          path: '/agronomy/operations',
                          body: {
                            'planId': _s(plan!['id']),
                            'lineIndex': line,
                            if (prefill != null &&
                                _s(prefill['stepId']).isNotEmpty)
                              'stepId': _s(prefill['stepId']),
                            'kind': kind,
                            'doneAt': doneAt,
                            if (kind == 'récolte')
                              'harvestKg': int.parse(harvest.text),
                            if (note.text.trim().isNotEmpty)
                              'note': note.text.trim(),
                          },
                        );
                        if (w != _Write.failed) {
                          _closeSheet(w, 'Opération enregistrée');
                        }
                      } on ApiException catch (e) {
                        _toastError(e);
                      }
                    }
                  : null,
            ),
          ],
        );
      },
    );
    _disposeLater([harvest, note]);
    if (saved == true) await _load();
  }

  Future<void> _open(Map<String, dynamic> op) async {
    final note = TextEditingController(text: _s(op['note']));
    final photoNames = [
      for (final ph in (op['photos'] as List? ?? const []))
        ph is Map ? _s(ph['name']) : _s(ph)
    ];
    final changed = await _sheet<bool>(
      title: _cap(_s(op['kind'])),
      sub:
          '${_planLabel(_s(op['planId']), _n(op['lineIndex']).toInt())} · ${_date(op['doneAt'])}',
      builder: (context, setState) {
        final photos = photoNames.length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (op['harvestKg'] != null)
              _Card(
                child: _Row(
                  icon: Symbols.shopping_basket_rounded,
                  title: '${_int(_n(op['harvestKg']))} kg récoltés',
                ),
              ),
            _Card(
              onTap: photos >= 4
                  ? null
                  : () async {
                      final file = await ImagePicker().pickImage(
                          source: ImageSource.camera, imageQuality: 70);
                      if (file == null) return;
                      final opId = _s(op['id']);
                      if (opId.isEmpty) {
                        _toastError(const ApiException(
                            'VALIDATION', 'Opération introuvable'));
                        return;
                      }
                      final mutationId = 'op-photo:$opId:${const Uuid().v4()}';
                      final stored = await _queueHttpFile(
                        mutationId: mutationId,
                        method: 'PUT',
                        path: '/agronomy/operations/$opId/photos',
                        filePath: file.path,
                        side: 'operation',
                      );
                      if (stored == null) return;
                      if (await _stillQueued(mutationId)) {
                        final photosNow = [
                          ...(op['photos'] as List? ?? const []),
                          {
                            'name': 'local:$mutationId',
                            'localPath': stored,
                          },
                        ];
                        op['photos'] = photosNow;
                        photoNames.add('local:$mutationId');
                        await _saveOpsCache();
                        setState(() {});
                        return;
                      }
                      _closeSheet(_Write.sent, 'Opération mise à jour');
                    },
              child: _Row(
                icon: Symbols.photo_camera_rounded,
                title: '$photos / 4 photos',
                sub: photos >= 4
                    ? 'Le maximum est atteint.'
                    : 'Touchez pour prendre une photo',
                trailing: photos >= 4
                    ? null
                    : const Sym(Symbols.add_rounded,
                        size: 24, color: AppColors.forest),
              ),
            ),
            if (photos > 0)
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < photos; i++)
                  Pressable(
                    onTap: () async {
                      final ok = await confirmSheet(
                        title: 'Retirer la photo ${i + 1} ?',
                        message: 'La photo sera supprimée de cette opération.',
                        confirmLabel: 'Retirer',
                        destructive: true,
                        icon: Symbols.delete_rounded,
                      );
                      if (!ok) return;
                      final slot = photoNames[i];
                      if (slot.startsWith('local:')) {
                        final mutationId = slot.substring('local:'.length);
                        if (Get.isRegistered<OutboxService>()) {
                          await Get.find<OutboxService>().markSent(mutationId);
                        }
                        photoNames.removeAt(i);
                        op['photos'] = [
                          for (final ph in (op['photos'] as List? ?? const []))
                            if ((ph is Map ? _s(ph['name']) : _s(ph)) != slot)
                              ph,
                        ];
                        await _saveOpsCache();
                        setState(() {});
                        return;
                      }
                      final sent = await _queueHttp(
                        mutationId: 'op-photo-del:${_s(op['id'])}:$slot',
                        method: 'DELETE',
                        path:
                            '/agronomy/operations/${_s(op['id'])}/photos/${Uri.encodeComponent(slot)}',
                      );
                      if (!sent) return;
                      if (await _stillQueued(
                          'op-photo-del:${_s(op['id'])}:$slot')) {
                        photoNames.removeAt(i);
                        op['photos'] = [
                          for (final ph in (op['photos'] as List? ?? const []))
                            if ((ph is Map ? _s(ph['name']) : _s(ph)) != slot)
                              ph,
                        ];
                        await _saveOpsCache();
                        setState(() {});
                        return;
                      }
                      _closeSheet(_Write.sent, 'Opération mise à jour');
                    },
                    child: _Pill('Photo ${i + 1}  ✕',
                        bg: Colors.white, fg: AppColors.inkSoft),
                  ),
              ]),
            const SizedBox(height: 12),
            _Field(label: 'Note', controller: note, maxLines: 3),
            SwipeCta.dark(
              label: 'Glissez pour enregistrer la note',
              busyLabel: 'Enregistrement…',
              onConfirm: () async {
                final w = await _queueWrite(
                  mutationId: 'op-note:${_s(op['id'])}',
                  method: 'PATCH',
                  path: '/agronomy/operations/${_s(op['id'])}',
                  body: {'note': note.text.trim()},
                );
                if (w == _Write.failed) return;
                op['note'] = note.text.trim();
                await _saveOpsCache();
                _closeSheet(w, 'Opération mise à jour');
              },
            ),
            const SizedBox(height: 10),
            Center(
              child: Pressable(
                onTap: () async {
                  final ok = await confirmSheet(
                    title: 'Supprimer cette opération ?',
                    message: 'Elle disparaît du suivi de la culture.',
                    confirmLabel: 'Supprimer',
                    destructive: true,
                    icon: Symbols.delete_rounded,
                  );
                  if (!ok) return;
                  final w = await _queueWrite(
                    mutationId: 'op-del:${_s(op['id'])}',
                    method: 'DELETE',
                    path: '/agronomy/operations/${_s(op['id'])}',
                  );
                  if (w == _Write.failed) return;
                  if (w == _Write.kept) {
                    _ops.removeWhere((x) => _s(x['id']) == _s(op['id']));
                    await _saveOpsCache();
                  }
                  _closeSheet(w, 'Opération supprimée');
                },
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text('Supprimer l\'opération',
                      style: jakarta(15,
                          weight: FontWeight.w800, color: AppColors.redInk)),
                ),
              ),
            ),
          ],
        );
      },
    );
    _disposeLater([note]);
    if (changed == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    return _ToolPage(
      title: 'Opérations de culture',
      sub: 'Ce qu\'il faut faire dans les champs, et ce qui est fait.',
      onRefresh: _load,
      stats: [
        _HeadStat(_loading ? null : _n(_upcoming['late']), 'en retard',
            accent: true),
        _HeadStat(_loading ? null : _n(_upcoming['due']), 'à faire'),
        _HeadStat(_loading ? null : _n(_upcoming['soon']), 'à venir'),
      ],
      children: [
        FadeSlideIn(
          offset: Offset.zero,
          child: SwipeCta.dark(
            label: 'Glissez pour noter une opération',
            icon: Symbols.edit_note_rounded,
            onConfirm: _loading ? null : () => _new(),
          ),
        ),
        const SizedBox(height: 18),
        _Tabs(
          labels: ['À faire · ${steps.length}', 'Réalisées · ${_ops.length}'],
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
            title: 'Impossible de charger les opérations',
            sub: _error,
            error: true,
            actionLabel: 'Réessayer',
            onAction: _load,
          )
        else if (_tab == 0)
          ..._stepsList(steps)
        else
          ..._opsList(),
      ],
    );
  }

  List<Widget> _stepsList(List<Map<String, dynamic>> steps) {
    if (steps.isEmpty) {
      return [
        _Message(
          icon: Symbols.task_alt_rounded,
          title: 'Rien à faire pour le moment',
          sub: appOffline && !_fromCache
              ? 'offline.neverLoaded'.tr
              : 'Les étapes viennent des calendriers validés appliqués aux plans validés.',
        ),
      ];
    }
    return [
      for (final (i, st) in steps.indexed)
        FadeSlideIn(
          offset: Offset.zero,
          delay: Motion.stagger(i.clamp(0, 8), base: 60, step: 40),
          child: _Card(
            onTap: () => _new(prefill: st),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Row(
                  icon: _opIcon(_s(st['kind'])),
                  iconBg: _s(st['state']) == 'en retard'
                      ? AppColors.redSoft
                      : AppColors.sage,
                  iconFg: _s(st['state']) == 'en retard'
                      ? AppColors.redInk
                      : AppColors.forest,
                  title: '${_cap(_s(st['kind']))} · ${_s(st['crop'])}',
                  sub:
                      '${_s(st['producerName'])}${_s(st['plotCode']).isEmpty ? '' : ' · parcelle ${_s(st['plotCode'])}'}',
                  trailing: _Pill.status(_s(st['state'])),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  const Sym(Symbols.event_rounded,
                      size: 16, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                        'Du ${_date(st['dueDate'])} au ${_date(st['endDate'])}',
                        style: jakarta(13,
                            weight: FontWeight.w600, color: AppColors.inkSoft)),
                  ),
                  Text('Noter',
                      style: jakarta(13.5,
                          weight: FontWeight.w800, color: AppColors.forest)),
                  const Sym(Symbols.chevron_right_rounded,
                      size: 20, color: AppColors.forest),
                ]),
              ],
            ),
          ),
        ),
    ];
  }

  List<Widget> _opsList() {
    if (_ops.isEmpty) {
      return [
        _Message(
          icon: Symbols.agriculture_rounded,
          title: 'Aucune opération notée',
          sub: appOffline && !_fromCache
              ? 'offline.neverLoaded'.tr
              : 'Glissez le bouton ci-dessus pour noter la première.',
        ),
      ];
    }
    return [
      for (final (i, op) in _ops.indexed)
        FadeSlideIn(
          offset: Offset.zero,
          delay: Motion.stagger(i.clamp(0, 8), base: 60, step: 40),
          child: _Card(
            // Pas encore reçue par le serveur : ni note, ni photo, ni suppression.
            onTap: op['_pending'] == true ? null : () => _open(op),
            child: _Row(
              icon: op['_pending'] == true
                  ? Symbols.schedule_rounded
                  : _opIcon(_s(op['kind'])),
              title:
                  '${_cap(_s(op['kind']))} · ${_planLabel(_s(op['planId']), _n(op['lineIndex']).toInt())}',
              sub: [
                if (op['_pending'] == true) 'en attente d\'envoi',
                _date(op['doneAt']),
                if (op['harvestKg'] != null) '${_int(_n(op['harvestKg']))} kg',
                if ((op['photos'] as List? ?? const []).isNotEmpty)
                  '${(op['photos'] as List).length} photo(s)',
                if (_s(op['note']).isNotEmpty) _s(op['note']),
              ].join(' · '),
              trailing: const Sym(Symbols.chevron_right_rounded,
                  size: 24, color: AppColors.faint),
            ),
          ),
        ),
    ];
  }
}
