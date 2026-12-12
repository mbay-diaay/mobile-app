import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/widgets/parcel_map.dart';

void main() {
  test('une parcelle avec contour est dessinée, avec sa culture', () {
    final parcel = MapParcel.fromApi({
      'producerId': 'p1',
      'landmark': 'Près du puits',
      'areaHa': 0.5,
      'contour': [
        [15.1, -16.9],
        [15.2, -16.9],
        [15.2, -16.8],
      ],
      'crops': [
        {'crop': 'Oignon'}
      ],
    })!;
    expect(parcel.contour, hasLength(3));
    expect(parcel.center.latitude, closeTo(15.1667, .001));
    expect(parcel.area, '0,50 ha');
    expect(
        cropStyle(parcel.crop), (color: const Color(0xFF8E5AA8), emoji: '🧅'));
  });

  test('sans point ni contour, rien à dessiner', () {
    expect(MapParcel.fromApi({'producerId': 'p1', 'contour': []}), isNull);
  });

  test(
      'sans contour relevé, une forme irrégulière de la même surface est dessinée',
      () {
    final parcel = MapParcel.fromApi({
      'producerId': 'p1',
      'areaHa': 1,
      'centroid': {'lat': 15.1, 'lng': -16.9},
    })!;
    expect(parcel.contour, isEmpty);
    expect(parcel.shape.length, greaterThan(4));
    // Jamais un rectangle : les latitudes ne tombent pas sur deux lignes.
    expect({for (final p in parcel.shape) p.latitude}.length, greaterThan(3));
    expect(
        parcel.shape,
        MapParcel.fromApi({
          'producerId': 'p2',
          'areaHa': 1,
          'centroid': {'lat': 15.1, 'lng': -16.9},
        })!
            .shape);
  });
}
