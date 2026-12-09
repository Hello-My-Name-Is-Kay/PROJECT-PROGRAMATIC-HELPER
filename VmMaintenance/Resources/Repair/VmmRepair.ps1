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
        Check      readiness: OS and edition, admin, free space on C: (50 GB policy, -MinFreeGB), pending restart, $WINDOWS.~BT / ~WS /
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
.PARAMETER MinFreeGB
    Free space on C: the upgrade policy asks for before an upgrade, in GB (default 50; vmm passes Policy.MinFreeGB).
.PARAMETER Theme
    Colour preset: Console (default: this window's own colours), Iceberg, Midnight, Graphite, Forest, Amber,
    HighContrast, Light. Also in the menu (K = colours; S there keeps the choice in C:\Temp\VmmUi.txt).
.PARAMETER BackgroundRgb
    Background colour, #RRGGBB or R,G,B (24-bit colour consoles; elsewhere the nearest console colour).
.PARAMETER TextRgb
    Text colour, #RRGGBB or R,G,B. Text on a background with contrast below 2 is refused.
.PARAMETER ClearScreen
    Ask (default): after loading, asks whether to clear the screen. Yes / No: no question.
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
    [int]$MinFreeGB = 50,
    [string]$Theme = '',
    [string]$BackgroundRgb = '',
    [string]$TextRgb = '',
    [string]$ClearScreen = 'Ask',
    [switch]$NoColor
)

$RepairVersion = '2.26.0'
$Script:Inv = [Globalization.CultureInfo]::InvariantCulture
$Script:Report = New-Object System.Collections.ArrayList
$Script:Summary = New-Object System.Collections.ArrayList
$Script:Findings = 0
$Script:Failed = 0
$Script:Refused = 0
$Script:Win = $env:SystemRoot; if (-not $Script:Win) { $Script:Win = 'C:\Windows' }
# 32-bit PowerShell on 64-bit Windows: System32 is redirected (no sfc.exe there); Sysnative is the real one
$Script:UiFile = 'C:\Temp\VmmUi.txt'   # colour choices (S in the colour menu)
$Script:Sys = $Script:Win + '\System32'; if (Test-Path -LiteralPath ($Script:Win + '\Sysnative')) { $Script:Sys = $Script:Win + '\Sysnative' }

# ============================================================== output (screen + report)
function Say([string]$Text, [string]$Color) {
    [void]$Script:Report.Add($Text)
    if ($NoColor -or -not $Color) { Write-Host $Text } elseif ($Script:Ui -and $Script:Ui.Active) { Write-Ui $Text $Color } else { Write-Host $Text -ForegroundColor $Color }
}
function Info([string]$t) { Say $t 'Cyan' }
function Good([string]$t) { Say $t 'Green' }
function Warn([string]$t) { Say $t 'Yellow' }
function Bad([string]$t)  { Say $t 'Red' }
function Mute([string]$t) { Say $t 'DarkGray' }

# VMM-UI-BEGIN  (same text in VmmHostAgent.ps1, VmmFallback.ps1, VmmRepair.ps1 and VmmWinErrorScan.ps1; a test checks they match)
# Console look of the host scripts: colour presets (the laptop's vmm presets plus Console = this window's own
# colours, the default), a background and text colour by RGB, a title bar and menu lines, the question to clear the
# screen after loading, and C = copy the screen to the clipboard (clip.exe). PowerShell 2.0 safe, nothing compiled.
# 24-bit colour and the RGB background need a console with escape sequences (Windows 10 / Server 2016 and later,
# Windows Terminal); elsewhere the nearest of the 16 console colours is used. Choices are kept only when you press
# S in the colour menu: C:\Temp\VmmUi.txt (three lines, no host data); the Extractor never saves them.
function Get-UiPresetNames { @('Console', 'Iceberg', 'Midnight', 'Graphite', 'Forest', 'Amber', 'HighContrast', 'Light') }
function Get-UiPreset([string]$Name) {
    # Roles: R,G,B,ConsoleColor. Green / orange / red stay for statuses only.
    $t = @{
        Console      = 'About=This window''s own colours (default; nothing is changed)|Bg=12,12,12,Black|Text=204,204,204,Gray|Strong=242,242,242,White|Muted=118,118,118,DarkGray|Accent=97,214,214,Cyan|AccentBg=0,55,218,DarkBlue|Ok=22,198,12,Green|Warn=249,241,165,Yellow|Fail=231,72,86,Red'
        Iceberg      = 'About=Deep iceberg blue: blue-black background, ice text|Bg=4,16,27,Black|Text=196,214,229,Gray|Strong=238,247,255,White|Muted=98,128,153,DarkGray|Accent=124,188,232,Cyan|AccentBg=24,92,138,DarkBlue|Ok=63,185,80,Green|Warn=227,136,45,DarkYellow|Fail=229,83,75,Red'
        Midnight     = 'About=Midnight violet: near-black background, soft lilac accents|Bg=12,12,22,Black|Text=205,205,222,Gray|Strong=255,255,255,White|Muted=112,112,140,DarkGray|Accent=165,150,255,Magenta|AccentBg=64,52,140,DarkMagenta|Ok=80,200,120,Green|Warn=240,160,60,DarkYellow|Fail=240,90,100,Red'
        Graphite     = 'About=Graphite: neutral grey, no tint|Bg=24,24,24,Black|Text=214,214,214,Gray|Strong=250,250,250,White|Muted=128,128,128,DarkGray|Accent=150,200,240,Cyan|AccentBg=70,70,70,DarkGray|Ok=80,190,100,Green|Warn=230,150,60,DarkYellow|Fail=235,90,80,Red'
        Forest       = 'About=Forest: dark green background, mint accents|Bg=8,22,14,Black|Text=202,226,208,Gray|Strong=240,255,244,White|Muted=104,142,114,DarkGray|Accent=120,214,156,Green|AccentBg=28,92,56,DarkGreen|Ok=90,210,110,Green|Warn=235,160,60,DarkYellow|Fail=235,90,80,Red'
        Amber        = 'About=Amber: retro terminal, amber text on brown-black|Bg=18,12,4,Black|Text=255,196,110,Yellow|Strong=255,232,180,White|Muted=156,116,56,DarkYellow|Accent=255,176,48,Yellow|AccentBg=112,70,10,DarkYellow|Ok=120,210,90,Green|Warn=255,110,40,Magenta|Fail=255,70,70,Red'
        HighContrast = 'About=High contrast: white on black, bright statuses|Bg=0,0,0,Black|Text=255,255,255,White|Strong=255,255,255,White|Muted=192,192,192,Gray|Accent=0,255,255,Cyan|AccentBg=0,0,170,DarkBlue|Ok=0,255,0,Green|Warn=255,255,0,Yellow|Fail=255,64,64,Red'
        Light        = 'About=Light: dark text on a light grey background|Bg=246,248,250,White|Text=36,41,47,Black|Strong=0,0,0,Black|Muted=101,109,118,DarkGray|Accent=9,105,218,DarkBlue|AccentBg=9,105,218,DarkBlue|Ok=26,127,55,DarkGreen|Warn=154,103,0,DarkYellow|Fail=207,34,46,DarkRed'
    }
    $key = $null; foreach ($k in (Get-UiPresetNames)) { if ($k -eq $Name) { $key = $k } }
    if (-not $key) { return $null }
    $p = @{ Name = $key }
    foreach ($part in ($t[$key] -split '\|')) {
        $i = $part.IndexOf('='); $k = $part.Substring(0, $i); $v = $part.Substring($i + 1)
        if ($k -eq 'About') { $p.About = $v; continue }
        $n = $v -split ','
        $p[$k] = @{ R = [int]$n[0]; G = [int]$n[1]; B = [int]$n[2]; Console = [ConsoleColor]$n[3] }
    }
    $p
}
function ConvertFrom-UiRgb([string]$Text) {
    # '#RRGGBB', 'RRGGBB' or 'R,G,B' -> @{ R; G; B; Console } ($null = not a colour). Console = nearest of the 16.
    $t = "$Text".Trim(); $r = $null
    if ($t -match '^#?([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})$') {
        $r = @([Convert]::ToInt32($Matches[1], 16), [Convert]::ToInt32($Matches[2], 16), [Convert]::ToInt32($Matches[3], 16))
    } elseif ($t -match '^(?i)(?:rgb\s*\()?\s*(\d{1,3})\s*[,; ]\s*(\d{1,3})\s*[,; ]\s*(\d{1,3})\s*\)?$') {
        $r = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3])
        if ($r[0] -gt 255 -or $r[1] -gt 255 -or $r[2] -gt 255) { $r = $null }
    }
    if (-not $r) { return $null }
    $pal = @('Black,12,12,12', 'DarkBlue,0,55,218', 'DarkGreen,19,161,14', 'DarkCyan,58,150,221', 'DarkRed,197,15,31', 'DarkMagenta,136,23,152',
             'DarkYellow,193,156,0', 'Gray,204,204,204', 'DarkGray,118,118,118', 'Blue,59,120,255', 'Green,22,198,12', 'Cyan,97,214,214',
             'Red,231,72,86', 'Magenta,180,0,158', 'Yellow,249,241,165', 'White,242,242,242')
    $best = 'Gray'; $bd = [double]::MaxValue
    foreach ($e in $pal) {
        $p = $e -split ','
        $d = [math]::Pow($r[0] - [int]$p[1], 2) + [math]::Pow($r[1] - [int]$p[2], 2) + [math]::Pow($r[2] - [int]$p[3], 2)
        if ($d -lt $bd) { $bd = $d; $best = $p[0] }
    }
    @{ R = $r[0]; G = $r[1]; B = $r[2]; Console = [ConsoleColor]$best }
}
function Get-UiContrast($A, $B) {
    # WCAG contrast ratio of two colours (1 = none, 21 = black on white); text below 2 is not readable
    $lum = {
        param($c)
        $s = @()
        foreach ($v in @($c.R, $c.G, $c.B)) { $x = $v / 255.0; if ($x -le 0.03928) { $s += $x / 12.92 } else { $s += [math]::Pow(($x + 0.055) / 1.055, 2.4) } }
        0.2126 * $s[0] + 0.7152 * $s[1] + 0.0722 * $s[2]
    }
    $la = & $lum $A; $lb = & $lum $B
    if ($la -lt $lb) { $x = $la; $la = $lb; $lb = $x }
    [math]::Round(($la + 0.05) / ($lb + 0.05), 2)
}
function Test-UiConsole {
    # A person at a real console: not -NoInteractive, not -NonInteractive, input not redirected
    if ($NoInteractive -or -not [Environment]::UserInteractive) { return $false }
    if ($Host.Name -ne 'ConsoleHost') { return $false }
    foreach ($a in [Environment]::GetCommandLineArgs()) { if ("$a" -match '^(?i)-noni') { return $false } }
    try { if ([Console]::IsInputRedirected) { return $false } } catch { }   # .NET 4.5+; older: assume a console
    $true
}
function Test-UiVt {
    # Escape sequences (24-bit colour, palette): Windows Terminal, or a console that says it supports them (PS 5.1+)
    if ($env:WT_SESSION) { return $true }
    try { if ($Host.UI.psobject.Properties['SupportsVirtualTerminal'] -and $Host.UI.SupportsVirtualTerminal) { return $true } } catch { }
    $false
}
function Read-UiSettings([string]$Path) {
    $s = @{ Theme = ''; BackgroundRgb = ''; TextRgb = '' }
    try {
        if ($Path -and (Test-Path -LiteralPath $Path)) {
            foreach ($l in [IO.File]::ReadAllLines($Path)) {
                if ($l -match '^\s*(Theme|BackgroundRgb|TextRgb)\s*=\s*(.*?)\s*$') { $s[$Matches[1]] = $Matches[2] }
            }
        }
    } catch { }
    $s
}
function New-UiTheme([string]$Name, [string]$BackgroundRgb, [string]$TextRgb) {
    # -> @{ Roles; Name; Custom; Problem; Contrast }. Unknown preset or colour: Console / the preset's colour, Problem says why.
    $problem = ''
    if (-not $Name) { $Name = 'Console' }
    $p = Get-UiPreset $Name
    if (-not $p) { $problem = 'Theme ''' + $Name + ''' is not a preset (' + ((Get-UiPresetNames) -join ', ') + '): Console used.'; $p = Get-UiPreset 'Console' }
    $roles = @{}
    foreach ($k in 'Bg', 'Text', 'Strong', 'Muted', 'Accent', 'AccentBg', 'Ok', 'Warn', 'Fail') { $roles[$k] = $p[$k] }
    $custom = $false
    if ("$BackgroundRgb".Trim()) { $c = ConvertFrom-UiRgb $BackgroundRgb; if ($c) { $roles.Bg = $c; $custom = $true } else { $problem = 'Background ''' + $BackgroundRgb + ''' is not a colour (#RRGGBB or R,G,B): preset background used.' } }
    if ("$TextRgb".Trim()) { $c = ConvertFrom-UiRgb $TextRgb; if ($c) { $roles.Text = $c; $custom = $true } else { $problem = 'Text ''' + $TextRgb + ''' is not a colour (#RRGGBB or R,G,B): preset text colour used.' } }
    $ratio = Get-UiContrast $roles.Text $roles.Bg
    if ($custom -and $ratio -lt 2) {
        $problem = 'Text on that background is not readable (contrast ' + $ratio + ', needs 2 or more): preset colours used.'
        $roles.Bg = $p.Bg; $roles.Text = $p.Text; $custom = $false; $ratio = Get-UiContrast $roles.Text $roles.Bg
    }
    if ($custom) {
        # Hints follow the chosen colours: muted = 45 % of the way from the text to the background
        $m = @{ R = [int][math]::Round($roles.Text.R + ($roles.Bg.R - $roles.Text.R) * 0.45); G = [int][math]::Round($roles.Text.G + ($roles.Bg.G - $roles.Text.G) * 0.45); B = [int][math]::Round($roles.Text.B + ($roles.Bg.B - $roles.Text.B) * 0.45) }
        $mc = ConvertFrom-UiRgb ('{0},{1},{2}' -f $m.R, $m.G, $m.B); $roles.Muted = $mc
    }
    @{ Roles = $roles; Name = $p.Name; Custom = $custom; Problem = $problem; Contrast = $ratio; About = $p.About }
}
function Set-UiTheme($Theme) {
    # Makes a theme the current one and paints the console: palette entries 0 / 7 (escape sequences) or the 16-colour
    # window background / text. Console without custom colours = nothing changed.
    Restore-UiConsole
    $vt = Test-UiVt
    $Script:Ui = @{ Theme = $Theme; Vt = $vt; Active = $false; Painted = $false; SavedBg = $null; SavedFg = $null; Clear = $Script:UiClear }
    if ($NoColor) { return }
    if ($Theme.Name -eq 'Console' -and -not $Theme.Custom) { return }
    $Script:Ui.Active = $true
    $b = $Theme.Roles.Bg; $t = $Theme.Roles.Text; $e = [char]27
    if ($vt) {
        Write-Host ("$e]4;0;rgb:{0:x2}/{1:x2}/{2:x2}$e\" -f $b.R, $b.G, $b.B) -NoNewline
        Write-Host ("$e]4;7;rgb:{0:x2}/{1:x2}/{2:x2}$e\" -f $t.R, $t.G, $t.B) -NoNewline
        $Script:Ui.Painted = $true
    } else {
        try {
            $raw = $Host.UI.RawUI
            $Script:Ui.SavedBg = $raw.BackgroundColor; $Script:Ui.SavedFg = $raw.ForegroundColor
            $raw.BackgroundColor = $b.Console; $raw.ForegroundColor = $t.Console
            $Script:Ui.Painted = $true
        } catch { }
    }
}
function Restore-UiConsole {
    # Puts the console's own colours back (end of the script, or before another theme)
    if (-not $Script:Ui -or -not $Script:Ui.Painted) { return }
    try {
        if ($Script:Ui.Vt) { $e = [char]27; Write-Host ("$e]104$e\") -NoNewline }
        elseif ($null -ne $Script:Ui.SavedBg) { $Host.UI.RawUI.BackgroundColor = $Script:Ui.SavedBg; $Host.UI.RawUI.ForegroundColor = $Script:Ui.SavedFg }
    } catch { }
    $Script:Ui.Painted = $false
}
function Get-UiRole([string]$Color) {
    # The scripts' colour names -> theme roles
    switch -Regex ($Color) {
        '^(Dark)?Cyan$' { return 'Accent' } '^(Dark)?Green$' { return 'Ok' } '^(Dark)?Yellow$' { return 'Warn' }
        '^(Dark)?(Red|Magenta)$' { return 'Fail' } '^DarkGray$' { return 'Muted' } '^White$' { return 'Strong' }
        '^(Accent|Ok|Warn|Fail|Muted|Strong|Text)$' { return $Color }
    }
    'Text'
}
function Write-Ui([string]$Text, [string]$Color, [string]$Back, [switch]$NoNewline) {
    # One line in a theme colour. No theme (or -NoColor): the console colour name as before.
    if ($NoColor) { Write-Host $Text -NoNewline:$NoNewline; return }
    if (-not $Script:Ui -or -not $Script:Ui.Active) {
        $a = @{ Object = $Text; NoNewline = [bool]$NoNewline }
        if ($Color) { try { $a.ForegroundColor = [ConsoleColor]$Color } catch { } }
        if ($Back) { try { $a.BackgroundColor = [ConsoleColor]$Back } catch { } }
        Write-Host @a; return
    }
    $r = $Script:Ui.Theme.Roles
    $f = $r[(Get-UiRole $Color)]; if (-not $Color) { $f = $r.Text }
    $bg = $null; if ($Back) { $bg = $r[(Get-UiRole $Back)]; if ($Back -eq 'AccentBg' -or $Back -eq 'DarkBlue') { $bg = $r.AccentBg } }
    if ($Script:Ui.Vt) {
        $e = [char]27
        $s = "$e[38;2;{0};{1};{2}m" -f $f.R, $f.G, $f.B
        if ($bg) { $s += "$e[48;2;{0};{1};{2}m" -f $bg.R, $bg.G, $bg.B }
        Write-Host ($s + $Text + "$e[0m") -NoNewline:$NoNewline
    } else {
        $a = @{ Object = $Text; NoNewline = [bool]$NoNewline; ForegroundColor = $f.Console }
        if ($bg) { $a.BackgroundColor = $bg.Console } elseif ($Script:Ui.Painted) { $a.BackgroundColor = $r.Bg.Console }
        Write-Host @a
    }
}
function Get-UiWidth {
    $w = 80; try { $w = [int]$Host.UI.RawUI.WindowSize.Width } catch { }
    if ($w -lt 40) { $w = 80 }
    if ($w -gt 120) { $w = 120 }
    $w
}
function Write-UiTitle([string]$Text, [string]$Right) {
    # Title bar: strong text on the accent background, full width
    $w = (Get-UiWidth) - 1
    $l = ' ' + $Text; $rt = ''; if ($Right) { $rt = $Right + ' ' }
    $pad = $w - $l.Length - $rt.Length; if ($pad -lt 1) { $pad = 1 }
    $line = $l + (' ' * $pad) + $rt; if ($line.Length -gt $w) { $line = $line.Substring(0, $w) }
    if ($NoColor) { Write-Host $line; Write-Host (' ' + ('=' * ($w - 2))); return }
    Write-Ui $line 'White' 'DarkBlue'
}
function Write-UiSection([string]$Text) {
    Write-Host ''
    Write-Ui (' ' + $Text.ToUpper()) 'Cyan'
}
function Write-UiItem([string]$Key, [string]$Label, [string]$Note, [switch]$Locked, [string]$State) {
    # Menu line: [K] label   state   note. Locked = shown grey with [locked].
    $k = ('[' + $Key + ']').PadLeft(5)
    $lb = $Label.PadRight(13)
    if ($Locked) { Write-Ui ('  ' + $k + ' ' + $lb + ' ' + $Note + '  [locked]') 'DarkGray'; return }
    if ($NoColor) { Write-Host ('  ' + $k + ' ' + $lb + ' ' + $(if ($State) { $State.PadRight(10) + ' ' } else { '' }) + $Note); return }
    Write-Ui ('  ' + $k + ' ') 'Cyan' -NoNewline
    Write-Ui ($lb + ' ') 'White' -NoNewline
    if ($State) {
        $sc = 'Gray'; if ($State -match '^(done|OK|Success|NotNeeded|Launched)') { $sc = 'Green' } elseif ($State -match '^(FAILED|Failed|Blocked|refused|REBOOT)') { $sc = 'Red' } elseif ($State -ne '-') { $sc = 'Yellow' }
        Write-Ui ($State.PadRight(10) + ' ') $sc -NoNewline
    }
    Write-Ui $Note 'Gray'
}
function Write-UiKeys([string[]]$Keys) {
    # Bottom key bar: 'K=text' entries
    $w = (Get-UiWidth) - 1
    Write-Ui (' ' + ('-' * ($w - 2))) 'DarkGray'
    Write-Ui (' ' + ($Keys -join '   ')) 'DarkGray'
}
function Set-UiClipboard([string]$Text) {
    # Windows clipboard, PowerShell 2.0 safe: clip.exe (Windows 7 / Server 2008 R2 and later)
    try {
        $clip = Join-Path $env:SystemRoot 'System32\clip.exe'
        if ($env:SystemRoot -and (Test-Path -LiteralPath $clip)) { $Text | & $clip; if ($LASTEXITCODE -eq 0) { return $true } }
    } catch { }
    $false
}
function Get-UiScreenText {
    # The text in the console buffer from the last clear to the cursor (what you see and scrolled past)
    $raw = $Host.UI.RawUI
    $w = $raw.BufferSize.Width; $h = $raw.CursorPosition.Y + 1
    if ($h -lt 1 -or $w -lt 1) { return '' }
    $rect = New-Object System.Management.Automation.Host.Rectangle 0, 0, ($w - 1), ($h - 1)
    $cells = $raw.GetBufferContents($rect)
    $lines = New-Object System.Collections.ArrayList
    for ($y = 0; $y -lt $h; $y++) {
        $sb = New-Object Text.StringBuilder
        for ($x = 0; $x -lt $w; $x++) { $cell = $cells.GetValue($y, $x); [void]$sb.Append($cell.Character) }
        [void]$lines.Add($sb.ToString().TrimEnd())
    }
    while ($lines.Count -and -not $lines[$lines.Count - 1]) { $lines.RemoveAt($lines.Count - 1) }
    (@($lines) -join "`r`n")
}
function Copy-UiScreen {
    # C in a menu: the screen text to the clipboard (optional; nothing is copied unless you press C)
    if ($NoClipboard) { Write-Ui ' Clipboard is off for this run (-NoClipboard).' 'Yellow'; return $false }
    $t = ''
    try { $t = Get-UiScreenText } catch { $t = '' }
    if (-not $t) { Write-Ui ' Could not read the screen text in this console: select it with the mouse and press Enter instead.' 'Yellow'; return $false }
    if (Set-UiClipboard $t) { Write-Ui (' Screen copied to the clipboard (' + @($t -split "`r`n").Count + ' lines). It may hold this host''s name: paste it only where the upgrade is handled.') 'Green'; return $true }
    Write-Ui ' Could not reach the clipboard (clip.exe).' 'Yellow'; $false
}
function Clear-UiScreen {
    # Clears only when the person said yes to clearing (or -ClearScreen Yes)
    if ($Script:UiClear) { try { Clear-Host } catch { } }
}
function Initialize-Ui([string]$Theme, [string]$BackgroundRgb, [string]$TextRgb, [string]$ClearScreen, [string]$SettingsPath) {
    # Start of a script: saved choices (C:\Temp\VmmUi.txt), then the -Theme / -BackgroundRgb / -TextRgb options win;
    # at a console, asks whether to clear the screen (-ClearScreen Ask, the default; Yes / No skip the question).
    $s = Read-UiSettings $SettingsPath
    if ($Theme) { $s.Theme = $Theme }
    if ($BackgroundRgb) { $s.BackgroundRgb = $BackgroundRgb }
    if ($TextRgb) { $s.TextRgb = $TextRgb }
    $live = Test-UiConsole
    $Script:UiClear = $false
    if ($ClearScreen -match '^(?i)y') { $Script:UiClear = $live }
    elseif ($live -and $ClearScreen -notmatch '^(?i)n') {
        $a = ''; try { $a = "$(Read-Host ' Clear the screen first? (Y = yes, Enter or N = no)')".Trim() } catch { }
        $Script:UiClear = ($a -match '^(?i)y')
    }
    $th = New-UiTheme $s.Theme $s.BackgroundRgb $s.TextRgb
    if ($live) { Set-UiTheme $th } else { $Script:Ui = @{ Theme = $th; Vt = $false; Active = $false; Painted = $false; Clear = $false } }
    Clear-UiScreen
    if ($th.Problem) { Write-Ui (' Colours: ' + $th.Problem) 'Yellow' }
}
function Show-UiColorMenu([string]$SettingsPath, [switch]$NoSave) {
    # K in a menu: choose a preset, or a background / text colour by RGB. S keeps the choice in $SettingsPath.
    while ($true) {
        $cur = $Script:Ui.Theme
        Write-UiSection 'Colours'
        $names = @(Get-UiPresetNames)
        for ($i = 0; $i -lt $names.Count; $i++) {
            $p = Get-UiPreset $names[$i]
            $mark = ' '; if ($p.Name -eq $cur.Name) { $mark = '*' }
            Write-Ui ('  ' + $mark + ('[' + ($i + 1) + ']').PadLeft(4) + ' ' + $p.Name.PadRight(13) + ' ') 'Cyan' -NoNewline
            Write-Ui $p.About 'Gray'
        }
        $bt = 'preset'; if ($cur.Custom) { $b = $cur.Roles.Bg; $t = $cur.Roles.Text; $bt = ('background {0},{1},{2}  text {3},{4},{5}' -f $b.R, $b.G, $b.B, $t.R, $t.G, $t.B) }
        Write-Ui ('  Now: ' + $cur.Name + ', ' + $bt + ', contrast ' + $cur.Contrast + $(if ($Script:Ui.Vt) { ', 24-bit colour' } else { ', 16 console colours' })) 'DarkGray'
        Write-Ui '  Sample: ' 'Gray' -NoNewline; Write-Ui 'title ' 'Cyan' -NoNewline; Write-Ui 'OK ' 'Green' -NoNewline; Write-Ui 'warning ' 'Yellow' -NoNewline; Write-Ui 'failed ' 'Red' -NoNewline; Write-Ui 'hint' 'DarkGray'
        $keys = @('1-' + $names.Count + '=preset', 'B=background RGB', 'T=text RGB', 'R=reset to Console')
        if ($NoSave -or -not (Get-Command Save-UiSettings -ErrorAction SilentlyContinue)) { $NoSave = $true } else { $keys += 'S=save for next time' }
        $keys += 'Enter=back'
        Write-UiKeys $keys
        $a = "$(Read-Host ' Colour')".Trim()
        if (-not $a) { return }
        $bg = ''; $tx = ''; if ($cur.Custom) { $bg = ('{0},{1},{2}' -f $cur.Roles.Bg.R, $cur.Roles.Bg.G, $cur.Roles.Bg.B); $tx = ('{0},{1},{2}' -f $cur.Roles.Text.R, $cur.Roles.Text.G, $cur.Roles.Text.B) }
        $new = $null
        if ($a -match '^\d{1,2}$' -and [int]$a -ge 1 -and [int]$a -le $names.Count) { $new = New-UiTheme $names[[int]$a - 1] '' '' }
        elseif ($a -match '^(?i)b$') { $v = "$(Read-Host ' Background colour (#RRGGBB or R,G,B, e.g. #0A1F33 or 10,31,51)')".Trim(); if ($v) { $new = New-UiTheme $cur.Name $v $tx } }
        elseif ($a -match '^(?i)t$') { $v = "$(Read-Host ' Text colour (#RRGGBB or R,G,B, e.g. #E6EEF5)')".Trim(); if ($v) { $new = New-UiTheme $cur.Name $bg $v } }
        elseif ($a -match '^(?i)r$') { $new = New-UiTheme 'Console' '' '' }
        elseif ($a -match '^(?i)s$' -and -not $NoSave) {
            # Save-UiSettings lives outside this block, in the scripts that may write (never in the Extractor)
            Save-UiSettings $SettingsPath $cur.Name $bg $tx
            continue
        } else { Write-Ui (' No choice ' + $a + '.') 'Yellow'; continue }
        if (-not $new) { continue }
        Set-UiTheme $new
        Clear-UiScreen
        if ($new.Problem) { Write-Ui (' ' + $new.Problem) 'Yellow' }
    }
}
# VMM-UI-END
function Save-UiSettings([string]$Path, [string]$Name, [string]$Bg, [string]$Text) {
    # S in the colour menu: keeps the colour choice for every VMM host script on this host (three lines, no host data)
    try {
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
        [IO.File]::WriteAllText($Path, ('Theme=' + $Name + "`r`nBackgroundRgb=" + $Bg + "`r`nTextRgb=" + $Text + "`r`n"))
        Write-Ui (' Saved: ' + $Path + ' (used by every VMM host script on this host; delete the file to forget it).') 'Green'
    } catch { Write-Ui (' Could not save ' + $Path + ': ' + $_.Exception.Message) 'Red' }
}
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
        # Policy (Kay 2026-12-09): at least -MinFreeGB (50 GB) free before an upgrade; Microsoft's own floor is about 20 GB
        if ($free -lt $MinFreeGB) { Bad ('  C: free  ' + $free + ' GB of ' + $size + ' GB: below the ' + $MinFreeGB + ' GB the upgrade policy asks for. Free space (Cleanup, SetupClean) or extend the disk after hours.'); $warn++ }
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
    # Main menu: title bar, change window, read-only tools, change tools (locked in business hours), key bar
    while ($true) {
        $w = Get-Window
        Write-Host ''
        Write-UiTitle ('VmmRepair ' + $RepairVersion + '  |  ' + $Script:HostInfo.Name + '  |  ' + $Script:HostInfo.OS) ((Get-Date).ToString('ddd HH:mm', $Script:Inv))
        # Write-Ui, not Good / Warn: the menu is not part of the report
        if ($w.Allowed) { Write-Ui (' CHANGE WINDOW OPEN (' + $w.Mode + ', Lisbon ' + $w.Zone.ToString('ddd HH:mm', $Script:Inv) + ')') 'Green' }
        else { Write-Ui (' BUSINESS HOURS (Lisbon ' + $w.Zone.ToString('ddd HH:mm', $Script:Inv) + '): read-only only. Changes from ' + $w.Next.ToString('ddd HH:mm', $Script:Inv)) 'Yellow' }
        Write-UiSection 'Read-only (any time)'
        foreach ($t in $Script:Tools) { if ($t[1] -eq 'R') { Write-UiItem $t[2] $t[0] $t[3] } }
        Write-UiSection 'Changes (after hours, typed confirmation)'
        foreach ($t in $Script:Tools) { if ($t[1] -eq 'C') { Write-UiItem $t[2] $t[0] $t[3] -Locked:(-not $w.Allowed) } }
        if (-not $w.Allowed) { Write-Ui '   (a machine nobody is using: run the script with -Tool <name> -Override -OverrideReason ''..'')' 'DarkGray' }
        Write-UiKeys @('C=copy screen', 'K=colours', 'S=save report and quit', 'Q=quit (report saved too)')
        $a = "$(Read-Host ' Choice')".Trim().ToUpper()
        if ($a -eq 'Q' -or $a -eq 'S' -or $a -eq '') { return }
        if ($a -eq 'C') { [void](Copy-UiScreen); continue }
        if ($a -eq 'K') { Show-UiColorMenu $Script:UiFile; continue }
        $t = Get-ToolRow $a
        if (-not $t) { foreach ($x in $Script:Tools) { if ($x[0].ToUpper() -eq $a) { $t = $x } } }
        if (-not $t) { Write-Ui (' No tool ' + $a + '.') 'Yellow'; continue }
        Clear-UiScreen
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
    elseif ($MinFreeGB -lt 1 -or $MinFreeGB -gt 2000) { Bad ' -MinFreeGB must be 1 to 2000.'; $code = 2 }
    elseif ($At) {
        try { [void][DateTime]::Parse($At, $Script:Inv) } catch { Bad ' -At must be yyyy-MM-ddTHH:mm:ssZ.'; $code = 2 }
    }
    if ($code -eq 0) {
        $Script:HostInfo = Get-HostInfo
        if ($Tool) {
            Info (' VmmRepair ' + $RepairVersion + ' - ' + $Script:HostInfo.Name + ' - ' + $Script:HostInfo.OS + $(if ($DryRun) { ' - DRY RUN' } else { '' }))
            Invoke-Tool $Tool
        } elseif (Test-Interactive) { Initialize-Ui $Theme $BackgroundRgb $TextRgb $ClearScreen $Script:UiFile; Show-Menu }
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
Restore-UiConsole
exit $code
