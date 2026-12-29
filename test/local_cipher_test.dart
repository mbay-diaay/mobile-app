import 'dart:convert';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/data/local/local_cipher.dart';

void main() {
  tearDown(LocalCipher.reset);

  test('sans clé, les valeurs restent en clair', () {
    expect(LocalCipher.seal('Awa'), 'Awa');
    expect(LocalCipher.open('Awa'), 'Awa');
  });

  test('chiffre puis déchiffre avec une clé de 32 octets', () {
    LocalCipher.useKey(List<int>.generate(32, (i) => i));
    final sealed = LocalCipher.seal('Awa Diop 77 000 00 00');
    expect(sealed.startsWith('enc2:'), isTrue);
    expect(sealed.contains('Awa'), isFalse);
    expect(LocalCipher.open(sealed), 'Awa Diop 77 000 00 00');
  });

  test('deux chiffrements du même texte sont différents (IV aléatoire)', () {
    LocalCipher.useKey(List<int>.generate(32, (i) => i));
    expect(LocalCipher.seal('Awa'), isNot(LocalCipher.seal('Awa')));
  });

  test('une ancienne valeur en clair se lit encore', () {
    LocalCipher.useKey(List<int>.generate(32, (i) => i));
    expect(LocalCipher.open('Moussa'), 'Moussa');
  });

  test('ne rechiffre pas une valeur déjà chiffrée', () {
    LocalCipher.useKey(List<int>.generate(32, (i) => i));
    final sealed = LocalCipher.seal('Awa');
    expect(LocalCipher.seal(sealed), sealed);
  });

  test('une autre clé ne lit pas la valeur', () {
    LocalCipher.useKey(List<int>.generate(32, (i) => i));
    final sealed = LocalCipher.seal('Awa');
    LocalCipher.useKey(List<int>.generate(32, (i) => i + 1));
    expect(LocalCipher.open(sealed), '');
  });

  test('une valeur vide reste vide', () {
    LocalCipher.useKey(List<int>.generate(32, (i) => i));
    expect(LocalCipher.seal(''), '');
  });

  test('premier format (enc1, AES-GCM) : se lit encore', () {
    final key = List<int>.generate(32, (i) => i);
    final iv = enc.IV.fromSecureRandom(12);
    final old = enc.Encrypter(
            enc.AES(enc.Key(Uint8List.fromList(key)), mode: enc.AESMode.gcm))
        .encryptBytes(utf8.encode('Awa Diop'), iv: iv);
    final stored = 'enc1:${base64Encode([...iv.bytes, ...old.bytes])}';
    LocalCipher.useKey(key);
    expect(LocalCipher.open(stored), 'Awa Diop');
    expect(LocalCipher.isSealed(stored), isTrue);
  });

  test('une valeur modifiée est refusée', () {
    LocalCipher.useKey(List<int>.generate(32, (i) => i));
    final sealed = LocalCipher.sealBytes([1, 2, 3, 4]);
    expect(LocalCipher.openBytes(sealed), [1, 2, 3, 4]);
    for (final at in [0, 17, sealed.length - 1]) {
      final altered = Uint8List.fromList(sealed)..[at] ^= 1;
      expect(LocalCipher.openBytes(altered), isNull);
    }
  });
}
