<#
    Pester 5: Windows error codes of failed upgrades, setup runs and updates (0xC1900101-0x4000D, 0x800F0922...).
    Host side (Get-WinErrorInfo, Get-WinUpgradeError in the Extractor and the Fallback, same text in both) with
    mocked event logs and sample setup logs in a temp folder; laptop side (import, health, vmm winerror, ticket,
    error hint, daily report column). No host, Azure, SQL or network is touched.
    Run:
        Invoke-Pester -Path .\tests\WinError.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:repo = Split-Path -Path $PSScriptRoot -Parent
    $script:agentPath = Join-Path $script:repo 'VmMaintenance\Resources\VmmHostAgent.ps1'
    $script:fbPath = Join-Path $script:repo 'VmMaintenance\Resources\Fallback\VmmFallback.ps1'
    $script:agentText = [IO.File]::ReadAllText($script:agentPath)
    $script:fbText = [IO.File]::ReadAllText($script:fbPath)
    $script:scanPath = Join-Path $script:repo 'VmMaintenance\Resources\WinError\VmmWinErrorScan.ps1'
    $script:scanText = [IO.File]::ReadAllText($script:scanPath)
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:agentPath, [ref]$null, [ref]$null)
    foreach ($n in 'Get-WinErrorInfo', 'Get-WinRootCause', 'Get-WinCaseKb', 'Get-WinErrorCases', 'Get-WinCaseCard', 'Show-WinCaseLine', 'Get-WinHumanLine', 'Get-WinCaseClues', 'Get-WinDevProblem', 'Get-WinInfFacts', 'Get-WinDriverCheck', 'Get-WinFileCheck', 'Get-WinCaseDeep', 'Add-WinCaseDeep', 'Get-WinStepText', 'Get-Wmi', 'Read-FileTail', 'Get-WinUpgradeError', 'ConvertTo-WinErrorLines', 'Protect-Text') {
        $fn = $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true) | Select-Object -First 1
        . ([scriptblock]::Create($fn.Extent.Text))
    }
    $script:Inv = [Globalization.CultureInfo]::InvariantCulture
    $script:isWin = ($PSVersionTable.PSEdition -eq 'Desktop') -or $IsWindows

    $script:mod = Import-Module (Join-Path $script:repo 'VmMaintenance\VmMaintenance.psd1') -Force -PassThru
    $script:root = Join-Path ([IO.Path]::GetTempPath()) ('vmm-winerr-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path (Join-Path $root 'data'), (Join-Path $root 'reports') -Force | Out-Null
    InModuleScope VmMaintenance -Parameters @{ Root = $script:root; IsWin = $script:isWin } {
        $script:SavedCfg = $script:VmmConfig
        $script:VmmConfig = @{ Log = @{ ToFile = $false }; Paths = @{ DataDir = (Join-Path $Root 'data'); ReportDir = (Join-Path $Root 'reports') } }
        if (-not $IsWin) {
            function script:Protect-VmmDpapi { param([byte[]]$Bytes) return , $Bytes }
            function script:Unprotect-VmmDpapi { param([byte[]]$Bytes, [string]$Source) return , $Bytes }
        }
    }
    function script:New-Result([string]$Name, [string[]]$Extra) {
        $text = (@("Name=$Name", 'OS=Microsoft Windows Server 2016 Standard', 'Lang=en-US', 'Version=10.0.14393', 'Build=14393', 'SP=0',
                   'Manufacturer=Microsoft Corporation', 'Model=Virtual Machine', 'Platform=Hyper-V', 'CTotalGB=127', 'CFreeGB=60',
                   'PendingReboot=No', 'Sql=', 'LastBoot=2026-11-01T06:00:00Z', 'ProductType=3', 'Mode=Snapshot') + $Extra) -join "`n"
        'VMM1|' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text))
    }
}

AfterAll {
    InModuleScope VmMaintenance { Exit-VmmInstanceLock; $script:VmmConfig = $script:SavedCfg }
    Remove-Item -LiteralPath $script:root -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Module VmMaintenance -ErrorAction SilentlyContinue
}

Describe 'Error table (host side)' {
    It 'is the same text in the Extractor and the Fallback' {
        $cut = { param($t) $b = $t.IndexOf('# VMM-WINERROR-BEGIN'); $e = $t.IndexOf('# VMM-WINERROR-END'); $b | Should -BeGreaterThan 0; $e | Should -BeGreaterThan $b; $t.Substring($b, $e - $b) }
        (& $cut $script:fbText) | Should -BeExactly (& $cut $script:agentText)
        (& $cut $script:scanText) | Should -BeExactly (& $cut $script:agentText)
    }
    It 'is outside the steps block, so a snapshot extractor keeps it' {
        $script:agentText.IndexOf('# VMM-WINERROR-END') | Should -BeLessThan $script:agentText.IndexOf('# VMM-STEPS-BEGIN')
    }
    It 'decodes a rollback with its extend code: phase, operation and the specific fix' {
        $i = Get-WinErrorInfo '0xC1900101' '0x4000D'
        $i.Full | Should -Be '0xC1900101-0x4000D'
        $i.Name | Should -Be 'MOSETUP_E_SETUP_PLATFORM'
        $i.Family | Should -Be 'Windows setup'
        $i.Phase | Should -Match '^OOBE boot'
        $i.Operation | Should -Be 'Migrate data'
        $i.Hint | Should -Match 'setupmem\.dmp'
    }
    It 'reads phase and operation of other extend codes' {
        (Get-WinErrorInfo 'c1900101' '20017').Phase | Should -Match '^SafeOS'
        (Get-WinErrorInfo 'c1900101' '20017').Operation | Should -Be 'Boot'
        (Get-WinErrorInfo '0xC1900101' '0x30018').Operation | Should -Be 'Sysprep'
        (Get-WinErrorInfo '0x8007042B' '0x4001E').Operation | Should -Be 'Pre-OOBE'
    }
    It 'names servicing, Windows Update and Win32 codes' {
        (Get-WinErrorInfo '0x800F0922' '').Name | Should -Be 'CBS_E_INSTALLERS_FAILED'
        (Get-WinErrorInfo '0x800F0922' '').Family | Should -Be 'Servicing (CBS)'
        (Get-WinErrorInfo '0x8024402C' '').Family | Should -Be 'Windows Update'
        (Get-WinErrorInfo '0xC1900208' '').Hint | Should -Match 'CompatData'
        (Get-WinErrorInfo '0x80070057' '').Name | Should -Be 'WIN32_87'
        (Get-WinErrorInfo '0x80070057' '').Family | Should -Be 'Windows (Win32)'
    }
    It 'reads a bare Win32 code (0x0000001F) as its HRESULT and keeps the code as found' {
        $i = Get-WinErrorInfo '0x0000001F' ''
        $i.Code | Should -Be '0x0000001F'
        $i.Name | Should -Be 'ERROR_GEN_FAILURE (Win32)'
        $i.Family | Should -Be 'Windows (Win32)'
        (Get-WinErrorInfo '0x00000005' '').Name | Should -Be 'E_ACCESSDENIED (Win32)'
        (Get-WinErrorInfo '0x00000004' '').Name | Should -Match '^WIN32_4 \(passed on\)'
    }
    It 'names the setup cancel and download codes seen after a rollback' {
        (Get-WinErrorInfo '0xC1900110' '').Name | Should -Be 'MOSETUP_E_EULA_CANCEL'
        (Get-WinErrorInfo '0xC1900110' '').Hint | Should -Match 'consequence'
        (Get-WinErrorInfo '0xC1800104' '').Name | Should -Be 'SETUP_DOWNLOAD_TASK_CANCELLED'
        (Get-WinErrorInfo '0xC1900107' '').Name | Should -Not -Be ''
    }
    It 'takes phase and operation from the log when there is no extend code' {
        $i = Get-WinErrorInfo '0x0000001F' '' 'setuperr.log (Panther\NewOs)' 'Error SP CMigApply::DoMigApply: Cannot apply user data [0x0000001F]'
        $i.Phase | Should -Match '^First boot.* or OOBE boot.*\(from the log\)$'   # data is applied in the new Windows
        $i.Operation | Should -Be 'Migrate data (from the log)'
        (Get-WinErrorInfo '0xC1900101' '' 'setuperr.log (Rollback)' 'Error SP Rollback failed').Phase | Should -Match '\(from the log\)$'
        (Get-WinErrorInfo '0xC1800104' '' 'setupact.log' 'Error MOUPG CDlpTask::Cancel(1234): Result = 0xC1800104').Operation | Should -Be 'Download updates (from the log)'
        (Get-WinErrorInfo '0xC1900101' '0x4000D' 'setuperr.log (Rollback)' 'x').Phase | Should -Match '^OOBE boot'   # the extend code wins
    }
    It 'decodes gle= on the log line' {
        (Get-WinErrorInfo '0x80070004' '' 'setuperr.log' 'Error SP Apply failed [gle=0x00000005]').Gle | Should -Match '^0x00000005 \(Win32 5'
        (Get-WinErrorInfo '0x80070004' '' 'setuperr.log' 'no gle here').Gle | Should -Be ''
    }
    It 'names a broken user profile in MigApply as the probable cause; rollback and cancel codes are consequences' {
        $t0 = [DateTime]'2026-12-01T10:00:00'
        $at = { param([int]$m) $t0.AddMinutes($m).ToString('yyyy-MM-ddTHH:mm:ssZ') }
        $sid = 'S-1-5-21-1000-1000-1000-1001'
        $list = @(
            (New-Object PSObject -Property @{ Code = '0xC1900101'; Extend = ''; Source = 'setuperr.log (Rollback)'; At = (& $at 30); Detail = 'Error SP Rollback started 0xC1900101' }),
            (New-Object PSObject -Property @{ Code = '0x80070004'; Extend = ''; Source = 'setuperr.log (Panther\NewOs)'; At = (& $at 1); Detail = 'Error SP Operation failed: Apply migration data. Error: 0x80070004' }),
            (New-Object PSObject -Property @{ Code = '0x0000001F'; Extend = ''; Source = 'setuperr.log (Panther\NewOs)'; At = (& $at 0); Detail = ('Error MIG CMigApply::DoApply: Can''t switch to requested user context: ' + $sid + '. [0x0000001F]') }),
            (New-Object PSObject -Property @{ Code = '0xC1900110'; Extend = ''; Source = 'setupact.log'; At = (& $at 40); Detail = 'Error MOUPG Result = 0xC1900110' }),
            (New-Object PSObject -Property @{ Code = '0x800F0805'; Extend = ''; Source = 'CBS.log'; At = (& $at -5); Detail = 'Error CBS failed [HRESULT = 0x800f0805]' }),
            (New-Object PSObject -Property @{ Code = '0x80070070'; Extend = ''; Source = 'setuperr.log'; At = '2026-10-01T10:00:00Z'; Detail = 'Error SP not enough space, older attempt' })
        )
        $c = Get-WinRootCause $list
        $c.Code | Should -Be '0x0000001F'
        $c.Why | Should -Match 'user profile'
        $c.Why | Should -Match ([regex]::Escape($sid))
        $c.Fix | Should -Match 'ProfileList'
        $c.Fix | Should -Match '\$WINDOWS\.~BT'
        $c.Operation | Should -Be 'Migrate data (from the log)'
        Get-WinRootCause @($list[0], $list[3]) | Should -BeNullOrEmpty   # only consequences: no cause named
    }
    It 'groups an attempt into one case: root code, consequences, timeline, ranked causes with research' {
        $list = @(
            (New-Object PSObject -Property @{ Code = '0xC1900110'; Extend = ''; Source = 'setupact.log'; At = '2026-12-01T10:41:00Z'; Detail = 'Error MOUPG Result = 0xC1900110' }),
            (New-Object PSObject -Property @{ Code = '0x0000001F'; Extend = ''; Source = 'setuperr.log (Panther\NewOs)'; At = '2026-12-01T10:00:00Z'; Detail = 'Error MIG CMigApply: Can''t switch to requested user context: S-1-5-21-1000-1000-1000-1001. [0x0000001F]' }),
            (New-Object PSObject -Property @{ Code = '0xC1900101'; Extend = '0x4000D'; Source = 'setuperr.log'; At = '2026-11-20T09:00:00Z'; Detail = 'Result = 0xC1900101 - 0x4000D' }),
            (New-Object PSObject -Property @{ Code = '0x800F0922'; Extend = ''; Source = 'CBS.log (Windows\Logs\CBS)'; At = '2026-12-01T10:05:00Z'; Detail = 'Error CBS Failed [HRESULT = 0x800f0922]' })
        )
        $cs = @(Get-WinErrorCases $list)
        $cs.Count | Should -Be 3
        $cs[0].Id | Should -Be 1
        $up = @($cs | Where-Object { $_.Kind -eq 'Upgrade' -and $_.Id -eq 1 })[0]
        $up.Root.Code | Should -Be '0x0000001F'
        @($up.Entries).Count | Should -Be 2
        @($up.Entries | Where-Object { $_.Role -eq 'Root' }).Code | Should -Be '0x0000001F'
        @($up.Entries | Where-Object { $_.Role -eq 'Side effect' }).Code | Should -Be '0xC1900110'
        @($up.Causes)[0].Cause | Should -Be 'Broken or orphaned user profile'
        @($up.Causes)[0].Steps.Count | Should -BeGreaterThan 2
        @($up.Causes)[0].Link | Should -Match '^https://learn\.microsoft\.com/'
        @($up.Causes | ForEach-Object { $_.Cause }) | Should -Not -Contain 'Consequence of an earlier failure'   # only causes with evidence
        $old = @($cs | Where-Object { $_.Id -eq 3 })[0]
        @($old.Causes | ForEach-Object { $_.Cause }) | Should -Contain 'Driver or data that cannot migrate in the second boot'
        @($cs | Where-Object { $_.Kind -eq 'Update' }).Root.Code | Should -Be '0x800F0922'
        $card = @(Get-WinCaseCard $up | ForEach-Object { $_[1] }) -join "`n"
        $card | Should -Match '^CASE 1  Upgrade failure'
        $card | Should -Match 'How it happened'
        $card | Should -Not -Match '[^\x00-\x7E]'
        @(Get-WinErrorCases @()).Count | Should -Be 0
    }
    It 'splits a cancelled run from a later failed run, dedupes setuperr/setupact and keeps the report short' {
        $sid = 'S-1-5-21-1000-1000-1000-1001'
        $mk = { param($c, $src, $at, $d) New-Object PSObject -Property @{ Code = $c; Extend = ''; Source = $src; At = $at; Detail = $d } }
        $mig = "Error MIG MigApply caught exception: Win32Exception: Can't switch to requested user context: $sid.: A device attached to the system is not functioning. [0x0000001F] int __cdecl Mig::CKnowledgeManager::FillDestMigInfo(class Mig::CPlatform *,class X *)"
        $list = @(
            (& $mk '0x800704C7' 'setuperr.log (Windows\Panther\NewOs)' '2026-12-03T20:45:50Z' 'Error MOUPG CDlpActionImpl<class A<class B> >::ExecuteResponse(1407): Result = 0x800704C7'),
            (& $mk '0xC1900110' 'setuperr.log (Windows\Panther\NewOs)' '2026-12-03T20:45:51Z' 'Error MOUPG CSetupHost::Execute(564): Result = 0xC1900110'),
            (& $mk '0x8007007E' 'setuperr.log ($WINDOWS.~BT\Sources\Panther)' '2026-12-03T22:17:36Z' 'Error SP SPValidateMigratedServices: Error: 0x0000007E'),
            (& $mk '0x8007001F' 'setuperr.log ($WINDOWS.~BT\Sources\Panther)' '2026-12-03T22:26:10Z' $mig),
            (& $mk '0x8007001F' 'setupact.log ($WINDOWS.~BT\Sources\Panther)' '2026-12-03T22:26:10Z' $mig),
            (& $mk '0x80070004' 'setuperr.log ($WINDOWS.~BT\Sources\Panther)' '2026-12-03T22:26:10Z' 'Error SP pSPExecuteApply: Apply operation failed. Error: 0x00000004'),
            (& $mk '0x80070005' 'setuperr.log ($WINDOWS.~BT\Sources\Rollback)' '2026-12-03T22:28:07Z' 'Error IBSLIB OSRollbackService MoveOrCopyDirectory failed.[gle=0x00000005]'),
            (& $mk '0x800705B4' 'setuperr.log ($WINDOWS.~BT\Sources\Rollback)' '2026-12-03T22:35:11Z' 'Error MOUPG CSetupHost::ExecuteDiagnosticAnalysis(1911): Result = 0x800705B4')
        )
        $cs = @(Get-WinErrorCases $list)
        $cs.Count | Should -Be 2
        $c1 = $cs[0]; $c2 = $cs[1]
        $c1.Root.Code | Should -Be '0x8007001F'
        @($c1.Entries | Where-Object { $_.Code -eq '0x8007001F' }).Count | Should -Be 1   # setuperr + setupact = one entry
        @($c1.Entries | Where-Object { $_.Code -eq '0x8007001F' })[0].Source | Should -Match 'also setupact\.log'
        @($c1.Entries | Where-Object { $_.Code -eq '0x80070005' }).Role | Should -Be 'Side effect'   # access denied during rollback
        @($c1.Entries | Where-Object { $_.Code -eq '0x8007007E' }).Role | Should -Be 'Before'
        (@($c1.Causes | ForEach-Object { $_.Cause }) -join '|') | Should -Be 'Broken or orphaned user profile'
        @($c2.Entries | ForEach-Object { $_.Code }) | Should -Contain '0xC1900110'
        $card = @(Get-WinCaseCard $c1 | ForEach-Object { $_[1] })
        $card.Count | Should -BeLessThan 30   # one screen
        ($card -join "`n") | Should -Not -Match '__cdecl|class Mig'
        ($card -join "`n") | Should -Match ([regex]::Escape($sid))
        ($card -join "`n") | Should -Match 'After that: setup rolled back to the old Windows; 2 side-effect code'
        (Get-WinErrorInfo '0x80070004' '').Name | Should -Not -Match 'TOO_MANY_OPEN_FILES'
        (Get-WinErrorInfo '0xC1900110' '').Plain | Should -Be 'setup ended (cancelled)'
        Get-WinHumanLine 'Error X CDlpActionImpl<class A<class B<class C> > >::Run(1): Result = 0x1' | Should -Be 'Error X CDlpActionImpl::Run(1): Result = 0x1'
    }
    It 'digs into a driver named by setup: oemN.inf (also when masked), its INF, devices, setupapi.dev.log and a specific fix' {
        $saved = $env:SystemRoot
        try {
            $win = Join-Path $TestDrive 'Windows'; New-Item -ItemType Directory -Path (Join-Path $win 'INF') -Force | Out-Null
            $env:SystemRoot = $win
            $Script:WinSysReg = 'HKLM:\SOFTWARE\VmmTestNoSuchKey'   # never the runner's own driver database
            Set-Content -LiteralPath (Join-Path (Join-Path $win 'INF') 'setupapi.dev.log') -Value @('>>>  [Device Install - ROOT\SYSTEM\0001]', '>>>  Section start 2026/11/30 10:00:00.123', '     dvi: oem9.inf', '!!!  dvi: Driver package not found', '<<<  Section end', '<<<  [Exit status: FAILURE(0xe0000203)]')
            function Get-Wmi([string]$Class, [string]$Filter) { if ($Class -eq 'Win32_PnPSignedDriver') { New-Object PSObject -Property @{ DeviceID = 'ROOT\SYSTEM\0001'; DriverProviderName = 'Contoso'; DriverVersion = '1.2.3'; DeviceClass = 'SYSTEM' } } }
            $line = "Error      [0x0808fe] MIG    Plugin {plugin-id}: Unable to determine inbox status of driver 'oem9.---' for 'ROOT\SYSTEM\0001'. Error = 0x00000002"
            $cl = Get-WinCaseClues @($line)
            $cl.Infs | Should -Be @('oem9.inf')
            $cl.Devices | Should -Be @('ROOT\SYSTEM\0001')
            (Get-WinRootCause @((New-Object PSObject -Property @{ Code = '0x80070002'; Extend = ''; Source = 'setuperr.log ($WINDOWS.~BT\Sources\Panther)'; At = '2026-12-03T19:51:55Z'; Detail = $line }))).Why | Should -Match 'driver package oem9\.inf'
            # Orphaned: the INF is gone
            $Script:WinDeepCache = @{}
            $d = Get-WinDriverCheck 'oem9.inf' @('ROOT\SYSTEM\0001')
            $d.Severity | Should -Be 'Bad'
            $d.Cause | Should -Match '^Orphaned driver package oem9\.inf \(Contoso\)'
            ($d.Facts -join '|') | Should -Match 'oem9\.inf: MISSING'
            ($d.Facts -join '|') | Should -Match 'software device'
            ($d.Facts -join '|') | Should -Match 'setupapi\.dev\.log: .*FAILURE\(0xe0000203\) - dvi: Driver package not found'
            ($d.Steps -join '|') | Should -Match 'pnputil /delete-driver oem9\.inf /uninstall /force'
            # Present and intact: the driver itself is suspect, provider from the INF strings
            Set-Content -LiteralPath (Join-Path (Join-Path $win 'INF') 'oem9.inf') -Value @('[Version]', 'Class=System', 'Provider=%Mfg%', 'DriverVer=01/02/2020,1.2.3', 'CatalogFile=x.cat', '[Strings]', 'Mfg="Contoso Ltd"')
            $d2 = Get-WinDriverCheck 'oem9.inf' @('ROOT\SYSTEM\0001')
            $d2.Severity | Should -Be 'Warn'
            $d2.Facts[0] | Should -Match 'provider Contoso Ltd, class System, version 1\.2\.3 \(01/02/2020\)'
            # The case: the host check comes first in the causes, the TL;DR and the card
            Remove-Item -LiteralPath (Join-Path (Join-Path $win 'INF') 'oem9.inf')
            $Script:WinDeepCache = @{}
            $e = New-Object PSObject -Property @{ Code = '0x80070002'; Extend = ''; Source = 'setuperr.log ($WINDOWS.~BT\Sources\Panther)'; At = '2026-12-03T19:51:55Z'; Detail = $line }
            $c = @(Get-WinErrorCases @($e))[0]
            [void](Add-WinCaseDeep $c)
            @($c.Causes)[0].Cause | Should -Match '^Orphaned driver package oem9\.inf'
            @($c.Causes | Where-Object { $_.Cause -eq 'Driver package that setup cannot carry over' }).Count | Should -Be 0
            $card = @(Get-WinCaseCard $c | ForEach-Object { $_[1] }) -join "`n"
            $card | Should -Match 'Checked on this host \(read-only\)'
            $card | Should -Match 'Setup step: Collecting the drivers, data and settings to carry over, in the old Windows, before the first restart'
            $card | Should -Not -Match 'Downlevel'
        } finally { $env:SystemRoot = $saved; $Script:WinDeepCache = @{}; $Script:WinSysReg = $null }
    }
    It 'checks a file named by setup: missing, and who owns it' {
        $f = Get-WinFileCheck (Join-Path $TestDrive 'nope.sys')
        $f.Severity | Should -Be 'Bad'
        ($f.Facts -join '|') | Should -Match 'MISSING'
        (Get-WinCaseClues @('Error SP Failed to open C:\Windows\System32\drivers\abc.sys. Error: 0x80070002')).Files | Should -Be @('C:\Windows\System32\drivers\abc.sys')
    }
    It 'the research table has a cause, research, steps and a Microsoft Learn link in every row' {
        $r = @(Get-WinCaseKb '0xC1900101-0x30018 x' @('0x80070070 not enough space', '0xC1900208 CompatData', '0x80073712 x', '0xC1900107 x', 'driver foo.sys failed'))
        $r.Count | Should -BeGreaterThan 5
        foreach ($x in $r) { $x.Cause | Should -Not -BeNullOrEmpty; $x.Research | Should -Not -BeNullOrEmpty; @($x.Steps).Count | Should -BeGreaterThan 0; $x.Link | Should -Match '^https://learn\.microsoft\.com/' }
        $r[0].Cause | Should -Be 'A device driver stopped responding'
        $r[0].From | Should -Be 'root code'
    }
    It 'gives nothing for text that is not a code' {
        (Get-WinErrorInfo 'not a code' '').Code | Should -Be ''
        (Get-WinErrorInfo 'not a code' '').Full | Should -Be ''
    }
    It 'every built-in text is ASCII' {
        $script:agentText | Should -Not -Match '[^\x00-\x7E]'
    }
}

Describe 'Reading the codes on the host' {
    BeforeAll {
        $script:fake = Join-Path ([IO.Path]::GetTempPath()) ('vmm-winerr-host-' + [guid]::NewGuid().ToString('N'))
        $script:savedDrive = $env:SystemDrive; $script:savedRoot = $env:SystemRoot
        New-Item -ItemType Directory -Force -Path (Join-Path $script:fake '$WINDOWS.~BT\Sources\Panther'), (Join-Path $script:fake 'Windows\Logs\CBS') | Out-Null
        $now = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        [IO.File]::WriteAllText((Join-Path $script:fake '$WINDOWS.~BT\Sources\Panther\setuperr.log'),
            "$now, Error                 SP     Operation failed: Add [1] Apply Image. $('x' * 300) Error: 0x80070002`r`n$now, Error                 MIG    CMigApply: Can't switch to requested user context: S-1-5-21-1000-1000-1000-1001. [0x0000001F]`r`n$now, Error                 SP     Apply failed. Error: 0x8007001F`r`n$now, Error  MOUPG  CSetupManager::Execute(229): Result = 0xC1900101 - 0x4000D`r`n")
        [IO.File]::WriteAllText((Join-Path $script:fake 'Windows\Logs\CBS\CBS.log'),
            "$now, Info  CBS  noise 0x80070005`r`n$now, Info                  CBS    Failed to OpenPackage [HRESULT = 0x800f0805 - CBS_E_INVALID_PACKAGE]`r`n$now, Error CBS  Failed to execute advanced installers [HRESULT = 0x800f0922 - CBS_E_INSTALLERS_FAILED]`r`n")
        $env:SystemDrive = $script:fake; $env:SystemRoot = (Join-Path $script:fake 'Windows')
        function script:Get-WinEvent {
            param($FilterHashtable, $MaxEvents, $ErrorAction)
            if ($FilterHashtable.LogName -eq 'Application') {
                return [pscustomobject]@{ TimeCreated = (Get-Date).AddDays(-1); Properties = @()
                    Message = "Fault bucket , type 0`r`nEvent Name: WinSetupDiag02`r`nResponse: Not available`r`n`r`nProblem signature:`r`nP1: 1`r`nP2: 5`r`nP3: 9`r`nP4: 1`r`nP5: 0xc1900101`r`nP6: 0x30018`r`nP7: 14393`r`nP8: `r`nP9: 17763`r`nP10: rs5_release" }
            }
            if ($FilterHashtable.LogName -eq 'System') {
                return [pscustomobject]@{ TimeCreated = (Get-Date); Message = 'Installation Failure: Windows failed to install the following update with error 0x800F0922: 2026-11 Cumulative Update (KB5099999).'
                    Properties = @([pscustomobject]@{ Value = '0x800f0922' }, [pscustomobject]@{ Value = '2026-11 Cumulative Update (KB5099999)' }) }
            }
            $e = New-Object System.Exception 'No events were found'
            throw (New-Object System.Management.Automation.ErrorRecord($e, 'NoMatchingEventsFound,Microsoft.PowerShell.Commands.GetWinEventCommand', 'ObjectNotFound', $null))
        }
        $script:found = Get-WinUpgradeError 90 0
        $script:foundLog = Get-WinUpgradeError 90 2
    }
    AfterAll {
        Remove-Item Function:\Get-WinEvent -ErrorAction SilentlyContinue
        $env:SystemDrive = $script:savedDrive; $env:SystemRoot = $script:savedRoot
        Remove-Item -LiteralPath $script:fake -Recurse -Force -ErrorAction SilentlyContinue
    }
    It 'reads the upgrade summary event: result code, extend code and builds' {
        $e = @($script:found.Errors | Where-Object { $_.Extend -eq '0x30018' })
        $e.Count | Should -Be 1
        $e[0].Code | Should -Be '0xC1900101'
        $e[0].Detail | Should -Match 'Failure, rollback, build 14393 to 17763'
    }
    It 'reads a Windows Update failure with the update title, and names CBS.log as a second place' {
        $e = @($script:found.Errors | Where-Object { $_.Code -eq '0x800F0922' })
        $e.Count | Should -Be 1
        $e[0].Detail | Should -Match 'KB5099999'
        $e[0].Source | Should -Match 'also CBS\.log'
    }
    It 'reads the error lines of setuperr.log (on Windows, where the paths exist)' -Skip:(-not $script:isWin) {
        $e = @($script:found.Errors | Where-Object { $_.Extend -eq '0x4000D' })
        $e.Count | Should -Be 1
        $e[0].Source | Should -Match 'setuperr\.log'
        @($script:found.Errors | Where-Object { $_.Code -eq '0x80070002' }).Count | Should -Be 1
        @($script:found.Errors | Where-Object { $_.Code -eq '0x80070005' }).Count | Should -Be 0   # an Info line is not an error
        @($script:found.Errors | Where-Object { $_.Code -eq '0x800F0805' }).Count | Should -Be 0   # 'Failed' on a CBS Info line is not an error
        @($script:found.Errors | Where-Object { ($_.Code -replace '^0x0000', '0x8007') -eq '0x8007001F' }).Count | Should -Be 1   # 0x1F and 0x8007001F once
        $script:found.Cause.Code | Should -Be '0x8007001F'   # bare Win32 codes are read as their HRESULT
        $script:found.Cause.Why | Should -Match 'user profile'
        @(ConvertTo-WinErrorLines $script:found | Where-Object { $_ -like 'WinErrorCause=0x8007001F|*' }).Count | Should -Be 1
    }
    It 'keeps the code of a long log line instead of cutting it off' -Skip:(-not $script:isWin) {
        $e = @($script:found.Errors | Where-Object { $_.Code -eq '0x80070002' })
        $e[0].Detail | Should -Match '0x80070002'
    }
    It 'carries no log lines by default; only with SetupLogLines' {
        @($script:found.Log).Count | Should -Be 0
        if ($script:isWin) { @($script:foundLog.Log).Count | Should -BeGreaterThan 0 }
    }
    It 'writes WinError lines the laptop reads (Code|Extend|Source|At|Detail)' {
        $l = @(ConvertTo-WinErrorLines $script:found)
        @($l | Where-Object { $_ -like 'WinError=*' }).Count | Should -Be @($script:found.Errors).Count
        foreach ($x in @($l | Where-Object { $_ -like 'WinError=*' })) { @($x.Substring(9) -split '\|').Count | Should -Be 5 }
        @($l | Where-Object { $_ -like 'WinErrorLog=*' }).Count | Should -Be 0
    }
}

Describe 'Fallback' {
    BeforeAll {
        $fa = [System.Management.Automation.Language.Parser]::ParseFile($script:fbPath, [ref]$null, [ref]$null)
        foreach ($fn in $fa.EndBlock.Statements) { if ($fn -is [System.Management.Automation.Language.FunctionDefinitionAst]) { . ([scriptblock]::Create($fn.Extent.Text)) } }
        $script:StepIds = @('Snapshot', 'Precheck', 'WindowsPatch', 'SqlPatch', 'SqlUpgrade', 'OsUpgrade', 'Disk', 'Postcheck', 'Finish')
        $script:fbData = Read-Companion (Join-Path (Split-Path $script:fbPath) 'VmmFallback.psd1')
    }
    It 'the companion file turns the bulky logs off by default' {
        $script:fbData.Settings.SetupLogLines | Should -Be 0
        $script:fbData.Settings.CopySetupLogs | Should -BeFalse
        $script:fbData.Settings.WinErrorDays | Should -BeGreaterThan 0
        @(Test-Companion $script:fbData) | Should -BeNullOrEmpty
    }
    It 'refuses bad values for the new settings' {
        $d = Read-Companion (Join-Path (Split-Path $script:fbPath) 'VmmFallback.psd1')
        $d.Settings.SetupLogLines = 500; $d.Settings.CopySetupLogs = 'yes'; $d.Settings.WinErrorDays = 0
        $p = (@(Test-Companion $d) -join "`n")
        $p | Should -Match 'Settings\.SetupLogLines'
        $p | Should -Match 'Settings\.CopySetupLogs'
        $p | Should -Match 'Settings\.WinErrorDays'
    }
    It 'names the Windows error behind a setup exit code' {
        (Get-NativeVerdict 'Windows setup' -1047526904).Message | Should -Match 'MOSETUP_E_COMPAT_INSTALLREQ_BLOCK'
        (Get-NativeVerdict 'Windows setup' ([Convert]::ToInt32('C1900101', 16))).Message | Should -Match 'MOSETUP_E_SETUP_PLATFORM'
        (Get-NativeVerdict 'wusa' 0).Message | Should -Be 'wusa: done'
    }
    It 'SetupLogLines: 0 unless set, 20 with -SetupLogs' {
        $SetupLogs = $false; Get-SetupLogLines @{ SetupLogLines = 0 } | Should -Be 0
        Get-SetupLogLines @{ SetupLogLines = 5 } | Should -Be 5
        $SetupLogs = $true; Get-SetupLogLines @{ SetupLogLines = 0 } | Should -Be 20
    }
}

Describe 'Laptop' {
    BeforeAll {
        & $script:mod { param($n) Import-VmmFleet -Name $n | Out-Null } @('WE-FAIL', 'WE-CLEAN')
        $script:line = New-Result 'WE-FAIL' @(
            'WinError=0xC1900101|0x4000D|setuperr.log ($WINDOWS.~BT\Sources\Panther)|2026-12-01T10:00:05Z|Error MOUPG CSetupManager::Execute(229): Result = 0xC1900101 - 0x4000D',
            'WinError=0x800F0922||Windows Update (System event 20)|2026-12-04T08:00:00Z|Install failed: 2026-11 Cumulative Update (KB5099999)',
            'WinError=not-a-code||evil|x|y',
            'WinErrorNote=setuperr.log ($WINDOWS.~BT\Sources\Rollback): not readable without administrator rights',
            'WinErrorLog=CBS.log (Windows\Logs\CBS): Error CBS Failed to execute advanced installers [HRESULT = 0x800f0922]')
        & $script:mod { param($l) Import-VmmCollectorResult -Line $l } $script:line
        & $script:mod { param($l) Import-VmmCollectorResult -Line $l } (New-Result 'WE-CLEAN' @())
        $script:recs = & $script:mod { Read-VmmStore }
        $script:fail = $script:recs.Hosts | Where-Object Name -eq 'WE-FAIL'
        $script:clean = $script:recs.Hosts | Where-Object Name -eq 'WE-CLEAN'
    }
    It 'imports and decodes the codes, drops what is not a code' {
        @($script:fail.Check.WinErrors).Count | Should -Be 2
        $e = @($script:fail.Check.WinErrors | Where-Object Code -eq '0xC1900101')[0]
        $e.Full | Should -Be '0xC1900101-0x4000D'
        $e.Phase | Should -Match '^OOBE boot'
        $e.Operation | Should -Be 'Migrate data'
        $e.Source | Should -Match 'setuperr\.log'
        $e.At | Should -Be '2026-12-01 10:00:05 UTC'
        $script:fail.Check.WinErrorNotes | Should -Match 'administrator'
        @($script:fail.Check.WinErrorLog).Count | Should -Be 1
    }
    It 'a host with a Windows error is Warn; a clean one stays OK' {
        $script:fail.Health | Should -Be 'Warn'
        $script:clean.Health | Should -Be 'OK'
        @($script:clean.Check.WinErrors).Count | Should -Be 0
    }
    It 'imports cases and opens a case card with ranked causes (vmm winerror -Case)' {
        & $script:mod { param($n) Import-VmmFleet -Name $n | Out-Null } @('WE-CASE')
        $line = New-Result 'WE-CASE' @('WinError=0xC1900110||setupact.log|2026-12-01T10:41:00Z|Error MOUPG Result = 0xC1900110',
            'WinErrorCase=1|Upgrade|2026-12-01T10:00:00Z|2026-12-01T10:41:00Z|0x0000001F|0x0000001F 0xC1900110|A user profile could not be loaded while migrating data: broken or orphaned profile.|Check ProfileList for that SID.|Broken or orphaned user profile / Consequence of an earlier failure',
            'WinErrorCase=x|Bad|a|b|c|d')
        & $script:mod { param($l) Import-VmmCollectorResult -Line $l } $line | Out-Null
        $h = & $script:mod { (Read-VmmStore).Hosts | Where-Object Name -eq 'WE-CASE' }
        @($h.Check.WinErrorCases).Count | Should -Be 1
        $h.Check.WinErrorCases[0].Start | Should -Be '2026-12-01 10:00:00 UTC'
        $card = @(& $script:mod { Get-VmmWindowsError -HostName 'WE-CASE' -Case 1 -PassThru }) -join "`n"
        $card | Should -Match 'CASE 1 on WE-CASE: Windows upgrade failure'
        $card | Should -Match '0x0000001F\s+root'
        $card | Should -Match '0xC1900110\s+follows from it'
        $card | Should -Match '1\. Broken or orphaned user profile'
        $card | Should -Match 'learn\.microsoft\.com'
        { & $script:mod { Get-VmmWindowsError -HostName 'WE-CASE' -Case 9 } } | Should -Throw '*has no case 9*'
    }
    It 'vmm winerror lists them and decodes a single code' {
        $rows = @(& $script:mod { Get-VmmWindowsError -PassThru })
        @($rows | Where-Object Host -eq 'WE-FAIL').Count | Should -Be 2
        @($rows | Where-Object Host -eq 'WE-CLEAN').Count | Should -Be 0
        (& $script:mod { Get-VmmWindowsError -Code '0xC1900101-0x20017' -PassThru }).Phase | Should -Match '^SafeOS'
        { & $script:mod { Get-VmmWindowsError -Code 'nope' } } | Should -Throw '*Not a Windows error code*'
    }
    It 'the error hint knows the codes (tickets and error messages use it)' {
        $h = & $script:mod { Get-VmmErrorHint -Message 'Windows setup: exit code -1047526911 (0xC1900101)' }
        $h.Cause | Should -Match 'MOSETUP_E_SETUP_PLATFORM'
        (& $script:mod { Get-VmmErrorHint -Message 'update failed 0x800F0922' }).Fix | Should -Match 'System Reserved'
    }
    It 'the failure ticket carries the host''s Windows error with phase, source and fix' {
        $t = & $script:mod { New-VmmFailureTicket -Message 'In-place upgrade failed and rolled back' -HostName 'WE-FAIL' -Step 'Upgrade' -NoClipboard 6>$null | Out-Null; Get-ChildItem (Get-VmmPath -Name Tickets) -Filter *.txt | Sort-Object LastWriteTime | Select-Object -Last 1 | Get-Content -Raw }
        $t | Should -Match 'Windows error'
        $t | Should -Match '0xC1900101-0x4000D MOSETUP_E_SETUP_PLATFORM'
        $t | Should -Match 'Phase: OOBE boot'
        $t | Should -Match 'Suggested fix'
        $t | Should -Match 'Subject: \[High\] Windows error fix needed'
        $t | Should -Match 'Found: setuperr\.log .* at 2026-12-01 10:00:05 UTC'
    }
    It 'the daily report has a WindowsError column' {
        $r = & $script:mod { Export-VmmDailyReport }
        $csv = Import-Csv -LiteralPath $r.Csv
        ($csv | Where-Object Host -eq 'WE-FAIL').WindowsError | Should -Match '0xC1900101-0x4000D'
        ($csv | Where-Object Host -eq 'WE-CLEAN').WindowsError | Should -Be ''
    }
    It 'the extractor card carries the window and the log-lines switch (off by default)' {
        $card = & $script:mod {
            $f = Export-VmmHostAgent -Generic -NoClipboard -PassThru 6>$null
            $t = [IO.File]::ReadAllText("$($f.FullName)")
            if ($t -match "CardText = '([A-Za-z0-9+/=]+)'") { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Matches[1])) }
        }
        $card | Should -Match 'WinErrorDays=5'
        $card | Should -Match 'SetupLogLines=0'
    }
}

Describe 'Standalone host scan (VmmWinErrorScan.ps1)' {
    BeforeAll {
        $tok = $null; $errs = $null
        $script:scanAst = [System.Management.Automation.Language.Parser]::ParseFile($script:scanPath, [ref]$tok, [ref]$errs)
        $script:scanTokens = $tok
        $script:scanErrs = $errs
        $script:Ps = (Get-Process -Id $PID).Path
    }
    It 'parses, is ASCII only and has no PowerShell 3+ syntax' {
        @($script:scanErrs).Count | Should -Be 0
        $script:scanText | Should -Not -Match '[^\x00-\x7E]'
        foreach ($bad in '\[pscustomobject\]', '\[ordered\]', '::new\(', '\$PSScriptRoot', 'ConvertTo-Json', '::TryParse\(') { $script:scanText | Should -Not -Match $bad }
        @($script:scanTokens | Where-Object { $_.Text -match '^-(i|c)?(not)?in$' -or $_.Text -eq '-shl' -or $_.Text -eq '-shr' }).Count | Should -Be 0
    }
    It 'calls Get-CimInstance only where Get-WmiObject is missing (Get-Wmi)' {
        foreach ($c in $script:scanAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Get-CimInstance' }, $true)) {
            $p = $c.Parent; while ($p -and -not ($p -is [System.Management.Automation.Language.FunctionDefinitionAst])) { $p = $p.Parent }
            $p.Name | Should -Be 'Get-Wmi'
        }
    }
    It 'changes nothing on the host: no service, registry, reboot or network command' {
        $script:scanText | Should -Not -Match '(?i)Set-ItemProperty|New-ItemProperty|Remove-Item|Stop-Service|Start-Service|Set-Service|Restart-Computer|Invoke-WebRequest|Net\.WebClient|Start-Process'
    }
    It 'refuses bad arguments with exit 2' {
        & $script:Ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script:scanPath -Days 0 -NoColor -NoClipboard | Out-Null
        $LASTEXITCODE | Should -Be 2
        & $script:Ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script:scanPath -OutDir 'D:\Reports' -NoColor -NoClipboard | Out-Null
        $LASTEXITCODE | Should -Be 2
    }
    It 'a real read-only scan ends with 0 (none) or 1 (codes found), never 3' {
        & $script:Ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script:scanPath -NoFile -NoColor -NoClipboard | Out-Null
        @(0, 1) | Should -Contain $LASTEXITCODE
    }
    It 'writes one report per case (TL;DR + findings), a CSV per code and a CSV per case' {
        $load = 'Format-Utc', 'Get-PlainCase', 'Get-TldrText', 'Get-ReportText', 'Get-MainCase', 'Get-CaseOf', 'Get-RowRole', 'ConvertTo-ReportRows', 'ConvertTo-CsvText', 'Save-Report', 'Test-UnderTemp'
        foreach ($fn in $script:scanAst.EndBlock.Statements) { if ($fn -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $load -contains $fn.Name) { . ([scriptblock]::Create($fn.Extent.Text)) } }
        $Days = 5; $ScanVersion = 'test'
        $list = @(
            (New-Object PSObject -Property @{ Code = '0xC1900110'; Extend = ''; Source = 'setupact.log'; At = '2026-12-01T10:40:00Z'; Detail = 'Error MOUPG Result = 0xC1900110' }),
            (New-Object PSObject -Property @{ Code = '0xC1900101'; Extend = ''; Source = 'setuperr.log ($WINDOWS.~BT\Sources\Rollback)'; At = '2026-12-01T10:30:00Z'; Detail = 'Error SP Rollback 0xC1900101' }),
            (New-Object PSObject -Property @{ Code = '0x0000001F'; Extend = ''; Source = 'setuperr.log (Panther\NewOs)'; At = '2026-12-01T10:00:00Z'; Detail = 'Error MIG CMigApply: Can''t switch to requested user context: S-1-5-21-1000-1000-1000-1001. [0x0000001F]' }),
            (New-Object PSObject -Property @{ Code = '0x800F0922'; Extend = ''; Source = 'Windows Update (System event 20)'; At = '2026-11-30T08:00:00Z'; Detail = 'Install failed: 2026-11 Cumulative Update (KB5099999)' })
        )
        $found = New-Object PSObject -Property @{ Errors = $list; Notes = @(); Log = @(); Cause = (Get-WinRootCause $list); Cases = @(Get-WinErrorCases $list) }
        @($found.Cases).Count | Should -Be 2
        $main = Get-MainCase $found
        $main.Kind | Should -Be 'Upgrade'
        $main.Id | Should -Be 1
        $h = New-Object PSObject -Property @{ Name = 'SCANTEST'; OS = 'Windows 10 Pro'; Build = '19045' }
        $t = @(Get-ReportText $found $h '2026-12-07 12:00:00' $main)
        $t[0] | Should -Match '^TL;DR \(case 1, SCANTEST\): On 2026-12-01 10:00 to 10:40 UTC the Windows upgrade on SCANTEST failed and Windows went back to the previous version\. It stopped while moving user data and settings to the new Windows: the probable cause is a broken or orphaned user profile \(user SID S-1-5-21-1000-1000-1000-1001'
        $tl = ($t | Select-Object -First ([Array]::IndexOf($t, '') + 1)) -join "`r`n"
                        $tl | Should -Match 'To fix: 1\) Look up the SID'
        $tl | Should -Match 'Error code 0x0000001F'
        $tl.Length | Should -BeLessThan 2000   # short enough for an Excel cell comment
        $all = $t -join "`n"
        $all | Should -Match 'FULL REPORT - case 1'
        $all | Should -Match 'How it happened'
        $all | Should -Match 'Probable cause \(from the evidence'
        $all | Should -Match 'learn\.microsoft\.com'
        $all | Should -Match 'Other failures on this host .*case 2 update'
        $all | Should -Not -Match 'KB5099999'   # the update case has its own report
        $all | Should -Not -Match '[^\x00-\x7E]'
        $dir = Join-Path ([IO.Path]::GetTempPath()) ('vmm-scan-' + [guid]::NewGuid().ToString('N'))
        $rows = @(ConvertTo-ReportRows $found $h '2026-12-07 12:00:00')
        $base = Save-Report $rows $found $h '2026-12-07 12:00:00' $dir
        [IO.File]::ReadAllText($base + '_case1.txt') | Should -Match '^TL;DR \(case 1, SCANTEST\): On .* the Windows upgrade on SCANTEST failed'
        [IO.File]::ReadAllText($base + '_case2.txt') | Should -Match '^TL;DR \(case 2, SCANTEST\): On .* a Windows update \(KB5099999\) failed to install on SCANTEST\.'
        [IO.File]::ReadAllText($base + '_case2.txt') | Should -Match 'KB5099999'
        $csv = @(Import-Csv -LiteralPath ($base + '.csv'))
        @($csv | Where-Object { $_.Code -eq '0x0000001F' }).Role | Should -Be 'Probable cause'
        @($csv | Where-Object { $_.Code -eq '0xC1900110' }).Role | Should -Be 'Consequence'
        @($csv | Where-Object { $_.Code -eq '0xC1900110' }).Case | Should -Be '1'
        @($csv | Where-Object { $_.Code -eq '0x800F0922' }).Case | Should -Be '2'
        $cc = @(Import-Csv -LiteralPath ($base + '_cases.csv'))
        $cc.Count | Should -Be 2
        $cc[0].RootCode | Should -Be '0x0000001F'
        $cc[0].WhatHappened | Should -Match 'went back to the previous version'
        Test-UnderTemp 'C:\Temp\VmmWinError' | Should -BeTrue
        Test-UnderTemp 'C:\Temp\..\Windows' | Should -BeFalse
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
    It 'with nothing found writes the OK report' {
        $load = 'Format-Utc', 'Get-PlainCase', 'Get-TldrText', 'Get-ReportText', 'Get-MainCase'
        foreach ($fn in $script:scanAst.EndBlock.Statements) { if ($fn -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $load -contains $fn.Name) { . ([scriptblock]::Create($fn.Extent.Text)) } }
        $Days = 5; $ScanVersion = 'test'
        $found = New-Object PSObject -Property @{ Errors = @(); Notes = @(); Log = @(); Cause = $null; Cases = @() }
        $h = New-Object PSObject -Property @{ Name = 'SCANTEST'; OS = 'Windows 10 Pro'; Build = '19045' }
        (Get-MainCase $found) | Should -BeNullOrEmpty
        (@(Get-ReportText $found $h '2026-12-07 12:00:00' $null) -join "`n") | Should -Match 'Result:   OK - no failed Windows upgrade or update found in the last 5 day'
    }
    It 'case menu: a number shows that case''s report and copies it' {
        $load = 'Format-Utc', 'Get-PlainCase', 'Get-TldrText', 'Get-ReportText', 'Show-ReportLines', 'Invoke-CaseMenu'
        foreach ($fn in $script:scanAst.EndBlock.Statements) { if ($fn -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $load -contains $fn.Name) { . ([scriptblock]::Create($fn.Extent.Text)) } }
        $Days = 5; $ScanVersion = 'test'; $NoClipboard = $false
        function Info($t) { } function Good($t) { } function Warn($t) { } function Bad($t) { } function Mute($t) { }
        function Write-Host { }
        $list = @((New-Object PSObject -Property @{ Code = '0xC1900101'; Extend = '0x4000D'; Source = 'setuperr.log'; At = '2026-12-01T10:00:00Z'; Detail = 'Result = 0xC1900101 - 0x4000D' }))
        $found = New-Object PSObject -Property @{ Errors = $list; Notes = @(); Log = @(); Cases = @(Get-WinErrorCases $list) }
        $h = New-Object PSObject -Property @{ Name = 'SCANTEST'; OS = 'Windows 10 Pro'; Build = '19045' }
        $script:answers = @('1', '7', 'q'); $script:ai = 0; $script:copied = @()
        function Read-Host { $script:answers[$script:ai++] }
        function Set-ReportClipboard([string]$Text) { $script:copied += $Text; $true }
        Invoke-CaseMenu $found $h '2026-12-07 12:00:00'
        $script:copied.Count | Should -Be 1
        $script:copied[0] | Should -Match '^TL;DR \(case 1, SCANTEST\): '
        $script:copied[0] | Should -Match '0xC1900101-0x4000D'
    }
}
