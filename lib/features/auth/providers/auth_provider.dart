import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/router/route_names.dart';
import '../../../core/socket/socket_service.dart';
import '../../chat/providers/active_chat_provider.dart';
import '../data/auth_repository.dart';

typedef UserMap = Map<String, dynamic>;

// ==========================================
// 1. GLOBAL AUTH STATE
// ==========================================
final isAuthenticatedProvider = StateProvider<bool>((ref) => false);
final currentUserProvider = StateProvider<UserMap?>((ref) => null);

/// Incremented on every login, account switch, or logout so all admin-scoped
/// providers (chat, notifications, workers, jobs, wallets) automatically
/// dispose and refetch without circular imports.
final authSessionEpochProvider = StateProvider<int>((ref) => 0);

final currentAdminRoleProvider = Provider<String>((ref) {
  final user = ref.watch(currentUserProvider);
  return (user?['activeRole'] ?? user?['role'] ?? '')
      .toString()
      .trim()
      .toUpperCase();
});

final isSuperAdminProvider = Provider<bool>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return false;
  final role = ref.watch(currentAdminRoleProvider);
  return user['isSuperAdmin'] == true ||
      user['is_super_admin'] == true ||
      role == 'SUPER_ADMIN' ||
      role == 'ADMINISTRATOR';
});

// ==========================================
// 2. ENUMS FOR OTP CONTEXT
// ==========================================
enum OtpContext {
  auth,
  @Deprecated('Admin app does not support self-registration')
  register,
  reset,
}

// ==========================================
// 3. AUTH CONTROLLER PROVIDER
// ==========================================
final authControllerProvider = Provider<AuthController>((ref) {
  return AuthController(
    ref.watch(apiClientProvider),
    ref.watch(authRepositoryProvider),
    ref,
  );
});

// ==========================================
// 4. AUTH CONTROLLER IMPLEMENTATION (ADMIN APP)
// ==========================================
class AuthController {
  static const String _jwtKey = StorageKeys.jwtToken;
  static const String _userIdKey = StorageKeys.userId;
  static const String _userDataKey = StorageKeys.userData;

  final ApiClient _api;
  final AdminAuthRepository _repo;
  final Ref _ref;

  AuthController(this._api, this._repo, this._ref);

  void _debugLog(String message) {
    if (kDebugMode) {
      log(message, name: 'AdminAuthController');
    }
  }

  void _bumpSessionEpoch() {
    _ref.read(authSessionEpochProvider.notifier).state++;
  }

  String normalizeIdentifier(String raw) => _repo.normalizeIdentifier(raw);

  String? _resolveAllowedAdminRole(UserMap userData) {
    final activeRole = (userData['activeRole'] ?? userData['role'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    if (AdminAuthSessionResult.allowedAdminRoles.contains(activeRole)) {
      return activeRole;
    }

    final rawRoles = userData['roles'];
    if (rawRoles is List) {
      for (final r in rawRoles) {
        final normalized = r?.toString().trim().toUpperCase() ?? '';
        if (AdminAuthSessionResult.allowedAdminRoles.contains(normalized)) {
          return normalized;
        }
      }
    }
    return null;
  }

  // ------------------------------------------
  // APP STARTUP CHECK
  // ------------------------------------------
  Future<void> checkInitialAuth() async {
    try {
      final results = await Future.wait([
        _api.storage.read(key: _jwtKey),
        _api.storage.read(key: _userIdKey),
        _api.storage.read(key: _userDataKey),
      ]);

      final token = results[0];
      final userId = results[1];
      final userDataStr = results[2];

      if (token != null &&
          token.isNotEmpty &&
          userId != null &&
          userId.isNotEmpty &&
          userDataStr != null &&
          userDataStr.isNotEmpty) {
        final decoded = jsonDecode(userDataStr);
        if (decoded is! Map) {
          throw const FormatException('Corrupt user_data format');
        }

        final userData = Map<String, dynamic>.from(decoded);
        final allowedRole = _resolveAllowedAdminRole(userData);
        if (allowedRole == null) {
          _debugLog(
            '⚠️ Stored session lacks a valid ADMINISTRATOR/SUPPORT role; clearing.',
          );
          await clearSession();
          return;
        }

        _ref.read(currentUserProvider.notifier).state = userData;
        _ref.read(isAuthenticatedProvider.notifier).state = true;
        _bumpSessionEpoch();

        unawaited(_initRealtimeServices(userId, role: allowedRole));
      } else {
        await clearSession();
      }
    } catch (e) {
      _debugLog('⚠️ Admin initial auth check failed, clearing session: $e');
      await clearSession();
    }
  }

  // ------------------------------------------
  // LOGIN, OTP & PASSWORD RECOVERY
  // ------------------------------------------
  Future<bool> login(String identifier, String password) async {
    final result = await _repo.login(
      identifier: identifier,
      password: password,
    );

    if (result.needsVerification || !result.isAuthenticated) {
      return false; // Route UI to OTP verification
    }

    await saveAuthSession(result);
    return true;
  }

  Future<String> forgotPassword(String identifier) {
    return _repo.forgotPassword(identifier);
  }

  Future<bool> verifyOtp(
    String identifier,
    String otp,
    OtpContext contextType,
  ) async {
    final result = await _repo.verifyOtp(
      identifier: identifier,
      otp: otp,
      contextStr: contextType.name,
    );

    if (contextType == OtpContext.reset) {
      return true;
    }

    await saveAuthSession(result);
    return true;
  }

  Future<OtpDispatchResult> resendOtp(
    String identifier,
    OtpContext contextType,
  ) {
    return _repo.resendOtp(
      identifier: identifier,
      contextStr: contextType.name,
    );
  }

  Future<String> resetPassword(
    String identifier,
    String otp,
    String newPassword,
  ) {
    return _repo.resetPassword(
      identifier: identifier,
      otp: otp,
      newPassword: newPassword,
    );
  }

  // ------------------------------------------
  // SAVE SESSION & CONNECT REAL-TIME SERVICES
  // ------------------------------------------
  Future<void> saveAuthSession(AdminAuthSessionResult result) async {
    final token = (result.token ?? '').trim();
    final userId = (result.userId ?? result.user?['id']?.toString() ?? '')
        .trim();

    if (token.isEmpty || userId.isEmpty) {
      throw ApiException('Сервер не вернул токен или ID администратора');
    }

    if (!result.hasAllowedAdminRole) {
      throw ApiException(
        'Доступ запрещен: требуется учетная запись администратора или поддержки.',
        statusCode: 403,
        code: ApiException.roleNotEnabledCode,
      );
    }

    final previousUserId = _ref.read(currentUserProvider)?['id']?.toString();
    if (previousUserId != null && previousUserId != userId) {
      _ref.read(socketServiceProvider).disconnect();
    }

    final normalizedUser = result.toNormalizedUserMap();
    final effectiveRole = result.effectiveAdminRole;

    await Future.wait([
      _api.storage.write(key: _jwtKey, value: token),
      _api.storage.write(key: _userIdKey, value: userId),
      _api.storage.write(key: _userDataKey, value: jsonEncode(normalizedUser)),
    ]);

    _ref.read(currentUserProvider.notifier).state = normalizedUser;
    _ref.read(isAuthenticatedProvider.notifier).state = true;
    _ref.read(activeChatSessionProvider.notifier).state = null;
    _bumpSessionEpoch();

    unawaited(_initRealtimeServices(userId, role: effectiveRole));
  }

  Future<void> saveSession(Map<String, dynamic> data) async {
    final result = AdminAuthSessionResult.fromJson(data);
    await saveAuthSession(result);
  }

  /// Syncs Riverpod state and secure storage after admin profile updates.
  Future<void> updateCurrentUser(Map<String, dynamic> updatedFields) async {
    final current = _ref.read(currentUserProvider);
    if (current == null) return;

    final merged = <String, dynamic>{...current, ...updatedFields};
    _ref.read(currentUserProvider.notifier).state = merged;
    await _api.storage.write(key: _userDataKey, value: jsonEncode(merged));
  }

  // ------------------------------------------
  // LOGOUT & TEARDOWN
  // ------------------------------------------
  Future<void> logout(BuildContext context) async {
    try {
      await _ref.read(notificationServiceProvider).unregisterTokenOnLogout();
    } catch (e) {
      _debugLog('⚠️ Admin FCM logout cleanup error (ignored): $e');
    } finally {
      await clearSession();

      if (context.mounted) {
        context.go(AppRoutes.login);
      }
    }
  }

  /// Context-free teardown for 401/403 interceptors and corrupt-storage recovery.
  Future<void> clearSession() async {
    _ref.read(socketServiceProvider).disconnect();

    await Future.wait([
      _api.storage.delete(key: _jwtKey),
      _api.storage.delete(key: _userIdKey),
      _api.storage.delete(key: _userDataKey),
    ]);

    _ref.read(isAuthenticatedProvider.notifier).state = false;
    _ref.read(currentUserProvider.notifier).state = null;
    _ref.read(activeChatSessionProvider.notifier).state = null;
    _bumpSessionEpoch();
  }

  // ------------------------------------------
  // REAL-TIME SERVICES (DECOUPLED)
  // ------------------------------------------
  Future<void> _initRealtimeServices(
    String userId, {
    required String role,
  }) async {
    await Future.wait([
      _ref
          .read(notificationServiceProvider)
          .registerTokenAfterLogin()
          .catchError((Object e) {
            _debugLog('⚠️ Admin FCM token registration skipped: $e');
          }),
      _ref.read(socketServiceProvider).connect(userId, role: role).catchError((
        Object e,
      ) {
        _debugLog('⚠️ Admin Socket connection skipped: $e');
      }),
    ]);
  }
}
