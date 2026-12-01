typedef JsonMap = Map<String, dynamic>;
typedef StringList = List<String>;

enum SlaAlertLevel {
  normal, // Less than 15 minutes waiting
  warning, // 15 to 30 minutes waiting
  critical, // Over 30 minutes waiting without worker
}

class JobModel {
  final String id;
  final String? customerId;
  final String? description;
  final num? budget;
  final String? city;
  final String? timing;
  final String? pickupAddress;
  final String status;
  final String paymentStatus;
  final String paymentMethod; // 'CARD' | 'CASH' | 'B2B'

  // Customer Details
  final String? customerName;
  final String? customerMobile;
  final String? customerImage;

  // Worker Details
  final String? workerId;
  final String? workerName;
  final String? workerMobile;
  final String? workerImage;

  // Category & Subcategory Details
  final String? categoryId;
  final String? categoryName;
  final String? subcategoryId;
  final StringList subcategoryIds;
  final String? subcategoryName;

  // Timestamps & Photos (Before / After)
  final DateTime createdAt;
  final DateTime? completedAt;
  final DateTime? lastBroadcastAt;
  final StringList photos; // Customer "Before" photos
  final StringList completionPhotos; // Worker "After" completion photos

  JobModel({
    required this.id,
    this.customerId,
    this.description,
    this.budget,
    this.city,
    this.timing,
    this.pickupAddress,
    required this.status,
    this.paymentStatus = 'PENDING',
    this.paymentMethod = 'CARD',
    this.customerName,
    this.customerMobile,
    this.customerImage,
    this.workerId,
    this.workerName,
    this.workerMobile,
    this.workerImage,
    this.categoryId,
    this.categoryName,
    this.subcategoryId,
    this.subcategoryIds = const [],
    this.subcategoryName,
    required this.createdAt,
    this.completedAt,
    this.lastBroadcastAt,
    this.photos = const [],
    this.completionPhotos = const [],
  });

  bool get isWaitingForWorker =>
      status == 'PENDING' && (workerId == null || workerId!.trim().isEmpty);

  bool get isCashJob =>
      paymentMethod == 'CASH' ||
      paymentStatus == 'CASH_DUE' ||
      paymentStatus == 'CASH_CONFIRMED';

  bool get isPaid =>
      paymentStatus == 'PAID' ||
      paymentStatus == 'CAPTURED' ||
      paymentStatus == 'AUTHORIZED' ||
      paymentStatus == 'CASH_CONFIRMED';

  Duration get waitingDuration =>
      DateTime.now().difference(createdAt.toLocal());

  SlaAlertLevel get slaLevel {
    if (!isWaitingForWorker) return SlaAlertLevel.normal;
    final mins = waitingDuration.inMinutes;
    if (mins >= 30) return SlaAlertLevel.critical;
    if (mins >= 15) return SlaAlertLevel.warning;
    return SlaAlertLevel.normal;
  }

  bool get isSlaBreached =>
      slaLevel == SlaAlertLevel.warning || slaLevel == SlaAlertLevel.critical;

  static String? _cleanString(dynamic value) {
    if (value == null) return null;
    final trimmed = value.toString().trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') return null;
    return trimmed;
  }

  factory JobModel.fromJson(JsonMap json) {
    final rawSubIds = json['subcategory_ids'] ?? json['subcategoryIds'];
    final StringList parsedSubIds = rawSubIds is List
        ? rawSubIds
              .map((e) => e?.toString().trim() ?? '')
              .where((s) => s.isNotEmpty)
              .toList()
        : const [];

    final rawPhotos = json['photos'] ?? json['jobs_photos'];
    final StringList parsedPhotos = rawPhotos is List
        ? rawPhotos
              .map((e) => e?.toString().trim() ?? '')
              .where((s) => s.isNotEmpty)
              .toList()
        : const [];

    final rawCompletionPhotos =
        json['completion_photos'] ?? json['completionPhotos'];
    final StringList parsedCompletionPhotos = rawCompletionPhotos is List
        ? rawCompletionPhotos
              .map((e) => e?.toString().trim() ?? '')
              .where((s) => s.isNotEmpty)
              .toList()
        : const [];

    final rawSubName = json['subcategory_name'] ?? json['subcategoryName'];
    String? normalizedSubName;
    if (rawSubName is List) {
      final joined = rawSubName
          .map((e) => e?.toString().trim() ?? '')
          .where((s) => s.isNotEmpty)
          .join(', ');
      if (joined.isNotEmpty) normalizedSubName = joined;
    } else {
      normalizedSubName = _cleanString(rawSubName);
    }

    final createdRaw = _cleanString(json['created_at'] ?? json['createdAt']);
    final completedRaw = _cleanString(
      json['completed_at'] ?? json['completedAt'],
    );
    final broadcastRaw = _cleanString(
      json['last_broadcast_at'] ?? json['lastBroadcastAt'],
    );

    return JobModel(
      id: (json['id'] ?? '').toString().trim(),
      customerId: _cleanString(json['customer_id'] ?? json['customerId']),
      description: _cleanString(json['description']),
      budget: json['budget'] != null
          ? num.tryParse(json['budget'].toString())
          : null,
      city: _cleanString(json['city']),
      timing: _cleanString(json['timing']),
      pickupAddress: _cleanString(
        json['pickup_address'] ?? json['pickupAddress'],
      ),
      status: (_cleanString(json['status']) ?? 'PENDING').toUpperCase(),
      paymentStatus:
          (_cleanString(json['payment_status'] ?? json['paymentStatus']) ??
                  'PENDING')
              .toUpperCase(),
      paymentMethod:
          (_cleanString(json['payment_method'] ?? json['paymentMethod']) ??
                  'CARD')
              .toUpperCase(),

      customerName: _cleanString(json['customer_name'] ?? json['customerName']),
      customerMobile: _cleanString(
        json['customer_mobile'] ?? json['customerMobile'],
      ),
      customerImage: _cleanString(
        json['customer_image'] ?? json['customerImage'],
      ),

      workerId: _cleanString(json['worker_id'] ?? json['workerId']),
      workerName: _cleanString(json['worker_name'] ?? json['workerName']),
      workerMobile: _cleanString(json['worker_mobile'] ?? json['workerMobile']),
      workerImage: _cleanString(json['worker_image'] ?? json['workerImage']),

      categoryId: _cleanString(json['category_id'] ?? json['categoryId']),
      categoryName: _cleanString(json['category_name'] ?? json['categoryName']),
      subcategoryId: _cleanString(
        json['subcategory_id'] ?? json['subcategoryId'],
      ),
      subcategoryIds: parsedSubIds,
      subcategoryName: normalizedSubName,

      createdAt:
          (createdRaw != null ? DateTime.tryParse(createdRaw) : null) ??
          DateTime.now(),
      completedAt: completedRaw != null
          ? DateTime.tryParse(completedRaw)
          : null,
      lastBroadcastAt: broadcastRaw != null
          ? DateTime.tryParse(broadcastRaw)
          : null,

      photos: parsedPhotos,
      completionPhotos: parsedCompletionPhotos,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JobModel && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
