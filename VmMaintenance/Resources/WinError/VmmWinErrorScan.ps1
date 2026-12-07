<#
.SYNOPSIS
    VmMaintenance WINDOWS ERROR SCAN - shows the latest Windows upgrade, setup and update errors of THIS host and
    saves a report (TXT + CSV) to send with a failure report. Read-only.
.DESCRIPTION
    For every failed in-place upgrade, setup run or update in the last -Days days it shows:
        the Windows error code      0xC1900101-0x4000D
        its name and meaning        MOSETUP_E_SETUP_PLATFORM: setup rolled back to the old Windows...
        the setup phase             OOBE boot (second boot, migrating data and settings), operation Migrate data
        where it was found + when   Upgrade summary (Application event 1001 WinSetupDiag), setuperr.log, CBS.log...
        the log line                Error MOUPG CSetupManager::Execute(229): Result = 0xC1900101 - 0x4000D
        what to do                  the fix for that code / phase
    Sources: Application event 1001 WinSetupDiag02, Windows Update System event 20, Setup event log errors, the
    error lines at the end of setuperr.log / setupact.log ($WINDOWS.~BT, Windows\Panther) and CBS.log, SetupDiag
    results in the registry. The logs themselves are never copied; -LogLines adds a few error lines per log.

        powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmWinErrorScan.ps1

    (Bypass applies to this one process only; nothing on the host is reconfigured.) Run as administrator to also
    read the $WINDOWS.~BT setup folder; without it the scan still runs and says which places it could not read.

    WRITES: only the report, VMMWINERR_<HOST>_<yyyyMMdd_HHmmss>.txt and .csv in -OutDir (default C:\Temp\VmmWinError,
    must be under C:\Temp). -NoFile writes nothing. No service, registry, network or setup change: safe in business
    hours. The report holds this host's name and OS: send it only to the people handling the upgrade.

    Same error table as the Extractor and the Fallback (VMM-WINERROR block; a test checks the copies match).
    Compatible with Windows PowerShell 2.0 to 5.1 and PowerShell 7 (Server 2008 R2 to 2025, Windows 7 to 11).

    EXIT CODES
        0  scan done, no Windows error code found
        1  scan done, Windows error code(s) found (listed and in the report)
        2  usage error (bad -Days, -LogLines or -OutDir)
        3  the scan itself failed (the message says where)
.PARAMETER Days
    How far back to look (default 90).
.PARAMETER LogLines
    Also put that many error lines per setup/CBS log in the report (default 0 = off; max 200).
.PARAMETER OutDir
    Report folder (default C:\Temp\VmmWinError; must be under C:\Temp).
.PARAMETER NoFile
    Show only; write no report.
.PARAMETER NoColor
    Plain output.
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmWinErrorScan.ps1
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmWinErrorScan.ps1 -Days 30 -LogLines 20
#>
param(
    [int]$Days = 90,
    [int]$LogLines = 0,
    [string]$OutDir = 'C:\Temp\VmmWinError',
    [switch]$NoFile,
    [switch]$NoColor
)

$ScanVersion = '2.21.0'
$Script:Inv = [Globalization.CultureInfo]::InvariantCulture

# ============================================================== output
function Say([string]$Text, [string]$Color) {
    if ($NoColor -or -not $Color) { Write-Host $Text } else { Write-Host $Text -ForegroundColor $Color }
}
function Info([string]$t) { Say $t 'Cyan' }
function Good([string]$t) { Say $t 'Green' }
function Warn([string]$t) { Say $t 'Yellow' }
function Bad([string]$t)  { Say $t 'Red' }
function Mute([string]$t) { Say $t 'DarkGray' }

# ============================================================== sanitizing
function Protect-Text([string]$Text) {
    if (-not $Text) { return '' }
    $t = $Text
    $t = $t -replace '(?i)(password|pwd|passwd|secret|token|apikey|api_key|client_secret|/pid)\s*[=:]\s*[^;\s]+', '$1=***'
    $t = $t -replace '\\\\[^\\\s]+\\[^\s''"]*', '\\<share>\...'
    $t = $t -replace '\b(?:\d{1,3}\.){3}\d{1,3}\b', '<ip>'
    $t = $t -replace '\b[\w\.-]+@[\w\.-]+\.\w+\b', '<email>'
    if ($env:USERNAME) { $t = $t -replace [regex]::Escape($env:USERNAME), '<user>' }
    if ($env:USERDOMAIN -and $env:USERDOMAIN -ne $env:COMPUTERNAME) { $t = $t -replace [regex]::Escape($env:USERDOMAIN), '<domain>' }
    $t = $t -replace '[\r\n\t|]+', ' '
    if ($t.Length -gt 300) { $t = $t.Substring(0, 300) + '...' }
    $t
}

# ============================================================== Windows error codes (upgrade, setup, servicing)
# VMM-WINERROR-BEGIN  (same text in VmmHostAgent.ps1 and VmmFallback.ps1; a test checks they match)
# The Windows error (0xC1900101-0x4000D, 0x800F0922, ...) is ALWAYS read; the bulky setup logs (Panther,
# $WINDOWS.~BT, CBS.log) are never carried whole: only the lines that name an error code are read, from the end of
# each file. Optional excerpt lines (SetupLogLines) and copies of the logs (Fallback -SetupLogs) are off by default.
# Sources: learn.microsoft.com windows/deployment/upgrade/upgrade-error-codes (result code + extend code = phase and
# operation), troubleshoot/windows-client/setup-upgrade-and-drivers/windows-10-upgrade-resolution-procedures, and
# windows/deployment/upgrade/windows-error-reporting (Application event 1001 WinSetupDiag02: P4 result, P5 code, P6 extend).
function Get-WinErrorInfo([string]$Code, [string]$Extend) {
    # Plain meaning of a Windows error code: Name, Text (what it means), Hint (what to do), Phase, Operation, Family.
    $c = ''; if ("$Code" -match '(?i)^(?:0x)?([0-9A-F]{1,8})$') { $c = $Matches[1].ToUpper().PadLeft(8, '0') }
    $x = ''; if ("$Extend" -match '(?i)^(?:0x)?([0-9A-F]{1,8})$') { $x = $Matches[1].ToUpper().TrimStart('0'); if (-not $x) { $x = '0' } }
    $known = @{
        'C1900101' = @('MOSETUP_E_SETUP_PLATFORM', 'Setup rolled back to the old Windows. Usually a driver or a filter driver (antivirus, encryption, backup agent).', 'Read the phase below. Update or remove the drivers and agents named in setuperr.log, detach unused devices, then run setup again.')
        'C1900107' = @('MOSETUP_E_CLEANUP_PENDING', 'Cleanup from an earlier setup attempt is still pending.', 'Reboot, then run setup again. If it repeats, run Disk Cleanup (system files) to remove the old setup folders.')
        'C1900200' = @('MOSETUP_E_COMPAT_SYSREQ_BLOCK', 'This machine does not meet the minimum requirements for the new Windows.', 'Check CPU, RAM, disk and firmware against the requirements of the target Windows.')
        'C1900201' = @('MOSETUP_E_COMPAT_SYSREQ_CANCEL', 'Setup stopped: the minimum requirements are not met.', 'Check the requirements of the target Windows; update firmware and drivers from the vendor.')
        'C1900202' = @('MOSETUP_E_COMPAT_DOWNLOADREQ_BLOCK', 'The machine does not meet the requirements to download the upgrade.', 'Upgrade from local media (ISO) instead of Windows Update.')
        'C1900204' = @('MOSETUP_E_COMPAT_MIGCHOICE_BLOCK', 'The chosen upgrade cannot keep files and apps: edition, language or architecture of the media does not match this Windows.', 'Use media of the same edition (Standard/Datacenter), the same install language and x64; pick the matching image index.')
        'C1900206' = @('MOSETUP_E_COMPAT_DEVICEREQ_BLOCK', 'A device or driver blocks the upgrade (device scan).', 'Update or remove the device driver named in the compatibility report or setuperr.log.')
        'C1900208' = @('MOSETUP_E_COMPAT_INSTALLREQ_BLOCK', 'An incompatible application blocks the upgrade (compatibility scan).', 'Uninstall or update the application named in the compatibility report (CompatData_*.xml in the Panther folder), then scan again.')
        'C1900209' = @('MOSETUP_E_COMPAT_INSTALLREQ_CANCEL', 'Setup stopped: installed software is not compatible.', 'Uninstall the incompatible software named in the compatibility report and run setup again.')
        'C190020E' = @('MOSETUP_E_INSTALLDISKSPACE_BLOCK', 'Not enough free disk space to install the upgrade.', 'Free space on C: or extend the disk (step Disk), then run setup again.')
        'C1900210' = @('MOSETUP_E_COMPAT_SCANONLY', 'Compatibility scan only: no blocking issue found. Not an error.', 'None. The upgrade can run.')
        'C1900215' = @('MOSETUP_E_NO_MATCHING_INSTALL_IMAGE', 'The media has no image that matches this Windows (edition or index).', 'Use media of the same edition and pick the matching image index.')
        'C1900216' = @('MOSETUP_E_ROLLBACK_PENDING', 'A rollback of the operating system is still pending.', 'Reboot to let the rollback finish, then run setup again.')
        'C190010B' = @('MOSETUP_E_INSTALL_IMAGE_NOT_FOUND', 'Setup did not find the install image on the media.', 'Check the ISO or extracted folder holds sources\install.wim (or install.esd).')
        'C190010D' = @('MOSETUP_E_INVALID_CMD_LINE', 'Setup was started with an invalid command-line switch.', 'Check the setup.exe switches for this Windows version.')
        'C1900104' = @('MOSETUP_E_PROCESS_TIMEOUT', 'Setup did not finish within its time limit.', 'Reboot and run setup again; check for a hung driver or agent.')
        'C190011F' = @('MOSETUP_E_PROCESS_CRASHED', 'The setup process crashed.', 'Reboot, disable antivirus real-time protection for the window, run setup again from fresh media.')
        'C19001DF' = @('MOSETUP_E_DISK_FULL', 'The system ran out of disk space during setup.', 'Free space on C: or extend the disk, then run setup again.')
        'C1800118' = @('WSUS_DECRYPTION_KEY_MISSING', 'WSUS delivered upgrade content it cannot decrypt.', 'Upgrade from local media, or fix the WSUS upgrade content (Microsoft: steps to resolve 0xC1800118).')
        '80070070' = @('ERROR_DISK_FULL', 'The disk is full.', 'Free space on C: or extend the disk (step Disk).')
        '80070002' = @('ERROR_FILE_NOT_FOUND', 'A file setup or servicing needs was not found.', 'Look at the log line for the file name; check the media is complete.')
        '80070003' = @('ERROR_PATH_NOT_FOUND', 'A folder setup or servicing needs was not found.', 'Look at the log line for the path.')
        '80070005' = @('E_ACCESSDENIED', 'Access denied.', 'Run as administrator; check antivirus or file permissions on the path in the log line.')
        '80070020' = @('ERROR_SHARING_VIOLATION', 'A file is in use by another process.', 'Stop the program holding the file (often an agent or backup), or reboot, then run again.')
        '8007001F' = @('ERROR_GEN_FAILURE', 'A device attached to the system is not functioning.', 'Find the device or driver in the log line; update, detach or remove it.')
        '8007042B' = @('ERROR_PROCESS_ABORTED', 'A process ended unexpectedly during setup.', 'Check the log line for the file, app or driver that cannot migrate; remove or update it.')
        '800704B8' = @('ERROR_EXTENDED_ERROR', 'An extended error occurred.', 'Disable or remove third-party antivirus, detach unneeded devices, clean boot, then run setup again.')
        '80070490' = @('ERROR_NOT_FOUND', 'Element not found: a driver, or a damaged component store.', 'Check drivers named in the log; run DISM /Online /Cleanup-Image /RestoreHealth and sfc /scannow.')
        '8007025D' = @('ERROR_BAD_COMPRESSION_BUFFER', 'The media or its metadata is damaged.', 'Copy the ISO again and check its hash; run chkdsk.')
        '80070570' = @('ERROR_FILE_CORRUPT', 'A file or the media is damaged.', 'Copy the media again and check its hash; run chkdsk.')
        '80070652' = @('ERROR_INSTALL_ALREADY_RUNNING', 'Another installation is already running.', 'Wait for it to finish or reboot, then run again.')
        '80070643' = @('ERROR_INSTALL_FAILURE', 'Fatal error during installation (often .NET Framework, or a WinRE update with a too small recovery partition).', 'Read the update title; repair .NET or resize the recovery partition as Microsoft documents for that update.')
        '8007000D' = @('ERROR_INVALID_DATA', 'The data is invalid (damaged file or component store).', 'Run DISM /Online /Cleanup-Image /RestoreHealth, then try again.')
        '800705B4' = @('ERROR_TIMEOUT', 'The operation timed out.', 'Reboot and run again; check for a hung service or driver.')
        '80090011' = @('NTE_NOT_FOUND', 'A device driver failed during user data migration.', 'Update all device drivers from the vendor and run setup again.')
        '800F0922' = @('CBS_E_INSTALLERS_FAILED', 'Servicing could not finish the update (advanced installers failed): often the System Reserved / EFI partition is too small, or .NET or a service failed.', 'Check free space on the System Reserved partition, look at CBS.log for the failed installer, reboot and install again.')
        '800F081F' = @('CBS_E_SOURCE_MISSING', 'The source files for a feature or update were not found.', 'Give a source from media of the same build: DISM /Online /Enable-Feature ... /Source:<media>\sources\sxs /LimitAccess.')
        '800F0831' = @('CBS_E_STORE_CORRUPTION', 'The component store is missing a manifest from an earlier update.', 'Install the missing earlier cumulative update, or run DISM /RestoreHealth with a matching source.')
        '800F0823' = @('CBS_E_NEW_SERVICING_STACK_REQUIRED', 'The update needs a newer servicing stack.', 'Install the latest servicing stack update (SSU) first, then the update.')
        '800F0920' = @('CBS_E_HANG_DETECTED', 'Servicing detected a hang while processing the update.', 'Reboot and install again; check CBS.log for the step that hung.')
        '800F0900' = @('CBS_E_XML_PARSER_FAILURE', 'Servicing could not read an update manifest.', 'Run DISM /Online /Cleanup-Image /RestoreHealth and install again.')
        '80073712' = @('ERROR_SXS_COMPONENT_STORE_CORRUPT', 'The component store is damaged.', 'Run DISM /Online /Cleanup-Image /RestoreHealth (with /Source from matching media), then sfc /scannow.')
        '8024402C' = @('WU_E_PT_WINHTTP_NAME_NOT_RESOLVED', 'Windows Update could not reach its server (name or proxy).', 'Check proxy and DNS, or install from local media or the WSUS server.')
        '80244018' = @('WU_E_PT_HTTP_STATUS_FORBIDDEN', 'Windows Update was refused (proxy).', 'Check the proxy settings, or install from local media.')
        '80240017' = @('WU_E_NOT_APPLICABLE', 'The update or upgrade does not apply to this edition.', 'Check the edition; a policy may block it.')
        '80246007' = @('WU_E_DM_NOTDOWNLOADED', 'The update was not downloaded.', 'Install from local media (ISO or .msu).')
        '80240FFF' = @('WU_E_UNEXPECTED', 'Windows Update failed (often WSUS synchronising an upgrade as a normal update).', 'Install from local media; ask the WSUS owner to check the Upgrades classification.')
    }
    $combo = @{
        'C1900101-20004' = 'Out-of-date drivers during SafeOS (installing the recovery environment): remove antivirus, unused devices and drivers; update drivers and BIOS.'
        'C1900101-2000C' = 'Error applying the image in SafeOS (outdated driver or disk corruption): run chkdsk, update drivers, detach devices.'
        'C1900101-20017' = 'A driver failed in SafeOS boot (drivers or third-party disk encryption): find it in %windir%\Panther\setuperr.log, update or remove it.'
        'C1900101-30018' = 'A device driver stopped responding during first boot: detach devices, update drivers (Rollback\setupapi\setupapi.dev.log names it).'
        'C1900101-3000D' = 'First boot failed while migrating data, often the display driver: update or remove it.'
        'C1900101-4000D' = 'Second boot failed while migrating data (driver configuration): check Rollback\setupmem.dmp and the event logs for the stop code; free disk space, update or disable the named driver, update BIOS.'
        'C1900101-40017' = 'A filter driver (antivirus, encryption, VDI agent) failed after the second reboot: clean boot or uninstall the agent, then run setup again.'
        'C1900101-4001E' = 'Second boot failed before OOBE: generic; read setuperr.log in the Rollback folder.'
        '8007042B-4000D' = 'Second boot failed while migrating data: a file, app or driver cannot migrate; find it in the logs and remove or update it.'
        '8007001F-3000D' = 'First boot failed while migrating data: often a damaged user profile (ProfileList entries or files in C:\Users).'
        '80070070-50011' = 'Not enough free space (needs about 20 GB on 64-bit).'
        '80070070-50012' = 'Not enough free space (needs about 20 GB on 64-bit).'
        '80070070-60000' = 'Not enough free space (needs about 20 GB on 64-bit).'
        '80070005-4000D' = 'Access denied while migrating data in the second boot: find the path in the logs.'
    }
    $phases = @{ 0 = 'Unknown phase'; 1 = 'Downlevel (old Windows, setup preparing)'; 2 = 'SafeOS (setup environment, applying the new image)'; 3 = 'First boot (new Windows, drivers and apps)'; 4 = 'OOBE boot (second boot, migrating data and settings)'; 5 = 'Uninstall (rolling back to the old Windows)' }
    $ops = @('Unknown', 'Copy payload', 'Download updates', 'Install updates', 'Install recovery environment', 'Install recovery image', 'Replicate OC', 'Install drivers', 'Prepare SafeOS', 'Prepare rollback', 'Prepare first boot', 'Prepare OOBE boot', 'Apply image', 'Migrate data', 'Set product key', 'Add unattend',
             'Add driver', 'Enable feature', 'Disable feature', 'Register async process', 'Register sync process', 'Create file', 'Create registry', 'Boot', 'Sysprep', 'OOBE', 'Begin first boot', 'End first boot', 'Begin OOBE boot', 'End OOBE boot', 'Pre-OOBE', 'Post-OOBE', 'Add provisioning package')
    $name = ''; $text = ''; $hint = ''; $family = 'Other'
    if ($c -like 'C19*' -or $c -like 'C18*') { $family = 'Windows setup' }
    elseif ($c -like '800F*' -or $c -like '80073*') { $family = 'Servicing (CBS)' }
    elseif ($c -like '8024*') { $family = 'Windows Update' }
    elseif ($c -like '8007*') { $family = 'Windows (Win32)' }
    if ($c -and $known.ContainsKey($c)) { $k = $known[$c]; $name = $k[0]; $text = $k[1]; $hint = $k[2] }
    elseif ($c -like '8007*') {
        # HRESULT_FROM_WIN32: the low 16 bits are the Win32 error; Windows has its text (in the host language)
        try { $text = ((New-Object ComponentModel.Win32Exception([Convert]::ToInt32($c.Substring(4), 16))).Message -replace '[^\x20-\x7E]', '').Trim() } catch { }
        $name = 'WIN32_' + [Convert]::ToInt32($c.Substring(4), 16)
        $hint = 'Look at the log line for the file, path or component.'
    } elseif ($family -eq 'Windows setup') { $text = 'Windows setup error.'; $hint = 'Read setuperr.log in C:\$WINDOWS.~BT\Sources\Panther (or Rollback).' }
    elseif ($family -eq 'Servicing (CBS)') { $text = 'Servicing (component store) error.'; $hint = 'Read C:\Windows\Logs\CBS\CBS.log; run DISM /Online /Cleanup-Image /RestoreHealth.' }
    elseif ($family -eq 'Windows Update') { $text = 'Windows Update agent error.'; $hint = 'Install from local media; check WSUS or proxy.' }
    else { $text = 'Not in the built-in list.'; $hint = 'Search the code on learn.microsoft.com.' }
    $phase = ''; $op = ''
    if ($x) {
        $n = [Convert]::ToInt32($x, 16)
        $p = [int]([math]::Floor($n / 65536) % 16); $o = [int]($n % 256)   # no -shr in PowerShell 2.0
        if ($phases.ContainsKey($p)) { $phase = $phases[$p] } else { $phase = 'Phase ' + $p }
        if ($o -lt $ops.Count) { $op = $ops[$o] } else { $op = 'Operation 0x' + $o.ToString('X') }
        if ($combo.ContainsKey($c + '-' + $x)) { $hint = $combo[$c + '-' + $x] }
    }
    $full = ''; if ($c) { $full = '0x' + $c; if ($x) { $full += '-0x' + $x } }
    New-Object PSObject -Property @{ Code = $(if ($c) { '0x' + $c } else { '' }); Extend = $(if ($x) { '0x' + $x } else { '' }); Full = $full; Name = $name; Text = $text; Hint = $hint; Phase = $phase; Operation = $op; Family = $family }
}
function Read-FileTail([string]$Path, [int]$Bytes) {
    # Last $Bytes of a log that setup or servicing may still be writing (shared read, never locks it)
    $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try {
        $cut = $false
        if ($fs.Length -gt $Bytes) { [void]$fs.Seek(-$Bytes, [IO.SeekOrigin]::End); $cut = $true }
        $sr = New-Object IO.StreamReader($fs, $true)
        $lines = @($sr.ReadToEnd() -split "`r?`n")
    } finally { $fs.Close() }
    if ($cut -and $lines.Count -gt 1) { $lines = $lines[1..($lines.Count - 1)] }   # the first line was cut in half
    $lines
}
function Get-WinUpgradeError([int]$Days, [int]$LogLines) {
    # Read-only. Every Windows error code found for an in-place upgrade, setup or servicing failure in the last
    # $Days days: Errors (newest first, one per code, at most 10), Log (excerpt lines, only when $LogLines > 0),
    # Notes (what could not be read, e.g. the setup folder without administrator rights; not a failed read).
    if ($Days -lt 1) { $Days = 90 }
    $since = (Get-Date).AddDays(-$Days)
    $list = New-Object Collections.ArrayList; $log = New-Object Collections.ArrayList; $notes = New-Object Collections.ArrayList
    $rx = '(?i)\b0x([0-9A-F]{8})\b(?:\s*-\s*0x([0-9A-F]{1,5})\b)?'
    $skip = @('00000000', 'C1900210', '00000001')
    $add = {
        param($Code, $Ext, $Src, $At, $Detail)
        $c = "$Code".ToUpper(); if ($skip -contains $c) { return }
        $t = ''; if ($At) { try { $t = ([DateTime]$At).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') } catch { } }
        $d = Protect-Text ("$Detail" -replace '[^\x20-\x7E]', ' ' -replace '\s+', ' ')
        if ($d.Length -gt 200) { $d = $d.Substring(0, 200) }
        [void]$list.Add((New-Object PSObject -Property @{ Code = '0x' + $c; Extend = $(if ($Ext) { '0x' + "$Ext".ToUpper().TrimStart('0') } else { '' }); Source = $Src; At = $t; Detail = $d }))
    }
    $events = {
        param($Filter)
        try { @(Get-WinEvent -FilterHashtable $Filter -MaxEvents 300 -ErrorAction Stop) }
        catch { if ("$($_.FullyQualifiedErrorId)" -like 'NoMatchingEventsFound*') { @() } else { [void]$notes.Add('Event log ' + $Filter['LogName'] + ': ' + (Protect-Text $_.Exception.Message)); @() } }
    }
    # 1. Windows Error Reporting keeps one summary per upgrade attempt: P4 result, P5 result code, P6 extend code
    foreach ($e in (& $events @{ LogName = 'Application'; Id = 1001; StartTime = $since })) {
        $m = "$($e.Message)"; if ($m -notmatch 'WinSetupDiag') { continue }
        $pv = @{}
        foreach ($mm in [regex]::Matches($m, '(?m)^[ \t]*P(\d{1,2}):[ \t]*(\S*)')) { $pv[[int]$mm.Groups[1].Value] = $mm.Groups[2].Value }
        if (-not $pv.ContainsKey(5)) {
            try {
                $vals = @($e.Properties | ForEach-Object { "$($_.Value)" }); $i = 0
                for ($j = 0; $j -lt $vals.Count; $j++) { if ($vals[$j] -like 'WinSetupDiag*') { $i = $j; break } }
                for ($n = 1; $n -le 10; $n++) { if ($i + 2 + $n -lt $vals.Count) { $pv[$n] = $vals[$i + 2 + $n] } }
            } catch { }
        }
        if ("$($pv[4])" -eq '0' -or "$($pv[5])" -notmatch '(?i)^0x[0-9A-F]{1,8}$') { continue }   # 0 = success
        $res = @{ '1' = 'Failure'; '2' = 'Cancel'; '3' = 'Blocked' }[("$($pv[4])")]; if (-not $res) { $res = 'result ' + $pv[4] }
        $mode = ''; if ("$($pv[2])" -eq '5') { $mode = ', rollback' }
        $c = ("$($pv[5])" -replace '(?i)^0x', '').PadLeft(8, '0'); $x = ''; if ("$($pv[6])" -match '(?i)^0x([0-9A-F]{1,5})$') { $x = $Matches[1] }
        & $add $c $x 'Upgrade summary (Application event 1001 WinSetupDiag)' $e.TimeCreated ('Setup ' + $res + $mode + ', build ' + $pv[7] + ' to ' + $pv[9])
    }
    # 2. Windows Update install failures (System event 20): the update title and its code
    foreach ($e in (& $events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WindowsUpdateClient'; Id = 20; StartTime = $since })) {
        $m = "$($e.Message)"; $hit = [regex]::Match($m, $rx)
        $c = ''; if ($hit.Success) { $c = $hit.Groups[1].Value } else { try { $v = "$($e.Properties[0].Value)"; if ($v -match '(?i)^(?:0x)?([0-9A-F]{8})$') { $c = $Matches[1] } } catch { } }
        $title = ''; try { $title = "$($e.Properties[1].Value)" } catch { }
        if ($c) { & $add $c '' 'Windows Update (System event 20)' $e.TimeCreated ('Install failed: ' + $title) }
    }
    # 3. Servicing errors (Setup event log)
    foreach ($e in (& $events @{ LogName = 'Setup'; Level = 2; StartTime = $since })) {
        $m = "$($e.Message)"; $hit = [regex]::Match($m, $rx)
        if ($hit.Success) { & $add $hit.Groups[1].Value $hit.Groups[2].Value 'Servicing (Setup event log)' $e.TimeCreated $m }
    }
    # 4. Setup and servicing logs: only lines that name an error code, from the end of each file (never the whole log)
    $win = $env:SystemRoot; if (-not $win) { $win = 'C:\Windows' }
    $sys = $env:SystemDrive; if (-not $sys) { $sys = 'C:' }
    $files = @(
        @(($sys + '\$WINDOWS.~BT\Sources\Panther\setuperr.log'), 'setuperr.log ($WINDOWS.~BT\Sources\Panther)', 262144),
        @(($sys + '\$WINDOWS.~BT\Sources\Rollback\setuperr.log'), 'setuperr.log ($WINDOWS.~BT\Sources\Rollback)', 262144),
        @(($win + '\Panther\setuperr.log'), 'setuperr.log (Windows\Panther)', 262144),
        @(($win + '\Panther\NewOs\Panther\setuperr.log'), 'setuperr.log (Windows\Panther\NewOs)', 262144),
        @(($sys + '\$WINDOWS.~BT\Sources\Panther\setupact.log'), 'setupact.log ($WINDOWS.~BT\Sources\Panther)', 524288),
        @(($win + '\Logs\CBS\CBS.log'), 'CBS.log (Windows\Logs\CBS)', 524288)
    )
    foreach ($fd in $files) {
        $path = $fd[0]; $src = $fd[1]
        try {
            if (-not (Test-Path -LiteralPath $path)) { continue }
            $fi = Get-Item -LiteralPath $path -Force -ErrorAction Stop
            if ($fi.LastWriteTime -lt $since) { continue }
            $lines = @(Read-FileTail $path $fd[2])
        } catch {
            if ($_.Exception -is [UnauthorizedAccessException] -or "$($_.Exception.Message)" -match '(?i)denied') { [void]$notes.Add($src + ': not readable without administrator rights') }
            else { [void]$notes.Add($src + ': ' + (Protect-Text $_.Exception.Message)) }
            continue
        }
        $isAct = $src -like 'setupact*'; $isCbs = $src -like 'CBS*'
        $seen = @(); $hits = @()
        for ($i = $lines.Count - 1; $i -ge 0 -and $hits.Count -lt 3; $i--) {
            $l = $lines[$i]
            if ($isAct -and $l -notmatch '(?i)(overall result|result\s*=|error)') { continue }
            if ($isCbs -and $l -notmatch '(?i)(failed|error).*(hresult|0x8)') { continue }
            $hit = [regex]::Match($l, $rx); if (-not $hit.Success) { continue }
            $key = $hit.Groups[1].Value.ToUpper() + '-' + $hit.Groups[2].Value.ToUpper()
            if ($skip -contains $hit.Groups[1].Value.ToUpper() -or $seen -contains $key) { continue }
            $seen += $key
            $at = $fi.LastWriteTime; if ($l -match '^(\d{4}-\d\d-\d\d[ T]\d\d:\d\d:\d\d)') { try { $at = [DateTime]::Parse($Matches[1], $Script:Inv) } catch { } }
            $hits += , @($hit.Groups[1].Value, $hit.Groups[2].Value, $at, ($l -replace '^\d{4}-\d\d-\d\d[ T]\d\d:\d\d:\d\d,?\s*', ''))
        }
        foreach ($h in $hits) { & $add $h[0] $h[1] $src $h[2] $h[3] }
        if ($LogLines -gt 0) {
            $ex = @($lines | Where-Object { $_ -match '(?i)\b(error|fail(ed|ure)?)\b' } | Select-Object -Last $LogLines)
            foreach ($l in $ex) { $t = Protect-Text ($l -replace '[^\x20-\x7E]', ' '); if ($t.Length -gt 240) { $t = $t.Substring(0, 240) }; [void]$log.Add($src + ': ' + $t) }
        }
    }
    # 5. SetupDiag results, when someone ran SetupDiag on this host
    try {
        $sd = Get-ItemProperty 'HKLM:\SYSTEM\Setup\SetupDiag\Results' -ErrorAction SilentlyContinue
        if ($sd) {
            $txt = @($sd.PSObject.Properties | Where-Object { @('PSPath', 'PSParentPath', 'PSChildName', 'PSDrive', 'PSProvider') -notcontains $_.Name } | ForEach-Object { $_.Name + '=' + $_.Value }) -join '; '
            $hit = [regex]::Match($txt, $rx)
            if ($hit.Success) { & $add $hit.Groups[1].Value $hit.Groups[2].Value 'SetupDiag (registry)' $null $txt }
        }
    } catch { }
    # One per code (the newest), newest first; a combined code (with extend) wins over the bare one from the same source
    $by = @{}; $also = @{}
    foreach ($e in $list) {
        $k = $e.Code + '|' + $e.Extend
        if (-not $also.ContainsKey($k)) { $also[$k] = @() }
        if ($also[$k] -notcontains $e.Source) { $also[$k] += $e.Source }
        if (-not $by.ContainsKey($k) -or "$($e.At)" -gt "$($by[$k].At)") { $by[$k] = $e }
    }
    foreach ($k in @($by.Keys)) {
        # The same code in other places too: named after the newest source
        $more = @($also[$k] | Where-Object { $_ -ne $by[$k].Source })
        if ($more.Count) { $by[$k].Source = $by[$k].Source + '; also ' + (($more | ForEach-Object { ($_ -split ' \(')[0] }) -join ', ') }
    }
    $out = @($by.Values | Sort-Object At -Descending | Select-Object -First 10)
    if ($LogLines -gt 0) { $logOut = @($log | Select-Object -Last ([math]::Min(200, $LogLines * 6))) } else { $logOut = @() }
    New-Object PSObject -Property @{ Errors = $out; Log = $logOut; Notes = @($notes) }
}
function ConvertTo-WinErrorLines($Found) {
    # Result lines: WinError=Code|Extend|Source|At|Detail, WinErrorNote=..., WinErrorLog=...
    $l = @()
    foreach ($e in @($Found.Errors)) { if ($e) { $l += ('WinError=' + (@($e.Code, $e.Extend, $e.Source, $e.At, $e.Detail) -join '|')) } }
    foreach ($n in @($Found.Notes)) { if ($n) { $l += ('WinErrorNote=' + $n) } }
    foreach ($x in @($Found.Log)) { if ($x) { $l += ('WinErrorLog=' + $x) } }
    $l
}
function Show-WinErrors($Found) {
    # Screen: each code with its meaning, phase, where it was found and what to do
    $err = @($Found.Errors | Where-Object { $_ })
    if (-not $err.Count) { Good '  Windows errors none found (upgrade, setup, servicing)' }
    foreach ($e in $err) {
        $i = Get-WinErrorInfo $e.Code $e.Extend
        Bad ('  Windows error {0}  {1}  ({2})' -f $i.Full, $i.Name, $i.Family)
        Write-Host ('      {0}' -f $i.Text)
        if ($i.Phase) { Write-Host ('      Phase: {0}; operation: {1}' -f $i.Phase, $i.Operation) }
        Write-Host ('      Found: {0}{1}' -f $e.Source, $(if ($e.At) { ' at ' + $e.At } else { '' }))
        if ($e.Detail) { Mute ('      Line:  ' + $e.Detail) }
        Warn ('      Do:    ' + $i.Hint)
    }
    foreach ($n in @($Found.Notes)) { if ($n) { Mute ('  Note: ' + $n) } }
}
# VMM-WINERROR-END

# ============================================================== report
function Test-UnderTemp([string]$Path) {
    $p = "$Path".TrimEnd('\')
    $p -match '^(?i)C:\\Temp(\\[^\\/:*?"<>|]+)*$' -and $p -notmatch '\\\.\.(\\|$)'
}
function Get-HostLine {
    $os = ''; $build = ''
    try {
        if (Get-Command Get-WmiObject -ErrorAction SilentlyContinue) { $o = Get-WmiObject Win32_OperatingSystem -ErrorAction Stop } else { $o = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop }
        $os = ("$($o.Caption)" -replace '[^\x20-\x7E]', '').Trim(); $build = "$($o.BuildNumber)"
    } catch { }
    New-Object PSObject -Property @{ Name = $env:COMPUTERNAME; OS = $os; Build = $build }
}
function ConvertTo-ReportRows($Found, $HostInfo, [string]$At) {
    $rows = @()
    foreach ($e in @($Found.Errors | Where-Object { $_ })) {
        $i = Get-WinErrorInfo $e.Code $e.Extend
        $rows += New-Object PSObject -Property @{
            Host = $HostInfo.Name; OS = $HostInfo.OS; Build = $HostInfo.Build; ScannedAtUtc = $At
            Code = $i.Full; Name = $i.Name; Family = $i.Family; Meaning = $i.Text; Phase = $i.Phase; Operation = $i.Operation
            FoundIn = $e.Source; FoundAtUtc = ("$($e.At)" -replace 'T', ' ' -replace 'Z$', ''); LogLine = $e.Detail; Fix = $i.Hint
        }
    }
    $rows
}
function Save-Report($Rows, $Found, $HostInfo, [string]$At, [string]$Dir) {
    if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
    $base = Join-Path $Dir ('VMMWINERR_{0}_{1}' -f ($HostInfo.Name -replace '[^A-Za-z0-9_-]', '_'), (Get-Date).ToString('yyyyMMdd_HHmmss'))
    $cols = 'Host', 'OS', 'Build', 'ScannedAtUtc', 'Code', 'Name', 'Family', 'Meaning', 'Phase', 'Operation', 'FoundIn', 'FoundAtUtc', 'LogLine', 'Fix'
    $csv = @(($cols | ForEach-Object { '"' + $_ + '"' }) -join ',')
    foreach ($r in @($Rows)) { $csv += (($cols | ForEach-Object { '"' + ("$($r.$_)" -replace '"', '""') + '"' }) -join ',') }
    $txt = @(
        'Windows upgrade / setup / update errors',
        ('Host:     ' + $HostInfo.Name), ('OS:       ' + $HostInfo.OS + ' (build ' + $HostInfo.Build + ')'),
        ('Scanned:  ' + $At + ' UTC, last ' + $Days + ' days (VmmWinErrorScan ' + $ScanVersion + ')'), ''
    )
    if (-not @($Rows).Count) { $txt += 'No Windows error code found.' }
    $n = 0
    foreach ($r in @($Rows)) {
        $n++
        $txt += ('{0}. {1}  {2}  ({3})' -f $n, $r.Code, $r.Name, $r.Family)
        $txt += ('   Meaning:   ' + $r.Meaning)
        if ($r.Phase) { $txt += ('   Phase:     ' + $r.Phase + '; operation: ' + $r.Operation) }
        $txt += ('   Found in:  ' + $r.FoundIn + $(if ($r.FoundAtUtc) { ' at ' + $r.FoundAtUtc + ' UTC' } else { '' }))
        if ($r.LogLine) { $txt += ('   Log line:  ' + $r.LogLine) }
        $txt += ('   Fix:       ' + $r.Fix)
        $txt += ''
    }
    if (@($Found.Notes).Count) { $txt += 'Not read:'; foreach ($x in @($Found.Notes)) { if ($x) { $txt += ('   ' + $x) } }; $txt += '' }
    if (@($Found.Log).Count) { $txt += 'Setup / CBS log error lines:'; foreach ($x in @($Found.Log)) { if ($x) { $txt += ('   ' + $x) } } }
    $enc = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($base + '.txt', (($txt -join "`r`n") + "`r`n"), $enc)
    [IO.File]::WriteAllText($base + '.csv', (($csv -join "`r`n") + "`r`n"), $enc)
    $base
}

# ============================================================== main
$code = 0
try {
    if ($Days -lt 1 -or $Days -gt 3650) { Bad ' -Days must be 1 to 3650.'; $code = 2 }
    elseif ($LogLines -lt 0 -or $LogLines -gt 200) { Bad ' -LogLines must be 0 (off) to 200.'; $code = 2 }
    elseif (-not $NoFile -and -not (Test-UnderTemp $OutDir)) { Bad (' -OutDir must be a folder under C:\Temp, found ''' + $OutDir + '''.'); $code = 2 }
    else {
        $at = [DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss')
        $h = Get-HostLine
        Info (' VmmWinErrorScan ' + $ScanVersion + ' - ' + $h.Name + ' - ' + $h.OS + ' (build ' + $h.Build + ')')
        Mute (' Read-only. Looking back ' + $Days + ' days: upgrade summary events, Windows Update failures, setup and CBS log error lines.')
        Write-Host ''
        $found = Get-WinUpgradeError $Days $LogLines
        Show-WinErrors $found
        $rows = @(ConvertTo-ReportRows $found $h $at)
        if (@($found.Log).Count) { Write-Host ''; Info ' Setup / CBS log error lines'; foreach ($x in @($found.Log)) { Mute ('  ' + $x) } }
        Write-Host ''
        if (-not $NoFile) {
            $base = Save-Report $rows $found $h $at $OutDir
            Good (' REPORT: ' + $base + '.txt  and  .csv')
            Mute ' It holds this host''s name and OS: attach it only to the upgrade failure report.'
        }
        if ($rows.Count) { Warn (' {0} Windows error code(s) found.' -f $rows.Count); $code = 1 } else { Good ' No Windows error code found.' }
    }
} catch {
    Bad (' Scan failed: ' + (Protect-Text $_.Exception.Message) + ' (line ' + $_.InvocationInfo.ScriptLineNumber + ')')
    $code = 3
}
exit $code
