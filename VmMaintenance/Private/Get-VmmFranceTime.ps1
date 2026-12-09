function Get-VmmFranceTime {
    # The same moment in France (Paris, 'Romance Standard Time'; one hour ahead of Lisbon all year), as 'HH:mm'.
    # $At is a Lisbon (working zone) time as Get-VmmTimeWindow returns it.
    [CmdletBinding()]
    param([Parameter(Mandatory)][datetime]$At)
    try {
        $lis = [TimeZoneInfo]::FindSystemTimeZoneById((Get-VmmTimeWindow).ZoneId)
        $par = $null
        foreach ($id in 'Romance Standard Time', 'Europe/Paris') { try { $par = [TimeZoneInfo]::FindSystemTimeZoneById($id); break } catch { } }
        $utc = [TimeZoneInfo]::ConvertTimeToUtc([datetime]::SpecifyKind($At, 'Unspecified'), $lis)
        return [TimeZoneInfo]::ConvertTimeFromUtc($utc, $par).ToString('HH:mm')
    } catch { return $At.AddHours(1).ToString('HH:mm') }
}
