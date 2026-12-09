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
import '../../widgets/buttons.dart';
import '../../widgets/choice_sheet.dart';
import '../../widgets/layout.dart';

class ProducerRegisterController extends GetxController {
  final phone = TextEditingController();
  final first = TextEditingController();
  final last = TextEditingController();
  final code = TextEditingController();
  final confirm = TextEditingController();
  final hidden = true.obs;
  /// Masquage indépendant du champ « confirmer le code » (comme tech).
  final confirmHidden = true.obs;
  final busy = false.obs;
  final error = RxnString();
  final errorActionLabel = RxnString();
  VoidCallback? errorAction;
  final waiting = false.obs;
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
        first.text.trim().isNotEmpty &&
        last.text.trim().isNotEmpty &&
        (sex.value == 'F' || sex.value == 'H') &&
        _codeRe.hasMatch(code.text) &&
        confirm.text == code.text &&
        scoopId.value.isNotEmpty;
  }

  void _clearError() {
    error.value = null;
    errorActionLabel.value = null;
    errorAction = null;
    waiting.value = false;
  }

  void touch() {
    rev.value++;
    _clearError();
  }

  void _fail(String message,
      {bool shakeIt = true,
      bool isWaiting = false,
      String? actionLabel,
      VoidCallback? action}) {
    error.value = message;
    waiting.value = isWaiting;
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
    if (!valid || busy.value) {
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
        isWaiting: pending,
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
    phone.dispose();
    first.dispose();
    last.dispose();
    code.dispose();
    confirm.dispose();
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
                ],
              ),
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
                      SwipeCta(
                        label: 'Glissez pour vous connecter',
                        onConfirm: () => Get.offNamed(Routes.producerLogin),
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
                            _label('TÉLÉPHONE *'),
                            const SizedBox(height: 8),
                            Shake(
                              trigger: c.shake.value,
                              child: _field(
                                c.phone,
                                '77 123 45 67',
                                Symbols.call_rounded,
                                keyboard: TextInputType.phone,
                                onChanged: c.onPhoneChanged,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(children: [
                              Expanded(
                                  child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _label('PRÉNOM *'),
                                  const SizedBox(height: 8),
                                  _field(c.first, null, Symbols.badge_rounded,
                                      onChanged: (_) => c.touch()),
                                ],
                              )),
                              const SizedBox(width: 10),
                              Expanded(
                                  child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _label('NOM *'),
                                  const SizedBox(height: 8),
                                  _field(c.last, null, Symbols.badge_rounded,
                                      onChanged: (_) => c.touch()),
                                ],
                              )),
                            ]),
                            const SizedBox(height: 12),
                            _label('SEXE *'),
                            const SizedBox(height: 8),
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
                                            color: AppColors.forest,
                                            width: 1.5),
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
                            const SizedBox(height: 12),
                            if (c.loadingScoops.value)
                              const Center(
                                  child: CircularProgressIndicator(
                                      color: AppColors.forest))
                            else
                              ChoiceField(
                                label: 'COOPÉRATIVE *',
                                placeholder: c.scoops.isEmpty
                                    ? 'Aucune coopérative ouverte'
                                    : 'Choisir une coopérative',
                                valueLabel: c.selectedScoopName,
                                enabled: c.scoops.isNotEmpty,
                                onTap: c.openScoopSheet,
                              ),
                            if (c.organisations.length > 1) ...[
                              const SizedBox(height: 12),
                              ChoiceField(
                                label: 'GIE (FACULTATIF)',
                                placeholder: 'Aucun · toucher pour choisir',
                                valueLabel: c.selectedOrgName ?? 'Aucun',
                                onTap: c.openOrgSheet,
                              ),
                            ],
                            const SizedBox(height: 12),
                            const _FieldLabel('CODE À 5 CHIFFRES *'),
                            const SizedBox(height: 10),
                            _AuthField(
                              controller: c.code,
                              hint: '48291',
                              icon: Symbols.pin_rounded,
                              obscure: c.hidden.value,
                              keyboard: TextInputType.number,
                              formatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(5),
                              ],
                              onChanged: (_) => c.touch(),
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
                            const SizedBox(height: 12),
                            const _FieldLabel('CONFIRMER LE CODE *'),
                            const SizedBox(height: 10),
                            _AuthField(
                              controller: c.confirm,
                              hint: 'Retapez le code',
                              icon: Symbols.lock_rounded,
                              obscure: c.confirmHidden.value,
                              keyboard: TextInputType.number,
                              formatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(5),
                              ],
                              onChanged: (_) => c.touch(),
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
                            _Banner(
                              message: c.error.value,
                              hint:
                                  'Après inscription, la coopérative valide votre demande avant la première connexion.',
                              waiting: c.waiting.value,
                              actionLabel: c.errorActionLabel.value,
                              onAction: c.errorAction,
                            ),
                            const SizedBox(height: 20),
                            FadeSlideIn(
                              delay: Motion.stagger(3),
                              child: SwipeCta(
                                label: 'Glissez pour m’inscrire',
                                busyLabel: 'Envoi…',
                                onConfirm:
                                    c.valid && !c.busy.value ? c.submit : null,
                              ),
                            ),
                          ],
                        ),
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

  Widget _label(String t) => _FieldLabel(t);

  Widget _field(
    TextEditingController ctl,
    String? hint,
    IconData icon, {
    bool obscure = false,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
    ValueChanged<String>? onChanged,
    Widget? trailing,
  }) =>
      _AuthField(
        controller: ctl,
        hint: hint,
        icon: icon,
        obscure: obscure,
        keyboard: keyboard,
        formatters: formatters,
        onChanged: onChanged,
        trailing: trailing,
      );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: jakarta(11,
          weight: FontWeight.w700, tracking: .06, color: AppColors.muted));
}

/// Champ aligné login tech / producteur (bordure forêt + halo focus).
class _AuthField extends StatefulWidget {
  const _AuthField({
    required this.controller,
    required this.icon,
    this.hint,
    this.obscure = false,
    this.keyboard,
    this.formatters,
    this.onChanged,
    this.trailing,
  });

  final TextEditingController controller;
  final IconData icon;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final Widget? trailing;

  @override
  State<_AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<_AuthField> {
  late final FocusNode _focus = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!mounted) return;
    final next = _focus.hasFocus;
    if (next != _focused) setState(() => _focused = next);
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
            focusNode: _focus,
            obscureText: widget.obscure,
            keyboardType: widget.keyboard,
            inputFormatters: widget.formatters,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: widget.onChanged,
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
  const _Banner({
    required this.message,
    required this.hint,
    this.waiting = false,
    this.actionLabel,
    this.onAction,
  });
  final String? message;
  final String hint;
  final bool waiting;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final has = message != null;
    final bad = has && !waiting;
    final bg = bad
        ? AppColors.redSoft
        : (waiting ? AppColors.amberSoft : AppColors.sage);
    final fg = bad
        ? AppColors.redInk
        : (waiting ? AppColors.amberInk : AppColors.inkSoft);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message ?? hint,
              style: jakarta(12,
                  color: fg, weight: has ? FontWeight.w700 : FontWeight.w500)),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Pressable(
                onTap: onAction,
                child: Text(actionLabel!,
                    style: jakarta(12, weight: FontWeight.w800, color: fg)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
