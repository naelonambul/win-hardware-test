[CmdletBinding()]
param([datetime]$Since, [datetime]$Until = (Get-Date), [switch]$Json)

$boot = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
if (!$PSBoundParameters.ContainsKey('Since')) { $Since = $boot }
if ($Until -lt $Since) { throw 'Until must be at or after Since.' }
$counts = [ordered]@{ WHEA=0; KernelPower41=0; BugCheck=0; nvlddmkm=0; amdkmdag=0; Display4101=0 }
$ids = @{}
$providers = @('Microsoft-Windows-WHEA-Logger','Microsoft-Windows-Kernel-Power','BugCheck','Microsoft-Windows-WER-SystemErrorReporting','nvlddmkm','amdkmdag','Display')
$details = @(try {
    Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=$Since; EndTime=$Until} -ErrorAction Stop | ForEach-Object {
        $event = $_
        if ($providers -contains $event.ProviderName -and $event.TimeCreated -ge $Since -and $event.TimeCreated -le $Until) {
            $category = switch ($event.ProviderName) {
                'Microsoft-Windows-WHEA-Logger' { 'WHEA' }
                'Microsoft-Windows-Kernel-Power' { if ($event.Id -eq 41) { 'KernelPower41' } }
                'Microsoft-Windows-WER-SystemErrorReporting' { if ($event.Id -eq 1001) { 'BugCheck' } }
                'Display' { if ($event.Id -eq 4101) { 'Display4101' } }
                default { $event.ProviderName }
            }
            if ($category) {
                $counts[$category]++
                if ($category -eq 'WHEA') { $ids[[string]$event.Id]++ }
                [pscustomobject]@{ Time=$event.TimeCreated.ToString('o'); Provider=$event.ProviderName; ID=$event.Id; RecordId=$event.RecordId; Message=$event.Message }
            }
        }
    }
} catch { if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound,*') { throw } })
$result = [ordered]@{ Since=$Since.ToString('o'); Until=$Until.ToString('o'); LastBootUpTime=$boot.ToString('o'); Counts=$counts; WHEAByID=$ids; Events=$details }
if ($Json) { $result | ConvertTo-Json -Depth 5 }
else { foreach ($key in $result.Keys) { "$key = $(ConvertTo-Json -InputObject $result[$key] -Depth 5)" } }
