import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
      await (await SharedPreferences.getInstance())
          .setString(_key(name), jsonEncode(value));
    } catch (e) {
      debugPrint('[ERROR][ReadCache.save] $e');
    }
  }

  static Future<dynamic> load(String name) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key(name));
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
}
