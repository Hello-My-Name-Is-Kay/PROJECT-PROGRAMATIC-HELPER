<#
.SYNOPSIS
    VmMaintenance FALLBACK - the last fallback on a host: no vmm, no laptop, no network needed.
    Reads everything useful about THIS host and guides you through patching and upgrading Windows and SQL Server.
.DESCRIPTION
    Use it when nothing else works: vmm cannot reach the host and no Extractor was built for it.
    Copy this file and its companion VmmFallback.psd1 (same folder) to the host, then:

        powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmFallback.ps1

    (Bypass applies to this one process only; nothing on the host is reconfigured.)

    The companion file holds every setting, the OS upgrade path, the SQL support matrix, the steps and the
    advice text. The script checks it first and stops (exit 2) naming the bad entry when it is wrong.

    GUIDE (the default in a console): reads the host, then shows the steps
        Snapshot, Precheck, WindowsPatch, SqlPatch, SqlUpgrade, OsUpgrade, Disk, Postcheck, Finish
    Every step shows its advice first and offers:
        R  Run it (automated; after hours only, administrator, typed YES)
        G  Guidance only (the manual instructions and exact commands for this host, nothing is changed)
        T  Stage media (copy from the media folder into C:\Temp; allowed during business hours)

    SNAPSHOT (-Snapshot, the default without a console): read-only. Writes one result file
    VMMF_<HOST>_<time>.txt (Key=Value, NOT encrypted) and the log into the work folder (C:\Temp\VmmFallback).

    RULES (same as vmm): servers go to Windows Server 2025 one supported hop at a time with 2019 as a milestone;
    Windows 8 / 8.1 / 10 go to Windows 11 Enterprise; an older client OS (Windows 7, Vista, XP) is never changed
    without -Order "<reason>"; warnings for Server 2008 (not R2), physical machines, domain controllers and clusters;
    Mon-Fri 08:00-17:00 Lisbon only reads and staging into C:\Temp; disk growth is done in Azure (VM
    deallocated, after a snapshot); patch and upgrade media come from a local folder only (nothing is ever
    downloaded); every change asks you to confirm the rollback snapshot/backup and, where management warnings
    apply, that management was informed; the script never reboots the host.

    Compatible with Windows PowerShell 2.0 to 5.1 and PowerShell 7.

    EXIT CODES
        0  done
        1  unexpected error (the message says where)
        2  usage error, or the companion file is missing or invalid
        3  blocked by the time window (business hours: reads and staging only)
        5  refused by policy or a safety check (client OS, no fresh SQL backup, pending reboot, ...)
        6  another copy of this script is running on this host
        7  snapshot saved, but some reads failed (listed as Problem= in the result)
        8  cancelled (YES not typed)
        9  done, a reboot is needed
       10  needs administrator rights (right-click > Run as administrator)
.PARAMETER Snapshot
    Read-only snapshot, save the result file, exit (0 or 7).
.PARAMETER Guide
    Interactive menu (the default when a console is available).
.PARAMETER Check
    Only validate the companion file and exit (0 valid, 2 invalid).
.PARAMETER Step
    Open one step directly: Snapshot, Precheck, WindowsPatch, SqlPatch, SqlUpgrade, OsUpgrade, Disk, Postcheck, Finish.
.PARAMETER Action
    With -Step: Guide (default; manual instructions only), Run (automated, asks for YES) or Stage (copy media).
.PARAMETER Instance
    With -Step SqlPatch/SqlUpgrade: the SQL instance name (MSSQLSERVER for the default instance).
.PARAMETER DataFile
    Companion file path (default: VmmFallback.psd1 next to this script).
.PARAMETER WorkDir
    Work folder override (must be under C:\Temp).
.PARAMETER MediaDir
    Media folder override (local folder or mounted ISO drive; nothing is downloaded).
.PARAMETER Order
    The order reason that allows changes on a client OS (Windows 10/11). At least 10 characters; logged.
.PARAMETER SetupLogs
    Also keep the bulky setup logs for this run: copies setuperr/setupact (Panther, Rollback), CompatData*.xml and
    CBS.log into <WorkDir>\SetupLogs_<time> (read-only on the originals) and adds 20 error lines per log to the
    result. Off by default: the Windows error code, its phase, source and log line are always read without it.
.PARAMETER Theme
    Colour preset: Console (default: this window's own colours), Iceberg, Midnight, Graphite, Forest, Amber,
    HighContrast, Light. Also in the menu (K = colours; S there keeps the choice in C:\Temp\VmmUi.txt).
.PARAMETER BackgroundRgb
    Background colour, #RRGGBB or R,G,B (24-bit colour consoles; elsewhere the nearest console colour).
.PARAMETER TextRgb
    Text colour, #RRGGBB or R,G,B. Text on a background with contrast below 2 is refused.
.PARAMETER ClearScreen
    Ask (default): after loading, asks whether to clear the screen. Yes / No: no question.
.PARAMETER NoColor
    Plain output.
.PARAMETER Help
    Show this usage and exit 0.
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmFallback.ps1
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmFallback.ps1 -Snapshot
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmFallback.ps1 -Step SqlPatch -Action Guide -Instance MSSQLSERVER
#>
param(
    [switch]$Snapshot,
    [switch]$Guide,
    [switch]$Check,
    [string]$Step,
    [string]$Action = 'Guide',
    [string]$Instance,
    [string]$DataFile,
    [string]$WorkDir,
    [string]$MediaDir,
    [string]$Order,
    [switch]$SetupLogs,
    [string]$Theme = '',
    [string]$BackgroundRgb = '',
    [string]$TextRgb = '',
    [string]$ClearScreen = 'Ask',
    [switch]$NoColor,
    [switch]$Help
)

$FallbackVersion = '2.26.0'
$ErrorActionPreference = 'Stop'
$Script:SelfPath = $MyInvocation.MyCommand.Path
$Script:Inv = [Globalization.CultureInfo]::InvariantCulture
$Script:Problems = @()
$Script:StepIds = @('Snapshot', 'Precheck', 'WindowsPatch', 'SqlPatch', 'SqlUpgrade', 'OsUpgrade', 'Disk', 'Postcheck', 'Finish')
$Script:Code = @{ Ok = 0; Error = 1; Usage = 2; Window = 3; Policy = 5; Locked = 6; Partial = 7; Cancelled = 8; Reboot = 9; Admin = 10 }

# ============================================================== output
function Say([string]$Text, [string]$Color) {
    if ($NoColor -or -not $Color) { Write-Host $Text } elseif ($Script:Ui -and $Script:Ui.Active) { Write-Ui $Text $Color } else { Write-Host $Text -ForegroundColor $Color }
}
function Info([string]$t) { Say $t 'Cyan' }        # titles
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

# ============================================================== sanitizing (log and Problem lines)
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
function Add-Problem([string]$What, $Err) {
    $m = ''
    if ($Err) { try { $m = $Err.Exception.Message } catch { $m = "$Err" } }
    $t = Protect-Text ($What + ': ' + $m)
    if ($t.Length -gt 160) { $t = $t.Substring(0, 160) }
    $Script:Problems += $t
}
function Num($v) { if ($null -eq $v -or "$v" -eq '') { '' } else { ([double]$v).ToString($Script:Inv) } }
function ConvertTo-Ascii([string]$Text) { if (-not $Text) { return '' }; ($Text -replace '[^\x20-\x7E]', '').Trim() }

# ============================================================== companion file
function Get-DefaultDataFile {
    $dir = '.'
    if ($Script:SelfPath) { $dir = Split-Path -Parent $Script:SelfPath }
    Join-Path $dir 'VmmFallback.psd1'
}
function Read-Companion([string]$Path) {
    # Import-LocalizedData reads a .psd1 in restricted language mode (data only) and exists since PowerShell 2.0.
    if (-not (Test-Path -LiteralPath $Path)) { throw "Companion file not found: $Path (keep VmmFallback.psd1 next to the script, or pass -DataFile)." }
    $full = (Resolve-Path -LiteralPath $Path).ProviderPath
    $data = $null
    Import-LocalizedData -BindingVariable data -BaseDirectory (Split-Path -Parent $full) -FileName (Split-Path -Leaf $full) -ErrorAction Stop
    if (-not ($data -is [hashtable])) { throw "Companion file $Path is not a PowerShell data file (@{ ... })." }
    $data
}
function Test-IsText($v) { $v -is [string] }
function Test-IsNumber($v) { $v -is [int] -or $v -is [long] -or $v -is [double] -or $v -is [decimal] }
function Test-IsList($v) { $v -is [array] -or $v -is [Collections.IList] }
function Test-Companion($Data) {
    # Returns one line per problem ('' list = valid). Each line names the key so the user can fix it.
    $p = @()
    if (-not ($Data -is [hashtable])) { return @('The file is not a hashtable (@{ ... }).') }
    if ($Data['SchemaVersion'] -ne 1) { $p += "SchemaVersion must be 1 (found '$($Data['SchemaVersion'])')." }
    $s = $Data['Settings']
    if (-not ($s -is [hashtable])) { $p += 'Settings is missing or not a hashtable.'; $s = @{} }
    foreach ($k in 'TargetOs', 'TargetOsMatch', 'TimeZoneId', 'BusinessStart', 'BusinessEnd', 'WorkDir', 'MediaDir') {
        if (-not (Test-IsText $s[$k]) -or -not $s[$k]) { $p += "Settings.$k is missing or not text." }
    }
    foreach ($k in 'MinFreeGBPatch', 'MinFreeGBSql', 'MinFreeGBOsUpgrade', 'SqlBackupMaxAgeHours', 'EventLogHours') {
        if (-not (Test-IsNumber $s[$k]) -or $s[$k] -le 0) { $p += "Settings.$k must be a number above 0." }
    }
    $days = @('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday')
    if (-not (Test-IsList $s['BusinessDays']) -and -not (Test-IsText $s['BusinessDays'])) { $p += 'Settings.BusinessDays must be a list of day names.' }
    else { foreach ($d in @($s['BusinessDays'])) { if ($days -notcontains "$d") { $p += "Settings.BusinessDays: '$d' is not a day name (Monday..Sunday)." } } }
    if ($s.ContainsKey('Holidays')) {
        foreach ($h in @($s['Holidays'])) {
            if ($null -eq $h) { continue }
            $ok = $true; try { [void][DateTime]::ParseExact("$h", 'yyyy-MM-dd', $Script:Inv) } catch { $ok = $false }
            if (-not $ok) { $p += "Settings.Holidays: '$h' is not a yyyy-MM-dd date." }
        }
    }
    $st = $null; $en = $null
    try { $st = [TimeSpan]::Parse("$($s['BusinessStart'])") } catch { $p += "Settings.BusinessStart '$($s['BusinessStart'])' is not HH:mm." }
    try { $en = [TimeSpan]::Parse("$($s['BusinessEnd'])") } catch { $p += "Settings.BusinessEnd '$($s['BusinessEnd'])' is not HH:mm." }
    if ($null -ne $st -and $null -ne $en -and $st -ge $en) { $p += 'Settings.BusinessStart must be before Settings.BusinessEnd.' }
    if ((Test-IsText $s['WorkDir']) -and $s['WorkDir'] -and -not (Test-UnderTemp $s['WorkDir'])) { $p += "Settings.WorkDir must be a folder under C:\Temp (project rule), found '$($s['WorkDir'])'." }
    if ($s.ContainsKey('WinErrorDays') -and (-not (Test-IsNumber $s['WinErrorDays']) -or $s['WinErrorDays'] -lt 1)) { $p += 'Settings.WinErrorDays must be a number of days (1 or more).' }
    if ($s.ContainsKey('SetupLogLines') -and (-not (Test-IsNumber $s['SetupLogLines']) -or $s['SetupLogLines'] -lt 0 -or $s['SetupLogLines'] -gt 200)) { $p += 'Settings.SetupLogLines must be a number from 0 (off) to 200.' }
    if ($s.ContainsKey('CopySetupLogs') -and -not ($s['CopySetupLogs'] -is [bool])) { $p += 'Settings.CopySetupLogs must be $true or $false.' }
    if ($s.ContainsKey('DiskTiersGB')) { foreach ($t in @($s['DiskTiersGB'])) { if (-not (Test-IsNumber $t)) { $p += "Settings.DiskTiersGB: '$t' is not a number." } } }

    if (-not (Test-IsList $Data['OsPath']) -or @($Data['OsPath']).Count -eq 0) { $p += 'OsPath is missing or empty.' }
    else {
        $i = 0
        foreach ($e in @($Data['OsPath'])) {
            $i++
            if (-not ($e -is [hashtable])) { $p += "OsPath entry $i is not a hashtable."; continue }
            foreach ($k in 'Match', 'Name', 'State') { if (-not (Test-IsText $e[$k]) -or -not $e[$k]) { $p += "OsPath entry ${i}: $k is missing." } }
            if (@('Upgrade', 'Target', 'Newer', 'Unsupported') -notcontains "$($e['State'])") { $p += "OsPath entry ${i}: State must be Upgrade, Target, Newer or Unsupported." }
            if ("$($e['State'])" -eq 'Upgrade' -and (-not $e['Next'] -or "$($e['NextBuild'])" -notmatch '^\d+$')) { $p += "OsPath entry ${i}: State Upgrade needs Next and a numeric NextBuild." }
        }
    }
    if (-not (Test-IsList $Data['SqlVersions']) -or @($Data['SqlVersions']).Count -eq 0) { $p += 'SqlVersions is missing or empty.' }
    else {
        $i = 0
        foreach ($e in @($Data['SqlVersions'])) {
            $i++
            if (-not ($e -is [hashtable])) { $p += "SqlVersions entry $i is not a hashtable."; continue }
            if (-not (Test-IsNumber $e['Major'])) { $p += "SqlVersions entry ${i}: Major must be a number (10.5 for 2008 R2)." }
            if (-not (Test-IsText $e['Name']) -or -not $e['Name']) { $p += "SqlVersions entry ${i}: Name is missing." }
            if (-not (Test-IsText $e['OnTarget']) -or ($e['OnTarget'] -and $e['OnTarget'] -notmatch '^(RTM|SP\d+)$')) { $p += "SqlVersions entry ${i}: OnTarget must be '', RTM or SPn." }
            if ($e.ContainsKey('OnMilestone') -and (-not (Test-IsText $e['OnMilestone']) -or ($e['OnMilestone'] -and $e['OnMilestone'] -notmatch '^(RTM|SP\d+)$'))) { $p += "SqlVersions entry ${i}: OnMilestone must be '', RTM or SPn." }
        }
    }
    if ($Data.ContainsKey('SqlUpgrade')) {
        $i = 0
        foreach ($e in @($Data['SqlUpgrade'])) {
            $i++
            if (-not ($e -is [hashtable])) { $p += "SqlUpgrade entry $i is not a hashtable."; continue }
            if (-not (Test-IsNumber $e['FromMajor'])) { $p += "SqlUpgrade entry ${i}: FromMajor must be a number." }
            if ("$($e['MinLevel'])" -notmatch '^(RTM|SP\d+)$') { $p += "SqlUpgrade entry ${i}: MinLevel must be RTM or SPn." }
            if (@($e['To']).Count -eq 0 -or -not @($e['To'])[0]) { $p += "SqlUpgrade entry ${i}: To must list at least one version name." }
        }
    }
    if ($Data.ContainsKey('Agents') -and -not ($Data['Agents'] -is [hashtable])) { $p += 'Agents must be a hashtable of name = service wildcards.' }

    if (-not (Test-IsList $Data['Steps']) -or @($Data['Steps']).Count -eq 0) { $p += 'Steps is missing or empty.' }
    else {
        $seen = @(); $i = 0
        foreach ($e in @($Data['Steps'])) {
            $i++
            if (-not ($e -is [hashtable])) { $p += "Steps entry $i is not a hashtable."; continue }
            $id = "$($e['Id'])"
            if ($Script:StepIds -notcontains $id) { $p += "Steps entry ${i}: Id '$id' is unknown (known: $($Script:StepIds -join ', '))." }
            elseif ($seen -contains $id) { $p += "Steps entry ${i}: Id '$id' is listed twice." }
            $seen += $id
            if (-not (Test-IsText $e['Title']) -or -not $e['Title']) { $p += "Steps.${id}: Title is missing." }
            foreach ($k in 'Advice', 'Manual') {
                if (-not $e.ContainsKey($k) -or @($e[$k]).Count -eq 0) { $p += "Steps.${id}: $k needs at least one line." }
                else { foreach ($l in @($e[$k])) { if (-not (Test-IsText $l)) { $p += "Steps.${id}: every $k line must be text." ; break } } }
            }
        }
        foreach ($must in 'Snapshot', 'Finish') { if ($seen -notcontains $must) { $p += "Steps must include $must." } }
    }
    $p
}
function Test-UnderTemp([string]$Path) {
    # A folder below C:\Temp (not C:\Temp itself), no '..' segment
    $p = "$Path".TrimEnd('\')
    ($p -match '^(?i)C:\\Temp(\\[^\\/:*?"<>|]+)+$') -and ($p -notmatch '\\\.\.?(\\|$)')
}
function Get-StepDef([string]$Id) { foreach ($e in @($Script:Data['Steps'])) { if ($e['Id'] -eq $Id) { return $e } }; $null }
function Expand-Text([string]$Line, $Map) {
    $t = $Line
    foreach ($k in $Map.Keys) { $t = $t.Replace('{' + $k + '}', "$($Map[$k])") }
    $t
}

# ============================================================== time window (Europe/Lisbon by default)
function Get-Window($S, [DateTime]$NowUtc) {
    $known = $true; $now = $NowUtc
    $tz = $null
    foreach ($id in @("$($S['TimeZoneId'])", 'Europe/Lisbon')) {
        if ($tz) { break }
        try { $tz = [TimeZoneInfo]::FindSystemTimeZoneById($id) } catch { }
    }
    if ($tz) { $now = [TimeZoneInfo]::ConvertTimeFromUtc($NowUtc, $tz) } else { $known = $false }
    $days = @($S['BusinessDays']); $hol = @(); foreach ($h in @($S['Holidays'])) { if ($h) { $hol += "$h" } }
    $start = [TimeSpan]::Parse("$($S['BusinessStart'])"); $end = [TimeSpan]::Parse("$($S['BusinessEnd'])")
    $isBiz = ($days -contains $now.DayOfWeek.ToString()) -and -not ($hol -contains $now.ToString('yyyy-MM-dd'))
    $inHours = $isBiz -and $now.TimeOfDay -ge $start -and $now.TimeOfDay -lt $end
    $allowed = -not $inHours
    $why = 'Maintenance window: changes are allowed.'
    if (-not $known) { $allowed = $false; $why = "Time zone '$($S['TimeZoneId'])' is unknown on this host: treated as business hours." }
    elseif ($inHours) { $why = "Business hours ($($S['BusinessStart'])-$($S['BusinessEnd']) $($S['TimeZoneId'])): only reads and staging into C:\Temp." }
    New-Object PSObject -Property @{ Local = $now; Known = $known; InHours = $inHours; ChangesAllowed = $allowed; Why = $why }
}

# ============================================================== OS and SQL rules
function Get-OsEntry([string]$Caption, $OsPath) {
    foreach ($e in @($OsPath)) { if ($e -and $Caption -like $e['Match']) { return $e } }
    $null
}
function Get-Policy($Facts, $Data, [string]$OrderReason) {
    $os = "$($Facts.OS)"
    $entry = Get-OsEntry $os $Data['OsPath']
    $scope = 'Unknown'; $why = "OS '$os' is not in the companion file's OsPath: guidance only."
    if (-not $os) { $why = 'The OS could not be read: guidance only.' }
    elseif ($os -notlike '*Server*' -and -not $entry) {
        if ($OrderReason) { $scope = 'ClientOsOrdered'; $why = "Client OS ($os): changes allowed by order: $OrderReason" }
        else { $scope = 'ClientOs'; $why = "Client OS ($os) is outside the policy (Windows 8 / 8.1 / 10 -> Windows 11 Enterprise): not touched without orders (use -Order ""<reason>"")." }
    } elseif ($os -notlike '*Server*' -and "$($entry['State'])" -eq 'Target' -and $Data['Settings']['ClientEdition'] -and $os -notlike ('*' + $Data['Settings']['ClientEdition'] + '*')) {
        $scope = 'InScope'; $why = "$os`: change the edition to $($Data['Settings']['ClientEdition']) (product key or subscription activation, no reinstall)."
    } elseif ($entry) {
        switch ("$($entry['State'])") {
            'Upgrade'     { $scope = 'InScope'; $tg = $Data['Settings']['TargetOs']; if ($os -notlike '*Server*') { $tg = ("$($Data['Settings']['ClientTargetOs']) $($Data['Settings']['ClientEdition'])").Trim() }; $why = "Upgrade towards $tg`: next hop $($entry['Next']). $($entry['Note'])".Trim() }
            'Target'      { $scope = 'AtTarget'; $why = "Already on the target OS ($os): patch only." }
            'Newer'       { $scope = 'NewerThanTarget'; $why = "Newer than the target ($os): never downgraded, patch only." }
            'Unsupported' { $scope = 'Unsupported'; $why = "$($entry['Name']): $($entry['Note'])" }
        }
    }
    $warn = @()
    if ($os -like '*Server 2008*' -and $os -notlike '*2008 R2*') { $warn += 'Windows Server 2008 (not R2): warn management before any change.' }
    if ($Facts.Platform -eq 'Physical') { $warn += 'Physical machine: warn management (no Azure snapshot or disk resize; make sure a full backup exists).' }
    if ($Facts.DomainController -eq 'Yes') { $warn += 'Domain controller: OS upgrade is guidance only (adprep, FSMO and replication checks first).' }
    if ($Facts.Cluster -eq 'Yes') { $warn += 'Failover cluster node: OS upgrade and SQL patching are guidance only (rolling procedure).' }
    if ($Facts.Exchange -eq 'Yes') { $warn += 'Exchange server: in-place OS upgrade is not supported, guidance only.' }
    $changeOk = @('InScope', 'AtTarget', 'NewerThanTarget', 'ClientOsOrdered') -contains $scope
    $osOk = ($scope -eq 'InScope') -and $entry -and "$($entry['State'])" -eq 'Upgrade' -and $Facts.DomainController -ne 'Yes' -and $Facts.Cluster -ne 'Yes' -and $Facts.Exchange -ne 'Yes'
    New-Object PSObject -Property @{ Scope = $scope; Why = $why; Warnings = $warn; ChangeOk = $changeOk; OsUpgradeOk = $osOk; Entry = $entry }
}
function Get-SqlMajor([string]$Version) {
    # 15.0.4355.3 -> 15; 10.50.6000.34 (2008 R2) -> 10.5
    if ("$Version" -notmatch '^(\d+)\.(\d+)') { return $null }
    $ma = [int]$Matches[1]; $mi = [int]$Matches[2]
    if ($ma -eq 10 -and $mi -ge 50) { return 10.5 }
    [double]$ma
}
function Get-LevelRank([string]$Level) {
    if ("$Level" -match '^SP(\d+)') { return [int]$Matches[1] }
    if ("$Level" -match '^RTM') { return 0 }
    -1
}
function Get-SqlVersionEntry($Major, $Data) {
    foreach ($e in @($Data['SqlVersions'])) { if ($null -ne $Major -and [double]$e['Major'] -eq [double]$Major) { return $e } }
    $null
}
function Get-SqlVerdict($Sql, $Data, [string]$OnOs) {
    # OK / PatchFirst (supported on that OS once patched) / UpgradeFirst (not supported there) / Unknown.
    # $OnOs = the OS of the coming hop; default: this host's next hop ($Script:Policy), else the target OS.
    # A hop up to the milestone (Windows Server 2019) is judged on the OnMilestone column, the last hop on OnTarget.
    if (-not $OnOs -and $Script:Policy -and $Script:Policy.Entry) { $OnOs = "$($Script:Policy.Entry['Next'])" }
    $tg = "$($Data['Settings']['TargetOs'])"; $ms = "$($Data['Settings']['MilestoneOs'])"
    $col = 'OnTarget'; $on = $tg
    if ($OnOs -and $OnOs -ne $tg -and $ms) { $col = 'OnMilestone'; $on = $ms }
    $e = Get-SqlVersionEntry (Get-SqlMajor $Sql.Version) $Data
    if (-not $e) { return New-Object PSObject -Property @{ Verdict = 'Unknown'; Why = "Version $($Sql.Version) is not in SqlVersions."; Name = '' } }
    if (-not $e.ContainsKey($col)) { $col = 'OnTarget'; $on = $tg }
    if (-not $e[$col]) { return New-Object PSObject -Property @{ Verdict = 'UpgradeFirst'; Why = "$($e['Name']) is not supported on $on. $($e['Note'])".Trim(); Name = $e['Name'] } }
    if ((Get-LevelRank $Sql.Level) -lt (Get-LevelRank $e[$col])) { return New-Object PSObject -Property @{ Verdict = 'PatchFirst'; Why = "$($e['Name']) $($Sql.Level) needs $($e[$col]) or later on $on."; Name = $e['Name'] } }
    New-Object PSObject -Property @{ Verdict = 'OK'; Why = "$($e['Name']) $($Sql.Level) is supported on $on."; Name = $e['Name'] }
}
function Get-SqlUpgradeOption($Sql, $Data) {
    $major = Get-SqlMajor $Sql.Version
    foreach ($e in @($Data['SqlUpgrade'])) {
        if ($null -ne $major -and [double]$e['FromMajor'] -eq $major) {
            $ok = (Get-LevelRank $Sql.Level) -ge (Get-LevelRank $e['MinLevel'])
            return New-Object PSObject -Property @{ To = @($e['To']); MinLevel = "$($e['MinLevel'])"; LevelOk = $ok; Note = "$($e['Note'])" }
        }
    }
    $null
}
function Select-ImageIndex($Images, [string]$EditionId, [bool]$IsCore) {
    # The install.wim index with the same edition (Standard/Datacenter) and the same desktop/core form as this host.
    # 0 when none or more than one match (the user then picks it from dism /Get-WimInfo).
    $dc = $EditionId -match 'Datacenter'
    $hits = @()
    foreach ($i in @($Images)) {
        if (-not $i) { continue }
        $n = "$($i.Name)"
        if (($n -match '(?i)datacenter') -ne $dc) { continue }
        $desktop = ($n -match '(?i)Desktop Experience') -or ($n -cmatch 'SERVER(STANDARD|DATACENTER)$')
        if ($desktop -eq $IsCore) { continue }
        $hits += [int]$i.Index
    }
    if ($hits.Count -eq 1) { return $hits[0] }
    0
}
function Get-NextDiskTier([double]$CurrentGB, $Tiers) {
    foreach ($t in @($Tiers)) { if ([double]$t -gt ($CurrentGB + 1)) { return [double]$t } }
    $null
}

# ============================================================== exit code helpers
function Get-NativeVerdict([string]$Tool, [int]$Exit) {
    # Exit codes of wusa / dism / SQL setup / Windows setup -> Ok | Reboot | Skip | Fail, with a plain message
    $r = 'Fail'; $m = ('exit code {0} (0x{1})' -f $Exit, $Exit.ToString('X8'))
    switch ($Exit) {
        0           { $r = 'Ok'; $m = 'done' }
        3010        { $r = 'Reboot'; $m = 'done, reboot needed' }
        1641        { $r = 'Reboot'; $m = 'done, reboot started by the installer' }
        2359302     { $r = 'Skip'; $m = 'already installed' }
        -2145124329 { $r = 'Skip'; $m = 'not applicable to this host' }
        -1047526896 { $r = 'Ok'; $m = 'compatibility scan: no issues' }
        -1047526904 { $r = 'Fail'; $m = 'compatibility scan: incompatible applications (see the setup logs)' }
        -1047526908 { $r = 'Fail'; $m = 'compatibility scan: edition or language cannot be kept with this media' }
        -1047526912 { $r = 'Fail'; $m = 'compatibility scan: this host is not eligible for the upgrade' }
        -1047526898 { $r = 'Fail'; $m = 'compatibility scan: not enough free disk space' }
    }
    if ($r -eq 'Fail' -and $Exit -ne 0) {
        # The Windows error behind the exit code, in words (0xC1900208 MOSETUP_E_COMPAT_INSTALLREQ_BLOCK: ...)
        $i = Get-WinErrorInfo ($Exit.ToString('X8')) ''
        if ($i.Name -and $m -notmatch [regex]::Escape($i.Name)) { $m += ' ' + $i.Name + ': ' + $i.Text }
    }
    New-Object PSObject -Property @{ Result = $r; Message = "${Tool}: $m"; Exit = $Exit }
}
function Get-SessionExitCode($Outcomes, [int]$ProblemCount) {
    # Guide session: 1 if a step failed, else 9 if a reboot is needed, else 7 if snapshot reads failed, else 0
    $o = @($Outcomes)
    if ($o -contains 1) { return 1 }
    if ($o -contains 9) { return 9 }
    if ($ProblemCount -gt 0) { return 7 }
    0
}

# ============================================================== reads (all read-only)
function Test-Admin {
    try {
        $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}
function Get-Wmi([string]$Class, [string]$Filter) {
    $cim = $Script:WmiUseCim   # never set on a host; the tests set it to reach both branches
    if ($null -eq $cim) { $cim = -not (Get-Command Get-WmiObject -ErrorAction SilentlyContinue) }
    if (-not $cim) {
        if ($Filter) { return Get-WmiObject -Class $Class -Filter $Filter -ErrorAction Stop }
        return Get-WmiObject -Class $Class -ErrorAction Stop
    }
    if ($Filter) { return Get-CimInstance -ClassName $Class -Filter $Filter -ErrorAction Stop }
    Get-CimInstance -ClassName $Class -ErrorAction Stop
}
function Get-PlatformName([string]$Manufacturer, [string]$Model, [bool]$AzureAgent) {
    # Physical only when no known hypervisor shows in the model or manufacturer (same list as the Extractor)
    if ($Manufacturer -like '*VMware*' -or $Model -like '*VMware*') { return 'VMware' }
    if ($Model -like '*Virtual Machine*') { if ($AzureAgent) { return 'Azure' }; return 'Hyper-V' }
    if ($Model -like '*KVM*' -or $Model -like '*VirtualBox*' -or $Model -like '*HVM domU*' -or $Model -like '*AHV*' -or $Model -like '*Standard PC*' -or
        $Manufacturer -like '*Xen*' -or $Manufacturer -like '*QEMU*' -or $Manufacturer -like '*Nutanix*' -or $Manufacturer -like '*innotek*' -or
        $Manufacturer -like '*Red Hat*' -or $Manufacturer -like '*oVirt*' -or $Manufacturer -like '*Amazon EC2*' -or $Manufacturer -like '*Google*') { return 'OtherVirtual' }
    'Physical'
}
function Get-RegValue([string]$Key, [string]$Name) {
    try { $p = Get-ItemProperty -LiteralPath $Key -Name $Name -ErrorAction Stop; return $p.$Name } catch { return $null }
}
function Get-SqlInstanceNames($Props) {
    $own = @('PSPath', 'PSParentPath', 'PSChildName', 'PSDrive', 'PSProvider')
    foreach ($n in @($Props.PSObject.Properties)) { if ($own -notcontains $n.Name) { $n } }
}
function Get-SqlInstances {
    # Every SQL Server instance: 64-bit registry view first, then the 32-bit one (Wow6432Node). Registry + service only.
    $roots = @(@{ Path = 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server'; Bits = '64-bit' }, @{ Path = 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Microsoft SQL Server'; Bits = '32-bit' })
    $out = @(); $seen = @()
    foreach ($r in $roots) {
        $k = $r.Path + '\Instance Names\SQL'
        if (-not (Test-Path $k)) { continue }
        foreach ($n in @(Get-SqlInstanceNames (Get-ItemProperty $k))) {
            if (-not $n -or $seen -contains $n.Name) { continue }
            $seen += $n.Name
            $setup = $r.Path + '\' + $n.Value + '\Setup'
            $ver = "$(Get-RegValue $setup 'PatchLevel')"; if (-not $ver) { $ver = "$(Get-RegValue $setup 'Version')" }
            $sp = Get-RegValue $setup 'SP'
            $lvl = 'RTM'; if ($sp -and [int]$sp -gt 0) { $lvl = 'SP' + $sp }
            $svcName = 'MSSQL$' + $n.Name; if ($n.Name -eq 'MSSQLSERVER') { $svcName = 'MSSQLSERVER' }
            $svc = $null; try { $svc = Get-Service -Name $svcName -ErrorAction Stop } catch { }
            $state = 'NotFound'; if ($svc) { $state = "$($svc.Status)" }
            $clu = 'No'; if (Test-Path ($r.Path + '\' + $n.Value + '\Cluster')) { $clu = 'Yes' }
            $out += New-Object PSObject -Property @{
                Name = $n.Name; Id = "$($n.Value)"; Bits = $r.Bits; Version = $ver; Level = $lvl; Update = ''
                Edition = "$(Get-RegValue $setup 'Edition')"; Service = $state; Clustered = $clu; Hadr = ''
                Databases = ''; Stale = @(); Live = $false; LiveError = ''
            }
        }
    }
    $out
}
function Invoke-SqlQuery([string]$InstanceName, [string]$Query) {
    # Local shared-memory connection (lpc:), Windows authentication, no network. Returns rows as object arrays.
    $ds = 'lpc:.'; if ($InstanceName -ne 'MSSQLSERVER') { $ds = 'lpc:.\' + $InstanceName }
    $cn = New-Object Data.SqlClient.SqlConnection ('Data Source=' + $ds + ';Integrated Security=SSPI;Connect Timeout=5;Application Name=VmmFallback')
    try {
        $cn.Open()
        $cmd = $cn.CreateCommand(); $cmd.CommandText = $Query; $cmd.CommandTimeout = 30
        $rd = $cmd.ExecuteReader()
        $rows = @()
        while ($rd.Read()) { $v = New-Object object[] $rd.FieldCount; [void]$rd.GetValues($v); $rows += ,$v }
        $rd.Close()
        return ,$rows
    } finally { $cn.Close() }
}
function Update-SqlLive($Sql, [double]$MaxAgeHours) {
    # Live details when the service runs and this account may log in: level, CU, HADR, databases, backup age.
    if ($Sql.Service -ne 'Running') { return }
    try {
        $r = Invoke-SqlQuery $Sql.Name "SELECT CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(64)), CAST(SERVERPROPERTY('ProductLevel') AS nvarchar(64)), CAST(SERVERPROPERTY('ProductUpdateLevel') AS nvarchar(64)), CAST(SERVERPROPERTY('Edition') AS nvarchar(128)), CAST(SERVERPROPERTY('IsClustered') AS int), CAST(SERVERPROPERTY('IsHadrEnabled') AS int)"
        $row = $r[0]
        if ($row[0] -isnot [DBNull]) { $Sql.Version = "$($row[0])" }
        if ($row[1] -isnot [DBNull]) { $Sql.Level = "$($row[1])" }
        if ($row[2] -isnot [DBNull]) { $Sql.Update = "$($row[2])" }
        if ($row[3] -isnot [DBNull]) { $Sql.Edition = "$($row[3])" }
        if ($row[4] -isnot [DBNull] -and [int]$row[4] -eq 1) { $Sql.Clustered = 'Yes' }
        $Sql.Hadr = 'No'; if ($row[5] -isnot [DBNull] -and [int]$row[5] -eq 1) { $Sql.Hadr = 'Yes' }
        $db = Invoke-SqlQuery $Sql.Name "SELECT d.name, DATEDIFF(hour, MAX(b.backup_finish_date), GETDATE()) FROM sys.databases d LEFT JOIN msdb.dbo.backupset b ON b.database_name = d.name AND b.type = 'D' WHERE d.name <> 'tempdb' AND d.state = 0 GROUP BY d.name"
        $Sql.Databases = "$(@($db).Count)"
        $stale = @()
        foreach ($d in @($db)) {
            if (-not $d) { continue }
            if ($d[1] -is [DBNull]) { $stale += ("$($d[0])" + '|never') }
            elseif ([double]$d[1] -gt $MaxAgeHours) { $stale += ("$($d[0])" + '|' + $d[1] + 'h') }
        }
        $Sql.Stale = $stale
        $Sql.Live = $true
    } catch {
        $Sql.LiveError = Protect-Text $_.Exception.Message
        Add-Problem ('SQL ' + $Sql.Name + ' (login needed for level and backup checks)') $_
    }
}
function Get-PendingReboot {
    $why = @()
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $why += 'servicing' }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $why += 'Windows Update' }
    $sm = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' 'PendingFileRenameOperations'
    if ($sm) { $why += 'file renames' }
    $why
}
function ConvertTo-Date($Text) {
    if ($Text -is [DateTime]) { return $Text }
    foreach ($f in 'M/d/yyyy', 'yyyyMMdd', 'yyyy-MM-dd') { try { return [DateTime]::ParseExact("$Text", $f, $Script:Inv) } catch { } }
    try { return [DateTime]::Parse("$Text", $Script:Inv) } catch { }
    $null
}
function Get-EventCount([string]$Log, [double]$Hours) {
    try {
        $ev = @(Get-WinEvent -FilterHashtable @{ LogName = $Log; Level = 1, 2; StartTime = (Get-Date).AddHours(-$Hours) } -MaxEvents 1000 -ErrorAction Stop)
    } catch {
        if ("$($_.FullyQualifiedErrorId)" -like 'NoMatchingEventsFound*') { return New-Object PSObject -Property @{ Count = 0; Top = '' } }
        throw
    }
    $top = @($ev | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First 3 | ForEach-Object { $_.Name + ' x' + $_.Count })
    New-Object PSObject -Property @{ Count = $ev.Count; Top = ($top -join ', ') }
}
# ============================================================== Windows error codes (upgrade, setup, servicing)
# VMM-WINERROR-BEGIN  (same text in VmmHostAgent.ps1 and VmmFallback.ps1; a test checks they match)
# The Windows error (0xC1900101-0x4000D, 0x800F0922, ...) is ALWAYS read; the bulky setup logs (Panther,
# $WINDOWS.~BT, CBS.log) are never carried whole: only the lines that name an error code are read, from the end of
# each file. Optional excerpt lines (SetupLogLines) and copies of the logs (Fallback -SetupLogs) are off by default.
# Sources: learn.microsoft.com windows/deployment/upgrade/upgrade-error-codes (result code + extend code = phase and
# operation), troubleshoot/windows-client/setup-upgrade-and-drivers/windows-10-upgrade-resolution-procedures, and
# windows/deployment/upgrade/windows-error-reporting (Application event 1001 WinSetupDiag02: P4 result, P5 code, P6 extend).
function Get-WinErrorInfo([string]$Code, [string]$Extend, [string]$Source, [string]$Detail) {
    # Plain meaning of a Windows error code: Name, Text (what it means), Hint (what to do), Phase, Operation, Family,
    # Gle (the gle= last Win32 error on the log line, decoded). Without an extend code the phase and operation come
    # from where the line was found and what it says (Rollback folder, NewOs, pre-OOBEBoot, MigApply...), marked
    # '(from the log)'. A bare Win32 code (0x0000001F, gle=0x00000005) is read as its 0x8007xxxx HRESULT.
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
        '8007001F' = @('ERROR_GEN_FAILURE', 'A device attached to the system is not functioning (Win32 31). In data migration it often means a user profile that cannot be loaded.', 'Find the device, driver or profile in the log line; update, detach or remove it.')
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
        'C1900100' = @('MOSETUP_E_VERSION_MISMATCH', 'Unexpected version of the setup platform files.', 'Use complete, unmodified media of one version.')
        'C1900102' = @('MOSETUP_E_SHUTDOWN_BLOCK', 'Setup could not create or remove its shutdown block.', 'Reboot and run setup again.')
        'C1900103' = @('MOSETUP_E_COMPAT_TIMEOUT', 'Compatibility issues were not resolved in time.', 'Run the compatibility scan, fix what it lists, then run setup again.')
        'C1900106' = @('MOSETUP_E_TERMINATE_PROCESS', 'Setup was terminated.', 'Usually a consequence: look for the first error before it (setuperr.log, Rollback).')
        'C1900108' = @('MOSETUP_E_REPORTING', 'An error occurred and the result was consolidated for telemetry.', 'Look for the first error before it.')
        'C1900109' = @('MOSETUP_E_COMPAT_TERMINATE', 'Setup stopped during the actionable compatibility phase.', 'Run the compatibility scan and fix what it lists.')
        'C190010A' = @('MOSETUP_E_UNKNOWN_CMD_LINE', 'Setup was started with an unknown command-line switch.', 'Check the setup.exe switches for this Windows version.')
        'C190010C' = @('MOSETUP_E_AUTOMATION_INVALID', 'The automation (unattend) information is invalid.', 'Check the unattend or /pkey and other switches.')
        'C190010E' = @('MOSETUP_E_EULA_ACCEPT_REQUIRED', 'The license terms must be accepted.', 'Run setup with /eula accept (Windows 10 1709 and later) or accept them in the dialog.')
        'C1900110' = @('MOSETUP_E_EULA_CANCEL', 'Setup ended as cancelled (Microsoft: cancelled at the license agreement).', 'Usually a consequence after a rollback: the cause is the first error before it.')
        'C1900111' = @('MOSETUP_E_ADVERTISE_CANCEL', 'Setup was cancelled at the advertisement.', 'Usually a consequence: look for the first error before it.')
        'C1900112' = @('MOSETUP_E_TARGET_DRIVE_NOT_FOUND', 'Setup could not find a target drive letter.', 'Check the system drive is online and has a drive letter.')
        'C1900113' = @('MOSETUP_E_EULA_DECLINED', 'The license terms were declined.', 'Run setup again and accept the license terms.')
        'C1900120' = @('MOSETUP_E_EULA_TIMEOUT', 'The license terms were not accepted in time.', 'Run setup again with /eula accept.')
        'C1900121' = @('MOSETUP_E_ADVERTISE_TIMEOUT', 'The advertisement was not accepted in time.', 'Run setup again unattended.')
        'C1900122' = @('MOSETUP_E_DOWNLOADDISKSPACE_TIMEOUT', 'Download disk space issues were not resolved in time.', 'Free space on C:, then run setup again.')
        'C1900123' = @('MOSETUP_E_INSTALLDISKSPACE_TIMEOUT', 'Install disk space issues were not resolved in time.', 'Free space on C: or extend the disk, then run setup again.')
        'C1900124' = @('MOSETUP_E_COMPAT_SYSREQ_TIMEOUT', 'Minimum requirement issues were not resolved in time.', 'Check the requirements of the target Windows.')
        'C1900126' = @('MOSETUP_E_GATHER_OS_STATE_SIGNATURE', 'GatherOsState has an invalid signature.', 'Use fresh, unmodified media.')
        'C1900127' = @('MOSETUP_E_UNINSTALL_ALLOWED_ABORT', 'Setup was stopped to keep the uninstall option.', 'Remove the previous Windows.old (Disk Cleanup) when allowed, then run setup again.')
        'C1900128' = @('MOSETUP_E_MISSING_TASK', 'A required setup task is missing.', 'Use complete media; reboot and run setup again.')
        'C1900129' = @('MOSETUP_E_UPDATEMEDIA_REQUESTED', 'A newer setup will start to continue.', 'Not an error by itself.')
        'C190012F' = @('MOSETUP_E_FINALIZE_ALREADY_REQUESTED', 'A finalize operation was already requested.', 'Reboot to let setup finish.')
        'C1900130' = @('MOSETUP_E_INSTALL_HASH_MISSING', 'The instance hash was not found.', 'Use fresh media.')
        'C1900131' = @('MOSETUP_E_INSTALL_HASH_MISMATCH', 'The instance hash does not match.', 'Use fresh media.')
        'C19001E0' = @('MOSETUP_E_GATHER_OS_STATE_FAILED', 'GatherOsState failed to run.', 'Reboot and run setup again from fresh media.')
        'C19001E1' = @('MOSETUP_E_PROCESS_SUSPENDED', 'The setup process was suspended.', 'Run setup again and keep the session active.')
        'C19001E2' = @('MOSETUP_E_PREINSTALL_SCRIPT_FAILED', 'A preinstall script failed.', 'Check the custom setup scripts (setupconfig.ini, SetupComplete).')
        'C19001E3' = @('MOSETUP_E_PRECOMMIT_SCRIPT_FAILED', 'A precommit script failed.', 'Check the custom setup scripts.')
        'C19001E4' = @('MOSETUP_E_FAILURE_SCRIPT_FAILED', 'The failure script failed.', 'Check the custom setup scripts.')
        'C19001E5' = @('MOSETUP_E_SCRIPT_TIMEOUT', 'A setup script took too long.', 'Check the custom setup scripts.')
        'C1900203' = @('MOSETUP_E_COMPAT_DOWNLOADREQ_CANCEL', 'Setup stopped: download requirements not met.', 'Upgrade from local media.')
        'C1900205' = @('MOSETUP_E_COMPAT_MIGCHOICE_CANCEL', 'Setup stopped: the migration choice is not possible.', 'Use media of the same edition, language and architecture.')
        'C1900207' = @('MOSETUP_E_COMPAT_DEVICEREQ_CANCEL', 'Setup stopped: a device or driver failed the device scan.', 'Update or remove the device driver named in the compatibility report.')
        'C190020A' = @('MOSETUP_E_COMPAT_RECOVERYREQ_BLOCK', 'Recovery requirements are not met.', 'Check the recovery partition (reagentc /info).')
        'C190020C' = @('MOSETUP_E_DOWNLOADDISKSPACE_BLOCK', 'Not enough disk space to download the payload.', 'Free space on C: or extend the disk.')
        'C190020F' = @('MOSETUP_E_INSTALLDISKSPACE_CANCEL', 'Setup stopped: not enough disk space to install.', 'Free space on C: or extend the disk.')
        'C1900211' = @('MOSETUP_E_DOWNLOAD_UNPACK_DISKSPACE_BLOCK', 'Not enough disk space to download and unpack the media.', 'Free space on C: or extend the disk.')
        'C1900213' = @('MOSETUP_E_NO_OFFER_FOUND', 'No upgrade offer matches this machine.', 'Upgrade from local media.')
        'C1900214' = @('MOSETUP_E_UNSUPPORTED_VERSION', 'This setup tool version is not supported.', 'Use current media.')
        'C1900220' = @('MOSETUP_E_COMPAT_REPORT_NOT_DISPLAYED', 'The compatibility report could not be shown.', 'Run the scan with /quiet and read CompatData*.xml.')
        'C1900403' = @('MOSETUP_E_UA_CORRUPT_PAYLOAD_FILES', 'The payload files are corrupt.', 'Copy the media again and check its hash.')
        'C1900405' = @('MOSETUP_E_UA_BOX_CRASHED', 'The installation process ended unexpectedly.', 'Reboot and run setup again; look for the first error before it.')
        'C1800104' = @('SETUP_DOWNLOAD_TASK_CANCELLED', 'A setup download / dynamic update task was cancelled (CDlpTask::Cancel). Not in the Microsoft list: named from the log.', 'Usually a consequence of setup stopping: the cause is the first error before it.')
        '80070004' = @('WIN32_4 (passed on)', 'Error 4 handed on by the step that failed before it (in setup apply lines it is not "too many open files"); not a cause by itself.', 'Use the error just before it in the same log (MigApply, SP) for the real cause.')
        'C180010A' = @('SETUP_DOWNLOAD_TASK_CANCEL', 'A setup download / dynamic update task was cancelled (CDlpTask::Cancel). Not in the Microsoft list: named from the log.', 'Usually a consequence of setup stopping: the cause is the first error before it.')
        '800704C7' = @('ERROR_CANCELLED', 'The operation was cancelled (Win32 1223): by the user, a timeout or setup itself.', 'Usually a consequence: look at what happened just before it.')
        '8007007F' = @('ERROR_PROC_NOT_FOUND', 'The specified procedure could not be found (a DLL entry point).', 'Mostly a side note on setup lines (gle=); look at the result code on the same line.')
        '80070032' = @('ERROR_NOT_SUPPORTED', 'The request is not supported.', 'Look at the log line for the component.')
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
    $bare = ''
    if ($c -match '^0000([0-9A-F]{4})$' -and $c -ne '00000000') { $bare = $c; $c = '8007' + $Matches[1] }   # bare Win32 code -> HRESULT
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
    if (-not $phase -and ($Source -or $Detail)) {
        # No extend code: the place and the words of the log line tell the phase
        $t = "$Source $Detail"; $ph = ''; $po = ''
        if ($t -match '(?i)MigApply|Apply(ing)? (user|migration) data|switch to requested user context') { $ph = $phases[3] + ' or ' + $phases[4] }   # data is applied in the new Windows
        elseif ($t -match '(?i)\bRollback|OSRollbackService') { $ph = $phases[5] }
        elseif ($t -match '(?i)pre-?OOBE|OOBEBoot|OOBE boot') { $ph = $phases[4] }
        elseif ($t -match '(?i)FirstBoot|First boot') { $ph = $phases[3] }
        elseif ($t -match '(?i)SafeOS|WinPE|Panther\\NewOs|\bNewOs\b') { $ph = $phases[2] }
        elseif ($t -match '(?i)\$WINDOWS\.~BT.Sources.Panther|\bMOUPG\b|Downlevel') { $ph = $phases[1] }
        if ($t -match '(?i)MigApply|\bMIG\b|Migrat|user context') { $po = 'Migrate data' }
        elseif ($t -match '(?i)CDlpTask|DlpTask|Download') { $po = 'Download updates' }
        elseif ($t -match '(?i)ApplyImage|Apply Image|WIM apply') { $po = 'Apply image' }
        elseif ($t -match '(?i)pre-?OOBEBoot operations') { $po = 'Pre-OOBE' }
        elseif ($t -match '(?i)Driver') { $po = 'Install drivers' }
        elseif ($t -match '(?i)Diagnostic|telemetry') { $po = 'Diagnostics (after the failure)' }
        if ($ph) { $phase = $ph + ' (from the log)' }
        if ($po) { $op = $po + ' (from the log)' }
    }
    $gle = ''
    if ("$Detail" -match '(?i)gle=0x([0-9A-F]{8})') {
        $g = $Matches[1].ToUpper()
        if ($g -ne '00000000') {
            $gt = ''; try { $gt = ((New-Object ComponentModel.Win32Exception([Convert]::ToInt32($g.Substring(4), 16))).Message -replace '[^\x20-\x7E]', '').Trim() } catch { }
            $gle = '0x' + $g + ' (Win32 ' + [Convert]::ToInt32($g.Substring(4), 16) + $(if ($gt) { ': ' + $gt } else { '' }) + ')'
        }
    }
    # A plain label for people who are not Windows specialists (timeline, TL;DR)
    $plain = @{ 'C1900101' = 'rolled back to the old Windows'; 'C1900110' = 'setup ended (cancelled)'; 'C1800104' = 'setup download cancelled'; 'C180010A' = 'setup download cancelled'
        'C1900106' = 'setup terminated'; 'C1900108' = 'error report written'; '800705B4' = 'diagnostics timed out'; '80070057' = 'telemetry step failed (harmless)'; '800704C7' = 'operation cancelled'
        '8007001F' = 'device or user profile not working'; '80070004' = 'step failed (error passed on)'; '80070005' = 'access denied'; '80070002' = 'file not found'; '80070003' = 'path not found'
        '80070070' = 'not enough disk space'; 'C190020E' = 'not enough disk space'; 'C1900208' = 'blocked by an incompatible app or driver'; '800F0922' = 'update installers failed'; '8007042B' = 'process ended during setup'; '800736B7' = 'user context could not be set' }
    $pl = ''; if ($plain.ContainsKey($c)) { $pl = $plain[$c] }
    if ($bare) { $c = $bare; if ($name) { $name = $name + ' (Win32)' } }
    if (-not $pl) { $pl = $name }
    $full = ''; if ($c) { $full = '0x' + $c; if ($x) { $full += '-0x' + $x } }
    New-Object PSObject -Property @{ Code = $(if ($c) { '0x' + $c } else { '' }); Extend = $(if ($x) { '0x' + $x } else { '' }); Full = $full; Name = $name; Text = $text; Hint = $hint; Phase = $phase; Operation = $op; Family = $family; Gle = $gle; Plain = $pl }
}
function Get-WinRootCause($List) {
    # The probable root cause of the LAST failed attempt: the earliest error in it that is not a known consequence
    # (rollback, cancel, timeout of the diagnostics, telemetry, CBS), with a specific cause and fix where the log line
    # says what failed. $null when nothing fits. The later codes are then consequences of it.
    $all = @($List | Where-Object { $_ -and $_.At -and "$($_.Source)" -notmatch '(?i)CBS|Windows Update' } | Sort-Object At)   # setup attempts only
    if (-not $all.Count) { return $null }
    $last = [DateTime]::Parse(("$($all[$all.Count - 1].At)" -replace 'Z$', ''), $Script:Inv)
    $cons = '(?i)C1900110|C1800104|C1900106|C1900108|C1900111|C1900101$'
    $pick = $null; $best = -1
    foreach ($e in $all) {
        $at = [DateTime]::Parse(("$($e.At)" -replace 'Z$', ''), $Script:Inv)
        if (($last - $at).TotalHours -gt 6) { continue }   # an older attempt
        $d = "$($e.Detail)"; $score = 1
        if ($e.Code -match $cons -and -not $e.Extend) { $score = 0 }
        if ("$($e.Source)" -match '(?i)Rollback' -or $d -match '(?i)telemetry|ExecuteDiagnosticAnalysis|OSRollbackService') { $score = 0 }
        if ($d -match '(?i)switch to requested user context|ProfileList|user profile|MigApply') { $score = 5 }
        elseif ($d -match '(?i)\.sys\b|driver') { $score = 4 }
        elseif ($e.Code -match '(?i)80070070|C190020E|C19001DF' -or $d -match '(?i)disk space|not enough space') { $score = 4 }
        elseif ($e.Extend) { $score = 3 }
        if ($score -gt $best) { $best = $score; $pick = $e }   # earliest wins on a tie (sorted by time)
    }
    if (-not $pick -or $best -lt 1) { return $null }
    $i = Get-WinErrorInfo $pick.Code $pick.Extend $pick.Source $pick.Detail
    $d = "$($pick.Detail)"; $why = $i.Text; $fix = $i.Hint
    if ($d -match '(?i)switch to requested user context:?\s*(S-1-5-[0-9-]+)?') {
        $sid = ''; if ($Matches[1]) { $sid = $Matches[1] }
        $why = 'A user profile could not be loaded while migrating data' + $(if ($sid) { ' (SID ' + $sid + ')' } else { '' }) + ': broken or orphaned profile (ProfileList entry without a usable folder, .bak entry, or a deleted account).'
        $fix = 'Check HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList for that SID (path, .bak twin); back up the profile folder, remove the stale profile (User Profiles dialog, or the key after a backup), delete $WINDOWS.~BT on every drive, reboot, run setup again.'
    } elseif ($d -match '(?i)\b(oem\d{1,4})\.(?:inf\b|[^\w\s]{3})') {
        $n = $Matches[1].ToLower() + '.inf'
        $why = 'Setup could not process the third-party driver package ' + $n + ' while collecting the drivers to carry over. ' + $i.Text
        $fix = 'Check ' + $n + ' (pnputil /enum-drivers, C:\Windows\INF); remove it if it is orphaned or not needed (pnputil /delete-driver ' + $n + ' /uninstall /force, after hours), restart, run setup again.'
    } elseif ($d -match '(?i)([A-Za-z0-9_-]+\.sys)\b') { $why = 'A driver failed: ' + $Matches[1] + '. ' + $i.Text; $fix = 'Update or uninstall ' + $Matches[1] + ' (and its agent), detach unused devices, run setup again.' }
    New-Object PSObject -Property @{ Code = $i.Full; Name = $i.Name; Phase = $i.Phase; Operation = $i.Operation; Why = $why; Fix = $fix; Source = $pick.Source; At = $pick.At; Detail = $pick.Detail }
}
function Get-WinHumanLine([string]$Text) {
    # The readable part of a setup log line: no C++ signatures or template noise, at most 180 characters
    $t = "$Text"
    $t = $t -replace '\s+(int|void|long|bool|unsigned|class|struct|HRESULT)\s+__\w+\s.*$', '' -replace '\s+__cdecl\s.*$', ''
    for ($n = 0; $n -lt 6 -and $t -match '<[^<>]*>'; $n++) { $t = $t -replace '<[^<>]*>', '' }
    $t = ($t -replace '\s+', ' ').Trim()
    if ($t.Length -gt 180) { $t = $t.Substring(0, 177) + '...' }
    $t
}
function Get-WinCaseKb([string]$RootText, [string[]]$OtherText) {
    # Built-in research on the cause(s), compiled from Microsoft Learn (Windows upgrade resolution procedures,
    # upgrade error codes, upgrade log files, SetupDiag, Windows Update fixes) so it also works on an offline host.
    # $RootText / $OtherText: 'CODE-EXTEND log line' of the root code and of the other codes of the case.
    # Returns the matching causes, root code first: Cause, Research, Steps (array), Link, From.
    $lr = 'https://learn.microsoft.com/en-us/troubleshoot/windows-client/setup-upgrade-and-drivers/windows-10-upgrade-resolution-procedures'
    $lw = 'https://learn.microsoft.com/en-us/troubleshoot/windows-server/installing-updates-features-roles/fix-windows-update-errors'
    $kb = @(
        @('(?i)inbox status of driver|\boem\d+\.(inf\b|[^\w\s]{3})|driver package.*(missing|not found|could not)',
          'Driver package that setup cannot carry over',
          'In the old Windows, setup collects every third-party driver package (oemNN.inf) to carry it over. A package whose INF or driver store files are gone (an orphaned driver, often of a removed program or virtual device) stops it, usually with 0x80070002 (file not found).',
          'Find the oemNN.inf named in the log: pnputil /enum-drivers (as administrator);Remove it after hours: pnputil /delete-driver oemNN.inf /uninstall /force;Remove hidden devices that used it (Device Manager > View > Show hidden devices);Restart and run setup again', 'https://learn.microsoft.com/en-us/windows-hardware/drivers/devtest/pnputil-command-syntax'),
        @('(?i)switch to requested user context|ProfileList|user profile|8007001F-0x0*3000D|0000001F.*MigApply|MigApply.*0000001F',
          'Broken or orphaned user profile',
          'Microsoft: 0x8007001F-0x3000D = first boot failed while migrating data, caused by user profile problems: corrupt entries under ProfileList or invalid files in \Users (after an incomplete upgrade also in Windows.old\Users). "Can''t switch to requested user context: <SID>" names the profile setup could not load. Deleted accounts that are still in ProfileList cause the same.',
          'Look up the SID in HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList (ProfileImagePath, a .bak twin);Back up that profile folder;Remove the stale profile (System Properties > User Profiles, or the ProfileList key after a backup) and entries of deleted accounts;Check \Users and Windows.old\Users for invalid files;Delete $WINDOWS.~BT on every drive, reboot, run setup again', $lr),
        @('(?i)C1900101-0x0*4000D|8007042B-0x0*4000D|80070005-0x0*4000D|8007001F-0x0*4000D',
          'Driver or data that cannot migrate in the second boot',
          'Microsoft: 0x4000D = SECOND_BOOT phase failed during MIGRATE_DATA, often an incompatible driver (rollback for a driver configuration issue); with 0x8007042B a file, app or driver that cannot migrate; with 0x80070005 access denied on a data point; with 0x8007001F a device that is not functioning.',
          'Look for $WINDOWS.~BT\Sources\Rollback\setupmem.dmp and the Rollback event logs for the stop code;Make sure there is enough free disk space;Disable or update the driver named in the bug check, or the file/app named in setuperr.log;Update the BIOS; try another display adapter; disable BIOS memory caching or shadowing;Run setup again', $lr),
        @('(?i)C1900101-0x0*3000D',
          'Display driver (first boot, migrating data)',
          'Microsoft: 0x3000D = FIRST_BOOT phase failed during MIGRATE_DATA; can be a display driver problem.',
          'Disconnect all peripherals except mouse, keyboard and display;Update or uninstall the display driver;Run setup again', $lr),
        @('(?i)C1900101-0x0*30018',
          'A device driver stopped responding',
          'Microsoft: 0x30018 = a device driver stopped responding to setup.exe during the upgrade (first boot / sysprep). Rollback\setupapi\setupapi.dev.log shows which device.',
          'Read $WINDOWS.~BT\Sources\Rollback\setupapi\setupapi.dev.log for the device;Disconnect all peripherals except mouse, keyboard and display;Get updated drivers from the hardware vendor;Let setup download updates (or slipstream the latest cumulative update), run setup again', $lr),
        @('(?i)C1900101-0x0*2000C|8007025D-0x0*2000C',
          'Image apply failed in SafeOS (driver or disk/media corruption)',
          'Microsoft: 0x2000C = unspecified error during WIM apply in WinPE/SafeOS: outdated driver or disk corruption; with 0x8007025D corrupt ISO metadata or a storage/RAM problem.',
          'Run chkdsk /f on the system drive;Copy the media again and check it;Update drivers; disconnect devices other than mouse, keyboard and display;Run setup again', $lr),
        @('(?i)C1900101-0x0*20017',
          'Driver or disk encryption failed in SafeOS boot',
          'Microsoft: 0x20017 = a driver caused an illegal operation and could not be migrated (SafeOS boot failure): typically drivers or non-Microsoft disk encryption; can also be a hardware failure.',
          'Find the driver in %windir%\Panther\setuperr.log and setupact.log;Update or uninstall it; suspend or remove third-party disk encryption;Run setup again', $lr),
        @('(?i)C1900101-0x0*20004',
          'Out-of-date drivers while installing the recovery environment',
          'Microsoft: 0x20004 = error during SAFE_OS with INSTALL_RECOVERY_ENVIRONMENT, caused by out-of-date drivers.',
          'Uninstall the antivirus;Remove unused SATA devices and unused devices/drivers;Update drivers and BIOS;Run setup again', $lr),
        @('(?i)-0x0*20006\b|REPLICATE_OC',
          'Setup could not copy the new Windows into its setup environment (SafeOS, REPLICATE_OC)',
          'Extend code 0x20006 = the SAFE_OS phase failed during REPLICATE_OC: before the first restart setup copies the new image and its components into the SafeOS environment. With 0x8007001F (a device attached to the system is not functioning) the usual causes are a filter or storage driver that blocks the copy (antivirus/EDR, backup or encryption agent), incomplete setup files in $WINDOWS.~BT, a damaged component store, or updates setup downloads during the run (Dynamic Update).',
          'Read setuperr.log and setupact.log in $WINDOWS.~BT\Sources\Panther and Rollback for the driver or file at that time, and run SetupDiag;List the filter drivers (fltmc filters) and the antivirus, EDR and backup agents, then pause or uninstall them for the upgrade (after hours);Check that C: has 20 GB or more free;After hours run DISM /Online /Cleanup-Image /RestoreHealth, then sfc /scannow;Delete C:\$WINDOWS.~BT and C:\$WINDOWS.~WS and restart;Run setup from a local copy of the ISO with /DynamicUpdate Disable (VmmRepair.ps1 from vmm does each of these steps)', $lr),
        @('(?i)C1900101-0x0*40017',
          'Filter driver (antivirus, encryption, VDI agent) after the second reboot',
          'Microsoft: 0x40017 = failed after the second reboot, caused by a faulty driver such as an antivirus filter or an encryption driver (also Citrix VDA, see the article).',
          'Clean boot (msconfig: hide Microsoft services, disable the rest);Uninstall or update the antivirus / encryption / VDA agent;Run setup again; reinstall the agent afterwards', $lr),
        @('(?i)(C1900101|8007042B)-0x0*4001E',
          'Failure before OOBE in the second boot',
          'Microsoft: 0x4001E = failed in SECOND_BOOT during PRE_OOBE; generic, read setuperr.log in the Rollback folder.',
          'Read $WINDOWS.~BT\Sources\Rollback\setuperr.log for the first error;Apply the quick fixes (free space, updates, clean boot, detach devices);Run setup again', $lr),
        @('(?i)[A-Za-z0-9_-]+\.sys\b',
          'A driver named in the log line',
          'The log line names a driver (.sys). A rollback (0xC1900101) usually comes from a driver that cannot load in the new Windows.',
          'Find the .sys file in the log line (driverquery /v shows its package);Update or uninstall that driver and the agent that installs it;Run setup again', $lr),
        @('(?i)^0xC1900101(\s|$)',
          'Incompatible driver (rollback)',
          'Microsoft: 0xC1900101 is a generic rollback that can happen in any phase except downlevel, usually an incompatible driver. Logs: Rollback\setupmem.dmp, Rollback\*.evtx, Rollback\setupapi\setupapi.dev.log.',
          'Read setuperr.log in $WINDOWS.~BT\Sources\Rollback for the first error and the driver;Clean boot, update drivers and BIOS, detach unused devices;Run SetupDiag for the exact rule;Run setup again', $lr),
        @('(?i)80070070|C190020E|C190020C|C190020F|C1900211|C1900122|C1900123|disk space|not enough space',
          'Not enough free disk space',
          'Microsoft: 0xC190020E and 0x80070070 (-0x50011, -0x50012, -0x60000) = not enough free space; the upgrade needs about 20 GB free on 64-bit (16 GB on 32-bit).',
          'Free space on C: (Disk Cleanup with system files, old Windows.old, temp, SoftwareDistribution\Download);Extend the disk (Azure: after hours, snapshot first);Run setup again', $lr),
        @('(?i)C1900208|C1900204|C1900209|C1900200|C1900201|C1900202|C1900205|C1900207|CompatData',
          'Compatibility block (app, driver or requirements)',
          'Microsoft: 0xC1900208 = the compat scan blocks the install (an app or driver); 0xC1900209 = incompatible software; 0xC1900200/0xC1900201/0xC1900202 = minimum requirements not met; 0xC1900204 = the migration choice (edition, language, architecture) is not possible.',
          'Read $WINDOWS.~BT\Sources\Panther\CompatData*.xml (BlockMigration=True entries);Uninstall or update the blocking app or driver;For 0xC1900204 use media of the same edition, language and architecture;Run setup.exe /compat scanonly to check, then run setup again', $lr),
        @('(?i)C1900107',
          'Cleanup of a previous attempt is pending',
          'Microsoft: 0xC1900107 = a cleanup from a previous installation attempt is still pending and a reboot is required.',
          'Restart, then run setup again;If it repeats, run Disk Cleanup (system files) and delete $WINDOWS.~BT', $lr),
        @('(?i)80070005|E_ACCESSDENIED|gle=0x00000005|access denied',
          'Access denied',
          'Access denied on a file, folder or registry key (antivirus, permissions, a locked file). With 0x4000D Microsoft says: find the access-denied data point in the logs.',
          'Find the path in the log line;Run setup as administrator; pause or uninstall the antivirus;Fix the permissions on that path;Run setup again', $lr),
        @('(?i)80070020',
          'A file is in use by another process',
          'Microsoft: 0x80070020 = the file is in use by another process.',
          'Clean boot (msconfig), then run setup again', $lr),
        @('(?i)80073BC3|80073B92|80070002-0x0*20009',
          'More than one system partition',
          'Microsoft: partition analysis/validation errors, often from multiple system partitions (requested system device not found, sharing violation, multiple matching devices).',
          'Disconnect or disable the drive with the unused system partition (reconnect after the upgrade), or delete that partition;Run setup again', $lr),
        @('(?i)800F0922',
          'Servicing advanced installers failed',
          'CBS_E_INSTALLERS_FAILED: often a too small System Reserved / recovery partition, .NET or a service that failed; read CBS.log for the failed installer.',
          'Read C:\Windows\Logs\CBS\CBS.log for the installer that failed;Check free space on the System Reserved / recovery partition (reagentc /info);Reboot and install the update again', $lw),
        @('(?i)80073712|800F081F|800F0831|800F0900|800F0805|CBS_E_',
          'Component store corruption or missing source',
          'Microsoft: Windows Update corruptions and installation failures are repaired with DISM and SFC; 0x800F081F/0x800F0831 = the source files or a prerequisite package were not found.',
          'DISM /Online /Cleanup-Image /RestoreHealth (with /Source:WIM:<media>\sources\install.wim:<index> /LimitAccess when offline);sfc /scannow;Install the latest servicing stack update, then the update again', $lw),
        @('(?i)80070643',
          'Installation failure (.NET or recovery partition)',
          '0x80070643 = fatal error during installation: often .NET Framework, or a WinRE update with a too small recovery partition.',
          'Read the update title;Repair .NET, or resize the recovery partition as Microsoft documents for that update;Install again', $lw),
        @('(?i)C1800118|80240FFF|8007007E|8024',
          'Windows Update / WSUS',
          'Microsoft: 0xC1800118 = WSUS downloaded content it cannot use (missing decryption key); 0x80240FFF / 0x8007007E = WSUS synchronisation of upgrades without the required hotfix or bad metadata.',
          'Upgrade from local media (ISO) instead of WSUS;On the WSUS server follow the article for the code;Install again', $lr),
        @('(?i)C1900110|C1800104|C1900106|C1900108|C1900111',
          'Consequence of an earlier failure',
          'Cancel, terminate and reporting codes (0xC1900110, 0xC1800104, 0xC1900106, 0xC1900108) come after setup stopped or rolled back; they are not the cause.',
          'Use the root code of this case;If it is the only code, read setuperr.log / setupact.log from the time of the case', $lr)
    )
    $out = @(); $seen = @()
    $sets = @(@('root code', @("$RootText")), @('other code', @($OtherText)))
    foreach ($set in $sets) {
        foreach ($t in @($set[1])) {
            if (-not $t) { continue }
            foreach ($r in $kb) {
                if ($seen -contains $r[1]) { continue }
                if ($t -match $r[0]) {
                    $seen += $r[1]
                    $out += New-Object PSObject -Property @{ Cause = $r[1]; Research = $r[2]; Steps = @($r[3] -split ';(?! )'); Link = $r[4]; From = $set[0] }
                }
            }
        }
    }
    # Consequence row last; the rest keep their order (root code first, then the table order)
    @($out | Where-Object { $_.Cause -ne 'Consequence of an earlier failure' }) + @($out | Where-Object { $_.Cause -eq 'Consequence of an earlier failure' })
}
function Get-WinErrorCases($List) {
    # Cases: one per setup run. Codes less than 45 minutes apart are one attempt (a run that ended and a later new
    # run are two cases); Windows Update / servicing codes form their own cases the same way. The same line found in
    # setuperr.log and setupact.log is one entry ('also ...'). Each case: Id (1 = newest), Kind, Start, End, Root
    # (probable cause), Entries (timeline, oldest first; Role Root / Context / Before / Side effect), Codes, Causes
    # (research with evidence: from the root code and the lines right around it only).
    $all = @($List | Where-Object { $_ })
    $groups = @()
    foreach ($kind in @('Upgrade', 'Update')) {
        $mine = @($all | Where-Object { ("$($_.Source)" -match '(?i)CBS|Windows Update|Servicing') -eq ($kind -eq 'Update') })
        $timed = @($mine | Where-Object { $_.At } | Sort-Object At)
        $cur = @(); $prev = $null; $mg = @()
        foreach ($e in $timed) {
            $t = [DateTime]::Parse(("$($e.At)" -replace 'Z$', ''), $Script:Inv)
            if ($prev -and ($t - $prev).TotalMinutes -gt 45) { $mg += , $cur; $cur = @() }
            $cur += $e; $prev = $t
        }
        if ($cur.Count) { $mg += , $cur }
        foreach ($u in @($mine | Where-Object { -not $_.At })) {
            # Untimed (SetupDiag registry): the attempt that has the same code, else the newest
            $k = $u.Code + '|' + $u.Extend; $to = $mg.Count - 1
            for ($x = 0; $x -lt $mg.Count; $x++) { foreach ($e in $mg[$x]) { if (($e.Code + '|' + $e.Extend) -eq $k -or $e.Code -eq $u.Code) { $to = $x } } }
            if ($to -ge 0) { $mg[$to] = @($mg[$to]) + $u } else { $mg += , @($u) }
        }
        foreach ($m in $mg) { $groups += , @($kind, $m) }
    }
    $cases = @()
    foreach ($g in $groups) {
        # One entry per code + readable line; the other log that has it too is named in Source
        $ent = @(); $idx = @{}
        foreach ($x in @($g[1])) {
            $hl = Get-WinHumanLine $x.Detail
            $k = $x.Code + '|' + $x.Extend + '|' + ($hl -replace '^\S+ \S+ ', '')
            $src = "$($x.Source)"
            if ($idx.ContainsKey($k)) {
                # setuperr.log is named first whatever order the logs were read in
                $o = $idx[$k]; $sn = ($src -split ' \(')[0]; $on = ($o.Source -split ' \(')[0]
                if ($o.Source -notmatch [regex]::Escape($sn)) {
                    if ($sn -eq 'setuperr.log' -and $o.Source -notmatch 'also ') { $o.Source = $src + ' (also ' + $on + ')' } else { $o.Source = $o.Source + ' (also ' + $sn + ')' }
                }
                continue
            }
            $o = New-Object PSObject -Property @{ Code = $x.Code; Extend = $x.Extend; Source = $src; At = $x.At; Detail = $x.Detail; Line = $hl; Role = '' }
            $idx[$k] = $o; $ent += $o
        }
        $root = $null
        if ($g[0] -eq 'Upgrade') { try { $root = Get-WinRootCause $ent } catch { } }
        if (-not $root -and $ent.Count) {
            $f = $ent[0]; $i = Get-WinErrorInfo $f.Code $f.Extend $f.Source $f.Detail
            $root = New-Object PSObject -Property @{ Code = $i.Full; Name = $i.Name; Phase = $i.Phase; Operation = $i.Operation; Why = $i.Text; Fix = $i.Hint; Source = $f.Source; At = $f.At; Detail = $f.Detail }
        }
        $rk = ''; $rt = $null
        if ($root) { $rk = "$($root.Code)"; if ($root.At) { $rt = [DateTime]::Parse(("$($root.At)" -replace 'Z$', ''), $Script:Inv) } }
        $cons = '(?i)^0x(C1900110|C1800104|C180010A|C1900106|C1900108|C1900111|C1900101|800705B4|80070057|800704C7)$'
        $rootSeen = $false; $codes = @(); $ctx = 0
        foreach ($e in $ent) {
            $full = $e.Code + $(if ($e.Extend) { '-' + $e.Extend } else { '' })
            if ($codes -notcontains $full) { $codes += $full }
            $dt = $null; if ($e.At -and $rt) { $dt = ([DateTime]::Parse(("$($e.At)" -replace 'Z$', ''), $Script:Inv) - $rt).TotalMinutes }
            if (-not $rootSeen -and $full -eq $rk -and (-not $root.At -or "$($e.At)" -eq "$($root.At)")) { $e.Role = 'Root'; $rootSeen = $true }
            elseif ($null -ne $dt -and $dt -lt -3) { $e.Role = 'Before' }
            elseif ($null -ne $dt -and $dt -le 3 -and $ctx -lt 4 -and $e.Code -notmatch $cons -and "$($e.Source)" -notmatch '(?i)Rollback') { $e.Role = 'Context'; $ctx++ }
            else { $e.Role = 'Side effect' }
        }
        $times = @($ent | Where-Object { $_.At } | ForEach-Object { "$($_.At)" } | Sort-Object)
        $rootText = ''; $other = @()
        foreach ($e in $ent) { $t = $e.Code + $(if ($e.Extend) { '-' + $e.Extend } else { '' }) + ' ' + $e.Detail; if ($e.Role -eq 'Root') { $rootText = $t } elseif ($e.Role -eq 'Context') { $other += $t } }
        if (-not $rootText -and $root) { $rootText = "$($root.Code) $($root.Detail)" }
        $causes = @(Get-WinCaseKb $rootText $other | Where-Object { $_.Cause -ne 'Consequence of an earlier failure' -or $_.From -eq 'root code' })
        $cases += New-Object PSObject -Property @{
            Id = 0; Kind = $g[0]; Start = $(if ($times.Count) { $times[0] } else { '' }); End = $(if ($times.Count) { $times[$times.Count - 1] } else { '' })
            Root = $root; Entries = $ent; Codes = $codes; Causes = $causes
        }
    }
    $n = 0
    $sorted = @($cases | Sort-Object End -Descending)
    foreach ($c in $sorted) { $n++; $c.Id = $n }
    $sorted
}
function Get-WinCaseCard($Case) {
    # The info card of one case, one screen: root code and why, how it happened (the root and the lines right
    # around it), the side effects in one line, the probable causes that have evidence with their fix steps.
    # Lines @(role, text); role = Title, Bad, Warn, Good, Mute, Plain. Every log line is in the CSV.
    $c = $Case; $r = $c.Root; $l = @()
    $when = ("$($c.Start)" -replace 'T', ' ' -replace ':\d\dZ$', '') + $(if ($c.End -and $c.End -ne $c.Start) { ' to ' + ("$($c.End)" -replace 'T', ' ' -replace ':\d\dZ$', '') } else { '' }) + $(if ($c.Start) { ' UTC' } else { '' })
    $l += , @('Title', ('CASE {0}  {1} failure  {2}' -f $c.Id, $c.Kind, $when))
    if ($r) {
        $ri = Get-WinErrorInfo (("$($r.Code)" -split '-')[0]) $(if ("$($r.Code)" -match '-(0x[0-9A-F]+)$') { $Matches[1] } else { '' })
        $l += , @('Bad', ('  Root code:  {0}  {1}' -f $r.Code, $ri.Plain))
        $l += , @('Plain', ('  Why:        ' + $r.Why))
        $st = Get-WinStepText $r.Phase $r.Operation
        if ($st.Text) { $l += , @('Plain', ('  Setup step: ' + $st.Text.Substring(0, 1).ToUpper() + $st.Text.Substring(1))) }
        $l += , @('Mute', ('  Found in:   ' + $r.Source + $(if ($r.At) { ' at ' + ("$($r.At)" -replace 'T', ' ' -replace 'Z$', '') + ' UTC' } else { '' })))
    }
    $l += , @('Title', '  How it happened')
    foreach ($e in @(@($c.Entries | Where-Object { $_.Role -eq 'Root' }) + @($c.Entries | Where-Object { $_.Role -eq 'Context' }))) {
        $i = Get-WinErrorInfo $e.Code $e.Extend $e.Source $e.Detail
        $l += , @($(if ($e.Role -eq 'Root') { 'Bad' } else { 'Plain' }), ('   {0}  {1}  {2}' -f ("$($e.At)" -replace '^\d{4}-\d\d-\d\dT', '' -replace 'Z$', ''), $i.Full, $i.Plain))
        $l += , @('Mute', ('        ' + $e.Line))
    }
    $side = @($c.Entries | Where-Object { $_.Role -eq 'Side effect' })
    if ($side.Count) {
        $names = @(); foreach ($e in $side) { $p = (Get-WinErrorInfo $e.Code $e.Extend).Plain; if ($names -notcontains $p) { $names += $p } }
        $rolled = @($side | Where-Object { $_.Code -eq '0xC1900101' -or "$($_.Source)" -match '(?i)Rollback' }).Count -gt 0
        $l += , @('Warn', ('  After that: ' + $(if ($rolled) { 'setup rolled back to the old Windows; ' } else { '' }) + $side.Count + ' side-effect code(s): ' + (($names | Select-Object -First 5) -join ', ') + '. All lines: see the CSV.'))
    }
    $before = @($c.Entries | Where-Object { $_.Role -eq 'Before' }).Count
    if ($before) { $l += , @('Mute', ('  Earlier in the same run: ' + $before + ' code(s) that did not stop setup (in the CSV).')) }
    $deep = @($c.Deep | Where-Object { $_ })
    if ($deep.Count) {
        $l += , @('Title', '  Checked on this host (read-only)')
        foreach ($d in $deep) { $f = 0; foreach ($x in @($d.Facts)) { $f++; $l += , @($(if ($f -eq 1) { $(if ($d.Severity -eq 'Good') { 'Good' } else { $d.Severity }) } else { 'Plain' }), ('   ' + $(if ($f -eq 1) { '' } else { '  ' }) + $x)) } }
    }
    $k = 0
    foreach ($x in @($c.Causes)) {
        $k++
        if ($k -eq 1) { $l += , @('Title', '  Probable cause (from the evidence above; research from Microsoft Learn)') }
        $l += , @($(if ($k -eq 1) { 'Bad' } else { 'Warn' }), ('   {0}. {1}' -f $k, $x.Cause))
        $l += , @('Plain', ('      ' + $x.Research))
        $s = 0; foreach ($st in @($x.Steps)) { $s++; $l += , @('Good', ('      ' + $s + ') ' + $st.Trim())) }
        $l += , @('Mute', ('      More: ' + $x.Link))
    }
    if (-not @($c.Causes).Count -and $r) { $l += , @('Warn', ('  Fix: ' + $r.Fix)) }
    $l
}
function Show-WinCase($Case) {
    foreach ($x in @(Get-WinCaseCard $Case)) {
        switch ($x[0]) { 'Title' { Info $x[1] } 'Bad' { Bad $x[1] } 'Warn' { Warn $x[1] } 'Good' { Good $x[1] } 'Mute' { Mute $x[1] } default { Write-Host $x[1] } }
    }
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
function Get-WinCaseClues([string[]]$Text) {
    # Driver packages, device instance IDs and file paths named on the log lines of a case (root and context).
    # 'oem9.inf' may reach us as 'oem9.---' (masked by whoever copied it): any oemN.xxx is read as oemN.inf.
    $infs = @(); $devs = @(); $files = @()
    foreach ($t in @($Text)) {
        $s = "$t"
        foreach ($m in [regex]::Matches($s, '(?i)\b(oem\d{1,4})\.(?:inf\b|[^\w\s]{3})')) { $n = $m.Groups[1].Value.ToLower() + '.inf'; if ($infs -notcontains $n) { $infs += $n } }
        foreach ($m in [regex]::Matches($s, '(?i)(?:^|[\s''"(])([A-Za-z0-9_-]{2,40}\.inf)\b')) { $n = $m.Groups[1].Value.ToLower(); if ($n -notmatch '^oem\d' -and $infs -notcontains $n) { $infs += $n } }
        foreach ($m in [regex]::Matches($s, '(?i)\b((?:ROOT|PCI|USB|ACPI|SWD|HID|SCSI|STORAGE|VMBUS|HDAUDIO|BTHENUM|DISPLAY|SW)\\[^''"\s,;)]+)')) { $n = $m.Groups[1].Value.ToUpper(); if ($devs -notcontains $n) { $devs += $n } }
        foreach ($m in [regex]::Matches($s, '(?i)\b([A-Z]:\\[^''"<>|*?\r\n]{1,200}?\.[A-Z0-9]{2,4})(?=\.?(?:[\s''",;)\]]|$))')) {
            $n = $m.Groups[1].Value
            if ($n -match '(?i)\\(setuperr|setupact|setupapi\.[a-z]+|CBS)\.log$') { continue }   # the logs we read ourselves
            if ($files -notcontains $n) { $files += $n }
        }
    }
    New-Object PSObject -Property @{ Infs = @($infs | Select-Object -First 3); Devices = @($devs | Select-Object -First 3); Files = @($files | Select-Object -First 3) }
}
function Get-WinDevProblem([int]$Code) {
    # Device Manager problem codes (ConfigManagerErrorCode) in plain words
    $p = @{ 1 = 'not configured correctly'; 3 = 'driver corrupted or out of memory'; 10 = 'cannot start'; 12 = 'not enough free resources'; 14 = 'needs a restart'
        18 = 'drivers need to be reinstalled'; 19 = 'registry entry damaged'; 21 = 'being removed'; 22 = 'disabled'; 24 = 'not present or not working'; 28 = 'drivers not installed'
        31 = 'not working, Windows cannot load its drivers'; 32 = 'driver service disabled'; 37 = 'driver failed to initialise'; 39 = 'driver corrupted or missing'
        41 = 'driver loaded but the hardware is not found'; 43 = 'stopped after reporting problems'; 45 = 'not connected'; 48 = 'driver blocked (known problems)'; 52 = 'driver not signed' }
    if ($p.ContainsKey($Code)) { return ('problem code ' + $Code + ': ' + $p[$Code]) }
    'problem code ' + $Code
}
function Get-WinInfFacts([string]$Path) {
    # Provider, Class, DriverVer and CatalogFile of an INF file (%strings% resolved). Read-only.
    $v = @{}; $str = @{}; $sec = ''
    $fi = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($fi.Length -gt 2097152) { return New-Object PSObject -Property @{ Provider = ''; Class = ''; Version = ''; Catalog = '' } }
    foreach ($l in @(Get-Content -LiteralPath $Path -ErrorAction Stop)) {
        $t = ("$l" -replace ';.*$', '').Trim()
        if ($t -match '^\[(.+)\]$') { $sec = $Matches[1].ToLower(); continue }
        if ($t -notmatch '^([^=]+?)\s*=\s*(.*)$') { continue }
        $k = $Matches[1].Trim().ToLower(); $x = $Matches[2].Trim().Trim('"')
        if ($sec -eq 'version') { $v[$k] = $x } elseif ($sec -eq 'strings' -and -not $str.ContainsKey($k)) { $str[$k] = $x }
    }
    $get = { param($n) $x = "$($v[$n])"; if ($x -match '^%(.+)%$' -and $str.ContainsKey($Matches[1].ToLower())) { $x = $str[$Matches[1].ToLower()] }; $x }
    $cat = & $get 'catalogfile'; if (-not $cat) { $cat = & $get 'catalogfile.ntamd64' }
    New-Object PSObject -Property @{ Provider = (& $get 'provider'); Class = (& $get 'class'); Version = (& $get 'driverver'); Catalog = $cat }
}
function Get-WinDriverCheck([string]$Inf, [string[]]$Devices) {
    # Read-only check of one driver package named by setup: is the INF in Windows\INF, is its DriverStore copy
    # there, which devices use it and are they present or hidden, what setupapi.dev.log says about it.
    # Returns Title, Facts (plain lines), Cause, Steps, Severity (Bad = broken, Warn = suspect).
    $win = $env:SystemRoot; if (-not $win) { $win = 'C:\Windows' }
    $reg = $Script:WinSysReg; if (-not $reg) { $reg = 'HKLM:\SYSTEM' }   # the tests point it elsewhere
    $facts = @(); $inf = $Inf.ToLower(); $isOem = $inf -match '^oem\d+\.inf$'
    $infPath = Join-Path (Join-Path $win 'INF') $inf
    $exists = Test-Path -LiteralPath $infPath
    $info = $null
    if ($exists) { try { $info = Get-WinInfFacts $infPath } catch { $facts += ($inf + ': the INF file exists but could not be read (' + (Protect-Text $_.Exception.Message) + ')') } }
    # The DriverStore name (Windows 8 / 2012 and later): HKLM\SYSTEM\DriverDatabase\DriverInfFiles\oemN.inf
    $store = ''; $storeOk = $null
    try {
        $k = Get-Item -LiteralPath ($reg + '\DriverDatabase\DriverInfFiles\' + $inf) -ErrorAction Stop
        $dv = @($k.GetValue('')); if ($dv.Count) { $store = "$($dv[$dv.Count - 1])" }
    } catch { }
    if ($store) { $storeOk = Test-Path -LiteralPath (Join-Path (Join-Path (Join-Path (Join-Path $win 'System32') 'DriverStore') 'FileRepository') $store) }
    # Devices that use it (WMI) and the devices setup named
    $users = @()
    try { $users = @(Get-Wmi 'Win32_PnPSignedDriver' ("InfName='" + $inf + "'") | Where-Object { $_ }) } catch { $facts += ('Could not list the devices that use ' + $inf + ' (' + (Protect-Text $_.Exception.Message) + ')') }
    $prov = ''; $cls = ''; $ver = ''
    if ($info) { $prov = $info.Provider; $cls = $info.Class; $ver = $info.Version }
    foreach ($u in $users) { if (-not $prov -and $u.DriverProviderName) { $prov = "$($u.DriverProviderName)" }; if (-not $ver -and $u.DriverVersion) { $ver = "$($u.DriverVersion)" }; if (-not $cls -and $u.DeviceClass) { $cls = "$($u.DeviceClass)" } }
    $ids = @($Devices | Where-Object { $_ }); foreach ($u in $users) { $d = "$($u.DeviceID)".ToUpper(); if ($d -and $ids -notcontains $d) { $ids += $d } }
    $devTxt = @(); $phantom = 0; $problem = 0; $root = $false; $devName = ''
    foreach ($id in @($ids | Select-Object -First 3)) {
        if ($id -like 'ROOT\*') { $root = $true }
        $name = ''; $state = ''
        $wq = $id -replace '\\', '\\' -replace "'", "\'"
        $pe = $null; try { $pe = @(Get-Wmi 'Win32_PnPEntity' ("DeviceID='" + $wq + "'"))[0] } catch { }
        if ($pe) {
            $name = "$($pe.Name)"; $cm = 0; try { $cm = [int]$pe.ConfigManagerErrorCode } catch { }
            if ($cm -ne 0) { $state = 'present, ' + (Get-WinDevProblem $cm); $problem++ } else { $state = 'present and working' }
        } else {
            $rk = $null; try { $rk = Get-ItemProperty -LiteralPath ($reg + '\CurrentControlSet\Enum\' + $id) -ErrorAction Stop } catch { }
            if ($rk) { $name = ("$($rk.FriendlyName)", "$($rk.DeviceDesc)" | Where-Object { $_ } | Select-Object -First 1); $state = 'not connected (hidden device that Windows still remembers)'; $phantom++ }
            else { $state = 'not found on this host' }
        }
        $name = ($name -replace '^@[^;]*;', '').Trim()
        if (-not $devName -and $name) { $devName = $name }
        $devTxt += ('Device ' + $id + $(if ($name) { ' "' + $name + '"' } else { '' }) + ': ' + $state + $(if ($id -like 'ROOT\*') { ' (a software device created by an installed program, not hardware)' } else { '' }))
    }
    # setupapi.dev.log: the last install sections that name this package, and their result
    $sa = @()
    try {
        $sp = Join-Path (Join-Path $win 'INF') 'setupapi.dev.log'
        if (Test-Path -LiteralPath $sp) {
            $hdr = ''; $hit = $false; $res = ''; $err = ''
            $names = @($inf); if ($store) { $names += ($store -replace '_[^_]+_[0-9a-f]+$', '') }
            foreach ($l in @(Read-FileTail $sp 1048576)) {
                if ($l -match '^>>>\s+\[(.+)\]') { $hdr = $Matches[1]; $hit = $false; $err = ''; continue }
                if ($l -match '^>>>\s+Section start\s+(\S+ \S+)') { $hdr = $hdr + ' at ' + $Matches[1]; continue }
                foreach ($n in $names) { if ($n -and $l.ToLower().Contains($n.ToLower())) { $hit = $true } }
                if ($l -match '!!!\s+(.+)$' -and -not $err) { $err = $Matches[1].Trim() }
                if ($l -match '^<<<\s+\[Exit status:\s*([^\]]+)\]' -and $hit) { $res = ($hdr + ': ' + $Matches[1].Trim() + $(if ($err -and $Matches[1] -notmatch 'SUCCESS') { ' - ' + $err } else { '' })); $sa += (Protect-Text $res); $hit = $false }
            }
        }
    } catch { }
    # Facts, then the verdict
    $what = $inf + $(if ($store) { ' (' + ($store -replace '_[^_]+_[0-9a-f]+$', '') + ')' } else { '' })
    $desc = @(); if ($prov) { $desc += ('provider ' + $prov) }; if ($cls) { $desc += ('class ' + $cls) }; if ($ver) { $desc += ('version ' + $(if ($ver -match '^([0-9/.-]+)\s*,\s*(\S+)$') { $Matches[2] + ' (' + $Matches[1] + ')' } else { $ver })) }
    $facts = @(('Driver package ' + $what + $(if ($desc.Count) { ': ' + ($desc -join ', ') } else { '' }))) + $facts
    $facts += ('INF file C:\Windows\INF\' + $inf + ': ' + $(if ($exists) { 'present' } else { 'MISSING' }))
    if ($null -ne $storeOk) { $facts += ('Driver store copy ' + $store + ': ' + $(if ($storeOk) { 'present' } else { 'MISSING' })) }
    elseif ($isOem -and -not $exists) { $facts += 'Driver store: no record of this package' }
    if ($info -and -not $info.Catalog) { $facts += 'The INF names no catalog file: the driver is not signed' }
    $facts += $devTxt
    if ($sa.Count) { foreach ($x in @($sa | Select-Object -Last 2)) { $facts += ('setupapi.dev.log: ' + $x) } }
    $who = $(if ($devName) { $devName } elseif ($prov) { $prov } else { '' })
    $lbl = $inf + $(if ($who) { ' (' + $who + ')' } else { '' })
    $del = 'As administrator, after hours: pnputil /delete-driver ' + $inf + ' /uninstall /force (Windows 7 / 2008 R2: pnputil -f -d ' + $inf + ')'
    $hid = 'Device Manager > View > Show hidden devices: right-click the greyed device' + $(if ($devName) { ' "' + $devName + '"' } else { '' }) + ' > Uninstall device, tick "Delete the driver software"'
    $redo = 'Restart, then run the upgrade again'
    $prog = $(if ($root) { 'Find the program that created this software device' + $(if ($prov) { ' (from ' + $prov + ')' } else { '' }) + ' in Programs and Features; update or uninstall it before the upgrade' } else { '' })
    if ($isOem -and -not $exists -and $storeOk -ne $true) {
        $sev = 'Bad'; $cause = 'Orphaned driver package ' + $lbl
        $why = 'Windows still lists ' + $inf + ' for a device, but the driver files are gone, so setup cannot check the driver and stops (0x80070002 = file not found).'
        $steps = @(); if ($prog) { $steps += $prog }; if ($phantom) { $steps += $hid }; $steps += $del; $steps += $redo
    } elseif ($storeOk -eq $false) {
        $sev = 'Bad'; $cause = 'Damaged driver package ' + $lbl
        $why = 'The INF is there but its driver store copy is missing, so setup cannot carry the driver over.'
        $steps = @(); if ($prog) { $steps += $prog }; $steps += $del; $steps += 'Reinstall the current driver from the vendor if the device is still needed'; $steps += $redo
    } elseif ($phantom) {
        $sev = 'Warn'; $cause = 'Driver of a device that is no longer connected: ' + $lbl
        $why = 'The device is gone but Windows keeps its driver; setup still tries to migrate it.'
        $steps = @($hid); if ($prog) { $steps += $prog }; $steps += $del; $steps += $redo
    } elseif ($problem) {
        $sev = 'Warn'; $cause = 'Device with a driver problem: ' + $lbl
        $why = 'The device that uses this driver reports a problem in Device Manager.'
        $steps = @(('Install the vendor''s current driver for ' + $(if ($devName) { $devName } else { $inf }) + ' (one made for the target Windows), or uninstall the device and its driver before the upgrade')); if ($prog) { $steps += $prog }; $steps += $redo
    } else {
        $sev = 'Warn'; $cause = 'Third-party driver ' + $lbl + ' that setup could not process'
        $why = 'The package is intact, yet setup still failed on it, so the driver itself is suspect.'
        $steps = @(('Update ' + $inf + ' to the vendor''s version for the target Windows, or uninstall it (and the program that installed it) before the upgrade and reinstall it after')); if ($prog) { $steps += $prog }; $steps += $redo
    }
    New-Object PSObject -Property @{ Kind = 'Driver'; Title = ('Driver ' + $lbl); Facts = $facts; Cause = $cause; Why = $why; Steps = $steps; Severity = $sev
        Link = 'https://learn.microsoft.com/en-us/windows-hardware/drivers/devtest/pnputil-command-syntax' }
}
function Get-WinFileCheck([string]$Path) {
    # Read-only check of one file named by setup: exists, size, version, company, signature, readable
    $facts = @(); $p = $Path
    if (Test-Path -LiteralPath $p -PathType Leaf) {
        $fi = Get-Item -LiteralPath $p -Force
        $f = 'File ' + $p + ': present, ' + $fi.Length + ' bytes, changed ' + $fi.LastWriteTime.ToUniversalTime().ToString('yyyy-MM-dd HH:mm') + ' UTC'
        try { $vi = $fi.VersionInfo; if ($vi.FileVersion) { $f += ', version ' + ("$($vi.FileVersion)" -replace '\s.*$', '') }; if ($vi.CompanyName) { $f += ', ' + ("$($vi.CompanyName)" -replace '[^\x20-\x7E]', '') } } catch { }
        $facts += $f
        $rd = $true; try { $fs = [IO.File]::Open($p, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite); $fs.Close() } catch { $rd = $false; $facts += ('  Not readable: ' + (Protect-Text $_.Exception.Message)) }
        $sg = ''; try { $sg = "$((Get-AuthenticodeSignature -FilePath $p -ErrorAction Stop).Status)" } catch { }
        if ($sg -and $sg -ne 'Valid') { $facts += ('  Signature: ' + $sg + $(if ($sg -eq 'NotSigned') { ' (system files are often catalog-signed: this alone is not a fault)' } else { '' })) }
        if (-not $rd) { return New-Object PSObject -Property @{ Kind = 'File'; Title = ('File ' + $p); Facts = $facts; Cause = ('File setup could not read: ' + $p); Why = 'The file is there but locked or denied.'; Steps = @('Find what locks or protects it (antivirus, a backup or encryption agent) and pause or exclude it during the upgrade', 'Run the upgrade again'); Severity = 'Warn'; Link = '' } }
        return New-Object PSObject -Property @{ Kind = 'File'; Title = ('File ' + $p); Facts = $facts; Cause = ''; Why = ''; Steps = @(); Severity = 'Good'; Link = '' }
    }
    $dir = Split-Path -Parent $p; $de = $false; if ($dir) { $de = Test-Path -LiteralPath $dir }
    $facts += ('File ' + $p + ': MISSING' + $(if ($dir) { ' (its folder ' + $(if ($de) { 'exists' } else { 'is missing too' }) + ')' } else { '' }))
    $owner = ''
    if ($p -match '(?i)\\(System32\\drivers|INF|DriverStore)\\') { $owner = 'a driver' } elseif ($p -match '(?i)\$WINDOWS\.~BT|.Sources.') { $owner = 'the setup media' } elseif ($p -match '(?i)\\Program Files') { $owner = 'an installed program' }
    $steps = @()
    if ($owner -eq 'the setup media') { $steps += 'The setup files are incomplete: delete C:\$WINDOWS.~BT, copy or download the media again (check its hash)' }
    elseif ($owner -eq 'a driver') { $steps += 'Find the driver that owns this file (pnputil /enum-drivers, Device Manager); reinstall it from the vendor or remove it before the upgrade' }
    elseif ($owner -eq 'an installed program') { $steps += 'Repair or reinstall the program that owns this file (Programs and Features), or uninstall it before the upgrade' }
    else { $steps += 'Find the program or driver that owns this file and repair, reinstall or remove it' }
    $steps += 'Run the upgrade again'
    New-Object PSObject -Property @{ Kind = 'File'; Title = ('File ' + $p); Facts = $facts; Cause = ('Missing file ' + $p + $(if ($owner) { ' (' + $owner + ')' } else { '' })); Why = 'Setup needs this file and it is not on the disk.'; Steps = $steps; Severity = 'Bad'; Link = '' }
}
function Get-WinCaseDeep($Case) {
    # Looks deeper at a case whose root names a driver or a file (the common ones): checks them on this host,
    # read-only. Returns the checks (Get-WinDriverCheck / Get-WinFileCheck results), broken ones first.
    if (-not $Script:WinDeepCache) { $Script:WinDeepCache = @{} }
    $txt = @(); foreach ($e in @($Case.Entries)) { if ($e.Role -eq 'Root' -or $e.Role -eq 'Context') { $txt += "$($e.Detail)" } }
    if (-not $txt.Count -and $Case.Root) { $txt += "$($Case.Root.Detail)" }
    $cl = Get-WinCaseClues $txt
    $out = @()
    foreach ($i in $cl.Infs) {
        $k = 'inf|' + $i
        if (-not $Script:WinDeepCache.ContainsKey($k)) { try { $Script:WinDeepCache[$k] = Get-WinDriverCheck $i $cl.Devices } catch { $Script:WinDeepCache[$k] = $null } }
        if ($Script:WinDeepCache[$k]) { $out += $Script:WinDeepCache[$k] }
    }
    foreach ($f in $cl.Files) {
        $k = 'file|' + $f.ToLower()
        if (-not $Script:WinDeepCache.ContainsKey($k)) { try { $Script:WinDeepCache[$k] = Get-WinFileCheck $f } catch { $Script:WinDeepCache[$k] = $null } }
        if ($Script:WinDeepCache[$k]) { $out += $Script:WinDeepCache[$k] }
    }
    @(@($out | Where-Object { $_.Severity -eq 'Bad' }) + @($out | Where-Object { $_.Severity -eq 'Warn' }) + @($out | Where-Object { $_.Severity -eq 'Good' }))
}
function Add-WinCaseDeep($Case) {
    # Puts the deeper checks on the case (Deep) and their verdicts first in its causes, so the card, the TL;DR
    # and the laptop line name the driver or file found on this host instead of a generic fix.
    $d = @(Get-WinCaseDeep $Case)
    Add-Member -InputObject $Case -MemberType NoteProperty -Name Deep -Value $d -Force
    $new = @()
    foreach ($x in $d) {
        if (-not $x.Cause) { continue }
        $new += New-Object PSObject -Property @{ Cause = $x.Cause; Research = ('Checked on this host: ' + $x.Why); Steps = @($x.Steps); Link = $x.Link; From = 'checked on this host' }
    }
    if ($new.Count) {
        # The general driver research is replaced by what was found on this host
        $rest = @($Case.Causes | Where-Object { $_ -and -not (@($d | Where-Object { $_.Kind -eq 'Driver' -and $_.Cause }).Count -and $_.Cause -eq 'Driver package that setup cannot carry over') })
        $Case.Causes = @($new + $rest)
    }
    $Case
}
function Get-WinStepText([string]$Phase, [string]$Operation) {
    # The setup step in plain words: How (what setup was doing) and Where (which part of the upgrade)
    $ph = ("$Phase" -replace '\s*\([^()]*\)', '').Trim(); $op = ("$Operation" -replace '\s*\([^()]*\)', '').Trim()
    $where = ''
    if ($ph -match '^Downlevel') { $where = 'in the old Windows, before the first restart' }
    elseif ($ph -match '^SafeOS') { $where = 'in the setup environment, after the first restart' }
    elseif ($ph -match '^First boot.* or ') { $where = 'in the new Windows (first or second start)' }
    elseif ($ph -match '^First boot') { $where = 'in the first start of the new Windows' }
    elseif ($ph -match '^OOBE') { $where = 'in the second start of the new Windows' }
    elseif ($ph -match '^Uninstall') { $where = 'while going back to the old Windows' }
    $ops = @{ 'Install drivers' = 'installing drivers'; 'Add driver' = 'adding a driver'; 'Apply image' = 'applying the new Windows image'; 'Download updates' = 'downloading setup updates'
        'Install updates' = 'installing setup updates'; 'Sysprep' = 'preparing the new Windows'; 'Boot' = 'starting the new Windows'; 'Pre-OOBE' = 'finishing setup before the first sign-in'
        'Copy payload' = 'copying the setup files'; 'Prepare rollback' = 'preparing the way back'; 'Prepare SafeOS' = 'preparing the setup environment' }
    $how = ''
    if ($op -eq 'Migrate data') { if ($ph -match '^(Downlevel|SafeOS)') { $how = 'collecting the drivers, data and settings to carry over' } else { $how = 'moving user data and settings to the new Windows' } }
    elseif ($ops.ContainsKey($op)) { $how = $ops[$op] }
    elseif ($op -and $op -notmatch '^(Unknown|Diagnostics)') { $how = $op.ToLower() }
    New-Object PSObject -Property @{ How = $how; Where = $where; Text = ((@($how, $where) | Where-Object { $_ }) -join ', ') }
}
function Get-WinUpgradeError([int]$Days, [int]$LogLines) {
    # Read-only. Every Windows error code found for an in-place upgrade, setup or servicing failure in the last
    # $Days days: Errors (newest first, one per code, at most 10), Log (excerpt lines, only when $LogLines > 0),
    # Notes (what could not be read, e.g. the setup folder without administrator rights; not a failed read).
    if ($Days -lt 1) { $Days = 5 }
    $since = (Get-Date).AddDays(-$Days)
    $list = New-Object Collections.ArrayList; $log = New-Object Collections.ArrayList; $notes = New-Object Collections.ArrayList
    $rx = '(?i)\b0x([0-9A-F]{8})\b(?:\s*-\s*0x([0-9A-F]{1,5})\b)?'
    $skip = @('00000000', 'C1900210', '00000001')
    $add = {
        param($Code, $Ext, $Src, $At, $Detail)
        $c = "$Code".ToUpper(); if ($skip -contains $c) { return }
        if ($c -match '^0000([0-9A-F]{4})$') { $c = '8007' + $Matches[1] }   # bare Win32 code = its HRESULT (0x0000001F = 0x8007001F)
        $t = ''; if ($At) { try { $t = ([DateTime]$At).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') } catch { } }
        $r = ("$Detail" -replace '[^\x20-\x7E]', ' ' -replace '\s+', ' ').Trim()
        if ($r.Length -gt 280) {
            # Long line: keep its start (what failed) and the part around the code, never cut the code off
            $p = $r.ToUpper().IndexOf($c); if ($p -lt 0) { $p = 0 }
            if ($p -lt 220) { $r = $r.Substring(0, 280) + '...' }
            else { $st = [Math]::Min($p - 50, $r.Length - 125); $r = $r.Substring(0, 150) + ' ... ' + $r.Substring($st, [Math]::Min(125, $r.Length - $st)) + $(if ($st + 125 -lt $r.Length) { '...' } else { '' }) }
        }
        $d = Protect-Text $r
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
        $seen = @{}; $hits = @()
        for ($i = $lines.Count - 1; $i -ge 0 -and $hits.Count -lt 10; $i--) {
            $l = $lines[$i]
            if ($isAct -and $l -notmatch '^\S+ \S+,? +Error\b' -and $l -notmatch '(?i)overall result') { continue }
            if ($isCbs -and $l -notmatch '^\S+ \S+,? +(Error|Fatal)\b') { continue }   # CBS Info/Warning lines say 'Failed' too: not errors
            if ($l -match '(?i)swallowing') { continue }   # hwreqchk and others: an error setup ignored on purpose
            $hit = [regex]::Match($l, $rx); if (-not $hit.Success) { continue }
            $key = $hit.Groups[1].Value.ToUpper() + '-' + $hit.Groups[2].Value.ToUpper()
            if ($skip -contains $hit.Groups[1].Value.ToUpper()) { continue }
            $at = $fi.LastWriteTime; if ($l -match '^(\d{4}-\d\d-\d\d[ T]\d\d:\d\d:\d\d)') { try { $at = [DateTime]::Parse($Matches[1], $Script:Inv) } catch { } }
            if ($seen.ContainsKey($key) -and ($seen[$key] - $at).TotalMinutes -le 45) { continue }   # the same code again in the same run; an earlier run keeps its own
            $seen[$key] = $at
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
    $cause = $null; try { $cause = Get-WinRootCause $list } catch { }
    $cases = @(); try { $cases = @(Get-WinErrorCases $list) } catch { [void]$notes.Add('Cases: ' + (Protect-Text $_.Exception.Message)) }   # copies: built before the merge below
    foreach ($c in @($cases | Select-Object -First 5)) {
        # A driver or a file named by setup (the common causes): checked on this host, read-only
        try { [void](Add-WinCaseDeep $c) } catch { [void]$notes.Add('Driver/file check: ' + (Protect-Text $_.Exception.Message)) }
    }
    $by = @{}; $also = @{}
    foreach ($e in $list) {
        $k = ($e.Code -replace '^0x0000', '0x8007') + '|' + $e.Extend   # 0x0000001F and 0x8007001F are the same error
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
    New-Object PSObject -Property @{ Errors = $out; Log = $logOut; Notes = @($notes); Cause = $cause; Cases = $cases }
}
function ConvertTo-WinErrorLines($Found) {
    # Result lines: WinError=Code|Extend|Source|At|Detail, WinErrorCause=Code|Source|At|Why|Fix,
    # WinErrorCase=Id|Kind|Start|End|RootCode|Codes|Why|Fix|Causes, WinErrorNote=..., WinErrorLog=...
    $l = @()
    foreach ($e in @($Found.Errors)) { if ($e) { $l += ('WinError=' + (@($e.Code, $e.Extend, $e.Source, $e.At, $e.Detail) -join '|')) } }
    if ($Found.Cause) { $c = $Found.Cause; $l += ('WinErrorCause=' + (@($c.Code, $c.Source, $c.At, (Protect-Text $c.Why), (Protect-Text $c.Fix)) -join '|')) }
    foreach ($k in @($Found.Cases | Select-Object -First 10)) {
        if (-not $k) { continue }
        $r = $k.Root
        $l += ('WinErrorCase=' + (@($k.Id, $k.Kind, $k.Start, $k.End, $(if ($r) { $r.Code } else { '' }), (@($k.Codes) -join ' '), $(if ($r) { Protect-Text $r.Why } else { '' }), $(if ($r) { Protect-Text $r.Fix } else { '' }), (Protect-Text (@($k.Causes | ForEach-Object { $_.Cause }) -join ' / '))) -join '|'))
    }
    foreach ($n in @($Found.Notes)) { if ($n) { $l += ('WinErrorNote=' + $n) } }
    foreach ($x in @($Found.Log)) { if ($x) { $l += ('WinErrorLog=' + $x) } }
    $l
}
function Show-WinCaseLine($Case) {
    # One line per case: id, kind, time, root code and the first probable cause
    $k = $Case; $r = $k.Root
    $t = ("$($k.End)" -replace 'T', ' ' -replace ':\d\dZ$', '')
    $txt = ('  [{0}] {1,-7} {2,-16}  {3}  {4}' -f $k.Id, $k.Kind, $t, $(if ($r) { $r.Code + ' ' + (Get-WinErrorInfo (("$($r.Code)" -split '-')[0]) $(if ("$($r.Code)" -match '-(0x[0-9A-F]+)$') { $Matches[1] } else { '' })).Plain } else { '' }), $(if (@($k.Codes).Count -gt 1) { '(+' + (@($k.Codes).Count - 1) + ' related)' } else { '' }))
    if ($k.Id -eq 1) { Bad $txt } else { Warn $txt }
    if (@($k.Causes).Count) { Mute ('       cause: ' + @($k.Causes)[0].Cause) }
}
function Show-WinErrors($Found) {
    # Screen: each code with its meaning, phase, where it was found and what to do
    $err = @($Found.Errors | Where-Object { $_ })
    if (-not $err.Count) { Good '  Windows errors none found (upgrade, setup, servicing)' }
    if ($Found.Cause) {
        $c = $Found.Cause
        Bad ('  PROBABLE CAUSE  {0}  {1}' -f $c.Code, $c.Name)
        Write-Host ('      ' + $c.Why)
        if ($c.Phase) { Write-Host ('      Phase: ' + $c.Phase + $(if ($c.Operation) { '; operation: ' + $c.Operation } else { '' })) }
        Write-Host ('      Found: {0} at {1}' -f $c.Source, $c.At)
        Mute ('      Line:  ' + $c.Detail)
        Warn ('      Fix:   ' + $c.Fix)
        Mute '      The other codes of that attempt (cancel, rollback, timeouts) are usually consequences of it.'
        Write-Host ''
    }
    $cs = @($Found.Cases | Where-Object { $_ })
    if ($cs.Count) {
        Info ('  CASES ({0}: one per failed attempt, 1 = newest)' -f $cs.Count)
        foreach ($k in $cs) { Show-WinCaseLine $k }
        Write-Host ''
    }
    foreach ($e in $err) {
        $i = Get-WinErrorInfo $e.Code $e.Extend $e.Source $e.Detail
        Bad ('  Windows error {0}  {1}  ({2})' -f $i.Full, $i.Name, $i.Family)
        Write-Host ('      {0}' -f $i.Text)
        if ($i.Phase) { Write-Host ('      Phase: ' + $i.Phase + $(if ($i.Operation) { '; operation: ' + $i.Operation } else { '' })) }
        Write-Host ('      Found: {0}{1}' -f $e.Source, $(if ($e.At) { ' at ' + $e.At } else { '' }))
        if ($e.Detail) { Mute ('      Line:  ' + $e.Detail) }
        if ($i.Gle) { Mute ('      gle:   ' + $i.Gle) }
        Warn ('      Do:    ' + $i.Hint)
    }
    foreach ($n in @($Found.Notes)) { if ($n) { Mute ('  Note: ' + $n) } }
}
# VMM-WINERROR-END
function Get-Facts($Data) {
    # Each read stands alone: one that fails leaves its fields empty, is listed as a Problem, and the rest still run.
    $s = $Data['Settings']
    $f = @{
        Name = $env:COMPUTERNAME; OS = ''; Edition = ''; InstallType = ''; Lang = ''; Version = ''; Build = ''; UBR = ''; SP = ''; Arch = ''
        InstallDate = ''; LastBoot = ''; UptimeDays = ''; Manufacturer = ''; Model = ''; Platform = 'Unknown'; Cpus = ''; RamGB = ''
        Domain = ''; DomainController = ''; Cluster = 'No'; Iis = 'No'; Exchange = 'No'; CTotalGB = $null; CFreeGB = $null
        Disks = @(); PendingReboot = @(); Patches = @(); PatchCount = ''; LastPatch = ''; WuService = ''; Wsus = ''
        Features = @(); Software = @(); Sql = @(); Agents = @{}; TlsLegacy = ''; Licence = ''; DotNet = ''; TimeZone = ''
        EventsSystem = ''; EventsApplication = ''; PSVersion = "$($PSVersionTable.PSVersion)"; Admin = (Test-Admin)
        WinErrors = $null
    }
    $cv = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    try {
        $os = Get-Wmi 'Win32_OperatingSystem'
        $f.OS = ConvertTo-Ascii "$($os.Caption)"; $f.Version = "$($os.Version)"; $f.Build = "$($os.BuildNumber)"; $f.SP = "$($os.ServicePackMajorVersion)"
        try { $f.Arch = "$($os.OSArchitecture)" } catch { }
        try { $f.Lang = (New-Object Globalization.CultureInfo([int]$os.OSLanguage)).Name } catch { }
        foreach ($pair in @(@('LastBoot', $os.LastBootUpTime), @('InstallDate', $os.InstallDate))) {
            try {
                $d = $pair[1]; if ($d -isnot [DateTime]) { $d = $os.ConvertToDateTime($d) }
                $f[$pair[0]] = $d.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
                if ($pair[0] -eq 'LastBoot') { $f.UptimeDays = [math]::Round(((Get-Date) - $d).TotalDays, 1) }
            } catch { }
        }
        try { $f.RamGB = [math]::Round([double]$os.TotalVisibleMemorySize / 1MB, 1) } catch { }
    } catch { Add-Problem 'Operating system' $_ }
    $f.Edition = "$(Get-RegValue $cv 'EditionID')"; $f.InstallType = "$(Get-RegValue $cv 'InstallationType')"; $f.UBR = "$(Get-RegValue $cv 'UBR')"
    try { $f.TimeZone = [TimeZoneInfo]::Local.Id } catch { }
    try {
        $cs = Get-Wmi 'Win32_ComputerSystem'
        $f.Manufacturer = "$($cs.Manufacturer)"; $f.Model = "$($cs.Model)"
        $az = $false; try { $az = [bool](Get-Service -Name WindowsAzureGuestAgent -ErrorAction SilentlyContinue) } catch { }
        $f.Platform = Get-PlatformName "$($cs.Manufacturer)" "$($cs.Model)" $az
        $f.Domain = "$($cs.Domain)"; if (-not $cs.PartOfDomain) { $f.Domain = 'WORKGROUP (' + $cs.Domain + ')' }
        $f.DomainController = 'No'; if ([int]$cs.DomainRole -ge 4) { $f.DomainController = 'Yes' }
        try { $f.Cpus = "$($cs.NumberOfLogicalProcessors)" } catch { }
    } catch { Add-Problem 'Computer model and domain' $_ }
    try {
        foreach ($d in @(Get-Wmi 'Win32_LogicalDisk' 'DriveType=3')) {
            if (-not $d) { continue }
            $size = [math]::Round([double]$d.Size / 1GB, 1); $free = [math]::Round([double]$d.FreeSpace / 1GB, 1)
            $f.Disks += New-Object PSObject -Property @{ Drive = "$($d.DeviceID)"; FileSystem = "$($d.FileSystem)"; SizeGB = $size; FreeGB = $free }
            if ($d.DeviceID -eq 'C:') { $f.CTotalGB = $size; $f.CFreeGB = $free }
        }
    } catch { Add-Problem 'Disks' $_ }
    try { $f.PendingReboot = @(Get-PendingReboot) } catch { Add-Problem 'Pending reboot' $_ }
    try {
        $q = @(Get-Wmi 'Win32_QuickFixEngineering')
        $list = @()
        foreach ($h in $q) { if ($h -and $h.HotFixID) { $list += New-Object PSObject -Property @{ Id = "$($h.HotFixID)"; Date = (ConvertTo-Date $h.InstalledOn) } } }
        $f.PatchCount = "$($list.Count)"
        $dated = @($list | Where-Object { $_.Date } | Sort-Object Date)
        if ($dated.Count) { $f.LastPatch = $dated[$dated.Count - 1].Date.ToString('yyyy-MM-dd'); $f.Patches = @($dated | Select-Object -Last 10) }
    } catch { Add-Problem 'Installed patches' $_ }
    try {
        $wu = Get-Wmi 'Win32_Service' "Name='wuauserv'"
        if ($wu) { $f.WuService = "$($wu.State) ($($wu.StartMode))" } else { $f.WuService = 'Not found' }
        $f.Wsus = 'No'; if (Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' 'WUServer') { $f.Wsus = 'Yes' }
    } catch { Add-Problem 'Windows Update service' $_ }
    if ($f.OS -like '*Server*') { try {
        $names = @()
        if (-not (Get-Command Get-WindowsFeature -ErrorAction SilentlyContinue)) { try { Import-Module ServerManager -ErrorAction Stop } catch { } }
        if (Get-Command Get-WindowsFeature -ErrorAction SilentlyContinue) {
            foreach ($x in @(Get-WindowsFeature -ErrorAction Stop)) { if ($x -and $x.Installed) { $names += "$($x.Name)" } }
        } else {
            foreach ($x in @(Get-Wmi 'Win32_ServerFeature')) { if ($x) { $names += "$($x.Name)" } }
        }
        $f.Features = $names
    } catch { Add-Problem 'Roles and features' $_ } }   # a client OS has no server roles to read
    try {
        $svc = @(Get-Wmi 'Win32_Service')
        foreach ($x in $svc) {
            if (-not $x) { continue }
            if ($x.Name -eq 'ClusSvc') { $f.Cluster = 'Yes' }
            if ($x.Name -eq 'W3SVC') { $f.Iis = 'Yes' }
            if ($x.Name -eq 'MSExchangeIS' -or $x.Name -eq 'MSExchangeServiceHost') { $f.Exchange = 'Yes' }
        }
        $ag = $Data['Agents']; if (-not $ag) { $ag = @{} }
        foreach ($k in $ag.Keys) {
            $hit = $null
            foreach ($pat in @($ag[$k])) { if (-not $hit -and $pat) { $hit = $svc | Where-Object { $_ -and ($_.Name -like $pat -or $_.DisplayName -like $pat) } | Select-Object -First 1 } }
            $v = 'Not installed'
            if ($hit) { if ($hit.State -eq 'Running') { $v = 'Running' } else { $v = 'Installed (' + $hit.State + ')' } }
            $f.Agents[$k] = $v
        }
    } catch { Add-Problem 'Services and agents' $_ }
    try {
        $apps = @(); $seenApp = @()
        foreach ($root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
            foreach ($i in @(Get-ChildItem $root -ErrorAction SilentlyContinue)) {
                if (-not $i) { continue }
                $pp = Get-ItemProperty $i.PSPath -ErrorAction SilentlyContinue
                if ($pp -and $pp.DisplayName -and -not $pp.SystemComponent) {
                    $line = (ConvertTo-Ascii "$($pp.DisplayName)") + '|' + (ConvertTo-Ascii "$($pp.DisplayVersion)")
                    if ($seenApp -notcontains $line) { $seenApp += $line; $apps += $line }
                }
            }
        }
        $f.Software = @($apps | Sort-Object)
    } catch { Add-Problem 'Installed software' $_ }
    try {
        $f.Sql = @(Get-SqlInstances)
        foreach ($i in $f.Sql) { if ($i) { Update-SqlLive $i ([double]$s['SqlBackupMaxAgeHours']) } }
    } catch { Add-Problem 'SQL instances' $_ }
    try {
        $on = @()
        foreach ($t in '1.0', '1.1') {
            $e = Get-RegValue ('HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS ' + $t + '\Server') 'Enabled'
            if ($null -eq $e -or $e -ne 0) { $on += ('TLS ' + $t) }   # no key = Windows default = enabled
        }
        if ($on.Count) { $f.TlsLegacy = 'No (' + ($on -join ', ') + ' enabled)' } else { $f.TlsLegacy = 'Yes' }
    } catch { Add-Problem 'Legacy TLS' $_ }
    try {
        $names = @{ 0 = 'Unlicensed'; 1 = 'Licensed'; 2 = 'Grace period (OOB)'; 3 = 'Grace period (OOT)'; 4 = 'Grace period (non-genuine)'; 5 = 'Notification'; 6 = 'Grace period (extended)' }
        $p = @(Get-Wmi 'SoftwareLicensingProduct' "Name LIKE 'Windows%' AND PartialProductKey IS NOT NULL")
        if ($p.Count -and $p[0]) { $f.Licence = $names[[int]$p[0].LicenseStatus] } else { $f.Licence = 'No product key installed' }
    } catch { Add-Problem 'Windows licence' $_ }
    $rel = Get-RegValue 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' 'Release'
    if ($rel) { $f.DotNet = '4.x release ' + $rel } elseif (Test-Path 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v3.5') { $f.DotNet = '3.5' }
    foreach ($log in 'System', 'Application') {
        try { $e = Get-EventCount $log ([double]$s['EventLogHours']); $f['Events' + $log] = "$($e.Count)"; if ($e.Top) { $f['Events' + $log] += ' (' + $e.Top + ')' } }
        catch { Add-Problem ('Event log ' + $log) $_ }
    }
    # Windows error codes (upgrade, setup, servicing): always; log excerpt lines only with SetupLogLines or -SetupLogs
    try { $f.WinErrors = Get-WinUpgradeError ([int]$s['WinErrorDays']) (Get-SetupLogLines $s) } catch { Add-Problem 'Windows error codes' $_ }
    New-Object PSObject -Property $f
}

# ============================================================== result file
function ConvertTo-ResultLines($Facts, $Policy, $Data, [string]$Kind) {
    $yn = { param($b) if ($b) { 'Yes' } else { 'No' } }
    $l = @(
        'Format=VMMF1', ('Kind=' + $Kind), ('FallbackVersion=' + $FallbackVersion), ('ExportedAt=' + [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')),
        ('Name=' + $Facts.Name), ('OS=' + $Facts.OS), ('Edition=' + $Facts.Edition), ('InstallType=' + $Facts.InstallType), ('Lang=' + $Facts.Lang),
        ('Version=' + $Facts.Version), ('Build=' + $Facts.Build), ('UBR=' + $Facts.UBR), ('SP=' + $Facts.SP), ('Arch=' + $Facts.Arch),
        ('InstallDate=' + $Facts.InstallDate), ('LastBoot=' + $Facts.LastBoot), ('UptimeDays=' + (Num $Facts.UptimeDays)),
        ('Manufacturer=' + $Facts.Manufacturer), ('Model=' + $Facts.Model), ('Platform=' + $Facts.Platform), ('Cpus=' + $Facts.Cpus), ('RamGB=' + (Num $Facts.RamGB)),
        ('CTotalGB=' + (Num $Facts.CTotalGB)), ('CFreeGB=' + (Num $Facts.CFreeGB)),
        ('PendingReboot=' + (& $yn (@($Facts.PendingReboot).Count -gt 0))), ('PendingRebootWhy=' + (@($Facts.PendingReboot) -join ', ')),
        ('PatchCount=' + $Facts.PatchCount), ('LastPatch=' + $Facts.LastPatch), ('WuService=' + $Facts.WuService), ('Wsus=' + $Facts.Wsus),
        ('Cluster=' + $Facts.Cluster), ('Iis=' + $Facts.Iis), ('Exchange=' + $Facts.Exchange), ('DotNet=' + $Facts.DotNet), ('TimeZone=' + $Facts.TimeZone),
        ('EventsSystem=' + $Facts.EventsSystem), ('EventsApplication=' + $Facts.EventsApplication),
        ('PSVersion=' + $Facts.PSVersion), ('Elevated=' + (& $yn $Facts.Admin)),
        ('Inv.Domain=' + $Facts.Domain), ('Inv.DomainController=' + $Facts.DomainController), ('Inv.WindowsLicense=' + $Facts.Licence),
        ('Inv.TlsLegacyDisabled=' + $Facts.TlsLegacy), ('Inv.SqlPresent=' + (& $yn (@($Facts.Sql).Count -gt 0)))
    )
    $sqlShort = @()
    foreach ($i in @($Facts.Sql)) {
        if (-not $i) { continue }
        $tag = ''; if ($i.Bits -eq '32-bit') { $tag = ' (32-bit)' }
        $sqlShort += ($i.Name + ' ' + $i.Version + ' ' + $i.Edition + $tag)
        $v = Get-SqlVerdict $i $Data $(if ($Policy -and $Policy.Entry) { "$($Policy.Entry['Next'])" } else { '' })
        $l += ('SqlInstance=' + (@($i.Name, $i.Bits, $i.Version, $i.Level, $i.Update, $i.Edition, $i.Service, $i.Clustered, $i.Hadr, $i.Databases, @($i.Stale).Count, $v.Verdict) -join '|'))
        # Database names stay on screen only: the result file is not encrypted (db1, db2... in the order read)
        $k = 0
        foreach ($st in @($i.Stale)) { if ($st) { $k++; $l += ('SqlStaleBackup=' + $i.Name + '|db' + $k + '|' + ("$st" -split '\|')[-1]) } }
    }
    $l += ('Sql=' + ($sqlShort -join '; '))
    foreach ($k in @($Facts.Agents.Keys | Sort-Object)) { $l += ('Inv.' + $k + '=' + $Facts.Agents[$k]) }
    foreach ($d in @($Facts.Disks)) { if ($d) { $l += ('Disk=' + $d.Drive + '|' + $d.FileSystem + '|' + (Num $d.SizeGB) + '|' + (Num $d.FreeGB)) } }
    foreach ($p in @($Facts.Patches)) { if ($p) { $l += ('Patch=' + $p.Id + '|' + $p.Date.ToString('yyyy-MM-dd')) } }
    foreach ($x in @($Facts.Features)) { if ($x) { $l += ('Feature=' + $x) } }
    foreach ($x in @($Facts.Software)) { if ($x) { $l += ('Software=' + $x) } }
    if ($Policy) {
        $l += ('Policy.Scope=' + $Policy.Scope); $l += ('Policy.Why=' + $Policy.Why)
        foreach ($w in @($Policy.Warnings)) { if ($w) { $l += ('Policy.Warning=' + $w) } }
        if ($Policy.Entry) { $l += ('Policy.NextOs=' + $Policy.Entry['Next']) }
    }
    if ($Facts.WinErrors) { $l += @(ConvertTo-WinErrorLines $Facts.WinErrors) }
    foreach ($p in @($Script:Problems)) { if ($p) { $l += ('Problem=' + $p) } }
    $l
}
function Save-ResultFile($Lines, [string]$Dir, [string]$Kind) {
    Initialize-WorkDir $Dir
    $name = 'VMMF_{0}_{1}_{2}.txt' -f ($env:COMPUTERNAME -replace '[^A-Za-z0-9_-]', '_'), $Kind, (Get-Date).ToString('yyyyMMdd_HHmmss')
    $path = Join-Path $Dir $name
    [IO.File]::WriteAllText($path, (($Lines -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding($false)))
    $path
}

# ============================================================== work folder, log, lock
function Get-SetupLogLines($S) {
    # Error lines per setup/CBS log carried in the result: 0 (default), SetupLogLines, or 20 with -SetupLogs
    $n = 0; if ($S -and (Test-IsNumber $S['SetupLogLines'])) { $n = [int]$S['SetupLogLines'] }
    if ($SetupLogs -and $n -lt 20) { $n = 20 }
    $n
}
function Copy-SetupLogs([string]$Dir) {
    # Optional (-SetupLogs or Settings.CopySetupLogs): copies of the setup and servicing logs into the work folder
    # under C:\Temp. The originals are only read. Returns the folder, or '' when there was nothing to copy.
    $win = $env:SystemRoot; if (-not $win) { $win = 'C:\Windows' }
    $sys = $env:SystemDrive; if (-not $sys) { $sys = 'C:' }
    $src = @(
        ($sys + '\$WINDOWS.~BT\Sources\Panther'), ($sys + '\$WINDOWS.~BT\Sources\Rollback'), ($win + '\Panther'), ($win + '\Panther\NewOs\Panther')
    )
    $dest = Join-Path $Dir ('SetupLogs_' + (Get-Date).ToString('yyyyMMdd_HHmmss'))
    $n = 0
    foreach ($d in $src) {
        foreach ($pat in 'setuperr.log', 'setupact.log', 'CompatData*.xml') {
            foreach ($fi in @(Get-ChildItem -LiteralPath $d -Filter $pat -Force -ErrorAction SilentlyContinue)) {
                if (-not $fi -or $fi.PSIsContainer) { continue }
                $to = Join-Path $dest (($d.Substring(3) -replace '[\\$~\.]+', '_').Trim('_'))
                if (-not (Test-Path -LiteralPath $to)) { New-Item -ItemType Directory -Path $to -Force | Out-Null }
                try { Copy-Item -LiteralPath $fi.FullName -Destination $to -Force -ErrorAction Stop; $n++ } catch { Warn (' Not copied: ' + $fi.Name + ': ' + (Protect-Text $_.Exception.Message)) }
            }
        }
    }
    $cbs = Join-Path $win 'Logs\CBS\CBS.log'
    if (Test-Path -LiteralPath $cbs) {
        if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }
        try { Copy-Item -LiteralPath $cbs -Destination $dest -Force -ErrorAction Stop; $n++ } catch { Warn (' Not copied: CBS.log: ' + (Protect-Text $_.Exception.Message)) }
    }
    if ($n) { return $dest }
    ''
}
function Show-WinErrorBlock($Found, [string]$StepId) {
    # After a failed upgrade/scan: the code with its meaning, and the copies of the logs when asked for
    if ($Found) { Show-WinErrors $Found }
    foreach ($e in @($Found.Errors | Select-Object -First 3)) { if ($e) { $i = Get-WinErrorInfo $e.Code $e.Extend; Write-Log $StepId 'WinError' ($i.Full + ' ' + $i.Name + ' - ' + $i.Phase + ' - ' + $e.Source) } }
    if ($SetupLogs -or $Script:Data['Settings']['CopySetupLogs'] -eq $true) {
        $d = Copy-SetupLogs $Script:WorkRoot
        if ($d) { Good (' Setup logs copied to ' + $d) } else { Mute ' No setup logs to copy.' }
    } else { Mute ' Setup logs not copied (run with -SetupLogs to keep a copy in the work folder).' }
}
function Initialize-WorkDir([string]$Dir) {
    if (Test-Path -LiteralPath $Dir) { return }
    New-Item -ItemType Directory -Path $Dir -Force | Out-Null
    # Only Administrators, SYSTEM and the current user (by SID, no names) can read the folder.
    try {
        $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $null = & icacls.exe $Dir /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' "*${me}:(OI)(CI)F" 2>&1
    } catch { Warn ' Could not restrict the work folder permissions (icacls failed).' }
}
function Write-Log([string]$StepId, [string]$Status, [string]$Note) {
    try {
        Initialize-WorkDir $Script:WorkRoot
        $line = '{0}|{1}|{2}|{3}' -f [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'), $StepId, $Status, (Protect-Text $Note)
        Add-Content -LiteralPath (Join-Path $Script:WorkRoot ('fallback_' + (Get-Date).ToString('yyyyMMdd') + '.log')) -Value $line -Encoding ASCII
    } catch { }
}
function Enter-Lock([string]$Dir) {
    # 0 = locked, 6 = another copy holds the lock, 1 = the work folder cannot be created
    try { Initialize-WorkDir $Dir } catch { Bad (' Cannot create the work folder ' + $Dir + ': ' + (Protect-Text $_.Exception.Message)); return 1 }
    try { $Script:Lock = [IO.File]::Open((Join-Path $Dir 'fallback.lock'), 'OpenOrCreate', 'ReadWrite', 'None'); return 0 }
    catch {
        # A sharing violation (another copy holds the file) arrives wrapped in a method invocation error
        $e = $_.Exception; if ($e.InnerException) { $e = $e.InnerException }
        if ($e -is [IO.IOException]) { return 6 }
        Bad (' Cannot open the lock file in ' + $Dir + ': ' + (Protect-Text $e.Message))
        return 1
    }
}
function Exit-Lock {
    if ($Script:Lock) {
        try { $Script:Lock.Close() } catch { }
        $Script:Lock = $null
        try { Remove-Item -LiteralPath (Join-Path $Script:WorkRoot 'fallback.lock') -Force -ErrorAction SilentlyContinue } catch { }
    }
}

# ============================================================== prompts and gates
function Test-Interactive {
    if (-not [Environment]::UserInteractive) { return $false }
    foreach ($a in [Environment]::GetCommandLineArgs()) { if ($a -like '-NonI*') { return $false } }
    $true
}
function Wait-BeforeClose {
    # Started by right-click > Run with PowerShell (the script is on this process's command line), the window
    # closes at exit: keep the last message readable. A console you typed the command in stays open anyway.
    if (-not (Test-Interactive) -or -not $Script:SelfPath) { return }
    $leaf = Split-Path -Leaf $Script:SelfPath
    $mine = $false; foreach ($a in [Environment]::GetCommandLineArgs()) { if ($a -like ('*' + $leaf + '*')) { $mine = $true } }
    if (-not $mine) { return }
    try { Read-Host ' Enter to close this window' | Out-Null } catch { }
}
function Read-Answer([string]$Prompt) {
    if (-not (Test-Interactive)) { return $null }
    try { return (Read-Host $Prompt) } catch { return $null }
}
function Confirm-Yes([string]$What) {
    # 0 = confirmed, 8 = cancelled, 2 = no console to type YES
    Warn (' ' + $What)
    $a = Read-Answer ' Type YES to run it, anything else cancels'
    if ($null -eq $a) { Bad ' No console: a change needs a person to type YES. Run it in a console.'; return 2 }
    if ($a -ceq 'YES') { return 0 }
    Mute ' Cancelled.'
    8
}
function Test-WindowStill([string]$StepId) {
    # Prompts wait for a person: read the time window again right before the change runs. 0 = still open, 3 = closed.
    $w = Get-Window $Script:Data['Settings'] ([DateTime]::UtcNow)
    if ($w.ChangesAllowed) { return 0 }
    Bad (' ' + $w.Why + ' The window closed while waiting for your answer: nothing was run.')
    Write-Log $StepId 'Blocked' 'time window closed while waiting for confirmation'
    3
}
function Confirm-Rollback([string]$StepId) {
    # Before ANY change: a rollback point (Azure snapshot, or a backup elsewhere), and management informed when
    # warnings apply (Server 2008 non-R2, physical, DC, cluster, Exchange). 0 = confirmed, 8 = cancelled, 2 = no console.
    $f = $Script:Facts
    if ($f.Platform -eq 'Azure') { $c = Confirm-Phrase 'Azure VM: a snapshot of every disk (OS and SQL data) must exist in the portal before this change.' 'SNAPSHOT TAKEN' }
    else { $c = Confirm-Phrase ('Platform ' + $f.Platform + ': a full backup or platform snapshot of this host must exist before this change.') 'BACKUP CONFIRMED' }
    if ($c) { Write-Log $StepId 'Cancelled' 'rollback point not confirmed'; return $c }
    Write-Log $StepId 'Confirmed' 'rollback point confirmed by the operator'
    $warn = @(); foreach ($w in @($Script:Policy.Warnings)) { if ($w) { $warn += $w } }
    if ($warn.Count) {
        $c = Confirm-Phrase ('Management warnings apply: ' + ($warn -join ' ')) 'MANAGEMENT INFORMED'
        if ($c) { Write-Log $StepId 'Cancelled' 'management not informed'; return $c }
        Write-Log $StepId 'Confirmed' 'operator confirmed management was informed'
    }
    0
}
function Read-Secret([string]$Prompt) {
    # Typed without echo; the plain text lives only in this call's return value
    if (-not (Test-Interactive)) { return $null }
    $sec = $null; try { $sec = Read-Host $Prompt -AsSecureString } catch { return $null }
    if (-not $sec -or $sec.Length -eq 0) { return '' }
    $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}
function Confirm-Phrase([string]$What, [string]$Phrase) {
    Warn (' ' + $What)
    $a = Read-Answer (' Type ' + $Phrase + ' to confirm')
    if ($null -eq $a) { return 2 }
    if ($a -ceq $Phrase) { return 0 }
    Mute ' Cancelled.'
    8
}
function Test-Gate([string]$StepId, [switch]$OsUpgrade, $Window, $IsAdmin) {
    # The checks every change goes through, in this order: policy (5), time window (3), administrator (10).
    # -Window / -IsAdmin are only passed by the tests; on a host both are read here.
    $pol = $Script:Policy
    if (-not $pol.ChangeOk) { return New-Object PSObject -Property @{ Code = 5; Why = $pol.Why } }
    if ($OsUpgrade -and -not $pol.OsUpgradeOk) {
        $w = $pol.Why; if ($pol.Scope -eq 'InScope') { $w = 'OS upgrade is guidance only on this host: ' + (@($pol.Warnings) -join ' ') }
        return New-Object PSObject -Property @{ Code = 5; Why = $w }
    }
    $w = $Window; if ($null -eq $w) { $w = Get-Window $Script:Data['Settings'] ([DateTime]::UtcNow) }
    if (-not $w.ChangesAllowed) { return New-Object PSObject -Property @{ Code = 3; Why = $w.Why } }
    $adm = $IsAdmin; if ($null -eq $adm) { $adm = Test-Admin }
    if (-not $adm) { return New-Object PSObject -Property @{ Code = 10; Why = 'Needs administrator rights: right-click PowerShell > Run as administrator.' } }
    New-Object PSObject -Property @{ Code = 0; Why = '' }
}
function Invoke-Native([string]$Exe, [string]$Arguments) {
    Mute (' > "' + $Exe + '" ' + (Protect-Text $Arguments))
    $p = Start-Process -FilePath $Exe -ArgumentList $Arguments -Wait -PassThru -NoNewWindow
    [int]$p.ExitCode
}

# ============================================================== media (local only)
function Get-MediaRoot { $Script:MediaRoot }
function Get-WindowsMedia {
    $d = Join-Path (Get-MediaRoot) 'Windows'
    if (-not (Test-Path -LiteralPath $d)) { return @() }
    @(Get-ChildItem -LiteralPath $d | Where-Object { $_.Extension -eq '.msu' -or $_.Extension -eq '.cab' } | Sort-Object Name)
}
function Get-FileVersionText($File) { try { return "$((Get-Item -LiteralPath $File).VersionInfo.ProductVersion)".Trim() } catch { return '' } }
function Get-SqlPatchMedia($Sql) {
    # The newest SP/CU installer in Media\Sql for this instance's major version
    $d = Join-Path (Get-MediaRoot) 'Sql'
    if (-not (Test-Path -LiteralPath $d)) { return $null }
    $major = Get-SqlMajor $Sql.Version
    $best = $null; $bestV = $null
    foreach ($f in @(Get-ChildItem -LiteralPath $d -Filter '*.exe')) {
        if (-not $f) { continue }
        $v = Get-FileVersionText $f.FullName
        if ($null -eq $major -or (Get-SqlMajor $v) -ne $major) { continue }
        $vv = $null; try { $vv = New-Object Version ($v -replace '[^\d\.].*$', '') } catch { continue }
        if (-not $bestV -or $vv -gt $bestV) { $best = $f.FullName; $bestV = $vv }
    }
    if ($best) { return New-Object PSObject -Property @{ Path = $best; Version = "$bestV" } }
    $null
}
function Get-SqlUpgradeMedia($Option, $Data) {
    $d = Join-Path (Get-MediaRoot) 'SqlUpgrade'
    if (-not $Option -or -not (Test-Path -LiteralPath $d)) { return @() }
    $out = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $d -Recurse -Filter 'setup.exe')) {
        if (-not $f) { continue }
        $e = Get-SqlVersionEntry (Get-SqlMajor (Get-FileVersionText $f.FullName)) $Data
        if ($e -and @($Option.To) -contains $e['Name']) { $out += New-Object PSObject -Property @{ Path = $f.FullName; Name = $e['Name'] } }
    }
    $out
}
function Get-OsMedia([string]$NextBuild) {
    # setup.exe in Media\Os, or on any drive that holds sources\install.wim (a mounted ISO). Build must match the next hop.
    $cand = @(Join-Path (Get-MediaRoot) 'Os')
    try { foreach ($d in @(Get-Wmi 'Win32_LogicalDisk')) { if ($d -and $d.DeviceID) { $cand += ($d.DeviceID + '\') } } } catch { }
    $found = @()
    foreach ($c in $cand) {
        $setup = Join-Path $c 'setup.exe'
        if (-not (Test-Path -LiteralPath $setup) -or -not (Test-Path -LiteralPath (Join-Path $c 'sources'))) { continue }
        $b = ''; try { $b = "$((Get-Item -LiteralPath (Join-Path $c 'sources\setup.exe')).VersionInfo.FileBuildPart)" } catch { }
        if (-not $b) { try { $b = "$((Get-Item -LiteralPath $setup).VersionInfo.FileBuildPart)" } catch { } }
        $found += New-Object PSObject -Property @{ Root = $c.TrimEnd('\'); Setup = $setup; Build = $b; Match = ($b -eq $NextBuild) }
    }
    $found
}
function Get-WimImages([string]$Root) {
    $wim = Join-Path $Root 'sources\install.wim'
    if (-not (Test-Path -LiteralPath $wim)) { $wim = Join-Path $Root 'sources\install.esd' }
    $out = @()
    if (Get-Command Get-WindowsImage -ErrorAction SilentlyContinue) {
        try { foreach ($i in @(Get-WindowsImage -ImagePath $wim -ErrorAction Stop)) { $out += New-Object PSObject -Property @{ Index = $i.ImageIndex; Name = "$($i.ImageName)" } }; return $out } catch { }
    }
    try {
        $idx = $null
        foreach ($l in @(& dism.exe /English /Get-WimInfo ('/WimFile:' + $wim))) {
            if ("$l" -match '^Index\s*:\s*(\d+)') { $idx = [int]$Matches[1] }
            elseif ("$l" -match '^Name\s*:\s*(.+)$' -and $idx) { $out += New-Object PSObject -Property @{ Index = $idx; Name = $Matches[1].Trim() }; $idx = $null }
        }
    } catch { }
    $out
}
function Copy-Media([string]$Sub) {
    # Staging: copy one media sub folder into the work folder (C:\Temp). Allowed in business hours.
    if ($Script:Policy -and $Script:Policy.Scope -eq 'ClientOs') { Bad (' ' + $Script:Policy.Why + ' Staging copies files onto it: refused.'); Write-Log 'Stage' 'Blocked' 'client OS without -Order'; return 5 }
    $src = Join-Path $Script:MediaRoot $Sub
    $dst = Join-Path (Join-Path $Script:WorkRoot 'Media') $Sub
    if (-not (Test-Path -LiteralPath $src)) { Bad (" Nothing to stage: $src does not exist. Put the files there first (local media only, nothing is downloaded).") ; return 5 }
    if ($src.TrimEnd('\') -ieq $dst.TrimEnd('\')) { Good ' Media is already in the work folder.'; return 0 }
    $bytes = 0; foreach ($f in @(Get-ChildItem -LiteralPath $src -Recurse | Where-Object { -not $_.PSIsContainer })) { if ($f) { $bytes += $f.Length } }
    $freeGB = $Script:Facts.CFreeGB
    if ($null -ne $freeGB -and ($bytes / 1GB) + 2 -gt $freeGB) { Bad (' Not enough free space on C: to stage {0:N1} GB (free {1} GB).' -f ($bytes / 1GB), $freeGB); return 5 }
    Initialize-WorkDir (Join-Path $Script:WorkRoot 'Media')
    Info (' Copying {0:N1} GB from {1} to {2} ...' -f ($bytes / 1GB), $src, $dst)
    Copy-Item -LiteralPath $src -Destination (Join-Path $Script:WorkRoot 'Media') -Recurse -Force
    $Script:MediaRoot = Join-Path $Script:WorkRoot 'Media'
    Write-Log 'Stage' 'Success' ("staged $Sub")
    Good ' Staged. The media folder for this session is now the work folder copy.'
    0
}

# ============================================================== screens
function Show-Header {
    Write-Host ''
    Write-UiTitle ('VmMaintenance FALLBACK ' + $FallbackVersion + '  |  ' + $env:COMPUTERNAME + '  |  last fallback (no vmm, no network)') ((Get-Date).ToString('ddd HH:mm', $Script:Inv))
    $w = Get-Window $Script:Data['Settings'] ([DateTime]::UtcNow)
    if ($w.ChangesAllowed) { Good (' ' + $w.Why) } else { Warn (' ' + $w.Why) }
    if (-not (Test-Admin)) { Warn ' Not running as administrator: reads that need it fail, changes are refused (exit 10).' }
}
function Show-Facts($f, $pol) {
    Write-Host ''
    Info ' This host'
    Write-Host (' OS        : {0} (build {1}.{2}, {3}, {4})' -f $f.OS, $f.Build, $f.UBR, $f.Edition, $f.InstallType)
    Write-Host (' Platform  : {0}  {1} {2}' -f $f.Platform, $f.Manufacturer, $f.Model)
    Write-Host (' CPU / RAM : {0} logical / {1} GB   Uptime {2} days' -f $f.Cpus, $f.RamGB, $f.UptimeDays)
    foreach ($d in @($f.Disks)) {
        if (-not $d) { continue }
        $t = (' Disk {0}   : {1} GB, {2} GB free ({3})' -f $d.Drive, $d.SizeGB, $d.FreeGB, $d.FileSystem)
        if ($d.SizeGB -gt 0 -and ($d.FreeGB / $d.SizeGB) -lt 0.1) { Warn $t } else { Write-Host $t }
    }
    $pr = @($f.PendingReboot)
    if ($pr.Count) { Warn (' Reboot    : PENDING (' + ($pr -join ', ') + ')') } else { Good ' Reboot    : none pending' }
    Write-Host (' Patches   : {0} installed, last {1}   Windows Update service {2}, WSUS {3}' -f $f.PatchCount, $f.LastPatch, $f.WuService, $f.Wsus)
    Write-Host (' Roles     : DC {0}, cluster {1}, IIS {2}, Exchange {3}, {4} features' -f $f.DomainController, $f.Cluster, $f.Iis, $f.Exchange, @($f.Features).Count)
    if (@($f.Sql).Count -eq 0) { Write-Host ' SQL       : none' }
    foreach ($i in @($f.Sql)) {
        if (-not $i) { continue }
        $v = Get-SqlVerdict $i $Script:Data
        $t = (' SQL       : {0} ({1}) {2} {3} {4} {5}, service {6}, {7} dbs, {8} without a fresh full backup -> {9}' -f $i.Name, $i.Bits, $v.Name, $i.Version, $i.Level, $i.Update, $i.Service, $i.Databases, @($i.Stale).Count, $v.Verdict)
        if ($v.Verdict -eq 'OK' -and @($i.Stale).Count -eq 0) { Good $t } else { Warn $t }
    }
    $ag = @(); foreach ($k in @($f.Agents.Keys | Sort-Object)) { $ag += ($k + ' ' + $f.Agents[$k]) }
    if ($ag.Count) { Write-Host (' Agents    : ' + ($ag -join ', ')) }
    Write-Host (' Errors    : System {0}; Application {1} (last {2} h)' -f $f.EventsSystem, $f.EventsApplication, $Script:Data['Settings']['EventLogHours'])
    if ($f.WinErrors) { Info (' Windows errors (upgrade, setup, servicing; last {0} days)' -f $Script:Data['Settings']['WinErrorDays']); Show-WinErrors $f.WinErrors }
    Write-Host ''
    $line = (' Policy    : {0} - {1}' -f $pol.Scope, $pol.Why)
    if ($pol.ChangeOk) { Good $line } else { Warn $line }
    foreach ($w in @($pol.Warnings)) { if ($w) { Warn (' WARNING   : ' + $w) } }
    if (@($Script:Problems).Count) {
        Warn (' {0} read(s) failed; the rest is complete:' -f @($Script:Problems).Count)
        foreach ($p in @($Script:Problems)) { Warn ('   ' + $p) }
    }
}
function Get-PlaceholderMap($SqlName, $SqlMedia, $OsMedia) {
    $f = $Script:Facts; $s = $Script:Data['Settings']
    $next = '-'; if ($Script:Policy.Entry -and $Script:Policy.Entry['Next']) { $next = $Script:Policy.Entry['Next'] }
    $inst = $SqlName; if (-not $inst) { $inst = '<instance>' }
    $sm = $SqlMedia; if (-not $sm) { $sm = (Join-Path $Script:MediaRoot 'Sql') + '\<installer>.exe' }
    $om = $OsMedia; if (-not $om) { $om = '<ISO drive or ' + (Join-Path $Script:MediaRoot 'Os') + '>' }
    @{ WorkDir = $Script:WorkRoot; MediaDir = $Script:MediaRoot; TargetOs = $s['TargetOs']; Os = $f.OS; NextOs = $next
       Instance = $inst; SqlMedia = $sm; OsMedia = $om; MinFreeGB = $s['MinFreeGBOsUpgrade']; FreeGB = $f.CFreeGB }
}
function Show-Advice([string]$StepId, $Map) {
    $d = Get-StepDef $StepId
    Write-Host ''
    Info (' ' + $StepId + ': ' + $d['Title'])
    foreach ($l in @($d['Advice'])) { Write-Host ('   ' + (Expand-Text $l $Map)) }
}
function Show-Manual([string]$StepId, $Map, $Extra) {
    # Guidance only: nothing is changed. The companion file's manual lines, then the exact commands for this host.
    $d = Get-StepDef $StepId
    Write-Host ''
    Info ' Guidance only (nothing is changed). Do it by hand:'
    $n = 0
    foreach ($l in @($d['Manual'])) { $n++; Write-Host ('   {0}. {1}' -f $n, (Expand-Text $l $Map)) }
    if ($Extra) {
        Info ' For this host:'
        foreach ($l in @($Extra)) { if ($l) { Write-Host ('   ' + $l) } }
    }
    Write-Log $StepId 'Guidance' 'manual instructions shown'
    0
}
function Read-Choice([string]$Options) {
    $a = Read-Answer (' Choose ' + $Options)
    if ($null -eq $a) { return 'B' }
    "$a".Trim().ToUpper()
}

# ============================================================== steps
function Invoke-StepSnapshot([string]$Kind) {
    if (-not $Kind) { $Kind = 'snapshot' }
    Info ' Reading this host (read-only)...'
    $Script:Problems = @()
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $Script:Facts = Get-Facts $Script:Data
    $Script:Policy = Get-Policy $Script:Facts $Script:Data $Order
    $lines = ConvertTo-ResultLines $Script:Facts $Script:Policy $Script:Data $Kind
    $sw.Stop()
    $lines += ('Seconds=' + [int]$sw.Elapsed.TotalSeconds)
    Show-Facts $Script:Facts $Script:Policy
    $file = $null
    try { $file = Save-ResultFile $lines $Script:WorkRoot $Kind } catch { Bad (' Could not save the result file: ' + (Protect-Text $_.Exception.Message)) }
    Write-Host ''
    if (-not $file) { Write-Log 'Snapshot' 'Failed' 'result file not saved'; return 1 }
    Good (' SAVED: ' + $file + ('   ({0} s)' -f [int]$sw.Elapsed.TotalSeconds))
    Warn ' The file is NOT encrypted (no laptop key here). Keep it on this host or carry it only to the vmm laptop.'
    $Script:LastResult = $file
    if ($SetupLogs -or $Script:Data['Settings']['CopySetupLogs'] -eq $true) {
        try { $d = Copy-SetupLogs $Script:WorkRoot; if ($d) { Good (' Setup logs copied to ' + $d) } else { Mute ' No setup logs to copy.' } }
        catch { Warn (' Setup logs not copied: ' + (Protect-Text $_.Exception.Message)) }
    }
    Write-Log 'Snapshot' 'Success' ("$Kind saved, $(@($Script:Problems).Count) read(s) failed")
    if (@($Script:Problems).Count) { return 7 }
    0
}
function Invoke-StepPrecheck([string]$Act) {
    $f = $Script:Facts; $s = $Script:Data['Settings']; $map = Get-PlaceholderMap '' '' ''
    Show-Advice 'Precheck' $map
    if ($Act -eq 'Guide') { return (Show-Manual 'Precheck' $map $null) }
    $bad = 0
    Write-Host ''
    $pr = @($f.PendingReboot)
    if ($pr.Count) { Bad (' [STOP] Reboot pending (' + ($pr -join ', ') + '): reboot in the maintenance window before any change.'); $bad++ } else { Good ' [ OK ] No reboot pending.' }
    if ($null -eq $f.CFreeGB) { Warn ' [WARN] C: free space unknown.' }
    elseif ($f.CFreeGB -lt $s['MinFreeGBPatch']) { Bad (' [STOP] C: has {0} GB free, patches need {1} GB (step Disk).' -f $f.CFreeGB, $s['MinFreeGBPatch']); $bad++ }
    elseif ($f.CFreeGB -lt $s['MinFreeGBOsUpgrade']) { Warn (' [WARN] C: has {0} GB free: enough to patch, not for an OS upgrade ({1} GB).' -f $f.CFreeGB, $s['MinFreeGBOsUpgrade']) }
    else { Good (' [ OK ] C: has {0} GB free.' -f $f.CFreeGB) }
    if ("$($f.WuService)" -like 'Disabled*' -or "$($f.WuService)" -like '*(Disabled)*') { Warn ' [WARN] Windows Update service is disabled: offline .msu files still install with wusa.' } else { Good (' [ OK ] Windows Update service: ' + $f.WuService) }
    foreach ($i in @($f.Sql)) {
        if (-not $i) { continue }
        if (-not $i.Live) { Warn (' [WARN] SQL ' + $i.Name + ': backup age unknown (' + $i.Service + ', ' + $i.LiveError + '). Run as a SQL sysadmin to check.') }
        elseif (@($i.Stale).Count) { Bad (' [STOP] SQL ' + $i.Name + ': ' + @($i.Stale).Count + ' database(s) without a full backup in ' + $s['SqlBackupMaxAgeHours'] + ' h: ' + ((@($i.Stale) | Select-Object -First 5) -join ', ')); $bad++ }
        else { Good (' [ OK ] SQL ' + $i.Name + ': every database has a recent full backup.') }
        $v = Get-SqlVerdict $i $Script:Data
        if ($v.Verdict -ne 'OK') { Warn (' [WARN] SQL ' + $i.Name + ': ' + $v.Why) }
    }
    foreach ($w in @($Script:Policy.Warnings)) { if ($w) { Warn (' [WARN] ' + $w) } }
    if ($f.Platform -eq 'Azure') { Warn ' [TODO] Azure: take a snapshot of the OS disk (and SQL data disks) in the portal before any change.' }
    $code = 0; if ($bad) { $code = 5 }
    Write-Log 'Precheck' ($(if ($bad) { 'Blocked' } else { 'Success' })) ("$bad blocking finding(s)")
    if ($bad) { Warn (' {0} blocking finding(s): fix them before the change steps.' -f $bad) } else { Good ' Pre-checks passed.' }
    $code
}
function Invoke-StepWindowsPatch([string]$Act) {
    $map = Get-PlaceholderMap '' '' ''
    Show-Advice 'WindowsPatch' $map
    $files = @(Get-WindowsMedia)
    $extra = @()
    foreach ($x in $files) {
        if (-not $x) { continue }
        if ($x.Extension -eq '.msu') { $extra += ('wusa.exe "' + $x.FullName + '" /quiet /norestart') }
        else { $extra += ('dism.exe /online /add-package /packagepath:"' + $x.FullName + '" /quiet /norestart') }
    }
    if (-not $extra.Count) { $extra += ('No .msu/.cab files in ' + (Join-Path $Script:MediaRoot 'Windows') + ' yet.') }
    if ($Act -eq 'Guide') { return (Show-Manual 'WindowsPatch' $map $extra) }
    if ($Act -eq 'Stage') { return (Copy-Media 'Windows') }
    if ($Act -eq 'Menu') {
        Write-Host (' Offline packages found: {0}' -f $files.Count)
        $c = Read-Choice '[R] run offline packages, [G] guidance only, [T] stage media, [B] back'
        switch ($c) { 'R' { $Act = 'Run' } 'G' { return (Show-Manual 'WindowsPatch' $map $extra) } 'T' { return (Copy-Media 'Windows') } default { return 0 } }
    }
    $g = Test-Gate 'WindowsPatch'
    if ($g.Code) { Bad (' ' + $g.Why); Write-Log 'WindowsPatch' 'Blocked' $g.Why; return $g.Code }
    if (@($Script:Facts.PendingReboot).Count) { Bad ' A reboot is pending: reboot first, then patch.'; Write-Log 'WindowsPatch' 'Blocked' 'pending reboot'; return 5 }
    if (-not $files.Count) { Bad (' No .msu/.cab files in ' + (Join-Path $Script:MediaRoot 'Windows') + '. Copy them there (local media only, nothing is downloaded).'); return 5 }
    $c = Confirm-Rollback 'WindowsPatch'; if ($c) { return $c }
    $c = Confirm-Yes ('Install {0} package(s) from {1} with wusa/DISM, no reboot.' -f $files.Count, (Join-Path $Script:MediaRoot 'Windows'))
    if ($c) { Write-Log 'WindowsPatch' 'Cancelled' ''; return $c }
    $c = Test-WindowStill 'WindowsPatch'; if ($c) { return $c }
    $reboot = $false; $failed = 0
    foreach ($x in $files) {
        if (-not $x) { continue }
        if ($x.Extension -eq '.msu') { $e = Invoke-Native (Join-Path $env:SystemRoot 'System32\wusa.exe') ('"' + $x.FullName + '" /quiet /norestart'); $v = Get-NativeVerdict ('wusa ' + $x.Name) $e }
        else { $e = Invoke-Native (Join-Path $env:SystemRoot 'System32\dism.exe') ('/online /add-package /packagepath:"' + $x.FullName + '" /quiet /norestart'); $v = Get-NativeVerdict ('dism ' + $x.Name) $e }
        switch ($v.Result) { 'Ok' { Good (' ' + $v.Message) } 'Reboot' { Good (' ' + $v.Message); $reboot = $true } 'Skip' { Mute (' ' + $v.Message) } default { Bad (' ' + $v.Message); $failed++ } }
        Write-Log 'WindowsPatch' $v.Result $v.Message
    }
    if ($failed) { Bad (' {0} package(s) failed: read C:\Windows\Logs\CBS\CBS.log and the Setup event log.' -f $failed); return 1 }
    if ($reboot) { Warn ' Reboot needed: reboot in the maintenance window, then run the snapshot again.'; return 9 }
    Good ' Windows packages done.'
    0
}
function Select-SqlInstance {
    $all = @(); foreach ($i in @($Script:Facts.Sql)) { if ($i) { $all += $i } }
    if (-not $all.Count) { return $null }
    if ($Instance) { foreach ($i in $all) { if ($i.Name -ieq $Instance) { return $i } }; Bad (" SQL instance '$Instance' not found on this host."); return $null }
    if ($all.Count -eq 1) { return $all[0] }
    for ($n = 0; $n -lt $all.Count; $n++) { Write-Host ('   {0}. {1} ({2}) {3} {4}' -f ($n + 1), $all[$n].Name, $all[$n].Bits, $all[$n].Version, $all[$n].Level) }
    $a = Read-Answer ' Instance number'
    $k = 0; if ([int]::TryParse("$a", [ref]$k) -and $k -ge 1 -and $k -le $all.Count) { return $all[$k - 1] }
    $null
}
function Test-SqlSafe($Sql) {
    # Safety checks before SQL setup touches an instance: 0 ok, 5 refused (reason shown)
    if ($Sql.Clustered -eq 'Yes' -or $Sql.Hadr -eq 'Yes' -or $Script:Facts.Cluster -eq 'Yes') { Bad ' Clustered or Always On instance: guidance only (rolling patch, secondaries first).'; return 5 }
    if (-not $Sql.Live) { Bad (' Cannot check the backups of ' + $Sql.Name + ' (' + $Sql.LiveError + '). Run this script as a SQL sysadmin (Windows login).'); return 5 }
    if (@($Sql.Stale).Count) { Bad (' ' + @($Sql.Stale).Count + ' database(s) without a fresh full backup: ' + ((@($Sql.Stale) | Select-Object -First 5) -join ', ') + '. Back them up first.'); return 5 }
    if (@($Script:Facts.PendingReboot).Count) { Bad ' A reboot is pending: reboot first (SQL setup fails its rule check otherwise).'; return 5 }
    if ($null -ne $Script:Facts.CFreeGB -and $Script:Facts.CFreeGB -lt $Script:Data['Settings']['MinFreeGBSql']) { Bad (' C: has {0} GB free, SQL setup needs {1} GB.' -f $Script:Facts.CFreeGB, $Script:Data['Settings']['MinFreeGBSql']); return 5 }
    0
}
function Invoke-StepSqlPatch([string]$Act) {
    $sql = Select-SqlInstance
    if (-not $sql) { Show-Advice 'SqlPatch' (Get-PlaceholderMap '' '' ''); Good ' No SQL instance selected or found: nothing to patch.'; return 0 }
    $media = Get-SqlPatchMedia $sql
    $mp = ''; if ($media) { $mp = $media.Path }
    $map = Get-PlaceholderMap $sql.Name $mp ''
    Show-Advice 'SqlPatch' $map
    $major = Get-SqlMajor $sql.Version
    $acc = ' /IAcceptSQLServerLicenseTerms'; if ($major -lt 10.5) { $acc = '' }
    $cmdArgs = '/quiet' + $acc + ' /Action=Patch /InstanceName=' + $sql.Name
    $extra = @(('Instance {0} ({1}): {2} {3} {4}' -f $sql.Name, $sql.Bits, $sql.Version, $sql.Level, $sql.Update))
    if ($media) { $extra += ('Installer found: ' + $media.Path + ' (version ' + $media.Version + ')'); $extra += ('"' + $media.Path + '" ' + $cmdArgs) }
    else { $extra += ('No installer for this version in ' + (Join-Path $Script:MediaRoot 'Sql') + ': copy the latest SP/CU .exe there.') }
    if ($Act -eq 'Guide') { return (Show-Manual 'SqlPatch' $map $extra) }
    if ($Act -eq 'Stage') { return (Copy-Media 'Sql') }
    if ($Act -eq 'Menu') {
        $c = Read-Choice '[R] run the patch, [G] guidance only, [T] stage media, [B] back'
        switch ($c) { 'R' { } 'G' { return (Show-Manual 'SqlPatch' $map $extra) } 'T' { return (Copy-Media 'Sql') } default { return 0 } }
    }
    $g = Test-Gate 'SqlPatch'
    if ($g.Code) { Bad (' ' + $g.Why); Write-Log 'SqlPatch' 'Blocked' $g.Why; return $g.Code }
    $s = Test-SqlSafe $sql
    if ($s) { Write-Log 'SqlPatch' 'Blocked' ('safety check ' + $sql.Name); return $s }
    if (-not $media) { Bad (' No installer for ' + $sql.Name + ' in ' + (Join-Path $Script:MediaRoot 'Sql') + '.'); return 5 }
    $cur = $null; $new = $null
    try { $cur = New-Object Version ($sql.Version -replace '[^\d\.].*$', ''); $new = New-Object Version $media.Version } catch { }
    if ($cur -and $new -and $new -le $cur) { Good (' ' + $sql.Name + ' is already at ' + $sql.Version + ' (installer ' + $media.Version + '): nothing to do.'); Write-Log 'SqlPatch' 'NotNeeded' $sql.Name; return 0 }
    $c = Confirm-Rollback 'SqlPatch'; if ($c) { return $c }
    $c = Confirm-Yes ('Patch SQL instance ' + $sql.Name + ' to ' + $media.Version + '. The instance restarts.')
    if ($c) { Write-Log 'SqlPatch' 'Cancelled' $sql.Name; return $c }
    $c = Test-WindowStill 'SqlPatch'; if ($c) { return $c }
    $v = Get-NativeVerdict 'SQL setup' (Invoke-Native $media.Path $cmdArgs)
    Write-Log 'SqlPatch' $v.Result ($sql.Name + ': ' + $v.Message)
    switch ($v.Result) {
        'Ok'     { Good (' ' + $v.Message + '. Check the application, then run the snapshot again.'); return 0 }
        'Reboot' { Warn (' ' + $v.Message + '. Reboot in the maintenance window.'); return 9 }
        default  { Bad (' ' + $v.Message + '. Read Setup Bootstrap\Log\Summary.txt under the SQL Server program folder.'); return 1 }
    }
}
function Invoke-StepSqlUpgrade([string]$Act) {
    $sql = Select-SqlInstance
    if (-not $sql) { Show-Advice 'SqlUpgrade' (Get-PlaceholderMap '' '' ''); Good ' No SQL instance selected or found: nothing to upgrade.'; return 0 }
    $verdict = Get-SqlVerdict $sql $Script:Data
    $opt = Get-SqlUpgradeOption $sql $Script:Data
    $media = @(Get-SqlUpgradeMedia $opt $Script:Data)
    $mp = ''; if ($media.Count) { $mp = $media[0].Path }
    $map = Get-PlaceholderMap $sql.Name $mp ''
    Show-Advice 'SqlUpgrade' $map
    $extra = @(('Instance {0}: {1} -> {2}' -f $sql.Name, $verdict.Verdict, $verdict.Why))
    if ($opt) {
        $extra += ('In-place targets: ' + (@($opt.To) -join ', ') + ' (needs ' + $opt.MinLevel + ' or later; now ' + $sql.Level + ')')
        if (-not $opt.LevelOk) { $extra += ('Patch to ' + $opt.MinLevel + ' first (step SqlPatch).') }
        if ($opt.Note) { $extra += $opt.Note }
    } else { $extra += 'No in-place upgrade listed for this version in the companion file: migrate to a new instance.' }
    $cmdArgs = '/q /ACTION=Upgrade /INSTANCENAME=' + $sql.Name + ' /IACCEPTSQLSERVERLICENSETERMS /UpdateEnabled=False'
    foreach ($m in $media) { if ($m) { $extra += ('Media: ' + $m.Name + ' - "' + $m.Path + '" ' + $cmdArgs) } }
    if ($Act -eq 'Guide') { return (Show-Manual 'SqlUpgrade' $map $extra) }
    if ($Act -eq 'Stage') { return (Copy-Media 'SqlUpgrade') }
    if ($Act -eq 'Menu') {
        $c = Read-Choice '[R] run the upgrade, [G] guidance only, [T] stage media, [B] back'
        switch ($c) { 'R' { } 'G' { return (Show-Manual 'SqlUpgrade' $map $extra) } 'T' { return (Copy-Media 'SqlUpgrade') } default { return 0 } }
    }
    $g = Test-Gate 'SqlUpgrade'
    if ($g.Code) { Bad (' ' + $g.Why); Write-Log 'SqlUpgrade' 'Blocked' $g.Why; return $g.Code }
    if (-not $opt) { Bad ' No in-place upgrade path for this version: guidance only.'; return 5 }
    if (-not $opt.LevelOk) { Bad (' ' + $sql.Name + ' is at ' + $sql.Level + '; the upgrade needs ' + $opt.MinLevel + '. Run SqlPatch first.'); return 5 }
    $s = Test-SqlSafe $sql
    if ($s) { Write-Log 'SqlUpgrade' 'Blocked' ('safety check ' + $sql.Name); return $s }
    if (-not $media.Count) { Bad (' No setup.exe for ' + (@($opt.To) -join '/') + ' in ' + (Join-Path $Script:MediaRoot 'SqlUpgrade') + '.'); return 5 }
    $m = $media[0]
    if ($media.Count -gt 1) {
        for ($n = 0; $n -lt $media.Count; $n++) { Write-Host ('   {0}. {1}  {2}' -f ($n + 1), $media[$n].Name, $media[$n].Path) }
        $a = Read-Answer ' Media number'; $k = 0
        if (-not ([int]::TryParse("$a", [ref]$k) -and $k -ge 1 -and $k -le $media.Count)) { Mute ' Cancelled.'; return 8 }
        $m = $media[$k - 1]
    }
    $c = Confirm-Rollback 'SqlUpgrade'; if ($c) { return $c }
    $c = Confirm-Yes ('Upgrade SQL instance ' + $sql.Name + ' (' + $verdict.Name + ') to ' + $m.Name + ' in place. Databases stay; the instance is offline during setup.')
    if ($c) { Write-Log 'SqlUpgrade' 'Cancelled' $sql.Name; return $c }
    # Product key: typed without echo, used once, never logged or stored. Empty = the key carried by the media.
    $pidKey = Read-Secret ' Product key for the licensed edition, not shown while typing (empty = use the key on the media)'
    $c = Test-WindowStill 'SqlUpgrade'; if ($c) { $pidKey = $null; return $c }
    $run = $cmdArgs; if ($pidKey) { $run += (' /PID=' + "$pidKey".Trim()) }
    $v = Get-NativeVerdict 'SQL setup' (Invoke-Native $m.Path $run)
    $pidKey = $null; $run = $null
    Write-Log 'SqlUpgrade' $v.Result ($sql.Name + ' to ' + $m.Name + ': ' + $v.Message)
    switch ($v.Result) {
        'Ok'     { Good (' ' + $v.Message + '. Test the application; set database compatibility levels only with the owner''s agreement.'); return 0 }
        'Reboot' { Warn (' ' + $v.Message + '. Reboot in the maintenance window.'); return 9 }
        default  { Bad (' ' + $v.Message + '. Read Setup Bootstrap\Log\Summary.txt.'); return 1 }
    }
}
function Invoke-StepOsUpgrade([string]$Act) {
    $pol = $Script:Policy; $f = $Script:Facts; $s = $Script:Data['Settings']
    $next = ''; $nb = ''; if ($pol.Entry) { $next = "$($pol.Entry['Next'])"; $nb = "$($pol.Entry['NextBuild'])" }
    $media = @(); if ($nb) { $media = @(Get-OsMedia $nb) }
    $good = $null; foreach ($m in $media) { if ($m -and $m.Match -and -not $good) { $good = $m } }
    $om = ''; if ($good) { $om = $good.Root }
    $map = Get-PlaceholderMap '' '' $om
    Show-Advice 'OsUpgrade' $map
    $extra = @(('Policy: {0} - {1}' -f $pol.Scope, $pol.Why))
    if ($pol.Entry -and $pol.Entry['Note']) { $extra += ('Path: ' + $pol.Entry['Note']) }
    foreach ($w in @($pol.Warnings)) { if ($w) { $extra += ('Warning: ' + $w) } }
    foreach ($i in @($f.Sql)) {
        if (-not $i) { continue }
        $v = Get-SqlVerdict $i $Script:Data $next
        if (($next -eq $s['TargetOs'] -or $next -eq $s['MilestoneOs']) -and $v.Verdict -ne 'OK') { $extra += ('SQL ' + $i.Name + ': ' + $v.Why + ' Fix it before the OS upgrade.') }
        elseif ($next -and $next -ne $s['TargetOs'] -and $next -ne $s['MilestoneOs']) { $extra += ('SQL ' + $i.Name + ': check it is supported on ' + $next + ' (intermediate hop).') }
    }
    foreach ($m in $media) { if ($m) { $extra += ('Media: ' + $m.Root + ' build ' + $m.Build + $(if ($m.Match) { ' (matches ' + $next + ')' } else { ' (NOT ' + $next + ', build ' + $nb + ' needed)' })) } }
    if (-not $media.Count -and $nb) { $extra += ('No setup media found: mount the ' + $next + ' ISO or extract it to ' + (Join-Path $Script:MediaRoot 'Os') + '.') }
    $auto = $nb -and ([int]$nb -ge 10240)
    if ($nb -and -not $auto) { $extra += ('Setup for ' + $next + ' has no unattended upgrade switch: run setup.exe from the ISO by hand and choose Upgrade.') }
    if ($Act -eq 'Guide') { return (Show-Manual 'OsUpgrade' $map $extra) }
    if ($Act -eq 'Stage') { return (Copy-Media 'Os') }
    if ($Act -eq 'Menu') {
        $c = Read-Choice '[C] compatibility scan, [R] run the upgrade, [G] guidance only, [T] stage media, [B] back'
        switch ($c) { 'C' { $Act = 'Scan' } 'R' { } 'G' { return (Show-Manual 'OsUpgrade' $map $extra) } 'T' { return (Copy-Media 'Os') } default { return 0 } }
    }
    $g = Test-Gate 'OsUpgrade' -OsUpgrade
    if ($g.Code) { Bad (' ' + $g.Why); Write-Log 'OsUpgrade' 'Blocked' $g.Why; return $g.Code }
    if (-not $auto) { Bad (' No unattended upgrade for ' + $next + ': guidance only (G).'); return 5 }
    if (@($f.PendingReboot).Count) { Bad ' A reboot is pending: reboot first.'; return 5 }
    if ($null -eq $f.CFreeGB -or $f.CFreeGB -lt $s['MinFreeGBOsUpgrade']) { Bad (' C: has {0} GB free, the upgrade needs {1} GB (step Disk).' -f $f.CFreeGB, $s['MinFreeGBOsUpgrade']); return 5 }
    if ($next -eq $s['TargetOs'] -or $next -eq $s['MilestoneOs']) {
        foreach ($i in @($f.Sql)) { if ($i -and (Get-SqlVerdict $i $Script:Data $next).Verdict -ne 'OK') { Bad (' SQL ' + $i.Name + ' is not ready for ' + $next + ': run SqlPatch/SqlUpgrade first.'); return 5 } }
    }
    if (-not $good) { Bad (' No ' + $next + ' setup media (build ' + $nb + ') found. Mount the ISO or extract it to ' + (Join-Path $Script:MediaRoot 'Os') + '.'); return 5 }
    $c = Confirm-Rollback 'OsUpgrade'; if ($c) { return $c }
    $base = '/auto upgrade /quiet /dynamicupdate disable /noreboot'
    if ($Act -eq 'Scan') {
        $c = Confirm-Yes ('Run the ' + $next + ' compatibility scan (no upgrade; setup writes its working folder on C:).')
        if ($c) { return $c }
        $c = Test-WindowStill 'OsUpgrade'; if ($c) { return $c }
        $v = Get-NativeVerdict 'Windows setup' (Invoke-Native $good.Setup ($base + ' /compat scanonly'))
        Write-Log 'OsUpgrade' ('Scan' + $v.Result) $v.Message
        if ($v.Result -eq 'Ok') { Good (' ' + $v.Message); return 0 }
        Bad (' ' + $v.Message)
        Show-WinErrorBlock (Get-WinUpgradeError 2 (Get-SetupLogLines $s)) 'OsUpgrade'; return 1
    }
    $images = @(Get-WimImages $good.Root)
    $isCore = "$($f.InstallType)" -like '*Core*'
    $idx = Select-ImageIndex $images $f.Edition $isCore
    foreach ($im in $images) { if ($im) { Write-Host ('   index {0}: {1}' -f $im.Index, $im.Name) } }
    if (-not $idx) {
        $a = Read-Answer (' Image index matching ' + $f.Edition + ' ' + $f.InstallType + ' (empty cancels)')
        if (-not ([int]::TryParse("$a", [ref]$idx)) -or $idx -lt 1) { Mute ' Cancelled.'; return 8 }
    } else { Good (' Image index {0} matches {1} {2}.' -f $idx, $f.Edition, $f.InstallType) }
    $c = Confirm-Yes ('Upgrade this host from ' + $f.OS + ' to ' + $next + ' (index ' + $idx + ', keep files and apps). Setup stops before its reboot; YOU reboot to continue.')
    if ($c) { Write-Log 'OsUpgrade' 'Cancelled' ''; return $c }
    $c = Test-WindowStill 'OsUpgrade'; if ($c) { return $c }
    $v = Get-NativeVerdict 'Windows setup' (Invoke-Native $good.Setup ($base + ' /imageindex ' + $idx))
    Write-Log 'OsUpgrade' $v.Result $v.Message
    if ($v.Result -eq 'Ok' -or $v.Result -eq 'Reboot') {
        Warn (' ' + $v.Message + '. Reboot now in the maintenance window to continue the upgrade; it restarts several times.')
        Warn ' Afterwards run this script again: snapshot, then the next hop if any.'
        return 9
    }
    Bad (' ' + $v.Message)
    Show-WinErrorBlock (Get-WinUpgradeError 2 (Get-SetupLogLines $s)) 'OsUpgrade'
    1
}
function Invoke-StepDisk([string]$Act) {
    $f = $Script:Facts; $s = $Script:Data['Settings']
    $map = Get-PlaceholderMap '' '' ''
    Show-Advice 'Disk' $map
    $extra = @()
    $unalloc = $null; $maxSize = $null
    try {
        if (Get-Command Get-PartitionSupportedSize -ErrorAction SilentlyContinue) {
            $part = Get-Partition -DriveLetter C -ErrorAction Stop
            $sup = Get-PartitionSupportedSize -DriveLetter C -ErrorAction Stop
            $maxSize = $sup.SizeMax
            $unalloc = [math]::Round(($sup.SizeMax - $part.Size) / 1GB, 1)
        }
    } catch { }
    if ($null -ne $unalloc) { $extra += ('Space C: can grow into now: ' + $unalloc + ' GB.') }
    if ($null -ne $f.CTotalGB) {
        $tier = Get-NextDiskTier $f.CTotalGB $s['DiskTiersGB']
        if ($f.Platform -eq 'Azure' -and $tier) { $extra += ('Azure: next OS disk size ' + $tier + ' GB (now ' + $f.CTotalGB + ' GB). Snapshot, deallocate, resize, start.') }
        elseif ($f.Platform -ne 'Azure') { $extra += ('Platform ' + $f.Platform + ': grow the disk in the hypervisor/storage first.') }
    }
    if ($Act -eq 'Guide') { return (Show-Manual 'Disk' $map $extra) }
    if ($Act -eq 'Stage') { Mute ' Nothing to stage for this step.'; return 0 }
    if ($Act -eq 'Menu') {
        foreach ($l in $extra) { Write-Host ('   ' + $l) }
        $c = Read-Choice '[R] extend C: into free space, [G] guidance only, [B] back'
        switch ($c) { 'R' { } 'G' { return (Show-Manual 'Disk' $map $extra) } default { return 0 } }
    }
    $g = Test-Gate 'Disk'
    if ($g.Code) { Bad (' ' + $g.Why); Write-Log 'Disk' 'Blocked' $g.Why; return $g.Code }
    if ($null -ne $unalloc -and $unalloc -lt 1) { Bad ' There is no free space after C: to extend into. Grow the disk in Azure (or the hypervisor) first.'; Write-Log 'Disk' 'Blocked' 'no free space after C:'; return 5 }
    $msg = 'Extend C: into the free space after it'; if ($null -ne $unalloc) { $msg += (' (+' + $unalloc + ' GB)') }
    $c = Confirm-Rollback 'Disk'; if ($c) { return $c }
    $c = Confirm-Yes ($msg + '. Online operation, no reboot.')
    if ($c) { Write-Log 'Disk' 'Cancelled' ''; return $c }
    $c = Test-WindowStill 'Disk'; if ($c) { return $c }
    try {
        if ($null -ne $maxSize) { Resize-Partition -DriveLetter C -Size $maxSize -ErrorAction Stop }
        else {
            $ds = Join-Path $Script:WorkRoot 'extend-c.txt'
            Initialize-WorkDir $Script:WorkRoot
            Set-Content -LiteralPath $ds -Value @('select volume C', 'extend') -Encoding ASCII
            $e = Invoke-Native (Join-Path $env:SystemRoot 'System32\diskpart.exe') ('/s "' + $ds + '"')
            Remove-Item -LiteralPath $ds -Force -ErrorAction SilentlyContinue
            if ($e -ne 0) { throw ('diskpart exit code ' + $e + ' (no free space after C:, or C: is not the last partition before it)') }
        }
    } catch { Bad (' Extend failed: ' + (Protect-Text $_.Exception.Message)); Write-Log 'Disk' 'Failed' $_.Exception.Message; return 1 }
    Write-Log 'Disk' 'Success' 'C: extended'
    Good ' C: extended. Run the snapshot again to see the new size.'
    0
}
function Get-StoppedAutoServices {
    $skip = @('gupdate', 'gupdatem', 'sppsvc', 'RemoteRegistry', 'MapsBroker', 'edgeupdate', 'edgeupdatem', 'tiledatamodelsvc', 'wuauserv', 'BITS', 'TrustedInstaller', 'ShellHWDetection', 'CDPSvc', 'WbioSrvc', 'clr_optimization_v4.0.30319_32', 'clr_optimization_v4.0.30319_64')
    $out = @()
    try { foreach ($x in @(Get-Wmi 'Win32_Service' "StartMode='Auto' AND State<>'Running'")) { if ($x -and $skip -notcontains $x.Name) { $out += "$($x.Name)" } } } catch { Add-Problem 'Stopped automatic services' $_ }
    $out
}
function Invoke-StepPostcheck([string]$Act) {
    $map = Get-PlaceholderMap '' '' ''
    Show-Advice 'Postcheck' $map
    if ($Act -eq 'Guide') { return (Show-Manual 'Postcheck' $map $null) }
    $before = $Script:FirstFacts
    $r = Invoke-StepSnapshot 'postcheck'
    if ($r -eq 1) { return 1 }
    $after = $Script:Facts
    Write-Host ''
    Info ' Changes since the first snapshot of this session:'
    $n = 0
    if ($before) {
        foreach ($k in 'OS', 'Build', 'UBR', 'CTotalGB', 'CFreeGB', 'PatchCount', 'LastPatch') {
            if ("$($before.$k)" -ne "$($after.$k)") { Write-Host ('   {0}: {1} -> {2}' -f $k, $before.$k, $after.$k); $n++ }
        }
        foreach ($i in @($after.Sql)) {
            if (-not $i) { continue }
            foreach ($b in @($before.Sql)) { if ($b -and $b.Name -eq $i.Name -and ($b.Version -ne $i.Version -or $b.Level -ne $i.Level)) { Write-Host ('   SQL {0}: {1} {2} -> {3} {4}' -f $i.Name, $b.Version, $b.Level, $i.Version, $i.Level); $n++ } }
        }
    }
    if (-not $n) { Mute '   none' }
    $stopped = @(Get-StoppedAutoServices)
    if ($stopped.Count) { Warn (' Automatic services not running: ' + ($stopped -join ', ')) } else { Good ' Every automatic service is running.' }
    if (@($after.PendingReboot).Count) { Warn ' A reboot is still pending.' }
    Write-Log 'Postcheck' 'Success' ("$n change(s), $($stopped.Count) stopped automatic service(s)")
    if (@($after.PendingReboot).Count) { return 9 }
    $r
}
function Invoke-StepFinish([string]$Act) {
    $map = Get-PlaceholderMap '' '' ''
    Show-Advice 'Finish' $map
    if ($Act -eq 'Guide') { return (Show-Manual 'Finish' $map $null) }
    $staged = Join-Path $Script:WorkRoot 'Media'
    if ($Act -eq 'Menu') {
        $c = Read-Choice '[R] delete staged media, [A] delete the whole work folder (results and log too, once copied), [G] guidance only, [B] back'
        switch ($c) { 'R' { } 'A' { $Act = 'All' } 'G' { return (Show-Manual 'Finish' $map $null) } default { return 0 } }
    }
    if ($Act -eq 'All') {
        if ($Script:SelfPath -and $Script:SelfPath.StartsWith($Script:WorkRoot, [StringComparison]::OrdinalIgnoreCase)) { Bad ' This script is inside the work folder: copy it elsewhere first.'; return 5 }
        $c = Confirm-Yes ('Delete ' + $Script:WorkRoot + ' completely (results, log, staged media). Copy the results first.')
        if ($c) { return $c }
        Exit-Lock
        try { Remove-Item -LiteralPath $Script:WorkRoot -Recurse -Force -ErrorAction Stop } catch { Bad (' Could not delete everything: ' + (Protect-Text $_.Exception.Message)); return 1 }
        Good ' Work folder deleted.'
        return 0
    }
    if (-not (Test-Path -LiteralPath $staged)) { Good ' No staged media to delete.'; Write-Log 'Finish' 'NotNeeded' 'no staged media'; return 0 }
    $c = Confirm-Yes ('Delete staged media in ' + $staged + '. Result files and the log stay (NOT encrypted: use [A] once they are copied).')
    if ($c) { return $c }
    try { Remove-Item -LiteralPath $staged -Recurse -Force -ErrorAction Stop } catch { Bad (' Could not delete the staged media: ' + (Protect-Text $_.Exception.Message)); return 1 }
    Write-Log 'Finish' 'Success' 'staged media deleted'
    Good (' Staged media deleted. Results and log remain in ' + $Script:WorkRoot + '.')
    0
}
function Invoke-Step([string]$Id, [string]$Act) {
    switch ($Id) {
        'Snapshot'     { if ($Act -eq 'Guide') { Show-Advice 'Snapshot' (Get-PlaceholderMap '' '' ''); return (Show-Manual 'Snapshot' (Get-PlaceholderMap '' '' '') $null) }; return (Invoke-StepSnapshot 'snapshot') }
        'Precheck'     { return (Invoke-StepPrecheck $Act) }
        'WindowsPatch' { return (Invoke-StepWindowsPatch $Act) }
        'SqlPatch'     { return (Invoke-StepSqlPatch $Act) }
        'SqlUpgrade'   { return (Invoke-StepSqlUpgrade $Act) }
        'OsUpgrade'    { return (Invoke-StepOsUpgrade $Act) }
        'Disk'         { return (Invoke-StepDisk $Act) }
        'Postcheck'    { return (Invoke-StepPostcheck $Act) }
        'Finish'       { return (Invoke-StepFinish $Act) }
    }
    2
}
function Get-StepHint([string]$Id) {
    # A short "is this needed here" hint for the menu, from the snapshot
    $f = $Script:Facts; $pol = $Script:Policy
    switch ($Id) {
        'SqlPatch'   { if (@($f.Sql).Count -eq 0) { return 'no SQL here' }; $n = 0; foreach ($i in @($f.Sql)) { if ($i -and (Get-SqlVerdict $i $Script:Data).Verdict -eq 'PatchFirst') { $n++ } }; if ($n) { return "$n instance(s) below the level needed" }; return 'patch to the latest CU' }
        'SqlUpgrade' { if (@($f.Sql).Count -eq 0) { return 'no SQL here' }; $n = 0; foreach ($i in @($f.Sql)) { if ($i -and (Get-SqlVerdict $i $Script:Data).Verdict -eq 'UpgradeFirst') { $n++ } }; if ($n) { return "NEEDED: $n instance(s) not supported on the target" }; return 'not needed for the target OS' }
        'OsUpgrade'  { if ($pol.Scope -eq 'InScope') { return ('next hop ' + $pol.Entry['Next']) }; return $pol.Scope }
        'Disk'       { if ($null -ne $f.CFreeGB) { return ('C: ' + $f.CFreeGB + ' GB free') } }
        'Precheck'   { if (@($f.PendingReboot).Count) { return 'reboot pending' } }
    }
    ''
}
function Invoke-GuideMenu {
    $outcomes = @()
    $r = Invoke-StepSnapshot 'snapshot'
    $Script:FirstFacts = $Script:Facts
    $outcomes += $r
    $Script:StepState = @{}; $Script:StepState['Snapshot'] = $r
    $ids = @(); foreach ($e in @($Script:Data['Steps'])) { $ids += $e['Id'] }
    while ($true) {
        Write-UiSection 'Steps (each one shows its advice first; R runs it, G gives guidance only)'
        for ($n = 0; $n -lt $ids.Count; $n++) {
            $id = $ids[$n]; $st = '-'
            if ($Script:StepState.ContainsKey($id)) { $st = Get-CodeName $Script:StepState[$id] }
            $hint = Get-StepHint $id; if ($hint) { $hint = '  (' + $hint + ')' }
            Write-UiItem ('' + ($n + 1)) $id ((Get-StepDef $id)['Title'] + $hint) -State $st
        }
        Write-UiKeys @('number=step', 'C=copy screen', 'K=colours', 'Q=quit')
        $a = Read-Answer ' Choice'
        if ($null -eq $a -or "$a".Trim().ToUpper() -eq 'Q') { break }
        if ("$a".Trim().ToUpper() -eq 'C') { [void](Copy-UiScreen); continue }
        if ("$a".Trim().ToUpper() -eq 'K') { Show-UiColorMenu 'C:\Temp\VmmUi.txt'; Show-Header; continue }
        $k = 0
        if (-not ([int]::TryParse("$a", [ref]$k)) -or $k -lt 1 -or $k -gt $ids.Count) { Warn ' Type a step number from the list, C, K or Q.'; continue }
        $id = $ids[$k - 1]
        Clear-UiScreen; Show-Header
        $res = $null
        try { $res = @(Invoke-Step $id 'Menu')[-1] }
        catch { Bad (' ' + $id + ' failed: ' + (Protect-Text $_.Exception.Message)); Write-Log $id 'Error' $_.Exception.Message; $res = 1 }
        $Script:StepState[$id] = [int]$res
        $outcomes += [int]$res
        if ($id -eq 'Finish' -and -not (Test-Path -LiteralPath $Script:WorkRoot)) { break }
    }
    Get-SessionExitCode $outcomes @($Script:Problems).Count
}
function Get-CodeName([int]$c) {
    switch ($c) { 0 { 'done' } 1 { 'FAILED' } 2 { 'usage' } 3 { 'hours' } 5 { 'refused' } 6 { 'busy' } 7 { 'partial' } 8 { 'cancelled' } 9 { 'REBOOT' } 10 { 'admin' } default { "$c" } }
}

# ============================================================== main
function Show-Usage {
    Write-Host 'VmmFallback.ps1 - the last fallback on a host (see the header of this file for details).'
    Write-Host '  (no switch)              Guide menu in a console, otherwise -Snapshot'
    Write-Host '  -Snapshot                read-only snapshot, result file in the work folder'
    Write-Host '  -Check                   validate the companion file VmmFallback.psd1'
    Write-Host '  -Step <Id> [-Action Guide|Run|Stage] [-Instance <name>]'
    Write-Host ('                           Id: ' + ($Script:StepIds -join ', '))
    Write-Host '  -DataFile <psd1> -WorkDir <C:\Temp\...> -MediaDir <folder> -Order "<reason>" -NoColor'
    Write-Host 'Exit codes: 0 done, 1 error, 2 usage/companion, 3 time window, 5 refused, 6 busy, 7 partial snapshot,'
    Write-Host '            8 cancelled, 9 reboot needed, 10 needs administrator.'
}
function Invoke-Main {
    if ($Help) { Show-Usage; return 0 }
    $modes = 0; foreach ($m in @($Snapshot, $Guide, $Check, [bool]$Step)) { if ($m) { $modes++ } }
    if ($modes -gt 1) { Bad 'Use one of -Snapshot, -Guide, -Check or -Step.'; Show-Usage; return 2 }
    if ($Step -and $Script:StepIds -notcontains $Step) { Bad ("Unknown step '$Step'. Known: " + ($Script:StepIds -join ', ')); return 2 }
    if (@('Guide', 'Run', 'Stage') -notcontains $Action) { Bad ("Unknown -Action '$Action': use Guide, Run or Stage."); return 2 }
    if ($Instance -and -not $Step) { Bad '-Instance needs -Step SqlPatch or -Step SqlUpgrade.'; return 2 }
    if ($Order -and $Order.Trim().Length -lt 10) { Bad '-Order needs the reason for the order (at least 10 characters), it is logged.'; return 2 }

    $path = $DataFile; if (-not $path) { $path = Get-DefaultDataFile }
    try { $Script:Data = Read-Companion $path } catch { Bad (' Companion file: ' + $_.Exception.Message); return 2 }
    $issues = @(Test-Companion $Script:Data)
    if ($issues.Count) {
        Bad (' Companion file ' + $path + ' is invalid (' + $issues.Count + ' problem(s)):')
        foreach ($i in $issues) { Bad ('   ' + $i) }
        return 2
    }
    $Script:WorkRoot = "$($Script:Data['Settings']['WorkDir'])".TrimEnd('\')
    if ($WorkDir) {
        if (-not (Test-UnderTemp $WorkDir)) { Bad (" -WorkDir must be under C:\Temp (project rule): $WorkDir"); return 2 }
        $Script:WorkRoot = $WorkDir.TrimEnd('\')
    }
    $Script:MediaRoot = "$($Script:Data['Settings']['MediaDir'])".TrimEnd('\')
    if ($MediaDir) { $Script:MediaRoot = $MediaDir.TrimEnd('\') }
    if ($Check) {
        Good (' Companion file is valid: ' + $path)
        Mute (' {0} OS path entries, {1} SQL versions, {2} steps, work folder {3}' -f @($Script:Data['OsPath']).Count, @($Script:Data['SqlVersions']).Count, @($Script:Data['Steps']).Count, $Script:WorkRoot)
        return 0
    }
    if ($Step -and $Step -ne 'Snapshot' -and $Action -eq 'Run' -and -not (Test-Interactive)) { Bad ' -Action Run needs a console: a person must type YES.'; return 2 }

    $lk = Enter-Lock $Script:WorkRoot
    if ($lk -eq 6) { Bad (' Another copy of VmmFallback is running on this host (' + (Join-Path $Script:WorkRoot 'fallback.lock') + ').'); return 6 }
    if ($lk -ne 0) { return 1 }
    # Colours and the clear-screen question: only for the guide menu at a console (no question in -Snapshot / -Step runs)
    $menu = -not $Snapshot -and -not $Step -and (Test-Interactive)
    $cs = $ClearScreen; if (-not $menu) { $cs = 'No' }
    Initialize-Ui $Theme $BackgroundRgb $TextRgb $cs 'C:\Temp\VmmUi.txt'
    Write-Log 'Script' 'Start' ('version ' + $FallbackVersion + ', PowerShell ' + $PSVersionTable.PSVersion + $(if ($Order) { ', order: ' + $Order } else { '' }))
    Show-Header
    if ($Snapshot -or (-not $Guide -and -not $Step -and -not (Test-Interactive))) { return (Invoke-StepSnapshot 'snapshot') }
    if ($Step) {
        if ($Step -eq 'Snapshot' -and $Action -ne 'Guide') { return (Invoke-StepSnapshot 'snapshot') }
        # Every other step needs the facts: read them first (shown, saved as a snapshot)
        $r = Invoke-StepSnapshot 'snapshot'
        $Script:FirstFacts = $Script:Facts
        if ($r -eq 1) { return 1 }
        return [int](@(Invoke-Step $Step $Action)[-1])
    }
    Invoke-GuideMenu
}

# Run only when started as a script (the tests dot-source nothing: they parse the functions out of this file)
$Script:Exit = 1
$Script:Finished = $false
try {
    $Script:Exit = [int](@(Invoke-Main)[-1])
    $Script:Finished = $true
} catch {
    Bad (' Unexpected error: ' + (Protect-Text $_.Exception.Message))
    try { Bad (' At line ' + $_.InvocationInfo.ScriptLineNumber + ': ' + (Protect-Text $_.InvocationInfo.Line.Trim())) } catch { }
    Write-Log 'Script' 'Error' $_.Exception.Message
    $Script:Exit = 1
    $Script:Finished = $true
} finally {
    if (-not $Script:Finished) { Write-Log 'Script' 'Interrupted' 'Ctrl+C or the window was closed' }
    elseif ($Script:WorkRoot -and $Script:Lock) { Write-Log 'Script' 'End' ('exit code ' + $Script:Exit) }
    Exit-Lock
    Restore-UiConsole
}
Write-Host ''
Mute (' Exit code ' + $Script:Exit + ' (' + (Get-CodeName $Script:Exit) + ')')
if ($Script:Exit -ne 0) { Wait-BeforeClose }
exit $Script:Exit
