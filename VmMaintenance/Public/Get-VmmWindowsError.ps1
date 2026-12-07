function Get-VmmWindowsError {
    <#
    .SYNOPSIS
        Windows error codes of failed upgrades, setup runs and updates per host (0xC1900101-0x4000D,
        0x800F0922, ...): what the code means, the setup phase, where it was found and what to do.
        Or, with -Code, the meaning of one code. Each failed attempt is a numbered CASE (root code + the codes that
        followed from it); -Case n shows its info card (why, fix, probable causes ranked with research notes and
        fix steps from Microsoft Learn, links); -Interactive lists the cases and opens a card by number.
    .DESCRIPTION
        The codes come from the last terminal check (Application event 1001 WinSetupDiag, Windows Update event 20)
        or Extractor/Fallback result (also the error lines of setuperr.log, setupact.log and CBS.log). The setup
        logs themselves are not collected; WinError.SetupLogLines > 0 makes the Extractor add a few error lines
        per log (shown with -Log). Read-only.
    .EXAMPLE
        vmm winerror                          # every host with a Windows error
    .EXAMPLE
        vmm winerror -HostName srv01 -Log
    .EXAMPLE
        vmm winerror -Code 0xC1900101 -Extend 0x4000D
    .EXAMPLE
        vmm winerror -HostName srv01 -Case 1
    .EXAMPLE
        vmm winerror -HostName srv01 -Interactive
    #>
    [CmdletBinding()]
    param([string[]]$HostName, [string]$Code, [string]$Extend, [switch]$Log, [int]$Case = 0, [switch]$Interactive, [switch]$PassThru)
    if ($Code) {
        $c = if ($Code -match '^(?i)(?:0x)?([0-9A-F]{1,8})(?:\s*-\s*(?:0x)?([0-9A-F]{1,5}))?$') { $Matches[1]; if (-not $Extend -and $Matches[2]) { $Extend = $Matches[2] } } else { '' }
        if (-not $c) { throw (New-VmmErrorRecord -Activity "Not a Windows error code: '$Code'." -Fix 'Give it as 0xC1900101, 0xC1900101-0x4000D or C1900101.' -Category InvalidArgument -ErrorId 'VmmWinErrorCode') }
        $i = Get-VmmWindowsErrorInfo -Code $c -Extend "$Extend"
        if ($PassThru) { return $i }
        Write-VmmLog "$($i.Full)  $($i.Name)  ($($i.Family))" -Level Warn
        Write-VmmLog "  $($i.Text)" -Level Plain
        if ($i.Phase) { Write-VmmLog "  Phase: $($i.Phase); operation: $($i.Operation)" -Level Plain }
        Write-VmmLog "  Do: $($i.Hint)" -Level Info
        return
    }
    if ($Case -gt 0 -or $Interactive) {
        $hosts = @((Read-VmmStore).Hosts | Where-Object { (-not $HostName -or $HostName -contains $_.Name) -and $_.Check -and $_.Check.PSObject.Properties['WinErrorCases'] -and @($_.Check.WinErrorCases).Count } | Sort-Object Name)
        if (-not $hosts.Count) { Write-VmmLog 'No Windows error cases in the last host results (cases come from the Extractor / Fallback 2.22.0 or later).' -Level Success; return }
        $pick = { param($hn, [int]$n) foreach ($x in $hosts) { if ($x.Name -eq $hn) { foreach ($c in @($x.Check.WinErrorCases)) { if ([int]$c.Id -eq $n) { return $c } } } } }
        if ($Case -gt 0) {
            if ($hosts.Count -gt 1) { throw (New-VmmErrorRecord -Activity "Case $Case is ambiguous: $($hosts.Count) hosts have cases." -Fix 'Give -HostName with -Case.' -Category InvalidArgument -ErrorId 'VmmWinCaseHost') }
            $c = & $pick $hosts[0].Name $Case
            if (-not $c) { throw (New-VmmErrorRecord -Activity "$($hosts[0].Name) has no case $Case." -Fix 'vmm winerror -HostName <host> -Interactive lists the cases.' -Category ObjectNotFound -ErrorId 'VmmWinCase') }
            if ($PassThru) { return (Get-VmmWinCaseCard -HostName $hosts[0].Name -Case $c -Check $hosts[0].Check -PassThru) }
            Get-VmmWinCaseCard -HostName $hosts[0].Name -Case $c -Check $hosts[0].Check
            return
        }
        while ($true) {
            foreach ($x in $hosts) {
                Write-VmmLog "$($x.Name): cases (one per failed attempt, 1 = newest)" -Level Info
                foreach ($c in @($x.Check.WinErrorCases)) {
                    Write-VmmLog ("  [{0}] {1,-7} {2}  {3}  {4}" -f $c.Id, $c.Kind, $c.End, $c.RootCode, $(if ($c.Causes) { 'cause: ' + (($c.Causes -split ' / ')[0]) } else { '' })) -Level $(if ([int]$c.Id -eq 1) { 'Error' } else { 'Warn' })
                }
            }
            $a = "$(Read-Host ' Case number (host:number when several hosts), Enter to go back')".Trim()
            if (-not $a) { return }
            $hn = $hosts[0].Name; $n = $a
            if ($a -match '^(.+):(\d{1,3})$') { $hn = $Matches[1]; $n = $Matches[2] }
            $c = $null; if ("$n" -match '^\d{1,3}$') { $c = & $pick $hn ([int]$n) }
            if ($c) { Get-VmmWinCaseCard -HostName $hn -Case $c -Check @($hosts | Where-Object Name -eq $hn)[0].Check } else { Write-VmmLog "No case '$a'." -Level Warn }
        }
    }
    $rows = foreach ($h in @((Read-VmmStore).Hosts | Where-Object { -not $HostName -or $HostName -contains $_.Name } | Sort-Object Name)) {
        $c = $h.Check
        if (-not $c -or -not $c.PSObject.Properties['WinErrors']) { continue }
        foreach ($e in @($c.WinErrors | Where-Object { $_ })) {
            [pscustomobject]@{ Host = $h.Name; Code = $e.Full; Name = $e.Name; Phase = $e.Phase; Operation = $e.Operation; Meaning = $e.Text
                               Found = $e.Source; At = $e.At; Line = $e.Detail; Gle = $(if ($e.PSObject.Properties['Gle']) { $e.Gle } else { '' }); Do = $e.Hint; Checked = "$($c.CheckedAt)" }
        }
    }
    $rows = @($rows)
    if ($PassThru) { return $rows }
    if (-not $rows) { Write-VmmLog 'No Windows error codes in the last checks and host results.' -Level Success; return }
    foreach ($h in @((Read-VmmStore).Hosts | Where-Object { -not $HostName -or $HostName -contains $_.Name } | Sort-Object Name)) {
        if (-not $h.Check -or -not $h.Check.PSObject.Properties['WinErrorCases']) { continue }
        foreach ($c in @($h.Check.WinErrorCases | Where-Object { $_ })) {
            Write-VmmLog ("$($h.Name): case {0} {1} {2}: root {3}{4}" -f $c.Id, $c.Kind.ToLower(), $c.End, $c.RootCode, $(if ($c.Causes) { ', cause: ' + (($c.Causes -split ' / ')[0]) } else { '' })) -Level Warn
        }
    }
    foreach ($h in @((Read-VmmStore).Hosts | Where-Object { -not $HostName -or $HostName -contains $_.Name } | Sort-Object Name)) {
        if ($h.Check -and $h.Check.PSObject.Properties['WinErrorCause'] -and $h.Check.WinErrorCause) { Write-VmmLog "$($h.Name): PROBABLE CAUSE $($h.Check.WinErrorCause)" -Level Warn }
    }
    foreach ($r in $rows) {
        Write-VmmLog "$($r.Host): $($r.Code) $($r.Name) ($($r.Found)$(if ($r.At) { ", $($r.At)" }))" -Level Error
        Write-VmmLog "  $($r.Meaning)" -Level Plain
        if ($r.Phase) { Write-VmmLog "  Phase: $($r.Phase); operation: $($r.Operation)" -Level Plain }
        if ($r.Line) { Write-VmmLog "  Line: $($r.Line)" -Level Muted }
        if ($r.Gle) { Write-VmmLog "  gle: $($r.Gle)" -Level Muted }
        Write-VmmLog "  Do: $($r.Do)" -Level Info
    }
    if ($Log) {
        foreach ($h in @((Read-VmmStore).Hosts | Where-Object { -not $HostName -or $HostName -contains $_.Name })) {
            $c = $h.Check
            if (-not $c -or -not $c.PSObject.Properties['WinErrorLog'] -or -not @($c.WinErrorLog).Count) { continue }
            Write-VmmLog "$($h.Name): setup/CBS log error lines" -Level Info
            foreach ($l in @($c.WinErrorLog)) { Write-VmmLog "  $l" -Level Muted }
        }
    }
}
