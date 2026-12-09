<#
.SYNOPSIS
    VmMaintenance EXTRACTOR - takes a read-only snapshot of THIS host and saves it as one encrypted file.
    (The Manager is vmm on your laptop; it builds this file and reads what it extracts.)
.DESCRIPTION
    Use it only for hosts the laptop cannot read over its own terminal (vmm snapshot tries that first).
    ANY HOST: the snapshot extractor holds no host name, address or plan. The same file works on every host it is
    pasted on; the laptop adds a host it does not know yet to the fleet when it imports the result.

    THIS FILE IN THE REPOSITORY IS THE TEMPLATE: it holds no laptop key, so it cannot save a result. Do not
    copy it to a host. On the laptop, `vmm extractor` builds the copy to take to a host (one file for every
    host) with the laptop's public key inside; that is the file to paste on the host.

    1. Paste this file on the host's desktop (the Manager put it on your clipboard).
    2. Right-click it > Run with PowerShell. (Or: powershell.exe -NoProfile -ExecutionPolicy Bypass -File <file>.
       Bypass applies to this one process only; nothing on the host is reconfigured.)
    3. It reads the host and saves VMM_<HOST>_<time>.vmm on this desktop. Copy that file to your laptop's
       Desktop or Downloads: the Manager imports it by itself.

    SNAPSHOT (the default, and the only thing a snapshot extractor can do):
      - Reads: OS, language, build, platform, C: size and free space, pending reboot, SQL instances, domain,
        Windows licence state, security/monitoring agents (state, version), legacy TLS, staged file names, and the
        Windows error codes of a failed upgrade, setup or update (0xC1900101-0x4000D, 0x800F0922, ...) with phase,
        source and log line. The setup logs themselves (Panther, $WINDOWS.~BT, CBS.log) are not carried; only
        with SetupLogLines > 0 (laptop setting WinError.SetupLogLines) a few error lines per log are added.
      - Writes exactly ONE thing on the host: the result file on this desktop (and the same text on the
        clipboard, unless -NoClipboard). No folder, no log, no registry change, no service change, no install,
        no network connection. Needs no administrator rights.
      - Each read is independent: one that fails is listed in the result (Problem=...) and the rest still go.
      - The result is ENCRYPTED for your laptop only (RSA-OAEP + AES-256 + HMAC-SHA256).
      - "Finish" deletes this file and its result files from the host.

    STEPS (second priority; only in a per-host extractor built with Extractor.AllowSteps = true):
      the code between VMM-STEPS-BEGIN and VMM-STEPS-END. It adds the workflow steps (check, stage, extend C:,
      start the upgrade, verify) with the same time and override rules as the laptop, and keeps a sanitized
      log in C:\Temp\VmmAgent. A snapshot extractor is built WITHOUT that block: it holds no code that can
      change a host.

    Compatible with Windows PowerShell 2.0 to 5.1 (and 7): Windows Server 2008 R2 to 2025 and later, Windows 7 to 11,
    32-bit or 64-bit (a 32-bit PowerShell on 64-bit Windows starts the 64-bit one). Windows 7 / Server 2008 R2:
    if right-click > Run with PowerShell closes at once (execution policy), use the powershell.exe command below.
    A client OS (Windows 7 to 11) is read like any host; it is never changed without orders.

    [SEC] Treat everything shown here as business data carried over the VPN: do not copy it anywhere
    other than the vmm Manager on your laptop.
.PARAMETER Extract
    No menu: take the snapshot, save the result file on the desktop, exit. Exit code 0 = saved and every read
    worked, 1 = not saved, 2 = saved, but some reads failed (they are listed as Problem= in the result).
.PARAMETER Finish
    No menu: delete this file and its result files from the host (exit code 1 when something stays behind).
.PARAMETER NoClipboard
    Leave the host's clipboard alone (the result file is still saved).
.PARAMETER NoColor
    Plain output (for consoles that render colours badly).
.PARAMETER Theme
    Colour preset: Console (default: this window's own colours), Iceberg, Midnight, Graphite, Forest, Amber,
    HighContrast, Light. Also in the menu (K = colours; S there keeps the choice in C:\Temp\VmmUi.txt).
.PARAMETER BackgroundRgb
    Background colour, #RRGGBB or R,G,B (24-bit colour consoles; elsewhere the nearest console colour).
.PARAMETER TextRgb
    Text colour, #RRGGBB or R,G,B. Text on a background with contrast below 2 is refused.
.PARAMETER ClearScreen
    Yes (default, as before): clears the screen for each view. Ask: asks once after the snapshot is saved. No: never clears.
.PARAMETER WorkDir
    Steps mode only: work folder (default C:\Temp\VmmAgent). Removed by Finish.
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmExtractor.ps1
.EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\VmmExtractor.ps1 -Extract -NoClipboard
#>
param(
    [switch]$Extract,
    [switch]$Finish,
    [switch]$NoClipboard,
    [switch]$NoColor,
    [string]$Theme = '',
    [string]$BackgroundRgb = '',
    [string]$TextRgb = '',
    [string]$ClearScreen = 'Yes',
    [string]$WorkDir = 'C:\Temp\VmmAgent'
)

$AgentVersion = '2.26.0'
$CardText = ''   # VMM-CARD (filled in by Export-VmmHostAgent on the laptop; empty = generic agent)

$ErrorActionPreference = 'Stop'
$Script:SelfPath = $MyInvocation.MyCommand.Path
$Script:Inv = [Globalization.CultureInfo]::InvariantCulture
$Script:Problems = @()   # reads that failed during the snapshot (sent to the laptop as Problem= lines)

# ============================================================== output
function Say([string]$Text, [string]$Color) {
    if ($NoColor -or -not $Color) { Write-Host $Text } elseif ($Script:Ui -and $Script:Ui.Active) { Write-Ui $Text $Color } else { Write-Host $Text -ForegroundColor $Color }
}
function Info([string]$t) { Say $t 'DarkCyan' }   # the one accent (titles); green/orange/red are for statuses
function Good([string]$t) { Say $t 'Green' }
function Warn([string]$t) { Say $t 'DarkYellow' }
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
        if (-not $NoSave) { $keys += 'S=save for next time' }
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
            try {
                $dir = Split-Path -Parent $SettingsPath
                [void][IO.Directory]::CreateDirectory($dir)
                [IO.File]::WriteAllText($SettingsPath, ('Theme=' + $cur.Name + "`r`nBackgroundRgb=" + $bg + "`r`nTextRgb=" + $tx + "`r`n"))
                Write-Ui (' Saved: ' + $SettingsPath + ' (used by every VMM host script on this host; delete the file to forget it).') 'Green'
            } catch { Write-Ui (' Could not save ' + $SettingsPath + ': ' + $_.Exception.Message) 'Red' }
            continue
        } else { Write-Ui (' No choice ' + $a + '.') 'Yellow'; continue }
        if (-not $new) { continue }
        Set-UiTheme $new
        Clear-UiScreen
        if ($new.Problem) { Write-Ui (' ' + $new.Problem) 'Yellow' }
    }
}
# VMM-UI-END

# ============================================================== sanitizing
# [SEC] Everything shown in an error, sent as a Problem line or written to the steps log passes through here.
function Protect-Text([string]$Text) {
    if (-not $Text) { return '' }
    $t = $Text
    $t = $t -replace '(?i)(password|pwd|passwd|secret|token|apikey|api_key|client_secret)\s*[=:]\s*[^;\s]+', '$1=***'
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
    # A read that failed: remembered for the result, the snapshot carries on.
    $m = ''
    if ($Err) { try { $m = $Err.Exception.Message } catch { $m = "$Err" } }
    $t = Protect-Text ($What + ': ' + $m)
    if ($t.Length -gt 160) { $t = $t.Substring(0, 160) }
    $Script:Problems += $t
}
function Num($v) { if ($null -eq $v) { '' } else { ([double]$v).ToString($Script:Inv) } }

# ============================================================== card (settings from the laptop)
function Read-Card {
    $c = @{
        Host = ''; Generated = ''; ValidHours = '48'; TimeZoneId = 'GMT Standard Time'
        BusinessDays = 'Monday,Tuesday,Wednesday,Thursday,Friday'; BusinessStart = '08:00'; BusinessEnd = '17:00'
        OffHoursWeekdays = 'True'; Holidays = ''; OkGB = '50'; CriticalGB = '50'; TargetFolder = 'C:\Temp'
        ExpectedOs = ''; UpgradeCommand = ''; Share = ''; PublicKey = ''; Platform = ''; AzureVm = 'No'
        TargetOs = '*Server 2025*'; ClientTargetOs = '*Windows 11*'; ClientEdition = 'Enterprise'; PolicyScope = ''; PolicyWhy = ''; PolicyWarnings = ''
        Steps = @{}; Packages = @()
        Mode = 'Snapshot'   # 'Steps' only in a per-host extractor built with Extractor.AllowSteps
        Licence = 'True'    # 'False' = skip the Windows licence query (it wakes the Software Protection service)
        WinErrorDays = '5'    # window for Windows error codes (upgrade, setup, servicing); they are always read
        SetupLogLines = '0'   # > 0 adds that many error lines per setup/CBS log as WinErrorLog= (off by default: the logs are bulky)
        # Inventory agent columns: service Name/DisplayName wildcards (the plan replaces these with the laptop's list)
        Services = @{ Qualys = @('QualysAgent', 'Qualys*'); CrowdStrike = @('CSFalconService', 'CrowdStrike*'); Zabbix = @('Zabbix Agent*', 'Zabbix*')
                      Ivanti = @('*Ivanti*', '*LANDesk*'); LansweeperAgent = @('LansweeperAgentService', 'Lansweeper*Agent*') }
        # Agent health checks (the plan replaces these with the laptop's InventoryFields.psd1 + Agents settings)
        Agents = @{
            Qualys          = @{ Services = @('QualysAgent', 'Qualys*'); Products = @('Qualys Cloud Security Agent*', 'Qualys*Agent*'); Drivers = @(); Ports = @(); Log = 'C:\ProgramData\Qualys\QualysAgent\Log.txt'; LogMaxAgeHours = '48'; MinVersion = '' }
            CrowdStrike     = @{ Services = @('CSFalconService', 'CrowdStrike*'); Products = @('CrowdStrike Windows Sensor*', 'CrowdStrike*Sensor*'); Drivers = @('CSAgent'); Ports = @(); Log = ''; LogMaxAgeHours = '48'; MinVersion = '' }
            Zabbix          = @{ Services = @('Zabbix Agent*', 'Zabbix*'); Products = @('Zabbix Agent*'); Drivers = @(); Ports = @('10050'); Log = ''; LogMaxAgeHours = '48'; MinVersion = '' }
            Ivanti          = @{ Services = @('*Ivanti*', '*LANDesk*'); Products = @('*Ivanti*Agent*', '*LANDesk*Agent*'); Drivers = @(); Ports = @(); Log = ''; LogMaxAgeHours = '48'; MinVersion = '' }
            LansweeperAgent = @{ Services = @('LansweeperAgentService', 'Lansweeper*Agent*'); Products = @('LsAgent*', 'Lansweeper*Agent*'); Drivers = @(); Ports = @(); Log = ''; LogMaxAgeHours = '48'; MinVersion = '' }
        }
    }
    if (-not $CardText) { return $c }
    try {
        $text = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($CardText))
    } catch {
        Bad 'The embedded plan is damaged. Running as a generic agent. Export the agent again from the laptop.'
        return $c
    }
    foreach ($line in ($text -split "`n")) {
        $i = $line.IndexOf('=')
        if ($i -lt 1) { continue }
        $k = $line.Substring(0, $i); $v = $line.Substring($i + 1).TrimEnd("`r")
        if ($k -like 'Step.*') { $c.Steps[$k.Substring(5)] = $v }
        elseif ($k -eq 'Package') { $c.Packages += $v }
        elseif ($k -like 'Svc.*') {
            if (-not $svcSeen) { $c.Services = @{}; $svcSeen = $true }
            $c.Services[$k.Substring(4)] = @($v -split ';' | Where-Object { $_ })
        }
        elseif ($k -match '^Agt\.([A-Za-z0-9]+)\.([A-Za-z]+)$') {
            # Agt.<Key>.<Field>=value (lists separated by ;)
            if (-not $agtSeen) { $c.Agents = @{}; $agtSeen = $true }
            $ak = $Matches[1]; $af = $Matches[2]
            if (-not $c.Agents.ContainsKey($ak)) { $c.Agents[$ak] = @{ Services = @(); Products = @(); Drivers = @(); Ports = @(); Log = ''; LogMaxAgeHours = '48'; MinVersion = '' } }
            if ($af -eq 'Services' -or $af -eq 'Products' -or $af -eq 'Drivers' -or $af -eq 'Ports') { $c.Agents[$ak][$af] = @($v -split ';' | Where-Object { $_ }) }
            else { $c.Agents[$ak][$af] = $v }
        }
        else { $c[$k] = $v }
    }
    $c
}
$Card = Read-Card

# ============================================================== reads (all read-only)
function Test-Admin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Get-FileSha256([string]$Path) {
    $sha = New-Sha256
    $fs = [IO.File]::OpenRead($Path)
    try { return ([BitConverter]::ToString($sha.ComputeHash($fs)) -replace '-', '') }
    finally { $fs.Close(); $sha.Clear() }
}
function Get-Wmi([string]$Class, [string]$Filter) {
    # One WMI read. Get-WmiObject (PowerShell 2.0 to 5.1); Get-CimInstance where Get-WmiObject does not exist
    # (PowerShell 7 on a host that has it installed). Throws when the class cannot be read.
    $cim = $Script:WmiUseCim   # never set on a host; the tests set it to reach both branches
    if ($null -eq $cim) { $cim = -not (Get-Command Get-WmiObject -ErrorAction SilentlyContinue) }
    if (-not $cim) {
        if ($Filter) { return Get-WmiObject -Class $Class -Filter $Filter -ErrorAction Stop }
        return Get-WmiObject -Class $Class -ErrorAction Stop
    }
    if ($Filter) { return Get-CimInstance -ClassName $Class -Filter $Filter -ErrorAction Stop }
    Get-CimInstance -ClassName $Class -ErrorAction Stop
}
function Get-SqlInstanceNames($Props) {
    # Instance name = registry value name under ...\Instance Names\SQL. Only PowerShell's own provider properties
    # are left out (by exact name): an instance called PSQL01 is an instance.
    $own = @('PSPath', 'PSParentPath', 'PSChildName', 'PSDrive', 'PSProvider')
    foreach ($n in @($Props.PSObject.Properties)) { if ($own -notcontains $n.Name) { $n } }
}
function Get-SqlInstanceLines {
    # 'Name Version Edition' for every SQL Server instance: the 64-bit registry view first, then the 32-bit one
    # (Wow6432Node, tagged "(32-bit)"). A name found in both is listed once.
    $roots = @(@{ Path = 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server'; Tag = '' }, @{ Path = 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Microsoft SQL Server'; Tag = ' (32-bit)' })
    $lines = @(); $seen = @()
    foreach ($r in $roots) {
        $k = $r.Path + '\Instance Names\SQL'
        if (-not (Test-Path $k)) { continue }
        foreach ($n in @(Get-SqlInstanceNames (Get-ItemProperty $k))) {
            if ($seen -contains $n.Name) { continue }
            $seen += $n.Name
            try {
                $s = Get-ItemProperty ($r.Path + '\' + $n.Value + '\Setup')
                $lines += ($n.Name + ' ' + $s.PatchLevel + ' ' + $s.Edition + $r.Tag)
            } catch { $lines += ($n.Name + ' (setup key unreadable)' + $r.Tag) }
        }
    }
    $lines
}
function Get-SqlLanguageLine {
    # 'Name=LCID; ...' install language of every SQL Server instance (Setup\Language, e.g. 1036 = French): service
    # packs before SQL 2017 come in one file per language, so the laptop names the right file. Read-only.
    $roots = @('HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server', 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Microsoft SQL Server')
    $out = @(); $seen = @()
    foreach ($r in $roots) {
        $k = $r + '\Instance Names\SQL'
        if (-not (Test-Path $k)) { continue }
        foreach ($n in @(Get-SqlInstanceNames (Get-ItemProperty $k))) {
            if ($seen -contains $n.Name) { continue }
            $seen += $n.Name
            try { $lc = (Get-ItemProperty ($r + '\' + $n.Value + '\Setup') -Name Language -ErrorAction Stop).Language; if ($lc) { $out += ($n.Name + '=' + $lc) } } catch { }
        }
    }
    $out -join '; '
}
function Get-PlatformName([string]$Manufacturer, [string]$Model, [bool]$AzureAgent) {
    # Physical only when no known hypervisor shows in the model or manufacturer (same list as the Fallback)
    if ($Manufacturer -like '*VMware*' -or $Model -like '*VMware*') { return 'VMware' }
    if ($Model -like '*Virtual Machine*') { if ($AzureAgent) { return 'Azure' }; return 'Hyper-V' }
    if ($Model -like '*KVM*' -or $Model -like '*VirtualBox*' -or $Model -like '*HVM domU*' -or $Model -like '*AHV*' -or $Model -like '*Standard PC*' -or
        $Manufacturer -like '*Xen*' -or $Manufacturer -like '*QEMU*' -or $Manufacturer -like '*Nutanix*' -or $Manufacturer -like '*innotek*' -or
        $Manufacturer -like '*Red Hat*' -or $Manufacturer -like '*oVirt*' -or $Manufacturer -like '*Amazon EC2*' -or $Manufacturer -like '*Google*') { return 'OtherVirtual' }
    'Physical'
}
function ConvertTo-OsName([string]$Caption) {
    # Win32_OperatingSystem.Caption without the trademark signs: Server 2008 (not R2) and Vista report
    # "Microsoft(R) Windows Server(R) 2008 ..." with the (R)/(TM) characters, which no '*Server 2008*' pattern matches.
    $t = "$Caption" -replace '[\u00AE\u2122]', '' -replace '\((R|TM)\)', ''
    ($t -replace '\s+', ' ').Trim()
}
function Test-NewerOs([string]$Caption, [string]$Build, [string]$Target) {
    # $true when a Windows Server caption/build is newer than the target pattern (e.g. *Server 2019*). No version list
    # to keep up to date: the year in the name decides (2022, 2025, 2028...), else the build number (Semi-Annual
    # Channel "Windows Server Datacenter" has no year). Same rules as Test-VmmNewerOs on the laptop.
    $tb = @{ '2008' = 6002; '2008R2' = 7601; '2012' = 9200; '2012R2' = 9600; '2016' = 14393; '2019' = 17763; '2022' = 20348; '2025' = 26100 }
    if ($Target -notmatch '(20\d\d)( R2)?') { return $false }
    $ty = [int]$Matches[1]; $tr = [bool]$Matches[2]
    $os = ConvertTo-OsName $Caption
    if (-not $os -or $os -notlike '*Server*' -or $os -like $Target) { return $false }
    if ($os -match 'Server (20\d\d)( R2)?') {
        $y = [int]$Matches[1]
        if ($y -ne $ty) { return ($y -gt $ty) }
        return ([bool]$Matches[2] -and -not $tr)
    }
    $b = 0; try { $b = [int]$Build } catch { }
    $key = "$ty"; if ($tr) { $key += 'R2' }
    if ($b -gt 0 -and $tb.ContainsKey($key)) { return ($b -gt $tb[$key]) }
    $false
}
function Get-TlsLegacyText([string]$Build, $Read) {
    # Inventory column TLS 1.0-1.1 DISABLED from the SCHANNEL ...\TLS 1.x\Server values. $Read = { param($Proto, $Name) }
    # returns the DWORD or $null. Off = Enabled is 0, or DisabledByDefault is 1 with no Enabled value. No value = the
    # Windows default for that build: TLS 1.1 is off by default on Windows 7 / Server 2008 R2 (build 7601 and older),
    # on everything else both are on unless configured. Used by the laptop's terminal check too (one rule).
    $b = 0; try { $b = [int]$Build } catch { }
    $on = @()
    foreach ($t in '1.0', '1.1') {
        $en = $null; $dd = $null
        try { $en = & $Read $t 'Enabled' } catch { }
        try { $dd = & $Read $t 'DisabledByDefault' } catch { }
        if ($null -ne $en) { $isOn = ([int]$en -ne 0) }
        elseif ($null -ne $dd) { $isOn = ([int]$dd -eq 0) }
        else { $isOn = -not ($t -eq '1.1' -and $b -gt 0 -and $b -le 7601) }
        if ($isOn) { $on += ('TLS ' + $t) }
    }
    if ($on.Count) { return ('No (' + ($on -join ', ') + ' enabled)') }
    'Yes'
}
function Get-NativePowerShell {
    # 32-bit PowerShell on 64-bit Windows sees only the 32-bit registry (64-bit SQL instances and programs are
    # missing). Returns the 64-bit powershell.exe to start this file again with, or '' when this one is native.
    if (-not $env:PROCESSOR_ARCHITEW6432) { return '' }
    if (-not $env:windir) { return '' }
    $p = Join-Path "$env:windir" 'sysnative\WindowsPowerShell\v1.0\powershell.exe'
    if (Test-Path -LiteralPath $p) { return $p }
    ''
}
function New-Sha256 {
    # FIPS-validated SHA-256 first: SHA256Managed throws on hosts with the FIPS policy on.
    try { [void][Reflection.Assembly]::LoadWithPartialName('System.Core') } catch { }
    $h = $null
    try { $h = New-Object Security.Cryptography.SHA256CryptoServiceProvider } catch { }
    if (-not $h) { $h = New-Object Security.Cryptography.SHA256Managed }
    $h
}
function Get-HmacSha256([byte[]]$Key, [byte[]]$Data) {
    # HMAC-SHA256 (RFC 2104) on New-Sha256: the managed HMACSHA256 class throws under the FIPS policy on .NET 2.0 to 4.x.
    $sha = New-Sha256
    try {
        $k = $Key
        if ($k.Length -gt 64) { $k = $sha.ComputeHash($k) }
        $inner = New-Object byte[] (64 + $Data.Length); $outer = New-Object byte[] 96
        for ($i = 0; $i -lt 64; $i++) {
            $b = 0; if ($i -lt $k.Length) { $b = [int]$k[$i] }
            $inner[$i] = [byte]($b -bxor 0x36); $outer[$i] = [byte]($b -bxor 0x5c)
        }
        [Array]::Copy($Data, 0, $inner, 64, $Data.Length)
        $ih = $sha.ComputeHash($inner)
        [Array]::Copy($ih, 0, $outer, 64, 32)
        $mac = $sha.ComputeHash($outer)
        [Array]::Clear($inner, 0, $inner.Length); [Array]::Clear($outer, 0, 96)
        return , $mac
    } finally { $sha.Clear() }
}
function New-Aes {
    # FIPS-validated AES first (AesCryptoServiceProvider, .NET 3.5+); RijndaelManaged throws under the FIPS policy.
    try { [void][Reflection.Assembly]::LoadWithPartialName('System.Core') } catch { }
    $a = $null
    if (-not $Script:AesManagedOnly) { try { $a = New-Object Security.Cryptography.AesCryptoServiceProvider } catch { } }   # tests set AesManagedOnly
    if (-not $a) { $a = New-Object Security.Cryptography.RijndaelManaged }
    $a
}
function Test-UnderTemp([string]$Path) {
    # A folder below C:\Temp (not C:\Temp itself), no '..' segment
    $p = "$Path".TrimEnd('\')
    ($p -match '^(?i)C:\\Temp(\\[^\\/:*?"<>|]+)+$') -and ($p -notmatch '\\\.\.?(\\|$)')
}
function Wait-BeforeClose {
    # Started by right-click > Run with PowerShell, the window closes at exit: keep an error readable
    if (-not [Environment]::UserInteractive) { return }
    foreach ($a in [Environment]::GetCommandLineArgs()) { if ($a -like '-NonI*') { return } }
    try { Write-Host ''; Read-Host ' Enter to close this window' | Out-Null } catch { }
}
function Get-ExtractExitCode($File, [int]$Problems) {
    # -Extract exit code: 0 saved and every read worked | 1 not saved | 2 saved, but some reads failed (Problem= lines)
    if (-not $File) { return 1 }
    if ($Problems -gt 0) { return 2 }
    0
}
function Get-PackageState {
    $res = @()
    foreach ($p in $Card.Packages) {
        $f = $p -split '\|'
        if ($f.Count -lt 4) { continue }
        $file = Join-Path $Card.TargetFolder $f[1]
        $state = 'Missing'
        if (Test-Path -LiteralPath $file) {
            $state = 'Present'
            # Hashing a multi-GB image is heavy disk work: only in steps mode, never for a snapshot
            if ($f[2] -and $Script:StepsMode) {
                try { if ((Get-FileSha256 $file) -eq $f[2].ToUpper()) { $state = 'Verified' } else { $state = 'HashMismatch' } }
                catch { $state = 'Unreadable' }
            }
        }
        $res += New-Object PSObject -Property @{ Name = $f[0]; File = $file; Sha256 = $f[2]; Rel = $f[3]; State = $state }
    }
    $res
}
function Read-Events {
    # The steps log, when a steps extractor ran here before. Read only.
    $out = @()
    try {
        $f = Join-Path $WorkDir 'agent.log'
        if (-not (Test-Path -LiteralPath $f)) { return @() }
        foreach ($l in (Get-Content -LiteralPath $f)) {
            $p = $l -split '\|', 4
            if ($p.Count -eq 4) { $out += New-Object PSObject -Property @{ At = $p[0]; Step = $p[1]; Status = $p[2]; Note = $p[3] } }
        }
    } catch { }
    $out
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
function Get-AgentVerdict($Svc, $Version, $DriversDown, $PortsClosed, $LogAgeH, $Spec) {
    # OK / WARN / FAIL for one agent (Qualys, CrowdStrike...) from facts read on the host or over WMI.
    # PowerShell 2.0+, no WMI here: the laptop's fleet check uses this same function.
    #   FAIL: not installed, service not running, required driver not running
    #   WARN: start type not Automatic, port not listening/reachable, log not written for LogMaxAgeHours,
    #         version below MinVersion
    $issues = @(); $status = 'OK'
    if (-not $Svc) {
        return @{ Status = 'FAIL'; State = 'Not installed'; StartMode = ''; Version = "$Version"; Issues = 'service not found'; Text = 'FAIL - Not installed' }
    }
    if ("$($Svc.State)" -ne 'Running') { $status = 'FAIL'; $issues += ('service ' + $Svc.Name + ' is ' + $Svc.State) }
    if ($Svc.StartMode -and "$($Svc.StartMode)" -notmatch '^Auto') {
        if ($status -eq 'OK') { $status = 'WARN' }
        $issues += ('start type ' + $Svc.StartMode + ' (will not start after a reboot)')
    }
    foreach ($d in @($DriversDown)) { if ($d) { $status = 'FAIL'; $issues += ('driver ' + $d + ' not running') } }
    foreach ($p in @($PortsClosed)) { if ($p) { if ($status -eq 'OK') { $status = 'WARN' }; $issues += ('port ' + $p) } }
    $maxH = 48
    if ($Spec -and $Spec.LogMaxAgeHours) { try { $maxH = [double]$Spec.LogMaxAgeHours } catch { } }
    if ($null -ne $LogAgeH -and $LogAgeH -gt $maxH) {
        if ($status -eq 'OK') { $status = 'WARN' }
        $issues += ('log not written for ' + [int]$LogAgeH + ' h')
    }
    if ($Version -and $Spec -and $Spec.MinVersion) {
        $a = $null; $b = $null
        try { $a = New-Object Version (("$Version" -replace '[^\d\.].*$', '').Trim('.')); $b = New-Object Version ("$($Spec.MinVersion)") } catch { }
        if ($a -and $b -and $a -lt $b) {
            if ($status -eq 'OK') { $status = 'WARN' }
            $issues += ('version below ' + $Spec.MinVersion)
        }
    }
    $t = $status + ' - ' + $Svc.State
    if ($Version) { $t += ', v' + $Version } else { $t += ', version unknown' }
    if ($issues.Count) { $t += ': ' + ($issues -join '; ') }
    @{ Status = $status; State = "$($Svc.State)"; StartMode = "$($Svc.StartMode)"; Version = "$Version"; Issues = ($issues -join '; '); Text = $t }
}
function Get-InvProbe($Services, $Agents, $SkipLicence, $Build) {
    # Inventory columns readable on this host (PowerShell 2.0+, read-only). Returns 'Inv.<Key>=<value>' lines,
    # 'Agent.<Key>=Status|State|StartMode|Version|Issues' per agent when $Agents (health specs) is given, and a
    # 'Problem=<what>: <why>' line for each read that failed (the other reads still run).
    # Also pasted into the RDP collector by the laptop, so it must stay self-contained (with Get-AgentVerdict).
    $out = @()
    $why = { param($e) $m = ''; try { $m = "$($e.Exception.Message)" } catch { }; $m = $m -replace '[\r\n|]+', ' '; if ($m.Length -gt 100) { $m = $m.Substring(0, 100) }; $m }
    # WMI read: Get-WmiObject (PowerShell 2.0 to 5.1) or Get-CimInstance (PowerShell 7); throws when the class cannot be read
    $wmi = {
        param($Class, $Filter)
        $cim = $Script:WmiUseCim   # never set on a host; the tests set it to reach both branches
        if ($null -eq $cim) { $cim = -not (Get-Command Get-WmiObject -ErrorAction SilentlyContinue) }
        if (-not $cim) {
            if ($Filter) { return Get-WmiObject -Class $Class -Filter $Filter -ErrorAction Stop }
            return Get-WmiObject -Class $Class -ErrorAction Stop
        }
        if ($Filter) { return Get-CimInstance -ClassName $Class -Filter $Filter -ErrorAction Stop }
        Get-CimInstance -ClassName $Class -ErrorAction Stop
    }
    try {
        $cs = & $wmi 'Win32_ComputerSystem'
        $dom = "$($cs.Domain)"
        if (-not $cs.PartOfDomain) { $dom = 'WORKGROUP (' + $dom + ')' }
        $out += 'Inv.Domain=' + $dom
        $dc = 'No'
        if ($cs.DomainRole -ge 4) { $dc = 'Yes' }
        $out += 'Inv.DomainController=' + $dc
    } catch { $out += 'Problem=Domain: ' + (& $why $_) }
    try {
        $ip = ''
        foreach ($a in @(& $wmi 'Win32_NetworkAdapterConfiguration' 'IPEnabled=True')) {
            foreach ($x in @($a.IPAddress)) { if (-not $ip -and "$x" -match '^\d{1,3}(\.\d{1,3}){3}$' -and "$x" -notmatch '^(127|169\.254)\.') { $ip = "$x" } }
        }
        $out += 'Inv.IPAddress=' + $ip
    } catch { $out += 'Problem=IP address: ' + (& $why $_) }
    if (-not $SkipLicence) {
        $lic = 'Unknown (run slmgr /dli)'
        $names = @{ 0 = 'Unlicensed'; 1 = 'Licensed'; 2 = 'Grace period (OOB)'; 3 = 'Grace period (OOT)'; 4 = 'Grace period (non-genuine)'; 5 = 'Notification'; 6 = 'Grace period (extended)' }
        try {
            $p = @(& $wmi 'SoftwareLicensingProduct' "Name LIKE 'Windows%' AND PartialProductKey IS NOT NULL")
            if ($p.Count) { $lic = $names[[int]$p[0].LicenseStatus] } else { $lic = 'No product key installed' }
        } catch { $out += 'Problem=Windows licence: ' + (& $why $_) }
        $out += 'Inv.WindowsLicense=' + $lic
    }
    $svc = $null
    try { $svc = @(& $wmi 'Win32_Service') } catch { $out += 'Problem=Services (agent columns left empty): ' + (& $why $_) }
    if ($null -ne $svc -and $Agents -and $Agents.Count) {
        # Installed programs (name + version) from both Uninstall keys, read once (never the WMI product class: querying it starts MSI repairs)
        $apps = @()
        foreach ($root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
            foreach ($i in @(Get-ChildItem $root -ErrorAction SilentlyContinue)) {
                $pp = Get-ItemProperty $i.PSPath -ErrorAction SilentlyContinue
                if ($pp -and $pp.DisplayName) { $apps += New-Object PSObject -Property @{ Name = "$($pp.DisplayName)"; Version = "$($pp.DisplayVersion)" } }
            }
        }
        $listen = ''
        try { $listen = (& netstat.exe -an) -join "`n" } catch { }
        foreach ($k in $Agents.Keys) {
            try {
                $sp = $Agents[$k]
                $pats = @($sp.Services); if ($Services -and $Services[$k]) { $pats = @($Services[$k]) }
                $hit = $null
                foreach ($pat in $pats) { if (-not $hit -and $pat) { $hit = $svc | Where-Object { $_.Name -like $pat -or $_.DisplayName -like $pat } | Select-Object -First 1 } }
                $ver = ''; $dd = @(); $pc = @(); $age = $null
                if ($hit) {
                    foreach ($pat in @($sp.Products)) { if (-not $ver -and $pat) { $a = $apps | Where-Object { $_.Name -like $pat -and $_.Version } | Select-Object -First 1; if ($a) { $ver = $a.Version } } }
                    if (-not $ver -and $hit.PathName) {
                        $exe = ''
                        if ("$($hit.PathName)" -match '^\s*"([^"]+)"') { $exe = $Matches[1] } elseif ("$($hit.PathName)" -match '^\s*(\S+\.exe)') { $exe = $Matches[1] }
                        if ($exe -and (Test-Path -LiteralPath $exe)) { try { $ver = (Get-Item -LiteralPath $exe).VersionInfo.FileVersion } catch { } }
                    }
                    foreach ($d in @($sp.Drivers)) { if ($d) { $dr = $null; try { $dr = & $wmi 'Win32_SystemDriver' ("Name='" + $d + "'") } catch { }; if (-not $dr -or $dr.State -ne 'Running') { $dd += $d } } }
                    # Listening on any address (language-neutral: the foreign address column is the any-address with port 0)
                    if ($listen) { foreach ($p in @($sp.Ports)) { if ($p -and $listen -notmatch (':' + $p + '\s+(0\.0\.0\.0|\[::\]):0\s')) { $pc += ("$p not listening") } } }
                    if ($sp.Log -and (Test-Path -LiteralPath $sp.Log)) { $age = ((Get-Date) - (Get-Item -LiteralPath $sp.Log).LastWriteTime).TotalHours }
                }
                $v = Get-AgentVerdict $hit $ver $dd $pc $age $sp
                $out += 'Inv.' + $k + '=' + $v.Text
                $out += 'Agent.' + $k + '=' + $v.Status + '|' + $v.State + '|' + $v.StartMode + '|' + $v.Version + '|' + $v.Issues
            } catch { $out += 'Problem=Agent ' + $k + ': ' + (& $why $_) }
        }
    } elseif ($null -ne $svc -and $Services) {
        foreach ($k in $Services.Keys) {
            $hit = $null
            foreach ($pat in @($Services[$k])) { if (-not $hit) { $hit = $svc | Where-Object { $_.Name -like $pat -or $_.DisplayName -like $pat } | Select-Object -First 1 } }
            $v = 'Not installed'
            if ($hit) { if ($hit.State -eq 'Running') { $v = 'Running' } else { $v = 'Installed (' + $hit.State + ')' } }
            $out += 'Inv.' + $k + '=' + $v
        }
    }
    # Windows 11 readiness (client OS only): the minimums Windows 11 setup checks. 'No (...)' = a hard fail,
    # 'Check (...)' = could not be read here (TPM needs an elevated prompt; no appraiser data = CPU list not checked).
    try {
        $osw = & $wmi 'Win32_OperatingSystem'
        if ("$($osw.ProductType)" -ne '1') { $out += 'Inv.Win11Ready=n/a (server)' }
        else {
            $miss = @(); $unk = @(); $have = @()
            if ("$($osw.OSArchitecture)" -notlike '64*') { $miss += '32-bit Windows' }
            try {
                $ramGB = [math]::Round([double](& $wmi 'Win32_ComputerSystem').TotalPhysicalMemory / 1GB, 1)
                if ($ramGB -lt 3.5) { $miss += ('RAM ' + $ramGB + ' GB') } else { $have += ('' + $ramGB + ' GB') }
            } catch { $unk += 'RAM' }
            try {
                $cores = 0; foreach ($p in @(& $wmi 'Win32_Processor')) { $cores += [int]$p.NumberOfCores }
                if ($cores -lt 2) { $miss += ('' + $cores + ' core') } else { $have += ('' + $cores + ' cores') }
            } catch { $unk += 'CPU cores' }
            try {
                $cd = & $wmi 'Win32_LogicalDisk' "DeviceID='C:'"
                $cg = [math]::Round([double]$cd.Size / 1GB, 0)
                if ($cg -lt 64) { $miss += ('C: ' + $cg + ' GB') }
            } catch { $unk += 'disk' }
            $tpm = $null; $tpmErr = $false
            try { $tpm = @(Get-WmiObject -Namespace 'root\cimv2\security\microsofttpm' -Class Win32_Tpm -ErrorAction Stop)[0] }
            catch { try { $tpm = @(Get-CimInstance -Namespace 'root\cimv2\security\microsofttpm' -ClassName Win32_Tpm -ErrorAction Stop)[0] } catch { $tpmErr = $true } }
            if ($tpm) {
                $sv = ("$($tpm.SpecVersion)" -split ',')[0].Trim()
                if ($sv -like '2.0*') { $have += 'TPM 2.0' } else { $miss += ('TPM ' + $sv) }
            } elseif ($tpmErr) { $unk += 'TPM (read it as admin)' } else { $miss += 'no TPM' }
            $sb = $null
            try { $sb = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction Stop).UEFISecureBootEnabled } catch { }
            if ($null -eq $sb) { $miss += 'no UEFI Secure Boot (legacy BIOS?)' }
            elseif ("$sb" -eq '1') { $have += 'Secure Boot on' }
            else { $have += 'UEFI, Secure Boot off (turn it on)' }
            # The compatibility appraiser's verdict for the newest Windows 11 release it knows (CpuFms = CPU not supported)
            $red = ''
            try {
                $ind = @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\TargetVersionUpgradeExperienceIndicators' -ErrorAction Stop | Sort-Object PSChildName)
                foreach ($k in $ind) { $rv = (Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue).RedReason; if ($rv) { $red = "$rv" } }
            } catch { }
            if (-not $red) { $unk += 'CPU list (no appraiser data)' }
            elseif ($red -match '(?i)cpu') { $miss += ('CPU not on the Windows 11 list (appraiser ' + $red + ')') }
            elseif ($red -notmatch '(?i)^none$') { $have += ('appraiser ' + $red) }
            if ($miss.Count) { $out += ('Inv.Win11Ready=No (' + ($miss -join ', ') + ')') }
            elseif ($unk.Count) { $out += ('Inv.Win11Ready=Check (' + ($unk -join ', ') + '; ' + ($have -join ', ') + ')') }
            else { $out += ('Inv.Win11Ready=Yes (' + ($have -join ', ') + ')') }
        }
    } catch { $out += 'Problem=Windows 11 readiness: ' + (& $why $_) }
    $rd = { param($t, $n) $v = $null; try { $v = (Get-ItemProperty ('HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS ' + $t + '\Server') -Name $n -ErrorAction Stop).$n } catch { }; $v }
    if (-not $Build) { try { $Build = "$((& $wmi 'Win32_OperatingSystem').BuildNumber)" } catch { } }
    if (Get-Command Get-TlsLegacyText -ErrorAction SilentlyContinue) { $out += ('Inv.TlsLegacyDisabled=' + (Get-TlsLegacyText $Build $rd)) }
    else {
        $on = @()   # RDP collector without the shared function: Enabled values only, no key = enabled
        foreach ($t in '1.0', '1.1') { if ((& $rd $t 'Enabled') -ne 0) { $on += ('TLS ' + $t) } }
        if ($on.Count) { $out += ('Inv.TlsLegacyDisabled=No (' + ($on -join ', ') + ' enabled)') } else { $out += 'Inv.TlsLegacyDisabled=Yes' }
    }
    $out
}
function Get-Facts {
    # Each read stands alone: one that fails leaves its fields empty, is listed as a Problem, and the rest still run.
    $f = @{
        Name = $env:COMPUTERNAME; OS = ''; Lang = ''; Version = ''; Build = ''; SP = ''; Manufacturer = ''; Model = ''
        Platform = 'Unknown'; CTotalGB = $null; CFreeGB = $null; PendingReboot = $false; Sql = ''; SqlLang = ''; LastBoot = ''
        TempExists = $false; PSVersion = "$($PSVersionTable.PSVersion)"; Admin = $false; ProductType = ''
        DnsName = ''; Fqdn = ''   # full host name (COMPUTERNAME is cut at 15 characters) and name.domain when joined
    }
    if ($env:PROCESSOR_ARCHITEW6432) { Add-Problem '32-bit PowerShell on 64-bit Windows' '64-bit SQL instances and programs are not visible; run the 64-bit Windows PowerShell (System32)' }
    try { $f.Admin = (Test-Admin) } catch { }
    try {
        $os = Get-Wmi 'Win32_OperatingSystem'
        $f.OS = ConvertTo-OsName $os.Caption; $f.Version = $os.Version; $f.Build = $os.BuildNumber; $f.SP = $os.ServicePackMajorVersion
        $f.ProductType = "$($os.ProductType)"   # 1 = workstation (Windows 7 to 11), 2 = domain controller, 3 = server
        try { $f.Lang = (New-Object Globalization.CultureInfo([int]$os.OSLanguage)).Name } catch { }
        try {
            # Get-WmiObject gives the DMTF text, Get-CimInstance a DateTime
            $lb = $os.LastBootUpTime
            if ($lb -isnot [DateTime]) { $lb = $os.ConvertToDateTime($lb) }
            $f.LastBoot = $lb.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        } catch { }
    } catch { Add-Problem 'Operating system' $_ }
    try {
        $cs = Get-Wmi 'Win32_ComputerSystem'
        $f.Manufacturer = $cs.Manufacturer; $f.Model = $cs.Model
        $az = $false; try { $az = [bool](Get-Service -Name WindowsAzureGuestAgent -ErrorAction SilentlyContinue) } catch { }
        $f.Platform = Get-PlatformName "$($cs.Manufacturer)" "$($cs.Model)" $az
        $f.DnsName = "$($cs.DNSHostName)"   # Vista / Server 2008 and later
        if ($cs.PartOfDomain -and "$($cs.Domain)") { $f.Fqdn = "$($cs.Domain)" }
    } catch { Add-Problem 'Computer model' $_ }
    if (-not $f.DnsName) { try { $f.DnsName = [Net.Dns]::GetHostName() } catch { } }
    if ($f.Fqdn -and $f.DnsName) { $f.Fqdn = $f.DnsName + '.' + $f.Fqdn } else { $f.Fqdn = '' }
    try {
        $c = Get-Wmi 'Win32_LogicalDisk' "DeviceID='C:'"
        $f.CTotalGB = [math]::Round($c.Size / 1GB, 1); $f.CFreeGB = [math]::Round($c.FreeSpace / 1GB, 1)
    } catch { Add-Problem 'C: drive' $_ }
    try {
        $f.Sql = (@(Get-SqlInstanceLines) -join '; ')
    } catch { Add-Problem 'SQL instances' $_ }
    try { if ($f.Sql) { $f.SqlLang = Get-SqlLanguageLine } } catch { Add-Problem 'SQL language' $_ }
    try {
        # Pending reboot: servicing, Windows Update, file renames queued for the next boot (same three as the laptop check)
        $pend = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
                (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
        if (-not $pend) {
            $sm = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue
            if ($sm -and $sm.PendingFileRenameOperations) { $pend = $true }
        }
        $f.PendingReboot = $pend
    } catch { Add-Problem 'Pending reboot' $_ }
    try { $f.TempExists = (Test-Path $Card.TargetFolder) } catch { }
    New-Object PSObject -Property $f
}

# ============================================================== OS policy
# Goal (policy 2026-12-09): servers to Windows Server 2025 (through 2019), Windows 8 / 8.1 / 10 to Windows 11
# Enterprise. Older clients (7, Vista, XP) are not touched without orders. The laptop's card normally carries the
# scope; this is the fallback for a generic extractor. Management is warned about Server 2008 (not R2) and physical machines.
function Get-Policy($Facts) {
    $scope = $Card.PolicyScope; $why = $Card.PolicyWhy
    if (-not $scope -or $scope -eq 'Unknown') {
        $scope = 'InScope'; $why = 'Upgrade to ' + $Card.TargetOs + '.'
        $osn = ConvertTo-OsName $Facts.OS
        if ("$($Facts.ProductType)" -eq '1' -or $osn -notlike '*Server*') {
            if ($osn -notmatch 'Windows (8|8\.1|10|11)\b') { $scope = 'ClientOs'; $why = "Client OS ($osn) is outside the policy: not touched without orders." }
            elseif ($osn -like $Card.ClientTargetOs -and $osn -like ('*' + $Card.ClientEdition + '*')) { $scope = 'AtTarget'; $why = "Already on the target OS ($osn)." }
            else { $why = 'Upgrade to Windows 11 ' + $Card.ClientEdition + ' (client policy).' }
        }
        elseif ($osn -like $Card.TargetOs) { $scope = 'AtTarget'; $why = "Already on the target OS ($osn)." }
        elseif (Test-NewerOs $osn $Facts.Build $Card.TargetOs) { $scope = 'NewerThanTarget'; $why = "Newer than the target ($osn): never downgraded." }
    }
    $warn = @()
    if ($Card.PolicyWarnings) { $warn = @($Card.PolicyWarnings -split ' / ') }
    else {
        if ((ConvertTo-OsName $Facts.OS) -like '*Server 2008*' -and (ConvertTo-OsName $Facts.OS) -notlike '*2008 R2*') { $warn += 'Windows Server 2008 (not R2): warn management before any change.' }
        if ($Facts.Platform -eq 'Physical') { $warn += 'Physical machine: warn management (no Azure snapshot or disk resize).' }
    }
    $ok = ($scope -eq 'InScope' -or $scope -eq 'ClientOsOrdered')
    New-Object PSObject -Property @{ Scope = $scope; Why = $why; Warnings = $warn; Workable = $ok }
}

# VMM-STEPS-BEGIN
# Everything down to VMM-STEPS-END is the STEPS code: the only part of this file that can change a host.
# A snapshot extractor is built without this block.

# ============================================================== steps: work folder and log
function Initialize-WorkDir {
    if (-not (Test-UnderTemp $WorkDir)) { throw "Work folder $WorkDir must be a folder under C:\Temp (project rule)." }
    if (Test-Path -LiteralPath $WorkDir) { return }
    New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null
    # [SEC] Only Administrators, SYSTEM and the current user (by SID, no names) can read the folder.
    try {
        $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $null = & icacls.exe $WorkDir /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' "*${me}:(OI)(CI)F" 2>&1
    } catch { Warn 'Could not restrict the work folder permissions (icacls failed). Contents are sanitized anyway.' }
}
function Write-Event([string]$Step, [string]$Status, [string]$Note) {
    Initialize-WorkDir
    $line = '{0}|{1}|{2}|{3}' -f [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'), $Step, $Status, (Protect-Text $Note)
    Add-Content -LiteralPath (Join-Path $WorkDir 'agent.log') -Value $line -Encoding ASCII
}

# ============================================================== steps: time rules (Europe/Lisbon by default)
function Get-Window {
    $known = $true; $now = [DateTime]::UtcNow
    try {
        $tz = [TimeZoneInfo]::FindSystemTimeZoneById($Card.TimeZoneId)
        $now = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $tz)
    } catch { $known = $false }
    $days = $Card.BusinessDays -split ','
    $hol  = $Card.Holidays -split ','
    $start = [TimeSpan]::Parse($Card.BusinessStart); $end = [TimeSpan]::Parse($Card.BusinessEnd)
    $isBiz = ($days -contains $now.DayOfWeek.ToString()) -and -not ($hol -contains $now.ToString('yyyy-MM-dd'))
    $inHours = $isBiz -and $now.TimeOfDay -ge $start -and $now.TimeOfDay -lt $end
    $allowed = $true
    if ($inHours) { $allowed = $false }
    elseif ($isBiz -and $Card.OffHoursWeekdays -ne 'True') { $allowed = $false }
    $why = 'Maintenance window: changes allowed.'
    if (-not $known) { $allowed = $false; $why = "Time zone '$($Card.TimeZoneId)' unknown on this host: treated as business hours (changes need an override)." }
    elseif (-not $allowed) { $why = "Business hours ($($Card.BusinessStart)-$($Card.BusinessEnd) $($Card.TimeZoneId)): only checks and staging to $($Card.TargetFolder)." }
    New-Object PSObject -Property @{ Now = $now; Known = $known; ChangesAllowed = $allowed; Why = $why }
}

# ============================================================== steps: plan
function Test-PlanHost([string]$PlanHost, [string]$ThisHost) {
    # The plan's host (short name or FQDN, from the laptop) against this host's NetBIOS name (cut at 15 characters)
    $h = ("$PlanHost" -split '\.')[0]
    if (-not $h -or -not $ThisHost) { return $false }
    if ($h -ieq $ThisHost) { return $true }
    ($h.Length -gt 15) -and ($h.Substring(0, 15) -ieq $ThisHost)
}
function Get-PlanProblem {
    # '' when the plan may drive change steps on this host; otherwise why not. Checks and History still work.
    if (-not $Card.Host) { return 'The plan names no host: build the steps extractor for this host on the laptop (vmm extractor -Name <host>).' }
    if (-not (Test-PlanHost $Card.Host $env:COMPUTERNAME)) { return "The plan is for $($Card.Host), not this host ($env:COMPUTERNAME). Build an extractor for this host on the laptop." }
    if (-not $Card.Generated) { return 'The plan has no build time: build a fresh extractor on the laptop.' }
    $age = $null; $max = 48
    try { $max = [double]::Parse("$($Card.ValidHours)", $Script:Inv) } catch { }
    try { $age = ([DateTime]::UtcNow - [DateTime]::Parse($Card.Generated, $Script:Inv).ToUniversalTime()).TotalHours } catch { }
    if ($null -eq $age) { return "The plan build time '$($Card.Generated)' cannot be read: build a fresh extractor on the laptop." }
    if ($age -gt $max) { return ('The plan is {0:N0} h old (valid {1} h): build a fresh extractor on the laptop.' -f $age, $max) }
    ''
}
# Host-side steps only. The other snapshot points (SnapStart, SnapPostSql, SnapFinal) and ManualCheck are done
# from the laptop (vmm step); on Azure every snapshot point is taken from the laptop.
$StepNames = @('Precheck', 'Stage', 'SnapPreSql', 'ExpandDisk', 'Upgrade', 'Verify')
function Get-LastStatus([string]$Step) {
    $ev = @(Read-Events | Where-Object { $_.Step -eq $Step })
    if ($ev.Count) { return $ev[$ev.Count - 1].Status + ' (here)' }
    if ($Card.Steps.ContainsKey($Step)) { return (($Card.Steps[$Step] -split '\|')[0]) + ' (laptop)' }
    '-'
}
function Test-Done([string]$Step) { (Get-LastStatus $Step) -match '^(Success|NotNeeded|Launched)' }

function Get-Plan($Facts) {
    $w = Get-Window
    $pol = Get-Policy $Facts
    $admin = $Facts.Admin
    $pk = @(Get-PackageState)
    $staged = ($pk.Count -gt 0) -and -not ($pk | Where-Object { $_.State -ne 'Verified' -and $_.State -ne 'Present' })
    $okGB = [double]::Parse($Card.OkGB, $Script:Inv); $critGB = [double]::Parse($Card.CriticalGB, $Script:Inv)
    $planBad = Get-PlanProblem
    $plan = @()
    foreach ($s in $StepNames) {
        $can = $true; $why = ''; $class = 'ReadOnly'
        switch ($s) {
            'Precheck' { $why = 'Read-only. Allowed any time.' }
            'Stage' {
                $class = 'Staging'
                if (-not $Card.Packages.Count) { $can = $false; $why = 'No files in the plan. Check the media repository on the laptop (vmm media), run Check so the host language is known, then export the agent again.' }
                elseif ($staged) { $why = 'All packages already in ' + $Card.TargetFolder + '. Re-run only to re-verify.' }
                else { $why = 'Staging to ' + $Card.TargetFolder + ' is allowed any time (also in business hours).' }
            }
            'SnapPreSql' {
                $class = 'Change'
                if ($Card.AzureVm -eq 'Yes') { $can = $false; $why = 'Azure VM: the snapshot is taken from the laptop (vmm step -Step SnapPreSql), not from inside the host.' }
                else { $why = 'Not Azure: take the snapshot/backup in the platform console, then confirm here.' }
            }
            'ExpandDisk' {
                $class = 'Change'
                if ($Facts.CFreeGB -ge $okGB) { $can = $false; $why = "Not needed: C: has $($Facts.CFreeGB) GB free (target $okGB GB)." }
                elseif (-not (Test-Done 'SnapPreSql')) { $can = $false; $why = 'Needs a rollback snapshot first (SnapPreSql not done).' }
                elseif (-not $admin) { $can = $false; $why = 'Needs an elevated PowerShell (Run as administrator).' }
                else { $why = 'Extends C: into unallocated space. Grow the virtual disk first (laptop for Azure, platform console otherwise).' }
            }
            'Upgrade' {
                $class = 'Change'
                if (-not (Test-Done 'SnapPreSql')) { $can = $false; $why = 'Needs a rollback snapshot first (SnapPreSql not done).' }
                elseif ($Card.Packages.Count -and -not $staged) { $can = $false; $why = 'Install files not staged/verified in ' + $Card.TargetFolder + '.' }
                elseif ($Facts.CFreeGB -lt $critGB) { $can = $false; $why = "C: has $($Facts.CFreeGB) GB free, below the $critGB GB minimum. Run ExpandDisk first." }
                elseif ($Facts.PendingReboot) { $can = $false; $why = 'A reboot is pending. Reboot (in the window) and run Precheck again.' }
                elseif (-not $admin) { $can = $false; $why = 'Needs an elevated PowerShell (Run as administrator).' }
                elseif (-not $Card.UpgradeCommand) { $why = 'No upgrade command in the plan: start setup by hand, then confirm here.' }
                else { $why = 'Starts the upgrade command from the plan. The host will reboot.' }
            }
            'Verify' { $why = 'Read-only. Compares the OS with the expected result.' }
        }
        if ($class -ne 'ReadOnly' -and $planBad) { $can = $false; $why = 'Plan: ' + $planBad }
        elseif ($class -ne 'ReadOnly' -and -not $pol.Workable) { $can = $false; $why = 'Policy: ' + $pol.Why }
        elseif ($can -and $s -eq 'ExpandDisk' -and -not $w.ChangesAllowed) { $can = $false; $why = $w.Why + ' Disk expansion is after hours only (the VM is shut down).' }
        elseif ($can -and $class -eq 'Change' -and -not $w.ChangesAllowed) { $can = $false; $why = $w.Why + ' (override possible)' }
        $plan += New-Object PSObject -Property @{ Step = $s; Class = $class; Status = (Get-LastStatus $s); Available = $can; Why = $why }
    }
    $plan
}

# ============================================================== steps: confirmations
function Confirm-Change([string]$Step) {
    $bad = Get-PlanProblem
    if ($bad) { Bad $bad; return $false }
    $w = Get-Window
    if (-not $w.ChangesAllowed -and $Step -eq 'ExpandDisk') { Bad ($w.Why + ' Disk expansion is after hours only (the VM is shut down): no override.'); return $false }
    $overridden = $false
    if (-not $w.ChangesAllowed) {
        Warn $w.Why
        Warn 'Override only with your manager''s agreement. Type OVERRIDE to continue, anything else cancels.'
        if ((Read-Host ' >') -cne 'OVERRIDE') { Mute 'Cancelled.'; return $false }
        $r = Read-Host ' Reason (who approved, why; 10+ characters)'
        if (-not $r -or $r.Trim().Length -lt 10) { Bad 'Override refused: reason too short.'; return $false }
        Write-Event $Step 'Override' $r
        $overridden = $true
    }
    # The host name from the PLAN (not this host's): a copy on the wrong host is refused above, and the person
    # confirms which host the plan was built for.
    Warn "Type the plan's host name ($($Card.Host)) to run $Step, anything else cancels."
    if (-not (Test-PlanHost (Read-Host ' >') $env:COMPUTERNAME) -or -not (Test-PlanHost $Card.Host $env:COMPUTERNAME)) { Mute 'Cancelled.'; return $false }
    # The prompts above wait for a person: read the window again, it may have changed while they waited
    $w2 = Get-Window
    if (-not $w2.ChangesAllowed -and -not $overridden) { Bad ($w2.Why + ' The window closed while waiting: nothing was run.'); return $false }
    if (-not $w2.ChangesAllowed -and $Step -eq 'ExpandDisk') { Bad ($w2.Why + ' Nothing was run.'); return $false }
    $true
}

# ============================================================== steps: actions
function Invoke-Check([string]$Step) {
    $f = Get-Facts
    Show-Facts $f
    $status = 'Success'; $note = "$($f.OS) b$($f.Build), C: $($f.CFreeGB) GB free, reboot pending: $($f.PendingReboot)"
    if ($Step -eq 'Verify' -and $Card.ExpectedOs -and -not ($f.OS -like $Card.ExpectedOs)) { $status = 'Failed'; $note = "OS is '$($f.OS)', expected '$($Card.ExpectedOs)'" }
    Write-Event $Step $status $note
    if ($status -eq 'Success') { Good "$Step recorded: $note" } else { Bad "$Step FAILED: $note" }
}
function Invoke-Stage {
    $pb = Get-PlanProblem; if ($pb) { Bad $pb; return }
    if (-not $Card.Packages.Count) { Warn 'No packages in the plan.'; return }
    if (-not (Test-Path -LiteralPath $Card.TargetFolder)) { New-Item -ItemType Directory -Path $Card.TargetFolder -Force | Out-Null; Info "Created $($Card.TargetFolder)" }
    $bad = 0
    foreach ($p in (Get-PackageState)) {
        if ($p.State -eq 'Verified' -or ($p.State -eq 'Present' -and -not $p.Sha256)) { Good "  $($p.Name): $($p.State)"; continue }
        $src = ''
        if ($Card.Share) { $src = Join-Path $Card.Share $p.Rel }
        if ($src -and (Test-Path -LiteralPath $src)) {
            Info "  Copying $($p.Name) from the share..."
            try { Copy-Item -LiteralPath $src -Destination $p.File -Force }
            catch { Bad ('  Copy failed: ' + (Protect-Text $_.Exception.Message)); $bad++; continue }
            if ($p.Sha256 -and (Get-FileSha256 $p.File) -ne $p.Sha256.ToUpper()) { Bad "  $($p.Name): hash mismatch after copy - file deleted."; Remove-Item -LiteralPath $p.File -Force; $bad++ }
            else { Good "  $($p.Name): copied$(if ($p.Sha256) { ' and verified' })" }
        } else {
            Bad "  $($p.Name): missing in $($Card.TargetFolder) and the share is not reachable from this host."
            Warn '  Copy it via the RDP clipboard / RDM file transfer into the folder above, then run Stage again.'
            $bad++
        }
    }
    if ($bad) { Write-Event 'Stage' 'Failed' "$bad package(s) missing or invalid" } else { Write-Event 'Stage' 'Success' 'all packages present and verified' }
}
function Invoke-PreSqlSnapshotConfirm {
    $pb = Get-PlanProblem; if ($pb) { Bad $pb; return }
    if ($Card.AzureVm -eq 'Yes') { Warn 'Azure VM: take the snapshot from the laptop (vmm step -Step SnapPreSql).'; return }
    Info 'Take a snapshot/backup of this host in the platform console (vSphere, Hyper-V, backup tool).'
    Info "Name it $($env:COMPUTERNAME)_snap-PreSql_$((Get-Date).ToString('yyyyMMdd'))."
    Warn 'Type DONE only after the snapshot shows as completed.'
    if ((Read-Host ' >') -cne 'DONE') { Mute 'Not confirmed.'; return }
    Write-Event 'SnapPreSql' 'Success' 'operator confirmed snapshot/backup in the platform console'
    Good 'SnapPreSql recorded.'
}
function Invoke-Extend {
    if (-not (Confirm-Change 'ExpandDisk')) { return }
    $before = (Get-Facts).CTotalGB
    $tmp = Join-Path $WorkDir 'extend.txt'
    Initialize-WorkDir
    Set-Content -LiteralPath $tmp -Value @('rescan', 'select volume c', 'extend') -Encoding ASCII
    try { $out = & diskpart.exe /s $tmp 2>&1 | Out-String } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    $after = (Get-Facts).CTotalGB
    if ($after -gt $before) { Write-Event 'ExpandDisk' 'Success' "C: $before GB -> $after GB"; Good "C: extended: $before GB -> $after GB" }
    else {
        Write-Event 'ExpandDisk' 'Failed' 'C: did not grow (no unallocated space after C:, or a recovery partition is in the way)'
        Bad 'C: did not grow. Either the virtual disk was not enlarged yet, or a partition sits after C: (check diskmgmt.msc).'
        Mute (Protect-Text $out)
    }
}
function Invoke-Upgrade {
    if (-not (Confirm-Change 'Upgrade')) { return }
    if (-not $Card.UpgradeCommand) {
        Info 'Start setup from the staged files by hand now. Type STARTED once setup is running.'
        if ((Read-Host ' >') -ceq 'STARTED') { Write-Event 'Upgrade' 'Launched' 'started by operator' }
        return
    }
    Write-Event 'Upgrade' 'Launched' 'upgrade command started'
    Info 'Starting the upgrade command. The host will reboot during setup; run this agent again afterwards and choose Verify.'
    try { Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', $Card.UpgradeCommand -WorkingDirectory $Card.TargetFolder }
    catch { Write-Event 'Upgrade' 'Failed' $_.Exception.Message; Bad ('Could not start: ' + (Protect-Text $_.Exception.Message)) }
}

# ============================================================== steps: screens
function Show-Plan {
    $f = Get-Facts
    $plan = @(Get-Plan $f)
    $current = $null
    foreach ($p in $plan) { if (-not ($p.Status -match '^(Success|NotNeeded|Launched)')) { $current = $p.Step; break } }
    Info (' {0,-3} {1,-12} {2,-20} {3,-6} {4}' -f '', 'Step', 'Status', 'Now?', 'Why')
    $i = 1
    foreach ($p in $plan) {
        $mark = '   '; if ($p.Step -eq $current) { $mark = '>> ' }
        $now = 'no'; if ($p.Available) { $now = 'yes' }
        $col = 'Gray'
        if ($p.Status -match '^(Success|NotNeeded|Launched)') { $col = 'Green' } elseif ($p.Status -match '^(Failed|Blocked)') { $col = 'Red' } elseif (-not $p.Available) { $col = 'DarkGray' }
        Say (' {0}{1}. {2,-10} {3,-20} {4,-6} {5}' -f $mark, $i, $p.Step, $p.Status, $now, $p.Why) $col
        $i++
    }
    if ($current) { Info " Current step: $current. Steps below it are future steps." } else { Good ' All steps done. Export the result, then Finish.' }
    $plan
}
function Show-History {
    $ev = @(Read-Events)
    if (-not $ev.Count) { Mute ' Nothing logged on this host yet.'; return }
    Info (' {0,-21} {1,-12} {2,-10} {3}' -f 'UTC', 'Step', 'Status', 'Note')
    foreach ($e in $ev) {
        $c = 'Gray'; if ($e.Status -match 'Success|NotNeeded') { $c = 'Green' } elseif ($e.Status -match 'Failed') { $c = 'Red' } elseif ($e.Status -match 'Override') { $c = 'DarkYellow' }
        Say (' {0,-21} {1,-12} {2,-10} {3}' -f $e.At, $e.Step, $e.Status, $e.Note) $c
    }
    if ($Card.Steps.Count) {
        Info ' From the laptop (at export time)'
        foreach ($s in $StepNames) { if ($Card.Steps.ContainsKey($s)) { $p = $Card.Steps[$s] -split '\|', 3; Write-Host (' {0,-21} {1,-12} {2,-10} {3}' -f $p[1], $s, $p[0], $p[2]) } }
    }
}

function Invoke-RunMenu {
    $plan = @(Show-Plan)
    Write-Host ''
    $n = Read-Host ' Step number to run (Enter = back)'
    if (-not $n) { return }
    $idx = 0
    if (-not [int]::TryParse($n, [ref]$idx) -or $idx -lt 1 -or $idx -gt $plan.Count) { Bad ' Not a step number.'; return }
    $p = $plan[$idx - 1]
    if (-not $p.Available -and -not ($p.Why -like '*override possible*')) { Warn (' Not available: ' + $p.Why); return }
    switch ($p.Step) {
        'Precheck'    { Invoke-Check 'Precheck' }
        'Stage'       { Invoke-Stage }
        'SnapPreSql'  { Invoke-PreSqlSnapshotConfirm }
        'ExpandDisk'  { Invoke-Extend }
        'Upgrade'     { Invoke-Upgrade }
        'Verify'      { Invoke-Check 'Verify' }
    }
}
function Invoke-StepsMenu {
    while ($true) {
        Show-Header
        Write-UiSection 'Steps menu'
        Write-UiItem '1' 'Status' 'live facts for this host'
        Write-UiItem '2' 'Steps' 'current and future steps, and why each is or is not available'
        Write-UiItem '3' 'Run' 'run a step from here'
        Write-UiItem '4' 'History' 'what this program did on this host'
        Write-UiItem '5' 'Export' 'save the result file on the desktop again'
        Write-UiItem '6' 'Finish' 'end of maintenance: remove the extractor and its files from this host'
        Write-UiKeys @('C=copy screen', 'K=colours', 'Q=quit (keep files for the next session)')
        $k = Read-Host ' Choice'
        if ($k -match '^[cC]$') { [void](Copy-UiScreen); Pause-Agent; continue }
        if ($k -match '^[kK]$') { Show-UiColorMenu '' -NoSave; continue }
        Show-Header
        try {
            switch -Regex ($k) {
                '^1$' { Show-Facts (Get-Facts); Show-Inventory; Pause-Agent }
                '^2$' { [void](Show-Plan); Pause-Agent }
                '^3$' { Invoke-RunMenu; if ($Card.PublicKey) { Export-Result -Auto }; Pause-Agent }
                '^4$' { Show-History; Pause-Agent }
                '^5$' { Export-Result; Pause-Agent }
                '^6$' { if (Invoke-Finish) { return }; Pause-Agent }
                '^[qQ]$' { return }
            }
        } catch {
            # [SEC] Show the sanitized message only; no stack traces or paths with user names.
            Bad (' ERROR: ' + (Protect-Text $_.Exception.Message))
            try { Write-Event 'Agent' 'Error' $_.Exception.Message } catch { }
            Pause-Agent
        }
    }
}
# VMM-STEPS-END

# Steps run only when the block above is in this file AND the laptop built this extractor for steps.
$Script:StepsMode = ($Card.Mode -eq 'Steps') -and [bool](Get-Command Invoke-StepsMenu -ErrorAction SilentlyContinue)

# ============================================================== export (encrypted)
function Protect-Result([string]$Text) {
    # [SEC] Hybrid: random 64-byte key (AES-256 + HMAC-SHA256) wrapped with the laptop's RSA public key (OAEP).
    $plain = [Text.Encoding]::UTF8.GetBytes($Text)
    $keys = New-Object byte[] 64
    $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
    $rng.GetBytes($keys)
    $ek = New-Object byte[] 32; $mk = New-Object byte[] 32
    [Array]::Copy($keys, 0, $ek, 0, 32); [Array]::Copy($keys, 32, $mk, 0, 32)
    $aes = New-Aes
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
    try {
        $aes.KeySize = 256; $aes.BlockSize = 128
        $aes.Mode = [Security.Cryptography.CipherMode]::CBC; $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
        $aes.Key = $ek; $aes.GenerateIV()
        $ct = $aes.CreateEncryptor().TransformFinalBlock($plain, 0, $plain.Length)
        $rsa.PersistKeyInCsp = $false
        $rsa.FromXmlString($Card.PublicKey)
        $wrapped = $rsa.Encrypt($keys, $true)
        $ms = New-Object IO.MemoryStream
        $hdr = [Text.Encoding]::ASCII.GetBytes('VMM2')
        $ms.Write($hdr, 0, 4)
        # Length as two big-endian bytes with integer maths: -shr/-shl need PowerShell 3.0 (this file must parse on 2.0)
        $ms.WriteByte([byte]([Math]::Floor($wrapped.Length / 256) % 256)); $ms.WriteByte([byte]($wrapped.Length % 256))
        $ms.Write($wrapped, 0, $wrapped.Length)
        $ms.Write($aes.IV, 0, 16)
        $ms.Write($ct, 0, $ct.Length)
        $body = $ms.ToArray()
        $mac = Get-HmacSha256 $mk $body
        $all = New-Object byte[] ($body.Length + 32)
        [Array]::Copy($body, 0, $all, 0, $body.Length); [Array]::Copy($mac, 0, $all, $body.Length, 32)
        return ('VMM2|' + [Convert]::ToBase64String($all))
    } finally {
        [Array]::Clear($keys, 0, 64); [Array]::Clear($ek, 0, 32); [Array]::Clear($mk, 0, 32); [Array]::Clear($plain, 0, $plain.Length)
        $aes.Clear(); $rsa.Clear()
    }
}
function Save-ResultFile([string]$Line, [string]$Desktop) {
    # Result file on this user's desktop, one per host: VMM_<HOST>_<yyyyMMdd_HHmm>.vmm. The new file is written
    # first and the older ones are removed after: a write that fails (disk full, no access) keeps the last snapshot.
    $desk = $Desktop
    if (-not $desk) { $desk = [Environment]::GetFolderPath('Desktop') }
    if (-not $desk -or -not (Test-Path -LiteralPath $desk)) { $desk = Join-Path $env:USERPROFILE 'Desktop' }
    $file = Join-Path $desk ('VMM_' + $env:COMPUTERNAME + '_' + (Get-Date).ToString('yyyyMMdd_HHmm') + '.vmm')
    [IO.File]::WriteAllText($file, $Line, [Text.Encoding]::ASCII)
    foreach ($old in @(Get-ChildItem -LiteralPath $desk -Filter ('VMM_' + $env:COMPUTERNAME + '_*.vmm') -ErrorAction SilentlyContinue)) {
        if ($old.FullName -ne $file) { Remove-Item -LiteralPath $old.FullName -Force -ErrorAction SilentlyContinue }
    }
    $file
}
function Export-Result([switch]$Auto) {
    if ($Auto -and -not $Card.PublicKey) { Warn ' No laptop key in this file: nothing saved. Build the extractor on the laptop (vmm extractor).'; return }
    Info ' Reading this host (read-only)...'
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $Script:Problems = @()
    $f = Get-Facts
    $Script:LastFacts = $f
    $mode = 'Snapshot'; if ($Script:StepsMode) { $mode = 'Steps' }
    # One element per field: in a list ',' binds tighter than '+', so 'a=' + $x, 'b=' + $y would be ONE string
    # ("a=x b=y ...") and the laptop would reject the result (no valid host name). Each pair is in ( ).
    $lines = @(
        ('Name=' + $f.Name), ('DnsName=' + $f.DnsName), ('Fqdn=' + $f.Fqdn), ('OS=' + $f.OS), ('Lang=' + $f.Lang), ('Version=' + $f.Version), ('Build=' + $f.Build), ('SP=' + $f.SP),
        ('Manufacturer=' + $f.Manufacturer), ('Model=' + $f.Model), ('Platform=' + $f.Platform),
        ('CTotalGB=' + (Num $f.CTotalGB)), ('CFreeGB=' + (Num $f.CFreeGB)),
        ('PendingReboot=' + $(if ($f.PendingReboot) { 'Yes' } else { 'No' })), ('Sql=' + $f.Sql), ('SqlLang=' + $f.SqlLang), ('LastBoot=' + $f.LastBoot),
        ('TempExists=' + $f.TempExists), ('PSVersion=' + $f.PSVersion), ('Elevated=' + $(if ($f.Admin) { 'Yes' } else { 'No' })),
        ('ProductType=' + $f.ProductType), ('Mode=' + $mode), ('AgentVersion=' + $AgentVersion), ('ExportedAt=' + [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))
    )
    $Script:LastInv = @()
    try {
        foreach ($l in @(Get-InvProbe $Card.Services $Card.Agents ($Card.Licence -eq 'False') $f.Build)) {
            if ($l -like 'Problem=*') { $Script:Problems += (Protect-Text $l.Substring(8)) } else { $lines += $l; $Script:LastInv += $l }
        }
    } catch { Add-Problem 'Inventory columns' $_ }
    try { foreach ($p in (Get-PackageState)) { $lines += ('Package=' + $p.Name + '|' + $p.State) } } catch { Add-Problem 'Staged files' $_ }
    # The Windows error code (0xC1900101-0x4000D, 0x800F0922...) with where it was found; never the whole logs
    $Script:LastWinErr = $null
    try {
        $wd = 90; $ll = 0
        try { $wd = [int]"$($Card.WinErrorDays)" } catch { }
        try { $ll = [int]"$($Card.SetupLogLines)" } catch { }
        $Script:LastWinErr = Get-WinUpgradeError $wd $ll
        $lines += @(ConvertTo-WinErrorLines $Script:LastWinErr)
    } catch { Add-Problem 'Windows error codes' $_ }
    foreach ($e in (Read-Events)) { $lines += ('Event=' + $e.At + '|' + $e.Step + '|' + $e.Status + '|' + $e.Note) }
    foreach ($p in $Script:Problems) { $lines += ('Problem=' + $p) }
    $sw.Stop()
    $lines += ('Seconds=' + [int]$sw.Elapsed.TotalSeconds)
    $text = $lines -join "`n"
    if ($Card.PublicKey) {
        $out = Protect-Result $text
    } else {
        Warn 'This file has no laptop key: the result cannot be encrypted.'
        Warn 'Build the extractor on the laptop (vmm extractor) instead.'
        Warn 'Type PLAIN to produce an unencrypted line anyway (it carries host facts only), anything else cancels.'
        if ((Read-Host ' >') -cne 'PLAIN') { Mute 'Cancelled.'; return }
        $out = 'VMM1|' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text))
    }
    if ($Script:StepsMode) { try { Write-Event 'Export' 'Success' ('result exported (' + $out.Substring(0, 4) + ')') } catch { } }
    $file = $null
    try { $file = Save-ResultFile $out } catch { Warn (' Could not save the result file on the desktop: ' + (Protect-Text $_.Exception.Message)) }
    $Script:LastResultFile = $file
    $clip = $false
    if (-not $NoClipboard) { try { $out | & clip.exe; $clip = $true } catch { } }
    Write-Host ''
    Show-Facts $f
    if ($Script:LastWinErr) { Info ' Windows errors (upgrade, setup, servicing)'; Show-WinErrors $Script:LastWinErr }
    if ($Script:Problems.Count) {
        Warn (' {0} read(s) failed; the rest of the snapshot is complete:' -f $Script:Problems.Count)
        foreach ($p in $Script:Problems) { Warn ('   ' + $p) }
    }
    Write-Host ''
    if ($file) {
        Good (' SAVED ON THE DESKTOP: ' + [IO.Path]::GetFileName($file) + ('   ({0} s, encrypted)' -f [int]$sw.Elapsed.TotalSeconds))
        Write-Host ' Copy that file to your laptop''s Desktop or Downloads. The Manager imports it by itself.'
        if ($clip) { Mute ' Same text is on the clipboard (laptop: P on the host screen, or vmm collect).' }
    } elseif ($clip) { Good ' Result copied to the clipboard. On the laptop: P on the host screen, or vmm collect.' }
    else { Write-Host $out }
}

# ============================================================== finish
function Invoke-Finish([switch]$Force) {
    if (-not $Force) {
        Warn ' Deletes this extractor and its result files from this desktop, and clears the clipboard.'
        if ((Test-UnderTemp $WorkDir) -and (Test-Path -LiteralPath $WorkDir)) { Warn " Also removes $WorkDir (steps log)." }
        Warn ' Staged install files are NOT touched. Type FINISH to continue.'
        if ((Read-Host ' >') -cne 'FINISH') { Mute 'Cancelled.'; return $false }
    }
    $ok = $true
    if (-not (Test-UnderTemp $WorkDir)) { $ok = $false; Bad "Work folder $WorkDir is not under C:\Temp: left alone, check it by hand." }
    elseif (Test-Path -LiteralPath $WorkDir) {
        try { Remove-Item -LiteralPath $WorkDir -Recurse -Force; Good "Removed $WorkDir" }
        catch { $ok = $false; Bad ('Could not remove the work folder: ' + (Protect-Text $_.Exception.Message)) }
    }
    if (-not $NoClipboard) { try { & cmd.exe /c 'echo off | clip' } catch { } }
    $desk = [Environment]::GetFolderPath('Desktop')
    if ($desk) {
        foreach ($r in @(Get-ChildItem -LiteralPath $desk -Filter ('VMM_' + $env:COMPUTERNAME + '_*.vmm') -ErrorAction SilentlyContinue)) {
            # A result file that stays must be named: it holds this host's facts (encrypted)
            try { Remove-Item -LiteralPath $r.FullName -Force; Good ('Removed ' + $r.Name) }
            catch { $ok = $false; Bad ('Could not remove ' + $r.Name + ': ' + (Protect-Text $_.Exception.Message) + ' - delete it by hand.') }
        }
    }
    if ($Script:SelfPath -and (Test-Path -LiteralPath $Script:SelfPath)) {
        try { Remove-Item -LiteralPath $Script:SelfPath -Force; Good 'Removed the extractor file.' }
        catch { $ok = $false; Bad 'Could not remove the extractor file; delete it from the desktop by hand.' }
    }
    if ($ok) { Good 'Host clean. Close this window and the RDP session.' }
    $ok
}

# ============================================================== screens
function Show-Header {
    Clear-UiScreen
    $mode = 'snapshot (read-only)'; if ($Script:StepsMode) { $mode = 'steps' }
    Write-UiTitle ("VMM extractor $AgentVersion  |  $env:COMPUTERNAME  |  $mode") ((Get-Date).ToString('ddd yyyy-MM-dd HH:mm'))
    if ($Script:StepsMode) {
        $w = Get-Window
        if ($w.ChangesAllowed) { Good (' ' + $w.Why) } else { Warn (' ' + $w.Why) }
        if (-not (Test-Admin)) { Warn ' Not elevated: checks and staging only. For changes, run PowerShell as administrator.' }
        $pb = Get-PlanProblem
        if ($pb) { Bad (' CHANGE STEPS BLOCKED: ' + $pb) }
    }
    try {
        $wo = Get-Wmi 'Win32_OperatingSystem'
        $pf = New-Object PSObject -Property @{ OS = "$($wo.Caption)"; Build = "$($wo.BuildNumber)"; ProductType = "$($wo.ProductType)"; Platform = $Card.Platform }
        $pol = Get-Policy $pf
        if (-not $pol.Workable) { Warn (' POLICY: ' + $pol.Why) }
        foreach ($x in $pol.Warnings) { Bad (' WARN MANAGEMENT: ' + $x) }
    } catch { }
    if (-not $Card.PublicKey) { Warn ' No laptop key in this file: results cannot be encrypted. Build the extractor on the laptop (vmm extractor).' }
    Mute ' ---------------------------------------------------------------------------------------'
}
function Show-Facts($f) {
    Info ' This host'
    Write-Host ("  OS            {0} (build {1}, SP {2}, language {3})" -f $f.OS, $f.Build, $f.SP, $f.Lang)
    Write-Host ("  Platform      {0} ({1} / {2})" -f $f.Platform, $f.Manufacturer, $f.Model)
    if ($null -eq $f.CFreeGB) { Warn '  C:            not read' }
    else {
        $col = 'Green'; if ($f.CFreeGB -lt [double]::Parse($Card.OkGB, $Script:Inv)) { $col = 'DarkYellow' }; if ($f.CFreeGB -lt [double]::Parse($Card.CriticalGB, $Script:Inv)) { $col = 'Red' }
        Say ("  C:            {0} GB free of {1} GB" -f $f.CFreeGB, $f.CTotalGB) $col
    }
    if ($f.PendingReboot) { Warn '  Reboot        PENDING' } else { Write-Host '  Reboot        not pending' }
    Write-Host ("  SQL           {0}" -f $(if ($f.Sql) { $f.Sql } else { 'none' }))
    Write-Host ("  Last boot     {0} UTC   PowerShell {1}   Admin {2}" -f $f.LastBoot, $f.PSVersion, $f.Admin)
    $pk = @(); try { $pk = @(Get-PackageState) } catch { }
    if ($pk.Count) { Info ' Staged files'; foreach ($p in $pk) { $c = 'Red'; if ($p.State -eq 'Verified' -or $p.State -eq 'Present') { $c = 'Green' }; Say ("  {0,-24} {1}" -f $p.Name, $p.State) $c } }
}
function Show-Inventory {
    # Shows what the last snapshot read (no second read of the host)
    Info ' Inventory (in the result file)'
    $src = @($Script:LastInv)
    if (-not $src.Count) { $src = @(Get-InvProbe $Card.Services $Card.Agents ($Card.Licence -eq 'False') '') }
    foreach ($l in $src) {
        if ($l -notlike 'Inv.*') { continue }
        $i = $l.IndexOf('='); $k = $l.Substring(4, $i - 4); $v = $l.Substring($i + 1)
        $col = 'Gray'; if ($v -match '^(Not installed|No |Unlicensed|Unknown|WARN)') { $col = 'DarkYellow' } elseif ($v -match '^FAIL') { $col = 'Red' } elseif ($v -match '^OK') { $col = 'Green' }
        Say ('  {0,-18} {1}' -f $k, $v) $col
    }
}
function Pause-Agent { Write-Host ''; Read-Host ' Enter to continue' | Out-Null }

# ============================================================== main
# 32-bit PowerShell on 64-bit Windows (Windows PowerShell (x86), some remote tools): start again in the 64-bit one,
# same switches, so the 64-bit registry (SQL instances, installed agents) is read. Get-Facts reports it otherwise.
$native = Get-NativePowerShell
if ($native -and $Script:SelfPath) {
    $relaunch = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Script:SelfPath)
    foreach ($k in @($PSBoundParameters.Keys)) {
        $v = $PSBoundParameters[$k]
        if ($v -is [System.Management.Automation.SwitchParameter]) { if ($v.IsPresent) { $relaunch += ('-' + $k) } }
        else { $relaunch += ('-' + $k); $relaunch += "$v" }
    }
    Mute ' 32-bit PowerShell on 64-bit Windows: starting the 64-bit Windows PowerShell.'
    & $native $relaunch
    exit $LASTEXITCODE
}
try {
    if ($Finish) { if (-not (Invoke-Finish -Force)) { exit 1 }; return }
    if ($Extract) {
        $Script:LastResultFile = $null; Export-Result -Auto
        $code = Get-ExtractExitCode $Script:LastResultFile $Script:Problems.Count
        if ($code) { exit $code }
        return
    }

    # Snapshot straight away, so the result file is on the desktop before any key is pressed. Colours: -Theme /
    # -BackgroundRgb / -TextRgb or C:\Temp\VmmUi.txt (read only; the extractor never writes it). -ClearScreen Ask
    # asks after the snapshot is saved, so no key is needed before the result file exists.
    $cs = $ClearScreen; if ($cs -match '^(?i)a') { $cs = 'No' }
    Initialize-Ui $Theme $BackgroundRgb $TextRgb $cs 'C:\Temp\VmmUi.txt'
    Show-Header
    try { Export-Result -Auto } catch { Bad (' ERROR: ' + (Protect-Text $_.Exception.Message)) }
    if ($ClearScreen -match '^(?i)a' -and (Test-UiConsole)) {
        $a = ''; try { $a = "$(Read-Host ' Clear the screen for each view from now on? (Y = yes, Enter or N = no)')".Trim() } catch { }
        $Script:UiClear = ($a -match '^(?i)y')
    }
    if ($Script:StepsMode) { Pause-Agent; Invoke-StepsMenu; return }

    while ($true) {
        Write-Host ''
        Write-UiKeys @('Enter=close (the result file stays)', 'I=inventory columns', 'R=read again', 'C=copy screen', 'K=colours', 'F=finish (delete this file and its results)')
        $k = Read-Host ' Choice'
        try {
            switch -Regex ($k) {
                '^[iI]$' { Show-Inventory }
                '^[cC]$' { [void](Copy-UiScreen) }
                '^[kK]$' { Show-UiColorMenu '' -NoSave; Show-Header }
                '^[rR]$' { Show-Header; Export-Result -Auto }
                '^[fF]$' { if (Invoke-Finish) { return } }
                default  { return }
            }
        } catch { Bad (' ERROR: ' + (Protect-Text $_.Exception.Message)) }
    }
} catch {
    Bad (' ERROR: ' + (Protect-Text $_.Exception.Message))
    if (-not $Extract -and -not $Finish) { Wait-BeforeClose }
    exit 1
} finally {
    Restore-UiConsole
}
