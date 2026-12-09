function Show-VmmSettingsScreen {
    # Every question the tool could ask is a setting here. Enter edits; E opens the whole file.
    [CmdletBinding()]
    param()
    $keys = @(
        @('Staging.SourceShare', 'Media repository: OS images at the root, one folder per host')
        @('Staging.OsMediaVersion', 'Windows image to stage (Auto = each host''s next hop)')
        @('Downloads.CacheFolder', 'SQL update download cache (empty = <share>\_Downloads)')
        @('SqlUpdates.MaxBehind', 'SQL updates: empty = latest SP/CU, 1CU = one CU behind is fine')
        @('Collect.AutoImport', 'Import extractor result files from Desktop/Downloads at start')
        @('Inventory.Defaults.AssignedTechnician', 'Inventory: default Assigned Technician')
        @('Inventory.Defaults.Phase', 'Inventory: default Phase')
        @('Inventory.CsvDelimiter', 'Inventory CSV separator: , or ;')
        @('Staging.Layout', 'Repository (images + host folders) | Packages (fixed list only)')
        @('Staging.TargetFolder', 'Folder on each host files are copied TO')
        @('Handoff.Offer', 'Terminal copy failed: Ask | Always | Never offer to stage by hand over RDP/RDM')
        @('Handoff.Client', 'Ask | Rdp | Rdm | RdcMan | None: remote desktop client for L and T')
        @('Handoff.Outbox', 'Ask | Always | Never: copy files to this laptop first for hosts that cannot open the share')
        @('Handoff.RdmPath', 'RemoteDesktopManager.exe when not found by itself (empty = search)')
        @('Handoff.RdmTemplate', 'RDM quick-connect template (RDP, or the id of your own RDP template)')
        @('Handoff.RdcManPath', 'RDCMan.exe (single exe, keep it anywhere)')
        @('Handoff.AcceptSizeOnly', 'false = a known SHA256 must be read on the host; true = right size is enough')
        @('Target.MachinesPerDay', 'Daily target (machines)')
        @('Target.WorkdayHours', 'Workday length used for pace')
        @('Schedule.TimeZoneId', 'Working time zone (Windows id; Lisbon = GMT Standard Time)')
        @('Schedule.BusinessStart', 'Business hours start (no changes)')
        @('Schedule.BusinessEnd', 'Business hours end')
        @('Schedule.AllowChangesOffHoursWeekdays', 'Allow changes on weekdays outside business hours')
        @('Workflow.StartSnapshotMaxAgeMinutes', 'Start snapshot skipped when every disk has one this recent (minutes)')
        @('Workflow.SnapshotRetentionDays', 'Days before snapshot-point snapshots can be pruned')
        @('Workflow.LibraryPath', 'Shared library of workflows + known fixes (JSON on the share; workflow manager X/I)')
        @('Repair.AllowHoursOverride', 'false (default) = repair tools never change a host in business hours; true = -Override for machines not in use')
        @('Policy.SnapStartInBusinessHours', 'Start snapshot allowed in business hours (no downtime): true | false')
        @('Policy.ServerTargetOs', 'Server goal (default *Server 2025*; milestones: Policy.ServerMilestones)')
        @('Policy.ClientTargetOs', 'Client goal for Windows 8 / 8.1 / 10 (default *Windows 11*)')
        @('Policy.ClientEdition', 'Client edition (default Enterprise)')
        @('Credentials.WindowsMode', 'Prompt (ask each session) | CurrentUser (no prompt)')
        @('Azure.UseDeviceAuthentication', 'Device-code sign-in instead of browser pop-up')
        @('Azure.DisableLoginPicker', 'Turn off the Az tenant/subscription picker')
        @('Upgrade.Mode', 'Guided (RDP) | RunCommand (Azure: launch setup remotely)')
        @('Upgrade.CommandLine', 'Exact upgrade command shown in guides / used by RunCommand')
        @('Upgrade.ExpectedOs', 'Verify passes only if OS matches (wildcards)')
        @('Fleet.Throttle', 'Hosts checked in parallel')
        @('Log.Live', 'Live log pane + progress lines (F2 on any screen)')
        @('Log.PaneLines', 'Rows of the live log pane (2-20)')
        @('Log.KeepDays', 'Days of log files kept')
        @('Log.Encrypt', 'Encrypt log lines on disk (read with vmm log)')
        @('Reports.ManagerName', 'Greeting name in blocker reports (optional)')
        @('UI.Mouse', 'Mouse support in this console')
        @('UI.TrueColor', 'Auto | true | false: 24-bit theme colours (false = the 16 console colours)')
        @('UI.Theme', 'Colour preset: Iceberg | Midnight | Graphite | Forest | Amber | HighContrast | Light (C = colour screen)')
        @('UI.BackgroundRgb', 'Your background colour: #RRGGBB or R,G,B (empty = the preset''s)')
        @('UI.TextRgb', 'Your text colour: #RRGGBB or R,G,B (empty = the preset''s)')
        @('GitHub.Repo', 'owner/name of the repository (updates, issues, PRs); issues are as visible as the repository')
        @('GitHub.SourcePath', 'Local git clone used by update and pull requests')
        @('GitHub.CheckOnStart', 'Check for updates when vmm starts')
        @('Vpn.Provider', 'None | CiscoSecureClient | Windows | Probe')
        @('Vpn.Profile', 'Cisco address/profile or Windows VPN connection name')
        @('Vpn.ProbeHost', 'Internal host that only answers over the VPN')
        @('Vpn.RequireForHostWork', 'Stop checks/staging when the VPN is down')
        @('Features.HostAgent', 'Extractor export (X on a host)')
        @('Extractor.AllowSteps', 'false = snapshot only (read-only). true = per-host extractor can run steps')
        @('WinError.Days', 'Days back to look for Windows error codes (failed upgrade, setup, update)')
        @('WinError.SetupLogLines', '0 = off. > 0: the Extractor adds that many error lines per setup/CBS log')
        @('Fleet.WindowsLicence', 'Read the Windows licence state (wakes the Software Protection service briefly)')
        @('Features.Ai', 'Optional AI assistant (off by default)')
        @('Ai.Provider', 'Local (Foundry Local/Ollama) | AzureOpenAI (work account)')
        @('Ai.Endpoint', 'Local: http://localhost:<port>/v1 | Azure: https://<res>.openai.azure.com')
        @('Ai.Model', 'Local model name')
        @('Ai.Deployment', 'Azure OpenAI deployment name')
        @('Ai.ConfirmEachSend', 'Show and confirm every text before it is sent')
    )
    $sel = 0; $status = ''
    while ($true) {
        $rows = foreach ($k in $keys) {
            $v = try { Get-VmmSetting $k[0] -Default '(default)' } catch { '<placeholder - set me>' }
            @{ Text = ('{0,-38} {1,-30} {2}' -f $k[0], ("$v" -replace '^(.{0,30}).*', '$1'), $k[1]) }
        }
        $r = Invoke-VmmListView -Title "Settings - $script:VmmConfigPath" -ColumnHeader ('  {0,-38} {1,-30} {2}' -f 'Setting', 'Value', 'Meaning') `
             -Rows @($rows) -Selected $sel -Status $status -Hotkeys @('E', 'C') -Help 'Enter edit | C colours (presets, RGB) | E open config in Notepad (packages, tags) | Esc back'
        $sel = $r.Index; $status = ''
        switch ($r.Action) {
            'Esc'   { return }
            'C'     { Show-VmmColorScreen; Clear-Host }
            'E'     { Start-Process notepad.exe -ArgumentList "`"$script:VmmConfigPath`"" -Wait; try { Import-VmmConfig -Path $script:VmmConfigPath | Out-Null; $status = 'Config reloaded' } catch { $status = "Config error: $($_.Exception.Message.Split([Environment]::NewLine)[0])" }; Clear-Host }
            'Enter' {
                $k = $keys[$r.Index][0]
                $v = Read-VmmPrompt "New value for $k (empty = cancel)"
                if ($k -match '^UI\.(Theme|BackgroundRgb|TextRgb)$') {
                    # Colours: validated (preset name, RGB code, contrast) and applied at once
                    $cp = @{}; $cp[@{ 'UI.Theme' = 'Preset'; 'UI.BackgroundRgb' = 'Background'; 'UI.TextRgb' = 'Text' }[$k]] = $v
                    if ($v) { try { Set-VmmColorScheme @cp 6>$null | Out-Null; $status = "$k updated" } catch { $status = $_.Exception.Message.Split([Environment]::NewLine)[0] } }
                }
                elseif ($v) { try { Set-VmmSetting -Name $k -Value $v; $status = "$k updated"; if ($k -like 'UI.*') { [void](Get-VmmTheme -Refresh); Set-VmmConsoleBackground } } catch { $status = $_.Exception.Message.Split([Environment]::NewLine)[0] } }
                Clear-Host
            }
        }
    }
}
