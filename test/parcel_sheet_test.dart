import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:mbay_diaay/app/widgets/parcel_map.dart';

class _Session extends SessionService {
  @override
  bool get isDemoSeed => true;
}

void main() {
  for (final width in [360.0, 430.0]) {
    testWidgets(
        'feuille de parcelle : producteur, cultures, contour (${width.toInt()} px)',
        (tester) async {
      tester.view.physicalSize = Size(width * 3, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      Get.put<SessionService>(_Session());
      final producer = MockData.producers.first.copyWith(
        name: 'Aminata Ndiaye Diop Fall',
        scoop: 'SCOOP des producteurs maraîchers de Mboro et environs',
        org: 'GIE And Liggey Keur Djibi Souké',
        photoUrl: '/media/ph1/file?exp=1&sig=x',
      );
      final parcel = MapParcel(
        producerId: 'p1',
        producer: producer,
        center: const LatLng(15.14, -16.88),
        area: '0,48 ha',
        areaHa: .48,
        name: 'Parcelle près du puits de Diogo',
        crop: 'oignon',
        crops: const ['oignon', 'tomate', 'chou'],
        village: 'Diogo',
        status: 'relevée',
      );
      await tester.pumpWidget(GetMaterialApp(
          home: Scaffold(
              body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ParcelSheet(parcel)))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Aminata Ndiaye Diop Fall'), findsOneWidget);
      expect(find.textContaining('SCOOP des producteurs'), findsOneWidget);
      expect(find.text('Tomate'), findsOneWidget);
      expect(
          find.text('Contour non relevé : forme indicative'), findsOneWidget);
      expect(find.text('Voir la fiche du producteur'), findsOneWidget);
      Get.reset();
    });
  }
}
