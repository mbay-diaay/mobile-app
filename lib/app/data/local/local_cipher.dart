import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/foundation.dart' show debugPrint;

import '../../services/secure_storage.dart';

/// Chiffrement local AES-256 des données personnelles stockées sur le téléphone (fiches, ventes, file d'envoi, photos).
///
/// La clé (32 octets tirés au hasard) est créée au premier lancement et gardée dans le stockage sécurisé du téléphone
/// (Keychain iOS, Keystore Android) : elle ne quitte jamais l'appareil. Une valeur chiffrée commence par `enc2:` ; une
/// ancienne valeur en clair (avant ce chiffrement) se lit encore et se chiffre à la prochaine écriture.
///
/// Format `enc2` : AES-256-CTR, puis HMAC-SHA256 du tout (une valeur modifiée ou d'une autre clé est refusée).
/// Le premier format, `enc1` (AES-GCM), se lit encore : trop lent en Dart pour une photo ou un gros annuaire.
abstract final class LocalCipher {
  static const _keyName = 'local_db_key_v1';
  static const prefix = 'enc2:';
  static const _oldPrefix = 'enc1:';

  /// Motif SQL `LIKE` des valeurs chiffrées, tous formats.
  static const sqlPattern = 'enc_:%';
  static const _ivLength = 16;
  static const _macLength = 32;

  static _Keys? _keys;

  /// Clé en mémoire, pour chiffrer un gros contenu hors du fil d'affichage.
  static List<int>? get keyBytes => _keys?.master;

  /// Charge (ou crée) la clé. À appeler avant d'ouvrir la base. Sans appel (tests), les valeurs restent en clair.
  ///
  /// Une nouvelle clé n'est créée que si le téléphone répond qu'il n'y en a pas. S'il ne répond pas, on n'écrase rien :
  /// l'application démarre sans clé et relit la bonne au prochain lancement.
  static Future<void> init(
      [AppSecureStorage storage = appSecureStorage]) async {
    String? stored;
    for (var attempt = 1;; attempt++) {
      try {
        stored = await storage.readOrThrow(key: _keyName);
        break;
      } catch (e) {
        debugPrint('[ERROR][LocalCipher.init] essai $attempt : $e');
        if (attempt == 3) return;
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    if (stored == null || !_isKey(stored)) {
      final random = Random.secure();
      final bytes = Uint8List.fromList(
        List<int>.generate(32, (_) => random.nextInt(256)),
      );
      stored = base64Encode(bytes);
      await storage.write(key: _keyName, value: stored);
    }
    useKey(base64Decode(stored));
  }

  static bool _isKey(String stored) {
    try {
      return base64Decode(stored).length == 32;
    } catch (_) {
      return false;
    }
  }

  /// Fixe la clé (32 octets) : utilisé par [init] et par les tests.
  static void useKey(List<int> keyBytes) => _keys = _Keys(keyBytes);

  /// Retire la clé (tests) : les valeurs repassent en clair.
  static void reset() => _keys = null;

  static bool get ready => _keys != null;

  static bool isSealed(String value) =>
      value.startsWith(prefix) || value.startsWith(_oldPrefix);

  /// Chiffre [plain] ; sans clé, ou si déjà chiffré, la valeur est rendue telle quelle.
  static String seal(String plain) {
    if (_keys == null || plain.isEmpty || isSealed(plain)) return plain;
    return '$prefix${base64Encode(sealBytes(utf8.encode(plain)))}';
  }

  /// Déchiffre une valeur ; une valeur en clair (ancienne) est rendue telle quelle, une valeur illisible est vide.
  static String open(String stored) {
    if (!isSealed(stored)) return stored;
    final keys = _keys;
    if (keys == null) return '';
    try {
      final raw = base64Decode(stored.substring(prefix.length));
      final clear =
          stored.startsWith(_oldPrefix) ? _openOld(keys, raw) : openBytes(raw);
      return clear == null ? '' : utf8.decode(clear);
    } catch (_) {
      // Clé perdue ou valeur abîmée : on ne montre pas du charabia à l'écran.
      return '';
    }
  }

  /// Chiffre des octets (photo) : IV, contenu, puis signature. La clé doit être chargée.
  static Uint8List sealBytes(List<int> plain) {
    final keys = _keys!;
    final iv = enc.IV.fromSecureRandom(_ivLength);
    final body = keys.stream.encryptBytes(plain, iv: iv).bytes;
    final signed = Uint8List(_ivLength + body.length)
      ..setAll(0, iv.bytes)
      ..setAll(_ivLength, body);
    final mac = keys.sign(signed);
    return Uint8List(signed.length + _macLength)
      ..setAll(0, signed)
      ..setAll(signed.length, mac);
  }

  /// Relit [sealBytes]. `null` si la clé n'est pas la bonne ou le contenu abîmé.
  static Uint8List? openBytes(Uint8List sealed) {
    final keys = _keys;
    if (keys == null || sealed.length < _ivLength + _macLength) return null;
    final end = sealed.length - _macLength;
    final mac = keys.sign(Uint8List.sublistView(sealed, 0, end));
    var difference = 0;
    for (var i = 0; i < _macLength; i++) {
      difference |= mac[i] ^ sealed[end + i];
    }
    if (difference != 0) return null;
    return Uint8List.fromList(keys.stream.decryptBytes(
      enc.Encrypted(sealed.sublist(_ivLength, end)),
      iv: enc.IV(sealed.sublist(0, _ivLength)),
    ));
  }

  static List<int> _openOld(_Keys keys, Uint8List raw) =>
      keys.old.decryptBytes(enc.Encrypted(raw.sublist(12)),
          iv: enc.IV(raw.sublist(0, 12)));
}

/// Clés de travail tirées de la clé du téléphone : une pour chiffrer, une pour signer.
class _Keys {
  _Keys(List<int> bytes) : master = List<int>.unmodifiable(bytes);

  final List<int> master;

  Uint8List _derive(String use) =>
      Uint8List.fromList(Hmac(sha256, master).convert(utf8.encode(use)).bytes);

  late final stream = enc.Encrypter(enc.AES(enc.Key(_derive('mbay-enc2')),
      mode: enc.AESMode.sic, padding: null));
  late final _mac = Hmac(sha256, _derive('mbay-mac2'));
  late final old = enc.Encrypter(
      enc.AES(enc.Key(Uint8List.fromList(master)), mode: enc.AESMode.gcm));

  List<int> sign(List<int> bytes) => _mac.convert(bytes).bytes;
}

/// Colonne texte chiffrée : le reste de l'application lit et écrit du texte clair.
class EncryptedText extends TypeConverter<String, String> {
  const EncryptedText();

  @override
  String fromSql(String fromDb) => LocalCipher.open(fromDb);

  @override
  String toSql(String value) => LocalCipher.seal(value);
}

/// Coordonnée chiffrée. Lit aussi les anciennes valeurs en nombre ; `null` si illisible.
class EncryptedCoordinate extends TypeConverter<double?, String?> {
  const EncryptedCoordinate();

  @override
  double? fromSql(String? fromDb) =>
      fromDb == null ? null : double.tryParse(LocalCipher.open(fromDb));

  @override
  String? toSql(double? value) =>
      value == null ? null : LocalCipher.seal('$value');
}
