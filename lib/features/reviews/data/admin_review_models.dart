typedef JsonMap = Map<String, dynamic>;

const Map<String, String> kAdminAppealReasonLabels = {
  'FALSE_CLAIMS': 'Недостоверные факты',
  'INSULTS_OR_THREATS': 'Оскорбления или угрозы',
  'PERSONAL_DATA': 'Раскрытие персональных данных',
  'OFF_TOPIC': 'Не относится к заказу',
  'EXTORTION': 'Шантаж или вымогательство',
  'OTHER': 'Другая причина',
};

const Map<String, String> kAdminReviewTagLabels = {
  'PUNCTUAL': 'Пунктуальный',
  'THOROUGH': 'Тщательная уборка',
  'POLITE': 'Вежливый',
  'CAREFUL': 'Аккуратный',
  'GREAT_COMMUNICATION': 'Приятное общение',
  'LATE': 'Опоздал',
  'MISSED_SPOTS': 'Есть недочеты',
  'RUDE': 'Грубость',
  'POLITE_CLIENT': 'Вежливый клиент',
  'CLEAR_SCOPE': 'Понятная задача',
  'EASY_ACCESS': 'Легкий доступ',
  'SAFE_ENVIRONMENT': 'Безопасно',
  'FAIR_PAYMENT': 'Быстрая оплата',
  'SCOPE_MISMATCH': 'Объем выше заявленного',
  'ACCESS_ISSUES': 'Сложный доступ',
  'ABUSIVE_BEHAVIOR': 'Грубое поведение',
  'UNSAFE_ADDRESS': 'Небезопасный адрес',
};

class AdminReviewFilter {
  final String
  status; // ALL | PENDING_MODERATION | PUBLISHED | HIDDEN | REJECTED
  final String direction; // ALL | CUSTOMER_TO_WORKER | WORKER_TO_CUSTOMER
  final String appealStatus; // ALL | NONE | PENDING | UPHELD | DISMISSED
  final bool flaggedOnly;
  final bool includeDeleted;
  final int? maxRating;
  final String search;

  const AdminReviewFilter({
    this.status = 'ALL',
    this.direction = 'ALL',
    this.appealStatus = 'ALL',
    this.flaggedOnly = false,
    this.includeDeleted = false,
    this.maxRating,
    this.search = '',
  });

  AdminReviewFilter copyWith({
    String? status,
    String? direction,
    String? appealStatus,
    bool? flaggedOnly,
    bool? includeDeleted,
    int? maxRating,
    bool clearMaxRating = false,
    String? search,
  }) {
    return AdminReviewFilter(
      status: status ?? this.status,
      direction: direction ?? this.direction,
      appealStatus: appealStatus ?? this.appealStatus,
      flaggedOnly: flaggedOnly ?? this.flaggedOnly,
      includeDeleted: includeDeleted ?? this.includeDeleted,
      maxRating: clearMaxRating ? null : (maxRating ?? this.maxRating),
      search: search ?? this.search,
    );
  }
}

class AdminReviewStats {
  final int total;
  final int deletedCount;
  final int pendingModeration;
  final int pendingAppeals;
  final int flaggedActive;
  final int hiddenCount;
  final String avgWorkerRating;
  final String avgCustomerRating;

  const AdminReviewStats({
    this.total = 0,
    this.deletedCount = 0,
    this.pendingModeration = 0,
    this.pendingAppeals = 0,
    this.flaggedActive = 0,
    this.hiddenCount = 0,
    this.avgWorkerRating = '5.00',
    this.avgCustomerRating = '5.00',
  });

  int get actionRequiredCount => pendingModeration + pendingAppeals;

  factory AdminReviewStats.fromJson(JsonMap json) {
    int parseInt(dynamic v) => int.tryParse((v ?? '0').toString()) ?? 0;
    return AdminReviewStats(
      total: parseInt(json['total']),
      deletedCount: parseInt(json['deletedCount']),
      pendingModeration: parseInt(json['pendingModeration']),
      pendingAppeals: parseInt(json['pendingAppeals']),
      flaggedActive: parseInt(json['flaggedActive']),
      hiddenCount: parseInt(json['hiddenCount']),
      avgWorkerRating: (json['avgWorkerRating'] ?? '5.00').toString(),
      avgCustomerRating: (json['avgCustomerRating'] ?? '5.00').toString(),
    );
  }
}

class AdminReviewSettings {
  final bool isEnabled;
  final bool allowCustomerToWorker;
  final bool allowWorkerToCustomer;
  final bool requireFullPayment;
  final bool doubleBlindEnabled;
  final bool preModerationEnabled;
  final int reviewWindowDays;
  final int autoFlagMaxRating;
  final bool requireCommentOnLowRating;
  final bool allowWorkerReply;
  final bool allowAppeals;

  const AdminReviewSettings({
    this.isEnabled = true,
    this.allowCustomerToWorker = true,
    this.allowWorkerToCustomer = true,
    this.requireFullPayment = true,
    this.doubleBlindEnabled = true,
    this.preModerationEnabled = false,
    this.reviewWindowDays = 14,
    this.autoFlagMaxRating = 2,
    this.requireCommentOnLowRating = true,
    this.allowWorkerReply = true,
    this.allowAppeals = true,
  });

  factory AdminReviewSettings.fromJson(JsonMap json) {
    return AdminReviewSettings(
      isEnabled: json['is_enabled'] != false,
      allowCustomerToWorker: json['allow_customer_to_worker'] != false,
      allowWorkerToCustomer: json['allow_worker_to_customer'] != false,
      requireFullPayment: json['require_full_payment'] != false,
      doubleBlindEnabled: json['double_blind_enabled'] != false,
      preModerationEnabled: json['pre_moderation_enabled'] == true,
      reviewWindowDays:
          int.tryParse((json['review_window_days'] ?? '14').toString()) ?? 14,
      autoFlagMaxRating:
          int.tryParse((json['auto_flag_max_rating'] ?? '2').toString()) ?? 2,
      requireCommentOnLowRating: json['require_comment_on_low_rating'] != false,
      allowWorkerReply: json['allow_worker_reply'] != false,
      allowAppeals: json['allow_appeals'] != false,
    );
  }
}

class AdminReviewModel {
  final String id;
  final String jobId;
  final String direction;
  final int rating;
  final List<String> tags;
  final String? comment;
  final String status;
  final bool isRevealed;
  final bool isEdited;
  final DateTime? editedAt;
  final DateTime? deletedAt;
  final bool excludeFromRating;
  final bool isFlagged;
  final bool isPinned;
  final String? replyText;
  final bool replyHidden;
  final String? adminReplyText;
  final DateTime? adminRepliedAt;
  final String appealStatus;
  final String? appealReason;
  final String? appealDetails;
  final String? appealResolutionNote;
  final String? adminNote;
  final DateTime createdAt;
  final String reviewerId;
  final String reviewerName;
  final String? reviewerMobile;
  final String revieweeId;
  final String revieweeName;
  final String? revieweeMobile;

  const AdminReviewModel({
    required this.id,
    required this.jobId,
    required this.direction,
    required this.rating,
    required this.tags,
    this.comment,
    required this.status,
    required this.isRevealed,
    required this.isEdited,
    this.editedAt,
    this.deletedAt,
    required this.excludeFromRating,
    required this.isFlagged,
    required this.isPinned,
    this.replyText,
    required this.replyHidden,
    this.adminReplyText,
    this.adminRepliedAt,
    required this.appealStatus,
    this.appealReason,
    this.appealDetails,
    this.appealResolutionNote,
    this.adminNote,
    required this.createdAt,
    required this.reviewerId,
    required this.reviewerName,
    this.reviewerMobile,
    required this.revieweeId,
    required this.revieweeName,
    this.revieweeMobile,
  });

  bool get isSoftDeleted => deletedAt != null;
  bool get isCustomerToWorker => direction == 'CUSTOMER_TO_WORKER';
  String get shortJobId =>
      jobId.length >= 8 ? jobId.substring(0, 8).toUpperCase() : jobId;

  factory AdminReviewModel.fromJson(JsonMap json) {
    DateTime? parseDate(dynamic v) =>
        v != null ? DateTime.tryParse(v.toString()) : null;

    final rawTags = json['tags'];
    final tags = rawTags is List
        ? rawTags
              .map((e) => e?.toString().trim() ?? '')
              .where((s) => s.isNotEmpty)
              .toList()
        : const <String>[];

    return AdminReviewModel(
      id: (json['id'] ?? '').toString().trim(),
      jobId: (json['job_id'] ?? json['jobId'] ?? '').toString().trim(),
      direction: (json['direction'] ?? 'CUSTOMER_TO_WORKER')
          .toString()
          .trim()
          .toUpperCase(),
      rating: int.tryParse((json['rating'] ?? '5').toString()) ?? 5,
      tags: tags,
      comment: json['comment']?.toString().trim(),
      status: (json['status'] ?? 'PUBLISHED').toString().trim().toUpperCase(),
      isRevealed: json['is_revealed'] != false,
      isEdited: json['is_edited'] == true,
      editedAt: parseDate(json['edited_at']),
      deletedAt: parseDate(json['deleted_at']),
      excludeFromRating: json['exclude_from_rating'] == true,
      isFlagged: json['is_flagged'] == true,
      isPinned: json['is_pinned'] == true,
      replyText: json['reply_text']?.toString().trim(),
      replyHidden: json['reply_hidden'] == true,
      adminReplyText: json['admin_reply_text']?.toString().trim(),
      adminRepliedAt: parseDate(json['admin_replied_at']),
      appealStatus: (json['appeal_status'] ?? 'NONE')
          .toString()
          .trim()
          .toUpperCase(),
      appealReason: json['appeal_reason']?.toString().trim(),
      appealDetails: json['appeal_details']?.toString().trim(),
      appealResolutionNote: json['appeal_resolution_note']?.toString().trim(),
      adminNote: json['admin_note']?.toString().trim(),
      createdAt: parseDate(json['created_at']) ?? DateTime.now(),
      reviewerId: (json['reviewerId'] ?? '').toString().trim(),
      reviewerName: (json['reviewerName'] ?? 'Без имени').toString().trim(),
      reviewerMobile: json['reviewerMobile']?.toString().trim(),
      revieweeId: (json['revieweeId'] ?? '').toString().trim(),
      revieweeName: (json['revieweeName'] ?? 'Без имени').toString().trim(),
      revieweeMobile: json['revieweeMobile']?.toString().trim(),
    );
  }
}
