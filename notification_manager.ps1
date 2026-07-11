# notification_manager.ps1
# Single script for all notification functionality.
# Actions: check | install | uninstall | verify | snooze | reset | status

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
$MainTaskName = "AttendanceReminderMain"
$SnoozeTaskName = "AttendanceReminderSnooze"

if ([string]::IsNullOrEmpty($AppPath)) {
    $ReleaseExe = "$ScriptDir\build\windows\x64\runner\Release\it_dep_att.exe"
    $DebugExe   = "$ScriptDir\build\windows\x64\runner\Debug\it_dep_att.exe"
    $AppPath = if (Test-Path $ReleaseExe) { $ReleaseExe } else { $DebugExe }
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
# CHECK IF ATTENDANCE IS VERIFIED (for today)
# ============================================
function Test-AttendanceVerified {
    if (Test-Path $FlagPath) {
        $Content = Get-Content $FlagPath -Raw -ErrorAction SilentlyContinue
        $Today = (Get-Date).ToString("yyyy-MM-dd")
        if ($Content.Trim() -eq $Today) {
            return $true
        }
    }
    return $false
}

# ============================================
# MARK ATTENDANCE AS VERIFIED
# This is what makes the reminder "reset itself" each day:
# the flag only ever matches TODAY'S date, so tomorrow's
# first check naturally sees an unverified day again.
# ============================================
function Set-AttendanceVerified {
    $Today = (Get-Date).ToString("yyyy-MM-dd")
    $Today | Out-File -FilePath $FlagPath -Force
    Write-Log "Attendance marked as verified for $Today"
}

# ============================================
# SHOW POPUP NOTIFICATION (custom OK / Snooze window)
# ============================================
function Show-NotificationPopup {
    Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase

    [xml]$Xaml = @"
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

    $Reader = New-Object System.Xml.XmlNodeReader $Xaml
    $Window = [Windows.Markup.XamlReader]::Load($Reader)
    $OkButton = $Window.FindName("OkButton")
    $SnoozeButton = $Window.FindName("SnoozeButton")

    $Script:PopupResult = "Snooze"

    $OkButton.Add_Click({
        $Script:PopupResult = "OK"
        $Window.Close()
    })
    $SnoozeButton.Add_Click({
        $Script:PopupResult = "Snooze"
        $Window.Close()
    })

    $Window.ShowDialog() | Out-Null

    if ($Script:PopupResult -eq "OK") {
        Write-Log "User chose: OK (opening app)"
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
# SCHEDULE A ONE-OFF SNOOZE RE-CHECK
# ============================================
function Schedule-Snooze {
    $SnoozeMinutesInt = [int]$SnoozeMinutes
    $ScheduledTime = (Get-Date).AddMinutes($SnoozeMinutesInt)

    $Trigger = New-ScheduledTaskTrigger -Once -At $ScheduledTime
    $TaskAction = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ScriptDir\notification_manager.ps1`" -Action 'check' -AppPath `"$AppPath`" -LogPath `"$LogPath`" -FlagPath `"$FlagPath`" -SnoozeMinutes `"$SnoozeMinutes`" -StartHour $StartHour -EndHour $EndHour"

    try {
        Unregister-ScheduledTask -TaskName $SnoozeTaskName -Confirm:$false -ErrorAction SilentlyContinue
        Register-ScheduledTask -TaskName $SnoozeTaskName -Trigger $Trigger -Action $TaskAction -Force | Out-Null
        Write-Log "Snooze scheduled for $ScheduledTime"
    } catch {
        Write-Log "ERROR scheduling snooze: $_"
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
        $DurationHours = $EndHour - $StartHour
        if ($DurationHours -le 0) { $DurationHours = 1 }

        $AtTime = "{0:00}:00" -f $StartHour
        $Trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday,Monday,Tuesday,Wednesday,Thursday -At $AtTime

        # New-ScheduledTaskTrigger has no direct -RepetitionInterval for -Weekly,
        # so build a throwaway trigger to get a Repetition object and reuse it.
        $RepetitionSource = New-ScheduledTaskTrigger -Once -At $AtTime `
            -RepetitionInterval (New-TimeSpan -Hours 1) `
            -RepetitionDuration (New-TimeSpan -Hours $DurationHours)
        $Trigger.Repetition = $RepetitionSource.Repetition

        $TaskAction = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ScriptDir\notification_manager.ps1`" -Action 'check' -AppPath `"$AppPath`" -LogPath `"$LogPath`" -FlagPath `"$FlagPath`" -SnoozeMinutes `"$SnoozeMinutes`" -StartHour $StartHour -EndHour $EndHour"
        $Settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopOnIdleEnd -ExecutionTimeLimit (New-TimeSpan -Hours 1) -MultipleInstances IgnoreNew

        Unregister-ScheduledTask -TaskName $MainTaskName -Confirm:$false -ErrorAction SilentlyContinue
        Register-ScheduledTask -TaskName $MainTaskName -Trigger $Trigger -Action $TaskAction -Settings $Settings `
            -Description "Hourly attendance reminder, auto-managed by the app. Do not edit manually." -Force | Out-Null

        Write-Log "Installed recurring task '$MainTaskName': $StartHour:00-$EndHour:00 hourly, Sun-Thu"
        Write-Host "Scheduled task installed successfully."
    } catch {
        Write-Log "ERROR installing scheduled task: $_"
        Write-Host "ERROR installing scheduled task: $_"
    }
}

function Uninstall-MainTask {
    try {
        Unregister-ScheduledTask -TaskName $MainTaskName -Confirm:$false -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $SnoozeTaskName -Confirm:$false -ErrorAction SilentlyContinue
        Write-Log "Uninstalled scheduled tasks '$MainTaskName' and '$SnoozeTaskName'"
        Write-Host "Scheduled tasks removed."
    } catch {
        Write-Log "ERROR uninstalling scheduled tasks: $_"
    }
}

# ============================================
# CHECK IF SHOULD SHOW NOTIFICATION
# ============================================
function Should-ShowNotification {
    # .NET DayOfWeek: Sunday=0 ... Saturday=6.
    # Egypt weekend = Friday(5) & Saturday(6).
    $DayOfWeek = (Get-Date).DayOfWeek.value__
    if ($DayOfWeek -eq 5 -or $DayOfWeek -eq 6) {
        Write-Log "Weekend - Skipping notification"
        return $false
    }

    $CurrentHour = (Get-Date).Hour
    if ($CurrentHour -lt $StartHour -or $CurrentHour -ge $EndHour) {
        Write-Log "Outside notification hours ($StartHour-$EndHour) - Skipping"
        return $false
    }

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
    }
    "snooze" {
        Write-Log "Manual snooze for $SnoozeMinutes minutes"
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
