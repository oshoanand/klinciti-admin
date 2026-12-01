import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/worker_model.dart';

typedef JsonMap = Map<String, dynamic>;
typedef StatsMap = Map<String, int>;
typedef WorkerModelList = List<WorkerModel>;

bool _watchActiveAdminSession(Ref ref) {
  final isAuthenticated = ref.watch(isAuthenticatedProvider);
  final userId = ref.watch(
    currentUserProvider.select((u) => u?['id']?.toString().trim()),
  );
  ref.watch(authSessionEpochProvider);
  return isAuthenticated && userId != null && userId.isNotEmpty;
}

// ==========================================
// 1. WORKER STATS PROVIDER
// ==========================================
final workerStatsProvider = FutureProvider.autoDispose<StatsMap>((ref) async {
  if (!_watchActiveAdminSession(ref)) {
    return Completer<StatsMap>().future;
  }

  final api = ref.watch(apiClientProvider);
  try {
    final response = await api.dio.get('/workers/admin/stats');
    final raw = response.data;
    final JsonMap data = (raw is Map && raw['data'] is Map)
        ? JsonMap.from(raw['data'] as Map)
        : (raw is Map ? JsonMap.from(raw) : JsonMap());

    return {
      'PENDING_MODERATION':
          int.tryParse((data['PENDING_MODERATION'] ?? 0).toString()) ?? 0,
      'ACTIVE': int.tryParse((data['ACTIVE'] ?? 0).toString()) ?? 0,
      'BLOCKED': int.tryParse((data['BLOCKED'] ?? 0).toString()) ?? 0,
      'REJECTED': int.tryParse((data['REJECTED'] ?? 0).toString()) ?? 0,
    };
  } catch (e) {
    throw ApiException.fromDioException(e);
  }
});

// ==========================================
// 2. PAGINATED WORKERS LIST PROVIDER
// ==========================================
class WorkerFilter {
  final String? authStatus;
  final String? moderationStatus;

  const WorkerFilter({this.authStatus, this.moderationStatus});

  JsonMap toQueryParameters({required int page, required int limit}) {
    final cleanAuth = authStatus?.trim();
    final cleanMod = moderationStatus?.trim();
    return {
      'page': page,
      'limit': limit,
      if (cleanAuth != null && cleanAuth.isNotEmpty) 'authStatus': cleanAuth,
      if (cleanMod != null && cleanMod.isNotEmpty) 'moderationStatus': cleanMod,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorkerFilter &&
          runtimeType == other.runtimeType &&
          authStatus == other.authStatus &&
          moderationStatus == other.moderationStatus;

  @override
  int get hashCode => Object.hash(authStatus, moderationStatus);
}

final workersListProvider = AsyncNotifierProvider.autoDispose
    .family<WorkersListNotifier, WorkerModelList, WorkerFilter>(
      WorkersListNotifier.new,
    );

class WorkersListNotifier
    extends AutoDisposeFamilyAsyncNotifier<WorkerModelList, WorkerFilter> {
  static const int _limit = 20;

  int _page = 1;
  bool _hasMore = true;
  bool _isFetchingMore = false;
  int _generation = 0;

  bool get hasMore => _hasMore;
  bool get isFetchingMore => _isFetchingMore;

  @override
  Future<WorkerModelList> build(WorkerFilter arg) async {
    final gen = ++_generation;
    _page = 1;
    _hasMore = true;
    _isFetchingMore = false;

    ref.onDispose(() {
      _generation++;
    });

    if (!_watchActiveAdminSession(ref)) {
      _hasMore = false;
      return Completer<WorkerModelList>().future;
    }

    final workers = await _fetchPage(1);
    if (gen != _generation) {
      return Completer<WorkerModelList>().future;
    }
    return workers;
  }

  Future<WorkerModelList> _fetchPage(int pageIndex) async {
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.dio.get(
        '/workers/admin/list',
        queryParameters: arg.toQueryParameters(page: pageIndex, limit: _limit),
      );

      final raw = response.data;
      final List<dynamic> data = (raw is Map && raw['data'] is List)
          ? raw['data'] as List<dynamic>
          : (raw is List ? raw : const []);

      final meta = (raw is Map && raw['meta'] is Map)
          ? JsonMap.from(raw['meta'] as Map)
          : JsonMap();
      final int? total = int.tryParse((meta['total'] ?? '').toString());

      final workers = data
          .whereType()
          .map((json) => WorkerModel.fromJson(JsonMap.from(json)))
          .toList();

      if ((total != null && total >= 0 && pageIndex * _limit >= total) ||
          workers.length < _limit) {
        _hasMore = false;
      }

      return workers;
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> loadMore() async {
    final currentList = state.valueOrNull;
    if (_isFetchingMore || !_hasMore || state.hasError || currentList == null) {
      return;
    }

    final gen = _generation;
    _isFetchingMore = true;
    final nextPage = _page + 1;

    try {
      final newWorkers = await _fetchPage(nextPage);
      if (gen != _generation) return;

      final latest = state.valueOrNull ?? currentList;
      final existingIds = latest.map((w) => w.id).toSet();
      final uniqueNew = newWorkers
          .where((w) => !existingIds.contains(w.id))
          .toList();

      _page = nextPage;
      // Re-emit even if uniqueNew is empty so the bottom spinner hides when _hasMore flips false
      state = AsyncData([...latest, ...uniqueNew]);
    } catch (_) {
      // Keep current `_page` so admin can retry scrolling
    } finally {
      if (gen == _generation) {
        _isFetchingMore = false;
      }
    }
  }
}

// ==========================================
// 3. SINGLE WORKER DETAIL PROVIDER
// ==========================================
final workerDetailProvider = FutureProvider.autoDispose
    .family<WorkerModel, String>((ref, workerId) async {
      final cleanId = workerId.trim();
      if (!_watchActiveAdminSession(ref) || cleanId.isEmpty) {
        return Completer<WorkerModel>().future;
      }

      try {
        final api = ref.watch(apiClientProvider);
        final response = await api.dio.get('/workers/admin/$cleanId');

        final raw = response.data;
        if (raw is! Map) {
          throw ApiException('Некорректный ответ сервера при загрузке анкеты');
        }
        final JsonMap workerMap = (raw['data'] is Map)
            ? JsonMap.from(raw['data'] as Map)
            : JsonMap.from(raw);

        return WorkerModel.fromJson(workerMap);
      } catch (e) {
        throw ApiException.fromDioException(e);
      }
    });
