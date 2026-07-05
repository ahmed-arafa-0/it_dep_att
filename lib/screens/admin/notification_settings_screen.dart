import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/notification_service.dart';
import '../../models/notification_model.dart';
import 'dart:io';

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  NotificationSettings? _settings;
  bool _isLoading = true;
  bool _isSaving = false;
  String _selectedTime = '09:00';
  bool _enabled = true;
  int _snoozeMinutes = 60;
  int _startHour = 9;
  int _endHour = 16;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    setState(() => _isLoading = true);
    try {
      final settings = await NotificationService().getSettings();
      if (settings != null) {
        setState(() {
          _settings = settings;
          _selectedTime = settings.notificationTime;
          _enabled = settings.enabled;
          _snoozeMinutes = settings.snoozeMinutes;
        });
      }

      // Load PowerShell settings from file
      await _loadPowerShellSettings();
    } catch (e) {
      print('Error loading settings: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _loadPowerShellSettings() async {
    try {
      final scriptPath = await _getScriptPath();
      if (File(scriptPath).existsSync()) {
        final content = await File(scriptPath).readAsString();

        // Extract values using regex
        final startHourMatch = RegExp(
          r'\$StartHour\s*=\s*(\d+)',
        ).firstMatch(content);
        final endHourMatch = RegExp(
          r'\$EndHour\s*=\s*(\d+)',
        ).firstMatch(content);
        final snoozeMatch = RegExp(
          r'\$SnoozeMinutes\s*=\s*"(\d+)"',
        ).firstMatch(content);

        setState(() {
          if (startHourMatch != null) {
            _startHour = int.parse(startHourMatch.group(1)!);
          }
          if (endHourMatch != null) {
            _endHour = int.parse(endHourMatch.group(1)!);
          }
          if (snoozeMatch != null) {
            _snoozeMinutes = int.parse(snoozeMatch.group(1)!);
          }
        });
      }
    } catch (e) {
      print('Error loading PowerShell settings: $e');
    }
  }

  Future<String> _getScriptPath() async {
    final String exeDir = Directory.current.path;
    final List<String> possiblePaths = [
      '$exeDir\\notification_manager.ps1',
      '${exeDir}\\..\\notification_manager.ps1',
      'C:\\Users\\${Platform.environment['USERNAME']}\\Desktop\\it_dep_att\\notification_manager.ps1',
    ];

    for (var path in possiblePaths) {
      if (File(path).existsSync()) {
        return path;
      }
    }
    return possiblePaths[0];
  }

  Future<void> _saveSettings() async {
    setState(() => _isSaving = true);
    try {
      // Save to database
      await NotificationService().updateNotificationTime(_selectedTime);
      await NotificationService().toggleNotification(_enabled);

      // Update PowerShell script
      await _updatePowerShellScript();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Settings saved successfully!'),
          backgroundColor: Colors.green,
        ),
      );

      await _loadSettings();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error saving settings: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() => _isSaving = false);
    }
  }

  Future<void> _updatePowerShellScript() async {
    try {
      final scriptPath = await _getScriptPath();
      if (!File(scriptPath).existsSync()) {
        // Create the script if it doesn't exist
        await _createScript(scriptPath);
      }

      // Read current content
      String content = await File(scriptPath).readAsString();

      // Update values
      content = content.replaceAll(
        RegExp(r'\$StartHour\s*=\s*\d+'),
        r'$StartHour = ' + _startHour.toString(),
      );
      content = content.replaceAll(
        RegExp(r'\$EndHour\s*=\s*\d+'),
        r'$EndHour = ' + _endHour.toString(),
      );
      content = content.replaceAll(
        RegExp(r'\$SnoozeMinutes\s*=\s*"\d+"'),
        r'$SnoozeMinutes = "' + _snoozeMinutes.toString() + r'"',
      );

      await File(scriptPath).writeAsString(content);

      // Run PowerShell to update
      await Process.run('powershell.exe', [
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptPath,
        '-Action',
        'update',
        '-StartHour',
        _startHour.toString(),
        '-EndHour',
        _endHour.toString(),
        '-SnoozeMinutes',
        _snoozeMinutes.toString(),
      ], runInShell: true);
    } catch (e) {
      print('Error updating PowerShell script: $e');
    }
  }

  Future<void> _createScript(String path) async {
    final scriptContent = '''
# notification_manager.ps1
param(
    [string]\$Action = "check",
    [string]\$AppPath = "",
    [string]\$LogPath = "",
    [string]\$FlagPath = "",
    [string]\$SnoozeMinutes = "60",
    [int]\$StartHour = 9,
    [int]\$EndHour = 16
)

\$ScriptDir = Split-Path -Parent \$MyInvocation.MyCommand.Path

if ([string]::IsNullOrEmpty(\$AppPath)) {
    \$AppPath = "\$ScriptDir\\build\\windows\\x64\\runner\\Debug\\it_dep_att.exe"
}
if ([string]::IsNullOrEmpty(\$LogPath)) {
    \$LogPath = "\$ScriptDir\\notification_log.txt"
}
if ([string]::IsNullOrEmpty(\$FlagPath)) {
    \$FlagPath = "\$ScriptDir\\attendance_verified.txt"
}

function Write-Log {
    param([string]\$Message)
    \$Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "\$Timestamp - \$Message" | Out-File -FilePath \$LogPath -Append
}

function Test-AttendanceVerified {
    if (Test-Path \$FlagPath) {
        \$Content = Get-Content \$FlagPath -Raw -ErrorAction SilentlyContinue
        \$Today = (Get-Date).ToString("yyyy-MM-dd")
        if (\$Content -eq \$Today) {
            return \$true
        }
    }
    return \$false
}

function Set-AttendanceVerified {
    \$Today = (Get-Date).ToString("yyyy-MM-dd")
    \$Today | Out-File -FilePath \$FlagPath -Force
    Write-Log "Attendance marked as verified for \$Today"
}

function Show-NotificationPopup {
    Add-Type -AssemblyName PresentationCore,PresentationFramework
    \$MessageTitle = "⚠️ Attendance Reminder"
    \$MessageBody = "You have unverified attendance records for today!`n`nWould you like to verify now or snooze for 1 hour?"
    \$ButtonType = [System.Windows.MessageBoxButton]::YesNo
    \$MessageIcon = [System.Windows.MessageBoxImage]::Warning
    \$Result = [System.Windows.MessageBox]::Show(\$MessageBody, \$MessageTitle, \$ButtonType, \$MessageIcon)
    
    if (\$Result -eq [System.Windows.MessageBoxResult]::Yes) {
        Write-Log "User chose: Verify Now"
        if (Test-Path \$AppPath) {
            Start-Process \$AppPath
        }
    } else {
        Write-Log "User chose: Snooze"
        Schedule-Snooze
    }
}

function Schedule-Snooze {
    \$SnoozeMinutesInt = [int]\$SnoozeMinutes
    \$ScheduledTime = (Get-Date).AddMinutes(\$SnoozeMinutesInt)
    \$Trigger = New-ScheduledTaskTrigger -Once -At \$ScheduledTime
    \$Action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-ExecutionPolicy Bypass -File `"\$ScriptDir\\notification_manager.ps1`" -Action 'check' -AppPath `"\$AppPath`" -LogPath `"\$LogPath`" -FlagPath `"\$FlagPath`" -SnoozeMinutes `"\$SnoozeMinutes`" -StartHour \$StartHour -EndHour \$EndHour"
    try {
        Unregister-ScheduledTask -TaskName "AttendanceReminderSnooze" -Confirm:\$false -ErrorAction SilentlyContinue
        Register-ScheduledTask -TaskName "AttendanceReminderSnooze" -Trigger \$Trigger -Action \$Action -Force
        Write-Log "Snooze scheduled for \$ScheduledTime"
    } catch {
        Write-Log "ERROR scheduling snooze: \$_"
    }
}

function Should-ShowNotification {
    \$DayOfWeek = (Get-Date).DayOfWeek.value__
    if (\$DayOfWeek -eq 5 -or \$DayOfWeek -eq 6 -or \$DayOfWeek -eq 7) {
        return \$false
    }
    \$CurrentHour = (Get-Date).Hour
    if (\$CurrentHour -lt \$StartHour -or \$CurrentHour -gt \$EndHour) {
        return \$false
    }
    if (Test-AttendanceVerified) {
        return \$false
    }
    return \$true
}

Write-Log "========== START =========="
Write-Log "Action: \$Action"

switch (\$Action) {
    "check" {
        if (Should-ShowNotification) {
            Show-NotificationPopup
        }
    }
    "verify" {
        Set-AttendanceVerified
    }
    "snooze" {
        Schedule-Snooze
    }
    "reset" {
        if (Test-Path \$FlagPath) {
            Remove-Item \$FlagPath -Force
        }
    }
    "status" {
        if (Test-AttendanceVerified) {
            Write-Host "✅ Attendance is VERIFIED for today"
        } else {
            Write-Host "❌ Attendance is NOT verified for today"
        }
    }
    "update" {
        Write-Host "Settings updated!"
    }
}
''';
    await File(path).writeAsString(scriptContent);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notification Settings'),
        actions: [
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: _isSaving ? null : _saveSettings,
            tooltip: 'Save Settings',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Enable/Disable
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Notification Status',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            title: const Text(
                              'Enable Notifications',
                              style: TextStyle(fontSize: 16),
                            ),
                            subtitle: Text(
                              _enabled
                                  ? 'Notifications are enabled'
                                  : 'Notifications are disabled',
                              style: TextStyle(
                                color: _enabled ? Colors.green : Colors.red,
                              ),
                            ),
                            value: _enabled,
                            onChanged: (value) {
                              setState(() => _enabled = value);
                            },
                            activeColor: Colors.blue,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Time Picker
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Notification Time',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Choose when the notification should appear',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () async {
                                    final TimeOfDay? picked =
                                        await showTimePicker(
                                          context: context,
                                          initialTime: TimeOfDay(
                                            hour: int.parse(
                                              _selectedTime.split(':')[0],
                                            ),
                                            minute: int.parse(
                                              _selectedTime.split(':')[1],
                                            ),
                                          ),
                                        );
                                    if (picked != null) {
                                      setState(() {
                                        _selectedTime =
                                            '${picked.hour.toString().padLeft(2, '0')}:'
                                            '${picked.minute.toString().padLeft(2, '0')}';
                                      });
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: Colors.grey.shade300,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.access_time,
                                          color: Colors.blue,
                                        ),
                                        const SizedBox(width: 12),
                                        Text(
                                          _selectedTime,
                                          style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const Spacer(),
                                        const Icon(
                                          Icons.arrow_drop_down,
                                          color: Colors.grey,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                int.parse(_selectedTime.split(':')[0]) >= 12
                                    ? 'PM'
                                    : 'AM',
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Snooze Settings
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Snooze Duration',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'How long to snooze the notification',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<int>(
                            value: _snoozeMinutes,
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              labelText: 'Minutes',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 15,
                                child: Text('15 minutes'),
                              ),
                              DropdownMenuItem(
                                value: 30,
                                child: Text('30 minutes'),
                              ),
                              DropdownMenuItem(
                                value: 60,
                                child: Text('1 hour'),
                              ),
                              DropdownMenuItem(
                                value: 120,
                                child: Text('2 hours'),
                              ),
                              DropdownMenuItem(
                                value: 180,
                                child: Text('3 hours'),
                              ),
                            ],
                            onChanged: (value) {
                              setState(() {
                                _snoozeMinutes = value!;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Hours Settings
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Notification Hours',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Set the time range for notifications',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<int>(
                                  value: _startHour,
                                  decoration: const InputDecoration(
                                    border: OutlineInputBorder(),
                                    labelText: 'Start Hour',
                                  ),
                                  items: List.generate(12, (index) => index + 6)
                                      .map((hour) {
                                        return DropdownMenuItem(
                                          value: hour,
                                          child: Text(
                                            '${hour.toString().padLeft(2, '0')}:00',
                                          ),
                                        );
                                      })
                                      .toList(),
                                  onChanged: (value) {
                                    setState(() {
                                      _startHour = value!;
                                      if (_startHour >= _endHour) {
                                        _endHour = _startHour + 1;
                                      }
                                    });
                                  },
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Text('to', style: TextStyle(fontSize: 16)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: DropdownButtonFormField<int>(
                                  value: _endHour,
                                  decoration: const InputDecoration(
                                    border: OutlineInputBorder(),
                                    labelText: 'End Hour',
                                  ),
                                  items: List.generate(12, (index) => index + 7)
                                      .map((hour) {
                                        return DropdownMenuItem(
                                          value: hour,
                                          child: Text(
                                            '${hour.toString().padLeft(2, '0')}:00',
                                          ),
                                        );
                                      })
                                      .toList(),
                                  onChanged: (value) {
                                    setState(() {
                                      _endHour = value!;
                                      if (_endHour <= _startHour) {
                                        _startHour = _endHour - 1;
                                      }
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Notifications will appear between ${_startHour.toString().padLeft(2, '0')}:00 and ${_endHour.toString().padLeft(2, '0')}:00',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // PowerShell Script Path
                  Card(
                    color: Colors.grey.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.info_outline, color: Colors.blue),
                              SizedBox(width: 8),
                              Text(
                                'PowerShell Script',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          FutureBuilder<String>(
                            future: _getScriptPath(),
                            builder: (context, snapshot) {
                              if (snapshot.hasData) {
                                return Text(
                                  snapshot.data!,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey,
                                  ),
                                );
                              }
                              return const Text('Loading...');
                            },
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Save Button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _isSaving ? null : _saveSettings,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                      ),
                      child: _isSaving
                          ? const CircularProgressIndicator(
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            )
                          : const Text(
                              'Save Settings',
                              style: TextStyle(fontSize: 16),
                            ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
