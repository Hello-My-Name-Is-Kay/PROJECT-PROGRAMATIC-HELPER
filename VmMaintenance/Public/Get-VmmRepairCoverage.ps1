function Get-VmmRepairCoverage {
    <#
    .SYNOPSIS
        The usual upgrade-failure checklist (Panther/Rollback logs, SetupDiag, upgrade path, AV/EDR/backup/filter
        drivers, disk space, DISM, sfc, $WINDOWS.~BT/~WS, local ISO, Dynamic Update, setupact/setuperr analysis):
        what vmm covered before 2.24.0 and what covers it now.
    .EXAMPLE
        vmm repair-coverage
    .EXAMPLE
        Get-VmmRepairCoverage -PassThru | Export-Csv coverage.csv -NoTypeInformation
    #>
    [CmdletBinding()]
    param([switch]$PassThru)
    $c = {
        param($Item, $Before, $Where, $Now)
        [pscustomobject]@{ Item = $Item; Before = $Before; WhereBefore = $Where; Now = $Now }
    }
    $rows = @(
        & $c 'Error 0x8007001F-0x20006 (SAFE_OS / REPLICATE_OC)' 'Partial' 'Phase and operation decoded; 0x8007001F research only for the 0x3000D profile case' 'Own research entry with the fix steps in the case report (Extractor, Fallback, VmmWinErrorScan)'
        & $c 'Review Panther and Rollback logs' 'Partial' 'Error-code lines from setuperr/setupact (~BT Panther, Rollback, Windows\Panther, NewOs) and CBS.log' 'VmmRepair Logs: every log location with age, last errors, CompatData blocks, setupmem.dmp; -CopyLogs'
        & $c 'Run SetupDiag' 'Partial' 'Reads SetupDiag results (registry, event 1001 WinSetupDiag02) if someone ran it' 'VmmRepair SetupDiag runs SetupDiag.exe staged in C:\Temp and shows the matching rule'
        & $c 'Verify upgrade path compatibility' 'Covered' 'vmm path / path-report (OS hops, SQL support matrix), OS policy (client OS, Server 2008)' 'Same, plus VmmRepair Upgrade -ScanOnly (setup /Compat ScanOnly)'
        & $c 'Remove / uninstall AV, EDR, backup, filter drivers' 'Partial' 'Agent health (Qualys, CrowdStrike, Zabbix, Ivanti, Lansweeper); oemNN.inf deep-dive; advice text' 'VmmRepair Filters (fltmc, altitude kind, vendor), Agents (services + uninstall command), Uninstall (after hours)'
        & $c 'Check disk space' 'Covered' 'C: free in every snapshot/check, disk expand workflow, 0x80070070 research' 'Same, plus VmmRepair Check (50 GB policy minimum, setup leftovers sizes)'
        & $c 'DISM /RestoreHealth' 'Missing' 'Advice text only' 'VmmRepair Health (CheckHealth/ScanHealth, read-only) and Dism (after hours)'
        & $c 'sfc /scannow' 'Missing' 'Advice text only' 'VmmRepair Health (sfc /verifyonly) and Sfc (after hours, CBS.log [SR] summary)'
        & $c 'Clean $WINDOWS.~BT and $WINDOWS.~WS' 'Missing' '~BT named in advice; ~WS not at all' 'VmmRepair Check (sizes) and SetupClean (after hours; refused while setup runs or a restart is pending)'
        & $c 'Use local ISO media' 'Covered' 'Staging copies the ISO into C:\Temp, vmm mount/guide' 'Same, plus VmmRepair Upgrade mounts the ISO from C:\Temp and picks the matching image index'
        & $c 'Retry with Dynamic Update disabled' 'Partial' 'Only in the Fallback command list; Upgrade.CommandLine empty by default' 'VmmRepair Upgrade (/DynamicUpdate Disable); config example command line has it'
        & $c 'Analyze setupact/setuperr for the blocking driver, service or file' 'Partial' 'Drivers (oemNN.inf, .sys) and files checked since 2.23.0; services not named' 'VmmRepair Logs lists drivers, services and files named in error lines, most frequent first'
    )
    if ($PassThru) { return $rows }
    foreach ($r in $rows) {
        $l = '{0,-8} {1}' -f $r.Before.ToUpper(), $r.Item
        Write-VmmColor $l -Role $(switch ($r.Before) { 'Covered' { 'Ok' } 'Partial' { 'Warn' } default { 'Fail' } }); Add-VmmLogEntry -Text $l -Level Info
        Write-VmmLog ("         before 2.24.0: $($r.WhereBefore)") -Level Muted
        Write-VmmLog ("         now:           $($r.Now)") -Level Info
    }
    $n = @($rows | Group-Object Before | ForEach-Object { "$($_.Count) $($_.Name.ToLower())" }) -join ', '
    Write-VmmLog "Before 2.24.0: $n. Now every item has a tool (vmm repair-tools)." -Level Info
}
