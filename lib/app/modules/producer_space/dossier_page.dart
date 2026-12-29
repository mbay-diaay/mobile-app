import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../data/local/sealed_prefs.dart';
import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../core/phone_sn.dart';
import '../../data/local/app_database.dart';
import '../../io/local_fs.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/dossier_put.dart';
import '../../services/offline.dart';
import '../../services/outbox_service.dart';
import '../../services/producer_me_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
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
import 'space_widgets.dart';

ProducerMeService get _me => Get.isRegistered<ProducerMeService>()
    ? Get.find<ProducerMeService>()
    : Get.put(ProducerMeService(), permanent: true);

// ───────────────────────────── modèle

/// Fusionne un GET serveur avec les brouillons locaux encore ouverts.
List<Dossier> mergeDossierLists(
  List<Dossier> local,
  List<Dossier> server,
  Set<String> pendingIds,
) {
  final serverIds = {for (final d in server) d.id};
  return [
    for (final d in local)
      if ((d.id.startsWith('local:') || pendingIds.contains(d.id)) &&
          !serverIds.contains(d.id))
        d,
    ...server,
  ];
}

/// Dossier d'adhésion (`GET /dossiers`, vue `DossierDto`).
class Dossier {
  Dossier(this.raw);
  final Map<String, dynamic> raw;

  String get id => '${raw['id'] ?? ''}';
  String get status => '${raw['status'] ?? 'brouillon'}';
  Map<String, dynamic> get draft =>
      Map<String, dynamic>.from(raw['draft'] as Map? ?? const {});
  String field(String k) => '${draft[k] ?? ''}'.trim();
  int? get age => (draft['age'] as num?)?.toInt();

  /// Date de naissance facultative (AAAA-MM-JJ), vide si non connue.
  String get birthDate => field('birthDate');
  int get documents => (raw['documentIds'] as List?)?.length ?? 0;
  String get updatedAt => '${raw['updatedAt'] ?? raw['createdAt'] ?? ''}';
  List<Map<String, dynamic>> get history => [
        for (final e in (raw['history'] as List? ?? const []))
          if (e is Map) Map<String, dynamic>.from(e)
      ];
  Map<String, dynamic>? get decision => raw['decision'] is Map
      ? Map<String, dynamic>.from(raw['decision'] as Map)
      : null;

  /// Seuls ces états sont modifiables et soumettables (règle de l'API).
  bool get editable => status == 'brouillon' || status == 'complément demandé';

  /// Dernier commentaire de la coopérative (complément demandé, refus…).
  String? get coopComment {
    final d = decision;
    final reason = '${d?['reason'] ?? ''}'.trim();
    final comment = '${d?['comment'] ?? ''}'.trim();
    if (reason.isNotEmpty || comment.isNotEmpty) {
      return [reason, comment].where((x) => x.isNotEmpty).join(uiSep);
    }
    for (final e in history.reversed) {
      final c = '${e['comment'] ?? ''}'.trim();
      if (c.isNotEmpty) return c;
    }
    return null;
  }
}

/// Contrôles de la soumission, recopiés de l'API (`dossier-rules.ts`).
List<({String label, bool ok})> dossierChecks(
    Map<String, dynamic> d, int docs) {
  String f(String k) => '${d[k] ?? ''}'.trim();
  final age = (d['age'] as num?)?.toInt();
  final cni = f('cni').replaceAll(RegExp(r'\D'), '');
  return [
    (
      label: 'Prénom et nom',
      ok: f('firstName').isNotEmpty && f('lastName').isNotEmpty
    ),
    (
      label: 'Âge entre 15 et 100 ans',
      ok: age != null && age >= 15 && age <= 100
    ),
    (label: 'Femme ou homme', ok: f('sex') == 'F' || f('sex') == 'H'),
    (label: 'Téléphone valide', ok: PhoneSn.isValid(f('phone'))),
    (label: 'CNI de 13 chiffres', ok: RegExp(r'^[12]\d{12}$').hasMatch(cni)),
    (label: 'Village', ok: f('village').isNotEmpty),
    (label: 'Organisation (GIE)', ok: f('orgId').isNotEmpty),
    (label: 'Au moins une pièce (photo de la CNI)', ok: docs > 0),
  ];
}

({String label, String text, IconData icon, Color bg, Color fg}) _statusLook(
        String s) =>
    switch (s) {
      'soumis' => (
          label: 'Envoyé',
          text:
              'Votre coopérative a bien reçu votre dossier. Elle va l\'examiner.',
          icon: Symbols.send_rounded,
          bg: AppColors.blueSoft,
          fg: AppColors.blueInk,
        ),
      'en examen' => (
          label: 'En examen',
          text:
              'La coopérative étudie votre dossier. Vous serez prévenu de sa décision.',
          icon: Symbols.manage_search_rounded,
          bg: AppColors.blueSoft,
          fg: AppColors.blueInk,
        ),
      'complément demandé' => (
          label: 'À compléter',
          text:
              'La coopérative demande une correction. Modifiez puis renvoyez votre dossier.',
          icon: Symbols.edit_note_rounded,
          bg: AppColors.amberIconBg,
          fg: AppColors.amberInk,
        ),
      'approuvé' => (
          label: 'Approuvé',
          text:
              'Bienvenue ! Vous êtes membre de la coopérative : votre fiche producteur est créée.',
          icon: Symbols.verified_rounded,
          bg: AppColors.lime,
          fg: AppColors.forest,
        ),
      'refusé' => (
          label: 'Refusé',
          text:
              'Votre dossier n\'a pas été accepté. Rapprochez-vous de votre coopérative.',
          icon: Symbols.block_rounded,
          bg: AppColors.redSoft,
          fg: AppColors.redInk,
        ),
      _ => (
          label: 'Brouillon',
          text:
              'Votre dossier n\'est pas encore envoyé. Vérifiez vos informations puis envoyez-le.',
          icon: Symbols.draft_rounded,
          bg: AppColors.sand,
          fg: AppColors.inkSoft,
        ),
    };

/// Étape du suivi (0 brouillon, 1 envoyé, 2 en examen, 3 décision).
int _step(String s) => switch (s) {
      'soumis' => 1,
      'en examen' || 'complément demandé' => 2,
      'approuvé' || 'refusé' => 3,
      _ => 0,
    };

/// Types de pièces acceptés par `POST /dossiers/:id/files`.
const _pieceKinds = [
  (
    kind: 'cni',
    label: 'CNI',
    help: 'Recto et verso',
    icon: Symbols.id_card_rounded
  ),
  (
    kind: 'photo',
    label: 'Photo',
    help: 'Photo d\'identité',
    icon: Symbols.portrait_rounded
  ),
  (
    kind: 'justificatif',
    label: 'Justificatif',
    help: 'Attestation…',
    icon: Symbols.description_rounded
  ),
];

/// 6 pièces au plus par dossier, 5 Mo chacune (règles de l'API).
const _maxPieces = 6;
const _maxPieceBytes = 5 * 1024 * 1024;

/// « JJ/MM/AAAA » → date réelle, sinon null (31/02 refusé).
DateTime? _parseDay(String s) {
  final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(s.trim());
  if (m == null) return null;
  final d = int.parse(m[1]!), mo = int.parse(m[2]!), y = int.parse(m[3]!);
  final dt = DateTime(y, mo, d);
  return dt.year == y && dt.month == mo && dt.day == d ? dt : null;
}

/// Âge révolu à aujourd'hui.
int _ageOf(DateTime birth) {
  final t = DateTime.now();
  var a = t.year - birth.year;
  if (t.month < birth.month || (t.month == birth.month && t.day < birth.day)) {
    a--;
  }
  return a;
}

String _date(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  return '${dayLabel(isoDay(d))}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

// ───────────────────────────── contrôleur

class MyDossierController extends GetxController {
  final loading = true.obs;
  final error = RxnString();
  final items = <Dossier>[].obs;
  final orgs = <PublicOrganisation>[].obs;
  final busy = false.obs;
  final issues = <String>[].obs;

  /// Pièces du dossier courant (`GET /dossiers/:id/documents`).
  final pieces = <Map<String, dynamic>>[].obs;

  /// Type de pièce en cours d'envoi (cni, photo…), sinon null.
  final uploading = RxnString();
  String scoopId = '';
  Map<String, dynamic> me = const {};

  /// Données relues depuis le téléphone (hors ligne ou échec réseau).
  final fromPhone = false.obs;

  Dossier? get current => items.isEmpty ? null : items.first;
  Worker? _refusals;

  @override
  void onInit() {
    super.onInit();
    load();
    if (Get.isRegistered<OutboxService>()) {
      _refusals = ever(Get.find<OutboxService>().queueRefusal, onQueueRefusal);
    }
  }

  @override
  void onClose() {
    _refusals?.dispose();
    super.onClose();
  }

  /// Modification refusée par la file : la page reprend le dossier du
  /// serveur tout de suite (le motif est affiché par l'app).
  Future<void> onQueueRefusal(OutboxRefusal? r) async {
    final id = r?.dossierId;
    if (id == null || items.every((d) => d.id != id)) return;
    await load();
  }

  Future<void> load() async {
    loading.value = items.isEmpty;
    error.value = null;
    if (appOffline) {
      await _restoreLocal();
      fromPhone.value = true;
      loading.value = false;
      return;
    }
    try {
      final res = await Future.wait([
        _me.dossiers(),
        Get.find<ApiClient>().get('/me'),
      ]);
      if (items.isEmpty) await _restoreLocal();
      final pending = <String>{};
      if (Get.isRegistered<AppDatabase>()) {
        final account = Get.isRegistered<SessionService>()
            ? Get.find<SessionService>().producerAccountId
            : '';
        final db = Get.find<AppDatabase>();
        for (final e in await db.unfinishedOutbox()) {
          if (!await db.outboxVisibleTo(
            entry: e,
            producerSession: true,
            accountId: account,
          )) {
            continue;
          }
          pending.add(e.clientMutationId);
          try {
            final m = jsonDecode(e.payloadJson);
            if (m is Map) {
              for (final k in ['localId', 'dossierId', 'id']) {
                if (m[k] != null) pending.add('${m[k]}');
              }
            }
          } catch (_) {
            // Payload illisible : on ignore cette ligne, sans bloquer la file.
          }
        }
      }
      final keepLocal = [
        for (final d in items)
          if (d.id.startsWith('local:') || pending.contains(d.id)) d
      ];
      final list = [
        for (final m in res[0] as List<Map<String, dynamic>>) Dossier(m)
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      items.assignAll(mergeDossierLists(keepLocal, list, pending));
      await _loadPieces();
      if (res[1] is Map) me = Map<String, dynamic>.from(res[1] as Map);
      scoopId = '${me['scoopId'] ?? ''}';
      if (scoopId.isNotEmpty && orgs.isEmpty) {
        try {
          orgs.assignAll(
              await Get.find<AuthService>().listPublicOrganisations(scoopId));
        } catch (e) {
          debugPrint('[ERROR][DossierController.orgs] $e');
        }
      }
      fromPhone.value = false;
      await _persistLocal();
    } on ApiException catch (e) {
      final ok = await _restoreLocal();
      fromPhone.value = ok;
      if (!ok) error.value = e.userMessage;
    } finally {
      loading.value = false;
    }
  }

  static const _kDossierBase = 'producer_dossier_cache_v1';

  String get _kDossier {
    if (!Get.isRegistered<SessionService>()) return _kDossierBase;
    return Get.find<SessionService>().producerScopedKey(_kDossierBase);
  }

  Future<void> _persistLocal() async {
    try {
      await (await SharedPreferences.getInstance()).setSealed(
          _kDossier,
          jsonEncode({
            'items': [for (final d in items) d.raw],
            'me': me,
            'scoopId': scoopId,
          }));
    } catch (e) {
      debugPrint('[ERROR][MyDossierController._persistLocal] $e');
    }
  }

  Future<bool> _restoreLocal() async {
    try {
      final raw =
          await (await SharedPreferences.getInstance()).getSealed(_kDossier);
      if (raw == null) return false;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      items.assignAll([
        for (final j in (m['items'] as List? ?? const []))
          if (j is Map) Dossier(Map<String, dynamic>.from(j)),
      ]);
      if (m['me'] is Map) me = Map<String, dynamic>.from(m['me'] as Map);
      scoopId = '${m['scoopId'] ?? scoopId}';
      return items.isNotEmpty || me.isNotEmpty;
    } catch (e) {
      debugPrint('[ERROR][MyDossierController._restoreLocal] $e');
      return false;
    }
  }

  Future<void> _loadPieces() async {
    final c = current;
    if (c == null) {
      pieces.clear();
      return;
    }
    try {
      pieces.assignAll(await _me.dossierPieces(c.id));
    } catch (e) {
      debugPrint('[ERROR][DossierController._loadPieces] $e');
    }
  }

  /// Nombre de pièces (liste chargée, sinon les identifiants du dossier).
  int get pieceCount => math.max(pieces.length, current?.documents ?? 0);

  /// Prend ou choisit une photo puis la dépose (`POST /dossiers/:id/files`).
  Future<void> addPiece(String kind, ImageSource source) async {
    final c = current;
    if (c == null || !c.editable || uploading.value != null) return;
    if (pieceCount >= _maxPieces) {
      showToast('6 pièces au plus par dossier', icon: Symbols.error_rounded);
      return;
    }
    final XFile? file;
    try {
      file = await ImagePicker()
          .pickImage(source: source, maxWidth: 2200, imageQuality: 82);
    } catch (_) {
      showToast(
          source == ImageSource.camera
              ? 'Appareil photo indisponible : autorisez-le dans les réglages'
              : 'Galerie indisponible : autorisez-la dans les réglages',
          icon: Symbols.error_rounded);
      return;
    }
    if (file == null) return;
    if (await localFileLength(file.path) > _maxPieceBytes) {
      showToast('Image trop lourde : 5 Mo au plus',
          icon: Symbols.error_rounded);
      return;
    }
    uploading.value = kind;
    try {
      var stored = file.path;
      if (Get.isRegistered<OutboxService>()) {
        stored = await Get.find<OutboxService>()
            .persistCniPhoto(file.path, side: kind);
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId: 'dossier-doc:${c.id}:$kind',
          entity: 'dossier_document',
          operation: 'upload',
          payload: {'dossierId': c.id, 'path': stored, 'kind': kind},
        );
      }
      if (appOffline || c.id.startsWith('local:')) {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      if (Get.isRegistered<OutboxService>() &&
          await Get.find<OutboxService>()
              .mutationHeldForAccount('dossier-doc:${c.id}:$kind')) {
        showToast('offline.awaitAccount'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      await _me.uploadDossierPiece(c.id, stored, kind: kind);
      await load();
      showToast('Pièce ajoutée à votre dossier',
          icon: Symbols.check_circle_rounded);
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent('dossier-doc:${c.id}:$kind');
      }
    } on ApiException catch (e) {
      if (e.isRetryable) {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      // Refusée : le motif est affiché ici, la pièce ne repart pas en file.
      if (OutboxService.isRefusal(e) && Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>()
            .dropAfterDirectRefusal('dossier-doc:${c.id}:$kind', e.userMessage);
      }
      showToast(
          e.code == 'DOSSIER_PIECES_LIMIT'
              ? '6 pièces au plus par dossier'
              : e.userMessage,
          icon: Symbols.error_rounded);
    } finally {
      uploading.value = null;
    }
  }

  /// Ouvre une pièce via son lien signé (valable 5 minutes).
  Future<void> openPiece(Map<String, dynamic> doc) async {
    final c = current;
    if (c == null) return;
    try {
      final url = await _me.dossierPieceLink(c.id, '${doc['id']}');
      if (url == null ||
          !await launchUrl(Uri.parse(url),
              mode: LaunchMode.externalApplication)) {
        showToast('Impossible d\'ouvrir la pièce', icon: Symbols.error_rounded);
      }
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  String orgName(String id) {
    for (final o in orgs) {
      if (o.id == id) return o.name;
    }
    return id;
  }

  /// Valeurs de départ du formulaire : dossier en cours, sinon profil `/me`.
  Map<String, dynamic> initialDraft() {
    final c = current;
    if (c != null && c.editable) return c.draft;
    final name = '${me['name'] ?? ''}'.trim().split(RegExp(r'\s+'));
    final first = '${me['firstName'] ?? ''}'.trim();
    final last = '${me['lastName'] ?? ''}'.trim();
    return {
      'firstName': first.isNotEmpty ? first : (name.isEmpty ? '' : name.first),
      'lastName': last.isNotEmpty
          ? last
          : (name.length > 1 ? name.sublist(1).join(' ') : ''),
      'sex': me['sex'],
      'age': me['age'],
      'birthDate': me['birthDate'],
      'phone': '${me['phone'] ?? ''}',
      'cni': '',
      'village': '',
      'orgId': orgs.length == 1 ? orgs.first.id : '',
      'createMember': true,
    };
  }

  /// Enregistre puis renvoie le message à afficher une fois le formulaire
  /// fermé, ou `null` si l'enregistrement a échoué.
  Future<String?> save(Map<String, dynamic> draft) async {
    final c = current;
    final before = c?.raw['draft'];
    try {
      if (c != null && c.editable) {
        c.raw['draft'] = applyDossierEditLocally(c.draft, draft);
        items.refresh();
        await _persistLocal();
        final mutationId = 'dossier-update:${c.id}';
        final queued = Get.isRegistered<OutboxService>();
        if (queued) {
          await Get.find<OutboxService>().enqueueOrReplace(
            clientMutationId: mutationId,
            entity: 'dossier',
            operation: 'update',
            payload: {
              'dossierId': c.id,
              'draft': draft,
              'firstName':
                  '${c.draft['firstName'] ?? draft['firstName'] ?? ''}',
              'lastName': '${c.draft['lastName'] ?? draft['lastName'] ?? ''}',
            },
          );
        }
        if (!appOffline &&
            !c.id.startsWith('local:') &&
            !(queued &&
                await Get.find<OutboxService>()
                    .mutationHeldForAccount(mutationId))) {
          // Après un envoi de la file en cours, avec toutes les saisies en attente.
          if (queued) {
            await Get.find<OutboxService>().sendOpen(mutationId, (open) async {
              await _me.updateDossier(
                  c.id,
                  open['draft'] is Map
                      ? Map<String, dynamic>.from(open['draft'] as Map)
                      : draft);
            });
          } else {
            await _me.updateDossier(c.id, draft);
          }
          await load();
        }
      } else {
        if (scoopId.isEmpty) {
          showToast('Coopérative introuvable sur votre compte',
              icon: Symbols.error_rounded);
          return null;
        }
        final localId = 'local:${const Uuid().v4()}';
        items.insert(
            0,
            Dossier({
              'id': localId,
              'status': 'brouillon',
              'draft': draft,
              'updatedAt': DateTime.now().toIso8601String(),
            }));
        await _persistLocal();
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().enqueueGeneric(
            entity: 'dossier',
            operation: 'create',
            payload: {'scoopId': scoopId, 'draft': draft, 'localId': localId},
            clientMutationId: localId,
          );
        }
        if (!appOffline &&
            !(Get.isRegistered<OutboxService>() &&
                await Get.find<OutboxService>()
                    .mutationHeldForAccount(localId))) {
          // Sous le verrou de l'entrée, « POST tenté » noté avant l'appel :
          // la file ne renvoie pas une création à la réponse perdue.
          Future<Map<String, dynamic>> post() async {
            final created =
                await _me.createDossier(scoopId: scoopId, draft: draft);
            final remoteId = '${created['id'] ?? ''}';
            if (remoteId.isNotEmpty && Get.isRegistered<SessionService>()) {
              Get.find<SessionService>().reconcileLocalId(localId, remoteId);
            }
            if (Get.isRegistered<OutboxService>()) {
              await Get.find<OutboxService>().updatePayload(localId, {
                'scoopId': scoopId,
                'draft': draft,
                'localId': localId,
                if (remoteId.isNotEmpty) 'dossierId': remoteId,
              });
              if (remoteId.isNotEmpty) {
                await Get.find<OutboxService>().markSent(localId);
              }
            }
            return created;
          }

          final created = Get.isRegistered<OutboxService>()
              ? await Get.find<OutboxService>().sendCreateDirect(localId, post)
              : await post();
          if (created == null) return 'offline.kept'.tr;
          final remoteId = '${created['id'] ?? ''}';
          if (remoteId.isNotEmpty) {
            final i = items.indexWhere((d) => d.id == localId);
            final raw = <String, dynamic>{
              ...created,
              'id': remoteId,
              'draft': created['draft'] ?? draft,
              'status': created['status'] ?? 'brouillon',
            };
            if (i >= 0) {
              items[i] = Dossier(raw);
            } else {
              items.insert(0, Dossier(raw));
            }
            await _persistLocal();
          }
          await load();
          if (remoteId.isNotEmpty &&
              items.every((d) => d.id != remoteId && d.id != localId)) {
            items.insert(
                0,
                Dossier({
                  ...created,
                  'id': remoteId,
                  'draft': created['draft'] ?? draft,
                }));
            await _persistLocal();
          }
        }
      }
      return appOffline ? 'offline.kept'.tr : 'Dossier enregistré';
    } on ApiException catch (e) {
      if (e.isRetryable) return 'offline.kept'.tr;
      // Refusée : le dossier reprend son état d'avant cette saisie.
      if (c != null && c.editable && OutboxService.isRefusal(e)) {
        c.raw['draft'] = before;
        items.refresh();
        await _persistLocal();
      }
      showToast(e.userMessage, icon: Symbols.error_rounded);
      return null;
    }
  }

  Future<void> submit() async {
    final c = current;
    if (c == null || busy.value) return;
    busy.value = true;
    issues.clear();
    try {
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId: 'dossier-submit:${c.id}',
          entity: 'dossier',
          operation: 'submit',
          payload: {'dossierId': c.id},
        );
      }
      if (appOffline || c.id.startsWith('local:')) {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      if (Get.isRegistered<OutboxService>() &&
          await Get.find<OutboxService>()
              .mutationHeldForAccount('dossier-submit:${c.id}')) {
        showToast('offline.awaitAccount'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      if (Get.isRegistered<OutboxService>()) {
        final pendingDocs = [
          for (final e in await Get.find<AppDatabase>().unfinishedOutbox())
            if (e.entity == 'dossier_document') e
        ];
        var photosPending = false;
        for (final e in pendingDocs) {
          try {
            final payload = jsonDecode(e.payloadJson);
            if (payload is Map && '${payload['dossierId'] ?? ''}' == c.id) {
              photosPending = true;
              break;
            }
          } catch (_) {
            // Payload illisible : on bloque la soumission plutôt que d'envoyer trop tôt.
            photosPending = true;
            break;
          }
        }
        if (photosPending) {
          showToast('Envoyez d\'abord les photos de la CNI',
              icon: Symbols.error_rounded);
          return;
        }
      }
      await _me.submitDossier(c.id);
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent('dossier-submit:${c.id}');
      }
      await load();
      showToast('Dossier envoyé à la coopérative',
          icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      if (e.isRetryable) {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      final d = e.details;
      final list = d is Map ? d['issues'] : null;
      if (list is List && list.isNotEmpty) {
        issues.assignAll([
          for (final i in list)
            if (i is Map) '${i['message'] ?? ''}' else '$i'
        ]);
      } else {
        showToast(e.userMessage, icon: Symbols.error_rounded);
      }
    } finally {
      busy.value = false;
    }
  }
}

// ───────────────────────────── page

/// « Mon dossier » : suivi du dossier d'adhésion à la coopérative.
class MyDossierView extends StatelessWidget {
  const MyDossierView({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.put(MyDossierController());
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: Column(children: [
          DarkHeader(
            child: Row(children: [
              SquareIconButton.onDark(onTap: Get.back),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Mon dossier',
                        style: jakarta(18,
                            weight: FontWeight.w800,
                            color: Colors.white,
                            tracking: -.02)),
                    Text('Adhésion à la coopérative',
                        style: jakarta(11.5, color: AppColors.white(.6))),
                  ],
                ),
              ),
              Obx(() => c.loading.value && c.items.isNotEmpty
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: AppColors.lime))
                  : const SizedBox.shrink()),
            ]),
          ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.forest,
              onRefresh: c.load,
              child: Obx(() {
                final d = c.current;
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics()),
                  padding: EdgeInsets.fromLTRB(
                      16, 16, 16, 28 + MediaQuery.paddingOf(context).bottom),
                  children: [
                    if (c.error.value != null) ...[
                      SpaceError(message: c.error.value!, onRetry: c.load),
                      const SizedBox(height: 12),
                    ],
                    if (c.loading.value)
                      const SpaceSkeleton(count: 3, height: 110)
                    else if (d == null)
                      _Welcome(onStart: () => _openForm(c))
                    else ...[
                      FadeSlideIn(child: _StatusHero(d)),
                      const SizedBox(height: 14),
                      FadeSlideIn(
                        delay: Motion.stagger(1, base: 60, step: 70),
                        child: _InfoPanel(
                          d: d,
                          orgName: c.orgName,
                          docs: c.pieceCount,
                          fromPhone: c.fromPhone.value,
                          onEdit: d.editable ? () => _openForm(c) : null,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FadeSlideIn(
                        delay: Motion.stagger(2, base: 60, step: 70),
                        child: _PiecesPanel(c: c, editable: d.editable),
                      ),
                      const SizedBox(height: 14),
                      if (d.editable) ...[
                        FadeSlideIn(
                          delay: Motion.stagger(2, base: 60, step: 70),
                          child: _Checklist(d, docs: c.pieceCount),
                        ),
                        const SizedBox(height: 14),
                      ],
                      FadeSlideIn(
                        delay: Motion.stagger(3, base: 60, step: 70),
                        child: _Timeline(d),
                      ),
                      if (d.editable) ...[
                        const SizedBox(height: 18),
                        if (c.issues.isNotEmpty) ...[
                          _IssuesBox(c.issues),
                          const SizedBox(height: 12),
                        ],
                        SwipeCta.dark(
                          label: 'Glissez pour envoyer',
                          busyLabel: 'Envoi…',
                          icon: Symbols.send_rounded,
                          onConfirm: c.submit,
                        ),
                      ],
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

  static Future<void> _openForm(MyDossierController c) async => Get.to<void>(
        () => _DossierForm(controller: c),
        transition: Transition.cupertino,
        duration: Motion.page,
      );
}

// ───────────────────────────── blocs

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onStart});
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    const steps = [
      (
        Symbols.edit_note_rounded,
        'Je remplis mes informations',
        'Nom, téléphone, CNI, village et GIE, puis une photo de ma CNI.'
      ),
      (
        Symbols.send_rounded,
        'J\'envoie mon dossier',
        'Il part directement à ma coopérative.'
      ),
      (
        Symbols.verified_rounded,
        'La coopérative valide',
        'Ma fiche producteur est créée et je deviens membre.'
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FadeSlideIn(
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.forest,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconTile(Symbols.how_to_reg_rounded,
                    size: 52,
                    radius: 17,
                    bg: AppColors.lime,
                    fg: AppColors.forest,
                    iconSize: 28,
                    fill: true),
                const SizedBox(height: 14),
                Text('Rejoindre ma coopérative',
                    style: display(24, color: Colors.white)),
                const SizedBox(height: 6),
                Text(
                    'Votre dossier d\'adhésion permet à la coopérative de créer votre fiche producteur.',
                    style: jakarta(13.5,
                        color: AppColors.white(.75), height: 1.4)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        FadeSlideIn(
          delay: const Duration(milliseconds: 120),
          child: SpacePanel(
            icon: Symbols.route_rounded,
            title: 'Comment ça marche',
            sub: '3 étapes',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(children: [
                for (final (i, s) in steps.indexed) ...[
                  if (i > 0) const SizedBox(height: 12),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                          color: AppColors.sage, shape: BoxShape.circle),
                      child: Text('${i + 1}',
                          style: jakarta(13,
                              weight: FontWeight.w800,
                              color: AppColors.forest)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.$2,
                              style: jakarta(14, weight: FontWeight.w800)),
                          Text(s.$3,
                              style: jakarta(12.5,
                                  color: AppColors.muted, height: 1.35)),
                        ],
                      ),
                    ),
                  ]),
                ],
              ]),
            ),
          ),
        ),
        const SizedBox(height: 18),
        FadeSlideIn(
          delay: const Duration(milliseconds: 220),
          child: SwipeCta.dark(
            label: 'Glissez pour commencer',
            icon: Symbols.arrow_forward_rounded,
            onConfirm: () async => onStart(),
          ),
        ),
      ],
    );
  }
}

/// Grande carte d'état + suivi en 4 étapes.
class _StatusHero extends StatelessWidget {
  const _StatusHero(this.d);
  final Dossier d;

  @override
  Widget build(BuildContext context) {
    final look = _statusLook(d.status);
    final step = _step(d.status);
    final refused = d.status == 'refusé';
    final comment = d.coopComment;
    const labels = ['Brouillon', 'Envoyé', 'En examen', 'Décision'];
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.divider, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            IconTile(look.icon,
                size: 48,
                radius: 16,
                bg: look.bg,
                fg: look.fg,
                iconSize: 25,
                fill: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(look.label,
                      style:
                          jakarta(20, weight: FontWeight.w800, tracking: -.02)),
                  Text(
                      [
                        'Dossier ${d.id}',
                        if (_date(d.updatedAt).isNotEmpty) _date(d.updatedAt),
                      ].join(uiSep),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: mono(10.5,
                          weight: FontWeight.w600, color: AppColors.muted)),
                ],
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Text(look.text,
              style: jakarta(13.5, color: AppColors.inkSoft, height: 1.4)),
          if (comment != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: look.bg,
                borderRadius: BorderRadius.circular(16),
              ),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Sym(Symbols.chat_rounded, size: 17, color: look.fg),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('« $comment »',
                      style: jakarta(13,
                          weight: FontWeight.w600,
                          color: look.fg,
                          height: 1.35)),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          // Suivi en 4 étapes
          Row(children: [
            for (var i = 0; i < 4; i++) ...[
              Expanded(
                child: Column(children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: i <= step ? 1 : 0),
                    duration: Duration(milliseconds: 500 + i * 160),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => Container(
                      height: 6,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        color: Color.lerp(
                            AppColors.sand,
                            refused && i == 3
                                ? AppColors.redInk
                                : AppColors.forest,
                            v),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(i == 3 && step == 3 ? look.label : labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(10.5,
                          weight: i == step ? FontWeight.w800 : FontWeight.w600,
                          color: i <= step ? AppColors.ink : AppColors.faint)),
                ]),
              ),
              if (i < 3) const SizedBox(width: 6),
            ],
          ]),
        ],
      ),
    );
  }
}

/// Informations saisies dans le dossier.
class _InfoPanel extends StatelessWidget {
  const _InfoPanel(
      {required this.d,
      required this.orgName,
      required this.docs,
      required this.fromPhone,
      this.onEdit});
  final Dossier d;
  final int docs;
  final bool fromPhone;
  final String Function(String id) orgName;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final sex = switch (d.field('sex')) {
      'F' => 'Femme',
      'H' => 'Homme',
      _ => '',
    };
    final cni = d.field('cni');
    final rows = [
      (
        Symbols.badge_rounded,
        'Nom complet',
        '${d.field('firstName')} ${d.field('lastName')}'.trim()
      ),
      (
        Symbols.wc_rounded,
        'Sexe et âge',
        [
          sex,
          if (d.age != null) '${d.age} ans',
          if (d.birthDate.isNotEmpty) 'né(e) le ${dayLabel(d.birthDate)}',
        ].where((x) => x.isNotEmpty).join(uiSep)
      ),
      (
        Symbols.call_rounded,
        'Téléphone',
        d.field('phone').isEmpty ? '' : PhoneSn.format(d.field('phone'))
      ),
      (
        Symbols.id_card_rounded,
        'CNI',
        cni.isEmpty
            ? cniFicheMissingLabel(fromPhone: fromPhone)
            : (cni.length > 4 ? '•••• ${cni.substring(cni.length - 4)}' : cni)
      ),
      (Symbols.location_on_rounded, 'Village', d.field('village')),
      (
        Symbols.groups_rounded,
        'Organisation (GIE)',
        d.field('orgId').isEmpty ? '' : orgName(d.field('orgId'))
      ),
      (
        Symbols.attach_file_rounded,
        'Pièces jointes',
        docs == 0 ? '' : '$docs pièce${docs > 1 ? 's' : ''}'
      ),
    ];
    return SpacePanel(
      icon: Symbols.person_book_rounded,
      title: 'Mes informations',
      sub: d.editable
          ? 'Modifiables tant que le dossier n\'est pas envoyé'
          : 'Envoyées à la coopérative',
      action:
          onEdit == null ? null : PillLink(label: 'Modifier', onTap: onEdit!),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0)
              const Divider(
                  color: AppColors.divider,
                  height: 1,
                  thickness: 1,
                  indent: 60,
                  endIndent: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                IconTile(r.$1,
                    size: 34, radius: 11, bg: AppColors.sage, iconSize: 18),
                const SizedBox(width: 12),
                Expanded(
                  child:
                      Text(r.$2, style: jakarta(12.5, color: AppColors.muted)),
                ),
                const SizedBox(width: 8),
                Flexible(
                  flex: 2,
                  child: Text(r.$3.isEmpty ? 'À compléter' : r.$3,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: jakarta(13.5,
                          weight: FontWeight.w800,
                          color: r.$3.isEmpty
                              ? AppColors.amberInk
                              : AppColors.ink)),
                ),
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

/// « Mes pièces » : le producteur dépose lui-même CNI, photo, justificatif.
class _PiecesPanel extends StatelessWidget {
  const _PiecesPanel({required this.c, required this.editable});
  final MyDossierController c;
  final bool editable;

  Future<void> _add(String kind, String label) async {
    final src = await showChoiceSheet(
      title: 'Ajouter : $label',
      items: const [
        ChoiceItem(
            id: 'camera',
            label: 'Prendre une photo',
            subtitle: 'Posez la pièce à plat, bien éclairée'),
        ChoiceItem(
            id: 'gallery',
            label: 'Choisir dans la galerie',
            subtitle: 'Une photo déjà prise'),
      ],
    );
    if (src == null) return;
    await c.addPiece(
        kind, src == 'camera' ? ImageSource.camera : ImageSource.gallery);
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final list = c.pieces.toList();
        final n = c.pieceCount;
        final full = n >= _maxPieces;
        return SpacePanel(
          icon: Symbols.attach_file_rounded,
          title: 'Mes pièces',
          sub: n == 0
              ? 'Aucune pièce, la CNI est demandée'
              : '$n sur $_maxPieces, touchez pour voir',
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final doc in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _PieceRow(doc: doc, onTap: () => c.openPiece(doc)),
                  ),
                if (editable && !full) ...[
                  Text(
                      n == 0
                          ? 'Prenez en photo votre carte d\'identité (recto et verso). Vous pouvez aussi ajouter une photo d\'identité ou un justificatif.'
                          : 'Ajouter une autre pièce :',
                      style:
                          jakarta(13, color: AppColors.inkSoft, height: 1.4)),
                  const SizedBox(height: 10),
                  Row(children: [
                    for (final (i, k) in _pieceKinds.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: _AddPieceTile(
                          icon: k.icon,
                          label: k.label,
                          help: k.help,
                          busy: c.uploading.value == k.kind,
                          disabled: c.uploading.value != null,
                          onTap: () => _add(k.kind, k.label),
                        ),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 8),
                  Text('Photo nette, 5 Mo au plus, $_maxPieces pièces maximum',
                      style: jakarta(11.5, color: AppColors.muted)),
                ] else if (editable && full)
                  Text('Vous avez atteint 6 pièces : c\'est le maximum.',
                      style: jakarta(13, color: AppColors.muted))
                else if (list.isEmpty)
                  Text('Aucune pièce jointe.',
                      style: jakarta(13, color: AppColors.muted)),
              ],
            ),
          ),
        );
      });
}

class _PieceRow extends StatelessWidget {
  const _PieceRow({required this.doc, required this.onTap});
  final Map<String, dynamic> doc;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kind = '${doc['kind'] ?? ''}';
    final k = _pieceKinds.firstWhereOrNull((x) => x.kind == kind);
    final size = (doc['sizeKb'] as num?)?.round();
    final when = '${doc['uploadedAt'] ?? ''}';
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
        decoration: BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          IconTile(k?.icon ?? Symbols.draft_rounded,
              size: 38,
              radius: 12,
              bg: AppColors.lime,
              fg: AppColors.forest,
              iconSize: 20,
              fill: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(k?.label ?? (kind.isEmpty ? 'Pièce' : kind),
                    style: jakarta(14, weight: FontWeight.w800)),
                Text(
                    [
                      if (size != null) '$size Ko',
                      if (_date(when).isNotEmpty) _date(when),
                    ].join(uiSep),
                    style: jakarta(12, color: AppColors.muted)),
              ],
            ),
          ),
          const Sym(Symbols.visibility_rounded,
              size: 20, color: AppColors.forest),
        ]),
      ),
    );
  }
}

class _AddPieceTile extends StatelessWidget {
  const _AddPieceTile({
    required this.icon,
    required this.label,
    required this.help,
    required this.busy,
    required this.disabled,
    required this.onTap,
  });
  final IconData icon;
  final String label, help;
  final bool busy, disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: disabled ? () {} : onTap,
        child: AnimatedOpacity(
          duration: Motion.fast,
          opacity: disabled && !busy ? .45 : 1,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
            decoration: BoxDecoration(
              color: AppColors.forest,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(children: [
              SizedBox(
                height: 26,
                child: busy
                    ? const Center(
                        child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.2, color: AppColors.lime)),
                      )
                    : Sym(icon, size: 24, color: AppColors.lime, fill: true),
              ),
              const SizedBox(height: 6),
              Text(busy ? 'Envoi…' : label,
                  textAlign: TextAlign.center,
                  style: jakarta(13.5,
                      weight: FontWeight.w800, color: Colors.white)),
              Text(help,
                  textAlign: TextAlign.center,
                  style: jakarta(11, color: AppColors.white(.65))),
            ]),
          ),
        ),
      );
}

/// « Avant d'envoyer » : ce que l'API vérifie à la soumission.
class _Checklist extends StatelessWidget {
  const _Checklist(this.d, {required this.docs});
  final Dossier d;
  final int docs;

  @override
  Widget build(BuildContext context) {
    final checks = dossierChecks(d.draft, docs);
    final done = checks.where((c) => c.ok).length;
    return SpacePanel(
      icon: Symbols.checklist_rounded,
      title: 'Avant d\'envoyer',
      sub: '$done sur ${checks.length} prêts',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: done / checks.length,
                minHeight: 6,
                backgroundColor: AppColors.sand,
                color: AppColors.forest,
              ),
            ),
            const SizedBox(height: 10),
            for (final ch in checks)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Sym(
                      ch.ok
                          ? Symbols.check_circle_rounded
                          : Symbols.radio_button_unchecked_rounded,
                      size: 19,
                      fill: ch.ok,
                      color: ch.ok ? AppColors.forest : AppColors.faint),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(ch.label,
                        style: jakarta(13,
                            weight: FontWeight.w600,
                            color: ch.ok ? AppColors.ink : AppColors.muted)),
                  ),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}

/// Historique du dossier (créé, modifié, soumis, complément, décision…).
class _Timeline extends StatelessWidget {
  const _Timeline(this.d);
  final Dossier d;

  @override
  Widget build(BuildContext context) {
    final events = d.history.reversed.toList();
    return SpacePanel(
      icon: Symbols.history_rounded,
      title: 'Historique',
      sub: events.isEmpty
          ? 'Aucun événement'
          : '${events.length} étape${events.length > 1 ? 's' : ''}',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(children: [
          for (final (i, e) in events.take(8).indexed)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 18,
                    child: Column(children: [
                      Container(
                        width: 10,
                        height: 10,
                        margin: const EdgeInsets.only(top: 4),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i == 0 ? AppColors.forest : AppColors.sand,
                          border: Border.all(
                              color:
                                  i == 0 ? AppColors.lime : AppColors.divider,
                              width: 2),
                        ),
                      ),
                      if (i < events.take(8).length - 1)
                        Expanded(
                          child: Container(width: 2, color: AppColors.divider),
                        ),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_actionLabel('${e['action'] ?? ''}'),
                              style: jakarta(13.5, weight: FontWeight.w800)),
                          Text(
                              [
                                if ('${e['by'] ?? ''}'.trim().isNotEmpty &&
                                    !'${e['by']}'.contains(
                                        '@technicien.mbaydiaay.local'))
                                  '${e['by']}',
                                _date('${e['at'] ?? ''}'),
                              ].where((x) => x.isNotEmpty).join(uiSep),
                              style: jakarta(11.5, color: AppColors.muted)),
                          if ('${e['comment'] ?? ''}'.trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text('« ${e['comment']} »',
                                  style: jakarta(12,
                                      color: AppColors.inkSoft, height: 1.35)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ]),
      ),
    );
  }

  static String _actionLabel(String a) => switch (a) {
        'créé' => 'Dossier créé',
        'modifié' => 'Informations modifiées',
        'soumis' => 'Envoyé à la coopérative',
        'complément fourni' => 'Correction envoyée',
        'rappel' => 'Rappel de la coopérative',
        '' => 'Mise à jour',
        _ => '${a[0].toUpperCase()}${a.substring(1)}',
      };
}

class _IssuesBox extends StatelessWidget {
  const _IssuesBox(this.issues);
  final List<String> issues;

  @override
  Widget build(BuildContext context) => Shake(
        trigger: issues.length,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.redSoft,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Le dossier n\'a pas pu partir',
                  style: jakarta(14,
                      weight: FontWeight.w800, color: AppColors.redInk)),
              const SizedBox(height: 6),
              for (final i in issues)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text('• $i',
                      style:
                          jakarta(12.5, color: AppColors.redInk, height: 1.35)),
                ),
            ],
          ),
        ),
      );
}

// ───────────────────────────── formulaire

class _DossierForm extends StatefulWidget {
  const _DossierForm({required this.controller});
  final MyDossierController controller;

  @override
  State<_DossierForm> createState() => _DossierFormState();
}

class _DossierFormState extends State<_DossierForm> {
  late final Map<String, dynamic> init = widget.controller.initialDraft();
  late final first = TextEditingController(text: '${init['firstName'] ?? ''}');
  late final last = TextEditingController(text: '${init['lastName'] ?? ''}');
  late final phone = TextEditingController(
      text: '${init['phone'] ?? ''}'.isEmpty
          ? ''
          : PhoneSn.format('${init['phone']}'));
  late final cni = TextEditingController(
      text: isCompleteCni(init['cni']) ? '${init['cni']}' : '');
  late final village = TextEditingController(text: '${init['village'] ?? ''}');
  late final age = TextEditingController(
      text: init['age'] is num ? '${(init['age'] as num).round()}' : '');
  late final birth = TextEditingController(text: () {
    final b = DateTime.tryParse('${init['birthDate'] ?? ''}');
    if (b == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(b.day)}/${two(b.month)}/${b.year}';
  }());
  late String sex = '${init['sex'] ?? ''}';
  late String orgId = '${init['orgId'] ?? ''}';
  late bool createMember = init['createMember'] != false;
  String? error;
  String? bad; // champ en erreur
  bool _busy = false;

  @override
  void dispose() {
    for (final t in [first, last, phone, cni, village, age, birth]) {
      t.dispose();
    }
    super.dispose();
  }

  /// Date tapée → âge calculé tout seul.
  void _onBirth(String v) {
    final b = _parseDay(v);
    setState(() {
      if (b != null) age.text = '${_ageOf(b)}';
      if (bad == 'birth') {
        bad = null;
        error = null;
      }
    });
  }

  Future<void> _pickOrg() async {
    final orgs = widget.controller.orgs;
    if (orgs.isEmpty) {
      setState(() => error =
          'Aucun GIE trouvé pour votre coopérative. Tirez la page « Mon dossier » pour actualiser.');
      return;
    }
    final id = await showChoiceSheet(
      title: 'Mon organisation (GIE)',
      selectedId: orgId,
      items: [for (final o in orgs) ChoiceItem(id: o.id, label: o.name)],
    );
    if (id != null) {
      setState(() {
        orgId = id;
        if (bad == 'org') error = bad = null;
      });
    }
  }

  void _fail(String field, String message) => setState(() {
        bad = field;
        error = message;
      });

  Future<void> _save() async {
    if (_busy) return;
    final c = cni.text.replaceAll(RegExp(r'\D'), '');
    final years = int.tryParse(age.text.trim());
    final b = birth.text.trim();
    final born = b.isEmpty ? null : _parseDay(b);
    if (first.text.trim().isEmpty || last.text.trim().isEmpty) {
      return _fail('name', 'Écrivez votre prénom et votre nom.');
    }
    if (sex != 'F' && sex != 'H') {
      return _fail('sex', 'Indiquez si vous êtes une femme ou un homme.');
    }
    if (b.isNotEmpty && born == null) {
      return _fail('birth',
          'Date de naissance incomplète ou impossible : JJ/MM/AAAA, ex. 12/04/1993.');
    }
    if (born != null && (_ageOf(born) < 15 || _ageOf(born) > 100)) {
      return _fail(
          'birth', 'La date de naissance doit donner entre 15 et 100 ans.');
    }
    if (age.text.trim().isNotEmpty &&
        (years == null || years < 15 || years > 100)) {
      return _fail('age', 'L\'âge doit être entre 15 et 100 ans.');
    }
    if (phone.text.trim().isNotEmpty && !PhoneSn.isValid(phone.text)) {
      return _fail('phone', 'Numéro de téléphone invalide (ex. 77 123 45 67).');
    }
    if (c.isNotEmpty && !RegExp(r'^[12]\d{12}$').hasMatch(c)) {
      return _fail('cni', 'La CNI a 13 chiffres et commence par 1 ou 2.');
    }
    if (orgId.isEmpty) {
      return _fail('org', 'Choisissez votre organisation (GIE).');
    }
    setState(() {
      error = bad = null;
      _busy = true;
    });
    final typed = <String, dynamic>{
      'firstName': first.text.trim(),
      'lastName': last.text.trim(),
      'sex': sex,
      'age': years,
      'birthDate': born == null ? null : isoDay(born),
      'phone': PhoneSn.forApi(phone.text),
      'cni': c,
      'village': village.text.trim(),
      'orgId': orgId,
      'createMember': createMember,
    };
    final editing = widget.controller.current?.editable == true;
    final message = await widget.controller.save(editing
        ? buildDossierEditDraft(
            draft: init,
            typed: typed,
            cniUnknown: !isCompleteCni(init['cni']),
          )
        : typed);
    if (message != null) {
      final kept = message == 'offline.kept'.tr;
      closeThenToast(message,
          icon:
              kept ? Symbols.cloud_off_rounded : Symbols.check_circle_rounded);
      return;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final orgName = orgId.isEmpty ? null : widget.controller.orgName(orgId);
    final isNew = widget.controller.current?.editable != true;
    return SpaceFormScaffold(
      title: isNew ? 'Mon dossier' : 'Mes informations',
      sub:
          'Ce que la coopérative doit savoir pour vous inscrire. Vous pourrez tout vérifier avant d\'envoyer.',
      cta: 'Glissez pour enregistrer',
      error: error,
      busy: _busy,
      problem: null,
      onConfirm: _save,
      fields: [
        const FormCaption('Qui êtes-vous ?'),
        FormInputBox(
          controller: first,
          label: 'Prénom',
          hint: 'Ex. Awa',
          caps: TextCapitalization.words,
          error: bad == 'name' && first.text.trim().isEmpty,
        ),
        const SizedBox(height: 10),
        FormInputBox(
          controller: last,
          label: 'Nom',
          hint: 'Ex. Diop',
          caps: TextCapitalization.words,
          error: bad == 'name' && last.text.trim().isEmpty,
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: FormChoice(
              label: 'Femme',
              icon: Symbols.female_rounded,
              on: sex == 'F',
              expand: true,
              onTap: () => setState(() {
                sex = 'F';
                if (bad == 'sex') error = bad = null;
              }),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FormChoice(
              label: 'Homme',
              icon: Symbols.male_rounded,
              on: sex == 'H',
              expand: true,
              onTap: () => setState(() {
                sex = 'H';
                if (bad == 'sex') error = bad = null;
              }),
            ),
          ),
        ]),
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
              onChanged: _onBirth,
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
            'L\'âge est demandé. Si vous connaissez votre date de naissance, tapez-la : l\'âge se calcule tout seul.'),
        const FormCaption('Comment vous joindre ?'),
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
        const SizedBox(height: 10),
        FormInputBox(
          controller: cni,
          label: 'N° de carte d\'identité (CNI)',
          hint: isCompleteCni(init['cni'])
              ? '13 chiffres'
              : cniFormHint(fromPhone: widget.controller.fromPhone.value),
          monoFont: true,
          error: bad == 'cni',
          keyboard: TextInputType.number,
          formatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(13),
          ],
        ),
        const SizedBox(height: 6),
        const _Help(
            'Le numéro est au dos de la carte. Vous ajouterez la photo de la carte juste après.'),
        const FormCaption('Où cultivez-vous ?'),
        FormInputBox(
          controller: village,
          label: 'Village',
          hint: 'Ex. Mboro',
          caps: TextCapitalization.words,
        ),
        const SizedBox(height: 10),
        Pressable(
          onTap: _pickOrg,
          child: AnimatedContainer(
            duration: Motion.fast,
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            decoration: BoxDecoration(
              color: bad == 'org' ? AppColors.redSoft : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: bad == 'org'
                  ? Border.all(color: AppColors.redInk, width: 1.5)
                  : null,
            ),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Organisation (GIE)',
                        style: jakarta(12.5,
                            weight: FontWeight.w700,
                            color: bad == 'org'
                                ? AppColors.redInk
                                : AppColors.muted)),
                    const SizedBox(height: 2),
                    Text(orgName ?? 'Choisir mon GIE',
                        style: jakarta(17,
                            weight: FontWeight.w700,
                            color: orgName == null
                                ? AppColors.faint
                                : AppColors.ink)),
                  ],
                ),
              ),
              const Sym(Symbols.expand_more_rounded,
                  size: 24, color: AppColors.forest),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        const _Help(
            'Le groupement de votre coopérative auquel vous appartenez.'),
        const FormCaption('Devenir membre du GIE ?'),
        Row(children: [
          Expanded(
            child: FormChoice(
              label: 'Oui',
              icon: Symbols.how_to_reg_rounded,
              on: createMember,
              expand: true,
              onTap: () => setState(() => createMember = true),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FormChoice(
              label: 'Non',
              icon: Symbols.person_off_rounded,
              on: !createMember,
              expand: true,
              onTap: () => setState(() => createMember = false),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        _Help(createMember
            ? 'À la validation, vous serez inscrit comme membre du GIE choisi.'
            : 'Vous serez producteur de la coopérative, sans être membre du GIE.'),
        const SizedBox(height: 14),
        const _Help(
            'Enregistrer ne l\'envoie pas encore : vous ajouterez la photo de votre CNI, puis vous enverrez le dossier.'),
      ],
    );
  }
}

/// Petite ligne d'aide sous un champ.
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
