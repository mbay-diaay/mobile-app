import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../services/api_client.dart';
import '../../services/offline.dart';
import '../../services/outbox_service.dart';
import '../../services/producer_me_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart' show Sym;
import '../../widgets/auth_form.dart' show AuthHint;
import '../../widgets/auth_soft.dart';
import '../../widgets/layout.dart';
import '../producer_space/fiche_complete.dart';
import '../producer_space/space_data.dart' show ficheFieldLabel;

/// « Ma fiche producteur » (`GET /me/producer`) : lecture, alerte si elle est
/// incomplète (`missing` → « Compléter ma fiche »), demande de correction
/// (`POST /me/corrections`, appliquée si la coopérative l'approuve) et suivi
/// des demandes (`GET /me/corrections`).
class MyFicheView extends StatefulWidget {
  const MyFicheView({super.key});

  @override
  State<MyFicheView> createState() => _MyFicheViewState();
}

class _MyFicheViewState extends State<MyFicheView> {
  /// Champs que l'API sait corriger (`CORRECTION_FIELDS`). Le village se
  /// complète directement (« Compléter ma fiche »).
  static const _fields = [
    'Prénom',
    'Nom',
    'Téléphone',
    'Âge',
    'Date de naissance'
  ];

  bool _loading = true;
  bool _notLinked = false;
  String? _loadError;
  Map<String, dynamic>? _fiche;
  List<Map<String, dynamic>> _corrections = const [];

  bool _correcting = false;
  String? _field;
  final _value = TextEditingController();
  final _motif = TextEditingController();
  final _valueFocus = FocusNode();
  final _motifFocus = FocusNode();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _value.dispose();
    _motif.dispose();
    _valueFocus.dispose();
    _motifFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _notLinked = false;
    });
    final me = Get.find<ProducerMeService>();
    try {
      _fiche = await me.myProducer();
      try {
        _corrections = await me.myCorrections();
      } catch (_) {
        _corrections = const [];
      }
    } on ApiException catch (e) {
      if (e.code == 'NOT_LINKED') {
        _notLinked = true;
      } else {
        _loadError = e.userMessage;
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<String> get _missing =>
      [for (final m in (_fiche?['missing'] as List? ?? const [])) '$m'];

  /// « 12/04/1993 » → « 1993-04-12 » pour la date de naissance.
  static String _toIso(String v) {
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(v.trim());
    return m == null ? v.trim() : '${m[3]}-${m[2]}-${m[1]}';
  }

  /// « 1993-04-12 » → « 12/04/1993 », comme à la saisie.
  static String _day(Object? iso) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${iso ?? ''}');
    return m == null ? '' : '${m[3]}/${m[2]}/${m[1]}';
  }

  String _current(String field) {
    final f = _fiche ?? const {};
    return switch (field) {
      'Prénom' => '${f['firstName'] ?? ''}',
      'Nom' => '${f['lastName'] ?? ''}',
      'Téléphone' => '${f['phoneMasked'] ?? f['phone'] ?? ''}',
      'Âge' => '${f['age'] ?? ''}',
      'Date de naissance' => _day(f['birthDate']),
      _ => '',
    };
  }

  bool get _ready =>
      _field != null &&
      _value.text.trim().isNotEmpty &&
      _motif.text.trim().length >= 10;

  Future<void> _send() async {
    if (_busy || !_ready || _fiche == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final changes = [
        {
          'field': _field!,
          'from': _current(_field!),
          'to': _field == 'Date de naissance'
              ? _toIso(_value.text)
              : _value.text.trim(),
        },
      ];
      final motif = _motif.text.trim();
      final mutationId =
          'me-correction:${DateTime.now().millisecondsSinceEpoch}';
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().enqueueGeneric(
          entity: 'me_correction',
          operation: 'create',
          payload: {'changes': changes, 'motif': motif},
          clientMutationId: mutationId,
        );
      }
      var kept = appOffline;
      if (!kept) {
        try {
          await Get.find<ProducerMeService>().submitMyCorrection(
            changes: [
              (
                field: _field!,
                from: _current(_field!),
                to: _field == 'Date de naissance'
                    ? _toIso(_value.text)
                    : _value.text.trim(),
              ),
            ],
            motif: motif,
          );
          if (Get.isRegistered<OutboxService>()) {
            await Get.find<OutboxService>().markSent(mutationId);
          }
        } on ApiException catch (e) {
          if (!e.isRetryable) rethrow;
          kept = true;
        }
      }
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      setState(() {
        _correcting = false;
        _field = null;
        _value.clear();
        _motif.clear();
      });
      showToast(
          kept ? 'offline.kept'.tr : 'Demande envoyée à votre coopérative',
          icon: Symbols.check_circle_rounded);
      _load();
      if (mounted) setState(() => _busy = false);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.userMessage;
          _busy = false;
        });
      }
    }
  }

  Widget _row(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Sym(icon, size: 20, color: AppColors.forest),
          const SizedBox(width: 12),
          Text(label,
              style:
                  jakarta(13, weight: FontWeight.w700, color: AppColors.muted)),
          const Spacer(),
          Flexible(
            child: Text(value.isEmpty ? '—' : value,
                textAlign: TextAlign.right,
                style:
                    jakarta(14, weight: FontWeight.w800, color: AppColors.ink)),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final coop = Get.find<SessionService>().profile.value?.scoopName ?? '';
    return AuthSoftPage(
      pageKey: _correcting,
      onBack:
          _correcting ? () => setState(() => _correcting = false) : Get.back,
      child: _correcting ? _correctionForm() : _ficheView(coop),
    );
  }

  Widget _ficheView(String coop) {
    final f = _fiche;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FadeSlideIn(
          child: AuthHeadline(lead: 'votre ', marked: 'fiche', tail: '.'),
        ),
        const SizedBox(height: 8),
        FadeSlideIn(
          delay: Motion.stagger(1),
          child: const AuthLead(
              'Ces informations sont gérées par votre coopérative. Pour '
              'corriger quelque chose, envoyez-lui une demande.'),
        ),
        const SizedBox(height: 30),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_loadError != null)
          AuthSwipeBlock(
              label: 'Glissez pour réessayer',
              ready: true,
              onConfirm: _load,
              error: _loadError)
        else if (_notLinked || f == null)
          const AuthHint(
            'Votre compte n’est pas encore relié à une fiche producteur. '
            'Votre coopérative le fera lors de la validation.',
            icon: Symbols.hourglass_top_rounded,
          )
        else ...[
          const AuthSectionTitle(index: '01', title: 'Ma fiche'),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: authSoftShadow(false),
            ),
            child: Column(children: [
              if ('${f['code'] ?? ''}'.isNotEmpty)
                _row(Symbols.tag_rounded, 'Code', '${f['code']}'),
              _row(Symbols.person_rounded, 'Nom',
                  '${f['firstName'] ?? ''} ${f['lastName'] ?? ''}'.trim()),
              _row(Symbols.call_rounded, 'Téléphone',
                  '${f['phoneMasked'] ?? ''}'),
              _row(
                  Symbols.cake_rounded,
                  'Âge',
                  [
                    if (f['age'] != null) '${f['age']} ans',
                    if ('${f['birthDate'] ?? ''}'.isNotEmpty)
                      'né(e) le ${_day(f['birthDate'])}',
                  ].join(' · ')),
              _row(
                  Symbols.home_pin_rounded, 'Village', '${f['village'] ?? ''}'),
              if (coop.isNotEmpty)
                _row(Symbols.apartment_rounded, 'Coopérative', coop),
              _row(
                  Symbols.badge_rounded,
                  'CNI',
                  f['cniSet'] == true
                      ? '${f['cniMasked'] ?? 'Enregistrée'}'
                      : 'Manquante'),
              _row(Symbols.photo_camera_rounded, 'Pièces',
                  '${(f['pieces'] as List? ?? const []).length}'),
            ]),
          ),
          if (_missing.isNotEmpty) ...[
            const SizedBox(height: 16),
            AuthHint(
              'Votre fiche est incomplète : '
              '${_missing.map(ficheFieldLabel).join(', ')}.',
              icon: Symbols.priority_high_rounded,
            ),
            const SizedBox(height: 12),
            AuthSwipeBlock(
              label: 'Glissez pour compléter ma fiche',
              ready: true,
              onConfirm: () async {
                await openFicheComplete();
                await _load();
              },
            ),
          ],
          if (_corrections.isNotEmpty) ...[
            const SizedBox(height: 28),
            const AuthSectionTitle(index: '02', title: 'Mes demandes'),
            const SizedBox(height: 12),
            for (final c in _corrections) _CorrectionTile(c),
          ],
          const SizedBox(height: 32),
          AuthSwipeBlock(
            label: 'Glissez pour demander une correction',
            ready: true,
            onConfirm: () => setState(() => _correcting = true),
          ),
        ],
      ],
    );
  }

  Widget _correctionForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FadeSlideIn(
          child: AuthHeadline(
              lead: 'demander une ', marked: 'correction', tail: '.'),
        ),
        const SizedBox(height: 8),
        FadeSlideIn(
          delay: Motion.stagger(1),
          child: const AuthLead(
              'Votre coopérative vérifie, puis applique le changement si '
              'elle l’approuve. Vous suivez la réponse dans « Ma fiche ».'),
        ),
        const SizedBox(height: 30),
        const AuthSectionTitle(index: '01', title: 'Que corriger ?'),
        const SizedBox(height: 12),
        AuthInlineSelect(
          label: 'Information',
          icon: Symbols.edit_note_rounded,
          placeholder: 'Choisir',
          options: [for (final f in _fields) AuthSelectOption(f, f)],
          selectedId: _field,
          onSelected: (id) => setState(() {
            _field = id;
            _error = null;
          }),
        ),
        if (_field != null) ...[
          const SizedBox(height: 10),
          AuthSoftField(
            controller: _value,
            focus: _valueFocus,
            label:
                'Nouvelle valeur (actuellement : ${_current(_field!).isEmpty ? '—' : _current(_field!)})',
            hint: _field == 'Date de naissance'
                ? 'JJ/MM/AAAA'
                : _field == 'Âge'
                    ? '15 à 100'
                    : 'Valeur correcte',
            valid: _value.text.trim().isNotEmpty,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: () => _motifFocus.requestFocus(),
          ),
          const SizedBox(height: 10),
          AuthSoftField(
            controller: _motif,
            focus: _motifFocus,
            label: 'Pourquoi ?',
            hint: 'Ex. : erreur de saisie, voir ma carte d’identité',
            action: TextInputAction.done,
            valid: _motif.text.trim().length >= 10,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: () => _motifFocus.unfocus(),
          ),
        ],
        const SizedBox(height: 32),
        AuthSwipeBlock(
          label: 'Glissez pour envoyer',
          busyLabel: 'Envoi…',
          ready: _ready,
          busy: _busy,
          missing: _field == null
              ? 'Choisissez l’information à corriger.'
              : 'Indiquez la nouvelle valeur et le motif (10 caractères minimum).',
          error: _error,
          onConfirm: _send,
        ),
      ],
    );
  }
}

/// Une demande de correction et sa réponse.
class _CorrectionTile extends StatelessWidget {
  const _CorrectionTile(this.c);
  final Map<String, dynamic> c;

  @override
  Widget build(BuildContext context) {
    final status = '${c['status'] ?? ''}';
    final (label, bg, fg) = switch (status) {
      'approuvée' => ('Approuvée', AppColors.lime, AppColors.forest),
      'refusée' => ('Refusée', AppColors.redSoft, AppColors.redInk),
      _ => ('En attente', AppColors.amberIconBg, AppColors.amberInk),
    };
    final changes = [
      for (final ch in (c['changes'] as List? ?? const []))
        if (ch is Map) '${ch['field']} → ${ch['to']}'
    ].join(' · ');
    final comment = '${c['decisionComment'] ?? ''}'.trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: authSoftShadow(false),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(changes.isEmpty ? 'Correction' : changes,
                  style: jakarta(14, weight: FontWeight.w800)),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                  color: bg, borderRadius: BorderRadius.circular(99)),
              child: Text(label,
                  style: jakarta(12, weight: FontWeight.w800, color: fg)),
            ),
          ]),
          if ('${c['motif'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('${c['motif']}',
                style: jakarta(12.5, color: AppColors.muted, height: 1.35)),
          ],
          if (comment.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Réponse : $comment',
                style: jakarta(12.5,
                    weight: FontWeight.w700, color: fg, height: 1.35)),
          ],
        ],
      ),
    );
  }
}
