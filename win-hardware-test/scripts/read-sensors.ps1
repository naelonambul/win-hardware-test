[CmdletBinding()]
param([string]$LhmPath = 'C:\Tools\hwcheck\lhm', [switch]$Json)

$ErrorActionPreference = 'Stop'
$dll = Join-Path $LhmPath LibreHardwareMonitorLib.dll
if (!(Test-Path -LiteralPath $dll -PathType Leaf)) {
    [Console]::Error.WriteLine("Run winget install --id namazso.PawnIO -e as administrator. Download the Windows .NET Framework release ZIP from https://github.com/LibreHardwareMonitor/LibreHardwareMonitor/releases and extract its DLLs into $LhmPath so $dll exists.")
    exit 1
}
[void][Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $dll).ProviderPath)
$computer = New-Object LibreHardwareMonitor.Hardware.Computer
$computer.IsCpuEnabled = $true
$computer.IsMotherboardEnabled = $true
$computer.IsControllerEnabled = $true
$computer.IsGpuEnabled = $true

function Read-Hardware($Hardware, [string]$Root) {
    $Hardware.Update()
    foreach ($sensor in $Hardware.Sensors) {
        if ($null -ne $sensor.Value) {
            [pscustomobject]@{ Root=$Root; Hardware=$Hardware.Name; Type=[string]$sensor.SensorType; Name=$sensor.Name; Value=$sensor.Value }
        }
    }
    foreach ($child in $Hardware.SubHardware) { Read-Hardware $child $Root }
}
try {
    $computer.Open()
    $samples = @(foreach ($hw in $computer.Hardware) { Read-Hardware $hw ([string]$hw.HardwareType) })
} finally { $computer.Close() }

function Select-Sensors($Root, $Type, $Pattern) {
    $found = @($samples | Where-Object { $_.Root -match $Root -and $_.Type -eq $Type -and $_.Name -match $Pattern })
    if (!$found.Count) { 'Unavailable' } else { $found }
}
$board = 'Motherboard|SuperIO|EmbeddedController|Controller'
$clocks = @($samples | Where-Object { $_.Root -eq 'Cpu' -and $_.Type -eq 'Clock' -and $_.Name -match 'Core' -and $_.Name -notmatch 'Effective|Average' })
$range = $clocks | Measure-Object -Property Value -Minimum -Maximum
$data = [ordered]@{
    CpuTemperatureC = @(Select-Sensors '^Cpu$' Temperature 'Package|Tctl|Tdie|CPU Die')
    CpuPackageWatts = @(Select-Sensors '^Cpu$' Power 'Package')
    CoreClockMinMHz = if ($clocks.Count) { $range.Minimum } else { 'Unavailable' }
    CoreClockMaxMHz = if ($clocks.Count) { $range.Maximum } else { 'Unavailable' }
    BoardTemperatureC = @(Select-Sensors $board Temperature 'VRM|MOS|Chipset|PCH')
    BoardFanRPM = @(Select-Sensors $board Fan 'Chipset|PCH|System|Chassis|SYS.?FAN')
    Rail12V = @(Select-Sensors $board Voltage '(?<![0-9.-])\+?12\s*V\b')
    Nvidia = 'Unavailable'
}
$smi = Get-Command nvidia-smi.exe -CommandType Application -ErrorAction SilentlyContinue
if ($smi) {
    $metrics = @(& $smi.Source --query-gpu=name,temperature.gpu,power.draw,clocks.gr,utilization.gpu --format=csv)
    if ($LASTEXITCODE -eq 0) { $data.Nvidia = $metrics }
}
if ($Json) { $data | ConvertTo-Json -Depth 5 }
else { foreach ($key in $data.Keys) { "$key = $(ConvertTo-Json -InputObject $data[$key] -Depth 5)" } }
