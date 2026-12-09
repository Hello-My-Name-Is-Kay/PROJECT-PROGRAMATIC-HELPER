function Get-VmmHostPolicy {
    # Fleet OS policy for one host (config section Policy, read by Get-VmmPolicyTarget). Since 2026-12-09:
    #   - servers (Windows Server 2008 and later): goal Windows Server 2025, through the 2019 milestone
    #     (2008 -> 2012 -> 2016 -> 2019 -> 2025; vmm path shows the hops)
    #   - clients Windows 8 / 8.1 / 10: goal Windows 11 Enterprise (a Windows 11 of another edition only changes edition)
    #   - other clients (Windows 7, Vista, XP): not touched unless the host carries an order (Set-VmmHostOrder)
    #   - newer than the goal (a later year or build) is never downgraded
    #   - management is warned about Windows Server 2008 (not R2) and about physical machines
    # Scope: Unknown (no check yet) | InScope | AtTarget | NewerThanTarget | ClientOs (excluded) | ClientOsOrdered
    # Kind: Server | Client | '' (unknown). Target: the goal OS name for this host.
    # The OS before the upgrade (Baseline) decides the scope, so an upgraded host stays InScope until Verify.
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Record)
    $t       = Get-VmmPolicyTarget
    $warnOs  = @(Get-VmmSetting 'Policy.WarnOs' -Default @('*Server 2008*'))
    $okOs    = @(Get-VmmSetting 'Policy.WarnOsExcept' -Default @('*2008 R2*'))
    $warnPhy = [bool](Get-VmmSetting 'Policy.WarnPhysical' -Default $true)

    $os = if ($Record.Baseline -and $Record.Baseline.OS) { "$($Record.Baseline.OS)" } elseif ($Record.Check -and $Record.Check.OS) { "$($Record.Check.OS)" } else { '' }
    $os = ConvertTo-VmmOsName $os   # (R)/(TM) signs: Server 2008 (not R2) captions carry them
    $build = if ($Record.Baseline -and $Record.Baseline.OS) { "$($Record.Baseline.Build)" } elseif ($Record.Check) { "$($Record.Check.Build)" } else { '' }
    $like = { param($v, $pats) foreach ($p in $pats) { if ($p -and $v -like $p) { return $true } }; $false }
    $ordered = $Record.PSObject.Properties['Order'] -and $Record.Order -and -not $Record.Order.Cleared

    $scope = 'InScope'; $kind = ''; $target = ''; $why = ''
    if (-not $os) { $scope = 'Unknown'; $why = 'OS not known yet: run Precheck (read-only).' }
    elseif ($os -notlike '*Server*') {
        $kind = 'Client'; $target = $t.ClientName
        $edOk = (-not $t.ClientEdition) -or $os -like "*$($t.ClientEdition)*"
        if ((& $like $os $t.ClientExcluded) -or -not (& $like $os $t.ClientInScope)) {
            if ($ordered) { $scope = 'ClientOsOrdered'; $why = "Client OS ($os) - in scope by order: $($Record.Order.Reason)" }
            else { $scope = 'ClientOs'; $why = "Client OS ($os) is outside the policy (Windows 8 / 8.1 / 10 -> $target): not touched without orders (vmm order -HostName $($Record.Name) -Reason '...')." }
        }
        elseif ($os -like $t.ClientTarget -and $edOk) { $scope = 'AtTarget'; $why = "Already on the target OS ($os): nothing to upgrade." }
        elseif ($os -like $t.ClientTarget) { $why = "Change the edition to $($t.ClientEdition) ($os now): product key or subscription activation, no reinstall." }
        else { $why = "Upgrade to $target (client policy)." }
    }
    else {
        $kind = 'Server'; $target = $t.ServerName
        $why = "Upgrade to $target$(if ($t.Milestones.Count) { " (milestone $(($t.Milestones | ForEach-Object { $_ -replace 'R2$', ' R2' }) -join ', ') on the way)" })."
        if ($os -like $t.ServerTarget) { $scope = 'AtTarget'; $why = "Already on the target OS ($os): nothing to upgrade." }
        elseif (Test-VmmNewerOs -Caption $os -Build $build -Target $t.ServerTarget) { $scope = 'NewerThanTarget'; $why = "Newer than the target ($os): never downgraded." }
    }

    $warn = @()
    if ($os -and (& $like $os $warnOs) -and -not (& $like $os $okOs)) {
        $warn += "Windows Server 2008 (not R2): $os. Warn management: no in-place path in Microsoft's current tables (older guidance: 2008 SP2 x64 -> 2012 -> 2016 -> 2019 -> 2025, or a rebuild)."
    }
    if ($warnPhy -and $Record.Platform -eq 'Physical') {
        $warn += 'Physical machine: warn management. No Azure snapshot or disk resize; rollback depends on the backup tool and on-site access.'
    }
    [pscustomobject]@{
        Scope    = $scope
        Workable = $scope -in 'Unknown', 'InScope', 'ClientOsOrdered'
        Why      = $why
        Warnings = $warn
        Os       = $os
        Kind     = $kind
        Target   = $target
    }
}
