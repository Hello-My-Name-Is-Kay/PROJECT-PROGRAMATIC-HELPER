function Write-VmmWinErrorLog {
    # Each Windows error code reported by a host: one WARN line in the day log and one line in logs\errors.log
    # (sanitized, like every error), so a failed upgrade is visible even when nobody opens the host screen.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$HostName, [AllowNull()][object[]]$WinErrors, [string]$Via = 'check')
    foreach ($e in @($WinErrors | Where-Object { $_ })) {
        $where = "$($e.Source)$(if ($e.At) { " at $($e.At)" })"
        $msg = "Windows error $($e.Full) $($e.Name): $($e.Text)$(if ($e.Phase) { " Phase: $($e.Phase), operation: $($e.Operation)." }) Found: $where. Do: $($e.Hint)"
        Write-VmmLog "${HostName}: $msg" -Level Warn
        try {
            $rec = New-Object System.Management.Automation.ErrorRecord((New-Object System.Exception($msg)), 'VmmWinError', 'NotSpecified', $HostName)
            Write-VmmErrorLog -ErrorRecord $rec -Command "host $HostName ($Via)"
        } catch { }
    }
}
