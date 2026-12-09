function Set-VmmConsoleBackground {
    # Theme background for the console UI: redefines the console's "black" (palette entry 0) to the theme's Bg
    # colour and its default text colour (palette entry 7, Gray) to the theme's Text colour while vmm runs, so cleared
    # areas, prompts, tables and plain output follow the chosen colours (also a light theme). -Restore puts the
    # terminal's own palette back. Only with 24-bit colour (VT) and UI.DeepBackground (default on).
    [CmdletBinding(SupportsShouldProcess)]
    param([switch]$Restore)
    $th = Get-VmmTheme
    if (-not $th.TrueColor -or $th.Plain) { return }
    if (-not (Get-VmmSetting 'UI.DeepBackground' -Default $true)) { return }
    if (-not $PSCmdlet.ShouldProcess('console palette entries 0 and 7', $(if ($Restore) { 'restore' } else { 'set' }))) { return }
    $e = [char]27
    if ($Restore) { Write-Host "${e}]104${e}\" -NoNewline; return }
    $b = $th.Roles.Bg; $t = $th.Roles.Text
    Write-Host ("${e}]4;0;rgb:{0:x2}/{1:x2}/{2:x2}${e}\" -f $b.R, $b.G, $b.B) -NoNewline
    Write-Host ("${e}]4;7;rgb:{0:x2}/{1:x2}/{2:x2}${e}\" -f $t.R, $t.G, $t.B) -NoNewline
}
