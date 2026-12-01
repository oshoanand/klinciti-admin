import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/job_model.dart';

final jobsByStatusProvider = AsyncNotifierProvider.autoDispose
    .family<JobsByStatusNotifier, List<JobModel>, String>(
      JobsByStatusNotifier.new,
    );

class JobsByStatusNotifier
    extends AutoDisposeFamilyAsyncNotifier<List<JobModel>, String> {
  static const int _limit = 20;

  int _page = 1;
  bool _hasMore = true;
  bool _isFetchingMore = false;
  int _generation = 0;

  bool get hasMore => _hasMore;
  bool get isFetchingMore => _isFetchingMore;

  @override
  Future<List<JobModel>> build(String arg) async {
    final gen = ++_generation;
    _page = 1;
    _hasMore = true;
    _isFetchingMore = false;

    ref.onDispose(() {
      _generation++;
    });

    final isAuthenticated = ref.watch(isAuthenticatedProvider);
    final userId = ref.watch(
      currentUserProvider.select((u) => u?['id']?.toString().trim()),
    );
    ref.watch(authSessionEpochProvider);

    if (!isAuthenticated || userId == null || userId.isEmpty) {
      _hasMore = false;
      return Completer<List<JobModel>>().future;
    }

    final jobs = await _fetchPage(1);
    if (gen != _generation) {
      return Completer<List<JobModel>>().future;
    }
    return jobs;
  }

  Future<List<JobModel>> _fetchPage(int pageIndex) async {
    try {
      final api = ref.read(apiClientProvider);

      final response = await api.dio.get(
        '/jobs/by-status',
        queryParameters: {
          'status': arg.trim().toUpperCase(),
          'page': pageIndex,
          'limit': _limit,
        },
      );

      final raw = response.data;
      final List<dynamic> data = (raw is Map && raw['data'] is List)
          ? raw['data'] as List<dynamic>
          : (raw is List ? raw : const []);
      final meta = (raw is Map && raw['meta'] is Map)
          ? Map<String, dynamic>.from(raw['meta'] as Map)
          : const <String, dynamic>{};

      final int? total = int.tryParse((meta['total'] ?? '').toString());

      final jobs = data
          .whereType()
          .map((json) => JobModel.fromJson(Map<String, dynamic>.from(json)))
          .toList();

      if ((total != null && total >= 0 && pageIndex * _limit >= total) ||
          jobs.length < _limit) {
        _hasMore = false;
      }

      return jobs;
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
      final newJobs = await _fetchPage(nextPage);
      if (gen != _generation) return;

      final latest = state.valueOrNull ?? currentList;
      final existingIds = latest.map((j) => j.id).toSet();
      final uniqueNew = newJobs
          .where((j) => !existingIds.contains(j.id))
          .toList();

      _page = nextPage;
      state = AsyncData([...latest, ...uniqueNew]);
    } catch (_) {
      // Keep current `_page` so scrolling again can retry
    } finally {
      if (gen == _generation) {
        _isFetchingMore = false;
      }
    }
  }
}
