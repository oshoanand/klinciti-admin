import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';

typedef JsonMap = Map<String, dynamic>;

class AdminFinanceState {
  final PlatformFinanceSettings? settings;
  final FinanceSummary summary;
  final List<AdminPaymentRecord> payments;
  final String selectedStatus;
  final String searchQuery;
  final int page;
  final int totalPages;
  final bool isLoading;
  final bool isLoadingMore;
  final bool isSavingSettings;
  final bool isRunningBatch;
  final String? error;

  const AdminFinanceState({
    this.settings,
    this.summary = const FinanceSummary(),
    this.payments = const [],
    this.selectedStatus = 'ALL',
    this.searchQuery = '',
    this.page = 1,
    this.totalPages = 1,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.isSavingSettings = false,
    this.isRunningBatch = false,
    this.error,
  });

  bool get hasMore => page < totalPages;

  AdminFinanceState copyWith({
    PlatformFinanceSettings? settings,
    FinanceSummary? summary,
    List<AdminPaymentRecord>? payments,
    String? selectedStatus,
    String? searchQuery,
    int? page,
    int? totalPages,
    bool? isLoading,
    bool? isLoadingMore,
    bool? isSavingSettings,
    bool? isRunningBatch,
    String? error,
    bool clearError = false,
  }) {
    return AdminFinanceState(
      settings: settings ?? this.settings,
      summary: summary ?? this.summary,
      payments: payments ?? this.payments,
      selectedStatus: selectedStatus ?? this.selectedStatus,
      searchQuery: searchQuery ?? this.searchQuery,
      page: page ?? this.page,
      totalPages: totalPages ?? this.totalPages,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isSavingSettings: isSavingSettings ?? this.isSavingSettings,
      isRunningBatch: isRunningBatch ?? this.isRunningBatch,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

final adminFinanceProvider =
    StateNotifierProvider<AdminFinanceNotifier, AdminFinanceState>((ref) {
      final isAuthenticated = ref.watch(isAuthenticatedProvider);
      final userId = ref.watch(
        currentUserProvider.select((u) => u?['id']?.toString().trim()),
      );
      final isSuperAdmin = ref.watch(isSuperAdminProvider);
      ref.watch(authSessionEpochProvider);

      final hasAccess =
          isAuthenticated &&
          userId != null &&
          userId.isNotEmpty &&
          isSuperAdmin;

      return AdminFinanceNotifier(
        ref.watch(adminFinanceRepositoryProvider),
        hasAccess: hasAccess,
      );
    });

class AdminFinanceNotifier extends StateNotifier<AdminFinanceState> {
  final AdminFinanceRepository _repo;
  final bool _hasAccess;

  bool _isFetchingInitial = false;
  int _paymentsSeq = 0;

  AdminFinanceNotifier(this._repo, {required bool hasAccess})
    : _hasAccess = hasAccess,
      super(const AdminFinanceState()) {
    if (_hasAccess) {
      unawaited(loadInitial());
    }
  }

  String _formatError(Object e) => ApiException.fromDioException(e).message;

  void _debugLog(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }

  void _assertAccess() {
    if (!_hasAccess) {
      throw ApiException(
        'Недостаточно прав для управления финансами',
        statusCode: 403,
      );
    }
  }

  Future<void> loadInitial() async {
    if (!_hasAccess || !mounted || _isFetchingInitial) return;
    _isFetchingInitial = true;
    final seq = ++_paymentsSeq;

    state = state.copyWith(isLoading: true, clearError: true);

    PlatformFinanceSettings? loadedSettings = state.settings;
    PaginatedPaymentsResponse? paymentsRes;
    String? firstError;

    try {
      await Future.wait([
        () async {
          try {
            _debugLog('➡️ [Finance] GET /admin/finance/settings');
            loadedSettings = await _repo.getSettings();
          } catch (e, st) {
            _debugLog('❌ [Finance] getSettings failed: $e\n$st');
            firstError ??= _formatError(e);
          }
        }(),
        () async {
          try {
            _debugLog('➡️ [Finance] GET /admin/finance/payments');
            paymentsRes = await _repo.getPayments(
              page: 1,
              status: state.selectedStatus,
              search: state.searchQuery,
            );
          } catch (e, st) {
            _debugLog('❌ [Finance] getPayments failed: $e\n$st');
            firstError ??= _formatError(e);
          }
        }(),
      ]);

      if (!mounted || seq != _paymentsSeq) return;
      state = state.copyWith(
        settings: loadedSettings,
        summary: paymentsRes?.summary ?? state.summary,
        payments: paymentsRes?.items ?? state.payments,
        page: paymentsRes?.page ?? state.page,
        totalPages: paymentsRes?.totalPages ?? state.totalPages,
        isLoading: false,
        error: firstError,
        clearError: firstError == null,
      );
    } finally {
      _isFetchingInitial = false;
    }
  }

  Future<void> refreshPayments({String? status, String? search}) async {
    if (!_hasAccess || !mounted) return;

    final seq = ++_paymentsSeq;
    final nextStatus = status ?? state.selectedStatus;
    final nextSearch = search ?? state.searchQuery;

    state = state.copyWith(
      selectedStatus: nextStatus,
      searchQuery: nextSearch,
      isLoading: true,
      isLoadingMore: false,
      clearError: true,
    );

    try {
      final res = await _repo.getPayments(
        page: 1,
        status: nextStatus,
        search: nextSearch,
      );
      if (!mounted || seq != _paymentsSeq) return;
      state = state.copyWith(
        summary: res.summary,
        payments: res.items,
        page: res.page,
        totalPages: res.totalPages,
        isLoading: false,
        clearError: true,
      );
    } catch (e, st) {
      _debugLog('❌ [Finance] refreshPayments failed: $e\n$st');
      if (!mounted || seq != _paymentsSeq) return;
      state = state.copyWith(isLoading: false, error: _formatError(e));
    }
  }

  Future<void> loadMorePayments() async {
    if (!_hasAccess ||
        !mounted ||
        state.isLoading ||
        state.isLoadingMore ||
        !state.hasMore) {
      return;
    }

    final seq = _paymentsSeq;
    final targetStatus = state.selectedStatus;
    final targetSearch = state.searchQuery;
    final nextPage = state.page + 1;

    state = state.copyWith(isLoadingMore: true);

    try {
      final res = await _repo.getPayments(
        page: nextPage,
        status: targetStatus,
        search: targetSearch,
      );
      if (!mounted || seq != _paymentsSeq) return;
      state = state.copyWith(
        payments: [...state.payments, ...res.items],
        page: res.page,
        totalPages: res.totalPages,
        isLoadingMore: false,
      );
    } catch (e, st) {
      _debugLog('❌ [Finance] loadMorePayments failed: $e\n$st');
      if (!mounted || seq != _paymentsSeq) return;
      state = state.copyWith(isLoadingMore: false);
    }
  }

  Future<void> saveSettings(PlatformFinanceSettings updated) async {
    _assertAccess();
    if (state.isSavingSettings) {
      throw ApiException('Сохранение настроек уже выполняется');
    }

    state = state.copyWith(isSavingSettings: true, clearError: true);
    try {
      final saved = await _repo.updateSettings(updated);
      if (!mounted) return;
      state = state.copyWith(settings: saved, isSavingSettings: false);
    } catch (e) {
      if (mounted) {
        state = state.copyWith(isSavingSettings: false);
      }
      throw ApiException.fromDioException(e);
    }
  }

  Future<JsonMap> runBatchNow() async {
    _assertAccess();
    if (state.isRunningBatch) {
      throw ApiException('Пакетная выплата уже выполняется');
    }

    state = state.copyWith(isRunningBatch: true, clearError: true);
    try {
      final result = await _repo.runPayoutsBatchNow();
      if (mounted) {
        await refreshPayments();
      }
      return result;
    } catch (e) {
      throw ApiException.fromDioException(e);
    } finally {
      if (mounted) {
        state = state.copyWith(isRunningBatch: false);
      }
    }
  }

  Future<void> refundPayment({
    required String paymentId,
    required double amount,
    required String reason,
  }) async {
    _assertAccess();
    try {
      await _repo.issueRefund(
        paymentId: paymentId,
        amount: amount,
        reason: reason,
      );
      if (mounted) {
        await refreshPayments();
      }
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> togglePayoutBlock({
    required String paymentId,
    required bool blocked,
    String? reason,
  }) async {
    _assertAccess();
    try {
      await _repo.setPaymentPayoutBlock(
        paymentId: paymentId,
        blocked: blocked,
        reason: reason,
      );
      if (mounted) {
        await refreshPayments();
      }
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
