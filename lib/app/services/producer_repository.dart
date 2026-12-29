import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/local/sealed_prefs.dart';
import '../data/models.dart';
import 'api_client.dart';

/// Ce qui manque à une fiche, d'après la liste des producteurs (CNI et téléphone masqués).
List<String> missingRecordFields(Map<String, dynamic> row) {
  bool empty(String key) => (row[key] ?? '').toString().trim().isEmpty;
  return [
    if (empty('cniMasked')) 'CNI',
    if (empty('phoneMasked')) 'téléphone',
    if (empty('village')) 'village',
    if (row['age'] == null && empty('birthDate')) 'âge',
  ];
}

/// Annuaire des producteurs : `GET /producers`.
///
/// **Contrat actuel**
/// - Client : boucle `page` / `limit` / `pages` (prod) ; fallback 1 page si
///   la réponse n’expose pas `pages` (stub API `{ items, nextCursor }`).
/// - UI : paging local (scroll infini) sur l’annuaire déjà en mémoire.
/// - Besoin API : paging serveur stable (`page`/`limit` **ou** `cursor`) +
///   total/filtre serveur, pour ne plus tout télécharger à l’activation à 3 k+.
///   `fetchPage` / `ProducerPage` sont prêts pour brancher un loadMore remote.
class ProducerRepository extends GetxService {
  static const _kCache = 'producers_cache';
  static const _kLastKey = 'producers_cache_last_key';
  static const defaultLimit = 100;

  final loading = false.obs;
  final lastError = Rxn<ApiException>();

  /// Dernière lecture réussie (null si l'annuaire vient du cache ou n'est pas chargé).
  final syncedAt = Rxn<DateTime>();

  /// Nombre total de fiches annoncé par l'API (null s'il n'est pas fourni).
  final total = RxnInt();

  /// Nombre de fiches à remplir, compté par le serveur.
  Future<int> incompleteCount() async {
    try {
      final data = await Get.find<ApiClient>().get('/producers', query: {
        'page': '1',
        'limit': '1',
        'incomplete': 'true',
        'hideMerged': 'true',
      }) as Map<String, dynamic>;
      return (data['total'] as num?)?.toInt() ?? 0;
    } on ApiException catch (e) {
      if (e.status != 400) rethrow;
      // Serveur sans ce filtre : compté ici sur la première page seulement.
      final first = await fetchPage();
      return first.rawItems
          .where((row) => missingRecordFields(row).isNotEmpty)
          .length;
    }
  }

  /// Recherche (nom, village, téléphone ou code) via `GET /producers?q=`.
  Future<List<Producer>> search(String q) async =>
      (await fetchPage(q: q)).items;

  /// Fiches du cache local (lecture instantanée au démarrage).
  /// Un cache par coopérative : jamais de fiches d'une autre à l'écran.
  String _cacheKey(String? tenantId) =>
      tenantId == null ? _kCache : '${_kCache}_$tenantId';

  Future<List<Producer>> cached() async {
    try {
      final client = Get.find<ApiClient>();
      final tenantId = client.tenantId;
      if (_orgs.isEmpty) await _readOrgs(tenantId);
      final prefs = await SharedPreferences.getInstance();
      final primary = _cacheKey(tenantId);
      var raw = await prefs.getSealed(primary);
      var usedKey = primary;
      // Fallback : tenantId null au boot, ou clé historique sans suffixe.
      if (raw == null && tenantId != null) {
        raw = await prefs.getSealed(_kCache);
        if (raw != null) usedKey = _kCache;
      }
      if (raw == null) {
        final last = prefs.getString(_kLastKey);
        if (last != null && last != usedKey) {
          raw = await prefs.getSealed(last);
          if (raw != null) usedKey = last;
        }
      }
      if (raw == null && tenantId == null) {
        final keys = prefs
            .getKeys()
            .where((k) => k == _kCache || k.startsWith('${_kCache}_'))
            .toList()
          ..sort();
        for (final k in keys) {
          raw = await prefs.getSealed(k);
          if (raw != null) {
            usedKey = k;
            break;
          }
        }
      }
      if (raw == null) {
        debugPrint('[CACHE] producers miss tenantId=$tenantId key=$primary');
        return const [];
      }
      final list = [
        for (final j in jsonDecode(raw) as List)
          fromApiJson(j as Map<String, dynamic>, scoops: _scoops, orgs: _orgs)
      ];
      debugPrint(
          '[CACHE] producers hit key=$usedKey n=${list.length} tenantId=$tenantId');
      return list;
    } catch (e) {
      debugPrint('[ERROR][ProducerRepository.cached] $e');
      return const [];
    }
  }

  /// Une page serveur — point d’extension pour le scroll infini remote.
  Future<ProducerPage> fetchPage({
    int page = 1,
    int limit = defaultLimit,
    String? q,
    bool incomplete = false,
  }) async {
    final client = Get.find<ApiClient>();
    final query = <String, String>{
      'page': '$page',
      'limit': '$limit',
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      if (incomplete) 'incomplete': 'true',
      if (incomplete) 'hideMerged': 'true',
    };
    final data =
        await client.get('/producers', query: query) as Map<String, dynamic>;
    final t = data['total'];
    // Le total de l'annuaire ne doit pas être remplacé par celui d'un filtre.
    if (t is num && !incomplete) total.value = t.toInt();
    final batch = data['items'] as List? ?? const [];
    final items = [
      for (final j in batch)
        fromApiJson(j as Map<String, dynamic>, scoops: _scoops, orgs: _orgs)
    ];
    final pagesRaw = data['pages'];
    final pages = (pagesRaw as num?)?.toInt();
    final nextRaw = data['nextCursor']?.toString();
    final nextCursor = (nextRaw == null ||
            nextRaw.isEmpty ||
            nextRaw == 'null' ||
            nextRaw == 'undefined')
        ? null
        : nextRaw;
    // Fin de page : nextCursor null ET (pas de pages OU page >= pages).
    final hasMore = nextCursor != null || (pages != null && page < pages);
    return ProducerPage(
      items: items,
      page: page,
      pages: pages ?? (hasMore ? page + 1 : page),
      nextCursor: hasMore ? nextCursor : null,
      hasMore: hasMore,
      rawItems: [for (final j in batch) j as Map<String, dynamic>],
    );
  }

  /// Récupère l'annuaire (toutes les pages) et met le cache à jour.
  /// Hors ligne ou en erreur : lève l'exception, le cache reste intact.
  Future<List<Producer>> fetch() async {
    final client = Get.find<ApiClient>();
    loading.value = true;
    lastError.value = null;
    try {
      await _loadScoops(client);
      await _loadOrgs(client);
      final items = <Map<String, dynamic>>[];
      var page = 1;
      var pages = 1;
      var guard = 0;
      do {
        final chunk = await fetchPage(page: page, limit: defaultLimit);
        items.addAll(chunk.rawItems);
        pages = chunk.pages;
        // Stub `{ items, nextCursor: null }` ou dernière page : stop.
        if (!chunk.hasMore) break;
        page++;
        guard++;
      } while (page <= pages && guard < 500);
      final list = [
        for (final j in items) fromApiJson(j, scoops: _scoops, orgs: _orgs)
      ];
      final key = _cacheKey(client.tenantId);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setSealed(key, jsonEncode(items));
      await prefs.setString(_kLastKey, key);
      // Alias sans suffixe : utile si tenantId manque au prochain cold start.
      if (client.tenantId != null) {
        await prefs.setSealed(_kCache, jsonEncode(items));
      }
      syncedAt.value = DateTime.now();
      debugPrint(
          '[CACHE] producers write key=$key n=${list.length} tenantId=${client.tenantId}');
      return list;
    } on ApiException catch (e) {
      debugPrint('[ERROR][ProducerRepository.fetch] $e');
      lastError.value = e;
      rethrow;
    } finally {
      loading.value = false;
    }
  }

  /// Noms des SCOOP (id → nom).
  final _scoops = <String, String>{};

  Future<void> _loadScoops(ApiClient client) async {
    try {
      final data = await client.get('/scoops') as Map<String, dynamic>;
      final batch = data['items'] as List? ?? const [];
      for (final j in batch) {
        final m = j as Map<String, dynamic>;
        _scoops[m['id'].toString()] = m['name'].toString();
      }
    } catch (e) {
      debugPrint('[ERROR][ProducerRepository._loadScoops] $e');
    }
  }

  /// Noms des GIE de la coopérative active (id → nom), gardés pour l'usage hors ligne.
  final _orgs = <String, String>{};

  String _orgsKey(String? tenantId) => 'organisations_cache_${tenantId ?? ''}';

  Future<void> _loadOrgs(ApiClient client) async {
    final items = <Map<String, dynamic>>[];
    try {
      var pages = 1;
      for (var page = 1; page <= pages && page <= 20; page++) {
        final data = await client.get('/organisations',
            query: {'page': page, 'limit': 100}) as Map<String, dynamic>;
        pages = (data['pages'] as num?)?.toInt() ?? 1;
        items.addAll(
            (data['items'] as List? ?? const []).whereType<Map>().map((o) => {
                  'id': '${o['id'] ?? ''}',
                  'name': '${o['name'] ?? ''}',
                  'village': '${o['village'] ?? ''}',
                }));
      }
      await (await SharedPreferences.getInstance())
          .setSealed(_orgsKey(client.tenantId), jsonEncode(items));
      _orgs
        ..clear()
        ..addAll({for (final o in items) '${o['id']}': '${o['name']}'});
    } on ApiException catch (e) {
      debugPrint('[ERROR][ProducerRepository._loadOrgs] $e');
      await _readOrgs(client.tenantId);
    }
  }

  Future<void> _readOrgs(String? tenantId) async {
    final raw = await (await SharedPreferences.getInstance())
        .getSealed(_orgsKey(tenantId));
    if (raw == null) return;
    _orgs
      ..clear()
      ..addAll({
        for (final o in (jsonDecode(raw) as List).whereType<Map>())
          '${o['id']}': '${o['name']}'
      });
  }

  Future<void> clearCache() async {
    syncedAt.value = null;
    final prefs = await SharedPreferences.getInstance();
    for (final k in prefs.getKeys().toList()) {
      if (k == _kCache ||
          k.startsWith('${_kCache}_') ||
          k == _kLastKey ||
          k.startsWith('organisations_cache_') ||
          k.startsWith('producer_record_cache_') ||
          k == 'producer_space_snapshot_v1' ||
          k == 'producer_dossier_cache_v1') {
        await prefs.remove(k);
      }
    }
  }

  /// Mapping `ProducerDto` OpenAPI → modèle UI.
  static Producer fromApiJson(
    Map<String, dynamic> j, {
    Map<String, String> scoops = const {},
    Map<String, String> orgs = const {},
  }) {
    final first = (j['firstName'] ?? '').toString().trim();
    final last = (j['lastName'] ?? '').toString().trim();
    final code = (j['code'] ?? j['id'] ?? '').toString();
    final initials =
        '${first.isEmpty ? '' : first[0]}${last.isEmpty ? '' : last[0]}'
            .toUpperCase();
    final phoneRaw = (j['phone'] ?? j['phoneMasked'] ?? '').toString().trim();
    final scoopName = scoops[j['scoopId']?.toString()] ?? '';
    final village = (j['village'] ?? '').toString().trim();
    // Le GIE du producteur (son organisation de base).
    final org = orgs[j['orgId']?.toString()] ?? '';

    return Producer(
      initials: initials.isEmpty ? '?' : initials,
      name: '$first $last'.trim().isEmpty ? code : '$first $last'.trim(),
      village:
          village.isEmpty ? (scoopName.isEmpty ? '—' : scoopName) : village,
      age: _parseAge(j['age']),
      tint: ProducerTints.of(code.hashCode),
      code: code,
      phone: phoneRaw.isEmpty ? '—' : formatPhone(phoneRaw),
      sex: _parseSex(j['sex']),
      org: org.isEmpty ? '—' : org,
      createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()),
      remoteId: j['id']?.toString(),
      // Uniquement si le serveur relie déjà la fiche à son dossier.
      dossierId: _str(j['dossierId']),
      status: _str(j['status']),
      scoop: scoopName.isEmpty ? null : scoopName,
      updatedAt: DateTime.tryParse((j['updatedAt'] ?? '').toString()),
      isNew: false,
      missing: missingRecordFields(j),
      photoUrl: switch (j['photoUrl']) {
        final String url when url.isNotEmpty => url,
        _ => null,
      },
    );
  }

  static String? _str(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  static int _parseAge(dynamic raw) {
    if (raw is num) return raw.toInt();
    if (raw is Map) {
      final y = raw['years'] ?? raw['age'] ?? raw['value'];
      if (y is num) return y.toInt();
    }
    return int.tryParse('$raw') ?? 0;
  }

  static String _parseSex(dynamic raw) {
    final s = (raw ?? '').toString().toUpperCase();
    return switch (s) {
      'F' || 'FEMME' => 'Femme',
      'H' || 'M' || 'HOMME' => 'Homme',
      '' => '—',
      _ => raw.toString(),
    };
  }

  /// « +221771110001 » → « +221 77 111 00 01 ».
  static String formatPhone(String raw) {
    final d = raw.replaceAll(RegExp(r'\D'), '');
    if (d.length == 12 && d.startsWith('221')) {
      final n = d.substring(3);
      return '+221 ${n.substring(0, 2)} ${n.substring(2, 5)} ${n.substring(5, 7)} ${n.substring(7)}';
    }
    // Masqué type 77 •• •• 12
    if (raw.contains('•') || raw.contains('*')) return raw;
    return raw;
  }

  /// « +221 77 111 00 01 » → « +221771110001 » (format attendu par l'API).
  static String? apiPhone(String? local) {
    if (local == null || local == '—' || local.contains('•')) return null;
    final d = local.replaceAll(RegExp(r'\D'), '');
    if (d.isEmpty) return null;
    return d.length == 9 ? '+221$d' : '+$d';
  }
}

/// Résultat d’une page `GET /producers` (page/limit ou cursor).
class ProducerPage {
  const ProducerPage({
    required this.items,
    required this.page,
    required this.pages,
    required this.hasMore,
    this.nextCursor,
    this.rawItems = const [],
  });

  final List<Producer> items;
  final int page;
  final int pages;
  final bool hasMore;
  final String? nextCursor;

  /// JSON brut pour le cache offline (même forme que l’API).
  final List<Map<String, dynamic>> rawItems;
}
