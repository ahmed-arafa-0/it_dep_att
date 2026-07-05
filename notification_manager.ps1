# notification_manager.ps1
# Single script for all notification functionality

param(
    [string]$Action = "check",
    [string]$AppPath = "",
    [string]$LogPath = "",
    [string]$FlagPath = "",
    [string]$SnoozeMinutes = "60",
    [int]$StartHour = 9,
    [int]$EndHour = 16
)

# ============================================
# CONFIGURATION
# ============================================
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

if ([string]::IsNullOrEmpty($AppPath)) {
    $AppPath = "$ScriptDir\build\windows\x64\runner\Debug\it_dep_att.exe"
}
if ([string]::IsNullOrEmpty($LogPath)) {
    $LogPath = "$ScriptDir\notification_log.txt"
}
if ([string]::IsNullOrEmpty($FlagPath)) {
    $FlagPath = "$ScriptDir\attendance_verified.txt"
}

# ============================================
# LOGGING FUNCTION
# ============================================
function Write-Log {
    param([string]$Message)
    $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "$Timestamp - $Message" | Out-File -FilePath $LogPath -Append
}

# ============================================
# CHECK IF ATTENDANCE IS VERIFIED
# ============================================
function Test-AttendanceVerified {
    if (Test-Path $FlagPath) {
        $Content = Get-Content $FlagPath -Raw -ErrorAction SilentlyContinue
        $Today = (Get-Date).ToString("yyyy-MM-dd")
        if ($Content -eq $Today) {
            return $true
        }
    }
    return $false
}

# ============================================
# MARK ATTENDANCE AS VERIFIED
# ============================================
function Set-AttendanceVerified {
    $Today = (Get-Date).ToString("yyyy-MM-dd")
    $Today | Out-File -FilePath $FlagPath -Force
    Write-Log "Attendance marked as verified for $Today"
}

# ============================================
# SHOW POPUP NOTIFICATION
# ============================================
function Show-NotificationPopup {
    Add-Type -AssemblyName PresentationCore,PresentationFramework
    
    $MessageTitle = "⚠️ Attendance Reminder"
    $MessageBody = "You have unverified attendance records for today!`n`nWould you like to verify now or snooze for 1 hour?"
    $ButtonType = [System.Windows.MessageBoxButton]::YesNo
    $MessageIcon = [System.Windows.MessageBoxImage]::Warning
    
    $Result = [System.Windows.MessageBox]::Show($MessageBody, $MessageTitle, $ButtonType, $MessageIcon)
    
    if ($Result -eq [System.Windows.MessageBoxResult]::Yes) {
        Write-Log "User chose: Verify Now"
        if (Test-Path $AppPath) {
            Start-Process $AppPath
        } else {
            Write-Log "ERROR: App not found at $AppPath"
        }
    } else {
        Write-Log "User chose: Snooze"
        Schedule-Snooze
    }
}

# ============================================
# SCHEDULE SNOOZE
# ============================================
function Schedule-Snooze {
    $SnoozeMinutesInt = [int]$SnoozeMinutes
    $ScheduledTime = (Get-Date).AddMinutes($SnoozeMinutesInt)
    
    $Trigger = New-ScheduledTaskTrigger -Once -At $ScheduledTime
    $Action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-ExecutionPolicy Bypass -File `"$ScriptDir\notification_manager.ps1`" -Action 'check' -AppPath `"$AppPath`" -LogPath `"$LogPath`" -FlagPath `"$FlagPath`" -SnoozeMinutes `"$SnoozeMinutes`" -StartHour $StartHour -EndHour $EndHour"
    
    try {
        Unregister-ScheduledTask -TaskName "AttendanceReminderSnooze" -Confirm:$false -ErrorAction SilentlyContinue
        Register-ScheduledTask -TaskName "AttendanceReminderSnooze" -Trigger $Trigger -Action $Action -Force
        Write-Log "Snooze scheduled for $ScheduledTime"
    } catch {
        Write-Log "ERROR scheduling snooze: $_"
    }
}

# ============================================
# CHECK IF SHOULD SHOW NOTIFICATION
# ============================================
function Should-ShowNotification {
    # Check if today is weekend (Friday = 5, Saturday = 6, Sunday = 7)
    $DayOfWeek = (Get-Date).DayOfWeek.value__
    if ($DayOfWeek -eq 5 -or $DayOfWeek -eq 6 -or $DayOfWeek -eq 7) {
        Write-Log "Weekend - Skipping notification"
        return $false
    }
    
    # Check current time (between StartHour and EndHour)
    $CurrentHour = (Get-Date).Hour
    if ($CurrentHour -lt $StartHour -or $CurrentHour -gt $EndHour) {
        Write-Log "Outside notification hours ($StartHour-$EndHour) - Skipping"
        return $false
    }
    
    # Check if already verified today
    if (Test-AttendanceVerified) {
        Write-Log "Attendance already verified today"
        return $false
    }
    
    return $true
}

# ============================================
# MAIN LOGIC
# ============================================
Write-Log "========== START =========="
Write-Log "Action: $Action"
Write-Log "StartHour: $StartHour, EndHour: $EndHour, SnoozeMinutes: $SnoozeMinutes"

switch ($Action) {
    "check" {
        if (Should-ShowNotification) {
            Write-Log "Showing notification popup"
            Show-NotificationPopup
        }
    }
    "verify" {
        Set-AttendanceVerified
        Write-Log "Attendance marked as verified"
    }
    "snooze" {
        $SnoozeMinutesInt = [int]$SnoozeMinutes
        Write-Log "Manual snooze for $SnoozeMinutesInt minutes"
        Schedule-Snooze
    }
    "reset" {
        if (Test-Path $FlagPath) {
            Remove-Item $FlagPath -Force
            Write-Log "Attendance flag reset"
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
        Write-Log "Settings updated - StartHour: $StartHour, EndHour: $EndHour, SnoozeMinutes: $SnoozeMinutes"
        Write-Host "Settings updated successfully!"
    }
    default {
        Write-Host "Usage: notification_manager.ps1 -Action [check|verify|snooze|reset|status|update]"
    }
}

Write-Log "========== END =========="