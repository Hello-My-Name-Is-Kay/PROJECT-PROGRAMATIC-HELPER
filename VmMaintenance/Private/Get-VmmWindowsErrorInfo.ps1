function Get-VmmWindowsErrorInfo {
    # Plain meaning of a Windows error code (0xC1900101 + extend 0x4000D, 0x800F0922, ...): Name, Text, Hint,
    # Phase, Operation, Family, Full, Gle. -Source/-Detail (where and on which log line it was found) give the phase
    # when there is no extend code. One table only: Get-WinErrorInfo in Resources\VmmHostAgent.ps1 (the same
    # text is in VmmFallback.ps1), loaded once from the Extractor so host and laptop always agree.
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Code, [AllowEmptyString()][string]$Extend = '', [AllowEmptyString()][string]$Source = '', [AllowEmptyString()][string]$Detail = '')
    if (-not $script:VmmWinErrorFn) {
        $agent = Join-Path $script:ModuleRoot 'Resources\VmmHostAgent.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($agent, [ref]$null, [ref]$null)
        $fn = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-WinErrorInfo' }, $true) | Select-Object -First 1
        if (-not $fn) { throw (New-VmmErrorRecord -Activity 'Windows error table not found in the Extractor.' -Target $agent -Fix 'Reinstall vmm (Install.ps1) or update it (vmm update).' -Category ObjectNotFound -ErrorId 'VmmWinErrorTable') }
        $script:VmmWinErrorFn = [scriptblock]::Create($fn.Extent.Text + "`nGet-WinErrorInfo `$args[0] `$args[1] `$args[2] `$args[3]")
    }
    & $script:VmmWinErrorFn "$Code".Trim() "$Extend".Trim() "$Source" "$Detail"
}
