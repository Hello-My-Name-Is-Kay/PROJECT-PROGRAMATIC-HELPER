function Get-VmmContrastRatio {
    # WCAG contrast ratio of two colours (@{ R; G; B }): 1 (same) to 21 (black on white). 4.5 = readable body text.
    [CmdletBinding()]
    param([Parameter(Mandatory)]$A, [Parameter(Mandatory)]$B)
    $lum = {
        param($c)
        $ch = foreach ($v in @($c.R, $c.G, $c.B)) { $s = [double]$v / 255; if ($s -le 0.03928) { $s / 12.92 } else { [math]::Pow(($s + 0.055) / 1.055, 2.4) } }
        0.2126 * $ch[0] + 0.7152 * $ch[1] + 0.0722 * $ch[2]
    }
    $la = & $lum $A; $lb = & $lum $B
    $hi = [math]::Max($la, $lb); $lo = [math]::Min($la, $lb)
    [math]::Round(($hi + 0.05) / ($lo + 0.05), 2)
}
