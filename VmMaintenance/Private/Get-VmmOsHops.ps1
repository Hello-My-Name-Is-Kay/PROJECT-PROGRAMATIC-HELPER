function Get-VmmOsHops {
    # In-place hops from one OS key to the target key (Get-VmmSqlOsMatrix keys), following the roadmap:
    #   - only upgrades Microsoft supports (matrix Up), one at a time
    #   - every milestone between the start and the target is a stop (Policy.ServerMilestones, default 2019)
    #   - otherwise the biggest supported jump that does not pass the next stop
    # 2008 -> 2025 with milestone 2019: 2012, 2016, 2019, 2025 (2012 cannot go straight to 2019).
    # Returns Hops (keys, start excluded) and Reach ($false = no supported way, plan a rebuild or migration).
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$From, [Parameter(Mandatory)][string]$Target, [string[]]$Milestones = @(), $Matrix)
    if (-not $Matrix) { $Matrix = Get-VmmSqlOsMatrix }
    $keys = @($Matrix.Os.Keys)
    if ($keys -notcontains $From -or $keys -notcontains $Target -or $Matrix.Os[$From].Kind -ne $Matrix.Os[$Target].Kind) {
        return [pscustomobject]@{ Hops = @(); Reach = ($From -eq $Target) }
    }
    $ix = @{}; for ($i = 0; $i -lt $keys.Count; $i++) { $ix[$keys[$i]] = $i }
    $hops = @(); $cur = $From; $guard = 0
    while ($cur -ne $Target -and $guard -lt 10) {
        $guard++
        if ($ix[$cur] -gt $ix[$Target]) { break }
        $stop = $Target
        foreach ($m in @($Milestones | Where-Object { $_ -and $ix.ContainsKey($_) -and $Matrix.Os[$_].Kind -eq $Matrix.Os[$Target].Kind } | Sort-Object { $ix[$_] })) {
            if ($ix[$m] -gt $ix[$cur] -and $ix[$m] -lt $ix[$Target]) { $stop = $m; break }
        }
        $up = @($Matrix.Os[$cur].Up | Where-Object { $ix.ContainsKey($_) -and $ix[$_] -le $ix[$stop] })
        if (-not $up.Count) { break }
        $next = if ($up -contains $stop) { $stop } else { @($up | Sort-Object { $ix[$_] })[-1] }
        $hops += $next; $cur = $next
    }
    [pscustomobject]@{ Hops = $hops; Reach = ($cur -eq $Target) }
}
