import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../../features/cash_control/providers/admin_cash_control_provider.dart';
import '../../features/chat/providers/active_chat_provider.dart';
import '../../features/jobs/providers/job_detail_provider.dart'
    show jobDetailProvider;
import '../../features/jobs/providers/job_provider.dart'
    show jobStatsProvider, jobsListProvider;
import '../../features/reviews/providers/admin_reviews_provider.dart'
    show adminReviewStatsProvider, adminReviewsListProvider;
import '../../features/workers/providers/workers_provider.dart'
    show workerDetailProvider, workerStatsProvider;
import '../network/api_client.dart';
import '../router/app_router.dart';
import '../router/route_names.dart';
import '../socket/socket_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (kDebugMode) {
    log(
      'Background Admin FCM received: ${message.messageId}',
      name: 'AdminNotificationService',
    );
  }
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final service = NotificationService(
    ref,
    ref.watch(apiClientProvider),
    rootNavigatorKey,
    ref.watch(socketServiceProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

class NotificationService with WidgetsBindingObserver {
  static const String _urgentChannelId = 'klinciti_high_priority';
  static const String _generalChannelId = 'klinciti_general';
  static const Duration _dedupeWindow = Duration(seconds: 60);

  static const Set<String> _shellBranchPaths = {
    AppRoutes.home,
    AppRoutes.customers,
    AppRoutes.workers,
    AppRoutes.chatList,
  };

  static const Set<String> _publicAuthRoutes = {
    AppRoutes.login,
    '/forgot-password',
    '/otp',
    '/reset-password',
  };

  static const List<String> _privilegedAdminOnlyPrefixes = [
    AppRoutes.finance,
    AppRoutes.cashSettings,
    AppRoutes.staffList,
    AppRoutes.staffCreate,
    AppRoutes.staffDetail,
    '/admin/broadcast',
  ];

  static const Set<String> _reviewSubTypes = {
    'ADMIN_REVIEW_ALERT',
    'ADMIN_REVIEW_APPEAL',
  };

  final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localPlugin =
      FlutterLocalNotificationsPlugin();

  final Ref _ref;
  final ApiClient _apiClient;
  final GlobalKey<NavigatorState> _navigatorKey;
  final SocketService _socketService;

  final Map<String, DateTime> _recentNotificationIds = {};

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onMessageOpenedSub;
  Timer? _terminatedRouteTimer;
  Future<void>? _initInFlight;

  bool _isInitialized = false;
  bool _isObserverAttached = false;
  bool _isLocalPluginReady = false;
  bool _isDisposed = false;
  bool _isAppInForeground = true;
  String? _lastRegisteredToken;
  String? _lastRegisteredUserId;

  NotificationService(
    this._ref,
    this._apiClient,
    this._navigatorKey,
    this._socketService,
  );

  void _debugLog(String message) {
    if (kDebugMode) {
      log(message, name: 'AdminNotificationService');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppInForeground = state == AppLifecycleState.resumed;
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _terminatedRouteTimer?.cancel();
    _terminatedRouteTimer = null;
    if (_isObserverAttached) {
      WidgetsBinding.instance.removeObserver(this);
      _isObserverAttached = false;
    }
    _socketService.stopListening('notification', _handleSocketMessage);
    _tokenRefreshSub?.cancel();
    _onMessageSub?.cancel();
    _onMessageOpenedSub?.cancel();
  }

  Future<void> initialize() {
    if (_isInitialized || _isDisposed) return Future.value();
    return _initInFlight ??= _performInitialize().whenComplete(() {
      _initInFlight = null;
    });
  }

  Future<void> _performInitialize() async {
    if (!_isObserverAttached) {
      WidgetsBinding.instance.addObserver(this);
      _isObserverAttached = true;
    }

    final currentLifecycle = WidgetsBinding.instance.lifecycleState;
    _isAppInForeground =
        currentLifecycle == null ||
        currentLifecycle == AppLifecycleState.resumed;

    await _initLocalNotifications();
    if (_isDisposed) return;

    _socketService.listen('notification', _handleSocketMessage);

    // 1. Background -> Foreground FCM tap
    await _onMessageOpenedSub?.cancel();
    _onMessageOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;
      final data = Map<String, dynamic>.from(msg.data);
      if (!_matchesAdminContext(data)) return;
      _refreshStateForEvent(data);
      _routeFromData(data);
    });

    // 2. Terminated -> Launched via FCM tap
    final initialMessage = await _fcm.getInitialMessage();
    if (_isDisposed) return;

    if (initialMessage != null) {
      final data = Map<String, dynamic>.from(initialMessage.data);
      if (_matchesAdminContext(data)) {
        _scheduleTerminatedRoute(data);
      }
    } else {
      // 3. Terminated -> Launched via local notification tap
      final launchDetails = await _localPlugin
          .getNotificationAppLaunchDetails();
      if (_isDisposed) return;

      final launchPayload = launchDetails?.notificationResponse?.payload;
      if (launchDetails?.didNotificationLaunchApp == true &&
          launchPayload != null &&
          launchPayload.isNotEmpty) {
        final decoded = _decodeJsonMap(launchPayload);
        if (decoded != null && _matchesAdminContext(decoded)) {
          _scheduleTerminatedRoute(decoded);
        }
      }
    }

    // Attach FCM streams unconditionally so silent dashboard invalidations and
    // later OS-settings permission opt-ins work without requiring an app restart.
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = _fcm.onTokenRefresh.listen((newToken) {
      if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;
      unawaited(_registerDeviceToken(newToken, forceRegister: true));
    });

    await _onMessageSub?.cancel();
    _onMessageSub = FirebaseMessaging.onMessage.listen(
      _handleFcmForegroundMessage,
    );

    final settings = await _fcm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: true,
    );

    if (_isDisposed) return;

    if ((settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional) &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS) {
      await _fcm.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: true,
        sound: false,
      );
    }

    _isInitialized = true;
  }

  void _scheduleTerminatedRoute(Map<String, dynamic> data, {int attempt = 0}) {
    if (_isDisposed || attempt > 12) return;

    _terminatedRouteTimer?.cancel();
    _terminatedRouteTimer = Timer(
      Duration(milliseconds: attempt == 0 ? 350 : 250),
      () {
        if (_isDisposed) return;
        final navContext = _navigatorKey.currentContext;
        final isAuth = _ref.read(isAuthenticatedProvider);

        if (navContext == null || !navContext.mounted || !isAuth) {
          _scheduleTerminatedRoute(data, attempt: attempt + 1);
          return;
        }

        _refreshStateForEvent(data);
        _routeFromData(data);
      },
    );
  }

  Future<void> _initLocalNotifications() async {
    if (_isLocalPluginReady) return;

    final androidPlugin = _localPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _urgentChannelId,
        'Системные уведомления Admin',
        description: 'Новые заявки, споры, модерация и финансовые оповещения',
        importance: Importance.max,
        enableVibration: true,
        playSound: true,
      ),
    );

    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _generalChannelId,
        'Общие уведомления Admin',
        description: 'Информационные оповещения и сводки',
        importance: Importance.defaultImportance,
        enableVibration: false,
        playSound: true,
      ),
    );

    const androidInit = AndroidInitializationSettings(
      '@drawable/ic_stat_klinciti',
    );
    const iosInit = DarwinInitializationSettings();

    await _localPlugin.initialize(
      const InitializationSettings(android: androidInit, iOS: iosInit),
      onDidReceiveNotificationResponse: _onSelectNotification,
    );

    _isLocalPluginReady = true;
  }

  Map<String, dynamic>? _decodeJsonMap(dynamic raw) {
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    return null;
  }

  bool _matchesAdminContext(Map<String, dynamic> data) {
    final nested = _decodeJsonMap(data['data']);
    final raw =
        (data['appContext'] ??
                data['app_context'] ??
                nested?['appContext'] ??
                nested?['app_context'])
            ?.toString()
            .trim()
            .toUpperCase();
    if (raw == null || raw.isEmpty) return true;
    return raw == kAppContext ||
        raw == 'ADMINISTRATOR' ||
        raw == 'ADMIN' ||
        raw == 'SUPER_ADMIN' ||
        raw == 'SUPPORT';
  }

  String _currentAdminId() {
    try {
      final user = _ref.read(currentUserProvider);
      return (user?['id'] ?? user?['user_id'] ?? user?['userId'] ?? '')
          .toString()
          .trim();
    } catch (_) {
      return '';
    }
  }

  // ==============================================================
  // LIVE RIVERPOD STATE INVALIDATION FOR ADMIN DASHBOARDS
  // ==============================================================
  void _refreshStateForEvent(Map<String, dynamic> data) {
    if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;

    final type = data['type']?.toString().trim().toUpperCase() ?? '';
    final subType = data['subType']?.toString().trim().toUpperCase() ?? '';
    final rawUrl = data['url']?.toString().trim() ?? '';
    final jobId = (data['jobId'] ?? data['orderId'] ?? '').toString().trim();
    final workerId = data['workerId']?.toString().trim() ?? '';

    if (_reviewSubTypes.contains(subType) ||
        rawUrl == AppRoutes.adminReviews ||
        rawUrl.startsWith('${AppRoutes.adminReviews}?')) {
      _ref.invalidate(adminReviewsListProvider);
      _ref.invalidate(adminReviewStatsProvider);
    }

    if (type.contains('JOB') || subType.contains('SLA') || jobId.isNotEmpty) {
      _ref.invalidate(jobStatsProvider);
      _ref.invalidate(jobsListProvider);
      if (jobId.isNotEmpty) {
        _ref.invalidate(jobDetailProvider(jobId));
      }
    }

    if (type.contains('WORKER') ||
        type.contains('KYC') ||
        subType.contains('MODERATION') ||
        workerId.isNotEmpty) {
      _ref.invalidate(workerStatsProvider);
      if (workerId.isNotEmpty) {
        _ref.invalidate(workerDetailProvider(workerId));
      }
    }

    if (rawUrl.startsWith(AppRoutes.cashMonitor) ||
        subType.startsWith('ADMIN_WORKER_') ||
        subType == 'ADMIN_CASH_DISPUTE' ||
        type.contains('CASH')) {
      _ref.invalidate(adminCashMonitorProvider);
    }
  }

  /// Clears local dedupe/token caches, pending deep-link timers, and OS tray notifications.
  /// Safe to call on manual logout, forced 401/403 logout, or corrupt-session recovery.
  Future<void> clearLocalNotificationState() async {
    _terminatedRouteTimer?.cancel();
    _terminatedRouteTimer = null;
    _lastRegisteredToken = null;
    _lastRegisteredUserId = null;
    _recentNotificationIds.clear();

    if (_isLocalPluginReady) {
      try {
        await _localPlugin.cancelAll();
      } catch (e) {
        _debugLog('⚠️ Failed to cancel local notifications: $e');
      }
    }
  }

  Future<void> registerTokenAfterLogin() async {
    if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;
    try {
      final fcmToken = await _fcm.getToken();
      if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;
      if (fcmToken != null && fcmToken.isNotEmpty) {
        await _registerDeviceToken(fcmToken, forceRegister: true);
      }
    } catch (e) {
      _debugLog('❌ Failed to register Admin FCM token: $e');
    }
  }

  Future<void> unregisterTokenOnLogout() async {
    // Clear local state immediately so an outlived timeout can never wipe a subsequent login.
    await clearLocalNotificationState();

    try {
      final fcmToken = await _fcm.getToken();
      await _apiClient.dio.post(
        '/fcm/remove-fcm',
        data: {
          if (fcmToken != null && fcmToken.isNotEmpty) 'fcmToken': fcmToken,
          'appContext': kAppContext,
        },
      );
      _debugLog('✅ Admin FCM token unregistered on logout');
    } catch (e) {
      _debugLog('⚠️ Failed to unregister Admin FCM token: $e');
    }
  }

  Future<void> _registerDeviceToken(
    String fcmToken, {
    bool forceRegister = false,
  }) async {
    if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;

    final cleanFcmToken = fcmToken.trim();
    if (cleanFcmToken.isEmpty) return;

    final currentUserId = _currentAdminId();
    if (!forceRegister &&
        _lastRegisteredToken == cleanFcmToken &&
        _lastRegisteredUserId == currentUserId &&
        currentUserId.isNotEmpty) {
      return;
    }

    try {
      final token = await _apiClient.getToken();
      if (_isDisposed ||
          !_ref.read(isAuthenticatedProvider) ||
          token == null ||
          token.trim().isEmpty) {
        return;
      }

      final String deviceType = kIsWeb
          ? 'WEB'
          : (defaultTargetPlatform == TargetPlatform.iOS ? 'IOS' : 'ANDROID');

      await _apiClient.dio.post(
        '/fcm/save-fcm',
        data: {
          'fcmToken': cleanFcmToken,
          'deviceType': deviceType,
          'appContext': kAppContext,
        },
      );

      if (_isDisposed ||
          !_ref.read(isAuthenticatedProvider) ||
          _currentAdminId() != currentUserId) {
        return;
      }

      _lastRegisteredToken = cleanFcmToken;
      _lastRegisteredUserId = currentUserId;
      _debugLog('✅ Admin FCM Token registered ($deviceType)');
    } catch (e) {
      _debugLog('❌ Admin FCM Token registration failed: $e');
    }
  }

  bool _shouldSuppressChatNotification(Map<String, dynamic> data) {
    final type = data['type']?.toString().trim().toUpperCase() ?? '';
    final sessionId =
        (data['sessionId'] ??
                data['chatSessionId'] ??
                data['chat_session_id'] ??
                data['chatId'])
            ?.toString()
            .trim();
    final partnerId =
        (data['partnerId'] ?? data['senderId'] ?? data['sender_id'])
            ?.toString()
            .trim();

    if (!type.contains('CHAT') && (sessionId == null || sessionId.isEmpty)) {
      return false;
    }

    final activeSessionId = _ref.read(activeChatSessionProvider);
    if (activeSessionId != null && activeSessionId.isNotEmpty) {
      if (sessionId != null &&
          sessionId.isNotEmpty &&
          activeSessionId == sessionId) {
        return true;
      }
      if (partnerId != null &&
          partnerId.isNotEmpty &&
          activeSessionId == 'new_$partnerId') {
        return true;
      }
    }

    final context = _navigatorKey.currentContext;
    if (context != null &&
        context.mounted &&
        sessionId != null &&
        sessionId.isNotEmpty) {
      try {
        final currentRoute = GoRouter.of(context)
            .routerDelegate
            .currentConfiguration
            .uri
            .toString();
        final encodedSessionId = Uri.encodeComponent(sessionId);
        if (currentRoute.contains('${AppRoutes.chatDetail}/$sessionId') ||
            currentRoute.contains(
              '${AppRoutes.chatDetail}/$encodedSessionId',
            )) {
          return true;
        }
      } catch (_) {}
    }

    return false;
  }

  void _processIncomingNotification({
    required String id,
    required String title,
    required String body,
    required Map<String, dynamic> payloadData,
    bool fromSocket = false,
  }) {
    if (_isDisposed || !_isLocalPluginReady) return;
    if (!_ref.read(isAuthenticatedProvider)) return;
    if (!_matchesAdminContext(payloadData)) return;

    // Always keep Admin dashboards synced even when backgrounded or chat banner is suppressed
    _refreshStateForEvent(payloadData);

    // Avoid racing Android/iOS native FCM banner while app is backgrounded
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final isForeground =
        _isAppInForeground &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
    if (fromSocket && !isForeground) return;

    final now = DateTime.now();
    _recentNotificationIds.removeWhere(
      (_, timestamp) => now.difference(timestamp) > _dedupeWindow,
    );
    if (_recentNotificationIds.containsKey(id)) return;
    _recentNotificationIds[id] = now;

    if (_shouldSuppressChatNotification(payloadData)) return;

    String stringifiedPayload = '{}';
    try {
      stringifiedPayload = jsonEncode(payloadData);
    } catch (_) {}

    final isUrgent =
        (payloadData['urgency']?.toString().trim().toUpperCase() ?? 'URGENT') !=
        'NORMAL';

    // Matches Android FCM native notify(gcm.n.tag, 0) for atomic deduplication
    final int notificationIntId =
        (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
        ? 0
        : (id.hashCode & 0x7FFFFFFF);

    unawaited(
      _localPlugin
          .show(
            notificationIntId,
            title,
            body,
            NotificationDetails(
              android: AndroidNotificationDetails(
                isUrgent ? _urgentChannelId : _generalChannelId,
                isUrgent
                    ? 'Системные уведомления Admin'
                    : 'Общие уведомления Admin',
                channelDescription: isUrgent
                    ? 'Новые заявки, споры, модерация и финансовые оповещения'
                    : 'Информационные оповещения и сводки',
                icon: '@drawable/ic_stat_klinciti',
                tag: id,
                color: const Color(0xFF0F172A),
                importance: isUrgent
                    ? Importance.max
                    : Importance.defaultImportance,
                priority: isUrgent ? Priority.high : Priority.defaultPriority,
                enableVibration: isUrgent,
                playSound: true,
              ),
              iOS: DarwinNotificationDetails(
                presentAlert: true,
                presentBadge: true,
                presentSound: isUrgent,
                interruptionLevel: isUrgent
                    ? InterruptionLevel.timeSensitive
                    : InterruptionLevel.active,
              ),
            ),
            payload: stringifiedPayload,
          )
          .catchError((Object e) {
            _debugLog('⚠️ Local notification display skipped: $e');
          }),
    );
  }

  void _handleFcmForegroundMessage(RemoteMessage message) {
    if (_isDisposed) return;
    final data = Map<String, dynamic>.from(message.data);
    if (!_matchesAdminContext(data)) return;

    final title = message.notification?.title ?? data['title']?.toString();
    final body = message.notification?.body ?? data['body']?.toString();
    if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) {
      // Still refresh dashboards for silent data-only FCM payloads
      _refreshStateForEvent(data);
      return;
    }

    final sharedId =
        data['notificationId']?.toString() ??
        data['id']?.toString() ??
        message.messageId ??
        DateTime.now().millisecondsSinceEpoch.toString();

    _processIncomingNotification(
      id: sharedId,
      title: title ?? 'Системное уведомление',
      body: body ?? '',
      payloadData: data,
    );
  }

  void _handleSocketMessage(dynamic payload) {
    if (_isDisposed) return;
    try {
      final data = _decodeJsonMap(payload);
      if (data == null) return;

      final nestedData = _decodeJsonMap(data['data']) ?? const {};

      // Preserve all non-null top-level keys (orderId, chatSessionId, senderId, etc.)
      // before overlaying nested `data` fields.
      final Map<String, dynamic> mergedPayload = {};
      data.forEach((key, value) {
        if (key != 'data' && value != null) {
          mergedPayload[key] = value;
        }
      });
      nestedData.forEach((key, value) {
        if (value != null) {
          mergedPayload[key] = value;
        }
      });

      if (!_matchesAdminContext(mergedPayload)) return;

      final uniqueId =
          mergedPayload['notificationId']?.toString() ??
          data['notificationId']?.toString() ??
          data['id']?.toString() ??
          DateTime.now().millisecondsSinceEpoch.toString();

      _processIncomingNotification(
        id: uniqueId,
        title:
            data['title']?.toString() ??
            mergedPayload['title']?.toString() ??
            'Системное уведомление',
        body:
            data['body']?.toString() ??
            data['message']?.toString() ??
            mergedPayload['body']?.toString() ??
            '',
        payloadData: mergedPayload,
        fromSocket: true,
      );
    } catch (e) {
      _debugLog('❌ Admin Socket Payload Parse Error: $e');
    }
  }

  void _onSelectNotification(NotificationResponse response) {
    if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;
    final rawPayload = response.payload;
    if (rawPayload == null || rawPayload.isEmpty) return;

    final map = _decodeJsonMap(rawPayload);
    if (map == null || !_matchesAdminContext(map)) return;

    _refreshStateForEvent(map);
    _routeFromData(map);
  }

  // ==============================================================
  // ADMIN DEEP-LINK ROUTER (Shell-Branch & RBAC Safe)
  // ==============================================================
  bool _matchesRoutePrefix(String path, String prefix) {
    return path == prefix || path.startsWith('$prefix/');
  }

  bool _canAccessPath(String path) {
    if (_ref.read(isSuperAdminProvider)) return true;
    return !_privilegedAdminOnlyPrefixes.any(
      (prefix) => _matchesRoutePrefix(path, prefix),
    );
  }

  bool _isSafeInternalTarget(Uri uri) {
    if (uri.hasScheme || uri.hasAuthority) return false;
    final path = uri.path;
    if (path.isEmpty || path == '/') return false;
    if (_publicAuthRoutes.any((r) => _matchesRoutePrefix(path, r))) {
      return false;
    }
    if (_matchesRoutePrefix(path, AppRoutes.profileDummy)) {
      return false;
    }
    return true;
  }

  void _routeFromData(Map<String, dynamic> data) {
    if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;

    final type = data['type']?.toString().trim().toUpperCase() ?? '';
    final subType = data['subType']?.toString().trim().toUpperCase() ?? '';
    final rawUrl = data['url']?.toString().trim() ?? '';
    final sessionId =
        (data['sessionId'] ??
                data['chatSessionId'] ??
                data['chat_session_id'] ??
                data['chatId'])
            ?.toString()
            .trim();
    final partnerId =
        (data['partnerId'] ?? data['senderId'] ?? data['sender_id'])
            ?.toString()
            .trim();
    final jobId = (data['jobId'] ?? data['orderId'])?.toString().trim();
    final workerId = data['workerId']?.toString().trim();

    // 1. Review Appeals & Moderation Alerts (must run BEFORE workerId/jobId checks)
    if (subType == 'ADMIN_REVIEW_APPEAL') {
      context.push('${AppRoutes.adminReviews}?tab=appeals');
      return;
    }
    if (subType == 'ADMIN_REVIEW_ALERT' ||
        rawUrl == AppRoutes.adminReviews ||
        rawUrl.startsWith('${AppRoutes.adminReviews}?')) {
      context.push(
        rawUrl.startsWith(AppRoutes.adminReviews)
            ? rawUrl
            : AppRoutes.adminReviews,
      );
      return;
    }

    // 2. Cash Monitor alerts (accessible to both ADMINISTRATOR and SUPPORT)
    if (rawUrl.startsWith(AppRoutes.cashMonitor) ||
        subType.startsWith('ADMIN_WORKER_') ||
        subType == 'ADMIN_CASH_DISPUTE') {
      context.push(AppRoutes.cashMonitor);
      return;
    }

    // 3. Chat messages
    if (sessionId != null && sessionId.isNotEmpty) {
      final safeSession = Uri.encodeComponent(sessionId);
      final path = (partnerId != null && partnerId.isNotEmpty)
          ? '${AppRoutes.chatDetail}/$safeSession/${Uri.encodeComponent(partnerId)}'
          : '${AppRoutes.chatDetail}/$safeSession';
      context.push(path);
      return;
    }

    // 4. Finance / T-Bank payouts & refunds (Privileged Admin only)
    if (type.contains('PAYOUT') ||
        type.contains('PAYMENT') ||
        type.contains('REFUND')) {
      if (_ref.read(isSuperAdminProvider)) {
        context.push(AppRoutes.finance);
      } else {
        context.push(AppRoutes.notifications);
      }
      return;
    }

    // 5. Direct entity IDs (prioritized over generic rawUrl to prevent path mismatches)
    if (workerId != null && workerId.isNotEmpty) {
      context.push(
        '${AppRoutes.workerDetail}/${Uri.encodeComponent(workerId)}',
      );
      return;
    }
    if (jobId != null && jobId.isNotEmpty) {
      context.push('${AppRoutes.jobDetail}/${Uri.encodeComponent(jobId)}');
      return;
    }

    // 6. Direct internal URL fallback (shell-branch & RBAC safe)
    if (rawUrl.startsWith('/') && !rawUrl.startsWith('//') && rawUrl != '/') {
      final parsedUri = Uri.tryParse(rawUrl);
      if (parsedUri != null && _isSafeInternalTarget(parsedUri)) {
        final path = parsedUri.path;
        if (!_canAccessPath(path)) {
          context.push(AppRoutes.notifications);
          return;
        }
        if (_shellBranchPaths.contains(path)) {
          context.go(rawUrl);
        } else {
          context.push(rawUrl);
        }
        return;
      }
    }

    context.push(AppRoutes.notifications);
  }
}
