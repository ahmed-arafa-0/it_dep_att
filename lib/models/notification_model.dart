class NotificationSettings {
  final int id;
  final String userId;
  final String notificationTime;
  final bool enabled;
  final int snoozeMinutes;
  final DateTime? lastNotificationSent;
  final DateTime? snoozeUntil;
  final DateTime createdAt;
  final DateTime updatedAt;

  NotificationSettings({
    required this.id,
    required this.userId,
    required this.notificationTime,
    required this.enabled,
    required this.snoozeMinutes,
    this.lastNotificationSent,
    this.snoozeUntil,
    required this.createdAt,
    required this.updatedAt,
  });

  factory NotificationSettings.fromJson(Map<String, dynamic> json) {
    return NotificationSettings(
      id: json['id'] ?? 0,
      userId: json['user_id'] ?? '',
      notificationTime: json['notification_time'] ?? '09:00',
      enabled: json['enabled'] ?? true,
      snoozeMinutes: json['snooze_minutes'] ?? 60,
      lastNotificationSent: json['last_notification_sent'] != null 
          ? DateTime.parse(json['last_notification_sent']) 
          : null,
      snoozeUntil: json['snooze_until'] != null 
          ? DateTime.parse(json['snooze_until']) 
          : null,
      createdAt: DateTime.parse(json['created_at'] ?? DateTime.now().toIso8601String()),
      updatedAt: DateTime.parse(json['updated_at'] ?? DateTime.now().toIso8601String()),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'notification_time': notificationTime,
      'enabled': enabled,
      'snooze_minutes': snoozeMinutes,
      'last_notification_sent': lastNotificationSent?.toIso8601String(),
      'snooze_until': snoozeUntil?.toIso8601String(),
    };
  }
}