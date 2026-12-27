import 'package:flutter/foundation.dart';

/// Configuration de l'environnement API.
///
/// La production n'est visée par défaut que par un binaire **release** mobile
/// ou bureau (signé avec la clé du store). Pour viser une autre API :
/// `flutter run --dart-define=API_URL=http://10.0.2.2:3000/v1` (émulateur Android)
/// ou `--dart-define=API_URL=http://localhost:3000/v1` (simulateur iOS).
///
/// Sans `API_URL`, le web et les builds debug / profile (APK de test) ne
/// retombent jamais sur la production : l'app affiche un bandeau.
abstract final class ApiConfig {
  static const String productionBaseUrl = 'https://api.mbaydiaay.com/v1';

  /// Adresse fournie au lancement, éventuellement vide.
  static const String fromEnv = String.fromEnvironment('API_URL');

  /// Vrai quand aucune adresse de serveur n'est utilisable (bandeau affiché).
  static bool get apiMissing => baseUrl.isEmpty;

  static String get baseUrl =>
      resolve(env: fromEnv, web: kIsWeb, release: kReleaseMode);

  /// Adresse retenue : `API_URL` si fourni, la production seulement pour un
  /// release hors web, sinon chaîne vide.
  @visibleForTesting
  static String resolve({
    required String env,
    required bool web,
    required bool release,
  }) {
    if (env.isNotEmpty) return env;
    if (web || !release) return '';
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
