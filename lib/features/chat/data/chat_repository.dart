import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/uploader_service.dart';
import 'models/chat_message_model.dart';
import 'models/chat_session_model.dart';

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  return ChatRepository(
    ref.watch(apiClientProvider),
    ref.watch(uploaderServiceProvider),
  );
});

class ChatRepository {
  final ApiClient _api;
  final UploaderService _uploader;

  ChatRepository(this._api, this._uploader);

  List<dynamic> _extractList(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map && raw['data'] is List) return raw['data'] as List<dynamic>;
    return const [];
  }

  // ============================================================
  // 1. FETCH INBOX SESSIONS
  // GET /api/chats/sessions
  // ============================================================
  Future<List<ChatSessionModel>> fetchSessions() async {
    final response = await _api.dio.get('/chats/sessions');
    return _extractList(response.data)
        .whereType()
        .map(
          (json) => ChatSessionModel.fromJson(Map<String, dynamic>.from(json)),
        )
        .toList();
  }

  // ============================================================
  // 2. FETCH MESSAGES FOR A SESSION
  // GET /api/chats/sessions/:sessionId/messages
  // ============================================================
  Future<List<ChatMessageModel>> fetchMessages(
    String sessionId, {
    int limit = 50,
    int offset = 0,
  }) async {
    final cleanId = sessionId.trim();
    if (cleanId.isEmpty) return const [];

    final response = await _api.dio.get(
      '/chats/sessions/$cleanId/messages',
      queryParameters: {'limit': limit, 'offset': offset},
    );

    return _extractList(response.data)
        .whereType()
        .map(
          (json) => ChatMessageModel.fromJson(Map<String, dynamic>.from(json)),
        )
        .toList();
  }

  // ============================================================
  // 3. INITIATE OR RESUME A CHAT
  // POST /api/chats/sessions/initiate
  // ============================================================
  Future<ChatSessionModel> initiateChat(String partnerId) async {
    final response = await _api.dio.post(
      '/chats/sessions/initiate',
      data: {'partnerId': partnerId},
    );

    final raw = response.data is Map
        ? Map<String, dynamic>.from(response.data as Map)
        : <String, dynamic>{};
    final data = raw['data'] is Map
        ? Map<String, dynamic>.from(raw['data'] as Map)
        : raw;

    if (data['partnerId'] == null || data['partnerId'].toString().isEmpty) {
      data['partnerId'] = partnerId;
    }

    return ChatSessionModel.fromJson(data);
  }

  // ============================================================
  // 4. SEND MESSAGE
  // POST /api/chats/messages
  // ============================================================
  Future<({String sessionId, ChatMessageModel message})> sendMessage({
    required String sessionId,
    required String partnerId,
    String? text,
    String? imageUrl,
  }) async {
    final response = await _api.dio.post(
      '/chats/messages',
      data: {
        'sessionId': sessionId,
        'partnerId': partnerId,
        if (text != null && text.trim().isNotEmpty) 'text': text.trim(),
        if (imageUrl != null && imageUrl.isNotEmpty) 'imageUrl': imageUrl,
      },
    );

    final resMap = Map<String, dynamic>.from(response.data as Map);
    final resolvedSessionId =
        resMap['sessionId']?.toString().trim() ?? sessionId;
    final msgJson = Map<String, dynamic>.from(
      (resMap['message'] ?? resMap) as Map,
    );

    return (
      sessionId: resolvedSessionId,
      message: ChatMessageModel.fromJson(msgJson),
    );
  }

  // ============================================================
  // 5. MARK SESSION AS READ (HTTP COMPANION TO SOCKET)
  // POST /api/chats/sessions/:sessionId/read
  // ============================================================
  Future<void> markSessionAsRead(String sessionId) async {
    if (sessionId.isEmpty || sessionId.startsWith('new_')) return;
    await _api.dio.post('/chats/sessions/$sessionId/read');
  }

  // ============================================================
  // 6. ADMIN CONTACT DIRECTORY (START CHAT WITH ANYONE)
  // GET /api/chats/admin/contacts
  // ============================================================
  Future<List<Map<String, dynamic>>> searchAdminContacts({
    String search = '',
    String role = 'ALL',
    int limit = 30,
  }) async {
    final response = await _api.dio.get(
      '/chats/admin/contacts',
      queryParameters: {
        if (search.trim().isNotEmpty) 'search': search.trim(),
        'role': role,
        'limit': limit,
      },
    );
    final list = response.data as List? ?? const [];

    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  // ============================================================
  // 7. UPLOAD CHAT IMAGE
  // ============================================================
  Future<String> uploadChatImage(File file, {String? sessionId}) async {
    return _uploader.uploadFileDirectly(
      file: file,
      endpoint: '/chats/upload/presigned-url',
      payloadData: {
        if (sessionId != null && !sessionId.startsWith('new_'))
          'sessionId': sessionId,
      },
      imageContext: 'chats',
      isGetRequest: true,
    );
  }
}
