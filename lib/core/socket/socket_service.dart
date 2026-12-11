import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../network/api_client.dart';

typedef SocketEventCallback = void Function(dynamic data);

final socketServiceProvider = Provider<SocketService>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  final service = SocketService(apiClient);
  ref.onDispose(service.dispose);
  return service;
});

class SocketService {
  static const String _envSocketUrl = String.fromEnvironment('SOCKET_URL');
  static const Set<String> _ephemeralEvents = {'typing', 'stop_typing'};

  static final RegExp _authErrorPattern = RegExp(
    r'\b(401|403|unauthorized|forbidden|jwt|app_context_mismatch|account_deleted|invalid token|token expired)\b',
    caseSensitive: false,
  );

  final ApiClient _apiClient;
  io.Socket? _socket;

  SocketService(this._apiClient);

  // Persistent listener registry so long-lived services (e.g. NotificationService)
  // automatically reattach after disconnect/reconnect or account switches.
  final Map<String, Set<SocketEventCallback>> _listeners = {};

  final StreamController<bool> _connectionController =
      StreamController<bool>.broadcast();
  final StreamController<void> _authRejectedController =
      StreamController<void>.broadcast();

  String? _currentUserId;
  String? _activeToken;
  String _activeRole = 'ADMINISTRATOR';
  bool _isConnecting = false;
  bool _isDisposed = false;
  bool? _lastEmittedConnected;
  int _connectionEpoch = 0;

  bool get isConnected => _socket?.connected ?? false;
  String? get currentUserId => _currentUserId;
  Stream<bool> get connectionStream => _connectionController.stream;
  Stream<void> get onAuthRejectedStream => _authRejectedController.stream;

  void _debugLog(String message) {
    if (kDebugMode) {
      log(message, name: 'SocketService[$kAppContext]');
    }
  }

  Map<String, dynamic> _buildAuthPayload(
    String token,
    String userId,
    String role,
  ) {
    return {
      'token': token,
      'userId': userId,
      'role': role,
      'appContext': kAppContext,
    };
  }

  String? _resolveSocketUrl() {
    final raw = _envSocketUrl.trim().isNotEmpty
        ? _envSocketUrl.trim()
        : ApiClient.baseUrl;

    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) {
      _debugLog('❌ Invalid socket URL: $raw');
      return null;
    }

    final scheme = uri.scheme.toLowerCase();
    if (kReleaseMode && scheme != 'https' && scheme != 'wss') {
      throw StateError(
        'Production builds require an HTTPS/WSS SOCKET_URL (got: $raw)',
      );
    }

    return '${uri.scheme}://${uri.authority}';
  }

  bool _isAuthRejection(dynamic err) {
    if (err is Map) {
      final code = err['code']?.toString() ?? '';
      final message = err['message']?.toString() ?? '';
      return _authErrorPattern.hasMatch('$code $message');
    }
    return _authErrorPattern.hasMatch(err?.toString() ?? '');
  }

  Future<void> connect(
    String userId, {
    String role = 'ADMINISTRATOR',
    String? tokenOverride,
  }) async {
    final trimmedUserId = userId.trim();
    final normalizedRole = role.trim().isEmpty
        ? 'ADMINISTRATOR'
        : role.trim().toUpperCase();
    if (_isDisposed || trimmedUserId.isEmpty) return;

    // Capture epoch before async token lookup to prevent post-logout zombie connects
    final int startEpoch = _connectionEpoch;
    final token = (tokenOverride ?? await _apiClient.getToken())?.trim();

    if (_isDisposed || startEpoch != _connectionEpoch) return;

    if (token == null || token.isEmpty) {
      _debugLog('⚠️ Skipping socket connect: missing JWT token');
      disconnect();
      return;
    }

    // Already connected (or handshaking) for this exact user, role, and JWT
    if (_currentUserId == trimmedUserId &&
        _activeToken == token &&
        _activeRole == normalizedRole &&
        (_socket?.connected == true || _isConnecting)) {
      return;
    }

    final int epoch = ++_connectionEpoch;
    _isConnecting = true;

    try {
      if (_socket != null) {
        _teardownSocket();
      }

      _currentUserId = trimmedUserId;
      _activeToken = token;
      _activeRole = normalizedRole;

      final socketUrl = _resolveSocketUrl();
      if (socketUrl == null || _isDisposed || epoch != _connectionEpoch) {
        if (epoch == _connectionEpoch) {
          _isConnecting = false;
          _currentUserId = null;
          _activeToken = null;
          _emitConnectionState(false);
        }
        return;
      }

      final options = io.OptionBuilder()
          .setPath('/socket.io')
          .setTransports(['websocket'])
          .setTimeout(15000)
          .enableReconnection()
          .setReconnectionAttempts(99999)
          .setReconnectionDelay(1000)
          .setReconnectionDelayMax(30000)
          .setExtraHeaders({'X-App-Context': kAppContext})
          .setAuth(_buildAuthPayload(token, trimmedUserId, normalizedRole))
          .disableAutoConnect()
          .build();

      options['forceNew'] = true;
      options['randomizationFactor'] = 0.5;

      final socket = io.io(socketUrl, options);
      _socket = socket;

      _listeners.forEach((event, callbacks) {
        for (final callback in callbacks) {
          socket.on(event, callback);
        }
      });

      socket.onConnect((_) {
        if (epoch != _connectionEpoch) return;
        _isConnecting = false;
        _debugLog(
          '✅ Socket Connected to $socketUrl (ID: ${socket.id}, role: $_activeRole)',
        );
        _emitConnectionState(true);
      });

      socket.onDisconnect((_) {
        if (epoch != _connectionEpoch) return;
        _debugLog('⚠️ Socket Disconnected');
        _emitConnectionState(false);
      });

      socket.onReconnect((attempt) {
        if (epoch != _connectionEpoch) return;
        _isConnecting = false;
        _debugLog('🔄 Socket Reconnected after $attempt attempts');
        _emitConnectionState(true);
      });

      // Synchronous token refresh from ApiClient cache before reconnect handshake leaves client
      socket.onReconnectAttempt((_) {
        if (_isDisposed || epoch != _connectionEpoch || _socket == null) return;

        final freshToken = _apiClient.cachedToken?.trim() ?? _activeToken;
        if (freshToken == null ||
            freshToken.isEmpty ||
            _currentUserId == null) {
          disconnect();
          return;
        }

        _activeToken = freshToken;
        _socket!.auth = _buildAuthPayload(
          freshToken,
          _currentUserId!,
          _activeRole,
        );
      });

      socket.onConnectError((err) {
        if (epoch != _connectionEpoch) return;
        _debugLog('❌ Socket Connection Error: $err');
        _emitConnectionState(false);

        if (_isAuthRejection(err)) {
          _debugLog('🛑 Stopping socket reconnect after auth rejection');
          _isConnecting = false;
          disconnect();
          if (!_isDisposed && !_authRejectedController.isClosed) {
            _authRejectedController.add(null);
          }
        }
      });

      socket.onError((err) {
        if (epoch != _connectionEpoch) return;
        _debugLog('❌ Socket Error: $err');
      });

      socket.on('error', (data) {
        if (epoch != _connectionEpoch) return;
        _debugLog('⚠️ Backend Socket Error Event: $data');
      });

      socket.connect();
    } catch (_) {
      if (epoch == _connectionEpoch) {
        _isConnecting = false;
      }
      rethrow;
    }
  }

  /// Updates the JWT on the active socket without dropping registered listeners.
  void updateAuthToken(String token) {
    final trimmed = token.trim();
    if (trimmed.isEmpty) return;
    _activeToken = trimmed;
    if (_socket != null && _currentUserId != null) {
      _socket!.auth = _buildAuthPayload(trimmed, _currentUserId!, _activeRole);
    }
  }

  void listen(String event, SocketEventCallback callback) {
    final callbacks = _listeners.putIfAbsent(
      event,
      () => <SocketEventCallback>{},
    );
    final wasAdded = callbacks.add(callback);

    if (wasAdded && _socket != null) {
      _socket!.on(event, callback);
    }
  }

  void stopListening(String event, [SocketEventCallback? callback]) {
    if (callback != null) {
      _listeners[event]?.remove(callback);
      if (_listeners[event]?.isEmpty ?? false) {
        _listeners.remove(event);
      }
      _socket?.off(event, callback);
    } else {
      _listeners.remove(event);
      _socket?.off(event);
    }
  }

  void emit(String event, dynamic data) {
    if (_socket != null && _socket!.connected) {
      _socket!.emit(event, data);
    } else if (_socket != null && _currentUserId != null) {
      if (_ephemeralEvents.contains(event)) return;
      _debugLog('⏳ Queuing "$event" while socket reconnects');
      _socket!.emit(event, data);
    } else {
      _debugLog('⚠️ Tried to emit "$event" before socket was initialized.');
    }
  }

  void disconnect() {
    _connectionEpoch++;
    _isConnecting = false;
    _teardownSocket();
    _currentUserId = null;
    _activeToken = null;
    _emitConnectionState(false);
    _debugLog('🛑 Socket disconnected.');
  }

  void _teardownSocket() {
    if (_socket != null) {
      _socket!.clearListeners();
      _socket!.disconnect();
      _socket!.dispose();
      _socket = null;
    }
  }

  void _emitConnectionState(bool connected) {
    if (_isDisposed || _connectionController.isClosed) return;
    if (_lastEmittedConnected == connected) return;
    _lastEmittedConnected = connected;
    _connectionController.add(connected);
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _connectionEpoch++;
    _isConnecting = false;
    _teardownSocket();
    _listeners.clear();
    _currentUserId = null;
    _activeToken = null;
    _connectionController.close();
    _authRejectedController.close();
  }
}
