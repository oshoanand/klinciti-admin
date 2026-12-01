import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';

typedef JsonMap = Map<String, dynamic>;

final authRepositoryProvider = Provider<AdminAuthRepository>((ref) {
  return AdminAuthRepository(ref.watch(apiClientProvider));
});

/// Typed response for `/auth/admin/login` and `/auth/verify-otp` in the Admin App.
class AdminAuthSessionResult {
  static const Set<String> allowedAdminRoles = {'ADMINISTRATOR', 'SUPPORT'};

  final String? token;
  final String activeRole;
  final List<String> roles;
  final bool needsVerification;
  final String? verificationMethod; // 'email' | 'mobile'
  final String? userId;
  final String? message;
  final JsonMap? user;

  const AdminAuthSessionResult({
    this.token,
    required this.activeRole,
    this.roles = const [],
    this.needsVerification = false,
    this.verificationMethod,
    this.userId,
    this.message,
    this.user,
  });

  bool get isAuthenticated =>
      !needsVerification && token != null && token!.isNotEmpty;

  bool get hasAllowedAdminRole {
    if (allowedAdminRoles.contains(activeRole)) return true;
    return roles.any(allowedAdminRoles.contains);
  }

  String get effectiveAdminRole {
    if (allowedAdminRoles.contains(activeRole)) return activeRole;
    for (final r in roles) {
      if (allowedAdminRoles.contains(r)) return r;
    }
    return '';
  }

  /// Normalized user map ready for `currentUserProvider` & secure storage.
  JsonMap toNormalizedUserMap() {
    final uid = (userId ?? user?['id']?.toString() ?? '').trim();
    final role = effectiveAdminRole;
    final effectiveRoles = roles.isNotEmpty
        ? roles
        : (role.isNotEmpty ? <String>[role] : <String>[]);

    return <String, dynamic>{
      ...?user,
      if (uid.isNotEmpty) 'id': uid,
      'role': role,
      'activeRole': role,
      'roles': effectiveRoles,
      'appContext': kAppContext,
    };
  }

  factory AdminAuthSessionResult.fromJson(JsonMap rawJson) {
    final json = rawJson['data'] is Map
        ? JsonMap.from(rawJson['data'] as Map)
        : rawJson;

    final userMap = json['user'] is Map
        ? JsonMap.from(json['user'] as Map)
        : null;

    final rawRoles = userMap?['roles'] ?? json['roles'];
    final parsedRoles = rawRoles is List
        ? rawRoles
              .map((e) => e?.toString().trim().toUpperCase() ?? '')
              .where((e) => e.isNotEmpty)
              .toList()
        : <String>[];

    final activeRole =
        (json['activeRole'] ??
                userMap?['activeRole'] ??
                userMap?['role'] ??
                json['role'] ??
                '')
            .toString()
            .trim()
            .toUpperCase();

    final needsVerification =
        json['needsVerification'] == true ||
        json['requiresOtp'] == true ||
        userMap?['needsVerification'] == true;

    return AdminAuthSessionResult(
      token: (json['accessToken'] ?? json['token'])?.toString().trim(),
      activeRole: activeRole,
      roles: parsedRoles.isNotEmpty
          ? parsedRoles
          : (activeRole.isNotEmpty ? <String>[activeRole] : const []),
      needsVerification: needsVerification,
      verificationMethod: json['method']?.toString().trim(),
      userId: (userMap?['id'] ?? json['id'] ?? json['userId'])
          ?.toString()
          .trim(),
      message: json['message']?.toString(),
      user: userMap,
    );
  }
}

class OtpDispatchResult {
  final String message;
  final int cooldownSeconds;

  const OtpDispatchResult({required this.message, this.cooldownSeconds = 50});

  factory OtpDispatchResult.fromJson(JsonMap json) {
    final payload = json['data'] is Map
        ? JsonMap.from(json['data'] as Map)
        : json;
    final cd = payload['cooldownSeconds'] is num
        ? (payload['cooldownSeconds'] as num).toInt()
        : int.tryParse(payload['cooldownSeconds']?.toString() ?? '') ?? 50;
    return OtpDispatchResult(
      message:
          payload['message']?.toString() ?? 'Новый код подтверждения отправлен',
      cooldownSeconds: cd,
    );
  }
}

class AdminAuthRepository {
  static const String appContext = kAppContext;

  final ApiClient _api;

  AdminAuthRepository(this._api);

  JsonMap _asMap(dynamic raw) {
    if (raw is JsonMap) return raw;
    if (raw is Map) return JsonMap.from(raw);
    return <String, dynamic>{};
  }

  /// Normalizes Russian phone numbers to `7XXXXXXXXXX` or lowercases emails.
  String normalizeIdentifier(String raw) {
    final trimmed = raw.trim();
    if (trimmed.contains('@')) {
      return trimmed.toLowerCase();
    }
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 10) return '7$digits';
    if (digits.length == 11 && digits.startsWith('8')) {
      return '7${digits.substring(1)}';
    }
    return digits;
  }

  /// Maps OTP context to backend Zod enum: `AUTH` | `RESET` (no `REGISTER` in Admin app).
  String normalizeOtpContext(String contextStr) {
    final upper = contextStr.trim().toUpperCase();
    if (upper == 'RESET') return 'RESET';
    return 'AUTH';
  }

  // ==========================================
  // 1. ADMIN / SUPPORT LOGIN
  // ==========================================

  /// POST /api/auth/admin/login
  Future<AdminAuthSessionResult> login({
    required String identifier,
    required String password,
  }) async {
    try {
      final response = await _api.dio.post(
        '/auth/admin/login',
        data: {
          'identifier': normalizeIdentifier(identifier),
          'password': password,
          'appContext': appContext,
        },
      );
      if (response.data is! Map) {
        throw ApiException('Некорректный ответ сервера при входе');
      }
      return AdminAuthSessionResult.fromJson(_asMap(response.data));
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  // ==========================================
  // 2. OTP VERIFICATION & RESEND
  // ==========================================

  /// POST /api/auth/verify-otp
  Future<AdminAuthSessionResult> verifyOtp({
    required String identifier,
    required String otp,
    required String contextStr,
  }) async {
    try {
      final validContext = normalizeOtpContext(contextStr);
      final response = await _api.dio.post(
        '/auth/verify-otp',
        data: {
          'identifier': normalizeIdentifier(identifier),
          'otp': otp.trim(),
          'context': validContext,
          'appContext': appContext,
        },
      );
      return AdminAuthSessionResult.fromJson(_asMap(response.data));
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/auth/resend-otp
  Future<OtpDispatchResult> resendOtp({
    required String identifier,
    required String contextStr,
  }) async {
    try {
      final validContext = normalizeOtpContext(contextStr);
      final response = await _api.dio.post(
        '/auth/resend-otp',
        data: {
          'identifier': normalizeIdentifier(identifier),
          'context': validContext,
          'appContext': appContext,
        },
      );
      return OtpDispatchResult.fromJson(_asMap(response.data));
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  // ==========================================
  // 3. PASSWORD RECOVERY
  // ==========================================

  /// POST /api/auth/forgot-password
  Future<String> forgotPassword(String identifier) async {
    try {
      final response = await _api.dio.post(
        '/auth/forgot-password',
        data: {
          'identifier': normalizeIdentifier(identifier),
          'appContext': appContext,
        },
      );
      return _asMap(response.data)['message']?.toString() ??
          'Код для сброса пароля отправлен';
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/auth/reset-password
  Future<String> resetPassword({
    required String identifier,
    required String otp,
    required String newPassword,
  }) async {
    try {
      final response = await _api.dio.post(
        '/auth/reset-password',
        data: {
          'identifier': normalizeIdentifier(identifier),
          'otp': otp.trim(),
          'newPassword': newPassword,
          'appContext': appContext,
        },
      );
      return _asMap(response.data)['message']?.toString() ??
          'Пароль успешно изменен';
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }
}
