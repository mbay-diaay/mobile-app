import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';
import 'package:mbay_diaay/app/services/session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Une fiche dont les parcelles ne sont pas lues ne demande pas de relevé',
      () {
    SharedPreferences.setMockInitialValues({});
    final session = Get.put(SessionService());
    final sample = MockData.producers.first;
    session.usingDemoCatalog.value = false;
    session.producers.assignAll([sample.copyWith(remoteId: 'serveur-1')]);
    session.plots.clear();

    expect(session.todos.where((todo) => todo.isPlot), isEmpty);
  });

  test('Une fiche non remplie apparaît dans les tâches', () {
    final session = Get.find<SessionService>();
    final sample = MockData.producers.first;
    session.producers.assignAll([
      sample.copyWith(remoteId: 'serveur-2', missing: ['CNI'])
    ]);
    session.plots.clear();
    session.refreshTodoCount();

    expect(session.todos.map((todo) => todo.title), ['Remplir le dossier']);
    expect(session.todos.first.subtitle, 'Manque : CNI');
    expect(session.todoCount.value, 1);
  });
}
