// Durées semis vers récolte, et date de récolte proposée.

/// Durée type en mois, selon la culture. `null` si la durée est inconnue.
int? harvestMonthsForCrop(String crop) {
  final n = crop.trim().toLowerCase();
  if (n.isEmpty) return null;
  const table = <String, int>{
    'oignon': 4,
    'tomate': 3,
    'carotte': 3,
    'chou pommé': 3,
    'chou': 3,
    'aubergine': 4,
    'laitue': 2,
    'pomme de terre': 3,
    'piment': 3,
    'poivron': 3,
    'haricot vert': 2,
    'concombre': 2,
    'courgette': 2,
    'gombo': 3,
    'melon': 3,
    'pastèque': 3,
    'manioc': 10,
    'patate douce': 4,
    'navet': 2,
    'betterave': 3,
    'jaxatu': 3,
  };
  if (table.containsKey(n)) return table[n]!;
  for (final e in table.entries) {
    if (n.contains(e.key)) return e.value;
  }
  return null;
}

/// Ajoute [months] mois calendaires, en gardant le dernier jour du mois si besoin.
DateTime addCalendarMonths(DateTime d, int months) {
  final total = d.month - 1 + months;
  final y = d.year + total ~/ 12;
  final m = total % 12 + 1;
  final last = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, d.day > last ? last : d.day);
}

/// Date de récolte proposée : date de semis + durée de production de la culture.
/// `null` si la durée de la culture n'est pas connue.
DateTime? estimateHarvestDate(DateTime sowing, String crop) {
  final months = harvestMonthsForCrop(crop);
  if (months == null) return null;
  return addCalendarMonths(sowing, months);
}

String isoDayCycle(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
