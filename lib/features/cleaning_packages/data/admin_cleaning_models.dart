import 'dart:convert';
import 'dart:math' as math;

typedef JsonMap = Map<String, dynamic>;

int _asInt(dynamic value, {int fallback = 0}) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is num) return value.isFinite ? value.round() : fallback;
  final s = value.toString().trim();
  if (s.isEmpty) return fallback;
  return int.tryParse(s) ?? double.tryParse(s)?.round() ?? fallback;
}

String? _asNonEmptyString(dynamic value) {
  final s = value?.toString().trim();
  return (s == null || s.isEmpty) ? null : s;
}

List<dynamic> _asList(dynamic raw) {
  if (raw is List<dynamic>) return raw;
  if (raw is String && raw.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List<dynamic>) return decoded;
    } catch (_) {
      // Ignore malformed JSON string and fall back to empty list
    }
  }
  return const <dynamic>[];
}

bool _isValidHttpUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty;
}

String _asIsoDate(dynamic value) {
  final s = _asNonEmptyString(value) ?? '';
  if (s.length >= 10 && RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(s)) {
    return s.substring(0, 10);
  }
  final parsed = DateTime.tryParse(s);
  if (parsed != null) {
    final y = parsed.year.toString().padLeft(4, '0');
    final m = parsed.month.toString().padLeft(2, '0');
    final d = parsed.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
  return s;
}

String formatRubKopeks(int kopeks) {
  final isNegative = kopeks < 0;
  final absKopeks = kopeks.abs();
  final rubles = absKopeks / 100.0;
  final isWhole = absKopeks % 100 == 0;
  final formatted = isWhole
      ? rubles.round().toString()
      : rubles.toStringAsFixed(2);
  final parts = formatted.split('.');
  final intPart = parts[0].replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]} ',
  );
  final sign = isNegative ? '−' : '';
  return parts.length > 1 ? '$sign$intPart.${parts[1]} ₽' : '$sign$intPart ₽';
}

/// Lightweight DTO for dropdown pickers in Admin forms
class AdminCategoryOption {
  final String id;
  final String name;

  const AdminCategoryOption({required this.id, required this.name});

  factory AdminCategoryOption.fromJson(JsonMap json) => AdminCategoryOption(
    id: _asNonEmptyString(json['id']) ?? '',
    name: _asNonEmptyString(json['name']) ?? 'Категория',
  );
}

class AdminWorkerOption {
  final String id;
  final String name;
  final String? mobile;
  final String? city;
  final double? rating;
  final bool hasPayoutCard;

  const AdminWorkerOption({
    required this.id,
    required this.name,
    this.mobile,
    this.city,
    this.rating,
    this.hasPayoutCard = true,
  });

  factory AdminWorkerOption.fromJson(JsonMap json) {
    final rawRating = json['rating'] ?? json['average_rating'];
    final candidate = rawRating is num
        ? rawRating.toDouble()
        : double.tryParse((rawRating ?? '').toString().trim());
    final parsedRating =
        (candidate != null && candidate.isFinite && candidate >= 0)
        ? candidate
        : null;

    return AdminWorkerOption(
      id: _asNonEmptyString(json['id'] ?? json['user_id']) ?? '',
      name:
          _asNonEmptyString(json['name'] ?? json['full_name']) ??
          'Мастер Klinciti',
      mobile: _asNonEmptyString(json['mobile'] ?? json['phone']),
      city: _asNonEmptyString(json['city']),
      rating: parsedRating,
      hasPayoutCard: json['has_payout_card'] != false,
    );
  }
}

class AdminScopeItem {
  final String code;
  final String label;

  /// Empty list means task is included on EVERY visit.
  final List<int> visitNumbers;

  const AdminScopeItem({
    required this.code,
    required this.label,
    this.visitNumbers = const [],
  });

  JsonMap toJson() => {
    'code': code.trim(),
    'label': label.trim(),
    if (visitNumbers.isNotEmpty) 'visitNumbers': visitNumbers,
  };

  factory AdminScopeItem.fromJson(JsonMap json) {
    final rawVisits = _asList(json['visitNumbers'] ?? json['visit_numbers']);
    final parsedVisits =
        rawVisits
            .map((e) => _asInt(e))
            .where((n) => n >= 1 && n <= 31)
            .toSet()
            .toList()
          ..sort();

    return AdminScopeItem(
      code: _asNonEmptyString(json['code']) ?? 'task',
      label: _asNonEmptyString(json['label']) ?? 'Уборка',
      visitNumbers: parsedVisits,
    );
  }
}

class AdminCleaningPackageModel {
  static const int maxPhotos = 5;

  final String id;
  final String categoryId;
  final String categoryName;
  final String? city;
  final String name;
  final String? description;
  final String? badgeText;
  final String periodType; // 'WEEKLY' | 'MONTHLY'
  final int periodDays;
  final int totalVisits;
  final int basePriceKopeks;
  final int discountedPriceKopeks;
  final int commissionBps;
  final List<AdminScopeItem> serviceScope;
  final List<String> photos;
  final List<int> defaultWeekdays;
  final List<String> allowedTimeSlots;
  final int rescheduleCutoffHours;
  final int maxReschedules;
  final int autoAcceptHours;
  final int slaUnassignedAlertHours;
  final bool isFeatured;
  final bool isActive;
  final int sortOrder;
  final DateTime? updatedAt;
  final int version;
  final int activeOrdersCount;
  final int totalOrdersCount;

  const AdminCleaningPackageModel({
    required this.id,
    required this.categoryId,
    required this.categoryName,
    this.city,
    required this.name,
    this.description,
    this.badgeText,
    required this.periodType,
    required this.periodDays,
    required this.totalVisits,
    required this.basePriceKopeks,
    required this.discountedPriceKopeks,
    required this.commissionBps,
    required this.serviceScope,
    this.photos = const [],
    required this.defaultWeekdays,
    required this.allowedTimeSlots,
    required this.rescheduleCutoffHours,
    required this.maxReschedules,
    required this.autoAcceptHours,
    required this.slaUnassignedAlertHours,
    required this.isFeatured,
    required this.isActive,
    required this.sortOrder,
    this.updatedAt,
    this.version = 1,
    this.activeOrdersCount = 0,
    this.totalOrdersCount = 0,
  });

  int get savingsKopeks => math.max(0, basePriceKopeks - discountedPriceKopeks);

  int get savingsPercent => basePriceKopeks > 0
      ? ((savingsKopeks / basePriceKopeks) * 100).round().clamp(0, 100)
      : 0;

  int get totalCommissionKopeks =>
      ((discountedPriceKopeks * commissionBps.clamp(0, 5000)) / 10000).round();

  int get totalWorkerPoolKopeks =>
      math.max(0, discountedPriceKopeks - totalCommissionKopeks);

  int get perVisitCustomerKopeks =>
      totalVisits > 0 ? (discountedPriceKopeks / totalVisits).round() : 0;

  int get perVisitWorkerNetKopeks =>
      totalVisits > 0 ? (totalWorkerPoolKopeks / totalVisits).round() : 0;

  factory AdminCleaningPackageModel.fromJson(JsonMap json) {
    final rawScope = _asList(json['service_scope']);
    final rawPhotos = _asList(json['photos']);
    final rawDays = _asList(json['default_weekdays']);
    final rawSlots = _asList(json['allowed_time_slots']);

    final weekdays =
        rawDays
            .map((e) => _asInt(e))
            .where((d) => d >= 1 && d <= 7)
            .toSet()
            .toList()
          ..sort();

    final slots = rawSlots
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();

    final validPhotos = rawPhotos
        .map((e) => e.toString().trim())
        .where(_isValidHttpUrl)
        .toSet()
        .take(maxPhotos)
        .toList();

    final rawPeriod = (_asNonEmptyString(json['period_type']) ?? 'WEEKLY')
        .toUpperCase();
    final safePeriod = rawPeriod == 'MONTHLY' ? 'MONTHLY' : 'WEEKLY';

    return AdminCleaningPackageModel(
      id: _asNonEmptyString(json['id']) ?? '',
      categoryId: _asNonEmptyString(json['category_id']) ?? '',
      categoryName: _asNonEmptyString(json['category_name']) ?? 'Клининг',
      city: _asNonEmptyString(json['city']),
      name: _asNonEmptyString(json['name']) ?? '',
      description: _asNonEmptyString(json['description']),
      badgeText: _asNonEmptyString(json['badge_text']),
      periodType: safePeriod,
      periodDays: _asInt(json['period_days'], fallback: 7),
      totalVisits: _asInt(json['total_visits'], fallback: 3),
      basePriceKopeks: _asInt(json['base_price_kopeks']),
      discountedPriceKopeks: _asInt(json['discounted_price_kopeks']),
      commissionBps: _asInt(json['commission_bps'], fallback: 1500),
      serviceScope: rawScope
          .whereType()
          .map((m) => AdminScopeItem.fromJson(JsonMap.from(m)))
          .toList(),
      photos: validPhotos,
      defaultWeekdays: weekdays.isNotEmpty ? weekdays : const [1, 3, 5],
      allowedTimeSlots: slots.isNotEmpty
          ? slots
          : const ['09:00-12:00', '13:00-16:00', '17:00-20:00'],
      rescheduleCutoffHours: _asInt(
        json['reschedule_cutoff_hours'],
        fallback: 12,
      ),
      maxReschedules: _asInt(json['max_reschedules'], fallback: 2),
      autoAcceptHours: _asInt(json['auto_accept_hours'], fallback: 24),
      slaUnassignedAlertHours: _asInt(
        json['sla_unassigned_alert_hours'],
        fallback: 24,
      ),
      version: math.max(1, _asInt(json['version'], fallback: 1)),
      activeOrdersCount: math.max(0, _asInt(json['active_orders_count'])),
      totalOrdersCount: math.max(0, _asInt(json['total_orders_count'])),
      isFeatured: json['is_featured'] == true,
      isActive: json['is_active'] != false,
      sortOrder: _asInt(json['sort_order']),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
    );
  }

  AdminCleaningPackageModel copyWith({
    String? categoryName,
    List<String>? photos,
    bool? isActive,
    bool? isFeatured,
    int? version,
    int? activeOrdersCount,
    int? totalOrdersCount,
    DateTime? updatedAt,
  }) {
    return AdminCleaningPackageModel(
      id: id,
      categoryId: categoryId,
      categoryName: categoryName ?? this.categoryName,
      city: city,
      name: name,
      description: description,
      badgeText: badgeText,
      periodType: periodType,
      periodDays: periodDays,
      totalVisits: totalVisits,
      basePriceKopeks: basePriceKopeks,
      discountedPriceKopeks: discountedPriceKopeks,
      commissionBps: commissionBps,
      serviceScope: serviceScope,
      photos: photos ?? this.photos,
      defaultWeekdays: defaultWeekdays,
      allowedTimeSlots: allowedTimeSlots,
      rescheduleCutoffHours: rescheduleCutoffHours,
      maxReschedules: maxReschedules,
      autoAcceptHours: autoAcceptHours,
      slaUnassignedAlertHours: slaUnassignedAlertHours,
      isFeatured: isFeatured ?? this.isFeatured,
      isActive: isActive ?? this.isActive,
      sortOrder: sortOrder,
      version: version ?? this.version,
      activeOrdersCount: activeOrdersCount ?? this.activeOrdersCount,
      totalOrdersCount: totalOrdersCount ?? this.totalOrdersCount,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class AdminRosterChecklistEntry {
  final String code;
  final String label;
  final bool completed;

  const AdminRosterChecklistEntry({
    required this.code,
    required this.label,
    required this.completed,
  });

  factory AdminRosterChecklistEntry.fromJson(JsonMap json) =>
      AdminRosterChecklistEntry(
        code: _asNonEmptyString(json['code']) ?? '',
        label: _asNonEmptyString(json['label']) ?? '',
        completed: json['completed'] == true,
      );
}

class AdminRosterVisitModel {
  final String id;
  final String cleaningOrderId;
  final int visitNumber;
  final int totalVisits;
  final String packageName;
  final String periodType;
  final String orderStatus;
  final String city;
  final String pickupAddress;
  final String customerName;
  final String? customerMobile;
  final String? workerId;
  final String? workerName;
  final String scheduledDate;
  final String timeSlot;
  final DateTime? scheduledStartAt;
  final String status;
  final String payoutStatus;
  final int grossKopeks;
  final int commissionKopeks;
  final int workerNetKopeks;
  final String? disputeReason;
  final List<AdminRosterChecklistEntry> checklist;

  const AdminRosterVisitModel({
    required this.id,
    required this.cleaningOrderId,
    required this.visitNumber,
    required this.totalVisits,
    required this.packageName,
    required this.periodType,
    required this.orderStatus,
    required this.city,
    required this.pickupAddress,
    required this.customerName,
    this.customerMobile,
    this.workerId,
    this.workerName,
    required this.scheduledDate,
    required this.timeSlot,
    this.scheduledStartAt,
    required this.status,
    required this.payoutStatus,
    required this.grossKopeks,
    required this.commissionKopeks,
    required this.workerNetKopeks,
    this.disputeReason,
    required this.checklist,
  });

  bool get isUnassigned =>
      (workerId == null || workerId!.isEmpty) && status == 'SCHEDULED';

  bool get isDisputed => status == 'DISPUTED';

  bool get isAwaitingApproval => status == 'AWAITING_APPROVAL';

  bool get isPayoutActionable =>
      workerId != null &&
      workerId!.isNotEmpty &&
      payoutStatus != 'PROCESSING' &&
      payoutStatus != 'PAID_OUT' &&
      (status == 'AWAITING_APPROVAL' ||
          status == 'DISPUTED' ||
          (status == 'COMPLETED' &&
              (payoutStatus == 'FAILED' || payoutStatus == 'AWAITING_CARD')));

  bool get canAssignWorker =>
      status == 'SCHEDULED' || status == 'ASSIGNED' || status == 'DISPUTED';

  bool get isSlaUrgent {
    if (!isUnassigned || scheduledStartAt == null) return false;
    final hoursLeft =
        scheduledStartAt!.difference(DateTime.now()).inMinutes / 60.0;
    return hoursLeft <= 24 && hoursLeft > -4;
  }

  factory AdminRosterVisitModel.fromJson(JsonMap json) {
    final rawChecklist = _asList(json['service_checklist']);

    return AdminRosterVisitModel(
      id: _asNonEmptyString(json['id']) ?? '',
      cleaningOrderId: _asNonEmptyString(json['cleaning_order_id']) ?? '',
      visitNumber: math.max(1, _asInt(json['visit_number'], fallback: 1)),
      totalVisits: math.max(1, _asInt(json['total_visits'], fallback: 1)),
      packageName: _asNonEmptyString(json['package_name']) ?? 'Пакет уборки',
      periodType: (_asNonEmptyString(json['period_type']) ?? 'WEEKLY')
          .toUpperCase(),
      orderStatus: (_asNonEmptyString(json['order_status']) ?? 'ACTIVE')
          .toUpperCase(),
      city: _asNonEmptyString(json['city']) ?? '',
      pickupAddress: _asNonEmptyString(json['pickup_address']) ?? '',
      customerName: _asNonEmptyString(json['customer_name']) ?? 'Клиент',
      customerMobile: _asNonEmptyString(json['customer_mobile']),
      workerId: _asNonEmptyString(json['worker_id']),
      workerName: _asNonEmptyString(json['worker_name']),
      scheduledDate: _asIsoDate(json['scheduled_date']),
      timeSlot: _asNonEmptyString(json['time_slot']) ?? '',
      scheduledStartAt: json['scheduled_start_at'] != null
          ? DateTime.tryParse(json['scheduled_start_at'].toString())
          : null,
      status: (_asNonEmptyString(json['status']) ?? 'SCHEDULED').toUpperCase(),
      payoutStatus: (_asNonEmptyString(json['payout_status']) ?? 'PENDING')
          .toUpperCase(),
      grossKopeks: _asInt(json['gross_kopeks']),
      commissionKopeks: _asInt(json['commission_kopeks']),
      workerNetKopeks: _asInt(json['worker_net_kopeks']),
      disputeReason: _asNonEmptyString(json['dispute_reason']),
      checklist: rawChecklist
          .whereType()
          .map((m) => AdminRosterChecklistEntry.fromJson(JsonMap.from(m)))
          .where((c) => c.label.isNotEmpty)
          .toList(),
    );
  }
}
