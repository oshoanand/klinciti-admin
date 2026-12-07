class UserDeviceEntry {
  final String key;
  final String platform;
  final String? model;
  final String? osVersion;
  final String? appVersion;
  final String? appContext;
  final String label;
  final String? lastIp;
  final DateTime? firstSeenAt;
  final DateTime? lastSeenAt;
  final int eventsCount;

  const UserDeviceEntry({
    required this.key,
    required this.platform,
    this.model,
    this.osVersion,
    this.appVersion,
    this.appContext,
    required this.label,
    this.lastIp,
    this.firstSeenAt,
    this.lastSeenAt,
    required this.eventsCount,
  });

  factory UserDeviceEntry.fromJson(Map<String, dynamic> json) {
    return UserDeviceEntry(
      key: (json['key'] ?? '').toString(),
      platform: (json['platform'] ?? 'unknown').toString().toLowerCase(),
      model: json['model']?.toString(),
      osVersion: json['osVersion']?.toString(),
      appVersion: json['appVersion']?.toString(),
      appContext: json['appContext']?.toString().toUpperCase(),
      label: (json['label'] ?? 'Неизвестное устройство').toString(),
      lastIp: json['lastIp']?.toString(),
      firstSeenAt: DateTime.tryParse((json['firstSeenAt'] ?? '').toString()),
      lastSeenAt: DateTime.tryParse((json['lastSeenAt'] ?? '').toString()),
      eventsCount: (json['eventsCount'] is num)
          ? (json['eventsCount'] as num).toInt()
          : 1,
    );
  }
}

class UserPushEndpoint {
  final String deviceType;
  final String appContext;
  final DateTime? updatedAt;

  const UserPushEndpoint({
    required this.deviceType,
    required this.appContext,
    this.updatedAt,
  });

  factory UserPushEndpoint.fromJson(Map<String, dynamic> json) {
    return UserPushEndpoint(
      deviceType: (json['deviceType'] ?? 'UNKNOWN').toString().toUpperCase(),
      appContext: (json['appContext'] ?? 'UNKNOWN').toString().toUpperCase(),
      updatedAt: DateTime.tryParse((json['updatedAt'] ?? '').toString()),
    );
  }
}

class UserAuditDetailLine {
  final String label;
  final String value;
  final String tone;

  const UserAuditDetailLine({
    required this.label,
    required this.value,
    this.tone = 'neutral',
  });

  factory UserAuditDetailLine.fromJson(Map<String, dynamic> json) {
    return UserAuditDetailLine(
      label: (json['label'] ?? '').toString(),
      value: (json['value'] ?? '').toString(),
      tone: (json['tone'] ?? 'neutral').toString(),
    );
  }
}

class UserAuditEvent {
  final String id;
  final String eventType;
  final String displayTitle;
  final String displayTone;
  final List<UserAuditDetailLine> displayDetails;
  final DateTime? createdAt;

  const UserAuditEvent({
    required this.id,
    required this.eventType,
    required this.displayTitle,
    required this.displayTone,
    required this.displayDetails,
    this.createdAt,
  });

  factory UserAuditEvent.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['display_details'] as List<dynamic>? ?? const [];
    return UserAuditEvent(
      id: (json['id'] ?? '').toString(),
      eventType: (json['event_type'] ?? '').toString(),
      displayTitle: (json['display_title'] ?? json['event_type'] ?? '')
          .toString(),
      displayTone: (json['display_tone'] ?? 'neutral').toString(),
      displayDetails: rawDetails
          .whereType()
          .map(
            (e) => UserAuditDetailLine.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
    );
  }
}

class UserDeviceReport {
  final String userId;
  final String userName;
  final List<String> roles;
  final int uniqueDevicesCount;
  final int uniqueIpsCount;
  final int activePushDevicesCount;
  final UserDeviceEntry? latestDevice;
  final UserDeviceEntry? registrationDevice;
  final List<UserDeviceEntry> devices;
  final List<UserPushEndpoint> pushEndpoints;
  final List<UserAuditEvent> recentEvents;

  const UserDeviceReport({
    required this.userId,
    required this.userName,
    required this.roles,
    required this.uniqueDevicesCount,
    required this.uniqueIpsCount,
    required this.activePushDevicesCount,
    this.latestDevice,
    this.registrationDevice,
    required this.devices,
    required this.pushEndpoints,
    required this.recentEvents,
  });

  factory UserDeviceReport.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'] is Map
        ? Map<String, dynamic>.from(json['user'] as Map)
        : const <String, dynamic>{};
    final summary = json['summary'] is Map
        ? Map<String, dynamic>.from(json['summary'] as Map)
        : const <String, dynamic>{};

    final rawRoles = userMap['roles'] as List<dynamic>? ?? const [];
    final rawDevices = json['devices'] as List<dynamic>? ?? const [];
    final rawPush = json['pushEndpoints'] as List<dynamic>? ?? const [];
    final rawEvents = json['recentEvents'] as List<dynamic>? ?? const [];

    return UserDeviceReport(
      userId: (userMap['id'] ?? '').toString(),
      userName: (userMap['name'] ?? 'Пользователь').toString(),
      roles: rawRoles
          .map((e) => e.toString().toUpperCase())
          .toList(growable: false),
      uniqueDevicesCount: (summary['uniqueDevicesCount'] is num)
          ? (summary['uniqueDevicesCount'] as num).toInt()
          : rawDevices.length,
      uniqueIpsCount: (summary['uniqueIpsCount'] is num)
          ? (summary['uniqueIpsCount'] as num).toInt()
          : 0,
      activePushDevicesCount: (summary['activePushDevicesCount'] is num)
          ? (summary['activePushDevicesCount'] as num).toInt()
          : rawPush.length,
      latestDevice: summary['latestDevice'] is Map
          ? UserDeviceEntry.fromJson(
              Map<String, dynamic>.from(summary['latestDevice'] as Map),
            )
          : null,
      registrationDevice: summary['registrationDevice'] is Map
          ? UserDeviceEntry.fromJson(
              Map<String, dynamic>.from(summary['registrationDevice'] as Map),
            )
          : null,
      devices: rawDevices
          .whereType()
          .map((e) => UserDeviceEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
      pushEndpoints: rawPush
          .whereType()
          .map((e) => UserPushEndpoint.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
      recentEvents: rawEvents
          .whereType()
          .map((e) => UserAuditEvent.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
    );
  }
}
