import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../models/user_device_info.dart';

final userDeviceReportProvider = FutureProvider.autoDispose
    .family<UserDeviceReport, String>((ref, userId) async {
      final api = ref.watch(apiClientProvider);
      final response = await api.dio.get(
        '/admin/users/$userId/devices',
        queryParameters: const {'limit': 30},
      );

      if (response.data is! Map) {
        throw Exception('Некорректный ответ сервера');
      }

      return UserDeviceReport.fromJson(
        Map<String, dynamic>.from(response.data as Map),
      );
    });
