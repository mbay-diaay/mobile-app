import 'dart:math';

import 'package:latlong2/latlong.dart';

/// Zone des Niayes (bande côtière de Dakar à Saint-Louis), centrée sur Mboro.
const niayesCenter = LatLng(15.1482, -16.9614);

bool inNiayes(LatLng point) =>
    point.latitude > 14.6 &&
    point.latitude < 16.1 &&
    point.longitude > -17.6 &&
    point.longitude < -16.2;

/// Repères mesurés sur 1 527 contours relevés dans les Niayes : environ une fois et demie
/// plus longue que large, grand côté est-ouest, contour irrégulier.

/// Contours types d'un champ (angles dans l'ordre du tour) : jamais un carré parfait.
const _outlines = [
  [
    (-.80, -.42),
    (-.15, -.50),
    (.78, -.36),
    (.70, .12),
    (.48, .47),
    (-.25, .38),
    (-.72, .44)
  ],
  [
    (-.78, -.30),
    (.05, -.48),
    (.80, -.44),
    (.66, .40),
    (.10, .50),
    (-.40, .22),
    (-.80, .24)
  ],
  [
    (-.74, -.50),
    (.30, -.40),
    (.80, -.14),
    (.62, .46),
    (-.06, .36),
    (-.78, .48)
  ],
  [
    (-.80, -.12),
    (-.46, -.48),
    (.38, -.50),
    (.80, -.30),
    (.72, .34),
    (-.02, .48),
    (-.70, .30)
  ],
];

/// Angles d'une parcelle vraisemblable de [hectares] autour de [center] : allongée est-ouest et
/// irrégulière. La forme dépend de la position, elle reste donc la même d'un écran à l'autre.
List<LatLng> niayesParcel(LatLng center, double hectares) {
  final seed = '${center.latitude.toStringAsFixed(4)}'
          '${center.longitude.toStringAsFixed(4)}'
      .codeUnits
      .fold(0, (sum, unit) => sum * 31 + unit & 0xFFFFFF);
  final outline = _outlines[seed % _outlines.length];
  final meanX = outline.fold(0.0, (sum, p) => sum + p.$1) / outline.length;
  final meanY = outline.fold(0.0, (sum, p) => sum + p.$2) / outline.length;
  var twice = 0.0;
  for (var i = 0; i < outline.length; i++) {
    final (x1, y1) = outline[i];
    final (x2, y2) = outline[(i + 1) % outline.length];
    twice += x1 * y2 - x2 * y1;
  }
  final metres = sqrt(hectares * 10000 / (twice.abs() / 2));
  final perLng = 111320 * cos(center.latitude * pi / 180);
  return [
    for (final (x, y) in outline)
      LatLng(center.latitude + (y - meanY) * metres / 110540,
          center.longitude + (x - meanX) * metres / perLng)
  ];
}
