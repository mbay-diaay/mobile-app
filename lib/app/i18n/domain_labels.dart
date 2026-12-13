import 'package:get/get.dart';

/// Séparateur UI (remplace les « · » typographiques).
const uiSep = ', ';

/// Jointure lisible sans middle-dot.
String uiJoin(Iterable<String> parts) =>
    parts.where((p) => p.trim().isNotEmpty).join(uiSep);

// ── Dates ────────────────────────────────────────────────────────────────────

const _dayKeys = [
  'date.monday',
  'date.tuesday',
  'date.wednesday',
  'date.thursday',
  'date.friday',
  'date.saturday',
  'date.sunday',
];

const _monthKeys = [
  'date.january',
  'date.february',
  'date.march',
  'date.april',
  'date.may',
  'date.june',
  'date.july',
  'date.august',
  'date.september',
  'date.october',
  'date.november',
  'date.december',
];

const _monthShortKeys = [
  'date.janShort',
  'date.febShort',
  'date.marShort',
  'date.aprShort',
  'date.mayShort',
  'date.junShort',
  'date.julShort',
  'date.augShort',
  'date.sepShort',
  'date.octShort',
  'date.novShort',
  'date.decShort',
];

/// « dimanche 13 décembre » / équivalent localisé.
String localizedLongDate(DateTime d) =>
    '${_dayKeys[d.weekday - 1].tr} ${d.day} ${_monthKeys[d.month - 1].tr}';

/// « 8 déc. 2026 » (année omise si année courante) ; Aujourd'hui / Hier.
String localizedDayLabel(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'date.today'.tr;
  if (diff == 1) return 'date.yesterday'.tr;
  final year = d.year == now.year ? '' : ' ${d.year}';
  return '${d.day} ${_monthShortKeys[d.month - 1].tr}$year';
}

/// « mars 2026 ».
String localizedMonthLabel(String? ym) {
  if (ym == null || ym.length < 7) return '—';
  final m = int.tryParse(ym.substring(5, 7)) ?? 0;
  if (m < 1 || m > 12) return ym;
  return '${_monthKeys[m - 1].tr} ${ym.substring(0, 4)}';
}

String localizedMonthName(int month) {
  if (month < 1 || month > 12) return '';
  return _monthKeys[month - 1].tr;
}

String localizedMonthShort(int month) {
  if (month < 1 || month > 12) return '';
  return _monthShortKeys[month - 1].tr;
}

// ── Catégories de charge (clés API) ──────────────────────────────────────────

String expenseCategoryLabel(String c) => switch (c) {
      'intrants' => 'cat.inputs'.tr,
      "main-d'œuvre" => 'cat.labor'.tr,
      'transport' => 'cat.transport'.tr,
      'irrigation' => 'cat.irrigation'.tr,
      'location de matériel' => 'cat.equipmentRental'.tr,
      'foncier' => 'cat.land'.tr,
      'amortissement' => 'cat.depreciation'.tr,
      'frais financiers' => 'cat.financeFees'.tr,
      _ => 'cat.other'.tr,
    };

String saleChannelLabel(String c) => switch (c) {
      'local' => 'channel.local'.tr,
      'bana-bana' => 'channel.bana'.tr,
      'coopérative' => 'channel.coop'.tr,
      'export' => 'channel.export'.tr,
      '' => '—',
      'autre' => 'cat.other'.tr,
      _ => c[0].toUpperCase() + c.substring(1),
    };

String saleStateLabel(String state) => switch (state) {
      'pending' || 'à valider' => 'sale.pending'.tr,
      'refused' || 'refusée' => 'sale.refused'.tr,
      _ => 'sale.validated'.tr,
    };

// ── Cultures connues (catalogue UI) ──────────────────────────────────────────

const _cropKeys = {
  'oignon': 'crop.onion',
  'tomate': 'crop.tomato',
  'pomme de terre': 'crop.potato',
  'carotte': 'crop.carrot',
  'chou': 'crop.cabbage',
  'chou pommé': 'crop.cabbage',
  'piment': 'crop.pepper',
  'aubergine': 'crop.eggplant',
  'navet': 'crop.turnip',
  'poivron': 'crop.bellPepper',
  'laitue': 'crop.lettuce',
  'patate douce': 'crop.sweetPotato',
  'gombo': 'crop.okra',
  'betterave': 'crop.beet',
  'concombre': 'crop.cucumber',
  'courgette': 'crop.zucchini',
  'haricot vert': 'crop.greenBean',
  'jaxatu': 'crop.jaxatu',
  'manioc': 'crop.cassava',
  'melon': 'crop.melon',
  'pastèque': 'crop.watermelon',
};

/// Libellé affiché d'une culture. Texte libre inconnu → inchangé (contenu brut).
String cropLabel(String crop) {
  final raw = crop.trim();
  if (raw.isEmpty) return raw;
  final key = _cropKeys[raw.toLowerCase()];
  return key?.tr ?? raw;
}

/// Titre libre (seed API) : on retire seulement le marqueur « (seed) » d'affichage.
String displayFreeLabel(String label) {
  final t = label.trim();
  if (t.isEmpty) return t;
  return t
      .replaceAll(RegExp(r'\s*\(seed\)\s*$', caseSensitive: false), '')
      .trim();
}

// ── Champs fiche ─────────────────────────────────────────────────────────────

String ficheFieldLabel(String f) => switch (f) {
      'cni' => 'field.cni'.tr,
      'phone' => 'field.phone'.tr,
      'age' => 'field.age'.tr,
      'village' => 'field.village'.tr,
      'orgId' => 'field.org'.tr,
      'firstName' => 'field.firstName'.tr,
      'lastName' => 'field.lastName'.tr,
      'birthDate' => 'field.birthDate'.tr,
      _ => f,
    };
