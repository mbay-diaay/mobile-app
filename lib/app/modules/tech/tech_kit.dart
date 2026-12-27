part of 'tech_field_pages.dart';

// ───────────────────────────── Kit visuel commun aux outils technicien

TechnicianApiService get _tech => Get.isRegistered<TechnicianApiService>()
    ? Get.find<TechnicianApiService>()
    : Get.put(TechnicianApiService(), permanent: true);

/// Coopérative du technicien connecté (profil `/me`), sinon vide.
String _myScoopId() =>
    Get.find<SessionService>().profile.value?.scoopId?.trim() ?? '';

String _today() => DateTime.now().toIso8601String().substring(0, 10);

String _s(dynamic v) => v == null ? '' : v.toString().trim();

/// Affiche le n° masqué : le cache et l'écran ne gardent pas le numéro entier.
String _cniLabel(dynamic v) {
  final digits = _s(v).replaceAll(RegExp(r'\D'), '');
  if (digits.length >= 13) return '•••• ${digits.substring(digits.length - 4)}';
  return _s(v).isEmpty ? '—' : _s(v);
}

num _n(dynamic v) => v is num ? v : num.tryParse(_s(v)) ?? 0;

const _months = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.'
];

/// « 8 déc. 2026 » depuis une date ISO.
String _date(dynamic iso) {
  final d = DateTime.tryParse(_s(iso));
  if (d == null) return _s(iso);
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// « 125 000 » (espaces fines).
String _int(num v) {
  final s = v.round().abs().toString();
  final b = StringBuffer(v < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return b.toString();
}

String _fcfa(num v) => '${_int(v)} FCFA';

String _ha(num v) =>
    '${v == v.roundToDouble() ? v.toInt() : v.toStringAsFixed(2).replaceAll('.', ',')} ha';

void _toastError(ApiException e) =>
    showToast(e.userMessage, icon: Symbols.error_rounded);

void _toastOk(String m) => showToast(m, icon: Symbols.check_circle_rounded);

/// Issue d'une écriture : refusée, reçue par le serveur, ou gardée sur le téléphone.
enum _Write { failed, sent, kept }

/// Écriture hub : file d'abord, puis tentative réseau.
Future<bool> _queueHttp({
  required String mutationId,
  required String method,
  required String path,
  Map<String, dynamic>? body,
}) async {
  final w = await _queueWrite(
      mutationId: mutationId, method: method, path: path, body: body);
  if (w == _Write.kept) {
    showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
  }
  return w != _Write.failed;
}

/// Comme [_queueHttp], sans message « gardé sur le téléphone » : l'appelant
/// ferme d'abord sa feuille (voir [_closeSheet]).
Future<_Write> _queueWrite({
  required String mutationId,
  required String method,
  required String path,
  Map<String, dynamic>? body,
}) async {
  Future<void> send(Map<String, dynamic>? toSend) async {
    if (isDossierDraftPut(method, path)) {
      final id = dossierIdFromPutPath(path)!;
      await putDossierDraft(
          Get.find<ApiClient>(), id, draftFromPutBody(toSend));
    } else {
      await Get.find<ApiClient>().request(method, path, body: toSend);
    }
  }

  final queued = Get.isRegistered<OutboxService>();
  if (queued) {
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: mutationId,
      entity: 'http',
      operation: method.toLowerCase(),
      payload: {
        'method': method,
        'path': path,
        if (body != null) 'body': body,
      },
    );
  }
  if (appOffline) return _Write.kept;
  try {
    // Après un envoi de la file en cours, avec toutes les saisies en attente.
    if (queued) {
      await Get.find<OutboxService>().sendOpen(mutationId, (open) async {
        await send(open['body'] is Map
            ? Map<String, dynamic>.from(open['body'] as Map)
            : null);
      });
    } else {
      await send(body);
    }
    return _Write.sent;
  } on ApiException catch (e) {
    if (e.isRetryable) return _Write.kept;
    _toastError(e);
    return _Write.failed;
  }
}

/// Création (prix, opération, campagne, plan) : file d'abord, puis envoi par
/// la file. Avant un renvoi, la file relit la liste du serveur : une réponse
/// perdue ne crée pas de doublon. Renvoie aussi la réponse du serveur.
Future<(_Write, Map<String, dynamic>?)> _queueCreate({
  required String mutationId,
  required String path,
  required Map<String, dynamic> body,
}) async {
  if (!Get.isRegistered<OutboxService>()) {
    try {
      final r = await Get.find<ApiClient>().post(path, body: body);
      return (_Write.sent, r is Map ? Map<String, dynamic>.from(r) : null);
    } on ApiException catch (e) {
      if (e.isRetryable) return (_Write.kept, null);
      _toastError(e);
      return (_Write.failed, null);
    }
  }
  final outbox = Get.find<OutboxService>();
  await outbox.enqueueGeneric(
    clientMutationId: mutationId,
    entity: 'http',
    operation: 'post',
    payload: {'method': 'POST', 'path': path, 'body': body},
  );
  if (appOffline) return (_Write.kept, null);
  try {
    return (_Write.sent, await outbox.dispatchNow(mutationId));
  } on ApiException catch (e) {
    if (e.isRetryable) return (_Write.kept, null);
    _toastError(e);
    return (_Write.failed, null);
  } on StateError {
    // Liste du serveur pas encore lisible : la file réessaie.
    return (_Write.kept, null);
  }
}

/// Ferme la feuille puis affiche le message (`Get.back` fermerait le bandeau
/// déjà ouvert à la place de la feuille).
void _closeSheet(_Write w, String sentMessage, {dynamic result = true}) {
  final kept = w == _Write.kept;
  closeThenToast(kept ? 'offline.kept'.tr : sentMessage,
      icon: kept ? Symbols.cloud_off_rounded : Symbols.check_circle_rounded,
      result: result);
}

/// Photo ou pièce : copie locale, file, puis envoi. Renvoie le chemin gardé.
Future<String?> _queueHttpFile({
  required String mutationId,
  required String method,
  required String path,
  required String filePath,
  String side = 'piece',
  Map<String, String>? fields,
}) async {
  var stored = filePath;
  if (Get.isRegistered<OutboxService>()) {
    stored =
        await Get.find<OutboxService>().persistCniPhoto(filePath, side: side);
    await Get.find<OutboxService>().enqueueOrReplace(
      clientMutationId: mutationId,
      entity: 'http',
      operation: method.toLowerCase(),
      payload: {
        'method': method,
        'path': path,
        'filePath': stored,
        if (fields != null) 'fields': fields,
      },
    );
  }
  if (appOffline) {
    showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
    return stored;
  }
  try {
    if (Get.isRegistered<OutboxService>()) {
      // Par la file : un refus retire la pièce de la file (motif affiché).
      await Get.find<OutboxService>().dispatchNow(mutationId);
    } else {
      final api = Get.find<ApiClient>();
      if (method == 'PUT') {
        await api.putFile(path, stored);
      } else {
        await api.postFile(path, stored, fields: fields ?? const {});
      }
    }
    return stored;
  } on ApiException catch (e) {
    if (e.isRetryable) {
      showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
      return stored;
    }
    _toastError(e);
    return null;
  } on StateError {
    showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
    return stored;
  }
}

/// Vrai si l'envoi est encore dans la file (hors ligne, ou réseau coupé).
Future<bool> _stillQueued(String mutationId) async {
  if (!Get.isRegistered<AppDatabase>()) return appOffline;
  final row = await Get.find<AppDatabase>().outboxByMutationId(mutationId);
  return row != null && row.status != 'sent';
}

List<Map<String, dynamic>> _mapsOf(dynamic raw) => [
      if (raw is List)
        for (final e in raw)
          if (e is Map) Map<String, dynamic>.from(e)
    ];

/// Libère des contrôleurs après la fermeture animée d'une feuille.
void _disposeLater(List<TextEditingController> cs) {
  Future.delayed(const Duration(milliseconds: 600), () {
    for (final c in cs) {
      c.dispose();
    }
  });
}

/// Page d'outil : en-tête forêt (retour, titre, sous-titre, chiffres) puis
/// liste qui se rafraîchit en tirant.
class _ToolPage extends StatelessWidget {
  const _ToolPage({
    required this.title,
    required this.sub,
    required this.onRefresh,
    required this.children,
    this.stats = const [],
  });

  final String title;
  final String sub;
  final Future<void> Function() onRefresh;
  final List<Widget> children;
  final List<_HeadStat> stats;

  @override
  Widget build(BuildContext context) => StatusBarStyle(
        dark: true,
        child: Scaffold(
          backgroundColor: AppColors.cream,
          body: Column(children: [
            DarkHeader(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const _BackButton(),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: display(24, color: Colors.white, height: 1.1)),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(sub,
                        style: jakarta(14,
                            weight: FontWeight.w500,
                            color: AppColors.white(.75),
                            height: 1.4)),
                  ),
                  if (stats.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < stats.length; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            Expanded(
                              child: FadeSlideIn(
                                offset: Offset.zero,
                                delay: Motion.stagger(i, base: 120, step: 70),
                                child: stats[i],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.forest,
                onRefresh: onRefresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics()),
                  padding: EdgeInsets.fromLTRB(
                      16, 18, 16, 32 + MediaQuery.paddingOf(context).bottom),
                  children: children,
                ),
              ),
            ),
          ]),
        ),
      );
}

class _BackButton extends StatelessWidget {
  const _BackButton();

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Retour',
        excludeSemantics: true,
        child: Pressable(
          onTap: Get.back,
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
                color: AppColors.white(.12), shape: BoxShape.circle),
            child: const Sym(Symbols.arrow_back_rounded,
                size: 22, color: Colors.white),
          ),
        ),
      );
}

/// Gros chiffre de l'en-tête.
class _HeadStat extends StatelessWidget {
  const _HeadStat(this.value, this.label, {this.accent = false});

  final num? value;
  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        decoration: BoxDecoration(
          color: accent ? AppColors.lime : AppColors.white(.1),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            value == null
                ? Text('—',
                    style: display(26,
                        color: accent ? AppColors.forest : Colors.white))
                : CountUp(
                    value: value!.toDouble(),
                    style: display(26,
                        color: accent ? AppColors.forest : Colors.white)),
            const SizedBox(height: 2),
            Text(label,
                style: jakarta(12.5,
                    weight: FontWeight.w600,
                    color: accent ? AppColors.forest : AppColors.white(.7))),
          ],
        ),
      );
}

/// Petit titre de section.
class _Caption extends StatelessWidget {
  const _Caption(this.text, {this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
        child: Row(children: [
          Expanded(
            child: Text(text.toUpperCase(),
                style: mono(11.5,
                    weight: FontWeight.w700, color: AppColors.muted)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Carte blanche très arrondie, touchable si [onTap].
class _Card extends StatelessWidget {
  const _Card({
    required this.child,
    this.onTap,
  });

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(22)),
      child: child,
    );
    return onTap == null ? box : Pressable(onTap: onTap, child: box);
  }
}

/// Pastille d'état colorée.
class _Pill extends StatelessWidget {
  const _Pill(this.text, {required this.bg, required this.fg, this.icon});

  final String text;
  final Color bg;
  final Color fg;
  final IconData? icon;

  /// Couleurs selon un statut métier (dossier, plan, campagne, opération…).
  factory _Pill.status(String status) {
    final s = status.toLowerCase();
    if (s.contains('retard') || s.contains('refus') || s.contains('annul')) {
      return _Pill(status, bg: AppColors.redSoft, fg: AppColors.redInk);
    }
    if (s.contains('valid') ||
        s.contains('approuv') ||
        s.contains('en cours') ||
        s.contains('à jour')) {
      return _Pill(status, bg: AppColors.sage, fg: AppColors.forest);
    }
    if (s.contains('soumis') || s.contains('examen') || s.contains('venir')) {
      return _Pill(status, bg: AppColors.blueBg, fg: AppColors.blueInk);
    }
    if (s.contains('complément') || s.contains('à faire')) {
      return _Pill(status, bg: AppColors.amberIconBg, fg: AppColors.amberInk);
    }
    return _Pill(status.isEmpty ? '—' : status,
        bg: AppColors.sand, fg: AppColors.inkSoft);
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Sym(icon!, size: 14, color: fg),
            const SizedBox(width: 4),
          ],
          Text(text, style: jakarta(12, weight: FontWeight.w800, color: fg)),
        ]),
      );
}

/// Ligne « icône · titre · sous-titre · côté droit ».
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.sub,
    this.trailing,
    this.iconBg = AppColors.sage,
    this.iconFg = AppColors.forest,
  });

  final IconData icon;
  final String title;
  final String? sub;
  final Widget? trailing;
  final Color iconBg;
  final Color iconFg;

  @override
  Widget build(BuildContext context) => Row(children: [
        IconTile(icon,
            size: 46, radius: 15, bg: iconBg, fg: iconFg, iconSize: 23),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(16,
                      weight: FontWeight.w800, color: AppColors.ink)),
              if (sub != null && sub!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(sub!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: jakarta(13, color: AppColors.muted, height: 1.35)),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ]);
}

/// Chargement : cartes fantômes qui respirent.
class _Loading extends StatelessWidget {
  const _Loading({this.count = 4});
  final int count;

  @override
  Widget build(BuildContext context) => Breathing(
        child: Column(children: [
          for (var i = 0; i < count; i++)
            Container(
              height: 78,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: AppColors.white(.7),
                borderRadius: BorderRadius.circular(22),
              ),
            ),
        ]),
      );
}

/// Vide ou erreur : grande icône, texte, action facultative.
class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    this.sub,
    this.actionLabel,
    this.onAction,
    this.error = false,
  });

  final IconData icon;
  final String title;
  final String? sub;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool error;

  @override
  Widget build(BuildContext context) => FadeSlideIn(
        offset: Offset.zero,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
          decoration: BoxDecoration(
            color: error ? AppColors.redSoft : Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(children: [
            IconTile(icon,
                size: 60,
                radius: 20,
                bg: error ? AppColors.white(.7) : AppColors.sage,
                fg: error ? AppColors.redInk : AppColors.forest,
                iconSize: 30),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: jakarta(17,
                    weight: FontWeight.w800,
                    color: error ? AppColors.redInk : AppColors.ink)),
            if (sub != null) ...[
              const SizedBox(height: 6),
              Text(sub!,
                  textAlign: TextAlign.center,
                  style: jakarta(14,
                      color: error ? AppColors.redDark : AppColors.muted,
                      height: 1.45)),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              Pressable(
                onTap: onAction,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                  decoration: BoxDecoration(
                    color: error ? AppColors.redInk : AppColors.forest,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(actionLabel!,
                      style: jakarta(14,
                          weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// Sélecteur à onglets en pastilles (défile si besoin).
class _Tabs extends StatelessWidget {
  const _Tabs({
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => FilterChips(
        items: [
          for (final label in labels)
            switch (RegExp(r'^(.*) · (\d+)$').firstMatch(label)) {
              final match? => (match[1]!, int.parse(match[2]!)),
              null => (label, null),
            }
        ],
        index: index,
        onChanged: onChanged,
      );
}

/// Feuille du bas pour les formulaires (titre, contenu défilant, clavier).
Future<T?> _sheet<T>({
  required String title,
  String? sub,
  required Widget Function(BuildContext context, StateSetter setState) builder,
}) {
  return Get.bottomSheet<T>(
    StatefulBuilder(
      builder: (context, setState) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Container(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .9),
          decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                18, 10, 18, 18 + MediaQuery.paddingOf(context).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 5,
                    decoration: BoxDecoration(
                        color: AppColors.handle,
                        borderRadius: BorderRadius.circular(9)),
                  ),
                ),
                const SizedBox(height: 16),
                Text(title, style: display(24, color: AppColors.ink)),
                if (sub != null) ...[
                  const SizedBox(height: 4),
                  Text(sub,
                      style: jakarta(14, color: AppColors.muted, height: 1.4)),
                ],
                const SizedBox(height: 16),
                builder(context, setState),
              ],
            ),
          ),
        ),
      ),
    ),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
  );
}

/// Champ de formulaire : libellé au-dessus, case blanche arrondie.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.hint,
    this.keyboard,
    this.suffix,
    this.maxLines = 1,
    this.big = false,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboard;
  final String? suffix;
  final int maxLines;
  final bool big;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(label,
                  style: jakarta(13,
                      weight: FontWeight.w700, color: AppColors.muted)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(18)),
              child: TextField(
                controller: controller,
                keyboardType: keyboard,
                maxLines: maxLines,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: keyboard == TextInputType.number
                    ? [FilteringTextInputFormatter.digitsOnly]
                    : null,
                style: big
                    ? display(28, color: AppColors.ink)
                    : jakarta(16,
                        weight: FontWeight.w700, color: AppColors.ink),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintText: hint,
                  hintStyle: big
                      ? display(28, color: AppColors.faint)
                      : jakarta(16,
                          weight: FontWeight.w600, color: AppColors.faint),
                  suffixText: suffix,
                  suffixStyle: jakarta(14,
                      weight: FontWeight.w800, color: AppColors.muted),
                ),
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      );
}

/// Choix parmi des pastilles (une seule valeur).
class _Choices extends StatelessWidget {
  const _Choices({
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<String> options;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(label,
                  style: jakarta(13,
                      weight: FontWeight.w700, color: AppColors.muted)),
            ),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in options)
                Pressable(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onChanged(o);
                  },
                  child: AnimatedContainer(
                    duration: Motion.fast,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: value == o ? AppColors.forest : Colors.white,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(o,
                        style: jakarta(14,
                            weight: FontWeight.w700,
                            color: value == o ? Colors.white : AppColors.ink)),
                  ),
                ),
            ]),
          ],
        ),
      );
}

/// Bouton « choisir… » qui ouvre une liste (affiche la valeur choisie).
class _PickButton extends StatelessWidget {
  const _PickButton({
    required this.label,
    required this.value,
    required this.placeholder,
    required this.onTap,
    this.icon = Symbols.expand_more_rounded,
  });

  final String label;
  final String? value;
  final String placeholder;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(label,
                  style: jakarta(13,
                      weight: FontWeight.w700, color: AppColors.muted)),
            ),
            Pressable(
              onTap: onTap,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18)),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      value == null || value!.isEmpty ? placeholder : value!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(16,
                          weight: FontWeight.w700,
                          color: value == null || value!.isEmpty
                              ? AppColors.faint
                              : AppColors.ink),
                    ),
                  ),
                  Sym(icon, size: 22, color: AppColors.muted),
                ]),
              ),
            ),
          ],
        ),
      );
}

/// Date : bouton qui ouvre le calendrier (pas de date future).
class _DateButton extends StatelessWidget {
  const _DateButton({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => _PickButton(
        label: label,
        value: _date(value),
        placeholder: 'Choisir une date',
        icon: Symbols.calendar_month_rounded,
        onTap: () async {
          final now = DateTime.now();
          final d = await showDatePicker(
            context: context,
            initialDate: DateTime.tryParse(value) ?? now,
            firstDate: DateTime(now.year - 2),
            lastDate: now,
          );
          if (d != null) onChanged(d.toIso8601String().substring(0, 10));
        },
      );
}

/// Élément d'une liste de choix avec recherche.
class _Option {
  const _Option(this.id, this.label, {this.sub, this.data});
  final String id;
  final String label;
  final String? sub;
  final Object? data;
}

/// Liste de choix avec recherche, en feuille du bas.
Future<_Option?> _pick({
  required String title,
  required List<_Option> options,
  String empty = 'Rien à choisir pour le moment.',
}) {
  final q = TextEditingController();
  return _sheet<_Option>(
    title: title,
    builder: (context, setState) {
      final t = q.text.trim().toLowerCase();
      final list = t.isEmpty
          ? options
          : options
              .where(
                  (o) => '${o.label} ${o.sub ?? ''}'.toLowerCase().contains(t))
              .toList();
      return Column(children: [
        if (options.length > 6)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: TextField(
              controller: q,
              style: jakarta(16, weight: FontWeight.w600),
              decoration: InputDecoration(
                border: InputBorder.none,
                icon: const Sym(Symbols.search_rounded,
                    size: 22, color: AppColors.muted),
                hintText: 'Rechercher',
                hintStyle: jakarta(16, color: AppColors.faint),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(empty,
                textAlign: TextAlign.center,
                style: jakarta(14, color: AppColors.muted)),
          ),
        for (final o in list.take(80))
          Pressable(
            onTap: () => Get.back(result: o),
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(18)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(o.label,
                      style: jakarta(16,
                          weight: FontWeight.w800, color: AppColors.ink)),
                  if (o.sub != null && o.sub!.isNotEmpty)
                    Text(o.sub!, style: jakarta(13, color: AppColors.muted)),
                ],
              ),
            ),
          ),
      ]);
    },
  ).whenComplete(() => _disposeLater([q]));
}

/// Motif obligatoire (annulations) ; null si abandon.
Future<String?> _askReason({
  required String title,
  required String confirm,
}) {
  final c = TextEditingController();
  return _sheet<String>(
    title: title,
    sub: 'Le motif est obligatoire et reste dans l\'historique.',
    builder: (context, setState) {
      final ok = c.text.trim().length >= 3;
      return Column(children: [
        _Field(
          label: 'Motif',
          controller: c,
          hint: 'Ex. erreur de saisie',
          maxLines: 3,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 6),
        SwipeCta(
          label: confirm,
          bg: AppColors.red,
          fg: Colors.white,
          iconBg: Colors.white,
          iconFg: AppColors.red,
          icon: Symbols.block_rounded,
          onConfirm: ok ? () => Get.back(result: c.text.trim()) : null,
        ),
      ]);
    },
  ).whenComplete(() => _disposeLater([c]));
}
