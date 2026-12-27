import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/phone_sn.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/session_service.dart';
import '../../widgets/auth_form.dart';
import '../../widgets/layout.dart';
import '../activation/register_flow.dart';

/// Inscription producteur — mêmes 3 écrans que le technicien
/// (`register_flow.dart` : vous → coopérative → code secret), puis un écran
/// « Demande envoyée » dans le même style.
class ProducerRegisterController extends GetxController with SoftRegisterFlow {
  @override
  final phone = TextEditingController();
  @override
  final first = TextEditingController();
  @override
  final last = TextEditingController();
  @override
  final code = TextEditingController();
  @override
  final confirm = TextEditingController();

  @override
  final phoneFocus = FocusNode();
  @override
  final firstFocus = FocusNode();
  @override
  final lastFocus = FocusNode();
  @override
  final codeFocus = FocusNode();
  @override
  final confirmFocus = FocusNode();

  @override
  final hidden = true.obs;
  @override
  final busy = false.obs;
  @override
  final error = RxnString();
  @override
  final errorActionLabel = RxnString();
  @override
  VoidCallback? errorAction;
  @override
  final bannerTone = AuthBannerTone.info.obs;
  @override
  final shake = 0.obs;
  final rev = 0.obs;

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
  @override
  final sex = ''.obs;

  final _codeRe = RegExp(r'^\d{5}$');

  @override
  RxInt get formRev => rev;

  @override
  String? get selectedScoopName {
    final id = scoopId.value;
    if (id.isEmpty) return null;
    for (final s in scoops) {
      if (s.id == id) return s.name;
    }
    return null;
  }

  @override
  void onInit() {
    super.onInit();
    unawaited(_loadScoops());
  }

  Future<void> _loadScoops() async {
    loadingScoops.value = true;
    try {
      scoops.assignAll(await Get.find<AuthService>().listPublicScoops());
      // Aucune coopérative présélectionnée : la personne choisit elle-même.
      _clearError();
    } on ApiException catch (e) {
      _fail(e.userMessage,
          actionLabel: 'Réessayer', action: () => unawaited(_loadScoops()));
    } finally {
      loadingScoops.value = false;
    }
  }

  Future<void> _loadOrgs() async {
    final id = scoopId.value;
    if (id.isEmpty) return;
    try {
      organisations
          .assignAll(await Get.find<AuthService>().listPublicOrganisations(id));
      organisationId.value = '';
    } catch (_) {
      organisations.clear();
    }
  }

  @override
  Future<void> reloadScoops() => _loadScoops();

  @override
  bool get valid {
    rev.value;
    return PhoneSn.isValid(phone.text) &&
        first.text.trim().length >= 2 &&
        last.text.trim().length >= 2 &&
        (sex.value == 'F' || sex.value == 'H') &&
        _codeRe.hasMatch(code.text) &&
        confirm.text == code.text &&
        scoopId.value.isNotEmpty;
  }

  void _clearError() {
    error.value = null;
    errorActionLabel.value = null;
    errorAction = null;
    bannerTone.value = AuthBannerTone.info;
  }

  @override
  void touch() {
    rev.value++;
    _clearError();
  }

  @override
  void clearAuthError() => _clearError();

  void _fail(String message,
      {bool shakeIt = true,
      AuthBannerTone tone = AuthBannerTone.error,
      String? actionLabel,
      VoidCallback? action}) {
    error.value = message;
    bannerTone.value = tone;
    errorActionLabel.value = actionLabel;
    errorAction = action;
    if (shakeIt) {
      HapticFeedback.heavyImpact();
      shake.value++;
    }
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
    touch();
  }

  @override
  Future<void> chooseScoop(String? id) async {
    scoopId.value = id ?? '';
    await _loadOrgs();
    touch();
  }

  @override
  Future<void> submit() async {
    if (busy.value) return;
    if (!valid) {
      if (!PhoneSn.isValid(phone.text)) {
        _fail('Numéro sénégalais invalide (ex. 77 123 45 67).');
      } else if (!_codeRe.hasMatch(code.text) || confirm.text != code.text) {
        _fail('Code à 5 chiffres, confirmé à l’identique.');
      } else if (scoopId.value.isEmpty) {
        _fail('Choisissez votre coopérative.',
            actionLabel: 'Choisir', action: backToCoop);
      } else {
        _fail('Complétez tous les champs obligatoires.');
      }
      return;
    }
    busy.value = true;
    _clearError();
    try {
      final pending = await Get.find<AuthService>().registerProducer(
        phone: phone.text,
        code: code.text,
        firstName: first.text,
        lastName: last.text,
        scoopId: scoopId.value,
        organisationId:
            organisationId.value.isEmpty ? null : organisationId.value,
        sex: sex.value,
      );
      final coop = selectedScoopName ?? 'votre coopérative';
      final detail = pending.message.trim().isEmpty
          ? 'Un responsable doit valider votre demande avant la première '
              'connexion. Vous pourrez vous connecter dès que le compte sera '
              'activé.'
          : pending.message;
      showToast('Demande envoyée', icon: Symbols.check_circle_rounded);
      // Même écran de réussite (vert) que l’inscription technicien.
      SessionService.safeOffAllNamed(
        Routes.success,
        arguments: {
          'title': 'Demande envoyée à $coop',
          'sub': detail,
          'cta': 'Aller à la connexion',
          'route': Routes.producerLogin,
          'showHome': false,
        },
      );
    } on ApiException catch (e) {
      final pending = e.code == 'REGISTRATION_PENDING' ||
          e.code == 'PENDING_APPROVAL' ||
          e.code == 'ACCOUNT_PENDING';
      _fail(
        e.userMessage,
        shakeIt: !pending,
        tone: pending ? AuthBannerTone.waiting : AuthBannerTone.error,
        actionLabel: e.isRetryable
            ? 'Réessayer'
            : (pending ? 'Compris' : 'Changer de coop'),
        action: e.isRetryable
            ? () => unawaited(submit())
            : (pending ? _clearError : backToCoop),
      );
    } finally {
      busy.value = false;
    }
  }

  @override
  void onClose() {
    for (final n in [
      phoneFocus,
      firstFocus,
      lastFocus,
      codeFocus,
      confirmFocus,
    ]) {
      try {
        n.unfocus();
      } catch (_) {
        // Focus déjà détaché pendant le démontage.
      }
    }
    phone.dispose();
    first.dispose();
    last.dispose();
    code.dispose();
    confirm.dispose();
    final nodes = [
      phoneFocus,
      firstFocus,
      lastFocus,
      codeFocus,
      confirmFocus,
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final n in nodes) {
        n.dispose();
      }
    });
    super.onClose();
  }
}

class ProducerRegisterView extends GetView<ProducerRegisterController> {
  const ProducerRegisterView({super.key});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Obx(() {
      final stage = c.registerStage.value;
      final canPop = Navigator.of(context).canPop();
      return PopScope(
        canPop: stage == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) c.stageBack();
        },
        child: RegisterFlowPage(
          c: c,
          role: 'Producteur',
          intro: 'Créez votre compte en une minute. Votre coopérative le '
              'valide, puis vous suivez vos parcelles.',
          onLogin: () => Get.offNamed(Routes.producerLogin),
          onBack: stage > 0 ? () => c.stageBack() : (canPop ? Get.back : null),
        ),
      );
    });
  }
}
