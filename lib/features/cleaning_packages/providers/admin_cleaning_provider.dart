import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/admin_cleaning_models.dart';
import '../data/admin_cleaning_repository.dart';

export '../data/admin_cleaning_models.dart';

/// True only for full ADMINISTRATOR accounts (SUPPORT gets roster dispatch access only).
final adminCanManagePackagesProvider = Provider<bool>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return false;

  final activeRole = (user['activeRole'] ?? user['role'] ?? '')
      .toString()
      .trim()
      .toUpperCase();
  if (activeRole == 'ADMINISTRATOR' || activeRole == 'ADMIN') return true;

  final roles = user['roles'];
  if (roles is List) {
    return roles.any((r) {
      final upper = r?.toString().trim().toUpperCase();
      return upper == 'ADMINISTRATOR' || upper == 'ADMIN';
    });
  }
  return false;
});

final adminCleaningPackagesProvider =
    FutureProvider.autoDispose<List<AdminCleaningPackageModel>>((ref) {
      final isAuth = ref.watch(isAuthenticatedProvider);
      ref.watch(authSessionEpochProvider);
      if (!isAuth) return Completer<List<AdminCleaningPackageModel>>().future;

      return ref.watch(adminCleaningRepositoryProvider).fetchPackages();
    });

final adminCleaningRostersProvider =
    FutureProvider.autoDispose<List<AdminRosterVisitModel>>((ref) {
      final isAuth = ref.watch(isAuthenticatedProvider);
      ref.watch(authSessionEpochProvider);
      if (!isAuth) return Completer<List<AdminRosterVisitModel>>().future;

      return ref
          .watch(adminCleaningRepositoryProvider)
          .fetchRosters(onlyUnassigned: false);
    });

final adminCategoriesOptionsProvider =
    FutureProvider.autoDispose<List<AdminCategoryOption>>((ref) {
      final isAuth = ref.watch(isAuthenticatedProvider);
      ref.watch(authSessionEpochProvider);
      if (!isAuth) return Future.value(const []);

      return ref.watch(adminCleaningRepositoryProvider).fetchCategories();
    });

final adminActiveWorkersProvider = FutureProvider.family
    .autoDispose<List<AdminWorkerOption>, String>((ref, search) {
      final isAuth = ref.watch(isAuthenticatedProvider);
      ref.watch(authSessionEpochProvider);
      if (!isAuth) return Future.value(const []);

      return ref
          .watch(adminCleaningRepositoryProvider)
          .searchActiveWorkers(query: search);
    });

final adminCleaningMutationProvider =
    StateNotifierProvider.autoDispose<AdminCleaningMutationNotifier, bool>((
      ref,
    ) {
      ref.watch(authSessionEpochProvider);
      return AdminCleaningMutationNotifier(ref);
    });

class AdminCleaningMutationNotifier extends StateNotifier<bool> {
  final Ref _ref;

  AdminCleaningMutationNotifier(this._ref) : super(false);

  Future<T> _runGuarded<T>(
    Future<T> Function(AdminCleaningRepository repo) task, {
    bool refreshPackages = false,
    bool refreshRosters = false,
  }) async {
    if (state) {
      throw ApiException('Операция уже выполняется');
    }

    final startEpoch = _ref.read(authSessionEpochProvider);
    final keepAliveLink = _ref.keepAlive();
    state = true;

    try {
      final repo = _ref.read(adminCleaningRepositoryProvider);
      final result = await task(repo);

      if (mounted && _ref.read(authSessionEpochProvider) == startEpoch) {
        if (refreshPackages) {
          _ref.invalidate(adminCleaningPackagesProvider);
        }
        if (refreshRosters) {
          _ref.invalidate(adminCleaningRostersProvider);
        }
      }
      return result;
    } finally {
      if (mounted) state = false;
      keepAliveLink.close();
    }
  }

  Future<AdminCleaningPackageModel> upsertPackage({
    String? packageId,
    required JsonMap payload,
  }) {
    return _runGuarded(
      (repo) => repo.upsertPackage(packageId: packageId, payload: payload),
      refreshPackages: true,
    );
  }

  Future<void> togglePackage(String packageId, bool isActive) {
    return _runGuarded(
      (repo) => repo.togglePackage(packageId, isActive),
      refreshPackages: true,
    );
  }

  Future<String> assignWorker({
    required String visitId,
    required String workerId,
    bool applyToRemainingVisits = false,
  }) {
    return _runGuarded(
      (repo) => repo.assignWorker(
        visitId: visitId,
        workerId: workerId,
        applyToRemainingVisits: applyToRemainingVisits,
      ),
      refreshRosters: true,
    );
  }

  Future<String> releaseVisitPayout(String visitId) {
    return _runGuarded(
      (repo) => repo.releaseVisitPayout(visitId),
      refreshRosters: true,
    );
  }

  Future<String> cancelPackageOrder({required String orderId, String? reason}) {
    return _runGuarded(
      (repo) => repo.cancelPackageOrder(orderId: orderId, reason: reason),
      refreshRosters: true,
    );
  }
}
