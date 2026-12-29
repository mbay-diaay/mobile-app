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
import '../../services/account_service.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/offline.dart';
import '../../services/outbox_service.dart';
import '../../services/partial_patch.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/auth_form.dart'
    show AuthBannerTone, AuthInfoBanner, SenegalFlag;
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';

/// Modifier son profil (`PATCH /me`) : nom, téléphone, sexe, âge.
///
/// Style « réglages » (pas celui de l'inscription) : en-tête forêt avec un
/// grand avatar qui suit la saisie, une carte blanche de lignes éditables sur
/// place, un sélecteur Femme / Homme, un compteur pour l'âge, et le bouton à
/// glisser fixé en bas, actif seulement quand quelque chose a changé.
class EditProfileView extends StatefulWidget {
  const EditProfileView({super.key});

  @override
  State<EditProfileView> createState() => _EditProfileViewState();
}

class _EditProfileViewState extends State<EditProfileView> {
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _phone = TextEditingController();
  final _firstFocus = FocusNode();
  final _lastFocus = FocusNode();
  final _phoneFocus = FocusNode();
  String _sex = '';
  int? _age;

  /// Date de naissance saisie (JJ / MM / AAAA) → âge calculé et envoyé.
  final _day = TextEditingController();
  final _month = TextEditingController();
  final _year = TextEditingController();
  final _dayFocus = FocusNode();
  final _monthFocus = FocusNode();
  final _yearFocus = FocusNode();
  String _birth0 = '';

  // Valeurs de départ, pour savoir si quelque chose a changé.
  late final String _first0;
  late final String _last0;
  late final String _phone0;
  late final String _sex0;
  late final int? _age0;

  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final me = Get.find<SessionService>().profile.value;
    // L'API garde un seul « name » : le dernier mot est le nom, le reste le
    // prénom (« Mame Diarra Ndiaye » → Mame Diarra / Ndiaye).
    final parts = (me?.name ?? '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    _first.text = parts.length > 1
        ? parts.sublist(0, parts.length - 1).join(' ')
        : (parts.isEmpty ? '' : parts.first);
    _last.text = parts.length > 1 ? parts.last : '';
    var d = (me?.phone ?? '').replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('221') && d.length > 9) d = d.substring(3);
    _phone.text = PhoneSn.format(d);
    _sex = me?.sex ?? '';
    _age = (me?.age ?? 0) > 0 ? me!.age : null;
    _first0 = _first.text;
    _last0 = _last.text;
    _phone0 = _phone.text;
    _sex0 = _sex;
    _age0 = _age;
    unawaited(_loadBirth());
  }

  Future<void> _loadBirth() async {
    final d = await Get.find<SessionService>().readBirthDate();
    if (d == null || !mounted) return;
    setState(() {
      _day.text = d.day.toString().padLeft(2, '0');
      _month.text = d.month.toString().padLeft(2, '0');
      _year.text = '${d.year}';
      _birth0 = _birthKey;
    });
  }

  String get _birthKey => '${_day.text}/${_month.text}/${_year.text}';
  bool get _birthEmpty =>
      _day.text.isEmpty && _month.text.isEmpty && _year.text.isEmpty;

  /// Date saisie si elle est complète et réelle (pas de 31/02), sinon null.
  DateTime? get _birth {
    final d = int.tryParse(_day.text),
        m = int.tryParse(_month.text),
        y = int.tryParse(_year.text);
    if (d == null || m == null || y == null || _year.text.length != 4) {
      return null;
    }
    final dt = DateTime(y, m, d);
    if (dt.day != d || dt.month != m || dt.year != y) return null;
    return dt;
  }

  /// Âge révolu à aujourd'hui.
  static int _ageAt(DateTime birth) {
    final now = DateTime.now();
    var a = now.year - birth.year;
    if (now.month < birth.month ||
        (now.month == birth.month && now.day < birth.day)) {
      a--;
    }
    return a;
  }

  /// Âge calculé (null si la date est vide ou invalide).
  int? get _birthAge => _birth == null ? null : _ageAt(_birth!);

  bool get _birthOk {
    if (_birthEmpty) return true;
    final a = _birthAge;
    return a != null && a >= 15 && a <= 110;
  }

  @override
  void dispose() {
    _day.dispose();
    _month.dispose();
    _year.dispose();
    _dayFocus.dispose();
    _monthFocus.dispose();
    _yearFocus.dispose();
    _first.dispose();
    _last.dispose();
    _phone.dispose();
    _firstFocus.dispose();
    _lastFocus.dispose();
    _phoneFocus.dispose();
    super.dispose();
  }

  String get _fullName => '${_first.text.trim()} ${_last.text.trim()}'.trim();
  bool get _nameOk =>
      _first.text.trim().length >= 2 && _last.text.trim().length >= 2;
  bool get _phoneOk =>
      _phone.text.trim().isEmpty || PhoneSn.isValid(_phone.text);
  bool get _dirty =>
      _first.text.trim() != _first0.trim() ||
      _last.text.trim() != _last0.trim() ||
      _phone.text != _phone0 ||
      _sex != _sex0 ||
      _birthKey != _birth0 && !_birthEmpty;

  String? get _problem {
    if (!_nameOk) {
      return 'Indiquez votre prénom et votre nom (2 caractères minimum).';
    }
    if (!_phoneOk) return 'Numéro sénégalais invalide (ex. 77 123 45 67).';
    if (!_birthOk) {
      return _birth == null
          ? 'Date de naissance incomplète ou invalide (JJ / MM / AAAA).'
          : 'Âge calculé hors limites (15 à 110 ans).';
    }
    if (!_dirty) return 'Modifiez une information pour enregistrer.';
    return null;
  }

  void _changed() => setState(() => _error = null);

  String get _initials {
    final parts =
        _fullName.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _save() async {
    if (_busy || _problem != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final own = buildProfilePatch(
        name0: '${_first0.trim()} ${_last0.trim()}'.trim(),
        name: _fullName,
        phone0: _phone0,
        phone: _phone.text,
        sex0: _sex0,
        sex: _sex,
        age0: _age0,
        age: (_birthKey != _birth0 && !_birthEmpty)
            ? (_birthAge ?? _age)
            : _age0,
      );
      var body = own;
      if (Get.isRegistered<OutboxService>()) {
        try {
          final open =
              await Get.find<OutboxService>().openPayload('profile-patch');
          if (open?['body'] is Map) {
            body = mergePatchBodies(
                Map<String, dynamic>.from(open!['body'] as Map), body);
          }
        } catch (_) {}
      }
      final session = Get.find<SessionService>();
      final birth = _birth;
      if (body.isEmpty) {
        // Même âge (ex. 12/03 → 14/03) : rien à envoyer, la date reste sur le téléphone.
        if (birth != null) await session.saveBirthDate(birth);
        HapticFeedback.mediumImpact();
        if (!mounted) return;
        Get.back();
        showToast('Date de naissance enregistrée',
            icon: Symbols.check_circle_rounded);
        return;
      }
      const mutationId = 'profile-patch';
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId: mutationId,
          entity: 'http',
          operation: 'patch',
          // Cette saisie seule : la file y ajoute ce qui attend déjà.
          payload: {'method': 'PATCH', 'path': '/me', 'body': own},
        );
      }
      final current = session.profile.value;
      if (current != null) {
        await session.saveProfile(AuthUser(
          id: current.id,
          email: current.email,
          name: _fullName,
          role: current.role,
          scoopId: current.scoopId,
          scoopName: current.scoopName,
          permissions: current.permissions,
          phone: body['phone'] as String? ?? current.phone,
          sex: body['sex'] as String? ?? current.sex,
          age: body['age'] as int? ?? current.age,
        ));
      }
      if (birth != null) {
        await session.saveBirthDate(birth);
      }
      var kept = appOffline;
      if (!kept) {
        try {
          // Après un envoi de la file en cours, avec toutes les saisies en attente.
          if (Get.isRegistered<OutboxService>()) {
            await Get.find<OutboxService>().sendOpen(mutationId, (open) async {
              await Get.find<AccountService>().patchMe(open['body'] is Map
                  ? Map<String, dynamic>.from(open['body'] as Map)
                  : body);
            });
          } else {
            await Get.find<AccountService>().patchMe(body);
          }
          await session.loadProfile();
        } on ApiException catch (e) {
          if (!e.isRetryable) {
            // Refusée : le profil reprend son état d'avant cette saisie.
            if (current != null && OutboxService.isRefusal(e)) {
              await session.saveProfile(current);
            }
            rethrow;
          }
          kept = true;
        }
      }
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      Get.back();
      showToast(kept ? 'offline.kept'.tr : 'Profil mis à jour',
          icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.userMessage;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    final me = s.profile.value;
    final role = (me?.role ?? '') == AuthUser.producerRole ||
            s.appRole.value == AppRole.producer
        ? 'Producteur'
        : 'Technicien';
    final coop = me?.scoopName ?? s.scoop;
    final problem = _problem;

    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: Column(children: [
            // En-tête : retour, titre, avatar qui suit le nom saisi.
            DarkHeader(
              padding: const EdgeInsets.fromLTRB(16, 6, 20, 26),
              child: Column(children: [
                Row(children: [
                  _HeaderButton(onTap: Get.back),
                  const SizedBox(width: 12),
                  Text('Mon profil',
                      style: jakarta(17,
                          weight: FontWeight.w800, color: Colors.white)),
                ]),
                const SizedBox(height: 22),
                FadeSlideIn(
                  scale: .4,
                  offset: Offset.zero,
                  curve: Curves.elasticOut,
                  duration: const Duration(milliseconds: 1000),
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: AppColors.lime,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    alignment: Alignment.center,
                    child: AnimatedSwitcher(
                      duration: Motion.fast,
                      child: Text(_initials,
                          key: ValueKey(_initials),
                          style: jakarta(30,
                              weight: FontWeight.w800,
                              color: AppColors.forest)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _fullName.isEmpty ? 'Votre nom' : _fullName,
                  textAlign: TextAlign.center,
                  style: display(22, color: Colors.white, height: 1.1),
                ),
                const SizedBox(height: 4),
                Text(coop.isEmpty ? role : '$role · $coop',
                    style: jakarta(12, color: AppColors.white(.7))),
              ]),
            ),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                    16, 20, 16, 24 + MediaQuery.paddingOf(context).bottom),
                children: [
                  const _Caption('Identité'),
                  _Card(children: [
                    _EditRow(
                      icon: Symbols.person_rounded,
                      label: 'Prénom',
                      child: TextField(
                        controller: _first,
                        focusNode: _firstFocus,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.givenName],
                        style: _valueStyle,
                        decoration: _inputDecoration('Seydou'),
                        onChanged: (_) => _changed(),
                        onSubmitted: (_) => _lastFocus.requestFocus(),
                      ),
                    ),
                    _EditRow(
                      icon: Symbols.badge_rounded,
                      label: 'Nom',
                      child: TextField(
                        controller: _last,
                        focusNode: _lastFocus,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.familyName],
                        style: _valueStyle,
                        decoration: _inputDecoration('Diop'),
                        onChanged: (_) => _changed(),
                        onSubmitted: (_) => _phoneFocus.requestFocus(),
                      ),
                    ),
                    _EditRow(
                      icon: Symbols.call_rounded,
                      label: 'Téléphone',
                      last: true,
                      child: Row(children: [
                        const SenegalFlag(width: 20),
                        const SizedBox(width: 6),
                        Text('+221',
                            style: jakarta(15,
                                weight: FontWeight.w800,
                                color: AppColors.muted)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _phone,
                            focusNode: _phoneFocus,
                            keyboardType: TextInputType.phone,
                            style: _valueStyle,
                            decoration: _inputDecoration('77 123 45 67'),
                            onChanged: (v) {
                              final f = PhoneSn.format(v);
                              if (f != _phone.text) {
                                _phone.value = TextEditingValue(
                                  text: f,
                                  selection:
                                      TextSelection.collapsed(offset: f.length),
                                );
                              }
                              if (PhoneSn.isValid(_phone.text)) {
                                _phoneFocus.unfocus();
                              }
                              _changed();
                            },
                          ),
                        ),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 22),
                  const _Caption('Sexe'),
                  SegmentedPill(
                    labels: const ['Femme', 'Homme'],
                    index: _sex == 'F' ? 0 : (_sex == 'H' ? 1 : -1),
                    fontSize: 14,
                    vPad: 14,
                    dark: true,
                    onChanged: (i) {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _sex = i == 0 ? 'F' : 'H';
                        _error = null;
                      });
                    },
                  ),
                  const SizedBox(height: 22),
                  const _Caption('Date de naissance'),
                  _BirthDateField(
                    day: _day,
                    month: _month,
                    year: _year,
                    dayFocus: _dayFocus,
                    monthFocus: _monthFocus,
                    yearFocus: _yearFocus,
                    age: _birthAge,
                    currentAge: _age0,
                    invalid: !_birthEmpty && !_birthOk,
                    onChanged: _changed,
                  ),
                  const SizedBox(height: 22),
                  const _Caption('Géré par votre coopérative'),
                  _Card(children: [
                    _InfoRow(
                        icon: Symbols.work_rounded, label: 'Rôle', value: role),
                    _InfoRow(
                      icon: Symbols.apartment_rounded,
                      label: 'Coopérative',
                      value: coop.isEmpty ? '—' : coop,
                    ),
                    if (me?.hasRealEmail ?? false)
                      _InfoRow(
                          icon: Symbols.alternate_email_rounded,
                          label: 'E-mail',
                          value: me!.email),
                    if (role == 'Producteur')
                      _InfoRow(
                        icon: Symbols.id_card_rounded,
                        label: 'CNI, village, GIE',
                        value: 'Ma fiche producteur',
                        onTap: () => Get.toNamed(Routes.accountFiche),
                        last: true,
                      )
                    else
                      const _InfoRow(
                        icon: Symbols.id_card_rounded,
                        label: 'Changement de coopérative',
                        value: 'Voir avec votre gestionnaire',
                        last: true,
                      ),
                  ]),
                  if (_error != null) ...[
                    const SizedBox(height: 18),
                    AuthInfoBanner(
                      message: _error,
                      hint: '',
                      tone: AuthBannerTone.error,
                    ),
                  ],
                  // Bouton dans la page, à la suite des champs.
                  const SizedBox(height: 26),
                  SwipeCta.dark(
                    label: 'Glissez pour enregistrer',
                    busyLabel: 'Enregistrement…',
                    onConfirm: problem == null && !_busy ? _save : null,
                  ),
                  AnimatedSize(
                    duration: Motion.medium,
                    curve: Motion.smooth,
                    child: problem == null || _busy
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(problem,
                                textAlign: TextAlign.center,
                                style: jakarta(12.5,
                                    weight: FontWeight.w600,
                                    color: AppColors.muted)),
                          ),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }

  TextStyle get _valueStyle =>
      jakarta(16, weight: FontWeight.w700, color: AppColors.ink);

  InputDecoration _inputDecoration(String hint) => InputDecoration(
        isDense: true,
        border: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 4),
        hintText: hint,
        hintStyle: jakarta(16, weight: FontWeight.w600, color: AppColors.faint),
      );
}

/// Petit titre de section en capitales.
class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 8),
        child: Text(text.toUpperCase(),
            style: mono(10.5, weight: FontWeight.w700, color: AppColors.muted)),
      );
}

/// Carte blanche qui groupe des lignes.
class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(children: children),
      );
}

/// Ligne éditable sur place : icône, petit libellé, champ sans bordure.
class _EditRow extends StatelessWidget {
  const _EditRow({
    required this.icon,
    required this.label,
    required this.child,
    this.last = false,
  });

  final IconData icon;
  final String label;
  final Widget child;
  final bool last;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        child: Row(children: [
          IconTile(icon,
              size: 38, radius: 12, bg: AppColors.sage, iconSize: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: jakarta(11,
                        weight: FontWeight.w700, color: AppColors.muted)),
                child,
              ],
            ),
          ),
        ]),
      );
}

/// Date de naissance en trois cases (JJ / MM / AAAA), passage automatique
/// d'une case à l'autre, et l'âge calculé affiché dessous.
class _BirthDateField extends StatelessWidget {
  const _BirthDateField({
    required this.day,
    required this.month,
    required this.year,
    required this.dayFocus,
    required this.monthFocus,
    required this.yearFocus,
    required this.age,
    required this.currentAge,
    required this.invalid,
    required this.onChanged,
  });

  final TextEditingController day, month, year;
  final FocusNode dayFocus, monthFocus, yearFocus;
  final int? age;
  final int? currentAge;
  final bool invalid;
  final VoidCallback onChanged;

  Widget _box(TextEditingController c, FocusNode f, String hint, int len,
      {FocusNode? next, FocusNode? prev, int flex = 1}) {
    return Expanded(
      flex: flex,
      child: Container(
        height: 60,
        decoration: BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: invalid ? AppColors.redInk : Colors.transparent,
              width: 1.4),
        ),
        alignment: Alignment.center,
        child: TextField(
          controller: c,
          focusNode: f,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: len,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: display(22, color: AppColors.ink, height: 1),
          decoration: InputDecoration(
            counterText: '',
            border: InputBorder.none,
            isDense: true,
            hintText: hint,
            hintStyle: display(22, color: AppColors.faint, height: 1),
          ),
          onChanged: (v) {
            if (v.length == len) {
              next == null ? f.unfocus() : next.requestFocus();
            } else if (v.isEmpty && prev != null) {
              prev.requestFocus();
            }
            onChanged();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sep = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text('/', style: display(22, color: AppColors.faint)),
    );
    final String info;
    final Color infoColor;
    if (age != null && !invalid) {
      info = '$age ans';
      infoColor = AppColors.forest;
    } else if (invalid) {
      info = 'Date invalide';
      infoColor = AppColors.redInk;
    } else {
      info = currentAge == null
          ? 'Votre âge sera calculé automatiquement'
          : 'Âge actuel : $currentAge ans';
      infoColor = AppColors.muted;
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(children: [
        Row(children: [
          _box(day, dayFocus, 'JJ', 2, next: monthFocus),
          sep,
          _box(month, monthFocus, 'MM', 2, next: yearFocus, prev: dayFocus),
          sep,
          _box(year, yearFocus, 'AAAA', 4, prev: monthFocus, flex: 2),
        ]),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Sym(
              age != null && !invalid
                  ? Symbols.cake_rounded
                  : Symbols.info_rounded,
              size: 16,
              color: infoColor),
          const SizedBox(width: 6),
          AnimatedSwitcher(
            duration: Motion.fast,
            child: Text(info,
                key: ValueKey(info),
                style: jakarta(13, weight: FontWeight.w800, color: infoColor)),
          ),
        ]),
      ]),
    );
  }
}

/// Bouton rond translucide de l'en-tête (retour).
class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Retour',
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.white(.12),
              shape: BoxShape.circle,
            ),
            child: const Sym(Symbols.arrow_back_rounded,
                size: 22, color: Colors.white),
          ),
        ),
      );
}

/// Ligne en lecture seule (info gérée par la coopérative), touchable si [onTap].
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.last = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Row(children: [
        IconTile(icon, size: 38, radius: 12, bg: AppColors.sand, iconSize: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: jakarta(11,
                      weight: FontWeight.w700, color: AppColors.muted)),
              const SizedBox(height: 2),
              Text(value,
                  style: jakarta(15,
                      weight: FontWeight.w700,
                      color: onTap == null
                          ? AppColors.inkSoft
                          : AppColors.forest)),
            ],
          ),
        ),
        Sym(
            onTap == null
                ? Symbols.lock_rounded
                : Symbols.chevron_right_rounded,
            size: 18,
            color: AppColors.faint),
      ]),
    );
    return onTap == null ? row : Pressable(onTap: onTap, child: row);
  }
}
