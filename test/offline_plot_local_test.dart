import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/core/app_colors.dart';
import 'package:mbay_diaay/app/data/mock_data.dart';

void main() {
  test('Plot.localId utilise clientId ou code', () {
    const a = Plot('PA-0001', '0,10 ha', 'Cultures', 'Relevée',
        AppColors.blueSoft, AppColors.blueInk,
        areaHa: 0.1);
    expect(a.localId, 'PA-0001');

    final b = a.copyWith(clientId: 'uuid-local');
    expect(b.localId, 'uuid-local');
    expect(b.withRemoteId('srv-1').remoteId, 'srv-1');
    expect(b.withRemoteId('srv-1').clientId, 'uuid-local');
  });

  test('merge-safe : pending local conserve un code absent du serveur', () {
    final server = [
      const Plot('PA-0002', '0,20 ha', 'Cultures', 'Enregistrée',
          AppColors.lime, AppColors.forest,
          remoteId: 'r2', areaHa: 0.2),
    ];
    final localPending = [
      const Plot('PA-0001', '0,10 ha', 'Cultures', 'Relevée',
          AppColors.blueSoft, AppColors.blueInk,
          clientId: 'PA-0001', areaHa: 0.1),
    ];
    final serverIds = {
      for (final p in server)
        if (p.remoteId != null) p.remoteId!
    };
    final serverLocalIds = {for (final p in server) p.localId};
    final merged = [
      ...server,
      for (final pl in localPending)
        if ((pl.remoteId == null || !serverIds.contains(pl.remoteId)) &&
            !serverLocalIds.contains(pl.localId))
          pl,
    ];
    expect(merged.map((p) => p.code), ['PA-0002', 'PA-0001']);
  });

  test('même code, identifiants distincts : les deux parcelles restent', () {
    const a = Plot('PA-0035', '0,10 ha', 'Cultures', 'Relevée',
        AppColors.blueSoft, AppColors.blueInk,
        clientId: 'uuid-a', areaHa: 0.1);
    const b = Plot('PA-0035', '0,20 ha', 'Cultures', 'Relevée',
        AppColors.blueSoft, AppColors.blueInk,
        clientId: 'uuid-b', areaHa: 0.2);
    expect(a.localId == b.localId, isFalse);
  });
}
