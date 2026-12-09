function Show-VmmRepairScreen {
    # Repair tools for a failed upgrade (R in the main menu, F on a host). Read-only tools any time; change tools only
    # in the change window, with a typed confirmation, never on a client OS without orders.
    # Enter on a tool: runs it on the chosen host over WinRM (Invoke-VmmRepair), or without a host shows the command
    # to run on the host over RDP. H picks the host, P = repair plan, C = coverage of the usual checklist,
    # X = copy the script for the host, D = dry run on/off.
    [CmdletBinding()]
    param([string]$HostName)
    $sel = 1; $status = ''; $dry = $false; $ovr = ''   # $ovr = business-hours override reason for the next change run
    while ($true) {
        $w = Get-VmmTimeWindow
        $cat = @(Get-VmmRepairCatalog)
        $rows = @(); $map = @{}
        foreach ($grp in @(@('ReadOnly', 'READ-ONLY - any time (report under C:\Temp on the host)'), @('Change', $(if ($w.ChangesAllowed) { 'CHANGES - change window open: typed confirmation, snapshot first' } else { "CHANGES - locked until $($w.NextChangeAt.ToString('ddd HH:mm')) $($w.ZoneLabel) (in $($w.UntilChangeText))" })))) {
            $rows += @{ Text = $grp[1]; Header = $true }
            foreach ($t in @($cat | Where-Object Class -eq $grp[0])) {
                $ok = $t.Class -eq 'ReadOnly' -or $w.ChangesAllowed -or $dry
                $map[$rows.Count] = $t
                $rows += @{ Text = ('{0,-11} {1}' -f $t.Name, $t.Text); Color = $(if ($t.Class -eq 'ReadOnly') { 'Gray' } elseif ($ok) { 'Warn' } else { 'DarkGray' }); Detail = $t.Why }
            }
        }
        $target = if ($HostName) { "host $HostName (WinRM)" } else { 'no host: Enter shows the command for the host (H picks one)' }
        if ($ovr) { $target += ' - BUSINESS-HOURS OVERRIDE ARMED' }
        $r = Invoke-VmmListView -Title "Repair tools - $target$(if ($dry) { ' - DRY RUN' })" -ColumnHeader ('  {0,-11} {1}' -f 'Tool', 'What it does') -Rows $rows -Selected $sel -Status $status `
             -Hotkeys @('H', 'P', 'C', 'X', 'D', 'L', 'O') -Help 'Enter run | H host | P plan | C checklist coverage | X copy script for the host | D dry run | O override hours (machine not in use) | L list + rules | Esc back'
        $sel = $r.Index; $status = ''
        switch ($r.Action) {
            'Esc' { return }
            'O' { if ($ovr) { $ovr = ''; $status = 'Override disarmed'; continue }
                  if ($w.ChangesAllowed) { $status = 'Change window is open: no override needed'; continue }
                  if (-not [bool](Get-VmmSetting 'Repair.AllowHoursOverride' -Default $false)) { $status = 'WARN: business-hours override is off (Settings: Repair.AllowHoursOverride = true, only if agreed with your manager)'; continue }
                  $v = Read-VmmPrompt 'Override business hours for the next change on a machine NOBODY is using. Reason (who confirmed it, 10+ characters), empty = cancel'
                  Clear-Host
                  if ("$v".Trim().Length -ge 10) { $ovr = "$v".Trim(); $status = 'WARN: override armed for the next change tool (you still type OVERRIDE <HOST>)' } elseif ($v) { $status = 'WARN: reason too short (10+ characters), override not armed' } }
            'D' { $dry = -not $dry; $status = "Dry run $(if ($dry) { 'ON: tools show the commands and run nothing' } else { 'off' })" }
            'H' { $h = Read-VmmPrompt 'Host name (empty = no host)'; $HostName = if ($h) { $h.Trim() } else { '' }; Clear-Host
                  if ($HostName) { try { [void](Get-VmmHostRecord -Store (Read-VmmStore) -Name $HostName) } catch { $status = "WARN: $($_.Exception.Message.Split([Environment]::NewLine)[0])"; $HostName = '' } } }
            'P' { if (-not $HostName) { $status = 'WARN: pick a host first (H)'; continue }
                  [void](Invoke-VmmTuiAction -Title "Repair plan - $HostName" -Action { Get-VmmRepairPlan -HostName $HostName }) }
            'C' { [void](Invoke-VmmTuiAction -Title 'Upgrade-failure checklist: what vmm covers' -Action { Get-VmmRepairCoverage }) }
            'L' { [void](Invoke-VmmTuiAction -Title 'Repair tools and rules' -Action { Get-VmmRepairTool }) }
            'X' { [void](Invoke-VmmTuiAction -Title 'Copy the repair script for the host' -Action { if ($HostName) { Export-VmmRepairScript -HostName $HostName | Out-Null } else { Export-VmmRepairScript | Out-Null } }) }
            'Enter' {
                $t = $map[$r.Index]
                if (-not $t) { continue }
                if (-not $HostName) {
                    [void](Invoke-VmmTuiAction -Title "$($t.Name) - run on the host" -Action {
                        Write-VmmLog "$($t.Name): $($t.Text)" -Level Info
                        Write-VmmLog "Why: $($t.Why)" -Level Muted
                        Write-VmmLog '1. Copy the script to the host: X on this screen (or vmm repair-script -HostName x; staging puts it in C:\Temp\VmmRepair).' -Level Plain
                        Write-VmmLog "2. On the host, PowerShell as administrator: $($t.Command)$(if ($dry) { ' -DryRun' })" -Level Plain
                        if ($t.Class -eq 'Change') { Write-VmmLog "Change tool: only outside business hours (now: $($w.Mode)); the script refuses it otherwise. Snapshot first." -Level Warn }
                        try { Set-Clipboard -Value ($t.Command + $(if ($dry) { ' -DryRun' } else { '' })) -ErrorAction Stop; Write-VmmLog 'The command line is on the clipboard.' -Level Muted } catch { }
                    })
                } else {
                    $tn = $t.Name; $hn = $HostName; $d = $dry
                    $op = @{}; if ($ovr -and $t.Class -eq 'Change' -and -not $w.ChangesAllowed) { $op = @{ Override = $true; OverrideReason = $ovr }; $ovr = '' }
                    [void](Invoke-VmmTuiAction -Title "$hn - VmmRepair $tn$(if ($d) { ' (dry run)' })$(if ($op.Override) { ' - BUSINESS-HOURS OVERRIDE' })" -TicketHost $hn -TicketStep "Repair $tn" -Action { Invoke-VmmRepair -HostName $hn -Tool $tn -DryRun:$d @op | Out-Null })
                }
            }
        }
    }
}
