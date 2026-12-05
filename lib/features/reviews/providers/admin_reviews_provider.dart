import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/admin_review_models.dart';

export '../data/admin_review_models.dart';

final adminReviewFilterProvider = StateProvider<AdminReviewFilter>(
  (ref) => const AdminReviewFilter(),
);

final adminReviewStatsProvider = FutureProvider.autoDispose<AdminReviewStats>((
  ref,
) async {
  final isAuthenticated = ref.watch(isAuthenticatedProvider);
  ref.watch(authSessionEpochProvider);
  if (!isAuthenticated) return Completer<AdminReviewStats>().future;

  try {
    final api = ref.watch(apiClientProvider);
    final res = await api.dio.get('/reviews/admin/stats');
    final raw = res.data is Map ? res.data['data'] : null;
    return AdminReviewStats.fromJson(
      raw is Map ? JsonMap.from(raw) : const <String, dynamic>{},
    );
  } catch (e) {
    throw ApiException.fromDioException(e);
  }
});

final adminReviewSettingsProvider =
    FutureProvider.autoDispose<AdminReviewSettings>((ref) async {
      final isAuthenticated = ref.watch(isAuthenticatedProvider);
      ref.watch(authSessionEpochProvider);
      if (!isAuthenticated) return Completer<AdminReviewSettings>().future;

      try {
        final api = ref.watch(apiClientProvider);
        final res = await api.dio.get('/reviews/admin/settings');
        final raw = res.data is Map ? res.data['data'] : null;
        return AdminReviewSettings.fromJson(
          raw is Map ? JsonMap.from(raw) : const <String, dynamic>{},
        );
      } catch (e) {
        throw ApiException.fromDioException(e);
      }
    });
final adminReviewsListProvider =
    FutureProvider.autoDispose<List<AdminReviewModel>>((ref) async {
      final isAuthenticated = ref.watch(isAuthenticatedProvider);
      ref.watch(authSessionEpochProvider);
      if (!isAuthenticated) return Completer<List<AdminReviewModel>>().future;

      final f = ref.watch(adminReviewFilterProvider);

      try {
        final api = ref.watch(apiClientProvider);
        final res = await api.dio.get(
          '/reviews/admin/list',
          queryParameters: {
            'status': f.status,
            'direction': f.direction,
            'appealStatus': f.appealStatus,
            if (f.flaggedOnly) 'flaggedOnly': 'true',
            if (f.includeDeleted) 'includeDeleted': 'true',
            if (f.maxRating != null) 'maxRating': f.maxRating.toString(),
            if (f.search.trim().isNotEmpty) 'search': f.search.trim(),
            'limit': '50',
          },
        );
        final rawList = (res.data is Map && res.data['data'] is List)
            ? res.data['data'] as List<dynamic>
            : const <dynamic>[];
        return rawList
            .whereType()
            .map((e) => AdminReviewModel.fromJson(JsonMap.from(e)))
            .toList();
      } catch (e) {
        throw ApiException.fromDioException(e);
      }
    });
final adminReviewsControllerProvider = Provider<AdminReviewsController>(
  (ref) => AdminReviewsController(ref),
);

class AdminReviewsController {
  final Ref _ref;

  AdminReviewsController(this._ref);

  void refreshAll() {
    _ref.invalidate(adminReviewsListProvider);
    _ref.invalidate(adminReviewStatsProvider);
  }

  /// PATCH /api/reviews/admin/:reviewId/moderate
  /// Supports status, restoreDeleted, redact comment, hide worker reply, pin, excludeFromRating, adminNote
  Future<String> moderateReview(
    String reviewId,
    Map<String, dynamic> payload,
  ) async {
    try {
      final res = await _ref
          .read(apiClientProvider)
          .dio
          .patch('/reviews/admin/$reviewId/moderate', data: payload);
      refreshAll();
      final body = res.data is Map ? res.data as Map : const {};
      return (body['message'] ?? 'Отзыв обновлен').toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/reviews/admin/:reviewId/reply
  /// Publishes official Klinciti reply and locks user deletion
  Future<String> replyAsAdmin({
    required String reviewId,
    required String replyText,
  }) async {
    try {
      final res = await _ref
          .read(apiClientProvider)
          .dio
          .post(
            '/reviews/admin/$reviewId/reply',
            data: {'replyText': replyText.trim()},
          );
      refreshAll();
      final body = res.data is Map ? res.data as Map : const {};
      return (body['message'] ?? 'Официальный ответ опубликован').toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// PATCH /api/reviews/admin/:reviewId/resolve-appeal
  Future<String> resolveAppeal({
    required String reviewId,
    required String
    decision, // UPHOLD_HIDE | UPHOLD_EXCLUDE_RATING | DISMISS_KEEP
    required String resolutionNote,
  }) async {
    try {
      final res = await _ref
          .read(apiClientProvider)
          .dio
          .patch(
            '/reviews/admin/$reviewId/resolve-appeal',
            data: {
              'decision': decision,
              'resolutionNote': resolutionNote.trim(),
            },
          );
      refreshAll();
      final body = res.data is Map ? res.data as Map : const {};
      return (body['message'] ?? 'Решение по жалобе сохранено').toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// DELETE /api/reviews/admin/:reviewId (Administrator only)
  Future<String> deleteReview(String reviewId) async {
    try {
      final res = await _ref
          .read(apiClientProvider)
          .dio
          .delete('/reviews/admin/$reviewId');
      refreshAll();
      final body = res.data is Map ? res.data as Map : const {};
      return (body['message'] ?? 'Отзыв удален').toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// PATCH /api/reviews/admin/settings (Administrator only)
  Future<String> updateSettings(Map<String, dynamic> patch) async {
    try {
      final res = await _ref
          .read(apiClientProvider)
          .dio
          .patch('/reviews/admin/settings', data: patch);
      _ref.invalidate(adminReviewSettingsProvider);
      final body = res.data is Map ? res.data as Map : const {};
      return (body['message'] ?? 'Настройки сохранены').toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
