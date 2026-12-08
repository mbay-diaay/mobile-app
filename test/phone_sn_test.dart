import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/core/phone_sn.dart';

void main() {
  test('PhoneSn formate et valide un numéro SN', () {
    expect(PhoneSn.format('771234567'), '77 123 45 67');
    expect(PhoneSn.isValid('77 123 45 67'), isTrue);
    expect(PhoneSn.isValid('77 00 00 00'), isFalse);
    expect(PhoneSn.isValid('221771234567'), isTrue);
  });
}
