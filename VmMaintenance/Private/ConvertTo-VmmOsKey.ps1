function ConvertTo-VmmOsKey {
    # Windows caption (and build) -> the key used by Get-VmmSqlOsMatrix and the ISO names:
    #   servers 2008, 2008R2, 2012, 2012R2, 2016, 2019, 2022, 2025 (a caption without a year, Semi-Annual Channel,
    #   is placed by build); clients W7, W8, W81, W10, W11. '' for text that is not a Windows name we know.
    [CmdletBinding()]
    param([AllowEmptyString()][AllowNull()][string]$Caption, [AllowEmptyString()][AllowNull()][string]$Build)
    $os = ConvertTo-VmmOsName $Caption
    if ($os -notlike '*Server*') {
        if ($os -match 'Windows (7|8\.1|8|10|11)\b') { return 'W' + ($Matches[1] -replace '\.', '') }
        return ''
    }
    if ($os -match 'Server (20\d\d)( R2)?') { return "$($Matches[1])$(if ($Matches[2]) { 'R2' })" }
    $b = 0; [void][int]::TryParse("$Build", [ref]$b)
    if ($b -le 0) { return '' }
    $key = ''
    foreach ($p in (Get-VmmSqlOsMatrix).Os.GetEnumerator()) { if ($p.Value.Kind -eq 'Server' -and $b -ge $p.Value.Build) { $key = $p.Key } }
    $key
}
