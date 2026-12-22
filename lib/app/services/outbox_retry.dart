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
        m.contains('CONNECTION');
  }

  /// Routes commerce encore absentes : on n'insiste pas (legacy).
  static bool isLegacyCommerceMissing(String entity, String message) {
    if (entity == 'producer') return false;
    final m = message.toUpperCase();
    final missing = m.contains('NOT_FOUND') || m.contains('404');
    return missing && (m.contains('/COMMERCE/') || m.contains('COMMERCE'));
  }
}
