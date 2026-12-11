import 'package:get/get.dart';

import 'api_client.dart';

/// Profil connecté : `PATCH /me`, préférences, branding, settings publics.
class AccountService extends GetxService {
  AccountService({ApiClient? client})
      : _client = client ?? Get.find<ApiClient>();

  final ApiClient _client;

  Future<Map<String, dynamic>> me() async {
    final data = await _client.get('/me');
    return Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>> patchMe(Map<String, dynamic> body) async {
    final data = await _client.patch('/me', body: body);
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  /// Demande de correction de la fiche (`POST /producers/{id}/corrections`) :
  /// appliquée seulement si la coopérative l'approuve.
  Future<void> submitCorrection(
    String producerId, {
    required List<({String field, String from, String to})> changes,
    required String motif,
  }) async {
    await _client.post('/producers/$producerId/corrections', body: {
      'changes': [
        for (final c in changes) {'field': c.field, 'from': c.from, 'to': c.to}
      ],
      'motif': motif,
    });
  }

  Future<Map<String, dynamic>> preferences() async {
    final data = await _client.get('/users/me/preferences');
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  Future<Map<String, dynamic>> putPreferences(Map<String, dynamic> body) async {
    final data = await _client.put('/users/me/preferences', body: body);
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  Future<Map<String, dynamic>> publicSettings() async {
    final data = await _client.get('/settings/public', auth: false);
    return Map<String, dynamic>.from(data as Map? ?? {});
  }

  Future<Map<String, dynamic>> branding() async {
    final data = await _client.get('/branding', auth: false);
    return Map<String, dynamic>.from(data as Map? ?? {});
  }
}
