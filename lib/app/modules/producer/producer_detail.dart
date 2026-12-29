import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/local/sealed_prefs.dart';
import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/models.dart';
import '../../routes/app_routes.dart';

import '../../services/api_client.dart';
import '../../services/api_config.dart';
import '../../services/offline.dart';
import '../../services/outbox_service.dart';
import '../../services/partial_patch.dart' show isMaskedPhone;
import '../../services/producers_service.dart';
import '../../services/quality_service.dart';
import '../../services/read_cache.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/confirm_sheet.dart';
import '../../widgets/layout.dart';
import '../../widgets/retry.dart';
import 'new_producer.dart' show SourceSheet, SourceTile;

/// 10 · Fiche producteur, avec les onglets Parcelles et Alertes (ajoutés).
class ProducerDetailController extends GetxController {
  final session = Get.find<SessionService>();
  ProducerDetailController({Producer? producer})
      : p = (producer ?? Get.arguments as Producer).obs;

  final Rx<Producer> p;
  final tab = 0.obs;

  Worker? _refusals;

  @override
  void onInit() {
    super.onInit();
    if (!p.value.archived) session.visit(p.value);
    _loadPlots();
    loadAlerts();
    loadRecord();
    if (Get.isRegistered<OutboxService>()) {
      _refusals = ever(Get.find<OutboxService>().queueRefusal, onQueueRefusal);
    }
  }

  @override
  void onClose() {
    _refusals?.dispose();
    super.onClose();
  }

  /// Fiche ou parcelle refusée par la file : la page reprend la valeur du
  /// serveur tout de suite (le motif est affiché par l'app).
  Future<void> onQueueRefusal(OutboxRefusal? r) async {
    final code = p.value.code;
    if (r == null || r.producerCode != code) return;
    final fresh = session.producers.firstWhereOrNull((x) => x.code == code);
    if (fresh != null) p.value = fresh;
    await loadRecord();
  }

  /// Fiche complète, identité en clair et photos, lues à l'ouverture.
  final record = Rxn<Map<String, dynamic>>();
  final orgName = RxnString();
  final pieces = <Map<String, String>>[].obs;
  final recordError = RxnString();

  Future<void> loadRecord() async {
    final id = p.value.remoteId;
    if (id == null) return;
    final api = Get.find<ProducersService>();
    recordError.value = null;
    if (appOffline) {
      await _restoreRecordCache(id);
      await _overlayPending();
      return;
    }
    try {
      final values = await api.detail(id);
      if (canEdit) values.addAll(await api.identity(id));
      record.value = values;
      final orgs = await Get.find<ApiClient>()
          .get('/organisations', query: {'page': 1, 'limit': 100}) as Map;
      orgName.value = null;
      for (final o in (orgs['items'] as List? ?? const []).whereType<Map>()) {
        if (o['id'] == values['orgId']) orgName.value = o['name']?.toString();
      }
      pieces.assignAll(await api.pieces(id));
      await _saveRecordCache(id, values, pieces.toList(), orgName.value);
    } on ApiException catch (e) {
      debugPrint('[ERROR][ProducerDetail.loadRecord] $e');
      final ok = await _restoreRecordCache(id);
      if (!ok) recordError.value = e.userMessage;
    }
    await _overlayPending();
  }

  /// Modification encore sur le téléphone : elle prime sur la fiche lue.
  Future<void> _overlayPending() async {
    if (!Get.isRegistered<OutboxService>() || record.value == null) return;
    final open = await Get.find<OutboxService>()
        .openPayload('producer-update:${p.value.code}');
    if (open == null) return;
    final next = {...record.value!};
    for (final k in const [
      'firstName',
      'lastName',
      'village',
      'sex',
      'age',
      'phone',
      'birthDate',
    ]) {
      final v = open[k];
      if (v == null || (k == 'phone' && isMaskedPhone(v))) continue;
      next[k] = v;
    }
    if ('${open['orgId'] ?? ''}'.isNotEmpty) {
      next['orgId'] = open['orgId'];
      if (p.value.org.trim().isNotEmpty) orgName.value = p.value.org;
    }
    record.value = next;
  }

  String _recordKey(String id) => 'producer_record_cache_$id';

  Future<void> _cacheCurrentRecord() async {
    final id = p.value.remoteId;
    if (id == null) return;
    await _saveRecordCache(id, record.value ?? <String, dynamic>{},
        pieces.toList(), orgName.value);
  }

  Future<void> _saveRecordCache(String id, Map<String, dynamic> values,
      List<Map<String, String>> pieces, String? org) async {
    try {
      await (await SharedPreferences.getInstance()).setSealed(
          _recordKey(id),
          jsonEncode({
            'values': ReadCache.withoutCni(values),
            'pieces': pieces,
            'org': org,
          }));
    } catch (e) {
      debugPrint('[ERROR][ProducerDetail._saveRecordCache] $e');
    }
  }

  Future<bool> _restoreRecordCache(String id) async {
    try {
      final raw = await (await SharedPreferences.getInstance())
          .getSealed(_recordKey(id));
      if (raw == null) {
        recordError.value = 'offline.kept'.tr;
        return false;
      }
      final m = jsonDecode(raw) as Map<String, dynamic>;
      record.value = Map<String, dynamic>.from(m['values'] as Map? ?? {});
      pieces.assignAll([
        for (final p in (m['pieces'] as List? ?? const []))
          if (p is Map) {for (final e in p.entries) '${e.key}': '${e.value}'},
      ]);
      orgName.value = m['org']?.toString();
      recordError.value = null;
      return true;
    } catch (e) {
      debugPrint('[ERROR][ProducerDetail._restoreRecordCache] $e');
      return false;
    }
  }

  String get phoneNumber =>
      (record.value?['phone'] ?? p.value.phone).toString();

  Future<void> call() async {
    final digits = phoneNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    var opened = false;
    if (digits.length >= 9) {
      try {
        opened = await launchUrl(Uri(scheme: 'tel', path: digits));
      } on PlatformException catch (e) {
        debugPrint('[ERROR][ProducerDetail.call] $e');
      }
    }
    if (!opened) {
      showToast('Appel impossible depuis cet appareil.',
          icon: Symbols.phone_disabled_rounded);
    }
  }

  /// Alertes qualité de la fiche (`GET /quality/alerts`, filtrées sur ce producteur).
  final alerts = <QualityAlert>[].obs;
  final loadingAlerts = false.obs;
  final alertsError = RxnString();

  /// Les alertes qualité ne concernent pas tous les rôles (le serveur répond 403).
  bool get canSeeAlerts =>
      session.permissions.isEmpty ||
      session.can('quality.review') ||
      session.can('alert.manage');

  Future<void> loadAlerts() async {
    if (p.value.remoteId == null || !canSeeAlerts) return;
    loadingAlerts.value = true;
    final cacheKey = 'quality_alerts_${p.value.remoteId}';
    if (appOffline) {
      await _restoreAlertsCache(cacheKey);
      loadingAlerts.value = false;
      return;
    }
    try {
      final list = await Get.find<QualityService>().alertsFor(p.value);
      alerts.assignAll(list);
      alertsError.value = null;
      await ReadCache.save(cacheKey, [
        for (final a in list)
          {
            'title': a.title,
            'detail': a.detail,
            'status': a.status,
            'severity': a.severity,
          }
      ]);
    } on ApiException catch (e) {
      debugPrint('[ERROR][ProducerDetail.loadAlerts] $e');
      final restored = await _restoreAlertsCache(cacheKey);
      if (!restored) {
        alertsError.value =
            e.isRetryable ? 'offline.neverLoaded'.tr : e.userMessage;
      }
    } finally {
      loadingAlerts.value = false;
    }
  }

  Future<bool> _restoreAlertsCache(String cacheKey) async {
    final raw = await ReadCache.load(cacheKey);
    if (raw is! List) {
      alerts.clear();
      alertsError.value = 'offline.neverLoaded'.tr;
      return false;
    }
    alerts.assignAll([
      for (final j in raw)
        if (j is Map)
          QualityAlert(
            title: '${j['title'] ?? 'Alerte qualité'}',
            detail: j['detail']?.toString(),
            status: j['status']?.toString(),
            severity: j['severity']?.toString(),
          )
    ]);
    alertsError.value = 'offline.cacheHint'.tr;
    return true;
  }

  /// Parcelles et cultures lues sur le serveur ; en cas d'erreur : la raison et « Réessayer ».
  final loadingPlots = false.obs;
  Future<void> _loadPlots() async {
    loadingPlots.value = true;
    try {
      await runWithRetry(() => session.loadPlots(p.value),
          title: 'Parcelles non chargées');
    } finally {
      loadingPlots.value = false;
    }
  }

  List<Plot> get plots => session.plotsOf(p.value);

  /// Une fiche archivée est en lecture seule : on la restaure avant d'agir dessus.
  bool _guardArchived() {
    if (!p.value.archived) return false;
    showToast("Fiche archivée · restaurez-la d'abord.",
        icon: Symbols.inventory_2_rounded);
    return true;
  }

  void surveyPlot() {
    if (_guardArchived() || _guardSurvey()) return;
    Get.toNamed(Routes.survey, arguments: p.value);
  }

  /// Ouvre les cultures de la parcelle la plus récente du producteur.
  void openCrops([Plot? plot]) {
    if (_guardArchived() || _guardSurvey()) return;
    final target = plot ?? plots.firstOrNull;
    if (target == null) {
      showToast("Relevez d'abord une parcelle.",
          icon: Symbols.pentagon_rounded);
      return;
    }
    final area =
        double.tryParse(target.area.split(' ').first.replaceAll(',', '.')) ?? 0;
    Get.toNamed(Routes.crops,
        arguments: {'code': target.code, 'owner': p.value, 'area': area});
  }

  // ───────── Parcelle · modifier · supprimer

  Future<void> plotMenu(Plot plot) async {
    if (_guardArchived() || _guardSurvey()) return;
    final action = await Get.bottomSheet<String>(
      _PlotMenuSheet(plot: plot),
      barrierColor: const Color(0x8C0A140F),
      enterBottomSheetDuration: const Duration(milliseconds: 380),
    );
    switch (action) {
      case 'crops':
        return openCrops(plot);
      case 'edit':
        return editPlot(plot);
      case 'delete':
        return deletePlot(plot);
    }
  }

  Future<void> editPlot(Plot plot) async {
    final res = await Get.bottomSheet<(String, double)>(
      _PlotEditSheet(plot: plot),
      isScrollControlled: true,
      barrierColor: const Color(0x8C0A140F),
      enterBottomSheetDuration: const Duration(milliseconds: 420),
    );
    if (res == null) return;
    final ok = await runWithRetry(
        () => session.updatePlot(p.value, plot, name: res.$1, areaHa: res.$2),
        title: 'Parcelle non modifiée');
    if (ok) showToast('Parcelle modifiée', icon: Symbols.check_circle_rounded);
  }

  Future<void> deletePlot(Plot plot) async {
    final ok = await confirmSheet(
      title: 'Supprimer ${plot.title} ?',
      message:
          'La parcelle et ses cultures seront supprimées du serveur. Cette action est définitive.',
      confirmLabel: 'Supprimer',
      icon: Symbols.delete_rounded,
      destructive: true,
    );
    if (!ok) return;
    final done = await runWithRetry(() => session.deletePlot(p.value, plot),
        title: 'Parcelle non supprimée');
    if (done) showToast('Parcelle supprimée', icon: Symbols.delete_rounded);
  }

  // ───────── Menu · modifier · archiver

  /// Droit de modifier la fiche (`producer.edit` dans `/me`).
  bool get canEdit => session.can('producer.edit');

  bool _guardEdit() {
    if (canEdit) return false;
    showToast("Votre compte ne permet pas de modifier cette fiche.",
        icon: Symbols.lock_rounded);
    return true;
  }

  /// Parcelles et cultures : droit de terrain, distinct de la modification de la fiche.
  bool _guardSurvey() {
    if (session.permissions.isEmpty || session.can('plot.survey')) return false;
    showToast("Votre compte ne permet pas de relever les parcelles.",
        icon: Symbols.lock_rounded);
    return true;
  }

  Future<void> openMenu() async {
    final action = await Get.bottomSheet<String>(
      _MenuSheet(p: p.value, canEdit: canEdit),
      barrierColor: const Color(0x8C0A140F),
      enterBottomSheetDuration: const Duration(milliseconds: 380),
    );
    switch (action) {
      case 'edit':
        return edit();
      case 'archive':
        return archive();
      case 'restore':
        return restore();
      case 'delete':
        return delete();
    }
  }

  /// Suppression définitive sur le serveur, après confirmation.
  Future<void> delete() async {
    final ok = await confirmSheet(
      title: 'Supprimer ${p.value.name} ?',
      message:
          'La fiche, ses parcelles et ses cultures seront supprimées du serveur. '
          'Cette action est définitive. Pour simplement la masquer, archivez-la.',
      confirmLabel: 'Supprimer',
      icon: Symbols.delete_rounded,
      destructive: true,
    );
    if (!ok) return;
    final done = await runWithRetry(() => session.deleteProducer(p.value),
        title: 'Fiche non supprimée');
    if (!done) return;
    Get.back();
    showToast('Fiche supprimée', icon: Symbols.delete_rounded);
  }

  /// Ouvre le formulaire en mode modification ; il renvoie la fiche mise à jour.
  Future<void> edit() async {
    // Sans type générique : GetX crée la route en `dynamic`, un `toNamed<Producer>` plante au cast.
    final updated = await Get.toNamed(Routes.newProducer, arguments: p.value);
    if (updated is! Producer) return;
    p.value = updated;
    loadRecord();
  }

  /// Archive après confirmation, puis quitte la fiche.
  Future<void> archive() async {
    final ok = await confirmSheet(
      title: 'Archiver ${p.value.name} ?',
      message:
          'La fiche disparaît des listes et de la recherche. Ses parcelles et ses cultures sont conservées. '
          'Vous pourrez la restaurer depuis Producteurs › Archivés.',
      confirmLabel: 'Archiver',
      icon: Symbols.inventory_2_rounded,
    );
    if (!ok) return;
    await session.archiveProducer(p.value);
    Get.back();
    showToast('Fiche archivée', icon: Symbols.inventory_2_rounded);
  }

  void restore() {
    unawaited(() async {
      p.value = await session.restoreProducer(p.value);
      showToast('Fiche restaurée', icon: Symbols.unarchive_rounded);
    }());
  }

  // ───────── Photos de la fiche : portrait et pièces
  final _picker = ImagePicker();
  final uploadingCni = false.obs;
  final savingPhoto = false.obs;

  /// Photo prise ou choisie ; sans caméra (simulateur), on se rabat sur la galerie.
  Future<String?> _pick(ImageSource source) async {
    try {
      return (await _picker.pickImage(
              source: source,
              preferredCameraDevice: CameraDevice.rear,
              maxWidth: 1600,
              imageQuality: 80))
          ?.path;
    } on PlatformException {
      if (source == ImageSource.camera) {
        showToast('Appareil photo indisponible · choix dans la galerie',
            icon: Symbols.no_photography_rounded);
        return _pick(ImageSource.gallery);
      }
      showToast('Accès aux photos refusé. Autorisez-le dans les réglages.',
          icon: Symbols.block_rounded);
      return null;
    }
  }

  String? _editableId() {
    if (_guardArchived() || _guardEdit()) return null;
    final remoteId = p.value.remoteId;
    if (remoteId == null) {
      showToast('Fiche pas encore validée par la coopérative.',
          icon: Symbols.cloud_off_rounded);
    }
    return remoteId;
  }

  /// Photo de la fiche complète une fois chargée ; avant, celle reçue avec la liste.
  String? get photoUrl => record.value == null
      ? p.value.photoUrl
      : record.value!['photoUrl'] as String?;

  /// `true` seulement si l'appel serveur a vraiment réussi (pas un NETWORK avalé).
  Future<bool> _serverOk(Future<void> Function() action,
      {required String title}) async {
    var sent = false;
    final ok = await runWithRetry(() async {
      await action();
      sent = true;
    }, title: title, acceptNetworkAsSuccess: true);
    return ok && sent;
  }

  /// Photo du producteur : prendre, choisir ou retirer.
  Future<void> editPortrait() async {
    final remoteId = _editableId();
    if (remoteId == null) return;
    final action = await Get.bottomSheet<String>(
      _PhotoSheet(
          title: 'Photo du producteur',
          canDelete: photoUrl != null && photoUrl!.isNotEmpty),
      barrierColor: const Color(0x8C0A140F),
    );
    if (action == null) return;
    final api = Get.find<ProducersService>();
    if (action == 'delete') {
      if (!await confirmSheet(
        title: 'Retirer la photo ?',
        message: 'La photo de ${p.value.name} ne sera plus affichée.',
        confirmLabel: 'Oui, retirer',
        cancelLabel: 'Non',
        icon: Symbols.delete_rounded,
        destructive: true,
      )) {
        return;
      }
      savingPhoto.value = true;
      final mutationId = 'producer-photo-del:${p.value.code}';
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId: mutationId,
          entity: 'producer_piece',
          operation: 'delete_photo',
          payload: {
            'remoteId': remoteId,
            'clientCode': p.value.code,
          },
        );
      }
      record.value = {...?record.value, 'photoUrl': null};
      await _cacheCurrentRecord();
      if (appOffline) {
        savingPhoto.value = false;
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      final ok = await _serverOk(() => api.deletePhoto(remoteId),
          title: 'Photo non retirée');
      savingPhoto.value = false;
      if (ok) {
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().markSent(mutationId);
        }
        await loadRecord();
        showSuccess('Photo retirée', p.value.name);
      } else {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
      }
      return;
    }
    final path = await _pick(
        action == 'camera' ? ImageSource.camera : ImageSource.gallery);
    if (path == null) return;
    savingPhoto.value = true;
    String stored = path;
    if (Get.isRegistered<OutboxService>()) {
      stored = await Get.find<OutboxService>()
          .persistCniPhoto(path, side: 'portrait');
    }
    final mutationId = 'producer-piece:${p.value.code}:photo';
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueOrReplace(
        clientMutationId: mutationId,
        entity: 'producer_piece',
        operation: 'upload',
        payload: {
          'remoteId': remoteId,
          'clientCode': p.value.code,
          'filePath': stored,
          'kind': 'photo',
        },
      );
    }
    record.value = {...?record.value, 'photoUrl': stored};
    await _cacheCurrentRecord();
    if (appOffline) {
      savingPhoto.value = false;
      showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
      return;
    }
    final ok = await _serverOk(() => api.uploadPhoto(remoteId, stored),
        title: 'Photo non envoyée');
    savingPhoto.value = false;
    if (ok) {
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent(mutationId);
      }
      await loadRecord();
      showSuccess('Photo enregistrée', p.value.name);
    }
  }

  /// Ajoute une photo de la CNI sur la fiche.
  Future<void> uploadCniPhoto({required bool front}) async {
    final remoteId = _editableId();
    if (remoteId == null) return;
    final source = await Get.bottomSheet<ImageSource>(
      SourceSheet(
          title: front ? 'CNI · recto' : 'CNI · verso', hasPhoto: false),
      barrierColor: const Color(0x8C0A140F),
      enterBottomSheetDuration: const Duration(milliseconds: 380),
    );
    if (source == null) return;
    final path = await _pick(source);
    if (path == null) return;
    uploadingCni.value = true;
    try {
      var stored = path;
      if (Get.isRegistered<OutboxService>()) {
        stored = await Get.find<OutboxService>()
            .persistCniPhoto(path, side: front ? 'front' : 'back');
        final pendingCreate =
            await Get.find<OutboxService>().pendingProducerCreateFor(
          clientCode: p.value.code,
          remoteId: remoteId,
        );
        await Get.find<OutboxService>().replaceProducerCreatePhoto(
          clientCode: p.value.code,
          side: front ? 'cniFrontPath' : 'cniBackPath',
          path: stored,
          remoteId: remoteId,
        );
        if (pendingCreate == null) {
          await Get.find<OutboxService>().enqueueOrReplace(
            clientMutationId:
                'producer-piece:${p.value.code}:${front ? 'front' : 'back'}',
            entity: 'producer_piece',
            operation: 'upload',
            payload: {
              'remoteId': remoteId,
              'clientCode': p.value.code,
              'filePath': stored,
              'kind': 'cni',
            },
          );
        }
      }
      pieces.removeWhere((x) =>
          x['kind'] == 'cni' && x['id'] == 'local:${front ? 'front' : 'back'}');
      pieces.add({
        'id': 'local:${front ? 'front' : 'back'}',
        'name': front ? 'CNI recto' : 'CNI verso',
        'kind': 'cni',
        'url': stored,
      });
      await _cacheCurrentRecord();
      if (appOffline) {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      if (Get.isRegistered<OutboxService>() &&
          await Get.find<OutboxService>().pendingProducerCreateFor(
                clientCode: p.value.code,
                remoteId: remoteId,
              ) !=
              null) {
        await Get.find<OutboxService>().flush();
        await loadRecord();
        showSuccess('Photo de la CNI ajoutée', p.value.name);
        return;
      }
      var alreadySubmitted = false;
      final ok = await _serverOk(
        () async {
          try {
            final api = Get.find<ProducersService>();
            final validated =
                ProducersService.looksValidated(p.value, remoteId);
            await api.uploadPieceForFiche(remoteId, stored,
                ficheValidated: validated);
            await api.submitIfDraft(remoteId, ficheValidated: validated);
          } on ApiException catch (e) {
            if (e.code == 'DOSSIER_SUBMITTED') {
              alreadySubmitted = true;
              return;
            }
            rethrow;
          }
        },
        title: 'Photo non envoyée',
      );
      if (alreadySubmitted) {
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().markSent(
              'producer-piece:${p.value.code}:${front ? 'front' : 'back'}');
        }
        showToast(
            'Ce dossier est déjà soumis : les photos ne peuvent plus être ajoutées.',
            icon: Symbols.info_rounded);
        return;
      }
      if (ok) {
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().markSent(
              'producer-piece:${p.value.code}:${front ? 'front' : 'back'}');
        }
        await loadRecord();
        showSuccess('Photo de la CNI ajoutée', p.value.name);
      }
    } finally {
      uploadingCni.value = false;
    }
  }

  /// Remplace une pièce : la nouvelle est envoyée d'abord, l'ancienne retirée ensuite.
  Future<void> replacePiece(Map<String, String> piece) async {
    final remoteId = _editableId();
    if (remoteId == null) return;
    final action = await Get.bottomSheet<String>(
      const _PhotoSheet(title: 'Remplacer la pièce', canDelete: false),
      barrierColor: const Color(0x8C0A140F),
    );
    if (action == null) return;
    final path = await _pick(
        action == 'camera' ? ImageSource.camera : ImageSource.gallery);
    if (path == null) return;
    uploadingCni.value = true;
    try {
      var stored = path;
      final kind = piece['kind']?.isNotEmpty == true ? piece['kind']! : 'cni';
      if (Get.isRegistered<OutboxService>()) {
        stored = await Get.find<OutboxService>()
            .persistCniPhoto(path, side: 'replace');
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId:
              'producer-piece:${p.value.code}:replace:${piece['id']}',
          entity: 'producer_piece',
          operation: 'upload',
          payload: {
            'remoteId': remoteId,
            'clientCode': p.value.code,
            'filePath': stored,
            'kind': kind,
          },
        );
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId: 'producer-piece-del:${piece['id']}',
          entity: 'producer_piece',
          operation: 'delete',
          payload: {
            'remoteId': remoteId,
            'clientCode': p.value.code,
            'pieceId': piece['id'],
          },
        );
      }
      pieces.removeWhere((x) => x['id'] == piece['id']);
      pieces.add({...piece, 'url': stored});
      await _cacheCurrentRecord();
      if (appOffline) {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      final api = Get.find<ProducersService>();
      final ok = await _serverOk(() async {
        await api.uploadPieceForFiche(remoteId, stored,
            kind: kind,
            ficheValidated: ProducersService.looksValidated(p.value, remoteId));
        await api.deletePiece(remoteId, piece['id']!);
      }, title: 'Pièce non remplacée');
      if (ok) {
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().markSent(
              'producer-piece:${p.value.code}:replace:${piece['id']}');
          await Get.find<OutboxService>()
              .markSent('producer-piece-del:${piece['id']}');
        }
        await loadRecord();
        showSuccess('Pièce remplacée', p.value.name);
      } else {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
      }
    } finally {
      uploadingCni.value = false;
    }
  }

  Future<void> removePiece(Map<String, String> piece) async {
    final remoteId = _editableId();
    if (remoteId == null) return;
    if (!await confirmSheet(
      title: 'Retirer cette pièce ?',
      message: 'Elle ne sera plus visible sur la fiche. Le retrait est tracé.',
      confirmLabel: 'Oui, retirer',
      cancelLabel: 'Non',
      icon: Symbols.delete_rounded,
      destructive: true,
    )) {
      return;
    }
    uploadingCni.value = true;
    try {
      final mutationId = 'producer-piece-del:${piece['id']}';
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId: mutationId,
          entity: 'producer_piece',
          operation: 'delete',
          payload: {
            'remoteId': remoteId,
            'clientCode': p.value.code,
            'pieceId': piece['id'],
          },
        );
      }
      pieces.removeWhere((x) => x['id'] == piece['id']);
      await _cacheCurrentRecord();
      if (appOffline) {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
        return;
      }
      final ok = await _serverOk(
          () =>
              Get.find<ProducersService>().deletePiece(remoteId, piece['id']!),
          title: 'Pièce non retirée');
      if (ok) {
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().markSent(mutationId);
        }
        await loadRecord();
        showSuccess('Pièce retirée', p.value.name);
      } else {
        showToast('offline.kept'.tr, icon: Symbols.cloud_off_rounded);
      }
    } finally {
      uploadingCni.value = false;
    }
  }
}

class ProducerDetailView extends GetView<ProducerDetailController> {
  const ProducerDetailView({super.key});

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        body: Obx(() {
          final p = controller.p.value;
          return Column(children: [
            DarkHeader(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
              child: Column(children: [
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      SquareIconButton.onDark(onTap: Get.back),
                      Text('Fiche producteur',
                          style: jakarta(13,
                              weight: FontWeight.w700, color: Colors.white)),
                      SquareIconButton.onDark(
                          icon: Symbols.more_horiz_rounded,
                          onTap: controller.openMenu),
                    ]),
                const SizedBox(height: 14),
                Row(children: [
                  Pressable(
                    onTap: controller.canEdit && !p.archived
                        ? controller.editPortrait
                        : null,
                    child: Hero(
                        tag: 'avatar-${p.code}',
                        child: _Portrait(
                            producer: p,
                            photoUrl: controller.photoUrl,
                            busy: controller.savingPhoto.value,
                            editable: controller.canEdit && !p.archived)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: FadeSlideIn(
                      delay: const Duration(milliseconds: 150),
                      offset: const Offset(30, 0),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: jakarta(21,
                                    weight: FontWeight.w800,
                                    color: Colors.white,
                                    tracking: -.02,
                                    height: 1.1)),
                            const SizedBox(height: 4),
                            Text(p.code,
                                style: mono(11, color: AppColors.white(.6))),
                            const SizedBox(height: 8),
                            Chip2(
                              label: p.archived
                                  ? 'Archivée'
                                  : p.status != null
                                      ? _cap(p.status!)
                                      : (p.isNew ? 'Recensé' : 'Membre'),
                              icon: p.archived
                                  ? Symbols.inventory_2_rounded
                                  : Symbols.verified_rounded,
                              bg: p.archived
                                  ? AppColors.white(.2)
                                  : (p.isNew
                                      ? AppColors.amberSoft
                                      : AppColors.lime),
                              fg: p.archived ? Colors.white : AppColors.forest,
                              size: 10,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                            ),
                          ]),
                    ),
                  ),
                ]),
                const SizedBox(height: 14),
                // Rattachement : la coopérative et le GIE du producteur.
                Row(children: [
                  Expanded(
                      child: _Belonging(Symbols.apartment_rounded,
                          'Coopérative', p.scoop ?? controller.session.scoop)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _Belonging(Symbols.groups_rounded, 'GIE',
                          controller.orgName.value ?? _orgOf(p))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  _Figure('${controller.plots.length}',
                      controller.plots.length > 1 ? 'parcelles' : 'parcelle'),
                  _Figure(
                      controller.plots
                          .fold<double>(0, (sum, plot) => sum + plot.areaHa)
                          .toStringAsFixed(2)
                          .replaceAll('.', ','),
                      'hectares'),
                  _Figure(p.missing.isEmpty ? 'Complet' : '${p.missing.length}',
                      p.missing.isEmpty ? 'dossier' : 'à compléter'),
                ]),
              ]),
            ),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                    16, 12, 16, 16 + MediaQuery.paddingOf(context).bottom),
                children: [
                  if (p.archived) ...[
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 250),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: AppColors.amberSoft,
                            borderRadius: BorderRadius.circular(18)),
                        child: Row(children: [
                          const Sym(Symbols.inventory_2_rounded,
                              size: 22, color: AppColors.amberInk),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              "Fiche archivée : elle n'apparaît plus dans les listes.",
                              style: jakarta(12,
                                  weight: FontWeight.w600,
                                  color: AppColors.amberInk,
                                  height: 1.35),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Chip2(
                            label: 'Restaurer',
                            icon: Symbols.unarchive_rounded,
                            bg: AppColors.amberInk,
                            fg: Colors.white,
                            onTap: controller.restore,
                          ),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (!p.archived) ...[
                    if (p.missing.isNotEmpty) ...[
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 200),
                        child: Pressable(
                          onTap: controller.canEdit ? controller.edit : null,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                            decoration: BoxDecoration(
                                color: AppColors.amberSoft,
                                borderRadius: BorderRadius.circular(18)),
                            child: Row(children: [
                              const Sym(Symbols.error_rounded,
                                  size: 22, color: AppColors.amberInk),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                    'Manque au dossier : ${p.missing.join(', ')}',
                                    style: jakarta(12.5,
                                        weight: FontWeight.w700,
                                        color: AppColors.amberInk)),
                              ),
                              if (controller.canEdit)
                                const Sym(Symbols.chevron_right_rounded,
                                    size: 22, color: AppColors.amberInk),
                            ]),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 240),
                      offset: const Offset(0, 14),
                      child: Row(children: [
                        for (final (i, action) in [
                          if (controller.canEdit)
                            (Symbols.edit_rounded, 'Modifier', controller.edit),
                          (
                            Symbols.add_location_alt_rounded,
                            'Parcelle',
                            controller.surveyPlot
                          ),
                          (
                            Symbols.potted_plant_rounded,
                            'Cultures',
                            controller.openCrops
                          ),
                          (Symbols.call_rounded, 'Appeler', controller.call),
                        ].indexed) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(
                              child: _Action(
                                  icon: action.$1,
                                  label: action.$2,
                                  onTap: action.$3)),
                        ],
                      ]),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Obx(() => SegmentedPill(
                        labels: [
                          'Infos',
                          'Parcelles (${controller.plots.length})',
                          if (controller.canSeeAlerts)
                            'Alertes (${controller.alerts.where((a) => a.isOpen).length})'
                        ],
                        index: controller.tab.value,
                        onChanged: (i) => controller.tab.value = i,
                      )),
                  const SizedBox(height: 10),
                  Obx(() => AnimatedSwitcher(
                        duration: Motion.medium,
                        transitionBuilder: (c, a) => FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween(
                                    begin: const Offset(0, .06),
                                    end: Offset.zero)
                                .animate(a),
                            child: c,
                          ),
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(controller.tab.value),
                          child: switch (controller.tab.value) {
                            0 => _InfoTab(p: p),
                            1 => _PlotsTab(c: controller),
                            _ => _AlertsTab(c: controller),
                          },
                        ),
                      )),
                ],
              ),
            ),
          ]);
        }),
      ),
    );
  }
}

/// Menu « ··· » de la fiche : modifier et archiver (ou restaurer si archivée).
class _MenuSheet extends StatelessWidget {
  const _MenuSheet({required this.p, required this.canEdit});
  final Producer p;
  final bool canEdit;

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
                child: Text(p.name,
                    style:
                        jakarta(16, weight: FontWeight.w800, tracking: -.01)),
              ),
              if (!p.archived) ...[
                if (canEdit) ...[
                  _MenuTile(
                    icon: Symbols.edit_rounded,
                    bg: AppColors.sage,
                    fg: AppColors.forest,
                    title: 'Modifier la fiche',
                    sub: 'Nom, village, téléphone…',
                    onTap: () => Get.back(result: 'edit'),
                  ),
                  const SizedBox(height: 8),
                ],
                _MenuTile(
                  icon: Symbols.inventory_2_rounded,
                  bg: AppColors.amberSoft,
                  fg: AppColors.amberInk,
                  title: 'Archiver',
                  sub: 'Masque la fiche des listes · restaurable',
                  onTap: () => Get.back(result: 'archive'),
                ),
              ] else
                _MenuTile(
                  icon: Symbols.unarchive_rounded,
                  bg: AppColors.lime,
                  fg: AppColors.forest,
                  title: 'Restaurer la fiche',
                  sub: 'Elle réapparaît dans les listes',
                  onTap: () => Get.back(result: 'restore'),
                ),
            ]),
      );
}

/// Menu d'une parcelle : cultures, modifier, supprimer.
class _PlotMenuSheet extends StatelessWidget {
  const _PlotMenuSheet({required this.plot});
  final Plot plot;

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
                child: Text('${plot.title} · ${plot.area}',
                    style:
                        jakarta(16, weight: FontWeight.w800, tracking: -.01)),
              ),
              _MenuTile(
                icon: Symbols.potted_plant_rounded,
                bg: AppColors.lime,
                fg: AppColors.forest,
                title: 'Cultures',
                sub: 'Déclarer ou modifier les cultures',
                onTap: () => Get.back(result: 'crops'),
              ),
              const SizedBox(height: 8),
              _MenuTile(
                icon: Symbols.edit_rounded,
                bg: AppColors.sage,
                fg: AppColors.forest,
                title: 'Modifier la parcelle',
                sub: 'Nom, surface',
                onTap: () => Get.back(result: 'edit'),
              ),
              const SizedBox(height: 8),
              _MenuTile(
                icon: Symbols.delete_rounded,
                bg: AppColors.redSoft,
                fg: AppColors.redInk,
                title: 'Supprimer',
                sub: 'Efface la parcelle du serveur · définitif',
                onTap: () => Get.back(result: 'delete'),
              ),
            ]),
      );
}

/// Correction du nom et de la surface d'une parcelle. Renvoie (nom, hectares).
class _PlotEditSheet extends StatefulWidget {
  const _PlotEditSheet({required this.plot});
  final Plot plot;

  @override
  State<_PlotEditSheet> createState() => _PlotEditSheetState();
}

class _PlotEditSheetState extends State<_PlotEditSheet> {
  late final _name = TextEditingController(text: widget.plot.title);
  late final _area = TextEditingController(
      text: widget.plot.areaHa > 0
          ? widget.plot.areaHa.toStringAsFixed(2).replaceAll('.', ',')
          : '');

  double? get _ha {
    final v = double.tryParse(_area.text.trim().replaceAll(',', '.'));
    return v != null && v > 0 && v <= 10000 ? v : null;
  }

  bool get _ok =>
      _name.text.trim().isNotEmpty &&
      _name.text.trim().length <= 120 &&
      _ha != null;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _area.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _area.dispose();
    super.dispose();
  }

  Widget _field(String label, TextEditingController c,
          {TextInputType? type,
          List<TextInputFormatter>? formatters,
          String? suffix}) =>
      Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style:
                  jakarta(10, weight: FontWeight.w700, color: AppColors.muted)),
          TextField(
            controller: c,
            keyboardType: type,
            inputFormatters: formatters,
            style: jakarta(18, weight: FontWeight.w800),
            decoration: InputDecoration(
              border: InputBorder.none,
              isCollapsed: true,
              suffixText: suffix,
              suffixStyle:
                  jakarta(14, weight: FontWeight.w700, color: AppColors.muted),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Container(
          decoration: const BoxDecoration(
              color: AppColors.cream,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
          padding: EdgeInsets.fromLTRB(
              16, 20, 16, 16 + MediaQuery.paddingOf(context).bottom),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Modifier la parcelle',
                    style:
                        jakarta(18, weight: FontWeight.w800, tracking: -.02)),
                const SizedBox(height: 14),
                _field('NOM', _name,
                    formatters: [LengthLimitingTextInputFormatter(120)]),
                const SizedBox(height: 8),
                _field('SURFACE', _area,
                    type: const TextInputType.numberWithOptions(decimal: true),
                    formatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      LengthLimitingTextInputFormatter(8)
                    ],
                    suffix: 'ha'),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                      child: FlatButton(
                          label: 'Annuler',
                          height: 50,
                          radius: 16,
                          onTap: Get.back)),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: AnimatedOpacity(
                      duration: Motion.fast,
                      opacity: _ok ? 1 : .45,
                      child: FlatButton(
                        label: 'Enregistrer',
                        icon: Symbols.check_rounded,
                        iconColor: AppColors.lime,
                        bg: AppColors.forest,
                        fg: Colors.white,
                        height: 50,
                        radius: 16,
                        weight: FontWeight.w800,
                        onTap: _ok
                            ? () => Get.back(result: (_name.text.trim(), _ha!))
                            : null,
                      ),
                    ),
                  ),
                ]),
              ]),
        ),
      );
}

class _MenuTile extends StatelessWidget {
  const _MenuTile(
      {required this.icon,
      required this.bg,
      required this.fg,
      required this.title,
      required this.sub,
      required this.onTap});
  final IconData icon;
  final Color bg;
  final Color fg;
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
            IconTile(icon, size: 44, radius: 14, bg: bg, fg: fg, iconSize: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: jakarta(14, weight: FontWeight.w800)),
                    Text(sub, style: jakarta(11.5, color: AppColors.muted)),
                  ]),
            ),
            const Sym(Symbols.chevron_right_rounded,
                size: 22, color: AppColors.faint),
          ]),
        ),
      );
}

/// GIE gardé sur la fiche (liste), tant que la fiche complète n'est pas lue.
String _orgOf(Producer producer) => producer.org.isEmpty || producer.org == '—'
    ? 'Non renseigné'
    : producer.org;

/// Photo du producteur, à défaut ses initiales, dans un cadre citron.
class _Portrait extends StatelessWidget {
  const _Portrait(
      {required this.producer,
      this.photoUrl,
      this.busy = false,
      this.editable = false});
  final Producer producer;
  final String? photoUrl;
  final bool busy;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final initials = Center(
        child: Text(producer.initials,
            style:
                jakarta(24, weight: FontWeight.w800, color: AppColors.forest)));
    final url = photoUrl;
    final frame = Container(
      width: 84,
      height: 84,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
          color: AppColors.lime, borderRadius: BorderRadius.circular(28)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(25),
        child: ColoredBox(
          color: producer.tint,
          child: url == null || url.isEmpty
              ? initials
              : Image.network(ApiConfig.absolute(url),
                  fit: BoxFit.cover,
                  width: 78,
                  height: 78,
                  errorBuilder: (_, __, ___) => initials),
        ),
      ),
    );
    return SizedBox(
      width: 90,
      height: 90,
      child: Stack(children: [
        frame,
        if (busy)
          const Positioned.fill(
              right: 6,
              bottom: 6,
              child: Center(
                  child: CircularProgressIndicator(
                      strokeWidth: 3, color: AppColors.lime))),
        if (editable)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                  color: AppColors.forest,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.lime, width: 2)),
              child: const Sym(Symbols.photo_camera_rounded,
                  size: 16, color: AppColors.lime),
            ),
          ),
      ]),
    );
  }
}

/// Choix pour une photo : appareil, galerie, et retrait s'il y en a une.
class _PhotoSheet extends StatelessWidget {
  const _PhotoSheet({required this.title, required this.canDelete});
  final String title;
  final bool canDelete;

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
              Row(children: [
                Expanded(
                    child: Text(title,
                        style: jakarta(16,
                            weight: FontWeight.w800, tracking: -.01))),
                SquareIconButton(
                    size: 36,
                    icon: Symbols.close_rounded,
                    onTap: () => Get.back()),
              ]),
              const SizedBox(height: 12),
              SourceTile(
                icon: Symbols.photo_camera_rounded,
                bg: AppColors.lime,
                title: 'Prendre une photo',
                sub: "Avec l'appareil photo",
                onTap: () => Get.back(result: 'camera'),
              ),
              const SizedBox(height: 8),
              SourceTile(
                icon: Symbols.photo_library_rounded,
                bg: AppColors.sage,
                title: 'Choisir dans la galerie',
                sub: 'Une photo déjà prise',
                onTap: () => Get.back(result: 'gallery'),
              ),
              if (canDelete) ...[
                const SizedBox(height: 8),
                SourceTile(
                  icon: Symbols.delete_rounded,
                  bg: AppColors.redSoft,
                  title: 'Retirer la photo',
                  sub: 'Elle ne sera plus affichée',
                  onTap: () => Get.back(result: 'delete'),
                ),
              ],
            ]),
      );
}

/// Coopérative ou GIE, dans l'en-tête.
class _Belonging extends StatelessWidget {
  const _Belonging(this.icon, this.label, this.value);
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
            color: AppColors.white(.08),
            borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Sym(icon, size: 18, color: AppColors.lime),
          const SizedBox(width: 8),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: jakarta(10,
                      weight: FontWeight.w700, color: AppColors.white(.6))),
              Text(value.isEmpty ? 'Non renseignée' : value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(12.5,
                      weight: FontWeight.w800, color: Colors.white)),
            ]),
          ),
        ]),
      );
}

/// Chiffre clé de l'en-tête.
class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(value,
              style: jakarta(18,
                  weight: FontWeight.w800,
                  color: AppColors.lime,
                  tracking: -.02)),
          Text(label,
              style: jakarta(10.5,
                  weight: FontWeight.w600, color: AppColors.white(.6))),
        ]),
      );
}

/// Action rapide de la fiche : toutes au même niveau, aucune n'a l'air déjà choisie.
class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(20)),
          child: Column(children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: AppColors.sage,
                  borderRadius: BorderRadius.circular(13)),
              child: Sym(icon, size: 20, color: AppColors.forest),
            ),
            const SizedBox(height: 6),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: jakarta(11.5,
                    weight: FontWeight.w800, color: AppColors.forest)),
          ]),
        ),
      );
}

class _InfoTab extends StatelessWidget {
  const _InfoTab({required this.p});
  final Producer p;

  @override
  Widget build(BuildContext context) => Obx(() {
        final c = Get.find<ProducerDetailController>();
        final record = c.record.value ?? const <String, dynamic>{};
        String value(String key, String fallback) {
          final found = (record[key] ?? '').toString().trim();
          return found.isEmpty ? fallback : found;
        }

        final names = p.name.split(' ');
        final born = DateTime.tryParse(value('birthDate', ''));
        final sex = switch (record['sex']) {
          'F' => 'Femme',
          'H' => 'Homme',
          _ => p.sex,
        };
        final years = value('age', p.age > 0 ? '${p.age}' : '');
        final sections = [
          (
            'Identité',
            [
              (
                Symbols.person_rounded,
                'Prénom',
                value('firstName', names.first)
              ),
              (
                Symbols.badge_rounded,
                'Nom',
                value('lastName', names.skip(1).join(' '))
              ),
              (Symbols.wc_rounded, 'Sexe', sex.isEmpty ? '—' : sex),
              (Symbols.cake_rounded, 'Âge', years.isEmpty ? '—' : '$years ans'),
              (
                Symbols.calendar_month_rounded,
                'Né(e) le',
                born == null ? '—' : _date(born)
              ),
            ]
          ),
          (
            'Contact et pièce',
            [
              (Symbols.call_rounded, 'Téléphone', c.phoneNumber),
              (
                Symbols.id_card_rounded,
                'N° de CNI',
                value('cni', value('cniMasked', '—'))
              ),
            ]
          ),
          (
            'Rattachement',
            [
              (
                Symbols.apartment_rounded,
                'Coopérative',
                p.scoop ?? c.session.scoop
              ),
              (Symbols.groups_rounded, 'GIE', c.orgName.value ?? _orgOf(p)),
              (
                Symbols.location_on_rounded,
                'Village',
                value('village', p.village.isEmpty ? '—' : p.village)
              ),
              if (p.status != null)
                (Symbols.verified_rounded, 'Statut', _cap(p.status!)),
              if (p.createdAt != null)
                (
                  Symbols.event_available_rounded,
                  'Enregistrée le',
                  _date(p.createdAt!)
                ),
            ]
          ),
        ];
        final waiting = p.remoteId == null;
        return Column(children: [
          if (c.recordError.value != null) ...[
            FlatButton(
              label: 'Fiche non chargée · réessayer',
              icon: Symbols.refresh_rounded,
              bg: AppColors.amberSoft,
              fg: AppColors.amberInk,
              height: 46,
              radius: 16,
              onTap: c.loadRecord,
            ),
            const SizedBox(height: 8),
          ],
          for (final (title, rows) in sections) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
              child: Text(title.toUpperCase(),
                  style: jakarta(10.5,
                      weight: FontWeight.w800,
                      color: AppColors.muted,
                      tracking: .06)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(22)),
              child: Column(children: [
                for (final (i, row) in rows.indexed)
                  _InfoRow(row.$2, row.$3,
                      icon: row.$1, last: i == rows.length - 1),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(22)),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const Sym(Symbols.badge_rounded,
                        size: 18, color: AppColors.forest),
                    const SizedBox(width: 8),
                    Text('Pièces et photos',
                        style: jakarta(12, weight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 8),
                  if (waiting)
                    Text('Visibles ici après la validation de son dossier.',
                        style: jakarta(11.5, color: AppColors.muted))
                  else if (c.pieces.isEmpty)
                    Text('Aucune photo pour le moment.',
                        style: jakarta(11.5, color: AppColors.muted))
                  else
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final piece in c.pieces)
                        _PieceThumb(
                            piece: piece, editable: c.canEdit && !p.archived),
                    ]),
                  if (!waiting && c.canEdit) ...[
                    const SizedBox(height: 10),
                    _CniSlotButton(
                      label: c.uploadingCni.value
                          ? 'Envoi en cours…'
                          : 'Ajouter une photo de la CNI',
                      enabled: !c.uploadingCni.value,
                      onTap: () => c.uploadCniPhoto(front: c.pieces.isEmpty),
                    ),
                  ],
                ]),
          ),
        ]);
      });
}

const _pieceLabels = {
  'cni': 'CNI',
  'photo': 'Producteur',
  'terrain': 'Terrain',
  'justificatif': 'Justificatif',
};

/// Vignette d'une pièce ; un toucher l'ouvre en grand, avec « Remplacer » et « Retirer ».
class _PieceThumb extends StatelessWidget {
  const _PieceThumb({required this.piece, required this.editable});
  final Map<String, String> piece;
  final bool editable;

  Widget _image(BoxFit fit) => Image.network(piece['url']!,
      fit: fit,
      errorBuilder: (_, __, ___) => const Center(
          child: Sym(Symbols.description_rounded,
              size: 28, color: AppColors.muted)));

  void _open() {
    final c = Get.find<ProducerDetailController>();
    Get.dialog(
      SafeArea(
        child: Column(children: [
          Expanded(
            child: GestureDetector(
              onTap: Get.back,
              child: InteractiveViewer(child: _image(BoxFit.contain)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              Expanded(
                child: FlatButton(
                  label: 'Fermer',
                  icon: Symbols.close_rounded,
                  height: 48,
                  radius: 16,
                  onTap: Get.back,
                ),
              ),
              if (editable) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FlatButton(
                    label: 'Remplacer',
                    icon: Symbols.cached_rounded,
                    height: 48,
                    radius: 16,
                    onTap: () {
                      Get.back();
                      c.replacePiece(piece);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FlatButton(
                    label: 'Retirer',
                    icon: Symbols.delete_rounded,
                    bg: AppColors.redSoft,
                    fg: AppColors.redInk,
                    iconColor: AppColors.redInk,
                    height: 48,
                    radius: 16,
                    onTap: () {
                      Get.back();
                      c.removePiece(piece);
                    },
                  ),
                ),
              ],
            ]),
          ),
        ]),
      ),
      barrierColor: const Color(0xE60A140F),
    );
  }

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: _open,
        child: Container(
          width: 140,
          height: 90,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
              color: AppColors.sage, borderRadius: BorderRadius.circular(14)),
          child: Stack(fit: StackFit.expand, children: [
            _image(BoxFit.cover),
            Positioned(
              left: 6,
              bottom: 6,
              child: Chip2(
                  label: _pieceLabels[piece['kind']] ?? 'Pièce',
                  bg: AppColors.forest,
                  fg: AppColors.lime,
                  size: 10,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3)),
            ),
            if (editable)
              const Positioned(
                right: 6,
                top: 6,
                child: Sym(Symbols.edit_rounded, size: 18, color: Colors.white),
              ),
          ]),
        ),
      );
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _date(DateTime d) {
  const months = [
    'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', //
    'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'
  ];
  final l = d.toLocal();
  return '${l.day} ${months[l.month - 1]} ${l.year}';
}

/// Bouton d'envoi d'une face de la CNI.
class _CniSlotButton extends StatelessWidget {
  const _CniSlotButton(
      {required this.label, required this.enabled, required this.onTap});
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: Motion.medium,
          height: 44,
          decoration: BoxDecoration(
            color: enabled ? Colors.white : AppColors.white(.5),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: enabled ? AppColors.forest : AppColors.faint,
                width: 1.5),
          ),
          alignment: Alignment.center,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Sym(Symbols.photo_camera_rounded,
                size: 18, color: enabled ? AppColors.forest : AppColors.muted),
            const SizedBox(width: 6),
            Text(label,
                style: jakarta(13,
                    weight: FontWeight.w700,
                    color: enabled ? AppColors.forest : AppColors.muted)),
          ]),
        ),
      );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value, {this.icon, this.last = false});
  final String label;
  final String value;
  final IconData? icon;
  final bool last;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
            border: last
                ? null
                : const Border(bottom: BorderSide(color: AppColors.divider))),
        child: Row(children: [
          if (icon != null) ...[
            Sym(icon!, size: 17, color: AppColors.forest),
            const SizedBox(width: 10),
          ],
          Text(label, style: jakarta(12, color: AppColors.muted)),
          const SizedBox(width: 12),
          Expanded(
              child: Text(value,
                  textAlign: TextAlign.end,
                  style: jakarta(13, weight: FontWeight.w700))),
        ]),
      );
}

class _PlotsTab extends StatelessWidget {
  const _PlotsTab({required this.c});
  final ProducerDetailController c;

  @override
  Widget build(BuildContext context) => Obx(_list);

  Widget _list() => Column(children: [
        if (c.loadingPlots.value && c.plots.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('Chargement des parcelles…',
                style: jakarta(12, color: AppColors.muted)),
          ),
        for (final (i, plot) in c.plots.indexed) ...[
          FadeSlideIn(
            delay: Motion.stagger(i, base: 60),
            scale: .9,
            child: Pressable(
              scale: .97,
              onTap: () => c.plotMenu(plot),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20)),
                child: Row(children: [
                  const IconTile(Symbols.pentagon_rounded,
                      size: 40, radius: 13, bg: AppColors.sage),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${plot.title} · ${plot.area}',
                              style: jakarta(13, weight: FontWeight.w800)),
                          Text(plot.crops,
                              style: jakarta(11, color: AppColors.muted)),
                        ]),
                  ),
                  Chip2(
                    label: plot.status,
                    bg: plot.statusBg,
                    fg: plot.statusInk,
                    size: 10,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  ),
                ]),
              ),
            ),
          ),
        ],
        FadeSlideIn(
          delay: Motion.stagger(2, base: 60),
          child: FlatButton(
            label: 'Mesurer une nouvelle parcelle',
            icon: Symbols.add_location_alt_rounded,
            dashed: true,
            height: 48,
            radius: 16,
            size: 13,
            onTap: c.surveyPlot,
          ),
        ),
      ]);
}

class _AlertsTab extends StatelessWidget {
  const _AlertsTab({required this.c});
  final ProducerDetailController c;

  Widget _note(IconData icon, String text) => FadeSlideIn(
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(20)),
          child: Row(children: [
            IconTile(icon, size: 40, radius: 13),
            const SizedBox(width: 12),
            Expanded(
                child: Text(text, style: jakarta(12, weight: FontWeight.w600))),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Obx(() {
        if (c.p.value.remoteId == null) {
          return _note(Symbols.verified_rounded,
              "Aucune alerte. Le serveur vérifiera la fiche à l'envoi.");
        }
        if (c.loadingAlerts.value && c.alerts.isEmpty) {
          return _note(
              Symbols.hourglass_top_rounded, 'Chargement des alertes…');
        }
        final error = c.alertsError.value;
        if (error != null) {
          return Pressable(
              onTap: c.loadAlerts,
              child: _note(Symbols.cloud_off_rounded,
                  '$error\nTouchez pour réessayer.'));
        }
        if (c.alerts.isEmpty) {
          return _note(Symbols.verified_rounded, 'Aucune alerte qualité.');
        }
        return Column(children: [
          for (final (i, a) in c.alerts.indexed)
            FadeSlideIn(
              delay: Motion.stagger(i, base: 60),
              scale: .9,
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20)),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconTile(
                          a.isOpen
                              ? Symbols.error_rounded
                              : Symbols.check_circle_rounded,
                          size: 36,
                          radius: 12,
                          bg: a.isOpen ? AppColors.redSoft : AppColors.sage,
                          fg: a.isOpen ? AppColors.redInk : AppColors.forest,
                          iconSize: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(a.title,
                                  style: jakarta(13, weight: FontWeight.w800)),
                              if (a.detail != null) ...[
                                const SizedBox(height: 3),
                                Text(a.detail!,
                                    style: jakarta(11,
                                        color: AppColors.muted, height: 1.4)),
                              ],
                              if (a.status != null || a.severity != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                    [a.severity, a.status]
                                        .whereType<String>()
                                        .join(' · '),
                                    style: mono(10, color: AppColors.muted)),
                              ],
                            ]),
                      ),
                    ]),
              ),
            ),
        ]);
      });
}
