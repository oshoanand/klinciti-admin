import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../../jobs/providers/job_detail_provider.dart' show jobDetailProvider;
import '../../jobs/providers/job_provider.dart' show jobStatsProvider;
import '../../workers/providers/workers_provider.dart'
    show workerDetailProvider, workerStatsProvider;
import '../models/cash_control_models.dart';

enum CashMonitorFilter { debtors, overLimit, blocked, suspended, all }

extension CashMonitorFilterX on CashMonitorFilter {
  String get apiValue {
    switch (this) {
      case CashMonitorFilter.debtors:
        return 'DEBTORS';
      case CashMonitorFilter.overLimit:
        return 'OVER_LIMIT';
      case CashMonitorFilter.blocked:
        return 'BLOCKED';
      case CashMonitorFilter.suspended:
        return 'SUSPENDED';
      case CashMonitorFilter.all:
        return 'ALL';
    }
  }

  String get label {
    switch (this) {
      case CashMonitorFilter.debtors:
        return 'Должники';
      case CashMonitorFilter.overLimit:
        return 'Выше лимита';
      case CashMonitorFilter.blocked:
        return 'Без наличных';
      case CashMonitorFilter.suspended:
        return 'Заблокированы';
      case CashMonitorFilter.all:
        return 'Все';
    }
  }
}

bool _watchActiveCashSession(Ref ref) {
  final isAuthenticated = ref.watch(isAuthenticatedProvider);
  final userId = ref.watch(
    currentUserProvider.select((u) => u?['id']?.toString().trim()),
  );
  ref.watch(authSessionEpochProvider);
  return isAuthenticated && userId != null && userId.isNotEmpty;
}

Map<String, dynamic> _asMap(dynamic raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return const {};
}

// ============================================================================
// 1. CASH MONITOR PROVIDER
// ============================================================================

class CashMonitorState {
  final bool isLoading;
  final String? error;
  final CashMonitorFilter filter;
  final String search;
  final CashSummary summary;
  final PlatformCashSettings? settings;
  final List<WorkerCashItem> debtors;
  final List<OpenCashDispute> openDisputes;

  const CashMonitorState({
    this.isLoading = false,
    this.error,
    this.filter = CashMonitorFilter.debtors,
    this.search = '',
    this.summary = const CashSummary(),
    this.settings,
    this.debtors = const [],
    this.openDisputes = const [],
  });

  CashMonitorState copyWith({
    bool? isLoading,
    String? error,
    bool clearError = false,
    CashMonitorFilter? filter,
    String? search,
    CashSummary? summary,
    PlatformCashSettings? settings,
    List<WorkerCashItem>? debtors,
    List<OpenCashDispute>? openDisputes,
  }) {
    return CashMonitorState(
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      filter: filter ?? this.filter,
      search: search ?? this.search,
      summary: summary ?? this.summary,
      settings: settings ?? this.settings,
      debtors: debtors ?? this.debtors,
      openDisputes: openDisputes ?? this.openDisputes,
    );
  }
}

final adminCashMonitorProvider =
    StateNotifierProvider.autoDispose<
      AdminCashMonitorNotifier,
      CashMonitorState
    >((ref) {
      final hasSession = _watchActiveCashSession(ref);
      return AdminCashMonitorNotifier(
        ref,
        ref.watch(apiClientProvider),
        hasSession: hasSession,
      );
    });

class AdminCashMonitorNotifier extends StateNotifier<CashMonitorState> {
  final Ref _ref;
  final ApiClient _api;
  final bool _hasSession;
  int _loadSeq = 0;

  AdminCashMonitorNotifier(this._ref, this._api, {required bool hasSession})
    : _hasSession = hasSession,
      super(const CashMonitorState()) {
    if (_hasSession) {
      unawaited(loadOverview());
    }
  }

  Future<void> loadOverview({CashMonitorFilter? filter, String? search}) async {
    if (!_hasSession || !mounted) return;

    final seq = ++_loadSeq;
    final nextFilter = filter ?? state.filter;
    final nextSearch = search ?? state.search;

    state = state.copyWith(
      isLoading: true,
      filter: nextFilter,
      search: nextSearch,
      clearError: true,
    );

    try {
      final res = await _api.dio.get(
        '/admin/cash/overview',
        queryParameters: {
          'filter': nextFilter.apiValue,
          if (nextSearch.trim().isNotEmpty) 'search': nextSearch.trim(),
          'page': 1,
          'limit': 50,
        },
      );

      if (!mounted || seq != _loadSeq) return;

      final data = _asMap(res.data);
      final rawDebtors = data['debtors'];
      final rawDisputes = data['openDisputes'];

      state = state.copyWith(
        isLoading: false,
        summary: CashSummary.fromJson(_asMap(data['summary'])),
        settings: data['settings'] is Map
            ? PlatformCashSettings.fromJson(_asMap(data['settings']))
            : state.settings,
        debtors: rawDebtors is List
            ? rawDebtors
                  .whereType()
                  .map((e) => WorkerCashItem.fromJson(_asMap(e)))
                  .toList()
            : const [],
        openDisputes: rawDisputes is List
            ? rawDisputes
                  .whereType()
                  .map((e) => OpenCashDispute.fromJson(_asMap(e)))
                  .toList()
            : const [],
      );
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      state = state.copyWith(
        isLoading: false,
        error: ApiException.fromDioException(e).message,
      );
    }
  }

  Future<String> settleDebt({
    required String workerId,
    required double amountRub,
    required String reference,
    required String paymentChannel,
    String? note,
  }) async {
    try {
      final res = await _api.dio.post(
        '/admin/workers/$workerId/settle-debt',
        data: {
          'amountRub': amountRub,
          'reference': reference.trim(),
          'paymentChannel': paymentChannel,
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
      );
      if (mounted) {
        _ref.invalidate(workerLedgerProvider(workerId));
        _ref.invalidate(workerDetailProvider(workerId));
        await loadOverview();
      }
      return (_asMap(res.data)['message'] ?? 'Баланс исполнителя обновлен')
          .toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<String> adjustWallet({
    required String workerId,
    required double amountRub,
    required String reference,
    required String note,
    String entryType = 'MANUAL_ADJUSTMENT',
  }) async {
    try {
      final res = await _api.dio.post(
        '/admin/workers/$workerId/adjust',
        data: {
          'amountRub': amountRub,
          'reference': reference.trim(),
          'note': note.trim(),
          'entryType': entryType,
        },
      );
      if (mounted) {
        _ref.invalidate(workerLedgerProvider(workerId));
        _ref.invalidate(workerDetailProvider(workerId));
        await loadOverview();
      }
      return (_asMap(res.data)['message'] ?? 'Корректировка выполнена')
          .toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<String> updateCashPolicy({
    required String workerId,
    double? debtLimitRub,
    bool? manualCashBan,
    bool? resetOverdueClock,
    String? reason,
  }) async {
    try {
      final res = await _api.dio.patch(
        '/admin/workers/$workerId/cash-policy',
        data: {
          if (debtLimitRub != null) 'debtLimitRub': debtLimitRub,
          if (manualCashBan != null) 'manualCashBan': manualCashBan,
          if (resetOverdueClock == true) 'resetOverdueClock': true,
          if (reason != null && reason.trim().isNotEmpty)
            'reason': reason.trim(),
        },
      );
      if (mounted) {
        _ref.invalidate(workerLedgerProvider(workerId));
        _ref.invalidate(workerDetailProvider(workerId));
        await loadOverview();
      }
      return (_asMap(res.data)['message'] ?? 'Политика наличных обновлена')
          .toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<String> remindWorker(String workerId, {String? customMessage}) async {
    try {
      final res = await _api.dio.post(
        '/admin/workers/$workerId/remind-due',
        data: {
          if (customMessage != null && customMessage.trim().isNotEmpty)
            'customMessage': customMessage.trim(),
        },
      );
      return (_asMap(res.data)['message'] ?? 'Напоминание отправлено')
          .toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<String> remindAllOverdue() async {
    try {
      final res = await _api.dio.post('/admin/cash/remind-overdue');
      return (_asMap(res.data)['message'] ?? 'Напоминания отправлены')
          .toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<String> unsuspendWorker({
    required String workerId,
    required bool grantGracePeriod,
    String? note,
  }) async {
    try {
      final res = await _api.dio.post(
        '/admin/workers/$workerId/unsuspend',
        data: {
          'grantGracePeriod': grantGracePeriod,
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
      );
      if (mounted) {
        _ref.invalidate(workerLedgerProvider(workerId));
        _ref.invalidate(workerDetailProvider(workerId));
        _ref.invalidate(workerStatsProvider);
        await loadOverview();
      }
      return (_asMap(res.data)['message'] ?? 'Аккаунт разблокирован')
          .toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<String> resolveCashDispute({
    required String jobId,
    String? workerId,
    required String resolution,
    required String note,
  }) async {
    try {
      final res = await _api.dio.post(
        '/admin/jobs/$jobId/resolve-cash-dispute',
        data: {'resolution': resolution, 'note': note.trim()},
      );
      if (mounted) {
        _ref.invalidate(jobDetailProvider(jobId));
        _ref.invalidate(jobStatsProvider);
        if (workerId != null && workerId.isNotEmpty) {
          _ref.invalidate(workerLedgerProvider(workerId));
        }
        await loadOverview();
      }
      return (_asMap(res.data)['message'] ?? 'Спор закрыт').toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}

// ============================================================================
// 2. WORKER LEDGER PROVIDER
// ============================================================================

final workerLedgerProvider = FutureProvider.autoDispose
    .family<List<WorkerLedgerEntry>, String>((ref, workerId) async {
      final cleanId = workerId.trim();
      if (!_watchActiveCashSession(ref) || cleanId.isEmpty) {
        return Completer<List<WorkerLedgerEntry>>().future;
      }

      try {
        final api = ref.watch(apiClientProvider);
        final res = await api.dio.get(
          '/admin/workers/$cleanId/ledger',
          queryParameters: {'limit': 50, 'offset': 0},
        );
        final data = _asMap(res.data);
        final rawEntries = data['entries'];
        if (rawEntries is! List) return const [];

        return rawEntries
            .whereType()
            .map((e) => WorkerLedgerEntry.fromJson(_asMap(e)))
            .toList();
      } catch (e) {
        throw ApiException.fromDioException(e);
      }
    });

// ============================================================================
// 3. ADMIN CASH SETTINGS PROVIDER
// ============================================================================

class AdminCashSettingsState {
  final bool isLoading;
  final bool isSaving;
  final String? error;
  final PlatformCashSettings settings;
  final String? updatedByName;
  final DateTime? updatedAt;

  const AdminCashSettingsState({
    this.isLoading = false,
    this.isSaving = false,
    this.error,
    this.settings = const PlatformCashSettings(),
    this.updatedByName,
    this.updatedAt,
  });

  AdminCashSettingsState copyWith({
    bool? isLoading,
    bool? isSaving,
    String? error,
    bool clearError = false,
    PlatformCashSettings? settings,
    String? updatedByName,
    DateTime? updatedAt,
  }) {
    return AdminCashSettingsState(
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      error: clearError ? null : (error ?? this.error),
      settings: settings ?? this.settings,
      updatedByName: updatedByName ?? this.updatedByName,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

final adminCashSettingsProvider =
    StateNotifierProvider.autoDispose<
      AdminCashSettingsNotifier,
      AdminCashSettingsState
    >((ref) {
      final hasSession = _watchActiveCashSession(ref);
      return AdminCashSettingsNotifier(
        ref.watch(apiClientProvider),
        hasSession: hasSession,
      );
    });

class AdminCashSettingsNotifier extends StateNotifier<AdminCashSettingsState> {
  final ApiClient _api;
  final bool _hasSession;

  AdminCashSettingsNotifier(this._api, {required bool hasSession})
    : _hasSession = hasSession,
      super(const AdminCashSettingsState()) {
    if (_hasSession) {
      unawaited(loadSettings());
    }
  }

  Future<void> loadSettings() async {
    if (!_hasSession || !mounted) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final res = await _api.dio.get('/admin/cash/settings');
      if (!mounted) return;

      final data = _asMap(res.data);
      final meta = _asMap(data['meta']);

      state = state.copyWith(
        isLoading: false,
        settings: PlatformCashSettings.fromJson(_asMap(data['settings'])),
        updatedByName: meta['updatedByName']?.toString(),
        updatedAt: meta['updatedAt'] != null
            ? DateTime.tryParse(meta['updatedAt'].toString())
            : null,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: ApiException.fromDioException(e).message,
      );
    }
  }

  Future<String> saveSettings(PlatformCashSettings next) async {
    if (state.isSaving) {
      throw ApiException('Сохранение уже выполняется');
    }
    state = state.copyWith(isSaving: true, clearError: true);
    try {
      final res = await _api.dio.patch(
        '/admin/cash/settings',
        data: next.toPatchJson(),
      );
      final data = _asMap(res.data);
      final meta = _asMap(data['meta']);

      if (mounted) {
        state = state.copyWith(
          isSaving: false,
          settings: PlatformCashSettings.fromJson(_asMap(data['settings'])),
          updatedByName: meta['updatedByName']?.toString(),
          updatedAt: meta['updatedAt'] != null
              ? DateTime.tryParse(meta['updatedAt'].toString())
              : null,
        );
      }
      return (data['message'] ?? 'Настройки сохранены').toString();
    } catch (e) {
      if (mounted) state = state.copyWith(isSaving: false);
      throw ApiException.fromDioException(e);
    }
  }

  Future<String> applyDefaultLimit({
    required bool overwriteCustomLimits,
    double? previousDefaultLimitRub,
  }) async {
    try {
      final res = await _api.dio.post(
        '/admin/cash/settings/apply-default-limit',
        data: {
          'overwriteCustomLimits': overwriteCustomLimits,
          if (previousDefaultLimitRub != null)
            'previousDefaultLimitRub': previousDefaultLimitRub,
        },
      );
      return (_asMap(res.data)['message'] ?? 'Лимит применен').toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<OverdueCheckReport> runOverdueCheck({required bool dryRun}) async {
    try {
      final res = await _api.dio.post(
        '/admin/cash/settings/run-overdue-check',
        data: {'dryRun': dryRun},
      );
      final data = _asMap(res.data);
      return OverdueCheckReport.fromJson(_asMap(data['report']));
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
