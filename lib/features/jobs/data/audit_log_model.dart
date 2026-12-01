import 'dart:convert';

class AuditLogModel {
  final String id;
  final String eventType;
  final Map<String, dynamic> payload;
  final DateTime createdAt;

  const AuditLogModel({
    required this.id,
    required this.eventType,
    required this.payload,
    required this.createdAt,
  });

  factory AuditLogModel.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> parsedPayload = const {};
    final rawPayload = json['payload'];
    if (rawPayload is Map) {
      parsedPayload = Map<String, dynamic>.from(rawPayload);
    } else if (rawPayload is String && rawPayload.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPayload);
        if (decoded is Map) {
          parsedPayload = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    final rawCreated = (json['created_at'] ?? json['createdAt'])?.toString();

    return AuditLogModel(
      id: (json['id'] ?? '').toString(),
      eventType: (json['event_type'] ?? json['eventType'] ?? 'UNKNOWN')
          .toString()
          .trim(),
      payload: parsedPayload,
      createdAt:
          (rawCreated != null ? DateTime.tryParse(rawCreated) : null) ??
          DateTime.now(),
    );
  }
}
