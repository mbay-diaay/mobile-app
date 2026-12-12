import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/modules/tech/tech_field_pages.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/technician_api_service.dart';

/// Un dossier à compléter avec une CNI, un portrait et une photo du terrain.
class _Tech extends TechnicianApiService {
  _Tech() : super(client: ApiClient(baseUrl: 'http://localhost'));

  @override
  Future<Map<String, dynamic>> dossier(String id) async => {
        'id': id,
        'status': 'complément demandé',
        'createdAt': '2026-12-01T10:00:00Z',
        'draft': {
          'firstName': 'Awa',
          'lastName': 'Ndiaye',
          'village': 'Mboro',
          'sex': 'F',
          'age': 41,
        },
        'documentIds': ['doc-cni', 'doc-portrait', 'doc-terrain'],
        'decision': {'reason': 'La CNI est floue.'},
        'history': [],
      };

  @override
  Future<List<Map<String, dynamic>>> dossierPieces(String id) async => [
        {'id': 'doc-cni', 'kind': 'cni', 'name': 'cni.jpg'},
        {'id': 'doc-portrait', 'kind': 'photo', 'name': 'portrait.jpg'},
        {'id': 'doc-terrain', 'kind': 'terrain', 'name': 'terrain.jpg'},
      ];

  @override
  Future<String> dossierPieceLink(String id, String documentId) async =>
      throw const ApiException('NETWORK', 'hors ligne');
}

void main() {
  for (final width in [360.0, 430.0]) {
    testWidgets(
        'détail du dossier : photos séparées par type en ${width.toInt()} px',
        (tester) async {
      tester.view.physicalSize = Size(width * 3, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      Get.put<TechnicianApiService>(_Tech());
      await tester.pumpWidget(
          const GetMaterialApp(home: TechDossierDetailPage(id: 'dos1')));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      expect(find.text('La CNI est floue.'), findsOneWidget);
      // Une carte par type de pièce, plus bas dans la page.
      for (final label in [
        'Carte d’identité',
        'Photo du producteur',
        'Photo du terrain'
      ]) {
        await tester.scrollUntilVisible(find.text(label), 200,
            scrollable: find.byType(Scrollable).first);
        expect(find.text(label), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
      Get.reset();
    });
  }
}
