class VerificationModel {
  final int id;
  final int attendanceId;
  final String verifiedBy;
  final DateTime verifiedAt;
  final String status;
  final String? notes;

  VerificationModel({
    required this.id,
    required this.attendanceId,
    required this.verifiedBy,
    required this.verifiedAt,
    required this.status,
    this.notes,
  });

  factory VerificationModel.fromJson(Map<String, dynamic> json) {
    return VerificationModel(
      id: json['id'] ?? 0,
      attendanceId: json['attendance_id'] ?? 0,
      verifiedBy: json['verified_by'] ?? '',
      verifiedAt: DateTime.parse(json['verified_at'] ?? DateTime.now().toIso8601String()),
      status: json['status'] ?? 'approved',
      notes: json['notes'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'attendance_id': attendanceId,
      'verified_by': verifiedBy,
      'verified_at': verifiedAt.toIso8601String(),
      'status': status,
      'notes': notes,
    };
  }
}