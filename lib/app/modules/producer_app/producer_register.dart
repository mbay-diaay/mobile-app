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
import '../../widgets/layout.dart';

class ProducerRegisterController extends GetxController {
  final phone = TextEditingController();
  final first = TextEditingController();
  final last = TextEditingController();
  final code = TextEditingController();
  final confirm = TextEditingController();
  final hidden = true.obs;
  final busy = false.obs;
  final error = RxnString();
  final shake = 0.obs;
  final rev = 0.obs;
  final doneMessage = RxnString();

  final scoops = <PublicScoop>[].obs;
  final organisations = <PublicOrganisation>[].obs;
  final scoopId = ''.obs;
  final organisationId = ''.obs;
  final loadingScoops = false.obs;
  final sex = ''.obs;

  final _codeRe = RegExp(r'^\d{5}$');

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
    } on ApiException catch (e) {
      error.value = e.userMessage;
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

  Future<void> chooseScoop(String? id) async {
    scoopId.value = id ?? '';
    await _loadOrgs();
    touch();
  }

  Future<void> submit() async {
    if (!valid || busy.value) {
      if (!PhoneSn.isValid(phone.text)) {
        error.value = 'Numéro sénégalais invalide (ex. 77 123 45 67).';
      } else if (!_codeRe.hasMatch(code.text) || confirm.text != code.text) {
        error.value = 'Code à 5 chiffres, confirmé à l’identique.';
      } else {
        error.value = 'Complétez tous les champs obligatoires.';
      }
      shake.value++;
      return;
    }
    busy.value = true;
    error.value = null;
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
      doneMessage.value = pending.message;
    } on ApiException catch (e) {
      error.value = e.userMessage;
      shake.value++;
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
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FadeSlideIn(
                    child: IconButton(
                      onPressed: Get.back,
                      icon: const Icon(Symbols.arrow_back_rounded,
                          color: Colors.white),
                    ),
                  ),
                  FadeSlideIn(
                    delay: Motion.stagger(0),
                    child: const IconTile(Symbols.person_add_rounded,
                        size: 56, radius: 18, iconSize: 30, fill: true),
                  ),
                  const SizedBox(height: 16),
                  FadeSlideIn(
                    delay: Motion.stagger(1),
                    child: Text('Créer mon compte',
                        style: display(28, color: Colors.white)),
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
          Expanded(
            child: RisingSheet(
              child: FillScroll(
                child: Obx(() {
                  if (c.doneMessage.value != null) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                              color: AppColors.sage,
                              borderRadius: BorderRadius.circular(18)),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Demande envoyée',
                                    style:
                                        jakarta(18, weight: FontWeight.w800)),
                                const SizedBox(height: 8),
                                Text(c.doneMessage.value!,
                                    style: jakarta(14, height: 1.4)),
                              ]),
                        ),
                        const Spacer(),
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
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                decoration: BoxDecoration(
                                  color: c.sex.value == value
                                      ? AppColors.forest
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: AppColors.forest, width: 1.5),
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
                      _label('COOPÉRATIVE *'),
                      const SizedBox(height: 8),
                      if (c.loadingScoops.value)
                        const Center(
                            child: CircularProgressIndicator(
                                color: AppColors.forest))
                      else if (c.scoops.isEmpty)
                        Text('Aucune coopérative ouverte.',
                            style: jakarta(13, color: AppColors.coral))
                      else
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          value:
                              c.scoopId.value.isEmpty ? null : c.scoopId.value,
                          decoration: _dec(),
                          items: [
                            for (final s in c.scoops)
                              DropdownMenuItem(
                                value: s.id,
                                child: Text(s.name,
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1),
                              ),
                          ],
                          onChanged: c.chooseScoop,
                        ),
                      if (c.organisations.length > 1) ...[
                        const SizedBox(height: 12),
                        _label('GIE (FACULTATIF)'),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: c.organisationId.value.isEmpty
                              ? null
                              : c.organisationId.value,
                          decoration: _dec(),
                          items: [
                            const DropdownMenuItem(
                                value: '',
                                child: Text('Aucun',
                                    overflow: TextOverflow.ellipsis)),
                            for (final o in c.organisations)
                              DropdownMenuItem(
                                value: o.id,
                                child: Text(o.name,
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1),
                              ),
                          ],
                          onChanged: (v) {
                            c.organisationId.value = v ?? '';
                            c.touch();
                          },
                        ),
                      ],
                      const SizedBox(height: 12),
                      _label('CODE À 5 CHIFFRES *'),
                      const SizedBox(height: 8),
                      _field(
                        c.code,
                        '48291',
                        Symbols.pin_rounded,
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
                      _label('CONFIRMER LE CODE *'),
                      const SizedBox(height: 8),
                      _field(c.confirm, 'Retapez le code', Symbols.lock_rounded,
                          obscure: true,
                          keyboard: TextInputType.number,
                          formatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(5),
                          ],
                          onChanged: (_) => c.touch()),
                      const SizedBox(height: 14),
                      _Banner(
                        message: c.error.value,
                        hint:
                            'Après inscription, la coopérative valide votre demande avant la première connexion.',
                      ),
                      const Spacer(),
                      FadeSlideIn(
                        delay: Motion.stagger(3),
                        child: SwipeCta(
                          label: 'Glissez pour m’inscrire',
                          busyLabel: 'Envoi…',
                          onConfirm: c.valid && !c.busy.value ? c.submit : null,
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _label(String t) => Text(t,
      style: jakarta(11,
          weight: FontWeight.w700, color: AppColors.muted, tracking: 0.08));

  InputDecoration _dec() => InputDecoration(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none),
      );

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
      Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.forest, width: 1.5),
        ),
        child: Row(children: [
          Sym(icon, size: 20, color: AppColors.forest),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: ctl,
              obscureText: obscure,
              keyboardType: keyboard,
              inputFormatters: formatters,
              onChanged: onChanged,
              style: jakarta(15, weight: FontWeight.w700),
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: hint,
                hintStyle: jakarta(14, color: AppColors.muted),
              ),
            ),
          ),
          if (trailing != null) trailing,
        ]),
      );
}

class _Banner extends StatelessWidget {
  const _Banner({required this.message, required this.hint});
  final String? message;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final bad = message != null;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: bad ? AppColors.redSoft : AppColors.sage,
          borderRadius: BorderRadius.circular(14)),
      child: Text(message ?? hint,
          style: jakarta(12,
              color: bad ? AppColors.redInk : AppColors.inkSoft,
              weight: bad ? FontWeight.w700 : FontWeight.w500)),
    );
  }
}
