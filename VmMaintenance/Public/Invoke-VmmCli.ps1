function Invoke-VmmCli {
    <#
    .SYNOPSIS
        Command-line front end with the same actions as the console UI: vmm <command> [-Option value].
    .DESCRIPTION
        Every command is logged to the encrypted day log (vmm log): the command line (option names, not
        values), every message, the tables it printed, live progress lines, then the result with its
        duration, the error, or INTERRUPTED when Ctrl+C stopped it. Credentials asked during a command are
        cleared from memory when it ends. Only one vmm that can change things runs at a time (a second one stops with
        VmmInstanceLocked, exit code 6); read-only commands such as log, status and plan always run.
        Long work prints time-stamped progress lines in the terminal (--no-log
        turns those off; the file is still written). A one-line footer shows the duration.
    .EXAMPLE
        Invoke-VmmCli -Command check -Arguments @('-Name', 'srv01')
    #>
    [CmdletBinding()]
    param([string]$Command = 'ui', [object[]]$Arguments = @())

    # -Key value / -Switch pairs -> splat hashtable (a value may be an array from "a,b")
    $p = @{}
    $order = New-Object System.Collections.Generic.List[string]   # options as typed (for the log line)
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        $a = $Arguments[$i]
        if ($a -is [string] -and $a -match '^-([A-Za-z]\w*):?$') {
            $k = $Matches[1]
            if (-not $order.Contains($k)) { $order.Add($k) }
            $next = if ($i + 1 -lt $Arguments.Count) { $Arguments[$i + 1] } else { $null }
            if ($null -eq $next -or ($next -is [string] -and $next -match '^-[A-Za-z]')) { $p[$k] = $true }
            else {
                # vmm.cmd passes "a,b" as one string: split host lists
                if ($k -in 'Name', 'VMName', 'ComputerName' -and $next -is [string] -and $next -match ',') { $next = @($next -split '\s*,\s*' | Where-Object { $_ }) }
                $p[$k] = $next; $i++
            }
        } else {
            throw (New-VmmErrorRecord -Activity "Unexpected argument '$a'." -Fix 'Options are written -Name value. Run: vmm help' -Category InvalidArgument)
        }
    }

    $map = [ordered]@{
        'ui'       = @{ F = 'Start-VmmConsole';           D = 'open the terminal UI (default)' }
        'status'   = @{ F = 'Get-VmmFleet';               D = 'fleet table            [-Filter srv*]' }
        'snapshot' = @{ F = 'Invoke-VmmSnapshot';         D = 'read-only snapshot, terminal first; builds the extractor only for hosts with no route [-Name a,b]' }
        'access'   = @{ F = 'Test-VmmHostAccess';         D = 'which terminal route works per host (DCOM, WinRM, WinRM-SSL), who needs hands-on [-Name a,b]' }
        'check'    = @{ F = 'Invoke-VmmFleetCheck';       D = 'parallel read-only check [-Name a,b] [-Azure] [-AccessOnly]' }
        'import'   = @{ F = 'Import-VmmFleet';            D = 'add hosts              -Path hosts.csv (hostname/FQDN, domain, IP) | list.txt [-Preview] [-Update] [-RemoveSource] | -Name a,b' }
        'remove'   = @{ F = 'Remove-VmmFleetHost';        D = 'remove hosts           -Name a,b' }
        'tickets'  = @{ F = 'Get-VmmTicket';              D = 'hosts as tickets: state, workflow, progress, next step [-State Failed] [-Filter srv*] | -Summary (counters)' }
        'ticket'   = @{ F = 'Set-VmmTicket';              D = 'create/edit a ticket   -HostName x [-New] [-Workflow "Read-only snapshot"|default] [-Priority High|Normal|Low] [-Assignee ..] [-Notes ..] [-ResetSteps]' }
        'workflows' = @{ F = 'Get-VmmWorkflow';           D = 'workflows and their steps [-Name x] | -Actions (library) | -Knowledge [-Find "error text"] (known fixes)' }
        'runbook'  = @{ F = 'Export-VmmWorkflowRunbook';  D = 'host runbook .ps1 + .cmd to paste over RDP, guides the ticket workflow on the host -HostName x' }
        'runbook-import' = @{ F = 'Import-VmmRunbookResult'; D = 'record what a host runbook reported [-Path VMMW_x.txt | -Text ".."] (default: clipboard)' }
        'library-export' = @{ F = 'Export-VmmWorkflowLibrary'; D = 'shared library (sanitized JSON) of your workflows, actions, known fixes [-Path \\share\vmm-library.json]' }
        'library-import' = @{ F = 'Import-VmmWorkflowLibrary'; D = 'merge the shared library [-Path ..] (default Workflow.LibraryPath)' }
        'ticket-it' = @{ F = 'New-VmmFailureTicket';      D = 'advice + ticket text for the IT person who can fix a failure -Message ".." [-Activity ..] [-HostName x] [-Step y] | -FromErrorLog [-IncludeTarget]' }
        'plan'     = @{ F = 'Get-VmmQueue';               D = 'work queue: next step per host, allowed now?' }
        'next'     = @{ F = 'Invoke-VmmNextStep';         D = 'run next auto step     [-HostName x | -All]' }
        'step'     = @{ F = 'Invoke-VmmWorkflowStep';     D = 'run one step           -HostName x -Step Precheck|SnapStart|Stage|SnapPreSql|ExpandDisk|Upgrade|SnapPostSql|Verify|ManualCheck|SnapFinal [-Confirmed] [-Decline] [-Bypass -BypassReason ".."] [-Override -OverrideReason ".."]' }
        'guide'    = @{ F = 'Get-VmmRdpGuide';            D = 'RDP/RDM checklist      -HostName x -Step y' }
        'rdp'      = @{ F = 'Start-VmmRemoteSession';     D = 'open RDP / RDM / RDCMan -HostName x [-Client Ask|Rdp|Rdm|RdcMan] | -List (clients found)' }
        'handoff'  = @{ F = 'Start-VmmRemoteHandoff';     D = 'stage by hand over RDP/RDM, then verify -HostName x [-Client ..] [-Outbox Ask|Always|Never] | -VerifyOnly | -Report "VMMSTAGE1|.."' }
        'agent'    = @{ F = 'Export-VmmHostAgent';        D = 'same as extractor (old name)' }
        'collect'  = @{ F = 'Import-VmmCollectorResult';  D = 'record host result     [-Path VMM_x.vmm | -Line "VMM2|..."] (default: clipboard)' }
        'inbox'    = @{ F = 'Import-VmmResultInbox';      D = 'import all VMM_*.vmm result files from Desktop/Downloads [-Path dir]' }
        'extractor' = @{ F = 'Export-VmmHostAgent';       D = 'build the extractor     -Generic (any host) | -HostName x (with its plan)' }
        'stage'    = @{ F = 'Test-VmmStagingSource';      D = 'staging gate check (share + hashes)' }
        'winerror' = @{ F = 'Get-VmmWindowsError';        D = 'Windows error codes per host (upgrade, setup, update): meaning, phase, source, fix [-HostName a,b] [-Log] | -Code 0xC1900101[-0x4000D]' }
        'agents'   = @{ F = 'Get-VmmAgentHealth';         D = 'agent health + version per host (Qualys, CrowdStrike, Zabbix, Ivanti, Lansweeper) [-HostName a,b] [-Problems]' }
        'inventory' = @{ F = 'Get-VmmInventory';          D = 'server inventory (24 columns) [-HostName x] [-Missing] [-Export]' }
        'inventory-set' = @{ F = 'Set-VmmInventoryValue'; D = 'set a column by hand   -HostName x[,y] -Field "Server Owner" -Value ".." | -Clear' }
        'helptext' = @{ F = 'New-VmmHelpTextIssue';       D = 'ask for a help text change on GitHub -Field "<column>" | -Screen "<name>" [-Proposed ..]' }
        'fetch'    = @{ F = 'Save-VmmSqlUpdate';          D = 'SQL Server SP/CU per host: download once (cache on the share), copy into host folders [-Preview] [-HostName a,b]' }
        'repair'   = @{ F = 'Invoke-VmmRepair';           D = 'run a repair tool on a host over WinRM -HostName x -Tool Check|Logs|SetupDiag|Filters|Agents|Health|All|Dism|Sfc|Cleanup|SetupClean|Uninstall|Upgrade [-DryRun] [-ScanOnly] [-Source ..] [-Product ..]' }
        'repair-tools' = @{ F = 'Get-VmmRepairTool';      D = 'repair tools: read-only or change, allowed now?' }
        'repair-plan' = @{ F = 'Get-VmmRepairPlan';       D = 'repair plan for a failed upgrade, in order -HostName x' }
        'repair-coverage' = @{ F = 'Get-VmmRepairCoverage'; D = 'the usual upgrade-failure checklist vs what vmm covers' }
        'repair-script' = @{ F = 'Export-VmmRepairScript'; D = 'copy VmmRepair.ps1 + VmmWinErrorScan.ps1 for a host [-HostName x (into its share folder)] [-Path dir]' }
        'colors'   = @{ F = 'Set-VmmColorScheme';         D = 'UI colours: -List | -Preset Iceberg|Midnight|Graphite|Forest|Amber|HighContrast|Light | -Background #RRGGBB -Text R,G,B | -Reset' }
        'path'     = @{ F = 'Get-VmmUpgradePath';         D = 'next step per host for SQL or Windows: state, workflow position, file + language [-HostName a,b] [-NoBuildList]' }
        'path-report' = @{ F = 'Export-VmmUpgradePathReport'; D = 'upgrade path report for the manager e-mail (TXT + CSV) [-HostName a,b] [-Open] [-Clipboard]' }
        'media'    = @{ F = 'Get-VmmMediaReport';         D = 'media repository: OS images by language, host folders, what is missing' }
        'blocker'  = @{ F = 'New-VmmBlockerReport';       D = 'report for manager     -HostName x -Step y -Message ".." [-Contact Sent|Later|Bypass]' }
        'resolve'  = @{ F = 'Resolve-VmmBlocker';         D = 'access granted         -HostName x [-Step y]' }
        'report'   = @{ F = 'Export-VmmDailyReport';      D = 'daily CSV+HTML+JSON    [-Open]' }
        'progress' = @{ F = 'Get-VmmDailyProgress';       D = 'machines done today vs target' }
        'time'     = @{ F = 'Get-VmmTimeWindow';          D = 'clock, zone and whether changes are allowed now' }
        'prune'    = @{ F = 'Invoke-VmmPrune';            D = 'expired snapshots      preview, or -Apply' }
        'azure'    = @{ F = 'Select-VmmAzureContext';     D = 'sign in + pick subscription [-Save] [-DeviceCode]' }
        'vpn'      = @{ F = 'Get-VmmVpnStatus';           D = 'VPN state (Cisco Secure Client, Windows VPN, probe)' }
        'connect'  = @{ F = 'Connect-VmmVpn';             D = 'start the VPN (you sign in in the VPN client)' }
        'disconnect' = @{ F = 'Disconnect-VmmVpn';        D = 'stop the VPN' }
        'ai'       = @{ F = 'Invoke-VmmAssistant';        D = 'ask the optional AI assistant -Prompt ".." [-IncludeFleet]' }
        'setup'    = @{ F = 'Start-VmmSetupWizard';       D = 'first-run / setup wizard (all options, with explanations)' }
        'policy'   = @{ F = 'Get-VmmPolicyReport';        D = 'OS policy: scope per host, management warnings [-Notice]' }
        'order'    = @{ F = 'Set-VmmHostOrder';           D = 'work on a client-OS host by order -HostName x -Reason ".." | -Clear' }
        'github'   = @{ F = 'Get-VmmGitHubStatus';        D = 'GitHub: sign-in, versions, latest commit, checks' }
        'update'   = @{ F = 'Update-VmmFromGitHub';       D = 'update vmm from GitHub [-CheckOnly]' }
        'clone'    = @{ F = 'Install-VmmSourceClone';     D = 'clone the repo for updates/PRs [-Path dir]' }
        'issue'    = @{ F = 'New-VmmGitHubIssue';         D = 'open an issue [-FromErrorLog] [-Title ..] [-Body ..]' }
        'pr'       = @{ F = 'New-VmmGitHubPullRequest';   D = 'pull request from a branch [-NewBranch x -Message ..] [-Title ..] [-Draft]' }
        'log'      = @{ F = 'Get-VmmLog';                 D = 'the vmm log            [-Follow] [-Tail 200] [-Level Error] [-Find text] [-Date yyyy-MM-dd] [-List] [-Export]' }
        'maint'    = @{ F = 'Invoke-VmmMaintenance';      D = 'maintenance of vmm     -Action Diagnose|CheckStore|Backup|ListBackups|Restore|CleanLogs|CleanTemp|ResetUi' }
        'set'      = @{ F = 'Set-VmmSetting';             D = 'change a setting       -Name Staging.SourceShare -Value "\\srv\share"' }
        'config'   = @{ F = 'Import-VmmConfig';           D = 'show config path / reload [-Path file]' }
    }
    if ($Command -in 'help', '-h', '--help', '/?') {
        Write-VmmLog 'vmm <command> [-Option value ...]' -Level Info
        foreach ($k in $map.Keys) { Write-VmmLog ('  {0,-11} {1}' -f $k, $map[$k].D) }
        Write-VmmLog 'Full help for a command: Get-Help <Function> -Full  (function names: Get-Command -Module VmMaintenance)' -Level Muted
        return
    }
    if (-not $map.Contains($Command)) {
        throw (New-VmmErrorRecord -Activity "Unknown command '$Command'." -Fix 'Run: vmm help' -Category InvalidArgument -ErrorId 'VmmCliUnknown')
    }
    $fn = $map[$Command].F
    # One vmm at a time: every command that can change something takes the lock first, so a second window
    # stops here instead of overwriting the first one's work. Read-only commands run beside a busy vmm.
    $readOnly = 'log', 'status', 'tickets', 'workflows', 'plan', 'time', 'progress', 'vpn', 'guide', 'agents', 'media', 'github', 'policy', 'inventory', 'config', 'stage', 'rdp', 'path', 'winerror', 'repair-tools', 'repair-plan', 'repair-coverage'
    $locked = $false
    if ($Command -notin $readOnly) { $locked = Enter-VmmInstanceLock -Owner "vmm $Command" }
    if ($Command -eq 'ui') { try { & $fn @p } finally { if ($locked) { Exit-VmmInstanceLock } }; return }
    if ($Command -eq 'log') { & $fn @p; return }   # reading the log does not write to it
    # Option names only: values can be host names (they are in the encrypted log anyway, but keep it short)
    $shown = ("vmm {0} {1}" -f $Command, (@($order | ForEach-Object { "-$_" }) -join ' ')).Trim()
    Write-VmmLog "Command: $shown" -Level Muted -FileOnly
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $failed = $null
    $out = $null
    $ended = $false   # stays $false only when Ctrl+C stopped the command (catch blocks do not run then, finally does)
    try {
        if ($Command -eq 'config' -and -not $p.Count) { Import-VmmConfig }
        else { & $fn @p | Tee-Object -Variable out }
        $ended = $true
    } catch {
        $failed = $_
        $ended = $true
        throw
    } finally {
        $sw.Stop()
        # [SEC] credentials asked for this command live only as long as it (vmm.ps1 may run inside an open PowerShell)
        try { Clear-VmmSessionCredentialStore } catch { Write-Warning "Session credentials could not be cleared from memory ($($_.Exception.Message)): close this PowerShell window." }
        if ($locked) { Exit-VmmInstanceLock }
        # Objects the command returned (the console formats them itself): keep a copy in the log
        if ($out) {
            try {
                $n = 0
                foreach ($l in @(($out | Out-String -Width 200 -Stream) | Where-Object { $_.Trim() } | Select-Object -First 200)) { Add-VmmLogEntry -Text (Protect-VmmLogText $l.TrimEnd()) -Level Output; $n++ }
            } catch { Add-VmmLogEntry -Text (Protect-VmmLogText "Command output not copied to the log: $($_.Exception.Message)") -Level Warn }
        }
        $secs = '{0:N1}' -f $sw.Elapsed.TotalSeconds
        if ($failed) {
            Add-VmmLogEntry -Text (Protect-VmmLogText ("$shown FAILED in $secs s: " + (("$($failed.Exception.Message)" -replace '\s+', ' ').Trim()) + " [$($failed.FullyQualifiedErrorId)]")) -Level Error
        } elseif (-not $ended) {
            Add-VmmLogEntry -Text "$shown INTERRUPTED (Ctrl+C) after $secs s: check what it changed before running it again" -Level Error
        } else {
            Add-VmmLogEntry -Text "$shown done in $secs s" -Level Muted
            if ((Test-VmmLogLive) -and $sw.Elapsed.TotalSeconds -ge 1) { Write-VmmColor "-- $Command done in $secs s | full log: vmm log --" -Role Muted }
        }
    }
}
