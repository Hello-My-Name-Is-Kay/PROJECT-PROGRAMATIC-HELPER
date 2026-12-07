function ConvertTo-VmmWinError {
    # [SEC] One Windows error from a host (WinError=Code|Extend|Source|At|Detail, or the terminal check's object),
    # validated, length-capped and decoded. $null when the code is not a 32-bit hex code.
    [CmdletBinding()]
    param([AllowNull()]$Code, [AllowNull()]$Extend, [AllowNull()]$Source, [AllowNull()]$At, [AllowNull()]$Detail)
    $clean = { param($v, [int]$max) $t = ("$v" -replace '[\x00-\x1F\x7F]', ' ' -replace '[^\x20-\x7E]', '').Trim(); if ($t.Length -gt $max) { $t = $t.Substring(0, $max) }; Protect-VmmLogText $t }
    if ("$Code".Trim() -notmatch '^(?i)0x[0-9A-F]{8}$') { return $null }
    $x = if ("$Extend".Trim() -match '^(?i)0x[0-9A-F]{1,5}$') { "$Extend".Trim() } else { '' }
    # Kept as 'yyyy-MM-dd HH:mm:ss UTC' text: the store's JSON reader would turn an ISO time into a local DateTime
    $when = ''
    if ("$At" -match '^(\d{4}-\d\d-\d\d)[T ](\d\d:\d\d:\d\d)(Z| UTC)$') { $when = "$($Matches[1]) $($Matches[2]) UTC" }
    elseif ($At -is [datetime]) { $when = $At.ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss') + ' UTC' }
    $src = & $clean $Source 120; $det = & $clean $Detail 300
    $i = Get-VmmWindowsErrorInfo -Code "$Code".Trim() -Extend $x -Source $src -Detail $det
    [pscustomobject]@{
        Code = $i.Code; Extend = $i.Extend; Full = $i.Full; Name = $i.Name; Family = $i.Family; Text = $i.Text
        Phase = $i.Phase; Operation = $i.Operation; Hint = $i.Hint; Gle = $i.Gle
        Source = $src; At = $when; Detail = $det
    }
}
