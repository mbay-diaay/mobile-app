import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../core/phone_sn.dart';
import '../../data/producer_seed.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';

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

  Future<void> enterSeed() async {
    if (kReleaseMode) return;
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.producer);
    await session.saveProducerUser(ProducerSeed.user);
    Get.offAllNamed(Routes.producerHome, arguments: ProducerSeed.user);
  }

  Future<void> submit() async {
    if (!valid || busy.value) {
      error.value = 'Téléphone sénégalais et code à 5 chiffres requis.';
      shake.value++;
      return;
    }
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

  void requestPassFocus() {
    if (isClosed) return;
    passFocus.requestFocus();
  }

  @override
  void onClose() {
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
    // Même trame que `activation/phone.dart` (header forêt + RisingSheet +
    // champs bordure forêt / halo lime). CTA juste sous le formulaire —
    // pas de Spacer sticky qui crée un grand vide sur macOS.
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
                    child: TextButton.icon(
                      onPressed: Get.back,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.white(.8),
                        padding: EdgeInsets.zero,
                      ),
                      icon: const Icon(Symbols.arrow_back_rounded, size: 18),
                      label: Text('common.back'.tr,
                          style: jakarta(13, weight: FontWeight.w700)),
                    ),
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
                ],
              ),
            ),
          ),
          Expanded(
            child: RisingSheet(
              child: Obx(() => FillScroll(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _FieldLabel('TÉLÉPHONE'),
                        const SizedBox(height: 10),
                        Shake(
                          trigger: c.shake.value,
                          child: _Field(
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
                        const _FieldLabel('CODE DE CONNEXION'),
                        const SizedBox(height: 10),
                        _Field(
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
                        _Banner(
                          message: c.error.value,
                          hint: 'auth.prod.hintLogin'.tr,
                        ),
                        const SizedBox(height: 20),
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 600),
                          child: SwipeCta(
                            label: 'Glissez pour vous connecter',
                            busyLabel: 'Connexion…',
                            onConfirm:
                                c.valid && !c.busy.value ? c.submit : null,
                          ),
                        ),
                        if (!kReleaseMode) ...[
                          const SizedBox(height: 4),
                          TextButton(
                            onPressed: c.busy.value ? null : c.enterSeed,
                            child: Text(
                              'auth.prod.seed'.tr,
                              textAlign: TextAlign.center,
                              style: jakarta(14,
                                  weight: FontWeight.w800,
                                  color: AppColors.forest),
                            ),
                          ),
                        ],
                      ],
                    ),
                  )),
            ),
          ),
        ]),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: jakarta(11,
          weight: FontWeight.w700, tracking: .06, color: AppColors.muted));
}

class _Field extends StatefulWidget {
  const _Field({
    required this.controller,
    required this.focus,
    required this.hint,
    required this.icon,
    required this.onChanged,
    required this.onSubmitted,
    this.onText,
    this.keyboard,
    this.formatters,
    this.obscure = false,
    this.trailing,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final String hint;
  final IconData icon;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;
  final ValueChanged<String>? onText;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final bool obscure;
  final Widget? trailing;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focused = widget.focus.hasFocus;
    widget.focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(covariant _Field oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focus != widget.focus) {
      oldWidget.focus.removeListener(_onFocus);
      widget.focus.addListener(_onFocus);
      _focused = widget.focus.hasFocus;
    }
  }

  @override
  void dispose() {
    try {
      widget.focus.removeListener(_onFocus);
    } catch (_) {}
    super.dispose();
  }

  void _onFocus() {
    if (!mounted) return;
    try {
      final next = widget.focus.hasFocus;
      if (next != _focused) setState(() => _focused = next);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: Motion.medium,
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.forest, width: 2),
        boxShadow: _focused
            ? [
                BoxShadow(
                    color: AppColors.lime.withValues(alpha: .7),
                    spreadRadius: 4)
              ]
            : const [],
      ),
      child: Row(children: [
        Sym(widget.icon, size: 22, color: AppColors.forest),
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focus,
            keyboardType: widget.keyboard,
            inputFormatters: widget.formatters,
            obscureText: widget.obscure,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction:
                widget.obscure ? TextInputAction.done : TextInputAction.next,
            onChanged: (v) {
              if (widget.onText != null) {
                widget.onText!(v);
              } else {
                widget.onChanged();
              }
            },
            onSubmitted: (_) => widget.onSubmitted(),
            style: jakarta(16, weight: FontWeight.w700),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: widget.hint,
              hintStyle: jakarta(15, color: AppColors.muted),
            ),
          ),
        ),
        if (widget.trailing != null) widget.trailing!,
      ]),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.message, required this.hint});
  final String? message;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final bad = message != null;
    return AnimatedContainer(
      duration: Motion.medium,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
          color: bad ? AppColors.redSoft : AppColors.sage,
          borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Sym(bad ? Symbols.error_rounded : Symbols.info_rounded,
            size: 20, color: bad ? AppColors.redInk : AppColors.forest),
        const SizedBox(width: 10),
        Expanded(
          child: Text(message ?? hint,
              style: jakarta(13,
                  color: bad ? AppColors.redInk : AppColors.inkSoft,
                  weight: bad ? FontWeight.w700 : FontWeight.w500)),
        ),
      ]),
    );
  }
}
