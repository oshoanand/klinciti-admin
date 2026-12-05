import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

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
  log('Background Admin FCM received: ${message.messageId}');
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

  static const List<String> _superAdminOnlyPrefixes = [
    AppRoutes.finance,
    AppRoutes.cashSettings,
    AppRoutes.staffList,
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

  bool _isInitialized = false;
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppInForeground = state == AppLifecycleState.resumed;
  }

  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _socketService.stopListening('notification', _handleSocketMessage);
    _tokenRefreshSub?.cancel();
    _onMessageSub?.cancel();
    _onMessageOpenedSub?.cancel();
  }

  Future<void> initialize() async {
    if (_isInitialized || _isDisposed) return;
    _isInitialized = true;

    WidgetsBinding.instance.addObserver(this);
    final currentLifecycle = WidgetsBinding.instance.lifecycleState;
    _isAppInForeground =
        currentLifecycle == null ||
        currentLifecycle == AppLifecycleState.resumed;

    await _initLocalNotifications();
    _socketService.listen('notification', _handleSocketMessage);

    // 1. Background -> Foreground FCM tap
    _onMessageOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      if (_isDisposed) return;
      final data = Map<String, dynamic>.from(msg.data);
      if (!_matchesAdminContext(data)) return;
      _refreshStateForEvent(data);
      _routeFromData(data);
    });

    // 2. Terminated -> Launched via FCM tap
    final initialMessage = await _fcm.getInitialMessage();
    if (initialMessage != null) {
      final data = Map<String, dynamic>.from(initialMessage.data);
      if (_matchesAdminContext(data)) {
        _scheduleTerminatedRoute(data);
      }
    } else {
      // 3. Terminated -> Launched via local notification tap
      final launchDetails = await _localPlugin
          .getNotificationAppLaunchDetails();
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

    final settings = await _fcm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: true,
    );

    if (_isDisposed) return;

    if (settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional) {
      if (!kIsWeb && Platform.isIOS) {
        await _fcm.setForegroundNotificationPresentationOptions(
          alert: false,
          badge: true,
          sound: false,
        );
      }

      _tokenRefreshSub = _fcm.onTokenRefresh.listen((newToken) {
        if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;
        unawaited(_registerDeviceToken(newToken, forceRegister: true));
      });

      _onMessageSub = FirebaseMessaging.onMessage.listen(
        _handleFcmForegroundMessage,
      );
    }
  }

  void _scheduleTerminatedRoute(Map<String, dynamic> data, {int attempt = 0}) {
    if (_isDisposed || attempt > 12) return;

    Future.delayed(Duration(milliseconds: attempt == 0 ? 350 : 250), () {
      if (_isDisposed) return;
      final navContext = _navigatorKey.currentContext;
      final isAuth = _ref.read(isAuthenticatedProvider);

      if (navContext == null || !navContext.mounted || !isAuth) {
        _scheduleTerminatedRoute(data, attempt: attempt + 1);
        return;
      }

      _refreshStateForEvent(data);
      _routeFromData(data);
    });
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

    // Switch to '@drawable/ic_stat_klinciti' once the monochrome vector drawable is added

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

  Future<void> registerTokenAfterLogin() async {
    if (_isDisposed) return;
    try {
      final fcmToken = await _fcm.getToken();
      if (fcmToken != null && fcmToken.isNotEmpty) {
        await _registerDeviceToken(fcmToken, forceRegister: true);
      }
    } catch (e) {
      log('❌ Failed to register Admin FCM token: $e');
    }
  }

  Future<void> unregisterTokenOnLogout() async {
    try {
      final fcmToken = await _fcm.getToken();
      await _apiClient.dio.post(
        '/fcm/remove-fcm',
        data: {
          if (fcmToken != null && fcmToken.isNotEmpty) 'fcmToken': fcmToken,
          'appContext': kAppContext,
        },
      );
      log('✅ Admin FCM token unregistered on logout');
    } catch (e) {
      log('⚠️ Failed to unregister Admin FCM token: $e');
    } finally {
      _lastRegisteredToken = null;
      _lastRegisteredUserId = null;
      _recentNotificationIds.clear();
      if (_isLocalPluginReady) {
        try {
          await _localPlugin.cancelAll();
        } catch (_) {}
      }
    }
  }

  Future<void> _registerDeviceToken(
    String fcmToken, {
    bool forceRegister = false,
  }) async {
    if (_isDisposed) return;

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
      if (token == null || token.trim().isEmpty) return;

      final String deviceType = kIsWeb
          ? 'WEB'
          : (Platform.isIOS ? 'IOS' : 'ANDROID');

      await _apiClient.dio.post(
        '/fcm/save-fcm',
        data: {
          'fcmToken': cleanFcmToken,
          'deviceType': deviceType,
          'appContext': kAppContext,
        },
      );

      _lastRegisteredToken = cleanFcmToken;
      _lastRegisteredUserId = currentUserId;
      log('✅ Admin FCM Token registered ($deviceType)');
    } catch (e) {
      log('❌ Admin FCM Token registration failed: $e');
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
        if (currentRoute.contains('${AppRoutes.chatDetail}/$sessionId')) {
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
    final isForeground =
        _isAppInForeground &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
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
    final int notificationIntId = (!kIsWeb && Platform.isAndroid)
        ? 0
        : (id.hashCode & 0x7FFFFFFF);

    _localPlugin.show(
      notificationIntId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          isUrgent ? _urgentChannelId : _generalChannelId,
          isUrgent ? 'Системные уведомления Admin' : 'Общие уведомления Admin',
          channelDescription: isUrgent
              ? 'Новые заявки, споры, модерация и финансовые оповещения'
              : 'Информационные оповещения и сводки',
          icon: '@drawable/ic_stat_klinciti',
          tag: id,
          color: const Color(0xFF0F172A),
          importance: isUrgent ? Importance.max : Importance.defaultImportance,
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
    );
  }

  void _handleFcmForegroundMessage(RemoteMessage message) {
    if (_isDisposed) return;
    final data = Map<String, dynamic>.from(message.data);
    if (!_matchesAdminContext(data)) return;

    final title = message.notification?.title ?? data['title']?.toString();
    final body = message.notification?.body ?? data['body']?.toString();
    if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) {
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

      final Map<String, dynamic> mergedPayload = {
        if (data['notificationId'] != null)
          'notificationId': data['notificationId'],
        if (data['appContext'] != null) 'appContext': data['appContext'],
        if (data['app_context'] != null) 'app_context': data['app_context'],
        if (data['urgency'] != null) 'urgency': data['urgency'],
        if (data['type'] != null) 'type': data['type'],
        if (data['subType'] != null) 'subType': data['subType'],
        if (data['url'] != null) 'url': data['url'],
        if (data['sessionId'] != null) 'sessionId': data['sessionId'],
        if (data['partnerId'] != null) 'partnerId': data['partnerId'],
        if (data['jobId'] != null) 'jobId': data['jobId'],
        if (data['workerId'] != null) 'workerId': data['workerId'],
        if (data['reviewId'] != null) 'reviewId': data['reviewId'],
        if (data['paymentId'] != null) 'paymentId': data['paymentId'],
      };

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
      log('❌ Admin Socket Payload Parse Error: $e');
    }
  }

  void _onSelectNotification(NotificationResponse response) {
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
  bool _canAccessPath(String path) {
    final isSuperAdmin = _ref.read(isSuperAdminProvider);
    if (isSuperAdmin) return true;
    return !_superAdminOnlyPrefixes.any((prefix) => path.startsWith(prefix));
  }

  void _routeFromData(Map<String, dynamic> data) {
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
      final path = (partnerId != null && partnerId.isNotEmpty)
          ? '${AppRoutes.chatDetail}/$sessionId/$partnerId'
          : '${AppRoutes.chatDetail}/$sessionId';
      context.push(path);
      return;
    }

    // 4. Finance / T-Bank payouts & refunds (Super Admin only)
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
      context.push('${AppRoutes.workerDetail}/$workerId');
      return;
    }
    if (jobId != null && jobId.isNotEmpty) {
      context.push('${AppRoutes.jobDetail}/$jobId');
      return;
    }

    // 6. Direct internal URL fallback (shell-branch & RBAC safe)
    if (rawUrl.startsWith('/') && !rawUrl.startsWith('//') && rawUrl != '/') {
      final parsedUri = Uri.tryParse(rawUrl);
      final path = parsedUri?.path ?? rawUrl;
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

    context.push(AppRoutes.notifications);
  }
}
