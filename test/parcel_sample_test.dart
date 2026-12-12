import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mbay_diaay/app/services/parcel_sample.dart';

void main() {
  // Contour d'essai inventé : 40 angles sur un ovale.
  final contour = [
    for (var i = 0; i < 40; i++)
      LatLng(15.1 + .0004 * sin(i * pi / 20), -16.9 + .0008 * cos(i * pi / 20))
  ];

  test('un contour de la base est simplifié et posé autour de la position', () {
    const here = LatLng(15.2, -16.95);
    final shape = pickParcel([contour], 1, around: here, random: Random(1))!;
    expect(shape, hasLength(12));
    expect(shape.first.latitude, closeTo(15.2, .01));
  });

  test('hors des Niayes, la parcelle reste à la place du vrai contour', () {
    final shape = pickParcel([contour], 1,
        around: const LatLng(37.3, -122), random: Random(1))!;
    expect(shape.first.latitude, closeTo(15.1, .01));
  });

  test('sans contour dans la base, rien n’est inventé ici', () {
    expect(pickParcel([], 1, random: Random(1)), isNull);
  });
}
