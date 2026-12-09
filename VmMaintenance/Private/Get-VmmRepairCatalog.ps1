function Get-VmmRepairCatalog {
    # The repair tools of Resources\Repair\VmmRepair.ps1 (same names), for the menu, the plan and the CLI.
    # Class ReadOnly = any time (writes only its report under C:\Temp on the host); Change = after hours only,
    # typed confirmation, never on a client OS without orders.
    [CmdletBinding()]
    param()
    $t = {
        param($Name, $Class, $Text, $Why)
        [pscustomobject]@{ Name = $Name; Class = $Class; Text = $Text; Why = $Why
                           Command = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Temp\VmmRepair\VmmRepair.ps1 -Tool $Name" }
    }
    @(
        & $t 'Check'      'ReadOnly' 'Readiness: OS, free space on C:, pending restart, $WINDOWS.~BT/~WS sizes, Dynamic Update policy, local ISO' 'Setup needs 20 GB free, no pending restart, no setup still running, local media'
        & $t 'Logs'       'ReadOnly' 'Panther / Rollback / SafeOS / NewOs logs: last errors, drivers, services and files named, CompatData blocks (-CopyLogs)' 'The blocking driver, service or file is named in setuperr.log / setupact.log'
        & $t 'SetupDiag'  'ReadOnly' 'Run Microsoft SetupDiag on the setup logs (SetupDiag.exe staged in C:\Temp)' 'SetupDiag matches the logs against Microsoft''s known failure rules'
        & $t 'Filters'    'ReadOnly' 'File system filter drivers (fltmc filters) by kind and vendor, third-party boot drivers' 'Antivirus, backup and encryption filters are the usual cause of SAFE_OS / 0xC1900101 failures'
        & $t 'Agents'     'ReadOnly' 'Antivirus / EDR, backup, encryption, VDI agents: services, state, uninstall command' 'Agents to pause or uninstall for the upgrade (with their owner''s OK)'
        & $t 'Health'     'ReadOnly' 'DISM /CheckHealth (-Deep: /ScanHealth) and sfc /verifyonly' 'A damaged component store breaks SafeOS and servicing'
        & $t 'All'        'ReadOnly' 'Check + Logs + Filters + Agents + Health in one report' 'One read-only report to attach to the case'
        & $t 'Dism'       'Change'   'DISM /Online /Cleanup-Image /RestoreHealth (-Source WIM:...:n /LimitAccess)' 'Repairs the component store'
        & $t 'Sfc'        'Change'   'sfc /scannow (after Dism)' 'Repairs protected system files'
        & $t 'Cleanup'    'Change'   'DISM /StartComponentCleanup (no /ResetBase)' 'Frees space in WinSxS'
        & $t 'SetupClean' 'Change'   'Delete C:\$WINDOWS.~BT and C:\$WINDOWS.~WS (refused while setup runs or a restart is pending)' 'Leftovers of a failed attempt make the next one fail the same way'
        & $t 'Uninstall'  'Change'   'Uninstall one agent listed by Agents (-Product <name>)' 'Removes the agent whose filter driver blocks setup'
        & $t 'Upgrade'    'Change'   'setup.exe from the local ISO with /DynamicUpdate Disable (-ScanOnly: compatibility scan only)' 'Retry without updates downloaded during the run, from known-good local media'
    )
}
