import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/local/app_database.dart';
import 'api_client.dart';
import 'network_service.dart';

/// Coopérative liée au compte.
class Tenant {
  const Tenant(
      {required this.id, required this.code, required this.name, this.logoUrl});
  final String id;
  final String code;
  final String name;

  /// Adresse temporaire du logo (null sans logo) : les initiales prennent le relais.
  final String? logoUrl;

  factory Tenant.fromJson(Map<String, dynamic> j) => Tenant(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? ''}',
        name: '${j['name'] ?? ''}',
        logoUrl: j['logoUrl'] as String?,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'code': code, 'name': name, 'logoUrl': logoUrl};
}

/// Coopératives du technicien et coopérative active. Une seule est affichée à
/// la fois : `ApiClient` l'envoie au serveur, qui limite tout à elle.
class TenantService extends GetxService {
  static const _kList = 'tenants_cache';

  /// Coopératives entre lesquelles on peut basculer (`GET /me/tenants`).
  final tenants = <Tenant>[].obs;

  bool _fresh = false;
  Future<Tenant?>? _loading;

  /// Relit la liste (les adresses des logos expirent).
  Future<void> refresh() async {
    _fresh = false;
    await ensure();
  }

  /// Coopérative active, chargée au besoin. Hors ligne : la dernière liste connue.
  Future<Tenant?> ensure({String? preferred}) =>
      _loading ??= _load(preferred).whenComplete(() => _loading = null);

  Future<Tenant?> _load(String? preferred) async {
    final client = Get.find<ApiClient>();
    final prefs = await SharedPreferences.getInstance();
    if (tenants.isEmpty) {
      try {
        final raw = prefs.getString(_kList);
        if (raw != null) {
          tenants.assignAll([
            for (final j in jsonDecode(raw) as List)
              Tenant.fromJson(j as Map<String, dynamic>)
          ]);
        }
      } catch (e) {
        debugPrint('[ERROR][TenantService.cache] $e');
      }
    }
    if (!_fresh) {
      final offline = Get.isRegistered<NetworkService>() &&
          !Get.find<NetworkService>().online.value;
      if (offline) {
        debugPrint('[TenantService] ensure skip GET (offline) — cache');
      } else {
        try {
          final data = await client.get('/me/tenants') as Map<String, dynamic>;
          tenants.assignAll([
            for (final j in data['items'] as List? ?? const [])
              Tenant.fromJson(j as Map<String, dynamic>)
          ]);
          _fresh = true;
          await prefs.setString(
              _kList, jsonEncode([for (final t in tenants) t.toJson()]));
        } on ApiException catch (e) {
          debugPrint('[ERROR][TenantService.load] $e');
        }
      }
    }
    final active = tenants.firstWhereOrNull((t) => t.id == client.tenantId) ??
        tenants.firstWhereOrNull((t) => t.id == preferred) ??
        tenants.firstOrNull;
    if (active != null && active.id != client.tenantId) {
      await select(active);
    } else if (active == null && _fresh) {
      await client.setTenant(null);
    }
    return active;
  }

  Future<void> select(Tenant tenant) async {
    final client = Get.find<ApiClient>();
    final first = client.tenantId == null;
    await client.setTenant(tenant.id);
    if (first && Get.isRegistered<AppDatabase>()) {
      await Get.find<AppDatabase>().adoptUntagged(tenant.id);
    }
  }

  /// Déconnexion : rien du compte précédent ne reste.
  Future<void> clear() async {
    tenants.clear();
    _fresh = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kList);
    await Get.find<ApiClient>().setTenant(null);
  }
}
