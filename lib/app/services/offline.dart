import 'package:get/get.dart';

import 'network_service.dart';

/// True si l’appareil (ou la simulation Profil) est hors ligne.
bool get appOffline =>
    Get.isRegistered<NetworkService>() &&
    !Get.find<NetworkService>().online.value;

/// True si on peut tenter un appel API.
bool get appOnline => !appOffline;
