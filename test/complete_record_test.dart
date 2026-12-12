import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/modules/tech/complete_record_sheet.dart';

void main() {
  test('Une fiche non remplie dit ce qui manque', () {
    expect(
        missingRecordFields({'cniMasked': '', 'village': 'Mboro', 'age': null}),
        ['CNI', 'téléphone', 'âge']);
    expect(
        missingRecordFields({
          'cniMasked': '•••12',
          'phoneMasked': '77 •• 12',
          'village': 'Mboro',
          'birthDate': '1990-01-01'
        }),
        isEmpty);
  });
}
