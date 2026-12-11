#requires -Version 5.1
param(
    [bool]$ExcludeDisplay = $true,
    [string]$IncludePattern = '',
    [switch]$DryRun,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
$summary = [ordered]@{
    DryRun = [bool]$DryRun
    Matching = @()
    Skipped = @()
    Installed = @()
    Failed = @()
    DownloadResultCode = $null
    InstallResultCode = $null
    RebootRequired = $false
    Error = $null
}
try {
    $principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    $admin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $admin -and -not $DryRun) {
        throw 'Run in an elevated Windows PowerShell session to install drivers, or use -DryRun.'
    }
    $session = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    $result = $searcher.Search("IsInstalled = 0 and Type = 'Driver' and IsHidden = 0")
    if ($result.ResultCode -ne 2) { throw "Driver search returned result code $($result.ResultCode)." }
    $selected = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($update in $result.Updates) {
        $description = "$($update.DriverClass) $($update.Title) $($update.DriverModel)"
        if ($ExcludeDisplay -and $description -match 'NVIDIA|Radeon|Intel.*\bArc\b|Display|Graphics') {
            $summary.Skipped += $update.Title
            continue
        }
        if ($IncludePattern -and $description -notmatch $IncludePattern) {
            $summary.Skipped += $update.Title
            continue
        }
        $summary.Matching += $update.Title
        if (-not $DryRun) {
            if (-not $update.EulaAccepted) { $update.AcceptEula() }
            [void]$selected.Add($update)
        }
    }
    if ($selected.Count -gt 0) {
        $downloader = $session.CreateUpdateDownloader()
        $downloader.Updates = $selected
        $download = $downloader.Download()
        $summary.DownloadResultCode = [int]$download.ResultCode
        $ready = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($update in $selected) {
            if ($update.IsDownloaded) { [void]$ready.Add($update) }
            else { $summary.Failed += $update.Title }
        }
        if ($ready.Count -gt 0) {
            $installer = $session.CreateUpdateInstaller()
            $installer.Updates = $ready
            $installation = $installer.Install()
            $summary.InstallResultCode = [int]$installation.ResultCode
            $summary.RebootRequired = [bool]$installation.RebootRequired
            for ($i = 0; $i -lt $ready.Count; $i++) {
                $title = $ready.Item($i).Title
                if ($installation.GetUpdateResult($i).ResultCode -eq 2) { $summary.Installed += $title }
                else { $summary.Failed += $title }
            }
        }
    }
} catch {
    $summary.Error = $_.Exception.Message
    if ($DryRun -and -not $admin) { $summary.Error += ' Retry the search from an elevated Windows PowerShell session.' }
}
$FormatEnumerationLimit = -1
if ($Json) { $summary | ConvertTo-Json -Depth 3 }
else { [pscustomobject]$summary | Format-List | Out-String -Width 4096 }
if ($summary.Error -or $summary.Failed.Count) { exit 1 }
