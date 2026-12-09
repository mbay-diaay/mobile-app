import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_colors.dart';

/// Catalogue d’affichage espace producteur (aperçu / seed / local en attendant l’API).
class ProducerPlotInfo {
  const ProducerPlotInfo({
    required this.code,
    required this.crop,
    required this.ha,
    required this.campaign,
    required this.village,
    required this.status,
    required this.statusBg,
    required this.statusFg,
    this.declaredHa,
    this.lat,
    this.lng,
  });

  final String code;
  final String crop;
  final double ha;
  final String campaign;
  final String village;
  final String status;
  final Color statusBg;
  final Color statusFg;
  final double? declaredHa;
  /// Centroïde démo (Niayes) — null = pas de GPS.
  final double? lat;
  final double? lng;

  bool get hasGps => lat != null && lng != null;

  String get haLabel => '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha';
  String get declaredLabel {
    final d = declaredHa ?? ha * 1.05;
    return '${d.toStringAsFixed(2).replaceAll('.', ',')} ha';
  }
}

/// Point carte parcelle (seed ou API).
class ProducerPlotMapPoint {
  const ProducerPlotMapPoint({
    required this.code,
    required this.label,
    required this.lat,
    required this.lng,
    this.village,
    this.ha,
  });

  final String code;
  final String label;
  final double lat;
  final double lng;
  final String? village;
  final double? ha;
}

/// Agrégat finances par culture (charges / CA).
class ProducerCropFinanceRow {
  const ProducerCropFinanceRow({
    required this.crop,
    required this.expensesFcfa,
    required this.revenueValidatedFcfa,
    required this.revenuePendingFcfa,
    this.campaign,
  });

  final String crop;
  final int expensesFcfa;
  final int revenueValidatedFcfa;
  final int revenuePendingFcfa;
  final String? campaign;

  int get netFcfa =>
      revenueValidatedFcfa - expensesFcfa;
}

class ProducerEventInfo {
  const ProducerEventInfo({
    required this.title,
    required this.when,
    required this.status,
    this.plotCode,
  });

  final String title;
  final String when;

  /// done | now | soon
  final String status;
  final String? plotCode;
}

class ProducerAlertInfo {
  const ProducerAlertInfo({
    required this.icon,
    required this.title,
    required this.sub,
    required this.tint,
    required this.ink,
  });

  final IconData icon;
  final String title;
  final String sub;
  final Color tint;
  final Color ink;
}

/// Stade du cycle cultural (trame SAP locale / seed).
class ProducerCropSapStage {
  const ProducerCropSapStage({
    required this.id,
    required this.label,
    this.done = false,
    this.current = false,
  });

  final String id;
  final String label;
  final bool done;
  final bool current;
}

class ProducerCropExpensePoint {
  const ProducerCropExpensePoint({
    required this.label,
    required this.when,
    required this.amountFcfa,
    required this.category,
  });

  final String label;
  final String when;
  final int amountFcfa;
  final String category;
}

class ProducerCropSalePoint {
  const ProducerCropSalePoint({
    required this.when,
    required this.qtyKg,
    required this.amountFcfa,
    required this.status,
  });

  final String when;
  final double qtyKg;
  final int amountFcfa;

  /// validée | a_valider | refusée
  final String status;
}

/// Fiche culture enrichie (seed) — SAP, phyto, récolte, charges, CA.
class ProducerCropDetail {
  const ProducerCropDetail({
    required this.crop,
    required this.plotCode,
    required this.ha,
    required this.campaign,
    required this.village,
    required this.statusLabel,
    required this.sapStages,
    required this.phytoStatus,
    required this.phytoNote,
    this.harvestedKg,
    this.expectedKg,
    this.expenses = const [],
    this.sales = const [],
  });

  final String crop;
  final String plotCode;
  final double ha;
  final String campaign;
  final String village;
  final String statusLabel;
  final List<ProducerCropSapStage> sapStages;
  final String phytoStatus;
  final String phytoNote;
  final double? harvestedKg;
  final double? expectedKg;
  final List<ProducerCropExpensePoint> expenses;
  final List<ProducerCropSalePoint> sales;

  String get primaryCrop => crop.split(',').first.trim();

  ProducerCropSapStage? get currentSap {
    for (final s in sapStages) {
      if (s.current) return s;
    }
    return sapStages.isEmpty ? null : sapStages.last;
  }

  int get expensesTotalFcfa =>
      expenses.fold<int>(0, (n, e) => n + e.amountFcfa);

  int get revenueFcfa => sales
      .where((s) => s.status == 'validée' || s.status == 'validee')
      .fold<int>(0, (n, s) => n + s.amountFcfa);

  int get revenuePendingFcfa => sales
      .where((s) => s.status == 'a_valider' || s.status == 'pending')
      .fold<int>(0, (n, s) => n + s.amountFcfa);
}

class ProducerCatalog {
  ProducerCatalog._();

  static const plots = [
    ProducerPlotInfo(
      code: 'PA-0006',
      crop: 'Carotte, Aubergine',
      ha: 0.43,
      campaign: '2025-2026',
      village: 'Mboro',
      status: 'Relevée',
      statusBg: AppColors.blueSoft,
      statusFg: AppColors.blueInk,
      lat: 15.1482,
      lng: -16.9614,
    ),
    ProducerPlotInfo(
      code: 'PA-0012',
      crop: 'Oignon',
      ha: 0.28,
      campaign: '2025-2026',
      village: 'Mboro',
      status: 'Cultures OK',
      statusBg: AppColors.sage,
      statusFg: AppColors.forest,
      lat: 15.1426,
      lng: -16.9548,
    ),
    ProducerPlotInfo(
      code: 'PA-0018',
      crop: 'Chou',
      ha: 0.15,
      campaign: '2025-2026',
      village: 'Kayar',
      status: 'À compléter',
      statusBg: AppColors.amberIconBg,
      statusFg: AppColors.amberInk,
      lat: 14.9214,
      lng: -17.1186,
    ),
  ];

  static const events = [
    ProducerEventInfo(
      title: 'Semis oignon · PA-0012',
      when: '12 nov. 2025',
      status: 'done',
      plotCode: 'PA-0012',
    ),
    ProducerEventInfo(
      title: 'Traitement mildiou · PA-0012',
      when: 'Cette semaine',
      status: 'now',
      plotCode: 'PA-0012',
    ),
    ProducerEventInfo(
      title: 'Récolte chou · PA-0018',
      when: 'Début déc.',
      status: 'soon',
      plotCode: 'PA-0018',
    ),
    ProducerEventInfo(
      title: 'Assemblée SCOOP · Mboro',
      when: '28 nov. 2025',
      status: 'soon',
    ),
  ];

  static const alerts = [
    ProducerAlertInfo(
      icon: Symbols.water_drop_rounded,
      title: 'Irrigation · PA-0006',
      sub: 'Prochain passage recommandé cette semaine',
      tint: AppColors.blueSoft,
      ink: AppColors.blueInk,
    ),
    ProducerAlertInfo(
      icon: Symbols.agriculture_rounded,
      title: 'Récolte oignon approche',
      sub: 'Fenêtre estimée : début décembre',
      tint: AppColors.lime,
      ink: AppColors.forest,
    ),
    ProducerAlertInfo(
      icon: Symbols.edit_note_rounded,
      title: 'Cultures à déclarer · PA-0018',
      sub: 'Le technicien a relevé la parcelle — complétez avec votre SCOOP.',
      tint: AppColors.amberIconBg,
      ink: AppColors.amberInk,
    ),
  ];

  /// Fiches culture démo (une par parcelle / culture en cours).
  static const cropDetails = <ProducerCropDetail>[
    ProducerCropDetail(
      crop: 'Carotte, Aubergine',
      plotCode: 'PA-0006',
      ha: 0.43,
      campaign: '2025-2026',
      village: 'Mboro',
      statusLabel: 'Relevée',
      sapStages: [
        ProducerCropSapStage(id: 'semis', label: 'Semis', done: true),
        ProducerCropSapStage(id: 'levee', label: 'Levée', done: true),
        ProducerCropSapStage(
            id: 'croissance', label: 'Croissance', done: true, current: true),
        ProducerCropSapStage(id: 'floraison', label: 'Floraison'),
        ProducerCropSapStage(id: 'fructification', label: 'Fructification'),
        ProducerCropSapStage(id: 'recolte', label: 'Récolte'),
      ],
      phytoStatus: 'a_surveiller',
      phytoNote:
          'Irrigation à renforcer ; aucun traitement fongicide récent sur carotte.',
      harvestedKg: null,
      expectedKg: 4200,
      expenses: [
        ProducerCropExpensePoint(
          label: 'Semences carotte',
          when: '8 oct. 2025',
          amountFcfa: 45000,
          category: 'intrants',
        ),
        ProducerCropExpensePoint(
          label: 'Irrigation goutte-à-goutte',
          when: '22 oct. 2025',
          amountFcfa: 28000,
          category: 'irrigation',
        ),
        ProducerCropExpensePoint(
          label: 'Main-d’œuvre binage',
          when: '15 nov. 2025',
          amountFcfa: 35000,
          category: "main-d'œuvre",
        ),
      ],
      sales: [
        ProducerCropSalePoint(
          when: '28 nov. 2025',
          qtyKg: 320,
          amountFcfa: 128000,
          status: 'a_valider',
        ),
      ],
    ),
    ProducerCropDetail(
      crop: 'Oignon',
      plotCode: 'PA-0012',
      ha: 0.28,
      campaign: '2025-2026',
      village: 'Mboro',
      statusLabel: 'Cultures OK',
      sapStages: [
        ProducerCropSapStage(id: 'semis', label: 'Semis', done: true),
        ProducerCropSapStage(id: 'levee', label: 'Levée', done: true),
        ProducerCropSapStage(id: 'croissance', label: 'Croissance', done: true),
        ProducerCropSapStage(
            id: 'floraison', label: 'Bulbaison', done: true, current: true),
        ProducerCropSapStage(id: 'fructification', label: 'Maturation'),
        ProducerCropSapStage(id: 'recolte', label: 'Récolte'),
      ],
      phytoStatus: 'traite',
      phytoNote:
          'Traitement mildiou effectué cette semaine — observation 7 jours.',
      harvestedKg: null,
      expectedKg: 5600,
      expenses: [
        ProducerCropExpensePoint(
          label: 'Plants oignon',
          when: '12 nov. 2025',
          amountFcfa: 62000,
          category: 'intrants',
        ),
        ProducerCropExpensePoint(
          label: 'Fongicide mildiou',
          when: 'Cette semaine',
          amountFcfa: 18500,
          category: 'intrants',
        ),
        ProducerCropExpensePoint(
          label: 'Transport plants',
          when: '12 nov. 2025',
          amountFcfa: 8000,
          category: 'transport',
        ),
      ],
      sales: [
        ProducerCropSalePoint(
          when: '5 déc. 2025',
          qtyKg: 850,
          amountFcfa: 382500,
          status: 'validée',
        ),
        ProducerCropSalePoint(
          when: '8 déc. 2025',
          qtyKg: 400,
          amountFcfa: 176000,
          status: 'a_valider',
        ),
      ],
    ),
    ProducerCropDetail(
      crop: 'Chou',
      plotCode: 'PA-0018',
      ha: 0.15,
      campaign: '2025-2026',
      village: 'Kayar',
      statusLabel: 'À compléter',
      sapStages: [
        ProducerCropSapStage(id: 'semis', label: 'Semis', done: true),
        ProducerCropSapStage(id: 'levee', label: 'Levée', done: true),
        ProducerCropSapStage(id: 'croissance', label: 'Croissance', done: true),
        ProducerCropSapStage(id: 'floraison', label: 'Pommaison', done: true),
        ProducerCropSapStage(
            id: 'fructification',
            label: 'Maturation',
            done: true,
            current: true),
        ProducerCropSapStage(id: 'recolte', label: 'Récolte'),
      ],
      phytoStatus: 'sain',
      phytoNote: 'Aucun signalement — culture saine à ce jour.',
      harvestedKg: 180,
      expectedKg: 2100,
      expenses: [
        ProducerCropExpensePoint(
          label: 'Plants chou',
          when: '20 sept. 2025',
          amountFcfa: 22000,
          category: 'intrants',
        ),
        ProducerCropExpensePoint(
          label: 'Engrais de fond',
          when: '5 oct. 2025',
          amountFcfa: 15000,
          category: 'intrants',
        ),
      ],
      sales: [
        ProducerCropSalePoint(
          when: '2 déc. 2025',
          qtyKg: 180,
          amountFcfa: 54000,
          status: 'validée',
        ),
        ProducerCropSalePoint(
          when: '4 déc. 2025',
          qtyKg: 220,
          amountFcfa: 66000,
          status: 'validée',
        ),
      ],
    ),
  ];

  static double get totalHa => plots.fold<double>(0, (n, p) => n + p.ha);

  /// Points GPS démo pour la carte producteur.
  static List<ProducerPlotMapPoint> get plotMapPoints => [
        for (final p in plots)
          if (p.hasGps)
            ProducerPlotMapPoint(
              code: p.code,
              label: p.crop,
              lat: p.lat!,
              lng: p.lng!,
              village: p.village,
              ha: p.ha,
            ),
      ];

  /// Finances seed agrégées par culture (cohérent avec les fiches).
  static List<ProducerCropFinanceRow> get financeByCrop => [
        for (final d in cropDetails)
          ProducerCropFinanceRow(
            crop: d.crop,
            expensesFcfa: d.expensesTotalFcfa,
            revenueValidatedFcfa: d.revenueFcfa,
            revenuePendingFcfa: d.revenuePendingFcfa,
            campaign: d.campaign,
          ),
      ];

  static int get demoExpensesFcfa =>
      financeByCrop.fold<int>(0, (n, r) => n + r.expensesFcfa);

  static int get demoRevenueValidatedFcfa =>
      financeByCrop.fold<int>(0, (n, r) => n + r.revenueValidatedFcfa);

  static int get demoRevenuePendingFcfa =>
      financeByCrop.fold<int>(0, (n, r) => n + r.revenuePendingFcfa);

  /// Chiffre d’affaires démo (FCFA) — ventes validées.
  static int get demoRevenueFcfa => demoRevenueValidatedFcfa;

  static String get demoCampaignLabel => '2025-2026';

  static String get mainCrop =>
      plots.isEmpty ? '—' : plots.first.crop.split(',').first.trim();

  /// Lignes « cultures en cours » (une entrée par parcelle / culture).
  static List<({String crop, String plot, double ha, String status})>
      get cropsInProgress => [
            for (final p in plots)
              (
                crop: p.crop,
                plot: p.code,
                ha: p.ha,
                status: p.status,
              ),
          ];

  static ProducerCropDetail? cropDetailFor({
    String? plotCode,
    String? crop,
  }) {
    final code = plotCode?.trim();
    final name = crop?.trim().toLowerCase();
    if (code != null && code.isNotEmpty) {
      for (final d in cropDetails) {
        if (d.plotCode == code) return d;
      }
    }
    if (name != null && name.isNotEmpty) {
      for (final d in cropDetails) {
        if (d.crop.toLowerCase() == name ||
            d.primaryCrop.toLowerCase() == name) {
          return d;
        }
      }
      for (final d in cropDetails) {
        if (d.crop.toLowerCase().contains(name) ||
            name.contains(d.primaryCrop.toLowerCase())) {
          return d;
        }
      }
    }
    return null;
  }

  /// Trame SAP générique (6 stades) — utile hors seed / API sans stade.
  static List<ProducerCropSapStage> defaultSapStages({int currentIndex = 2}) {
    const labels = [
      ('semis', 'Semis'),
      ('levee', 'Levée'),
      ('croissance', 'Croissance'),
      ('floraison', 'Floraison'),
      ('fructification', 'Fructification'),
      ('recolte', 'Récolte'),
    ];
    final i = currentIndex.clamp(0, labels.length - 1);
    return [
      for (var k = 0; k < labels.length; k++)
        ProducerCropSapStage(
          id: labels[k].$1,
          label: labels[k].$2,
          done: k < i,
          current: k == i,
        ),
    ];
  }
}
