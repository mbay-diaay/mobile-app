import 'package:flutter/material.dart';

import '../crop_catalog.dart';
import '../mock_data.dart';

/// Sérialise les cultures d'une saison pour Drift / prefs.
Map<String, dynamic> cropToJson(Crop c) => {
      'short': c.short,
      'name': c.name,
      'variety': c.variety,
      'tint': c.tint.toARGB32(),
      'ink': c.ink.toARGB32(),
      'bar': c.bar.toARGB32(),
      'share': c.share,
      'quantity': c.quantity,
      'unit': c.unit,
      if (c.remoteId != null) 'remoteId': c.remoteId,
      if (c.seasonYear != null) 'seasonYear': c.seasonYear,
    };

/// Relit une culture ; les couleurs catalogue priment si le nom est connu.
Crop cropFromJson(Map<String, dynamic> j, {int index = 0}) {
  final name = (j['name'] as String?) ?? '';
  final spec = CropCatalog.byName(name) ?? CropCatalog.custom(name, index);
  final crop = spec.toCrop(
    (j['share'] as num?)?.toInt() ?? 0,
    (j['variety'] as String?) ?? '',
  );
  crop.quantity = (j['quantity'] as num?)?.toDouble() ?? 0;
  crop.unit = (j['unit'] as String?) ?? 'kg';
  crop.remoteId = j['remoteId'] as String?;
  crop.seasonYear = (j['seasonYear'] as num?)?.toInt();
  if (j['tint'] is num) {
    crop.tint = Color((j['tint'] as num).toInt());
  }
  if (j['ink'] is num) {
    crop.ink = Color((j['ink'] as num).toInt());
  }
  if (j['bar'] is num) {
    crop.bar = Color((j['bar'] as num).toInt());
  }
  if ((j['short'] as String?)?.isNotEmpty ?? false) {
    crop.short = j['short'] as String;
  }
  return crop;
}

List<Map<String, dynamic>> cropsToJsonList(List<Crop> crops) =>
    [for (final c in crops) cropToJson(c)];

List<Crop> cropsFromJsonList(List<dynamic> raw) => [
      for (final (i, c) in raw.indexed)
        cropFromJson(Map<String, dynamic>.from(c as Map), index: i),
    ];
