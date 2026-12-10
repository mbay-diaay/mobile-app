import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/phone_sn.dart';
import '../../data/producer_seed.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/auth_form.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';

/// Connexion producteur — **même trame** que `activation/phone.dart` mode
/// `LoginMode.password` (header forêt + IconTile + RisingSheet + champs
/// AuthField + bandeau + SwipeCta sticky + seed).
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

  void _unfocusAll() {
    if (isClosed || _focusDisposed) return;
    phoneFocus.unfocus();
    passFocus.unfocus();
  }

  Future<void> enterSeed() async {
    if (kReleaseMode) return;
    _unfocusAll();
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.producer);
    await session.saveProducerUser(ProducerSeed.user);
    Get.offAllNamed(Routes.producerHome, arguments: ProducerSeed.user);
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
            error.value = e.userMessage;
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
      await session.saveProducerUser(me.name.isEmpty ? user : me);
      Get.offAllNamed(Routes.producerHome,
          arguments: me.name.isEmpty ? user : me);
    } on ApiException catch (e) {
      error.value = e.userMessage;
      shake.value++;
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
    } catch (_) {}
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
    // Structure = phone.dart mode Connexion : SafeArea header → RisingSheet →
    // Column(Expanded FillScroll + SwipeCta sticky + liens).
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: AppColors.forest,
        body: Column(children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FadeSlideIn(
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton.icon(
                              onPressed: Get.back,
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.white(.8),
                                padding: EdgeInsets.zero,
                              ),
                              icon: const Icon(Symbols.arrow_back_rounded,
                                  size: 18),
                              label: Text('common.back'.tr,
                                  style: jakarta(13, weight: FontWeight.w700)),
                            ),
                          ]),
                    ),
                    const SizedBox(height: 20),
                    const FadeSlideIn(
                      delay: Duration(milliseconds: 100),
                      scale: .4,
                      curve: Curves.elasticOut,
                      duration: Duration(milliseconds: 1100),
                      child: IconTile(Symbols.call_rounded,
                          size: 56, radius: 18, iconSize: 30, fill: true),
                    ),
                    const SizedBox(height: 20),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 180),
                      child: Text('Connexion',
                          style: display(30, color: Colors.white)),
                    ),
                    const SizedBox(height: 8),
                  ]),
            ),
          ),
          Expanded(
            child: RisingSheet(
              child: Obx(() {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: FillScroll(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const AuthFieldLabel('TÉLÉPHONE'),
                            const SizedBox(height: 10),
                            Shake(
                              trigger: c.shake.value,
                              child: AuthField(
                                controller: c.phone,
                                focus: c.phoneFocus,
                                hint: '77 123 45 67',
                                icon: Symbols.call_rounded,
                                keyboard: TextInputType.phone,
                                onChanged: () {},
                                onText: c.onPhoneChanged,
                                onSubmitted: c.requestPassFocus,
                              ),
                            ),
                            const SizedBox(height: 16),
                            const AuthFieldLabel('CODE DE CONNEXION'),
                            const SizedBox(height: 10),
                            AuthField(
                              controller: c.password,
                              focus: c.passFocus,
                              hint: '48291',
                              icon: Symbols.pin_rounded,
                              obscure: c.hidden.value,
                              keyboard: TextInputType.number,
                              formatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(5),
                              ],
                              onChanged: c.touch,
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
                            const SizedBox(height: 14),
                            AuthInfoBanner(
                              message: c.error.value,
                              hint: 'auth.prod.hintLogin'.tr,
                              tone: c.error.value == null
                                  ? AuthBannerTone.info
                                  : AuthBannerTone.error,
                            ),
                            const Spacer(),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                    // CTA sticky — même placement que phone.dart.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
                      child: FadeSlideIn(
                        delay: const Duration(milliseconds: 600),
                        child: SwipeCta(
                          label: 'Glissez pour vous connecter',
                          busyLabel: 'Connexion…',
                          onConfirm: c.busy.value ? null : c.submit,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Get.toNamed(Routes.producerRegister),
                      child: Text(
                        'Créer un compte',
                        style: jakarta(14,
                            weight: FontWeight.w800, color: AppColors.forest),
                      ),
                    ),
                    if (!kReleaseMode)
                      TextButton(
                        onPressed: c.busy.value ? null : c.enterSeed,
                        child: Text(
                          'auth.prod.seed'.tr,
                          textAlign: TextAlign.center,
                          style: jakarta(14,
                              weight: FontWeight.w800, color: AppColors.forest),
                        ),
                      ),
                  ],
                );
              }),
            ),
          ),
        ]),
      ),
    );
  }
}
