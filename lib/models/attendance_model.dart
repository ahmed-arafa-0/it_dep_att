class AttendanceModel {
  final int id;
  final String employeeId;
  final String companyId;
  final String employeeName;
  final DateTime date;
  final String status;
  final String? projectName;
  final String? projectCode;
  final String? notes;
  final String? submittedBy;
  final String? submittedByName;
  final DateTime submittedAt;
  final String source;
  final bool isVerified;
  final String? verifiedBy;
  final String? verifiedByName;
  final String verificationStatus;

  AttendanceModel({
    required this.id,
    required this.employeeId,
    required this.companyId,
    this.employeeName = '',
    required this.date,
    required this.status,
    this.projectName,
    this.projectCode,
    this.notes,
    this.submittedBy,
    this.submittedByName,
    required this.submittedAt,
    required this.source,
    this.isVerified = false,
    this.verifiedBy,
    this.verifiedByName,
    this.verificationStatus = 'pending',
  });

  factory AttendanceModel.fromJson(Map<String, dynamic> json) {
    return AttendanceModel(
      id: json['id'] ?? 0,
      employeeId: json['employee_id'] ?? '',
      companyId: json['company_id'] ?? '',
      employeeName: json['employee_name'] ?? json['full_name'] ?? '',
      date: DateTime.parse(json['date'] ?? DateTime.now().toIso8601String()),
      status: json['status'] ?? 'absent',
      projectName: json['project_name'],
      projectCode: json['project_code'],
      notes: json['notes'],
      submittedBy: json['submitted_by'],
      submittedByName: json['submitted_by_name'],
      submittedAt: DateTime.parse(
        json['submitted_at'] ?? DateTime.now().toIso8601String(),
      ),
      source: json['source'] ?? 'employee',
      isVerified: json['is_verified'] ?? false,
      verifiedBy: json['verified_by'],
      verifiedByName: json['verified_by_name'],
      verificationStatus: json['verification_status'] ?? 'pending',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'employee_id': employeeId,
      'company_id': companyId,
      'date': date.toIso8601String().split('T').first,
      'status': status,
      'project_name': projectName,
      'project_code': projectCode,
      'notes': notes,
      'submitted_by': submittedBy,
      'submitted_at': submittedAt.toIso8601String(),
      'source': source,
      'is_verified': isVerified,
      'verified_by': verifiedBy,
      'verification_status': verificationStatus,
    };
  }

  AttendanceModel copyWith({
    int? id,
    String? employeeId,
    String? companyId,
    String? employeeName,
    DateTime? date,
    String? status,
    String? projectName,
    String? projectCode,
    String? notes,
    String? submittedBy,
    String? submittedByName,
    DateTime? submittedAt,
    String? source,
    bool? isVerified,
    String? verifiedBy,
    String? verifiedByName,
    String? verificationStatus,
  }) {
    return AttendanceModel(
      id: id ?? this.id,
      employeeId: employeeId ?? this.employeeId,
      companyId: companyId ?? this.companyId,
      employeeName: employeeName ?? this.employeeName,
      date: date ?? this.date,
      status: status ?? this.status,
      projectName: projectName ?? this.projectName,
      projectCode: projectCode ?? this.projectCode,
      notes: notes ?? this.notes,
      submittedBy: submittedBy ?? this.submittedBy,
      submittedByName: submittedByName ?? this.submittedByName,
      submittedAt: submittedAt ?? this.submittedAt,
      source: source ?? this.source,
      isVerified: isVerified ?? this.isVerified,
      verifiedBy: verifiedBy ?? this.verifiedBy,
      verifiedByName: verifiedByName ?? this.verifiedByName,
      verificationStatus: verificationStatus ?? this.verificationStatus,
    );
  }
}

enum AttendanceStatus {
  present('Present'),
  absent('Absent'),
  onProject('On Project'),
  sickLeave('Sick Leave'),
  holiday('Holiday');

  final String label;
  const AttendanceStatus(this.label);

  static AttendanceStatus fromString(String value) {
    switch (value) {
      case 'present':
        return AttendanceStatus.present;
      case 'absent':
        return AttendanceStatus.absent;
      case 'on_project':
        return AttendanceStatus.onProject;
      case 'sick_leave':
        return AttendanceStatus.sickLeave;
      case 'holiday':
        return AttendanceStatus.holiday;
      default:
        return AttendanceStatus.absent;
    }
  }

  String toJson() => name;
}
