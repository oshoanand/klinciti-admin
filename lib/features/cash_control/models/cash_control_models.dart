int _toInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    final clean = value.trim();
    return int.tryParse(clean) ?? double.tryParse(clean)?.toInt() ?? fallback;
  }
  return fallback;
}

double _toDouble(dynamic value, {double fallback = 0.0}) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) {
    return double.tryParse(value.replaceAll(',', '.').trim()) ?? fallback;
  }
  return fallback;
}

String? _cleanStr(dynamic value) {
  if (value == null) return null;
  final trimmed = value.toString().trim();
  if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') return null;
  return trimmed;
}

class CashSummary {
  final int totalDebtKopeks;
  final int totalSettledKopeks;
  final int debtorCount;
  final int blockedWorkersCount;
  final int openDisputesCount;

  const CashSummary({
    this.totalDebtKopeks = 0,
    this.totalSettledKopeks = 0,
    this.debtorCount = 0,
    this.blockedWorkersCount = 0,
    this.openDisputesCount = 0,
  });

  factory CashSummary.fromJson(Map<String, dynamic> json) => CashSummary(
    totalDebtKopeks: _toInt(json['totalDebtKopeks']),
    totalSettledKopeks: _toInt(json['totalSettledKopeks']),
    debtorCount: _toInt(json['debtorCount']),
    blockedWorkersCount: _toInt(json['blockedWorkersCount']),
    openDisputesCount: _toInt(json['openDisputesCount']),
  );
}

class WorkerCashItem {
  final String workerId;
  final String name;
  final String? mobile;
  final String? image;
  final String authStatus;
  final int balanceKopeks;
  final int dueKopeks;
  final int debtLimitKopeks;
  final bool canAcceptCash;
  final bool manualCashBan;
  final DateTime? debtBlockedAt;
  final DateTime? debtSince;
  final int daysInDebt;

  const WorkerCashItem({
    required this.workerId,
    required this.name,
    this.mobile,
    this.image,
    required this.authStatus,
    required this.balanceKopeks,
    required this.dueKopeks,
    required this.debtLimitKopeks,
    required this.canAcceptCash,
    required this.manualCashBan,
    this.debtBlockedAt,
    this.debtSince,
    required this.daysInDebt,
  });

  bool get isSuspended =>
      authStatus.toUpperCase() == 'SUSPENDED' ||
      authStatus.toUpperCase() == 'BLOCKED';

  factory WorkerCashItem.fromJson(Map<String, dynamic> json) {
    final blockedRaw = _cleanStr(
      json['debt_blocked_at'] ?? json['debtBlockedAt'],
    );
    final sinceRaw = _cleanStr(json['debt_since'] ?? json['debtSince']);

    return WorkerCashItem(
      workerId:
          (_cleanStr(json['worker_id'] ?? json['workerId'] ?? json['id']) ??
          ''),
      name: _cleanStr(json['name']) ?? 'Без имени',
      mobile: _cleanStr(json['mobile']),
      image: _cleanStr(json['image']),
      authStatus:
          (_cleanStr(json['auth_status'] ?? json['authStatus']) ?? 'ACTIVE')
              .toUpperCase(),
      balanceKopeks: _toInt(json['balance_kopeks'] ?? json['balanceKopeks']),
      dueKopeks: _toInt(json['due_kopeks'] ?? json['dueKopeks']),
      debtLimitKopeks: _toInt(
        json['debt_limit_kopeks'] ?? json['debtLimitKopeks'],
        fallback: -300000,
      ),
      canAcceptCash:
          json['can_accept_cash'] == true || json['canAcceptCash'] == true,
      manualCashBan:
          json['manual_cash_ban'] == true || json['manualCashBan'] == true,
      debtBlockedAt: blockedRaw != null ? DateTime.tryParse(blockedRaw) : null,
      debtSince: sinceRaw != null ? DateTime.tryParse(sinceRaw) : null,
      daysInDebt: _toInt(json['days_in_debt'] ?? json['daysInDebt']),
    );
  }
}

class OpenCashDispute {
  final String id;
  final String? workerId;
  final String customerId;
  final int totalAmountKopeks;
  final int platformCommissionKopeks;
  final String? reason;
  final DateTime? updatedAt;

  const OpenCashDispute({
    required this.id,
    this.workerId,
    required this.customerId,
    required this.totalAmountKopeks,
    required this.platformCommissionKopeks,
    this.reason,
    this.updatedAt,
  });

  String get shortId =>
      id.length >= 8 ? id.substring(0, 8).toUpperCase() : id.toUpperCase();

  factory OpenCashDispute.fromJson(Map<String, dynamic> json) {
    final updatedRaw = _cleanStr(json['updated_at'] ?? json['updatedAt']);
    return OpenCashDispute(
      id: (_cleanStr(json['id']) ?? ''),
      workerId: _cleanStr(json['worker_id'] ?? json['workerId']),
      customerId: (_cleanStr(json['customer_id'] ?? json['customerId']) ?? ''),
      totalAmountKopeks: _toInt(
        json['total_amount_kopeks'] ?? json['totalAmountKopeks'],
      ),
      platformCommissionKopeks: _toInt(
        json['platform_commission_kopeks'] ?? json['platformCommissionKopeks'],
      ),
      reason: _cleanStr(json['cash_dispute_reason'] ?? json['reason']),
      updatedAt: updatedRaw != null ? DateTime.tryParse(updatedRaw) : null,
    );
  }
}

class WorkerLedgerEntry {
  final String id;
  final String? jobId;
  final String entryType;
  final int amountKopeks;
  final int balanceBeforeKopeks;
  final int balanceAfterKopeks;
  final String? createdByName;
  final String? note;
  final DateTime? createdAt;

  const WorkerLedgerEntry({
    required this.id,
    this.jobId,
    required this.entryType,
    required this.amountKopeks,
    required this.balanceBeforeKopeks,
    required this.balanceAfterKopeks,
    this.createdByName,
    this.note,
    this.createdAt,
  });

  factory WorkerLedgerEntry.fromJson(Map<String, dynamic> json) {
    final createdRaw = _cleanStr(json['created_at'] ?? json['createdAt']);
    return WorkerLedgerEntry(
      id: (_cleanStr(json['id']) ?? ''),
      jobId: _cleanStr(json['job_id'] ?? json['jobId']),
      entryType: (_cleanStr(json['entry_type'] ?? json['entryType']) ?? ''),
      amountKopeks: _toInt(json['amount_kopeks'] ?? json['amountKopeks']),
      balanceBeforeKopeks: _toInt(
        json['balance_before_kopeks'] ?? json['balanceBeforeKopeks'],
      ),
      balanceAfterKopeks: _toInt(
        json['balance_after_kopeks'] ?? json['balanceAfterKopeks'],
      ),
      createdByName: _cleanStr(
        json['created_by_name'] ?? json['createdByName'],
      ),
      note: _cleanStr(json['note']),
      createdAt: createdRaw != null ? DateTime.tryParse(createdRaw) : null,
    );
  }
}

class PlatformCashSettings {
  final bool cashEnabled;
  final double maxCashOrderRub;
  final double cashCommissionPercent;
  final double cardCommissionPercent;
  final double minCommissionRub;
  final double defaultDebtLimitRub;
  final int warningThresholdPercent;
  final bool autoUnblockOnSettlement;
  final bool autoBlockOverdueWorkers;
  final double overdueMinDebtRub;
  final int overdueWarningDays;
  final int overdueCashBlockDays;
  final int overdueAccountSuspendDays;
  final bool autoRemindersEnabled;
  final int reminderCooldownHours;

  const PlatformCashSettings({
    this.cashEnabled = true,
    this.maxCashOrderRub = 15000,
    this.cashCommissionPercent = 15,
    this.cardCommissionPercent = 12,
    this.minCommissionRub = 0,
    this.defaultDebtLimitRub = -3000,
    this.warningThresholdPercent = 75,
    this.autoUnblockOnSettlement = true,
    this.autoBlockOverdueWorkers = true,
    this.overdueMinDebtRub = 100,
    this.overdueWarningDays = 2,
    this.overdueCashBlockDays = 3,
    this.overdueAccountSuspendDays = 7,
    this.autoRemindersEnabled = true,
    this.reminderCooldownHours = 24,
  });

  factory PlatformCashSettings.fromJson(Map<String, dynamic> json) =>
      PlatformCashSettings(
        cashEnabled: json['cashEnabled'] != false,
        maxCashOrderRub: _toDouble(json['maxCashOrderRub'], fallback: 15000),
        cashCommissionPercent: _toDouble(
          json['cashCommissionPercent'],
          fallback: 15,
        ),
        cardCommissionPercent: _toDouble(
          json['cardCommissionPercent'],
          fallback: 12,
        ),
        minCommissionRub: _toDouble(json['minCommissionRub']),
        defaultDebtLimitRub: _toDouble(
          json['defaultDebtLimitRub'],
          fallback: -3000,
        ),
        warningThresholdPercent: _toInt(
          json['warningThresholdPercent'],
          fallback: 75,
        ),
        autoUnblockOnSettlement: json['autoUnblockOnSettlement'] != false,
        autoBlockOverdueWorkers: json['autoBlockOverdueWorkers'] != false,
        overdueMinDebtRub: _toDouble(json['overdueMinDebtRub'], fallback: 100),
        overdueWarningDays: _toInt(json['overdueWarningDays'], fallback: 2),
        overdueCashBlockDays: _toInt(json['overdueCashBlockDays'], fallback: 3),
        overdueAccountSuspendDays: _toInt(
          json['overdueAccountSuspendDays'],
          fallback: 7,
        ),
        autoRemindersEnabled: json['autoRemindersEnabled'] != false,
        reminderCooldownHours: _toInt(
          json['reminderCooldownHours'],
          fallback: 24,
        ),
      );

  Map<String, dynamic> toPatchJson() => {
    'cashEnabled': cashEnabled,
    'maxCashOrderRub': maxCashOrderRub,
    'cashCommissionPercent': cashCommissionPercent,
    'cardCommissionPercent': cardCommissionPercent,
    'minCommissionRub': minCommissionRub,
    'defaultDebtLimitRub': defaultDebtLimitRub,
    'warningThresholdPercent': warningThresholdPercent,
    'autoUnblockOnSettlement': autoUnblockOnSettlement,
    'autoBlockOverdueWorkers': autoBlockOverdueWorkers,
    'overdueMinDebtRub': overdueMinDebtRub,
    'overdueWarningDays': overdueWarningDays,
    'overdueCashBlockDays': overdueCashBlockDays,
    'overdueAccountSuspendDays': overdueAccountSuspendDays,
    'autoRemindersEnabled': autoRemindersEnabled,
    'reminderCooldownHours': reminderCooldownHours,
  };
}

class OverdueReportItem {
  final String workerId;
  final String name;
  final int daysInDebt;
  final int debtKopeks;

  const OverdueReportItem({
    required this.workerId,
    required this.name,
    required this.daysInDebt,
    required this.debtKopeks,
  });

  factory OverdueReportItem.fromJson(Map<String, dynamic> json) =>
      OverdueReportItem(
        workerId: (_cleanStr(json['workerId'] ?? json['worker_id']) ?? ''),
        name: _cleanStr(json['name']) ?? 'Без имени',
        daysInDebt: _toInt(json['daysInDebt'] ?? json['days_in_debt']),
        debtKopeks: _toInt(json['debtKopeks'] ?? json['debt_kopeks']),
      );
}

class OverdueCheckReport {
  final bool dryRun;
  final bool skippedDueToLock;
  final int evaluatedCount;
  final List<OverdueReportItem> warned;
  final List<OverdueReportItem> cashBlocked;
  final List<OverdueReportItem> accountSuspended;

  const OverdueCheckReport({
    required this.dryRun,
    required this.skippedDueToLock,
    required this.evaluatedCount,
    required this.warned,
    required this.cashBlocked,
    required this.accountSuspended,
  });

  factory OverdueCheckReport.fromJson(Map<String, dynamic> json) {
    List<OverdueReportItem> parseList(dynamic raw) {
      if (raw is! List) return const [];
      return raw
          .whereType()
          .map((e) => OverdueReportItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    return OverdueCheckReport(
      dryRun: json['dryRun'] == true,
      skippedDueToLock: json['skippedDueToLock'] == true,
      evaluatedCount: _toInt(json['evaluatedCount']),
      warned: parseList(json['warned']),
      cashBlocked: parseList(json['cashBlocked']),
      accountSuspended: parseList(json['accountSuspended']),
    );
  }
}

String formatKopeksRub(int kopeks, {bool signed = false}) {
  final abs = kopeks.abs();
  final rub = abs / 100;
  final formatted = abs % 100 == 0
      ? rub.toStringAsFixed(0)
      : rub.toStringAsFixed(2);
  if (!signed) return '$formatted ₽';
  if (kopeks > 0) return '+$formatted ₽';
  if (kopeks < 0) return '-$formatted ₽';
  return '0 ₽';
}
