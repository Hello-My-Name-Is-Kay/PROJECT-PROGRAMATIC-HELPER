function ConvertTo-VmmOsMediaVersion {
    # OS key -> the version part of the ISO name on the media share, and with -Lang the whole file name:
    #   2019 + fr-FR -> Win_Server_2019_FR_FR.iso      W11 + fr-FR -> Win_11_FR_FR.iso (client media)
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Key, [string]$Lang)
    if (-not $Key) { return '' }
    $client = $Key -match '^W(\d+)$'
    $ver = if ($client) { $Matches[1] -replace '^81$', '8.1' } else { $Key.ToUpper() }
    if (-not $PSBoundParameters.ContainsKey('Lang')) { return $ver }
    if (-not $Lang) { return '' }
    $l = $Lang.Replace('-', '_').ToUpper()
    if ($client) { 'Win_{0}_{1}.iso' -f $ver, $l } else { 'Win_Server_{0}_{1}.iso' -f $ver, $l }
}
