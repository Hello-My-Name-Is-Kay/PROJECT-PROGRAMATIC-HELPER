function ConvertTo-VmmWinErrorCase {
    # [SEC] One case line from a host (WinErrorCase=Id|Kind|Start|End|RootCode|Codes|Why|Fix|Causes), validated and
    # length-capped. Times kept as 'yyyy-MM-dd HH:mm:ss UTC' text (the store's JSON reader would turn ISO into DateTime).
    # $null when the line is not a case.
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Value)
    $p = @("$Value" -split '\|', 9)
    if ($p.Count -lt 6 -or $p[0] -notmatch '^\d{1,3}$' -or ($p[1] -ne 'Upgrade' -and $p[1] -ne 'Update')) { return $null }
    $clean = { param($v, [int]$max) $t = ("$v" -replace '[\x00-\x1F\x7F]', ' ' -replace '[^\x20-\x7E]', '').Trim(); if ($t.Length -gt $max) { $t = $t.Substring(0, $max) }; Protect-VmmLogText $t }
    $time = { param($v) if ("$v" -match '^(\d{4}-\d\d-\d\d)[T ](\d\d:\d\d:\d\d)(Z| UTC)$') { "$($Matches[1]) $($Matches[2]) UTC" } else { '' } }
    $codes = @("$($p[5])" -split ' ' | Where-Object { $_ -match '^(?i)0x[0-9A-F]{8}(-0x[0-9A-F]{1,5})?$' } | Select-Object -First 20)
    [pscustomobject]@{
        Id = [int]$p[0]; Kind = $p[1]; Start = (& $time $p[2]); End = (& $time $p[3])
        RootCode = $(if ("$($p[4])" -match '^(?i)0x[0-9A-F]{8}(-0x[0-9A-F]{1,5})?$') { $p[4] } else { '' })
        Codes = $codes
        Why = (& $clean $(if ($p.Count -gt 6) { $p[6] }) 400); Fix = (& $clean $(if ($p.Count -gt 7) { $p[7] }) 400)
        Causes = (& $clean $(if ($p.Count -gt 8) { $p[8] }) 400)
    }
}
