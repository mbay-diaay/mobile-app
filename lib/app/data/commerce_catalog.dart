/// Listes déroulantes métier (vente / charges / production) — hors ligne.
abstract final class CommerceCatalog {
  static const saleUnits = ['kg', 'sac', 'botte', 'caisse', 'L', 'pièce'];

  static const inputs = [
    'Engrais NPK',
    'Urée',
    'Fumure organique',
    'Pesticide',
    'Fongicide',
    'Herbicide',
    'Semences / plants',
    'Autre intrant',
  ];

  static const labor = [
    'Labour',
    'Semis / plantation',
    'Sarclage',
    'Irrigation',
    'Récolte',
    'Conditionnement',
    'Autre main-d’œuvre',
  ];

  static const otherExpenseDetails = [
    'Carburant',
    'Restaurant / repas',
    'Location véhicule',
    'Petit matériel',
    'Téléphone / crédit',
    'Autre (préciser)',
  ];

  /// Destinations hors vente (onglet Production).
  static const productionDestinations = [
    'Autoconsommation',
    'Transformation',
    'Perte',
  ];
}

/// Écriture commerce / production (mémoire + Drift LocalCommerce).
class CommerceEntry {
  CommerceEntry({
    required this.kind,
    required this.label,
    required this.producerName,
    required this.amount,
    required this.at,
    this.producerCode = '',
    this.qty = 0,
    this.unit = '',
    this.category = '',
  });

  /// `sale` | `expense` | `harvest` | `destination`
  final String kind;
  final String label;
  final String producerName;
  final String producerCode;
  final double amount;
  final double qty;
  final String unit;
  final String category;
  final DateTime at;
}
