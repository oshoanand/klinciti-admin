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
  final api = ref.watch(apiClientProvider);
  final repo = ref.watch(authRepositoryProvider);
  final socket = ref.watch(socketServiceProvider);
  final controller = AuthController(api, repo, ref);

  final unauthorizedSub = api.onUnauthorizedStream.listen((_) {
    unawaited(controller.clearSession());
  });
  final socketAuthSub = socket.onAuthRejectedStream.listen((_) {
    unawaited(controller.clearSession());
  });

  ref.onDispose(() {
    unauthorizedSub.cancel();
    socketAuthSub.cancel();
  });

  return controller;
});

// ==========================================
// 4. AUTH CONTROLLER IMPLEMENTATION (ADMIN APP)
// ==========================================
class AuthController {
  static const String _userIdKey = StorageKeys.userId;
  static const String _userDataKey = StorageKeys.userData;

  final ApiClient _api;
  final AdminAuthRepository _repo;
  final Ref _ref;

  Future<void>? _clearSessionInFlight;

  AuthController(this._api, this._repo, this._ref);

  void _debugLog(String message) {
    if (kDebugMode) {
      log(message, name: 'AdminAuthController');
    }
  }

  int _bumpSessionEpoch() {
    return ++_ref.read(authSessionEpochProvider.notifier).state;
  }

  String normalizeIdentifier(String raw) => _repo.normalizeIdentifier(raw);
  String? _resolveAllowedAdminRole(UserMap userData) {
    final activeRole = (userData['activeRole'] ?? userData['role'] ?? '')
        .toString();
    final rawRoles = userData['roles'];
    return AdminAuthSessionResult.resolveEffectiveAdminRole(
      activeRole: activeRole,
      roles: rawRoles is Iterable ? rawRoles : null,
    );
  }

  /// Context-free teardown for 401/403 interceptors, socket auth rejections,
  /// manual logout, and corrupt-storage recovery.
  Future<void> clearSession() {
    return _clearSessionInFlight ??= () async {
      try {
        _ref.read(socketServiceProvider).disconnect();

        await Future.wait([
          _api.clearSession(),
          _ref.read(notificationServiceProvider).clearLocalNotificationState(),
        ]);

        _ref.read(isAuthenticatedProvider.notifier).state = false;
        _ref.read(currentUserProvider.notifier).state = null;
        _ref.read(activeChatSessionProvider.notifier).state = null;
        _bumpSessionEpoch();
      } finally {
        _clearSessionInFlight = null;
      }
    }();
  }

  bool _isJwtExpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return false;
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (payload is! Map) return false;
      final exp = payload['exp'];
      if (exp is! num) return false;
      final expiry = DateTime.fromMillisecondsSinceEpoch(
        exp.toInt() * 1000,
        isUtc: true,
      );
      return DateTime.now().toUtc().isAfter(expiry);
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------
  // APP STARTUP CHECK
  // ------------------------------------------
  Future<void> checkInitialAuth() async {
    try {
      final results = await Future.wait<String?>([
        _api.getToken(),
        _api.storage.read(key: _userIdKey),
        _api.storage.read(key: _userDataKey),
      ]);

      final token = results[0]?.trim();
      final userId = results[1]?.trim();
      final userDataStr = results[2];

      if (token != null &&
          token.isNotEmpty &&
          userId != null &&
          userId.isNotEmpty &&
          userDataStr != null &&
          userDataStr.isNotEmpty) {
        if (_isJwtExpired(token)) {
          _debugLog('⚠️ Stored admin JWT is expired; clearing session.');
          await clearSession();
          return;
        }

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
        final sessionEpoch = _bumpSessionEpoch();

        unawaited(
          _initRealtimeServices(
            userId,
            role: allowedRole,
            sessionEpoch: sessionEpoch,
            token: token,
          ),
        );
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
      throw const ApiException('Сервер не вернул токен или ID администратора');
    }

    if (!result.hasAllowedAdminRole) {
      throw const ApiException(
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
      _api.saveToken(token),
      _api.storage.write(key: _userIdKey, value: userId),
      _api.storage.write(key: _userDataKey, value: jsonEncode(normalizedUser)),
    ]);

    _ref.read(currentUserProvider.notifier).state = normalizedUser;
    _ref.read(isAuthenticatedProvider.notifier).state = true;
    _ref.read(activeChatSessionProvider.notifier).state = null;
    final sessionEpoch = _bumpSessionEpoch();

    unawaited(
      _initRealtimeServices(
        userId,
        role: effectiveRole,
        sessionEpoch: sessionEpoch,
        token: token,
      ),
    );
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
    try {
      await _api.storage.write(key: _userDataKey, value: jsonEncode(merged));
    } catch (e) {
      _debugLog('⚠️ Failed to persist updated admin profile: $e');
    }
  }

  // ------------------------------------------
  // LOGOUT & TEARDOWN
  // ------------------------------------------
  Future<void> logout([BuildContext? context]) async {
    try {
      await _ref
          .read(notificationServiceProvider)
          .unregisterTokenOnLogout()
          .timeout(const Duration(seconds: 3));
    } catch (e) {
      _debugLog('⚠️ Admin FCM logout cleanup error (ignored): $e');
    } finally {
      await clearSession();

      if (context != null && context.mounted) {
        context.go(AppRoutes.login);
      }
    }
  }

  // ------------------------------------------
  // REAL-TIME SERVICES (EPOCH-GUARDED)
  // ------------------------------------------
  Future<void> _initRealtimeServices(
    String userId, {
    required String role,
    required int sessionEpoch,
    required String token,
  }) async {
    bool isStale() =>
        !_ref.read(isAuthenticatedProvider) ||
        _ref.read(authSessionEpochProvider) != sessionEpoch;

    if (isStale()) return;

    await Future.wait([
      _ref
          .read(notificationServiceProvider)
          .registerTokenAfterLogin()
          .catchError((Object e) {
            _debugLog('⚠️ Admin FCM token registration skipped: $e');
          }),
      _ref
          .read(socketServiceProvider)
          .connect(userId, role: role, tokenOverride: token)
          .catchError((Object e) {
            _debugLog('⚠️ Admin Socket connection skipped: $e');
          }),
    ]);

    // Disconnect if the user logged out or switched accounts while connecting
    if (isStale()) {
      _ref.read(socketServiceProvider).disconnect();
    }
  }
}
