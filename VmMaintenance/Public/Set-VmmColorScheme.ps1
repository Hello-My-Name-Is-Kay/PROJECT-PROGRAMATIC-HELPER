function Set-VmmColorScheme {
    <#
    .SYNOPSIS
        Console UI colours: pick a preset, or set the background and text colour by RGB code. Saved in your config.
    .DESCRIPTION
        Presets: Iceberg (default), Midnight, Graphite, Forest, Amber, HighContrast, Light. -Background / -Text take
        #RRGGBB, RRGGBB, 'R,G,B' or rgb(R,G,B) and override the preset's background / text (hints and the key bar are
        mixed from them). A text/background contrast below 4.5 gets a warning; below 2 (hard to read) is refused
        unless -Force. -Reset clears both overrides; picking a preset clears them too unless given in the same call. Saved as UI.Theme, UI.BackgroundRgb, UI.TextRgb; applied at once.
        Green / orange / red stay for statuses.
    .EXAMPLE
        vmm colors -List
    .EXAMPLE
        vmm colors -Preset Graphite
    .EXAMPLE
        vmm colors -Background '#101820' -Text '230,230,230'
    .EXAMPLE
        vmm colors -Reset
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Preset, [string]$Background, [string]$Text, [switch]$Reset, [switch]$List, [switch]$Force)
    if ($List -or -not ($Preset -or $Background -or $Text -or $Reset)) {
        $th = Get-VmmTheme
        $all = Get-VmmColorPreset
        foreach ($k in $all.Keys) { Write-VmmLog ('{0} {1,-13} {2}' -f $(if ($k -eq $th.Name) { '*' } else { ' ' }), $k, $all[$k].About) -Level $(if ($k -eq $th.Name) { 'Success' } else { 'Plain' }) }
        Show-VmmColorPreview
        $bg = Get-VmmSetting 'UI.BackgroundRgb' -Default ''; $fg = Get-VmmSetting 'UI.TextRgb' -Default ''
        Write-VmmLog ("Now: {0}{1}{2} | text/background contrast {3}:1" -f $th.Name, $(if ($bg) { " | background $bg" }), $(if ($fg) { " | text $fg" }), $th.Contrast) -Level Info
        if ($th.Problem) { Write-VmmLog $th.Problem -Level Warn }
        return
    }
    if ($Preset) {
        $p = $null; foreach ($k in (Get-VmmColorPreset).Keys) { if ($k -eq $Preset) { $p = $k } }
        if (-not $p) { throw (New-VmmErrorRecord -Activity "Unknown colour preset '$Preset'." -Fix "Use one of: $((Get-VmmColorPreset).Keys -join ', ')" -Category InvalidArgument -ErrorId 'VmmColorPreset') }
        $Preset = $p
    }
    # Validate before anything is saved
    $bgC = if ($Background) { ConvertFrom-VmmRgb -Text $Background } else { $null }
    $fgC = if ($Text) { ConvertFrom-VmmRgb -Text $Text } else { $null }
    $base = Get-VmmColorPreset -Name $(if ($Preset) { $Preset } else { (Get-VmmTheme).Name })
    $curBg = "$(Get-VmmSetting 'UI.BackgroundRgb' -Default '')"; $curFg = "$(Get-VmmSetting 'UI.TextRgb' -Default '')"
    $effBg = if ($bgC) { $bgC } elseif (-not $Reset -and -not $Preset -and $curBg) { ConvertFrom-VmmRgb -Text $curBg } else { $base.Bg }
    $effFg = if ($fgC) { $fgC } elseif (-not $Reset -and -not $Preset -and $curFg) { ConvertFrom-VmmRgb -Text $curFg } else { $base.Text }
    $ratio = Get-VmmContrastRatio -A $effFg -B $effBg
    if ($ratio -lt 2 -and -not $Force) {
        throw (New-VmmErrorRecord -Activity "Refused: text and background are too close (contrast $ratio`:1)." -Cause 'Below 2:1 the text is hard or impossible to read.' `
            -Fix 'Pick colours further apart (4.5:1 or more reads well), or add -Force.' -Category InvalidArgument -ErrorId 'VmmColorContrast')
    }
    if (-not $PSCmdlet.ShouldProcess($script:VmmConfigPath, 'save UI colours')) { return }
    # A preset (or -Reset) clears your RGB overrides unless you give new ones in the same call
    if ($Preset) { Set-VmmSetting -Name 'UI.Theme' -Value $Preset 6>$null }
    if (($Preset -or $Reset) -and -not $Background -and $curBg) { Set-VmmSetting -Name 'UI.BackgroundRgb' -Value '' 6>$null }
    if (($Preset -or $Reset) -and -not $Text -and $curFg) { Set-VmmSetting -Name 'UI.TextRgb' -Value '' 6>$null }
    if ($bgC) { Set-VmmSetting -Name 'UI.BackgroundRgb' -Value ('#{0:X2}{1:X2}{2:X2}' -f $bgC.R, $bgC.G, $bgC.B) 6>$null }
    if ($fgC) { Set-VmmSetting -Name 'UI.TextRgb' -Value ('#{0:X2}{1:X2}{2:X2}' -f $fgC.R, $fgC.G, $fgC.B) 6>$null }
    $th = Get-VmmTheme -Refresh
    Set-VmmConsoleBackground
    if ($ratio -lt 4.5) { Write-VmmLog "Contrast $ratio`:1 is low (4.5:1 reads well): long text may be tiring to read." -Level Warn }
    Write-VmmLog ("Colours: {0}{1} (contrast {2}:1){3}" -f $th.Name, $(if ($th.Custom) { ' with your RGB overrides' }), $th.Contrast, $(if (-not $th.TrueColor) { ' - 24-bit colour is off here: the nearest console colours are used' })) -Level Success
    Show-VmmColorPreview -Only Current
}
