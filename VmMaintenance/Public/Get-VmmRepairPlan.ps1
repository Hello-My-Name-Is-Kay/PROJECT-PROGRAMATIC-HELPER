function Get-VmmRepairPlan {
    <#
    .SYNOPSIS
        Repair plan for one host after a failed upgrade: which repair tools to run, in which order, and whether each
        may run now. Built from the host's last result (Windows error case, free space, pending restart, agents).
    .DESCRIPTION
        Read-only tools first (logs, SetupDiag, readiness, filter drivers, agents, health), then the after-hours
        fixes (pause/uninstall agents, DISM, sfc, delete $WINDOWS.~BT/~WS, restart, compatibility scan, upgrade with
        Dynamic Update disabled). Steps that do not apply are left out (no agents found, enough space...).
    .EXAMPLE
        vmm repair-plan -HostName srv01
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$HostName, [switch]$PassThru)
    $rec = Get-VmmHostRecord -Store (Read-VmmStore) -Name $HostName
    $w = Get-VmmTimeWindow
    $pol = Get-VmmHostPolicy -Record $rec
    $c = $rec.Check
    $case = $null
    if ($c -and $c.PSObject.Properties['WinErrorCases']) { $case = @($c.WinErrorCases | Where-Object { $_ -and $_.Kind -eq 'Upgrade' } | Sort-Object Id)[0] }
    $root = if ($case) { "$($case.RootCode)" } else { '' }
    $all = "$root $(if ($case) { @($case.Codes) -join ' ' })"
    $free = if ($c -and "$($c.CFreeGB)" -match '^\d') { [double]$c.CFreeGB } else { $null }
    $agents = @()
    if ($c -and $c.PSObject.Properties['Agents'] -and $c.Agents) { $agents = @($c.Agents.PSObject.Properties | ForEach-Object { $_.Name }) }
    $steps = New-Object System.Collections.Generic.List[object]
    $add = {
        param($Tool, $Class, $Why)
        $steps.Add([pscustomobject]@{ Order = $steps.Count + 1; Tool = $Tool; Class = $Class; Why = $Why
                                      AllowedNow = ($Class -eq 'ReadOnly' -or ($w.ChangesAllowed -and $pol.Workable)) })
    }
    & $add 'Logs -CopyLogs' 'ReadOnly' 'Setup logs of the failed attempt: the driver, service or file named around the error; keep a copy before any cleanup'
    & $add 'SetupDiag' 'ReadOnly' 'Microsoft''s rule match for the failure (stage SetupDiag.exe into C:\Temp first)'
    $minGB = (Get-VmmFreeSpaceRule).CriticalGB
    & $add 'Check' 'ReadOnly' $(if ($null -ne $free -and $free -lt $minGB) { "C: has $free GB free: below the $minGB GB policy minimum. Extend the disk (ExpandDisk step, after hours) or free space first" } else { 'Free space, pending restart, setup leftovers, local ISO' })
    & $add 'Filters' 'ReadOnly' 'Third-party file system filters (antivirus, backup, encryption) block SAFE_OS and second-boot phases'
    & $add 'Agents' 'ReadOnly' $(if ($agents.Count) { "Known agents on this host: $($agents -join ', '): which to pause or uninstall" } else { 'Antivirus / EDR / backup agents and their uninstall commands' })
    & $add 'Health' 'ReadOnly' 'Is the component store or a system file damaged (decides Dism / Sfc)'
    if ($all -match '(?i)-0x0*3000D') { & $add 'Profile fix (by hand)' 'Change' 'Root 0x3000D: remove the stale user profile named in the case report (vmm winerror -HostName x -Interactive)' }
    & $add 'Uninstall (or pause the agents)' 'Change' 'Only the agents Filters/Agents flagged, with their owner''s OK; reinstall after the upgrade'
    & $add 'Dism' 'Change' 'Repair the component store (when Health found damage, or before a retry after a SAFE_OS failure)'
    & $add 'Sfc' 'Change' 'Repair system files after Dism'
    & $add 'SetupClean' 'Change' 'Delete $WINDOWS.~BT and $WINDOWS.~WS of the failed attempt, then restart'
    & $add 'Upgrade -ScanOnly' 'Change' 'Compatibility scan from the local ISO, Dynamic Update disabled (0xC1900210 = no issues)'
    & $add 'Upgrade' 'Change' 'Run setup again from the local ISO with /DynamicUpdate Disable; snapshot first'
    $out = [pscustomobject]@{ Host = $rec.Name; Case = $(if ($case) { "case $($case.Id) $root" } else { 'no upgrade case in the last result' }); Policy = $pol.Why; Workable = $pol.Workable; Steps = $steps.ToArray() }
    if ($PassThru) { return $out }
    Write-VmmLog "Repair plan for $($rec.Name): $($out.Case)" -Level Info
    if ($case -and $case.Why) { Write-VmmLog "  Why: $($case.Why)" -Level Muted }
    if (-not $pol.Workable) { Write-VmmLog "  POLICY: $($pol.Why) Change steps stay locked." -Level Warn }
    foreach ($s in $out.Steps) {
        $when = if ($s.Class -eq 'ReadOnly') { 'any time' } elseif ($s.AllowedNow) { 'now' } else { 'after hours' }
        Write-VmmLog ('  {0,2}. {1,-30} {2,-11} {3}' -f $s.Order, $s.Tool, $when, $s.Why) -Level $(if ($s.AllowedNow) { 'Plain' } else { 'Muted' })
    }
    Write-VmmLog 'Run them on the host (C:\Temp\VmmRepair\VmmRepair.ps1, menu) or from here: vmm repair -HostName x -Tool <name>. Copy the script: vmm repair-script -HostName x' -Level Muted
}
