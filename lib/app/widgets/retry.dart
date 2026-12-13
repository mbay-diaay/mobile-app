import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/api_client.dart';
import '../services/network_service.dart';
import 'confirm_sheet.dart';

/// Lance [action] ; si le serveur ou le réseau échoue, affiche la raison avec « Réessayer ».
/// Renvoie `true` quand l'action a réussi, `false` si l'utilisateur abandonne.
///
/// [acceptNetworkAsSuccess] : pour les writes local-first — un NETWORK après
/// enqueue local n'est pas un bug : on sort en succès sans dialogue.
Future<bool> runWithRetry(Future<void> Function() action,
    {required String title, bool acceptNetworkAsSuccess = false}) async {
  while (true) {
    try {
      await action();
      return true;
    } catch (e) {
      debugPrint('[ERROR][runWithRetry] $e');
      final isNet = e is ApiException &&
          (e.isNetwork ||
              e.code == 'NETWORK' ||
              (Get.isRegistered<NetworkService>() &&
                  !Get.find<NetworkService>().online.value));
      if (acceptNetworkAsSuccess && isNet) {
        return true;
      }
      final message =
          e is ApiException ? e.userMessage : 'Réponse inattendue du serveur.';
      final retry = await confirmSheet(
        title: title,
        message: message,
        confirmLabel: 'Réessayer',
        cancelLabel: 'Annuler',
        icon: Symbols.error_rounded,
      );
      if (!retry) return false;
    }
  }
}
