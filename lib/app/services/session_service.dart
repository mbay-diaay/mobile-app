import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/app_colors.dart';
import '../data/commerce_catalog.dart';
import '../data/crop_catalog.dart';
import '../data/mock_data.dart';
import '../data/local/app_database.dart';
import '../data/local/crop_plan_codec.dart';
import '../io/local_fs.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'dossier_put.dart';
import 'network_service.dart';
import 'offline.dart';
import 'outbox_service.dart';
import 'partial_patch.dart';
import 'producer_api_body.dart';
import 'producer_repository.dart';
import 'producers_service.dart';
import 'read_cache.dart';
import 'secure_storage.dart';
import 'tenant_service.dart';

/// Profil choisi à l’ouverture de l’app (une seule appli, deux parcours).
enum AppRole { technician, producer }

/// Technicien connecté (profil renvoyé par l'API).
class TestAccount {
  const TestAccount(
      this.email, this.name, this.fullName, this.initials, this.scoop);
  final String email;
  final String name;
  final String fullName;
  final String initials;
  final String scoop;

  /// Construit l'affichage (prénom, initiales) à partir du nom complet de l'API.
  factory TestAccount.fromUser(AuthUser u, {String scoop = ''}) {
    final parts =
        u.name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final first = parts.isEmpty ? u.email : parts.first;
    final initials = parts.length >= 2
        ? '${parts.first[0]}${parts.last[0]}'
        : (first.isEmpty ? '?' : first[0]);
    return TestAccount(u.email, first, u.name.isEmpty ? u.email : u.name,
        initials.toUpperCase(), scoop);
  }
}

/// État partagé du prototype. Tout ce qui est créé (fiches, parcelles,
/// cultures, corrections) est gardé en mémoire le temps de la session :
/// un redémarrage repart des données de test. Seule l'activation du téléphone
/// (compte, PIN) est enregistrée, pour arriver directement au PIN au relancement.
class SessionService extends GetxService {
  static const defaultPin = '1234';
  static const maxAttempts = 3;

  final account =
      const TestAccount('', 'Technicien', 'Technicien', 'T', '').obs;
  String get technician => account.value.name;
  String get technicianFull => account.value.fullName;
  String get initials => account.value.initials;
  String get scoop => account.value.scoop;

  final pin = defaultPin.obs;
  final failedAttempts = 0.obs;

  /// Epoch ms jusqu’à laquelle le PIN reste bloqué (persisté).
  final lockedUntilMs = 0.obs;

  /// True si le téléphone est activé mais le PIN est illisible (échec fermé).
  final pinMissing = false.obs;

  /// Téléphone activé (étapes 01 à 04 terminées) : le démarrage mène au PIN.
  final activated = false.obs;

  /// Rôle d’entrée : technicien ou producteur (null = écran de choix).
  final appRole = Rxn<AppRole>();

  static const _kActivated = 'activated';
  static const _kAppRole = 'app_role';
  static const _kEmail = 'account_email';
  static const _kName = 'account_name';
  static const _kScoop = 'account_scoop';
  static const _kPin = 'pin';
  static const _kFailedAttempts = 'pin_failed_attempts';
  static const _kLockedUntil = 'pin_locked_until';
  static const _kDemoSeed = 'demo_seed_catalog';
  static const _kProdId = 'producer_user_id';
  static const _kProdName = 'producer_user_name';
  static const _kProdEmail = 'producer_user_email';
  static const _kProdScoop = 'producer_user_scoop';
  static const _kLastProdId = 'producer_last_id';
  static const _kKnownProdIds = 'producer_known_ids_v1';
  static const _kKnownMembers = 'producer_known_members_v1';
  static const _kDistinctFrom = 'producer_distinct_from_v1';
  late final SharedPreferences _prefs;
  final AppSecureStorage _secure = appSecureStorage;

  /// Membres déjà dans l'annuaire au moment où une fiche a été créée.
  final _knownMembersAtCreate = <String, Set<String>>{};

  /// Fiches que l'utilisateur a déclarées distinctes (« autre personne »).
  final _distinctFrom = <String, Set<String>>{};

  /// Profil producteur persisté (cold start sans `Get.arguments`).
  final producerUser = Rxn<AuthUser>();

  /// Relit l'activation enregistrée ; le PIN est dans le trousseau, jamais en clair.
  Future<SessionService> init() async {
    _prefs = await SharedPreferences.getInstance();
    await ReadCache.scrubStoredDossierCni();
    // Dernier nombre de personnes à compléter : affiché tout de suite au lancement.
    _savedTodoCount = _prefs.getInt(_kTodoCount) ?? 0;
    todoCount.value = _savedTodoCount;
    _nextPlot = _prefs.getInt(_kPlotSeq) ?? 35;
    _nextProducer = _prefs.getInt(_kProducerSeq) ?? 20;
    await _loadIdMap();
    _loadProducerLinkGuards();
    await loadOfflinePolicy();
    activated.value = _prefs.getBool(_kActivated) ?? false;
    appRole.value = _parseAppRole(_prefs.getString(_kAppRole));
    await restoreProfile();
    failedAttempts.value = _prefs.getInt(_kFailedAttempts) ?? 0;
    lockedUntilMs.value = _prefs.getInt(_kLockedUntil) ?? 0;
    _expireLockIfNeeded();
    final email = _prefs.getString(_kEmail);
    if (email != null) {
      account.value = TestAccount.fromUser(
          AuthUser(
              id: '',
              email: email,
              name: _prefs.getString(_kName) ?? '',
              role: ''),
          scoop: _prefs.getString(_kScoop) ?? '');
    }
    final prodId = _prefs.getString(_kProdId);
    if (prodId != null && prodId.isNotEmpty) {
      producerUser.value = AuthUser(
        id: prodId,
        email: _prefs.getString(_kProdEmail) ?? '',
        name: _prefs.getString(_kProdName) ?? 'Producteur',
        role: AuthUser.producerRole,
        scoopName: _prefs.getString(_kProdScoop),
      );
    }
    final loaded = await _loadPin();
    if (loaded == null) {
      pinMissing.value = true;
      pin.value = '';
    } else {
      pinMissing.value = false;
      pin.value = loaded;
    }
    // Seed Fatou : catalogue démo + jeton local survivant au cold start.
    if (_prefs.getBool(_kDemoSeed) ?? false) {
      await loadDemoCatalog(persist: false);
    }
    ever(pin, (p) {
      if (p.isEmpty) return;
      unawaited(_secure.write(key: _kPin, value: p));
    });
    return this;
  }

  void _expireLockIfNeeded() {
    final until = lockedUntilMs.value;
    if (until <= 0) return;
    if (DateTime.now().millisecondsSinceEpoch >= until) {
      lockedUntilMs.value = 0;
      failedAttempts.value = 0;
      unawaited(_prefs.remove(_kLockedUntil));
      unawaited(_prefs.setInt(_kFailedAttempts, 0));
    }
  }

  /// Secondes restantes avant nouvel essai PIN (0 = libre).
  int get lockRemainingSeconds {
    _expireLockIfNeeded();
    final until = lockedUntilMs.value;
    if (until <= 0) return 0;
    final ms = until - DateTime.now().millisecondsSinceEpoch;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  Future<void> clearPinLock() async {
    failedAttempts.value = 0;
    lockedUntilMs.value = 0;
    await _prefs.setInt(_kFailedAttempts, 0);
    await _prefs.remove(_kLockedUntil);
  }

  /// Compte producteur courant (vide hors session producteur).
  String get producerAccountId =>
      producerUser.value?.id ?? _prefs.getString(_kProdId) ?? '';

  /// Clé de snapshot / cache dossier, isolée par compte.
  String producerScopedKey(String base) {
    final id = producerAccountId;
    return id.isEmpty ? base : '${base}_$id';
  }

  /// Avant d'afficher les données : autre compte = isoler, pas envoyer.
  /// Renvoie `true` si l'affichage du compte précédent a été retiré.
  Future<bool> adoptProducerAccount(String newId) async {
    final previous =
        _prefs.getString(_kProdId) ?? _prefs.getString(_kLastProdId);
    var switched = false;
    if (previous != null &&
        previous.isNotEmpty &&
        newId.isNotEmpty &&
        previous != newId) {
      await isolateProducerAccount(previous);
      switched = true;
    } else if (previous != null && previous.isNotEmpty) {
      await _migrateLegacyProducerCaches(previous);
    }
    if (newId.isNotEmpty) {
      await _prefs.setString(_kLastProdId, newId);
      await rememberKnownProducerAccount(newId);
      await stampCurrentProducerAccount(newId);
      if (!switched) await _migrateLegacyProducerCaches(newId);
    }
    return switched;
  }

  Set<String> knownProducerAccountIds() {
    final ids = <String>{
      ...(_prefs.getStringList(_kKnownProdIds) ?? const <String>[]),
    };
    for (final k in [_kProdId, _kLastProdId]) {
      final v = _prefs.getString(k);
      if (v != null && v.isNotEmpty) ids.add(v);
    }
    final current = producerUser.value?.id;
    if (current != null && current.isNotEmpty) ids.add(current);
    return ids;
  }

  Future<void> rememberKnownProducerAccount(String id) async {
    if (id.isEmpty) return;
    final ids = knownProducerAccountIds()..add(id);
    await _prefs.setStringList(_kKnownProdIds, ids.toList()..sort());
  }

  Future<void> stampCurrentProducerAccount(String accountId) async {
    if (accountId.isEmpty || !Get.isRegistered<AppDatabase>()) return;
    await rememberKnownProducerAccount(accountId);
    await Get.find<AppDatabase>().repairMisattributedTechnicianOutbox();
    await Get.find<AppDatabase>().stampProducerAccount(accountId);
    await refreshUnconfirmedProducerData();
  }

  /// Saisies producteur sans preuve de compte : visibles, jamais envoyées
  /// tant que le producteur connecté ne les a pas confirmées.
  final unconfirmedProducerData = false.obs;
  final unconfirmedItems = <UnconfirmedProducerItem>[].obs;
  final declinedUnconfirmed = false.obs;
  String _unconfirmedFingerprint = '';

  bool get showUnconfirmedBanner =>
      unconfirmedProducerData.value && !declinedUnconfirmed.value;

  bool get showDeclinedUnconfirmed =>
      unconfirmedProducerData.value && declinedUnconfirmed.value;

  Future<void> refreshUnconfirmedProducerData() async {
    if (!Get.isRegistered<AppDatabase>()) {
      unconfirmedProducerData.value = false;
      unconfirmedItems.clear();
      return;
    }
    try {
      final db = Get.find<AppDatabase>();
      if (!db.isAlive) return;
      final id = producerAccountId;
      final items = await _buildUnconfirmedItems(db, id);
      unconfirmedItems.assignAll(items);
      unconfirmedProducerData.value = items.isNotEmpty;
      final fingerprint = items.map((e) => e.fingerprint).join('|');
      if (fingerprint != _unconfirmedFingerprint) {
        _unconfirmedFingerprint = fingerprint;
        declinedUnconfirmed.value = false;
      }
    } catch (_) {
      unconfirmedProducerData.value = false;
      unconfirmedItems.clear();
    }
  }

  Future<void> confirmUnattributedProducerData() async {
    final id = producerAccountId;
    if (id.isEmpty || !Get.isRegistered<AppDatabase>()) return;
    await Get.find<AppDatabase>().confirmUnattributedProducerData(id);
    declinedUnconfirmed.value = false;
    await hydrateLocalPlots();
    await hydrateLocalCropPlans();
    await refreshPendingFromOutbox();
    await refreshUnconfirmedProducerData();
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().flush();
    }
  }

  /// Les saisies restent en attente, non envoyées, sans suppression.
  Future<void> declineUnattributedProducerData() async {
    declinedUnconfirmed.value = true;
  }

  Future<bool> producerMutationHeld(String clientMutationId) async {
    if (!Get.isRegistered<OutboxService>()) return false;
    return Get.find<OutboxService>().mutationHeldForAccount(clientMutationId);
  }

  /// Copie les caches non isolés vers la clé du compte, puis les retire
  /// pour qu'un autre compte ne les lise pas.
  Future<void> _migrateLegacyProducerCaches(String accountId) async {
    if (accountId.isEmpty) return;
    const snap = 'producer_space_snapshot_v1';
    const dossier = 'producer_dossier_cache_v1';
    final namespacedSnap = '${snap}_$accountId';
    final namespacedDossier = '${dossier}_$accountId';
    if (_prefs.getString(namespacedSnap) == null) {
      final legacy = _prefs.getString(snap);
      if (legacy != null) await _prefs.setString(namespacedSnap, legacy);
    }
    if (_prefs.getString(namespacedDossier) == null) {
      final legacy = _prefs.getString(dossier);
      if (legacy != null) await _prefs.setString(namespacedDossier, legacy);
    }
    await _prefs.remove(snap);
    await _prefs.remove(dossier);
  }

  /// Garde Drift / outbox / snapshot du compte précédent, vide seulement la mémoire.
  Future<void> isolateProducerAccount(String previousId) async {
    // Au retour d'un autre compte, n'attribuer que les lignes déjà prouvées
    // du compte précédent. Jamais les lignes sans propriétaire.
    if (previousId.isNotEmpty) {
      await stampCurrentProducerAccount(previousId);
    }
    await _migrateLegacyProducerCaches(previousId);
    plots.remove('MOI');
    cropPlans.clear();
  }

  /// Snapshot, caches de lecture et parcelles MOI du compte producteur.
  /// Conservé pour `revoke()` : n'est plus utilisé au changement de compte.
  Future<void> clearProducerAccountData() async {
    final snap = producerScopedKey('producer_space_snapshot_v1');
    final dossier = producerScopedKey('producer_dossier_cache_v1');
    await _prefs.remove(snap);
    await _prefs.remove(dossier);
    await _prefs.remove('producer_space_snapshot_v1');
    await _prefs.remove('producer_dossier_cache_v1');
    await _prefs.remove('producer_space.my_plots');
    await _prefs.remove('producer_space.my_crops');
    await _prefs.remove(_kIdMap);
    _idMap.clear();
    await ReadCache.clearAll();
    plots.remove('MOI');
    cropPlans.clear();
    if (Get.isRegistered<AppDatabase>()) {
      await Get.find<AppDatabase>()
          .deletePlotsForOwner('MOI', accountId: producerAccountId);
    }
  }

  /// Expiration de session : on retient l'id pour comparer au prochain login.
  Future<void> rememberProducerAccount() async {
    final id = producerUser.value?.id ?? _prefs.getString(_kProdId);
    if (id != null && id.isNotEmpty) {
      await _prefs.setString(_kLastProdId, id);
    }
  }

  /// Mémorise le producteur connecté (API ou vault local) pour le prochain boot.
  Future<void> saveProducerUser(AuthUser user) async {
    producerUser.value = user;
    await rememberKnownProducerAccount(user.id);
    await _prefs.setString(_kProdId, user.id);
    await _prefs.setString(_kLastProdId, user.id);
    await _prefs.setString(_kProdName, user.name);
    await _prefs.setString(_kProdEmail, user.email);
    if (user.scoopName != null) {
      await _prefs.setString(_kProdScoop, user.scoopName!);
    } else {
      await _prefs.remove(_kProdScoop);
    }
  }

  Future<void> clearProducerUser() async {
    producerUser.value = null;
    await _prefs.remove(_kProdId);
    await _prefs.remove(_kProdName);
    await _prefs.remove(_kProdEmail);
    await _prefs.remove(_kProdScoop);
  }

  /// Migre un ancien PIN SharedPreferences vers le trousseau, puis le supprime.
  /// Renvoie null si le téléphone est activé mais aucun PIN n’est lisible (échec fermé).
  Future<String?> _loadPin() async {
    try {
      final secure = await _secure.read(key: _kPin);
      if (secure != null && secure.isNotEmpty) return secure;
    } catch (e) {
      debugPrint('[ERROR][SessionService._loadPin] $e');
    }
    final legacy = _prefs.getString(_kPin);
    if (legacy != null && legacy.isNotEmpty) {
      try {
        await _secure.write(key: _kPin, value: legacy);
      } catch (e) {
        debugPrint('[ERROR][SessionService._loadPin.migrate] $e');
      }
      await _prefs.remove(_kPin);
      return legacy;
    }
    // Activé sans PIN lisible → ne pas retomber sur 1234.
    if (activated.value) return null;
    return defaultPin;
  }

  AppRole? _parseAppRole(String? raw) => switch (raw) {
        'technician' => AppRole.technician,
        'producer' => AppRole.producer,
        _ => null,
      };

  Future<void> setAppRole(AppRole role) async {
    appRole.value = role;
    await _prefs.setString(
        _kAppRole, role == AppRole.technician ? 'technician' : 'producer');
  }

  Future<void> clearAppRole() async {
    appRole.value = null;
    await _prefs.remove(_kAppRole);
    await clearProducerUser();
  }

  /// Fin de l'activation (écran 04).
  Future<void> completeActivation() async {
    activated.value = true;
    // Activation = parcours technicien ; verrouille le rôle pour le prochain démarrage.
    if (appRole.value != AppRole.technician) {
      await setAppRole(AppRole.technician);
    }
    await _prefs.setBool(_kActivated, true);
    await _prefs.setString(_kEmail, account.value.email);
    await _prefs.setString(_kName, account.value.fullName);
    await _prefs.setString(_kScoop, account.value.scoop);
    try {
      await _secure.write(key: _kPin, value: pin.value);
    } catch (e) {
      debugPrint('[ERROR][SessionService.completeActivation] $e');
    }
    await _prefs.remove(_kPin);
  }

  /// Saisies non envoyées du compte connecté ([mine]) et des autres comptes
  /// gardés sur ce téléphone ([others]).
  Future<({int mine, int others})> unsentByOwner() async {
    if (!Get.isRegistered<AppDatabase>()) return (mine: 0, others: 0);
    final producer = appRole.value == AppRole.producer;
    try {
      return await Get.find<AppDatabase>().unsentByOwner(
        producerSession: producer,
        accountId: producer ? producerAccountId : '',
      );
    } catch (e) {
      debugPrint('[ERROR][SessionService.unsentByOwner] $e');
      return (mine: 0, others: 0);
    }
  }

  /// Saisies non envoyées d'un technicien encore sur le téléphone, et le
  /// compte (e-mail) qui les a faites.
  Future<({int count, String email})> technicianLeftovers() async {
    if (!Get.isRegistered<AppDatabase>()) return (count: 0, email: '');
    final n = await Get.find<AppDatabase>()
        .unsentByOwner(producerSession: false, accountId: '');
    return (count: n.mine, email: _prefs.getString(_kEmail) ?? '');
  }

  /// Photos de CNI qu'aucune saisie gardée n'envoie plus : effacées.
  Future<void> _dropUnusedPhotos(AppDatabase db) async {
    try {
      final open = [
        for (final e in await db.unfinishedOutbox()) e.payloadJson,
      ];
      for (final path in await storedPhotos()) {
        final name = path.split(RegExp(r'[\\/]')).last;
        if (open.any((json) => json.contains(name))) continue;
        await deleteLocalFile(path);
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService.dropUnusedPhotos] $e');
    }
  }

  /// Révocation (écran 25), déconnexion : le prochain démarrage repasse par
  /// l'activation. Seules les données du compte qui part sont effacées ; les
  /// saisies non envoyées d'autres comptes restent en file, envoyées
  /// seulement sous leur propre compte.
  Future<void> revoke() async {
    if (Get.isRegistered<AuthService>()) {
      unawaited(Get.find<AuthService>().logout());
    }
    if (Get.isRegistered<ProducerRepository>()) {
      await Get.find<ProducerRepository>().clearCache();
    }
    final leavingProducer = appRole.value == AppRole.producer;
    var kept = 0;
    var technicianKept = false;
    if (Get.isRegistered<AppDatabase>()) {
      final db = Get.find<AppDatabase>();
      kept = await db.clearAccount(
        producerSession: leavingProducer,
        accountId: leavingProducer ? producerAccountId : '',
      );
      technicianKept = leavingProducer &&
          (await db.unsentByOwner(producerSession: false, accountId: '')).mine >
              0;
      await _dropUnusedPhotos(db);
    }
    await ReadCache.clearAll();
    activated.value = false;
    pinMissing.value = false;
    pin.value = defaultPin;
    permissions.clear();
    usingDemoCatalog.value = false;
    // Rien de l'utilisateur précédent ne doit rester affiché.
    producers.clear();
    recent.clear();
    plots.clear();
    cropPlans.clear();
    commerceLedger.clear();
    todoCount.value = 0;
    _saveTodoCount(0);
    await clearPinLock();
    if (Get.isRegistered<TenantService>()) {
      await Get.find<TenantService>().clear();
    }
    _pendingByTenant.clear();
    await _prefs.remove(_kActivated);
    await _prefs.remove(_kDemoSeed);
    await _prefs.remove(_kAppRole);
    // Parcelles et cultures relevées par le producteur (espace producteur).
    await _prefs.remove('producer_space.my_plots');
    await _prefs.remove('producer_space.my_crops');
    await _prefs.remove('producer_space_snapshot_v1');
    await _prefs.remove('producer_dossier_cache_v1');
    for (final k in _prefs.getKeys().toList()) {
      if (k.startsWith('producer_space_snapshot_v1_') ||
          k.startsWith('producer_dossier_cache_v1_') ||
          k.startsWith('producer_record_cache_')) {
        await _prefs.remove(k);
      }
    }
    // Les saisies gardées peuvent encore viser des ids locaux déjà créés.
    if (kept == 0) {
      await _prefs.remove(_kIdMap);
      _idMap.clear();
    }
    await _prefs.remove(_kLastOnline);
    appRole.value = null;
    await clearProducerUser();
    // Compte du technicien gardé avec ses saisies : un autre compte devra
    // confirmer leur perte avant de les remplacer.
    if (!technicianKept) {
      await _prefs.remove(_kEmail);
      await _prefs.remove(_kName);
      await _prefs.remove(_kScoop);
    }
    await _prefs.remove(_kProfile);
    await _secure.delete(key: _kProfile);
    await _secure.delete(key: _kBirth);
    profile.value = null;
    await _prefs.remove(_kPin);
    try {
      await _secure.delete(key: _kPin);
    } catch (e) {
      debugPrint('[ERROR][SessionService.revoke] $e');
    }
  }

  /// Annuaire : vide au boot ; rempli par l’API / cache, ou par [loadDemoCatalog] (seed local).
  final producers = <Producer>[].obs;
  final recent = <Producer>[].obs;
  final plots = <String, List<Plot>>{}.obs; // clé : code producteur

  /// Cultures déclarées par parcelle (clé : code parcelle) et par saison
  /// (0 = campagne horticole, 1 = contre-saison). Persistées dans Drift.
  final cropPlans = <String, Map<int, List<Crop>>>{}.obs;

  /// Année de chaque saison déclarée (plot → saison → année).
  final cropSeasonYears = <String, Map<int, int>>{};

  int cropSeasonYear(String plotCode, int season) =>
      cropSeasonYears[plotCode]?[season] ?? DateTime.now().year;
  final toFix = <SyncIssue>[].obs;
  final pending = <PendingItem>[].obs;

  /// Dernières saisies déjà reçues par le serveur, pour l’écran Sync.
  final recentSent = <PendingItem>[].obs;

  /// Saisies refusées par le serveur : affichées à part, pas comme « Déjà envoyé ».
  final recentRefused = <PendingItem>[].obs;
  final todoCount = 0.obs;
  Set<String> _lastOutboxPendingLabels = {};

  /// Activité du jour : comptée par le serveur, avancée ici dès qu'on agit.
  final createdToday = 0.obs;
  final surveyedToday = 0.obs;
  final cropsToday = 0.obs;

  /// Villages ajoutés par le technicien (en plus de [MockData.villages]).
  final extraVillages = <String>[].obs;

  /// Coopératives / GIE proposés (démarrage = MockData.orgs).
  final cooperatives = <String>[...MockData.orgs].obs;

  /// Journal local ventes / charges / récoltes / destinations (onglet Production).
  final commerceLedger = <CommerceEntry>[].obs;

  List<String> get villages {
    final all = {...MockData.villages, ...extraVillages};
    final list = all.toList()..sort();
    return list;
  }

  void addVillage(String name) {
    final v = name.trim();
    if (v.isEmpty) return;
    if (MockData.villages.contains(v) || extraVillages.contains(v)) return;
    extraVillages.add(v);
  }

  void addCooperative(String name) {
    final v = name.trim();
    if (v.isEmpty || cooperatives.contains(v)) return;
    cooperatives.add(v);
  }

  /// True seulement après [loadDemoCatalog] (seed local) — faux pour un boot API.
  final usingDemoCatalog = false.obs;

  static const seedTechEmail = 'fatou.sarr@cradesc.example';
  static const seedTechToken = '${ApiClient.localTokenPrefix}seed-tech';

  /// Seed Fatou (flag prefs, catalogue, ou e-mail technique).
  bool get isDemoSeed =>
      usingDemoCatalog.value ||
      (_prefs.getBool(_kDemoSeed) ?? false) ||
      account.value.email == seedTechEmail;

  /// Catalogue de démonstration (seed local Fatou Sarr) — pas au cold start API.
  Future<void> loadDemoCatalog({bool persist = true}) async {
    usingDemoCatalog.value = true;
    producers.assignAll(MockData.producers);
    recent.assignAll(MockData.recent);
    toFix.assignAll(MockData.syncIssues);
    pending.assignAll(MockData.pending);
    todoCount.value = 8;
    createdToday.value = 4;
    surveyedToday.value = 1;
    cropsToday.value = 0;
    if (persist) {
      await _prefs.setBool(_kDemoSeed, true);
    }
  }

  Future<void> clearDemoSeedFlag() async {
    usingDemoCatalog.value = false;
    await _prefs.remove(_kDemoSeed);
  }

  /// Avant une connexion / inscription API : quitte le mode seed local
  /// (jeton `local:`, catalogue démo) pour que `ApiClient` frappe vraiment le serveur.
  Future<void> beginRemoteAuth() async {
    final api = Get.find<ApiClient>();
    if (api.isLocalSession) {
      await api.clearTokens();
    }
    // Nouvelle connexion : la coopérative choisie avant ne doit pas suivre.
    if (Get.isRegistered<TenantService>()) {
      await Get.find<TenantService>().clear();
    }
    await clearDemoSeedFlag();
    if (account.value.email == seedTechEmail) {
      account.value =
          const TestAccount('', 'Technicien', 'Technicien', 'T', '');
      await _prefs.remove(_kEmail);
      await _prefs.remove(_kName);
      await _prefs.remove(_kScoop);
    }
    debugPrint(
        '[SESSION] beginRemoteAuth — seed local désactivé, API autorisée');
  }

  /// Pose le mode seed complet : jeton `local:`, catalogue, PIN, compte Fatou.
  /// [quiet] : ne recharge pas les listes Rx si déjà en seed (évite rebuild
  /// pendant `Get.offAllNamed` → crash `_dependents.isEmpty`).
  Future<void> ensureLocalSeedSession({bool quiet = false}) async {
    final api = Get.find<ApiClient>();
    final alreadySeeded = api.isLocalSession &&
        usingDemoCatalog.value &&
        account.value.email == seedTechEmail &&
        producers.isNotEmpty;

    if (alreadySeeded && quiet) {
      debugPrint('[SESSION] seed déjà actif — skip reload Rx');
      return;
    }

    if (!api.isLocalSession) {
      await api.clearTokens();
      await api.setTokens(
          accessToken: seedTechToken, refreshToken: seedTechToken);
    }

    if (appRole.value != AppRole.technician) {
      await setAppRole(AppRole.technician);
    }
    if (account.value.email != seedTechEmail) {
      signIn(
        const TestAccount(
          seedTechEmail,
          'Fatou',
          'Fatou Sarr',
          'FS',
          'SCOOP Démo Niayes',
        ),
        permissions: const [
          'producer.read',
          'producer.edit',
          'dashboard.read',
        ],
      );
    }
    if (pin.value != defaultPin) pin.value = defaultPin;
    pinMissing.value = false;

    if (!alreadySeeded || !quiet) {
      await loadDemoCatalog();
    } else {
      await _prefs.setBool(_kDemoSeed, true);
    }
    debugPrint(
        '[SESSION] seed local actif (token=${api.isLocalSession}, demo=$isDemoSeed, quiet=$quiet)');
  }

  /// `Get.offAllNamed` après le frame — safe avec Obx / InheritedWidget.
  static void safeOffAllNamed(String route, {Object? arguments}) {
    // Toujours différer : même en idle, un dispose Rx peut encore être en cours.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Get.offAllNamed(route, arguments: arguments);
    });
    // Sans image planifiée (écran statique, ex. splash), le callback ne partirait jamais.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Recalcule « À compléter » hors seed : fiches nouvelles + parcelles sans cultures.
  void refreshTodoCount() {
    if (usingDemoCatalog.value) return;
    // Le badge compte les personnes à compléter, pas les tâches.
    final count = {for (final todo in buildTodos()) todo.groupKey}.length;
    // Tant que tout n'est pas lu, on ne fait pas redescendre le chiffre connu.
    if (producers.isEmpty || activeProducers.any(_plotsUnknown)) {
      todoCount.value = math.max(count, _savedTodoCount);
      return;
    }
    todoCount.value = count;
    _saveTodoCount(count);
  }

  static const _kTodoCount = 'todo_count';
  int _savedTodoCount = 0;

  /// Correspondance identifiants locaux (`local:…`) → ids serveur, pour le flush.
  static const _kIdMap = 'offline_id_map_v1';
  final _idMap = <String, String>{};

  String? remoteIdOf(String localId) => _idMap[localId];

  /// Ids serveur déjà reliés à une autre saisie locale.
  Set<String> remoteIdsMappedExcept(String? localId) => {
        for (final e in _idMap.entries)
          if (localId == null || e.key != localId) e.value,
      };

  void reconcileLocalId(String localId, String remoteId) {
    _idMap[localId] = remoteId;
    unawaited(_prefs.setString(_kIdMap, jsonEncode(_idMap)));
  }

  Future<void> _loadIdMap() async {
    try {
      final raw = _prefs.getString(_kIdMap);
      if (raw == null) return;
      final m = jsonDecode(raw);
      if (m is Map) {
        _idMap
          ..clear()
          ..addAll({for (final e in m.entries) '${e.key}': '${e.value}'});
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService._loadIdMap] $e');
    }
  }

  void _saveTodoCount(int count) {
    _savedTodoCount = count;
    unawaited(SharedPreferences.getInstance()
        .then((prefs) => prefs.setInt(_kTodoCount, count)));
  }

  /// Parcelles pas encore lues sur le serveur : on ne sait pas ce qui manque.
  bool _plotsUnknown(Producer p) =>
      p.remoteId != null && !plots.containsKey(p.code);

  /// Lit les parcelles de toute la coopérative par pages de 100 (quelques requêtes,
  /// au lieu d'une par producteur), pour que « À compléter » soit juste dès le lancement.
  Future<void> loadMissingPlots() async {
    if (_loadingMissingPlots || !producers.any(_plotsUnknown)) return;
    if (appOffline) {
      await hydrateLocalPlots();
      await hydrateLocalCropPlans();
      return;
    }
    _loadingMissingPlots = true;
    final tenant = _activeTenantId;
    try {
      final api = Get.find<ApiClient>();
      final byProducer = <String, List<Map<String, dynamic>>>{};
      var complete = false;
      for (var page = 1; page <= 20 && !complete; page++) {
        final data =
            await api.get('/plots', query: {'limit': 100, 'page': page})
                as Map<String, dynamic>;
        for (final item in data['items'] as List? ?? const []) {
          final row = item as Map<String, dynamic>;
          (byProducer['${row['producerId']}'] ??= []).add(row);
        }
        complete = page >= ((data['pages'] as num?)?.toInt() ?? 1);
      }
      if (tenant != _activeTenantId) return;
      final loaded = <String, List<Plot>>{};
      for (final p in activeProducers.where(_plotsUnknown)) {
        final rows = byProducer[p.remoteId];
        if (rows == null && !complete) continue;
        loaded[p.code] = [
          for (final row in rows ?? const <Map<String, dynamic>>[])
            _withHydratedCrops(row)
        ];
      }
      plots.addAll(loaded);
      refreshTodoCount();
    } on ApiException catch (e) {
      debugPrint('[ERROR][SessionService.loadMissingPlots] $e');
    } finally {
      _loadingMissingPlots = false;
    }
  }

  Plot _withHydratedCrops(Map<String, dynamic> row) {
    final plot = _plotFromApi(row);
    _hydrateCropsFromPlot(row, plot.code);
    return _withCrops(plot);
  }

  bool _loadingMissingPlots = false;

  /// Todos dérivés de la session (hors seed MockData) : une tâche par chose à faire,
  /// regroupées par personne à l'écran « À compléter ».
  List<TodoItem> buildTodos() {
    if (usingDemoCatalog.value) return MockData.todos;
    final out = <TodoItem>[];
    for (final p in activeProducers) {
      if (p.isNew || p.missing.isNotEmpty) {
        out.add(TodoItem(
          Symbols.folder_shared_rounded,
          AppColors.amberSoft,
          AppColors.amberInk,
          'Remplir le dossier',
          p.missing.isEmpty
              ? 'Fiche à compléter'
              : 'Manque : ${p.missing.join(', ')}',
          producer: p,
        ));
      }
      if (_plotsUnknown(p)) continue;
      final pls = plotsOf(p);
      if (pls.isEmpty) {
        out.add(TodoItem(
          Symbols.pentagon_rounded,
          AppColors.blueSoft,
          AppColors.blueInk,
          'Relever une parcelle',
          'Aucune parcelle pour le moment',
          isPlot: true,
          producer: p,
        ));
      }
      for (final pl in pls) {
        final plan = cropPlans[pl.code];
        if (plan == null || plan.values.every((l) => l.isEmpty)) {
          out.add(TodoItem(
            Symbols.eco_rounded,
            AppColors.sage,
            AppColors.forest,
            'Ajouter les cultures',
            'Parcelle ${pl.code} · ${pl.area}',
            isPlot: true,
            producer: p,
            plot: pl,
          ));
        }
      }
    }
    return out;
  }

  int _nextProducer = 20;
  int _nextPlot = 35;
  static const _kPlotSeq = 'plot_seq';
  static const _kProducerSeq = 'producer_seq';

  /// Permissions du technicien (copie de `GET /me`), pour les gardes UI.
  final permissions = <String>[].obs;

  bool can(String permission) => permissions.contains(permission);

  void signIn(TestAccount a, {List<String> permissions = const []}) {
    account.value = a;
    this.permissions.assignAll(permissions);
  }

  /// Profil de la personne connectée (`GET /me`), gardé sur le téléphone pour
  /// l'afficher hors ligne. Null tant qu'aucun profil n'a été lu.
  final profile = Rxn<AuthUser>();
  static const _kProfile = 'profile_cache';

  static const _kBirth = 'profile_birth_date';

  /// Date de naissance (AAAA-MM-JJ) : l'API ne garde que l'âge, on conserve
  /// la date sur le téléphone, chiffrée, pour la préremplir.
  Future<DateTime?> readBirthDate() async {
    try {
      final raw = await _secure.read(key: _kBirth);
      return raw == null ? null : DateTime.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveBirthDate(DateTime d) async {
    try {
      await _secure.write(
          key: _kBirth, value: d.toIso8601String().substring(0, 10));
    } catch (e) {
      debugPrint('[ERROR][SessionService.saveBirthDate] $e');
    }
  }

  /// Relit le profil gardé sur le téléphone (démarrage hors ligne).
  /// Il est stocké **chiffré** (Keychain iOS / Keystore Android), jamais en clair.
  Future<void> restoreProfile() async {
    try {
      final raw = await _secure.read(key: _kProfile);
      if (raw == null) {
        // Ancienne copie en clair : on la supprime.
        await _prefs.remove(_kProfile);
        return;
      }
      profile.value =
          AuthUser.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (e) {
      debugPrint('[ERROR][SessionService.restoreProfile] $e');
    }
  }

  /// Affiche et garde (chiffré) le profil renvoyé par `GET /me`. À appeler
  /// tout de suite après une connexion réussie.
  Future<void> saveProfile(AuthUser me) async {
    // Technicien : le profil affiche la coopérative active, pas la première liée.
    Tenant? active;
    if (me.role == AuthUser.technicianRole &&
        Get.isRegistered<TenantService>()) {
      active = await Get.find<TenantService>().ensure(preferred: me.scoopId);
    }
    final scoop = active?.name ??
        me.scoopName ??
        await _scoopNameOf(me.scoopId) ??
        profile.value?.scoopName ??
        account.value.scoop;
    final full = AuthUser(
      id: me.id,
      email: me.email,
      name: me.name,
      role: me.role,
      scoopId: active?.id ?? me.scoopId,
      scoopName: scoop.isEmpty ? null : scoop,
      permissions: me.permissions,
      phone: me.phone,
      sex: me.sex,
      age: me.age,
    );
    profile.value = full;
    try {
      await _secure.write(key: _kProfile, value: jsonEncode(full.toJson()));
    } catch (e) {
      debugPrint('[ERROR][SessionService.saveProfile] $e');
    }
    if (full.role == AuthUser.technicianRole) {
      account.value = TestAccount.fromUser(full, scoop: scoop);
      permissions.assignAll(full.permissions);
    }
  }

  /// Nom de la coopérative à partir de son identifiant (liste publique).
  Future<String?> _scoopNameOf(String? scoopId) async {
    if (scoopId == null || scoopId.isEmpty) return null;
    try {
      final all = await Get.find<AuthService>().listPublicScoops();
      for (final s in all) {
        if (s.id == scoopId) return s.name;
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService._scoopNameOf] $e');
    }
    return null;
  }

  /// Lit `GET /me` et enregistre le profil. Silencieux : en cas d'échec
  /// (hors ligne…), on garde le dernier profil connu. Renvoie l'erreur éventuelle.
  Future<ApiException?> loadProfile() async {
    if (isDemoSeed) return null;
    try {
      await saveProfile(await Get.find<AuthService>().me());
      return null;
    } on ApiException catch (e) {
      debugPrint('[ERROR][SessionService.loadProfile] $e');
      return e;
    }
  }

  /// Dossiers remplis, parcelles relevées et cultures déclarées aujourd'hui par ce compte.
  Future<void> loadTodayActivity() async {
    if (isDemoSeed) return;
    if (Get.isRegistered<NetworkService>() &&
        !Get.find<NetworkService>().online.value) {
      return;
    }
    try {
      final data = await Get.find<ApiClient>().get('/me/activity/today')
          as Map<String, dynamic>;
      createdToday.value = (data['dossiers'] as num?)?.toInt() ?? 0;
      surveyedToday.value = (data['plots'] as num?)?.toInt() ?? 0;
      cropsToday.value = (data['crops'] as num?)?.toInt() ?? 0;
    } on ApiException catch (e) {
      debugPrint('[ERROR][SessionService.loadTodayActivity] $e');
    }
  }

  /// Recharge le profil API après reconnexion (même compte, données locales gardées).
  Future<void> refreshMe() async {
    final me = await Get.find<AuthService>().me();
    signIn(
      TestAccount.fromUser(me, scoop: me.scoopName ?? ''),
      permissions: me.permissions,
    );
    unawaited(loadProfile());
  }

  String? get _activeTenantId =>
      Get.isRegistered<ApiClient>() ? Get.find<ApiClient>().tenantId : null;

  final _pendingByTenant = <String, List<PendingItem>>{};

  /// Change de coopérative : vide tout ce qui est affiché puis recharge la
  /// nouvelle. Les envois en attente restent liés à leur coopérative.
  Future<void> switchTenant(Tenant tenant) async {
    final previous = _activeTenantId;
    if (previous == tenant.id) return;
    if (previous != null) _pendingByTenant[previous] = pending.toList();
    await Get.find<TenantService>().select(tenant);
    producers.clear();
    recent.clear();
    plots.clear();
    cropPlans.clear();
    commerceLedger.clear();
    toFix.clear();
    pending.assignAll(_pendingByTenant[tenant.id] ?? const []);
    todoCount.value = 0;
    _saveTodoCount(0);
    // Activité du jour : celle de la coopérative choisie, relue à l'accueil.
    createdToday.value = 0;
    surveyedToday.value = 0;
    cropsToday.value = 0;
    final me = profile.value;
    if (me != null) {
      await saveProfile(AuthUser(
        id: me.id,
        email: me.email,
        name: me.name,
        role: me.role,
        scoopId: tenant.id,
        scoopName: tenant.name,
        permissions: me.permissions,
        phone: me.phone,
        sex: me.sex,
        age: me.age,
      ));
    }
    await _prefs.setString(_kScoop, tenant.name);
    await restoreProducers();
  }

  /// Politique hors ligne : durée max alignée sur le refresh token (7 j).
  /// Au-delà, on demande une reconnexion ; les données locales restent
  /// jusqu’à révocation ou changement de compte.
  static const offlineMax = Duration(days: 7);
  static const _kLastOnline = 'offline_last_online_at';
  final lastOnlineAt = Rxn<DateTime>();
  final offlineExpired = false.obs;

  Future<void> loadOfflinePolicy() async {
    final raw = _prefs.getString(_kLastOnline);
    lastOnlineAt.value = raw == null ? null : DateTime.tryParse(raw);
    refreshOfflineExpired();
  }

  Future<void> markOnlineSuccess() async {
    final now = DateTime.now();
    lastOnlineAt.value = now;
    offlineExpired.value = false;
    await _prefs.setString(_kLastOnline, now.toIso8601String());
  }

  void refreshOfflineExpired() {
    final at = lastOnlineAt.value;
    if (at == null) {
      offlineExpired.value = false;
      return;
    }
    offlineExpired.value = DateTime.now().difference(at) > offlineMax;
  }

  /// Annuaire du cache local (instantané, fonctionne hors ligne).
  Future<void> restoreProducers() async {
    final cached = await Get.find<ProducerRepository>().cached();
    final online = !Get.isRegistered<NetworkService>() ||
        Get.find<NetworkService>().online.value;
    debugPrint(
        '[SESSION] restoreProducers n=${cached.length} online=$online tenant=$_activeTenantId');
    applyServerProducers(cached);
    if (Get.isRegistered<AppDatabase>()) {
      await Get.find<AppDatabase>().repairMisattributedTechnicianOutbox();
    }
    await hydrateLocalProducers();
    await bumpProducerSeqFromStore();
    await hydrateLocalPlots();
    await hydrateLocalCropPlans();
    await hydrateCommerce();
    await refreshPendingFromOutbox();
  }

  /// Espace producteur : parcelles MOI + cultures + file, sans l'annuaire tech.
  Future<void> restoreProducerSpace() async {
    final id = producerAccountId;
    if (id.isNotEmpty) {
      await stampCurrentProducerAccount(id);
      await _migrateLegacyProducerCaches(id);
    }
    if (Get.isRegistered<AppDatabase>()) {
      await Get.find<AppDatabase>().repairMisattributedTechnicianOutbox();
    }
    await migrateProducerPlotsFromPrefs();
    await hydrateLocalPlots();
    await hydrateLocalCropPlans();
    await refreshPendingFromOutbox();
    await refreshUnconfirmedProducerData();
  }

  /// Réinjecte le journal Drift (`LocalCommerce`) en mémoire.
  Future<void> hydrateCommerce() async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final rows =
          await Get.find<AppDatabase>().allCommerce(tenantId: _activeTenantId);
      commerceLedger.assignAll([
        for (final r in rows)
          CommerceEntry(
            kind: r.kind,
            label: r.label,
            producerName: r.producerName,
            producerCode: r.producerCode,
            amount: r.amount,
            qty: r.qty,
            unit: r.unit,
            category: r.category,
            at: r.at,
          ),
      ]);
    } catch (e) {
      debugPrint('[ERROR][SessionService.hydrateCommerce] $e');
    }
  }

  /// Réinjecte les fiches Drift (`LocalProducers`) absentes de la mémoire.
  Future<void> hydrateLocalProducers() async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final rows =
          await Get.find<AppDatabase>().allProducers(tenantId: _activeTenantId);
      final pendingCodes = await _pendingProducerCodes();
      for (final row in rows) {
        var idx = producers.indexWhere((p) =>
            p.code == row.code ||
            p.code == row.clientId ||
            (row.remoteId != null &&
                row.remoteId!.isNotEmpty &&
                p.remoteId == row.remoteId) ||
            (row.isNew &&
                _sameProducerLink(
                    p,
                    Producer(
                      initials: '',
                      name: '${row.firstName} ${row.lastName}'.trim(),
                      village: row.village,
                      age: row.age,
                      tint: p.tint,
                      code: row.code,
                      phone: row.phone,
                      sex: row.sex.isEmpty ? '—' : row.sex,
                      remoteId: row.remoteId,
                      dossierId: row.clientId,
                    ))));
        // Après validation, le code et l'id changent : dossier si le serveur
        // l'indique, sinon nom + village + sexe + âge + téléphone. Jamais le nom seul.
        if (idx < 0) {
          final probe = Producer(
            initials: '',
            name: '${row.firstName} ${row.lastName}'.trim(),
            village: row.village,
            age: row.age,
            tint: AppColors.forest,
            code: row.code,
            phone: row.phone,
            sex: row.sex.isEmpty ? '—' : row.sex,
            remoteId: row.remoteId,
            dossierId: row.clientId,
          );
          final hits = [
            for (var i = 0; i < producers.length; i++)
              if (_sameProducerLink(producers[i], probe)) i
          ];
          if (hits.length == 1) idx = hits.single;
        }
        if (idx < 0 &&
            row.remoteId != null &&
            row.remoteId!.isNotEmpty &&
            producers.any((p) => p.remoteId == row.remoteId)) {
          continue;
        }
        if (idx >= 0) {
          final cur = producers[idx];
          final pendingLocal = pendingCodes.contains(row.code) ||
              pendingCodes.contains(row.clientId) ||
              pendingCodes.contains('producer-update:${row.code}') ||
              pendingCodes.contains('producer-update:${row.clientId}');
          final alreadySynced = (cur.remoteId ?? '').isNotEmpty && !cur.isNew;
          final keepLocal =
              pendingLocal || row.archived || (row.isNew && !alreadySynced);
          if (keepLocal) {
            final name = '${row.firstName} ${row.lastName}'.trim();
            final initials = name.isEmpty
                ? cur.initials
                : (name.split(RegExp(r'\s+')).length >= 2
                    ? '${name[0]}${name.split(RegExp(r'\s+')).last[0]}'
                    : name[0]);
            _replace(
              cur,
              cur.copyWith(
                name: name.isEmpty ? cur.name : name,
                initials: initials.toUpperCase(),
                village: row.village,
                phone: row.phone.isEmpty ? cur.phone : row.phone,
                sex: row.sex.isEmpty ? cur.sex : row.sex,
                org: row.org.isEmpty ? cur.org : row.org,
                age: row.age,
                archived: row.archived,
                isNew: row.isNew,
                remoteId: (row.remoteId != null && row.remoteId!.isNotEmpty)
                    ? row.remoteId
                    : cur.remoteId,
              ),
            );
          } else if ((cur.remoteId ?? '').isEmpty &&
              row.remoteId != null &&
              row.remoteId!.isNotEmpty) {
            _replace(cur, cur.copyWith(remoteId: row.remoteId, isNew: false));
          }
          final kept = producers.firstWhere(
              (p) =>
                  p.code == cur.code ||
                  ((cur.remoteId ?? '').isNotEmpty &&
                      p.remoteId == cur.remoteId),
              orElse: () => cur);
          if (kept.code != row.code || kept.code != row.clientId) {
            await _adoptOfficialProducer(
              fromCode: row.code,
              fromClientId: row.clientId,
              official: kept,
            );
          }
          continue;
        }
        final name = '${row.firstName} ${row.lastName}'.trim();
        final initials = name.isEmpty
            ? '?'
            : (name.split(RegExp(r'\s+')).length >= 2
                ? '${name[0]}${name.split(RegExp(r'\s+')).last[0]}'
                : name[0]);
        producers.insert(
          0,
          Producer(
            initials: initials.toUpperCase(),
            name: name.isEmpty ? row.code : name,
            village: row.village,
            age: row.age,
            tint: MockData.tints[producers.length % MockData.tints.length],
            code: row.code,
            phone: row.phone.isEmpty ? '—' : row.phone,
            sex: row.sex.isEmpty ? '—' : row.sex,
            org: row.org.isEmpty ? '—' : row.org,
            isNew: row.isNew,
            remoteId: row.remoteId,
            archived: row.archived,
            createdAt: row.updatedAt,
          ),
        );
      }
      if (rows.isNotEmpty) {
        recent.assignAll(producers.where((p) => !p.archived).take(3));
        refreshTodoCount();
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService.hydrateLocalProducers] $e');
    }
  }

  /// Persiste une fiche dans Drift pour survivre au cold start.
  /// [clientId] reste le code local d'origine quand le serveur donne un autre code.
  Future<void> persistLocalProducer(Producer p,
      {required String first,
      required String last,
      String? tenantId,
      String? clientId}) async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final db = Get.find<AppDatabase>();
      var id = (clientId ?? '').trim().isEmpty ? p.code : clientId!.trim();
      final rows = await db.allProducers(tenantId: tenantId ?? _activeTenantId);
      LocalProducer? found;
      for (final row in rows) {
        if (row.clientId == id) {
          found = row;
          break;
        }
      }
      found ??= rows.cast<LocalProducer?>().firstWhere(
            (row) =>
                row!.code == p.code ||
                row.clientId == p.code ||
                ((p.remoteId ?? '').isNotEmpty && row.remoteId == p.remoteId),
            orElse: () => null,
          );
      if (found != null) id = found.clientId;
      await db.upsertProducer(LocalProducersCompanion(
        clientId: drift.Value(id),
        remoteId: drift.Value(p.remoteId),
        code: drift.Value(p.code),
        firstName: drift.Value(first),
        lastName: drift.Value(last),
        village: drift.Value(p.village),
        phone: drift.Value(p.phone),
        sex: drift.Value(p.sex),
        org: drift.Value(p.org),
        age: drift.Value(p.age),
        isNew: drift.Value(p.isNew),
        archived: drift.Value(p.archived),
        updatedAt: drift.Value(DateTime.now()),
        tenantId: drift.Value(tenantId ?? _activeTenantId ?? ''),
      ));
      if (id != p.code) {
        await db.deleteProducerClientId(p.code);
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService.persistLocalProducer] $e');
    }
  }

  /// Après flush outbox create : rattache `remoteId` / `code` serveur.
  void reconcileProducerCreate({
    required Map<String, dynamic> payload,
    required String remoteId,
    String? code,
  }) {
    final first = (payload['firstName'] ?? payload['first'] ?? '').toString();
    final last = (payload['lastName'] ?? payload['last'] ?? '').toString();
    final phone = (payload['phone'] ?? '').toString();
    final name = '$first $last'.trim();
    final match = producers.firstWhereOrNull((p) {
      if (p.remoteId == remoteId) return true;
      if (code != null && code.isNotEmpty && p.code == code) return true;
      final localCode = payload['clientCode']?.toString();
      if (localCode != null && localCode.isNotEmpty && p.code == localCode) {
        return true;
      }
      final sameName = name.isNotEmpty && p.name == name;
      final samePhone = phone.isNotEmpty &&
          p.phone
              .replaceAll(RegExp(r'\D'), '')
              .endsWith(phone.replaceAll(RegExp(r'\D'), ''));
      return sameName && (phone.isEmpty || samePhone) && p.isNew;
    });
    if (match == null) {
      // Fiche d'une autre coopérative que celle affichée.
      final localCode = payload['clientCode']?.toString();
      if (localCode != null && Get.isRegistered<AppDatabase>()) {
        unawaited(
            Get.find<AppDatabase>().markProducerSent(localCode, remoteId));
      }
      return;
    }
    final sent = match.copyWith(
      remoteId: remoteId,
      code: (code != null && code.isNotEmpty) ? code : match.code,
      isNew: false,
    );
    _aliasProducerLinkGuards(match.code, sent.code);
    _replace(match, sent);
    unawaited(persistLocalProducer(sent,
        first: first, last: last, clientId: match.code));
    // Les parcelles locales en attente pourront résoudre ownerRemoteId au flush.
    if (Get.isRegistered<AppDatabase>()) {
      unawaited(
          Get.find<AppDatabase>().setPlotOwnerRemote(match.code, remoteId));
    }
    pending.removeWhere((x) =>
        x.label.endsWith('· ${match.name}') &&
        x.label.startsWith('Nouvelle fiche'));
    refreshTodoCount();
  }

  /// Annuaire de l'API ; en cas d'échec (hors ligne…), on garde ce qui est déjà affiché.
  /// Renvoie null si tout va bien, sinon l'erreur.
  Future<ApiException?> refreshProducers() async {
    // Seed local / jeton `local:` : ne pas frapper l’API (évite 401 → Reconnexion).
    if (isDemoSeed) {
      debugPrint('[SESSION] refreshProducers skip (seed)');
      return null;
    }
    if (Get.isRegistered<ApiClient>() &&
        (Get.find<ApiClient>().isLocalSession ||
            Get.find<ApiClient>().protectSeedSession)) {
      return null;
    }
    final offline = Get.isRegistered<NetworkService>() &&
        !Get.find<NetworkService>().online.value;
    if (offline) {
      debugPrint('[SESSION] refreshProducers skip (offline) — cache');
      refreshOfflineExpired();
      final cached = await Get.find<ProducerRepository>().cached();
      // Ne vide pas un annuaire déjà affiché si le cache rate la clé.
      if (cached.isNotEmpty || producers.isEmpty) {
        applyServerProducers(cached);
      }
      await hydrateLocalProducers();
      await bumpProducerSeqFromStore();
      await hydrateLocalPlots();
      await hydrateLocalCropPlans();
      await hydrateCommerce();
      return null;
    }
    // La coopérative doit être connue avant de lire, sinon les sources se mélangent.
    if (appRole.value == AppRole.technician &&
        Get.isRegistered<TenantService>()) {
      await Get.find<TenantService>().ensure(preferred: profile.value?.scoopId);
    }
    final tenant = _activeTenantId;
    try {
      final server = await Get.find<ApiClient>()
          .inTenant(tenant, () => Get.find<ProducerRepository>().fetch());
      // Changement de coopérative pendant la lecture : réponse ignorée.
      if (tenant != _activeTenantId) return null;
      applyServerProducers(server);
      await hydrateLocalProducers();
      await bumpProducerSeqFromStore();
      await hydrateLocalPlots();
      await hydrateLocalCropPlans();
      await hydrateCommerce();
      await markOnlineSuccess();
      return null;
    } on ApiException catch (e) {
      debugPrint("[ERROR][SessionService.refreshProducers] $e");
      // Hors ligne / erreur : on réhydrate le cache + Drift, sans clear.
      final cached = await Get.find<ProducerRepository>().cached();
      if (cached.isNotEmpty || producers.isEmpty) {
        applyServerProducers(cached);
      }
      await hydrateLocalProducers();
      await bumpProducerSeqFromStore();
      await hydrateLocalPlots();
      await hydrateLocalCropPlans();
      await hydrateCommerce();
      return e;
    }
  }

  /// Remplace l'annuaire par celui de l'API / cache ; les fiches locales non sync
  /// restent en tête. Liste serveur vide → on ne réinjecte pas MockData.
  void applyServerProducers(List<Producer> server) {
    usingDemoCatalog.value = false;
    unawaited(_prefs.remove(_kDemoSeed));
    final remoteIds = {
      for (final p in server)
        if ((p.remoteId ?? '').isNotEmpty) p.remoteId!,
    };
    final before = [...producers];
    final local = producers.where((p) {
      final id = p.remoteId ?? '';
      if (id.isNotEmpty && remoteIds.contains(id)) return false;
      if (server.any((s) =>
          s.code == p.code ||
          ((s.remoteId ?? '').isNotEmpty && s.remoteId == id) ||
          _linkedByDossier(p, s))) {
        return false;
      }
      final identityHits =
          server.where((s) => _sameProducerIdentity(p, s)).length;
      if (identityHits == 1) return false;
      if ((p.isNew || (p.remoteId ?? '').isNotEmpty) &&
          server.where((s) => _canLinkAfterCoopFix(p, s)).length == 1) {
        return false;
      }
      // Fiche déjà envoyée (dossier) : la garder tant que l'annuaire
      // officiel ne l'a pas encore reconnue.
      return p.isNew || id.isNotEmpty;
    }).toList();
    if (server.isEmpty) {
      if (local.isEmpty) {
        // Cache vide : ne pas effacer un annuaire déjà en mémoire (échec clé).
        if (producers.isNotEmpty) {
          refreshTodoCount();
          return;
        }
        producers.clear();
        recent.clear();
        refreshTodoCount();
        return;
      }
      producers.assignAll(local);
      recent.assignAll(local.take(3));
      refreshTodoCount();
      return;
    }
    final previous = {for (final p in before) p.code: p};
    producers.assignAll([
      ...local,
      for (final p in server)
        _keepLocalProducer(
            previous[p.code] ??
                before.cast<Producer?>().firstWhere(
                      (x) =>
                          x != null &&
                          x.code != p.code &&
                          _uniqueOfficialLink(x, server) == p,
                      orElse: () => null,
                    ),
            p),
    ]);
    for (final old in before) {
      Producer? official;
      for (final s in producers) {
        if (s.code == old.code) continue;
        if (_uniqueOfficialLink(old, producers) == s) {
          official = s;
          break;
        }
      }
      if (official != null) {
        _movePlotsMemory(old.code, official.code);
        unawaited(_adoptOfficialProducer(
          fromCode: old.code,
          fromClientId: old.code,
          official: official,
        ));
      }
    }
    recent.assignAll(producers.where((p) => !p.archived).take(3));
    refreshTodoCount();
  }

  bool _phoneMasked(String phone) =>
      phone.contains('•') || phone.contains('*') || phone.contains('·');

  bool _fieldKnown(String value) {
    final s = value.trim();
    return s.isNotEmpty && s != '—';
  }

  /// Relie seulement si le serveur indique le dossier d'origine de la fiche.
  bool _linkedByDossier(Producer local, Producer official) {
    final localIds = {
      if ((local.remoteId ?? '').trim().isNotEmpty) local.remoteId!.trim(),
      if ((local.dossierId ?? '').trim().isNotEmpty) local.dossierId!.trim(),
    };
    if (localIds.isEmpty) return false;
    final officialDossier = (official.dossierId ?? '').trim();
    if (officialDossier.isNotEmpty && localIds.contains(officialDossier)) {
      return true;
    }
    return false;
  }

  /// Fiche officielle unique : id, dossier indiqué, sinon identité stricte.
  Producer? _uniqueOfficialLink(Producer local, Iterable<Producer> server) {
    Producer? byId;
    for (final s in server) {
      if (s.code == local.code) return s;
      final id = (local.remoteId ?? '').trim();
      if (id.isNotEmpty &&
          ((s.remoteId ?? '').trim() == id ||
              (s.dossierId ?? '').trim() == id)) {
        if (byId != null && byId.code != s.code) return null;
        byId = s;
      }
    }
    if (byId != null) return byId;
    final dossierHits = [
      for (final s in server)
        if (_linkedByDossier(local, s)) s
    ];
    if (dossierHits.length == 1) return dossierHits.single;
    if (dossierHits.length > 1) return null;
    final hits = [
      for (final s in server)
        if (_sameProducerIdentity(local, s)) s
    ];
    if (hits.length == 1) return hits.single;
    if (local.isNew || (local.remoteId ?? '').isNotEmpty) {
      final relaxed = [
        for (final s in server)
          if (_canLinkAfterCoopFix(local, s)) s
      ];
      if (relaxed.length == 1) return relaxed.single;
    }
    return null;
  }

  /// Après validation, la coopérative peut corriger village, sexe ou âge.
  /// Le nom et le téléphone restent la preuve d'identité, jamais le nom seul.
  bool _sameProducerAfterCoopFix(Producer a, Producer b) {
    final sameName =
        a.name.trim().toLowerCase() == b.name.trim().toLowerCase() &&
            a.name.trim().isNotEmpty;
    if (!sameName) return false;
    return _phonesCompatible(a.phone, b.phone);
  }

  /// Relie une fiche locale à un membre officiel seulement si ce membre
  /// n'existait pas déjà avant la création, et si l'utilisateur n'a pas
  /// dit que c'était une autre personne.
  bool _canLinkAfterCoopFix(Producer local, Producer official) {
    if (!_sameProducerAfterCoopFix(local, official)) return false;
    if (_declaredDistinct(local, official)) return false;
    if (_wasKnownMemberAtCreate(local, official)) return false;
    if (_alreadySeparateLocalMember(local, official)) return false;
    return true;
  }

  Set<String> _producerKeys(Producer p) => {
        if (p.code.trim().isNotEmpty) p.code.trim(),
        if ((p.remoteId ?? '').trim().isNotEmpty) p.remoteId!.trim(),
        if ((p.dossierId ?? '').trim().isNotEmpty) p.dossierId!.trim(),
      };

  bool _keysOverlap(Set<String> a, Set<String> b) => a.any(b.contains);

  Set<String> _guardKeysFor(Producer p) {
    final keys = _producerKeys(p);
    final out = <String>{};
    for (final e in _knownMembersAtCreate.entries) {
      if (keys.contains(e.key)) out.addAll(e.value);
    }
    return out;
  }

  bool _wasKnownMemberAtCreate(Producer local, Producer official) {
    final localKnown = _guardKeysFor(local);
    if (localKnown.isNotEmpty &&
        _keysOverlap(localKnown, _producerKeys(official))) {
      return true;
    }
    final officialKnown = _guardKeysFor(official);
    if (officialKnown.isNotEmpty &&
        _keysOverlap(officialKnown, _producerKeys(local))) {
      return true;
    }
    return false;
  }

  bool _declaredDistinct(Producer a, Producer b) {
    final aKeys = _producerKeys(a);
    final bKeys = _producerKeys(b);
    for (final key in aKeys) {
      final marked = _distinctFrom[key];
      if (marked != null && _keysOverlap(marked, bKeys)) return true;
    }
    for (final key in bKeys) {
      final marked = _distinctFrom[key];
      if (marked != null && _keysOverlap(marked, aKeys)) return true;
    }
    return false;
  }

  /// Un membre déjà affiché sous un autre code ne peut pas absorber une fiche.
  bool _alreadySeparateLocalMember(Producer local, Producer official) {
    final officialKeys = _producerKeys(official);
    return producers.any((p) {
      if (p.code == local.code) return false;
      if ((local.remoteId ?? '').isNotEmpty && p.remoteId == local.remoteId) {
        return false;
      }
      return _keysOverlap(_producerKeys(p), officialKeys);
    });
  }

  void _loadProducerLinkGuards() {
    _knownMembersAtCreate
      ..clear()
      ..addAll(_decodeGuardMap(_prefs.getString(_kKnownMembers)));
    _distinctFrom
      ..clear()
      ..addAll(_decodeGuardMap(_prefs.getString(_kDistinctFrom)));
  }

  Map<String, Set<String>> _decodeGuardMap(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return {};
      return {
        for (final e in m.entries)
          '${e.key}': {
            for (final x in (e.value is List ? e.value as List : const []))
              if ('$x'.trim().isNotEmpty) '$x'.trim(),
          },
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveProducerLinkGuards() async {
    await _prefs.setString(
      _kKnownMembers,
      jsonEncode({
        for (final e in _knownMembersAtCreate.entries) e.key: e.value.toList(),
      }),
    );
    await _prefs.setString(
      _kDistinctFrom,
      jsonEncode({
        for (final e in _distinctFrom.entries) e.key: e.value.toList(),
      }),
    );
  }

  /// Photo des membres déjà présents, comme la liste d'avant pour les ventes.
  void rememberKnownMembersAtCreate(String clientCode) {
    final code = clientCode.trim();
    if (code.isEmpty) return;
    final known = <String>{
      for (final p in producers)
        if (p.code != code) ..._producerKeys(p),
    };
    _knownMembersAtCreate[code] = known;
    unawaited(_saveProducerLinkGuards());
  }

  void rememberDistinctProducers(Producer created, Producer other) {
    final a = _producerKeys(created);
    final b = _producerKeys(other);
    for (final key in a) {
      _distinctFrom.putIfAbsent(key, () => <String>{}).addAll(b);
    }
    for (final key in b) {
      _distinctFrom.putIfAbsent(key, () => <String>{}).addAll(a);
    }
    unawaited(_saveProducerLinkGuards());
  }

  void _aliasProducerLinkGuards(String from, String to) {
    if (from.isEmpty || to.isEmpty || from == to) return;
    final known = _knownMembersAtCreate[from];
    if (known != null) _knownMembersAtCreate[to] = {...known};
    final distinct = _distinctFrom[from];
    if (distinct != null) {
      _distinctFrom[to] = {...distinct};
      for (final other in distinct) {
        _distinctFrom.putIfAbsent(other, () => <String>{}).add(to);
      }
    }
    unawaited(_saveProducerLinkGuards());
  }

  /// Retrouve une fiche même si le code local est devenu celui du dossier.
  Producer? producerForAnyCode(String? code, {String? remoteId}) {
    final needle = (code ?? '').trim();
    final rid = (remoteId ?? '').trim();
    return producers.firstWhereOrNull((p) =>
        (needle.isNotEmpty &&
            (p.code == needle ||
                p.remoteId == needle ||
                p.dossierId == needle)) ||
        (rid.isNotEmpty && (p.remoteId == rid || p.dossierId == rid)));
  }

  Future<Producer?> producerForPhotoIssue({
    String? clientCode,
    String? mutationId,
  }) async {
    final direct = producerForAnyCode(clientCode);
    if (direct != null) return direct;
    if (!Get.isRegistered<OutboxService>()) return null;
    final entry = await Get.find<OutboxService>().pendingProducerCreateFor(
      clientCode: clientCode,
      mutationId: mutationId,
    );
    if (entry == null) return producerForAnyCode(clientCode);
    final payload = _payloadOf(entry);
    final dossierId = '${payload['dossierId'] ?? ''}'.trim();
    final fromPayload = producerForAnyCode(
      '${payload['clientCode'] ?? clientCode ?? ''}',
      remoteId: dossierId,
    );
    if (fromPayload != null) return fromPayload;
    if (!Get.isRegistered<AppDatabase>()) return null;
    final code = '${payload['clientCode'] ?? clientCode ?? ''}'.trim();
    for (final row in await Get.find<AppDatabase>()
        .allProducers(tenantId: _activeTenantId)) {
      if (row.clientId == code ||
          row.code == code ||
          (dossierId.isNotEmpty && row.remoteId == dossierId)) {
        return producerForAnyCode(row.code, remoteId: row.remoteId) ??
            producerForAnyCode(row.clientId, remoteId: row.remoteId);
      }
    }
    return null;
  }

  bool _sameProducerLink(Producer a, Producer b) =>
      _uniqueOfficialLink(a, [b]) != null ||
      _uniqueOfficialLink(b, [a]) != null;

  /// Téléphone complet, ou masqué (`77 •• •• 33`) : préfixe et suffixe visibles.
  /// Un téléphone vide n'est jamais une preuve d'identité.
  bool _phonesCompatible(String a, String b) {
    if (!_fieldKnown(a) || !_fieldKnown(b)) {
      return false;
    }
    final phoneA = a.replaceAll(RegExp(r'\D'), '');
    final phoneB = b.replaceAll(RegExp(r'\D'), '');
    if (phoneA.isEmpty || phoneB.isEmpty) return false;
    if (phoneA.length >= 8 &&
        phoneB.length >= 8 &&
        (phoneA.endsWith(phoneB) || phoneB.endsWith(phoneA))) {
      return true;
    }
    if (!_phoneMasked(a) && !_phoneMasked(b)) return false;
    final masked = _phoneMasked(a) ? a : b;
    final fullDigits = _phoneMasked(a) ? phoneB : phoneA;
    final vis = masked.replaceAll(RegExp(r'\D'), '');
    if (vis.length < 2 || fullDigits.length < 8) return false;
    final local = fullDigits.length >= 9
        ? fullDigits.substring(fullDigits.length - 9)
        : fullDigits;
    if (vis.length >= 4) {
      return local.startsWith(vis.substring(0, 2)) &&
          local.endsWith(vis.substring(vis.length - 2));
    }
    return local.endsWith(vis);
  }

  bool _sameProducerIdentity(Producer a, Producer b) {
    final sameName =
        a.name.trim().toLowerCase() == b.name.trim().toLowerCase() &&
            a.name.trim().isNotEmpty;
    if (!sameName) return false;
    if (!_fieldKnown(a.village) ||
        !_fieldKnown(b.village) ||
        a.village.trim().toLowerCase() != b.village.trim().toLowerCase()) {
      return false;
    }
    if (_fieldKnown(a.sex) &&
        _fieldKnown(b.sex) &&
        a.sex.trim().toLowerCase() != b.sex.trim().toLowerCase()) {
      return false;
    }
    if (!_fieldKnown(a.sex) || !_fieldKnown(b.sex)) return false;
    if (a.age <= 0 || b.age <= 0 || a.age != b.age) return false;
    return _phonesCompatible(a.phone, b.phone);
  }

  void _movePlotsMemory(String from, String to) {
    if (from == to) return;
    final moved = plots.remove(from);
    if (moved == null || moved.isEmpty) return;
    final existing = plots[to] ?? const <Plot>[];
    plots[to] = [
      ...moved,
      for (final p in existing)
        if (!moved.any((m) => samePlot(m, p))) p
    ];
    plots.refresh();
  }

  /// La fiche locale (souvent `DO-…`) devient la fiche officielle, parcelles comprises.
  Future<void> _adoptOfficialProducer({
    required String fromCode,
    required String fromClientId,
    required Producer official,
  }) async {
    _movePlotsMemory(fromCode, official.code);
    if (fromClientId != fromCode) {
      _movePlotsMemory(fromClientId, official.code);
    }
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final db = Get.find<AppDatabase>();
      await db.reassignPlotOwner(
        fromOwner: fromCode,
        toOwner: official.code,
        ownerRemoteId: official.remoteId,
      );
      if (fromClientId != fromCode) {
        await db.reassignPlotOwner(
          fromOwner: fromClientId,
          toOwner: official.code,
          ownerRemoteId: official.remoteId,
        );
      }
      final parts = official.name.trim().split(RegExp(r'\s+'));
      final first = parts.isEmpty ? official.name : parts.first;
      final last = parts.length > 1 ? parts.sublist(1).join(' ') : '';
      await persistLocalProducer(official,
          first: first, last: last, clientId: fromClientId);
      if (fromCode != official.code && fromCode != fromClientId) {
        await db.deleteProducerRow(fromCode);
      }
      await _retargetOwnerOutbox(fromCode: fromCode, official: official);
      if (fromClientId != fromCode) {
        await _retargetOwnerOutbox(fromCode: fromClientId, official: official);
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService.adoptOfficialProducer] $e');
    }
  }

  Future<void> _retargetOwnerOutbox({
    required String fromCode,
    required Producer official,
  }) async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final db = Get.find<AppDatabase>();
      for (final e in await db.unfinishedOutbox()) {
        if (e.entity != 'plot' && e.entity != 'crops') continue;
        final payload = _payloadOf(e);
        if ('${payload['ownerClientId'] ?? ''}' != fromCode) continue;
        payload['ownerClientId'] = official.code;
        final remote = official.remoteId ?? '';
        if (remote.isNotEmpty) {
          payload['ownerRemoteId'] = remote;
          final path = '${payload['path'] ?? ''}';
          if (path.contains('/producers/')) {
            payload['path'] = path.replaceFirst(
                RegExp(r'/producers/[^/]+'), '/producers/$remote');
          }
        }
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>()
              .updatePayload(e.clientMutationId, payload);
        }
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService.retargetOwnerOutbox] $e');
    }
  }

  /// L'édition locale est réappliquée ensuite par [hydrateLocalProducers]
  /// seulement si l'outbox de cette fiche est encore ouverte.
  Producer _keepLocalProducer(Producer? local, Producer server) {
    if (local == null) return server;
    if (local.isNew) {
      // La fiche officielle (éventuellement corrigée à la validation) l'emporte.
      return server.copyWith(
        archived: local.archived,
        isNew: false,
        remoteId: (server.remoteId ?? '').isNotEmpty
            ? server.remoteId
            : local.remoteId,
      );
    }
    return server.copyWith(
      archived: local.archived,
      remoteId:
          (server.remoteId ?? '').isNotEmpty ? server.remoteId : local.remoteId,
    );
  }

  Future<Set<String>> _pendingProducerCodes() async {
    if (!Get.isRegistered<AppDatabase>()) return {};
    try {
      final rows = await Get.find<AppDatabase>().unfinishedOutbox();
      final codes = <String>{};
      for (final e in rows) {
        if (e.entity != 'producer') continue;
        codes.add(e.clientMutationId);
        try {
          final m = jsonDecode(e.payloadJson);
          if (m is Map && m['clientCode'] != null) {
            codes.add('${m['clientCode']}');
          }
        } catch (_) {
          // Payload illisible : on ignore cette ligne, sans bloquer la file.
        }
      }
      return codes;
    } catch (_) {
      return {};
    }
  }

  bool checkPin(String value) {
    _expireLockIfNeeded();
    if (pinMissing.value || pin.value.isEmpty) return false;
    if (lockRemainingSeconds > 0) return false;
    if (value == pin.value) {
      unawaited(clearPinLock());
      return true;
    }
    failedAttempts.value++;
    unawaited(_prefs.setInt(_kFailedAttempts, failedAttempts.value));
    if (failedAttempts.value >= maxAttempts) {
      lockedUntilMs.value =
          DateTime.now().add(const Duration(minutes: 3)).millisecondsSinceEpoch;
      unawaited(_prefs.setInt(_kLockedUntil, lockedUntilMs.value));
    }
    return false;
  }

  /// Vérifie le PIN sans compter d’échec (changement de PIN depuis le profil).
  bool matchesPin(String value) =>
      !pinMissing.value && pin.value.isNotEmpty && value == pin.value;

  bool get locked =>
      lockRemainingSeconds > 0 || failedAttempts.value >= maxAttempts;

  void visit(Producer p) {
    recent.removeWhere((x) => x.code == p.code);
    recent.insert(0, p);
    if (recent.length > 3) recent.removeRange(3, recent.length);
  }

  /// [queueRemote] : false si l’écran a déjà géré API ou outbox (évite un double envoi).
  Producer addProducer({
    required String first,
    required String last,
    required String village,
    required String org,
    required String sex,
    int? age,
    String? phone,
    bool cniPhotos = false,
    String? code,
    String? remoteId,
    bool synced = false,
    bool queueRemote = true,
  }) {
    final p = Producer(
      initials: '${first[0]}${last[0]}'.toUpperCase(),
      name: '$first $last',
      village: village,
      age: age ?? 0,
      tint: MockData.tints[producers.length % MockData.tints.length],
      code: code ?? nextProducerCode(),
      phone: phone == null || phone.isEmpty ? '—' : '+221 $phone',
      sex: sex,
      org: org,
      isNew: !synced,
      createdAt: DateTime.now(),
      remoteId: remoteId,
    );
    rememberKnownMembersAtCreate(p.code);
    producers.insert(0, p);
    visit(p);
    createdToday.value++;
    unawaited(persistLocalProducer(p, first: first, last: last));
    // Déjà créée sur le serveur / outbox par l'écran : rien à renvoyer.
    if (!synced) {
      pending.add(PendingItem(
          Symbols.person_add_rounded, 'Nouvelle fiche · ${p.name}'));
      if (queueRemote) unawaited(_pushCreate(p, first, last));
    }
    if (cniPhotos && !synced) {
      pending.add(
          PendingItem(Symbols.badge_rounded, 'CNI recto + verso · ${p.name}'));
    }
    refreshTodoCount();
    return p;
  }

  /// Fiches visibles dans les listes (hors archivées).
  List<Producer> get activeProducers =>
      producers.where((p) => !p.archived).toList();
  List<Producer> get archivedProducers =>
      producers.where((p) => p.archived).toList();

  void _replace(Producer old, Producer updated) {
    final i = producers.indexWhere((x) => x.code == old.code);
    if (i >= 0) producers[i] = updated;
    final r = recent.indexWhere((x) => x.code == old.code);
    if (r >= 0) recent[r] = updated;
  }

  void _queue(IconData icon, String label) {
    if (!pending.any((x) => x.label == label)) {
      pending.add(PendingItem(icon, label));
    }
  }

  /// Modifie la fiche (le code et la date d'enregistrement restent inchangés).
  Producer updateProducer(
    Producer old, {
    required String first,
    required String last,
    required String village,
    required String org,
    required String sex,
    int? age,
    String? phone,
    List<String>? missing,
    bool push = true,
  }) {
    final updated = old.copyWith(
      missing: missing,
      initials: '${first[0]}${last.isEmpty ? '' : last[0]}'.toUpperCase(),
      name: last.isEmpty ? first : '$first $last',
      village: village,
      org: org,
      sex: sex,
      age: age ?? 0,
      phone: phone == null || phone.isEmpty
          ? '—'
          : isMaskedPhone(phone)
              ? (old.phone.isEmpty || old.phone == '—' ? phone : old.phone)
              : '+221 $phone',
    );
    _replace(old, updated);
    unawaited(_persistProducerRow(updated));
    if (push) {
      _queue(Symbols.edit_rounded, 'Modification · ${updated.name}');
      final parts = old.name.trim().split(RegExp(r'\s+'));
      unawaited(_pushUpdate(
        updated,
        buildProducerEditPatch(
          original: {
            'firstName': parts.isEmpty ? old.name : parts.first,
            'lastName': parts.length > 1 ? parts.sublist(1).join(' ') : '',
            'village': old.village,
            'phone': old.phone,
            'sex': old.sex,
            'age': old.age > 0 ? old.age : null,
          },
          typed: {
            'firstName': first,
            'lastName': last,
            'village': village,
            'phone': phone,
            'sex': sex,
            'age': age,
          },
        ),
      ));
    }
    return updated;
  }

  Future<void> _persistProducerRow(Producer p) {
    final parts = p.name.trim().split(RegExp(r'\s+'));
    final first = parts.isEmpty ? p.name : parts.first;
    final last = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    return persistLocalProducer(p, first: first, last: last);
  }

  /// Création serveur = `POST /dossiers` (+ submit). Jamais `POST /producers`.
  Future<void> _pushCreate(Producer p, String first, String last) async {
    final payload = <String, dynamic>{
      'firstName': first,
      'lastName': last.isEmpty ? first : last,
      if (ProducerRepository.apiPhone(p.phone == '—' ? null : p.phone) != null)
        'phone': ProducerRepository.apiPhone(p.phone),
      if (p.village.isNotEmpty) 'village': p.village,
      if (p.org.isNotEmpty) 'org': p.org,
      'status': 'recensé',
      'clientCode': p.code,
    };
    final tenant = _activeTenantId;
    if (tenant != null) payload['_tenant'] = tenant;
    try {
      final svc = Get.find<ProducersService>();
      final data = await Get.find<ApiClient>().inTenant(
          tenant,
          () => svc.create(
                firstName: first,
                lastName: last.isEmpty ? first : last,
                village: p.village.isEmpty ? null : p.village,
                phone: p.phone == '—' ? null : p.phone,
                org: p.org.isEmpty ? null : p.org,
              ));
      final dossierId =
          data?['dossierId']?.toString() ?? data?['id']?.toString();
      final sent = p.copyWith(
        remoteId: dossierId,
        isNew: false,
      );
      _replace(p, sent);
      await persistLocalProducer(sent,
          first: first, last: last, tenantId: tenant);
      pending.removeWhere((x) =>
          x.label.endsWith('· ${p.name}') &&
          (x.label.startsWith('Nouvelle fiche')));
    } on ApiException catch (e) {
      debugPrint('[ERROR][SessionService._pushCreate] $e');
      // Réseau / erreur métier : outbox dossier — pas de POST /producers.
      lastSyncError.value = e.userMessage;
      if (e.isRetryable) {
        if (Get.isRegistered<OutboxService>()) {
          unawaited(Get.find<OutboxService>().enqueueProducerCreate(payload));
        }
      }
    }
  }

  /// Envoie la modification (fiche déjà connue de l'API) via `PATCH /producers/{id}`.
  /// [patch] ne contient que les champs réellement modifiés.
  /// `kept` : gardée sur le téléphone ; `refused` : motif du refus du serveur
  /// (la saisie refusée a quitté la file).
  Future<({bool kept, String? refused})> _pushUpdate(
      Producer p, Map<String, dynamic> patch) async {
    var merged = Map<String, dynamic>.from(patch);
    final mutationId = 'producer-update:${p.code}';
    if (Get.isRegistered<AppDatabase>()) {
      try {
        final existing =
            (await Get.find<AppDatabase>().openOutboxFor(mutationId))
                .lastOrNull;
        if (existing != null) {
          final prev = jsonDecode(existing.payloadJson);
          if (prev is Map) {
            merged = mergePatchBodies(
              {
                for (final e in prev.entries)
                  if ('${e.key}' != 'clientCode' &&
                      '${e.key}' != 'remoteId' &&
                      !'${e.key}'.startsWith('_'))
                    '${e.key}': e.value,
              },
              patch,
            );
          }
        }
      } catch (e) {
        debugPrint('[ERROR][SessionService._pushUpdate.merge] $e');
      }
    }
    bool hidden(String k, Object? v) {
      if (k == 'phone') return isMaskedPhone(v);
      if (k == 'cni') return isUnknownCni(v);
      return false;
    }

    merged.removeWhere(hidden);
    // Seulement cette saisie : la file additionne elle-même ce qui attend,
    // et retire cette saisie seule si le serveur la refuse.
    final payload = <String, dynamic>{
      'clientCode': p.code,
      if (p.remoteId != null) 'remoteId': p.remoteId,
      ...Map<String, dynamic>.from(patch)..removeWhere(hidden),
    };
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueOrReplace(
        clientMutationId: mutationId,
        entity: 'producer',
        operation: 'update',
        payload: payload,
      );
    }
    if (merged.isEmpty) return (kept: false, refused: null);
    if (appOffline) {
      lastSyncError.value =
          'Pas de réseau : la modification est gardée sur le téléphone.';
      return (kept: true, refused: null);
    }
    final id = p.remoteId;
    if (id == null) return (kept: true, refused: null);
    Future<void> send(Map<String, dynamic> fields) =>
        Get.find<ProducersService>().update(
          id,
          firstName: fields['firstName'] as String?,
          lastName: fields['lastName'] as String?,
          village: fields['village'] as String?,
          phone: isMaskedPhone(fields['phone'])
              ? null
              : fields['phone'] as String?,
          sex: fields['sex'] as String?,
          age: (fields['age'] as num?)?.toInt(),
          orgId: fields['orgId'] as String?,
          cni: isUnknownCni(fields['cni']) ? null : fields['cni'] as String?,
          birthDate: fields['birthDate'] as String?,
        );
    try {
      // Après un envoi de la file en cours, avec toutes les saisies en attente.
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().sendOpen(mutationId, send);
      } else {
        await send(merged);
      }
      pending.removeWhere((x) => x.label == 'Modification · ${p.name}');
      return (kept: false, refused: null);
    } on ApiException catch (e) {
      debugPrint('[ERROR][SessionService._pushUpdate] $e');
      lastSyncError.value = e.userMessage;
      if (OutboxService.isRefusal(e)) {
        return (kept: false, refused: e.userMessage);
      }
      return (kept: true, refused: null);
    }
  }

  Future<bool> _hasOpenOutbox(String mutationId) async {
    if (!Get.isRegistered<AppDatabase>()) return false;
    try {
      return (await Get.find<AppDatabase>().openOutboxFor(mutationId))
          .isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Saisie refusée par le serveur depuis la file : l'écran reprend la valeur
  /// enregistrée sur le serveur (la saisie refusée reste dans Sync).
  Future<void> restoreAfterRefusal(
      String entity, String operation, Map<String, dynamic> payload) async {
    if (entity == 'producer' && operation == 'update') {
      final code = '${payload['clientCode'] ?? ''}';
      final remoteId = '${payload['remoteId'] ?? ''}';
      final local = producers.firstWhereOrNull((x) => x.code == code);
      if (local == null || remoteId.isEmpty) return;
      if (await _hasOpenOutbox('producer-update:$code')) return;
      final r = await Get.find<ProducersService>().detail(remoteId);
      String s(String k) => '${r[k] ?? ''}'.trim();
      final first = s('firstName');
      final last = s('lastName');
      final sex = s('sex');
      final age = (r['age'] as num?)?.toInt();
      final restored = local.copyWith(
        name: [first, last].where((x) => x.isNotEmpty).join(' ').isEmpty
            ? local.name
            : [first, last].where((x) => x.isNotEmpty).join(' '),
        village: s('village').isEmpty ? local.village : s('village'),
        sex: sex == 'F'
            ? 'Femme'
            : sex == 'H'
                ? 'Homme'
                : local.sex,
        age: age ?? local.age,
      );
      _replace(local, restored);
      await _persistProducerRow(restored);
      return;
    }
    if (entity == 'plot' && operation == 'update') {
      final code = '${payload['ownerClientId'] ?? ''}';
      final owner = producers.firstWhereOrNull((x) => x.code == code);
      if (owner == null) return;
      final plotId = '${payload['plotClientId'] ?? ''}';
      if (await _hasOpenOutbox('plot-update:$plotId')) return;
      final local = (plots[owner.code] ?? const <Plot>[])
          .firstWhereOrNull((pl) => pl.localId == plotId);
      if (local != null) {
        await persistLocalPlot(owner, local, syncStatus: 'synced');
      }
      await loadPlots(owner);
      return;
    }
    if (entity == 'http') {
      final method = '${payload['method'] ?? ''}'.toUpperCase();
      if (method != 'PATCH' || payload['path'] != '/me') return;
      await loadProfile();
      // Une saisie valide encore en attente reste affichée.
      final open = Get.isRegistered<OutboxService>()
          ? await Get.find<OutboxService>().openPayload('profile-patch')
          : null;
      final body = open?['body'];
      final cur = profile.value;
      if (body is! Map || cur == null) return;
      await saveProfile(AuthUser(
        id: cur.id,
        email: cur.email,
        name: body['name'] as String? ?? cur.name,
        role: cur.role,
        scoopId: cur.scoopId,
        scoopName: cur.scoopName,
        permissions: cur.permissions,
        phone: body['phone'] as String? ?? cur.phone,
        sex: body['sex'] as String? ?? cur.sex,
        age: (body['age'] as num?)?.toInt() ?? cur.age,
      ));
    }
  }

  Future<void> _markOutboxSent(String mutationId) async {
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().markSent(mutationId);
      return;
    }
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final rows = await Get.find<AppDatabase>().unfinishedOutbox();
      for (final e in rows) {
        if (e.clientMutationId == mutationId ||
            e.clientMutationId.startsWith('$mutationId-')) {
          await Get.find<AppDatabase>().markOutbox(e.id, status: 'sent');
        }
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService._markOutboxSent] $e');
    }
  }

  /// Édition complète depuis le formulaire (CNI, naissance, GIE).
  Future<Producer> saveProducerEdit(
    Producer old, {
    required String first,
    required String last,
    required String village,
    required String org,
    required String sex,
    int? age,
    String? phone,
    List<String>? missing,
    String? orgId,
    String? cni,
    String? birthDate,
    Map<String, dynamic>? original,
  }) async =>
      (await saveProducerEditOutcome(
        old,
        first: first,
        last: last,
        village: village,
        org: org,
        sex: sex,
        age: age,
        phone: phone,
        missing: missing,
        orgId: orgId,
        cni: cni,
        birthDate: birthDate,
        original: original,
      ))
          .producer;

  /// Comme [saveProducerEdit] ; `kept` : gardée sur le téléphone ;
  /// `refused` : motif du serveur, la fiche reprend son état d'avant.
  Future<({Producer producer, bool kept, String? refused})>
      saveProducerEditOutcome(
    Producer old, {
    required String first,
    required String last,
    required String village,
    required String org,
    required String sex,
    int? age,
    String? phone,
    List<String>? missing,
    String? orgId,
    String? cni,
    String? birthDate,
    Map<String, dynamic>? original,
  }) async {
    // GIE inconnu du formulaire (hors ligne) : garder celui de la fiche.
    final keepOrg = org.trim().isEmpty && (orgId ?? '').isEmpty;
    final updated = updateProducer(
      old,
      first: first,
      last: last,
      village: village,
      org: keepOrg ? old.org : org,
      sex: sex,
      age: age,
      phone: phone,
      missing: missing,
      push: false,
    );
    _queue(Symbols.edit_rounded, 'Modification · ${updated.name}');
    await _persistProducerRow(updated);
    final parts = old.name.trim().split(RegExp(r'\s+'));
    final orig = original ??
        <String, dynamic>{
          'firstName': parts.isEmpty ? old.name : parts.first,
          'lastName': parts.length > 1 ? parts.sublist(1).join(' ') : '',
          'village': old.village,
          'phone': old.phone,
          'sex': old.sex,
          'age': old.age > 0 ? old.age : null,
          'orgId': orgId,
        };
    final patch = buildProducerEditPatch(
      original: orig,
      typed: {
        'firstName': first,
        'lastName': last,
        'village': village,
        'orgId': orgId ?? orig['orgId'],
        'sex': sex,
        'age': age,
        'phone': phone,
        'cni': cni,
        'birthDate': birthDate,
      },
    );
    final outcome = await _pushUpdate(updated, patch);
    if (outcome.refused != null) {
      _replace(updated, old);
      await _persistProducerRow(old);
      pending.removeWhere((x) => x.label == 'Modification · ${updated.name}');
      return (producer: old, kept: false, refused: outcome.refused);
    }
    return (producer: updated, kept: outcome.kept, refused: null);
  }

  /// Dernière erreur d'envoi à l'API (null si tout est parti).
  final lastSyncError = RxnString();

  /// Archive la fiche : elle quitte les listes, mais ses parcelles et cultures sont conservées.
  Future<Producer> archiveProducer(Producer p) async {
    final updated = p.copyWith(archived: true);
    _replace(p, updated);
    recent.removeWhere((x) => x.code == p.code);
    await _persistProducerRow(updated);
    _queue(Symbols.inventory_2_rounded, 'Archivage · ${p.name}');
    return updated;
  }

  /// Supprime la fiche avec ses parcelles et cultures (local, sans API).
  Future<void> deleteProducer(Producer p) async {
    for (final pl in plots[p.code] ?? const <Plot>[]) {
      cropPlans.remove(pl.code);
      if (Get.isRegistered<AppDatabase>()) {
        unawaited(Get.find<AppDatabase>().deleteCropPlans(pl.code,
            tenantId: _activeTenantId, accountId: ''));
        unawaited(
            Get.find<AppDatabase>().deletePlot(pl.localId, accountId: ''));
      }
    }
    plots.remove(p.code);
    producers.removeWhere((x) => x.code == p.code);
    recent.removeWhere((x) => x.code == p.code);
    if (Get.isRegistered<AppDatabase>()) {
      unawaited(Get.find<AppDatabase>().deleteProducerRow(p.code));
      unawaited(Get.find<AppDatabase>().cancelPendingContaining(p.code));
    }
    pending.removeWhere((x) => x.label.endsWith('· ${p.name}'));
    refreshTodoCount();
  }

  /// Modifie le nom ou la surface d'une parcelle (local, sans API).
  Future<void> updatePlot(Producer owner, Plot plot,
      {required String name, required double areaHa}) async {
    final list = plots[owner.code] ?? const <Plot>[];
    plots[owner.code] = [
      for (final pl in list)
        samePlot(pl, plot) ? pl.copyWith(label: name, areaHa: areaHa) : pl
    ];
    final updated =
        plots[owner.code]?.firstWhereOrNull((pl) => samePlot(pl, plot));
    if (updated != null) {
      await persistLocalPlot(owner, updated,
          syncStatus: updated.remoteId == null ? 'pending' : 'pending');
    }
    final own = buildPlotEditPatch(
      name0: plot.title,
      area0: plot.areaHa,
      name: name,
      areaHa: areaHa,
    );
    var body = own;
    final mutationId = 'plot-update:${plot.localId}';
    if (Get.isRegistered<AppDatabase>()) {
      try {
        final existing =
            (await Get.find<AppDatabase>().openOutboxFor(mutationId))
                .lastOrNull;
        if (existing != null) {
          final prev = jsonDecode(existing.payloadJson);
          if (prev is Map && prev['body'] is Map) {
            body = mergePatchBodies(
              Map<String, dynamic>.from(prev['body'] as Map),
              body,
            );
          }
        }
      } catch (e) {
        debugPrint('[ERROR][SessionService.updatePlot.merge] $e');
      }
    }
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueOrReplace(
        clientMutationId: mutationId,
        entity: 'plot',
        operation: 'update',
        payload: {
          'ownerClientId': owner.code,
          if (owner.remoteId != null) 'ownerRemoteId': owner.remoteId,
          'plotClientId': plot.localId,
          if (plot.remoteId != null) 'plotRemoteId': plot.remoteId,
          'body': own,
        },
      );
    }
    if (body.isEmpty) return;
    if (await producerMutationHeld(mutationId)) {
      lastSyncError.value = 'offline.awaitAccount'.tr;
      return;
    }
    if (owner.remoteId != null && plot.remoteId != null && !appOffline) {
      final path = '/producers/${owner.remoteId}/plots/${plot.remoteId}';
      try {
        // Après un envoi de la file en cours, avec toutes les saisies en attente.
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().sendOpen(mutationId, (open) async {
            final all = open['body'] is Map
                ? Map<String, dynamic>.from(open['body'] as Map)
                : body;
            if (all.isNotEmpty) {
              await Get.find<ApiClient>().patch(path, body: all);
            }
          });
        } else {
          await Get.find<ApiClient>().patch(path, body: body);
        }
        await persistLocalPlot(owner, updated ?? plot, syncStatus: 'synced');
      } on ApiException catch (e) {
        lastSyncError.value = e.userMessage;
        if (OutboxService.isRefusal(e)) {
          // Refusée : la parcelle reprend son état d'avant cette saisie.
          plots[owner.code] = [
            for (final pl in plots[owner.code] ?? const <Plot>[])
              samePlot(pl, plot) ? plot : pl
          ];
          await persistLocalPlot(owner, plot,
              syncStatus:
                  await _hasOpenOutbox(mutationId) ? 'pending' : 'synced');
        }
        if (!e.isRetryable) rethrow;
      }
    } else {
      lastSyncError.value = appOffline
          ? 'Pas de réseau : la parcelle est gardée sur le téléphone.'
          : 'Parcelle pas encore synchronisée : modification gardée.';
    }
  }

  /// Supprime une parcelle et ses cultures.
  Future<void> deletePlot(Producer owner, Plot plot) async {
    plots[owner.code] = [
      for (final pl in plots[owner.code] ?? const <Plot>[])
        if (!samePlot(pl, plot)) pl
    ];
    cropPlans.remove(plot.code);
    var plotRemoteId = plot.remoteId;
    // Création peut-être reçue (réponse perdue) : la suppression attend l'id.
    var awaitingId = false;
    var keep = const <String>{};
    if (plotRemoteId == null && Get.isRegistered<OutboxService>()) {
      final settled = await Get.find<OutboxService>()
          .settlePlotCreateForDelete(plot.localId);
      plotRemoteId = settled.remoteId;
      awaitingId = plotRemoteId == null && settled.waiting;
      keep = settled.keep;
    }
    if (Get.isRegistered<AppDatabase>()) {
      final db = Get.find<AppDatabase>();
      var account = owner.code == 'MOI' ? producerAccountId : '';
      if (owner.code == 'MOI' && account.isNotEmpty) {
        final owned = await db.plotByClientId(plot.localId, accountId: account);
        if (owned == null) {
          final legacy = await db.plotByClientId(plot.localId, accountId: '');
          if (legacy != null && legacy.ownerClientId == 'MOI') account = '';
        }
      }
      await db.deleteCropPlans(plot.code,
          tenantId: _activeTenantId, accountId: account);
      await db.deletePlot(plot.localId, accountId: account);
      // Pas d'id serveur : on retire les envois de la parcelle. Une création
      // tentée sans réponse reste en file, sans renvoi, pour la relecture.
      if (plotRemoteId == null) {
        await Get.find<AppDatabase>()
            .cancelPendingContaining(plot.localId, except: keep);
      }
    }
    if ((owner.remoteId != null && plotRemoteId != null) ||
        (awaitingId && owner.code != 'MOI')) {
      final mutationId = 'plot-delete:${plot.localId}';
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId: mutationId,
          entity: 'plot',
          operation: 'delete',
          payload: {
            if (owner.remoteId != null) 'ownerRemoteId': owner.remoteId,
            'ownerClientId': owner.code,
            if (plotRemoteId != null) 'plotRemoteId': plotRemoteId,
            'plotClientId': plot.localId,
          },
        );
      }
      if (await producerMutationHeld(mutationId)) {
        lastSyncError.value = 'offline.awaitAccount'.tr;
      } else if (!appOffline &&
          owner.remoteId != null &&
          plotRemoteId != null) {
        final path = '/producers/${owner.remoteId}/plots/$plotRemoteId';
        try {
          if (Get.isRegistered<OutboxService>()) {
            await Get.find<OutboxService>().sendOpen(mutationId,
                (_) => Get.find<ApiClient>().request('DELETE', path));
          } else {
            await Get.find<ApiClient>().request('DELETE', path);
          }
        } on ApiException catch (e) {
          lastSyncError.value = e.userMessage;
          if (!e.isRetryable) rethrow;
        }
      } else if (awaitingId && Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().scheduleRetrySoon();
      }
    }
    refreshTodoCount();
  }

  /// Tâches « À faire » (fiche ou parcelle à compléter).
  List<TodoItem> get todos => buildTodos();

  Future<Producer> restoreProducer(Producer p) async {
    final updated = p.copyWith(archived: false);
    _replace(p, updated);
    await _persistProducerRow(updated);
    _queue(Symbols.unarchive_rounded, 'Restauration · ${p.name}');
    return updated;
  }

  List<Plot> plotsOf(Producer p) {
    final base = plots[p.code] ?? const <Plot>[];
    return [for (final pl in base) _withCrops(pl)];
  }

  /// La parcelle affiche les cultures réellement déclarées, toutes saisons confondues.
  Plot _withCrops(Plot pl) {
    final plan = cropPlans[pl.code];
    if (plan == null) return pl;
    final names = <String>{
      for (final s in plan.keys.toList()..sort())
        for (final c in plan[s]!)
          if (c.share > 0) c.name,
    };
    if (names.isEmpty) return pl;
    return Plot(pl.code, pl.area, names.join(', '), pl.status, pl.statusBg,
        pl.statusInk,
        remoteId: pl.remoteId,
        clientId: pl.clientId,
        areaHa: pl.areaHa,
        lat: pl.lat,
        lng: pl.lng,
        label: pl.label,
        origin: pl.origin);
  }

  /// Même parcelle : identifiant local, puis id serveur. Le code seul ne suffit pas.
  bool samePlot(Plot a, Plot b) {
    if (a.localId == b.localId) return true;
    if (a.remoteId != null && a.remoteId == b.remoteId) return true;
    return false;
  }

  /// Copie de travail des cultures d'une parcelle pour une saison.
  List<Crop> cropsOf(String plotCode, int season) => [
        for (final c in cropPlans[plotCode]?[season] ?? const <Crop>[]) c.copy()
      ];

  /// Code local de fiche qui ne recule jamais, même après un redémarrage.
  String nextProducerCode() {
    _bumpProducerSeqFromKnownCodes();
    final code = 'PR-${(_nextProducer++).toString().padLeft(5, '0')}';
    unawaited(_prefs.setInt(_kProducerSeq, _nextProducer));
    return code;
  }

  void _bumpProducerSeqFromKnownCodes() {
    var max = _nextProducer - 1;
    void consider(String code) {
      final m = RegExp(r'^PR-(\d+)$').firstMatch(code.trim());
      if (m == null) return;
      final n = int.tryParse(m[1]!) ?? 0;
      if (n > max) max = n;
    }

    for (final p in producers) {
      consider(p.code);
    }
    if (max + 1 > _nextProducer) _nextProducer = max + 1;
  }

  Future<void> bumpProducerSeqFromStore() async {
    _bumpProducerSeqFromKnownCodes();
    if (!Get.isRegistered<AppDatabase>()) {
      await _prefs.setInt(_kProducerSeq, _nextProducer);
      return;
    }
    try {
      final rows =
          await Get.find<AppDatabase>().allProducers(tenantId: _activeTenantId);
      var max = _nextProducer - 1;
      for (final r in rows) {
        for (final code in [r.code, r.clientId]) {
          final m = RegExp(r'^PR-(\d+)$').firstMatch(code.trim());
          if (m == null) continue;
          final n = int.tryParse(m[1]!) ?? 0;
          if (n > max) max = n;
        }
      }
      if (max + 1 > _nextProducer) _nextProducer = max + 1;
      await _prefs.setInt(_kProducerSeq, _nextProducer);
    } catch (e) {
      debugPrint('[ERROR][SessionService.bumpProducerSeqFromStore] $e');
    }
  }

  /// Code d'affichage qui ne recule jamais (base locale, mémoire, serveur).
  String nextPlotCode() {
    _bumpPlotSeqFromKnownCodes();
    final code = 'PA-${(_nextPlot++).toString().padLeft(4, '0')}';
    unawaited(_prefs.setInt(_kPlotSeq, _nextPlot));
    return code;
  }

  /// Identifiant local stable d'une nouvelle parcelle (indépendant du code).
  String newPlotClientId() => const Uuid().v4();

  void _bumpPlotSeqFromKnownCodes() {
    var max = _nextPlot - 1;
    void consider(String code) {
      final m = RegExp(r'^PA-(\d+)$').firstMatch(code.trim());
      if (m == null) return;
      final n = int.tryParse(m[1]!) ?? 0;
      if (n > max) max = n;
    }

    for (final list in plots.values) {
      for (final p in list) {
        consider(p.code);
      }
    }
    if (max + 1 > _nextPlot) _nextPlot = max + 1;
  }

  Future<void> bumpPlotSeqFromStore() async {
    _bumpPlotSeqFromKnownCodes();
    if (!Get.isRegistered<AppDatabase>()) {
      await _prefs.setInt(_kPlotSeq, _nextPlot);
      return;
    }
    try {
      final rows =
          await Get.find<AppDatabase>().allPlots(tenantId: _activeTenantId);
      var max = _nextPlot - 1;
      for (final r in rows) {
        final m = RegExp(r'^PA-(\d+)$').firstMatch(r.code.trim());
        if (m == null) continue;
        final n = int.tryParse(m[1]!) ?? 0;
        if (n > max) max = n;
      }
      if (max + 1 > _nextPlot) _nextPlot = max + 1;
      await _prefs.setInt(_kPlotSeq, _nextPlot);
    } catch (e) {
      debugPrint('[ERROR][SessionService.bumpPlotSeqFromStore] $e');
    }
  }

  /// Lit les parcelles via `GET /plots?producerId=` (OpenAPI prod) et hydrate
  /// les cultures depuis `PlotDto.crops`. Lève une [ApiException] en cas d'échec.
  /// Merge-safe : les parcelles locales `pending` ne sont jamais écrasées.
  Future<void> loadPlots(Producer p) async {
    final id = p.remoteId;
    if (id == null || appOffline) {
      await _applyLocalPlotsForOwner(p.code);
      return;
    }
    final api = Get.find<ApiClient>();
    Map<String, dynamic> data;
    try {
      data = await api.get('/plots', query: {
        'producerId': id,
        'limit': 100,
        'page': 1,
      }) as Map<String, dynamic>;
    } on ApiException catch (e) {
      debugPrint('[ERROR][SessionService.loadPlots] $e');
      await _applyLocalPlotsForOwner(p.code);
      if (e.isRetryable) return;
      rethrow;
    }
    final items = data['items'] as List? ?? const [];
    final pendingCrops = Get.isRegistered<AppDatabase>()
        ? await Get.find<AppDatabase>()
            .pendingCropPlotCodes(tenantId: _activeTenantId)
        : <String>{};
    // Lire le local AVANT d'écrire le serveur : une update pending ne doit
    // jamais être marquée synced trop tôt.
    final localPending = await _localPendingPlots(p.code);
    final pendingByRemote = {
      for (final pl in localPending)
        if (pl.remoteId != null) pl.remoteId!: pl
    };
    final pendingByLocal = {for (final pl in localPending) pl.localId: pl};
    final server = <Plot>[];
    for (final j in items) {
      final m = j as Map<String, dynamic>;
      final plot = _plotFromApi(m);
      // Fusion par identifiant (remoteId, puis clientId). Le code seul ne suffit pas.
      final local =
          (plot.remoteId != null ? pendingByRemote[plot.remoteId] : null) ??
              pendingByLocal[plot.localId];
      if (local != null) {
        server.add(_withCrops(local));
        continue;
      }
      if (!pendingCrops.contains(plot.code)) {
        _hydrateCropsFromPlot(m, plot.code);
        await persistCropPlans(p, plot.code, syncStatus: 'synced');
      }
      server.add(_withCrops(plot));
      await persistLocalPlot(p, plot, syncStatus: 'synced');
    }
    final serverIds = {
      for (final pl in server)
        if (pl.remoteId != null) pl.remoteId!
    };
    final serverLocalIds = {for (final pl in server) pl.localId};
    final merged = [
      ...server,
      for (final pl in localPending)
        if ((pl.remoteId == null || !serverIds.contains(pl.remoteId)) &&
            !serverLocalIds.contains(pl.localId))
          _withCrops(pl),
    ];
    plots[p.code] = merged;
    refreshTodoCount();
  }

  Future<List<Plot>> _localPendingPlots(String ownerClientId) async {
    if (!Get.isRegistered<AppDatabase>()) return const [];
    try {
      final rows = await Get.find<AppDatabase>().plotsForOwner(ownerClientId,
          tenantId: _activeTenantId,
          accountId: ownerClientId == 'MOI' ? producerAccountId : null,
          includeUnassigned: ownerClientId == 'MOI');
      final pendingIds = await _pendingPlotClientIds();
      return [
        for (final r in rows)
          if (r.syncStatus != 'synced' ||
              r.remoteId == null ||
              pendingIds.contains(r.clientId) ||
              pendingIds.contains(r.code))
            _plotFromLocal(r)
      ];
    } catch (e) {
      debugPrint('[ERROR][SessionService._localPendingPlots] $e');
      return const [];
    }
  }

  Future<Set<String>> _pendingPlotClientIds() async {
    if (!Get.isRegistered<AppDatabase>()) return {};
    try {
      final rows = await Get.find<AppDatabase>().unfinishedOutbox();
      final ids = <String>{};
      for (final e in rows) {
        if (e.entity != 'plot') continue;
        try {
          final m = jsonDecode(e.payloadJson);
          if (m is Map) {
            for (final k in ['plotClientId', 'clientId']) {
              if (m[k] != null) ids.add('${m[k]}');
            }
          }
        } catch (_) {
          // Payload illisible : on ignore cette ligne, sans bloquer la file.
        }
        if (e.clientMutationId.startsWith('plot-update:')) {
          ids.add(e.clientMutationId.substring('plot-update:'.length));
        }
        if (e.clientMutationId.startsWith('plot-validate:')) {
          ids.add(e.clientMutationId.substring('plot-validate:'.length));
        }
      }
      return ids;
    } catch (_) {
      return {};
    }
  }

  Future<void> _applyLocalPlotsForOwner(String ownerClientId) async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final rows = await Get.find<AppDatabase>().plotsForOwner(ownerClientId,
          tenantId: _activeTenantId,
          accountId: ownerClientId == 'MOI' ? producerAccountId : null,
          includeUnassigned: ownerClientId == 'MOI');
      if (rows.isEmpty) return;
      plots[ownerClientId] = [
        for (final r in rows) _withCrops(_plotFromLocal(r))
      ];
      refreshTodoCount();
    } catch (e) {
      debugPrint('[ERROR][SessionService._applyLocalPlotsForOwner] $e');
    }
  }

  /// Réinjecte toutes les parcelles Drift au boot (cold start hors ligne).
  Future<void> hydrateLocalPlots() async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final producerSession = appRole.value == AppRole.producer;
      final rows = producerSession
          ? await Get.find<AppDatabase>().plotsForOwner('MOI',
              tenantId: _activeTenantId,
              accountId: producerAccountId,
              includeUnassigned: true)
          : await Get.find<AppDatabase>()
              .allPlots(tenantId: _activeTenantId, accountId: '');
      if (rows.isEmpty) return;
      final localRemote = {
        for (final r in rows)
          if (r.origin != 'server' &&
              r.remoteId != null &&
              r.remoteId!.isNotEmpty)
            r.remoteId!
      };
      final byOwner = <String, List<Plot>>{};
      for (final r in rows) {
        if (r.origin == 'server' &&
            r.remoteId != null &&
            localRemote.contains(r.remoteId)) {
          continue;
        }
        (byOwner[r.ownerClientId] ??= []).add(_plotFromLocal(r));
      }
      final pendingIds = await _pendingPlotClientIds();
      for (final e in byOwner.entries) {
        final existing = plots[e.key] ?? const <Plot>[];
        final localById = {for (final pl in e.value) pl.localId: pl};
        final localByRemote = {
          for (final pl in e.value)
            if (pl.remoteId != null) pl.remoteId!: pl
        };
        final overlaid = [
          for (final pl in existing)
            () {
              final loc =
                  (pl.remoteId != null ? localByRemote[pl.remoteId] : null) ??
                      localById[pl.localId];
              if (loc != null &&
                  (pendingIds.contains(loc.localId) ||
                      pendingIds.contains(loc.code))) {
                return _withCrops(loc);
              }
              return loc != null && pl.origin == 'server'
                  ? _withCrops(loc)
                  : pl;
            }()
        ];
        final existingIds = {for (final p in overlaid) p.localId};
        final existingRemote = {
          for (final p in overlaid)
            if (p.remoteId != null) p.remoteId!
        };
        final extras = [
          for (final pl in e.value)
            if (!existingIds.contains(pl.localId) &&
                (pl.remoteId == null || !existingRemote.contains(pl.remoteId)))
              _withCrops(pl)
        ];
        plots[e.key] = [...extras, ...overlaid];
      }
      await bumpPlotSeqFromStore();
      refreshTodoCount();
      debugPrint('[SESSION] hydrateLocalPlots owners=${byOwner.length}');
    } catch (e) {
      debugPrint('[ERROR][SessionService.hydrateLocalPlots] $e');
    }
  }

  /// Réinjecte les cultures Drift (cold start hors ligne).
  Future<void> hydrateLocalCropPlans() async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final producerSession = appRole.value == AppRole.producer;
      final rows = [
        for (final r in await Get.find<AppDatabase>().allCropPlans(
            tenantId: _activeTenantId,
            accountId: producerSession ? producerAccountId : ''))
          if (!producerSession ||
              (r.ownerClientId == 'MOI' &&
                  (r.accountId == producerAccountId || r.accountId.isEmpty)))
            r
      ];
      if (rows.isEmpty) return;
      final byPlot = <String, Map<int, List<Crop>>>{};
      for (final r in rows) {
        final raw = jsonDecode(r.cropsJson);
        if (raw is! List) continue;
        final crops = cropsFromJsonList(raw);
        final storedYear = crops
            .map((c) => c.seasonYear)
            .firstWhere((y) => y != null, orElse: () => null);
        (cropSeasonYears[r.plotCode] ??= {})[r.season] =
            storedYear ?? r.updatedAt.year;
        for (final c in crops) {
          c.seasonYear ??= storedYear ?? r.updatedAt.year;
        }
        (byPlot[r.plotCode] ??= {})[r.season] = crops;
      }
      for (final e in byPlot.entries) {
        if (cropPlans.containsKey(e.key) &&
            (cropPlans[e.key]?.isNotEmpty ?? false)) {
          continue;
        }
        cropPlans[e.key] = e.value;
      }
      cropPlans.refresh();
      refreshTodoCount();
      debugPrint('[SESSION] hydrateLocalCropPlans n=${byPlot.length}');
    } catch (e) {
      debugPrint('[ERROR][SessionService.hydrateLocalCropPlans] $e');
    }
  }

  /// Écrit le plan de cultures d'une parcelle (toutes saisons).
  Future<void> persistCropPlans(
    Producer owner,
    String plotCode, {
    String syncStatus = 'pending',
  }) async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final db = Get.find<AppDatabase>();
      final tenant = _activeTenantId ?? '';
      final plan = cropPlans[plotCode] ?? const <int, List<Crop>>{};
      final account = await _cropAccountForPersist(owner, plotCode);
      if (plan.isEmpty) {
        await db.deleteCropPlans(plotCode,
            tenantId: _activeTenantId, accountId: account);
        if (owner.code == 'MOI') await refreshUnconfirmedProducerData();
        return;
      }
      for (final e in plan.entries) {
        final year = cropSeasonYear(plotCode, e.key);
        (cropSeasonYears[plotCode] ??= {})[e.key] = year;
        for (final c in e.value) {
          c.seasonYear ??= year;
        }
        await db.upsertCropPlan(LocalCropPlansCompanion(
          plotCode: drift.Value(plotCode),
          season: drift.Value(e.key),
          cropsJson: drift.Value(jsonEncode(cropsToJsonList(e.value))),
          ownerClientId: drift.Value(owner.code),
          syncStatus: drift.Value(syncStatus),
          tenantId: drift.Value(tenant),
          accountId: drift.Value(account),
          updatedAt: drift.Value(DateTime.now()),
        ));
      }
      if (owner.code == 'MOI') await refreshUnconfirmedProducerData();
    } catch (e) {
      debugPrint('[ERROR][SessionService.persistCropPlans] $e');
    }
  }

  Future<String> _cropAccountForPersist(Producer owner, String plotCode) async {
    if (owner.code != 'MOI') return '';
    if (!Get.isRegistered<AppDatabase>()) return producerAccountId;
    final plans = await Get.find<AppDatabase>().cropPlansForPlot(plotCode);
    final mine = plans.where((p) => p.accountId == producerAccountId);
    if (mine.isNotEmpty) return producerAccountId;
    final unassigned =
        plans.where((p) => p.ownerClientId == 'MOI' && p.accountId.isEmpty);
    if (unassigned.isNotEmpty) return '';
    return producerAccountId;
  }

  Future<void> markCropsSynced(String plotCode) async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      await Get.find<AppDatabase>().markCropPlansSynced(
        plotCode,
        tenantId: _activeTenantId,
        accountId: appRole.value == AppRole.producer ? producerAccountId : '',
      );
    } catch (e) {
      debugPrint('[ERROR][SessionService.markCropsSynced] $e');
    }
  }

  /// Importe les parcelles / cultures producteur encore en SharedPreferences.
  Future<void> migrateProducerPlotsFromPrefs() async {
    const owner = 'MOI';
    try {
      final existing = Get.isRegistered<AppDatabase>()
          ? await Get.find<AppDatabase>()
              .plotsForOwner(owner, tenantId: _activeTenantId)
          : const [];
      if (existing.isNotEmpty) {
        await _prefs.remove('producer_space.my_plots');
        await _prefs.remove('producer_space.my_crops');
        return;
      }
      final raw = _prefs.getString('producer_space.my_plots');
      if (raw != null) {
        final items = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
        const ownerPlot = Producer(
          initials: 'MOI',
          name: 'Moi',
          village: '',
          age: 0,
          tint: AppColors.lime,
          code: owner,
        );
        for (final j in items) {
          final status = (j['status'] as String?) ?? 'Relevée';
          final plot = Plot(
            (j['code'] as String?) ?? 'PA',
            (j['area'] as String?) ?? '',
            (j['crops'] as String?) ?? '',
            status,
            AppColors.blueSoft,
            AppColors.blueInk,
            areaHa: (j['areaHa'] as num?)?.toDouble() ?? 0,
            lat: (j['lat'] as num?)?.toDouble(),
            lng: (j['lng'] as num?)?.toDouble(),
            label: j['label'] as String?,
            remoteId: j['remoteId'] as String?,
            clientId: (j['code'] as String?) ?? 'PA',
          );
          await persistLocalPlot(ownerPlot, plot,
              syncStatus: plot.remoteId == null ? 'pending' : 'synced');
        }
      }
      final rawCrops = _prefs.getString('producer_space.my_crops');
      if (rawCrops != null) {
        final m = (jsonDecode(rawCrops) as Map).cast<String, dynamic>();
        m.forEach((code, seasons) {
          cropPlans[code] = {
            for (final e in (seasons as Map).entries)
              int.parse(e.key as String): [
                for (final c in (e.value as List).cast<Map<String, dynamic>>())
                  cropFromJson(c),
              ],
          };
        });
        const ownerPlot = Producer(
          initials: 'MOI',
          name: 'Moi',
          village: '',
          age: 0,
          tint: AppColors.lime,
          code: owner,
        );
        for (final code in m.keys) {
          await persistCropPlans(ownerPlot, code, syncStatus: 'pending');
        }
      }
      await _prefs.remove('producer_space.my_plots');
      await _prefs.remove('producer_space.my_crops');
    } catch (e) {
      debugPrint('[ERROR][SessionService.migrateProducerPlotsFromPrefs] $e');
    }
  }

  /// Aligne la file UI sur l'outbox Drift (survit au kill app).
  Future<void> refreshPendingFromOutbox() async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final db = Get.find<AppDatabase>();
      if (!db.isAlive) return;
      final rows = await db.unfinishedOutbox();
      final producerSession = appRole.value == AppRole.producer;
      final account = producerSession ? producerAccountId : '';
      final fromOutbox = <PendingItem>[];
      for (final e in rows) {
        if (!await db.outboxVisibleTo(
          entry: e,
          producerSession: producerSession,
          accountId: account,
        )) {
          continue;
        }
        final err = e.lastError ?? '';
        final payload = _payloadOf(e);
        fromOutbox.add(PendingItem(
          _iconForOutbox(e.entity),
          await _labelForOutbox(db, e, producerSession: producerSession),
          mutationId: e.clientMutationId,
          unsure: _isUnsureOutboxError(err) &&
              e.entity != 'producer' &&
              e.entity != 'dossier',
          photoIssue: err.contains('PHOTO:'),
          dossierConfirm: err.contains('DOSSIER_CONFIRM'),
          clientCode: '${payload['clientCode'] ?? ''}'.trim().isEmpty
              ? null
              : '${payload['clientCode']}',
        ));
      }
      final outboxLabels = {for (final p in fromOutbox) p.label};
      final staleOutbox = _lastOutboxPendingLabels;
      _lastOutboxPendingLabels = outboxLabels;
      pending.assignAll([
        ...fromOutbox,
        for (final p in pending)
          if (!outboxLabels.contains(p.label) &&
              !staleOutbox.contains(p.label) &&
              !_mirrorsOutboxPending(p.label))
            p,
      ]);
      final sentRows = await db.recentSentOutbox();
      final sentItems = <PendingItem>[];
      final seenCampaigns = <String>{};
      for (final e in sentRows) {
        if (!await db.outboxVisibleTo(
          entry: e,
          producerSession: producerSession,
          accountId: account,
        )) {
          continue;
        }
        if (e.entity == 'me_campaign') {
          final payload = _payloadOf(e);
          final body = _bodyOf(payload);
          final key =
              '${body['name'] ?? payload['name'] ?? payload['id'] ?? payload['localId'] ?? e.clientMutationId}'
                  .trim()
                  .toLowerCase();
          if (key.isNotEmpty && !seenCampaigns.add(key)) continue;
        }
        sentItems.add(PendingItem(
          _iconForOutbox(e.entity),
          await _readableOutboxLabel(db, e),
        ));
      }
      recentSent.assignAll(sentItems);
      final refusedRows = await db.recentRefusedOutbox();
      final refusedItems = <PendingItem>[];
      for (final e in refusedRows) {
        if (!await db.outboxVisibleTo(
          entry: e,
          producerSession: producerSession,
          accountId: account,
        )) {
          continue;
        }
        final label = await _readableOutboxLabel(db, e);
        final why = (e.lastError ?? '').trim();
        final editable = OutboxService.refusableInQueue(e);
        refusedItems.add(PendingItem(
          _iconForOutbox(e.entity),
          why.isEmpty ? label : '$label · $why',
          mutationId: editable ? e.clientMutationId : null,
          refusedEdit: editable,
          fixTarget: editable ? refusedFixTarget(e) : null,
          clientCode: '${_payloadOf(e)['clientCode'] ?? ''}'.trim().isEmpty
              ? null
              : '${_payloadOf(e)['clientCode']}',
        ));
      }
      recentRefused.assignAll(refusedItems);
    } catch (e) {
      debugPrint('[ERROR][SessionService.refreshPendingFromOutbox] $e');
    }
  }

  /// Libellés mémoire déjà représentés par la file outbox (FR historique + i18n).
  bool _mirrorsOutboxPending(String label) {
    const historical = [
      'Nouvelle fiche',
      'Parcelle',
      'CNI recto + verso',
      'Modification · ',
    ];
    if (historical.any(label.startsWith)) return true;
    const keys = [
      'offline.label.producerCreate',
      'offline.label.plotCreate',
      'offline.label.plotValidate',
      'offline.label.plotUpdate',
      'offline.label.cropsSync',
    ];
    return keys.any((k) => label.startsWith(k.tr));
  }

  IconData _iconForOutbox(String entity) => switch (entity) {
        'producer' => Symbols.person_add_rounded,
        'plot' => Symbols.pentagon_rounded,
        'crops' => Symbols.eco_rounded,
        'commerce' => Symbols.payments_rounded,
        _ => Symbols.cloud_upload_rounded,
      };

  Future<String> _labelForOutbox(
    AppDatabase db,
    OutboxEntry e, {
    required bool producerSession,
  }) async {
    final base = await _readableOutboxLabel(db, e);
    if (producerSession &&
        e.accountId.isEmpty &&
        await db.isProducerScopedOutbox(e)) {
      return '$base · ${'offline.awaitAccount'.tr}';
    }
    if (e.status == 'dead' ||
        e.status == 'error' ||
        (e.lastError ?? '').contains('DOSSIER_ASK_COOP') ||
        (e.lastError ?? '').contains('DOSSIER_CONFIRM') ||
        (e.lastError ?? '').contains('PHOTO:')) {
      final hint = _humanOutboxError(e);
      return hint.isEmpty ? base : '$base · $hint';
    }
    return base;
  }

  bool _isUnsureOutboxError(String raw) =>
      raw.contains('UNSURE_ALREADY_EXISTS') ||
      raw.contains('alreadyExistsUnsure') ||
      raw.contains('sans nouvel envoi automatique');

  String _humanOutboxError(OutboxEntry e) {
    final raw = e.lastError ?? '';
    if (raw.contains('DOSSIER_ASK_COOP')) {
      return 'offline.dossierAskCoop'.tr;
    }
    if (raw.contains('DOSSIER_CONFIRM')) {
      return 'offline.dossierConfirm'.tr;
    }
    if (_isUnsureOutboxError(raw) ||
        raw.contains('CAMPAIGN_EXISTS') ||
        raw.contains('PLAN_EXISTS') ||
        raw.contains('409')) {
      return 'offline.alreadyExistsUnsure'.tr;
    }
    if (raw.contains('PHOTO:')) {
      return raw
          .replaceFirst(RegExp(r'^attempt=\d+\|'), '')
          .replaceFirst(RegExp(r'^(Bad state:\s*)+'), '')
          .replaceFirst('PHOTO: ', '');
    }
    if (e.status == 'dead') return 'sync.dead'.tr;
    final cleaned = raw
        .replaceFirst(RegExp(r'^attempt=\d+\|'), '')
        .replaceFirst(RegExp(r'^(Bad state:\s*)+'), '');
    final technical = cleaned.trim().isEmpty ||
        cleaned.contains('ApiException') ||
        cleaned.contains('HTTP_') ||
        cleaned.startsWith('WAIT:');
    // Motif lisible du serveur : le montrer plutôt que « Envoi en erreur ».
    if (e.status == 'error') return technical ? 'sync.error'.tr : cleaned;
    if (cleaned.contains('ApiException') || cleaned.contains('HTTP_')) {
      return 'sync.error'.tr;
    }
    return cleaned;
  }

  /// Anciennes copies serveur (statut Enregistrée, code = clientId) restent serveur.
  String _originOf(LocalPlot r) {
    if (r.origin == 'server') return 'server';
    if (r.ownerClientId == 'MOI' &&
        r.status == 'Enregistrée' &&
        r.syncStatus == 'synced' &&
        r.clientId == r.code &&
        (r.contourJson.isEmpty || r.contourJson == '[]')) {
      return 'server';
    }
    return r.origin.isEmpty ? 'local' : r.origin;
  }

  Plot _plotFromLocal(LocalPlot r) {
    return Plot(
      r.code,
      '${r.areaHa.toStringAsFixed(2).replaceAll('.', ',')} ha',
      r.crops.isEmpty ? 'Cultures à déclarer' : r.crops,
      r.status.isEmpty ? 'Relevée' : r.status,
      Color(r.statusBg == 0 ? AppColors.blueSoft.toARGB32() : r.statusBg),
      Color(r.statusInk == 0 ? AppColors.blueInk.toARGB32() : r.statusInk),
      remoteId: r.remoteId,
      clientId: r.clientId,
      areaHa: r.areaHa,
      lat: r.lat,
      lng: r.lng,
      label: r.label,
      origin: _originOf(r),
    );
  }

  /// Persiste la parcelle + contour en Drift (avant tout réseau).
  Future<void> persistLocalPlot(
    Producer owner,
    Plot plot, {
    List<List<double>>? contour,
    String syncStatus = 'pending',
  }) async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final db = Get.find<AppDatabase>();
      final existing = owner.code == 'MOI'
          ? await db.plotByClientIdForAccount(plot.localId,
              accountId: producerAccountId)
          : await db.plotByClientId(plot.localId, accountId: '');
      final moiAccount = existing != null && existing.accountId.isEmpty
          ? ''
          : producerAccountId;
      await db.upsertPlot(LocalPlotsCompanion(
        clientId: drift.Value(plot.localId),
        ownerClientId: drift.Value(owner.code),
        ownerRemoteId: drift.Value(owner.remoteId),
        remoteId: drift.Value(plot.remoteId),
        code: drift.Value(plot.code),
        areaHa: drift.Value(plot.areaHa),
        lat: drift.Value(plot.lat),
        lng: drift.Value(plot.lng),
        contourJson: contour != null
            ? drift.Value(jsonEncode(contour))
            : (existing == null
                ? const drift.Value('[]')
                : const drift.Value.absent()),
        status: drift.Value(plot.status),
        statusBg: drift.Value(plot.statusBg.toARGB32()),
        statusInk: drift.Value(plot.statusInk.toARGB32()),
        crops: drift.Value(plot.crops),
        label: drift.Value(plot.label),
        origin: drift.Value(plot.origin),
        syncStatus: drift.Value(syncStatus),
        tenantId: drift.Value(_activeTenantId ?? ''),
        accountId: drift.Value(
            owner.code == 'MOI' ? moiAccount : (existing?.accountId ?? '')),
        updatedAt: drift.Value(DateTime.now()),
      ));
      if (owner.code == 'MOI') await refreshUnconfirmedProducerData();
    } catch (e) {
      debugPrint('[ERROR][SessionService.persistLocalPlot] $e');
    }
  }

  /// Persiste `GET /me/plots` en Drift (`synced`) sans écraser une ligne pending.
  Future<void> persistServerMyPlots(List<Map<String, dynamic>> items) async {
    if (!Get.isRegistered<AppDatabase>()) return;
    const owner = Producer(
      initials: 'MOI',
      name: 'Moi',
      village: '',
      age: 0,
      tint: AppColors.lime,
      code: 'MOI',
    );
    final rows = await Get.find<AppDatabase>().plotsForOwner('MOI',
        tenantId: _activeTenantId,
        accountId: producerAccountId,
        includeUnassigned: true);
    final claimedLocal = <String>{};
    final attemptedPlots = await _attemptedOwnPlotIds();
    for (final m in items) {
      final remoteId = '${m['id'] ?? ''}';
      if (remoteId.isEmpty) continue;
      final code = '${m['code'] ?? remoteId}';
      var byRemote = rows.where((r) => r.remoteId == remoteId).firstOrNull;
      // Au redémarrage, la parcelle déjà reçue n'a pas encore d'id local.
      // On la rattache au relevé en attente si le rapprochement est unique.
      if (byRemote == null) {
        final areaRaw =
            m['areaHa'] ?? m['declaredAreaHa'] ?? m['cultivatedAreaHa'];
        final haGuess = areaRaw is num
            ? areaRaw.toDouble()
            : double.tryParse('$areaRaw') ?? 0;
        final pending = [
          for (final r in rows)
            if ((r.remoteId == null || r.remoteId!.isEmpty) &&
                r.syncStatus != 'synced' &&
                r.origin != 'server' &&
                !claimedLocal.contains(r.clientId) &&
                attemptedPlots.contains(r.clientId) &&
                (r.areaHa - haGuess).abs() < 0.0001)
              r
        ];
        final knownRemote = {
          for (final r in rows)
            if (r.remoteId != null && r.remoteId!.isNotEmpty) r.remoteId!
        };
        final unmatchedSameArea = [
          for (final other in items)
            if (!knownRemote.contains('${other['id'] ?? ''}') &&
                ((((other['areaHa'] ?? other['declaredAreaHa']) as num?)
                                    ?.toDouble() ??
                                -1) -
                            haGuess)
                        .abs() <
                    0.0001)
              other
        ];
        final landmark = '${m['landmark'] ?? ''}'.trim();
        final pendingByMark = [
          for (final r in pending)
            if (landmark.isNotEmpty &&
                (landmark == r.code || landmark == (r.label ?? '')))
              r
        ];
        LocalPlot? chosen;
        if (pendingByMark.length == 1) {
          chosen = pendingByMark.first;
        } else if (pending.length == 1 && unmatchedSameArea.length == 1) {
          // Surface unique parmi les ids apparus depuis l'envoi, pas une ancienne.
          final before = await _knownBeforePlotIds(pending.first.clientId);
          if (before != null && !before.contains(remoteId)) {
            chosen = pending.first;
          }
        }
        if (chosen != null) {
          claimedLocal.add(chosen.clientId);
          await Get.find<AppDatabase>().markPlotSent(
            chosen.clientId,
            remoteId,
            accountId: chosen.accountId,
          );
          byRemote = chosen;
        }
      }
      final justMerged =
          byRemote != null && claimedLocal.contains(byRemote.clientId);
      if (!justMerged && byRemote != null && byRemote.syncStatus != 'synced') {
        continue;
      }
      final localSurvey = byRemote != null && _originOf(byRemote) != 'server';
      final area = m['areaHa'] ?? m['declaredAreaHa'] ?? m['cultivatedAreaHa'];
      final ha = area is num ? area.toDouble() : double.tryParse('$area') ?? 0;
      final kept = localSurvey ? byRemote : null;
      final apiCrops = [
        for (final c in (m['crops'] as List? ?? const []))
          if (c is Map && '${c['name'] ?? c['crop'] ?? ''}'.trim().isNotEmpty)
            '${c['name'] ?? c['crop']}'.trim()
      ].join(', ');
      final cachedCrops = kept?.crops ?? byRemote?.crops ?? '';
      final crops = apiCrops.isNotEmpty
          ? apiCrops
          : (cachedCrops == 'Cultures à déclarer' ? '' : cachedCrops);
      final plotCode = kept?.code ?? byRemote?.code ?? code;
      if (apiCrops.isNotEmpty) {
        _hydrateCropsFromPlot(m, plotCode);
        await persistCropPlans(owner, plotCode, syncStatus: 'synced');
      }
      final plot = Plot(
        plotCode,
        ha <= 0 ? '' : '${ha.toStringAsFixed(2)} ha',
        crops,
        kept != null
            ? (kept.status.isEmpty ? 'Relevée' : kept.status)
            : 'Enregistrée',
        kept != null
            ? Color(kept.statusBg == 0
                ? AppColors.blueSoft.toARGB32()
                : kept.statusBg)
            : AppColors.sage,
        kept != null
            ? Color(kept.statusInk == 0
                ? AppColors.blueInk.toARGB32()
                : kept.statusInk)
            : AppColors.forest,
        remoteId: remoteId,
        clientId: byRemote?.clientId ?? 'srv:$remoteId',
        areaHa: ha,
        lat: byRemote?.lat,
        lng: byRemote?.lng,
        label: '${m['landmark'] ?? ''}'.trim().isEmpty
            ? byRemote?.label
            : '${m['landmark']}'.trim(),
        origin: localSurvey ? 'local' : 'server',
      );
      await persistLocalPlot(owner, plot, syncStatus: 'synced');
    }
    await bumpPlotSeqFromStore();
    await hydrateLocalPlots();
  }

  /// Relevés producteur dont l'envoi a déjà été tenté (réponse peut-être perdue).
  Future<Set<String>> _attemptedOwnPlotIds() async {
    if (!Get.isRegistered<AppDatabase>()) return {};
    final ids = <String>{};
    try {
      for (final e in await Get.find<AppDatabase>().unfinishedOutbox()) {
        if (e.entity != 'plot' || e.operation != 'create') continue;
        final payload = jsonDecode(e.payloadJson);
        if (payload is! Map) continue;
        if ('${payload['ownerClientId'] ?? ''}' != 'MOI') continue;
        final attempted = payload['_sendAttempted'] == true ||
            e.attempts > 0 ||
            (e.lastError ?? '').trim().isNotEmpty;
        if (!attempted) continue;
        final clientId = '${payload['clientId'] ?? ''}'.trim();
        if (clientId.isNotEmpty) ids.add(clientId);
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService._attemptedOwnPlotIds] $e');
    }
    return ids;
  }

  /// Ids déjà sur le serveur avant le premier envoi de ce relevé.
  Future<List<String>?> _knownBeforePlotIds(String clientId) async {
    if (!Get.isRegistered<AppDatabase>()) return null;
    try {
      for (final e in await Get.find<AppDatabase>().unfinishedOutbox()) {
        if (e.entity != 'plot' || e.operation != 'create') continue;
        final payload = jsonDecode(e.payloadJson);
        if (payload is! Map) continue;
        if ('${payload['clientId'] ?? ''}' != clientId) continue;
        if (payload['_knownBeforeUnknown'] == true) return null;
        final raw = payload['_knownBeforeIds'];
        if (raw is List) return [for (final x in raw) '$x'];
        return null;
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService._knownBeforePlotIds] $e');
    }
    return null;
  }

  /// Après flush outbox plot : rattache `remoteId` Drift + mémoire.
  void reconcilePlotCreate({
    required String clientId,
    required String remoteId,
    String? accountId,
  }) {
    if (Get.isRegistered<AppDatabase>()) {
      unawaited(Get.find<AppDatabase>().markPlotSent(
        clientId,
        remoteId,
        accountId: accountId ??
            (appRole.value == AppRole.producer ? producerAccountId : ''),
      ));
    }
    for (final entry in plots.entries.toList()) {
      final list = entry.value;
      final i =
          list.indexWhere((p) => p.localId == clientId || p.code == clientId);
      if (i < 0) continue;
      final updated = list[i].withRemoteId(remoteId);
      plots[entry.key] = [
        for (var k = 0; k < list.length; k++)
          if (k == i) updated else if (list[k].remoteId != remoteId) list[k]
      ];
      pending.removeWhere((x) =>
          x.label.contains(list[i].code) && x.label.startsWith('Parcelle'));
      break;
    }
    refreshTodoCount();
  }

  Plot _plotFromApi(Map<String, dynamic> m) {
    final plotId = (m['id'] ?? m['code'] ?? '').toString();
    final code = (m['code'] ?? plotId).toString();
    final ha = (m['areaHa'] as num?)?.toDouble() ??
        (m['declaredAreaHa'] as num?)?.toDouble() ??
        0;
    final centroid = m['centroid'];
    double? lat;
    double? lng;
    if (centroid is Map) {
      lat = (centroid['lat'] as num?)?.toDouble();
      lng = (centroid['lng'] as num?)?.toDouble();
    }
    lat ??= (m['lat'] as num?)?.toDouble();
    lng ??= (m['lng'] as num?)?.toDouble();
    final statusRaw = (m['status'] ?? '').toString();
    final validated = statusRaw == 'validée' || statusRaw.isEmpty;
    final landmark = (m['landmark'] ?? m['village'] ?? '').toString();
    return Plot(
      code,
      '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha',
      'Cultures à déclarer',
      validated ? 'Enregistrée' : 'À reprendre',
      validated ? AppColors.lime : AppColors.amberSoft,
      validated ? AppColors.forest : AppColors.amberInk,
      remoteId: plotId,
      clientId: plotId,
      areaHa: ha,
      lat: lat,
      lng: lng,
      label: landmark.isEmpty ? code : landmark,
      origin: 'server',
    );
  }

  /// Cultures `PlotCropDto` → plans locaux (saison 0 = chn, 1 = cs).
  void _hydrateCropsFromPlot(Map<String, dynamic> m, String plotCode) {
    final apiCrops = m['crops'] as List? ?? const [];
    if (apiCrops.isEmpty) {
      cropPlans.remove(plotCode);
      return;
    }
    final plan = <int, List<Crop>>{};
    var i = 0;
    for (final raw in apiCrops) {
      final c = raw as Map<String, dynamic>;
      final name = (c['crop'] ?? c['cropRaw'] ?? c['name'] ?? '').toString();
      if (name.isEmpty) continue;
      final share = (c['sharePct'] as num?)?.round() ?? 0;
      final seasons = c['seasons'];
      final seasonIndexes = <int>[];
      if (seasons is Map) {
        if (seasons['chn'] != null) seasonIndexes.add(0);
        if (seasons['cs'] != null) seasonIndexes.add(1);
      }
      if (seasonIndexes.isEmpty) seasonIndexes.add(0);
      final crop = _cropFromApi(c, share > 0 ? share : 0, i++);
      for (final s in seasonIndexes) {
        (plan[s] ??= []).add(crop.copy()..remoteId = crop.remoteId);
      }
    }
    // Parts manquantes : répartir également dans chaque saison non vide.
    for (final e in plan.entries) {
      final sum = e.value.fold<int>(0, (a, c) => a + c.share);
      if (sum == 0 && e.value.isNotEmpty) {
        final each = (100 / e.value.length).floor();
        for (var k = 0; k < e.value.length; k++) {
          e.value[k].share = k == 0 ? 100 - each * (e.value.length - 1) : each;
        }
      }
    }
    if (plan.isEmpty) {
      cropPlans.remove(plotCode);
    } else {
      cropPlans[plotCode] = plan;
    }
  }

  Crop _cropFromApi(Map<String, dynamic> c, int share, int index) {
    final name = (c['crop'] ?? c['cropRaw'] ?? c['name'] ?? '').toString();
    final spec = CropCatalog.byName(name) ?? CropCatalog.custom(name, index);
    return spec.toCrop(share, (c['variety'] ?? '').toString())
      ..remoteId = c['id']?.toString();
  }

  /// Local-first : Drift + outbox puis tentative réseau.
  /// Renvoie l’id serveur ou null (parcelle déjà sur le téléphone).
  Future<String?> sendPlot(Producer owner, Plot plot,
      {List<List<double>>? contour}) async {
    final stored = plot.clientId == null
        ? plot.copyWith(clientId: newPlotClientId(), origin: 'local')
        : plot.copyWith(origin: plot.origin == 'server' ? 'server' : 'local');
    await persistLocalPlot(owner, stored,
        contour: contour, syncStatus: 'pending');

    final mutationId = const Uuid().v4();
    final isOwn = owner.code == 'MOI';
    final gps = contour != null && contour.length >= 3;
    final realFix = stored.lat != null && stored.lng != null && gps;
    final body = isOwn
        ? <String, dynamic>{
            'mode': gps ? 'gps' : 'declaree',
            'areaHa': double.parse(
                stored.areaHa.clamp(0.01, 1000).toStringAsFixed(4)),
            if (realFix) 'centroid': {'lat': stored.lat, 'lng': stored.lng},
            if (gps) 'contour': contour,
          }
        : <String, dynamic>{
            'name': 'Parcelle ${stored.code}',
            'areaHa': double.parse(stored.areaHa.toStringAsFixed(4)),
            if (owner.village.isNotEmpty) 'village': owner.village,
            if (realFix) 'lat': stored.lat,
            if (realFix) 'lng': stored.lng,
            if (gps) 'contour': contour,
          };
    final path = isOwn
        ? '/me/plots'
        : (owner.remoteId != null
            ? '/producers/${owner.remoteId}/plots'
            : null);
    final payload = <String, dynamic>{
      'clientId': stored.localId,
      'ownerClientId': owner.code,
      if (owner.remoteId != null) 'ownerRemoteId': owner.remoteId,
      if (path != null) 'path': path,
      'body': body,
    };

    // Outbox systématique (même online) — flush dédoublonne via clientMutationId.
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueGeneric(
        entity: 'plot',
        operation: 'create',
        payload: payload,
        clientMutationId: mutationId,
      );
    }

    if (await producerMutationHeld(mutationId)) {
      lastSyncError.value = 'offline.awaitAccount'.tr;
      return null;
    }
    final online = !Get.isRegistered<NetworkService>() ||
        Get.find<NetworkService>().online.value;
    if (!online || path == null) {
      lastSyncError.value = path == null
          ? 'Fiche pas encore synchronisée : parcelle gardée, envoi dès que la fiche aura un id.'
          : 'Pas de réseau : la parcelle est gardée sur le téléphone.';
      return null;
    }

    try {
      final plotAccount = isOwn ? producerAccountId : '';
      if (Get.isRegistered<AppDatabase>()) {
        await Get.find<AppDatabase>().setPlotSyncStatus(
            stored.localId, 'syncing',
            accountId: plotAccount);
      }
      Future<String?> post() async {
        final data = await Get.find<ApiClient>()
            .post(path, body: isOwn ? plotBodyForApi(body) : body);
        final id = data is Map ? data['id']?.toString() : null;
        if (id != null) {
          reconcilePlotCreate(
              clientId: stored.localId, remoteId: id, accountId: plotAccount);
          if (Get.isRegistered<OutboxService>()) {
            await Get.find<OutboxService>().updatePayload(mutationId, {
              ...payload,
              'plotRemoteId': id,
            });
          }
          // Marque l’entrée outbox fraîche comme envoyée (évite double POST).
          await _markLatestPlotOutboxSent(mutationId);
        }
        return id;
      }

      if (!Get.isRegistered<OutboxService>()) return await post();
      final outbox = Get.find<OutboxService>();
      var posted = false;
      final id = await outbox.sendCreateDirect(mutationId, () {
        posted = true;
        return post();
      });
      if (!posted) {
        lastSyncError.value =
            'Pas de réseau : la parcelle est gardée sur le téléphone.';
      }
      return id;
    } on ApiException catch (e) {
      debugPrint('[ERROR][SessionService.sendPlot] $e');
      if (Get.isRegistered<AppDatabase>()) {
        await Get.find<AppDatabase>().setPlotSyncStatus(
            stored.localId, e.isRetryable ? 'pending' : 'error',
            accountId: isOwn ? producerAccountId : '');
      }
      lastSyncError.value = e.code == 'NOT_FOUND'
          ? 'Envoi parcelle pas encore disponible sur le serveur. Gardée en local.'
          : e.isRetryable
              ? 'Pas de réseau : la parcelle est gardée sur le téléphone.'
              : e.userMessage;
      if (!e.isRetryable && e.code != 'NOT_FOUND' && e.code != 'NETWORK') {
        rethrow;
      }
      if (Get.isRegistered<OutboxService>()) {
        Get.find<OutboxService>().retryAfterPanne();
      }
      return null;
    }
  }

  Future<void> _markLatestPlotOutboxSent(String mutationId) async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final pending = await Get.find<AppDatabase>().pendingOutbox();
      for (final e in pending) {
        if (e.clientMutationId == mutationId) {
          await Get.find<AppDatabase>().markOutbox(e.id, status: 'sent');
          break;
        }
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService._markLatestPlotOutboxSent] $e');
    }
  }

  /// Ajoute la parcelle à la fiche (mémoire). Drift déjà fait dans [sendPlot].
  Future<void> addPlot(Producer owner, Plot plot, double area) async {
    final stored = plot.clientId == null
        ? plot.copyWith(clientId: newPlotClientId(), origin: 'local')
        : plot;
    final existing = plots[owner.code] ?? const <Plot>[];
    plots[owner.code] = [
      stored,
      for (final p in existing)
        if (!samePlot(p, stored)) p
    ];
    surveyedToday.value++;
    if (stored.remoteId == null) {
      pending.add(PendingItem(
          Symbols.pentagon_rounded, 'Parcelle relevée · ${stored.code}'));
    }
    await persistLocalPlot(owner, stored, syncStatus: 'pending');
  }

  /// Valide la géométrie localement ; serveur seulement si remoteId connus.
  Future<void> validatePlot(Producer owner, Plot plot) async {
    final updated = plot.copyWith(
      status: 'Validée',
      statusBg: AppColors.sage,
      statusInk: AppColors.forest,
    );
    plots[owner.code] = [
      for (final other in plotsOf(owner))
        samePlot(other, plot) ? updated : other
    ];
    await persistLocalPlot(owner, updated, syncStatus: 'pending');

    final mutationId = 'plot-validate:${plot.localId}';
    final path = (owner.remoteId != null && plot.remoteId != null)
        ? '/producers/${owner.remoteId}/plots/${plot.remoteId}/validate'
        : null;
    // Outbox aussi en ligne, et WAIT si la parcelle n'a pas encore de remoteId.
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueOrReplace(
        clientMutationId: mutationId,
        entity: 'plot',
        operation: 'validate',
        payload: {
          if (path != null) 'path': path,
          'body': <String, dynamic>{},
          'clientId': plot.localId,
          'plotClientId': plot.localId,
          'ownerClientId': owner.code,
          if (owner.remoteId != null) 'ownerRemoteId': owner.remoteId,
          if (plot.remoteId != null) 'plotRemoteId': plot.remoteId,
        },
      );
    }
    if (await producerMutationHeld(mutationId)) {
      lastSyncError.value = 'offline.awaitAccount'.tr;
      return;
    }
    final online = !Get.isRegistered<NetworkService>() ||
        Get.find<NetworkService>().online.value;
    if (!online || path == null) {
      lastSyncError.value = path == null
          ? 'Parcelle pas encore synchronisée : validation gardée.'
          : 'offline.kept'.tr;
      return;
    }
    try {
      // Sous le verrou de l'entrée : jamais en même temps que la file.
      final sent = !Get.isRegistered<OutboxService>()
          ? await Get.find<ApiClient>().post(path).then((_) => true)
          : await Get.find<OutboxService>()
              .sendOpen(mutationId, (_) => Get.find<ApiClient>().post(path));
      if (sent) {
        await persistLocalPlot(owner, updated, syncStatus: 'synced');
      }
    } on ApiException catch (e) {
      if (e.isRetryable) {
        lastSyncError.value = 'offline.kept'.tr;
        return;
      }
      rethrow;
    }
  }

  /// File d'attente locale : vente ou charge (M2/M3, saisie rapide).
  void queueCommerce(IconData icon, String label) {
    pending.add(PendingItem(icon, label));
  }

  /// Persiste Drift + outbox, puis tente l'envoi. `true` si le serveur a confirmé.
  Future<bool> recordCommerce(CommerceEntry entry, {IconData? icon}) async {
    commerceLedger.insert(0, entry);
    queueCommerce(
      icon ??
          (entry.kind == 'expense'
              ? Symbols.payments_rounded
              : entry.kind == 'harvest'
                  ? Symbols.agriculture_rounded
                  : Symbols.shopping_bag_rounded),
      entry.label,
    );
    return _persistCommerce(entry);
  }

  Future<bool> _persistCommerce(CommerceEntry entry) async {
    var confirmed = false;
    if (!Get.isRegistered<AppDatabase>()) return false;
    try {
      await Get.find<AppDatabase>()
          .insertCommerce(LocalCommerceCompanion.insert(
        kind: entry.kind,
        label: entry.label,
        producerName: entry.producerName,
        producerCode: drift.Value(entry.producerCode),
        amount: drift.Value(entry.amount),
        qty: drift.Value(entry.qty),
        unit: drift.Value(entry.unit),
        category: drift.Value(entry.category),
        at: entry.at,
        tenantId: drift.Value(_activeTenantId ?? ''),
      ));
    } catch (e) {
      debugPrint('[ERROR][SessionService._persistCommerce] $e');
    }
    if (Get.isRegistered<OutboxService>()) {
      try {
        final mutationId =
            'commerce:${entry.at.toIso8601String()}:${entry.label.hashCode}';
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId: mutationId,
          entity: 'commerce',
          operation: 'create',
          payload: {
            'path': '/commerce/entries',
            'body': {
              'kind': entry.kind,
              'label': entry.label,
              'producerName': entry.producerName,
              'producerCode': entry.producerCode,
              'amount': entry.amount,
              'qty': entry.qty,
              'unit': entry.unit,
              'category': entry.category,
              'at': entry.at.toIso8601String(),
            },
          },
        );
        if (!appOffline) {
          try {
            await Get.find<ApiClient>().post('/commerce/entries', body: {
              'kind': entry.kind,
              'label': entry.label,
              'producerName': entry.producerName,
              'producerCode': entry.producerCode,
              'amount': entry.amount,
              'qty': entry.qty,
              'unit': entry.unit,
              'category': entry.category,
              'at': entry.at.toIso8601String(),
            });
            await Get.find<OutboxService>().markSent(mutationId);
            confirmed = true;
          } on ApiException catch (e) {
            lastSyncError.value = e.code == 'NOT_FOUND'
                ? 'offline.commerceWait'.tr
                : e.userMessage;
          }
        }
      } catch (e) {
        debugPrint('[ERROR][SessionService._persistCommerce.outbox] $e');
      }
    }
    return confirmed;
  }

  double get salesTotal => commerceLedger
      .where((e) => e.kind == 'sale')
      .fold(0.0, (a, e) => a + e.amount);

  double get expensesTotal => commerceLedger
      .where((e) => e.kind == 'expense')
      .fold(0.0, (a, e) => a + e.amount);

  List<CommerceEntry> get harvests =>
      commerceLedger.where((e) => e.kind == 'harvest').toList();

  /// Totaux ventes / charges pour une fenêtre [from, to) (graphique période).
  ({double sales, double expenses}) commerceTotalsIn(
      DateTime from, DateTime to) {
    var sales = 0.0;
    var expenses = 0.0;
    for (final e in commerceLedger) {
      if (e.at.isBefore(from) || !e.at.isBefore(to)) continue;
      if (e.kind == 'sale') sales += e.amount;
      if (e.kind == 'expense') expenses += e.amount;
    }
    return (sales: sales, expenses: expenses);
  }

  /// Buckets semaine (7 jours) ou mois (30 jours) — index 0 = plus ancien.
  List<({DateTime day, double sales, double expenses})> commerceSeries({
    required String period,
  }) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final n = period == 'month' ? 30 : 7;
    final out = <({DateTime day, double sales, double expenses})>[];
    for (var i = n - 1; i >= 0; i--) {
      final day = today.subtract(Duration(days: i));
      final next = day.add(const Duration(days: 1));
      final t = commerceTotalsIn(day, next);
      out.add((day: day, sales: t.sales, expenses: t.expenses));
    }
    return out;
  }

  /// Enregistre les cultures de la parcelle (une liste par saison, les vides sont ignorées).
  Future<void> declareCrops(
      Producer owner, String plotCode, Map<int, List<Crop>> perSeason) async {
    final before = [
      for (final l in cropPlans[plotCode]?.values ?? const <List<Crop>>[]) ...l
    ];
    cropPlans[plotCode] = {
      for (final e in perSeason.entries)
        if (e.value.isNotEmpty)
          e.key: [
            for (final c in e.value)
              c.copy()..seasonYear = c.seasonYear ?? DateTime.now().year
          ],
    };
    for (final e in cropPlans[plotCode]!.entries) {
      (cropSeasonYears[plotCode] ??= {})[e.key] =
          e.value.first.seasonYear ?? DateTime.now().year;
    }
    cropsToday.value++;
    _removedCrops = before;
    refreshTodoCount();
    await persistCropPlans(owner, plotCode);
    final plot = plots[owner.code]?.firstWhereOrNull((x) => x.code == plotCode);
    if (plot != null) {
      await persistLocalPlot(owner, _withCrops(plot),
          syncStatus: plot.remoteId == null
              ? 'pending'
              : plot.status == 'Validée'
                  ? 'synced'
                  : 'pending');
    }
  }

  List<Crop> _removedCrops = const [];

  /// Envoie les cultures de la parcelle enregistrées par [declareCrops]. Lève une
  /// [ApiException] en cas d'échec ; on peut rappeler (les cultures déjà créées sont conservées).
  Future<void> sendCrops(Producer owner, String plotCode) =>
      _pushCrops(owner, plotCode, removed: _removedCrops);

  /// Saisons attendues par le serveur : campagne horticole, contre-saison.
  static const _seasonLabels = ['chn', 'cs'];

  /// Local-first : Drift + outbox, puis tentative réseau si les ids existent.
  Future<void> _pushCrops(Producer owner, String plotCode,
      {List<Crop> removed = const []}) async {
    await persistCropPlans(owner, plotCode);
    final plot = plots[owner.code]?.firstWhereOrNull((x) => x.code == plotCode);

    // Pas de route d'écriture cultures producteur dans le contrat mobile.
    if (owner.code == 'MOI') {
      lastSyncError.value = 'offline.cropsWait'.tr;
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().enqueueOrReplace(
          clientMutationId: 'crops:$plotCode',
          entity: 'crops',
          operation: 'sync',
          payload: _cropsPayload(owner, plotCode, plot, removed),
        );
      }
      if (await producerMutationHeld('crops:$plotCode')) {
        lastSyncError.value = 'offline.awaitAccount'.tr;
      }
      pending.removeWhere((x) => x.label.startsWith('Cultures déclarées'));
      pending.add(const PendingItem(Symbols.eco_rounded, 'Cultures déclarées'));
      return;
    }

    final payload = _cropsPayload(owner, plotCode, plot, removed);
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueOrReplace(
        clientMutationId: 'crops:$plotCode',
        entity: 'crops',
        operation: 'sync',
        payload: payload,
      );
    }
    pending.removeWhere((x) => x.label.startsWith('Cultures déclarées'));
    pending.add(const PendingItem(Symbols.eco_rounded, 'Cultures déclarées'));

    final pid = owner.remoteId;
    final plotId = plot?.remoteId;
    final online = !Get.isRegistered<NetworkService>() ||
        Get.find<NetworkService>().online.value;
    if (!online || pid == null || plotId == null) {
      lastSyncError.value = !online
          ? 'Pas de réseau : les cultures sont gardées sur le téléphone.'
          : 'Parcelle ou fiche pas encore synchronisée : cultures gardées.';
      return;
    }

    try {
      // Même chemin que la file, sous le verrou de l'entrée : jamais deux
      // envois des mêmes cultures en même temps.
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>()
            .dispatchNow('crops:$plotCode', dropOnRefusal: false);
      } else {
        await _postCropsDirect(pid, plotId, plotCode, removed);
      }
      _removedCrops = const [];
      await persistCropPlans(owner, plotCode, syncStatus: 'synced');
      await markCropsSynced(plotCode);
      await _markCropsOutboxSent(plotCode);
      lastSyncError.value = null;
      pending.removeWhere((x) => x.label.startsWith('Cultures déclarées'));
    } on StateError catch (e) {
      debugPrint('[SessionService._pushCrops] $e');
      lastSyncError.value = 'offline.cropsWait'.tr;
    } on ApiException catch (e) {
      debugPrint('[ERROR][SessionService._pushCrops] $e');
      lastSyncError.value = e.code == 'NOT_FOUND'
          ? 'offline.cropsWait'.tr
          : e.isRetryable
              ? 'offline.kept'.tr
              : e.userMessage;
      if (e.code != 'NOT_FOUND' && e.code != 'NETWORK' && !e.isRetryable) {
        rethrow;
      }
    }
  }

  /// Sans file (tests isolés) : envoi direct des cultures.
  Future<void> _postCropsDirect(
      String pid, String plotId, String plotCode, List<Crop> removed) async {
    final api = Get.find<ApiClient>();
    final keep = {
      for (final l in cropPlans[plotCode]?.values ?? const <List<Crop>>[])
        for (final c in l) c.remoteId
    };
    for (final c in removed) {
      if (c.remoteId != null && !keep.contains(c.remoteId)) {
        await api.request('DELETE', '/producers/$pid/crops/${c.remoteId}');
      }
    }
    final plan = cropPlans[plotCode] ?? const <int, List<Crop>>{};
    for (final e in plan.entries) {
      for (final c in e.value) {
        final body = {
          'name': c.name,
          if (c.variety.isNotEmpty) 'variety': c.variety,
          'season': _seasonLabels[e.key],
          'sharePct': c.share,
        };
        if (c.remoteId == null) {
          final data = await api.post('/producers/$pid/crops',
              body: {...body, 'plotId': plotId}) as Map<String, dynamic>;
          c.remoteId = data['id'].toString();
        } else {
          await api.patch('/producers/$pid/crops/${c.remoteId}', body: body);
        }
      }
    }
  }

  /// Culture créée sur le serveur par la file : son id est gardé (mémoire et
  /// téléphone), un prochain envoi la modifie au lieu de la recréer.
  Future<void> rememberCropRemoteId({
    required String ownerClientId,
    required String plotCode,
    required int season,
    required String name,
    required String variety,
    required String remoteId,
  }) async {
    final list = cropPlans[plotCode]?[season];
    final crop = list?.firstWhereOrNull(
        (c) => c.remoteId == null && c.name == name && c.variety == variety);
    if (crop == null) return;
    crop.remoteId = remoteId;
    cropPlans.refresh();
    final owner = producers.firstWhereOrNull((p) => p.code == ownerClientId);
    if (owner != null) await persistCropPlans(owner, plotCode);
  }

  Map<String, dynamic> _cropsPayload(
    Producer owner,
    String plotCode,
    Plot? plot,
    List<Crop> removed,
  ) {
    final plan = cropPlans[plotCode] ?? const <int, List<Crop>>{};
    final kept = {
      for (final l in plan.values)
        for (final c in l) c.remoteId
    };
    return {
      'plotCode': plotCode,
      'plotClientId': plot?.localId ?? plotCode,
      if (plot?.remoteId != null) 'plotRemoteId': plot!.remoteId,
      'ownerClientId': owner.code,
      if (owner.remoteId != null) 'ownerRemoteId': owner.remoteId,
      'removed': [
        for (final c in removed)
          if (c.remoteId != null && !kept.contains(c.remoteId)) c.remoteId,
      ],
      'crops': [
        for (final e in plan.entries)
          for (final c in e.value)
            {
              'name': c.name,
              'variety': c.variety,
              'season': e.key,
              'sharePct': c.share,
              if (c.remoteId != null) 'remoteId': c.remoteId,
            },
      ],
    };
  }

  Future<void> _markCropsOutboxSent(String plotCode) async {
    if (!Get.isRegistered<AppDatabase>()) return;
    try {
      final pendingRows = await Get.find<AppDatabase>().pendingOutbox();
      for (final e in pendingRows) {
        if (e.clientMutationId == 'crops:$plotCode' ||
            e.clientMutationId.startsWith('crops:$plotCode-')) {
          await Get.find<AppDatabase>().markOutbox(e.id, status: 'sent');
        }
      }
    } catch (e) {
      debugPrint('[ERROR][SessionService._markCropsOutboxSent] $e');
    }
  }

  void resolveIssue(SyncIssue issue) {
    toFix.remove(issue);
    pending.add(PendingItem(issue.icon, 'Correction · ${issue.owner}'));
  }

  /// Retire au plus [flushed] éléments de la file UI (pas un clear aveugle).
  void markSent({int flushed = 0}) {
    if (flushed <= 0) return;
    final n = flushed.clamp(0, pending.length);
    pending.removeRange(0, n);
  }

  /// True s’il reste des mutations Drift non envoyées.
  Future<bool> hasPendingOutbox() async {
    if (!Get.isRegistered<AppDatabase>()) return false;
    try {
      final rows = await Get.find<AppDatabase>().pendingOutbox();
      return rows.isNotEmpty;
    } catch (e) {
      debugPrint('[ERROR][SessionService.hasPendingOutbox] $e');
      return false;
    }
  }

  /// Demande de correction (`POST /producers/{id}/corrections`).
  /// Local-first : file Drift, puis tentative réseau.
  Future<void> submitCorrection({
    required Producer producer,
    required String field,
    required String from,
    required String to,
    required String motif,
  }) async {
    final payload = <String, dynamic>{
      'clientCode': producer.code,
      if (producer.remoteId != null) 'remoteId': producer.remoteId,
      'changes': [
        {'field': field, 'from': from, 'to': to},
      ],
      'motif': motif,
    };
    final mutationId =
        'correction:${producer.code}:$field:${DateTime.now().millisecondsSinceEpoch}';
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueGeneric(
        entity: 'correction',
        operation: 'create',
        payload: payload,
        clientMutationId: mutationId,
      );
    }
    queueCommerce(
      Symbols.edit_note_rounded,
      'Correction · ${producer.name} · $field',
    );
    final id = producer.remoteId;
    if (id == null || id.isEmpty || appOffline) {
      lastSyncError.value = 'offline.kept'.tr;
      return;
    }
    try {
      await Get.find<ApiClient>().post('/producers/$id/corrections', body: {
        'changes': payload['changes'],
        'motif': motif,
      });
      pending.removeWhere(
          (x) => x.label == 'Correction · ${producer.name} · $field');
      await _markOutboxSent(mutationId);
    } on ApiException catch (e) {
      debugPrint('[ERROR][SessionService.submitCorrection] $e');
      lastSyncError.value = e.userMessage;
      if (!e.isRetryable) rethrow;
    }
  }

  String _dayLabel(DateTime at) {
    final d = at.day.toString().padLeft(2, '0');
    final m = at.month.toString().padLeft(2, '0');
    return '$d/$m/${at.year}';
  }

  Map<String, dynamic> _payloadOf(OutboxEntry e) {
    try {
      final raw = jsonDecode(e.payloadJson);
      if (raw is Map) return Map<String, dynamic>.from(raw);
    } catch (_) {
      // Payload illisible : on ignore cette ligne, sans bloquer la file.
    }
    return {};
  }

  Map<String, dynamic> _bodyOf(Map<String, dynamic> payload) {
    final body = payload['body'];
    if (body is Map) return Map<String, dynamic>.from(body);
    return payload;
  }

  String _outboxTypeKey(String entity) => switch (entity) {
        'me_expense' => 'expense',
        'me_sale' => 'sale',
        'plot' => 'plot',
        'crops' => 'crop',
        'me_plan' => 'plan',
        'dossier' || 'dossier_document' => 'dossier',
        'me_campaign' => 'campaign',
        'me_producer' ||
        'me_piece' ||
        'producer' ||
        'producer_piece' =>
          'record',
        'commerce' => 'commerce',
        'correction' || 'me_correction' => 'correction',
        _ => 'other',
      };

  String _outboxTypeLabel(OutboxEntry e) =>
      'offline.type.${_outboxTypeKey(e.entity)}'.tr;

  /// Libellé Sync d'un envoi direct à l'API (prix, opération, profil…).
  static String? httpOutboxLabel(
      String method, String path, Map<String, dynamic> body,
      {String? filePath}) {
    final m = method.toUpperCase();
    String cap(String s) =>
        s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();
    String text(Object? v) => '${v ?? ''}'.trim();
    if (path == '/commercial/prices' && m == 'POST') {
      final product = text(body['product']);
      return product.isEmpty ? 'Prix' : 'Prix · $product';
    }
    if (RegExp(r'^/commercial/prices/[^/]+/cancel$').hasMatch(path)) {
      return 'Annulation · prix';
    }
    if (path == '/agronomy/operations' && m == 'POST') {
      final kind = text(body['kind']);
      return kind.isEmpty ? 'Opération' : 'Opération · ${cap(kind)}';
    }
    if (path.startsWith('/agronomy/operations/')) {
      if (filePath != null) return 'Opération · photo';
      if (m == 'DELETE') return 'Opération · suppression';
      return 'Opération · note';
    }
    if (path == '/agronomy/campaigns' && m == 'POST') {
      final name = text(body['name']);
      return name.isEmpty ? 'Campagne' : 'Campagne · $name';
    }
    if (path == '/agronomy/plans' && m == 'POST') {
      final campaign = text(body['campaign']);
      return campaign.isEmpty ? 'Plan' : 'Plan · $campaign';
    }
    if (path == '/me') return 'Profil';
    if (path == '/users/me/preferences') return 'Préférences';
    if (RegExp(r'^/dossiers/[^/]+/submit$').hasMatch(path)) {
      return 'Dossier · soumission';
    }
    if (path.startsWith('/dossiers/')) {
      if (m == 'DELETE') return 'Pièce retirée';
      if (filePath != null) return 'Pièce du dossier';
    }
    return null;
  }

  /// Écran où corriger une saisie refusée (Sync › « Corriger »).
  String? refusedFixTarget(OutboxEntry e) {
    final payload = _payloadOf(e);
    if (e.entity == 'http') {
      final path = '${payload['path'] ?? ''}';
      if (path.startsWith('/commercial/prices')) return 'prices';
      if (path.startsWith('/agronomy/operations')) return 'operations';
      if (path.startsWith('/agronomy/')) return 'assist';
      if (path == '/me') return 'profile';
      if (path == '/users/me/preferences') return 'settings';
      final dossier = RegExp(r'^/dossiers/([^/]+)').firstMatch(path);
      if (dossier != null) return 'dossier:${dossier.group(1)}';
      return null;
    }
    final code = '${payload['clientCode'] ?? payload['ownerClientId'] ?? ''}';
    return switch (e.entity) {
      'producer' ||
      'producer_piece' ||
      'correction' =>
        code.isEmpty || code == 'MOI' ? null : 'producer:$code',
      'plot' =>
        code.isEmpty || code == 'MOI' ? 'myPlots' : 'producerPlots:$code',
      'dossier' || 'dossier_document' => 'myDossier',
      'me_producer' || 'me_piece' || 'me_correction' => 'fiche',
      'me_campaign' => 'campaigns',
      'me_plan' => 'plans',
      'me_expense' || 'me_sale' => 'finances',
      _ => null,
    };
  }

  Future<String> _readableOutboxLabel(AppDatabase db, OutboxEntry e) async {
    final payload = _payloadOf(e);
    final body = _bodyOf(payload);
    if (e.entity == 'http') {
      final method = '${payload['method'] ?? e.operation}';
      final path = '${payload['path'] ?? ''}';
      if (isDossierDraftPut(method, path)) {
        final draft = draftFromPutBody(payload['body']);
        var detail =
            '${payload['firstName'] ?? body['firstName'] ?? draft['firstName'] ?? ''} ${payload['lastName'] ?? body['lastName'] ?? draft['lastName'] ?? ''}'
                .trim();
        if (detail.isEmpty) {
          final id = dossierIdFromPutPath(path);
          if (id != null) {
            final cached = await ReadCache.load('tech_dossier_$id');
            if (cached is Map && cached['dossier'] is Map) {
              final d = cached['dossier'] as Map;
              final dft = d['draft'] is Map ? d['draft'] as Map : d;
              detail =
                  '${dft['firstName'] ?? ''} ${dft['lastName'] ?? ''}'.trim();
            }
          }
        }
        return detail.isEmpty ? 'Dossier' : 'Dossier · $detail';
      }
      final named = httpOutboxLabel(method, path, body,
          filePath: payload['filePath'] as String?);
      if (named != null) return named;
    }
    final type = _outboxTypeLabel(e);
    String detail = '';
    switch (e.entity) {
      case 'me_expense':
      case 'me_sale':
        final amount = body['amountFcfa'] ??
            payload['amountFcfa'] ??
            ((body['quantityKg'] is num && body['pricePerKgFcfa'] is num)
                ? ((body['quantityKg'] as num) *
                        (body['pricePerKgFcfa'] as num))
                    .round()
                : null);
        if (amount != null) detail = '$amount FCFA';
        final reason = '${payload['reason'] ?? ''}'.trim();
        if (e.operation == 'cancel' && reason.isNotEmpty) {
          detail = detail.isEmpty ? reason : '$detail, $reason';
        }
      case 'plot':
        final id =
            '${payload['clientId'] ?? payload['plotClientId'] ?? ''}'.trim();
        final plot = id.isEmpty
            ? null
            : await db.plotByClientIdForAccount(id,
                accountId:
                    e.accountId.isEmpty ? producerAccountId : e.accountId);
        detail = (plot?.code ?? payload['plotCode'] ?? '').toString().trim();
        if (detail.isEmpty) {
          final name = '${body['name'] ?? ''}'.trim();
          detail = name.startsWith('Parcelle ')
              ? name.substring('Parcelle '.length)
              : name;
        }
        if (detail.isEmpty) detail = (plot?.label ?? '').trim();
      case 'crops':
        final crops = payload['crops'];
        if (crops is List && crops.isNotEmpty) {
          detail = [
            for (final c in crops)
              if (c is Map) '${c['name'] ?? c['crop'] ?? ''}'.trim()
          ].where((s) => s.isNotEmpty).join(', ');
        }
        final plotCode = '${payload['plotCode'] ?? ''}'.trim();
        if (plotCode.isNotEmpty) {
          detail = detail.isEmpty ? plotCode : '$detail, $plotCode';
        }
      case 'me_plan':
        detail = '${body['campaign'] ?? payload['campaign'] ?? ''}'.trim();
      case 'dossier':
        final draft = payload['draft'];
        detail =
            '${payload['firstName'] ?? ''} ${payload['lastName'] ?? ''}'.trim();
        if (detail.isEmpty && draft is Map) {
          detail =
              '${draft['firstName'] ?? ''} ${draft['lastName'] ?? ''}'.trim();
        }
        if (detail.isEmpty) {
          detail = '${payload['dossierId'] ?? payload['localId'] ?? ''}'.trim();
        }
      case 'dossier_document':
        detail = '${payload['kind'] ?? ''}'.trim();
      case 'me_campaign':
        detail = '${body['name'] ?? payload['name'] ?? ''}'.trim();
      case 'me_producer':
        detail = body.keys.take(3).join(', ');
      case 'producer' when e.operation == 'update':
        final owner = producerForAnyCode('${payload['clientCode'] ?? ''}',
            remoteId: '${payload['remoteId'] ?? ''}');
        final name = owner?.name ??
            '${payload['clientCode'] ?? payload['remoteId'] ?? ''}'.trim();
        // Même libellé que la ligne locale : une seule ligne dans Sync.
        return name.isEmpty ? 'Modification' : 'Modification · $name';
      case 'producer':
        detail =
            '${payload['firstName'] ?? ''} ${payload['lastName'] ?? payload['clientCode'] ?? ''}'
                .trim();
      case 'producer_piece':
        final code = '${payload['clientCode'] ?? ''}'.trim();
        final remote = '${payload['remoteId'] ?? ''}'.trim();
        final owner = producerForAnyCode(code, remoteId: remote);
        detail = owner?.name ?? (code.isNotEmpty ? code : remote);
        final kind = '${payload['kind'] ?? ''}'.trim();
        if (kind.isNotEmpty) {
          detail = detail.isEmpty ? kind : '$detail · $kind';
        }
      case 'commerce':
        detail = '${body['label'] ?? payload['label'] ?? ''}'.trim();
      case 'correction':
        detail =
            '${payload['clientCode'] ?? ''} ${payload['motif'] ?? ''}'.trim();
    }
    if (detail.isEmpty) {
      return switch ('${e.entity}/${e.operation}') {
        'producer/create' => 'offline.label.producerCreate'.tr,
        'plot/create' => 'offline.label.plotCreate'.tr,
        'plot/validate' => 'offline.label.plotValidate'.tr,
        'plot/update' => 'offline.label.plotUpdate'.tr,
        'crops/sync' || 'crops/create' => 'offline.label.cropsSync'.tr,
        _ => type,
      };
    }
    return '$type · $detail';
  }

  Future<List<UnconfirmedProducerItem>> _buildUnconfirmedItems(
      AppDatabase db, String accountId) async {
    final items = <UnconfirmedProducerItem>[];
    final seenPlots = <String>{};
    for (final e in await db.unfinishedOutbox()) {
      if (accountId.isEmpty) {
        if (e.accountId.isNotEmpty || !await db.isProducerScopedOutbox(e)) {
          continue;
        }
      } else if (!await db.isConfirmableUnattributed(e, accountId)) {
        continue;
      }
      final payload = _payloadOf(e);
      final body = _bodyOf(payload);
      final related = [
        '${payload['plotCode'] ?? ''}',
        '${payload['plotClientId'] ?? ''}',
        '${payload['clientId'] ?? ''}',
        '${payload['dossierId'] ?? ''}',
      ].map((s) => s.trim()).firstWhere((s) => s.isNotEmpty, orElse: () => '');
      if (related.isNotEmpty) seenPlots.add(related);
      var detail = '';
      final amount = body['amountFcfa'];
      if (amount != null) detail = '$amount FCFA';
      if (detail.isEmpty) {
        detail = (await _readableOutboxLabel(db, e))
            .split(' · ')
            .skip(1)
            .join(' · ');
      }
      items.add(UnconfirmedProducerItem(
        typeKey: _outboxTypeKey(e.entity),
        typeLabel: _outboxTypeLabel(e),
        title: detail.isEmpty ? _outboxTypeLabel(e) : detail,
        amountLabel: amount == null ? '' : '$amount FCFA',
        dateLabel: _dayLabel(e.createdAt),
        related: related,
        fingerprint: 'outbox:${e.clientMutationId}',
      ));
    }
    for (final p in await db.plotsForOwner('MOI', includeUnassigned: true)) {
      if (p.accountId.isNotEmpty) continue;
      if (seenPlots.contains(p.clientId) || seenPlots.contains(p.code)) {
        continue;
      }
      items.add(UnconfirmedProducerItem(
        typeKey: 'plot',
        typeLabel: 'Parcelle',
        title: (p.label ?? '').trim().isEmpty ? p.code : p.label!.trim(),
        amountLabel: p.areaHa <= 0 ? '' : '${p.areaHa} ha',
        dateLabel: _dayLabel(p.updatedAt),
        related: p.code,
        fingerprint: 'plot:${p.clientId}',
      ));
    }
    for (final c in await db.allCropPlans(accountId: accountId)) {
      if (c.ownerClientId != 'MOI' || c.accountId.isNotEmpty) continue;
      if (seenPlots.contains(c.plotCode)) continue;
      items.add(UnconfirmedProducerItem(
        typeKey: 'crop',
        typeLabel: 'Culture',
        title: c.plotCode,
        amountLabel: '',
        dateLabel: _dayLabel(c.updatedAt),
        related: c.plotCode,
        fingerprint: 'crops:${c.plotCode}:${c.season}',
      ));
    }
    return items;
  }
}

/// Saisie producteur encore sans compte, affichée avant confirmation.
class UnconfirmedProducerItem {
  const UnconfirmedProducerItem({
    required this.typeKey,
    required this.typeLabel,
    required this.title,
    required this.amountLabel,
    required this.dateLabel,
    required this.fingerprint,
    this.related = '',
  });
  final String typeKey;
  final String typeLabel;
  final String title;
  final String amountLabel;
  final String dateLabel;
  final String related;
  final String fingerprint;
}
