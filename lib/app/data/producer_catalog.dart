import 'package:flutter/material.dart';

/// Modèles d’affichage de l’espace producteur (cultures, carte, finances).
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

  /// Centroïde de la parcelle — null = pas de GPS.
  final double? lat;
  final double? lng;

  bool get hasGps => lat != null && lng != null;

  String get haLabel => '${ha.toStringAsFixed(2).replaceAll('.', ',')} ha';
  String get declaredLabel {
    final d = declaredHa ?? ha * 1.05;
    return '${d.toStringAsFixed(2).replaceAll('.', ',')} ha';
  }
}

/// Point carte parcelle.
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

  int get netFcfa => revenueValidatedFcfa - expensesFcfa;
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

/// Stade du cycle cultural (trame SAP).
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

/// Fiche culture enrichie — SAP, phyto, récolte, charges, CA.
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

  /// Trame SAP générique (6 stades) — quand l’API ne donne pas de stade.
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
