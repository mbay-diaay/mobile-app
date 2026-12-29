import 'dart:async';
import 'dart:convert';

import '../io/local_fs.dart';
import 'secure_storage.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import 'api_config.dart';
import 'device_service.dart';
import 'network_service.dart';
import 'session_service.dart';
import "package:flutter/foundation.dart";

/// Erreur renvoyée par l'API (`{ code, message, details? }`) ou par le réseau (`NETWORK`).
class ApiException implements Exception {
  const ApiException(this.code, this.message, {this.status, this.details});

  final String code;
  final String message;
  final int? status;
  final dynamic details;

  bool get isNetwork => code == 'NETWORK';

  /// Panne, délai ou trop de requêtes : garder la saisie et réessayer.
  /// Un 4xx métier reste un refus.
  bool get isRetryable {
    if (isNetwork || code == 'NETWORK' || code == 'RATE_LIMITED') {
      return true;
    }
    // 409 particulier : le premier envoi de cette même saisie est encore en
    // cours sur le serveur. Ni refus, ni doublon : on réessaie.
    if (code == 'IDEMPOTENCY_IN_PROGRESS') return true;
    final s = status;
    if (s == null) return false;
    return s == 408 || s == 429 || s >= 500;
  }

  /// Réponse brute de l'API pour le débogage (« HTTP 401 · UNAUTHORIZED · … »).
  /// À n'afficher qu'en build debug.
  String get debugLine =>
      'HTTP ${status ?? '—'} · $code · ${message.isEmpty ? '(sans message)' : message}'
      '${details == null ? '' : '\n$details'}';

  /// [userMessage] + la réponse brute de l'API en build debug.
  String get userMessageDebug =>
      kReleaseMode ? userMessage : '$userMessage\n\n[API] $debugLine';

  /// Message affichable à l'utilisateur, en français.
  String get userMessage => switch (code) {
        'NETWORK' => 'Pas de connexion. Vérifiez votre réseau et réessayez.',
        'NO_API_URL' =>
          'Adresse du serveur de test manquante. Relancez avec --dart-define=API_URL= suivi de l\'adresse du serveur de test.',
        'TENANT_FORBIDDEN' =>
          'Cette coopérative n\'est plus liée à votre compte.',
        'INVALID_CREDENTIALS' => 'Identifiants incorrects.',
        'OTP_INVALID' => 'Code incorrect. Vérifiez et réessayez.',
        'OTP_EXPIRED' => 'Ce code a expiré. Demandez-en un nouveau.',
        'OTP_ATTEMPTS' => 'Trop de tentatives. Demandez un nouveau code.',
        'INVALID_ACTIVATION' => 'Numéro ou code invalide, ou code expiré.',
        'ACTIVATION_LOCKED' =>
          'Trop d\'essais : demandez un nouveau code à votre gestionnaire.',
        'REGISTRATION_PENDING' ||
        'PENDING_APPROVAL' ||
        'ACCOUNT_PENDING' =>
          'Votre inscription attend la validation de la coopérative.',
        'REGISTRATION_REFUSED' ||
        'ACCOUNT_REFUSED' =>
          'Votre inscription a été refusée. Contactez votre coopérative.',
        'RATE_LIMITED' => 'Trop de tentatives. Patientez un instant.',
        'DEVICE_REVOKED' =>
          'Cet appareil a été révoqué. Contactez votre gestionnaire.',
        'DEVICE_SIGNED_OUT' =>
          'Votre session a été fermée par votre gestionnaire. Reconnectez-vous.',
        'REFRESH_INVALID' ||
        'UNAUTHENTICATED' ||
        'UNAUTHORIZED' =>
          'Session expirée. Reconnectez-vous.',
        'FORBIDDEN' => message.isEmpty
            ? "Vous n'avez pas accès à cette information."
            : message,
        'NOT_FOUND' => message.isEmpty
            ? 'Cette fonction n’est pas encore disponible sur le serveur.'
            : message,
        'CAMPAIGN_EXISTS' =>
          message.isEmpty ? 'Une période porte déjà ce nom.' : message,
        'PLAN_EXISTS' =>
          message.isEmpty ? 'Un plan existe déjà pour cette période.' : message,
        'DOSSIER_SUBMITTED' => message.isEmpty
            ? 'Ce dossier est déjà soumis : les photos ne peuvent plus être ajoutées.'
            : message,
        'BAD_REQUEST' ||
        'VALIDATION_ERROR' ||
        'VALIDATION' =>
          _friendlyValidationMessage(message, details),
        _ => _looksLikeValidationDump(message)
            ? 'Vérifiez les informations saisies.'
            : (message.isEmpty ? 'Une erreur est survenue.' : message),
      };

  /// Évite d’afficher le dump brut class-validator (`[property x should…]`).
  static String _friendlyValidationMessage(String message, dynamic details) {
    if (_looksLikeValidationDump(message) ||
        details is List ||
        (details is Map && details['message'] is List)) {
      return 'Vérifiez les informations saisies.';
    }
    final trimmed = message.trim();
    if (trimmed.isEmpty) return 'Vérifiez les informations saisies.';
    if (trimmed.length > 140) return 'Vérifiez les informations saisies.';
    return trimmed.startsWith('Vérifiez')
        ? trimmed
        : 'Vérifiez les informations saisies.';
  }

  static bool _looksLikeValidationDump(String message) {
    final m = message.toLowerCase();
    return m.contains('should not exist') ||
        m.contains('must be') ||
        m.contains('must not') ||
        m.contains('should be') ||
        m.contains('conforming to') ||
        m.contains('property ') ||
        (m.startsWith('[') && m.contains(']'));
  }

  @override
  String toString() => 'ApiException($code, $status, $message)';
}

/// Client HTTP de l'API Mbay Diaay : en-tête `Authorization`, jetons conservés dans le
/// stockage sécurisé de l'appareil, renouvellement automatique de la session sur 401.
class ApiClient extends GetxService {
  ApiClient({String? baseUrl, AppSecureStorage? storage})
      : _baseUrl = baseUrl ?? ApiConfig.baseUrl,
        _storage = storage ?? appSecureStorage;

  static const _kAccess = 'access_token';
  static const _kRefresh = 'refresh_token';

  final String _baseUrl;
  final AppSecureStorage _storage;
  String? _accessToken;
  String? _refreshToken;
  Future<bool>? _refreshing;
  String? _installationId;

  /// Dernier refus d'appareil (`DEVICE_REVOKED` ou `DEVICE_SIGNED_OUT`) reçu au renouvellement de la session.
  String? _deviceRefusal;

  /// Appelé quand la session ne peut plus être renouvelée (jeton refusé).
  void Function()? onSessionExpired;

  /// Préfixe des jetons de session producteur locale (sans API).
  static const localTokenPrefix = 'local:';

  static const _kTenant = 'active_tenant';
  static const _zoneTenant = #activeTenant;
  String? _tenantId;

  /// Coopérative active : envoyée dans `X-Scoop-Id`, le serveur limite tout à elle.
  /// [inTenant] l'emporte pour un envoi préparé dans une autre coopérative.
  String? get tenantId => Zone.current[_zoneTenant] as String? ?? _tenantId;

  /// Exécute [run] au nom de la coopérative [id], sans changer celle affichée.
  Future<T> inTenant<T>(String? id, Future<T> Function() run) =>
      id == null || id.isEmpty
          ? run()
          : runZoned(run, zoneValues: {_zoneTenant: id});

  static const _zoneCreation = #creationId;

  /// Exécute [run] en marquant ses créations avec [creationId], l'identifiant
  /// de la saisie dans la file. Voir [idempotencyKeyFor].
  Future<T> asCreation<T>(String creationId, Future<T> Function() run) =>
      runZoned(run, zoneValues: {_zoneCreation: creationId});

  /// Créations dont une réponse perdue ferait un doublon au renvoi.
  static final _creationPaths = RegExp(r'^/(dossiers'
      r'|me/(campaigns|plans|plots|expenses|sales)'
      r'|producers/[^/]+/plots'
      r'|agronomy/(campaigns|plans|operations)'
      r'|commercial/prices)$');

  /// Clé `Idempotency-Key` : la même tant que la saisie et son contenu ne
  /// changent pas, pour que le serveur rende sa première réponse au lieu de
  /// créer une seconde fois. Un contenu corrigé donne une autre clé : le
  /// serveur ne refuse donc jamais une clé « déjà utilisée ».
  /// `null` hors création de la file (modification, cultures, session…).
  @visibleForTesting
  static String? idempotencyKeyFor(
      String? creationId, String method, String path, String body) {
    if (creationId == null || creationId.isEmpty) return null;
    if (method != 'POST' || !_creationPaths.hasMatch(path)) return null;
    return const Uuid().v5(Namespace.url.value, '$creationId\n$path\n$body');
  }

  Future<void> setTenant(String? id) async {
    _tenantId = id;
    final prefs = await SharedPreferences.getInstance();
    if (id == null) {
      await prefs.remove(_kTenant);
    } else {
      await prefs.setString(_kTenant, id);
    }
  }

  String get baseUrl => _baseUrl;
  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  bool get hasSession => _accessToken != null || _refreshToken != null;

  /// Session producteur hors API (`LocalProducerAuth`) ou seed technicien.
  bool get isLocalSession =>
      _accessToken != null && _accessToken!.startsWith(localTokenPrefix);

  /// Vrai JWT API (ni absent, ni préfixe `local:`).
  bool get hasRemoteJwt {
    final t = _accessToken;
    return t != null && t.isNotEmpty && !t.startsWith(localTokenPrefix);
  }

  /// Seed / session `local:` uniquement — un vrai JWT API ne doit JAMAIS
  /// être bloqué par un ancien flag démo (sinon plus aucun appel `/me`).
  bool get protectSeedSession => isLocalSession;

  /// Identifiant d'installation de cet appareil, envoyé dans l'en-tête `X-Device-Id`.
  String? get installationId => _installationId;

  static const deviceRefusals = {'DEVICE_REVOKED', 'DEVICE_SIGNED_OUT'};

  /// Recharge les jetons enregistrés (au démarrage).
  Future<ApiClient> init() async {
    try {
      _accessToken = await _storage.read(key: _kAccess);
      _refreshToken = await _storage.read(key: _kRefresh);
      _tenantId = (await SharedPreferences.getInstance()).getString(_kTenant);
    } catch (e) {
      debugPrint("[ERROR][ApiClient.init] $e");
    }
    _installationId = await DeviceService.loadInstallationId(_storage);
    return this;
  }

  Future<void> setTokens({String? accessToken, String? refreshToken}) async {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    try {
      if (accessToken != null) {
        await _storage.write(key: _kAccess, value: accessToken);
      }
      if (refreshToken != null) {
        await _storage.write(key: _kRefresh, value: refreshToken);
      }
      // Vrai JWT → éteint le flag seed pour ne plus court-circuiter l’API.
      if (accessToken != null &&
          accessToken.isNotEmpty &&
          !accessToken.startsWith(localTokenPrefix) &&
          Get.isRegistered<SessionService>()) {
        unawaited(Get.find<SessionService>().clearDemoSeedFlag());
      }
    } catch (e) {
      debugPrint("[ERROR][ApiClient.setTokens] $e");
    }
  }

  Future<void> clearTokens() async {
    _accessToken = null;
    _refreshToken = null;
    try {
      await _storage.delete(key: _kAccess);
      await _storage.delete(key: _kRefresh);
    } catch (e) {
      debugPrint("[ERROR][ApiClient.clearTokens] $e");
    }
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
        if (_installationId != null) 'X-Device-Id': _installationId!,
        if (tenantId != null) 'X-Scoop-Id': tenantId!,
      };

  void _ensureApiUrl() {
    if (_baseUrl.isEmpty) {
      throw const ApiException(
        'NO_API_URL',
        'Adresse du serveur de test manquante. Relancez avec --dart-define=API_URL= suivi de l\'adresse du serveur de test.',
      );
    }
  }

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    _ensureApiUrl();
    final uri = Uri.parse('$_baseUrl$path');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(
        queryParameters: query.map((k, v) => MapEntry(k, v.toString())));
  }

  /// Envoie la requête ; sur 401 (route protégée), renouvelle les jetons puis réessaie une fois.
  /// Renvoie le JSON décodé ou lève une [ApiException].
  Future<dynamic> request(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool auth = true,
  }) async {
    // Seed / session `local:` : ne jamais frapper l’API authentifiée.
    if (auth && (isLocalSession || protectSeedSession)) {
      debugPrint(
          '[SESSION] skip API $method $path (seed/local — pas d’appel réseau auth)');
      throw const ApiException(
        'NETWORK',
        'Session locale. Synchronisation serveur indisponible',
      );
    }
    final hadRemoteJwt = hasRemoteJwt;
    var res = await _send(method, path, body: body, query: query);
    if (res.statusCode == 401 && auth) {
      if (protectSeedSession || !hadRemoteJwt) {
        debugPrint(
            '[SESSION] IGNORE 401 on $path (seed=$protectSeedSession hadJwt=$hadRemoteJwt)');
        return _decodeOrThrow(res);
      }
      if (_refreshToken == null) {
        debugPrint('[SESSION] ACCEPT expiry on $path (pas de refresh)');
        await clearTokens();
        onSessionExpired?.call();
        return _decodeOrThrow(res);
      }
      // Appareil révoqué ou déconnecté par un administrateur : inutile de renouveler la session.
      final refusal = _deviceRefusalIn(res);
      if (refusal != null) return _endSessionOnRefusal(refusal, res);
      if (await _refresh()) {
        res = await _send(method, path, body: body, query: query);
      } else {
        final refused = _deviceRefusal;
        _deviceRefusal = null;
        if (protectSeedSession) {
          debugPrint('[SESSION] IGNORE refresh fail (seed encore actif)');
          return _decodeOrThrow(res);
        }
        debugPrint('[SESSION] ACCEPT expiry on $path (refresh refusé)');
        await clearTokens();
        onSessionExpired?.call();
        if (refused != null) return _endSessionOnRefusal(refused, res);
      }
    }
    return _decodeOrThrow(res);
  }

  Future<dynamic> get(String path,
          {Map<String, dynamic>? query, bool auth = true}) =>
      request('GET', path, query: query, auth: auth);

  Future<dynamic> post(String path, {Object? body, bool auth = true}) =>
      request('POST', path, body: body, auth: auth);

  Future<dynamic> patch(String path, {Object? body}) =>
      request('PATCH', path, body: body);

  Future<dynamic> put(String path, {Object? body}) =>
      request('PUT', path, body: body);

  /// Envoi d'un fichier (multipart POST). Même renouvellement de session que [request].
  Future<dynamic> postFile(String path, String filePath,
          {String field = 'file', Map<String, String> fields = const {}}) =>
      _multipart('POST', path, filePath, field: field, fields: fields);

  /// Envoi d'un fichier (multipart PUT) — ex. `PUT /producers/{id}/photo`.
  Future<dynamic> putFile(String path, String filePath,
          {String field = 'file'}) =>
      _multipart('PUT', path, filePath, field: field);

  Future<dynamic> _multipart(String method, String path, String filePath,
      {String field = 'file', Map<String, String> fields = const {}}) async {
    if (isLocalSession || protectSeedSession) {
      throw const ApiException(
        'NETWORK',
        'Session locale. Synchronisation serveur indisponible',
      );
    }
    if (Get.isRegistered<NetworkService>() &&
        !Get.find<NetworkService>().online.value) {
      throw const ApiException('NETWORK', 'Réseau indisponible');
    }
    _ensureApiUrl();
    Future<http.Response> once() async {
      final req = http.MultipartRequest(method, _uri(path))
        ..headers['Accept'] = 'application/json'
        ..fields.addAll(fields)
        ..files.add(await localMultipartFile(field, filePath));
      if (_accessToken != null) {
        req.headers['Authorization'] = 'Bearer $_accessToken';
      }
      if (_installationId != null) {
        req.headers['X-Device-Id'] = _installationId!;
      }
      if (tenantId != null) req.headers['X-Scoop-Id'] = tenantId!;
      try {
        final streamed = await req.send().timeout(ApiConfig.timeout * 3);
        return await http.Response.fromStream(streamed);
      } on TimeoutException {
        throw const ApiException('NETWORK', 'Délai dépassé');
      } on http.ClientException {
        throw const ApiException('NETWORK', 'Réseau indisponible');
      }
    }

    var res = await once();
    if (res.statusCode == 401 && _refreshToken != null && await _refresh()) {
      res = await once();
    }
    return _decodeOrThrow(res);
  }

  Future<http.Response> _send(String method, String path,
      {Object? body, Map<String, dynamic>? query}) async {
    // Hors ligne (appareil ou simulation Profil) : fail-fast, pas de timeout 20 s.
    // Le shell recharge depuis le cache ; un faux « none » transitoire est
    // amorti par le debounce de NetworkService.
    if (Get.isRegistered<NetworkService>() &&
        !Get.find<NetworkService>().online.value) {
      throw const ApiException('NETWORK', 'Réseau indisponible');
    }
    _ensureApiUrl();
    final req = http.Request(method, _uri(path, query))
      ..headers.addAll(_headers);
    if (body != null) req.body = jsonEncode(body);
    final key = idempotencyKeyFor(
        Zone.current[_zoneCreation] as String?, method, path, req.body);
    if (key != null) req.headers['Idempotency-Key'] = key;
    try {
      final streamed = await req.send().timeout(ApiConfig.timeout);
      return await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw const ApiException('NETWORK', 'Délai dépassé');
    } on http.ClientException catch (e) {
      final m = e.message;
      // macOS / certains clients : « Cannot POST /v1/… » quand la route n’existe pas.
      final lower = m.toLowerCase();
      if (lower.contains('cannot post') ||
          lower.contains('cannot get') ||
          lower.contains('cannot put') ||
          lower.contains('cannot patch') ||
          lower.contains('cannot delete') ||
          m.contains('/auth/producer')) {
        throw ApiException('NOT_FOUND', m, status: 404);
      }
      throw ApiException('NETWORK', 'Requête impossible : $m',
          details: 'URL : ${_uri(path, query)}');
    }
  }

  /// Une seule demande de renouvellement à la fois, même si plusieurs requêtes échouent ensemble.
  Future<bool> _refresh() => _refreshing ??= _doRefresh().whenComplete(() {
        _refreshing = null;
      });

  /// Renouvellement session — aligné doc authentification-mobile :
  /// seul un 401/403 (ou jeton invalide) déconnecte ; 429 / 5xx / réseau
  /// conservent les jetons (mode hors ligne / réessai).
  Future<bool> _doRefresh() async {
    if (isLocalSession) return true;
    try {
      final res = await _send('POST', '/auth/refresh',
          body: {'refreshToken': _refreshToken});
      if (res.statusCode == 401 || res.statusCode == 403) {
        _deviceRefusal = _deviceRefusalIn(res);
        return false;
      }
      // 429 / 5xx : garder la session (ne pas clearTokens).
      if (res.statusCode != 200 && res.statusCode != 201) return true;
      final data = jsonDecode(res.body);
      if (data is! Map) return false;
      final access = data['accessToken'] as String?;
      if (access == null) return false;
      await setTokens(
          accessToken: access,
          refreshToken: data['refreshToken'] as String? ?? _refreshToken);
      return true;
    } on ApiException catch (e) {
      // Réseau coupé : on garde la session.
      if (e.isRetryable) return true;
      // Autre erreur métier inattendue sur refresh : ne pas jeter la session
      // sauf codes d’auth explicites.
      if (e.code == 'REFRESH_INVALID' ||
          e.code == 'UNAUTHORIZED' ||
          e.code == 'UNAUTHENTICATED') {
        return false;
      }
      return true;
    } catch (e) {
      debugPrint('[ERROR][ApiClient._doRefresh] $e');
      // Erreur inconnue : préférer garder la session (réessai possible).
      return true;
    }
  }

  /// Code d'appareil refusé (`DEVICE_REVOKED`, `DEVICE_SIGNED_OUT`) dans une réponse 401, sinon null.
  String? _deviceRefusalIn(http.Response res) {
    try {
      final data = jsonDecode(res.body);
      if (data is Map) {
        final inner = data['details'];
        final code = (inner is Map ? inner['code'] : null) ?? data['code'];
        if (code is String && deviceRefusals.contains(code)) return code;
      }
    } catch (_) {
      // Corps illisible : pas un refus d'appareil.
    }
    return null;
  }

  /// Ferme la session et lève l'erreur dédiée, pour que l'écran affiche le bon message.
  Future<dynamic> _endSessionOnRefusal(String code, http.Response res) async {
    if (protectSeedSession) {
      debugPrint('[SESSION] IGNORE device refusal $code (seed)');
      throw ApiException(code, '', status: res.statusCode);
    }
    debugPrint('[SESSION] ACCEPT device refusal $code → expiry');
    await clearTokens();
    onSessionExpired?.call();
    throw ApiException(code, '', status: res.statusCode);
  }

  dynamic _decodeOrThrow(http.Response res) {
    dynamic data;
    if (res.body.isNotEmpty) {
      try {
        data = jsonDecode(res.body);
      } catch (e) {
        debugPrint("[ERROR][ApiClient._decodeOrThrow] $e");
      }
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return data;
    if (data is Map && data['code'] is String) {
      // Préférer le code métier dans `details` (ex. INVALID_CREDENTIALS sous
      // un UNAUTHORIZED 401) pour afficher le bon message à l'utilisateur.
      final details = data['details'];
      final nested = details is Map ? details['code'] : null;
      final code = (nested is String && nested.isNotEmpty)
          ? nested
          : data['code'] as String;
      final message = (details is Map && details['message'] != null)
          ? details['message'].toString()
          : (data['message'] ?? '').toString();
      throw ApiException(code, message,
          status: res.statusCode, details: details);
    }
    throw ApiException('HTTP_${res.statusCode}', '', status: res.statusCode);
  }
}
