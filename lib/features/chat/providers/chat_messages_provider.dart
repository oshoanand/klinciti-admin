import 'dart:developer';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/socket/socket_service.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/chat_repository.dart';
import '../data/models/chat_message_model.dart';
import 'chat_sessions_provider.dart';

final chatMessagesProvider = AsyncNotifierProvider.family
    .autoDispose<ChatMessagesNotifier, List<ChatMessageModel>, String>(() {
      return ChatMessagesNotifier();
    });

class ChatMessagesNotifier
    extends AutoDisposeFamilyAsyncNotifier<List<ChatMessageModel>, String> {
  SocketService? _socket;
  String? _activeUserId;
  bool _hasMore = true;
  bool _isLoadingMore = false;
  int _generation = 0;
  final int _limit = 50;
  late String _resolvedSessionId;

  @override
  Future<List<ChatMessageModel>> build(String arg) async {
    final gen = ++_generation;
    _resolvedSessionId = arg;
    _hasMore = true;
    _isLoadingMore = false;

    final isAuthenticated = ref.watch(isAuthenticatedProvider);
    final userId = ref.watch(
      currentUserProvider.select((u) => u?['id']?.toString().trim()),
    );
    ref.watch(authSessionEpochProvider);

    if (!isAuthenticated || userId == null || userId.isEmpty) {
      _activeUserId = null;
      _socket = null;
      _hasMore = false;
      return const [];
    }

    _activeUserId = userId;
    final socket = ref.watch(socketServiceProvider);
    _socket = socket;

    socket.listen('receive_message', _onReceiveMessage);
    socket.listen('message_confirmed', _onMessageConfirmed);
    socket.listen('messages_read_by_recipient', _onMessagesReadByRecipient);
    socket.listen('read_status_synced', _onReadStatusSynced);

    ref.onDispose(() {
      _generation++;
      socket.stopListening('receive_message', _onReceiveMessage);
      socket.stopListening('message_confirmed', _onMessageConfirmed);
      socket.stopListening(
        'messages_read_by_recipient',
        _onMessagesReadByRecipient,
      );
      socket.stopListening('read_status_synced', _onReadStatusSynced);
    });

    final messages = await _fetchMessages(offset: 0);
    if (gen != _generation) return const [];
    return messages;
  }

  Future<List<ChatMessageModel>> _fetchMessages({required int offset}) async {
    final messages = await ref
        .read(chatRepositoryProvider)
        .fetchMessages(_resolvedSessionId, limit: _limit, offset: offset);

    if (messages.length < _limit) {
      _hasMore = false;
    }
    return messages;
  }

  void _upsertIncomingMessage(ChatMessageModel msg) {
    if (!state.hasValue) return;

    final currentMessages = state.value!;
    if (currentMessages.any((m) => m.id == msg.id)) return;

    // Replace optimistic `temp_` message if socket beat the HTTP response
    final tempIndex = currentMessages.indexWhere(
      (m) =>
          (m.isSending || m.id.startsWith('temp_')) &&
          m.senderId == msg.senderId &&
          (m.text ?? '').trim() == (msg.text ?? '').trim() &&
          (m.imageUrl ?? '') == (msg.imageUrl ?? ''),
    );

    if (tempIndex != -1) {
      final updated = List<ChatMessageModel>.from(currentMessages);
      updated[tempIndex] = msg;
      state = AsyncValue.data(updated);
    } else {
      state = AsyncValue.data([msg, ...currentMessages]);
    }
  }

  Future<void> loadMore() async {
    if (!_hasMore ||
        _isLoadingMore ||
        !state.hasValue ||
        _activeUserId == null ||
        _resolvedSessionId.startsWith('new_')) {
      return;
    }

    final gen = _generation;
    _isLoadingMore = true;

    try {
      final confirmedCount = state.value!
          .where((m) => !m.id.startsWith('temp_'))
          .length;
      final olderMessages = await _fetchMessages(offset: confirmedCount);
      if (gen != _generation || !state.hasValue) return;

      if (olderMessages.isNotEmpty) {
        final existingIds = state.value!.map((m) => m.id).toSet();
        final uniqueOlder = olderMessages
            .where((m) => !existingIds.contains(m.id))
            .toList();
        state = AsyncValue.data([...state.value!, ...uniqueOlder]);
      }
    } catch (e) {
      log('Admin loadMore messages error: $e');
    } finally {
      if (gen == _generation) {
        _isLoadingMore = false;
      }
    }
  }

  Future<String?> sendMessage({
    required String text,
    required String receiverId,
    String? imageUrl,
  }) async {
    final trimmed = text.trim();
    final hasImage = imageUrl != null && imageUrl.isNotEmpty;
    if ((trimmed.isEmpty && !hasImage) || _activeUserId == null) return null;

    final gen = _generation;
    final currentUserId = _activeUserId!;
    final tempId = 'temp_${DateTime.now().microsecondsSinceEpoch}';

    final optimisticMsg = ChatMessageModel(
      id: tempId,
      chatSessionId: _resolvedSessionId,
      senderId: currentUserId,
      text: trimmed.isEmpty ? null : trimmed,
      imageUrl: imageUrl,
      isRead: false,
      createdAt: DateTime.now().toUtc().toIso8601String(),
      isSending: true,
      isFailed: false,
    );

    if (state.hasValue) {
      state = AsyncValue.data([optimisticMsg, ...state.value!]);
    }

    try {
      final result = await ref
          .read(chatRepositoryProvider)
          .sendMessage(
            sessionId: _resolvedSessionId,
            partnerId: receiverId,
            text: trimmed,
            imageUrl: imageUrl,
          );

      final previousSessionId = _resolvedSessionId;
      final realSessionId = result.sessionId;
      final confirmedMsg = result.message;

      if (previousSessionId.startsWith('new_') &&
          !realSessionId.startsWith('new_')) {
        _resolvedSessionId = realSessionId;
        ref
            .read(chatSessionsProvider.notifier)
            .upgradePlaceholderSession(
              partnerId: receiverId,
              realSessionId: realSessionId,
              lastMessage: trimmed.isNotEmpty ? trimmed : '📷 Фото',
            );
      }

      if (gen != _generation) return realSessionId;

      if (state.hasValue) {
        final current = state.value!;
        final alreadyBySocket = current.any((m) => m.id == confirmedMsg.id);
        if (alreadyBySocket) {
          state = AsyncValue.data(
            current.where((m) => m.id != tempId).toList(),
          );
        } else {
          state = AsyncValue.data(
            current.map((m) => m.id == tempId ? confirmedMsg : m).toList(),
          );
        }
      }

      return realSessionId;
    } catch (e) {
      log('❌ Admin sendMessage error: $e');
      if (gen == _generation && state.hasValue) {
        state = AsyncValue.data(
          state.value!.where((m) => m.id != tempId).toList(),
        );
      }
      rethrow;
    }
  }

  Future<void> markAsRead(String senderId) async {
    if (_resolvedSessionId.startsWith('new_') ||
        senderId.isEmpty ||
        _activeUserId == null) {
      return;
    }

    final gen = _generation;

    // Immediately clear inbox badge & optimistic local read state
    ref
        .read(chatSessionsProvider.notifier)
        .clearUnreadLocally(_resolvedSessionId, senderId);

    if (state.hasValue) {
      final hasUnread = state.value!.any(
        (msg) => msg.senderId == senderId && !msg.isRead,
      );
      if (hasUnread) {
        state = AsyncValue.data(
          state.value!
              .map(
                (msg) => msg.senderId == senderId && !msg.isRead
                    ? msg.copyWith(isRead: true)
                    : msg,
              )
              .toList(),
        );
      }
    }

    try {
      _socket?.emit('mark_messages_read', {
        'chatSessionId': _resolvedSessionId,
        'senderId': senderId,
      });

      await ref
          .read(chatRepositoryProvider)
          .markSessionAsRead(_resolvedSessionId);
      if (gen != _generation) return;
    } catch (_) {}
  }

  void _onReceiveMessage(dynamic payload) {
    if (!state.hasValue || _activeUserId == null || payload is! Map) return;
    try {
      final msg = ChatMessageModel.fromJson(Map<String, dynamic>.from(payload));
      if (msg.chatSessionId != _resolvedSessionId) return;
      _upsertIncomingMessage(msg);
    } catch (_) {}
  }

  void _onMessageConfirmed(dynamic payload) {
    if (!state.hasValue || _activeUserId == null || payload is! Map) return;
    try {
      final data = Map<String, dynamic>.from(payload);
      final rawMsg = data['message'] ?? data;
      if (rawMsg is! Map) return;
      final msg = ChatMessageModel.fromJson(Map<String, dynamic>.from(rawMsg));
      if (msg.chatSessionId != _resolvedSessionId) return;
      _upsertIncomingMessage(msg);
    } catch (_) {}
  }

  void _onMessagesReadByRecipient(dynamic payload) {
    if (!state.hasValue || _activeUserId == null || payload is! Map) return;
    try {
      final data = Map<String, dynamic>.from(payload);
      final eventSessionId =
          data['chatSessionId']?.toString() ??
          data['chat_session_id']?.toString();
      if (eventSessionId != null && eventSessionId != _resolvedSessionId) {
        return;
      }

      state = AsyncValue.data(
        state.value!
            .map(
              (m) => m.senderId == _activeUserId && !m.isRead
                  ? m.copyWith(isRead: true)
                  : m,
            )
            .toList(),
      );
    } catch (_) {}
  }

  void _onReadStatusSynced(dynamic payload) {
    if (!state.hasValue || _activeUserId == null || payload is! Map) return;
    try {
      final data = Map<String, dynamic>.from(payload);
      final eventSessionId =
          data['chatSessionId']?.toString() ??
          data['chat_session_id']?.toString();
      if (eventSessionId != null && eventSessionId != _resolvedSessionId) {
        return;
      }
      final partnerId = data['partnerId']?.toString();
      state = AsyncValue.data(
        state.value!
            .map(
              (m) => (partnerId == null || m.senderId == partnerId) && !m.isRead
                  ? m.copyWith(isRead: true)
                  : m,
            )
            .toList(),
      );
    } catch (_) {}
  }
}
