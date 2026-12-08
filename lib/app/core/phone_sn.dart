/// Téléphone sénégalais (aligné front web Q-17) : 9 chiffres 70/75/76/77/78.
abstract final class PhoneSn {
  static final _re = RegExp(r'^7[05678]\d{7}$');

  /// Chiffres nationaux (sans 221), max 9.
  static String digits(String raw) {
    var d = raw.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('221') && d.length >= 12) d = d.substring(3);
    if (d.length > 9) d = d.substring(0, 9);
    return d;
  }

  /// Affichage « 77 123 45 67 » pendant la saisie.
  static String format(String raw) {
    final d = digits(raw);
    final groups = <String>[
      if (d.isNotEmpty) d.substring(0, d.length < 2 ? d.length : 2),
      if (d.length > 2) d.substring(2, d.length < 5 ? d.length : 5),
      if (d.length > 5) d.substring(5, d.length < 7 ? d.length : 7),
      if (d.length > 7) d.substring(7, d.length < 9 ? d.length : 9),
    ];
    return groups.join(' ');
  }

  static bool isValid(String raw) => _re.hasMatch(digits(raw));

  /// Valeur à envoyer à l’API (format groupé).
  static String forApi(String raw) => format(raw);
}
