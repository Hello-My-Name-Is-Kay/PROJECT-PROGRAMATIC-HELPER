function Invoke-VmmRepair {
    <#
    .SYNOPSIS
        Runs one repair tool (VmmRepair.ps1) on a host from this laptop over WinRM, and records the result.
    .DESCRIPTION
        Read-only tools (Check, Logs, SetupDiag, Filters, Agents, Health, All) run any time. Change tools (Dism,
        Sfc, Cleanup, SetupClean, Uninstall, Upgrade) run only when changes are allowed (outside Mon-Fri 08:00-17:00
        Lisbon), never on a client OS without an order (vmm order), and only after you type the tool name in
        capitals (or -Confirmed). The script on the host checks the same rules again. -DryRun shows the commands
        the host would run, at any time.
        The script is written to C:\Temp\VmmRepair on the host (staging) and run there with powershell.exe; its
        report stays in C:\Temp\VmmRepair. Needs a WinRM route (5985/5986). Without one: vmm repair-script
        -HostName x and run it over RDP.
    .EXAMPLE
        vmm repair -HostName srv01 -Tool All
    .EXAMPLE
        vmm repair -HostName srv01 -Tool Upgrade -ScanOnly -DryRun
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$HostName,
        [Parameter(Mandatory)][ValidateSet('Check', 'Logs', 'SetupDiag', 'Filters', 'Agents', 'Health', 'All', 'Dism', 'Sfc', 'Cleanup', 'SetupClean', 'Uninstall', 'Upgrade')][string]$Tool,
        [switch]$DryRun, [switch]$Confirmed,
        [string]$Source, [string]$IsoPath, [string]$MediaPath, [int]$ImageIndex = 0, [switch]$ScanOnly, [string]$Product,
        [switch]$Deep, [switch]$CopyLogs
    )
    $store = Read-VmmStore
    $rec = Get-VmmHostRecord -Store $store -Name $HostName
    $cat = @(Get-VmmRepairCatalog | Where-Object Name -eq $Tool)[0]
    $w = Get-VmmTimeWindow
    $pol = Get-VmmHostPolicy -Record $rec
    if ($cat.Class -eq 'Change' -and -not $DryRun) {
        if (-not $w.ChangesAllowed) {
            throw (New-VmmErrorRecord -Activity "Refused: $Tool changes $($rec.Name) and it is $($w.Mode.ToLower()) in $($w.ZoneLabel) ($($w.ZoneTime.ToString('ddd HH:mm')))." `
                -Cause 'Business hours allow read-only checks and staging into C:\Temp only.' `
                -Fix "Run it from $($w.NextChangeAt.ToString('ddd yyyy-MM-dd HH:mm')) $($w.ZoneLabel) (in $($w.UntilChangeText)). Now: the read-only tools, or -DryRun to see the commands." -Category PermissionDenied -ErrorId 'VmmRepairWindow')
        }
        if (-not $pol.Workable) {
            throw (New-VmmErrorRecord -Activity "Refused: $Tool on $($rec.Name)." -Cause $pol.Why -Fix 'Client OS hosts need an order first: vmm order -HostName x -Reason ".."' -Category PermissionDenied -ErrorId 'VmmRepairPolicy')
        }
        Write-VmmLog "$Tool on $($rec.Name): $($cat.Text)" -Level Warn
        Write-VmmLog 'Take a snapshot first (vmm step -HostName x -Step SnapPreSql, or the snapshot point of your workflow).' -Level Warn
        if (-not $Confirmed) {
            $a = Read-VmmPrompt "Type $($Tool.ToUpper()) to run it on $($rec.Name), anything else cancels"
            if ("$a" -cne $Tool.ToUpper()) { Write-VmmLog 'Cancelled, nothing changed.' -Level Muted; return }
        }
    }
    $addr = if ($rec.PSObject.Properties['Fqdn'] -and $rec.Fqdn) { $rec.Fqdn } else { $rec.Name }
    $route = $null
    foreach ($r in @(@{ N = 'WinRM'; P = 5985 }, @{ N = 'WinRM-SSL'; P = 5986 })) { if (Test-VmmTcpPort -ComputerName $addr -Port $r.P) { $route = $r; break } }
    if (-not $route) {
        throw (New-VmmErrorRecord -Activity "No WinRM route to $($rec.Name) (ports 5985 and 5986 closed)." -Target $rec.Name `
            -Fix "Run it on the host over RDP: vmm repair-script -HostName $($rec.Name) (staging puts it in C:\Temp\VmmRepair), then: powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Temp\VmmRepair\VmmRepair.ps1 -Tool $Tool" -Category ConnectionError -ErrorId 'VmmRepairNoRoute')
    }
    $argv = @('-Tool', $Tool, '-NoInteractive', '-NoColor', '-NoClipboard',
              '-BusinessStart', "$(Get-VmmSetting 'Schedule.BusinessStart' -Default '08:00')", '-BusinessEnd', "$(Get-VmmSetting 'Schedule.BusinessEnd' -Default '17:00')")
    if (-not [bool](Get-VmmSetting 'Schedule.AllowChangesOffHoursWeekdays' -Default $true)) { $argv += '-NoOffHoursWeekdays' }
    if ($DryRun) { $argv += '-DryRun' }
    if ($cat.Class -eq 'Change' -and -not $DryRun) { $argv += '-Yes' }   # confirmed here
    if ($pol.Scope -eq 'ClientOsOrdered') { $argv += '-AllowClientOs' }
    foreach ($k in 'Source', 'IsoPath', 'MediaPath', 'Product') { $v = Get-Variable -Name $k -ValueOnly; if ($v) { $argv += @("-$k", "$v") } }
    if ($ImageIndex -gt 0) { $argv += @('-ImageIndex', "$ImageIndex") }
    foreach ($k in 'ScanOnly', 'Deep', 'CopyLogs') { if ((Get-Variable -Name $k -ValueOnly).IsPresent) { $argv += "-$k" } }
    $text = [IO.File]::ReadAllText((Join-Path $script:ModuleRoot 'Resources\Repair\VmmRepair.ps1'))
    $block = {
        param($Text, $ArgList)
        $d = 'C:\Temp\VmmRepair'
        if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
        $f = $d + '\VmmRepair.ps1'
        [IO.File]::WriteAllText($f, $Text, (New-Object Text.UTF8Encoding $false))
        $ps = $env:SystemRoot + '\System32\WindowsPowerShell\v1.0\powershell.exe'
        $o = @(& $ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $f @ArgList 2>&1 | ForEach-Object { "$_" })
        New-Object PSObject -Property @{ Code = $LASTEXITCODE; Out = $o }
    }
    $ic = @{ ComputerName = $addr; ScriptBlock = $block; ArgumentList = @($text, $argv); ErrorAction = 'Stop' }
    $cred = Get-VmmSessionCredential -Purpose Windows
    if ($cred) { $ic.Credential = $cred }
    if ($route.N -eq 'WinRM-SSL') { $ic.UseSSL = $true }
    Write-VmmLog "[$($rec.Name)] VmmRepair $Tool over $($route.N)$(if ($DryRun) { ' (dry run)' }): long tools (Health -Deep, Dism, Sfc) take 10-60 minutes..." -Level Info
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try { $res = Invoke-Command @ic }
    catch {
        throw (New-VmmErrorRecord -Activity "VmmRepair $Tool on $($rec.Name) over $($route.N) failed." -Target $rec.Name -Exception $_.Exception `
            -Fix 'Check the credential (vmm: 6 Credentials) and WinRM on the host; or run the script over RDP (vmm repair-script).' -Category ConnectionError -ErrorId 'VmmRepairRemote')
    }
    foreach ($l in @($res.Out)) {
        $lv = if ($l -match '^\s*(REFUSED|FAIL)\b|Refused:|failed') { 'Error' } elseif ($l -match '^\s*WARN\b') { 'Warn' } elseif ($l -match '^\s*OK\b') { 'Success' } else { 'Plain' }
        if ($lv -eq 'Plain') { Write-VmmLog (Protect-VmmLogText $l) } else { Write-VmmColor (Protect-VmmLogText $l) -Role (ConvertTo-VmmColorRole $lv); Add-VmmLogEntry -Text (Protect-VmmLogText $l) -Level $lv }
    }
    $meaning = switch ([int]$res.Code) { 0 { 'done, nothing to act on' } 1 { 'done, findings to act on' } 2 { 'usage error' } 3 { 'refused by the host (window, client OS, admin, setup running or restart pending)' } 4 { 'a tool failed' } default { "exit $($res.Code)" } }
    Write-VmmLog ("[{0}] VmmRepair {1}: {2} ({3:N0} s). Report: C:\Temp\VmmRepair on the host." -f $rec.Name, $Tool, $meaning, $sw.Elapsed.TotalSeconds) -Level $(switch ([int]$res.Code) { 0 { 'Success' } 1 { 'Warn' } default { 'Error' } })
    # Keep the last 30 runs on the host record (tool, time, result) for the ticket and the host screen
    $store = Read-VmmStore
    $rec = Get-VmmHostRecord -Store $store -Name $HostName
    $entry = [pscustomobject]@{ At = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss') + ' UTC'; Tool = $Tool; Code = [int]$res.Code; Result = $meaning; DryRun = [bool]$DryRun }
    $list = @(); if ($rec.PSObject.Properties['Repairs']) { $list = @($rec.Repairs) }
    $list = @(@($list) + $entry | Select-Object -Last 30)
    if ($rec.PSObject.Properties['Repairs']) { $rec.Repairs = $list } else { $rec | Add-Member -NotePropertyName Repairs -NotePropertyValue $list }
    Save-VmmStore -Store $store
    $entry
}
