import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';

typedef JsonMap = Map<String, dynamic>;

final authRepositoryProvider = Provider<AdminAuthRepository>((ref) {
  return AdminAuthRepository(ref.watch(apiClientProvider));
});

/// Typed response for `/auth/admin/login` and `/auth/verify-otp` in the Admin App.
class AdminAuthSessionResult {
  static const List<String> rolePrecedence = [
    'SUPER_ADMIN',
    'ADMINISTRATOR',
    'SUPPORT',
  ];

  static const Set<String> allowedAdminRoles = {
    'SUPER_ADMIN',
    'ADMINISTRATOR',
    'SUPPORT',
  };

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

  bool get hasAllowedAdminRole => effectiveAdminRole.isNotEmpty;

  String get effectiveAdminRole =>
      resolveEffectiveAdminRole(activeRole: activeRole, roles: roles) ?? '';

  /// Resolves the highest-privilege allowed admin role from `activeRole` or `roles`.
  static String? resolveEffectiveAdminRole({
    String? activeRole,
    Iterable<dynamic>? roles,
  }) {
    final normalizedActive = activeRole?.trim().toUpperCase() ?? '';
    if (allowedAdminRoles.contains(normalizedActive)) {
      return normalizedActive;
    }

    if (roles != null) {
      final normalizedRoles = roles
          .map((e) => e?.toString().trim().toUpperCase() ?? '')
          .where((e) => e.isNotEmpty)
          .toSet();

      for (final candidate in rolePrecedence) {
        if (normalizedRoles.contains(candidate)) {
          return candidate;
        }
      }
    }

    return null;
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

  static String? _firstNonEmpty(List<dynamic> values) {
    for (final value in values) {
      final str = value?.toString().trim();
      if (str != null && str.isNotEmpty) {
        return str;
      }
    }
    return null;
  }

  static List<String> _parseRoles(dynamic primary, dynamic fallback) {
    List<String> extract(dynamic source) {
      if (source is! List) return const [];
      return source
          .map((e) => e?.toString().trim().toUpperCase() ?? '')
          .where((e) => e.isNotEmpty)
          .toList();
    }

    final primaryRoles = extract(primary);
    if (primaryRoles.isNotEmpty) return primaryRoles;
    return extract(fallback);
  }

  factory AdminAuthSessionResult.fromJson(JsonMap rawJson) {
    final json = rawJson['data'] is Map
        ? JsonMap.from(rawJson['data'] as Map)
        : rawJson;

    final userMap = json['user'] is Map
        ? JsonMap.from(json['user'] as Map)
        : null;

    final parsedRoles = _parseRoles(userMap?['roles'], json['roles']);

    final activeRole =
        (_firstNonEmpty([
                  json['activeRole'],
                  userMap?['activeRole'],
                  userMap?['role'],
                  json['role'],
                ]) ??
                '')
            .toUpperCase();

    final needsVerification =
        json['needsVerification'] == true ||
        json['requiresOtp'] == true ||
        userMap?['needsVerification'] == true;

    return AdminAuthSessionResult(
      token: _firstNonEmpty([json['accessToken'], json['token']]),
      activeRole: activeRole,
      roles: parsedRoles.isNotEmpty
          ? parsedRoles
          : (activeRole.isNotEmpty ? <String>[activeRole] : const []),
      needsVerification: needsVerification,
      verificationMethod: _firstNonEmpty([json['method']]),
      userId: _firstNonEmpty([userMap?['id'], json['id'], json['userId']]),
      message: _firstNonEmpty([json['message']]),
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
    final rawMessage = payload['message']?.toString().trim();
    return OtpDispatchResult(
      message: (rawMessage != null && rawMessage.isNotEmpty)
          ? rawMessage
          : 'Новый код подтверждения отправлен',
      cooldownSeconds: cd,
    );
  }
}

class AdminAuthRepository {
  static const String appContext = kAppContext;

  final ApiClient _api;

  AdminAuthRepository(this._api);

  JsonMap _requireMap(dynamic raw, String fallbackError) {
    if (raw is JsonMap) return raw;
    if (raw is Map) return JsonMap.from(raw);
    throw ApiException(fallbackError);
  }

  JsonMap _unwrapEnvelope(JsonMap map) {
    return map['data'] is Map ? JsonMap.from(map['data'] as Map) : map;
  }

  /// Normalizes Russian phone numbers to `7XXXXXXXXXX` or lowercases emails,
  /// while leaving non-phone lettered inputs intact so validation surfaces clearly.
  String normalizeIdentifier(String raw) {
    final trimmed = raw.trim();
    if (trimmed.contains('@')) {
      return trimmed.toLowerCase();
    }
    if (RegExp(r'[a-zA-Zа-яА-ЯёЁ]').hasMatch(trimmed)) {
      return trimmed;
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
      final map = _requireMap(
        response.data,
        'Некорректный ответ сервера при входе',
      );
      return AdminAuthSessionResult.fromJson(map);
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
      final map = _requireMap(
        response.data,
        'Некорректный ответ сервера при проверке кода',
      );
      return AdminAuthSessionResult.fromJson(map);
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
      final map = _requireMap(
        response.data,
        'Некорректный ответ сервера при повторной отправке кода',
      );
      return OtpDispatchResult.fromJson(map);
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
      final payload = _unwrapEnvelope(
        _requireMap(
          response.data,
          'Некорректный ответ сервера при сбросе пароля',
        ),
      );
      final message = payload['message']?.toString().trim();
      return (message != null && message.isNotEmpty)
          ? message
          : 'Код для сброса пароля отправлен';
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
      final payload = _unwrapEnvelope(
        _requireMap(
          response.data,
          'Некорректный ответ сервера при смене пароля',
        ),
      );
      final message = payload['message']?.toString().trim();
      return (message != null && message.isNotEmpty)
          ? message
          : 'Пароль успешно изменен';
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }
}
