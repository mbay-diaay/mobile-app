part of 'tech_field_pages.dart';

// ───────────────────────────── Dossiers de recensement
// GET /dossiers · GET /dossiers/:id · PUT /dossiers/:id
// POST /dossiers/:id/documents · DELETE …/documents/:documentId · POST :id/submit
// Le bouton du haut complète la fiche d'un producteur déjà enregistré
// (`complete_record_sheet.dart`) ; le recensement reste sur « Nouveau producteur ».

const _dossierStatuses = [
  'brouillon',
  'soumis',
  'en examen',
  'complément demandé',
  'approuvé',
  'refusé',
];

String _dossierName(Map<String, dynamic> d) {
  final draft = d['draft'] is Map ? d['draft'] as Map : const {};
  final n = '${_s(draft['firstName'])} ${_s(draft['lastName'])}'.trim();
  return n.isEmpty ? 'Dossier sans nom' : n;
}

bool _editable(String status) =>
    status == 'brouillon' || status == 'complément demandé';

class TechDossiersPage extends StatefulWidget {
  const TechDossiersPage({super.key});

  @override
  State<TechDossiersPage> createState() => _TechDossiersPageState();
}

class _TechDossiersPageState extends State<TechDossiersPage> {
  List<Map<String, dynamic>> _items = [];
  String? _error;
  bool _loading = true;
  String? _filter;

  /// Producteurs dont la fiche n'est pas remplie (null : pas encore compté).
  int? _records;

  /// Les premières de ces fiches, affichées dans la liste (20 au plus).
  List<Producer> _incomplete = [];

  /// Filtre spécial : les fiches producteurs à compléter.
  static const _fichesFilter = 'fiches';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _countRecords() async {
    try {
      if (appOffline) {
        await _restoreIncompleteCache();
        return;
      }
      final repository = Get.find<ProducerRepository>();
      final count = await repository.incompleteCount();
      final firstPage = await repository.fetchPage(limit: 20, incomplete: true);
      unawaited(ReadCache.save('tech_incomplete', {
        'count': count,
        'items': [
          for (final p in firstPage.items)
            {'code': p.code, 'name': p.name, 'village': p.village}
        ],
      }));
      if (mounted) {
        setState(() {
          _records = count;
          _incomplete = firstPage.items;
        });
      }
    } on ApiException catch (e) {
      debugPrint('[ERROR][TechDossiers.countRecords] $e');
      await _restoreIncompleteCache();
    }
  }

  Future<void> _restoreIncompleteCache() async {
    final cached = await ReadCache.load('tech_incomplete');
    if (cached is! Map || !mounted) return;
    setState(() {
      _records = (cached['count'] as num?)?.toInt();
    });
  }

  bool _fromCache = false;

  Future<void> _load() async {
    setState(() => _error = null);
    unawaited(_countRecords());
    try {
      if (appOffline) {
        final cached =
            ReadCache.withoutCni(await ReadCache.load('tech_dossiers'));
        _items = _mapsOf(cached);
        _fromCache = cached != null;
        if (cached != null) {
          unawaited(ReadCache.save('tech_dossiers', cached));
        }
        if (cached == null) _error = null;
        return;
      }
      _items = [
        for (final row in await _tech.dossiers(limit: 100))
          Map<String, dynamic>.from(ReadCache.withoutCni(row) as Map),
      ];
      _fromCache = false;
      unawaited(ReadCache.save('tech_dossiers', ReadCache.withoutCni(_items)));
    } on ApiException catch (e) {
      final cached =
          ReadCache.withoutCni(await ReadCache.load('tech_dossiers'));
      if (cached is List) {
        _items = _mapsOf(cached);
        _fromCache = true;
        _error = null;
        unawaited(ReadCache.save('tech_dossiers', cached));
      } else {
        _error = e.isRetryable ? null : e.userMessage;
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _count(bool Function(String) test) =>
      _items.where((d) => test(_s(d['status']))).length;

  Future<void> _openDetail(Map<String, dynamic> d) async {
    await Get.to(() => TechDossierDetailPage(id: _s(d['id'])),
        transition: Transition.cupertino);
    await _load();
  }

  /// Filtres : tous, fiches à compléter, puis chaque statut présent.
  List<(String?, String, int)> get _filters => [
        (null, 'Tous', _items.length + (_records ?? 0)),
        if ((_records ?? 0) > 0)
          (_fichesFilter, 'Fiches à compléter', _records!),
        for (final st in _dossierStatuses)
          if (_count((s) => s == st) > 0)
            (st, _cap(st), _count((s) => s == st)),
      ];

  Future<void> _completeRecord(Producer producer) async {
    await completeRecordOf(producer);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final showFiches = _filter == null || _filter == _fichesFilter;
    final shown = _filter == null
        ? _items
        : _filter == _fichesFilter
            ? const <Map<String, dynamic>>[]
            : _items.where((d) => _s(d['status']) == _filter).toList();
    final fiches = showFiches ? _incomplete : const <Producer>[];
    final filters = _filters;
    return _ToolPage(
      title: 'Dossiers',
      sub: 'Les dossiers des producteurs et leur état de validation.',
      onRefresh: _load,
      stats: [
        _HeadStat(
            _loading || _records == null ? null : _records! + _count(_editable),
            'à compléter',
            accent: true),
        _HeadStat(
            _loading ? null : _count((s) => s == 'soumis' || s == 'en examen'),
            'en examen'),
        _HeadStat(
            _loading ? null : _count((s) => s == 'approuvé'), 'approuvés'),
      ],
      children: [
        FadeSlideIn(
          offset: Offset.zero,
          child: SwipeCta.dark(
            label: 'Glissez pour remplir un dossier',
            icon: Symbols.edit_note_rounded,
            onConfirm: () async {
              await completeProducerRecord();
              await _load();
            },
          ),
        ),
        const SizedBox(height: 18),
        FilterChips(
          items: [for (final f in filters) (f.$2, f.$3)],
          index: filters
              .indexWhere((f) => f.$1 == _filter)
              .clamp(0, filters.length - 1),
          onChanged: (i) => setState(() => _filter = filters[i].$1),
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
            title: 'Impossible de charger les dossiers',
            sub: _error,
            error: true,
            actionLabel: 'Réessayer',
            onAction: _load,
          )
        else if (shown.isEmpty && fiches.isEmpty)
          _Message(
            icon: Symbols.folder_open_rounded,
            title: 'Aucun dossier',
            sub: _fromCache || appOffline
                ? 'offline.neverLoaded'.tr
                : 'Les dossiers de vos recensements apparaîtront ici.',
          )
        else ...[
          if (fiches.isNotEmpty) ...[
            _Caption('Fiches à compléter · ${_records ?? fiches.length}'),
            for (final (i, producer) in fiches.indexed)
              FadeSlideIn(
                offset: Offset.zero,
                delay: Motion.stagger(i.clamp(0, 8), base: 60, step: 40),
                child: Pressable(
                  scale: .97,
                  onTap: () => _completeRecord(producer),
                  child: _IncompleteRecordCard(producer),
                ),
              ),
            if ((_records ?? 0) > fiches.length)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: FlatButton(
                  label: 'Voir les ${_records! - fiches.length} autres',
                  icon: Symbols.search_rounded,
                  height: 48,
                  radius: 16,
                  onTap: () async {
                    await completeProducerRecord();
                    await _load();
                  },
                ),
              ),
          ],
          if (shown.isNotEmpty && fiches.isNotEmpty)
            const _Caption('Dossiers de recensement'),
          for (final (i, d) in shown.indexed)
            FadeSlideIn(
              offset: Offset.zero,
              delay: Motion.stagger(i.clamp(0, 8), base: 60, step: 40),
              child: Pressable(
                scale: .97,
                onTap: () => _openDetail(d),
                child: _DossierCard(d),
              ),
            ),
        ],
      ],
    );
  }
}

/// Carte d'un dossier : la personne, l'étape où il en est, et ce qu'il faut savoir.
class _DossierCard extends StatelessWidget {
  const _DossierCard(this.dossier);
  final Map<String, dynamic> dossier;

  @override
  Widget build(BuildContext context) {
    final draft = dossier['draft'] is Map ? dossier['draft'] as Map : const {};
    final status = _s(dossier['status']);
    final name = _dossierName(dossier);
    final initials = name
        .split(' ')
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    final pieces = (dossier['documentIds'] as List? ?? const []).length;
    final village = _s(draft['village']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
              color: AppColors.forest.withValues(alpha: .06),
              blurRadius: 18,
              offset: const Offset(0, 6))
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: AppColors.sage, borderRadius: BorderRadius.circular(16)),
            child: initials.isEmpty
                ? const Sym(Symbols.folder_shared_rounded,
                    size: 22, color: AppColors.forest)
                : Text(initials,
                    style: jakarta(15,
                        weight: FontWeight.w800, color: AppColors.forest)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(16, weight: FontWeight.w800, tracking: -.01)),
              Text(village.isEmpty ? 'Village non renseigné' : village,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(12, color: AppColors.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          _Pill.status(_cap(status)),
        ]),
        const SizedBox(height: 14),
        _DossierProgress(status),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 10),
          child: Divider(height: 1, color: AppColors.divider),
        ),
        Row(children: [
          const Sym(Symbols.schedule_rounded, size: 15, color: AppColors.muted),
          const SizedBox(width: 4),
          Text('Modifié le ${_date(dossier['updatedAt'])}',
              style: jakarta(11.5, color: AppColors.muted)),
          const SizedBox(width: 12),
          const Sym(Symbols.attach_file_rounded,
              size: 15, color: AppColors.muted),
          const SizedBox(width: 2),
          Text(pieces > 1 ? '$pieces pièces' : '$pieces pièce',
              style: jakarta(11.5, color: AppColors.muted)),
          const Spacer(),
          if (dossier['possibleDuplicateOf'] != null) ...[
            const _Pill('Doublon ?',
                bg: AppColors.amberSoft,
                fg: AppColors.amberInk,
                icon: Symbols.content_copy_rounded),
            const SizedBox(width: 6),
          ],
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: AppColors.forest,
                borderRadius: BorderRadius.circular(10)),
            child: const Sym(Symbols.chevron_right_rounded,
                size: 20, color: AppColors.lime),
          ),
        ]),
      ]),
    );
  }
}

/// Producteur déjà enregistré dont la fiche n'est pas remplie, et ce qui manque.
class _IncompleteRecordCard extends StatelessWidget {
  const _IncompleteRecordCard(this.producer);
  final Producer producer;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
                color: AppColors.forest.withValues(alpha: .06),
                blurRadius: 18,
                offset: const Offset(0, 6))
          ],
        ),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            ProducerAvatar(producer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(producer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(16,
                            weight: FontWeight.w800, tracking: -.01)),
                    Text(
                        [
                          if (producer.village.isNotEmpty &&
                              producer.village != '—')
                            producer.village,
                          producer.code,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(12, color: AppColors.muted)),
                  ]),
            ),
            const SizedBox(width: 8),
            const _Pill('Fiche',
                bg: AppColors.amberIconBg,
                fg: AppColors.amberInk,
                icon: Symbols.edit_note_rounded),
          ]),
          if (producer.missing.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final field in producer.missing)
                _Pill(field, bg: AppColors.amberSoft, fg: AppColors.amberInk),
            ]),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.divider),
          ),
          Row(children: [
            Expanded(
              child: Text('Touchez pour compléter la fiche',
                  style: jakarta(12,
                      weight: FontWeight.w700, color: AppColors.inkSoft)),
            ),
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: AppColors.forest,
                  borderRadius: BorderRadius.circular(10)),
              child: const Sym(Symbols.chevron_right_rounded,
                  size: 20, color: AppColors.lime),
            ),
          ]),
        ]),
      );
}

/// Parcours du dossier jusqu'à la décision de la coopérative, en 4 étapes.
class _DossierProgress extends StatelessWidget {
  const _DossierProgress(this.status, {this.large = false});
  final String status;
  final bool large;

  static const _steps = ['Brouillon', 'Soumis', 'En examen', 'Approuvé'];

  @override
  Widget build(BuildContext context) {
    final reached = switch (status) {
      'soumis' || 'complément demandé' => 1,
      'en examen' => 2,
      'approuvé' || 'refusé' => 3,
      _ => 0,
    };
    final refused = status == 'refusé';
    final waiting = status == 'complément demandé';
    Color colorOf(int i) => i > reached
        ? AppColors.divider
        : refused && i == reached
            ? AppColors.red
            : waiting && i == reached
                ? AppColors.orange
                : AppColors.forest;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (var i = 0; i < _steps.length; i++)
          Expanded(
            child: Container(
              height: large ? 8 : 6,
              margin: EdgeInsets.only(right: i < _steps.length - 1 ? 4 : 0),
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99), color: colorOf(i)),
            ),
          ),
      ]),
      const SizedBox(height: 6),
      if (large)
        Row(children: [
          for (var i = 0; i < _steps.length; i++)
            Expanded(
              child: Text(
                  i == 3 && refused
                      ? 'Refusé'
                      : i == 1 && waiting
                          ? 'Complément'
                          : _steps[i],
                  style: jakarta(10.5,
                      weight: i == reached ? FontWeight.w800 : FontWeight.w600,
                      color: i <= reached ? AppColors.ink : AppColors.muted)),
            ),
        ])
      else
        Text(
            refused
                ? 'Refusé par la coopérative'
                : waiting
                    ? 'La coopérative demande un complément'
                    : 'Étape ${reached + 1} sur 4 · ${_steps[reached]}',
            style: jakarta(11.5,
                weight: FontWeight.w700,
                color: refused
                    ? AppColors.redInk
                    : waiting
                        ? AppColors.amberInk
                        : AppColors.inkSoft)),
    ]);
  }
}

const _pieceKinds = {
  'cni': ('Carte d’identité', Symbols.id_card_rounded),
  'photo': ('Photo du producteur', Symbols.account_circle_rounded),
  'terrain': ('Photo du terrain', Symbols.landscape_rounded),
  'justificatif': ('Justificatif', Symbols.description_rounded),
};

/// Détail d'un dossier : identité, pièces jointes, historique, soumission.
class TechDossierDetailPage extends StatefulWidget {
  const TechDossierDetailPage({super.key, required this.id});
  final String id;

  @override
  State<TechDossierDetailPage> createState() => _TechDossierDetailPageState();
}

class _TechDossierDetailPageState extends State<TechDossierDetailPage> {
  Map<String, dynamic>? _d;
  List<Map<String, dynamic>> _pieces = [];

  /// Liens signés des pièces, pour afficher les photos (chaque ouverture est tracée).
  Map<String, String> _links = {};
  String? _error;
  bool _loading = true;
  bool _fromCache = false;
  Worker? _refusals;

  @override
  void initState() {
    super.initState();
    _load();
    if (Get.isRegistered<OutboxService>()) {
      // Modification refusée par la file : la page reprend le dossier du
      // serveur tout de suite (le motif est affiché par l'app).
      _refusals =
          ever<OutboxRefusal?>(Get.find<OutboxService>().queueRefusal, (r) {
        if (mounted && r?.dossierId == widget.id) _load();
      });
    }
  }

  @override
  void dispose() {
    _refusals?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final cacheKey = 'tech_dossier_${widget.id}';
    try {
      if (appOffline) {
        await _restoreDetailCache(cacheKey);
        return;
      }
      _d = await _tech.dossier(widget.id);
      try {
        _pieces = await _tech.dossierPieces(widget.id);
      } on ApiException catch (e) {
        debugPrint('[ERROR][TechDossierDetail.pieces] $e');
        _pieces = [];
      }
      _links = await _loadLinks(
          [for (final e in (_d?['documentIds'] as List? ?? const [])) _s(e)]);
      _fromCache = false;
      unawaited(ReadCache.save(
          cacheKey,
          ReadCache.withoutCni({
            'dossier': _d,
            'pieces': _pieces,
          })));
    } on ApiException catch (e) {
      final ok = await _restoreDetailCache(cacheKey);
      if (!ok) {
        _error = e.isRetryable ? 'offline.neverLoaded'.tr : e.userMessage;
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _restoreDetailCache(String cacheKey) async {
    final cached = ReadCache.withoutCni(await ReadCache.load(cacheKey));
    if (cached is! Map || cached['dossier'] is! Map) {
      _fromCache = false;
      _error = 'offline.neverLoaded'.tr;
      return false;
    }
    unawaited(ReadCache.save(cacheKey, cached));
    _d = Map<String, dynamic>.from(cached['dossier'] as Map);
    _pieces = _mapsOf(cached['pieces']);
    _fromCache = true;
    _error = null;
    return true;
  }

  Map<String, dynamic> get _draft => _d?['draft'] is Map
      ? Map<String, dynamic>.from(_d!['draft'] as Map)
      : <String, dynamic>{};

  String get _status => _s(_d?['status']);

  bool get _cniFromPhone => _fromCache;

  bool get _cniComplete => isCompleteCni(_draft['cni']);

  bool get _cniUnknown => _cniFromPhone || !_cniComplete;

  Future<void> _edit() async {
    final draft = _draft;
    final cniUnknown = _cniUnknown;
    final fields = {
      'firstName': (
        'Prénom',
        TextEditingController(text: _s(draft['firstName']))
      ),
      'lastName': ('Nom', TextEditingController(text: _s(draft['lastName']))),
      'phone': ('Téléphone', TextEditingController(text: _s(draft['phone']))),
      'village': ('Village', TextEditingController(text: _s(draft['village']))),
      'cni': (
        'N° CNI',
        TextEditingController(
            text: cniUnknown || !isCompleteCni(draft['cni'])
                ? ''
                : _s(draft['cni']))
      ),
      'age': ('Âge', TextEditingController(text: _s(draft['age']))),
    };
    var kept = false;
    final saved = await _sheet<bool>(
      title: 'Modifier le dossier',
      sub: 'Possible tant qu\'il n\'est pas examiné.',
      builder: (context, setState) => Column(children: [
        for (final e in fields.entries)
          _Field(
            label: e.value.$1,
            controller: e.value.$2,
            hint: e.key == 'cni' && !_cniComplete
                ? cniFormHint(fromPhone: _cniFromPhone)
                : null,
            keyboard: e.key == 'age'
                ? TextInputType.number
                : e.key == 'phone'
                    ? TextInputType.phone
                    : e.key == 'cni'
                        ? TextInputType.number
                        : null,
          ),
        const SizedBox(height: 6),
        SwipeCta.dark(
          label: 'Glissez pour enregistrer',
          busyLabel: 'Enregistrement…',
          onConfirm: () async {
            final typed = <String, dynamic>{
              for (final e in fields.entries)
                e.key: e.key == 'age'
                    ? int.tryParse(e.value.$2.text.trim())
                    : e.value.$2.text.trim(),
            };
            final next = buildDossierEditDraft(
              draft: draft,
              typed: typed,
              cniUnknown: cniUnknown,
            );
            final w = await _queueWrite(
              mutationId: 'dossier-edit:${widget.id}',
              method: 'PUT',
              path: '/dossiers/${widget.id}',
              body: {
                'draft': next,
                'firstName': _s(draft['firstName']),
                'lastName': _s(draft['lastName']),
              },
            );
            if (w == _Write.failed) return;
            kept = w == _Write.kept;
            if (kept && _d != null) {
              final cached = applyDossierEditLocally(draft, next);
              _d = {..._d!, 'draft': cached};
              await ReadCache.save(
                  'tech_dossier_${widget.id}',
                  ReadCache.withoutCni({
                    'dossier': _d,
                    'pieces': _pieces,
                  }));
            }
            _closeSheet(w, 'Dossier enregistré');
          },
        ),
      ]),
    );
    _disposeLater([for (final e in fields.values) e.$2]);
    if (kept) {
      if (mounted) setState(() {});
      return;
    }
    if (saved == true) await _load();
  }

  Future<void> _addDocument() async {
    final source = await _pick(title: 'Ajouter une pièce', options: const [
      _Option('camera', 'Prendre une photo', sub: 'CNI, attestation…'),
      _Option('gallery', 'Choisir dans la galerie'),
    ]);
    if (source == null) return;
    final kind = await _pick(title: 'Quelle pièce ?', options: const [
      _Option('cni', 'Carte d\'identité (CNI)', sub: 'Recto ou verso'),
      _Option('photo', 'Photo d\'identité'),
      _Option('justificatif', 'Justificatif', sub: 'Attestation, certificat…'),
    ]);
    if (kind == null) return;
    final file = await ImagePicker().pickImage(
      source: source.id == 'camera' ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2200,
      imageQuality: 80,
    );
    if (file == null) return;
    final mutationId = 'tech-doc:${widget.id}:${const Uuid().v4()}';
    final stored = await _queueHttpFile(
      mutationId: mutationId,
      method: 'POST',
      path: '/dossiers/${widget.id}/files',
      filePath: file.path,
      side: kind.id,
      fields: {'kind': kind.id},
    );
    if (stored == null) return;
    if (await _stillQueued(mutationId) || _fromCache) {
      final localId = 'local:$mutationId';
      _pieces = [
        ..._pieces,
        {
          'id': localId,
          'kind': kind.id,
          'name': 'Gardée sur le téléphone',
          'localPath': stored,
        },
      ];
      final ids = [
        for (final e in (_d?['documentIds'] as List? ?? const [])) _s(e),
        localId,
      ];
      if (_d != null) _d = {..._d!, 'documentIds': ids};
      _links = {..._links, localId: stored};
      await ReadCache.save('tech_dossier_${widget.id}', {
        'dossier': _d,
        'pieces': _pieces,
      });
      if (mounted) setState(() {});
      return;
    }
    _toastOk('Pièce jointe');
    await _load();
  }

  Future<void> _removeDocument(String docId, int n) async {
    final ok = await confirmSheet(
      title: 'Retirer la pièce $n ?',
      message: 'Elle ne sera plus jointe à ce dossier.',
      confirmLabel: 'Retirer',
      destructive: true,
      icon: Symbols.delete_rounded,
    );
    if (!ok) return;
    if (docId.startsWith('local:')) {
      final mutationId = docId.substring('local:'.length);
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent(mutationId);
      }
      _dropLocalPiece(docId);
      return;
    }
    final sent = await _queueHttp(
      mutationId: 'tech-doc-del:${widget.id}:$docId',
      method: 'DELETE',
      path: '/dossiers/${widget.id}/documents/$docId',
    );
    if (!sent) return;
    if (appOffline || _fromCache) {
      _dropLocalPiece(docId);
      return;
    }
    await _load();
  }

  void _dropLocalPiece(String docId) {
    _pieces = [
      for (final p in _pieces)
        if (_s(p['id']) != docId) p
    ];
    if (_d != null) {
      _d = {
        ..._d!,
        'documentIds': [
          for (final e in (_d!['documentIds'] as List? ?? const []))
            if (_s(e) != docId) e,
        ],
      };
    }
    _links = {..._links}..remove(docId);
    unawaited(ReadCache.save(
        'tech_dossier_${widget.id}',
        ReadCache.withoutCni({
          'dossier': _d,
          'pieces': _pieces,
        })));
    if (mounted) setState(() {});
  }

  Future<Map<String, String>> _loadLinks(List<String> documentIds) async {
    final links = <String, String>{};
    Future<void> one(String documentId) async {
      if (documentId.startsWith('local:')) {
        final local =
            _pieces.firstWhereOrNull((p) => _s(p['id']) == documentId);
        final path = _s(local?['localPath']);
        if (path.isNotEmpty) links[documentId] = path;
        return;
      }
      try {
        links[documentId] = await _tech.dossierPieceLink(widget.id, documentId);
      } on ApiException catch (e) {
        debugPrint('[ERROR][TechDossierDetail.link] $e');
      }
    }

    await Future.wait([for (final documentId in documentIds) one(documentId)]);
    return links;
  }

  Future<void> _openPiece(String documentId) async {
    try {
      final local = _pieces.firstWhereOrNull((p) => _s(p['id']) == documentId);
      final localPath = _s(local?['localPath']);
      final url = localPath.isNotEmpty
          ? localPath
          : (_links[documentId] ??
              await _tech.dossierPieceLink(widget.id, documentId));
      await Get.dialog(
        GestureDetector(
          onTap: Get.back,
          child: InteractiveViewer(
            child: url.startsWith('http')
                ? Image.network(url,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Center(
                        child: Text('Aperçu indisponible (document non image).',
                            style: jakarta(13, color: Colors.white))))
                : localPathImage(url, fit: BoxFit.contain),
          ),
        ),
        barrierColor: const Color(0xE60A140F),
      );
    } on ApiException catch (e) {
      _toastError(e);
    }
  }

  Future<void> _submit() async {
    final sent = await _queueHttp(
      mutationId: 'dossier-submit:${widget.id}',
      method: 'POST',
      path: '/dossiers/${widget.id}/submit',
      body: {},
    );
    if (!sent) return;
    if (await _stillQueued('dossier-submit:${widget.id}')) return;
    _toastOk('Dossier envoyé à la coopérative');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final docs = [
      for (final e in (_d?['documentIds'] as List? ?? const [])) _s(e)
    ];
    final history = [
      for (final e in (_d?['history'] as List? ?? const []))
        if (e is Map) Map<String, dynamic>.from(e)
    ];
    final editable = _editable(_status);
    final decision = _d?['decision'] is Map ? _d!['decision'] as Map : null;
    return _ToolPage(
      title: _d == null ? 'Dossier' : _dossierName(_d!),
      sub: _d == null
          ? 'Chargement…'
          : 'Créé le ${_date(_d!['createdAt'])}${_s(draft['village']).isEmpty ? '' : ' · ${_s(draft['village'])}'}',
      onRefresh: _load,
      children: [
        if (_fromCache)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('offline.cacheHint'.tr,
                style: jakarta(13, color: AppColors.muted)),
          ),
        if (_loading)
          const _Loading(count: 3)
        else if (_error != null)
          _Message(
            icon: Symbols.cloud_off_rounded,
            title: 'Impossible d\'ouvrir le dossier',
            sub: _error,
            error: true,
            actionLabel: 'Réessayer',
            onAction: _load,
          )
        else ...[
          // État du dossier : où il en est, et ce que la coopérative attend.
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(24)),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Retour à la ligne si le statut est long (« Complément demandé »).
                  Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Text('Avancement',
                            style: jakarta(15, weight: FontWeight.w800)),
                        _Pill.status(_cap(_status)),
                      ]),
                  const SizedBox(height: 12),
                  _DossierProgress(_status, large: true),
                  if (_status == 'complément demandé' ||
                      _status == 'refusé') ...[
                    const SizedBox(height: 12),
                    _Banner(
                      icon: Symbols.feedback_rounded,
                      danger: _status == 'refusé',
                      title: _status == 'refusé'
                          ? 'Dossier refusé'
                          : 'La coopérative demande un complément',
                      text: _s(decision?['reason'] ?? decision?['comment'])
                              .isNotEmpty
                          ? _s(decision?['reason'] ?? decision?['comment'])
                          : (history.isNotEmpty
                              ? _s(history.last['comment'])
                              : ''),
                    ),
                  ],
                  if (_d?['possibleDuplicateOf'] != null) ...[
                    const SizedBox(height: 10),
                    const _Banner(
                      icon: Symbols.content_copy_rounded,
                      title: 'Doublon possible',
                      text:
                          'Une fiche proche existe déjà ; la coopérative tranchera.',
                    ),
                  ],
                ]),
          ),
          _Caption('Identité',
              trailing: editable ? _LinkAction('Modifier', _edit) : null),
          _Card(
            child: Column(children: [
              _kv(
                  Symbols.wc_rounded,
                  'Sexe',
                  switch (_s(draft['sex'])) {
                    'F' => 'Femme',
                    'H' => 'Homme',
                    _ => '—'
                  }),
              _kv(Symbols.cake_rounded, 'Âge',
                  _s(draft['age']).isEmpty ? '—' : '${_s(draft['age'])} ans'),
              _kv(Symbols.call_rounded, 'Téléphone', _s(draft['phone'])),
              _kv(Symbols.location_on_rounded, 'Village', _s(draft['village'])),
              _kv(
                  Symbols.id_card_rounded,
                  'N° CNI',
                  !_cniComplete
                      ? (_cniFromPhone || _s(draft['cni']).isEmpty
                          ? cniFicheMissingLabel(fromPhone: _cniFromPhone)
                          : _cniLabel(draft['cni']))
                      : _cniLabel(draft['cni'])),
              _kv(Symbols.group_add_rounded, 'Membre à créer',
                  draft['createMember'] == true ? 'Oui' : 'Non',
                  last: true),
            ]),
          ),
          _Caption('Photos et pièces · ${docs.length}',
              trailing: editable ? _LinkAction('Ajouter', _addDocument) : null),
          if (docs.isEmpty)
            _Card(
              onTap: editable ? _addDocument : null,
              child: _Row(
                icon: Symbols.add_a_photo_rounded,
                title: 'Aucune photo',
                sub: editable
                    ? 'Touchez pour photographier la CNI, le producteur ou le terrain.'
                    : null,
              ),
            )
          else
            // Une carte par type de pièce : CNI, producteur, terrain, justificatifs.
            for (final kind in [..._pieceKinds.keys, ''])
              Builder(builder: (context) {
                final ofKind = [
                  for (final (i, id) in docs.indexed)
                    if ((_pieceKinds.containsKey(_kindOf(id))
                            ? _kindOf(id)
                            : '') ==
                        kind)
                      (i, id)
                ];
                if (ofKind.isEmpty) return const SizedBox.shrink();
                final (label, icon) = _pieceKinds[kind] ??
                    ('Autres pièces', Symbols.description_rounded);
                return _PieceGroup(
                  label: label,
                  icon: icon,
                  children: [
                    for (final (i, id) in ofKind)
                      _PhotoTile(
                        url: _links[id],
                        name: _s(_pieces.firstWhereOrNull(
                            (p) => _s(p['id']) == id)?['name']),
                        onOpen: () => _openPiece(id),
                        onRemove:
                            editable ? () => _removeDocument(id, i + 1) : null,
                      ),
                  ],
                );
              }),
          if (history.isNotEmpty) ...[
            const _Caption('Historique'),
            _Card(
              child: Column(children: [
                for (final (i, h) in history.reversed.indexed)
                  _TimelineRow(
                    title: _cap(_s(h['action'])),
                    sub: [
                      _date(h['at']),
                      _s(h['by']),
                      _s(h['comment']),
                    ].where((e) => e.isNotEmpty).join(' · '),
                    last: i == history.length - 1,
                  ),
              ]),
            ),
          ],
          if (editable) ...[
            const SizedBox(height: 8),
            SwipeCta.dark(
              label: 'Glissez pour soumettre',
              busyLabel: 'Envoi…',
              icon: Symbols.send_rounded,
              onConfirm: _submit,
            ),
            const SizedBox(height: 8),
            Text(
                'La coopérative examine le dossier ; il n\'est plus modifiable ensuite.',
                textAlign: TextAlign.center,
                style: jakarta(13, color: AppColors.muted)),
          ],
        ],
      ],
    );
  }

  String _kindOf(String documentId) =>
      _s(_pieces.firstWhereOrNull((p) => _s(p['id']) == documentId)?['kind']);

  Widget _kv(IconData icon, String k, String v, {bool last = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        child: Row(children: [
          Sym(icon, size: 18, color: AppColors.forest),
          const SizedBox(width: 10),
          Expanded(
              child: Text(k,
                  style: jakarta(13.5,
                      weight: FontWeight.w600, color: AppColors.muted))),
          Flexible(
            child: Text(v.isEmpty ? '—' : v,
                textAlign: TextAlign.right,
                style: jakarta(14.5,
                    weight: FontWeight.w800, color: AppColors.ink)),
          ),
        ]),
      );
}

/// Une carte par type de pièce, avec ses photos en grille de deux.
class _PieceGroup extends StatelessWidget {
  const _PieceGroup(
      {required this.label, required this.icon, required this.children});
  final String label;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(24)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconTile(icon,
                size: 34, radius: 11, bg: AppColors.sage, iconSize: 18),
            const SizedBox(width: 10),
            Expanded(
                child:
                    Text(label, style: jakarta(14.5, weight: FontWeight.w800))),
            Chip2(
                label: '${children.length}',
                bg: AppColors.sage,
                fg: AppColors.forest,
                size: 11,
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3)),
          ]),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, box) {
            final width = (box.maxWidth - 8) / 2;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (final child in children)
                SizedBox(width: width, height: width * .75, child: child),
            ]);
          }),
        ]),
      );
}

/// Photo d'une pièce ; un toucher l'ouvre en grand, la corbeille la retire.
class _PhotoTile extends StatelessWidget {
  const _PhotoTile(
      {required this.url,
      required this.name,
      required this.onOpen,
      this.onRemove});
  final String? url;
  final String name;
  final VoidCallback onOpen;
  final VoidCallback? onRemove;

  Widget _fallback() =>
      Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Sym(Symbols.description_rounded,
            size: 26, color: AppColors.forest),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(name.isEmpty ? 'Document' : name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: jakarta(11, color: AppColors.inkSoft)),
        ),
      ]);

  @override
  Widget build(BuildContext context) => Pressable(
        scale: .97,
        onTap: onOpen,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
              color: AppColors.sage, borderRadius: BorderRadius.circular(16)),
          child: Stack(fit: StackFit.expand, children: [
            if (url == null)
              _fallback()
            else if (!url!.startsWith('http'))
              localPathImage(url!, fit: BoxFit.cover)
            else
              Image.network(url!,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, progress) => progress == null
                      ? child
                      : const Center(
                          child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2.5, color: AppColors.forest))),
                  errorBuilder: (_, __, ___) => _fallback()),
            if (onRemove != null)
              Positioned(
                right: 6,
                top: 6,
                child: Pressable(
                  onTap: onRemove!,
                  child: Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                        color: Colors.white, shape: BoxShape.circle),
                    child: const Sym(Symbols.delete_rounded,
                        size: 17, color: AppColors.redInk),
                  ),
                ),
              ),
          ]),
        ),
      );
}

/// Lien d'action d'une section (« Modifier », « Ajouter »).
class _LinkAction extends StatelessWidget {
  const _LinkAction(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
              color: AppColors.sage, borderRadius: BorderRadius.circular(99)),
          child: Text(label,
              style: jakarta(13,
                  weight: FontWeight.w800, color: AppColors.forest)),
        ),
      );
}

/// Bandeau d'information dans l'état du dossier (orange, ou rouge si refusé).
class _Banner extends StatelessWidget {
  const _Banner(
      {required this.icon,
      required this.title,
      required this.text,
      this.danger = false});
  final IconData icon;
  final String title;
  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final ink = danger ? AppColors.redInk : AppColors.amberInk;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: danger ? AppColors.redSoft : AppColors.amberIconBg,
          borderRadius: BorderRadius.circular(18)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Sym(icon, size: 20, color: ink),
        const SizedBox(width: 10),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: jakarta(13.5, weight: FontWeight.w800, color: ink)),
            if (text.isNotEmpty)
              Text(text, style: jakarta(12.5, color: ink, height: 1.35)),
          ]),
        ),
      ]),
    );
  }
}

/// Ligne d'historique avec pastille et trait vertical.
class _TimelineRow extends StatelessWidget {
  const _TimelineRow(
      {required this.title, required this.sub, this.last = false});
  final String title;
  final String sub;
  final bool last;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Column(children: [
            Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.only(top: 4),
              decoration: const BoxDecoration(
                  color: AppColors.forest, shape: BoxShape.circle),
            ),
            if (!last)
              Expanded(
                child: Container(width: 2, color: AppColors.sand),
              ),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: jakarta(15,
                          weight: FontWeight.w800, color: AppColors.ink)),
                  if (sub.isNotEmpty)
                    Text(sub,
                        style:
                            jakarta(13, color: AppColors.muted, height: 1.35)),
                ],
              ),
            ),
          ),
        ]),
      );
}
