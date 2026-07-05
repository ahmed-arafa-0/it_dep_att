class EmployeeModel {
  final String id;
  final String companyId;
  final String fullName;
  final String email;
  final String department;
  final String role;
  final String themePreference;
  final bool mustChangePassword;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  EmployeeModel({
    required this.id,
    required this.companyId,
    required this.fullName,
    required this.email,
    required this.department,
    required this.role,
    required this.themePreference,
    required this.mustChangePassword,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  factory EmployeeModel.fromJson(Map<String, dynamic> json) {
    return EmployeeModel(
      id: json['id'] ?? '',
      companyId: json['company_id'] ?? '',
      fullName: json['full_name'] ?? '',
      email: json['email'] ?? '',
      department: json['department'] ?? 'General',
      role: json['role'] ?? 'employee',
      themePreference: json['theme_preference'] ?? 'light',
      mustChangePassword: json['must_change_password'] ?? false,
      isActive: json['is_active'] ?? true,
      createdAt: DateTime.parse(json['created_at'] ?? DateTime.now().toIso8601String()),
      updatedAt: DateTime.parse(json['updated_at'] ?? DateTime.now().toIso8601String()),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'company_id': companyId,
      'full_name': fullName,
      'email': email,
      'department': department,
      'role': role,
      'theme_preference': themePreference,
      'must_change_password': mustChangePassword,
      'is_active': isActive,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  EmployeeModel copyWith({
    String? id,
    String? companyId,
    String? fullName,
    String? email,
    String? department,
    String? role,
    String? themePreference,
    bool? mustChangePassword,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return EmployeeModel(
      id: id ?? this.id,
      companyId: companyId ?? this.companyId,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      department: department ?? this.department,
      role: role ?? this.role,
      themePreference: themePreference ?? this.themePreference,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}