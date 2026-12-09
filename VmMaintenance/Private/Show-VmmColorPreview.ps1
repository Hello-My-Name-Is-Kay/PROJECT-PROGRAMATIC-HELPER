function Show-VmmColorPreview {
    # Swatches of every preset (or one role set) in 24-bit colour: background, text, accent bar, statuses. Without
    # 24-bit colour it lists the values. Writes escape sequences itself (no console colour switches).
    [CmdletBinding()]
    param([string]$Only)
    $e = [char]27
    $true24 = (Get-VmmTheme).TrueColor
    $sw = {
        param($fg, $bg, [string]$t)
        if ($true24) { "${e}[38;2;$($fg.R);$($fg.G);$($fg.B)m${e}[48;2;$($bg.R);$($bg.G);$($bg.B)m$t${e}[0m" } else { $t }
    }
    $sets = [ordered]@{}
    if ($Only -eq 'Current') { $sets['Current'] = (Get-VmmTheme).Roles }
    else { $all = Get-VmmColorPreset; foreach ($k in $all.Keys) { if (-not $Only -or $Only -eq $k) { $sets[$k] = $all[$k] } } }
    foreach ($k in $sets.Keys) {
        $r = $sets[$k]
        $line = ' ' + $k.PadRight(13) +
                (& $sw $r.Text $r.Bg ' Text on background ') + (& $sw $r.Muted $r.Bg ' hint ') +
                (& $sw $r.Strong $r.AccentBg ' Selected row ') + (& $sw $r.Text $r.BarBg ' Key bar ') +
                (& $sw $r.Ok $r.Bg ' OK ') + (& $sw $r.Warn $r.Bg ' WARN ') + (& $sw $r.Fail $r.Bg ' FAIL ')
        Write-Host $line
        if (-not $true24) { Write-Host ('   Bg {0},{1},{2}  Text {3},{4},{5}  (24-bit colour is off: the console shows the nearest of its 16 colours)' -f $r.Bg.R, $r.Bg.G, $r.Bg.B, $r.Text.R, $r.Text.G, $r.Text.B) }
    }
}
