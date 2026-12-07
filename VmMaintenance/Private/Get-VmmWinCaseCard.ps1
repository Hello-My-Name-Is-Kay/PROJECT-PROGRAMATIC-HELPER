function Get-VmmWinCaseCard {
    # Info card of one Windows error case of a host (from WinErrorCase= of the Extractor / Fallback): what failed,
    # when, root code, why, fix, the codes of the attempt and the probable causes ranked with research notes,
    # fix steps and Microsoft Learn links. -PassThru returns the lines as text (for a ticket or the clipboard).
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$HostName, [Parameter(Mandatory)]$Case, $Check, [switch]$PassThru)
    $c = $Case
    $lines = New-Object System.Collections.Generic.List[object]
    $add = { param($lvl, $txt) $lines.Add([pscustomobject]@{ Level = $lvl; Text = $txt }) }
    & $add 'Info' ("CASE {0} on {1}: Windows {2} failure, {3}{4}" -f $c.Id, $HostName, "$($c.Kind)".ToLower(), $c.Start, $(if ($c.End -and $c.End -ne $c.Start) { " to $($c.End)" } else { '' }))
    $ri = $null
    if ($c.RootCode -match '^(0x[0-9A-Fa-f]{8})(?:-(0x[0-9A-Fa-f]{1,5}))?$') { $ri = Get-VmmWindowsErrorInfo -Code $Matches[1] -Extend "$($Matches[2])" -Detail "$($c.Why)" }
    if ($ri) { & $add 'Warn' "  Root code:   $($ri.Full)  $($ri.Name)" }
    if ($c.Why) { & $add 'Plain' "  Why:         $($c.Why)" }
    if ($c.Fix) { & $add 'Warn' "  Fix:         $($c.Fix)" }
    & $add 'Info' '  Codes of this attempt'
    $rootSeen = $false
    $known = @(); if ($Check -and $Check.PSObject.Properties['WinErrors']) { $known = @($Check.WinErrors | Where-Object { $_ }) }
    foreach ($code in @($c.Codes)) {
        $m = @($known | Where-Object { ("$($_.Full)" -replace '^0x0000', '0x8007') -eq ("$code" -replace '^0x0000', '0x8007') })[0]
        $parts = "$code" -split '-'
        $i = Get-VmmWindowsErrorInfo -Code $parts[0] -Extend $(if ($parts.Count -gt 1) { $parts[1] } else { '' })
        $role = 'follows from it'
        if (("$code" -replace '^0x0000', '0x8007') -eq ("$($c.RootCode)" -replace '^0x0000', '0x8007')) { $role = $(if ($rootSeen) { 'same code' } else { 'root' }); $rootSeen = $true }
        & $add $(if ($role -eq 'root') { 'Warn' } else { 'Plain' }) ("   {0,-20} {1,-16} {2}" -f $code, $role, $i.Name)
        if ($m -and $m.Detail) { & $add 'Muted' "        $($m.Source): $($m.Detail)" }
    }
    $other = @($c.Codes | Where-Object { ("$_" -replace '^0x0000', '0x8007') -ne ("$($c.RootCode)" -replace '^0x0000', '0x8007') })
    $res = @(Get-VmmWinCaseResearch -RootText "$($c.RootCode) $($c.Why)" -OtherText $other)
    $k = 0
    foreach ($x in $res) {
        $k++
        if ($k -eq 1) { & $add 'Info' '  Probable causes (ranked; built-in research from Microsoft Learn)' }
        & $add $(if ($k -eq 1) { 'Warn' } else { 'Plain' }) ("   {0}. {1}  (from the {2})" -f $k, $x.Cause, $x.From)
        & $add 'Plain' "      $($x.Research)"
        $s = 0; foreach ($st in @($x.Steps)) { $s++; & $add 'Success' ("      {0}) {1}" -f $s, "$st".Trim()) }
        & $add 'Muted' "      More: $($x.Link)"
    }
    if ($ri) { & $add 'Muted' "  Search: https://learn.microsoft.com/en-us/search/?terms=$($ri.Full)" }
    if ($PassThru) { return @($lines | ForEach-Object { $_.Text }) }
    foreach ($l in $lines) { Write-VmmLog $l.Text -Level $l.Level }
}
