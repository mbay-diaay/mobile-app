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
    expect(sealed.startsWith('enc1:'), isTrue);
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
}
