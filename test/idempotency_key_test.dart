import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mbay_diaay/app/services/api_client.dart';

void main() {
  String? key(String? id, String path, String body, {String method = 'POST'}) =>
      ApiClient.idempotencyKeyFor(id, method, path, body);

  test('même saisie renvoyée : même clé, au format accepté par l’API', () {
    final first = key('local:abc', '/me/sales', '{"a":1}');
    expect(first, key('local:abc', '/me/sales', '{"a":1}'));
    expect(first, matches(RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:-]{7,199}$')));
  });

  test('autre saisie ou contenu corrigé : autre clé', () {
    final first = key('local:abc', '/me/sales', '{"a":1}');
    expect(key('local:def', '/me/sales', '{"a":1}'), isNot(first));
    expect(key('local:abc', '/me/sales', '{"a":2}'), isNot(first));
  });

  test('jamais de clé hors création de la file', () {
    expect(key(null, '/me/sales', '{}'), isNull);
    expect(key('x', '/me/campaigns/1', '{}', method: 'PATCH'), isNull);
    expect(key('x', '/producers/p1/crops', '{}'), isNull);
    expect(key('x', '/dossiers/d1/submit', '{}'), isNull);
    expect(key('x', '/auth/refresh', '{}'), isNull);
    expect(key('x', '/producers/p1/plots', '{}'), isNotNull);
  });

  test('un premier envoi encore en cours se réessaie, un vrai conflit non', () {
    expect(
        const ApiException('IDEMPOTENCY_IN_PROGRESS', '', status: 409)
            .isRetryable,
        isTrue);
    expect(const ApiException('PLAN_EXISTS', '', status: 409).isRetryable,
        isFalse);
  });

  test('l’en-tête part vraiment sur le réseau, seulement pour une création',
      () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final seen = <String?>[];
    server.listen((request) async {
      seen.add(request.headers.value('Idempotency-Key'));
      await request.drain<void>();
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'id': 's1'}));
      await request.response.close();
    });
    final api = ApiClient(baseUrl: 'http://127.0.0.1:${server.port}');
    Future<dynamic> sale() => api.post('/me/sales', body: {'a': 1});
    await api.asCreation('local:abc', sale);
    await api.asCreation('local:abc', sale);
    await sale();
    expect(seen[0], isNotNull);
    expect(seen[1], seen[0]);
    expect(seen[2], isNull);
  });
}
