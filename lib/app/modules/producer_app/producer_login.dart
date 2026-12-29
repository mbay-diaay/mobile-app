import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_theme.dart';
import '../../core/phone_sn.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/session_service.dart';
import '../producer_space/space_data.dart';
import '../../widgets/animations.dart';
import '../../widgets/auth_form.dart';
import '../../widgets/auth_soft.dart';

/// Connexion producteur — même page que la connexion technicien
/// (`activation/tech_login.dart`, kit `auth_soft.dart`) : numéro puis code
/// en 5 cases ; on glisse pour se connecter (pas d’envoi automatique).
class ProducerLoginController extends GetxController {
  final phone = TextEditingController();
  final password = TextEditingController();
  final phoneFocus = FocusNode();
  final passFocus = FocusNode();
  final hidden = true.obs;
  final busy = false.obs;
  final error = RxnString();
  final shake = 0.obs;
  final rev = 0.obs;

  final _codeRe = RegExp(r'^\d{5}$');
  bool _focusDisposed = false;

  bool get valid {
    rev.value;
    return PhoneSn.isValid(phone.text) && _codeRe.hasMatch(password.text);
  }

  void touch() {
    rev.value++;
    error.value = null;
  }

  void onPhoneChanged(String v) {
    final formatted = PhoneSn.format(v);
    if (formatted != phone.text) {
      phone.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
    touch();
  }

  void requestPassFocus() {
    if (isClosed || _focusDisposed) return;
    passFocus.requestFocus();
  }

  /// Numéro complet et code encore vide : on passe directement au code
  /// (le pavé téléphone n’a pas de touche « Suivant » sur iPhone).
  void onPhoneTyped(String v) {
    onPhoneChanged(v);
    if (PhoneSn.isValid(phone.text) && password.text.isEmpty) {
      requestPassFocus();
    }
  }

  /// 5ᵉ chiffre tapé : pas d’envoi automatique, on range le clavier pour
  /// dégager le bouton « Glissez pour vous connecter ».
  void onCodeCompleted() {
    if (busy.value) return;
    if (!PhoneSn.isValid(phone.text)) {
      error.value = 'Vérifiez votre numéro (ex. 77 123 45 67).';
      shake.value++;
      return;
    }
    HapticFeedback.selectionClick();
    _unfocusAll();
  }

  /// Code refusé : on vide les cases pour une nouvelle saisie.
  void _clearCode() {
    password.clear();
    rev.value++;
  }

  void _unfocusAll() {
    if (isClosed || _focusDisposed) return;
    phoneFocus.unfocus();
    passFocus.unfocus();
  }

  Future<void> submit() async {
    if (busy.value) return;
    if (!valid) {
      error.value = 'Téléphone sénégalais et code à 5 chiffres requis.';
      HapticFeedback.heavyImpact();
      shake.value++;
      return;
    }
    _unfocusAll();
    busy.value = true;
    error.value = null;
    try {
      final session = Get.find<SessionService>();
      // Quitte le seed local pour que les appels `/me` passent vraiment.
      await session.beginRemoteAuth();
      final auth = Get.find<AuthService>();
      final user =
          await auth.signInProducer(phone: phone.text, code: password.text);
      final api = Get.find<ApiClient>();
      // Sign-in API → JWT remote : éteint le flag démo (belt & suspenders).
      if (api.hasRemoteJwt) {
        await session.clearDemoSeedFlag();
      }

      AuthUser me = user;
      // Seed / session `local:` : pas d’appel `/me` (sinon faux « impossible »).
      if (!api.isLocalSession) {
        try {
          me = await auth.me();
        } on ApiException catch (e) {
          debugPrint(
              '[ERROR][ProducerLogin.me] code=${e.code} status=${e.status} '
              'msg=${e.message} userMessage=${e.userMessage}');
          // JWT valide : on garde le profil du sign-in plutôt qu’une erreur opaque.
          if (api.hasRemoteJwt) {
            me = user;
          } else {
            await auth.logout();
            error.value = e.userMessageDebug;
            shake.value++;
            return;
          }
        }
      }
      if (me.role != AuthUser.producerRole) {
        await auth.logout();
        error.value = 'Ce compte n’est pas un compte producteur.';
        shake.value++;
        return;
      }
      await session.setAppRole(AppRole.producer);
      final switched =
          await session.adoptProducerAccount(me.id.isEmpty ? user.id : me.id);
      if (Get.isRegistered<ProducerSpace>()) {
        final space = Get.find<ProducerSpace>();
        if (switched) space.resetAccountView();
        space.loadedOnce.value = false;
      }
      await session.saveProducerUser(me.name.isEmpty ? user : me);
      await session.restoreProducerSpace();
      // Profil renvoyé par /me : affiché dans « Profil » et gardé chiffré.
      if (!api.isLocalSession) await session.saveProfile(me);
      Get.offAllNamed(Routes.producerHome,
          arguments: me.name.isEmpty ? user : me);
    } on ApiException catch (e) {
      error.value = e.userMessageDebug;
      shake.value++;
      if (!e.isRetryable) _clearCode();
      debugPrint(
          '[ERROR][ProducerLogin.submit] code=${e.code} status=${e.status} '
          'msg=${e.message}');
    } catch (e) {
      error.value = 'Connexion impossible. Vérifiez le réseau et réessayez.';
      shake.value++;
      debugPrint('[ERROR][ProducerLogin.submit] $e');
    } finally {
      busy.value = false;
    }
  }

  @override
  void onClose() {
    _focusDisposed = true;
    try {
      phoneFocus.unfocus();
      passFocus.unfocus();
    } catch (_) {
      // Focus déjà détaché pendant le démontage.
    }
    phone.dispose();
    password.dispose();
    final nodes = [phoneFocus, passFocus];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final n in nodes) {
        n.dispose();
      }
    });
    super.onClose();
  }
}

class ProducerLoginView extends GetView<ProducerLoginController> {
  const ProducerLoginView({super.key});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AuthSoftPage(
      onBack: Navigator.of(context).canPop() ? Get.back : null,
      child: Obx(() {
        c.rev.value;
        final error = c.error.value;
        final phoneOk = PhoneSn.isValid(c.phone.text);
        final codeOk = c.password.text.length == 5;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const FadeSlideIn(
              child: AuthHeadline(
                  role: 'Producteur',
                  lead: 'bon ',
                  marked: 'retour',
                  tail: '.'),
            ),
            const SizedBox(height: 8),
            FadeSlideIn(
              delay: Motion.stagger(1),
              child: const AuthLead(
                  'Votre numéro, puis votre code secret à 5 chiffres.'),
            ),
            const SizedBox(height: 30),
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
              onChanged: c.onPhoneTyped,
              onSubmitted: c.requestPassFocus,
            ),
            const SizedBox(height: 26),
            Row(children: [
              const Expanded(
                child:
                    AuthSectionTitle(index: '02', title: 'Votre code secret'),
              ),
              AuthRevealToggle(
                  hidden: c.hidden.value, onToggle: c.hidden.toggle),
            ]),
            const SizedBox(height: 14),
            Shake(
              trigger: c.shake.value,
              child: AuthCodeBoxes(
                controller: c.password,
                focus: c.passFocus,
                obscure: c.hidden.value,
                semanticLabel: 'Code secret à 5 chiffres',
                error: error != null && c.password.text.isEmpty,
                onChanged: (_) => c.touch(),
                onCompleted: (_) => c.onCodeCompleted(),
              ),
            ),
            const SizedBox(height: 12),
            AuthHint('auth.prod.hintLogin'.tr, icon: Symbols.lock_rounded),
            const SizedBox(height: 32),
            AuthSwipeBlock(
              label: 'Glissez pour vous connecter',
              busyLabel: 'Connexion…',
              ready: c.valid,
              busy: c.busy.value,
              missing: !phoneOk
                  ? 'Entrez votre numéro pour continuer.'
                  : (codeOk ? null : 'Tapez votre code à 5 chiffres.'),
              onConfirm: c.submit,
              error: error,
            ),
            const SizedBox(height: 6),
            AuthFooterLink(
              lead: 'Pas encore de compte ?',
              action: 'Créer un compte',
              onTap: () => Get.toNamed(Routes.producerRegister),
            ),
          ],
        );
      }),
    );
  }
}
