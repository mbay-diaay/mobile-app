import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/network_service.dart';
import '../../services/session_service.dart';
import '../shell/shell.dart';

/// Parcours démo pour captures (`--dart-define=CAPTURE_TOUR=true`).
///
/// Imprime `CAPTURE_READY:<id>` pour synchroniser `simctl io … screenshot`.
abstract final class CaptureTour {
  static const enabled =
      bool.fromEnvironment('CAPTURE_TOUR', defaultValue: false);

  static Future<void> run() async {
    final session = Get.find<SessionService>();
    final api = Get.find<ApiClient>();
    // Évite le renvoi « session expirée » pendant le tour (pas de vrai JWT).
    api.onSessionExpired = () {};
    await api.clearTokens();
    if (Get.isRegistered<NetworkService>()) {
      Get.find<NetworkService>().online.value = false;
    }
    await session.setAppRole(AppRole.technician);
    session.signIn(
      const TestAccount(
        'fatou.sarr@cradesc.example',
        'Fatou',
        'Fatou Sarr',
        'FS',
        'SCOOP Démo Niayes',
      ),
      permissions: const [
        'producer.read',
        'producer.edit',
        'dashboard.read',
      ],
    );
    session.pin.value = SessionService.defaultPin;
    session.loadDemoCatalog();
    await session.completeActivation();

    final producer = session.producers.isNotEmpty
        ? session.producers.first
        : MockData.producers.first;

    Future<void> ready(String id) async {
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      // ignore: avoid_print
      print('CAPTURE_READY:$id');
      debugPrint('CAPTURE_READY:$id');
      await Future<void>.delayed(const Duration(milliseconds: 2400));
    }

    Get.offAllNamed(Routes.roleGate);
    await ready('01-role-gate');

    Get.offAllNamed(Routes.authIntent, arguments: AppRole.technician);
    await ready('02-auth-intent');

    Get.offAllNamed(Routes.phone);
    await ready('03-login');

    Get.offAllNamed(Routes.unlock);
    await ready('04-unlock');

    Get.offAllNamed(Routes.shell);
    await ready('05-accueil');

    if (Get.isRegistered<ShellController>()) {
      Get.find<ShellController>().go(1);
    }
    await ready('06-producteurs');

    if (Get.isRegistered<ShellController>()) {
      Get.find<ShellController>().go(2);
    }
    await ready('07-production');

    if (Get.isRegistered<ShellController>()) {
      Get.find<ShellController>().go(3);
    }
    await ready('08-carte');

    if (Get.isRegistered<ShellController>()) {
      Get.find<ShellController>().go(4);
    }
    await ready('09-a-completer');

    if (Get.isRegistered<ShellController>()) {
      Get.find<ShellController>().go(5);
    }
    await ready('10-profil');

    Get.offAllNamed(Routes.producer, arguments: producer);
    await ready('11-fiche-producteur');

    Get.offAllNamed(Routes.newProducer);
    await ready('12-nouveau-producteur');

    Get.offAllNamed(Routes.producerSpace, arguments: producer);
    await ready('13-espace-producteur');

    Get.offAllNamed(Routes.sync);
    await ready('14-sync');

    Get.offAllNamed(Routes.crops);
    await ready('15-cultures');

    Get.offAllNamed(Routes.cropCalendar);
    await ready('16-calendrier');

    Get.offAllNamed(Routes.shell);
    await ready('17-accueil-final');

    // ignore: avoid_print
    print('CAPTURE_DONE');
    debugPrint('CAPTURE_DONE');
  }
}
