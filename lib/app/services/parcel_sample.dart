import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';

import '../core/niayes.dart';
import 'api_client.dart';

/// Points de test tirés d'un **vrai contour** de la base : les parcelles de la coopérative active
/// (`GET /plots`). Rien n'est gardé dans l'application.
Future<List<LatLng>?> realParcel(double hectares, {LatLng? around}) async {
  try {
    final api = Get.find<ApiClient>();
    final contours = <List<LatLng>>[];
    var pages = 1;
    for (var page = 1; page <= pages && page <= 5; page++) {
      final data = await api.get('/plots', query: {'limit': 100, 'page': page})
          as Map<String, dynamic>;
      pages = (data['pages'] as num?)?.toInt() ?? 1;
      for (final row in data['items'] as List? ?? const []) {
        final contour = [
          for (final p in (row as Map)['contour'] as List? ?? const [])
            if (p is List && p.length >= 2)
              LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble())
        ];
        if (contour.length >= 3 && inNiayes(contour.first)) {
          contours.add(contour);
        }
      }
    }
    return pickParcel(contours, hectares, around: around, random: Random());
  } on ApiException catch (e) {
    debugPrint('[ERROR][realParcel] $e');
    return null;
  }
}

/// Un contour au hasard parmi les dix de surface la plus proche, ramené à [hectares] et à 12
/// angles au plus. Il est posé sur [around] s'il est dans les Niayes, sinon laissé à sa place.
List<LatLng>? pickParcel(List<List<LatLng>> contours, double hectares,
    {LatLng? around, required Random random}) {
  final usable = [
    for (final c in contours)
      if (_hectares(c) > 0) c
  ]..sort((a, b) => (_hectares(a) - hectares)
      .abs()
      .compareTo((_hectares(b) - hectares).abs()));
  if (usable.isEmpty) return null;
  final chosen = [...usable[random.nextInt(min(10, usable.length))]];
  // Angles en trop : on retire à chaque fois celui qui change le moins la forme.
  while (chosen.length > 12) {
    var flattest = 0;
    var smallest = double.infinity;
    for (var i = 0; i < chosen.length; i++) {
      final a = chosen[(i - 1 + chosen.length) % chosen.length];
      final b = chosen[i];
      final c = chosen[(i + 1) % chosen.length];
      final size = ((b.longitude - a.longitude) * (c.latitude - a.latitude) -
              (c.longitude - a.longitude) * (b.latitude - a.latitude))
          .abs();
      if (size < smallest) {
        smallest = size;
        flattest = i;
      }
    }
    chosen.removeAt(flattest);
  }
  final middle = LatLng(
      chosen.fold(0.0, (sum, p) => sum + p.latitude) / chosen.length,
      chosen.fold(0.0, (sum, p) => sum + p.longitude) / chosen.length);
  final target = around != null && inNiayes(around) ? around : middle;
  final scale = sqrt(hectares / _hectares(chosen));
  return [
    for (final p in chosen)
      LatLng(target.latitude + (p.latitude - middle.latitude) * scale,
          target.longitude + (p.longitude - middle.longitude) * scale)
  ];
}

double _hectares(List<LatLng> contour) {
  if (contour.length < 3) return 0;
  final origin = contour.first;
  final perLng = 111320 * cos(origin.latitude * pi / 180);
  var twice = 0.0;
  for (var i = 0; i < contour.length; i++) {
    final a = contour[i];
    final b = contour[(i + 1) % contour.length];
    twice += (a.longitude - origin.longitude) *
            perLng *
            (b.latitude - origin.latitude) *
            110540 -
        (b.longitude - origin.longitude) *
            perLng *
            (a.latitude - origin.latitude) *
            110540;
  }
  return twice.abs() / 2 / 10000;
}
