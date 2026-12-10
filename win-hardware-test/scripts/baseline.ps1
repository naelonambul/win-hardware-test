[CmdletBinding()]
param([switch]$Json)

function Read-Section([scriptblock]$Query) {
    try {
        $ErrorActionPreference = 'Stop'
        & $Query
    } catch { [pscustomobject]@{ Unavailable = $_.Exception.Message } }
}

$os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$data = [ordered]@{
    Timestamp = (Get-Date).ToString('o')
    Hostname = $env:COMPUTERNAME
    OS = $os | Select-Object Caption,Version,@{n='LastBootUpTime';e={$_.LastBootUpTime.ToString('o')}}
    Motherboard = @(Read-Section { Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer,Product,Version })
    BIOS = @(Read-Section { Get-CimInstance Win32_BIOS | Select-Object Manufacturer,SMBIOSBIOSVersion })
    CPU = @(Read-Section { Get-CimInstance Win32_Processor | Select-Object Name,NumberOfCores,NumberOfLogicalProcessors })
    DIMMs = @(Read-Section { Get-CimInstance Win32_PhysicalMemory | Select-Object DeviceLocator,Manufacturer,PartNumber,Capacity,ConfiguredClockSpeed,DataWidth,TotalWidth })
    FirmwareECC = @(Read-Section { Get-CimInstance Win32_PhysicalMemoryArray | Select-Object Tag,MemoryErrorCorrection })
    GPU = @(Read-Section { Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,PNPDeviceID })
    Nvidia = @(Read-Section {
        $smi = Get-Command nvidia-smi.exe -CommandType Application -ErrorAction Stop
        & $smi.Source --query-gpu=name,driver_version,memory.total --format=csv
        if ($LASTEXITCODE) { throw "nvidia-smi exited $LASTEXITCODE" }
    })
    PresentDeviceIssues = @(Read-Section { Get-PnpDevice -PresentOnly | Where-Object Status -ne OK | Select-Object Class,FriendlyName,InstanceId,Status })
    Storage = @(Read-Section {
        foreach ($disk in Get-PhysicalDisk) {
            [pscustomobject]@{
                Name = $disk.FriendlyName
                DeviceId = $disk.DeviceId
                Health = [string]$disk.HealthStatus
                OperationalStatus = @($disk.OperationalStatus | ForEach-Object { [string]$_ })
                Reliability = Read-Section { $disk | Get-StorageReliabilityCounter | Select-Object Temperature,Wear,PowerOnHours,ReadErrorsTotal,WriteErrorsTotal,ReadErrorsUncorrected,WriteErrorsUncorrected }
            }
        }
    })
    LogonUIPresent = [bool](Get-Process LogonUI -ErrorAction SilentlyContinue)
    IsAdministrator = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
if ($Json) { $data | ConvertTo-Json -Depth 8 }
else { foreach ($key in $data.Keys) { "$key = $(ConvertTo-Json -InputObject $data[$key] -Depth 8)" } }
