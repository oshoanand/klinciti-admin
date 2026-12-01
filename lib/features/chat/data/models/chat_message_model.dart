class ChatMessageModel {
  final String id;
  final String chatSessionId;
  final String senderId;
  final String? text;
  final String? imageUrl;
  final bool isRead;
  final String createdAt;
  final bool isSending;
  final bool isFailed;

  const ChatMessageModel({
    required this.id,
    required this.chatSessionId,
    required this.senderId,
    this.text,
    this.imageUrl,
    required this.isRead,
    required this.createdAt,
    this.isSending = false,
    this.isFailed = false,
  });

  static bool _parseBool(dynamic value) {
    if (value is bool) return value;
    if (value is int) return value == 1;
    if (value is String) {
      final lower = value.trim().toLowerCase();
      return lower == 'true' || lower == '1';
    }
    return false;
  }

  static String? _cleanString(dynamic value) {
    if (value == null) return null;
    final str = value.toString();
    return str.trim().isEmpty ? null : str;
  }

  factory ChatMessageModel.fromJson(Map<String, dynamic> json) {
    return ChatMessageModel(
      id: (json['id'] ?? '').toString().trim(),
      chatSessionId: (json['chat_session_id'] ?? json['chatSessionId'] ?? '')
          .toString()
          .trim(),
      senderId: (json['sender_id'] ?? json['senderId'] ?? '').toString().trim(),
      text: _cleanString(json['text']),
      imageUrl: _cleanString(json['image_url'] ?? json['imageUrl']),
      isRead: _parseBool(json['is_read'] ?? json['isRead']),
      createdAt:
          _cleanString(json['created_at'] ?? json['createdAt']) ??
          DateTime.now().toUtc().toIso8601String(),
      isSending: false,
      isFailed: false,
    );
  }

  ChatMessageModel copyWith({
    String? id,
    String? chatSessionId,
    String? senderId,
    String? text,
    String? imageUrl,
    bool? isRead,
    String? createdAt,
    bool? isSending,
    bool? isFailed,
  }) {
    return ChatMessageModel(
      id: id ?? this.id,
      chatSessionId: chatSessionId ?? this.chatSessionId,
      senderId: senderId ?? this.senderId,
      text: text ?? this.text,
      imageUrl: imageUrl ?? this.imageUrl,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt ?? this.createdAt,
      isSending: isSending ?? this.isSending,
      isFailed: isFailed ?? this.isFailed,
    );
  }
}
