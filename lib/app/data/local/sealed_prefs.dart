import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_cipher.dart';

/// Préférences chiffrées : annuaire, fiches, dossiers, parcelles et identité
/// gardés pour l'usage hors ligne. Même clé que la base ([LocalCipher]).
extension SealedPrefs on SharedPreferences {
  /// Au-delà, le calcul se fait hors du fil d'affichage (gros annuaire).
  static const _heavy = 60000;

  Future<void> setSealed(String key, String value) async {
    final cipherKey = LocalCipher.keyBytes;
    final sealed = cipherKey != null && value.length > _heavy
        ? await compute(_sealWith, (cipherKey, value))
        : LocalCipher.seal(value);
    await setString(key, sealed);
  }

  /// Valeur en clair. `null` si absente ou illisible (clé perdue) : l'écran
  /// se comporte alors comme sans cache. Une ancienne valeur en clair se lit.
  Future<String?> getSealed(String key) async {
    final stored = getString(key);
    final cipherKey = LocalCipher.keyBytes;
    if (stored == null ||
        cipherKey == null ||
        stored.length <= _heavy ||
        !LocalCipher.isSealed(stored)) {
      return readSealed(key);
    }
    final plain = await compute(_openWith, (cipherKey, stored));
    return plain.isEmpty ? null : plain;
  }

  /// Lecture immédiate, pour les petites valeurs.
  String? readSealed(String key) {
    final stored = getString(key);
    if (stored == null || stored.isEmpty) return stored;
    final plain = LocalCipher.open(stored);
    return plain.isEmpty ? null : plain;
  }

  /// Chiffre ce qu'une ancienne version a laissé en clair. À lancer au
  /// démarrage, avant tout autre lecture ou écriture.
  Future<void> sealExistingPrefs() async {
    if (!LocalCipher.ready) return;
    for (final key in getKeys().toList()) {
      if (!_isPersonal(key)) continue;
      try {
        final stored = get(key);
        if (stored is! String ||
            stored.isEmpty ||
            LocalCipher.isSealed(stored)) {
          continue;
        }
        await setSealed(key, stored);
      } catch (e) {
        debugPrint('[ERROR][SealedPrefs.sealExisting] $key $e');
      }
    }
  }

  static const _names = {
    'account_email',
    'account_name',
    'producer_user_name',
    'producer_user_email',
    'producer_space.my_plots',
    'producer_space.my_crops',
  };

  static const _prefixes = [
    'producers_cache',
    'organisations_cache_',
    'producer_record_cache_',
    'producer_space_snapshot_v1',
    'producer_dossier_cache_v1',
    'read_cache_',
  ];

  static bool _isPersonal(String key) =>
      // Nom de la dernière clé lue, pas une donnée.
      key != 'producers_cache_last_key' &&
      (_names.contains(key) || _prefixes.any(key.startsWith));
}

String _sealWith((List<int>, String) job) {
  LocalCipher.useKey(job.$1);
  return LocalCipher.seal(job.$2);
}

String _openWith((List<int>, String) job) {
  LocalCipher.useKey(job.$1);
  return LocalCipher.open(job.$2);
}
