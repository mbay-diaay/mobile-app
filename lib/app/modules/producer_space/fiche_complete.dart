import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../core/phone_sn.dart';
import '../../io/local_fs.dart';
import '../../services/api_client.dart';
import '../../services/offline.dart';
import '../../services/outbox_service.dart';
import '../../services/producer_me_service.dart';
import '../../widgets/buttons.dart';
import '../../widgets/choice_sheet.dart';
import '../../widgets/layout.dart';
import 'money_forms.dart'
    show
        FormCaption,
        FormChoice,
        FormInputBox,
        SlashDateFormatter,
        SpaceFormScaffold;
import 'space_data.dart';

/// Ouvre « Compléter ma fiche » puis recharge la fiche au retour.
Future<void> openFicheComplete() async {
  // Ouvrable aussi depuis « Ma fiche » (Profil), hors de l'espace producteur.
  final space = Get.isRegistered<ProducerSpace>()
      ? Get.find<ProducerSpace>()
      : Get.put(ProducerSpace());
  await space.loadFiche();
  await Get.to<bool>(
    () => const FicheCompleteView(),
    transition: Transition.cupertino,
    duration: Motion.page,
  );
  await space.loadFiche();
}

/// Champs que le producteur peut compléter lui-même (`PATCH /me/producer`).
/// Prénom, nom et GIE passent par une demande de correction.
const _selfFields = {'phone', 'age', 'village', 'cni'};

/// « Compléter ma fiche » : les champs manquants (`missing`) et la photo de
/// la CNI (`POST /me/producer/pieces`, kind = cni). Appliqué tout de suite.
class FicheCompleteView extends StatefulWidget {
  const FicheCompleteView({super.key});

  @override
  State<FicheCompleteView> createState() => _FicheCompleteViewState();
}

class _FicheCompleteViewState extends State<FicheCompleteView> {
  final d = Get.find<ProducerSpace>();
  final phone = TextEditingController();
  final age = TextEditingController();
  final birth = TextEditingController();
  final village = TextEditingController();
  final cni = TextEditingController();
  String? error;
  String? bad;
  bool uploading = false;
  bool _busy = false;

  List<String> get _missing => d.ficheMissing.toList();
  bool _needs(String f) => _missing.contains(f);

  List<Map<String, dynamic>> get _pieces => [
        for (final p in (d.fiche['pieces'] as List? ?? const []))
          if (p is Map) Map<String, dynamic>.from(p)
      ];
  bool get _hasCniPhoto => _pieces.any((p) => p['kind'] == 'cni');

  @override
  void initState() {
    super.initState();
    village.text = '${d.fiche['village'] ?? ''}';
    final a = d.fiche['age'];
    if (a is num) age.text = '${a.round()}';
    final b = DateTime.tryParse('${d.fiche['birthDate'] ?? ''}');
    if (b != null) birth.text = _fmt(b);
  }

  @override
  void dispose() {
    for (final c in [phone, age, birth, village, cni]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _fmt(DateTime b) =>
      '${b.day.toString().padLeft(2, '0')}/${b.month.toString().padLeft(2, '0')}/${b.year}';

  static DateTime? _parseDay(String s) {
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(s.trim());
    if (m == null) return null;
    final dd = int.parse(m[1]!), mo = int.parse(m[2]!), y = int.parse(m[3]!);
    final dt = DateTime(y, mo, dd);
    return dt.year == y && dt.month == mo && dt.day == dd ? dt : null;
  }

  static int _ageOf(DateTime b) {
    final t = DateTime.now();
    var a = t.year - b.year;
    if (t.month < b.month || (t.month == b.month && t.day < b.day)) a--;
    return a;
  }

  void _fail(String field, String message) => setState(() {
        bad = field;
        error = message;
      });

  Future<void> _photo() async {
    final src = await showChoiceSheet(
      title: 'Photo de ma CNI',
      items: const [
        ChoiceItem(
            id: 'camera',
            label: 'Prendre une photo',
            subtitle: 'Carte posée à plat, bien éclairée, sans reflet'),
        ChoiceItem(id: 'gallery', label: 'Choisir dans la galerie'),
      ],
    );
    if (src == null) return;
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(
          source: src == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 2200,
          imageQuality: 82);
    } catch (_) {
      showToast('Appareil photo ou galerie indisponible : autorisez-les',
          icon: Symbols.error_rounded);
      return;
    }
    if (file == null) return;
    if (await localFileLength(file.path) > 5 * 1024 * 1024) {
      showToast('Image trop lourde : 5 Mo au plus',
          icon: Symbols.error_rounded);
      return;
    }
    setState(() => uploading = true);
    try {
      var stored = file.path;
      if (Get.isRegistered<OutboxService>()) {
        stored = await Get.find<OutboxService>()
            .persistCniPhoto(file.path, side: 'cni');
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId: 'me-piece:cni',
          entity: 'me_piece',
          operation: 'upload',
          payload: {'filePath': stored, 'kind': 'cni'},
        );
      }
      if (!appOffline &&
          !(Get.isRegistered<OutboxService>() &&
              await Get.find<OutboxService>()
                  .mutationHeldForAccount('me-piece:cni'))) {
        await Get.find<ProducerMeService>().uploadMyPiece(stored, kind: 'cni');
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().markSent('me-piece:cni');
        }
        await d.loadFiche();
      }
      showToast(appOffline ? 'offline.kept'.tr : 'Photo de la CNI envoyée',
          icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      if (e.isRetryable) {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      // Refusée : le motif est affiché ici, la photo ne repart pas en file.
      if (OutboxService.isRefusal(e) && Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>()
            .dropAfterDirectRefusal('me-piece:cni', e.userMessage);
      }
      showToast(e.userMessage, icon: Symbols.error_rounded);
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final body = <String, dynamic>{};
    if (_needs('phone')) {
      if (!PhoneSn.isValid(phone.text)) {
        return _fail(
            'phone', 'Numéro de téléphone invalide (ex. 77 123 45 67).');
      }
      body['phone'] = PhoneSn.forApi(phone.text);
    }
    if (_needs('age')) {
      final b = birth.text.trim();
      final born = b.isEmpty ? null : _parseDay(b);
      if (b.isNotEmpty && born == null) {
        return _fail('birth', 'Date de naissance impossible : JJ/MM/AAAA.');
      }
      final years = born != null ? _ageOf(born) : int.tryParse(age.text.trim());
      if (years == null || years < 15 || years > 100) {
        return _fail('age', 'L\'âge doit être entre 15 et 100 ans.');
      }
      body['age'] = years;
      if (born != null) body['birthDate'] = isoDay(born);
    }
    if (_needs('village')) {
      if (village.text.trim().isEmpty) {
        return _fail('village', 'Écrivez le nom de votre village.');
      }
      body['village'] = village.text.trim();
    }
    if (_needs('cni')) {
      final c = cni.text.replaceAll(RegExp(r'\D'), '');
      if (!RegExp(r'^[12]\d{12}$').hasMatch(c)) {
        return _fail('cni', 'La CNI a 13 chiffres et commence par 1 ou 2.');
      }
      body['cni'] = c;
    }
    setState(() {
      error = bad = null;
      _busy = true;
    });
    if (body.isEmpty) {
      Get.back(result: true);
      return;
    }
    try {
      await d.patchFicheLocal(body);
      HapticFeedback.mediumImpact();
      closeThenToast(appOffline ? 'offline.kept'.tr : 'Fiche complétée',
          icon: Symbols.check_circle_rounded, result: true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          error = e.code == 'CNI_ALREADY_SET'
              ? 'Votre CNI est déjà enregistrée : pour la changer, demandez une correction.'
              : e.userMessage;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final missing = _missing;
        final self = missing.where(_selfFields.contains).toList();
        final coop = missing.where((f) => !_selfFields.contains(f)).toList();
        return SpaceFormScaffold(
          title: 'Compléter ma fiche',
          sub: missing.isEmpty
              ? 'Votre fiche est complète. Vous pouvez encore ajouter la photo de votre CNI.'
              : 'Il manque ${missing.length} information${missing.length > 1 ? 's' : ''}. Remplissez-les : c\'est enregistré tout de suite.',
          cta: self.isEmpty
              ? 'Glissez pour terminer'
              : 'Glissez pour enregistrer',
          error: error,
          busy: uploading || _busy,
          problem: null,
          onConfirm: _save,
          fields: [
            if (missing.isNotEmpty) ...[
              const SizedBox(height: 14),
              _Missing(labels: [for (final f in missing) ficheFieldLabel(f)]),
            ],
            if (_needs('phone')) ...[
              const FormCaption('Votre téléphone'),
              FormInputBox(
                controller: phone,
                label: 'Téléphone',
                hint: '77 123 45 67',
                monoFont: true,
                error: bad == 'phone',
                keyboard: TextInputType.phone,
                onChanged: (v) {
                  final f = PhoneSn.format(v);
                  if (f != v) {
                    phone.value = TextEditingValue(
                        text: f,
                        selection: TextSelection.collapsed(offset: f.length));
                  }
                },
              ),
            ],
            if (_needs('age')) ...[
              const FormCaption('Votre âge'),
              Row(children: [
                Expanded(
                  flex: 3,
                  child: FormInputBox(
                    controller: birth,
                    label: 'Né(e) le (facultatif)',
                    hint: 'JJ/MM/AAAA',
                    monoFont: true,
                    error: bad == 'birth',
                    keyboard: TextInputType.number,
                    formatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(8),
                      const SlashDateFormatter(),
                    ],
                    onChanged: (v) {
                      final b = _parseDay(v);
                      if (b != null) setState(() => age.text = '${_ageOf(b)}');
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FormInputBox(
                    controller: age,
                    label: 'Âge',
                    hint: '0',
                    unit: 'ans',
                    error: bad == 'age',
                    keyboard: TextInputType.number,
                    formatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 6),
              const _Help(
                  'Tapez votre date de naissance si vous la connaissez : l\'âge se calcule tout seul.'),
            ],
            if (_needs('village')) ...[
              const FormCaption('Votre village'),
              FormInputBox(
                controller: village,
                label: 'Village',
                hint: 'Ex. Mboro',
                caps: TextCapitalization.words,
                error: bad == 'village',
              ),
            ],
            if (_needs('cni')) ...[
              const FormCaption('Votre carte d\'identité'),
              FormInputBox(
                controller: cni,
                label: 'N° de CNI',
                hint: '13 chiffres',
                monoFont: true,
                error: bad == 'cni',
                keyboard: TextInputType.number,
                formatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(13),
                ],
              ),
              const SizedBox(height: 6),
              const _Help('Le numéro est au dos de la carte.'),
            ],
            const FormCaption('Photo de la CNI'),
            _CniPhoto(
              done: _hasCniPhoto,
              count: _pieces.where((p) => p['kind'] == 'cni').length,
              busy: uploading,
              onTap: _photo,
            ),
            if (coop.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Sym(Symbols.groups_rounded,
                          size: 19, color: AppColors.forest),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                            '${coop.map(ficheFieldLabel).join(', ')} : c\'est votre coopérative qui les renseigne. Demandez une correction depuis « Ma fiche » (Profil).',
                            style: jakarta(13,
                                color: AppColors.inkSoft, height: 1.4)),
                      ),
                    ]),
              ),
            ],
          ],
        );
      });
}

class _Missing extends StatelessWidget {
  const _Missing({required this.labels});
  final List<String> labels;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.amberIconBg,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ce qui manque',
                style: jakarta(14,
                    weight: FontWeight.w800, color: AppColors.amberInk)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final l in labels)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(l,
                      style: jakarta(12.5,
                          weight: FontWeight.w700, color: AppColors.amberInk)),
                ),
            ]),
          ],
        ),
      );
}

class _CniPhoto extends StatelessWidget {
  const _CniPhoto(
      {required this.done,
      required this.count,
      required this.busy,
      required this.onTap});
  final bool done, busy;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              IconTile(
                  done ? Symbols.verified_rounded : Symbols.id_card_rounded,
                  size: 42,
                  radius: 14,
                  bg: done ? AppColors.lime : AppColors.sage,
                  fg: AppColors.forest,
                  iconSize: 22,
                  fill: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        done ? 'Photo envoyée ($count)' : 'Pas encore de photo',
                        style: jakarta(14.5, weight: FontWeight.w800)),
                    Text(
                        done
                            ? 'Ajoutez le verso si ce n\'est pas fait.'
                            : 'Le recto, puis le verso : la coopérative vérifie votre identité.',
                        style: jakarta(12.5,
                            color: AppColors.muted, height: 1.35)),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 12),
            FormChoice(
              label: busy
                  ? 'Envoi…'
                  : done
                      ? 'Ajouter une autre photo'
                      : 'Prendre en photo ma CNI',
              icon: Symbols.photo_camera_rounded,
              on: !done,
              expand: true,
              onTap: busy ? () {} : onTap,
            ),
          ],
        ),
      );
}

class _Help extends StatelessWidget {
  const _Help(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child:
            Text(text, style: jakarta(13, color: AppColors.muted, height: 1.4)),
      );
}
