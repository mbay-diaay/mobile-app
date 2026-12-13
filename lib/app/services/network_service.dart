import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

/// État réseau : connectivité réelle + bascule manuelle (Profil › simulation).
class NetworkService extends GetxService {
  final online = true.obs;

  /// True si l’utilisateur force le hors-ligne depuis le profil.
  final simulatedOffline = false.obs;

  StreamSubscription<List<ConnectivityResult>>? _sub;
  bool _deviceOnline = true;
  Timer? _offlineDebounce;

  /// Délai avant de basculer en hors ligne sur un `none` transitoire (cold start Android).
  static const _offlineGrace = Duration(milliseconds: 1500);

  @override
  void onInit() {
    super.onInit();
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    try {
      final results = await Connectivity().checkConnectivity();
      _applyDevice(results);
      _sub = Connectivity().onConnectivityChanged.listen(_applyDevice);
    } catch (e) {
      debugPrint('[ERROR][NetworkService._bootstrap] $e');
      // Sans plugin : on reste en ligne (comportement historique).
      _deviceOnline = true;
      _publish();
    }
  }

  void _applyDevice(List<ConnectivityResult> results) {
    // Seul « aucun réseau » explicite compte comme hors ligne ; `other`,
    // `bluetooth`… (simulateur, filaire) ne doivent pas bloquer l'app.
    final next =
        results.isEmpty || results.any((r) => r != ConnectivityResult.none);
    if (next) {
      // Retour en ligne : immédiat (annule un debounce offline en cours).
      _offlineDebounce?.cancel();
      _offlineDebounce = null;
      _deviceOnline = true;
      _publish();
      return;
    }
    // Passage offline : grace period pour un `none` transitoire au cold start.
    if (!_deviceOnline) {
      _publish();
      return;
    }
    _offlineDebounce?.cancel();
    _offlineDebounce = Timer(_offlineGrace, () async {
      try {
        final again = await Connectivity().checkConnectivity();
        final stillOffline = again.isNotEmpty &&
            again.every((r) => r == ConnectivityResult.none);
        if (stillOffline) {
          _deviceOnline = false;
          _publish();
        }
      } catch (e) {
        debugPrint('[ERROR][NetworkService.offlineDebounce] $e');
        _deviceOnline = false;
        _publish();
      }
    });
  }

  void _publish() {
    online.value = _deviceOnline && !simulatedOffline.value;
  }

  /// Bascule manuelle (Profil) : force hors ligne même si le réseau est OK.
  void toggle() {
    simulatedOffline.toggle();
    _publish();
  }

  @override
  void onClose() {
    _offlineDebounce?.cancel();
    unawaited(_sub?.cancel() ?? Future.value());
    super.onClose();
  }
}
