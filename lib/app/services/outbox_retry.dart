/// Règles de rejeu de la file Drift (pures, testables sans GetX).
abstract final class OutboxRetry {
  static const maxAttempts = 5;

  /// Backoff : 2 s, 4 s, 8 s, 16 s, 32 s, puis 60 s.
  static Duration delayFor(int attempts) {
    if (attempts <= 0) return Duration.zero;
    final seconds = (1 << attempts).clamp(2, 60);
    return Duration(seconds: seconds);
  }

  /// Réseau coupé, dépendance pas encore synchronisée, ou attente serveur.
  static bool isTransient(String message) {
    final m = message.toUpperCase();
    return m.contains('NETWORK') ||
        m.contains('WAIT:') ||
        m.contains('TIMEOUT') ||
        m.contains('SOCKET') ||
        m.contains('CONNECTION') ||
        m.contains('RATE_LIMITED') ||
        m.contains('HTTP_429') ||
        m.contains('HTTP_5') ||
        m.contains(' 429') ||
        m.contains('(429') ||
        isMissingWriteRoute('', message);
  }

  /// Route d’écriture absente ou refusée côté serveur : on garde en file,
  /// sans skip silencieux ni plafond `dead`.
  static bool isMissingWriteRoute(String entity, String message) {
    final m = message.toUpperCase();
    final missing = m.contains('NOT_FOUND') ||
        m.contains('404') ||
        m.contains('HTTP_404') ||
        m.contains('CANNOT POST') ||
        m.contains('CANNOT PUT') ||
        m.contains('CANNOT PATCH') ||
        m.contains('CANNOT DELETE');
    if (!missing) return false;
    if (entity == 'commerce' ||
        entity == 'crops' ||
        entity == 'plot' ||
        entity == 'me_expense' ||
        entity == 'me_sale' ||
        entity == 'me_plan' ||
        entity == 'me_campaign' ||
        entity == 'http') {
      return true;
    }
    return m.contains('/COMMERCE/') ||
        m.contains('COMMERCE') ||
        m.contains('/ME/CROPS') ||
        m.contains('/CROPS') ||
        m.contains('/PLOTS') ||
        m.contains('/ME/EXPENSES') ||
        m.contains('/ME/SALES') ||
        m.contains('/ME/PLANS') ||
        m.contains('/ME/CAMPAIGNS');
  }

  /// Ancien skip commerce : plus utilisé. Conservé pour les tests historiques
  /// (un 404 commerce n’est plus un skip).
  static bool isLegacyCommerceMissing(String entity, String message) => false;
}
