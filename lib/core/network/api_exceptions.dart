import 'dart:convert';

import 'package:dio/dio.dart';

class ApiException implements Exception {
  static const String appContextMismatchCode = 'APP_CONTEXT_MISMATCH';
  static const String roleNotEnabledCode = 'ROLE_NOT_ENABLED';
  static const String accountDeletedCode = 'ACCOUNT_DELETED';

  final String message;
  final int? statusCode;
  final String? code;
  final int? retryAfter;
  final bool isNetworkError;
  final bool isCancelled;

  const ApiException(
    this.message, {
    this.statusCode,
    this.code,
    this.retryAfter,
    this.isNetworkError = false,
    this.isCancelled = false,
  });

  bool get isUnauthorized => statusCode == 401;

  bool get isRateLimited => statusCode == 429;

  bool get isAppContextMismatch =>
      statusCode == 403 && code == appContextMismatchCode;

  bool get isRoleNotEnabled => statusCode == 403 && code == roleNotEnabledCode;

  bool get isAccountDeleted => statusCode == 403 && code == accountDeletedCode;

  factory ApiException.fromDioException(dynamic error) {
    if (error is ApiException) return error;

    if (error is DioException) {
      final statusCode = error.response?.statusCode;
      final data = _tryParseMap(error.response?.data);

      final rawCode = data?['code'];
      final code = rawCode is String && rawCode.trim().isNotEmpty
          ? rawCode.trim()
          : null;

      final retryAfter =
          _parseInt(data?['retryAfter']) ??
          _parseInt(error.response?.headers.value('retry-after'));

      final serverMessage = data != null ? _extractServerMessage(data) : null;
      if (serverMessage != null) {
        return ApiException(
          serverMessage,
          statusCode: statusCode,
          code: code,
          retryAfter: retryAfter,
        );
      }

      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.connectionError:
          return ApiException(
            'Нет подключения к серверу. Проверьте интернет.',
            statusCode: statusCode,
            code: code,
            isNetworkError: true,
          );
        case DioExceptionType.cancel:
          return ApiException(
            'Запрос был отменен.',
            statusCode: statusCode,
            code: code,
            isCancelled: true,
          );
        case DioExceptionType.badCertificate:
          return ApiException(
            'Ошибка защищенного соединения с сервером.',
            statusCode: statusCode,
            code: code,
            isNetworkError: true,
          );
        default:
          return ApiException(
            _fallbackMessageForStatus(statusCode),
            statusCode: statusCode,
            code: code,
            retryAfter: retryAfter,
          );
      }
    }

    return const ApiException(
      'Упс! Что-то пошло не так. Повторите попытку позже.',
    );
  }

  static Map<String, dynamic>? _tryParseMap(dynamic rawData) {
    if (rawData is Map) {
      return Map<String, dynamic>.from(rawData);
    }
    if (rawData is String) {
      final trimmed = rawData.trim();
      if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Map) {
            return Map<String, dynamic>.from(decoded);
          }
        } catch (_) {}
      }
    }
    return null;
  }

  static int? _parseInt(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  /// Handles both custom Fastify `{ error: "Русский текст" }` responses and
  /// built-in Fastify `{ statusCode, error: "Bad Request", message: "..." }` payloads.
  static String? _extractServerMessage(Map<String, dynamic> data) {
    final errStr = data['error'] is String
        ? (data['error'] as String).trim()
        : null;
    final msgStr = data['message'] is String
        ? (data['message'] as String).trim()
        : null;

    const genericHttpErrors = {
      'bad request',
      'unauthorized',
      'forbidden',
      'not found',
      'conflict',
      'payload too large',
      'unprocessable entity',
      'too many requests',
      'internal server error',
      'bad gateway',
      'service unavailable',
      'gateway timeout',
    };

    if (errStr != null &&
        errStr.isNotEmpty &&
        !genericHttpErrors.contains(errStr.toLowerCase())) {
      return errStr;
    }
    if (msgStr != null && msgStr.isNotEmpty) {
      return msgStr;
    }
    if (errStr != null && errStr.isNotEmpty) {
      return errStr;
    }
    return null;
  }

  static String _fallbackMessageForStatus(int? statusCode) {
    return switch (statusCode) {
      401 => 'Сессия истекла. Войдите снова.',
      403 => 'Недостаточно прав для выполнения действия.',
      404 => 'Запрашиваемый ресурс не найден.',
      429 => 'Слишком много запросов. Подождите немного и повторите.',
      502 ||
      503 ||
      504 => 'Сервер временно недоступен. Повторите попытку позже.',
      final s? when s >= 500 => 'Ошибка на сервере. Повторите попытку позже.',
      _ => 'Упс! Что-то пошло не так. Повторите попытку позже.',
    };
  }

  @override
  String toString() => message;
}
