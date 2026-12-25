import 'space_data.dart';

/// Filtre charges / ventes par culture. `null` ou vide = Total (tout).
bool cropMatches(String crop, String? filter) {
  if (filter == null || filter.trim().isEmpty) return true;
  return crop.trim().toLowerCase() == filter.trim().toLowerCase();
}

List<Expense> expensesForCrop(Iterable<Expense> all, String? crop) => [
      for (final e in all)
        if (cropMatches(e.crop, crop)) e
    ];

List<Sale> salesForCrop(Iterable<Sale> all, String? crop) => [
      for (final s in all)
        if (cropMatches(s.crop, crop)) s
    ];

int expensesTotalOf(Iterable<Expense> list) =>
    list.fold<int>(0, (s, e) => s + e.amount);

/// Recettes : ventes non refusees.
int salesRevenueOf(Iterable<Sale> list) => list
    .where((s) => s.state != SaleState.refused)
    .fold<int>(0, (s, x) => s + x.total);

int salesPaidOf(Iterable<Sale> list) => list
    .where((s) => s.state == SaleState.validated)
    .fold<int>(0, (s, x) => s + x.paid);

/// Marge = recettes (ventes non refusees) moins charges.
int operatingMarginOf(Iterable<Expense> expenses, Iterable<Sale> sales) =>
    salesRevenueOf(sales) - expensesTotalOf(expenses);

/// Cultures presentes dans les charges et les ventes, triees.
List<String> cropsInMoney(Iterable<Expense> expenses, Iterable<Sale> sales) {
  final set = <String>{};
  for (final e in expenses) {
    if (e.crop.trim().isNotEmpty) set.add(e.crop.trim());
  }
  for (final s in sales) {
    if (s.crop.trim().isNotEmpty) set.add(s.crop.trim());
  }
  final out = set.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return out;
}
