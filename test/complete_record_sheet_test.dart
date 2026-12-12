import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:mbay_diaay/app/modules/tech/complete_record_sheet.dart';
import 'package:mbay_diaay/app/services/api_client.dart';
import 'package:mbay_diaay/app/services/producer_repository.dart';

/// Serveur qui ne connaît pas encore le filtre `incomplete`.
class _OldServer extends ProducerRepository {
  @override
  Future<ProducerPage> fetchPage(
      {int page = 1,
      int limit = 100,
      String? q,
      bool incomplete = false}) async {
    if (incomplete) {
      throw const ApiException('VALIDATION', 'Filtre inconnu', status: 400);
    }
    final rows = [
      {'id': '1', 'code': 'A', 'firstName': 'Awa', 'lastName': 'Sow'},
    ];
    return ProducerPage(
      items: [for (final row in rows) ProducerRepository.fromApiJson(row)],
      rawItems: rows,
      page: 1,
      pages: 1,
      hasMore: false,
    );
  }
}

void main() {
  testWidgets('La liste des producteurs s’affiche dès l’ouverture',
      (tester) async {
    Get.put<ProducerRepository>(_OldServer());
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    completeProducerRecord();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Quel dossier remplir ?'), findsOneWidget);
    expect(find.text('Awa Sow'), findsOneWidget);
    expect(find.textContaining('Manque : CNI'), findsOneWidget);

    await tester.tap(find.byIcon(Symbols.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Quel dossier remplir ?'), findsNothing);
  });
}
