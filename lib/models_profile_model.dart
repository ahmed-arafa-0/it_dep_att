class ProfileModel {
  final String id;
  final String companyId;
  final String fullName;
  final String email;
  final String role;
  final String themePreference;
  final bool specialThemeUser;
  final bool mustChangePassword;
  final bool isActive;
  final bool excludeFromReports;
  final DateTime createdAt;
  final DateTime updatedAt;

  ProfileModel({
    required this.id,
    required this.companyId,
    required this.fullName,
    required this.email,
    required this.role,
    required this.themePreference,
    required this.specialThemeUser,
    required this.mustChangePassword,
    required this.isActive,
    required this.excludeFromReports,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ProfileModel.fromJson(Map<String, dynamic> json) {
    return ProfileModel(
      id: json['id'] ?? '',
      companyId: json['company_id'] ?? '',
      fullName: json['full_name'] ?? '',
      email: json['email'] ?? '',
      role: json['role'] ?? 'employee',
      themePreference: json['theme_preference'] ?? 'light',
      specialThemeUser: json['special_theme_user'] ?? false,
      mustChangePassword: json['must_change_password'] ?? false,
      isActive: json['is_active'] ?? true,
      excludeFromReports: json['exclude_from_reports'] ?? false,
      createdAt: DateTime.parse(
        json['created_at'] ?? DateTime.now().toIso8601String(),
      ),
      updatedAt: DateTime.parse(
        json['updated_at'] ?? DateTime.now().toIso8601String(),
      ),
    );
  }

  ProfileModel copyWith({bool? mustChangePassword}) {
    return ProfileModel(
      id: id,
      companyId: companyId,
      fullName: fullName,
      email: email,
      role: role,
      themePreference: themePreference,
      specialThemeUser: specialThemeUser,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      isActive: isActive,
      excludeFromReports: excludeFromReports,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'company_id': companyId,
      'full_name': fullName,
      'email': email,
      'role': role,
      'theme_preference': themePreference,
      'special_theme_user': specialThemeUser,
      'must_change_password': mustChangePassword,
      'is_active': isActive,
      'exclude_from_reports': excludeFromReports,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}
