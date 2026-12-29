import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../core/phone_sn.dart';
import 'api_client.dart';
import 'device_service.dart';
import 'local_producer_auth.dart';

/// Étape OTP en attente, renvoyée par `POST /auth/sign-in`.
class SignInChallenge {
  const SignInChallenge(
      {required this.id,
      required this.maskedEmail,
      required this.resendAvailableAt});

  final String id;
  final String maskedEmail;

  /// Moment (époque, ms) où le renvoi du code redevient possible.
  final int resendAvailableAt;

  factory SignInChallenge.fromJson(Map<String, dynamic> j) => SignInChallenge(
        id: j['challengeId'] as String,
        maskedEmail: (j['maskedEmail'] ?? '') as String,
        resendAvailableAt: (j['resendAvailableAt'] as num?)?.toInt() ?? 0,
      );

  /// Secondes à attendre avant de pouvoir demander un nouveau code.
  int get resendWaitSeconds {
    final ms = resendAvailableAt - DateTime.now().millisecondsSinceEpoch;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }
}

/// Utilisateur connecté (`user` d'otp/verify, sign-in, `GET /me`).
class AuthUser {
  const AuthUser(
      {required this.id,
      required this.email,
      required this.name,
      required this.role,
      this.scoopId,
      this.scoopName,
      this.permissions = const [],
      this.phone,
      this.sex,
      this.age});

  final String id;
  final String email;
  final String name;
  final String role;
  final String? scoopId;
  final String? scoopName;
  final List<String> permissions;

  /// Téléphone, sexe (`F` / `H`) et âge renvoyés par `GET /me` (facultatifs).
  final String? phone;
  final String? sex;
  final int? age;

  /// L'e-mail technique d'un compte créé par téléphone ne doit jamais s'afficher.
  bool get hasRealEmail =>
      email.isNotEmpty && !email.toLowerCase().endsWith('.local');

  factory AuthUser.fromJson(Map<String, dynamic> j) => AuthUser(
        id: (j['id'] ?? '') as String,
        email: (j['email'] ?? '') as String,
        name: (j['name'] ?? '') as String,
        role: (j['role'] ?? '') as String,
        scoopId: j['scoopId'] as String?,
        scoopName: j['scoopName'] as String?,
        permissions: [
          for (final p in (j['permissions'] as List? ?? const [])) p as String
        ],
        phone: _nonEmpty(j['phone']),
        sex: _nonEmpty(j['sex']),
        age: (j['age'] as num?)?.toInt(),
      );

  static String? _nonEmpty(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'name': name,
        'role': role,
        'scoopId': scoopId,
        'scoopName': scoopName,
        'permissions': permissions,
        'phone': phone,
        'sex': sex,
        'age': age,
      };

  bool can(String permission) => permissions.contains(permission);

  static const technicianRole = 'technicien';
  static const producerRole = 'producteur';
}

class PublicScoop {
  const PublicScoop({required this.id, required this.name});
  final String id;
  final String name;

  factory PublicScoop.fromJson(Map<String, dynamic> j) => PublicScoop(
        id: (j['id'] ?? '') as String,
        name: (j['name'] ?? '') as String,
      );
}

class PublicOrganisation {
  const PublicOrganisation(
      {required this.id, required this.name, this.village});
  final String id;
  final String name;
  final String? village;

  factory PublicOrganisation.fromJson(Map<String, dynamic> j) =>
      PublicOrganisation(
        id: (j['id'] ?? '') as String,
        name: (j['name'] ?? '') as String,
        village: j['village'] as String?,
      );
}

/// Réponse d’inscription : pas de jetons — validation coopérative requise.
class RegisterPending {
  const RegisterPending({required this.status, required this.message});
  final String status;
  final String message;

  factory RegisterPending.fromJson(Map<String, dynamic> j) => RegisterPending(
        status: (j['status'] ?? 'en attente') as String,
        message: (j['message'] ??
                'Inscription envoyée. Votre coopérative doit la valider.')
            as String,
      );
}

/// Auth mobile : inscription auto (tech/prod) + connexion téléphone + code 5 chiffres.
/// E-mail OTP conservé en mode test. Seed producteur local en fallback debug.
class AuthService extends GetxService {
  AuthService({ApiClient? client}) : _client = client ?? Get.find<ApiClient>() {
    device = DeviceService(_client);
  }

  final ApiClient _client;
  late final DeviceService device;

  Future<List<PublicScoop>> listPublicScoops() async {
    final data =
        await _client.get('/public/registration/scoops', auth: false) as List;
    return [
      for (final e in data)
        PublicScoop.fromJson(Map<String, dynamic>.from(e as Map))
    ];
  }

  Future<List<PublicOrganisation>> listPublicOrganisations(
      String scoopId) async {
    final data = await _client.get(
      '/public/registration/scoops/${Uri.encodeComponent(scoopId)}/organisations',
      auth: false,
    ) as List;
    return [
      for (final e in data)
        PublicOrganisation.fromJson(Map<String, dynamic>.from(e as Map))
    ];
  }

  /// Inscription tech ou producteur → statut « en attente ».
  Future<RegisterPending> registerAccount({
    required String role,
    required String firstName,
    required String lastName,
    required String phone,
    required String code,
    required String scoopId,
    String? organisationId,
    String? sex,
    int? age,
  }) async {
    final data = await _client.post(
      '/auth/register',
      auth: false,
      body: {
        'role': role,
        'firstName': firstName.trim(),
        'lastName': lastName.trim(),
        'phone': PhoneSn.forApi(phone),
        'code': code.trim(),
        'scoopId': scoopId,
        if (organisationId != null && organisationId.isNotEmpty)
          'organisationId': organisationId,
        if (sex != null) 'sex': sex,
        if (age != null) 'age': age,
      },
    );
    return RegisterPending.fromJson(data as Map<String, dynamic>);
  }

  Future<SignInChallenge> signIn(
      {required String email, required String password}) async {
    final data = await _client.post('/auth/sign-in',
        auth: false, body: {'email': email.trim(), 'password': password});
    return SignInChallenge.fromJson(data as Map<String, dynamic>);
  }

  Future<AuthUser> verifyOtp(
      {required String challengeId, required String code}) async {
    final data = await _client.post('/auth/otp/verify',
        auth: false, body: {'challengeId': challengeId, 'code': code});
    final map = data as Map<String, dynamic>;
    await _client.setTokens(
        accessToken: map['accessToken'] as String,
        refreshToken: map['refreshToken'] as String?);
    unawaited(device.register());
    return AuthUser.fromJson(map['user'] as Map<String, dynamic>);
  }

  /// Connexion téléphone + code 5 chiffres + bloc device (spec Aldrich).
  Future<AuthUser> signInByPhone({
    required String phone,
    required String code,
  }) async {
    final device = await DeviceService.buildSignInDevice(
      installationId: _client.installationId,
    );
    final data = await _client.post('/auth/phone/sign-in', auth: false, body: {
      'phone': PhoneSn.forApi(phone),
      'password': code.trim(),
      'device': device,
    });
    return _keepSession(data as Map<String, dynamic>);
  }

  /// Connexion technicien (alias historique → `/auth/phone/sign-in`).
  Future<AuthUser> signInTechnician(
          {required String phone, required String code}) =>
      signInByPhone(phone: phone, code: code);

  /// Inscription producteur (même contrat que [registerAccount]).
  Future<RegisterPending> registerProducer({
    required String phone,
    required String code,
    required String firstName,
    required String lastName,
    required String scoopId,
    String? organisationId,
    String? sex,
  }) {
    return registerAccount(
      role: AuthUser.producerRole,
      firstName: firstName,
      lastName: lastName,
      phone: phone,
      code: code,
      scoopId: scoopId,
      organisationId: organisationId,
      sex: sex,
    );
  }

  /// Connexion producteur API ; seed/local en secours debug si route absente.
  Future<AuthUser> signInProducer(
      {required String phone, required String code}) async {
    try {
      return await signInByPhone(phone: phone, code: code);
    } on ApiException catch (e) {
      if (!_isProducerApiMissing(e) && e.code != 'INVALID_CREDENTIALS') {
        rethrow;
      }
      if (e.code == 'INVALID_CREDENTIALS' && !_isProducerApiMissing(e)) {
        rethrow;
      }
      final local = Get.isRegistered<LocalProducerAuth>()
          ? Get.find<LocalProducerAuth>()
          : Get.put(LocalProducerAuth(), permanent: true);
      final user = await local.signIn(phone: phone, password: code);
      if (user == null) {
        // Réseau coupé : on le dit tel quel (« Pas de connexion »), au lieu
        // de parler d'un compte local que la personne n'a jamais créé.
        if (e.isRetryable) rethrow;
        throw ApiException(
          'NOT_FOUND',
          'Compte introuvable pour ce numéro. Vérifiez-le ou inscrivez-vous.',
          status: 404,
          details: kReleaseMode ? null : 'Réponse initiale : ${e.debugLine}',
        );
      }
      await _keepLocalProducerSession(user);
      return user;
    }
  }

  bool _isProducerApiMissing(ApiException e) {
    final raw = e.message.toLowerCase();
    return e.status == 404 ||
        e.code == 'NOT_FOUND' ||
        e.isRetryable ||
        raw.contains('cannot post') ||
        raw.contains('/auth/producer') ||
        raw.contains('not found');
  }

  Future<void> _keepLocalProducerSession(AuthUser user) async {
    final token = '${ApiClient.localTokenPrefix}${user.id}';
    await _client.setTokens(accessToken: token, refreshToken: token);
  }

  Future<AuthUser> _keepSession(Map<String, dynamic> map) async {
    await _client.setTokens(
        accessToken: map['accessToken'] as String,
        refreshToken: map['refreshToken'] as String?);
    unawaited(device.register());
    return AuthUser.fromJson(
        (map['user'] as Map<String, dynamic>?) ?? const {});
  }

  Future<SignInChallenge> resendOtp(SignInChallenge c) async {
    final data = await _client
        .post('/auth/otp/resend', auth: false, body: {'challengeId': c.id});
    final map = data as Map<String, dynamic>;
    return SignInChallenge(
      id: (map['challengeId'] as String?) ?? c.id,
      maskedEmail: (map['maskedEmail'] as String?) ?? c.maskedEmail,
      resendAvailableAt: (map['resendAvailableAt'] as num?)?.toInt() ?? 0,
    );
  }

  Future<AuthUser> me() async {
    final user =
        AuthUser.fromJson(await _client.get('/me') as Map<String, dynamic>);
    unawaited(device.register());
    return user;
  }

  Future<void> logout() async {
    try {
      await _client.post('/auth/logout');
    } catch (e) {
      debugPrint('[ERROR][AuthService.logout] $e');
    }
    await _client.clearTokens();
  }
}
