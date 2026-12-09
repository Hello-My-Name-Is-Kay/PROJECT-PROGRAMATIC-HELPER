function ConvertFrom-VmmRgb {
    # Colour text -> @{ R; G; B; Console }. Accepts #RRGGBB, RRGGBB, #RGB, 'R,G,B', 'R G B', 'R;G;B' and rgb(R,G,B).
    # Console = the nearest of the 16 console colours. Throws a specific error for anything else.
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $t = $Text.Trim()
    $r = $null
    if ($t -match '^#?([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})$') {
        $r = @([Convert]::ToInt32($Matches[1], 16), [Convert]::ToInt32($Matches[2], 16), [Convert]::ToInt32($Matches[3], 16))
    } elseif ($t -match '^#([0-9A-Fa-f])([0-9A-Fa-f])([0-9A-Fa-f])$') {
        $r = @(([Convert]::ToInt32($Matches[1], 16) * 17), ([Convert]::ToInt32($Matches[2], 16) * 17), ([Convert]::ToInt32($Matches[3], 16) * 17))
    } elseif ($t -match '^(?i)(?:rgb\s*\()?\s*(\d{1,3})\s*[,; ]\s*(\d{1,3})\s*[,; ]\s*(\d{1,3})\s*\)?$') {
        $r = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3])
        if (@($r | Where-Object { $_ -gt 255 }).Count) { $r = $null }
    }
    if (-not $r) {
        throw (New-VmmErrorRecord -Activity "Not a colour: '$Text'." -Cause 'A colour is three numbers 0-255 (red, green, blue) or a hex code.' `
            -Fix "Write it as #1E3A5F, 1E3A5F, '30,58,95' or rgb(30,58,95). Presets: vmm colors -List" -Category InvalidArgument -ErrorId 'VmmRgb')
    }
    # Nearest console colour (the Windows 10 console's default palette)
    $pal = @{ Black = @(12, 12, 12); DarkBlue = @(0, 55, 218); DarkGreen = @(19, 161, 14); DarkCyan = @(58, 150, 221); DarkRed = @(197, 15, 31)
              DarkMagenta = @(136, 23, 152); DarkYellow = @(193, 156, 0); Gray = @(204, 204, 204); DarkGray = @(118, 118, 118); Blue = @(59, 120, 255)
              Green = @(22, 198, 12); Cyan = @(97, 214, 214); Red = @(231, 72, 86); Magenta = @(180, 0, 158); Yellow = @(249, 241, 165); White = @(242, 242, 242) }
    $best = 'Gray'; $bd = [double]::MaxValue
    foreach ($k in $pal.Keys) {
        $p = $pal[$k]; $d = [math]::Pow($r[0] - $p[0], 2) + [math]::Pow($r[1] - $p[1], 2) + [math]::Pow($r[2] - $p[2], 2)
        if ($d -lt $bd) { $bd = $d; $best = $k }
    }
    @{ R = $r[0]; G = $r[1]; B = $r[2]; Console = [ConsoleColor]$best }
}
