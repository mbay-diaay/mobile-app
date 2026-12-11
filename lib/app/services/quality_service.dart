import 'package:get/get.dart';

import '../data/mock_data.dart' show Producer;
import 'api_client.dart';

/// Alerte qualité (`GET /quality/alerts`). Le contrat ne décrit pas les champs d'une
/// alerte : la lecture est tolérante et essaie les noms les plus probables.
class QualityAlert {
  const QualityAlert(
      {required this.title, this.detail, this.status, this.severity});
  final String title;
  final String? detail;
  final String? status;
  final String? severity;

  bool get isOpen {
    final s = status?.toLowerCase();
    return s == null ||
        !(s.contains('clos') ||
            s.contains('closed') ||
            s.contains('resol') ||
            s.contains('résol') ||
            s.contains('done'));
  }

  static String? _pick(Map<String, dynamic> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
      if (v is num) return '$v';
    }
    return null;
  }

  factory QualityAlert.fromJson(Map<String, dynamic> m) => QualityAlert(
        title:
            _pick(m, ['title', 'label', 'message', 'rule', 'type', 'code']) ??
                'Alerte qualité',
        detail: _pick(m, ['description', 'detail', 'details', 'reason']),
        status: _pick(m, ['status', 'state']),
        severity: _pick(m, ['severity', 'level', 'priority']),
      );

  /// L'alerte concerne-t-elle ce producteur ? (identifiant ou code, à plat ou imbriqué)
  static bool concerns(Map<String, dynamic> m, Producer p) {
    final ids = {p.remoteId, p.code}.whereType<String>().toSet();
    bool hit(Object? v) => v != null && ids.contains(v.toString());
    final nested = m['producer'];
    final entity = (m['entityType'] ?? m['targetType'])?.toString();
    return hit(m['producerId']) ||
        hit(m['producerCode']) ||
        (nested is Map && (hit(nested['id']) || hit(nested['code']))) ||
        ((entity == null || entity.startsWith('producer')) &&
            (hit(m['entityId']) || hit(m['targetId'])));
  }
}

class QualityService extends GetxService {
  /// Alertes du producteur (filtrées sur le téléphone). Lève une [ApiException] en cas d'échec.
  Future<List<QualityAlert>> alertsFor(Producer p) async {
    final data = await Get.find<ApiClient>().get('/quality/alerts');
    final items = data is Map<String, dynamic>
        ? data['items'] as List? ?? const []
        : data is List
            ? data
            : const [];
    return [
      for (final j in items)
        if (j is Map<String, dynamic> && QualityAlert.concerns(j, p))
          QualityAlert.fromJson(j)
    ];
  }
}
