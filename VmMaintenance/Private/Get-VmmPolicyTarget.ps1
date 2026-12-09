function Get-VmmPolicyTarget {
    # The fleet OS policy settings in one place (config section Policy), with the defaults of the 2026-12-09 policy:
    #   servers (2008 and later)        -> Windows Server 2025, stopping at every milestone on the way (2019)
    #   clients (Windows 8 / 8.1 / 10)  -> Windows 11 Enterprise (Windows 11 Pro etc. = edition change only)
    #   other clients (7, Vista, XP)    -> not touched without orders (vmm order)
    # Key names changed in 2.25.0 (ServerTargetOs, ClientExcludedOs...): an old config with TargetOs '*Server 2019*'
    # and ClientOs '*Windows 10*' would silently keep the old policy, so the old keys are not read; OldKeys lists
    # the ones still in the config so 'vmm policy' and the doctor can say so.
    [CmdletBinding()]
    param()
    $srv = "$(Get-VmmSetting 'Policy.ServerTargetOs' -Default '*Server 2025*')"
    $sKey = if ($srv -match '(20\d\d)( R2)?') { "$($Matches[1])$(if ($Matches[2]) { 'R2' })" } else { '2025' }
    $ms = @(Get-VmmSetting 'Policy.ServerMilestones' -Default @('2019') | ForEach-Object { "$_".ToUpper() -replace '\s', '' } | Where-Object { $_ })
    $cli = "$(Get-VmmSetting 'Policy.ClientTargetOs' -Default '*Windows 11*')"
    $cKey = if ($cli -match 'Windows (\d+)(\.1)?') { "W$($Matches[1])$(if ($Matches[2]) { '1' })" } else { 'W11' }
    $old = @(foreach ($k in 'TargetOs', 'ClientOs', 'NewerOs') {
        $v = Get-VmmSetting "Policy.$k" -Default $null
        if ($null -ne $v) { "Policy.$k" }
    })
    [pscustomobject]@{
        ServerTarget  = $srv
        ServerKey     = $sKey
        ServerName    = "Windows Server $($sKey -replace 'R2$', ' R2')"
        Milestones    = $ms
        ClientTarget  = $cli
        ClientKey     = $cKey
        ClientEdition = "$(Get-VmmSetting 'Policy.ClientEdition' -Default 'Enterprise')"
        ClientName    = "Windows $($cKey.Substring(1) -replace '^81$', '8.1') $(Get-VmmSetting 'Policy.ClientEdition' -Default 'Enterprise')".Trim()
        ClientInScope = @(Get-VmmSetting 'Policy.ClientUpgradeOs' -Default @('*Windows 8*', '*Windows 10*', '*Windows 11*'))
        ClientExcluded = @(Get-VmmSetting 'Policy.ClientExcludedOs' -Default @('*Windows 7*', '*Windows Vista*', '*Windows XP*'))
        OldKeys       = $old
    }
}
