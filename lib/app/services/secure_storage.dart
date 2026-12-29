import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../io/host_platform.dart';

/// Stockage secrets (PIN, jetons, installationId).
///
/// Sur **macOS debug**, le Keychain demande le mot de passe du Mac et, si on
/// annule (−128), casse le `flutter run`. On utilise alors SharedPreferences
/// (acceptable en local uniquement — pas pour une build release iOS/Android).
class AppSecureStorage {
  const AppSecureStorage();

  static const _secure = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  static bool get _macosDebugPrefs => kDebugMode && !kIsWeb && hostIsMacOS;

  Future<String?> read({required String key}) async {
    if (_macosDebugPrefs) return _prefsRead(key);
    try {
      return await _secure.read(key: key);
    } catch (e) {
      debugPrint('[WARN][AppSecureStorage.read] $e → prefs');
      return _prefsRead(key);
    }
  }

  /// Comme [read], mais signale un coffre qui ne répond pas au lieu de rendre
  /// `null` : « pas de valeur » et « pas de réponse » ne se confondent plus.
  Future<String?> readOrThrow({required String key}) async {
    if (_macosDebugPrefs) return _prefsRead(key);
    try {
      return await _secure.read(key: key) ?? await _prefsRead(key);
    } catch (e) {
      final fallback = await _prefsRead(key);
      if (fallback != null) return fallback;
      rethrow;
    }
  }

  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      await delete(key: key);
      return;
    }
    if (_macosDebugPrefs) {
      await _prefsWrite(key, value);
      return;
    }
    try {
      await _secure.write(key: key, value: value);
    } catch (e) {
      debugPrint('[WARN][AppSecureStorage.write] $e → prefs');
      await _prefsWrite(key, value);
    }
  }

  Future<void> delete({required String key}) async {
    if (_macosDebugPrefs) {
      await _prefsDelete(key);
      return;
    }
    try {
      await _secure.delete(key: key);
    } catch (e) {
      debugPrint('[WARN][AppSecureStorage.delete] $e → prefs');
      await _prefsDelete(key);
    }
  }

  Future<String?> _prefsRead(String key) async {
    final p = await SharedPreferences.getInstance();
    return p.getString('secure_$key');
  }

  Future<void> _prefsWrite(String key, String value) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('secure_$key', value);
  }

  Future<void> _prefsDelete(String key) async {
    final p = await SharedPreferences.getInstance();
    await p.remove('secure_$key');
  }
}

const appSecureStorage = AppSecureStorage();
