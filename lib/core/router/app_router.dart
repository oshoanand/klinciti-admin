import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'route_names.dart';

// --- Layout ---
import '../../shared/layouts/main_scaffold.dart';

// --- Auth ---
import '../../features/auth/presentation/auth_screen.dart';
import '../../features/auth/presentation/forgot_password_screen.dart';
import '../../features/auth/presentation/otp_screen.dart';
import '../../features/auth/presentation/reset_password_screen.dart';
import '../../features/auth/providers/auth_provider.dart';

// --- Home & Jobs ---
import '../../features/home/presentation/home_screen.dart';
import '../../features/jobs/presentation/job_detail_screen.dart';
import '../../features/jobs/presentation/jobs_list_screen.dart';

// --- Customers & Workers ---
import '../../features/customers/presentation/customer_detail_screen.dart';
import '../../features/customers/presentation/customer_list_screen.dart';
import '../../features/workers/presentation/worker_detail_screen.dart';
import '../../features/workers/presentation/workers_dashboard_screen.dart';
import '../../features/workers/presentation/workers_list_screen.dart';

// --- Chat & Broadcast ---
import '../../features/chat/presentation/screens/admin_broadcast_screen.dart';
import '../../features/chat/presentation/screens/chat_detail_screen.dart';
import '../../features/chat/presentation/screens/chat_inbox_screen.dart';

// --- Support, Staff & Profile ---
import '../../features/profile/presentation/profile_edit_screen.dart';
import '../../features/staff/presentation/staff_create_screen.dart';
import '../../features/staff/presentation/staff_detail_screen.dart';
import '../../features/staff/presentation/staff_list_screen.dart';
import '../../features/support/presentation/support_screen.dart';

// --- Notifications & Categories ---
import '../../features/categories/presentation/categories_view.dart';
import '../../features/notifications/presentation/notifications_screen.dart';

// --- Finance & Cash Control ---
import '../../features/cash_control/presentation/admin_cash_monitor_screen.dart';
import '../../features/cash_control/presentation/admin_cash_settings_screen.dart';
import '../../features/finance/presentation/finance_screen.dart';

// --- Reviews ---
import '../../features/reviews/presentation/admin_reviews_screen.dart';

// --- Cleaning Packages & Rosters ---
import '../../features/cleaning_packages/data/admin_cleaning_models.dart';
import '../../features/cleaning_packages/presentation/admin_cleaning_control_screen.dart';
import '../../features/cleaning_packages/presentation/admin_cleaning_package_wizard_screen.dart';

// ==========================================
// 1. GLOBAL NAVIGATOR KEY & ROUTE CONSTANTS
// ==========================================
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final RegExp _uuidRegex = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

bool _isValidUuid(String? raw) {
  if (raw == null) return false;
  return _uuidRegex.hasMatch(raw.trim());
}

const _publicAuthRoutes = <String>{
  AppRoutes.login,
  '/forgot-password',
  '/otp',
  '/reset-password',
};

const _privilegedAdminRoles = <String>{'ADMINISTRATOR', 'SUPER_ADMIN'};

const _adminOnlyPrefixes = <String>[
  AppRoutes.cashSettings,
  AppRoutes.finance,
  AppRoutes.staffList,
  AppRoutes.staffCreate,
  AppRoutes.staffEdit,
  AppRoutes.staffDetail,
  AppRoutes.cleaningPackageCreate,
  AppRoutes.cleaningPackageEdit,
  '/admin/broadcast',
];

bool _matchesRoutePrefix(String path, String prefix) {
  return path == prefix || path.startsWith('$prefix/');
}

bool _isPrivilegedRole(String rawRole) {
  return _privilegedAdminRoles.contains(rawRole.trim().toUpperCase());
}

String? _sanitizeReturnPath(
  String? rawFrom, {
  required bool isPrivilegedAdmin,
}) {
  if (rawFrom == null || rawFrom.isEmpty) return null;
  if (!rawFrom.startsWith('/') || rawFrom.startsWith('//')) return null;

  final parsed = Uri.tryParse(rawFrom);
  if (parsed == null || parsed.hasScheme || parsed.hasAuthority) return null;

  final path = parsed.path;
  if (path.isEmpty ||
      _publicAuthRoutes.any((r) => _matchesRoutePrefix(path, r)) ||
      _matchesRoutePrefix(path, AppRoutes.profileDummy)) {
    return null;
  }

  if (!isPrivilegedAdmin &&
      _adminOnlyPrefixes.any((prefix) => _matchesRoutePrefix(path, prefix))) {
    return null;
  }

  return rawFrom;
}

OtpContext _parseOtpContext(String? raw) {
  switch (raw?.trim().toLowerCase()) {
    case 'reset':
      return OtpContext.reset;
    default:
      return OtpContext.auth;
  }
}

ChatDetailScreen _buildChatDetailScreen(GoRouterState state) {
  final sessionId = state.pathParameters['sessionId'] ?? '';
  final partnerId =
      state.pathParameters['partnerId'] ??
      state.uri.queryParameters['partnerId'] ??
      '';

  String? partnerName = state.uri.queryParameters['partnerName'];
  String? partnerAvatar = state.uri.queryParameters['partnerAvatar'];

  if (state.extra is Map) {
    final extra = Map<String, dynamic>.from(state.extra as Map);
    partnerName ??= extra['partnerName']?.toString();
    partnerAvatar ??= extra['partnerAvatar']?.toString();
  }

  return ChatDetailScreen(
    sessionId: sessionId,
    partnerId: partnerId,
    partnerName: partnerName,
    partnerAvatar: partnerAvatar,
  );
}

class _AdminRouterRefreshNotifier extends ChangeNotifier {
  final List<ProviderSubscription<dynamic>> _subscriptions = [];

  _AdminRouterRefreshNotifier(Ref ref) {
    _subscriptions.addAll([
      ref.listen<bool>(isAuthenticatedProvider, (_, __) => notifyListeners()),
      ref.listen<String>(
        currentAdminRoleProvider,
        (_, __) => notifyListeners(),
      ),
    ]);
  }

  @override
  void dispose() {
    for (final sub in _subscriptions) {
      sub.close();
    }
    _subscriptions.clear();
    super.dispose();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _AdminRouterRefreshNotifier(ref);

  // Ensure auth controller subscriptions (HTTP 401 & Socket auth rejection) stay active
  ref.watch(authControllerProvider);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.login,
    refreshListenable: refreshNotifier,

    // ==========================================
    // 2. GLOBAL REDIRECT LOGIC (Auth + Fail-Closed RBAC + Safe Deep-Link Restore)
    // ==========================================
    redirect: (context, state) {
      final bool isAuth = ref.read(isAuthenticatedProvider);
      final bool isPrivilegedAdmin = _isPrivilegedRole(
        ref.read(currentAdminRoleProvider),
      );
      final String location = state.matchedLocation;
      final String fullUri = state.uri.toString();

      final bool isPublicAuthRoute = _publicAuthRoutes.contains(location);

      // Not logged in -> redirect to login, preserving intended deep link
      if (!isAuth && !isPublicAuthRoute) {
        if (location != '/' &&
            location != AppRoutes.home &&
            location != AppRoutes.profileDummy) {
          final encodedFrom = Uri.encodeComponent(fullUri);
          return '${AppRoutes.login}?from=$encodedFrom';
        }
        return AppRoutes.login;
      }

      // Logged in on public auth screen -> restore validated deep link or go Home
      if (isAuth && isPublicAuthRoute) {
        final safeFrom = _sanitizeReturnPath(
          state.uri.queryParameters['from'],
          isPrivilegedAdmin: isPrivilegedAdmin,
        );
        return safeFrom ?? AppRoutes.home;
      }

      // Root, dummy drawer branch & legacy dashboard aliases
      if (location == '/' ||
          location == AppRoutes.jobDashboard ||
          location == AppRoutes.profileDummy) {
        return isAuth ? AppRoutes.home : AppRoutes.login;
      }

      // Fail-closed allowlist: only ADMINISTRATOR / SUPER_ADMIN may enter privileged routes
      if (isAuth &&
          !isPrivilegedAdmin &&
          _adminOnlyPrefixes.any(
            (prefix) => _matchesRoutePrefix(location, prefix),
          )) {
        final isCleaningWriteRoute =
            _matchesRoutePrefix(location, AppRoutes.cleaningPackageCreate) ||
            _matchesRoutePrefix(location, AppRoutes.cleaningPackageEdit);
        return isCleaningWriteRoute
            ? AppRoutes.cleaningPackagesTabPath(openRosters: true)
            : AppRoutes.home;
      }

      return null;
    },

    // ==========================================
    // 3. FALLBACK ERROR SCREEN
    // ==========================================
    errorBuilder: (context, state) => _RouteNotFoundScreen(
      uri: state.uri.toString(),
      isAuthenticated: ref.read(isAuthenticatedProvider),
    ),

    routes: [
      // ==========================================
      // AUTHENTICATION & PASSWORD RECOVERY FLOW
      // ==========================================
      GoRoute(
        path: AppRoutes.login,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/otp',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final identifier = state.uri.queryParameters['identifier'] ?? '';
          final contextType = _parseOtpContext(
            state.uri.queryParameters['context'],
          );
          return OtpScreen(identifier: identifier, contextType: contextType);
        },
      ),
      GoRoute(
        path: '/reset-password',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final identifier = state.uri.queryParameters['identifier'] ?? '';
          final otp = state.uri.queryParameters['otp'] ?? '';
          return ResetPasswordScreen(identifier: identifier, otp: otp);
        },
      ),

      // ==========================================
      // FULL-SCREEN PROTECTED ROUTES
      // ==========================================
      GoRoute(
        path: AppRoutes.profileEdit,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const ProfileEditScreen(),
      ),
      GoRoute(
        path: AppRoutes.support,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const SupportScreen(),
      ),

      // --- Finance & Cash Control ---
      GoRoute(
        path: AppRoutes.finance,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final tab =
              int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0;
          return FinanceScreen(initialTab: tab);
        },
      ),
      GoRoute(
        path: AppRoutes.cashMonitor,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const AdminCashMonitorScreen(),
      ),
      GoRoute(
        path: AppRoutes.cashSettings,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const AdminCashSettingsScreen(),
      ),
      GoRoute(
        path: '/admin/broadcast',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const AdminBroadcastScreen(),
      ),

      // --- Staff Management ---
      GoRoute(
        path: AppRoutes.staffList,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const StaffListScreen(),
      ),
      GoRoute(
        path: AppRoutes.staffCreate,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const StaffCreateScreen(),
      ),
      GoRoute(
        path: '${AppRoutes.staffDetail}/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final staffId = state.pathParameters['id'] ?? '';
          return StaffDetailScreen(staffId: staffId);
        },
      ),

      // --- Cleaning Packages CRUD & Live Roster SLA ---
      GoRoute(
        path: AppRoutes.cleaningPackages,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final isPrivilegedAdmin = _isPrivilegedRole(
            ref.read(currentAdminRoleProvider),
          );
          final requestedTab = state.uri.queryParameters['tab']
              ?.trim()
              .toLowerCase();
          final rawOrderId = state.uri.queryParameters['orderId']?.trim();

          final initialTab = (!isPrivilegedAdmin || requestedTab == 'rosters')
              ? 1
              : 0;

          return AdminCleaningControlScreen(
            initialTabIndex: initialTab,
            initialOrderIdFilter: _isValidUuid(rawOrderId) ? rawOrderId : null,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.cleaningPackageCreate,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final rawCatId = state.uri.queryParameters['categoryId']?.trim();
          return AdminCleaningPackageWizardScreen(
            fallbackCategoryId: _isValidUuid(rawCatId) ? rawCatId : null,
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.cleaningPackageEdit}/:packageId',
        parentNavigatorKey: rootNavigatorKey,
        redirect: (context, state) {
          final packageId = state.pathParameters['packageId'];
          if (!_isValidUuid(packageId)) {
            return AppRoutes.cleaningPackages;
          }
          return null;
        },
        builder: (context, state) {
          final packageId = state.pathParameters['packageId']!.trim();
          final extraPkg = state.extra is AdminCleaningPackageModel
              ? state.extra as AdminCleaningPackageModel
              : null;
          final matchingExtra = (extraPkg != null && extraPkg.id == packageId)
              ? extraPkg
              : null;

          return AdminCleaningPackageWizardScreen(
            existing: matchingExtra,
            packageId: packageId,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.cleaningRosters,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            const AdminCleaningControlScreen(initialTabIndex: 1),
      ),
      GoRoute(
        path: '${AppRoutes.cleaningRosters}/:orderId',
        parentNavigatorKey: rootNavigatorKey,
        redirect: (context, state) {
          final orderId = state.pathParameters['orderId'];
          if (!_isValidUuid(orderId)) {
            return AppRoutes.cleaningPackagesTabPath(openRosters: true);
          }
          return null;
        },
        builder: (context, state) {
          final orderId = state.pathParameters['orderId']!.trim();
          return AdminCleaningControlScreen(
            initialTabIndex: 1,
            initialOrderIdFilter: orderId,
          );
        },
      ),

      // --- Jobs List (Supports BOTH `/jobs/list?status=X` AND `/jobs/list/X`) ---
      GoRoute(
        path: AppRoutes.jobList,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final status = state.uri.queryParameters['status'];
          return JobListScreen(status: status);
        },
        routes: [
          GoRoute(
            path: ':status',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) {
              final status = state.pathParameters['status'];
              return JobListScreen(status: status);
            },
          ),
        ],
      ),

      // --- Job Detail (Supports BOTH `/job/:id` AND `/jobs/detail/:id`) ---
      GoRoute(
        path: '${AppRoutes.jobDetail}/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final jobId = state.pathParameters['id'] ?? '';
          return JobDetailScreen(jobId: jobId);
        },
      ),
      GoRoute(
        path: '${AppRoutes.jobsDetail}/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final jobId = state.pathParameters['id'] ?? '';
          return JobDetailScreen(jobId: jobId);
        },
      ),

      // --- Customer Detail ---
      GoRoute(
        path: '${AppRoutes.customerDetail}/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final customerId = state.pathParameters['id'] ?? '';
          return CustomerDetailScreen(customerId: customerId);
        },
      ),

      // --- Workers Sub-Routes ---
      GoRoute(
        path: AppRoutes.workersList,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final authStatus = state.uri.queryParameters['authStatus'];
          final modStatus = state.uri.queryParameters['modStatus'];
          return WorkersListScreen(
            authStatus: authStatus,
            modStatus: modStatus,
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.workerDetail}/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final workerId = state.pathParameters['id'] ?? '';
          return WorkerDetailScreen(workerId: workerId);
        },
      ),

      // --- Notifications ---
      GoRoute(
        path: AppRoutes.notifications,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const NotificationsScreen(),
      ),

      // --- Reviews ---
      GoRoute(
        path: AppRoutes.adminReviews,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final tab = state.uri.queryParameters['tab']?.toLowerCase();
          final initialTab = tab == 'appeals' ? 1 : (tab == 'settings' ? 2 : 0);
          return AdminReviewsScreen(initialTabIndex: initialTab);
        },
      ),

      // --- Chat Detail (Supports BOTH `/chat/:sessionId` AND `/chat/:sessionId/:partnerId`) ---
      GoRoute(
        path: '${AppRoutes.chatDetail}/:sessionId',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => _buildChatDetailScreen(state),
        routes: [
          GoRoute(
            path: ':partnerId',
            parentNavigatorKey: rootNavigatorKey,
            builder: (context, state) => _buildChatDetailScreen(state),
          ),
        ],
      ),

      // --- Categories ---
      GoRoute(
        path: AppRoutes.categories,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const CategoriesView(),
      ),

      // ==========================================
      // SHELL ROUTE (Bottom Nav & Profile Drawer)
      // ==========================================
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.customers,
                builder: (context, state) => const CustomersScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.workers,
                builder: (context, state) => const WorkersDashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.chatList,
                builder: (context, state) => const ChatInboxScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.profileDummy,
                builder: (context, state) => const SizedBox.shrink(),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    refreshNotifier.dispose();
  });

  return router;
});

// ==========================================
// 4. FALLBACK SCREEN
// ==========================================
class _RouteNotFoundScreen extends StatelessWidget {
  final String uri;
  final bool isAuthenticated;

  const _RouteNotFoundScreen({
    required this.uri,
    required this.isAuthenticated,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(title: const Text('Страница не найдена')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.explore_off_outlined,
                size: 56,
                color: Color(0xFF94A3B8),
              ),
              const SizedBox(height: 16),
              const Text(
                'Маршрут не найден',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                kDebugMode ? uri : 'Запрошенная страница недоступна.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () => context.go(
                  isAuthenticated ? AppRoutes.home : AppRoutes.login,
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                ),
                child: Text(isAuthenticated ? 'На главную' : 'Ко входу'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
