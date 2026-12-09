function Get-VmmColorPreset {
    # Colour presets for the console UI (UI.Theme). Every preset sets every role; green / orange / red stay for
    # statuses only. Console = the nearest of the 16 console colours, used without 24-bit colour.
    # -Name: one preset (unknown name = $null); no name: all, in menu order.
    [CmdletBinding()]
    param([string]$Name)
    $c = { param($r, $g, $b, $console) @{ R = $r; G = $g; B = $b; Console = [ConsoleColor]$console } }
    $p = [ordered]@{
        Iceberg = @{ About = 'Deep iceberg blue (default): blue-black background, ice text'
            Bg = & $c 4 16 27 'Black'; Text = & $c 196 214 229 'Gray'; Strong = & $c 238 247 255 'White'; Muted = & $c 98 128 153 'DarkGray'
            Accent = & $c 124 188 232 'Cyan'; AccentBg = & $c 24 92 138 'DarkBlue'; BarBg = & $c 10 38 58 'DarkBlue'
            Ok = & $c 63 185 80 'Green'; Warn = & $c 227 136 45 'DarkYellow'; Fail = & $c 229 83 75 'Red' }
        Midnight = @{ About = 'Midnight violet: near-black background, soft lilac accents'
            Bg = & $c 12 12 22 'Black'; Text = & $c 205 205 222 'Gray'; Strong = & $c 255 255 255 'White'; Muted = & $c 112 112 140 'DarkGray'
            Accent = & $c 165 150 255 'Magenta'; AccentBg = & $c 64 52 140 'DarkMagenta'; BarBg = & $c 28 26 52 'DarkMagenta'
            Ok = & $c 80 200 120 'Green'; Warn = & $c 240 160 60 'DarkYellow'; Fail = & $c 240 90 100 'Red' }
        Graphite = @{ About = 'Graphite: neutral grey, no tint'
            Bg = & $c 24 24 24 'Black'; Text = & $c 214 214 214 'Gray'; Strong = & $c 250 250 250 'White'; Muted = & $c 128 128 128 'DarkGray'
            Accent = & $c 150 200 240 'Cyan'; AccentBg = & $c 70 70 70 'DarkGray'; BarBg = & $c 42 42 42 'DarkGray'
            Ok = & $c 80 190 100 'Green'; Warn = & $c 230 150 60 'DarkYellow'; Fail = & $c 235 90 80 'Red' }
        Forest = @{ About = 'Forest: dark green background, mint accents'
            Bg = & $c 8 22 14 'Black'; Text = & $c 202 226 208 'Gray'; Strong = & $c 240 255 244 'White'; Muted = & $c 104 142 114 'DarkGray'
            Accent = & $c 120 214 156 'Green'; AccentBg = & $c 28 92 56 'DarkGreen'; BarBg = & $c 14 44 26 'DarkGreen'
            Ok = & $c 90 210 110 'Green'; Warn = & $c 235 160 60 'DarkYellow'; Fail = & $c 235 90 80 'Red' }
        Amber = @{ About = 'Amber: retro terminal, amber text on brown-black'
            Bg = & $c 18 12 4 'Black'; Text = & $c 255 196 110 'Yellow'; Strong = & $c 255 232 180 'White'; Muted = & $c 156 116 56 'DarkYellow'
            Accent = & $c 255 176 48 'Yellow'; AccentBg = & $c 112 70 10 'DarkYellow'; BarBg = & $c 46 30 8 'DarkYellow'
            Ok = & $c 120 210 90 'Green'; Warn = & $c 255 110 40 'Magenta'; Fail = & $c 255 70 70 'Red' }
        HighContrast = @{ About = 'High contrast: white on black, bright statuses'
            Bg = & $c 0 0 0 'Black'; Text = & $c 255 255 255 'White'; Strong = & $c 255 255 255 'White'; Muted = & $c 192 192 192 'Gray'
            Accent = & $c 0 255 255 'Cyan'; AccentBg = & $c 0 0 170 'DarkBlue'; BarBg = & $c 48 48 48 'DarkGray'
            Ok = & $c 0 255 0 'Green'; Warn = & $c 255 255 0 'Yellow'; Fail = & $c 255 64 64 'Red' }
        Light = @{ About = 'Light: dark text on a light grey background (24-bit colour consoles)'
            Bg = & $c 246 248 250 'White'; Text = & $c 36 41 47 'Black'; Strong = & $c 255 255 255 'White'; Muted = & $c 101 109 118 'DarkGray'
            Accent = & $c 9 105 218 'DarkBlue'; AccentBg = & $c 9 105 218 'DarkBlue'; BarBg = & $c 216 222 228 'Gray'
            Ok = & $c 26 127 55 'DarkGreen'; Warn = & $c 154 103 0 'DarkYellow'; Fail = & $c 207 34 46 'DarkRed' }
    }
    if ($Name) {
        foreach ($k in $p.Keys) { if ($k -eq $Name) { return $p[$k] } }
        return $null
    }
    $p
}
