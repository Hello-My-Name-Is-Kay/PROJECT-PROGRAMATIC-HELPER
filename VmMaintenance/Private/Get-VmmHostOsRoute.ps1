function Get-VmmHostOsRoute {
    # Where one host's Windows goes under the policy, without the SQL part (Get-VmmHostUpgradePath adds that):
    #   OsKey (now), TargetKey (goal), Hops (in-place hops in order, Get-VmmOsHops), Next (first hop key or ''),
    #   NextName, NextMedia (ISO version on the share: 2019, 2012R2, 11...), Reach ($false = no supported way).
    # Uses the last check (the OS now), so after a hop the route starts from the new OS.
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Record, $Policy, $Matrix)
    if (-not $Matrix) { $Matrix = Get-VmmSqlOsMatrix }
    if (-not $Policy) { $Policy = Get-VmmHostPolicy -Record $Record }
    $t = Get-VmmPolicyTarget
    $c = $Record.Check
    $res = [pscustomobject]@{ OsKey = ''; TargetKey = ''; Hops = @(); Next = ''; NextName = ''; NextMedia = ''; Reach = $true; Kind = $Policy.Kind }
    if (-not $c -or -not $c.OS) { return $res }
    $res.OsKey = ConvertTo-VmmOsKey -Caption $c.OS -Build $c.Build
    $res.TargetKey = if ($Policy.Kind -eq 'Client') { $t.ClientKey } else { $t.ServerKey }
    if ($Policy.Scope -notin 'InScope', 'Unknown', 'ClientOsOrdered' -or -not $res.OsKey -or -not $Matrix.Os.Contains($res.OsKey)) { return $res }
    $ms = if ($Policy.Kind -eq 'Client') { @() } else { $t.Milestones }
    $h = Get-VmmOsHops -From $res.OsKey -Target $res.TargetKey -Milestones $ms -Matrix $Matrix
    $res.Hops = @($h.Hops); $res.Reach = $h.Reach
    if ($res.Hops.Count) {
        $res.Next = $res.Hops[0]; $res.NextName = $Matrix.Os[$res.Next].Name
        $res.NextMedia = ConvertTo-VmmOsMediaVersion $res.Next
    }
    $res
}
