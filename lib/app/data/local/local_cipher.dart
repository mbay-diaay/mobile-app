import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:encrypt/encrypt.dart' as enc;

import '../../services/secure_storage.dart';

/// Chiffrement local AES-256-GCM des données personnelles stockées sur le téléphone (fiches, ventes, file d'envoi).
///
/// La clé (32 octets tirés au hasard) est créée au premier lancement et gardée dans le stockage sécurisé du téléphone
/// (Keychain iOS, Keystore Android) : elle ne quitte jamais l'appareil. Une valeur chiffrée commence par `enc1:` ; une
/// ancienne valeur en clair (avant ce chiffrement) se lit encore et se chiffre à la prochaine écriture.
abstract final class LocalCipher {
  static const _keyName = 'local_db_key_v1';
  static const prefix = 'enc1:';
  static enc.Encrypter? _encrypter;

  /// Charge (ou crée) la clé. À appeler avant d'ouvrir la base. Sans appel (tests), les valeurs restent en clair.
  static Future<void> init(
      [AppSecureStorage storage = appSecureStorage]) async {
    var stored = await storage.read(key: _keyName);
    if (stored == null || base64Decode(stored).length != 32) {
      final random = Random.secure();
      final bytes = Uint8List.fromList(
        List<int>.generate(32, (_) => random.nextInt(256)),
      );
      stored = base64Encode(bytes);
      await storage.write(key: _keyName, value: stored);
    }
    useKey(base64Decode(stored));
  }

  /// Fixe la clé (32 octets) : utilisé par [init] et par les tests.
  static void useKey(List<int> keyBytes) {
    _encrypter = enc.Encrypter(
      enc.AES(enc.Key(Uint8List.fromList(keyBytes)), mode: enc.AESMode.gcm),
    );
  }

  /// Retire la clé (tests) : les valeurs repassent en clair.
  static void reset() => _encrypter = null;

  static bool get ready => _encrypter != null;

  static bool isSealed(String value) => value.startsWith(prefix);

  /// Chiffre [plain] ; sans clé, ou si déjà chiffré, la valeur est rendue telle quelle.
  static String seal(String plain) {
    final encrypter = _encrypter;
    if (encrypter == null || plain.isEmpty || isSealed(plain)) return plain;
    final iv = enc.IV.fromSecureRandom(12);
    final encrypted = encrypter.encryptBytes(utf8.encode(plain), iv: iv);
    return '$prefix${base64Encode([...iv.bytes, ...encrypted.bytes])}';
  }

  /// Déchiffre une valeur ; une valeur en clair (ancienne) ou illisible est rendue telle quelle.
  static String open(String stored) {
    final encrypter = _encrypter;
    if (encrypter == null || !isSealed(stored)) return stored;
    try {
      final raw = base64Decode(stored.substring(prefix.length));
      final iv = enc.IV(Uint8List.fromList(raw.sublist(0, 12)));
      final clear = encrypter.decryptBytes(
        enc.Encrypted(Uint8List.fromList(raw.sublist(12))),
        iv: iv,
      );
      return utf8.decode(clear);
    } catch (_) {
      // Clé perdue ou valeur abîmée : on ne montre pas du charabia à l'écran.
      return '';
    }
  }
}

/// Colonne texte chiffrée : le reste de l'application lit et écrit du texte clair.
class EncryptedText extends TypeConverter<String, String> {
  const EncryptedText();

  @override
  String fromSql(String fromDb) => LocalCipher.open(fromDb);

  @override
  String toSql(String value) => LocalCipher.seal(value);
}
