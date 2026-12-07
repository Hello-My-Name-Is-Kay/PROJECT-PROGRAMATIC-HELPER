function Get-VmmWinCaseResearch {
    # Probable causes of a Windows error case (Cause, Research, Steps, Link, From), from the built-in research table
    # Get-WinCaseKb in Resources\VmmHostAgent.ps1 (the same text runs on the hosts), loaded once by AST.
    [CmdletBinding()]
    param([AllowEmptyString()][string]$RootText = '', [AllowEmptyCollection()][string[]]$OtherText = @())
    if (-not $script:VmmWinCaseKbFn) {
        $agent = Join-Path $script:ModuleRoot 'Resources\VmmHostAgent.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($agent, [ref]$null, [ref]$null)
        $fn = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-WinCaseKb' }, $true) | Select-Object -First 1
        if (-not $fn) { throw (New-VmmErrorRecord -Activity 'Windows error research table not found in the Extractor.' -Target $agent -Fix 'Reinstall vmm (Install.ps1) or update it (vmm update).' -Category ObjectNotFound -ErrorId 'VmmWinCaseKb') }
        $script:VmmWinCaseKbFn = [scriptblock]::Create($fn.Extent.Text + "`nGet-WinCaseKb `$args[0] `$args[1]")
    }
    @(& $script:VmmWinCaseKbFn "$RootText" @($OtherText))
}
