import 'package:flutter/foundation.dart';

/// Configuration de l'environnement API.
///
/// Production par défaut (utilisable sur un vrai téléphone). Pour viser une API locale :
/// `flutter run --dart-define=API_URL=http://10.0.2.2:3000/v1` (émulateur Android)
/// ou `--dart-define=API_URL=http://localhost:3000/v1` (simulateur iOS).
///
/// Sur le web, sans `API_URL`, l'app ne retombe pas sur la production.
abstract final class ApiConfig {
  static const String productionBaseUrl = 'https://api.mbaydiaay.com/v1';

  /// Adresse fournie au lancement, éventuellement vide.
  static const String fromEnv = String.fromEnvironment('API_URL');

  /// Vrai sur le web quand aucune adresse de serveur n'a été fournie.
  static bool get webApiMissing => kIsWeb && fromEnv.isEmpty;

  /// Mobile et bureau : production si `API_URL` est absent.
  /// Web : chaîne vide si `API_URL` est absent, jamais la production.
  static String get baseUrl {
    if (fromEnv.isNotEmpty) return fromEnv;
    if (kIsWeb) return '';
    return productionBaseUrl;
  }

  /// Le serveur peut renvoyer une adresse d'image incomplète (`/v1/media/…`) :
  /// elle se lit sur le même hôte que l'API.
  static String absolute(String url) {
    if (baseUrl.isEmpty) return url;
    return Uri.parse(baseUrl).resolve(url).toString();
  }

  /// Délai maximum d'une requête avant de considérer le réseau indisponible.
  static const Duration timeout = Duration(seconds: 20);
}
