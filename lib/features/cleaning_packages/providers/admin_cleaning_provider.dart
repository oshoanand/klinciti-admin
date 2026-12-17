import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/admin_cleaning_models.dart';
import '../data/admin_cleaning_repository.dart';

export '../data/admin_cleaning_models.dart';
export '../data/admin_cleaning_repository.dart' show AdminDeletePackageResult;

/// Aligned with `app_router.dart` `_privilegedAdminRoles`:
/// ADMINISTRATOR / SUPER_ADMIN have full CRUD; SUPPORT gets roster dispatch only.
final adminCanManagePackagesProvider = Provider<bool>((ref) {
  final role = ref.watch(currentAdminRoleProvider).trim().toUpperCase();
  return role == 'ADMINISTRATOR' || role == 'SUPER_ADMIN';
});

/// Unified AsyncNotifier managing Cleaning Packages with optimistic toggles & rollback.
final adminCleaningPackagesProvider =
    AsyncNotifierProvider.autoDispose<
      AdminCleaningPackagesNotifier,
      List<AdminCleaningPackageModel>
    >(AdminCleaningPackagesNotifier.new);

class AdminCleaningPackagesNotifier
    extends AutoDisposeAsyncNotifier<List<AdminCleaningPackageModel>> {
  final Set<String> _togglingIds = <String>{};
  bool _isDisposed = false;

  @override
  Future<List<AdminCleaningPackageModel>> build() async {
    _isDisposed = false;
    ref.onDispose(() => _isDisposed = true);

    final isAuth = ref.watch(isAuthenticatedProvider);
    ref.watch(authSessionEpochProvider);
    if (!isAuth) return Completer<List<AdminCleaningPackageModel>>().future;

    return ref.watch(adminCleaningRepositoryProvider).fetchPackages();
  }

  Future<void> refreshCatalog() async {
    final startEpoch = ref.read(authSessionEpochProvider);
    final next = await AsyncValue.guard(
      () => ref.read(adminCleaningRepositoryProvider).fetchPackages(),
    );
    if (_isDisposed || ref.read(authSessionEpochProvider) != startEpoch) return;
    state = next;
  }

  /// Flips `isActive` optimistically in the UI, sends `expectedVersion` to the API,
  /// reconciles server `version` on success, or rolls back + resyncs on 409 conflict.
  Future<void> togglePackageOptimistic(
    String packageId,
    bool nextActive,
  ) async {
    if (_togglingIds.contains(packageId)) return;

    final previousList = state.valueOrNull;
    if (previousList == null) return;

    final index = previousList.indexWhere((p) => p.id == packageId);
    if (index == -1) return;

    final target = previousList[index];
    final startEpoch = ref.read(authSessionEpochProvider);
    final keepAliveLink = ref.keepAlive();

    _togglingIds.add(packageId);

    final optimisticList = List<AdminCleaningPackageModel>.of(previousList);
    optimisticList[index] = target.copyWith(isActive: nextActive);
    state = AsyncValue.data(optimisticList);

    try {
      final updatedFromServer = await ref
          .read(adminCleaningRepositoryProvider)
          .togglePackage(
            packageId,
            nextActive,
            expectedVersion: target.version,
          );

      if (_isDisposed || ref.read(authSessionEpochProvider) != startEpoch) {
        return;
      }

      final currentList = state.valueOrNull ?? optimisticList;
      final latestIdx = currentList.indexWhere((p) => p.id == packageId);
      if (latestIdx != -1) {
        final merged = List<AdminCleaningPackageModel>.of(currentList);
        merged[latestIdx] = merged[latestIdx].copyWith(
          isActive: updatedFromServer.isActive,
          version: updatedFromServer.version,
          updatedAt: updatedFromServer.updatedAt,
        );
        state = AsyncValue.data(merged);
      }
    } catch (e) {
      if (!_isDisposed && ref.read(authSessionEpochProvider) == startEpoch) {
        state = AsyncValue.data(previousList);
        if (e is ApiException && e.code == 'VERSION_CONFLICT') {
          unawaited(refreshCatalog());
        }
      }
      rethrow;
    } finally {
      _togglingIds.remove(packageId);
      keepAliveLink.close();
    }
  }

  /// Creates (with Idempotency-Key) or updates (with expectedVersion) a package.
  Future<AdminCleaningPackageModel> upsertPackage({
    String? packageId,
    required JsonMap payload,
    String? idempotencyKey,
    int? expectedVersion,
  }) async {
    final startEpoch = ref.read(authSessionEpochProvider);
    final keepAliveLink = ref.keepAlive();

    try {
      final saved = await ref
          .read(adminCleaningRepositoryProvider)
          .upsertPackage(
            packageId: packageId,
            payload: payload,
            idempotencyKey: idempotencyKey,
            expectedVersion: expectedVersion,
          );

      if (!_isDisposed && ref.read(authSessionEpochProvider) == startEpoch) {
        await refreshCatalog();
      }
      return saved;
    } finally {
      keepAliveLink.close();
    }
  }

  /// Clones an existing package as an inactive draft so pricing/city can be edited safely.
  Future<AdminCleaningPackageModel> duplicatePackage(
    AdminCleaningPackageModel source,
  ) async {
    final payload = <String, dynamic>{
      'categoryId': source.categoryId,
      'city': source.city,
      'name': '${source.name} (копия)',
      'description': source.description,
      'badgeText': source.badgeText,
      'periodType': source.periodType,
      'periodDays': source.periodDays,
      'totalVisits': source.totalVisits,
      'basePriceKopeks': source.basePriceKopeks,
      'discountedPriceKopeks': source.discountedPriceKopeks,
      'commissionBps': source.commissionBps,
      'serviceScope': source.serviceScope.map((s) => s.toJson()).toList(),
      'defaultWeekdays': source.defaultWeekdays,
      'allowedTimeSlots': source.allowedTimeSlots,
      'rescheduleCutoffHours': source.rescheduleCutoffHours,
      'maxReschedules': source.maxReschedules,
      'autoAcceptHours': source.autoAcceptHours,
      'slaUnassignedAlertHours': source.slaUnassignedAlertHours,
      'isFeatured': false,
      'isActive': false,
      'sortOrder': source.sortOrder + 1,
    };

    return upsertPackage(
      payload: payload,
      idempotencyKey:
          'dup_${source.id}_${DateTime.now().millisecondsSinceEpoch}',
    );
  }

  Future<AdminDeletePackageResult> deletePackage(String packageId) async {
    final previousList = state.valueOrNull;
    final startEpoch = ref.read(authSessionEpochProvider);
    final keepAliveLink = ref.keepAlive();

    try {
      final result = await ref
          .read(adminCleaningRepositoryProvider)
          .deletePackage(packageId);

      if (!_isDisposed && ref.read(authSessionEpochProvider) == startEpoch) {
        if (previousList != null) {
          if (result.wasHardDeleted) {
            state = AsyncValue.data(
              previousList.where((p) => p.id != packageId).toList(),
            );
          } else {
            state = AsyncValue.data(
              previousList
                  .map(
                    (p) => p.id == packageId
                        ? p.copyWith(isActive: false, isFeatured: false)
                        : p,
                  )
                  .toList(),
            );
          }
        }
        unawaited(refreshCatalog());
      }
      return result;
    } finally {
      keepAliveLink.close();
    }
  }
}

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

/// Roster-level dispatch mutations (assign worker, release E2C payout, cancel order).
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

  Future<T> _runRosterOp<T>(
    Future<T> Function(AdminCleaningRepository repo) task,
  ) async {
    if (state) throw ApiException('Операция уже выполняется');

    final startEpoch = _ref.read(authSessionEpochProvider);
    final keepAliveLink = _ref.keepAlive();
    state = true;

    try {
      final result = await task(_ref.read(adminCleaningRepositoryProvider));
      if (mounted && _ref.read(authSessionEpochProvider) == startEpoch) {
        _ref.invalidate(adminCleaningRostersProvider);
      }
      return result;
    } finally {
      if (mounted) state = false;
      keepAliveLink.close();
    }
  }

  Future<String> assignWorker({
    required String visitId,
    required String workerId,
    bool applyToRemainingVisits = false,
  }) => _runRosterOp(
    (repo) => repo.assignWorker(
      visitId: visitId,
      workerId: workerId,
      applyToRemainingVisits: applyToRemainingVisits,
    ),
  );

  Future<String> releaseVisitPayout(String visitId) =>
      _runRosterOp((repo) => repo.releaseVisitPayout(visitId));

  Future<String> cancelPackageOrder({
    required String orderId,
    String? reason,
  }) => _runRosterOp(
    (repo) => repo.cancelPackageOrder(orderId: orderId, reason: reason),
  );
}
