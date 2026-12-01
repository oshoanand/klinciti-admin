int _parseInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

String? _cleanString(dynamic value) {
  if (value == null) return null;
  final trimmed = value.toString().trim();
  if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') return null;
  return trimmed;
}

class ChatSessionModel {
  final String id;
  final String partnerId;
  final String status;
  final String updatedAt;
  final int unreadCount;
  final String? lastMessage;

  // Real-time UI fields
  final String? partnerName;
  final String? partnerAvatar;
  final bool isOnline;
  final String? lastSeen;
  final bool isTyping;

  const ChatSessionModel({
    required this.id,
    required this.partnerId,
    required this.status,
    required this.updatedAt,
    required this.unreadCount,
    this.lastMessage,
    this.partnerName,
    this.partnerAvatar,
    this.isOnline = false,
    this.lastSeen,
    this.isTyping = false,
  });

  factory ChatSessionModel.fromJson(Map<String, dynamic> json) {
    return ChatSessionModel(
      id: (json['id'] ?? '').toString().trim(),
      partnerId: (json['partnerId'] ?? json['partner_id'] ?? '')
          .toString()
          .trim(),
      status: (_cleanString(json['status']) ?? 'OPEN').toUpperCase(),
      updatedAt:
          _cleanString(json['updatedAt'] ?? json['updated_at']) ??
          DateTime.now().toUtc().toIso8601String(),
      unreadCount: _parseInt(json['unreadCount'] ?? json['unread_count']),
      lastMessage: _cleanString(json['lastMessage'] ?? json['last_message']),
      partnerName: _cleanString(json['partnerName'] ?? json['partner_name']),
      partnerAvatar: _cleanString(
        json['partnerAvatar'] ??
            json['partner_avatar'] ??
            json['partnerImage'] ??
            json['partner_image'],
      ),
      isOnline: json['isOnline'] == true || json['is_online'] == true,
      lastSeen: _cleanString(json['lastSeen'] ?? json['last_seen']),
      isTyping: false,
    );
  }

  ChatSessionModel copyWith({
    String? id,
    String? partnerId,
    String? status,
    String? updatedAt,
    int? unreadCount,
    String? lastMessage,
    String? partnerName,
    String? partnerAvatar,
    bool? isOnline,
    String? lastSeen,
    bool clearLastSeen = false,
    bool? isTyping,
  }) {
    return ChatSessionModel(
      id: id ?? this.id,
      partnerId: partnerId ?? this.partnerId,
      status: status ?? this.status,
      updatedAt: updatedAt ?? this.updatedAt,
      unreadCount: unreadCount ?? this.unreadCount,
      lastMessage: lastMessage ?? this.lastMessage,
      partnerName: partnerName ?? this.partnerName,
      partnerAvatar: partnerAvatar ?? this.partnerAvatar,
      isOnline: isOnline ?? this.isOnline,
      lastSeen: clearLastSeen ? null : (lastSeen ?? this.lastSeen),
      isTyping: isTyping ?? this.isTyping,
    );
  }
}
