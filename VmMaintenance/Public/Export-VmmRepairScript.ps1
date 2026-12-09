function Export-VmmRepairScript {
    <#
    .SYNOPSIS
        Copies the host repair script (VmmRepair.ps1) and the error scan (VmmWinErrorScan.ps1) where a host can get them.
    .DESCRIPTION
        -HostName: into that host's folder on the media repository (<Staging.SourceShare>\<HOST>\VmmRepair\), so the
        normal staging copies them into C:\Temp\VmmRepair on the host. Without -HostName: into -Path (default: a
        VmmRepair folder on this laptop's Desktop) to copy over RDP. Also writes Run-VmmRepair.cmd (opens the menu as
        administrator) and puts the command line on the clipboard. Copying files is staging: allowed any time.
    .EXAMPLE
        vmm repair-script
    .EXAMPLE
        vmm repair-script -HostName srv01
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$HostName, [string]$Path, [switch]$NoClipboard)
    $src = Join-Path $script:ModuleRoot 'Resources\Repair\VmmRepair.ps1'
    $scan = Join-Path $script:ModuleRoot 'Resources\WinError\VmmWinErrorScan.ps1'
    if (-not (Test-Path -LiteralPath $src)) { throw (New-VmmErrorRecord -Activity 'VmmRepair.ps1 is missing from the module.' -Target $src -Fix 'Reinstall vmm (vmm update) or copy Resources\Repair from the repository.' -Category ObjectNotFound -ErrorId 'VmmRepairMissing') }
    if ($HostName) {
        $rec = Get-VmmHostRecord -Store (Read-VmmStore) -Name $HostName
        $share = Get-VmmSetting 'Staging.SourceShare' -Required
        $alias = Get-VmmSetting 'Staging.HostFolders' -Default @{}
        $folder = if ($alias -and $alias[$rec.Name]) { $alias[$rec.Name] } else { $rec.Name }
        $dest = Join-Path (Join-Path $share $folder) 'VmmRepair'
    } elseif ($Path) { $dest = $Path }
    else { $dest = Join-Path ([Environment]::GetFolderPath('Desktop')) 'VmmRepair' }
    if (-not $PSCmdlet.ShouldProcess($dest, 'copy VmmRepair.ps1 + VmmWinErrorScan.ps1')) { return }
    try {
        New-Item -ItemType Directory -Path $dest -Force -ErrorAction Stop | Out-Null
        Copy-Item -LiteralPath $src -Destination $dest -Force -ErrorAction Stop
        if (Test-Path -LiteralPath $scan) { Copy-Item -LiteralPath $scan -Destination $dest -Force -ErrorAction Stop }
        $cmd = @(
            '@echo off'
            'rem VmMaintenance repair tools: opens the menu. Read-only tools any time; changes only after hours.'
            'cd /d "%~dp0"'
            'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0VmmRepair.ps1" %*'
            'pause'
        )
        Set-Content -LiteralPath (Join-Path $dest 'Run-VmmRepair.cmd') -Value $cmd -Encoding ASCII -ErrorAction Stop
    } catch {
        throw (New-VmmErrorRecord -Activity "Could not copy the repair script to '$dest'." -Target $dest -Exception $_.Exception -Fix 'Check the share path (Staging.SourceShare), your rights on it, and the VPN.' -Category WriteError -ErrorId 'VmmRepairCopy')
    }
    $line = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Temp\VmmRepair\VmmRepair.ps1'
    Write-VmmLog "Copied VmmRepair.ps1, VmmWinErrorScan.ps1 and Run-VmmRepair.cmd to $dest" -Level Success
    if ($HostName) { Write-VmmLog "Staging copies the folder into C:\Temp\VmmRepair on $($rec.Name) (vmm step -HostName $($rec.Name) -Step Stage, or T on the host to stage by hand)." -Level Info }
    else { Write-VmmLog 'Copy the folder to the host''s C:\Temp\VmmRepair over RDP (drag and drop or the RDP clipboard).' -Level Info }
    Write-VmmLog "On the host, as administrator: $line   (or double-click Run-VmmRepair.cmd)" -Level Info
    if (-not $NoClipboard) { try { Set-Clipboard -Value $line -ErrorAction Stop; Write-VmmLog 'The command line is on the clipboard.' -Level Muted } catch { Write-VmmLog 'Clipboard not available: type the command line above.' -Level Muted } }
    [pscustomobject]@{ Path = $dest; Command = $line }
}
