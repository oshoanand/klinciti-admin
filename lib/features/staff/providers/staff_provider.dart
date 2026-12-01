import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/staff_model.dart';

typedef JsonMap = Map<String, dynamic>;
typedef StaffModelList = List<StaffModel>;

enum _StaffSessionStatus { unauthenticated, forbidden, authorized }

_StaffSessionStatus _watchStaffAdminSession(Ref ref) {
  final isAuthenticated = ref.watch(isAuthenticatedProvider);
  final userId = ref.watch(
    currentUserProvider.select((u) => u?['id']?.toString().trim()),
  );
  final isSuperAdmin = ref.watch(isSuperAdminProvider);
  ref.watch(authSessionEpochProvider);

  if (!isAuthenticated || userId == null || userId.isEmpty) {
    return _StaffSessionStatus.unauthenticated;
  }
  if (!isSuperAdmin) {
    return _StaffSessionStatus.forbidden;
  }
  return _StaffSessionStatus.authorized;
}

// Family string represents the role filter ('ALL', 'ADMINISTRATOR', 'SUPPORT')
final staffListProvider = AsyncNotifierProvider.autoDispose
    .family<StaffListNotifier, StaffModelList, String>(StaffListNotifier.new);

class StaffListNotifier
    extends AutoDisposeFamilyAsyncNotifier<StaffModelList, String> {
  @override
  Future<StaffModelList> build(String arg) async {
    final access = _watchStaffAdminSession(ref);
    if (access == _StaffSessionStatus.unauthenticated) {
      return Completer<StaffModelList>().future;
    }
    if (access == _StaffSessionStatus.forbidden) {
      throw ApiException(
        'Доступ к списку сотрудников разрешен только администраторам',
        statusCode: 403,
      );
    }

    try {
      final api = ref.watch(apiClientProvider);
      final response = await api.dio.get('/users/staff');

      final raw = response.data;
      final List<dynamic> data = (raw is Map && raw['data'] is List)
          ? raw['data'] as List<dynamic>
          : (raw is List ? raw : const []);

      final StaffModelList staffList = data
          .whereType()
          .map((json) => StaffModel.fromJson(JsonMap.from(json)))
          .toList();

      final filter = arg.trim().toUpperCase();
      if (filter.isNotEmpty && filter != 'ALL') {
        return staffList
            .where((staff) => staff.role.trim().toUpperCase() == filter)
            .toList();
      }

      return staffList;
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}

final staffDetailProvider = FutureProvider.autoDispose
    .family<StaffModel, String>((ref, staffId) async {
      final cleanId = staffId.trim();
      final access = _watchStaffAdminSession(ref);

      if (access == _StaffSessionStatus.unauthenticated || cleanId.isEmpty) {
        return Completer<StaffModel>().future;
      }
      if (access == _StaffSessionStatus.forbidden) {
        throw ApiException(
          'Доступ к данным сотрудника разрешен только администраторам',
          statusCode: 403,
        );
      }

      try {
        final api = ref.watch(apiClientProvider);
        final response = await api.dio.get('/users/staff/$cleanId');

        final raw = response.data;
        if (raw is! Map) {
          throw ApiException('Некорректный ответ сервера при загрузке профиля');
        }
        final JsonMap staffMap = (raw['data'] is Map)
            ? JsonMap.from(raw['data'] as Map)
            : JsonMap.from(raw);

        return StaffModel.fromJson(staffMap);
      } catch (e) {
        throw ApiException.fromDioException(e);
      }
    });
