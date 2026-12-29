import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/local/sealed_prefs.dart';
import 'api_client.dart';

/// Cache JSON de la dernière lecture réussie (hubs, alertes, parcelles…).
class ReadCache {
  ReadCache._();

  static String _key(String name) {
    final tenant = Get.isRegistered<ApiClient>()
        ? (Get.find<ApiClient>().tenantId ?? '')
        : '';
    return 'read_cache_${name}_$tenant';
  }

  static Future<void> save(String name, Object value) async {
    try {
      final stored =
          name.startsWith('tech_dossier') ? withoutCni(value) : value;
      await (await SharedPreferences.getInstance())
          .setSealed(_key(name), jsonEncode(stored));
    } catch (e) {
      debugPrint('[ERROR][ReadCache.save] $e');
    }
  }

  static Future<dynamic> load(String name) async {
    try {
      final raw =
          await (await SharedPreferences.getInstance()).getSealed(_key(name));
      if (raw == null) return null;
      return jsonDecode(raw);
    } catch (_) {
      // Cache absent ou illisible : l'écran retombe sur le réseau ou l'état vide.
      return null;
    }
  }

  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys().toList()) {
        if (k.startsWith('read_cache_')) await prefs.remove(k);
      }
    } catch (e) {
      debugPrint('[ERROR][ReadCache.clearAll] $e');
    }
  }

  /// Retire le n° de CNI d'une liste ou d'un détail de dossier, sans le recopier.
  static dynamic withoutCni(dynamic value) {
    if (value is List) {
      return [for (final row in value) withoutCni(row)];
    }
    if (value is Map) {
      final map = <String, dynamic>{
        for (final e in value.entries) '${e.key}': e.value,
      };
      map.remove('cni');
      if (map['draft'] is Map) {
        final draft = <String, dynamic>{
          for (final e in (map['draft'] as Map).entries) '${e.key}': e.value,
        }..remove('cni');
        map['draft'] = draft;
      }
      if (map['dossier'] != null) {
        map['dossier'] = withoutCni(map['dossier']);
      }
      return map;
    }
    return value;
  }

  static bool _hasCni(dynamic value) {
    if (value is List) return value.any(_hasCni);
    if (value is Map) {
      if (value.containsKey('cni') &&
          '${value['cni'] ?? ''}'.trim().isNotEmpty) {
        return true;
      }
      if (value['draft'] is Map && _hasCni(value['draft'])) return true;
      if (value['dossier'] != null && _hasCni(value['dossier'])) return true;
    }
    return false;
  }

  /// Réécrit les caches dossiers déjà présents s'ils contiennent encore un n°.
  static Future<void> scrubStoredDossierCni() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys().toList()) {
        if (k.startsWith('producer_record_cache_')) {
          final raw = await prefs.getSealed(k);
          if (raw == null) continue;
          final decoded = jsonDecode(raw);
          if (decoded is! Map || !_hasCni(decoded['values'])) continue;
          await prefs.setSealed(
              k,
              jsonEncode({
                ...decoded,
                'values': withoutCni(decoded['values']),
              }));
          continue;
        }
        if (!k.startsWith('read_cache_tech_dossier')) continue;
        final raw = await prefs.getSealed(k);
        if (raw == null) continue;
        final decoded = jsonDecode(raw);
        if (!_hasCni(decoded)) continue;
        await prefs.setSealed(k, jsonEncode(withoutCni(decoded)));
      }
    } catch (e) {
      debugPrint('[ERROR][ReadCache.scrubStoredDossierCni] $e');
    }
  }
}
