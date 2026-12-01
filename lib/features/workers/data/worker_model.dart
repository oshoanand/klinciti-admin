typedef JsonMap = Map<String, dynamic>;

class WorkerCategoryItem {
  final String id;
  final String name;
  final String? slug;
  final String? icon;
  final String? image;
  final String? parentId;

  const WorkerCategoryItem({
    required this.id,
    required this.name,
    this.slug,
    this.icon,
    this.image,
    this.parentId,
  });

  factory WorkerCategoryItem.fromJson(JsonMap json) {
    return WorkerCategoryItem(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      slug: json['slug']?.toString(),
      icon: json['icon']?.toString(),
      image: json['image']?.toString(),
      parentId: (json['parent_id'] ?? json['parentId'])?.toString(),
    );
  }
}

class WorkerModel {
  final String id;
  final String name;
  final String? firstName;
  final String? middleName;
  final String? lastName;
  final String? email;
  final String? mobile;
  final String? avatarUrl;
  final String authStatus;
  final String moderationStatus;
  final String? rejectionReason;

  // Dual-role & Onboarding Metadata
  final List<String> roles;
  final bool onboardingCompleted;

  // Step 2: Legal & Professional Profile
  final String? legalType; // 'SELF_EMPLOYED', 'IP', 'OOO'
  final String? inn;
  final String? companyName;
  final String? city;
  final String? address;
  final String? experience;
  final String? description;
  final bool hasVehicle;
  final String? vehicleModel;
  final String? vehicleNumber;
  final List<WorkerCategoryItem> categories;

  // Step 3: KYC & Identity
  final DateTime? dateOfBirth;
  final String? gender;
  final String? passportNumber;
  final String? idDocumentFrontUrl;
  final String? idDocumentBackUrl;
  final String? selfieWithIdUrl;
  final String? driversLicenseUrl;

  // Step 4: Banking & Financial Details
  final String? bankName;
  final String? bankBik;
  final String? checkingAccount;
  final String? correspondentAccount;
  final String? taxId; // Legacy fallback
  final String? payoutDetails; // Legacy fallback

  // Stats & Timestamps
  final double rating;
  final int totalJobsCompleted;
  final double totalIncome;
  final DateTime? createdAt;

  const WorkerModel({
    required this.id,
    required this.name,
    this.firstName,
    this.middleName,
    this.lastName,
    this.email,
    this.mobile,
    this.avatarUrl,
    required this.authStatus,
    required this.moderationStatus,
    this.rejectionReason,
    this.roles = const ['WORKER'],
    this.onboardingCompleted = true,
    this.legalType,
    this.inn,
    this.companyName,
    this.city,
    this.address,
    this.experience,
    this.description,
    this.hasVehicle = false,
    this.vehicleModel,
    this.vehicleNumber,
    this.categories = const [],
    this.dateOfBirth,
    this.gender,
    this.passportNumber,
    this.idDocumentFrontUrl,
    this.idDocumentBackUrl,
    this.selfieWithIdUrl,
    this.driversLicenseUrl,
    this.bankName,
    this.bankBik,
    this.checkingAccount,
    this.correspondentAccount,
    this.taxId,
    this.payoutDetails,
    this.rating = 5.0,
    this.totalJobsCompleted = 0,
    this.totalIncome = 0.0,
    this.createdAt,
  });

  /// True when this worker also holds an active CUSTOMER role on the same account.
  bool get isDualRole => roles.contains('CUSTOMER') && roles.contains('WORKER');

  /// Returns full Russian FIO (Фамилия Имя Отчество) if available, otherwise `name`.
  String get fullName {
    final parts = [lastName, firstName, middleName]
        .where((p) => p != null && p.trim().isNotEmpty)
        .map((p) => p!.trim())
        .toList();
    if (parts.isNotEmpty) {
      return parts.join(' ');
    }
    return name;
  }

  static String? _cleanString(dynamic value) {
    if (value == null) return null;
    final trimmed = value.toString().trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') return null;
    return trimmed;
  }

  factory WorkerModel.fromJson(JsonMap rawJson) {
    final JsonMap json = (rawJson['data'] is Map)
        ? JsonMap.from(rawJson['data'] as Map)
        : rawJson;

    // Parse experience whether String, num, or legacy List
    String? parsedExperience;
    final rawExp = json['experience'];
    if (rawExp is List) {
      final joined = rawExp
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .join(', ');
      if (joined.isNotEmpty) parsedExperience = joined;
    } else {
      parsedExperience = _cleanString(rawExp);
    }

    // Parse categories list safely
    final rawCats = json['categories'];
    final List<WorkerCategoryItem> parsedCategories = rawCats is List
        ? rawCats
              .whereType()
              .map((c) => WorkerCategoryItem.fromJson(JsonMap.from(c)))
              .toList()
        : const [];

    // Parse unified roles array (fallback to single role column)
    final rawRoles = json['roles'];
    final List<String> parsedRoles = rawRoles is List
        ? rawRoles
              .map((r) => r?.toString().trim().toUpperCase() ?? '')
              .where((r) => r.isNotEmpty)
              .toSet()
              .toList()
        : <String>[];
    if (parsedRoles.isEmpty) {
      final fallbackRole = _cleanString(json['role'])?.toUpperCase();
      parsedRoles.add(fallbackRole ?? 'WORKER');
    }

    final firstName = _cleanString(json['first_name'] ?? json['firstName']);
    final middleName = _cleanString(json['middle_name'] ?? json['middleName']);
    final lastName = _cleanString(json['last_name'] ?? json['lastName']);

    final fallbackName = [
      firstName,
      lastName,
    ].whereType<String>().join(' ').trim();

    final rawName = _cleanString(json['name']) ?? '';

    final authStatus =
        (_cleanString(json['auth_status'] ?? json['authStatus']) ?? 'ACTIVE')
            .toUpperCase();
    final moderationStatus =
        (_cleanString(json['moderation_status'] ?? json['moderationStatus']) ??
                'PENDING')
            .toUpperCase();

    final rawOnboarding =
        json['onboarding_completed'] ?? json['onboardingCompleted'];
    final bool onboardingCompleted = rawOnboarding is bool
        ? rawOnboarding
        : moderationStatus != 'INCOMPLETE';

    final dobRaw = _cleanString(json['date_of_birth'] ?? json['dateOfBirth']);
    final createdRaw = _cleanString(json['created_at'] ?? json['createdAt']);

    return WorkerModel(
      id: (json['id'] ?? json['user_id'] ?? '').toString().trim(),
      name: rawName.isNotEmpty
          ? rawName
          : (fallbackName.isNotEmpty ? fallbackName : 'Без имени'),
      firstName: firstName,
      middleName: middleName,
      lastName: lastName,
      email: _cleanString(json['email']),
      mobile: _cleanString(json['mobile']),
      avatarUrl: _cleanString(
        json['image'] ?? json['avatarUrl'] ?? json['avatar_url'],
      ),
      authStatus: authStatus,
      moderationStatus: moderationStatus,
      rejectionReason: _cleanString(
        json['rejection_reason'] ?? json['rejectionReason'],
      ),
      roles: parsedRoles,
      onboardingCompleted: onboardingCompleted,

      // Legal & Professional Fields
      legalType: _cleanString(json['legal_type'] ?? json['legalType']),
      inn: _cleanString(json['inn']),
      companyName: _cleanString(json['company_name'] ?? json['companyName']),
      city: _cleanString(json['city']),
      address: _cleanString(json['address']),
      experience: parsedExperience,
      description: _cleanString(json['description']),
      hasVehicle: json['has_vehicle'] == true || json['hasVehicle'] == true,
      vehicleModel: _cleanString(json['vehicle_model'] ?? json['vehicleModel']),
      vehicleNumber: _cleanString(
        json['vehicle_number'] ?? json['vehicleNumber'],
      ),
      categories: parsedCategories,

      // KYC & Identity
      dateOfBirth: dobRaw != null ? DateTime.tryParse(dobRaw) : null,
      gender: _cleanString(json['gender'])?.toUpperCase(),
      passportNumber: _cleanString(
        json['passport_number'] ?? json['passportNumber'],
      ),
      idDocumentFrontUrl: _cleanString(
        json['id_document_front_url'] ?? json['idDocumentFrontUrl'],
      ),
      idDocumentBackUrl: _cleanString(
        json['id_document_back_url'] ?? json['idDocumentBackUrl'],
      ),
      selfieWithIdUrl: _cleanString(
        json['selfie_with_id_url'] ?? json['selfieWithIdUrl'],
      ),
      driversLicenseUrl: _cleanString(
        json['drivers_license_url'] ?? json['driversLicenseUrl'],
      ),

      // Banking & Financial
      bankName: _cleanString(json['bank_name'] ?? json['bankName']),
      bankBik: _cleanString(json['bank_bik'] ?? json['bankBik']),
      checkingAccount: _cleanString(
        json['checking_account'] ?? json['checkingAccount'],
      ),
      correspondentAccount: _cleanString(
        json['correspondent_account'] ?? json['correspondentAccount'],
      ),
      taxId: _cleanString(json['tax_id'] ?? json['taxId']),
      payoutDetails: _cleanString(
        json['payout_details'] ?? json['payoutDetails'],
      ),

      // Stats
      rating: double.tryParse((json['rating'] ?? '5.0').toString()) ?? 5.0,
      totalJobsCompleted:
          int.tryParse(
            (json['totalJobsCompleted'] ?? json['total_jobs_completed'] ?? '0')
                .toString(),
          ) ??
          0,
      totalIncome:
          double.tryParse(
            (json['totalIncome'] ?? json['total_income'] ?? '0').toString(),
          ) ??
          0.0,
      createdAt: createdRaw != null ? DateTime.tryParse(createdRaw) : null,
    );
  }
}
