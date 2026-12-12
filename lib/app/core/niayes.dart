import 'dart:math';

import 'package:latlong2/latlong.dart';

/// Zone des Niayes (bande côtière de Dakar à Saint-Louis), centrée sur Mboro.
const niayesCenter = LatLng(15.1482, -16.9614);

bool inNiayes(LatLng point) =>
    point.latitude > 14.6 &&
    point.latitude < 16.1 &&
    point.longitude > -17.6 &&
    point.longitude < -16.2;

/// Parcelle type des Niayes, mesurée sur 1 527 contours relevés (base CRADESC) :
/// 1,6 fois plus longue que large, le grand côté est-ouest.
const niayesLengthRatio = 1.6;

/// Quatre angles, dans l'ordre du tour, d'une parcelle type de [hectares] autour de [center].
List<LatLng> niayesParcel(LatLng center, double hectares) {
  final area = hectares * 10000;
  final halfLength = sqrt(area * niayesLengthRatio) / 2;
  final halfWidth = sqrt(area / niayesLengthRatio) / 2;
  final dLat = halfWidth / 110540;
  final dLng = halfLength / (111320 * cos(center.latitude * pi / 180));
  return [
    for (final (north, east) in const [(1, -1), (1, 1), (-1, 1), (-1, -1)])
      LatLng(center.latitude + north * dLat, center.longitude + east * dLng)
  ];
}
