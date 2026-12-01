import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../../workers/data/worker_model.dart';
import '../data/audit_log_model.dart';
import '../data/job_model.dart';

typedef JsonMap = Map<String, dynamic>;
typedef StringList = List<String>;
typedef AssignableWorkerList = List<AssignableWorkerModel>;
typedef WorkerModelList = List<WorkerModel>;
typedef AuditLogList = List<AuditLogModel>;

bool _watchActiveAdminDetailSession(Ref ref) {
  final isAuthenticated = ref.watch(isAuthenticatedProvider);
  final userId = ref.watch(
    currentUserProvider.select((u) => u?['id']?.toString().trim()),
  );
  ref.watch(authSessionEpochProvider);
  return isAuthenticated && userId != null && userId.isNotEmpty;
}

// ==========================================
// ASSIGNABLE WORKER MODEL (With Category & Cash Metadata)
// ==========================================
class AssignableWorkerModel {
  final String id;
  final String name;
  final String? mobile;
  final String? avatarUrl;
  final String? city;
  final double rating;
  final bool hasVehicle;
  final bool isCashBlocked;
  final StringList categoryIds;
  final StringList categoryNames;

  const AssignableWorkerModel({
    required this.id,
    required this.name,
    this.mobile,
    this.avatarUrl,
    this.city,
    this.rating = 5.0,
    this.hasVehicle = false,
    this.isCashBlocked = false,
    this.categoryIds = const [],
    this.categoryNames = const [],
  });

  factory AssignableWorkerModel.fromJson(JsonMap json) {
    final rawIds = json['categoryIds'] ?? json['category_ids'];
    final StringList parsedIds = rawIds is List
        ? rawIds
              .map((e) => e?.toString().trim() ?? '')
              .where((s) => s.isNotEmpty)
              .toList()
        : const [];

    final rawNames =
        json['categoryNames'] ?? json['category_names'] ?? json['categories'];
    final StringList parsedNames = rawNames is List
        ? rawNames
              .map(
                (e) => e is Map
                    ? (e['name'] ?? '').toString()
                    : (e ?? '').toString(),
              )
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList()
        : const [];

    final fullName = [json['first_name'], json['last_name']]
        .where((e) => e != null && e.toString().trim().isNotEmpty)
        .join(' ')
        .trim();

    final rawName = json['name']?.toString().trim() ?? '';

    return AssignableWorkerModel(
      id: (json['id'] ?? json['user_id'] ?? '').toString().trim(),
      name: rawName.isNotEmpty
          ? rawName
          : (fullName.isNotEmpty ? fullName : 'Исполнитель'),
      mobile: json['mobile']?.toString().trim(),
      avatarUrl: (json['avatarUrl'] ?? json['avatar_url'] ?? json['image'])
          ?.toString()
          .trim(),
      city: json['city']?.toString().trim(),
      rating: double.tryParse((json['rating'] ?? '5.0').toString()) ?? 5.0,
      hasVehicle: json['hasVehicle'] == true || json['has_vehicle'] == true,
      isCashBlocked:
          json['isCashBlocked'] == true || json['is_cash_blocked'] == true,
      categoryIds: parsedIds,
      categoryNames: parsedNames,
    );
  }
}

// ==========================================
// 1. FETCH SPECIFIC JOB DETAILS
// ==========================================
final jobDetailProvider = FutureProvider.autoDispose.family<JobModel, String>((
  ref,
  jobId,
) async {
  final cleanId = jobId.trim();
  if (!_watchActiveAdminDetailSession(ref) || cleanId.isEmpty) {
    return Completer<JobModel>().future;
  }

  try {
    final api = ref.watch(apiClientProvider);
    final response = await api.dio.get('/jobs/admin/$cleanId');

    final raw = response.data;
    if (raw is! Map) {
      throw ApiException('Некорректный ответ сервера при загрузке заказа');
    }
    final JsonMap jobJson = (raw['data'] is Map)
        ? JsonMap.from(raw['data'] as Map)
        : JsonMap.from(raw);

    return JobModel.fromJson(jobJson);
  } catch (e) {
    throw ApiException.fromDioException(e);
  }
});

// ==========================================
// 2. FETCH ALL AVAILABLE WORKERS (Unfiltered Fallback)
// ==========================================
final availableWorkersProvider = FutureProvider.autoDispose<WorkerModelList>((
  ref,
) async {
  if (!_watchActiveAdminDetailSession(ref)) {
    return Completer<WorkerModelList>().future;
  }

  try {
    final api = ref.watch(apiClientProvider);

    final response = await api.dio.get(
      '/workers/admin/list',
      queryParameters: {
        'authStatus': 'ACTIVE',
        'moderationStatus': 'APPROVED',
        'limit': 100,
      },
    );

    final raw = response.data;
    final List<dynamic> data = raw is List
        ? raw
        : (raw is Map && raw['data'] is List
              ? raw['data'] as List<dynamic>
              : const []);

    return data
        .whereType()
        .map((json) => WorkerModel.fromJson(JsonMap.from(json)))
        .toList();
  } catch (e) {
    throw ApiException.fromDioException(e);
  }
});

// ==========================================
// 3. FETCH WORKERS MATCHING JOB CATEGORY & EXCLUDING SELF-ASSIGNMENT
// ==========================================
final availableWorkersForJobProvider = FutureProvider.autoDispose
    .family<AssignableWorkerList, JobModel>((ref, job) async {
      if (!_watchActiveAdminDetailSession(ref) || job.id.trim().isEmpty) {
        return Completer<AssignableWorkerList>().future;
      }

      try {
        final api = ref.watch(apiClientProvider);

        final Set<String> reqIds = <String>{
          if (job.categoryId != null && job.categoryId!.trim().isNotEmpty)
            job.categoryId!.trim(),
          if (job.subcategoryId != null && job.subcategoryId!.trim().isNotEmpty)
            job.subcategoryId!.trim(),
          ...job.subcategoryIds.map((e) => e.trim()).where((e) => e.isNotEmpty),
        };

        final response = await api.dio.get(
          '/workers/admin/active',
          queryParameters: {
            'jobId': job.id,
            if (reqIds.isNotEmpty) 'categoryIds': reqIds.join(','),
          },
        );

        final raw = response.data;
        final List<dynamic> list = raw is List
            ? raw
            : (raw is Map && raw['data'] is List
                  ? raw['data'] as List<dynamic>
                  : (raw is Map && raw['workers'] is List
                        ? raw['workers'] as List<dynamic>
                        : const []));

        final workers = list
            .whereType()
            .map((item) => AssignableWorkerModel.fromJson(JsonMap.from(item)))
            .toList();

        return _verifyWorkersMatchJob(workers, job, reqIds);
      } catch (e) {
        throw ApiException.fromDioException(e);
      }
    });

/// Enforces self-assignment exclusion (`w.id != job.customerId`) and verifies
/// required job category/subcategory coverage client-side.
AssignableWorkerList _verifyWorkersMatchJob(
  AssignableWorkerList workers,
  JobModel job,
  Set<String> requiredIds,
) {
  final customerId = job.customerId?.trim();
  final Set<String> requiredNames = <String>{};
  if (job.categoryName != null && job.categoryName!.trim().isNotEmpty) {
    requiredNames.add(job.categoryName!.trim().toLowerCase());
  }
  if (job.subcategoryName != null && job.subcategoryName!.trim().isNotEmpty) {
    for (final part in job.subcategoryName!.split(',')) {
      final clean = part.trim().toLowerCase();
      if (clean.isNotEmpty) requiredNames.add(clean);
    }
  }

  return workers.where((w) {
    // Hard dual-role guard: never allow assigning the job's own customer
    if (customerId != null && customerId.isNotEmpty && w.id == customerId) {
      return false;
    }

    if (requiredIds.isNotEmpty && w.categoryIds.isNotEmpty) {
      final workerIdSet = w.categoryIds.map((id) => id.trim()).toSet();
      return requiredIds.every(workerIdSet.contains);
    }

    if (requiredNames.isNotEmpty && w.categoryNames.isNotEmpty) {
      final workerNameSet = w.categoryNames
          .map((n) => n.trim().toLowerCase())
          .toSet();
      return requiredNames.every(workerNameSet.contains);
    }

    return true;
  }).toList();
}

// ==========================================
// 4. FETCH JOB AUDIT LOGS
// ==========================================
final jobAuditLogsProvider = FutureProvider.autoDispose
    .family<AuditLogList, String>((ref, jobId) async {
      final cleanId = jobId.trim();
      if (!_watchActiveAdminDetailSession(ref) || cleanId.isEmpty) {
        return Completer<AuditLogList>().future;
      }

      try {
        final api = ref.watch(apiClientProvider);
        final response = await api.dio.get('/jobs/admin/$cleanId/audit-logs');

        final raw = response.data;
        final List<dynamic> data = raw is List
            ? raw
            : (raw is Map && raw['data'] is List
                  ? raw['data'] as List<dynamic>
                  : const []);

        return data
            .whereType()
            .map((json) => AuditLogModel.fromJson(JsonMap.from(json)))
            .toList();
      } catch (e) {
        throw ApiException.fromDioException(e);
      }
    });
