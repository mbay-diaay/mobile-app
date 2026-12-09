import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../core/phone_sn.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/choice_sheet.dart';
import '../../widgets/layout.dart';

/// - `first` : inscription (téléphone + code 5 chiffres + coopérative).
/// - `password` : connexion (téléphone + code 5 chiffres).
/// - `email` : parcours test e-mail + OTP.
enum LoginMode { first, password, email }

/// Ton du bandeau métier (attente ≠ erreur rouge).
enum AuthBannerTone { info, waiting, error }

final _codeRe = RegExp(r'^\d{5}$');

class PhoneController extends GetxController {
  final mode = LoginMode.first.obs;
  bool reconnect = false;
  bool modeLocked = false;

  final phone = TextEditingController();
  final code = TextEditingController();
  final confirm = TextEditingController();
  final first = TextEditingController();
  final last = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();

  final phoneFocus = FocusNode();
  final codeFocus = FocusNode();
  final confirmFocus = FocusNode();
  final firstFocus = FocusNode();
  final lastFocus = FocusNode();
  final emailFocus = FocusNode();
  final passFocus = FocusNode();

  /// Empêche requestFocus / unfocus / Listenable après [onClose].
  bool _focusDisposed = false;

  final hidden = true.obs;
  /// Masquage indépendant du champ « confirmer le code » (inscription).
  final confirmHidden = true.obs;
  final revision = 0.obs;
  final error = RxnString();
  final shake = 0.obs;
  final busy = false.obs;
  final pendingMessage = RxnString();

  /// Bandeau session expirée — distinct de [error], ne disparaît pas à la frappe.
  final sessionBanner = RxnString();

  /// CTA métier sous le bandeau d’erreur (« Réessayer », « Changer de coop »…).
  final errorActionLabel = RxnString();
  VoidCallback? errorAction;
  final bannerTone = AuthBannerTone.info.obs;

  final scoops = <PublicScoop>[].obs;
  final organisations = <PublicOrganisation>[].obs;
  final scoopId = ''.obs;
  final organisationId = ''.obs;
  final loadingScoops = false.obs;

  /// `F` | `H` — obligatoire à l’inscription (spec application-mobile).
  final sex = ''.obs;

  String? get selectedScoopName {
    final id = scoopId.value;
    if (id.isEmpty) return null;
    for (final s in scoops) {
      if (s.id == id) return s.name;
    }
    return null;
  }

  String? get selectedOrgName {
    final id = organisationId.value;
    if (id.isEmpty) return null;
    for (final o in organisations) {
      if (o.id == id) return o.name;
    }
    return null;
  }

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    if (args is Map) {
      if (args['reconnect'] == true) {
        reconnect = true;
        mode.value = LoginMode.password;
        modeLocked = true;
        sessionBanner.value = 'Votre session a expiré. Reconnectez-vous.';
      }
      final m = args['mode'];
      if (m is LoginMode) {
        mode.value = m;
        modeLocked = true;
      }
    }
    ever(mode, (m) {
      if (m == LoginMode.first) unawaited(_loadScoops());
    });
    if (mode.value == LoginMode.first) unawaited(_loadScoops());
  }

  Future<void> _loadScoops() async {
    if (loadingScoops.value) return;
    loadingScoops.value = true;
    try {
      scoops.assignAll(await Get.find<AuthService>().listPublicScoops());
      if (scoops.isNotEmpty && scoopId.value.isEmpty) {
        scoopId.value = scoops.first.id;
        await _loadOrgs();
      }
      _clearBusinessError();
    } on ApiException catch (e) {
      _applyApiError(e, retry: _loadScoops);
    } catch (e) {
      debugPrint('[ERROR][Phone._loadScoops] $e');
      _fail(
        'Impossible de charger les coopératives.',
        actionLabel: 'Réessayer',
        action: _loadScoops,
      );
    } finally {
      loadingScoops.value = false;
    }
  }

  Future<void> _loadOrgs() async {
    final id = scoopId.value;
    if (id.isEmpty) {
      organisations.clear();
      organisationId.value = '';
      return;
    }
    try {
      organisations
          .assignAll(await Get.find<AuthService>().listPublicOrganisations(id));
      organisationId.value = '';
    } catch (e) {
      debugPrint('[ERROR][Phone._loadOrgs] $e');
      organisations.clear();
    }
  }

  Future<void> chooseScoop(String? id) async {
    scoopId.value = id ?? '';
    await _loadOrgs();
    revision.value++;
  }

  Future<void> openScoopSheet() async {
    if (loadingScoops.value) return;
    if (scoops.isEmpty) {
      await _loadScoops();
      if (scoops.isEmpty) return;
    }
    final id = await showChoiceSheet(
      title: 'Choisir une coopérative',
      selectedId: scoopId.value.isEmpty ? null : scoopId.value,
      emptyHint: 'Aucune coopérative ouverte à l’inscription.',
      items: [
        for (final s in scoops) ChoiceItem(id: s.id, label: s.name),
      ],
    );
    if (id != null) await chooseScoop(id);
  }

  Future<void> openOrgSheet() async {
    final id = await showChoiceSheet(
      title: 'Choisir un GIE (facultatif)',
      selectedId: organisationId.value,
      items: [
        const ChoiceItem(id: '', label: 'Aucun'),
        for (final o in organisations) ChoiceItem(id: o.id, label: o.name),
      ],
    );
    if (id == null) return;
    organisationId.value = id;
    onChanged();
  }

  bool get valid {
    revision.value;
    switch (mode.value) {
      case LoginMode.first:
        final fn = first.text.trim();
        final ln = last.text.trim();
        return PhoneSn.isValid(phone.text) &&
            _codeRe.hasMatch(code.text) &&
            confirm.text == code.text &&
            fn.length >= 2 &&
            ln.length >= 2 &&
            (sex.value == 'F' || sex.value == 'H') &&
            scoopId.value.isNotEmpty;
      case LoginMode.password:
        return PhoneSn.isValid(phone.text) && _codeRe.hasMatch(code.text);
      case LoginMode.email:
        return email.text.contains('@') && password.text.length >= 8;
    }
  }

  void setMode(LoginMode next) {
    if (mode.value == next) return;
    mode.value = next;
    reconnect = false;
    modeLocked = false;
    sessionBanner.value = null;
    pendingMessage.value = null;
    _clearBusinessError();
    revision.value++;
  }

  /// Depuis « Reconnexion », ouvrir l’inscription (nouveau technicien).
  void goRegister() {
    setMode(LoginMode.first);
  }

  void onChanged() {
    revision.value++;
    // Ne pas effacer sessionBanner : bandeau session ≠ erreur de saisie.
    _clearBusinessError();
  }

  void _clearBusinessError() {
    error.value = null;
    errorActionLabel.value = null;
    errorAction = null;
    bannerTone.value = AuthBannerTone.info;
  }

  void onPhoneChanged(String v) {
    final formatted = PhoneSn.format(v);
    if (formatted != phone.text) {
      phone.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
    onChanged();
  }

  List<FocusNode> get _focusNodes => [
        phoneFocus,
        codeFocus,
        confirmFocus,
        firstFocus,
        lastFocus,
        emailFocus,
        passFocus,
      ];

  void _requestFocus(FocusNode node) {
    if (isClosed || _focusDisposed) return;
    node.requestFocus();
  }

  void _unfocusAll() {
    if (isClosed || _focusDisposed) return;
    for (final node in _focusNodes) {
      node.unfocus();
    }
  }

  void _fail(
    String message, {
    AuthBannerTone tone = AuthBannerTone.error,
    bool shakeIt = true,
    String? actionLabel,
    VoidCallback? action,
  }) {
    error.value = message;
    bannerTone.value = tone;
    errorActionLabel.value = actionLabel;
    errorAction = action;
    if (shakeIt) {
      HapticFeedback.heavyImpact();
      shake.value++;
    }
  }

  void _applyApiError(ApiException e, {Future<void> Function()? retry}) {
    debugPrint('[ERROR][Phone] $e');
    final waiting = e.code == 'REGISTRATION_PENDING' ||
        e.code == 'PENDING_APPROVAL' ||
        e.code == 'ACCOUNT_PENDING';
    if (waiting) {
      _fail(
        e.userMessage,
        tone: AuthBannerTone.waiting,
        shakeIt: false,
        actionLabel:
            mode.value == LoginMode.first ? 'Changer de coop' : 'Compris',
        action: mode.value == LoginMode.first
            ? openScoopSheet
            : _clearBusinessError,
      );
      return;
    }
    if (e.code == 'ACTIVATION_LOCKED' || e.code == 'INVALID_ACTIVATION') {
      _fail(
        e.userMessage,
        actionLabel:
            e.code == 'ACTIVATION_LOCKED' ? 'Changer de numéro' : 'Réessayer',
        action: () {
          code.clear();
          confirm.clear();
          _clearBusinessError();
          _requestFocus(codeFocus);
        },
      );
      return;
    }
    if (e.isNetwork || e.code == 'RATE_LIMITED') {
      _fail(
        e.userMessage,
        actionLabel: 'Réessayer',
        action: () {
          _clearBusinessError();
          if (retry != null) {
            unawaited(retry());
          } else {
            unawaited(submit());
          }
        },
      );
      return;
    }
    if (e.code == 'REGISTRATION_REFUSED' || e.code == 'ACCOUNT_REFUSED') {
      _fail(
        e.userMessage,
        actionLabel: 'Changer de coop',
        action: openScoopSheet,
      );
      return;
    }
    _fail(e.userMessage, actionLabel: 'Réessayer', action: () {
      _clearBusinessError();
      unawaited(submit());
    });
  }

  Future<void> enterLocalSeed() async {
    _unfocusAll();
    final session = Get.find<SessionService>();
    // Purge JWT + jeton local: + catalogue — aucune voie vers Reconnexion.
    await session.ensureLocalSeedSession();
    await session.completeActivation();
    debugPrint('[SESSION] enterLocalSeed → shell (seed protégé)');
    // Post-frame : évite `_dependents.isEmpty` pendant le dispose de PhoneView.
    SessionService.safeOffAllNamed(Routes.shell);
  }

  Future<void> submit() async {
    if (busy.value) return;
    if (!valid) {
      if (mode.value == LoginMode.first) {
        if (!PhoneSn.isValid(phone.text)) {
          _fail('Numéro sénégalais invalide (ex. 77 123 45 67).');
        } else if (!_codeRe.hasMatch(code.text)) {
          _fail('Le code doit contenir exactement 5 chiffres.');
        } else if (confirm.text != code.text) {
          _fail('Les deux codes ne correspondent pas.');
        } else if (first.text.trim().length < 2 ||
            last.text.trim().length < 2) {
          _fail('Indiquez votre prénom et votre nom (2 caractères min.).');
        } else if (sex.value != 'F' && sex.value != 'H') {
          _fail('Indiquez votre sexe.');
        } else if (scoopId.value.isEmpty) {
          _fail(
            'Choisissez votre coopérative.',
            actionLabel: 'Choisir',
            action: openScoopSheet,
          );
        }
      } else if (mode.value == LoginMode.password) {
        _fail('Téléphone sénégalais et code à 5 chiffres requis.');
      } else {
        _fail('Complétez l’e-mail et le mot de passe.');
      }
      return;
    }
    _unfocusAll();
    busy.value = true;
    final auth = Get.find<AuthService>();
    try {
      // Quitte le seed Fatou / jeton local pour frapper vraiment l’API.
      await Get.find<SessionService>().beginRemoteAuth();
      if (mode.value == LoginMode.email) {
        final challenge =
            await auth.signIn(email: email.text, password: password.text);
        showToast('Code envoyé', icon: Symbols.mail_rounded);
        Get.toNamed(Routes.smsCode, arguments: challenge);
        return;
      }
      if (mode.value == LoginMode.first) {
        final pending = await auth.registerAccount(
          role: AuthUser.technicianRole,
          firstName: first.text,
          lastName: last.text,
          phone: phone.text,
          code: code.text,
          scoopId: scoopId.value,
          organisationId:
              organisationId.value.isEmpty ? null : organisationId.value,
          sex: sex.value,
        );
        final coop = selectedScoopName ?? 'votre coopérative';
        final detail = (pending.message.trim().isEmpty)
            ? 'Un responsable doit valider votre demande avant la première connexion. Vous pourrez vous connecter dès que le compte sera activé.'
            : pending.message;
        showToast('Demande envoyée', icon: Symbols.check_circle_rounded);
        // Pas de PIN / download tant que la coop n’a pas validé.
        // offAllNamed : sort du stack activation (pas d’étape 3/4).
        SessionService.safeOffAllNamed(
          Routes.success,
          arguments: {
            'title': 'Demande envoyée à $coop',
            'sub': detail,
            'cta': 'Aller à la connexion',
            'route': Routes.phone,
            'args': {'mode': LoginMode.password},
            'showHome': false,
          },
        );
        return;
      }
      final user =
          await auth.signInTechnician(phone: phone.text, code: code.text);
      showToast('Connexion réussie', icon: Symbols.check_circle_rounded);
      await _finish(auth, user);
    } on ApiException catch (e) {
      _applyApiError(e);
    } finally {
      busy.value = false;
    }
  }

  Future<void> _finish(AuthService auth, AuthUser fromLogin) async {
    final me = await auth.me();
    if (me.role != AuthUser.technicianRole) {
      await Get.find<ApiClient>().clearTokens();
      _fail(
          'Ce parcours est réservé aux techniciens. Choisissez « Producteur » au démarrage.');
      return;
    }
    final session = Get.find<SessionService>();
    await session.setAppRole(AppRole.technician);
    if (reconnect) {
      if (session.activated.value && me.email == session.account.value.email) {
        await session.refreshMe();
        SessionService.safeOffAllNamed(Routes.shell);
        return;
      }
      await auth.logout();
      await session.revoke();
      reconnect = false;
      code.clear();
      revision.value++;
      _fail(
          'Ce téléphone était utilisé par un autre compte : il a été réinitialisé. Reconnectez-vous.');
      return;
    }
    session.signIn(TestAccount.fromUser(me, scoop: me.scoopName ?? ''),
        permissions: me.permissions);
    Get.toNamed(Routes.pinCreate);
  }

  @override
  void onClose() {
    _focusDisposed = true;
    // Détacher le focus avant dispose pour éviter
    // « FocusNode was used after being disposed » pendant le démontage GetX.
    for (final node in _focusNodes) {
      try {
        node.unfocus();
      } catch (_) {}
    }
    phone.dispose();
    code.dispose();
    confirm.dispose();
    first.dispose();
    last.dispose();
    email.dispose();
    password.dispose();
    final nodes = List<FocusNode>.from(_focusNodes);
    // GetX peut appeler onClose avant que les TextField aient détaché le nœud.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final node in nodes) {
        node.dispose();
      }
    });
    super.onClose();
  }
}

class PhoneView extends GetView<PhoneController> {
  const PhoneView({super.key});

  String _title(LoginMode mode) {
    if (controller.reconnect) return 'auth.tech.reconnect'.tr;
    return switch (mode) {
      LoginMode.first => 'auth.tech.register'.tr,
      LoginMode.password => 'auth.tech.password'.tr,
      LoginMode.email => 'auth.tech.email'.tr,
    };
  }

  String _hint(LoginMode mode) => switch (mode) {
        LoginMode.first => 'auth.tech.hintRegister'.tr,
        LoginMode.password => 'auth.tech.hintLogin'.tr,
        LoginMode.email => 'Un code de vérification arrive par e-mail.',
      };

  @override
  Widget build(BuildContext context) {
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
                      child: Obx(() {
                        final isRegister =
                            controller.mode.value == LoginMode.first;
                        final showBack = isRegister ||
                            (controller.modeLocked && !controller.reconnect);
                        return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              if (showBack)
                                TextButton.icon(
                                  onPressed: () => Get.back(),
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.white(.8),
                                    padding: EdgeInsets.zero,
                                  ),
                                  icon: const Icon(Symbols.arrow_back_rounded,
                                      size: 18),
                                  label: Text('common.back'.tr,
                                      style:
                                          jakarta(13, weight: FontWeight.w700)),
                                )
                              else
                                const StepLabel(1),
                              // Inscription ≠ parcours activation PIN (étapes 1–4).
                              if (!isRegister) const StepIndicator(step: 1),
                            ]);
                      }),
                    ),
                    const SizedBox(height: 20),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 100),
                      scale: .4,
                      curve: Curves.elasticOut,
                      duration: const Duration(milliseconds: 1100),
                      child: Obx(() => IconTile(
                          controller.mode.value == LoginMode.email
                              ? Symbols.mail_rounded
                              : Symbols.call_rounded,
                          size: 56,
                          radius: 18,
                          iconSize: 30,
                          fill: true)),
                    ),
                    const SizedBox(height: 20),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 180),
                      child: Obx(() => Text(_title(controller.mode.value),
                          style: display(30, color: Colors.white))),
                    ),
                    const SizedBox(height: 8),
                  ]),
            ),
          ),
          Expanded(
            child: RisingSheet(
              child: Obx(() {
                final mode = controller.mode.value;
                final c = controller;
                final theme = Theme.of(context);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: FillScroll(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (c.sessionBanner.value != null) ...[
                              _Banner(
                                message: c.sessionBanner.value,
                                hint: '',
                                tone: AuthBannerTone.waiting,
                              ),
                              const SizedBox(height: 14),
                            ],
                            if (!c.modeLocked &&
                                !c.reconnect &&
                                mode != LoginMode.email) ...[
                              _ModeSwitch(controller: c),
                              const SizedBox(height: 18),
                            ],
                            if (c.pendingMessage.value != null) ...[
                              _Banner(
                                  message: null,
                                  hint: c.pendingMessage.value!,
                                  tone: AuthBannerTone.info,
                                  success: true),
                              const SizedBox(height: 14),
                            ],
                            if (mode == LoginMode.email) ...[
                              const _FieldLabel('E-MAIL'),
                              const SizedBox(height: 10),
                              Shake(
                                  trigger: c.shake.value,
                                  child: _Field(
                                    controller: c.email,
                                    focus: c.emailFocus,
                                    hint: 'prenom.nom@cradesc.example',
                                    icon: Symbols.alternate_email_rounded,
                                    keyboard: TextInputType.emailAddress,
                                    onChanged: c.onChanged,
                                    onSubmitted: () =>
                                        c._requestFocus(c.passFocus),
                                  )),
                              const SizedBox(height: 16),
                              const _FieldLabel('MOT DE PASSE'),
                              const SizedBox(height: 10),
                              _Field(
                                controller: c.password,
                                focus: c.passFocus,
                                hint: 'Mot de passe',
                                obscure: c.hidden.value,
                                icon: Symbols.lock_rounded,
                                onChanged: c.onChanged,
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
                            ] else ...[
                              if (mode == LoginMode.first) ...[
                                Row(children: [
                                  Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          const _FieldLabel('PRÉNOM'),
                                          const SizedBox(height: 10),
                                          _Field(
                                            controller: c.first,
                                            focus: c.firstFocus,
                                            hint: 'Seydou',
                                            icon: Symbols.badge_rounded,
                                            onChanged: c.onChanged,
                                            onSubmitted: () =>
                                                c._requestFocus(c.lastFocus),
                                          ),
                                        ]),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          const _FieldLabel('NOM'),
                                          const SizedBox(height: 10),
                                          _Field(
                                            controller: c.last,
                                            focus: c.lastFocus,
                                            hint: 'Diop',
                                            icon: Symbols.badge_rounded,
                                            onChanged: c.onChanged,
                                            onSubmitted: () =>
                                                c._requestFocus(c.phoneFocus),
                                          ),
                                        ]),
                                  ),
                                ]),
                                const SizedBox(height: 16),
                                const _FieldLabel('SEXE'),
                                const SizedBox(height: 10),
                                Row(children: [
                                  for (final (label, value) in [
                                    ('Femme', 'F'),
                                    ('Homme', 'H'),
                                  ]) ...[
                                    if (value == 'H') const SizedBox(width: 10),
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () {
                                          c.sex.value = value;
                                          c.onChanged();
                                        },
                                        child: AnimatedContainer(
                                          duration: Motion.fast,
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 14),
                                          decoration: BoxDecoration(
                                            color: c.sex.value == value
                                                ? AppColors.forest
                                                : Colors.white,
                                            borderRadius:
                                                BorderRadius.circular(16),
                                            border: Border.all(
                                                color: AppColors.forest,
                                                width: 2),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(label,
                                              style: jakarta(14,
                                                  weight: FontWeight.w700,
                                                  color: c.sex.value == value
                                                      ? Colors.white
                                                      : AppColors.forest)),
                                        ),
                                      ),
                                    ),
                                  ],
                                ]),
                                const SizedBox(height: 16),
                              ],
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
                                    onSubmitted: () =>
                                        c._requestFocus(c.codeFocus),
                                  )),
                              if (mode == LoginMode.first) ...[
                                const SizedBox(height: 16),
                                if (c.loadingScoops.value)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 12),
                                    child: Center(
                                        child: CircularProgressIndicator(
                                            color: AppColors.forest)),
                                  )
                                else
                                  ChoiceField(
                                    label: 'COOPÉRATIVE',
                                    placeholder: c.scoops.isEmpty
                                        ? 'Aucune coopérative ouverte'
                                        : 'Choisir une coopérative',
                                    valueLabel: c.selectedScoopName,
                                    enabled: c.scoops.isNotEmpty,
                                    onTap: c.openScoopSheet,
                                  ),
                                if (c.organisations.length > 1) ...[
                                  const SizedBox(height: 16),
                                  ChoiceField(
                                    label: 'GIE (FACULTATIF)',
                                    placeholder: 'Aucun · toucher pour choisir',
                                    valueLabel: c.selectedOrgName ?? 'Aucun',
                                    onTap: c.openOrgSheet,
                                  ),
                                ],
                              ],
                              const SizedBox(height: 16),
                              _FieldLabel(mode == LoginMode.first
                                  ? 'CODE À 5 CHIFFRES'
                                  : 'CODE DE CONNEXION'),
                              const SizedBox(height: 10),
                              _Field(
                                controller: c.code,
                                focus: c.codeFocus,
                                hint: '48291',
                                icon: Symbols.pin_rounded,
                                keyboard: TextInputType.number,
                                obscure: c.hidden.value,
                                formatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(5),
                                ],
                                onChanged: c.onChanged,
                                onSubmitted: mode == LoginMode.first
                                    ? () => c._requestFocus(c.confirmFocus)
                                    : c.submit,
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
                              if (mode == LoginMode.first) ...[
                                const SizedBox(height: 16),
                                const _FieldLabel('CONFIRMER LE CODE'),
                                const SizedBox(height: 10),
                                _Field(
                                  controller: c.confirm,
                                  focus: c.confirmFocus,
                                  hint: 'Retapez le code',
                                  icon: Symbols.lock_rounded,
                                  keyboard: TextInputType.number,
                                  obscure: c.confirmHidden.value,
                                  formatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                    LengthLimitingTextInputFormatter(5),
                                  ],
                                  onChanged: c.onChanged,
                                  onSubmitted: c.submit,
                                  trailing: GestureDetector(
                                    onTap: c.confirmHidden.toggle,
                                    child: Sym(
                                        c.confirmHidden.value
                                            ? Symbols.visibility_rounded
                                            : Symbols.visibility_off_rounded,
                                        size: 22,
                                        color: AppColors.muted),
                                  ),
                                ),
                              ],
                            ],
                            const SizedBox(height: 14),
                            _Banner(
                              message: c.error.value,
                              hint: _hint(mode),
                              tone: c.error.value == null
                                  ? AuthBannerTone.info
                                  : c.bannerTone.value,
                              actionLabel: c.errorActionLabel.value,
                              onAction: c.errorAction,
                            ),
                            const Spacer(),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                    // CTA sticky — toujours visible hors du scroll.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
                      child: FadeSlideIn(
                        delay: const Duration(milliseconds: 600),
                        child: SwipeCta(
                          label: switch (mode) {
                            LoginMode.first => 'auth.tech.swipeRegister'.tr,
                            LoginMode.password => 'auth.tech.swipeLogin'.tr,
                            LoginMode.email => 'auth.tech.swipeOtp'.tr,
                          },
                          busyLabel:
                              mode == LoginMode.first ? 'Envoi…' : 'Connexion…',
                          onConfirm: c.busy.value ? null : c.submit,
                        ),
                      ),
                    ),
                    if (mode == LoginMode.password) ...[
                      const SizedBox(height: 4),
                      TextButton(
                        onPressed: c.goRegister,
                        child: Text(
                          'Créer un compte',
                          style: jakarta(14,
                              weight: FontWeight.w800, color: AppColors.forest),
                        ),
                      ),
                    ],
                    if (mode == LoginMode.first && !c.modeLocked) ...[
                      const SizedBox(height: 4),
                      TextButton(
                        onPressed: () => c.setMode(LoginMode.password),
                        child: Text(
                          'Se connecter',
                          style: jakarta(14,
                              weight: FontWeight.w800, color: AppColors.forest),
                        ),
                      ),
                    ],
                    if (kDebugMode) ...[
                      const SizedBox(height: 4),
                      Theme(
                        data: theme.copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: EdgeInsets.zero,
                          title: Text('Debug local',
                              style: jakarta(12,
                                  weight: FontWeight.w700,
                                  color: AppColors.muted)),
                          children: [
                            Text(
                              'PIN 1234 = déverrouillage seed uniquement (pas le code API à 5 chiffres).',
                              textAlign: TextAlign.center,
                              style: jakarta(11,
                                  color: AppColors.muted, height: 1.35),
                            ),
                            TextButton(
                              onPressed: c.enterLocalSeed,
                              child: Text(
                                'auth.tech.seed'.tr,
                                style: jakarta(13,
                                    weight: FontWeight.w700,
                                    color: AppColors.forest),
                              ),
                            ),
                            if (!c.modeLocked)
                              TextButton(
                                onPressed: () => c.setMode(LoginMode.email),
                                child: Text('auth.tech.byEmail'.tr,
                                    style: jakarta(12, color: AppColors.muted)),
                              ),
                          ],
                        ),
                      ),
                    ],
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

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.controller});
  final PhoneController controller;

  @override
  Widget build(BuildContext context) {
    Widget option(String label, LoginMode value) {
      final selected = controller.mode.value == value;
      return Expanded(
        child: GestureDetector(
          onTap: () => controller.setMode(value),
          child: AnimatedContainer(
            duration: Motion.fast,
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
                color: selected ? AppColors.forest : Colors.transparent,
                borderRadius: BorderRadius.circular(14)),
            alignment: Alignment.center,
            child: Text(label,
                textAlign: TextAlign.center,
                style: jakarta(12,
                    weight: FontWeight.w700,
                    color: selected ? Colors.white : AppColors.forest)),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
          color: AppColors.sage, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        option('S’inscrire', LoginMode.first),
        option('J’ai un compte', LoginMode.password),
      ]),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.message,
    required this.hint,
    this.success = false,
    this.tone = AuthBannerTone.info,
    this.actionLabel,
    this.onAction,
  });
  final String? message;
  final String hint;
  final bool success;
  final AuthBannerTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final hasMsg = message != null;
    final waiting = hasMsg && tone == AuthBannerTone.waiting;
    final bad = hasMsg && tone == AuthBannerTone.error;
    final bg = bad
        ? AppColors.redSoft
        : (waiting ? AppColors.amberSoft : AppColors.sage);
    final fg = bad
        ? AppColors.redInk
        : (waiting ? AppColors.amberInk : AppColors.forest);
    final icon = bad
        ? Symbols.error_rounded
        : (waiting
            ? Symbols.hourglass_top_rounded
            : (success ? Symbols.check_circle_rounded : Symbols.info_rounded));
    return AnimatedContainer(
      duration: Motion.medium,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Sym(icon, size: 20, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message ?? hint,
                  style: jakarta(13,
                      color: hasMsg ? fg : AppColors.inkSoft,
                      weight: hasMsg ? FontWeight.w700 : FontWeight.w500)),
            ),
          ]),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Pressable(
                onTap: onAction,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: fg.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(actionLabel!,
                      style: jakarta(12, weight: FontWeight.w800, color: fg)),
                ),
              ),
            ),
          ],
        ],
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
    // Retirer l’écoute avant que GetX ne dispose le FocusNode.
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
    } catch (_) {
      // FocusNode déjà disposé (course GetX onClose vs démontage).
    }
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
