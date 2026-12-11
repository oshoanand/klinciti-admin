import 'dart:async';
import 'dart:developer';
import 'dart:ui';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:overlay_support/overlay_support.dart';

// Core Imports
import 'core/notifications/notification_service.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/date_formatter.dart';
import 'shared/widgets/global_network_wrapper.dart';

// Feature Imports
import 'features/auth/providers/auth_provider.dart';
import 'firebase_options.dart';

void _debugLog(String message, {StackTrace? stackTrace}) {
  if (kDebugMode) {
    log(message, stackTrace: stackTrace, name: 'Main');
  }
}

Future<void> main() async {
  // 1. Ensure Flutter bindings are initialized before native/plugin calls
  WidgetsFlutterBinding.ensureInitialized();

  // 2. Capture uncaught framework & platform errors
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    _debugLog(
      'FlutterError: ${details.exceptionAsString()}',
      stackTrace: details.stack,
    );
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    _debugLog('Uncaught async error: $error', stackTrace: stack);
    return true;
  };

  // 3. Initialize Firebase & Russian Intl date formatting concurrently
  var firebaseReady = false;
  await Future.wait([
    () async {
      try {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
        FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler,
        );
        firebaseReady = true;
      } catch (e, stack) {
        _debugLog('Firebase init failed: $e', stackTrace: stack);
      }
    }(),
    () async {
      try {
        await DateFormatter.initialize();
      } catch (e, stack) {
        _debugLog('DateFormatter init failed: $e', stackTrace: stack);
      }
    }(),
  ]);

  // 4. Create top-level ProviderContainer & pre-load persisted admin/support auth state.
  // Reading authControllerProvider also binds ApiClient 401/403 & Socket auth-rejection streams.
  final container = ProviderContainer();
  try {
    await container.read(authControllerProvider).checkInitialAuth();
  } catch (e, stack) {
    _debugLog('Initial auth check failed: $e', stackTrace: stack);
  }

  // 5. Render UI immediately (no cold-start login flash, no splash-screen permission block)
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const KlincitiAdminApp(),
    ),
  );

  // 6. Initialize notifications, OS permission prompt & terminated-tap deep links post-frame
  if (firebaseReady) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        container.read(notificationServiceProvider).initialize().catchError((
          Object e,
          StackTrace stack,
        ) {
          _debugLog('NotificationService init failed: $e', stackTrace: stack);
        }),
      );
    });
  }
}

class KlincitiAdminApp extends ConsumerWidget {
  const KlincitiAdminApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);

    return OverlaySupport.global(
      child: MaterialApp.router(
        title: 'Klinciti Admin',
        debugShowCheckedModeBanner: false,

        builder: (context, child) {
          return GlobalNetworkWrapper(child: child ?? const SizedBox.shrink());
        },

        // ==========================================
        // THEMING
        // ==========================================
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.light,

        // ==========================================
        // LOCALIZATION (ru_RU)
        // ==========================================
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('ru', 'RU'), Locale('en', 'US')],
        locale: const Locale('ru', 'RU'),

        // ==========================================
        // ROUTING
        // ==========================================
        routerConfig: router,
      ),
    );
  }
}
