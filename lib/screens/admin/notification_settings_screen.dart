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

      // Re-install the recurring hourly scheduled task with the new
      // Start/End/Snooze values. This is what makes the reminder run
      // automatically going forward -- no manual Task Scheduler step.
      final result = await Process.run('powershell.exe', [
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptPath,
        '-Action',
        'install',
        '-StartHour',
        _startHour.toString(),
        '-EndHour',
        _endHour.toString(),
        '-SnoozeMinutes',
        _snoozeMinutes.toString(),
      ], runInShell: true);

      if (result.exitCode != 0) {
        print('PowerShell install exited with ${result.exitCode}: '
            '${result.stderr}');
      }
    } catch (e) {
      print('Error updating PowerShell script: $e');
    }
  }

  Future<void> _createScript(String path) async {
    final scriptContent = '''
# notification_manager.ps1
# Single script for all notification functionality.
# Actions: check | install | uninstall | verify | snooze | reset | status

param(
    [string]\$Action = "check",
    [string]\$AppPath = "",
    [string]\$LogPath = "",
    [string]\$FlagPath = "",
    [string]\$SnoozeMinutes = "60",
    [int]\$StartHour = 9,
    [int]\$EndHour = 16
)

# ============================================
# CONFIGURATION
# ============================================
\$ScriptDir = Split-Path -Parent \$MyInvocation.MyCommand.Path
\$MainTaskName = "AttendanceReminderMain"
\$SnoozeTaskName = "AttendanceReminderSnooze"

if ([string]::IsNullOrEmpty(\$AppPath)) {
    \$ReleaseExe = "\$ScriptDir\\build\\windows\\x64\\runner\\Release\\it_dep_att.exe"
    \$DebugExe   = "\$ScriptDir\\build\\windows\\x64\\runner\\Debug\\it_dep_att.exe"
    \$AppPath = if (Test-Path \$ReleaseExe) { \$ReleaseExe } else { \$DebugExe }
}
if ([string]::IsNullOrEmpty(\$LogPath)) {
    \$LogPath = "\$ScriptDir\\notification_log.txt"
}
if ([string]::IsNullOrEmpty(\$FlagPath)) {
    \$FlagPath = "\$ScriptDir\\attendance_verified.txt"
}

# ============================================
# LOGGING FUNCTION
# ============================================
function Write-Log {
    param([string]\$Message)
    \$Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "\$Timestamp - \$Message" | Out-File -FilePath \$LogPath -Append
}

# ============================================
# CHECK IF ATTENDANCE IS VERIFIED (for today)
# ============================================
function Test-AttendanceVerified {
    if (Test-Path \$FlagPath) {
        \$Content = Get-Content \$FlagPath -Raw -ErrorAction SilentlyContinue
        \$Today = (Get-Date).ToString("yyyy-MM-dd")
        if (\$Content.Trim() -eq \$Today) {
            return \$true
        }
    }
    return \$false
}

# ============================================
# MARK ATTENDANCE AS VERIFIED
# This is what makes the reminder "reset itself" each day:
# the flag only ever matches TODAY'S date, so tomorrow's
# first check naturally sees an unverified day again.
# ============================================
function Set-AttendanceVerified {
    \$Today = (Get-Date).ToString("yyyy-MM-dd")
    \$Today | Out-File -FilePath \$FlagPath -Force
    Write-Log "Attendance marked as verified for \$Today"
}

# ============================================
# SHOW POPUP NOTIFICATION (custom OK / Snooze window)
# ============================================
function Show-NotificationPopup {
    Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase

    [xml]\$Xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Attendance Reminder" Height="200" Width="440"
        WindowStartupLocation="CenterScreen" Topmost="True"
        ResizeMode="NoResize" ShowInTaskbar="True">
    <Grid Margin="20">
        <Grid.RowDefinitions>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <TextBlock Grid.Row="0" TextWrapping="Wrap" FontSize="14"
                    Text="You still have unverified attendance records for today.&#10;&#10;Open the app to enter today's attendance, or snooze this reminder." />
        <StackPanel Grid.Row="1" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,15,0,0">
            <Button Name="SnoozeButton" Content="Snooze" Width="90" Height="32" Margin="0,0,10,0"/>
            <Button Name="OkButton" Content="OK" Width="90" Height="32" IsDefault="True"/>
        </StackPanel>
    </Grid>
</Window>
"@

    \$Reader = New-Object System.Xml.XmlNodeReader \$Xaml
    \$Window = [Windows.Markup.XamlReader]::Load(\$Reader)
    \$OkButton = \$Window.FindName("OkButton")
    \$SnoozeButton = \$Window.FindName("SnoozeButton")

    \$Script:PopupResult = "Snooze"

    \$OkButton.Add_Click({
        \$Script:PopupResult = "OK"
        \$Window.Close()
    })
    \$SnoozeButton.Add_Click({
        \$Script:PopupResult = "Snooze"
        \$Window.Close()
    })

    \$Window.ShowDialog() | Out-Null

    if (\$Script:PopupResult -eq "OK") {
        Write-Log "User chose: OK (opening app)"
        if (Test-Path \$AppPath) {
            Start-Process \$AppPath
        } else {
            Write-Log "ERROR: App not found at \$AppPath"
        }
    } else {
        Write-Log "User chose: Snooze"
        Schedule-Snooze
    }
}

# ============================================
# SCHEDULE A ONE-OFF SNOOZE RE-CHECK
# ============================================
function Schedule-Snooze {
    \$SnoozeMinutesInt = [int]\$SnoozeMinutes
    \$ScheduledTime = (Get-Date).AddMinutes(\$SnoozeMinutesInt)

    \$Trigger = New-ScheduledTaskTrigger -Once -At \$ScheduledTime
    \$TaskAction = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-ExecutionPolicy Bypass -WindowStyle Hidden -File `"\$ScriptDir\\notification_manager.ps1`" -Action 'check' -AppPath `"\$AppPath`" -LogPath `"\$LogPath`" -FlagPath `"\$FlagPath`" -SnoozeMinutes `"\$SnoozeMinutes`" -StartHour \$StartHour -EndHour \$EndHour"

    try {
        Unregister-ScheduledTask -TaskName \$SnoozeTaskName -Confirm:\$false -ErrorAction SilentlyContinue
        Register-ScheduledTask -TaskName \$SnoozeTaskName -Trigger \$Trigger -Action \$TaskAction -Force | Out-Null
        Write-Log "Snooze scheduled for \$ScheduledTime"
    } catch {
        Write-Log "ERROR scheduling snooze: \$_"
    }
}

# ============================================
# INSTALL RECURRING HOURLY TASK (this is the "automatic" part)
# Runs every hour, StartHour -> EndHour, Sunday-Thursday
# (Egypt work week). Called automatically from the app whenever
# the admin saves settings, so nothing needs to be touched
# manually in Task Scheduler.
# ============================================
function Install-MainTask {
    try {
        \$DurationHours = \$EndHour - \$StartHour
        if (\$DurationHours -le 0) { \$DurationHours = 1 }

        \$AtTime = "{0:00}:00" -f \$StartHour
        \$Trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday,Monday,Tuesday,Wednesday,Thursday -At \$AtTime

        # New-ScheduledTaskTrigger has no direct -RepetitionInterval for -Weekly,
        # so build a throwaway trigger to get a Repetition object and reuse it.
        \$RepetitionSource = New-ScheduledTaskTrigger -Once -At \$AtTime `
            -RepetitionInterval (New-TimeSpan -Hours 1) `
            -RepetitionDuration (New-TimeSpan -Hours \$DurationHours)
        \$Trigger.Repetition = \$RepetitionSource.Repetition

        \$TaskAction = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-ExecutionPolicy Bypass -WindowStyle Hidden -File `"\$ScriptDir\\notification_manager.ps1`" -Action 'check' -AppPath `"\$AppPath`" -LogPath `"\$LogPath`" -FlagPath `"\$FlagPath`" -SnoozeMinutes `"\$SnoozeMinutes`" -StartHour \$StartHour -EndHour \$EndHour"
        \$Settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopOnIdleEnd -ExecutionTimeLimit (New-TimeSpan -Hours 1) -MultipleInstances IgnoreNew

        Unregister-ScheduledTask -TaskName \$MainTaskName -Confirm:\$false -ErrorAction SilentlyContinue
        Register-ScheduledTask -TaskName \$MainTaskName -Trigger \$Trigger -Action \$TaskAction -Settings \$Settings `
            -Description "Hourly attendance reminder, auto-managed by the app. Do not edit manually." -Force | Out-Null

        Write-Log "Installed recurring task '\$MainTaskName': \$StartHour:00-\$EndHour:00 hourly, Sun-Thu"
        Write-Host "Scheduled task installed successfully."
    } catch {
        Write-Log "ERROR installing scheduled task: \$_"
        Write-Host "ERROR installing scheduled task: \$_"
    }
}

function Uninstall-MainTask {
    try {
        Unregister-ScheduledTask -TaskName \$MainTaskName -Confirm:\$false -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName \$SnoozeTaskName -Confirm:\$false -ErrorAction SilentlyContinue
        Write-Log "Uninstalled scheduled tasks '\$MainTaskName' and '\$SnoozeTaskName'"
        Write-Host "Scheduled tasks removed."
    } catch {
        Write-Log "ERROR uninstalling scheduled tasks: \$_"
    }
}

# ============================================
# CHECK IF SHOULD SHOW NOTIFICATION
# ============================================
function Should-ShowNotification {
    # .NET DayOfWeek: Sunday=0 ... Saturday=6.
    # Egypt weekend = Friday(5) & Saturday(6).
    \$DayOfWeek = (Get-Date).DayOfWeek.value__
    if (\$DayOfWeek -eq 5 -or \$DayOfWeek -eq 6) {
        Write-Log "Weekend - Skipping notification"
        return \$false
    }

    \$CurrentHour = (Get-Date).Hour
    if (\$CurrentHour -lt \$StartHour -or \$CurrentHour -ge \$EndHour) {
        Write-Log "Outside notification hours (\$StartHour-\$EndHour) - Skipping"
        return \$false
    }

    if (Test-AttendanceVerified) {
        Write-Log "Attendance already verified today"
        return \$false
    }

    return \$true
}

# ============================================
# MAIN LOGIC
# ============================================
Write-Log "========== START =========="
Write-Log "Action: \$Action"
Write-Log "StartHour: \$StartHour, EndHour: \$EndHour, SnoozeMinutes: \$SnoozeMinutes"

switch (\$Action) {
    "check" {
        if (Should-ShowNotification) {
            Write-Log "Showing notification popup"
            Show-NotificationPopup
        }
    }
    "verify" {
        Set-AttendanceVerified
    }
    "snooze" {
        Write-Log "Manual snooze for \$SnoozeMinutes minutes"
        Schedule-Snooze
    }
    "reset" {
        if (Test-Path \$FlagPath) {
            Remove-Item \$FlagPath -Force
            Write-Log "Attendance flag reset"
        }
    }
    "status" {
        if (Test-AttendanceVerified) {
            Write-Host "Attendance is VERIFIED for today"
        } else {
            Write-Host "Attendance is NOT verified for today"
        }
    }
    "install" {
        Install-MainTask
    }
    "uninstall" {
        Uninstall-MainTask
    }
    default {
        Write-Host "Usage: notification_manager.ps1 -Action [check|install|uninstall|verify|snooze|reset|status]"
    }
}

Write-Log "========== END =========="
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
