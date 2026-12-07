function Get-VmmWindowsError {
    <#
    .SYNOPSIS
        Windows error codes of failed upgrades, setup runs and updates per host (0xC1900101-0x4000D,
        0x800F0922, ...): what the code means, the setup phase, where it was found and what to do.
        Or, with -Code, the meaning of one code.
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
    #>
    [CmdletBinding()]
    param([string[]]$HostName, [string]$Code, [string]$Extend, [switch]$Log, [switch]$PassThru)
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
