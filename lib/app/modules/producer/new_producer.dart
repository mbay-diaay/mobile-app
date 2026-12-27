import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../core/phone_sn.dart';
import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../io/local_fs.dart';
import '../../services/api_client.dart';
import '../../services/dossier_put.dart' show isUnknownCni;
import '../../services/network_service.dart';
import '../../services/outbox_service.dart';
import '../../services/partial_patch.dart' show isMaskedPhone;
import '../../services/producer_repository.dart';
import '../../services/producers_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/confirm_sheet.dart';
import '../../widgets/layout.dart';
import '../../widgets/retry.dart';
import '../../widgets/senegal_flag.dart';
import '../producer_space/money_forms.dart' show FormChoice, SlashDateFormatter;

/// Libellé réseau de la création : « En ligne » seulement si le serveur répond.
String producerCreateNetworkLabel({
  required bool netOnline,
  required bool? serverReachable,
}) {
  final waiting = netOnline && serverReachable == null;
  final online = netOnline && serverReachable == true;
  if (waiting) return 'Vérification du serveur · statut « recensé »';
  if (online) return 'En ligne · statut « recensé »';
  if (netOnline) return 'Serveur injoignable · statut « recensé »';
  return 'Sans réseau · statut « recensé »';
}

/// 11 · Nouveau producteur, et 12 · suggestion de doublon (panneau qui monte).
///
/// Avec une fiche en argument, le même formulaire sert à la **modifier** : champs
/// préremplis, sans CNI ni photos, et une confirmation avant d'abandonner des
/// changements non enregistrés. Il renvoie alors la fiche mise à jour.
class NewProducerController extends GetxController {
  final Producer? editing =
      Get.arguments is Producer ? Get.arguments as Producer : null;
  bool get isEdit => editing != null;
  final dirty = false.obs;
  String _initial = '';

  /// Valeurs lues à l'ouverture : seuls les écarts partent au serveur.
  Map<String, dynamic> _editOriginal = {};

  /// Téléphone et CNI masqués par le serveur : champs vides, jamais renvoyés,
  /// mais la fiche ne les compte pas comme manquants.
  final phoneMasked = ''.obs;
  String cniMasked = '';

  final first = TextEditingController();
  final last = TextEditingController();
  final age = TextEditingController();
  final phone = TextEditingController();
  final cni = TextEditingController();

  final sex = (-1).obs; // 0 Femme, 1 Homme
  final birth = TextEditingController();
  final village = ''.obs;

  /// Nom du GIE affiché ; son identifiant est celui envoyé au serveur.
  final org = ''.obs;

  /// GIE de la coopérative active (`GET /organisations`).
  final orgs = <Map<String, String>>[].obs;

  /// Change à chaque frappe : les champs texte ne sont pas observables.
  final _typed = 0.obs;

  /// Photos de la CNI (chemins locaux), toutes deux obligatoires.
  final cniFront = RxnString();
  final cniBack = RxnString();

  /// Facultatives : portrait du producteur et vue de son terrain.
  final portrait = RxnString();
  final terrain = RxnString();
  final _picker = ImagePicker();
  final saving = false.obs;

  /// `null` tant que le serveur n'a pas été interrogé.
  final serverReachable = RxnBool();

  @override
  void onInit() {
    super.onInit();
    for (final c in [first, last, age, birth, phone, cni]) {
      c.addListener(() => _typed.value++);
    }
    birth.addListener(() {
      final born = birthDate;
      if (born != null) age.text = '${_ageOf(born)}';
    });
    if (isEdit) {
      _loadForEdit();
    } else {
      _loadOrgs();
    }
    unawaited(_probeServer());
  }

  Future<void> _probeServer() async {
    if (!Get.isRegistered<NetworkService>() ||
        !Get.find<NetworkService>().online.value) {
      serverReachable.value = false;
      return;
    }
    try {
      await Get.find<ApiClient>().get('/me');
      serverReachable.value = true;
    } catch (e) {
      debugPrint('[ERROR][NewProducer.probeServer] $e');
      serverReachable.value = false;
    }
  }

  /// Chargement de la fiche à modifier : tant qu'il dure, rien n'est à enregistrer.
  final loadingRecord = false.obs;

  /// Fiche gardée par l'écran « Fiche producteur » à sa dernière lecture.
  Future<Map<String, dynamic>?> _cachedRecord(String id) async {
    try {
      final raw = (await SharedPreferences.getInstance())
          .getString('producer_record_cache_$id');
      if (raw == null) return null;
      final m = jsonDecode(raw);
      if (m is! Map || m['values'] is! Map) return null;
      return Map<String, dynamic>.from(m['values'] as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadForEdit() async {
    final e = editing!;
    loadingRecord.value = true;
    final parts = e.name.split(' ');
    var values = <String, dynamic>{
      'firstName': parts.first,
      'lastName': parts.skip(1).join(' '),
      'sex': switch (e.sex) { 'Femme' => 'F', 'Homme' => 'H', _ => null },
      'age': e.age > 0 ? e.age : null,
      'village': e.village,
      'phone': e.phone,
    };
    await _loadOrgs();
    final api = Get.find<ProducersService>();
    final id = e.remoteId;
    var identityRead = id == null;
    if (id != null) {
      try {
        values = await api.detail(id);
        values['phone'] = '';
        values.addAll(await api.identity(id));
        identityRead = true;
      } on ApiException catch (error) {
        debugPrint('[ERROR][NewProducer.loadForEdit] $error');
        // Hors ligne : la fiche lue la dernière fois (sans la CNI).
        final cached = await _cachedRecord(id);
        if (cached != null) {
          values = {...values, ...cached}..remove('cni');
        } else {
          showToast('Fiche non chargée en entier : ${error.userMessage}',
              icon: Symbols.cloud_off_rounded);
        }
      }
    }
    // Modification encore sur le téléphone : c'est elle qu'on reprend.
    if (Get.isRegistered<OutboxService>()) {
      final open = await Get.find<OutboxService>()
          .openPayload('producer-update:${e.code}');
      for (final k in const [
        'firstName',
        'lastName',
        'village',
        'sex',
        'age',
        'phone',
        'birthDate',
        'orgId',
      ]) {
        final v = open?[k];
        if (v == null || (k == 'phone' && isMaskedPhone(v))) continue;
        values[k] = v;
      }
    }
    String text(String key) => (values[key] ?? '').toString();
    first.text = text('firstName');
    last.text = text('lastName');
    sex.value = switch (values['sex']) { 'F' => 0, 'H' => 1, _ => -1 };
    age.text = text('age');
    final born = DateTime.tryParse(text('birthDate'));
    if (born != null) {
      String two(int n) => n.toString().padLeft(2, '0');
      birth.text = '${two(born.day)}/${two(born.month)}/${born.year}';
    }
    // Masqué (« • » ou « * ») : champ vide, le numéro du serveur reste inchangé.
    final rawPhone = text('phone').isNotEmpty ? text('phone') : e.phone;
    phoneMasked.value = isMaskedPhone(rawPhone) ? rawPhone : '';
    phone.text = isMaskedPhone(text('phone'))
        ? ''
        : PhoneSn.format(text('phone')
            .replaceAll(RegExp(r'\D'), '')
            .replaceFirst(RegExp(r'^221'), ''));
    final rawCni = text('cni');
    // CNI non lue (hors ligne) : on garde l'état connu de la fiche.
    cniMasked = rawCni.isNotEmpty && isUnknownCni(rawCni)
        ? rawCni
        : (!identityRead && !e.missing.contains('CNI') ? '•' : '');
    cni.text = isUnknownCni(rawCni) ? '' : rawCni;
    village.value = text('village');
    // Liste des GIE non lue (hors ligne) : garder celui de la fiche.
    org.value =
        orgs.firstWhereOrNull((o) => o['id'] == text('orgId'))?['name'] ??
            (orgs.isEmpty && e.org != '—' ? e.org : '');
    _editOriginal = {
      'firstName': first.text.trim(),
      'lastName': last.text.trim(),
      'village': village.value,
      'orgId': orgId.isNotEmpty ? orgId : text('orgId'),
      'sex': values['sex'],
      'age': ageValue,
      'phone': phone.text,
      'cni': cni.text.trim(),
      'birthDate': birthDateIso ?? '',
    };
    _initial = _snapshot();
    loadingRecord.value = false;
    for (final c in [first, last, age, birth, phone, cni]) {
      c.addListener(_recompute);
    }
    everAll([village, org, sex], (_) => _recompute());
  }

  /// En modification : une fiche ancienne peut rester incomplète, mais rien de faux.
  List<String> get invalid {
    _typed.value;
    final years = ageValue;
    return [
      if (first.text.trim().isEmpty) 'prénom',
      if (age.text.isNotEmpty && (years == null || years < 15 || years > 100))
        'âge (15 à 100)',
      if (birth.text.isNotEmpty && birthDate == null) 'date de naissance',
      if (phone.text.isNotEmpty && !PhoneSn.isValid(phone.text)) 'téléphone',
      if (cni.text.isNotEmpty &&
          !RegExp(r'^[12]\d{12}$').hasMatch(cni.text.trim()))
        'CNI',
    ];
  }

  /// Liste gardée par coopérative pour saisir hors connexion.
  Future<void> _loadOrgs() async {
    final client = Get.find<ApiClient>();
    final prefs = await SharedPreferences.getInstance();
    final key = 'organisations_cache_${client.tenantId ?? ''}';
    List<dynamic> items = const [];
    try {
      final data =
          await client.get('/organisations', query: {'page': 1, 'limit': 100})
              as Map<String, dynamic>;
      items = data['items'] as List? ?? const [];
      await prefs.setString(key, jsonEncode(items));
    } on ApiException catch (e) {
      debugPrint('[ERROR][NewProducer.organisations] $e');
      items = jsonDecode(prefs.getString(key) ?? '[]') as List;
    }
    orgs.assignAll([
      for (final o in items.whereType<Map>())
        {
          'id': '${o['id'] ?? ''}',
          'name': '${o['name'] ?? ''}',
          'village': '${o['village'] ?? ''}',
        }
    ]);
  }

  String get orgId =>
      orgs.firstWhereOrNull((o) => o['name'] == org.value)?['id'] ?? '';

  /// Choisir le GIE propose son village s'il n'est pas encore saisi.
  void pickOrg(String name) {
    org.value = name;
    final proposed =
        orgs.firstWhereOrNull((o) => o['name'] == name)?['village'] ?? '';
    if (village.value.isEmpty) village.value = proposed;
  }

  List<String> villageOptions(List<String> added) => {
        for (final o in orgs)
          if (o['village']!.isNotEmpty) o['village']!,
        ...added,
      }.toList()
        ..sort();

  /// Date de naissance facultative, saisie JJ/MM/AAAA.
  DateTime? get birthDate {
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(birth.text);
    if (m == null) return null;
    final day = int.parse(m[1]!);
    final month = int.parse(m[2]!);
    final date = DateTime(int.parse(m[3]!), month, day);
    return date.day == day && date.month == month ? date : null;
  }

  String? get birthDateIso => birthDate?.toIso8601String().substring(0, 10);

  static int _ageOf(DateTime born) {
    final today = DateTime.now();
    final before = today.month < born.month ||
        (today.month == born.month && today.day < born.day);
    return today.year - born.year - (before ? 1 : 0);
  }

  int? get ageValue => int.tryParse(age.text.trim());

  /// Ce que le serveur exige pour soumettre un dossier, et qui manque encore.
  List<String> get missing {
    _typed.value;
    final years = ageValue;
    return [
      if (first.text.trim().isEmpty) 'prénom',
      if (last.text.trim().isEmpty) 'nom',
      if (sex.value < 0) 'sexe',
      if (years == null || years < 15 || years > 100) 'âge (15 à 100)',
      if (birth.text.isNotEmpty && birthDate == null) 'date de naissance',
      if (!PhoneSn.isValid(phone.text)) 'téléphone',
      if (org.value.isEmpty) 'GIE',
      if (village.value.isEmpty) 'village',
      if (!RegExp(r'^[12]\d{12}$').hasMatch(cni.text.trim())) 'CNI',
      if (!hasCni) 'photos de la CNI',
    ];
  }

  String _snapshot() => [
        first.text.trim(),
        last.text.trim(),
        phone.text,
        village.value,
        org.value,
        '${sex.value}',
        age.text,
        birth.text,
        cni.text
      ].join('|');
  void _recompute() => dirty.value = _snapshot() != _initial;

  /// Fermeture : en modification, on confirme avant de perdre des changements.
  Future<void> close() async {
    if (isEdit && dirty.value) {
      final discard = await confirmSheet(
        title: 'Abandonner les modifications ?',
        message:
            "Les changements apportés à la fiche ne seront pas enregistrés.",
        confirmLabel: 'Abandonner',
        cancelLabel: 'Continuer',
        icon: Symbols.edit_off_rounded,
        destructive: true,
      );
      if (!discard) return;
    }
    Get.back();
  }

  bool get hasCni => cniFront.value != null && cniBack.value != null;
  bool get canSave => isEdit
      ? !loadingRecord.value && dirty.value && invalid.isEmpty
      : missing.isEmpty;

  /// Propose « Prendre une photo » ou « Choisir dans la galerie » pour une face de la CNI.
  /// Sans caméra (simulateur), on se rabat sur la galerie.
  Future<void> takeCni({required bool front}) => _takePhoto(
      front ? cniFront : cniBack, front ? 'CNI · recto' : 'CNI · verso');

  Future<void> takePortrait() => _takePhoto(portrait, 'Photo du producteur');

  Future<void> takeTerrain() => _takePhoto(terrain, 'Photo du terrain');

  Future<void> _takePhoto(RxnString target, String title) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final source = await Get.bottomSheet<ImageSource>(
      SourceSheet(title: title, hasPhoto: target.value != null),
      barrierColor: const Color(0x8C0A140F),
      enterBottomSheetDuration: const Duration(milliseconds: 380),
    );
    if (source == null) return;
    XFile? shot;
    try {
      shot = await _picker.pickImage(
        source: source,
        preferredCameraDevice: CameraDevice.rear,
        maxWidth: 1600,
        imageQuality: 80,
      );
    } on PlatformException {
      if (source == ImageSource.camera) {
        showToast('Appareil photo indisponible · choix dans la galerie',
            icon: Symbols.no_photography_rounded);
        try {
          shot = await _picker.pickImage(
              source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
        } on PlatformException {
          showToast('Accès aux photos refusé. Autorisez-le dans les réglages.',
              icon: Symbols.block_rounded);
        }
      } else {
        showToast('Accès aux photos refusé. Autorisez-le dans les réglages.',
            icon: Symbols.block_rounded);
      }
    }
    if (shot == null) return;
    HapticFeedback.lightImpact();
    target.value = shot.path;
  }

  Producer? _findDuplicate() => findPossibleDuplicate(
        Get.find<SessionService>().producers,
        name: '${first.text.trim()} ${last.text.trim()}',
        village: village.value,
      );

  Future<void> _saveEdit() async {
    final e = editing!;
    final clash = Get.find<SessionService>().producers.any((p) =>
        p.code != e.code &&
        p.name.toLowerCase() ==
            '${first.text.trim()} ${last.text.trim()}'.trim().toLowerCase() &&
        p.village == village.value);
    if (clash) {
      final go = await confirmSheet(
        title: 'Une fiche existe déjà',
        message:
            'Un autre producteur porte déjà ce nom à ${village.value}. Enregistrer quand même ?',
        confirmLabel: 'Enregistrer',
        icon: Symbols.content_copy_rounded,
      );
      if (!go) return;
    }
    if (saving.value) return;
    saving.value = true;
    // Local-first : Drift + outbox, même hors ligne.
    try {
      final outcome = await Get.find<SessionService>().saveProducerEditOutcome(
        e,
        first: _cap(first.text),
        last: last.text.trim().isEmpty ? '' : _cap(last.text),
        village: village.value,
        org: org.value,
        sex: switch (sex.value) { 0 => 'Femme', 1 => 'Homme', _ => e.sex },
        age: ageValue,
        phone: phone.text.isEmpty ? phoneMasked.value : phone.text,
        missing: missingRecordFields({
          'cniMasked': cni.text.isEmpty ? cniMasked : cni.text,
          'phoneMasked': phone.text.isEmpty ? phoneMasked.value : phone.text,
          'village': village.value,
          'age': ageValue,
        }),
        // Liste des GIE non lue : le GIE de la fiche ne change pas.
        orgId: orgs.isEmpty && orgId.isEmpty ? null : orgId,
        cni: cni.text.trim().isEmpty ? null : cni.text.trim(),
        birthDate: birthDateIso,
        original: _editOriginal,
      );
      final refused = outcome.refused;
      if (refused != null) {
        // Refusée par le serveur : le formulaire reste ouvert avec le motif.
        saving.value = false;
        showToast(refused, icon: Symbols.error_rounded);
        return;
      }
      final updated = outcome.producer;
      // Après la fermeture : une notification ouverte intercepterait le retour.
      Get.back(result: updated);
      if (outcome.kept) {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      showSuccess(
          updated.missing.isEmpty ? 'Dossier complet' : 'Dossier enregistré',
          updated.missing.isEmpty
              ? updated.name
              : '${updated.name} · il manque : ${updated.missing.join(', ')}');
    } catch (_) {
      saving.value = false;
      rethrow;
    }
  }

  Future<void> save() async {
    if (saving.value) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (isEdit) return _saveEdit();
    final dup = _findDuplicate();
    var otherPerson = false;
    if (dup != null) {
      final same = await Get.bottomSheet<bool>(
        PossibleDuplicateSheet(p: dup, enteredVillage: village.value),
        isScrollControlled: true,
        barrierColor: const Color(0x8C0A140F),
        enterBottomSheetDuration: const Duration(milliseconds: 520),
        exitBottomSheetDuration: Motion.medium,
      );
      if (same == null) return;
      if (same) {
        Get.offNamed(Routes.producer, arguments: dup);
        return;
      }
      otherPerson = true;
    }
    saving.value = true;
    try {
      await _saveCreate(distinctFrom: otherPerson ? dup : null);
    } catch (_) {
      saving.value = false;
      rethrow;
    }
  }

  Future<void> _saveCreate({Producer? distinctFrom}) async {
    final firstName = _cap(first.text);
    final lastName = _cap(last.text);
    var synced = false;
    String? serverCode;
    String? serverId;

    // Création : uniquement `POST /dossiers` (+ submit). Jamais `/producers`.
    // Hors ligne → outbox dossier ; erreurs métier → dialogue réessayer.
    final producersApi = Get.find<ProducersService>();
    var photoFailed = false;
    final sexApi = sex.value == 0 ? 'F' : 'H';
    Future<Map<String, dynamic>?> createDraft() => producersApi.create(
          firstName: firstName,
          lastName: lastName,
          sex: sexApi,
          age: ageValue,
          birthDate: birthDateIso,
          village: village.value,
          phone: phone.text,
          cni: cni.text.trim(),
          org: orgId,
        );
    String? submitProblem;
    String? producerId;
    // Persiste les CNI hors cache temporaire (sinon perdues hors ligne).
    String? frontPath;
    String? backPath;
    if (Get.isRegistered<OutboxService>()) {
      final outbox = Get.find<OutboxService>();
      if (cniFront.value != null) {
        frontPath =
            await outbox.persistCniPhoto(cniFront.value!, side: 'front');
      }
      if (cniBack.value != null) {
        backPath = await outbox.persistCniPhoto(cniBack.value!, side: 'back');
      }
    }

    String? portraitPath = portrait.value;
    String? terrainPath = terrain.value;
    if (Get.isRegistered<OutboxService>()) {
      final outbox = Get.find<OutboxService>();
      if (portraitPath != null) {
        portraitPath =
            await outbox.persistCniPhoto(portraitPath, side: 'portrait');
      }
      if (terrainPath != null) {
        terrainPath =
            await outbox.persistCniPhoto(terrainPath, side: 'terrain');
      }
    }

    // Local-first : fiche Drift + outbox avant tout réseau.
    final session = Get.find<SessionService>();
    var p = session.addProducer(
      first: firstName,
      last: lastName,
      village: village.value,
      org: org.value,
      sex: sex.value == 0 ? 'Femme' : 'Homme',
      age: ageValue,
      phone: phone.text,
      cniPhotos: hasCni,
      queueRemote: false,
    );
    if (distinctFrom != null) {
      session.rememberDistinctProducers(p, distinctFrom);
    }
    final clientCode = p.code;
    final createPayload = <String, dynamic>{
      'firstName': firstName,
      'lastName': lastName,
      'sex': sexApi,
      'age': ageValue,
      if (birthDateIso != null) 'birthDate': birthDateIso,
      'village': village.value,
      'phone': phone.text,
      'org': orgId,
      'cni': cni.text.trim(),
      'clientCode': clientCode,
    };

    String? outboxMutationId;
    if (Get.isRegistered<OutboxService>()) {
      outboxMutationId = await Get.find<OutboxService>().enqueueProducerCreate({
        ...createPayload,
        if (frontPath != null) 'cniFrontPath': frontPath,
        if (backPath != null) 'cniBackPath': backPath,
        if (portraitPath != null) 'portraitPath': portraitPath,
        if (terrainPath != null) 'terrainPath': terrainPath,
      });
      Get.find<OutboxService>().holdForScreen(outboxMutationId);
    }

    Future<void> markOutboxSent() async {
      if (outboxMutationId == null || !Get.isRegistered<OutboxService>()) {
        return;
      }
      try {
        await Get.find<OutboxService>().markSent(outboxMutationId);
      } catch (e) {
        debugPrint('[ERROR][NewProducer.markOutboxSent] $e');
      }
    }

    try {
      if (producersApi.canReachServer) {
        Map<String, dynamic>? remote;
        try {
          if (outboxMutationId != null && Get.isRegistered<OutboxService>()) {
            await Get.find<OutboxService>().noteSendAttempted(outboxMutationId);
          }
          remote = await createDraft();
        } on ApiException catch (e) {
          if (e.isRetryable &&
              outboxMutationId != null &&
              Get.isRegistered<OutboxService>()) {
            remote = await Get.find<OutboxService>().recoverLostDossier(
              firstName: firstName,
              lastName: lastName,
              village: village.value,
              phone: phone.text,
              mutationId: outboxMutationId,
            );
            if (remote == null) {
              Get.find<OutboxService>().retryAfterPanne();
            }
          } else if (!e.isRetryable) {
            final created = await runWithRetry(() async {
              if (outboxMutationId != null &&
                  Get.isRegistered<OutboxService>()) {
                remote = await Get.find<OutboxService>().recoverLostDossier(
                  firstName: firstName,
                  lastName: lastName,
                  village: village.value,
                  phone: phone.text,
                  mutationId: outboxMutationId,
                );
                if (remote != null) return;
              }
              remote = await createDraft();
            }, title: 'Dossier non enregistré', acceptNetworkAsSuccess: true);
            if (!created && remote == null) {
              saving.value = false;
              Get.offNamed(Routes.success, arguments: {
                'title': 'Fiche enregistrée',
                'sub':
                    '${p.name} · ${p.code}.\nGardée sur le téléphone, envoi dès le réseau.',
                'cta': 'Voir la fiche',
                'route': Routes.producer,
                'args': p,
              });
              return;
            }
          }
          // Panne : outbox déjà en file — succès local, reprise sans fermer l'app.
        }
        if (remote != null) {
          synced = true;
          serverCode = remote!['code'] as String?;
          serverId = (remote!['dossierId'] ?? remote!['id']) as String?;
          // Garde le dossierId même si submit échoue ensuite.
          if (serverId != null) {
            if (outboxMutationId != null && Get.isRegistered<OutboxService>()) {
              await Get.find<OutboxService>()
                  .notePostAttempted(outboxMutationId);
              await Get.find<OutboxService>().rememberProducerDossier(
                outboxMutationId,
                serverId,
                extra: {
                  if (frontPath != null) 'cniFrontPath': frontPath,
                  if (backPath != null) 'cniBackPath': backPath,
                  if (portraitPath != null) 'portraitPath': portraitPath,
                  if (terrainPath != null) 'terrainPath': terrainPath,
                },
              );
            }
            final withDossier = p.copyWith(
              remoteId: serverId,
              isNew: false,
              code: (serverCode != null && serverCode.isNotEmpty)
                  ? serverCode
                  : p.code,
            );
            final i = session.producers.indexWhere((x) => x.code == p.code);
            if (i >= 0) session.producers[i] = withDossier;
            p = withDossier;
            await session.persistLocalProducer(p,
                first: firstName, last: lastName, clientId: clientCode);
          }
          for (final (path, kind) in [
            (frontPath ?? cniFront.value, 'cni'),
            (backPath ?? cniBack.value, 'cni'),
            (portraitPath, 'photo'),
            (terrainPath, 'terrain'),
          ]) {
            if (serverId == null || path == null) continue;
            final sent = await runWithRetry(
                () => producersApi.uploadDossierDocument(serverId!, path,
                    kind: kind),
                title: 'Pièce non envoyée',
                acceptNetworkAsSuccess: false);
            if (!sent) {
              photoFailed = true;
            }
          }
          if (serverId != null) {
            if (outboxMutationId != null && Get.isRegistered<OutboxService>()) {
              await Get.find<OutboxService>().updatePayload(outboxMutationId, {
                ...createPayload,
                'dossierId': serverId,
                if (frontPath != null) 'cniFrontPath': frontPath,
                if (backPath != null) 'cniBackPath': backPath,
                if (portraitPath != null) 'portraitPath': portraitPath,
                if (terrainPath != null) 'terrainPath': terrainPath,
              });
            }
            if (photoFailed) {
              submitProblem =
                  'Photos CNI pas encore envoyées : le dossier reste en brouillon.';
            } else {
              try {
                producerId = await producersApi.submit(serverId);
                if (outboxMutationId != null &&
                    Get.isRegistered<OutboxService>()) {
                  await Get.find<OutboxService>()
                      .updatePayload(outboxMutationId, {
                    ...createPayload,
                    'dossierId': serverId,
                    'submitted': true,
                    if (frontPath != null) 'cniFrontPath': frontPath,
                    if (backPath != null) 'cniBackPath': backPath,
                    if (portraitPath != null) 'portraitPath': portraitPath,
                    if (terrainPath != null) 'terrainPath': terrainPath,
                  });
                }
                await markOutboxSent();
              } on ApiException catch (e) {
                submitProblem = e.userMessage;
                // Dossier déjà créé : l'outbox reprendra submit, pas un nouveau POST.
                if (e.isRetryable) {
                  submitProblem =
                      'Réseau coupé : dossier en brouillon, finalisation au retour.';
                }
              }
            }
          }
          if (producerId != null) {
            final linked = p.copyWith(remoteId: producerId, isNew: false);
            final i = session.producers.indexWhere((x) => x.code == p.code);
            if (i >= 0) session.producers[i] = linked;
            p = linked;
            await session.persistLocalProducer(p,
                first: firstName, last: lastName, clientId: clientCode);
            await markOutboxSent();
          }
        }
      }
    } finally {
      if (outboxMutationId != null && Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().releaseFromScreen(outboxMutationId);
      }
    }
    Get.offNamed(Routes.success, arguments: {
      'title': !synced
          ? 'Fiche enregistrée'
          : producerId != null
              ? 'Producteur enregistré'
              : submitProblem == null
                  ? 'Dossier soumis'
                  : 'Dossier en brouillon',
      'sub': synced
          ? '${p.name} · ${p.code}.\n${producerId != null ? 'Fiche validée automatiquement.' : submitProblem == null ? 'Dossier envoyé à la coopérative pour validation.' : 'Pas encore envoyé : $submitProblem Terminez-le dans « Dossiers ».'}${photoFailed ? '\nUne photo n\'a pas été jointe.' : ''}'
          : '${p.name} · ${p.code}.\nHors ligne : le dossier partira au prochain envoi.',
      'cta': 'Relever sa parcelle',
      'route': Routes.survey,
      'args': p,
    });
  }

  String _cap(String s) => s
      .trim()
      .split(RegExp(r'\s+'))
      .map((w) => w[0].toUpperCase() + w.substring(1))
      .join(' ');

  @override
  void onClose() {
    for (final c in [first, last, age, birth, phone, cni]) {
      c.dispose();
    }
    super.onClose();
  }
}

class NewProducerView extends GetView<NewProducerController> {
  const NewProducerView({super.key});

  @override
  Widget build(BuildContext context) {
    final net = Get.find<NetworkService>();
    var i = 0;
    // Simple fondu : la page arrive de la droite, ses blocs ne remontent pas du bas.
    Widget item(Widget w) => FadeSlideIn(
        delay: Motion.stagger(i++, base: 80, step: 30),
        offset: Offset.zero,
        child: w);

    final c = controller;
    // En modification, le retour système (ou le geste) demande aussi confirmation.
    return Obx(() {
      final isDirty = c.dirty.value;
      return PopScope(
        canPop: !(c.isEdit && isDirty),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) c.close();
        },
        child: _scaffold(net, item),
      );
    });
  }

  Widget _scaffold(NetworkService net, Widget Function(Widget) item) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        body: SafeArea(
          child: FillScroll(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  item(Row(children: [
                    SquareIconButton(
                        icon: Symbols.close_rounded, onTap: controller.close),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(
                            controller.isEdit
                                ? 'Modifier la fiche'
                                : 'Nouveau producteur',
                            style: display(22))),
                  ])),
                  const SizedBox(height: 18),
                  item(Align(
                    alignment: Alignment.centerLeft,
                    child: controller.isEdit
                        ? Chip2(
                            label: '${controller.editing!.code} · modification',
                            icon: Symbols.edit_rounded,
                            bg: AppColors.forest,
                            fg: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                          )
                        : Obx(() {
                            final online = net.online.value &&
                                controller.serverReachable.value == true;
                            return Chip2(
                              label: producerCreateNetworkLabel(
                                netOnline: net.online.value,
                                serverReachable:
                                    controller.serverReachable.value,
                              ),
                              icon: online
                                  ? Symbols.wifi_rounded
                                  : Symbols.wifi_off_rounded,
                              bg: AppColors.forest,
                              fg: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                            );
                          }),
                  )),
                  const SizedBox(height: 18),
                  item(Row(children: [
                    Expanded(
                        child: _Field(
                            label: 'Prénom *',
                            controller: controller.first,
                            caps: true)),
                    const SizedBox(width: 12),
                    Expanded(
                        child: _Field(
                            label: 'Nom *',
                            controller: controller.last,
                            caps: true)),
                  ])),
                  const SizedBox(height: 18),
                  ...[
                    item(Obx(() => Row(children: [
                          for (final (index, label)
                              in const ['Femme', 'Homme'].indexed) ...[
                            if (index > 0) const SizedBox(width: 12),
                            Expanded(
                              child: FormChoice(
                                label: label,
                                icon: index == 0
                                    ? Symbols.female_rounded
                                    : Symbols.male_rounded,
                                expand: true,
                                on: controller.sex.value == index,
                                onTap: () => controller.sex.value = index,
                              ),
                            ),
                          ],
                        ]))),
                    const SizedBox(height: 18),
                    item(Row(children: [
                      Expanded(
                          flex: 3,
                          child: _Field(
                            label: 'Né(e) le (facultatif)',
                            controller: controller.birth,
                            number: true,
                            formatter: const SlashDateFormatter(),
                            hint: 'JJ/MM/AAAA',
                          )),
                      const SizedBox(width: 12),
                      Expanded(
                          flex: 2,
                          child: _Field(
                              label: 'Âge *',
                              controller: controller.age,
                              number: true,
                              max: 3)),
                    ])),
                    const SizedBox(height: 18),
                  ],
                  item(Obx(() => _Field(
                        label: 'Téléphone *',
                        controller: controller.phone,
                        number: true,
                        formatter: const _PhoneFormatter(),
                        prefix: '+221',
                        hint: controller.phoneMasked.value.isEmpty
                            ? '77 123 45 67'
                            : 'Numéro masqué, laissez vide pour le garder',
                        leading: const SenegalFlag(size: Size(18, 12)),
                      ))),
                  const SizedBox(height: 18),
                  ...[
                    item(Obx(() => _Select(
                          label: 'GIE *',
                          value: controller.org.value.isEmpty
                              ? (controller.orgs.isEmpty
                                  ? 'Aucun GIE dans cette coopérative'
                                  : 'Choisir')
                              : controller.org.value,
                          options: [
                            for (final o in controller.orgs) o['name']!
                          ],
                          onPick: controller.pickOrg,
                        ))),
                  ],
                  const SizedBox(height: 18),
                  item(Obx(() {
                    final session = Get.find<SessionService>();
                    return _Select(
                      label: 'Village *',
                      value: controller.village.value.isEmpty
                          ? 'Choisir'
                          : controller.village.value,
                      options: controller.villageOptions(session.extraVillages),
                      onPick: controller.village.call,
                      onAdd: (name) {
                        session.addVillage(name);
                        controller.village.value = name;
                      },
                      addLabel: 'Ajouter un village',
                    );
                  })),
                  const SizedBox(height: 18),
                  ...[
                    item(Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Field(
                            label: 'N° de CNI *',
                            controller: controller.cni,
                            number: true,
                            max: 13,
                            hint: '13 chiffres',
                            obscure: true,
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 5, 4, 0),
                            child: Text(
                                'Envoyée chiffrée. Elle ne reste pas lisible sur le téléphone.',
                                style: jakarta(10, color: AppColors.muted)),
                          ),
                        ])),
                    const SizedBox(height: 18),
                    if (!controller.isEdit) item(const _CniPhotos()),
                    if (!controller.isEdit) ...[
                      const SizedBox(height: 16),
                      item(const _OptionalPhotos()),
                    ],
                  ],
                  const Spacer(),
                  const SizedBox(height: 16),
                  item(Obx(() => SwipeCta.dark(
                        label: 'Glissez pour enregistrer',
                        busyLabel: 'Enregistrement…',
                        onConfirm: controller.canSave ? controller.save : null,
                      ))),
                  if (controller.isEdit) ...[
                    const SizedBox(height: 8),
                    Obx(() {
                      final wrong = controller.invalid;
                      return Text(
                          controller.loadingRecord.value
                              ? 'Chargement de la fiche…'
                              : wrong.isEmpty
                                  ? 'Changez ce qu’il faut, puis enregistrez.'
                                  : 'À corriger : ${wrong.join(', ')}.',
                          textAlign: TextAlign.center,
                          style: jakarta(12, color: AppColors.muted));
                    }),
                  ],
                  if (!controller.isEdit) ...[
                    const SizedBox(height: 8),
                    Obx(() {
                      final missing = controller.missing;
                      return Text(
                          missing.isEmpty
                              ? 'Tout est rempli.'
                              : 'Il manque : ${missing.join(', ')}.',
                          textAlign: TextAlign.center,
                          style: jakarta(12, color: AppColors.muted));
                    }),
                  ],
                ]),
          ),
        ),
      ),
    );
  }
}

/// Champ blanc arrondi sans bordure, libellé au-dessus de la valeur.
class _Field extends StatefulWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.number = false,
    this.max,
    this.prefix,
    this.leading,
    this.hint,
    this.caps = false,
    this.obscure = false,
    this.formatter,
  });

  final String label;
  final TextEditingController controller;
  final bool number;
  final int? max;
  final String? prefix;

  /// Élément fixe devant la saisie (drapeau de l'indicatif…).
  final Widget? leading;
  final String? hint;
  final bool caps;
  final bool obscure;
  final TextInputFormatter? formatter;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  final _focus = FocusNode();

  /// Champ sensible (CNI) : masqué par défaut, l'œil permet de voir ce qu'on tape.
  late bool _hidden = widget.obscure;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: _focus.requestFocus,
        child: AnimatedContainer(
          duration: Motion.fast,
          // Hauteur minimale, pas fixe : le champ grandit avec la police du téléphone.
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: _focus.hasFocus ? AppColors.forest : Colors.transparent,
                width: 2),
          ),
          child: Row(children: [
            Expanded(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.label,
                        style: jakarta(10,
                            weight: FontWeight.w700, color: AppColors.muted)),
                    const SizedBox(height: 2),
                    Row(children: [
                      if (widget.leading != null) ...[
                        widget.leading!,
                        const SizedBox(width: 6)
                      ],
                      // Indicatif fixe : toujours affiché, jamais doublé par l'indication.
                      if (widget.prefix != null) ...[
                        Text(widget.prefix!,
                            style: jakarta(14, weight: FontWeight.w700)),
                        const SizedBox(width: 6)
                      ],
                      Expanded(
                        child: TextField(
                          controller: widget.controller,
                          focusNode: _focus,
                          obscureText: _hidden,
                          textCapitalization: widget.caps
                              ? TextCapitalization.words
                              : TextCapitalization.none,
                          keyboardType: widget.number
                              ? TextInputType.number
                              : TextInputType.name,
                          inputFormatters: [
                            if (widget.formatter != null)
                              widget.formatter!
                            else if (widget.number)
                              FilteringTextInputFormatter.digitsOnly,
                            if (widget.max != null)
                              LengthLimitingTextInputFormatter(widget.max),
                          ],
                          style: jakarta(14, weight: FontWeight.w700),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isCollapsed: true,
                            hintText: widget.hint,
                            hintStyle: jakarta(14, color: AppColors.faint),
                          ),
                        ),
                      ),
                    ]),
                  ]),
            ),
            if (widget.obscure)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _hidden = !_hidden),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Sym(
                      _hidden
                          ? Symbols.visibility_off_rounded
                          : Symbols.visibility_rounded,
                      size: 22,
                      color: AppColors.forest),
                ),
              )
          ]),
        ),
      );
}

class _Select extends StatelessWidget {
  const _Select(
      {required this.label,
      required this.value,
      required this.options,
      required this.onPick,
      this.onAdd,
      this.addLabel});
  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String> onPick;
  final ValueChanged<String>? onAdd;
  final String? addLabel;

  @override
  Widget build(BuildContext context) => Pressable(
        scale: .98,
        onTap: () async {
          final v = await Get.bottomSheet<String>(_OptionsSheet(
              title: label.replaceAll(' *', ''),
              options: options,
              selected: value,
              onAdd: onAdd,
              addLabel: addLabel));
          if (v != null) onPick(v);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            Expanded(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: jakarta(10,
                            weight: FontWeight.w700, color: AppColors.muted)),
                    const SizedBox(height: 2),
                    AnimatedSwitcher(
                      duration: Motion.fast,
                      child: Text(value,
                          key: ValueKey(value),
                          style: jakarta(14, weight: FontWeight.w700)),
                    ),
                  ]),
            ),
            const Sym(Symbols.expand_more_rounded),
          ]),
        ),
      );
}

class _OptionsSheet extends StatefulWidget {
  const _OptionsSheet(
      {required this.title,
      required this.options,
      required this.selected,
      this.onAdd,
      this.addLabel});
  final String title;
  final List<String> options;
  final String selected;
  final ValueChanged<String>? onAdd;
  final String? addLabel;

  @override
  State<_OptionsSheet> createState() => _OptionsSheetState();
}

class _OptionsSheetState extends State<_OptionsSheet> {
  late List<String> _options = List.of(widget.options);
  bool _adding = false;
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submitAdd() {
    final name = _ctrl.text.trim();
    if (name.isEmpty) return;
    widget.onAdd?.call(name);
    setState(() {
      if (!_options.contains(name)) _options = [..._options, name];
      _adding = false;
      _ctrl.clear();
    });
    Get.back(result: name);
  }

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
        child: SafeArea(
          top: false,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _Handle(),
                const SizedBox(height: 12),
                Text(widget.title, style: display(22)),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.45),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _options.length,
                    itemBuilder: (_, i) {
                      final o = _options[i];
                      final selected = o == widget.selected;
                      return FadeSlideIn(
                        delay:
                            Motion.stagger(i.clamp(0, 8), base: 40, step: 30),
                        child: Pressable(
                          onTap: () => Get.back(result: o),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 14),
                            decoration: BoxDecoration(
                              color: selected ? AppColors.forest : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(children: [
                              Expanded(
                                child: Text(o,
                                    style: jakarta(14,
                                        weight: FontWeight.w700,
                                        color: selected
                                            ? AppColors.lime
                                            : AppColors.ink)),
                              ),
                              if (selected)
                                const Sym(Symbols.check_rounded,
                                    size: 20, color: AppColors.lime),
                            ]),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (widget.onAdd != null) ...[
                  const SizedBox(height: 8),
                  if (_adding)
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _ctrl,
                          autofocus: true,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            hintText: widget.addLabel ?? 'Nouveau…',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none),
                          ),
                          onSubmitted: (_) => _submitAdd(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: _submitAdd,
                        style: IconButton.styleFrom(
                            backgroundColor: AppColors.forest),
                        icon: const Icon(Symbols.check_rounded,
                            color: AppColors.lime),
                      ),
                    ])
                  else
                    TextButton.icon(
                      onPressed: () => setState(() => _adding = true),
                      icon: const Icon(Symbols.add_rounded),
                      label: Text(widget.addLabel ?? 'Ajouter'),
                      style: TextButton.styleFrom(
                          foregroundColor: AppColors.forest),
                    ),
                ],
              ]),
        ),
      );
}

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
            width: 40,
            height: 5,
            decoration: BoxDecoration(
                color: AppColors.handle,
                borderRadius: BorderRadius.circular(3))),
      );
}

/// Doublon possible : même nom. Le village peut différer ; on ne fusionne pas.
Producer? findPossibleDuplicate(
  Iterable<Producer> producers, {
  required String name,
  required String village,
}) {
  final needle = name.trim().toLowerCase();
  if (needle.isEmpty) return null;
  Producer? otherVillage;
  for (final p in producers) {
    if (p.archived) continue;
    if (p.name.trim().toLowerCase() != needle) continue;
    if (p.village == village) return p;
    otherVillage ??= p;
  }
  return otherVillage;
}

/// Téléphone de la fiche déjà enregistrée : masqué tel quel, sinon derniers chiffres.
String duplicatePhoneLabel(String phone) {
  final raw = phone.trim();
  if (raw.isEmpty || raw == '—') return 'tél. inconnu';
  if (raw.contains('•') || raw.contains('*') || raw.contains('·')) {
    return 'tél. $raw';
  }
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length >= 2) {
    return 'tél. •• •• ${digits.substring(digits.length - 2)}';
  }
  return 'tél. $raw';
}

/// 12 · « Cette personne existe peut-être déjà »
class PossibleDuplicateSheet extends StatelessWidget {
  const PossibleDuplicateSheet({
    super.key,
    required this.p,
    this.enteredVillage = '',
  });
  final Producer p;
  final String enteredVillage;

  @override
  Widget build(BuildContext context) {
    final him = p.sex == 'Homme';
    final sameVillage = enteredVillage.isEmpty || p.village == enteredVillage;
    return Container(
      decoration: const BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      child: SafeArea(
        top: false,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Handle(),
              const SizedBox(height: 12),
              const Align(
                alignment: Alignment.centerLeft,
                child: FadeSlideIn(
                  delay: Duration(milliseconds: 200),
                  scale: .3,
                  offset: Offset.zero,
                  curve: Curves.elasticOut,
                  duration: Duration(milliseconds: 1000),
                  child: IconTile(Symbols.group_rounded,
                      size: 52,
                      radius: 18,
                      bg: AppColors.amberSoft,
                      fg: AppColors.amberInk,
                      iconSize: 28,
                      fill: true),
                ),
              ),
              const SizedBox(height: 12),
              FadeSlideIn(
                delay: const Duration(milliseconds: 260),
                child: Text('Cette personne existe peut-être déjà',
                    style: display(22, height: 1.1)),
              ),
              const SizedBox(height: 6),
              FadeSlideIn(
                delay: const Duration(milliseconds: 300),
                child: Text(
                    sameVillage
                        ? 'Même nom et même village.'
                        : 'Même nom, village différent. Ce n\'est peut-être pas la même personne.',
                    style: jakarta(12, color: AppColors.muted)),
              ),
              const SizedBox(height: 12),
              FadeSlideIn(
                delay: const Duration(milliseconds: 360),
                scale: .9,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.forest, width: 2),
                  ),
                  child: Row(children: [
                    IconTile(Symbols.person_rounded,
                        bg: p.tint, fg: AppColors.forest),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.name,
                                style: jakarta(15, weight: FontWeight.w800)),
                            Text(
                                '${p.age} ans · ${p.village} · ${duplicatePhoneLabel(p.phone)}',
                                style: jakarta(11, color: AppColors.muted)),
                          ]),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              FadeSlideIn(
                delay: const Duration(milliseconds: 420),
                child: FlatButton(
                  label: him ? "Oui, c'est lui" : "Oui, c'est elle",
                  icon: Symbols.check_rounded,
                  iconColor: AppColors.lime,
                  bg: AppColors.forest,
                  fg: Colors.white,
                  height: 56,
                  size: 15,
                  weight: FontWeight.w800,
                  onTap: () => Get.back(result: true),
                ),
              ),
              const SizedBox(height: 12),
              FadeSlideIn(
                delay: const Duration(milliseconds: 470),
                child: FlatButton(
                    label: "Non, c'est une autre personne",
                    onTap: () => Get.back(result: false)),
              ),
              const SizedBox(height: 12),
              Text("La CNI sera comparée par le serveur à l'envoi.",
                  textAlign: TextAlign.center,
                  style: jakarta(10, color: AppColors.muted)),
            ]),
      ),
    );
  }
}

/// Recto et verso de la CNI, pris à l'appareil photo. Les deux sont obligatoires.
class _CniPhotos extends GetView<NewProducerController> {
  const _CniPhotos();

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Row(children: [
            Text('Photos de la CNI',
                style: jakarta(10,
                    weight: FontWeight.w700, color: AppColors.muted)),
            const Spacer(),
            Obx(() {
              final n = (controller.cniFront.value != null ? 1 : 0) +
                  (controller.cniBack.value != null ? 1 : 0);
              return Text('$n / 2 · avec accord',
                  style: jakarta(10,
                      weight: FontWeight.w700,
                      color: n == 2 ? AppColors.forest : AppColors.muted));
            }),
          ]),
        ),
        Row(children: [
          Expanded(
              child: Obx(() => _CniSlot(
                  label: 'Recto',
                  path: controller.cniFront.value,
                  onTap: () => controller.takeCni(front: true)))),
          const SizedBox(width: 10),
          Expanded(
              child: Obx(() => _CniSlot(
                  label: 'Verso',
                  path: controller.cniBack.value,
                  onTap: () => controller.takeCni(front: false)))),
        ]),
      ]);
}

class _OptionalPhotos extends GetView<NewProducerController> {
  const _OptionalPhotos();

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Text('Photo du producteur et de son terrain · facultatif',
              style:
                  jakarta(10, weight: FontWeight.w700, color: AppColors.muted)),
        ),
        Row(children: [
          Expanded(
              child: Obx(() => _CniSlot(
                  label: 'Producteur',
                  path: controller.portrait.value,
                  onTap: controller.takePortrait))),
          const SizedBox(width: 10),
          Expanded(
              child: Obx(() => _CniSlot(
                  label: 'Terrain',
                  path: controller.terrain.value,
                  onTap: controller.takeTerrain))),
        ]),
      ]);
}

/// Une face de la CNI : cadre pointillé vide, ou aperçu de la photo (toucher pour reprendre).
class _CniSlot extends StatelessWidget {
  const _CniSlot(
      {required this.label, required this.path, required this.onTap});
  final String label;
  final String? path;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final empty =
        Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      const Sym(Symbols.photo_camera_rounded,
          size: 24, color: AppColors.forest),
      const SizedBox(height: 4),
      Text(label, style: jakarta(13, weight: FontWeight.w800)),
      Text('Photo ou galerie', style: jakarta(9, color: AppColors.muted)),
    ]);
    return Pressable(
      onTap: onTap,
      child: AspectRatio(
        aspectRatio: 1.58, // format carte d'identité
        child: AnimatedSwitcher(
          duration: Motion.medium,
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(
                scale: CurvedAnimation(parent: a, curve: Motion.spring),
                child: c),
          ),
          child: path == null
              ? CustomPaint(
                  key: const ValueKey('empty'),
                  painter:
                      DashedBorderPainter(color: AppColors.faint, radius: 16),
                  child: Center(child: empty),
                )
              : ClipRRect(
                  key: ValueKey(path),
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(fit: StackFit.expand, children: [
                    localPathImage(path!, fit: BoxFit.cover),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0x99000000)],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 8,
                      bottom: 6,
                      right: 8,
                      child: Row(children: [
                        Text(label,
                            style: jakarta(12,
                                weight: FontWeight.w800, color: Colors.white)),
                        const Spacer(),
                        const Sym(Symbols.refresh_rounded,
                            size: 16, color: Colors.white),
                      ]),
                    ),
                    const Positioned(
                      top: 6,
                      right: 6,
                      child: IconTile(Symbols.check_rounded,
                          size: 22, radius: 8, iconSize: 15),
                    ),
                  ]),
                ),
        ),
      ),
    );
  }
}

/// Choix de la source d'une photo de CNI : appareil photo ou galerie.
class SourceSheet extends StatelessWidget {
  const SourceSheet({super.key, required this.title, required this.hasPhoto});
  final String title;
  final bool hasPhoto;

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: EdgeInsets.fromLTRB(
            16, 18, 16, 16 + MediaQuery.paddingOf(context).bottom),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(title,
                    style:
                        jakarta(16, weight: FontWeight.w800, tracking: -.01)),
              ),
              SourceTile(
                icon: Symbols.photo_camera_rounded,
                bg: AppColors.lime,
                title: hasPhoto ? 'Reprendre la photo' : 'Prendre une photo',
                sub: "Avec l'appareil photo",
                onTap: () => Get.back(result: ImageSource.camera),
              ),
              const SizedBox(height: 8),
              SourceTile(
                icon: Symbols.photo_library_rounded,
                bg: AppColors.sage,
                title: 'Choisir dans la galerie',
                sub: 'Une photo déjà prise',
                onTap: () => Get.back(result: ImageSource.gallery),
              ),
            ]),
      );
}

class SourceTile extends StatelessWidget {
  const SourceTile(
      {super.key,
      required this.icon,
      required this.bg,
      required this.title,
      required this.sub,
      required this.onTap});
  final IconData icon;
  final Color bg;
  final String title;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        scale: .98,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(20)),
          child: Row(children: [
            IconTile(icon, bg: bg, fg: AppColors.forest),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: jakarta(14, weight: FontWeight.w700)),
                    Text(sub, style: jakarta(12, color: AppColors.muted)),
                  ]),
            ),
            const Sym(Symbols.chevron_right_rounded,
                size: 22, color: AppColors.faint),
          ]),
        ),
      );
}

/// Numéro sénégalais espacé à la saisie (« 77 123 45 67 »).
class _PhoneFormatter extends TextInputFormatter {
  const _PhoneFormatter();

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = PhoneSn.digits(newValue.text);
    if (digits.length > 9) digits = digits.substring(0, 9);
    final text = PhoneSn.format(digits);
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
