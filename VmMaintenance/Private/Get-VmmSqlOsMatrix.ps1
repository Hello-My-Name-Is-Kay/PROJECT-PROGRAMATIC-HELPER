function Get-VmmSqlOsMatrix {
    # Reference data for the upgrade path report (Get-VmmUpgradePath). Offline: nothing is downloaded.
    #   Os      Windows keys in upgrade order (servers, then clients): kind, name, build and every in-place
    #           upgrade Microsoft supports from it (Up). The roadmap (which hops to take) is Get-VmmOsHops.
    #   Sql     per SQL Server major version: name, last service pack (KB + Microsoft file name), and the
    #           minimum servicing level Microsoft supports on each Windows version (missing key = not supported)
    #   Sources the Microsoft pages the data comes from (shown in the report)
    # SqlMatrix.* settings can add or override rows without a code change (same shape as below).
    # Data as published on the Sources pages (read 2026-12-09). Windows Server 2008 / 2008 R2 and Windows 7 / 8 / 8.1
    # are not in Microsoft's current tables: their rows come from the older in-place upgrade guidance (Legacy).
    [CmdletBinding()]
    param()
    # Up: Windows Server upgrade table (2012 R2 and later can go up to four versions at once, so 2012 R2 and 2016
    # reach 2025 directly; 2012 only reaches 2012 R2 / 2016). Get-VmmOsHops still stops at every
    # Policy.ServerMilestones version on the way (default 2019): 2008 -> 2012 -> 2016 -> 2019 -> 2025.
    # Clients: Windows 11 needs Windows 10 version 2004 (build 19041) or later; 8 and 8.1 go through Windows 10.
    $os = [ordered]@{
        '2008'   = @{ Kind = 'Server'; Name = 'Windows Server 2008';    Build = 6002;  Up = @('2008R2', '2012'); Legacy = $true }
        '2008R2' = @{ Kind = 'Server'; Name = 'Windows Server 2008 R2'; Build = 7601;  Up = @('2012', '2012R2'); Legacy = $true }
        '2012'   = @{ Kind = 'Server'; Name = 'Windows Server 2012';    Build = 9200;  Up = @('2012R2', '2016'); Legacy = $false }
        '2012R2' = @{ Kind = 'Server'; Name = 'Windows Server 2012 R2'; Build = 9600;  Up = @('2016', '2019', '2025'); Legacy = $false }
        '2016'   = @{ Kind = 'Server'; Name = 'Windows Server 2016';    Build = 14393; Up = @('2019', '2022', '2025'); Legacy = $false }
        '2019'   = @{ Kind = 'Server'; Name = 'Windows Server 2019';    Build = 17763; Up = @('2022', '2025'); Legacy = $false }
        '2022'   = @{ Kind = 'Server'; Name = 'Windows Server 2022';    Build = 20348; Up = @('2025'); Legacy = $false }
        '2025'   = @{ Kind = 'Server'; Name = 'Windows Server 2025';    Build = 26100; Up = @(); Legacy = $false }
        'W7'     = @{ Kind = 'Client'; Name = 'Windows 7';   Build = 7601;  Up = @('W10'); Legacy = $true }
        'W8'     = @{ Kind = 'Client'; Name = 'Windows 8';   Build = 9200;  Up = @('W81'); Legacy = $true }
        'W81'    = @{ Kind = 'Client'; Name = 'Windows 8.1'; Build = 9600;  Up = @('W10'); Legacy = $true }
        'W10'    = @{ Kind = 'Client'; Name = 'Windows 10';  Build = 10240; Up = @('W11'); Legacy = $false; MinBuildUp = 19041 }
        'W11'    = @{ Kind = 'Client'; Name = 'Windows 11';  Build = 22000; Up = @(); Legacy = $false }
    }
    # MinSp: minimum service pack number on that OS (0 = RTM). Missing OS key = not supported there.
    # SpBuilds: first build (3rd part of the version) of SP1, SP2, ... so the level is known without the build list.
    # LastSp: the final service pack; its file names carry the install language (ENU, FRA, ESN...) and the
    # architecture (x64, x86 for 32-bit instances). SQL 2017 and later have no service packs, only CUs.
    # Windows Server 2025 runs SQL Server 2019, 2022 and 2025 only (not 2017); Windows 11 runs 2017 and later.
    $sql = [ordered]@{
        '9'    = @{ Name = 'SQL Server 2005';    SpBuilds = @(2047, 3042, 4035, 5000); LastSp = $null; MinSp = @{} }
        '10.0' = @{ Name = 'SQL Server 2008';    SpBuilds = @(2531, 4000, 5500, 6000)
                    LastSp = @{ Sp = 4; Kb = 'KB2979596'; File = 'SQLServer2008SP4-KB2979596-{0}-{1}.exe' }
                    MinSp = @{ '2008' = 0; '2008R2' = 1; '2012' = 4; '2012R2' = 4; 'W7' = 1; 'W8' = 4; 'W81' = 4 } }
        '10.50' = @{ Name = 'SQL Server 2008 R2'; SpBuilds = @(2500, 4000, 6000)
                    LastSp = @{ Sp = 3; Kb = 'KB2979597'; File = 'SQLServer2008R2SP3-KB2979597-{0}-{1}.exe' }
                    MinSp = @{ '2008' = 0; '2008R2' = 0; '2012' = 3; '2012R2' = 3; 'W7' = 0; 'W8' = 3; 'W81' = 3 } }
        '11'   = @{ Name = 'SQL Server 2012';    SpBuilds = @(3000, 5058, 6020, 7001)
                    LastSp = @{ Sp = 4; Kb = 'KB4018073'; File = 'SQLServer2012SP4-KB4018073-{0}-{1}.exe' }
                    MinSp = @{ '2008' = 0; '2008R2' = 0; '2012' = 4; '2012R2' = 4; '2016' = 4; '2019' = 4; 'W7' = 0; 'W8' = 4; 'W81' = 4; 'W10' = 4 } }
        '12'   = @{ Name = 'SQL Server 2014';    SpBuilds = @(4100, 5000, 6024)
                    LastSp = @{ Sp = 3; Kb = 'KB4022619'; File = 'SQLServer2014SP3-KB4022619-{0}-{1}.exe' }
                    MinSp = @{ '2008' = 0; '2008R2' = 0; '2012' = 3; '2012R2' = 3; '2016' = 3; '2019' = 3; 'W7' = 0; 'W8' = 3; 'W81' = 3; 'W10' = 3 } }
        '13'   = @{ Name = 'SQL Server 2016';    SpBuilds = @(4001, 5026, 6300)
                    LastSp = @{ Sp = 3; Kb = 'KB5003279'; File = 'SQLServer2016SP3-KB5003279-{0}-{1}.exe' }
                    MinSp = @{ '2012' = 3; '2012R2' = 3; '2016' = 3; '2019' = 3; 'W8' = 3; 'W81' = 3; 'W10' = 3 } }
        '14'   = @{ Name = 'SQL Server 2017';    SpBuilds = @(); LastSp = $null; MinSp = @{ '2012' = 0; '2012R2' = 0; '2016' = 0; '2019' = 0; '2022' = 0; 'W8' = 0; 'W81' = 0; 'W10' = 0; 'W11' = 0 } }
        '15'   = @{ Name = 'SQL Server 2019';    SpBuilds = @(); LastSp = $null; MinSp = @{ '2016' = 0; '2019' = 0; '2022' = 0; '2025' = 0; 'W10' = 0; 'W11' = 0 } }
        '16'   = @{ Name = 'SQL Server 2022';    SpBuilds = @(); LastSp = $null; MinSp = @{ '2016' = 0; '2019' = 0; '2022' = 0; '2025' = 0; 'W10' = 0; 'W11' = 0 } }
        '17'   = @{ Name = 'SQL Server 2025';    SpBuilds = @(); LastSp = $null; MinSp = @{ '2019' = 0; '2022' = 0; '2025' = 0; 'W10' = 0; 'W11' = 0 } }
    }
    foreach ($k in @($sql.Keys)) {
        $o = Get-VmmSetting "SqlMatrix.Sql.$($k.Replace('.', '_'))" -Default $null
        if ($o -is [hashtable]) { foreach ($p in $o.Keys) { $sql[$k][$p] = $o[$p] } }
    }
    [pscustomobject]@{
        Os = $os
        Sql = $sql
        Sources = @(
            @{ Name = 'SQL Server versions supported per Windows version (minimum SP)'; Url = 'https://learn.microsoft.com/en-us/troubleshoot/sql/general/sql-server-windows-8-later-versions' }
            @{ Name = 'Windows Server in-place upgrade paths (language and edition must match)'; Url = 'https://learn.microsoft.com/en-us/windows-server/get-started/upgrade-overview' }
            @{ Name = 'Windows Server in-place upgrade of an Azure VM'; Url = 'https://learn.microsoft.com/en-us/azure/virtual-machines/windows-in-place-upgrade' }
            @{ Name = 'SQL Server update files (search by KB)'; Url = 'https://www.catalog.update.microsoft.com/Search.aspx?q=' }
            @{ Name = 'Windows 11 requirements and upgrade path (Windows 10 2004 or later)'; Url = 'https://learn.microsoft.com/en-us/windows/whats-new/windows-11-requirements' }
        )
    }
}
