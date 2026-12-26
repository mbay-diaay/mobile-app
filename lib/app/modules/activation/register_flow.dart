import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_theme.dart';
import '../../core/phone_sn.dart';
import '../../services/auth_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/auth_form.dart';
import '../../widgets/auth_soft.dart';

/// Inscription en 3 écrans, partagée technicien (`phone.dart`, mode `first`)
/// et producteur (`producer_register.dart`) :
/// 1. vous : prénom, nom, sexe, téléphone → glisser pour continuer ;
/// 2. votre coopérative (+ GIE) → glisser pour continuer ;
/// 3. votre code secret + confirmation → glisser pour s’inscrire.
///
/// Le contrôleur fournit les champs (présents dans les deux) ; le mixin
/// ajoute la navigation entre écrans et ce qui est requis sur chacun.
mixin SoftRegisterFlow on GetxController {
  // --- Fourni par le contrôleur -------------------------------------------
  TextEditingController get first;
  TextEditingController get last;
  TextEditingController get phone;
  TextEditingController get code;
  TextEditingController get confirm;
  FocusNode get firstFocus;
  FocusNode get lastFocus;
  FocusNode get phoneFocus;
  FocusNode get codeFocus;
  FocusNode get confirmFocus;
  RxString get sex;
  RxString get scoopId;
  RxString get organisationId;
  RxList<PublicScoop> get scoops;
  RxList<PublicOrganisation> get organisations;
  RxBool get loadingScoops;
  RxBool get hidden;
  RxBool get busy;
  RxnString get error;
  RxnString get errorActionLabel;
  VoidCallback? get errorAction;
  Rx<AuthBannerTone> get bannerTone;
  RxInt get shake;

  /// Compteur incrémenté à chaque frappe (rend l’écran réactif).
  RxInt get formRev;
  String? get selectedScoopName;

  /// Tout le formulaire est valide (envoi possible).
  bool get valid;
  Future<void> chooseScoop(String? id);
  Future<void> reloadScoops();
  void onPhoneChanged(String v);
  Future<void> submit();

  /// Saisie modifiée : revalide et efface l’erreur affichée.
  void touch();
  void clearAuthError();

  // --- Écrans ---------------------------------------------------------------
  /// 0 = vous, 1 = coopérative, 2 = code secret.
  final registerStage = 0.obs;

  /// Écran 1 rempli (sur 4) : prénom, nom, sexe, téléphone.
  int get identityFilled {
    formRev.value;
    return [
      first.text.trim().length >= 2,
      last.text.trim().length >= 2,
      sex.value == 'F' || sex.value == 'H',
      PhoneSn.isValid(phone.text),
    ].where((ok) => ok).length;
  }

  bool get identityValid => identityFilled == 4;

  void continueToCoop() {
    if (identityValid) _goToStage(1);
  }

  /// Retour à l’écran coopérative (action d’une erreur « Changer de coop »).
  void backToCoop() => _goToStage(1);

  void continueToCode() {
    if (scoopId.value.isNotEmpty) _goToStage(2);
  }

  /// Écran précédent ; `false` si on est déjà sur le premier.
  bool stageBack() {
    if (registerStage.value == 0) return false;
    _goToStage(registerStage.value - 1);
    return true;
  }

  void resetStages() => registerStage.value = 0;

  /// Code créé (5 chiffres) : on enchaîne sur la confirmation.
  void onNewCodeCompleted() {
    Future.delayed(const Duration(milliseconds: 260), () {
      if (isClosed || code.text.length != 5) return;
      if (confirm.text.isEmpty) focusField(confirmFocus);
    });
  }

  /// Confirmation complète : clavier rangé si les codes concordent.
  void onConfirmCompleted() {
    if (confirm.text == code.text) {
      HapticFeedback.mediumImpact();
      FocusManager.instance.primaryFocus?.unfocus();
    } else {
      HapticFeedback.heavyImpact();
      shake.value++;
    }
  }

  void focusField(FocusNode node) {
    if (isClosed) return;
    try {
      node.requestFocus();
    } catch (_) {
      // Écran déjà fermé : le focus n'est plus disponible.
    }
  }

  void _goToStage(int s) {
    clearAuthError();
    FocusManager.instance.primaryFocus?.unfocus();
    registerStage.value = s;
    if (s != 2) return;
    // Après l’ouverture de l’écran, sinon le clavier saute pendant l’animation.
    Future.delayed(const Duration(milliseconds: 420), () {
      if (isClosed || registerStage.value != 2) return;
      if (code.text.length < 5) focusField(codeFocus);
    });
  }
}

/// Page d’inscription : un des 3 écrans selon `registerStage`.
class RegisterFlowPage extends StatelessWidget {
  const RegisterFlowPage({
    super.key,
    required this.c,
    required this.role,
    required this.intro,
    required this.onLogin,
    this.onBack,
  });

  final SoftRegisterFlow c;

  /// « Technicien » / « Producteur » (en tête des titres).
  final String role;

  /// Phrase sous le titre du premier écran.
  final String intro;
  final VoidCallback onLogin;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final stage = c.registerStage.value;
      return AuthSoftPage(
        pageKey: stage,
        onBack: onBack,
        child: switch (stage) {
          0 =>
            _IdentityScreen(c: c, role: role, intro: intro, onLogin: onLogin),
          1 => _CoopScreen(c: c),
          _ => _CodeScreen(c: c, role: role),
        },
      );
    });
  }
}

/// Erreur / état d’envoi du contrôleur appliqués au bouton à glisser.
AuthSwipeBlock _swipe(
  SoftRegisterFlow c, {
  required String label,
  required bool ready,
  required String? missing,
  required FutureOr<void> Function() onConfirm,
  String? busyLabel,
}) =>
    AuthSwipeBlock(
      label: label,
      busyLabel: busyLabel,
      ready: ready,
      missing: missing,
      onConfirm: onConfirm,
      busy: c.busy.value,
      error: c.error.value,
      tone: c.bannerTone.value,
      actionLabel: c.errorActionLabel.value,
      onAction: c.errorAction,
    );

class _IdentityScreen extends StatelessWidget {
  const _IdentityScreen({
    required this.c,
    required this.role,
    required this.intro,
    required this.onLogin,
  });

  final SoftRegisterFlow c;
  final String role;
  final String intro;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      c.formRev.value;
      final left = 4 - c.identityFilled;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FadeSlideIn(
            child: AuthHeadline(
                role: role,
                lead: 'rejoignez le ',
                marked: 'terrain',
                tail: '.'),
          ),
          const SizedBox(height: 8),
          FadeSlideIn(delay: Motion.stagger(1), child: AuthLead(intro)),
          const SizedBox(height: 30),
          const AuthSectionTitle(index: '01', title: 'Vous'),
          const SizedBox(height: 12),
          AuthSoftField(
            controller: c.first,
            focus: c.firstFocus,
            label: 'Prénom',
            hint: 'Seydou',
            capitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.givenName],
            valid: c.first.text.trim().length >= 2,
            onChanged: (_) => c.touch(),
            onSubmitted: () => c.focusField(c.lastFocus),
          ),
          const SizedBox(height: 10),
          AuthSoftField(
            controller: c.last,
            focus: c.lastFocus,
            label: 'Nom',
            hint: 'Diop',
            capitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.familyName],
            valid: c.last.text.trim().length >= 2,
            onChanged: (_) => c.touch(),
            onSubmitted: () => c.focusField(c.phoneFocus),
          ),
          const SizedBox(height: 10),
          AuthSexChoice(
            value: c.sex.value,
            onChanged: (v) {
              c.sex.value = v;
              c.touch();
            },
          ),
          const SizedBox(height: 10),
          AuthSoftField(
            controller: c.phone,
            focus: c.phoneFocus,
            label: 'Téléphone',
            hint: '77 123 45 67',
            keyboard: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumberNational],
            leading: const AuthPhonePrefix(),
            valid: PhoneSn.isValid(c.phone.text),
            onChanged: (v) {
              c.onPhoneChanged(v);
              // Pavé téléphone sans touche « OK » sur iPhone.
              if (PhoneSn.isValid(c.phone.text)) c.phoneFocus.unfocus();
            },
            onSubmitted: () => c.phoneFocus.unfocus(),
          ),
          const SizedBox(height: 32),
          _swipe(
            c,
            label: 'Glissez pour continuer',
            ready: c.identityValid,
            missing: left <= 0
                ? null
                : (left == 1
                    ? 'Encore 1 champ à remplir pour continuer.'
                    : 'Encore $left champs à remplir pour continuer.'),
            onConfirm: c.continueToCoop,
          ),
          const SizedBox(height: 6),
          AuthFooterLink(
            lead: 'Déjà un compte ?',
            action: 'Se connecter',
            onTap: onLogin,
          ),
        ],
      );
    });
  }
}

class _CoopScreen extends StatefulWidget {
  const _CoopScreen({required this.c});

  final SoftRegisterFlow c;

  @override
  State<_CoopScreen> createState() => _CoopScreenState();
}

class _CoopScreenState extends State<_CoopScreen> {
  /// Permet au titre d’ouvrir la liste des coopératives.
  final _selectKey = GlobalKey<AuthInlineSelectState>();

  SoftRegisterFlow get c => widget.c;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      c.formRev.value;
      final loading = c.loadingScoops.value;
      final chosen = c.scoopId.value.isNotEmpty;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FadeSlideIn(
            child: AuthCoopHeadline(
              chosenName: chosen ? c.selectedScoopName : null,
              onTap: () => _selectKey.currentState?.openList(),
            ),
          ),
          const SizedBox(height: 8),
          FadeSlideIn(
            delay: Motion.stagger(1),
            child: const AuthLead(
                'Choisissez celle avec qui vous travaillez : c’est elle qui '
                'validera votre inscription.'),
          ),
          const SizedBox(height: 30),
          const AuthSectionTitle(index: '02', title: 'Votre coopérative'),
          const SizedBox(height: 12),
          AuthInlineSelect(
            key: _selectKey,
            label: 'Coopérative',
            icon: Symbols.apartment_rounded,
            placeholder: 'Choisir ma coopérative',
            loading: loading,
            emptyHint: 'Aucune coopérative ouverte à l’inscription.',
            onRetry: () => unawaited(c.reloadScoops()),
            options: [
              for (final s in c.scoops) AuthSelectOption(s.id, s.name),
            ],
            selectedId: chosen ? c.scoopId.value : null,
            onSelected: (id) => unawaited(c.chooseScoop(id)),
          ),
          if (c.organisations.length > 1) ...[
            const SizedBox(height: 10),
            AuthInlineSelect(
              label: 'GIE · facultatif',
              icon: Symbols.groups_rounded,
              placeholder: 'Aucun',
              options: [
                const AuthSelectOption('', 'Aucun'),
                for (final o in c.organisations)
                  AuthSelectOption(o.id, o.name, subtitle: o.village),
              ],
              selectedId: c.organisationId.value,
              onSelected: (id) {
                c.organisationId.value = id;
                c.touch();
              },
            ),
          ],
          const SizedBox(height: 32),
          _swipe(
            c,
            label: 'Glissez pour continuer',
            ready: chosen,
            missing:
                chosen ? null : 'Choisissez votre coopérative pour continuer.',
            onConfirm: c.continueToCode,
          ),
        ],
      );
    });
  }
}

class _CodeScreen extends StatelessWidget {
  const _CodeScreen({required this.c, required this.role});

  final SoftRegisterFlow c;
  final String role;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      c.formRev.value;
      final codeOk = c.code.text.length == 5;
      final confirmFull = c.confirm.text.length == 5;
      final mismatch = confirmFull && c.confirm.text != c.code.text;
      final first = c.first.text.trim();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FadeSlideIn(
            child: AuthHeadline(
                role: role, lead: 'votre code ', marked: 'secret', tail: '.'),
          ),
          const SizedBox(height: 8),
          FadeSlideIn(
            delay: Motion.stagger(1),
            child: AuthLead(
                '${first.isEmpty ? 'Choisissez' : '$first, choisissez'} 5 '
                'chiffres faciles à retenir. Vous les taperez à chaque '
                'connexion.'),
          ),
          const SizedBox(height: 30),
          Row(children: [
            const Expanded(
              child: AuthSectionTitle(index: '03', title: 'Créez votre code'),
            ),
            AuthRevealToggle(hidden: c.hidden.value, onToggle: c.hidden.toggle),
          ]),
          const SizedBox(height: 14),
          AuthCodeBoxes(
            controller: c.code,
            focus: c.codeFocus,
            obscure: c.hidden.value,
            semanticLabel: 'Nouveau code à 5 chiffres',
            onChanged: (_) => c.touch(),
            onCompleted: (_) => c.onNewCodeCompleted(),
          ),
          const SizedBox(height: 12),
          const AuthHint(
            'Évitez 12345, 00000 ou votre date de naissance. Ne le donnez à '
            'personne.',
            icon: Symbols.shield_rounded,
          ),
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.smooth,
            alignment: Alignment.topCenter,
            child: codeOk
                ? Padding(
                    padding: const EdgeInsets.only(top: 26),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const AuthSectionTitle(
                            index: '04', title: 'Confirmez-le'),
                        const SizedBox(height: 14),
                        Shake(
                          trigger: c.shake.value,
                          child: AuthCodeBoxes(
                            controller: c.confirm,
                            focus: c.confirmFocus,
                            obscure: c.hidden.value,
                            error: mismatch,
                            semanticLabel: 'Confirmation du code',
                            onChanged: (_) => c.touch(),
                            onCompleted: (_) => c.onConfirmCompleted(),
                          ),
                        ),
                        if (confirmFull) ...[
                          const SizedBox(height: 12),
                          AuthHint(
                            mismatch
                                ? 'Les deux codes sont différents.'
                                : 'Les deux codes correspondent.',
                            icon: mismatch
                                ? Symbols.error_rounded
                                : Symbols.check_circle_rounded,
                            color:
                                mismatch ? AppColors.redInk : AppColors.forest,
                          ),
                        ],
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 32),
          _swipe(
            c,
            label: 'Glissez pour m’inscrire',
            busyLabel: 'Envoi…',
            ready: c.valid,
            missing: c.valid
                ? null
                : (codeOk
                    ? 'Retapez le même code pour confirmer.'
                    : 'Tapez votre code à 5 chiffres.'),
            onConfirm: c.submit,
          ),
          const SizedBox(height: 10),
          const Center(
            child: AuthLead('Votre coopérative valide ensuite votre demande.'),
          ),
        ],
      );
    });
  }
}
