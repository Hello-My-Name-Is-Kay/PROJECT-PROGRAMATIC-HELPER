function Get-VmmTheme {
    # The one place colours are decided. A preset (UI.Theme, default Iceberg = deep iceberg blue) sets every role
    # (Get-VmmColorPreset); UI.BackgroundRgb and UI.TextRgb override the background and the text colour (#RRGGBB or
    # 'R,G,B'), and Muted / BarBg are then mixed from them so hints and the key bar stay readable. Green / orange /
    # red are for statuses only.
    #   TrueColor = 24-bit escape sequences (Windows Terminal, Windows 10+ console); else the 16 console
    #   colours in Console. Plain = no colour at all (--no-color).
    # UI.TrueColor: 'Auto' (default: try, fall back), $true, $false.
    [CmdletBinding()]
    param([switch]$Refresh)
    if ($script:VmmThemeCache -and -not $Refresh) { return $script:VmmThemeCache }
    $name = 'Iceberg'; $bgTxt = ''; $fgTxt = ''
    try { $name = "$(Get-VmmSetting 'UI.Theme' -Default 'Iceberg')"; $bgTxt = "$(Get-VmmSetting 'UI.BackgroundRgb' -Default '')"; $fgTxt = "$(Get-VmmSetting 'UI.TextRgb' -Default '')" } catch { }
    $preset = Get-VmmColorPreset -Name $name
    $problem = ''
    if (-not $preset) { $problem = "UI.Theme '$name' is not a preset: Iceberg used."; $name = 'Iceberg'; $preset = Get-VmmColorPreset -Name 'Iceberg' }
    $roles = @{}
    foreach ($k in 'Bg', 'Text', 'Strong', 'Muted', 'Accent', 'AccentBg', 'BarBg', 'Ok', 'Warn', 'Fail') { $roles[$k] = $preset[$k].Clone() }
    $mix = {
        param($a, $b, [double]$f)
        $m = @{ R = [int][math]::Round($a.R + ($b.R - $a.R) * $f); G = [int][math]::Round($a.G + ($b.G - $a.G) * $f); B = [int][math]::Round($a.B + ($b.B - $a.B) * $f) }
        $m.Console = (ConvertFrom-VmmRgb -Text ('{0},{1},{2}' -f $m.R, $m.G, $m.B)).Console
        $m
    }
    $custom = $false
    if ($bgTxt.Trim()) { try { $roles.Bg = ConvertFrom-VmmRgb -Text $bgTxt; $custom = $true } catch { $problem = "UI.BackgroundRgb '$bgTxt' is not a colour: preset background used." } }
    if ($fgTxt.Trim()) { try { $roles.Text = ConvertFrom-VmmRgb -Text $fgTxt; $custom = $true } catch { $problem = "UI.TextRgb '$fgTxt' is not a colour: preset text colour used." } }
    if ($custom) {
        $roles.Muted = & $mix $roles.Text $roles.Bg 0.45
        $roles.BarBg = & $mix $roles.Bg $roles.AccentBg 0.45
    }
    $plain = [bool]($script:VmmFlags -and $script:VmmFlags.NoColor)
    $want = 'Auto'
    try { $want = Get-VmmSetting 'UI.TrueColor' -Default 'Auto' } catch { }
    $true24 = $false
    if (-not $plain -and "$want" -ne 'False' -and $Host.Name -eq 'ConsoleHost') {
        if ($env:WT_SESSION -or "$want" -eq 'True') { $true24 = $true }
        else {
            try {
                if (-not ('VmmConsoleInput' -as [type])) {
                    Add-Type -TypeDefinition (Get-Content -LiteralPath (Join-Path $script:ModuleRoot 'Resources\VmmConsoleInput.cs') -Raw) -Language CSharp -ErrorAction Stop
                }
                $true24 = [bool][VmmConsoleInput]::EnableVt()
            } catch { $true24 = $false }
        }
    }
    $script:VmmThemeCache = @{ Roles = $roles; TrueColor = $true24; Plain = $plain; Name = $name; Custom = $custom; Problem = $problem
                               Contrast = (Get-VmmContrastRatio -A $roles.Text -B $roles.Bg) }
    $script:VmmThemeCache
}
