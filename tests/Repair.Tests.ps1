<#
    Pester 5: repair tools (host script VmmRepair.ps1 + laptop commands) and the UI colours (presets, RGB codes).
    The host script runs only with -DryRun, refused times or bad arguments here: nothing on this machine changes.
    No host, Azure, SQL or network is touched.
    Run:
        Invoke-Pester -Path .\tests\Repair.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:repo = Split-Path -Path $PSScriptRoot -Parent
    $script:repairPath = Join-Path $script:repo 'VmMaintenance\Resources\Repair\VmmRepair.ps1'
    $script:repairText = [IO.File]::ReadAllText($script:repairPath)
    $tok = $null; $errs = $null
    $script:repairAst = [System.Management.Automation.Language.Parser]::ParseFile($script:repairPath, [ref]$tok, [ref]$errs)
    $script:repairTokens = $tok
    $script:repairErrs = $errs
    $script:Ps = (Get-Process -Id $PID).Path
    function script:Import-RepairFunction([string[]]$Name) {
        foreach ($fn in $script:repairAst.EndBlock.Statements) {
            if ($fn -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Name -contains $fn.Name) { . ([scriptblock]::Create(($fn.Extent.Text -replace '^function\s+', 'function global:'))) }   # global: a plain dot-source here would end with this function
        }
    }
    function script:Invoke-Repair([string[]]$ArgumentList) {
        $out = & $script:Ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script:repairPath @ArgumentList -NoColor -NoClipboard 2>&1 | Out-String
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }
    }
    $script:mod = Import-Module (Join-Path $script:repo 'VmMaintenance\VmMaintenance.psd1') -Force -PassThru
    $script:isWin = ($PSVersionTable.PSEdition -eq 'Desktop') -or $IsWindows
    $script:root = Join-Path ([IO.Path]::GetTempPath()) ('vmm-repair-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path (Join-Path $script:root 'data'), (Join-Path $script:root 'reports') -Force | Out-Null
    $script:cfgPath = Join-Path $script:root 'config.psd1'
    Set-Content -LiteralPath $script:cfgPath -Encoding ASCII -Value @(
        '@{'
        "    Paths = @{ DataDir = '$((Join-Path $script:root 'data') -replace "'", "''")'; ReportDir = '$((Join-Path $script:root 'reports') -replace "'", "''")' }"
        '    Log   = @{ ToFile = $false }'
        '    UI    = @{ TrueColor = $true }'
        '}'
    )
    InModuleScope VmMaintenance -Parameters @{ Cfg = $script:cfgPath } {
        $script:SavedCfg = $script:VmmConfig; $script:SavedCfgPath = $script:VmmConfigPath
        Import-VmmConfig -Path $Cfg 6>$null | Out-Null
        $script:VmmThemeCache = $null
    }
}

AfterAll {
    InModuleScope VmMaintenance { $script:VmmConfig = $script:SavedCfg; $script:VmmConfigPath = $script:SavedCfgPath; $script:VmmThemeCache = $null }
    Remove-Item -LiteralPath $script:root -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Module VmMaintenance -ErrorAction SilentlyContinue
}

Describe 'Host repair script (VmmRepair.ps1)' {
    It 'parses, is ASCII only and has no PowerShell 3+ syntax' {
        @($script:repairErrs).Count | Should -Be 0
        $script:repairText | Should -Not -Match '[^\x00-\x7E]'
        foreach ($bad in '\[pscustomobject\]', '\[ordered\]', '::new\(', '\$PSScriptRoot', 'ConvertTo-Json', '::TryParse\(', 'Get-ChildItem[^\r\n|]*-File\b') { $script:repairText | Should -Not -Match $bad }
        @($script:repairTokens | Where-Object { $_.Text -match '^-(i|c)?(not)?in$' -or $_.Text -eq '-shl' -or $_.Text -eq '-shr' }).Count | Should -Be 0
    }
    It 'refuses bad arguments with exit 2' {
        (Invoke-Repair @('-Tool', 'Nope', '-NoFile')).Code | Should -Be 2
        (Invoke-Repair @('-Tool', 'Check', '-OutDir', 'D:\Reports')).Code | Should -Be 2
        (Invoke-Repair @('-Tool', 'Check', '-BusinessStart', 'eight', '-NoFile')).Code | Should -Be 2
        (Invoke-Repair @('-Tool', 'Check', '-MinFreeGB', '0', '-NoFile')).Code | Should -Be 2
        (Invoke-Repair @('-NoFile')).Code | Should -Be 2   # no tool and no console for the menu
    }
    It 'refuses every change tool in business hours (Wednesday 12:00 Lisbon) with exit 3 and runs nothing' {
        foreach ($t in 'Dism', 'Sfc', 'Cleanup', 'SetupClean', 'Uninstall', 'Upgrade') {
            $r = Invoke-Repair @('-Tool', $t, '-At', '2026-12-09T12:00:00Z', '-Yes', '-NoFile', '-NoInteractive')
            $r.Code | Should -Be 3 -Because $t
            $r.Out | Should -Match 'business hours in Lisbon'
            $r.Out | Should -Match 'Allowed from Wed 2026-12-09 17:00'
            $r.Out | Should -Not -Match '  > '   # no command started
        }
    }
    It 'business-hours override: refused without a reason or (no console) without -Yes; with both it goes on and is reported' {
        $r = Invoke-Repair @('-Tool', 'Sfc', '-Override', '-OverrideReason', 'short', '-At', '2026-12-09T12:00:00Z', '-NoFile')
        $r.Code | Should -Be 3
        $r.Out | Should -Match 'OverrideReason with 10 characters'
        $r = Invoke-Repair @('-Tool', 'Sfc', '-Override', '-OverrideReason', 'not in use, owner confirmed', '-At', '2026-12-09T12:00:00Z', '-NoFile', '-NoInteractive')
        $r.Code | Should -Be 3
        $r.Out | Should -Match 'needs -Yes as well'
        $r = Invoke-Repair @('-Tool', 'Sfc', '-Override', '-OverrideReason', 'not in use, owner confirmed', '-Yes', '-DryRun', '-At', '2026-12-09T12:00:00Z', '-NoFile', '-NoInteractive')
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'BUSINESS HOURS OVERRIDE \(Lisbon Wed 12:00 / France 13:00'
        $r.Out | Should -Match 'OVERRIDE\s+Sfc\s+business hours.*reason: not in use, owner confirmed'
        $r.Out | Should -Match 'DRY RUN, not run: .*sfc\.exe /scannow'
    }
    It 'judges Lisbon summer time: 16:30 UTC in July is 17:30 Lisbon, after hours' {
        $r = Invoke-Repair @('-Tool', 'Sfc', '-DryRun', '-At', '2026-07-15T16:30:00Z', '-NoFile')
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'DRY RUN, not run: .*sfc\.exe /scannow'
        (Invoke-Repair @('-Tool', 'Sfc', '-DryRun', '-At', '2026-07-15T15:30:00Z', '-NoFile')).Code | Should -Be 3   # 16:30 Lisbon
    }
    It 'with -NoOffHoursWeekdays a weekday evening is refused, the weekend is not' {
        (Invoke-Repair @('-Tool', 'Dism', '-DryRun', '-NoOffHoursWeekdays', '-At', '2026-12-09T20:00:00Z', '-NoFile')).Code | Should -Be 3
        (Invoke-Repair @('-Tool', 'Dism', '-DryRun', '-NoOffHoursWeekdays', '-At', '2026-12-13T10:00:00Z', '-NoFile')).Code | Should -Be 0
    }
    It 'Upgrade dry run: local media, Dynamic Update disabled, image index, copy of the setup logs' {
        $r = Invoke-Repair @('-Tool', 'Upgrade', '-DryRun', '-MediaPath', 'X:', '-ImageIndex', '2', '-At', '2026-12-12T12:00:00Z', '-NoFile')
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'X:\\setup\.exe /auto upgrade /dynamicupdate disable /quiet /eula accept /imageindex 2 /compat ignorewarning'
        $s = Invoke-Repair @('-Tool', 'Upgrade', '-ScanOnly', '-DryRun', '-MediaPath', 'X:', '-ImageIndex', '2', '-At', '2026-12-12T12:00:00Z', '-NoFile')
        $s.Out | Should -Match '/compat scanonly'
    }
    It 'Dism dry run with a source adds /LimitAccess' {
        $r = Invoke-Repair @('-Tool', 'Dism', '-DryRun', '-Source', 'WIM:X:\sources\install.wim:2', '-At', '2026-12-12T12:00:00Z', '-NoFile')
        $r.Out | Should -Match '/RestoreHealth /Source:WIM:X:\\sources\\install\.wim:2 /LimitAccess'
    }
    It 'read-only tools are never refused for the time (business hours)' {
        $r = Invoke-Repair @('-Tool', 'Logs', '-At', '2026-12-09T12:00:00Z', '-NoFile')
        @(0, 1) | Should -Contain $r.Code
        $r.Out | Should -Not -Match 'Refused'
    }
    It 'Lisbon time without the time zone database follows the EU rule' {
        Import-RepairFunction 'Get-LisbonTime'
        $Script:Inv = [Globalization.CultureInfo]::InvariantCulture
        (Get-LisbonTime (New-Object DateTime 2026, 7, 15, 16, 30, 0, ([DateTimeKind]::Utc))).Hour | Should -Be 17
        (Get-LisbonTime (New-Object DateTime 2026, 12, 9, 16, 30, 0, ([DateTimeKind]::Utc))).Hour | Should -Be 16
    }
    It 'filter drivers: fltmc output parsed, altitude read as the kind of filter' {
        Import-RepairFunction 'ConvertFrom-Fltmc', 'Get-FilterKind'
        $Script:Inv = [Globalization.CultureInfo]::InvariantCulture
        $rows = @(ConvertFrom-Fltmc @('Filter Name                     Num Instances    Altitude    Frame', '------------------------------  -------------  ------------  -----', 'bindflt                                 1       409800         0', 'CSAgent                                 5       321410         0', 'VeeamFCT                                3       287110         0', 'WdFilter                                5       328010         0'))
        $rows.Count | Should -Be 4
        (Get-FilterKind ($rows | Where-Object Name -eq 'CSAgent').Altitude) | Should -Be 'ANTIVIRUS'
        (Get-FilterKind ($rows | Where-Object Name -eq 'VeeamFCT').Altitude) | Should -Be 'CONTINUOUS BACKUP'
        (Get-FilterKind 145100) | Should -Be 'ENCRYPTION'
    }
    It 'setup logs: drivers, services and files named in error lines, most frequent first' {
        Import-RepairFunction 'Get-LogBlockers'
        $b = @(Get-LogBlockers @(
            '2026-12-03 22:17:01, Error SP Failed to load driver abcfilter.sys [0x8007001F]',
            '2026-12-03 22:17:02, Error SP Operation failed: Add [1] driver abcfilter.sys. Error: 0x8007001F',
            '2026-12-03 22:17:03, Error MIG Unable to stop service ''XyzAgent'' 0x80070005',
            '2026-12-03 22:17:04, Info  SP abcfilter.sys loaded',
            '2026-12-03 22:17:05, Error SP Cannot open C:\Windows\System32\drivers\other.sys 0x80070002',
            '2026-12-03 22:17:06, Error SP Failed inbox status of driver oem9.inf'))
        $b[0].Name | Should -Be 'abcfilter.sys'
        $b[0].Count | Should -Be 2
        @($b | Where-Object Kind -eq 'Service').Name | Should -Be 'XyzAgent'
        @($b | Where-Object Kind -eq 'Driver package').Name | Should -Be 'oem9.inf'
        @($b | Where-Object Kind -eq 'File').Name | Should -Contain 'C:\Windows\System32\drivers\other.sys'
    }
    It 'picks the image that matches the edition and installation type' {
        Import-RepairFunction 'Select-WimImage'
        $imgs = @(
            (New-Object PSObject -Property @{ Index = 1; Name = 'Windows Server 2019 Standard' }),
            (New-Object PSObject -Property @{ Index = 2; Name = 'Windows Server 2019 Standard (Desktop Experience)' }),
            (New-Object PSObject -Property @{ Index = 3; Name = 'Windows Server 2019 Datacenter' }),
            (New-Object PSObject -Property @{ Index = 4; Name = 'Windows Server 2019 Datacenter (Desktop Experience)' }))
        (Select-WimImage $imgs (New-Object PSObject -Property @{ Edition = 'ServerStandard'; OS = 'Microsoft Windows Server 2016 Standard'; Core = $false })).Index | Should -Be 2
        (Select-WimImage $imgs (New-Object PSObject -Property @{ Edition = 'ServerDatacenter'; OS = 'Microsoft Windows Server 2012 R2 Datacenter'; Core = $true })).Index | Should -Be 3
    }
}

Describe 'Error research for 0x8007001F-0x20006 (SAFE_OS / REPLICATE_OC)' {
    It 'every host script names the cause and the checklist steps' {
        foreach ($f in 'VmmHostAgent.ps1', 'Fallback\VmmFallback.ps1', 'WinError\VmmWinErrorScan.ps1') {
            $p = Join-Path $script:repo ('VmMaintenance\Resources\' + $f)
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($p, [ref]$null, [ref]$null)
            $fn = $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Get-WinCaseKb' }, $true) | Select-Object -First 1
            . ([scriptblock]::Create($fn.Extent.Text))
            $r = @(Get-WinCaseKb '0x8007001F-0x20006 Operation failed' @())
            $r[0].Cause | Should -Match 'REPLICATE_OC' -Because $f
            ($r[0].Steps -join ' | ') | Should -Match 'SetupDiag'
            ($r[0].Steps -join ' | ') | Should -Match 'DynamicUpdate Disable'
            ($r[0].Steps -join ' | ') | Should -Match 'WINDOWS\.~WS'
        }
    }
}

Describe 'Repair tools (laptop)' {
    It 'the catalogue has the same tools as the host script, read-only first' {
        $cat = @(InModuleScope VmMaintenance { Get-VmmRepairCatalog })
        $cat.Count | Should -Be 13
        foreach ($t in $cat) { $script:repairText | Should -Match ("'" + $t.Name + "'") }
        @($cat | Where-Object Class -eq 'ReadOnly').Name | Should -Be @('Check', 'Logs', 'SetupDiag', 'Filters', 'Agents', 'Health', 'All')
    }
    It 'coverage lists the 12 checklist items with a tool for each' {
        $c = @(Get-VmmRepairCoverage -PassThru)
        $c.Count | Should -Be 12
        @($c | Where-Object { $_.Before -eq 'Missing' } | ForEach-Object { $_.Item }) | Should -Contain 'sfc /scannow'
        @($c | Where-Object { -not $_.Now }).Count | Should -Be 0
    }
    It 'tool list: change tools are locked in business hours' {
        InModuleScope VmMaintenance {
            Mock Get-VmmTimeWindow { [pscustomobject]@{ ChangesAllowed = $false; Mode = 'Business'; ZoneLabel = 'Lisbon'; ZoneTime = [datetime]'2026-12-09 12:00'; NextChangeAt = [datetime]'2026-12-09 17:00'; UntilChangeText = '5h00m' } }
            $r = @(Get-VmmRepairTool -PassThru)
            @($r | Where-Object { $_.Class -eq 'Change' -and $_.AllowedNow }).Count | Should -Be 0
            @($r | Where-Object { $_.Class -eq 'ReadOnly' -and -not $_.AllowedNow }).Count | Should -Be 0
        }
    }
    It 'plan for a failed SAFE_OS upgrade: read-only steps first, then the after-hours fixes' {
        InModuleScope VmMaintenance {
            $script:RprRec = [pscustomobject]@{ Name = 'RPRTEST'; Platform = 'Hyper-V'; Steps = [pscustomobject]@{}; Blockers = @(); Baseline = $null
                Check = [pscustomobject]@{ OS = 'Microsoft Windows Server 2016 Standard'; Build = '14393'; CFreeGB = 12; PendingReboot = 'No'
                    WinErrorCases = @([pscustomobject]@{ Id = 1; Kind = 'Upgrade'; RootCode = '0x8007001F-0x20006'; Codes = @('0x8007001F-0x20006', '0xC1900101'); Why = 'SafeOS'; End = '' }) } }
            Mock Read-VmmStore { [pscustomobject]@{ Hosts = @($script:RprRec) } }
            Mock Get-VmmTimeWindow { [pscustomobject]@{ ChangesAllowed = $false; Mode = 'Business'; ZoneLabel = 'Lisbon'; ZoneTime = [datetime]'2026-12-09 12:00'; NextChangeAt = [datetime]'2026-12-09 17:00'; UntilChangeText = '5h00m' } }
            $p = Get-VmmRepairPlan -HostName RPRTEST -PassThru
            $p.Case | Should -Be 'case 1 0x8007001F-0x20006'
            $p.Steps[0].Tool | Should -Be 'Logs -CopyLogs'
            ($p.Steps | Where-Object Tool -eq 'Check').Why | Should -Match '12 GB free'
            $p.Steps[-1].Tool | Should -Be 'Upgrade'
            @($p.Steps | Where-Object { $_.Class -eq 'Change' -and $_.AllowedNow }).Count | Should -Be 0
            $first = [array]::IndexOf(@($p.Steps.Class), 'Change')
            @($p.Steps | Select-Object -First $first | Where-Object Class -ne 'ReadOnly').Count | Should -Be 0
        }
    }
    It 'run on a host: a change tool in business hours is refused before anything is sent' {
        InModuleScope VmMaintenance {
            $script:RprRec = [pscustomobject]@{ Name = 'RPRTEST'; Platform = 'Hyper-V'; Steps = [pscustomobject]@{}; Blockers = @(); Baseline = $null; Check = [pscustomobject]@{ OS = 'Microsoft Windows Server 2016 Standard'; Build = '14393' } }
            Mock Read-VmmStore { [pscustomobject]@{ Hosts = @($script:RprRec) } }
            Mock Get-VmmTimeWindow { [pscustomobject]@{ ChangesAllowed = $false; Mode = 'Business'; ZoneLabel = 'Lisbon'; ZoneTime = [datetime]'2026-12-09 12:00'; NextChangeAt = [datetime]'2026-12-09 17:00'; UntilChangeText = '5h00m' } }
            Mock Test-VmmTcpPort { throw 'must not be called' }
            { Invoke-VmmRepair -HostName RPRTEST -Tool Sfc -Confirmed } | Should -Throw -ErrorId 'VmmRepairWindow*'
        }
    }
    It 'run on a host: the business-hours override is off by default, needs a reason and a typed OVERRIDE <HOST>' {
        InModuleScope VmMaintenance {
            $script:RprRec = [pscustomobject]@{ Name = 'RPRTEST'; Platform = 'Hyper-V'; Steps = [pscustomobject]@{}; Blockers = @(); Baseline = $null; Check = [pscustomobject]@{ OS = 'Microsoft Windows Server 2016 Standard'; Build = '14393' } }
            Mock Read-VmmStore { [pscustomobject]@{ Hosts = @($script:RprRec) } }
            Mock Get-VmmTimeWindow { [pscustomobject]@{ ChangesAllowed = $false; Mode = 'Business'; ZoneLabel = 'Lisbon'; ZoneId = 'GMT Standard Time'; ZoneTime = [datetime]'2026-12-09 12:00'; NextChangeAt = [datetime]'2026-12-09 17:00'; UntilChangeText = '5h00m' } }
            Mock Test-VmmTcpPort { $false }
            Mock Assert-VmmWindow { }
            { Invoke-VmmRepair -HostName RPRTEST -Tool Sfc -Confirmed -Override -OverrideReason 'not in use, owner confirmed' } | Should -Throw -ErrorId 'VmmRepairOverrideOff*'
            $script:VmmConfig.Repair = @{ AllowHoursOverride = $true }
            try {
                { Invoke-VmmRepair -HostName RPRTEST -Tool Sfc -Confirmed -Override -OverrideReason 'short' } | Should -Throw -ErrorId 'VmmOverrideReason*'
                Mock Read-VmmPrompt { 'OVERRIDE rprtest' }   # wrong case = cancelled
                Invoke-VmmRepair -HostName RPRTEST -Tool Sfc -Confirmed -Override -OverrideReason 'not in use, owner confirmed' 6>$null | Should -BeNullOrEmpty
                Should -Invoke Test-VmmTcpPort -Times 0 -Exactly
                Should -Invoke Assert-VmmWindow -Times 0 -Exactly
                Mock Read-VmmPrompt { 'OVERRIDE RPRTEST' }
                { Invoke-VmmRepair -HostName RPRTEST -Tool Sfc -Confirmed -Override -OverrideReason 'not in use, owner confirmed' 6>$null } | Should -Throw -ErrorId 'VmmRepairNoRoute*'
                Should -Invoke Assert-VmmWindow -Times 1 -Exactly -ParameterFilter { $Override -and $OverrideReason -eq 'not in use, owner confirmed' -and $Target -eq 'RPRTEST/Repair Sfc' }
            } finally { $script:VmmConfig.Remove('Repair') }
        }
    }
    It 'run on a host: a change tool on a client OS outside the policy (Windows 7) without orders is refused' {
        InModuleScope VmMaintenance {
            $script:RprRec = [pscustomobject]@{ Name = 'RPRCLIENT'; Platform = 'Hyper-V'; Steps = [pscustomobject]@{}; Blockers = @(); Baseline = $null; Check = [pscustomobject]@{ OS = 'Microsoft Windows 7 Professional'; Build = '7601' } }
            Mock Read-VmmStore { [pscustomobject]@{ Hosts = @($script:RprRec) } }
            Mock Get-VmmTimeWindow { [pscustomobject]@{ ChangesAllowed = $true; Mode = 'Weekend'; ZoneLabel = 'Lisbon'; ZoneTime = [datetime]'2026-12-12 12:00'; NextChangeAt = [datetime]'2026-12-12 12:00'; UntilChangeText = 'now' } }
            Mock Test-VmmTcpPort { throw 'must not be called' }
            { Invoke-VmmRepair -HostName RPRCLIENT -Tool Dism -Confirmed } | Should -Throw -ErrorId 'VmmRepairPolicy*'
            { Invoke-VmmRepair -HostName RPRCLIENT -Tool Dism -Confirmed -Override -OverrideReason 'not in use, owner confirmed' } | Should -Throw -ErrorId 'VmmRepairPolicy*'   # override never lifts the client-OS rule
        }
    }
    It 'run on a host: Windows 10 is in the upgrade policy (to Windows 11 Enterprise): the policy check passes' {
        InModuleScope VmMaintenance {
            $script:RprRec = [pscustomobject]@{ Name = 'RPRW10'; Platform = 'Hyper-V'; Steps = [pscustomobject]@{}; Blockers = @(); Baseline = $null; Check = [pscustomobject]@{ OS = 'Microsoft Windows 10 Pro'; Build = '19045' } }
            Mock Read-VmmStore { [pscustomobject]@{ Hosts = @($script:RprRec) } }
            Mock Get-VmmTimeWindow { [pscustomobject]@{ ChangesAllowed = $true; Mode = 'Weekend'; ZoneLabel = 'Lisbon'; ZoneTime = [datetime]'2026-12-12 12:00'; NextChangeAt = [datetime]'2026-12-12 12:00'; UntilChangeText = 'now' } }
            Mock Test-VmmTcpPort { $false }
            { Invoke-VmmRepair -HostName RPRW10 -Tool Dism -Confirmed 6>$null } | Should -Throw -ErrorId 'VmmRepairNoRoute*'
        }
    }
    It 'host script: Windows 8 / 8.1 / 10 / 11 are in the policy, Windows 7 is not; a client gets the image of its own edition' {
        Import-RepairFunction 'Test-ClientInPolicy'
        Import-RepairFunction 'Select-WimImage'
        foreach ($o in 'Microsoft Windows 8 Pro', 'Microsoft Windows 8.1 Enterprise', 'Microsoft Windows 10 Pro', 'Microsoft Windows 11 Pro') { Test-ClientInPolicy $o | Should -BeTrue }
        Test-ClientInPolicy 'Microsoft Windows 7 Professional' | Should -BeFalse
        $imgs = @(
            [pscustomobject]@{ Index = 1; Name = 'Windows 11 Education' }
            [pscustomobject]@{ Index = 2; Name = 'Windows 11 Enterprise' }
            [pscustomobject]@{ Index = 3; Name = 'Windows 11 Pro' }
            [pscustomobject]@{ Index = 4; Name = 'Windows 11 Pro for Workstations' }
        )
        (Select-WimImage $imgs (New-Object PSObject -Property @{ Edition = 'Professional'; OS = 'Microsoft Windows 10 Pro'; Core = $false })).Index | Should -Be 3
        (Select-WimImage $imgs (New-Object PSObject -Property @{ Edition = 'Enterprise'; OS = 'Microsoft Windows 10 Enterprise'; Core = $false })).Index | Should -Be 2
    }
    It 'run on a host: no WinRM route = a specific error pointing to the RDP way' {
        InModuleScope VmMaintenance {
            $script:RprRec = [pscustomobject]@{ Name = 'RPRTEST'; Platform = 'Hyper-V'; Steps = [pscustomobject]@{}; Blockers = @(); Baseline = $null; Check = [pscustomobject]@{ OS = 'Microsoft Windows Server 2016 Standard'; Build = '14393' } }
            Mock Read-VmmStore { [pscustomobject]@{ Hosts = @($script:RprRec) } }
            Mock Test-VmmTcpPort { $false }
            { Invoke-VmmRepair -HostName RPRTEST -Tool Check } | Should -Throw -ErrorId 'VmmRepairNoRoute*'
        }
    }
    It 'the CLI knows the repair and colour commands; the read-only ones run beside a busy vmm' {
        $t = [IO.File]::ReadAllText((Join-Path $script:repo 'VmMaintenance\Public\Invoke-VmmCli.ps1'))
        foreach ($c in "'repair'", "'repair-tools'", "'repair-plan'", "'repair-coverage'", "'repair-script'", "'colors'") { $t | Should -Match ([regex]::Escape($c) + '\s*=') }
        $t | Should -Match "'winerror', 'repair-tools', 'repair-plan', 'repair-coverage'"
    }
    It 'the main menu has R (repair) and C (colours), the host screen F' {
        [IO.File]::ReadAllText((Join-Path $script:repo 'VmMaintenance\Private\Show-VmmMainMenu.ps1')) | Should -Match "'R' \{ Show-VmmRepairScreen \}"
        [IO.File]::ReadAllText((Join-Path $script:repo 'VmMaintenance\Private\Show-VmmMainMenu.ps1')) | Should -Match "'C' \{ Show-VmmColorScreen \}"
        [IO.File]::ReadAllText((Join-Path $script:repo 'VmMaintenance\Private\Show-VmmHostScreen.ps1')) | Should -Match "'F'\s+\{ Show-VmmRepairScreen -HostName"
    }
}

Describe 'UI colours (presets and RGB codes)' {
    It 'reads #RRGGBB, #RGB, R,G,B and rgb(); refuses anything else' {
        InModuleScope VmMaintenance {
            $a = ConvertFrom-VmmRgb -Text '#1E3A5F'; "$($a.R),$($a.G),$($a.B)" | Should -Be '30,58,95'
            $a = ConvertFrom-VmmRgb -Text '#fff'; "$($a.R),$($a.G),$($a.B)" | Should -Be '255,255,255'
            $a = ConvertFrom-VmmRgb -Text ' 30, 58 ,95 '; $a.B | Should -Be 95
            $a = ConvertFrom-VmmRgb -Text 'rgb(0,0,0)'; $a.Console | Should -Be ([ConsoleColor]::Black)
            (ConvertFrom-VmmRgb -Text '#F2F2F2').Console | Should -Be ([ConsoleColor]::White)
            { ConvertFrom-VmmRgb -Text '256,0,0' } | Should -Throw -ErrorId 'VmmRgb*'
            { ConvertFrom-VmmRgb -Text 'blue' } | Should -Throw -ErrorId 'VmmRgb*'
        }
    }
    It 'contrast ratio: black on white 21, same colour 1' {
        InModuleScope VmMaintenance {
            Get-VmmContrastRatio -A @{ R = 0; G = 0; B = 0 } -B @{ R = 255; G = 255; B = 255 } | Should -Be 21
            Get-VmmContrastRatio -A @{ R = 9; G = 9; B = 9 } -B @{ R = 9; G = 9; B = 9 } | Should -Be 1
        }
    }
    It 'every preset sets every role and reads well (text/background 4.5:1 or more)' {
        InModuleScope VmMaintenance {
            $all = Get-VmmColorPreset
            @($all.Keys) | Should -Be @('Iceberg', 'Midnight', 'Graphite', 'Forest', 'Amber', 'HighContrast', 'Light')
            foreach ($k in $all.Keys) {
                foreach ($role in 'Bg', 'Text', 'Strong', 'Muted', 'Accent', 'AccentBg', 'BarBg', 'Ok', 'Warn', 'Fail') { $all[$k][$role].Console | Should -BeOfType [ConsoleColor] -Because "$k $role" }
                (Get-VmmContrastRatio -A $all[$k].Text -B $all[$k].Bg) | Should -BeGreaterOrEqual 4.5 -Because $k
                (Get-VmmContrastRatio -A $all[$k].Strong -B $all[$k].AccentBg) | Should -BeGreaterOrEqual 3 -Because "$k selected row"
            }
        }
    }
    It 'the default preset keeps the 2.23.0 colours' {
        InModuleScope VmMaintenance {
            $script:VmmThemeCache = $null
            $t = Get-VmmTheme -Refresh
            $t.Name | Should -Be 'Iceberg'
            "$($t.Roles.Bg.R),$($t.Roles.Bg.G),$($t.Roles.Bg.B)" | Should -Be '4,16,27'
            "$($t.Roles.AccentBg.R),$($t.Roles.AccentBg.G),$($t.Roles.AccentBg.B)" | Should -Be '24,92,138'
        }
    }
    It 'saves a preset and RGB overrides in the config, applies them, and -Reset clears them' {
        Set-VmmColorScheme -Preset Graphite 6>$null
        Set-VmmColorScheme -Background '#101820' -Text '230,230,230' 6>$null
        $cfg = Import-PowerShellDataFile -LiteralPath $script:cfgPath
        $cfg.UI.Theme | Should -Be 'Graphite'
        $cfg.UI.BackgroundRgb | Should -Be '#101820'
        $cfg.UI.TextRgb | Should -Be '#E6E6E6'
        InModuleScope VmMaintenance {
            $t = Get-VmmTheme
            $t.Custom | Should -BeTrue
            "$($t.Roles.Bg.R),$($t.Roles.Bg.G),$($t.Roles.Bg.B)" | Should -Be '16,24,32'
            "$($t.Roles.Text.R)" | Should -Be '230'
            $t.Roles.Muted.R | Should -BeLessThan 230   # mixed toward the background
        }
        Set-VmmColorScheme -Reset 6>$null
        $cfg = Import-PowerShellDataFile -LiteralPath $script:cfgPath
        "$($cfg.UI.BackgroundRgb)$($cfg.UI.TextRgb)" | Should -Be ''
        $cfg.UI.Theme | Should -Be 'Graphite'
        Set-VmmColorScheme -Preset Iceberg 6>$null
    }
    It 'refuses text and background that cannot be read (contrast below 2), and an unknown preset' {
        { Set-VmmColorScheme -Background '#202020' -Text '#232323' 6>$null } | Should -Throw -ErrorId 'VmmColorContrast*'
        { Set-VmmColorScheme -Preset 'Neon' 6>$null } | Should -Throw -ErrorId 'VmmColorPreset*'
        (Import-PowerShellDataFile -LiteralPath $script:cfgPath).UI.BackgroundRgb | Should -BeNullOrEmpty
    }
    It 'a bad RGB code in the config falls back to the preset and says so' {
        InModuleScope VmMaintenance {
            $script:VmmConfig.UI.BackgroundRgb = 'not-a-colour'
            $t = Get-VmmTheme -Refresh
            $t.Problem | Should -Match 'UI.BackgroundRgb'
            "$($t.Roles.Bg.R),$($t.Roles.Bg.G),$($t.Roles.Bg.B)" | Should -Be '4,16,27'
            $script:VmmConfig.UI.BackgroundRgb = ''
            [void](Get-VmmTheme -Refresh)
        }
    }
}

Describe 'Host script look (VMM-UI block: presets, RGB, menus, copy screen)' {
    BeforeAll {
        $script:uiFiles = @('VmmHostAgent.ps1', 'Fallback\VmmFallback.ps1', 'Repair\VmmRepair.ps1', 'WinError\VmmWinErrorScan.ps1') | ForEach-Object { Join-Path $script:repo ('VmMaintenance\Resources\' + $_) }
        $script:uiCut = { param($t) $b = $t.IndexOf('# VMM-UI-BEGIN'); $e = $t.IndexOf('# VMM-UI-END'); $b | Should -BeGreaterThan 0; $e | Should -BeGreaterThan $b; $t.Substring($b, $e - $b) }
        $script:uiText = & $script:uiCut $script:repairText
        $ua = [System.Management.Automation.Language.Parser]::ParseInput($script:uiText, [ref]$null, [ref]$null)
        foreach ($fn in $ua.EndBlock.Statements) { if ($fn -is [System.Management.Automation.Language.FunctionDefinitionAst]) { . ([scriptblock]::Create(($fn.Extent.Text -replace '^function\s+', 'function global:'))) } }
    }
    AfterAll { $global:Ui = $null }
    It 'is the same text in the Extractor, the Fallback, the repair tools and the error scan' {
        foreach ($f in $script:uiFiles) { (& $script:uiCut ([IO.File]::ReadAllText($f))) | Should -BeExactly $script:uiText -Because $f }
    }
    It 'is outside the Extractor steps block, so a snapshot extractor keeps it' {
        $a = [IO.File]::ReadAllText($script:uiFiles[0])
        $a.IndexOf('# VMM-UI-END') | Should -BeLessThan $a.IndexOf('# VMM-STEPS-BEGIN')
    }
    It 'uses only PowerShell 2.0 syntax and no Add-Type, no Set-Clipboard' {
        foreach ($bad in '\[pscustomobject\]', '\[ordered\]', '::new\(', '\$PSScriptRoot', 'ConvertTo-Json', '::TryParse\(', 'Add-Type', 'Set-Clipboard', '-ErrorAction\s+Ignore', '\?\?', '\?\.', 'Remove-Item', 'Start-Process', 'New-ItemProperty|Set-ItemProperty') {
            $script:uiText | Should -Not -Match $bad -Because "$bad is not allowed in the host scripts"
        }
        $script:uiText | Should -Not -Match '[^\x00-\x7E]'
        $tk = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($script:uiText, [ref]$tk, [ref]$null)
        @($tk | Where-Object { $_.Text -match '^-(i|c)?(not)?in$' -or $_.Text -match '^-sh[lr]$' }).Count | Should -Be 0
    }
    It 'Console is the default and the first preset; the shared presets have the laptop colours' {
        (Get-UiPresetNames)[0] | Should -Be 'Console'
        (New-UiTheme '' '' '').Name | Should -Be 'Console'
        $lap = InModuleScope VmMaintenance { Get-VmmColorPreset }
        foreach ($n in $lap.Keys) {
            $h = Get-UiPreset $n
            $h | Should -Not -BeNullOrEmpty -Because $n
            foreach ($r in 'Bg', 'Text', 'Accent', 'Ok', 'Warn', 'Fail') { ('{0},{1},{2}' -f $h[$r].R, $h[$r].G, $h[$r].B) | Should -Be ('{0},{1},{2}' -f $lap[$n][$r].R, $lap[$n][$r].G, $lap[$n][$r].B) -Because "$n $r" }
        }
        foreach ($n in (Get-UiPresetNames)) { $h = Get-UiPreset $n; (Get-UiContrast $h.Text $h.Bg) | Should -BeGreaterOrEqual 4.5 -Because $n }
    }
    It 'reads RGB as #RRGGBB or R,G,B and refuses anything else' {
        $c = ConvertFrom-UiRgb '#0A1F33'; "$($c.R),$($c.G),$($c.B)" | Should -Be '10,31,51'
        (ConvertFrom-UiRgb '10, 31, 51').B | Should -Be 51
        (ConvertFrom-UiRgb '255,255,255').Console | Should -Be ([ConsoleColor]'White')
        ConvertFrom-UiRgb '300,1,1' | Should -BeNullOrEmpty
        ConvertFrom-UiRgb 'blue' | Should -BeNullOrEmpty
    }
    It 'refuses unreadable text on a background and names an unknown preset' {
        $t = New-UiTheme 'Iceberg' '#000000' '#010101'
        $t.Custom | Should -BeFalse
        $t.Problem | Should -Match 'not readable'
        (New-UiTheme 'Neon' '' '').Problem | Should -Match "'Neon' is not a preset"
        $ok = New-UiTheme 'Forest' '10,31,51' '#E6EEF5'
        $ok.Custom | Should -BeTrue
        $ok.Roles.Bg.R | Should -Be 10
        $ok.Problem | Should -BeNullOrEmpty
    }
    It 'reads saved choices and ignores other lines' {
        $f = Join-Path $script:root 'VmmUi.txt'
        [IO.File]::WriteAllText($f, "Theme=Amber`r`nBackgroundRgb=1,2,3`r`nHost=should-not-matter`r`n")
        $s = Read-UiSettings $f
        $s.Theme | Should -Be 'Amber'
        $s.BackgroundRgb | Should -Be '1,2,3'
        $s.TextRgb | Should -Be ''
        $s.ContainsKey('Host') | Should -BeFalse
        (Read-UiSettings (Join-Path $script:root 'none.txt')).Theme | Should -Be ''
    }
    It 'free space: at least 50 GB before an upgrade, Lansweeper thresholds can only raise it' {
        InModuleScope VmMaintenance {
            $saved = $script:VmmConfig
            try {
                $script:VmmConfig = @{ Policy = @{}; Lansweeper = @{ CriticalGB = 32; OkGB = 40 } }
                $r = Get-VmmFreeSpaceRule
                $r.MinGB | Should -Be 50
                $r.CriticalGB | Should -Be 50
                $r.OkGB | Should -Be 50
                Get-VmmHostHealth ([pscustomobject]@{ Reachable = 'Yes'; CFreeGB = 45; PendingReboot = 'No'; Error = $null }) | Should -Be 'Critical'
                $script:VmmConfig = @{ Policy = @{ MinFreeGB = 50 }; Lansweeper = @{ CriticalGB = 60; OkGB = 80 } }
                (Get-VmmFreeSpaceRule).CriticalGB | Should -Be 60
                (Get-VmmFreeSpaceRule).OkGB | Should -Be 80
            } finally { $script:VmmConfig = $saved }
        }
        $script:repairText | Should -Match '\[int\]\$MinFreeGB = 50'
        ([IO.File]::ReadAllText((Join-Path $script:repo 'VmMaintenance\Resources\Fallback\VmmFallback.psd1'))) | Should -Match 'MinFreeGBOsUpgrade\s*=\s*50'
    }
    It 'maps the scripts'' colour names to theme roles' {
        Get-UiRole 'DarkCyan' | Should -Be 'Accent'
        Get-UiRole 'Green' | Should -Be 'Ok'
        Get-UiRole 'DarkYellow' | Should -Be 'Warn'
        Get-UiRole 'Red' | Should -Be 'Fail'
        Get-UiRole 'DarkGray' | Should -Be 'Muted'
        Get-UiRole 'White' | Should -Be 'Strong'
        Get-UiRole 'Gray' | Should -Be 'Text'
    }
    It 'every menu offers C (copy screen) and K (colours), and the Extractor never saves colours' {
        foreach ($f in $script:uiFiles) {
            $t = [IO.File]::ReadAllText($f)
            $t | Should -Match 'Copy-UiScreen' -Because $f
            $t | Should -Match 'Show-UiColorMenu' -Because $f
            $t | Should -Match 'Initialize-Ui ' -Because $f
            $t | Should -Match 'Restore-UiConsole' -Because $f
            foreach ($p in 'Theme', 'BackgroundRgb', 'TextRgb', 'ClearScreen') { $t | Should -Match ('\[string\]\$' + $p + ' = ') -Because "$f -$p" }
        }
        ([IO.File]::ReadAllText($script:uiFiles[0])) | Should -Match "Show-UiColorMenu '' -NoSave"
        ([IO.File]::ReadAllText($script:uiFiles[0])) | Should -Not -Match "Show-UiColorMenu 'C:"
        ([IO.File]::ReadAllText($script:uiFiles[0])) | Should -Not -Match 'function Save-UiSettings' -Because 'the snapshot extractor writes nothing but its result file'
        foreach ($f in $script:uiFiles[1..3]) { ([IO.File]::ReadAllText($f)) | Should -Match 'function Save-UiSettings' -Because $f }
    }
    It 'no question and no colour codes without a console (-NonInteractive): menus stay out of the report' {
        $r = Invoke-Repair @('-Tool', 'Check', '-DryRun', '-NoFile', '-Theme', 'Amber')
        $r.Out | Should -Not -Match 'Clear the screen'
        $r.Out | Should -Not -Match ([regex]::Escape([string][char]27))
    }
}
