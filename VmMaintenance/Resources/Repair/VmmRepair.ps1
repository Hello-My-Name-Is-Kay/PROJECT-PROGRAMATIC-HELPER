<#
.SYNOPSIS
    VmMaintenance REPAIR TOOLS - practical checks and fixes for a failed Windows upgrade on THIS host.
.DESCRIPTION
    One menu (or -Tool <name>) for the usual upgrade-failure fixes, for example 0x8007001F - 0x20006
    (SAFE_OS / REPLICATE_OC): read the Panther and Rollback logs, run SetupDiag, list filter drivers and the
    antivirus / EDR / backup agents, check free space and the setup leftovers, check and repair the component
    store (DISM) and system files (sfc), delete $WINDOWS.~BT / $WINDOWS.~WS, and run setup again from a local ISO
    with Dynamic Update disabled.

    READ-ONLY tools (any time, also in business hours; they write only their report under C:\Temp):
        Check      readiness: OS and edition, admin, free space on C:, pending restart, $WINDOWS.~BT / ~WS /
                   Windows.old sizes, Dynamic Update policy, setup running, local ISO / setup media found
        Logs       where the Panther / Rollback / NewOs logs are, the last errors in setuperr.log, and the drivers,
                   services and files setupact.log names around errors; CompatData blocks; -CopyLogs copies the logs
                   into the report folder
        SetupDiag  runs SetupDiag.exe (from C:\Temp, or -SetupDiagPath) and shows its result; SetupDiag reads the
                   logs and writes its result file into the report folder
        Filters    file system filter drivers (fltmc filters) with their kind (antivirus, backup, encryption...)
                   and vendor, and third-party boot/system drivers
        Agents     antivirus / EDR, backup, encryption and VDI agents: services, state, installed program and its
                   uninstall command
        Health     DISM /CheckHealth (with -Deep also /ScanHealth) and sfc /verifyonly: is anything damaged?
        All        Check + Logs + Filters + Agents + Health in one report

    CHANGE tools (only outside business hours: Mon-Fri 08:00-17:00 Lisbon is refused; weekends and weekday
    evenings are allowed; each one asks for a typed confirmation unless -Yes. Client OS: Windows 8 / 8.1 / 10 / 11
    are in the upgrade policy (to Windows 11 Enterprise) and allowed; an older one (Windows 7, Vista, XP) only
    with -AllowClientOs for a host you have orders for):
        Dism       DISM /Online /Cleanup-Image /RestoreHealth (-Source WIM:<path>\install.wim:<n> /LimitAccess)
        Sfc        sfc /scannow
        Cleanup    DISM /Online /Cleanup-Image /StartComponentCleanup (no /ResetBase)
        SetupClean deletes C:\$WINDOWS.~BT and C:\$WINDOWS.~WS (refused while setup runs or a restart is pending)
        Uninstall  runs the uninstall command of one agent listed by Agents (-Product <name>)
        Upgrade    setup.exe from a local ISO (C:\Temp) with /DynamicUpdate Disable; -ScanOnly = compatibility
                   scan only (/Compat ScanOnly)

    Take a snapshot before any change tool (vmm: snapshot points).

        powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmRepair.ps1
        powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmRepair.ps1 -Tool All -NoInteractive

    (Bypass applies to this one process only.) Run as administrator. -DryRun shows the commands a tool would run
    and runs none of them (any time).

    WRITES: the report in -OutDir (default C:\Temp\VmmRepair, must be under C:\Temp):
    VMMREPAIR_<HOST>_<time>.txt, and the same text on the clipboard (clip.exe; -NoClipboard to skip).
    The report holds this host's name, OS, agent and driver names: send it only to the people handling the upgrade.
    Compatible with Windows PowerShell 2.0 to 5.1 and PowerShell 7 (Server 2008 R2 to 2025).

    EXIT CODES
        0  done, nothing to act on
        1  done, findings to act on (listed and in the report)
        2  usage error (unknown tool, bad option, -OutDir not under C:\Temp)
        3  refused: business hours, client OS, not administrator, setup running or restart pending
        4  a tool failed (the message says which command and its exit code)
.PARAMETER Tool
    Check, Logs, SetupDiag, Filters, Agents, Health, All, Dism, Sfc, Cleanup, SetupClean, Uninstall, Upgrade.
    Empty = the menu.
.PARAMETER Yes
    No typed confirmation for change tools (the business-hours and client-OS rules still apply).
.PARAMETER DryRun
    Show what a tool would run; run nothing.
.PARAMETER Source
    DISM repair source, e.g. WIM:D:\sources\install.wim:2 (must be the SAME Windows version and build as this host).
.PARAMETER IsoPath
    ISO for Upgrade (default: the newest *.iso under C:\Temp).
.PARAMETER MediaPath
    Folder or drive with setup.exe (an extracted or already mounted ISO) instead of -IsoPath.
.PARAMETER ImageIndex
    install.wim index for Upgrade (default: the image that matches this host's edition and installation type).
.PARAMETER ScanOnly
    Upgrade runs the compatibility scan only.
.PARAMETER Product
    Uninstall: part of the agent's name as Agents lists it (must match one agent).
.PARAMETER SetupDiagPath
    SetupDiag.exe (default: searched under C:\Temp).
.PARAMETER Deep
    Health also runs DISM /ScanHealth (read-only, 5-20 minutes of CPU and disk).
.PARAMETER CopyLogs
    Logs also copies the setup logs into the report folder.
.PARAMETER AllowClientOs
    Change tools on a client OS outside the policy (Windows 7, Vista, XP): only with orders for this host.
    Windows 8 / 8.1 / 10 / 11 do not need it (policy 2026-12-09: they go to Windows 11 Enterprise).
.PARAMETER Override
    Change tool in business hours on a machine nobody is using (default: refused). Needs -OverrideReason, and a typed
    OVERRIDE <HOST> at a console (without a console also -Yes). Written into the report. vmm only sends it when
    Repair.AllowHoursOverride is on.
.PARAMETER OverrideReason
    Why the override is safe (who confirmed the machine is not in use), 10 characters or more.
.PARAMETER BusinessStart
    Business hours start, Lisbon time (default 08:00).
.PARAMETER BusinessEnd
    Business hours end (default 17:00).
.PARAMETER NoOffHoursWeekdays
    Weekday evenings count as business hours too (changes only at weekends).
.PARAMETER At
    The time to judge the rules at (UTC, yyyy-MM-ddTHH:mm:ssZ); for tests. Default: now.
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmRepair.ps1 -Tool Logs -CopyLogs
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmRepair.ps1 -Tool Upgrade -ScanOnly
#>
param(
    [string]$Tool = '',
    [switch]$Yes,
    [switch]$DryRun,
    [string]$Source = '',
    [string]$IsoPath = '',
    [string]$MediaPath = '',
    [int]$ImageIndex = 0,
    [switch]$ScanOnly,
    [string]$Product = '',
    [string]$SetupDiagPath = '',
    [switch]$Deep,
    [switch]$CopyLogs,
    [switch]$AllowClientOs,
    [switch]$Override,
    [string]$OverrideReason = '',
    [string]$BusinessStart = '08:00',
    [string]$BusinessEnd = '17:00',
    [switch]$NoOffHoursWeekdays,
    [string]$At = '',
    [string]$OutDir = 'C:\Temp\VmmRepair',
    [switch]$NoFile,
    [switch]$NoClipboard,
    [switch]$NoInteractive,
    [switch]$NoColor
)

$RepairVersion = '2.25.0'
$Script:Inv = [Globalization.CultureInfo]::InvariantCulture
$Script:Report = New-Object System.Collections.ArrayList
$Script:Summary = New-Object System.Collections.ArrayList
$Script:Findings = 0
$Script:Failed = 0
$Script:Refused = 0
$Script:Win = $env:SystemRoot; if (-not $Script:Win) { $Script:Win = 'C:\Windows' }
# 32-bit PowerShell on 64-bit Windows: System32 is redirected (no sfc.exe there); Sysnative is the real one
$Script:Sys = $Script:Win + '\System32'; if (Test-Path -LiteralPath ($Script:Win + '\Sysnative')) { $Script:Sys = $Script:Win + '\Sysnative' }

# ============================================================== output (screen + report)
function Say([string]$Text, [string]$Color) {
    [void]$Script:Report.Add($Text)
    if ($NoColor -or -not $Color) { Write-Host $Text } else { Write-Host $Text -ForegroundColor $Color }
}
function Info([string]$t) { Say $t 'Cyan' }
function Good([string]$t) { Say $t 'Green' }
function Warn([string]$t) { Say $t 'Yellow' }
function Bad([string]$t)  { Say $t 'Red' }
function Mute([string]$t) { Say $t 'DarkGray' }
function Plain([string]$t) { Say $t '' }
function Title([string]$t) { Say '' ''; Say (' == ' + $t + ' ' + ('=' * [Math]::Max(3, 70 - $t.Length))) 'Cyan' }
function Add-Summary([string]$Name, [string]$State, [string]$Text) {
    [void]$Script:Summary.Add((New-Object PSObject -Property @{ Tool = $Name; State = $State; Text = $Text }))
    if ($State -eq 'WARN') { $Script:Findings++ }
    if ($State -eq 'FAIL') { $Script:Failed++ }
    if ($State -eq 'REFUSED') { $Script:Refused++ }
}
function Protect-Text([string]$Text) {
    if (-not $Text) { return '' }
    $t = $Text
    $t = $t -replace '(?i)(password|pwd|passwd|secret|token|apikey|api_key|client_secret|/pid)\s*[=:]\s*[^;\s]+', '$1=***'
    $t = $t -replace '\b(?:\d{1,3}\.){3}\d{1,3}\b', '<ip>'
    $t = $t -replace '\b[\w\.-]+@[\w\.-]+\.\w+\b', '<email>'
    $t = $t -replace '[\r\n\t]+', ' '
    if ($t.Length -gt 300) { $t = $t.Substring(0, 300) + '...' }
    $t
}

# ============================================================== host facts
function JP([string]$A, [string]$B) { $A.TrimEnd('\') + '\' + $B.TrimStart('\') }   # Join-Path without a drive check (X: of media not mounted yet)
function Test-UnderTemp([string]$Path) {
    $p = "$Path".TrimEnd('\')
    $p -match '^(?i)C:\\Temp(\\[^\\/:*?"<>|]+)*$' -and $p -notmatch '\\\.\.(\\|$)'
}
function Get-Wmi([string]$Class, [string]$Filter) {
    # Get-WmiObject (PowerShell 2.0 to 5.1); Get-CimInstance where Get-WmiObject does not exist (PowerShell 7)
    $cim = -not (Get-Command Get-WmiObject -ErrorAction SilentlyContinue)
    if (-not $cim) {
        if ($Filter) { return Get-WmiObject -Class $Class -Filter $Filter -ErrorAction Stop }
        return Get-WmiObject -Class $Class -ErrorAction Stop
    }
    if ($Filter) { return Get-CimInstance -ClassName $Class -Filter $Filter -ErrorAction Stop }
    Get-CimInstance -ClassName $Class -ErrorAction Stop
}
function Get-HostInfo {
    $h = New-Object PSObject -Property @{ Name = $env:COMPUTERNAME; OS = ''; Build = ''; ProductType = 0; Edition = ''; Core = $false; Arch = '' }
    try {
        $o = @(Get-Wmi 'Win32_OperatingSystem')[0]
        $h.OS = ("$($o.Caption)" -replace '[^\x20-\x7E]', '').Trim(); $h.Build = "$($o.BuildNumber)"
        $h.ProductType = [int]$o.ProductType; $h.Arch = "$($o.OSArchitecture)"
    } catch { }
    try {
        $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        $h.Edition = "$($cv.EditionID)"
        $h.Core = ("$($cv.InstallationType)" -eq 'Server Core')
    } catch { }
    $h
}
function Test-Admin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}
function Test-PendingReboot {
    $why = @()
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $why += 'servicing (CBS)' }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $why += 'Windows Update' }
    try {
        $p = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction Stop).PendingFileRenameOperations
        if ($p) { $why += 'file rename operations' }
    } catch { }
    $why
}
function Get-SetupProcess {
    @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(?i)(SetupHost|SetupPrep|setup|SetupPlatform|WindowsUpdateBox)$' })
}
function Get-FolderGB([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return -1 }
    $s = 0
    foreach ($f in @(Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })) { $s += $f.Length }
    [Math]::Round($s / 1GB, 2)
}

# ============================================================== time window (Lisbon)
function Get-LisbonTime([DateTime]$Utc) {
    # Windows zone 'GMT Standard Time' = Lisbon / London; else the EU rule (UTC+1 from the last Sunday of March
    # 01:00 UTC to the last Sunday of October 01:00 UTC), which is the same thing
    try {
        $tz = [TimeZoneInfo]::FindSystemTimeZoneById('GMT Standard Time')
        return [TimeZoneInfo]::ConvertTimeFromUtc($Utc, $tz)
    } catch { }
    try {
        $tz = [TimeZoneInfo]::FindSystemTimeZoneById('Europe/Lisbon')
        return [TimeZoneInfo]::ConvertTimeFromUtc($Utc, $tz)
    } catch { }
    $y = $Utc.Year
    $m = New-Object DateTime $y, 3, 31, 1, 0, 0; for ($i = 0; $i -lt 7 -and $m.DayOfWeek -ne 'Sunday'; $i++) { $m = $m.AddDays(-1) }
    $o = New-Object DateTime $y, 10, 31, 1, 0, 0; for ($i = 0; $i -lt 7 -and $o.DayOfWeek -ne 'Sunday'; $i++) { $o = $o.AddDays(-1) }
    if ($Utc -ge $m -and $Utc -lt $o) { return $Utc.AddHours(1) }
    $Utc
}
function Get-Window {
    $utc = [DateTime]::UtcNow
    if ($At) { $utc = [DateTime]::Parse($At, $Script:Inv, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal) }
    $z = Get-LisbonTime $utc
    $s = [TimeSpan]::Parse($BusinessStart); $e = [TimeSpan]::Parse($BusinessEnd)
    $week = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday') -contains "$($z.DayOfWeek)"
    $inHours = $week -and $z.TimeOfDay -ge $s -and $z.TimeOfDay -lt $e
    $allowed = $true; $mode = 'Weekend'
    if ($week) { $mode = 'Evening'; if ($inHours) { $allowed = $false; $mode = 'Business hours' } elseif ($NoOffHoursWeekdays) { $allowed = $false } }
    $next = $z
    if (-not $allowed) {
        $next = $z.Date.AddHours($z.Hour).AddMinutes(15 * [Math]::Ceiling($z.Minute / 15.0))
        for ($i = 0; $i -lt 800; $i++) {
            $wk = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday') -contains "$($next.DayOfWeek)"
            $ih = $wk -and $next.TimeOfDay -ge $s -and $next.TimeOfDay -lt $e
            if (-not $wk -or (-not $ih -and -not $NoOffHoursWeekdays)) { break }
            $next = $next.AddMinutes(15)
        }
    }
    # France (Paris) follows the same EU summer-time rule one hour ahead of Lisbon
    New-Object PSObject -Property @{ Zone = $z; Allowed = $allowed; Mode = $mode; Next = $next; France = $z.AddHours(1); Local = $utc.ToLocalTime() }
}

# ============================================================== catalogue
$Script:Tools = @(
    @('Check', 'R', '1', 'Readiness: OS, free space, pending restart, setup leftovers, Dynamic Update, local ISO'),
    @('Logs', 'R', '2', 'Panther / Rollback logs: last errors, drivers, services and files named, CompatData blocks'),
    @('SetupDiag', 'R', '3', 'Run SetupDiag (Microsoft) on the setup logs and show its result'),
    @('Filters', 'R', '4', 'File system filter drivers (fltmc) and third-party boot drivers'),
    @('Agents', 'R', '5', 'Antivirus / EDR, backup, encryption, VDI agents: services and uninstall commands'),
    @('Health', 'R', '6', 'Component store and system files: DISM /CheckHealth, sfc /verifyonly'),
    @('All', 'R', 'A', 'Every read-only check above (except SetupDiag) in one report'),
    @('Dism', 'C', '7', 'DISM /RestoreHealth: repair the component store'),
    @('Sfc', 'C', '8', 'sfc /scannow: repair system files (after DISM)'),
    @('Cleanup', 'C', '9', 'DISM /StartComponentCleanup: free space in WinSxS'),
    @('SetupClean', 'C', 'B', 'Delete C:\$WINDOWS.~BT and C:\$WINDOWS.~WS (old setup files)'),
    @('Uninstall', 'C', 'U', 'Uninstall one agent listed by Agents (antivirus, backup...)'),
    @('Upgrade', 'C', 'G', 'Run setup from the local ISO with /DynamicUpdate Disable (or compatibility scan only)')
)
function Get-ToolRow([string]$Key) {
    foreach ($t in $Script:Tools) { if ($t[0] -eq $Key -or $t[2] -eq $Key) { return $t } }
    $null
}

# ============================================================== command runner
function Invoke-Exe([string]$Exe, [string[]]$Arguments, [switch]$Capture) {
    # Runs one program, shows the exact command, returns @{ Code; Out }. -DryRun: shows it only.
    $shown = $Exe + ' ' + ($Arguments -join ' ')
    if ($DryRun) { Warn ('  DRY RUN, not run: ' + $shown); return (New-Object PSObject -Property @{ Code = 0; Out = @(); Dry = $true }) }
    Mute ('  > ' + $shown)
    $out = @()
    $t0 = [DateTime]::UtcNow
    try {
        if ($Capture) { $out = @(& $Exe $Arguments 2>&1 | ForEach-Object { ("$_" -replace "`0", '').TrimEnd() } | Where-Object { $_ }) }
        else { & $Exe $Arguments }
        $code = $LASTEXITCODE
    } catch {
        Bad ('  Could not start ' + $Exe + ': ' + (Protect-Text $_.Exception.Message))
        return (New-Object PSObject -Property @{ Code = -1; Out = @('could not start ' + $Exe); Dry = $false })
    }
    Mute ('  exit code ' + $code + ' (0x' + ('{0:X8}' -f [int]$code) + ') after ' + [Math]::Round(([DateTime]::UtcNow - $t0).TotalMinutes, 1) + ' min')
    New-Object PSObject -Property @{ Code = $code; Out = $out; Dry = $false }
}
function Confirm-Change([string]$What, [string]$Word) {
    if ($Yes -or $DryRun) { return $true }
    if (-not (Test-Interactive)) { Bad ('  Refused: ' + $What + ' needs a typed confirmation; add -Yes to run it without a console.'); return $false }
    Warn ('  ' + $What)
    $a = "$(Read-Host ('  Type ' + $Word + ' to run it, anything else cancels'))".Trim()
    if ($a -ceq $Word) { return $true }
    Mute '  Cancelled, nothing changed.'
    $false
}
function Test-Interactive {
    if ($NoInteractive -or -not [Environment]::UserInteractive) { return $false }
    foreach ($a in [Environment]::GetCommandLineArgs()) { if ("$a" -match '^(?i)-noni') { return $false } }
    try { if ([Console]::IsInputRedirected) { return $false } } catch { }
    $true
}
function Test-ChangeGate([string]$Name) {
    # The work rules, in this order: business hours, client OS, administrator. $true = the change may run.
    $w = Get-Window
    $when = 'Lisbon ' + $w.Zone.ToString('ddd HH:mm', $Script:Inv) + ' / France ' + $w.France.ToString('HH:mm', $Script:Inv) + ' / this host ' + $w.Local.ToString('HH:mm', $Script:Inv)
    if (-not $w.Allowed -and $Override) {
        if ($OverrideReason.Trim().Length -lt 10) {
            Bad '  Refused: -Override needs -OverrideReason with 10 characters or more (who confirmed the machine is not in use).'
            Add-Summary $Name 'REFUSED' 'override without a reason'; return $false
        }
        Bad ('  BUSINESS HOURS OVERRIDE (' + $when + '): ' + $Name + ' changes this host while people may be using it.')
        Warn ('  Reason: ' + (Protect-Text $OverrideReason))
        if (-not $DryRun) {
            if (Test-Interactive) {
                $a = "$(Read-Host ('  Type OVERRIDE ' + $Script:HostInfo.Name + ' to go on, anything else cancels'))".Trim()
                if ($a -cne ('OVERRIDE ' + $Script:HostInfo.Name)) { Mute '  Cancelled, nothing changed.'; Add-Summary $Name 'SKIPPED' 'override not confirmed'; return $false }
            } elseif (-not $Yes) {
                Bad '  Refused: an override without a console needs -Yes as well.'
                Add-Summary $Name 'REFUSED' 'override not confirmed'; return $false
            }
        }
        Add-Summary $Name 'OVERRIDE' ('business hours, ' + $when + ', reason: ' + (Protect-Text $OverrideReason))
        $w.Allowed = $true
    }
    if (-not $w.Allowed) {
        Bad ('  Refused: ' + $Name + ' changes this host and it is ' + $w.Mode.ToLower() + ' in Lisbon (' + $w.Zone.ToString('ddd HH:mm', $Script:Inv) + '). Business hours allow read-only checks and staging into C:\Temp only.')
        Warn ('  Allowed from ' + $w.Next.ToString('ddd yyyy-MM-dd HH:mm', $Script:Inv) + ' Lisbon (' + $w.Next.AddHours(1).ToString('HH:mm', $Script:Inv) + ' France). Now: ' + $when + '. Read-only now: Check, Logs, SetupDiag, Filters, Agents, Health; -DryRun shows the commands.')
        Mute '  A machine nobody is using: -Override -OverrideReason ''who confirmed it'' (typed confirmation, written into the report).'
        Add-Summary $Name 'REFUSED' 'business hours'
        return $false
    }
    if ($DryRun) { return $true }
    if ($Script:HostInfo.ProductType -eq 1 -and -not (Test-ClientInPolicy $Script:HostInfo.OS) -and -not $AllowClientOs) {
        Bad ('  Refused: ' + $Script:HostInfo.OS + ' is a client OS outside the policy (Windows 8 / 8.1 / 10 go to Windows 11 Enterprise). Not touched without orders (then add -AllowClientOs).')
        Add-Summary $Name 'REFUSED' 'client OS'
        return $false
    }
    if ($Script:HostInfo.ProductType -eq 0) {
        Bad '  Refused: the OS type could not be read (WMI Win32_OperatingSystem), so a client OS cannot be ruled out. Fix WMI or run the change by hand.'
        Add-Summary $Name 'REFUSED' 'OS type unknown'
        return $false
    }
    if (-not (Test-Admin)) {
        Bad '  Refused: not running as administrator. Right-click PowerShell > Run as administrator, then run this script again.'
        Add-Summary $Name 'REFUSED' 'not administrator'
        return $false
    }
    Warn '  Before a change: an Azure snapshot of the OS disk (vmm snapshot points) or a backup you can restore.'
    $true
}

# ============================================================== read-only tools
function Invoke-Check {
    Title 'Check: upgrade readiness'
    $h = $Script:HostInfo
    $warn = 0
    Plain ('  Host     ' + $h.Name + ' | ' + $h.OS + ' | build ' + $h.Build + ' | edition ' + $h.Edition + $(if ($h.Core) { ' (Server Core)' } else { '' }) + ' | ' + $h.Arch)
    if ($h.ProductType -eq 1 -and -not (Test-ClientInPolicy $h.OS)) { Warn '  Client OS outside the policy: change tools refuse to run here without orders (-AllowClientOs).' }
    elseif ($h.ProductType -eq 1) { Plain '  Client OS in the policy: goal Windows 11 Enterprise (Windows 10 2004 or later, TPM 2.0, UEFI + Secure Boot).' }
    if (Test-Admin) { Good '  Admin    yes' } else { Warn '  Admin    NO: run as administrator, else $WINDOWS.~BT and some checks cannot be read'; $warn++ }
    try {
        $c = @(Get-Wmi 'Win32_LogicalDisk' "DeviceID='C:'")[0]
        $free = [Math]::Round([double]$c.FreeSpace / 1GB, 1); $size = [Math]::Round([double]$c.Size / 1GB, 1)
        if ($free -lt 20) { Bad ('  C: free  ' + $free + ' GB of ' + $size + ' GB: below the 20 GB an in-place upgrade needs. Free space (Cleanup, SetupClean) or extend the disk after hours.'); $warn++ }
        elseif ($free -lt 32) { Warn ('  C: free  ' + $free + ' GB of ' + $size + ' GB: enough for setup (20 GB), tight with SQL data or logs on C:') }
        else { Good ('  C: free  ' + $free + ' GB of ' + $size + ' GB') }
    } catch { Warn ('  C: free  not readable: ' + (Protect-Text $_.Exception.Message)); $warn++ }
    $pr = @(Test-PendingReboot)
    if ($pr.Count) { Warn ('  Restart  PENDING (' + ($pr -join ', ') + '): restart before setup, DISM or SetupClean.'); $warn++ } else { Good '  Restart  none pending' }
    $sp = @(Get-SetupProcess)
    if ($sp.Count) { Warn ('  Setup    RUNNING: ' + (($sp | ForEach-Object { $_.ProcessName }) -join ', ') + ' - wait for it or end it before running setup again.'); $warn++ } else { Good '  Setup    not running' }
    $sd = $env:SystemDrive; if (-not $sd) { $sd = 'C:' }
    foreach ($f in @(($sd + '\$WINDOWS.~BT'), ($sd + '\$WINDOWS.~WS'), ($sd + '\Windows.old'))) {
        $gb = Get-FolderGB $f
        if ($gb -lt 0) { Mute ('  ' + $f.PadRight(18) + ' not there') }
        else {
            $last = ''; try { $last = (Get-Item -LiteralPath $f -Force).LastWriteTime.ToString('yyyy-MM-dd HH:mm', $Script:Inv) } catch { }
            Warn ('  ' + $f.PadRight(18) + ' ' + $gb + ' GB, last change ' + $last + $(if ($f -match 'Windows\.old') { ' (previous Windows; Disk Cleanup removes it)' } else { ' (left by an earlier attempt: SetupClean after hours)' }))
            if ($f -notmatch 'Windows\.old') { $warn++ }
        }
    }
    if (Test-Path -LiteralPath ($sd + '\$WINDOWS.~BT\Sources\Rollback')) { Warn '  Rollback folder present: the last attempt rolled back (Logs reads it).' }
    $du = ''
    try { $du = "$((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' -ErrorAction Stop).DisableOSUpgrade)" } catch { }
    if ($du -eq '1') { Warn '  Policy   DisableOSUpgrade = 1 (Windows Update upgrades blocked by policy; setup from media still works)' }
    Mute '  Dynamic Update is turned off per run by setup.exe /DynamicUpdate Disable (Upgrade does that).'
    $media = @(Find-Media)
    if ($media.Count) { foreach ($m in $media) { Good ('  Media    ' + $m.Kind + ': ' + $m.Path) } }
    else { Warn '  Media    no ISO under C:\Temp and no mounted setup media: stage the ISO into C:\Temp first (vmm staging).'; $warn++ }
    if ($warn) { Add-Summary 'Check' 'WARN' ("$warn item(s) to act on") } else { Add-Summary 'Check' 'OK' 'ready' }
}
function Find-Media {
    $out = @()
    foreach ($d in @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        $r = "$($d.Root)"
        if ($r -and (Test-Path -LiteralPath (JP $r 'setup.exe')) -and ((Test-Path -LiteralPath (JP $r 'sources\install.wim')) -or (Test-Path -LiteralPath (JP $r 'sources\install.esd')))) {
            $out += New-Object PSObject -Property @{ Kind = 'mounted media'; Path = $r.TrimEnd('\') }
        }
    }
    if (Test-Path -LiteralPath 'C:\Temp') {
        $isos = @(Get-ChildItem -LiteralPath 'C:\Temp' -Recurse -Filter '*.iso' -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer } | Sort-Object LastWriteTime -Descending)
        foreach ($i in $isos) { $out += New-Object PSObject -Property @{ Kind = ('ISO ' + [Math]::Round($i.Length / 1GB, 1) + ' GB'); Path = $i.FullName } }
    }
    $out
}
function Get-SetupLogList {
    $sd = $env:SystemDrive; if (-not $sd) { $sd = 'C:' }
    $win = $env:SystemRoot; if (-not $win) { $win = 'C:\Windows' }
    @(
        @(($sd + '\$WINDOWS.~BT\Sources\Panther'), 'setup in the old Windows (downlevel)'),
        @(($sd + '\$WINDOWS.~BT\Sources\Rollback'), 'rollback (the attempt failed and Windows went back)'),
        @(($sd + '\$WINDOWS.~BT\Sources\SafeOS'), 'SafeOS phase'),
        @(($win + '\Panther\NewOs\Panther'), 'first boot of the new Windows'),
        @(($win + '\Panther'), 'setup / last completed setup'),
        @(($sd + '\$WINDOWS.~WS\Sources\Panther'), 'media-based setup files')
    )
}
function Read-Tail([string]$Path, [int]$Bytes) {
    try {
        $fs = New-Object IO.FileStream $Path, 'Open', 'Read', 'ReadWrite'
        try {
            if ($fs.Length -gt $Bytes) { [void]$fs.Seek(-$Bytes, 'End') }
            $sr = New-Object IO.StreamReader $fs
            $t = $sr.ReadToEnd()
        } finally { $fs.Close() }
        return @($t -split "`r?`n")
    } catch { return $null }
}
function Get-LogBlockers([string[]]$Lines) {
    # Names in error / failure lines: drivers (.sys, oemNN.inf), services, files. Returns objects Kind, Name, Count, Line.
    $seen = @{}
    foreach ($l in $Lines) {
        if ($l -notmatch '(?i)\b(error|fail|failed|fatal|block|cannot|unable|0x8\w{7}|0xC\w{7})\b') { continue }
        $hits = @()
        foreach ($m in [regex]::Matches($l, '(?i)\b[\w\-]+\.sys\b')) { $hits += ,@('Driver', $m.Value.ToLower()) }
        foreach ($m in [regex]::Matches($l, '(?i)\boem\d+\.inf\b')) { $hits += ,@('Driver package', $m.Value.ToLower()) }
        foreach ($m in [regex]::Matches($l, '(?i)\bservice[ :]+[''"]?([A-Za-z][\w\-\.]{2,40})')) { $hits += ,@('Service', $m.Groups[1].Value) }
        foreach ($m in [regex]::Matches($l, '(?i)\b[A-Z]:\\[^\s"'',;\]\[]+\.(dll|exe|sys|inf|cat|mui|xml|dat|wim|esd)\b')) { $hits += ,@('File', $m.Value) }
        foreach ($x in $hits) {
            $k = $x[0] + '|' + $x[1]
            if ($seen.ContainsKey($k)) { $seen[$k].Count++; $seen[$k].Line = $l }
            else { $seen[$k] = New-Object PSObject -Property @{ Kind = $x[0]; Name = $x[1]; Count = 1; Line = $l } }
        }
    }
    @($seen.Values | Sort-Object Count -Descending)
}
function Invoke-Logs {
    Title 'Logs: Panther, Rollback, SafeOS, NewOs'
    $found = 0; $warn = 0; $all = @()
    foreach ($p in Get-SetupLogList) {
        $dir = $p[0]
        if (-not (Test-Path -LiteralPath $dir)) { Mute ('  ' + $dir + '  not there'); continue }
        foreach ($n in @('setuperr.log', 'setupact.log')) {
            $f = JP $dir $n
            if (-not (Test-Path -LiteralPath $f)) { continue }
            $found++
            $it = Get-Item -LiteralPath $f -Force
            Info ('  ' + $f + '  (' + $p[1] + ', ' + [Math]::Round($it.Length / 1KB) + ' KB, ' + $it.LastWriteTime.ToString('yyyy-MM-dd HH:mm', $Script:Inv) + ')')
            $max = 262144; if ($n -eq 'setupact.log') { $max = 2097152 }
            $lines = Read-Tail $f $max
            if ($null -eq $lines) { Warn '    not readable (run as administrator)'; $warn++; continue }
            $err = @($lines | Where-Object { $_ -match '(?i)\b(Error|Fatal)\b' -and $_ -notmatch '(?i)swallowing|hwreqchk' })
            if ($n -eq 'setuperr.log') {
                if ($err.Count) {
                    $warn++
                    Warn ('    ' + $err.Count + ' error line(s); first and last:')
                    foreach ($e in @($err | Select-Object -First 3) + @($err | Select-Object -Last 5)) { Plain ('    ' + (Protect-Text $e)) }
                } else { Good '    no error lines' }
            }
            $all += $lines
        }
        foreach ($c in @(Get-ChildItem -LiteralPath $dir -Filter 'CompatData*.xml' -ErrorAction SilentlyContinue)) {
            try {
                $x = [xml](Get-Content -LiteralPath $c.FullName -ErrorAction Stop | Out-String)
                $blk = @()
                foreach ($node in @($x.SelectNodes('//*[@BlockMigration="True"]'))) {
                    $nm = "$($node.GetAttribute('Inf'))$($node.GetAttribute('Name'))"; if (-not $nm) { $nm = $node.Name }
                    $blk += ($node.Name + ' ' + $nm)
                }
                if ($blk.Count) { $warn++; Bad ('    ' + $c.Name + ': BLOCKS the upgrade: ' + (($blk | Select-Object -Unique) -join '; ')) }
            } catch { }
        }
        if (Test-Path -LiteralPath (JP $dir 'setupmem.dmp')) { Warn ('    setupmem.dmp present: setup crashed with a stop code (open it with WinDbg, !analyze -v).'); $warn++ }
    }
    if (-not $found) { Good '  No setup logs: no upgrade attempt left logs on this host (or they were cleaned).'; Add-Summary 'Logs' 'OK' 'no setup logs'; return }
    $b = @(Get-LogBlockers $all)
    if ($b.Count) {
        Info '  Named in error lines (most often first) - the blocking driver, service or file is usually one of these:'
        foreach ($x in @($b | Select-Object -First 12)) { Warn ('    ' + $x.Kind.PadRight(15) + $x.Name + '  (' + $x.Count + 'x)') ; Mute ('      ' + (Protect-Text $x.Line)) }
        $tp = @($b | Where-Object { $_.Kind -match 'Driver' -and $_.Name -match '^oem\d+\.inf$' })
        if ($tp.Count) { Mute '  oemNN.inf: pnputil /enum-drivers shows its provider; Filters and Agents show which agent installed it.' }
    } else { Good '  No driver, service or file named in the error lines.' }
    if ($CopyLogs -and -not $NoFile) {
        $dest = JP $OutDir ('Logs_' + $env:COMPUTERNAME + '_' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss'))
        [void](New-Item -ItemType Directory -Path $dest -Force)
        $i = 0
        foreach ($p in Get-SetupLogList) {
            $i++
            foreach ($n in @('setuperr.log', 'setupact.log', 'setupapi\setupapi.dev.log', 'CompatData*.xml')) {
                foreach ($f in @(Get-ChildItem -Path (JP $p[0] $n) -Force -ErrorAction SilentlyContinue)) {
                    try { Copy-Item -LiteralPath $f.FullName -Destination (JP $dest ("$i" + '_' + $f.Name)) -Force -ErrorAction Stop } catch { Mute ('  not copied: ' + $f.FullName) }
                }
            }
        }
        Good ('  Logs copied to ' + $dest + ' (prefix = folder number in the list above).')
    }
    if ($warn -or $b.Count) { Add-Summary 'Logs' 'WARN' ("$found log(s), " + $b.Count + ' name(s) in error lines') } else { Add-Summary 'Logs' 'OK' "$found log(s), no errors" }
}
function Invoke-SetupDiag {
    Title 'SetupDiag'
    $exe = $SetupDiagPath
    if (-not $exe) {
        foreach ($root in @('C:\Temp', (Split-Path -Parent $MyInvocation.ScriptName))) {
            if (-not $root -or -not (Test-Path -LiteralPath $root)) { continue }
            $f = @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'SetupDiag*.exe' -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer } | Select-Object -First 1)
            if ($f.Count) { $exe = $f[0].FullName; break }
        }
    }
    if (-not $exe -or -not (Test-Path -LiteralPath $exe)) {
        Warn '  SetupDiag.exe not found under C:\Temp. Download it on the laptop (Microsoft: https://go.microsoft.com/fwlink/?linkid=870142), stage it into C:\Temp, run again (or -SetupDiagPath).'
        Add-Summary 'SetupDiag' 'WARN' 'SetupDiag.exe not staged'; return
    }
    $dir = $OutDir; if ($NoFile) { $dir = JP $env:TEMP 'VmmRepair' }
    [void](New-Item -ItemType Directory -Path $dir -Force)
    $res = JP $dir ('SetupDiag_' + $env:COMPUTERNAME + '_' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss') + '.log')
    Mute '  SetupDiag reads the setup logs on this host (read-only); it writes its result file into the report folder.'
    $r = Invoke-Exe $exe @('/Output:' + $res, '/Format:Text') -Capture
    if ($r.Dry) { Add-Summary 'SetupDiag' 'OK' 'dry run'; return }
    if (Test-Path -LiteralPath $res) {
        $txt = @(Get-Content -LiteralPath $res -ErrorAction SilentlyContinue)
        foreach ($l in @($txt | Select-Object -First 40)) { Plain ('    ' + (Protect-Text $l)) }
        if (@($txt).Count -gt 40) { Mute ('    ... ' + (@($txt).Count - 40) + ' more line(s) in ' + $res) }
        $rule = @($txt | Where-Object { $_ -match '(?i)Matching Profile found|^\s*Name\s*[:=]' } | Select-Object -First 1)
        if ($rule.Count) { Add-Summary 'SetupDiag' 'WARN' ((Protect-Text $rule[0]).Trim()) } else { Add-Summary 'SetupDiag' 'OK' 'no matching rule' }
        Good ('  Result: ' + $res)
    } else {
        foreach ($l in @($r.Out | Select-Object -Last 15)) { Plain ('    ' + (Protect-Text $l)) }
        Bad ('  SetupDiag wrote no result file (exit ' + $r.Code + '). It needs .NET Framework 4.7.2+ and administrator rights.')
        Add-Summary 'SetupDiag' 'FAIL' ('exit ' + $r.Code)
    }
}
function Get-FilterKind([double]$Alt) {
    $bands = @(
        @(420000, 429999, 'filter'), @(400000, 409999, 'top'), @(360000, 389999, 'activity monitor'), @(340000, 349999, 'undelete'),
        @(320000, 329999, 'ANTIVIRUS'), @(300000, 309999, 'replication'), @(280000, 289999, 'CONTINUOUS BACKUP'),
        @(260000, 269999, 'content screener'), @(240000, 249999, 'quota'), @(220000, 229999, 'system recovery'),
        @(200000, 209999, 'cluster file system'), @(180000, 189999, 'HSM'), @(170000, 174999, 'imaging'), @(160000, 169999, 'compression'),
        @(140000, 149999, 'ENCRYPTION'), @(130000, 139999, 'virtualization'), @(120000, 129999, 'physical quota'), @(100000, 109999, 'open file'),
        @(80000, 89999, 'security enhancer'), @(60000, 69999, 'copy protection'), @(40000, 49999, 'bottom'), @(20000, 29999, 'system')
    )
    foreach ($b in $bands) { if ($Alt -ge $b[0] -and $Alt -le $b[1]) { return $b[2] } }
    'other'
}
function Get-DriverCompany([string]$Name, [string]$PathName) {
    $win = $env:SystemRoot; if (-not $win) { $win = 'C:\Windows' }
    $p = $PathName
    if ($p) { $p = $p -replace '^\\\?\?\\', '' -replace '^(?i)\\SystemRoot', $win -replace '^(?i)System32', ($win + '\System32') }
    if (-not $p -or -not (Test-Path -LiteralPath $p)) { $p = JP $win ('System32\drivers\' + $Name + '.sys') }
    if (-not (Test-Path -LiteralPath $p)) { return '' }
    try { return ("$((Get-Item -LiteralPath $p).VersionInfo.CompanyName)").Trim() } catch { return '' }
}
function ConvertFrom-Fltmc([string[]]$Lines) {
    $out = @()
    foreach ($l in $Lines) {
        if ($l -match '^\s*([A-Za-z0-9_\-\.]+)\s+(\d+)\s+(\d+(?:\.\d+)?)\s*(\d+)?\s*$') {
            $out += New-Object PSObject -Property @{ Name = $Matches[1]; Instances = [int]$Matches[2]; Altitude = [double]::Parse($Matches[3], $Script:Inv) }
        }
    }
    $out
}
function Invoke-Filters {
    Title 'Filters: file system filter drivers and third-party boot drivers'
    $fl = JP $Script:Sys 'fltMC.exe'
    $third = 0
    if (-not (Test-Path -LiteralPath $fl)) { Warn '  fltMC.exe not found.'; Add-Summary 'Filters' 'WARN' 'fltmc missing'; return }
    $raw = @(& $fl 'filters' 2>&1 | ForEach-Object { "$_" })
    if ($LASTEXITCODE -ne 0) { Warn ('  fltmc filters failed (exit ' + $LASTEXITCODE + '): ' + (Protect-Text ($raw -join ' ')) + ' - run as administrator.'); Add-Summary 'Filters' 'WARN' 'not administrator'; return }
    $rows = @(ConvertFrom-Fltmc $raw)
    Info ('  ' + 'Filter'.PadRight(22) + 'Altitude'.PadRight(12) + 'Kind'.PadRight(20) + 'Vendor')
    foreach ($r in @($rows | Sort-Object Altitude -Descending)) {
        $co = Get-DriverCompany $r.Name ''
        $kind = Get-FilterKind $r.Altitude
        $line = '  ' + $r.Name.PadRight(22) + ("$($r.Altitude)").PadRight(12) + $kind.PadRight(20) + $co
        if ($co -match '(?i)Microsoft') { Mute $line } else { Warn $line; $third++ }
    }
    if ($third) { Warn ('  ' + $third + ' third-party filter(s): antivirus/EDR, backup and encryption filters are the usual cause of 0xC1900101 and SAFE_OS failures. Pause or uninstall their agent for the upgrade (Agents, Uninstall).') }
    else { Good '  Only Microsoft filters.' }
    try {
        $drv = @(Get-Wmi 'Win32_SystemDriver' | Where-Object { ($_.StartMode -eq 'Boot' -or $_.StartMode -eq 'System') })
        $tp = @()
        foreach ($d in $drv) { $co = Get-DriverCompany $d.Name "$($d.PathName)"; if ($co -and $co -notmatch '(?i)Microsoft') { $tp += New-Object PSObject -Property @{ Name = $d.Name; Co = $co; State = $d.State; Path = "$($d.PathName)" } } }
        if ($tp.Count) {
            Info '  Third-party boot/system drivers (load before Windows is up; setup must carry them over):'
            foreach ($t in $tp) { Warn ('    ' + $t.Name.PadRight(20) + $t.State.PadRight(9) + $t.Co) }
            $third += $tp.Count
        }
    } catch { Mute ('  boot drivers not readable: ' + (Protect-Text $_.Exception.Message)) }
    if ($third) { Add-Summary 'Filters' 'WARN' ("$third third-party filter/boot driver(s)") } else { Add-Summary 'Filters' 'OK' 'Microsoft only' }
}
$Script:AgentPatterns = @(
    @('Antivirus/EDR', '(?i)CrowdStrike|Falcon Sensor|^CSAgent$|SentinelOne|Sentinel Agent|Sophos|McAfee|Trellix|Symantec Endpoint|Endpoint Protection|Trend Micro|Deep Security|Apex One|\bESET\b|Kaspersky|Bitdefender|Carbon Black|Cylance|Cortex XDR|\bTraps\b|Malwarebytes|Webroot|Panda (Endpoint|Adaptive)|F-Secure|WithSecure|Defender for Endpoint|^Sense$|Cybereason|Elastic Agent|Tanium'),
    @('Backup', '(?i)Veeam|Commvault|Acronis|Veritas|Backup Exec|NetBackup|Arcserve|Rubrik|Cohesity|Datto|Recovery Services Agent|^obengine$|Data Protection Manager|DPM Agent|Altaro|NAKIVO|Druva|Unitrends|Zerto|Double-Take|Carbonite|Cobian|Iperius'),
    @('Encryption', '(?i)SafeGuard|Drive Encryption|PGP|Symantec Encryption|Check Point Endpoint|DiskCryptor|VeraCrypt|Endpoint Encryption'),
    @('VDI/Agent', '(?i)Citrix|Virtual Delivery Agent|VMware Horizon|App Volumes|FSLogix|Ivanti|AppSense|Qualys|Zabbix|Lansweeper|Rapid7|Nessus|Tenable')
)
function Get-AgentCategory([string]$Text) {
    foreach ($p in $Script:AgentPatterns) { if ($Text -match $p[1]) { return $p[0] } }
    ''
}
function Get-Agents {
    $list = @()
    $keys = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall')
    foreach ($k in $keys) {
        foreach ($s in @(Get-ChildItem -LiteralPath $k -ErrorAction SilentlyContinue)) {
            $p = $null; try { $p = Get-ItemProperty -LiteralPath $s.PSPath -ErrorAction Stop } catch { continue }
            $n = "$($p.DisplayName)"; if (-not $n) { continue }
            $cat = Get-AgentCategory ($n + ' ' + "$($p.Publisher)")
            if (-not $cat) { continue }
            $un = "$($p.QuietUninstallString)"; $quiet = $true
            if (-not $un) { $un = "$($p.UninstallString)"; $quiet = $false }
            if ($un -match '(?i)msiexec(\.exe)?\s+/[IX]\s*(\{[0-9A-F\-]+\})') { $un = 'MsiExec.exe /X' + $Matches[2] + ' /qn /norestart'; $quiet = $true }
            $list += New-Object PSObject -Property @{ Category = $cat; Name = $n; Version = "$($p.DisplayVersion)"; Publisher = "$($p.Publisher)"; Uninstall = $un; Quiet = $quiet; Services = '' }
        }
    }
    $svc = @()
    try { $svc = @(Get-Wmi 'Win32_Service' | Where-Object { Get-AgentCategory ("$($_.Name) $($_.DisplayName) $($_.PathName)") }) } catch { }
    foreach ($s in $svc) {
        $cat = Get-AgentCategory ("$($s.Name) $($s.DisplayName) $($s.PathName)")
        $hit = $null
        foreach ($a in $list) { if ($a.Category -eq $cat -and ("$($s.DisplayName) $($s.PathName)" -match [regex]::Escape(($a.Name -split '\s+')[0]))) { $hit = $a; break } }
        $txt = $s.Name + ' (' + $s.State + ', ' + $s.StartMode + ')'
        if ($hit) { if ($hit.Services) { $hit.Services += '; ' }; $hit.Services += $txt }
        else { $list += New-Object PSObject -Property @{ Category = $cat; Name = "$($s.DisplayName)"; Version = ''; Publisher = ''; Uninstall = ''; Quiet = $false; Services = $txt } }
    }
    @($list | Sort-Object Category, Name)
}
function Invoke-Agents {
    Title 'Agents: antivirus / EDR, backup, encryption, VDI'
    $a = @(Get-Agents)
    $Script:AgentList = $a
    if (-not $a.Count) { Good '  None of the known agents found (Windows Defender is not counted: setup handles it).'; Add-Summary 'Agents' 'OK' 'none'; return }
    $i = 0
    foreach ($x in $a) {
        $i++
        $line = ('  [' + $i + '] ' + $x.Category.PadRight(14) + $x.Name + $(if ($x.Version) { ' ' + $x.Version } else { '' }))
        if ($x.Category -match 'Antivirus|Backup|Encryption') { Warn $line } else { Plain $line }
        if ($x.Services) { Mute ('        services: ' + $x.Services) }
        if ($x.Uninstall) { Mute ('        uninstall: ' + (Protect-Text $x.Uninstall) + $(if (-not $x.Quiet) { '  (interactive)' } else { '' })) }
    }
    $risk = @($a | Where-Object { $_.Category -match 'Antivirus|Backup|Encryption' }).Count
    Mute '  Microsoft: antivirus, backup and encryption filter drivers are a common cause of SAFE_OS and second-boot failures. Pause or uninstall them for the upgrade (with their owner''s OK; EDR tamper protection needs a maintenance token), reinstall afterwards.'
    if ($risk) { Add-Summary 'Agents' 'WARN' ("$risk antivirus/backup/encryption agent(s)") } else { Add-Summary 'Agents' 'OK' "$($a.Count) other agent(s)" }
}
function Get-SfcSummary {
    $win = $env:SystemRoot; if (-not $win) { $win = 'C:\Windows' }
    $l = Read-Tail (JP $win 'Logs\CBS\CBS.log') 4194304
    if ($null -eq $l) { return '' }
    $sr = @($l | Where-Object { $_ -match '\[SR\]' })
    $bad = @($sr | Where-Object { $_ -match '(?i)Cannot repair' }).Count
    $fixed = @($sr | Where-Object { $_ -match '(?i)Repaired file|Repairing corrupted file' }).Count
    $corrupt = @($sr | Where-Object { $_ -match '(?i)corrupt|hash mismatch' }).Count
    ('CBS.log [SR]: ' + $corrupt + ' corrupt, ' + $fixed + ' repaired, ' + $bad + ' cannot repair')
}
function Invoke-Health {
    Title 'Health: component store and system files (read-only)'
    $dism = JP $Script:Sys 'dism.exe'
    $sfc = JP $Script:Sys 'sfc.exe'
    $warn = 0
    $r = Invoke-Exe $dism @('/English', '/Online', '/Cleanup-Image', '/CheckHealth') -Capture
    if (-not $r.Dry) {
        $t = ($r.Out -join ' ')
        if ($t -match '(?i)No component store corruption detected') { Good '  DISM CheckHealth: no corruption flagged.' }
        elseif ($t -match '(?i)repairable') { Bad '  DISM CheckHealth: the component store is damaged and repairable: run Dism (RestoreHealth) after hours, then Sfc.'; $warn++ }
        elseif ($t -match '(?i)not repairable') { Bad '  DISM CheckHealth: damaged and NOT repairable online: repair from matching media (-Source) or rebuild.'; $warn++ }
        else { Warn ('  DISM CheckHealth exit ' + $r.Code + ': ' + (Protect-Text (($r.Out | Select-Object -Last 3) -join ' '))); $warn++ }
    }
    if ($Deep) {
        Mute '  ScanHealth reads the whole component store (5-20 minutes, CPU and disk).'
        $r = Invoke-Exe $dism @('/English', '/Online', '/Cleanup-Image', '/ScanHealth') -Capture
        if (-not $r.Dry) {
            $t = ($r.Out -join ' ')
            if ($t -match '(?i)No component store corruption detected') { Good '  DISM ScanHealth: no corruption.' }
            else { Bad ('  DISM ScanHealth: ' + (Protect-Text (($r.Out | Select-Object -Last 3) -join ' '))); $warn++ }
        }
    }
    $r = Invoke-Exe $sfc @('/verifyonly') -Capture
    if (-not $r.Dry) {
        $t = ($r.Out -join ' ') -replace '\s+', ' '
        if ($t -match '(?i)did not find any integrity violations') { Good '  sfc /verifyonly: no integrity violations.' }
        elseif ($t -match '(?i)found integrity violations') { Bad '  sfc /verifyonly: integrity violations: run Dism then Sfc after hours.'; $warn++ }
        else { Warn ('  sfc /verifyonly exit ' + $r.Code + ' (text in this OS language). ' + (Get-SfcSummary)) }
    }
    if ($warn) { Add-Summary 'Health' 'WARN' "$warn problem(s)" } else { Add-Summary 'Health' 'OK' 'no corruption found' }
}

# ============================================================== change tools
function Invoke-Dism {
    Title 'Dism: repair the component store (RestoreHealth)'
    if (-not (Test-ChangeGate 'Dism')) { return }
    if (@(Test-PendingReboot).Count) { Warn '  A restart is pending: DISM may fail with 0x800F082F. Restart first if it does.' }
    $a = @('/English', '/Online', '/Cleanup-Image', '/RestoreHealth')
    if ($Source) { $a += ('/Source:' + $Source); $a += '/LimitAccess'; Mute '  Source must be the SAME version and build as this host (not the target ISO of the upgrade).' }
    else { Mute '  No -Source: DISM downloads the files from Windows Update (or the WSUS/source set by policy).' }
    if (-not (Confirm-Change 'DISM /RestoreHealth repairs the component store (10-60 minutes).' 'DISM')) { Add-Summary 'Dism' 'SKIPPED' 'not confirmed'; return }
    $r = Invoke-Exe (JP $Script:Sys 'dism.exe') $a
    if ($r.Dry) { Add-Summary 'Dism' 'OK' 'dry run'; return }
    if ($r.Code -eq 0) { Good '  RestoreHealth finished: the component store is repaired. Next: Sfc.'; Add-Summary 'Dism' 'OK' 'repaired' }
    elseif ($r.Code -eq -2146498529) { Bad '  0x800F081F: source files not found. Give -Source WIM:<media>\sources\install.wim:<index> from media of the SAME build, or allow Windows Update.'; Add-Summary 'Dism' 'FAIL' '0x800F081F source not found' }
    else { Bad ('  DISM failed, exit ' + $r.Code + ': read C:\Windows\Logs\DISM\dism.log (last lines).'); Add-Summary 'Dism' 'FAIL' ('exit ' + $r.Code) }
}
function Invoke-Sfc {
    Title 'Sfc: repair system files (scannow)'
    if (-not (Test-ChangeGate 'Sfc')) { return }
    if (-not (Confirm-Change 'sfc /scannow checks and repairs protected system files (10-30 minutes). Run Dism first when the store is damaged.' 'SFC')) { Add-Summary 'Sfc' 'SKIPPED' 'not confirmed'; return }
    $r = Invoke-Exe (JP $Script:Sys 'sfc.exe') @('/scannow')
    if ($r.Dry) { Add-Summary 'Sfc' 'OK' 'dry run'; return }
    $s = Get-SfcSummary
    Plain ('  ' + $s)
    if ($s -match ' [1-9]\d* cannot repair') { Bad '  Some files could not be repaired: run Dism (RestoreHealth), restart, run Sfc again.'; Add-Summary 'Sfc' 'WARN' $s }
    elseif ($r.Code -ne 0) { Warn ('  sfc exit ' + $r.Code + '. ' + $s); Add-Summary 'Sfc' 'WARN' ('exit ' + $r.Code) }
    else { Good '  sfc finished. Restart if it repaired files.'; Add-Summary 'Sfc' 'OK' $s }
}
function Invoke-Cleanup {
    Title 'Cleanup: component store cleanup'
    if (-not (Test-ChangeGate 'Cleanup')) { return }
    if (-not (Confirm-Change 'DISM /StartComponentCleanup removes superseded components (no /ResetBase: installed updates can still be removed).' 'CLEANUP')) { Add-Summary 'Cleanup' 'SKIPPED' 'not confirmed'; return }
    $r = Invoke-Exe (JP $Script:Sys 'dism.exe') @('/English', '/Online', '/Cleanup-Image', '/StartComponentCleanup')
    if ($r.Dry) { Add-Summary 'Cleanup' 'OK' 'dry run'; return }
    if ($r.Code -eq 0) { Good '  Component cleanup done.'; Add-Summary 'Cleanup' 'OK' 'done' } else { Bad ('  DISM cleanup failed, exit ' + $r.Code + ' (C:\Windows\Logs\DISM\dism.log).'); Add-Summary 'Cleanup' 'FAIL' ('exit ' + $r.Code) }
}
function Invoke-SetupClean {
    Title 'SetupClean: delete $WINDOWS.~BT and $WINDOWS.~WS'
    if (-not (Test-ChangeGate 'SetupClean')) { return }
    $sp = @(Get-SetupProcess)
    if ($sp.Count -and -not $DryRun) { Bad ('  Refused: setup is running (' + (($sp | ForEach-Object { $_.ProcessName }) -join ', ') + '). Wait for it to end.'); Add-Summary 'SetupClean' 'REFUSED' 'setup running'; return }
    if (@(Test-PendingReboot).Count -and -not $DryRun) { Bad '  Refused: a restart is pending (a rollback or cleanup may still need these files). Restart, then run SetupClean again.'; Add-Summary 'SetupClean' 'REFUSED' 'restart pending'; return }
    $sd = $env:SystemDrive; if (-not $sd) { $sd = 'C:' }
    $todo = @()
    foreach ($f in @(($sd + '\$WINDOWS.~BT'), ($sd + '\$WINDOWS.~WS'))) { $gb = Get-FolderGB $f; if ($gb -ge 0) { $todo += $f; Plain ('  ' + $f + '  ' + $gb + ' GB') } }
    if (-not $todo.Count) { Good '  Nothing to delete.'; Add-Summary 'SetupClean' 'OK' 'nothing there'; return }
    if (-not (Confirm-Change ('Delete ' + ($todo -join ' and ') + ' (setup files and logs of earlier attempts; run Logs -CopyLogs first to keep the logs).') 'DELETE')) { Add-Summary 'SetupClean' 'SKIPPED' 'not confirmed'; return }
    $left = 0
    foreach ($f in $todo) {
        [void](Invoke-Exe 'takeown.exe' @('/F', $f, '/R', '/A') -Capture)
        [void](Invoke-Exe 'icacls.exe' @($f, '/grant', '*S-1-5-32-544:F', '/T', '/C', '/Q') -Capture)
        [void](Invoke-Exe 'cmd.exe' @('/c', 'rd', '/s', '/q', ('"' + $f + '"')) -Capture)
        if (-not $DryRun -and (Test-Path -LiteralPath $f)) { Bad ('  ' + $f + ' is still there (files in use): restart and run SetupClean again.'); $left++ } elseif (-not $DryRun) { Good ('  ' + $f + ' deleted.') }
    }
    if ($left) { Add-Summary 'SetupClean' 'FAIL' "$left folder(s) left" } else { Add-Summary 'SetupClean' 'OK' 'deleted' }
}
function Invoke-Uninstall {
    Title 'Uninstall: one agent'
    if (-not (Test-ChangeGate 'Uninstall')) { return }
    $a = @(Get-Agents | Where-Object { $_.Uninstall })
    if (-not $a.Count) { Good '  No agent with an uninstall command found.'; Add-Summary 'Uninstall' 'OK' 'nothing to uninstall'; return }
    $pick = @()
    if ($Product) { $pick = @($a | Where-Object { $_.Name -like ('*' + $Product + '*') }) }
    elseif (Test-Interactive) {
        $i = 0; foreach ($x in $a) { $i++; Plain ('  [' + $i + '] ' + $x.Category.PadRight(14) + $x.Name + ' ' + $x.Version) }
        $n = "$(Read-Host '  Number to uninstall (Enter = cancel)')".Trim()
        if ($n -match '^\d+$' -and [int]$n -ge 1 -and [int]$n -le $a.Count) { $pick = @($a[[int]$n - 1]) }
    } else { Bad '  Give -Product <part of the name> (Agents lists them).'; Add-Summary 'Uninstall' 'FAIL' 'no -Product'; return }
    if ($pick.Count -ne 1) { Bad ('  ' + $pick.Count + ' agent(s) match: name exactly one (Agents lists them).'); Add-Summary 'Uninstall' 'FAIL' 'not one match'; return }
    $x = $pick[0]
    Warn ('  ' + $x.Name + ' ' + $x.Version + ' (' + $x.Category + ')')
    Plain ('  Command: ' + (Protect-Text $x.Uninstall))
    Mute '  Ask the owner of this agent first. EDR / antivirus with tamper protection needs a maintenance token or console removal; reinstall it after the upgrade.'
    if (-not (Confirm-Change ('Uninstall ' + $x.Name + '.') 'UNINSTALL')) { Add-Summary 'Uninstall' 'SKIPPED' 'not confirmed'; return }
    $r = Invoke-Exe 'cmd.exe' @('/c', $x.Uninstall) -Capture
    if ($r.Dry) { Add-Summary 'Uninstall' 'OK' 'dry run'; return }
    if ($r.Code -eq 0 -or $r.Code -eq 3010 -or $r.Code -eq 1641) { Good ('  Uninstalled (exit ' + $r.Code + $(if ($r.Code -ne 0) { ', restart needed' } else { '' }) + ').'); Add-Summary 'Uninstall' 'OK' $x.Name }
    else { Bad ('  Uninstall failed, exit ' + $r.Code + ': ' + (Protect-Text (($r.Out | Select-Object -Last 3) -join ' '))); Add-Summary 'Uninstall' 'FAIL' ('exit ' + $r.Code) }
}
function Get-WimImages([string]$Wim) {
    $out = @()
    $r = @(& (JP $Script:Sys 'dism.exe') '/English' '/Get-WimInfo' ('/WimFile:' + $Wim) 2>&1 | ForEach-Object { "$_" })
    $cur = $null
    foreach ($l in $r) {
        if ($l -match '^\s*Index\s*:\s*(\d+)') { $cur = New-Object PSObject -Property @{ Index = [int]$Matches[1]; Name = '' }; $out += $cur }
        elseif ($cur -and $l -match '^\s*Name\s*:\s*(.+)$') { $cur.Name = $Matches[1].Trim() }
    }
    $out
}
function Test-ClientInPolicy([string]$Os) {
    # Client OS the upgrade policy covers (2026-12-09): Windows 8, 8.1, 10 and 11 (to Windows 11 Enterprise)
    [bool]("$Os" -match '(?i)Windows (8|8\.1|10|11)\b')
}
function Select-WimImage($Images, $HostInfo) {
    # Same edition and installation type as this host. Server: Standard / Datacenter, Desktop Experience or Core.
    # Client: Pro / Enterprise / Education (the move to Enterprise is an edition change after the upgrade).
    if ("$($HostInfo.OS)" -notmatch '(?i)Server') {
        $ce = 'Pro'
        if ("$($HostInfo.Edition) $($HostInfo.OS)" -match '(?i)Enterprise') { $ce = 'Enterprise' }
        elseif ("$($HostInfo.Edition) $($HostInfo.OS)" -match '(?i)Education') { $ce = 'Education' }
        foreach ($i in $Images) { if ($i.Name -match ('(?i)^Windows \d+(\.\d)? ' + $ce + '$')) { return $i } }
        return $null
    }
    $ed = 'Standard'; if ("$($HostInfo.Edition) $($HostInfo.OS)" -match '(?i)Datacenter') { $ed = 'Datacenter' }
    foreach ($i in $Images) {
        $desk = $i.Name -match '(?i)Desktop Experience'
        if ($i.Name -match ('(?i)' + $ed) -and ($desk -ne [bool]$HostInfo.Core)) { return $i }
    }
    $null
}
function Invoke-Upgrade {
    $mode = 'run setup again'; if ($ScanOnly) { $mode = 'compatibility scan only' }
    Title ('Upgrade: ' + $mode + ' from local media, Dynamic Update disabled')
    if (-not (Test-ChangeGate 'Upgrade')) { return }
    if (-not $DryRun) {
        if (@(Get-SetupProcess).Count) { Bad '  Refused: setup is already running.'; Add-Summary 'Upgrade' 'REFUSED' 'setup running'; return }
        if (@(Test-PendingReboot).Count) { Bad '  Refused: a restart is pending. Restart, then run Upgrade again.'; Add-Summary 'Upgrade' 'REFUSED' 'restart pending'; return }
    }
    $root = $MediaPath
    if (-not $root) {
        $iso = $IsoPath
        if (-not $iso) {
            $m = @(Find-Media)
            $mounted = @($m | Where-Object { $_.Kind -eq 'mounted media' })
            if ($mounted.Count) { $root = $mounted[0].Path }
            else { $isoM = @($m | Where-Object { $_.Kind -like 'ISO*' }); if ($isoM.Count) { $iso = $isoM[0].Path } }
        }
        if (-not $root -and $iso) {
            if ($DryRun) { Warn ('  DRY RUN, not run: Mount-DiskImage -ImagePath ' + $iso); $root = 'X:' }
            elseif (-not (Get-Command Mount-DiskImage -ErrorAction SilentlyContinue)) { Bad '  Mount-DiskImage is not on this OS (Server 2008 R2): extract the ISO into C:\Temp\<folder> and give -MediaPath.'; Add-Summary 'Upgrade' 'FAIL' 'cannot mount'; return }
            else {
                try {
                    $img = Mount-DiskImage -ImagePath $iso -PassThru -ErrorAction Stop
                    $vol = $img | Get-Volume -ErrorAction Stop
                    $root = "$($vol.DriveLetter):"
                    Good ('  Mounted ' + $iso + ' as ' + $root)
                } catch { Bad ('  Could not mount ' + $iso + ': ' + (Protect-Text $_.Exception.Message)); Add-Summary 'Upgrade' 'FAIL' 'mount failed'; return }
            }
        }
    }
    if (-not $root) { Bad '  No setup media: stage the Windows ISO of the next hop into C:\Temp (vmm staging), or give -IsoPath / -MediaPath.'; Add-Summary 'Upgrade' 'FAIL' 'no media'; return }
    $setup = JP $root 'setup.exe'
    if (-not $DryRun -and -not (Test-Path -LiteralPath $setup)) { Bad ('  ' + $setup + ' not found.'); Add-Summary 'Upgrade' 'FAIL' 'no setup.exe'; return }
    $idx = $ImageIndex
    if (-not $idx -and -not $DryRun) {
        $wim = JP $root 'sources\install.wim'; if (-not (Test-Path -LiteralPath $wim)) { $wim = JP $root 'sources\install.esd' }
        $imgs = @(Get-WimImages $wim)
        foreach ($i in $imgs) { Mute ('  image ' + $i.Index + ': ' + $i.Name) }
        $sel = Select-WimImage $imgs $Script:HostInfo
        if ($sel) { $idx = $sel.Index; Good ('  Image ' + $idx + ' (' + $sel.Name + ') matches this host''s edition and installation type.') }
        else { Bad '  No image matches this host''s edition: give -ImageIndex (the list is above).'; Add-Summary 'Upgrade' 'FAIL' 'no matching image'; return }
    }
    $logs = JP $OutDir 'SetupLogs'
    $a = @('/auto', 'upgrade', '/dynamicupdate', 'disable', '/quiet', '/eula', 'accept')
    if ($idx) { $a += @('/imageindex', "$idx") }
    if ($ScanOnly) { $a += @('/compat', 'scanonly') } else { $a += @('/compat', 'ignorewarning') }
    if (-not $NoFile) { $a += @('/copylogs', $logs) }
    $what = 'setup.exe ' + $mode + ' with /DynamicUpdate Disable. The upgrade restarts this host several times (30-90 minutes); a failure rolls back.'
    if ($ScanOnly) { $what = 'setup.exe compatibility scan only (no OS change; uses ~10 GB in $WINDOWS.~BT, 10-30 minutes).' }
    $word = 'UPGRADE'; if ($ScanOnly) { $word = 'SCAN' }
    if (-not (Confirm-Change $what $word)) { Add-Summary 'Upgrade' 'SKIPPED' 'not confirmed'; return }
    $r = Invoke-Exe $setup $a
    if ($r.Dry) { Add-Summary 'Upgrade' 'OK' 'dry run'; return }
    $hex = '0x' + ('{0:X8}' -f [int]$r.Code)
    if ($ScanOnly) {
        switch ($hex) {
            '0xC1900210' { Good '  Compatibility scan: no issues. Run Upgrade (without -ScanOnly) after hours.'; Add-Summary 'Upgrade' 'OK' 'scan: no issues' }
            '0xC1900208' { Bad '  Compatibility scan: an app or driver blocks the upgrade. Run Logs (CompatData) to see which.'; Add-Summary 'Upgrade' 'WARN' 'scan: blocked by app/driver' }
            '0xC1900204' { Bad '  Compatibility scan: the migration choice is not possible (edition, language or architecture of the media).'; Add-Summary 'Upgrade' 'WARN' 'scan: wrong media' }
            '0xC1900200' { Bad '  Compatibility scan: the host does not meet the minimum requirements.'; Add-Summary 'Upgrade' 'WARN' 'scan: requirements' }
            default { Warn ('  Compatibility scan ended with ' + $hex + ': run VmmWinErrorScan.ps1 or Logs.'); Add-Summary 'Upgrade' 'WARN' ('scan: ' + $hex) }
        }
    } elseif ($r.Code -eq 0) { Good '  Setup started; the host restarts by itself. After it is back: vmm Verify step, VmmWinErrorScan.ps1 if it rolled back.'; Add-Summary 'Upgrade' 'OK' 'setup started' }
    else { Bad ('  Setup ended with ' + $hex + ': run VmmWinErrorScan.ps1 for the case report, Logs for the driver/file.'); Add-Summary 'Upgrade' 'FAIL' $hex }
}

# ============================================================== menu, report, main
function Invoke-Tool([string]$Name) {
    switch ($Name) {
        'Check' { Invoke-Check }
        'Logs' { Invoke-Logs }
        'SetupDiag' { Invoke-SetupDiag }
        'Filters' { Invoke-Filters }
        'Agents' { Invoke-Agents }
        'Health' { Invoke-Health }
        'All' { Invoke-Check; Invoke-Logs; Invoke-Filters; Invoke-Agents; Invoke-Health }
        'Dism' { Invoke-Dism }
        'Sfc' { Invoke-Sfc }
        'Cleanup' { Invoke-Cleanup }
        'SetupClean' { Invoke-SetupClean }
        'Uninstall' { Invoke-Uninstall }
        'Upgrade' { Invoke-Upgrade }
    }
}
function Show-Menu {
    while ($true) {
        $w = Get-Window
        Write-Host ''
        if ($NoColor) { Write-Host (' VmmRepair ' + $RepairVersion + ' - ' + $Script:HostInfo.Name + ' - ' + $Script:HostInfo.OS) }
        else { Write-Host (' VmmRepair ' + $RepairVersion + ' - ' + $Script:HostInfo.Name + ' - ' + $Script:HostInfo.OS + ' ') -ForegroundColor White -BackgroundColor DarkBlue }
        if ($w.Allowed) { if ($NoColor) { Write-Host (' CHANGE WINDOW OPEN (' + $w.Mode + ', Lisbon ' + $w.Zone.ToString('ddd HH:mm', $Script:Inv) + ')') } else { Write-Host (' CHANGE WINDOW OPEN (' + $w.Mode + ', Lisbon ' + $w.Zone.ToString('ddd HH:mm', $Script:Inv) + ')') -ForegroundColor Green } }
        else { if ($NoColor) { Write-Host (' BUSINESS HOURS (Lisbon ' + $w.Zone.ToString('ddd HH:mm', $Script:Inv) + '): read-only only. Changes from ' + $w.Next.ToString('ddd HH:mm', $Script:Inv)) } else { Write-Host (' BUSINESS HOURS (Lisbon ' + $w.Zone.ToString('ddd HH:mm', $Script:Inv) + '): read-only only. Changes from ' + $w.Next.ToString('ddd HH:mm', $Script:Inv)) -ForegroundColor Yellow } }
        Write-Host ''
        if ($NoColor) { Write-Host ' READ-ONLY (any time)' } else { Write-Host ' READ-ONLY (any time)' -ForegroundColor Cyan }
        foreach ($t in $Script:Tools) { if ($t[1] -eq 'R') { Write-Host ('   ' + $t[2] + '  ' + $t[0].PadRight(11) + $t[3]) } }
        if ($NoColor) { Write-Host ' CHANGES (after hours, typed confirmation)' } else { Write-Host ' CHANGES (after hours, typed confirmation)' -ForegroundColor Cyan }
        foreach ($t in $Script:Tools) {
            if ($t[1] -ne 'C') { continue }
            $l = '   ' + $t[2] + '  ' + $t[0].PadRight(11) + $t[3]
            if ($w.Allowed -or $NoColor) { Write-Host ($l + $(if (-not $w.Allowed) { '  [locked]' } else { '' })) } else { Write-Host ($l + '  [locked]') -ForegroundColor DarkGray }
        }
        if (-not $w.Allowed) { Write-Host '   (a machine nobody is using: run the script with -Tool <name> -Override -OverrideReason ''..'')' }
        Write-Host '   S  Save the report and quit      Q  Quit (report saved too)'
        $a = "$(Read-Host ' Choice')".Trim().ToUpper()
        if ($a -eq 'Q' -or $a -eq 'S' -or $a -eq '') { return }
        $t = Get-ToolRow $a
        if (-not $t) { foreach ($x in $Script:Tools) { if ($x[0].ToUpper() -eq $a) { $t = $x } } }
        if (-not $t) { Write-Host (' No tool ' + $a + '.') -ForegroundColor Yellow; continue }
        Invoke-Tool $t[0]
    }
}
function Save-RepairReport {
    if ($NoFile -or -not $Script:Report.Count) { return '' }
    [void](New-Item -ItemType Directory -Path $OutDir -Force)
    $f = JP $OutDir ('VMMREPAIR_' + $env:COMPUTERNAME + '_' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss') + '.txt')
    $lines = @('VmmRepair ' + $RepairVersion + ' report, ' + [DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm', $Script:Inv) + ' UTC', '')
    $lines += 'SUMMARY'
    foreach ($s in $Script:Summary) { $lines += ('  ' + $s.State.PadRight(9) + $s.Tool.PadRight(11) + $s.Text) }
    $lines += ''
    $lines += @($Script:Report)
    [IO.File]::WriteAllText($f, (($lines -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $false))
    $f
}

$code = 0
try {
    $valid = @('', 'Check', 'Logs', 'SetupDiag', 'Filters', 'Agents', 'Health', 'All', 'Dism', 'Sfc', 'Cleanup', 'SetupClean', 'Uninstall', 'Upgrade')
    $okTool = $false; foreach ($v in $valid) { if ($v -eq $Tool) { $okTool = $true; $Tool = $v } }
    $okTime = $true; try { [void][TimeSpan]::Parse($BusinessStart); [void][TimeSpan]::Parse($BusinessEnd) } catch { $okTime = $false }
    if (-not $okTool) { Bad (' Unknown -Tool ''' + $Tool + '''. Use one of: ' + (($valid | Where-Object { $_ }) -join ', ') + '.'); $code = 2 }
    elseif (-not $okTime) { Bad ' -BusinessStart / -BusinessEnd must be HH:mm.'; $code = 2 }
    elseif (-not $NoFile -and -not (Test-UnderTemp $OutDir)) { Bad (' -OutDir must be a folder under C:\Temp, found ''' + $OutDir + '''.'); $code = 2 }
    elseif ($ImageIndex -lt 0 -or $ImageIndex -gt 99) { Bad ' -ImageIndex must be 1 to 99.'; $code = 2 }
    elseif ($At) {
        try { [void][DateTime]::Parse($At, $Script:Inv) } catch { Bad ' -At must be yyyy-MM-ddTHH:mm:ssZ.'; $code = 2 }
    }
    if ($code -eq 0) {
        $Script:HostInfo = Get-HostInfo
        if ($Tool) {
            Info (' VmmRepair ' + $RepairVersion + ' - ' + $Script:HostInfo.Name + ' - ' + $Script:HostInfo.OS + $(if ($DryRun) { ' - DRY RUN' } else { '' }))
            Invoke-Tool $Tool
        } elseif (Test-Interactive) { Show-Menu }
        else { Bad ' No -Tool and no console for the menu: give -Tool (Check, Logs, SetupDiag, Filters, Agents, Health, All, Dism, Sfc, Cleanup, SetupClean, Uninstall, Upgrade).'; $code = 2 }
        if ($code -eq 0) {
            if ($Script:Summary.Count) {
                Write-Host ''
                Info ' SUMMARY'
                foreach ($s in $Script:Summary) {
                    $l = '  ' + $s.State.PadRight(9) + $s.Tool.PadRight(11) + $s.Text
                    switch ($s.State) { 'OK' { Good $l } 'WARN' { Warn $l } 'SKIPPED' { Mute $l } default { Bad $l } }
                }
            }
            $f = Save-RepairReport
            if ($f) { Good (' REPORT: ' + $f); Mute ' It holds this host''s name, OS and agent names: send it only to the people handling the upgrade.' }
            if ($f -and -not $NoClipboard) {
                try { $clip = JP $Script:Sys 'clip.exe'; if (Test-Path -LiteralPath $clip) { [IO.File]::ReadAllText($f) | & $clip; Good ' The report is on the clipboard.' } } catch { }
            }
            if ($Script:Refused) { $code = 3 } elseif ($Script:Failed) { $code = 4 } elseif ($Script:Findings) { $code = 1 }
        }
    }
} catch {
    Bad (' VmmRepair failed: ' + (Protect-Text $_.Exception.Message) + ' (line ' + $_.InvocationInfo.ScriptLineNumber + ')')
    $code = 4
}
exit $code
