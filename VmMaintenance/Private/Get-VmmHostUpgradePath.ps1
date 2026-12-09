function Get-VmmHostUpgradePath {
    # Upgrade path for ONE host from its last snapshot (Extractor result, fleet check or RDP collector): where
    # Windows and SQL Server are now, what blocks the way to the target OS, and the ordered steps with the exact
    # file and language for each. Read-only and offline: the data is Get-VmmSqlOsMatrix; the CU name comes from
    # the dbatools build list only when dbatools is installed and -NoBuildList is not given.
    # Order of the steps (smooth path, no unsupported state in between):
    #   1 run the snapshot        when nothing was read yet
    #   2 warn management         Server 2008 (not R2) / physical, until the notice is recorded (vmm policy -Notice)
    #   3 SQL blocker             a SQL version Microsoft does not support on the target OS: SQL upgrade/migration first
    #   4 restart                 pending reboot (blocks the SP and the OS setup)
    #   5 SQL service pack        before the first OS hop, up to the level every hop OS needs (the last SP)
    #   5b Windows 11 readiness   clients: Windows 10 2004+, TPM 2.0, UEFI + Secure Boot, CPU (Inv.Win11Ready)
    #   6 Windows in-place hop(s) ISO in the OS install language, same edition, one hop at a time; servers stop at
    #                             every milestone (Policy.ServerMilestones, default 2019) on the way to 2025
    #   6b edition change         clients on Windows 11 that are not Enterprise yet (key / subscription activation)
    #   7 SQL latest CU           after the last hop (language-neutral file, vmm fetch downloads it)
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Record, [switch]$NoBuildList)
    $m = Get-VmmSqlOsMatrix
    $c = $Record.Check
    $pol = Get-VmmHostPolicy -Record $Record
    $steps = New-Object System.Collections.Generic.List[object]
    $add = {
        param($Kind, $Action, $File = '', $Lang = '', $Kb = '', $Link = '', $Note = '', [switch]$Blocking)
        $steps.Add([pscustomobject]@{ N = $steps.Count + 1; Kind = $Kind; Action = $Action; File = $File; Lang = $Lang; Kb = $Kb; Link = $Link; Note = $Note; Blocking = [bool]$Blocking })
    }
    $wfNext = Get-VmmNextStep -Record $Record
    $wfAll = @(Get-VmmWorkflowDefinition)
    $workflow = if ($wfNext) { "next workflow step $($wfNext.Order)/$($wfAll.Count) $($wfNext.Name)" } else { 'workflow finished' }
    $res = [pscustomobject]@{
        Host = $Record.Name; Platform = $Record.Platform; OS = ''; OsKey = ''; OsLang = ''; Policy = $pol.Scope; Warnings = @($pol.Warnings)
        Workflow = $workflow; Path = ''; Sql = @(); Steps = @(); NextStep = ''; CheckedAt = $(if ($c) { "$($c.CheckedAt)" } else { '' })
    }
    if (-not $c -or -not $c.OS) {
        & $add 'Snapshot' 'Read the host first: vmm snapshot, or run the Extractor on it and import the result (vmm inbox).' -Blocking
        $res.Steps = $steps.ToArray(); $res.NextStep = $steps[0].Action; return $res
    }
    $res.OS = ConvertTo-VmmOsName $c.OS
    $route = Get-VmmHostOsRoute -Record $Record -Policy $pol -Matrix $m
    $res.OsKey = $route.OsKey
    $pt = Get-VmmPolicyTarget
    $osLang = if ($c.PSObject.Properties['Lang'] -and $c.Lang) { "$($c.Lang)" } else { '' }
    $res.OsLang = $osLang
    $osSqlLang = if ($osLang) { ConvertTo-VmmSqlLanguage $osLang } else { '' }
    $tKey = $route.TargetKey

    # Windows hops toward the target (none when at/above the target, excluded client OS, or unknown)
    $hops = @($route.Hops)
    $reach = $route.Reach
    $res.Path = (@($res.OsKey) + $hops | Where-Object { $_ } | ForEach-Object { $m.Os[$_].Name -replace '^Windows Server ', '' }) -join ' -> '

    # SQL instances with their level against every hop OS
    $useBuildList = -not $NoBuildList -and [bool](Get-Command Get-DbaBuild -ErrorAction SilentlyContinue)
    $inst = foreach ($i in @(Get-VmmSqlInstance -Record $Record)) {
        $lvl = ConvertTo-VmmSqlLevel -Build $i.PatchLevel -Matrix $m
        $row = if ($lvl) { $m.Sql[$lvl.Key] } else { $null }
        $arch = if ($i.Edition -match '32-bit') { 'x86' } else { 'x64' }
        $cu = ''
        if ($useBuildList -and $lvl) { try { $cu = "$(@(Get-DbaBuild -Build $lvl.Build -EnableException)[0].CULevel)" } catch { } }
        $need = -1; $badOn = ''; $maxOs = $res.OsKey
        foreach ($h in $hops) {
            if (-not $row -or -not $row.MinSp.ContainsKey($h)) { if (-not $badOn) { $badOn = $h } ; continue }
            if ($badOn) { continue }   # hops after a blocked one do not count: Windows stops there until SQL moves
            $maxOs = $h
            if ($row.MinSp[$h] -gt $need) { $need = $row.MinSp[$h] }
        }
        [pscustomobject]@{
            Instance = $i.Instance; Product = $(if ($lvl) { $lvl.Name } else { 'unknown' }); Level = $(if ($lvl) { $lvl.Level } else { '' }); Cu = $cu
            Build = $(if ($lvl) { $lvl.Build } else { $i.PatchLevel }); Edition = ($i.Edition -replace '\s*\(32-bit\)', ''); Arch = $arch
            Lang = $i.Lang; LangFrom = $i.LangFrom; Sp = $(if ($lvl) { $lvl.Sp } else { 0 }); NeedSp = $need; BlockedOn = $badOn; MaxOs = $maxOs
            Known = [bool]($lvl -and $lvl.Known); Row = $row
        }
    }
    $inst = @($inst)
    $res.Sql = @($inst | Select-Object Instance, Product, Level, Cu, Build, Edition, Arch, Lang, LangFrom)

    # 1-2: policy
    if ($pol.Scope -eq 'ClientOs') { & $add 'None' "No change: $($pol.Why)" }
    elseif ($pol.Scope -eq 'NewerThanTarget') { & $add 'None' "No Windows change: $($pol.Why)" }
    $notified = $Record.PSObject.Properties['PolicyNotice'] -and $Record.PolicyNotice
    if ($pol.Warnings -and -not $notified) {
        & $add 'Management' "Warn management before any change and record it (vmm policy -Notice): $($pol.Warnings -join ' ')" -Blocking
    }
    if ($pol.Scope -eq 'ClientOs') { $res.Steps = $steps.ToArray(); $res.NextStep = $steps[0].Action; return $res }

    # 3: SQL that cannot live on the next OS (or an unknown version). When SQL only blocks a LATER hop (SQL 2016 on
    # 2012 R2: fine on 2019, not on 2025), the SQL upgrade step goes right before that hop (6), not here.
    $lateBlock = @{}
    foreach ($s in $inst) {
        if (-not $s.Known) {
            & $add 'Blocker' "$($s.Instance): SQL version $($s.Build) is not in the vmm table. Check it by hand before any Windows change." -Note 'Add the version to SqlMatrix settings or report it on GitHub (vmm issue).' -Blocking
        } elseif ($s.BlockedOn) {
            $maxName = if ($s.MaxOs) { $m.Os[$s.MaxOs].Name } else { 'the current OS' }
            $msg = "{0}: {1} is not supported on {2}. Upgrade or migrate SQL Server first (a separate change, warn management). With this SQL, Windows can go up to {3}." -f $s.Instance, $s.Product, $m.Os[$s.BlockedOn].Name, $maxName
            if ($s.MaxOs -eq $res.OsKey) { & $add 'Blocker' $msg -Link $m.Sources[0].Url -Blocking }
            else { if (-not $lateBlock.ContainsKey($s.BlockedOn)) { $lateBlock[$s.BlockedOn] = @() }; $lateBlock[$s.BlockedOn] += $msg }
        }
    }
    if (-not $reach -and $pol.Scope -eq 'InScope') {
        $stuck = if ($hops.Count) { $m.Os[$hops[-1]].Name } else { $res.OS }
        & $add 'Blocker' "No supported in-place path from '$stuck' to $(if ($m.Os.Contains($tKey)) { $m.Os[$tKey].Name } else { $tKey }) in the vmm table: plan it by hand (rebuild or migration)." -Link $m.Sources[1].Url -Blocking
    }
    # Windows 11: Windows 10 2004 (build 19041) or later, and the hardware (TPM 2.0, UEFI + Secure Boot, CPU on Microsoft's list)
    $toW11 = $hops -contains 'W11'
    if ($toW11) {
        $b = 0; [void][int]::TryParse("$($c.Build)", [ref]$b)
        if ($res.OsKey -eq 'W10' -and $b -gt 0 -and $b -lt $m.Os['W10'].MinBuildUp) {
            & $add 'Prereq' "Update Windows 10 to version 22H2 first (build $b now): Windows 11 setup needs Windows 10 2004 (build 19041) or later with the September 2021 update." -Link $m.Sources[4].Url -Blocking
        }
        $ready = if ($c.PSObject.Properties['Inv'] -and $c.Inv -and $c.Inv.PSObject.Properties['Win11Ready']) { "$($c.Inv.Win11Ready)" } else { '' }
        if ($ready -like 'No*') {
            & $add 'Blocker' "Windows 11 hardware check failed: $ready. Fix it before the upgrade (Azure: Gen2 VM with Trusted Launch = vTPM + Secure Boot; physical: firmware settings or replace the device)." -Link $m.Sources[4].Url -Blocking
        } elseif ($ready -like 'Check*') {
            & $add 'Check' "Windows 11 hardware partly read: $ready. Confirm by hand (tpm.msc, msinfo32, PC Health Check) before the upgrade." -Link $m.Sources[4].Url
        } elseif (-not $ready) {
            & $add 'Check' 'Windows 11 hardware not read yet (TPM 2.0, UEFI + Secure Boot, CPU): run the snapshot with the 2.25.0 Extractor or later.' -Link $m.Sources[4].Url
        }
        if ($Record.Platform -eq 'Azure') {
            & $add 'Check' 'Azure VM: Windows 11 needs a Generation 2 VM with Trusted Launch (vTPM and Secure Boot on), and Windows client licences that allow Azure (Windows Enterprise E3/E5 or Microsoft 365 per user).' -Link 'https://learn.microsoft.com/en-us/azure/virtual-machines/trusted-launch'
        }
    }

    # 4: pending reboot
    if ("$($c.PendingReboot)" -eq 'Yes') { & $add 'Restart' 'Restart the host first: a pending reboot makes the SQL service pack and Windows setup fail.' -Blocking }

    # 5: SQL service pack before the first hop (or, at the target, the last SP to stay serviceable)
    # A hop is blocked from the first hop some SQL instance cannot run on (an unknown SQL version blocks them all):
    # with SQL 2012 on 2008 R2 the hops to 2012 R2 and 2019 go ahead, the one to 2025 waits for the SQL upgrade.
    $blockIx = $hops.Count
    foreach ($s in $inst) {
        if (-not $s.Known) { $blockIx = 0 }
        elseif ($s.BlockedOn) { $ix = [array]::IndexOf([object[]]$hops, $s.BlockedOn); if ($ix -ge 0 -and $ix -lt $blockIx) { $blockIx = $ix } }
    }
    foreach ($s in $inst) {
        if (-not $s.Known -or -not $s.Row.LastSp) { continue }
        if ($s.BlockedOn -and $s.MaxOs -eq $res.OsKey) { continue }   # no hop it can follow: the SQL change comes first
        $sp = $s.Row.LastSp
        $why = $null
        $upTo = if ($s.BlockedOn) { $s.MaxOs } elseif ($hops.Count) { $hops[-1] } else { '' }
        if ($upTo -and $s.NeedSp -gt $s.Sp) { $why = "required before the Windows upgrade: $($m.Os[$upTo].Name) needs SP$($s.NeedSp) or later (now $($s.Level))" }
        elseif ($s.Sp -lt $sp.Sp) { $why = "last service pack, needed for the latest CU and for support (now $($s.Level))" }
        if (-not $why) { continue }
        $lang = if ($s.Lang) { $s.Lang } else { 'ENU' }
        $note = "Language $lang from $($s.LangFrom)."
        if ($osSqlLang -and $lang -ne $osSqlLang) { $note += " The OS language is $osSqlLang ($osLang): the service pack must match the SQL install language ($lang), not the OS." }
        & $add 'SqlServicePack' ("{0}: install {1} SP{2} ({3}) - {4}." -f $s.Instance, $s.Product, $sp.Sp, $sp.Kb, $why) `
            -File ($sp.File -f $s.Arch, $lang) -Lang $lang -Kb $sp.Kb -Link ("https://support.microsoft.com/help/{0}" -f ($sp.Kb -replace '^KB', '')) -Note $note -Blocking:($hops.Count -gt 0)
    }

    # 6: Windows hops (only when SQL does not block)
    $prev = $res.OsKey
    for ($hi = 0; $hi -lt $hops.Count; $hi++) {
        $h = $hops[$hi]
        $sqlBlocked = $hi -ge $blockIx
        foreach ($msg in @($lateBlock[$h])) { if ($msg) { & $add 'SqlUpgrade' "Before the hop to $($m.Os[$h].Name): $msg" -Link $m.Sources[0].Url -Blocking } }
        $ver = ConvertTo-VmmOsMediaVersion $h
        $file = if ($osLang) { ConvertTo-VmmOsMediaVersion $h -Lang $osLang } else { '' }
        $note = 'Same language and edition as the installed OS (Microsoft does not support a language change in place).'
        if ($pt.Milestones -contains $h) { $note += " $($m.Os[$h].Name) is a roadmap milestone: Verify it and keep it running before the next hop." }
        if ($m.Os[$prev].Legacy) { $note += " $($m.Os[$prev].Name) is not in Microsoft's current upgrade table (older guidance): warn management; a rebuild can be the better path." }
        $stage = "$(Get-VmmSetting 'Staging.OsMediaVersion' -Default 'Auto')".ToUpper()
        if ($stage -ne 'AUTO' -and $stage -ne "$ver".ToUpper()) { $note += " Stage copies the $stage image (Staging.OsMediaVersion): copy this ISO by hand for this hop, or set Staging.OsMediaVersion to Auto." }
        if (-not $osLang) { $note = 'OS install language not read: run the snapshot again. No ISO is picked without it (no fallback).' }
        $act = "In-place upgrade $($m.Os[$prev].Name) -> $($m.Os[$h].Name)$(if ($sqlBlocked) { ' (after the SQL blocker above is solved)' })."
        & $add 'WindowsUpgrade' $act -File $file -Lang $osLang -Link $m.Sources[1].Url -Note $note -Blocking:($sqlBlocked -or -not $osLang)
        $prev = $h
    }

    # 6b: Windows 11 edition (Enterprise): an edition change, not a reinstall
    $finalKey = if ($hops.Count) { $hops[-1] } else { $res.OsKey }
    if ($pol.Kind -eq 'Client' -and $finalKey -eq $tKey -and $pt.ClientEdition -and $pol.Scope -in 'InScope', 'ClientOsOrdered' -and $res.OS -notlike "*$($pt.ClientEdition)*") {
        & $add 'EditionChange' ("Change the edition to Windows {0} {1}$(if ($hops.Count) { ' after the upgrade' }): {1} product key (KMS/MAK) or subscription activation (Microsoft Entra / Microsoft 365). No reinstall, apps and data stay." -f ($tKey.Substring(1)), $pt.ClientEdition) `
            -Link 'https://learn.microsoft.com/en-us/windows/deployment/upgrade/windows-edition-upgrades'
    }

    # 7: SQL latest CU after the last hop (or now, at the target)
    foreach ($s in $inst) {
        if (-not $s.Known -or $s.BlockedOn) { continue }
        $kb = ''; $file = ''
        if ($useBuildList -and -not $hops.Count) {
            try { $p = Get-VmmSqlUpdatePlan -Build $s.Build; $cuStep = @($p.Steps | Where-Object Kind -eq 'CU')[-1]; if ($cuStep) { $kb = $cuStep.Kb } elseif ($p.Target -eq $p.Current) { continue } } catch { }
        }
        $after = if ($hops.Count) { "after the last Windows hop ($($m.Os[$hops[-1]].Name))" } else { 'now' }
        $base = if ($s.Row.LastSp) { "$($s.Product) SP$($s.Row.LastSp.Sp)" } else { $s.Product }
        & $add 'SqlCumulativeUpdate' ("{0}: latest cumulative or security update (CU/GDR) for {1}, {2}." -f $s.Instance, $base, $after) `
            -Kb $kb -Lang 'neutral' -Link $(if ($kb) { "https://www.catalog.update.microsoft.com/Search.aspx?q=$kb" } else { $m.Sources[3].Url + [uri]::EscapeDataString($base + ' cumulative update') }) `
            -Note 'CU files are language-neutral. vmm fetch downloads it once into the share cache and copies it to the host folder.'
    }
    if (-not $steps.Count) { & $add 'None' $(if ($pol.Scope -eq 'AtTarget') { "Nothing to do: $($pol.Why) SQL is current." } else { 'Nothing to do.' }) }
    $res.Steps = $steps.ToArray()
    $first = @($steps | Where-Object { $_.Kind -ne 'None' })[0]
    if (-not $first) { $first = $steps[0] }
    $res.NextStep = "$($first.Action)$(if ($first.File) { " File: $($first.File)" })"
    $res
}
