function Get-VmmRepairTool {
    <#
    .SYNOPSIS
        The repair tools (VmmRepair.ps1 on the host): what each does, read-only or change, and whether it may run now.
    .DESCRIPTION
        Read-only tools run any time. Change tools (Dism, Sfc, Cleanup, SetupClean, Uninstall, Upgrade) only when
        Get-VmmTimeWindow allows changes (outside Mon-Fri 08:00-17:00 Lisbon), with a typed confirmation, and never on
        a client OS without orders. The host script enforces the same rules by itself.
    .EXAMPLE
        vmm repair-tools
    #>
    [CmdletBinding()]
    param([switch]$PassThru)
    $w = Get-VmmTimeWindow
    $rows = foreach ($t in Get-VmmRepairCatalog) {
        $now = $t.Class -eq 'ReadOnly' -or $w.ChangesAllowed
        [pscustomobject]@{ Tool = $t.Name; Class = $t.Class; AllowedNow = $now
                           When = $(if ($t.Class -eq 'ReadOnly') { 'any time' } elseif ($now) { 'now' } else { "from $($w.NextChangeAt.ToString('ddd HH:mm')) $($w.ZoneLabel)" })
                           Does = $t.Text }
    }
    if ($PassThru) { return $rows }
    $head = "Repair tools - $($w.ZoneLabel) $($w.ZoneTime.ToString('ddd HH:mm')) ($($w.Mode)): $(if ($w.ChangesAllowed) { 'change window open, every tool may run' } else { "read-only tools now, change tools from $($w.NextChangeAt.ToString('ddd HH:mm'))" })"
    Write-VmmColor $head -Role $(if ($w.ChangesAllowed) { 'Ok' } else { 'Warn' }); Add-VmmLogEntry -Text $head -Level Info
    foreach ($r in $rows) {
        Write-VmmLog ('  {0,-10} {1,-8} {2,-21} {3}' -f $r.Tool, $r.Class, $r.When, $r.Does) -Level $(if ($r.AllowedNow) { 'Info' } else { 'Muted' })
    }
    Write-VmmLog 'On the host (RDP): powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Temp\VmmRepair\VmmRepair.ps1   (menu)  | from here over WinRM: vmm repair -HostName x -Tool Check' -Level Muted
}
