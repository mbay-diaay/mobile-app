part of 'phone.dart';

/// Connexion technicien, même style que l’inscription (`register_flow.dart`) :
/// page crème à courbes de niveau, logo, grand titre surligné, champ doux
/// pour le numéro, code en 5 cases, bouton à glisser en bas de page.
/// Le mode `email` (compte de test) garde la même mise en page.
class _TechLoginPage extends StatelessWidget {
  const _TechLoginPage({required this.c, required this.onBack});

  final PhoneController c;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final email = c.mode.value == LoginMode.email;
      return AuthSoftPage(
        pageKey: email ? 'email' : 'phone',
        onBack: onBack,
        child: email ? _EmailLogin(c: c) : _PhoneLogin(c: c),
      );
    });
  }
}

/// Titre + sous-titre de la connexion.
class _LoginHeading extends StatelessWidget {
  const _LoginHeading({required this.c, required this.headline});

  final PhoneController c;
  final AuthHeadline headline;

  @override
  Widget build(BuildContext context) {
    final session = c.sessionBanner.value;
    final pending = c.pendingMessage.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FadeSlideIn(child: headline),
        const SizedBox(height: 8),
        FadeSlideIn(
          delay: Motion.stagger(1),
          child: AuthLead(session ??
              (c.mode.value == LoginMode.email
                  ? 'Compte de test : un code de vérification arrive par '
                      'e-mail.'
                  : 'Votre numéro, puis votre code secret à 5 chiffres.')),
        ),
        if (pending != null) ...[
          const SizedBox(height: 16),
          AuthInfoBanner(message: null, hint: pending, success: true),
        ],
        const SizedBox(height: 30),
      ],
    );
  }
}

class _PhoneLogin extends StatelessWidget {
  const _PhoneLogin({required this.c});

  final PhoneController c;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      c.revision.value;
      final phoneOk = PhoneSn.isValid(c.phone.text);
      final codeOk = c.code.text.length == 5;
      final error = c.error.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LoginHeading(
            c: c,
            headline: c.reconnect || c.sessionBanner.value != null
                ? const AuthHeadline(
                    role: 'Technicien',
                    lead: 'reconnectez-',
                    marked: 'vous',
                    tail: '.')
                : const AuthHeadline(
                    role: 'Technicien',
                    lead: 'bon ',
                    marked: 'retour',
                    tail: '.'),
          ),
          const AuthSectionTitle(index: '01', title: 'Votre numéro'),
          const SizedBox(height: 12),
          AuthSoftField(
            controller: c.phone,
            focus: c.phoneFocus,
            label: 'Téléphone',
            hint: '77 123 45 67',
            keyboard: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumberNational],
            leading: const AuthPhonePrefix(),
            valid: phoneOk,
            onChanged: c.onLoginPhoneTyped,
            onSubmitted: () => c._requestFocus(c.codeFocus),
          ),
          const SizedBox(height: 26),
          Row(children: [
            const Expanded(
              child: AuthSectionTitle(index: '02', title: 'Votre code secret'),
            ),
            AuthRevealToggle(hidden: c.hidden.value, onToggle: c.hidden.toggle),
          ]),
          const SizedBox(height: 14),
          Shake(
            trigger: c.shake.value,
            child: AuthCodeBoxes(
              controller: c.code,
              focus: c.codeFocus,
              obscure: c.hidden.value,
              semanticLabel: 'Code secret à 5 chiffres',
              error: error != null &&
                  c.bannerTone.value == AuthBannerTone.error &&
                  c.code.text.isEmpty,
              onChanged: (_) => c.onChanged(),
              onCompleted: (_) => c.onLoginCodeCompleted(),
            ),
          ),
          const SizedBox(height: 12),
          AuthHint('auth.tech.hintLogin'.tr, icon: Symbols.lock_rounded),
          const SizedBox(height: 32),
          AuthSwipeBlock(
            label: 'auth.tech.swipeLogin'.tr,
            busyLabel: 'Connexion…',
            ready: c.valid,
            busy: c.busy.value,
            missing: !phoneOk
                ? 'Entrez votre numéro pour continuer.'
                : (codeOk ? null : 'Tapez votre code à 5 chiffres.'),
            onConfirm: c.submit,
            error: error,
            tone: c.bannerTone.value,
            actionLabel: c.errorActionLabel.value,
            onAction: c.errorAction,
          ),
          const SizedBox(height: 6),
          AuthFooterLink(
            lead: 'Pas encore de compte ?',
            action: 'Créer un compte',
            onTap: c.goRegister,
          ),
        ],
      );
    });
  }
}

class _EmailLogin extends StatelessWidget {
  const _EmailLogin({required this.c});

  final PhoneController c;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      c.revision.value;
      final emailOk = c.email.text.contains('@');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LoginHeading(
            c: c,
            headline: const AuthHeadline(
                role: 'Technicien',
                lead: 'compte ',
                marked: 'e-mail',
                tail: '.'),
          ),
          const AuthSectionTitle(index: '01', title: 'Identifiants de test'),
          const SizedBox(height: 12),
          Shake(
            trigger: c.shake.value,
            child: AuthSoftField(
              controller: c.email,
              focus: c.emailFocus,
              label: 'E-mail',
              hint: 'prenom.nom@cradesc.example',
              keyboard: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              valid: emailOk,
              onChanged: (_) => c.onChanged(),
              onSubmitted: () => c._requestFocus(c.passFocus),
            ),
          ),
          const SizedBox(height: 10),
          AuthSoftField(
            controller: c.password,
            focus: c.passFocus,
            label: 'Mot de passe',
            hint: 'Mot de passe',
            obscure: c.hidden.value,
            action: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            valid: c.password.text.length >= 8,
            onChanged: (_) => c.onChanged(),
            onSubmitted: c.submit,
            trailing: GestureDetector(
              onTap: c.hidden.toggle,
              child: Sym(
                  c.hidden.value
                      ? Symbols.visibility_rounded
                      : Symbols.visibility_off_rounded,
                  size: 22,
                  color: AppColors.muted),
            ),
          ),
          const SizedBox(height: 32),
          AuthSwipeBlock(
            label: 'auth.tech.swipeOtp'.tr,
            busyLabel: 'Connexion…',
            ready: c.valid,
            busy: c.busy.value,
            missing: 'E-mail et mot de passe (8 caractères minimum).',
            onConfirm: c.submit,
            error: c.error.value,
            tone: c.bannerTone.value,
            actionLabel: c.errorActionLabel.value,
            onAction: c.errorAction,
          ),
          const SizedBox(height: 6),
          AuthFooterLink(
            lead: 'Technicien ?',
            action: 'auth.tech.byPhone'.tr,
            onTap: c.goLogin,
          ),
        ],
      );
    });
  }
}
