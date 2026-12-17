import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/network/uploader_service.dart';
import 'admin_cleaning_models.dart';

class AdminDeletePackageResult {
  /// 'DELETED' | 'ARCHIVED'
  final String action;
  final String message;

  const AdminDeletePackageResult({required this.action, required this.message});

  bool get wasHardDeleted => action == 'DELETED';
}

final adminCleaningRepositoryProvider = Provider<AdminCleaningRepository>((
  ref,
) {
  return AdminCleaningRepository(
    ref.watch(apiClientProvider),
    ref.watch(uploaderServiceProvider),
  );
});

class AdminCleaningRepository {
  final ApiClient _api;
  final UploaderService _uploader;

  AdminCleaningRepository(this._api, this._uploader);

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

  /// POST /api/cleaning-packages/admin/packages (supports Idempotency-Key)
  /// PATCH /api/cleaning-packages/admin/packages/:packageId (requires expectedVersion)
  Future<AdminCleaningPackageModel> upsertPackage({
    String? packageId,
    required JsonMap payload,
    String? idempotencyKey,
    int? expectedVersion,
  }) async {
    final isUpdate = packageId != null && packageId.trim().isNotEmpty;
    if (isUpdate) {
      _assertUuid(packageId, 'packageId');
      if (expectedVersion == null || expectedVersion < 1) {
        throw ApiException('Отсутствует версия пакета для сохранения');
      }
    }

    try {
      final response = !isUpdate
          ? await _api.dio.post(
              '/cleaning-packages/admin/packages',
              data: payload,
              options:
                  (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
                  ? Options(headers: {'Idempotency-Key': idempotencyKey.trim()})
                  : null,
            )
          : await _api.dio.patch(
              '/cleaning-packages/admin/packages/${Uri.encodeComponent(packageId.trim())}',
              data: {...payload, 'expectedVersion': expectedVersion},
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
  Future<AdminCleaningPackageModel> togglePackage(
    String packageId,
    bool isActive, {
    int? expectedVersion,
  }) async {
    final cleanId = packageId.trim();
    _assertUuid(cleanId, 'packageId');

    try {
      final response = await _api.dio.patch(
        '/cleaning-packages/admin/packages/${Uri.encodeComponent(cleanId)}/toggle',
        data: {
          'isActive': isActive,
          if (expectedVersion != null) 'expectedVersion': expectedVersion,
        },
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

  /// DELETE /api/cleaning-packages/admin/packages/:packageId
  /// Hard-deletes unused packages; safely archives packages referenced by orders.
  Future<AdminDeletePackageResult> deletePackage(String packageId) async {
    final cleanId = packageId.trim();
    _assertUuid(cleanId, 'packageId');

    try {
      final response = await _api.dio.delete(
        '/cleaning-packages/admin/packages/${Uri.encodeComponent(cleanId)}',
      );
      final body = response.data is Map
          ? JsonMap.from(response.data as Map)
          : <String, dynamic>{};

      return AdminDeletePackageResult(
        action: (body['action'] ?? 'DELETED').toString().trim().toUpperCase(),
        message: (body['message'] ?? 'Пакет удалён').toString().trim(),
      );
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// Requests a MinIO Presigned PUT URL from `/cleaning-packages/admin/packages/presigned-url`
  /// and uploads the compressed, EXIF-stripped image directly to MinIO.
  Future<String> uploadPackagePhoto(XFile file, {String? packageId}) async {
    final cleanPkgId = packageId?.trim();
    if (cleanPkgId != null && cleanPkgId.isNotEmpty) {
      _assertUuid(cleanPkgId, 'packageId');
    }

    final filePath = file.path.trim();
    if (filePath.isEmpty) {
      throw ApiException('Не удалось получить путь к выбранному файлу');
    }

    return _uploader.uploadFileDirectly(
      file: File(filePath),
      endpoint: '/cleaning-packages/admin/packages/presigned-url',
      payloadData: {
        if (cleanPkgId != null && cleanPkgId.isNotEmpty)
          'packageId': cleanPkgId,
      },
      compress: true,
      imageContext: 'banner',
    );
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
      return (body['message'] ?? 'Мастер успешно назначен').toString().trim();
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
      return (body['message'] ?? 'Выплата мастеру инициирована')
          .toString()
          .trim();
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
      return (body['message'] ?? 'Пакет отменён, возврат оформлен')
          .toString()
          .trim();
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// GET /api/categories (for category picker in Step 1 of wizard)
  Future<List<AdminCategoryOption>> fetchCategories() async {
    try {
      final response = await _api.dio.get('/categories/list');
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

  /// GET /api/admin/workers (searchable active worker directory for assignment sheet)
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
