import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_client.dart';

final networkMonitorProvider = NotifierProvider<NetworkMonitor, bool>(
  NetworkMonitor.new,
);

/// Network connection monitor state (true = Online, false = Offline)
class NetworkMonitor extends Notifier<bool> {
  late final Dio _pingDio;
  late final AppLifecycleListener _lifecycleListener;
  final CancelToken _cancelToken = CancelToken();

  Timer? _timer;
  bool _isChecking = false;
  bool _isDisposed = false;

  @override
  bool build() {
    _pingDio = Dio(
      BaseOptions(
        baseUrl: ApiClient.baseUrl,
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      ),
    );

    _lifecycleListener = AppLifecycleListener(
      onResume: _startMonitoring,
      onPause: _stopMonitoring,
      onHide: _stopMonitoring,
    );

    ref.onDispose(() {
      _isDisposed = true;
      _stopMonitoring();
      _lifecycleListener.dispose();
      if (!_cancelToken.isCancelled) {
        _cancelToken.cancel('NetworkMonitor disposed');
      }
      _pingDio.close(force: true);
    });

    Future.microtask(_startMonitoring);
    return true;
  }

  void _startMonitoring() {
    if (_isDisposed) return;
    _stopMonitoring();
    unawaited(_checkConnection());
    _timer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_checkConnection()),
    );
  }

  void _stopMonitoring() {
    _timer?.cancel();
    _timer = null;
  }

  /// Explicitly trigger a network status check on-demand
  Future<void> checkNow() => _checkConnection();

  void _setOnline(bool online) {
    if (_isDisposed || state == online) return;
    state = online;
  }

  Future<void> _checkConnection() async {
    if (_isChecking || _isDisposed) return;
    _isChecking = true;

    try {
      // HEAD /health without JWT or auth interceptors
      final response = await _pingDio.head<void>(
        '/health',
        cancelToken: _cancelToken,
        options: Options(validateStatus: (status) => status != null),
      );
      final code = response.statusCode ?? 503;
      // Treat 5xx gateway/upstream errors (e.g. Nginx 502/503/504) as offline
      _setOnline(code < 500);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) return;
      _setOnline(false);
    } catch (_) {
      _setOnline(false);
    } finally {
      _isChecking = false;
    }
  }
}
