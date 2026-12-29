import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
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
import '../../widgets/auth_form.dart';
import '../../widgets/auth_soft.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/buttons.dart';
import '../../widgets/choice_sheet.dart';
import '../../widgets/confirm_sheet.dart';
import '../../widgets/layout.dart';

import 'register_flow.dart';

part 'tech_login.dart';
part 'tech_register.dart';

/// - `first` : inscription (téléphone + code 5 chiffres + coopérative).
/// - `password` : connexion (téléphone + code 5 chiffres).
/// - `email` : parcours test e-mail + OTP.
enum LoginMode { first, password, email }

final _codeRe = RegExp(r'^\d{5}$');

class PhoneController extends GetxController with SoftRegisterFlow {
  final mode = LoginMode.first.obs;
  bool reconnect = false;
  bool modeLocked = false;

  @override
  final phone = TextEditingController();
  @override
  final code = TextEditingController();
  @override
  final confirm = TextEditingController();
  @override
  final first = TextEditingController();
  @override
  final last = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();

  @override
  final phoneFocus = FocusNode();
  @override
  final codeFocus = FocusNode();
  @override
  final confirmFocus = FocusNode();
  @override
  final firstFocus = FocusNode();
  @override
  final lastFocus = FocusNode();
  final emailFocus = FocusNode();
  final passFocus = FocusNode();

  /// Empêche requestFocus / unfocus / Listenable après [onClose].
  bool _focusDisposed = false;

  @override
  final hidden = true.obs;
  final revision = 0.obs;
  @override
  final error = RxnString();
  @override
  final shake = 0.obs;
  @override
  final busy = false.obs;
  final pendingMessage = RxnString();

  /// Bandeau session expirée — distinct de [error], ne disparaît pas à la frappe.
  final sessionBanner = RxnString();

  /// CTA métier sous le bandeau d’erreur (« Réessayer », « Changer de coop »…).
  @override
  final errorActionLabel = RxnString();
  @override
  VoidCallback? errorAction;
  @override
  final bannerTone = AuthBannerTone.info.obs;

  @override
  final scoops = <PublicScoop>[].obs;
  @override
  final organisations = <PublicOrganisation>[].obs;
  @override
  final scoopId = ''.obs;
  @override
  final organisationId = ''.obs;
  @override
  final loadingScoops = false.obs;

  /// `F` | `H` — obligatoire à l’inscription (spec application-mobile).
  @override
  final sex = ''.obs;

  @override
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
      // Aucune coopérative présélectionnée : la personne choisit elle-même.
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

  @override
  Future<void> chooseScoop(String? id) async {
    scoopId.value = id ?? '';
    await _loadOrgs();
    revision.value++;
  }

  Future<void> openScoopSheet() async {
    // Inscription : la coopérative se choisit sur son propre écran.
    if (mode.value == LoginMode.first) return backToCoop();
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

  @override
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
    resetStages();
    reconnect = false;
    modeLocked = false;
    sessionBanner.value = null;
    pendingMessage.value = null;
    _clearBusinessError();
    revision.value++;
  }

  /// Inscription ouverte depuis l’écran de connexion : le retour y ramène.
  bool cameFromLogin = false;

  /// Depuis la connexion / reconnexion, ouvrir l’inscription.
  void goRegister() {
    cameFromLogin = mode.value == LoginMode.password;
    setMode(LoginMode.first);
  }

  /// Depuis l’inscription, revenir à la connexion.
  void goLogin() {
    cameFromLogin = false;
    setMode(LoginMode.password);
  }

  /// Retour système / bouton retour de l’inscription.
  void registerBack() {
    if (stageBack()) return;
    if (cameFromLogin) goLogin();
  }

  // --- Contrat SoftRegisterFlow --------------------------------------------
  @override
  RxInt get formRev => revision;

  @override
  void touch() => onChanged();

  @override
  void clearAuthError() => _clearBusinessError();

  @override
  Future<void> reloadScoops() => _loadScoops();

  /// Champs remplis sur 7 (carte technicien en direct).
  int get filledCount {
    revision.value;
    return [
      first.text.trim().length >= 2,
      last.text.trim().length >= 2,
      sex.value == 'F' || sex.value == 'H',
      PhoneSn.isValid(phone.text),
      scoopId.value.isNotEmpty,
      _codeRe.hasMatch(code.text),
      _codeRe.hasMatch(confirm.text) && confirm.text == code.text,
    ].where((ok) => ok).length;
  }

  void onChanged() {
    revision.value++;
    // Ne pas effacer sessionBanner : bandeau session ≠ erreur de saisie.
    _clearBusinessError();
  }

  // --- Connexion : saisie guidée -------------------------------------------
  /// Numéro complet et code vide : on passe au code (le pavé téléphone n’a
  /// pas de touche « Suivant » sur iPhone).
  void onLoginPhoneTyped(String v) {
    onPhoneChanged(v);
    if (PhoneSn.isValid(phone.text) && code.text.isEmpty) {
      _requestFocus(codeFocus);
    }
  }

  /// 5ᵉ chiffre tapé : pas d’envoi automatique, on range le clavier pour
  /// dégager le bouton « Glissez pour vous connecter ».
  void onLoginCodeCompleted() {
    if (busy.value) return;
    if (!PhoneSn.isValid(phone.text)) {
      _fail('Vérifiez votre numéro (ex. 77 123 45 67).');
      return;
    }
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _clearBusinessError() {
    error.value = null;
    errorActionLabel.value = null;
    errorAction = null;
    bannerTone.value = AuthBannerTone.info;
  }

  @override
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
    // Build debug : la réponse brute de l'API est ajoutée au bandeau.
    if (!kReleaseMode) debugPrint('[API] ${e.debugLine}');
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
    if (e.isRetryable) {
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
    if (mode.value == LoginMode.password) {
      // Code refusé : les cases sont vidées, on invite à le retaper.
      _fail(e.userMessage, actionLabel: 'Retaper le code', action: () {
        _clearBusinessError();
        _requestFocus(codeFocus);
      });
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

  @override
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
      if (mode.value == LoginMode.password && !e.isRetryable) {
        code.clear();
        revision.value++;
      }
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
    // Saisies d'un autre technicien encore en file : jamais envoyées sous ce
    // compte, ni effacées sans le dire.
    final left = await session.technicianLeftovers();
    if (left.count > 0 && left.email != me.email) {
      final go = await confirmSheet(
        title: 'auth.otherAccountTitle'.tr,
        message: left.count == 1
            ? 'auth.otherAccountUnsentOne'.tr
            : 'auth.otherAccountUnsent'.trParams({'n': '${left.count}'}),
        confirmLabel: 'auth.otherAccountGo'.tr,
        icon: Symbols.warning_rounded,
        destructive: true,
      );
      await auth.logout();
      if (!go) {
        await Get.find<ApiClient>().clearTokens();
        _fail('auth.otherAccountKeep'.tr);
        return;
      }
      await session.revoke();
      reconnect = false;
      code.clear();
      revision.value++;
      _fail(
          'Ce téléphone était utilisé par un autre compte : il a été réinitialisé. Reconnectez-vous.');
      return;
    }
    await session.setAppRole(AppRole.technician);
    // Profil renvoyé par /me : affiché dans « Profil » et gardé chiffré.
    await session.saveProfile(me);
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
      } catch (_) {
        // Focus déjà détaché pendant le démontage.
      }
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

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Obx(() {
      final mode = c.mode.value;
      final canPop = Navigator.of(context).canPop();
      // Inscription en 3 écrans (`register_flow.dart`), connexion
      // (`tech_login.dart`) : même style, fondu court de l’une à l’autre.
      final Widget page = mode == LoginMode.first
          ? PopScope(
              canPop: !c.cameFromLogin && c.registerStage.value == 0,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) c.registerBack();
              },
              child: RegisterFlowPage(
                c: c,
                role: 'Technicien',
                intro: 'Créez votre compte en une minute. Votre coopérative '
                    'le valide, puis vous vous connectez.',
                onLogin: c.goLogin,
                onBack: c.cameFromLogin || c.registerStage.value > 0
                    ? c.registerBack
                    : (canPop ? Get.back : null),
              ),
            )
          : _TechLoginPage(c: c, onBack: canPop ? Get.back : null);
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child:
            KeyedSubtree(key: ValueKey(mode == LoginMode.first), child: page),
      );
    });
  }
}
