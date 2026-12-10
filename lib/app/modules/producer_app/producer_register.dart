import 'dart:async';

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
import '../../widgets/animations.dart';
import '../../widgets/auth_form.dart';
import '../../widgets/buttons.dart';
import '../../widgets/choice_sheet.dart';
import '../../widgets/layout.dart';

/// Inscription producteur — même patterns auth que `phone.dart` mode first
/// (RisingSheet, AuthField, AuthInfoBanner, SwipeCta sticky).
class ProducerRegisterController extends GetxController {
  final phone = TextEditingController();
  final first = TextEditingController();
  final last = TextEditingController();
  final code = TextEditingController();
  final confirm = TextEditingController();

  final phoneFocus = FocusNode();
  final firstFocus = FocusNode();
  final lastFocus = FocusNode();
  final codeFocus = FocusNode();
  final confirmFocus = FocusNode();

  final hidden = true.obs;
  final confirmHidden = true.obs;
  final busy = false.obs;
  final error = RxnString();
  final errorActionLabel = RxnString();
  VoidCallback? errorAction;
  final bannerTone = AuthBannerTone.info.obs;
  final shake = 0.obs;
  final rev = 0.obs;
  final doneMessage = RxnString();
  final doneScoopName = ''.obs;

  final scoops = <PublicScoop>[].obs;
  final organisations = <PublicOrganisation>[].obs;
  final scoopId = ''.obs;
  final organisationId = ''.obs;
  final loadingScoops = false.obs;
  final sex = ''.obs;

  final _codeRe = RegExp(r'^\d{5}$');
  bool _focusDisposed = false;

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
    unawaited(_loadScoops());
  }

  Future<void> _loadScoops() async {
    loadingScoops.value = true;
    try {
      scoops.assignAll(await Get.find<AuthService>().listPublicScoops());
      if (scoops.isNotEmpty) {
        scoopId.value = scoops.first.id;
        await _loadOrgs();
      }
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

  void touch() {
    rev.value++;
    _clearError();
  }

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

  void _requestFocus(FocusNode node) {
    if (isClosed || _focusDisposed) return;
    node.requestFocus();
  }

  Future<void> chooseScoop(String? id) async {
    scoopId.value = id ?? '';
    await _loadOrgs();
    touch();
  }

  Future<void> openScoopSheet() async {
    if (scoops.isEmpty) {
      await _loadScoops();
      if (scoops.isEmpty) return;
    }
    final id = await showChoiceSheet(
      title: 'Choisir une coopérative',
      selectedId: scoopId.value.isEmpty ? null : scoopId.value,
      emptyHint: 'Aucune coopérative ouverte.',
      items: [for (final s in scoops) ChoiceItem(id: s.id, label: s.name)],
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
    touch();
  }

  Future<void> submit() async {
    if (busy.value) return;
    if (!valid) {
      if (!PhoneSn.isValid(phone.text)) {
        _fail('Numéro sénégalais invalide (ex. 77 123 45 67).');
      } else if (!_codeRe.hasMatch(code.text) || confirm.text != code.text) {
        _fail('Code à 5 chiffres, confirmé à l’identique.');
      } else if (scoopId.value.isEmpty) {
        _fail('Choisissez votre coopérative.',
            actionLabel: 'Choisir', action: openScoopSheet);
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
      doneScoopName.value = selectedScoopName ?? 'votre coopérative';
      doneMessage.value = pending.message.trim().isEmpty
          ? 'Un responsable doit valider votre demande avant la première connexion.'
          : pending.message;
      showToast('Demande envoyée', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      final pending = e.code == 'REGISTRATION_PENDING' ||
          e.code == 'PENDING_APPROVAL' ||
          e.code == 'ACCOUNT_PENDING';
      _fail(
        e.userMessage,
        shakeIt: !pending,
        tone: pending ? AuthBannerTone.waiting : AuthBannerTone.error,
        actionLabel: e.isNetwork
            ? 'Réessayer'
            : (pending ? 'Compris' : 'Changer de coop'),
        action: e.isNetwork
            ? () => unawaited(submit())
            : (pending ? _clearError : openScoopSheet),
      );
    } finally {
      busy.value = false;
    }
  }

  @override
  void onClose() {
    _focusDisposed = true;
    for (final n in [
      phoneFocus,
      firstFocus,
      lastFocus,
      codeFocus,
      confirmFocus,
    ]) {
      try {
        n.unfocus();
      } catch (_) {}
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
                      child: IconTile(Symbols.person_add_rounded,
                          size: 56, radius: 18, iconSize: 30, fill: true),
                    ),
                    const SizedBox(height: 20),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 180),
                      child: Text('Créer mon compte',
                          style: display(30, color: Colors.white)),
                    ),
                    const SizedBox(height: 8),
                  ]),
            ),
          ),
          Expanded(
            child: RisingSheet(
              child: Obx(() {
                if (c.doneMessage.value != null) {
                  final coop = c.doneScoopName.value;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: FillScroll(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                    color: AppColors.sage,
                                    borderRadius: BorderRadius.circular(20)),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('Demande envoyée à $coop',
                                          style: jakarta(18,
                                              weight: FontWeight.w800)),
                                      const SizedBox(height: 10),
                                      Text(c.doneMessage.value!,
                                          style: jakarta(14, height: 1.4)),
                                      const SizedBox(height: 12),
                                      Text(
                                          'Ensuite : attendez la validation d’un responsable de la coopérative, puis connectez-vous avec votre téléphone et votre code à 5 chiffres.',
                                          style: jakarta(13,
                                              color: AppColors.inkSoft,
                                              height: 1.4)),
                                    ]),
                              ),
                              const Spacer(),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
                        child: SwipeCta(
                          label: 'Glissez pour vous connecter',
                          onConfirm: () => Get.offNamed(Routes.producerLogin),
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: FillScroll(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const AuthFieldLabel('PRÉNOM'),
                                    const SizedBox(height: 10),
                                    AuthField(
                                      controller: c.first,
                                      focus: c.firstFocus,
                                      hint: 'Seydou',
                                      icon: Symbols.badge_rounded,
                                      onChanged: c.touch,
                                      onSubmitted: () =>
                                          c._requestFocus(c.lastFocus),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const AuthFieldLabel('NOM'),
                                    const SizedBox(height: 10),
                                    AuthField(
                                      controller: c.last,
                                      focus: c.lastFocus,
                                      hint: 'Diop',
                                      icon: Symbols.badge_rounded,
                                      onChanged: c.touch,
                                      onSubmitted: () =>
                                          c._requestFocus(c.phoneFocus),
                                    ),
                                  ],
                                ),
                              ),
                            ]),
                            const SizedBox(height: 16),
                            const AuthFieldLabel('SEXE'),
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
                                      c.touch();
                                    },
                                    child: AnimatedContainer(
                                      duration: Motion.fast,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      decoration: BoxDecoration(
                                        color: c.sex.value == value
                                            ? AppColors.forest
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                            color: AppColors.forest, width: 2),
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
                                onSubmitted: () => c._requestFocus(c.codeFocus),
                              ),
                            ),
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
                            const SizedBox(height: 16),
                            const AuthFieldLabel('CODE À 5 CHIFFRES'),
                            const SizedBox(height: 10),
                            AuthField(
                              controller: c.code,
                              focus: c.codeFocus,
                              hint: '48291',
                              icon: Symbols.pin_rounded,
                              obscure: c.hidden.value,
                              keyboard: TextInputType.number,
                              formatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(5),
                              ],
                              onChanged: c.touch,
                              onSubmitted: () =>
                                  c._requestFocus(c.confirmFocus),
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
                            const SizedBox(height: 16),
                            const AuthFieldLabel('CONFIRMER LE CODE'),
                            const SizedBox(height: 10),
                            AuthField(
                              controller: c.confirm,
                              focus: c.confirmFocus,
                              hint: 'Retapez le code',
                              icon: Symbols.lock_rounded,
                              obscure: c.confirmHidden.value,
                              keyboard: TextInputType.number,
                              formatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(5),
                              ],
                              onChanged: c.touch,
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
                            const SizedBox(height: 14),
                            AuthInfoBanner(
                              message: c.error.value,
                              hint:
                                  'Après inscription, la coopérative valide votre demande avant la première connexion.',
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
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
                      child: FadeSlideIn(
                        delay: Motion.stagger(3),
                        child: SwipeCta(
                          label: 'Glissez pour m’inscrire',
                          busyLabel: 'Envoi…',
                          onConfirm: c.busy.value ? null : c.submit,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Get.offNamed(Routes.producerLogin),
                      child: Text(
                        'Se connecter',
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
