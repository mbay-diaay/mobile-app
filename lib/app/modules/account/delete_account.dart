import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/legal_texts.dart';
import '../../routes/app_routes.dart';
import '../../services/auth_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/confirm_sheet.dart';
import '../../widgets/layout.dart';
import 'legal.dart';

/// Profil › Légal › Supprimer mon compte.
///
/// L'API n'a pas encore de route de suppression de compte (`openapi.json`) :
/// la demande part par e-mail au CRADESC (responsable du traitement), préparée
/// avec l'identité du compte et la raison, puis la session et les données du
/// téléphone sont effacées. Quand l'API exposera une route, l'appeler dans
/// [_DeleteAccountViewState._sendRequest] à la place de l'e-mail.
///
/// Trois garde-fous : une raison, le mot SUPPRIMER à taper, et une dernière
/// confirmation avant l'envoi.
class DeleteAccountView extends StatefulWidget {
  const DeleteAccountView({super.key});

  @override
  State<DeleteAccountView> createState() => _DeleteAccountViewState();
}

class _DeleteAccountViewState extends State<DeleteAccountView> {
  static const _reasons = [
    'Je n\'utilise plus l\'application',
    'Je quitte ma coopérative',
    'Je m\'inquiète pour mes données',
    'L\'application ne fonctionne pas bien',
    'J\'ai un autre compte',
    'Autre raison',
  ];
  static const _word = 'SUPPRIMER';

  String? _reason;
  final _comment = TextEditingController();
  final _confirm = TextEditingController();
  final _commentFocus = FocusNode();
  final _confirmFocus = FocusNode();

  /// La demande a été préparée dans la messagerie : reste à terminer.
  bool _requested = false;
  bool _busy = false;

  @override
  void dispose() {
    _comment.dispose();
    _confirm.dispose();
    _commentFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  bool get _isOther => _reason == _reasons.last;
  bool get _wordOk => _confirm.text.trim().toUpperCase() == _word;

  String? get _problem {
    if (_reason == null) return 'Choisissez une raison.';
    if (_isOther && _comment.text.trim().length < 3) {
      return 'Précisez la raison en quelques mots.';
    }
    if (!_wordOk) return 'Tapez $_word pour confirmer.';
    return null;
  }

  Uri _mailUri() {
    final s = Get.find<SessionService>();
    final me = s.profile.value ?? s.producerUser.value;
    final role =
        s.appRole.value == AppRole.producer ? 'Producteur' : 'Technicien';
    final now = DateTime.now();
    final date =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    final body = [
      'Bonjour,',
      '',
      'Je demande la suppression définitive de mon compte Mbay Diaay.',
      '',
      'Nom : ${me?.name ?? '—'}',
      'Téléphone : ${me?.phone ?? '—'}',
      'Rôle : $role',
      'Coopérative : ${me?.scoopName ?? (s.scoop.isEmpty ? '—' : s.scoop)}',
      'Identifiant du compte : ${me?.id ?? '—'}',
      '',
      'Raison : $_reason',
      if (_comment.text.trim().isNotEmpty)
        'Précision : ${_comment.text.trim()}',
      '',
      'Demande faite depuis l\'application le $date.',
    ].join('\n');
    return Uri(
      scheme: 'mailto',
      path: Cradesc.email,
      query:
          'subject=${Uri.encodeComponent('Suppression de mon compte Mbay Diaay')}'
          '&body=${Uri.encodeComponent(body)}',
    );
  }

  Future<void> _sendRequest() async {
    if (_busy || _problem != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final ok = await confirmSheet(
      title: 'Supprimer votre compte ?',
      message:
          'Votre demande sera envoyée au CRADESC, puis vous serez déconnecté et les données de ce téléphone seront effacées. Cette action est définitive.',
      confirmLabel: 'Oui, supprimer',
      icon: Symbols.person_remove_rounded,
      destructive: true,
    );
    if (!ok) return;
    setState(() => _busy = true);
    final opened = await openExternal(_mailUri());
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _busy = false;
      _requested = opened;
    });
  }

  /// Après l'envoi de l'e-mail : déconnexion et effacement local.
  Future<void> _finish() async {
    if (_busy) return;
    setState(() => _busy = true);
    final session = Get.find<SessionService>();
    final producer = session.appRole.value == AppRole.producer;
    if (Get.isRegistered<AuthService>()) {
      await Get.find<AuthService>().logout();
    }
    await session.revoke();
    SessionService.safeOffAllNamed(Routes.success, arguments: {
      'title': 'Demande de suppression envoyée',
      'sub':
          'Le CRADESC supprime votre compte et vous répond sous un mois au plus. Les données de ce téléphone ont été effacées.',
      'cta': 'Terminer',
      'route': producer ? Routes.producerLogin : Routes.phone,
      'showHome': false,
    });
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: Column(children: [
            const LegalHeader(
              title: 'Supprimer mon compte',
              sub:
                  'Votre compte et vos informations personnelles seront supprimés.',
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.medium,
                child: _requested ? _doneStep(context) : _form(context),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _form(BuildContext context) {
    final problem = _problem;
    return ListView(
      key: const ValueKey('form'),
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
          16, 20, 16, 28 + MediaQuery.paddingOf(context).bottom),
      children: [
        const FadeSlideIn(
          child: _InfoCard(
            bg: AppColors.redSoft,
            icon: Symbols.delete_forever_rounded,
            iconColor: AppColors.redInk,
            title: 'Ce qui sera supprimé',
            titleColor: AppColors.redInk,
            lines: [
              'Votre compte et l\'accès à l\'application',
              'Votre nom, téléphone, sexe et âge',
              'Les données gardées sur ce téléphone',
            ],
          ),
        ),
        const SizedBox(height: 12),
        FadeSlideIn(
          delay: Motion.stagger(1),
          child: const _InfoCard(
            bg: Colors.white,
            icon: Symbols.inventory_2_rounded,
            iconColor: AppColors.forest,
            title: 'Ce qui est conservé par la loi',
            lines: [
              'Cotisations, ventes, crédits et charges : 10 ans',
              'Votre fiche producteur, tant que la coopérative en a besoin (puis anonymisée)',
              'Le journal des actions : 3 ans',
            ],
          ),
        ),
        const SizedBox(height: 22),
        _caption('Pourquoi partez-vous ?'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final r in _reasons)
            Pressable(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _reason = r);
                if (r == _reasons.last) _commentFocus.requestFocus();
              },
              child: AnimatedContainer(
                duration: Motion.fast,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: _reason == r ? AppColors.forest : Colors.white,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                      color: _reason == r ? AppColors.forest : AppColors.sand),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (_reason == r) ...[
                    const Sym(Symbols.check_rounded,
                        size: 18, color: AppColors.lime),
                    const SizedBox(width: 6),
                  ],
                  Text(r,
                      style: jakarta(14,
                          weight: FontWeight.w700,
                          color: _reason == r ? Colors.white : AppColors.ink)),
                ]),
              ),
            ),
        ]),
        const SizedBox(height: 14),
        _field(
          controller: _comment,
          focus: _commentFocus,
          hint: _isOther
              ? 'Dites-nous pourquoi (obligatoire)'
              : 'Un mot pour nous aider à améliorer l\'app (facultatif)',
          maxLines: 3,
        ),
        const SizedBox(height: 22),
        _caption('Confirmation'),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Tapez '),
            TextSpan(
                text: _word,
                style: jakarta(14.5,
                    weight: FontWeight.w800, color: AppColors.redInk)),
            const TextSpan(text: ' pour confirmer.'),
          ]),
          style: jakarta(14.5, color: AppColors.inkSoft),
        ),
        const SizedBox(height: 10),
        _field(
          controller: _confirm,
          focus: _confirmFocus,
          hint: _word,
          caps: true,
          ok: _wordOk,
        ),
        const SizedBox(height: 26),
        SwipeCta(
          label: 'Glissez pour supprimer',
          busyLabel: 'Préparation…',
          bg: AppColors.red,
          fg: Colors.white,
          iconBg: Colors.white,
          iconFg: AppColors.red,
          icon: Symbols.delete_forever_rounded,
          onConfirm: problem == null && !_busy ? _sendRequest : null,
        ),
        if (problem != null) ...[
          const SizedBox(height: 8),
          Text(problem,
              textAlign: TextAlign.center,
              style:
                  jakarta(13, weight: FontWeight.w600, color: AppColors.muted)),
        ],
        const SizedBox(height: 14),
        Center(
          child: Pressable(
            onTap: Get.back,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Text('Garder mon compte',
                  style: jakarta(15,
                      weight: FontWeight.w800, color: AppColors.forest)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _doneStep(BuildContext context) => ListView(
        key: const ValueKey('done'),
        padding: EdgeInsets.fromLTRB(
            16, 24, 16, 28 + MediaQuery.paddingOf(context).bottom),
        children: [
          FadeSlideIn(
            scale: .8,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(children: [
                const IconTile(Symbols.forward_to_inbox_rounded,
                    size: 64, radius: 22, iconSize: 32),
                const SizedBox(height: 14),
                Text('Dernière étape',
                    style: display(24, color: AppColors.ink)),
                const SizedBox(height: 8),
                Text(
                  'Votre messagerie s\'est ouverte avec la demande déjà rédigée pour le CRADESC. Envoyez-la, puis revenez ici pour terminer.',
                  textAlign: TextAlign.center,
                  style: jakarta(14.5, color: AppColors.inkSoft, height: 1.55),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 22),
          SwipeCta(
            label: 'Glissez : j\'ai envoyé l\'e-mail',
            busyLabel: 'Déconnexion…',
            bg: AppColors.red,
            fg: Colors.white,
            iconBg: Colors.white,
            iconFg: AppColors.red,
            icon: Symbols.logout_rounded,
            onConfirm: _busy ? null : _finish,
          ),
          const SizedBox(height: 14),
          Center(
            child: Pressable(
              onTap: () => openExternal(_mailUri()),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text('Rouvrir l\'e-mail',
                    style: jakarta(15,
                        weight: FontWeight.w800, color: AppColors.forest)),
              ),
            ),
          ),
          Center(
            child: Pressable(
              onTap: () => setState(() => _requested = false),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text('Je n\'ai pas envoyé, revenir',
                    style: jakarta(14, color: AppColors.muted)),
              ),
            ),
          ),
        ],
      );

  Widget _caption(String t) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 10),
        child: Text(t.toUpperCase(),
            style: mono(11, weight: FontWeight.w700, color: AppColors.muted)),
      );

  Widget _field({
    required TextEditingController controller,
    required FocusNode focus,
    required String hint,
    int maxLines = 1,
    bool caps = false,
    bool ok = false,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
              color: ok ? AppColors.forest : Colors.transparent, width: 1.5),
        ),
        child: TextField(
          controller: controller,
          focusNode: focus,
          maxLines: maxLines,
          minLines: 1,
          textCapitalization: caps
              ? TextCapitalization.characters
              : TextCapitalization.sentences,
          autocorrect: !caps,
          style: jakarta(16,
              weight: caps ? FontWeight.w800 : FontWeight.w600,
              color: AppColors.ink,
              tracking: caps ? .08 : 0),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: hint,
            hintStyle: jakarta(15, color: AppColors.faint),
            suffixIcon: ok
                ? const Sym(Symbols.check_circle_rounded,
                    size: 22, color: AppColors.forest)
                : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
      );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.bg,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.lines,
    this.titleColor = AppColors.ink,
  });

  final Color bg;
  final IconData icon;
  final Color iconColor;
  final String title;
  final Color titleColor;
  final List<String> lines;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Sym(icon, size: 22, color: iconColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    style: jakarta(16,
                        weight: FontWeight.w800, color: titleColor)),
              ),
            ]),
            const SizedBox(height: 10),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 7, right: 10),
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                              color: iconColor, shape: BoxShape.circle),
                        ),
                      ),
                      Expanded(
                        child: Text(l,
                            style: jakarta(14,
                                color: AppColors.inkSoft, height: 1.5)),
                      ),
                    ]),
              ),
          ],
        ),
      );
}
