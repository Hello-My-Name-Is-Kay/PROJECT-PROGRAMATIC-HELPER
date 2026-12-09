function Get-VmmExpectedOs {
    # Caption pattern Verify expects after this host's in-place upgrade: Upgrade.ExpectedOs when set, else the first
    # hop from the OS recorded before the upgrade (Baseline, else the last check): 2016 -> '*Windows Server 2019*',
    # 2019 -> '*Windows Server 2025*', Windows 10 -> '*Windows 11*'. '' when nothing is known (Verify then only
    # warns when the build did not change).
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Record)
    $fixed = "$(Get-VmmSetting 'Upgrade.ExpectedOs' -Default '')"
    if ($fixed) { return $fixed }
    $src = if ($Record.Baseline -and $Record.Baseline.OS) { $Record.Baseline } elseif ($Record.Check -and $Record.Check.OS) { $Record.Check } else { $null }
    if (-not $src) { return '' }
    $m = Get-VmmSqlOsMatrix
    $pol = Get-VmmHostPolicy -Record $Record
    $t = Get-VmmPolicyTarget
    $key = ConvertTo-VmmOsKey -Caption $src.OS -Build $src.Build
    if (-not $key -or -not $m.Os.Contains($key)) { return '' }
    $target = if ($m.Os[$key].Kind -eq 'Client') { $t.ClientKey } else { $t.ServerKey }
    $ms = if ($m.Os[$key].Kind -eq 'Client') { @() } else { $t.Milestones }
    if ($pol.Scope -eq 'AtTarget' -or $key -eq $target) { return "*$($m.Os[$key].Name)*" }
    $h = Get-VmmOsHops -From $key -Target $target -Milestones $ms -Matrix $m
    if (-not $h.Hops.Count) { return '' }
    "*$($m.Os[$h.Hops[0]].Name)*"
}
