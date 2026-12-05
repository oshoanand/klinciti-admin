import 'dart:convert';

class AuditDetailLine {
  final String label;
  final String value;
  final String tone;

  const AuditDetailLine({
    required this.label,
    required this.value,
    this.tone = 'neutral',
  });

  factory AuditDetailLine.fromJson(Map<String, dynamic> json) {
    return AuditDetailLine(
      label: (json['label'] ?? '').toString().trim(),
      value: (json['value'] ?? '').toString().trim(),
      tone: (json['tone'] ?? 'neutral').toString().trim().toLowerCase(),
    );
  }
}

class AuditLogModel {
  final String id;
  final String eventType;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final String? displayTitle;
  final String? displayTone;
  final List<AuditDetailLine> displayDetails;

  const AuditLogModel({
    required this.id,
    required this.eventType,
    required this.payload,
    required this.createdAt,
    this.displayTitle,
    this.displayTone,
    this.displayDetails = const [],
  });

  bool get hasServerTitle =>
      displayTitle != null && displayTitle!.trim().isNotEmpty;

  static String? _cleanString(dynamic value) {
    final s = value?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  static DateTime _parseDate(dynamic raw) {
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) return parsed;
    }
    return DateTime.now();
  }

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

    final rawDetails = json['display_details'] ?? json['displayDetails'];
    final parsedDetails = rawDetails is List
        ? rawDetails
              .whereType()
              .map(
                (e) => AuditDetailLine.fromJson(Map<String, dynamic>.from(e)),
              )
              .where((line) => line.value.isNotEmpty)
              .toList()
        : const <AuditDetailLine>[];

    return AuditLogModel(
      id: (json['id'] ?? '').toString().trim(),
      eventType: (json['event_type'] ?? json['eventType'] ?? 'UNKNOWN')
          .toString()
          .trim(),
      payload: parsedPayload,
      createdAt: _parseDate(json['created_at'] ?? json['createdAt']),
      displayTitle: _cleanString(json['display_title'] ?? json['displayTitle']),
      displayTone: _cleanString(json['display_tone'] ?? json['displayTone'])
          ?.toLowerCase(),
      displayDetails: parsedDetails,
    );
  }
}
