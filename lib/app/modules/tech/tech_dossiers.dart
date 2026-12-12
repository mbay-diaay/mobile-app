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

  /// Producteurs dont le dossier n'est pas rempli (null : pas encore compté).
  int? _records;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _countRecords() async {
    try {
      final count = await Get.find<ProducerRepository>().incompleteCount();
      if (mounted) setState(() => _records = count);
    } on ApiException catch (e) {
      debugPrint('[ERROR][TechDossiers.countRecords] $e');
    }
  }

  Future<void> _load() async {
    setState(() => _error = null);
    unawaited(_countRecords());
    try {
      _items = await _tech.dossiers(limit: 100);
    } on ApiException catch (e) {
      _error = e.userMessage;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _count(bool Function(String) test) =>
      _items.where((d) => test(_s(d['status']))).length;

  Future<void> _openDetail(Map<String, dynamic> d) async {
    await Get.to(() => TechDossierDetailPage(id: _s(d['id'])),
        transition: Transition.rightToLeft);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _filter == null
        ? _items
        : _items.where((d) => _s(d['status']) == _filter).toList();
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
        _Tabs(
          labels: [
            'Tous · ${_items.length}',
            for (final st in _dossierStatuses)
              if (_count((s) => s == st) > 0)
                '${_cap(st)} · ${_count((s) => s == st)}',
          ],
          index: _filter == null
              ? 0
              : 1 +
                  _dossierStatuses
                      .where((st) => _count((s) => s == st) > 0)
                      .toList()
                      .indexOf(_filter!),
          onChanged: (i) => setState(() => _filter = i == 0
              ? null
              : _dossierStatuses
                  .where((st) => _count((s) => s == st) > 0)
                  .toList()[i - 1]),
        ),
        const SizedBox(height: 14),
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
        else if (shown.isEmpty)
          const _Message(
            icon: Symbols.folder_open_rounded,
            title: 'Aucun dossier',
            sub: 'Les dossiers de vos recensements apparaîtront ici.',
          )
        else
          for (final (i, d) in shown.indexed)
            FadeSlideIn(
              delay: Motion.stagger(i.clamp(0, 8), base: 60, step: 40),
              child: Pressable(
                scale: .97,
                onTap: () => _openDetail(d),
                child: _DossierCard(d),
              ),
            ),
      ],
    );
  }
}

/// Carte d'un dossier : la personne, l'étape où il en est, et ce qu'il faut savoir.
class _DossierCard extends StatelessWidget {
  const _DossierCard(this.dossier);
  final Map<String, dynamic> dossier;

  static const _steps = ['Brouillon', 'Soumis', 'En examen', 'Approuvé'];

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
    final reached = switch (status) {
      'soumis' || 'complément demandé' => 1,
      'en examen' => 2,
      'approuvé' || 'refusé' => 3,
      _ => 0,
    };
    final refused = status == 'refusé';
    final waiting = status == 'complément demandé';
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
        // Parcours du dossier jusqu'à la décision de la coopérative.
        Row(children: [
          for (var i = 0; i < _steps.length; i++)
            Expanded(
              child: Container(
                height: 6,
                margin: EdgeInsets.only(right: i < _steps.length - 1 ? 4 : 0),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  color: i > reached
                      ? AppColors.divider
                      : refused && i == reached
                          ? AppColors.red
                          : waiting && i == reached
                              ? AppColors.orange
                              : AppColors.forest,
                ),
              ),
            ),
        ]),
        const SizedBox(height: 6),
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

/// Détail d'un dossier : identité, pièces jointes, historique, soumission.
class TechDossierDetailPage extends StatefulWidget {
  const TechDossierDetailPage({super.key, required this.id});
  final String id;

  @override
  State<TechDossierDetailPage> createState() => _TechDossierDetailPageState();
}

class _TechDossierDetailPageState extends State<TechDossierDetailPage> {
  Map<String, dynamic>? _d;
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
      _d = await _tech.dossier(widget.id);
    } on ApiException catch (e) {
      _error = e.userMessage;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> get _draft => _d?['draft'] is Map
      ? Map<String, dynamic>.from(_d!['draft'] as Map)
      : <String, dynamic>{};

  String get _status => _s(_d?['status']);

  Future<void> _edit() async {
    final draft = _draft;
    final fields = {
      'firstName': (
        'Prénom',
        TextEditingController(text: _s(draft['firstName']))
      ),
      'lastName': ('Nom', TextEditingController(text: _s(draft['lastName']))),
      'phone': ('Téléphone', TextEditingController(text: _s(draft['phone']))),
      'village': ('Village', TextEditingController(text: _s(draft['village']))),
      'cni': ('N° CNI', TextEditingController(text: _s(draft['cni']))),
      'age': ('Âge', TextEditingController(text: _s(draft['age']))),
    };
    final saved = await _sheet<bool>(
      title: 'Modifier le dossier',
      sub: 'Possible tant qu\'il n\'est pas examiné.',
      builder: (context, setState) => Column(children: [
        for (final e in fields.entries)
          _Field(
            label: e.value.$1,
            controller: e.value.$2,
            keyboard: e.key == 'age'
                ? TextInputType.number
                : e.key == 'phone'
                    ? TextInputType.phone
                    : null,
          ),
        const SizedBox(height: 6),
        SwipeCta.dark(
          label: 'Glissez pour enregistrer',
          busyLabel: 'Enregistrement…',
          onConfirm: () async {
            try {
              await _tech.updateDossier(widget.id, {
                ...draft,
                for (final e in fields.entries)
                  e.key: e.key == 'age'
                      ? int.tryParse(e.value.$2.text.trim())
                      : e.value.$2.text.trim(),
              });
              Get.back(result: true);
            } on ApiException catch (e) {
              _toastError(e);
            }
          },
        ),
      ]),
    );
    _disposeLater([for (final e in fields.values) e.$2]);
    if (saved == true) {
      _toastOk('Dossier enregistré');
      await _load();
    }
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
    try {
      await _tech.uploadDossierDocument(widget.id, file.path, kind: kind.id);
      _toastOk('Pièce jointe');
      await _load();
    } on ApiException catch (e) {
      _toastError(e);
    }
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
    try {
      await _tech.deleteDossierDocument(widget.id, docId);
      await _load();
    } on ApiException catch (e) {
      _toastError(e);
    }
  }

  Future<void> _submit() async {
    try {
      final sent = await _tech.submitDossier(widget.id);
      _toastOk(sent['status'] == 'approuvé'
          ? 'Fiche validée : le producteur est enregistré'
          : 'Dossier envoyé à la coopérative');
      await _load();
    } on ApiException catch (e) {
      _toastError(e);
    }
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
      headerExtra: _d == null ? null : _Pill.status(_status),
      children: [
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
          if (_status == 'complément demandé' || _status == 'refusé')
            _Card(
              color: _status == 'refusé'
                  ? AppColors.redSoft
                  : AppColors.amberIconBg,
              child: _Row(
                icon: Symbols.feedback_rounded,
                iconBg: Colors.white,
                iconFg: _status == 'refusé'
                    ? AppColors.redInk
                    : AppColors.amberIcon,
                title: _status == 'refusé'
                    ? 'Dossier refusé'
                    : 'La coopérative demande un complément',
                sub: _s(decision?['reason'] ?? decision?['comment']).isNotEmpty
                    ? _s(decision?['reason'] ?? decision?['comment'])
                    : (history.isNotEmpty ? _s(history.last['comment']) : null),
              ),
            ),
          if (_d?['possibleDuplicateOf'] != null)
            const _Card(
              color: AppColors.amberIconBg,
              child: _Row(
                icon: Symbols.content_copy_rounded,
                iconBg: Colors.white,
                iconFg: AppColors.amberIcon,
                title: 'Doublon possible',
                sub: 'Une fiche proche existe déjà ; la coopérative tranchera.',
              ),
            ),
          _Caption('Identité',
              trailing: editable
                  ? Pressable(
                      onTap: _edit,
                      child: Text('Modifier',
                          style: jakarta(14,
                              weight: FontWeight.w800,
                              color: AppColors.forest)),
                    )
                  : null),
          _Card(
            child: Column(children: [
              _kv(
                  'Sexe',
                  switch (_s(draft['sex'])) {
                    'F' => 'Femme',
                    'H' => 'Homme',
                    _ => '—'
                  }),
              _kv('Âge',
                  _s(draft['age']).isEmpty ? '—' : '${_s(draft['age'])} ans'),
              _kv('Téléphone', _s(draft['phone'])),
              _kv('Village', _s(draft['village'])),
              _kv('N° CNI', _s(draft['cni'])),
              _kv('Membre à créer',
                  draft['createMember'] == true ? 'Oui' : 'Non',
                  last: true),
            ]),
          ),
          _Caption('Pièces jointes · ${docs.length}',
              trailing: editable
                  ? Pressable(
                      onTap: _addDocument,
                      child: Text('Ajouter',
                          style: jakarta(14,
                              weight: FontWeight.w800,
                              color: AppColors.forest)),
                    )
                  : null),
          if (docs.isEmpty)
            _Card(
              onTap: editable ? _addDocument : null,
              child: _Row(
                icon: Symbols.attach_file_rounded,
                title: 'Aucune pièce',
                sub: editable
                    ? 'Touchez pour photographier la CNI ou une attestation.'
                    : null,
              ),
            )
          else
            for (final (i, id) in docs.indexed)
              _Card(
                child: _Row(
                  icon: Symbols.description_rounded,
                  title: 'Pièce ${i + 1}',
                  trailing: editable
                      ? Pressable(
                          onTap: () => _removeDocument(id, i + 1),
                          child: const Sym(Symbols.delete_rounded,
                              size: 22, color: AppColors.redInk),
                        )
                      : null,
                ),
              ),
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

  Widget _kv(String k, String v, {bool last = false}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        child: Row(children: [
          Expanded(
              child: Text(k,
                  style: jakarta(14,
                      weight: FontWeight.w600, color: AppColors.muted))),
          Flexible(
            child: Text(v.isEmpty ? '—' : v,
                textAlign: TextAlign.right,
                style:
                    jakarta(15, weight: FontWeight.w800, color: AppColors.ink)),
          ),
        ]),
      );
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
