import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import 'admin_cleaning_models.dart';

final adminCleaningRepositoryProvider = Provider<AdminCleaningRepository>((
  ref,
) {
  return AdminCleaningRepository(ref.watch(apiClientProvider));
});

class AdminCleaningRepository {
  final ApiClient _api;

  AdminCleaningRepository(this._api);

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  void _assertUuid(String id, String fieldLabel) {
    if (!_uuidRegex.hasMatch(id.trim())) {
      throw ApiException('Некорректный формат UUID ($fieldLabel)');
    }
  }

  /// GET /api/cleaning-packages/admin/packages
  Future<List<AdminCleaningPackageModel>> fetchPackages() async {
    try {
      final response = await _api.dio.get('/cleaning-packages/admin/packages');
      final rawList = (response.data is Map && response.data['data'] is List)
          ? response.data['data'] as List<dynamic>
          : const <dynamic>[];

      return rawList
          .whereType()
          .map((m) => AdminCleaningPackageModel.fromJson(JsonMap.from(m)))
          .where((p) => p.id.isNotEmpty)
          .toList();
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/cleaning-packages/admin/packages
  /// PATCH /api/cleaning-packages/admin/packages/:packageId
  Future<AdminCleaningPackageModel> upsertPackage({
    String? packageId,
    required JsonMap payload,
  }) async {
    if (packageId != null && packageId.trim().isNotEmpty) {
      _assertUuid(packageId, 'packageId');
    }

    try {
      final response = (packageId == null || packageId.trim().isEmpty)
          ? await _api.dio.post(
              '/cleaning-packages/admin/packages',
              data: payload,
            )
          : await _api.dio.patch(
              '/cleaning-packages/admin/packages/${Uri.encodeComponent(packageId.trim())}',
              data: payload,
            );

      final body = response.data is Map
          ? JsonMap.from(response.data as Map)
          : <String, dynamic>{};
      final data = body['data'] is Map
          ? JsonMap.from(body['data'] as Map)
          : body;
      return AdminCleaningPackageModel.fromJson(data);
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// PATCH /api/cleaning-packages/admin/packages/:packageId/toggle
  Future<void> togglePackage(String packageId, bool isActive) async {
    final cleanId = packageId.trim();
    _assertUuid(cleanId, 'packageId');

    try {
      await _api.dio.patch(
        '/cleaning-packages/admin/packages/${Uri.encodeComponent(cleanId)}/toggle',
        data: {'isActive': isActive},
      );
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// GET /api/cleaning-packages/admin/rosters
  Future<List<AdminRosterVisitModel>> fetchRosters({
    bool onlyUnassigned = false,
  }) async {
    try {
      final response = await _api.dio.get(
        '/cleaning-packages/admin/rosters',
        queryParameters: {'onlyUnassigned': onlyUnassigned.toString()},
      );
      final rawList = (response.data is Map && response.data['data'] is List)
          ? response.data['data'] as List<dynamic>
          : const <dynamic>[];

      return rawList
          .whereType()
          .map((m) => AdminRosterVisitModel.fromJson(JsonMap.from(m)))
          .where((v) => v.id.isNotEmpty)
          .toList();
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// PATCH /api/cleaning-packages/admin/visits/:visitId/assign
  Future<String> assignWorker({
    required String visitId,
    required String workerId,
    bool applyToRemainingVisits = false,
  }) async {
    final cleanVisitId = visitId.trim();
    final cleanWorkerId = workerId.trim();
    _assertUuid(cleanVisitId, 'visitId');
    _assertUuid(cleanWorkerId, 'workerId');

    try {
      final response = await _api.dio.patch(
        '/cleaning-packages/admin/visits/${Uri.encodeComponent(cleanVisitId)}/assign',
        data: {
          'workerId': cleanWorkerId,
          'applyToRemainingVisits': applyToRemainingVisits,
        },
      );
      final body = response.data is Map
          ? JsonMap.from(response.data as Map)
          : <String, dynamic>{};
      return (body['message'] ?? 'Мастер успешно назначен').toString();
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/cleaning-packages/admin/visits/:visitId/release-payout
  Future<String> releaseVisitPayout(String visitId) async {
    final cleanVisitId = visitId.trim();
    _assertUuid(cleanVisitId, 'visitId');

    try {
      final response = await _api.dio.post(
        '/cleaning-packages/admin/visits/${Uri.encodeComponent(cleanVisitId)}/release-payout',
        data: const <String, dynamic>{},
      );
      final body = response.data is Map
          ? JsonMap.from(response.data as Map)
          : <String, dynamic>{};
      return (body['message'] ?? 'Выплата мастеру инициирована').toString();
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/cleaning-packages/admin/orders/:orderId/cancel
  Future<String> cancelPackageOrder({
    required String orderId,
    String? reason,
  }) async {
    final cleanOrderId = orderId.trim();
    _assertUuid(cleanOrderId, 'orderId');

    try {
      final cleanReason = reason?.trim();
      final response = await _api.dio.post(
        '/cleaning-packages/admin/orders/${Uri.encodeComponent(cleanOrderId)}/cancel',
        data: {
          if (cleanReason != null && cleanReason.isNotEmpty)
            'reason': cleanReason,
        },
      );
      final body = response.data is Map
          ? JsonMap.from(response.data as Map)
          : <String, dynamic>{};
      return (body['message'] ?? 'Пакет отменён, возврат оформлен').toString();
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// Loads root categories for the package editor dropdown.
  /// Adjust the path if your backend serves categories at `/admin/categories`.
  Future<List<AdminCategoryOption>> fetchCategories() async {
    try {
      final response = await _api.dio.get('/categories');
      final raw = response.data is List
          ? response.data as List<dynamic>
          : (response.data is Map && response.data['data'] is List
                ? response.data['data'] as List<dynamic>
                : const <dynamic>[]);

      return raw
          .whereType()
          .map((m) => AdminCategoryOption.fromJson(JsonMap.from(m)))
          .where((c) => c.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Loads active workers for the searchable assignment modal (gracefully returns
  /// empty list if endpoint path differs, falling back to manual UUID entry).
  Future<List<AdminWorkerOption>> searchActiveWorkers({String? query}) async {
    try {
      final response = await _api.dio.get(
        '/admin/workers',
        queryParameters: {
          'status': 'ACTIVE',
          'limit': '50',
          if (query != null && query.trim().isNotEmpty) 'search': query.trim(),
        },
      );
      final raw = (response.data is Map && response.data['data'] is List)
          ? response.data['data'] as List<dynamic>
          : const <dynamic>[];

      return raw
          .whereType()
          .map((m) => AdminWorkerOption.fromJson(JsonMap.from(m)))
          .where((w) => w.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
