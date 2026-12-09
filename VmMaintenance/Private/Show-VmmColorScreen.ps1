function Show-VmmColorScreen {
    # Colours of the console UI (C in the main menu, C in Settings): Enter applies a preset, B / T set the background /
    # text colour by RGB code, R removes the RGB overrides, P previews every preset. Saved in the config at once.
    [CmdletBinding()]
    param()
    $sel = 0; $status = ''
    while ($true) {
        $th = Get-VmmTheme
        $all = Get-VmmColorPreset
        $names = @($all.Keys)
        $rows = @(@{ Text = 'PRESETS (Enter applies)'; Header = $true })
        foreach ($k in $names) { $rows += @{ Text = ('{0} {1,-13} {2}' -f $(if ($k -eq $th.Name) { '*' } else { ' ' }), $k, $all[$k].About); Color = $(if ($k -eq $th.Name) { 'Ok' } else { 'Gray' }) } }
        $bg = "$(Get-VmmSetting 'UI.BackgroundRgb' -Default '')"; $fg = "$(Get-VmmSetting 'UI.TextRgb' -Default '')"
        $rows += @{ Text = 'YOUR COLOURS (override the preset)'; Header = $true }
        $rows += @{ Text = ('  B  Background RGB   {0}' -f $(if ($bg) { $bg } else { '(preset)' })); Color = 'Gray'; Key = 'B' }
        $rows += @{ Text = ('  T  Text RGB         {0}' -f $(if ($fg) { $fg } else { '(preset)' })); Color = 'Gray'; Key = 'T' }
        $rows += @{ Text = '  R  Reset            remove both overrides (back to the preset)'; Color = 'Gray'; Key = 'R' }
        $rows += @{ Text = '  P  Preview          swatches of every preset'; Color = 'Gray'; Key = 'P' }
        if (-not $status) {
            $status = "Now: $($th.Name)$(if ($th.Custom) { ' + RGB overrides' }) | contrast $($th.Contrast):1$(if ($th.Contrast -lt 4.5) { ' (low)' }) | $(if ($th.TrueColor) { '24-bit colour' } else { '16 console colours (24-bit off)' })"
            if ($th.Problem) { $status = "WARN: $($th.Problem)" }
        }
        $r = Invoke-VmmListView -Title 'Colours - background and text (RGB code or preset)' -Rows $rows -Selected $sel -Status $status `
             -Hotkeys @('B', 'T', 'R', 'P') -Help 'Enter apply | B background RGB | T text RGB | R reset | P preview | Esc back'
        $sel = $r.Index; $status = ''
        $key = $r.Action
        if ($key -eq 'Esc') { return }
        if ($key -eq 'Enter') {
            $row = $rows[$r.Index]
            if ($row.Key) { $key = $row.Key }
            else {
                $name = $names[$r.Index - 1]
                try { Set-VmmColorScheme -Preset $name 6>$null | Out-Null; $status = "Preset $name applied and saved" } catch { $status = "WARN: $($_.Exception.Message.Split([Environment]::NewLine)[0])" }
                Clear-Host; continue
            }
        }
        switch ($key) {
            'B' { $v = Read-VmmPrompt 'Background colour: #RRGGBB or R,G,B (e.g. #101820 or 16,24,32), empty = cancel'
                  if ($v) { try { Set-VmmColorScheme -Background $v 6>$null | Out-Null; $status = "Background $v saved" } catch { $status = "WARN: $($_.Exception.Message.Split([Environment]::NewLine)[0])" } }
                  Clear-Host }
            'T' { $v = Read-VmmPrompt 'Text colour: #RRGGBB or R,G,B (e.g. #E6E6E6 or 230,230,230), empty = cancel'
                  if ($v) { try { Set-VmmColorScheme -Text $v 6>$null | Out-Null; $status = "Text colour $v saved" } catch { $status = "WARN: $($_.Exception.Message.Split([Environment]::NewLine)[0])" } }
                  Clear-Host }
            'R' { try { Set-VmmColorScheme -Reset 6>$null | Out-Null; $status = 'RGB overrides removed' } catch { $status = "WARN: $($_.Exception.Message.Split([Environment]::NewLine)[0])" }; Clear-Host }
            'P' { [void](Invoke-VmmTuiAction -Title 'Colour presets' -Action { Show-VmmColorPreview; Write-VmmLog 'Enter on a preset applies it; B / T set your own background / text colour.' -Level Muted }) }
        }
    }
}
