import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import '../models/notification_model.dart';
import 'dart:async';
import 'dart:io';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  Timer? _checkTimer;
  bool _isInitialized = false;
  Function()? _onNotificationTriggered;

  void initialize(Function() onNotificationTriggered) {
    if (_isInitialized) return;
    _onNotificationTriggered = onNotificationTriggered;
    _isInitialized = true;
    
    // Check every minute
    _checkTimer = Timer.periodic(const Duration(minutes: 1), (timer) {
      _checkNotification();
    });
    
    // Also check immediately
    _checkNotification();
  }

  void dispose() {
    _checkTimer?.cancel();
    _isInitialized = false;
  }

  Future<void> _checkNotification() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('user_id');
      final isLoggedIn = prefs.getBool('is_logged_in') ?? false;
      
      if (userId == null || !isLoggedIn) return;

      // Check if user is admin
      final profileResponse = await Supabase.instance.client
          .from('profiles')
          .select('role')
          .eq('id', userId)
          .single();
      
      if (profileResponse['role'] != 'admin') return;

      // Get notification settings
      final settingsResponse = await Supabase.instance.client
          .from('notification_settings')
          .select()
          .eq('user_id', userId)
          .maybeSingle();

      if (settingsResponse == null) return;

      final settings = NotificationSettings.fromJson(settingsResponse);
      
      // Check if notification is enabled
      if (!settings.enabled) return;

      // Check if snooze is active
      if (settings.snoozeUntil != null && DateTime.now().isBefore(settings.snoozeUntil!)) {
        return;
      }

      // Check if it's time to notify
      final now = DateTime.now();
      final today = DateFormat('yyyy-MM-dd').format(now);
      
      // Parse notification time
      final timeParts = settings.notificationTime.split(':');
      final notifyHour = int.parse(timeParts[0]);
      final notifyMinute = int.parse(timeParts[1]);
      
      final notifyTime = DateTime(
        now.year, now.month, now.day, notifyHour, notifyMinute
      );

      // Check if it's after notification time
      if (now.isBefore(notifyTime)) return;

      // Check if already sent today
      if (settings.lastNotificationSent != null) {
        final lastSentDate = DateFormat('yyyy-MM-dd').format(settings.lastNotificationSent!);
        if (lastSentDate == today) return;
      }

      // Check if there are pending verifications for today
      final pendingResponse = await Supabase.instance.client
          .from('attendance')
          .select()
          .eq('date', today)
          .eq('is_verified', false)
          .eq('verification_status', 'pending');

      if (pendingResponse.isEmpty) return;

      // Update last notification sent
      await Supabase.instance.client
          .from('notification_settings')
          .update({
            'last_notification_sent': now.toIso8601String(),
          })
          .eq('user_id', userId);

      // Trigger the notification
      _onNotificationTriggered?.call();

    } catch (e) {
      print('Error checking notification: $e');
    }
  }

  Future<void> snooze(int minutes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('user_id');
      if (userId == null) return;

      final snoozeUntil = DateTime.now().add(Duration(minutes: minutes));
      
      await Supabase.instance.client
          .from('notification_settings')
          .update({
            'snooze_until': snoozeUntil.toIso8601String(),
          })
          .eq('user_id', userId);

    } catch (e) {
      print('Error snoozing: $e');
    }
  }

  Future<void> updateNotificationTime(String time) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('user_id');
      if (userId == null) return;

      await Supabase.instance.client
          .from('notification_settings')
          .update({
            'notification_time': time,
          })
          .eq('user_id', userId);

    } catch (e) {
      print('Error updating notification time: $e');
    }
  }

  Future<void> toggleNotification(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('user_id');
      if (userId == null) return;

      await Supabase.instance.client
          .from('notification_settings')
          .update({
            'enabled': enabled,
          })
          .eq('user_id', userId);

    } catch (e) {
      print('Error toggling notification: $e');
    }
  }

  Future<NotificationSettings?> getSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('user_id');
      if (userId == null) return null;

      final response = await Supabase.instance.client
          .from('notification_settings')
          .select()
          .eq('user_id', userId)
          .maybeSingle();

      if (response == null) return null;
      return NotificationSettings.fromJson(response);

    } catch (e) {
      print('Error getting settings: $e');
      return null;
    }
  }

  // Force check (for testing or manual trigger)
  Future<void> forceCheck() async {
    await _checkNotification();
  }

  /// Tell the Windows hourly reminder task that TODAY's attendance has
  /// been entered, so it stops popping up for the rest of today. Because
  /// the flag file it writes always stores *today's* date, tomorrow's
  /// first check naturally sees an unverified day again -- no extra
  /// "reset" logic is needed on our side.
  ///
  /// Safe to call on any platform; it's a no-op off Windows.
  Future<void> markTodayAttendanceVerified() async {
    if (!Platform.isWindows) return;

    try {
      final scriptPath = await _findNotificationScript();
      if (scriptPath == null) {
        print('notification_manager.ps1 not found; skipping verify call.');
        return;
      }

      final result = await Process.run('powershell.exe', [
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptPath,
        '-Action',
        'verify',
      ], runInShell: true);

      if (result.exitCode != 0) {
        print('notification_manager.ps1 verify exited with '
            '${result.exitCode}: ${result.stderr}');
      }
    } catch (e) {
      print('Error marking attendance verified for reminder script: $e');
    }
  }

  Future<String?> _findNotificationScript() async {
    final String exeDir = Directory.current.path;
    final candidates = [
      '$exeDir\\notification_manager.ps1',
      '$exeDir\\..\\notification_manager.ps1',
      if (Platform.environment['USERNAME'] != null)
        'C:\\Users\\${Platform.environment['USERNAME']}'
            '\\Desktop\\it_dep_att\\notification_manager.ps1',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    return null;
  }

  // Check if there are pending verifications
  Future<bool> hasPendingVerifications() async {
    try {
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final response = await Supabase.instance.client
          .from('attendance')
          .select()
          .eq('date', today)
          .eq('is_verified', false)
          .eq('verification_status', 'pending');

      return response.isNotEmpty;
    } catch (e) {
      return false;
    }
  }
}