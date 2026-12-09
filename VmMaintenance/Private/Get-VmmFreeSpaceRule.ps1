function Get-VmmFreeSpaceRule {
    # Free space on C: before an upgrade (Kay, 2026-12-09: at least 50 GB). Policy.MinFreeGB (default 50) is the floor;
    # Lansweeper.CriticalGB / OkGB can only raise it: Critical = below max(CriticalGB, MinFreeGB) (upgrade blocked,
    # ExpandDisk first), Ok = max(OkGB, MinFreeGB) or more. With the defaults both are 50.
    [CmdletBinding()]
    param()
    $min = [double](Get-VmmSetting 'Policy.MinFreeGB' -Default 50)
    if ($min -lt 1) { $min = 50 }
    $crit = [double](Get-VmmSetting 'Lansweeper.CriticalGB' -Default 50)
    $ok = [double](Get-VmmSetting 'Lansweeper.OkGB' -Default 50)
    if ($crit -lt $min) { $crit = $min }
    if ($ok -lt $crit) { $ok = $crit }
    [pscustomobject]@{ MinGB = $min; CriticalGB = $crit; OkGB = $ok }
}
