param(
    [string]$KeySourceDir = $PSScriptRoot,
    [switch]$SkipRdp,
    [switch]$SkipWol,
    [switch]$Json,
    [switch]$AllowNoKey,
    [string]$ComputerName,
    [switch]$SkipRename,
    [switch]$NonInteractive,
    [switch]$SkipPasswordPrompt
)
$ErrorActionPreference = 'Stop'
$isInteractive = !$Json -and !$NonInteractive -and [Environment]::UserInteractive
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script as Administrator.'
}

function Invoke-SystemTool($name, [string[]]$arguments) {
    $output = & "$env:SystemRoot\System32\$name" @arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "$name failed ($LASTEXITCODE) $output" }
}

$target = Join-Path $env:ProgramData 'ssh\administrators_authorized_keys'
$preferred = Join-Path $KeySourceDir 'administrators_authorized_keys'
$files = @(if (Test-Path -LiteralPath $preferred -PathType Leaf) {
    Get-Item -LiteralPath $preferred
} elseif (Test-Path -LiteralPath $KeySourceDir -PathType Container) {
    Get-ChildItem -LiteralPath $KeySourceDir -File -Filter '*.pub' | Sort-Object Name
})
$warningText = $null
if (!$files.Count) {
    $warningText = "No public key file found in $KeySourceDir."
    if (!$Json) { Write-Warning $warningText }
}
$pattern = '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(?:256|384|521)|sk-ssh-ed25519@openssh\.com|sk-ecdsa-sha2-nistp256@openssh\.com)\s+([A-Za-z0-9+/]+={0,2})(?:\s+.*)?$'
$seen = New-Object 'System.Collections.Generic.HashSet[string]'
$lines = New-Object 'System.Collections.Generic.List[string]'
$paths = @(if (Test-Path -LiteralPath $target) { $target })
foreach ($file in $files) { $paths += $file.FullName }
foreach ($path in $paths) {
    foreach ($line in [IO.File]::ReadAllLines($path)) {
        $key = $line.Trim()
        if (!$key -or $key.StartsWith('#')) { continue }
        if ($key -cnotmatch $pattern) { throw "Invalid public key entry in $path" }
        try { $blob = [Convert]::FromBase64String($Matches[2]) }
        catch [FormatException] { throw "Invalid Base64 public key in $path" }
        $type = $Matches[1]
        $offset = 0
        $lengths = @()
        $starts = @()
        while ($offset -lt $blob.Length) {
            if ($lengths.Count -ge 4 -or $blob.Length - $offset -lt 4) {
                throw "Invalid public key field header in $path"
            }
            $length = [long]0
            foreach ($i in 0..3) { $length = $length * 256 + $blob[$offset + $i] }
            $offset += 4
            if ($length -gt $blob.Length - $offset) { throw "Truncated public key field in $path" }
            $starts += $offset
            $lengths += [int]$length
            $offset += [int]$length
        }
        if ($offset -ne $blob.Length -or $lengths.Count -eq 0 -or $lengths[0] -ne $type.Length -or
            [Text.Encoding]::ASCII.GetString($blob, 4, $lengths[0]) -cne $type) {
            throw "Invalid public key type prefix in $path"
        }
        $valid = switch -Wildcard ($type) {
            'ssh-ed25519' { $lengths.Count -eq 2 -and $lengths[1] -eq 32 }
            'ssh-rsa' {
                $lengths.Count -eq 3 -and $lengths[1] -ge 1 -and $lengths[2] -ge 128 -and
                    ($blob[$starts[1]..($starts[1] + $lengths[1] - 1)] -ne 0).Count -gt 0 -and
                    ($blob[$starts[2]..($blob.Length - 1)] -ne 0).Count -gt 0
            }
            'sk-ssh-ed25519@openssh.com' {
                $lengths.Count -eq 3 -and $lengths[1] -eq 32 -and $lengths[2] -ge 1
            }
            '*ecdsa-sha2-*' {
                $curve = ($type.Split('-')[-1]).Split('@')[0]
                $pointLength = @{ nistp256 = 65; nistp384 = 97; nistp521 = 133 }[$curve]
                $securityKey = $type.StartsWith('sk-')
                $lengths.Count -eq (3 + [int]$securityKey) -and $lengths[1] -eq $curve.Length -and
                    [Text.Encoding]::ASCII.GetString($blob, (8 + $lengths[0]), $lengths[1]) -ceq $curve -and
                    $lengths[2] -eq $pointLength -and $blob[$starts[2]] -eq 0x04 -and (!$securityKey -or $lengths[3] -ge 1)
            }
        }
        if (!$valid) { throw "Invalid $type public key fields in $path" }
        if ($seen.Add("$($Matches[1]) $($Matches[2])")) { $lines.Add($key) }
    }
}
if (!$lines.Count -and !$AllowNoKey) {
    throw "Place a valid SSH public key (.pub or administrators_authorized_keys) in $KeySourceDir and re-run."
}

$keygen = "$env:SystemRoot\System32\OpenSSH\ssh-keygen.exe"
if ($lines.Count -and (Test-Path -LiteralPath $keygen -PathType Leaf)) {
    $tempKey = [IO.Path]::GetTempFileName()
    try {
        foreach ($key in $lines) {
            [IO.File]::WriteAllText($tempKey, $key + [Environment]::NewLine)
            $output = & $keygen -lf $tempKey 2>&1
            if ($LASTEXITCODE -ne 0) { throw "ssh-keygen.exe failed ($LASTEXITCODE) $output" }
        }
    } finally {
        [IO.File]::Delete($tempKey)
    }
}

if ($isInteractive -and !$SkipPasswordPrompt) {
    try {
        $localUser = Get-LocalUser -Name $env:USERNAME -ErrorAction SilentlyContinue
        $blankPassword = $localUser -and $null -eq $localUser.PasswordLastSet
        # Windows can timestamp PasswordLastSet at creation even for a blank password.
        if ($localUser -and !$blankPassword) {
            if (!('LocalPasswordProbe' -as [type])) {
                Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class LocalPasswordProbe {
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    private static extern bool LogonUserW(string user, string domain, string password,
        int logonType, int provider, out IntPtr token);

    [DllImport("kernel32.dll")]
    private static extern bool CloseHandle(IntPtr handle);

    public static bool IsBlank(string user) {
        IntPtr token = IntPtr.Zero;
        try {
            bool ok = LogonUserW(user, ".", "", 3, 0, out token);
            // LimitBlankPasswordUse can block network logon with ERROR_ACCOUNT_RESTRICTION.
            return ok || Marshal.GetLastWin32Error() == 1327;
        } finally {
            if (token != IntPtr.Zero) CloseHandle(token);
        }
    }
}
'@
            }
            $blankPassword = [LocalPasswordProbe]::IsBlank($env:USERNAME)
        }
        if ($blankPassword) {
            Write-Host "Local account '$env:USERNAME' currently has no password. A password is required for RDP sign-in."
            $pwd1 = Read-Host -AsSecureString 'Enter a new password for this local account (press Enter to skip)'
            $pwd2 = $null
            $first = $second = [IntPtr]::Zero
            try {
                if ($pwd1.Length -gt 0) {
                    $pwd2 = Read-Host -AsSecureString 'Confirm the new password'
                    $first = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($pwd1)
                    $second = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($pwd2)
                    $same = $pwd1.Length -eq $pwd2.Length
                    for ($i = 0; $same -and $i -lt $pwd1.Length; $i++) {
                        $same = [Runtime.InteropServices.Marshal]::ReadInt16($first, 2 * $i) -eq [Runtime.InteropServices.Marshal]::ReadInt16($second, 2 * $i)
                    }
                    if ($same) {
                        Set-LocalUser -Name $env:USERNAME -Password $pwd1
                        Write-Host 'Local account password set.'
                    } else {
                        Write-Warning 'Passwords did not match. Continuing SSH setup without changing the password.'
                    }
                }
            } finally {
                if ($first -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($first) }
                if ($second -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($second) }
                if ($pwd2) { $pwd2.Dispose() }
                if ($pwd1) { $pwd1.Dispose() }
            }
        }
    } catch {
        Write-Warning 'Could not check or set the local password. Continuing SSH setup.'
    }
}

$sshdPendingReboot = $false
if (!(Get-Service -Name sshd -ErrorAction SilentlyContinue)) {
    $cap = Get-WindowsCapability -Online -Name 'OpenSSH.Server*' | Select-Object -First 1
    if ($null -eq $cap) { throw 'OpenSSH.Server Windows capability not found.' }

    $install = $null
    if ($cap.State -notin @('Installed', 'InstallPending')) {
        $install = Add-WindowsCapability -Online -Name $cap.Name
    }

    for ($attempt = 0; $attempt -lt 5; $attempt++) {
        if (Get-Service -Name sshd -ErrorAction SilentlyContinue) { break }
        Start-Sleep -Seconds 1
    }
    $service = Get-Service -Name sshd -ErrorAction SilentlyContinue
    if (!$service) {
        $cap = Get-WindowsCapability -Online -Name $cap.Name
    }
    if (!$service -and ($cap.State -eq 'InstallPending' -or ($install -and $install.RestartNeeded))) {
        $sshdPendingReboot = $true
        $taskName = 'WinHardwareTest-FinishSshd'
        $finishSshd = @'
try {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($timer.Elapsed.TotalSeconds -lt 60) {
        if (Get-Service -Name sshd -ErrorAction SilentlyContinue) {
            sc.exe config sshd start= auto obj= LocalSystem
            sc.exe failure sshd reset= 86400 actions= restart/5000/restart/5000/restart/5000
            Start-Service sshd -ErrorAction Stop
            if (Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue) {
                Set-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -Enabled True -Profile Any -Action Allow -Direction Inbound -Protocol TCP -LocalPort 22
            } else {
                New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH-Server-In-TCP' -Direction Inbound -Protocol TCP -LocalPort 22 -Action Allow -Profile Any | Out-Null
            }
            break
        }
        Start-Sleep -Seconds 1
    }
} finally {
    schtasks.exe /Delete /TN 'WinHardwareTest-FinishSshd' /F
}
'@
        $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($finishSshd))
        $exe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        $options = "-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand $enc"
        try {
            Invoke-SystemTool schtasks.exe @('/Create','/TN',$taskName,'/SC','ONSTART','/RU','SYSTEM','/RL','HIGHEST','/F','/TR',"$exe $options")
        } catch {
            # Some schtasks versions limit /TR to 261 characters. Pass arguments separately.
            $action = New-ScheduledTaskAction -Execute $exe -Argument $options
            $trigger = New-ScheduledTaskTrigger -AtStartup
            $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
            Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -User SYSTEM -RunLevel Highest -Force -ErrorAction Stop | Out-Null
        }
    }
    if (!$service -and !$sshdPendingReboot) {
        throw "OpenSSH Server FoD did not register sshd (State: $($cap.State)). Verify internet/LAN connectivity and retry."
    }
}
if (!$sshdPendingReboot) {
    Invoke-SystemTool sc.exe @('config','sshd','start=','auto','obj=','LocalSystem')
    Invoke-SystemTool sc.exe @('failure','sshd','reset=','86400','actions=','restart/5000/restart/5000/restart/5000')
}
$rule = 'OpenSSH-Server-In-TCP'
if (Get-NetFirewallRule -Name $rule -ErrorAction SilentlyContinue) {
    Set-NetFirewallRule -Name $rule -Enabled True -Profile Any -Action Allow -Direction Inbound -Protocol TCP -LocalPort 22
} else {
    New-NetFirewallRule -Name $rule -DisplayName $rule -Direction Inbound -Protocol TCP -LocalPort 22 -Action Allow -Profile Any | Out-Null
}
$reg = 'HKLM:\SOFTWARE\OpenSSH'
if (!(Test-Path $reg)) { New-Item $reg | Out-Null }
New-ItemProperty $reg DefaultShell -Value "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -PropertyType String -Force | Out-Null
if (!$sshdPendingReboot) { Start-Service sshd }

$aclStatus = 'File absent'
if ($files.Count -or (Test-Path -LiteralPath $target)) {
    if (!(Test-Path -LiteralPath $target)) { New-Item -Path $target -ItemType File -Force | Out-Null }
    Invoke-SystemTool icacls.exe @($target,'/reset')
    Invoke-SystemTool icacls.exe @($target,'/inheritance:r','/grant:r','*S-1-5-32-544:F','/grant:r','*S-1-5-18:F')
    Invoke-SystemTool icacls.exe @($target,'/verify')
    $acl = Get-Acl -LiteralPath $target
    $aces = $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])
    $allowed = @($aces | Where-Object {
        $_.AccessControlType -eq 'Allow' -and $_.FileSystemRights -eq 'FullControl' -and
            $_.IdentityReference.Value -in 'S-1-5-32-544','S-1-5-18'
    } | ForEach-Object { $_.IdentityReference.Value } | Sort-Object -Unique)
    if (!$acl.AreAccessRulesProtected -or $aces.Count -ne 2 -or $allowed.Count -ne 2) { throw 'Unexpected key file ACL.' }
    if ($files.Count) { [IO.File]::WriteAllLines($target,$lines,(New-Object Text.UTF8Encoding($false))) }
    $aclStatus = 'Verified'
}

Invoke-SystemTool powercfg.exe @('/change','standby-timeout-ac','0')
Invoke-SystemTool powercfg.exe @('/change','hibernate-timeout-ac','0')

function Set-WolAdvancedProperty($properties, [string]$keyword, [string]$value) {
    # Match literal leading asterisks and target only the driver's existing property.
    $property = $properties | Where-Object { $_.RegistryKeyword -eq $keyword }
    if (!$property) { return }
    try {
        Set-NetAdapterAdvancedProperty -InputObject $property -RegistryValue $value -NoRestart -ErrorAction Stop | Out-Null
        "$keyword=$value"
    } catch { Write-Verbose "Could not set $keyword on $($property.Name): $_" }
}

$wol = @(if ($SkipWol) { 'Skipped' } else {
    New-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' HiberbootEnabled -PropertyType DWord -Value 0 -Force | Out-Null
    'Fast Startup disabled'
    foreach ($nic in Get-NetAdapter -Physical | Where-Object { $_.InterfaceType -eq 6 -and $_.NdisPhysicalMedium -eq 14 }) {
        $driver = "$($nic.InterfaceDescription) $($nic.DriverProvider)"
        $vendor = if ($nic.PnPDeviceID -match '^PCI\\VEN_8086') { 'Intel' }
            elseif ($nic.PnPDeviceID -match '^PCI\\VEN_10EC') { 'Realtek' }
            elseif ($driver -match 'Intel') { 'Intel' }
            elseif ($driver -match 'Realtek') { 'Realtek' }
            else { 'Generic' }

        # Some drivers reset wake flags when power-saving settings change.
        $settings = switch ($vendor) {
            'Intel' { [ordered]@{
                EEELinkAdvertisement = 0; '*EEE' = 0
                '*WakeOnMagicPacket' = 1; WakeOnMagicPacketFromPowerOff = 1; WakeFromPowerOff = 1; EnablePME = 1
            } }
            'Realtek' { [ordered]@{
                '*EEE' = 0; EEE = 0; EnableGreenEthernet = 0; PowerSavingMode = 0
                '*WakeOnMagicPacket' = 1; S5WakeOnLan = 1
            } }
            default { [ordered]@{
                '*EEE' = 0
                '*WakeOnMagicPacket' = 1; EnablePME = 1; S5WakeOnLan = 1
            } }
        }
        $name = [WildcardPattern]::Escape($nic.Name)
        $applied = @()
        try {
            $properties = Get-NetAdapterAdvancedProperty -Name $name -AllProperties -ErrorAction Stop
            $applied = @(foreach ($key in $settings.Keys) {
                Set-WolAdvancedProperty $properties $key $settings[$key]
            })
        } catch { Write-Verbose "Advanced settings unavailable for $($nic.Name): $_" }

        try {
            Enable-NetAdapterPowerManagement -Name $name -WakeOnMagicPacket -NoRestart | Out-Null
            Invoke-SystemTool powercfg.exe @('/deviceenablewake',$nic.InterfaceDescription)
            $status = 'wake enabled'
        } catch { $status = "wake setup incomplete ($($_.Exception.Message))" }

        if ($nic.PnPDeviceID) {
            try {
                $instance = '^' + [regex]::Escape($nic.PnPDeviceID) + '(_\d+)?$'
                Get-CimInstance -Namespace root/wmi -ClassName MSNdis_DeviceWakeOnMagicPacketOnly -ErrorAction Stop |
                    Where-Object { $_.InstanceName -match $instance } |
                    Set-CimInstance -Property @{ EnableWakeOnMagicPacketOnly = $true } -ErrorAction Stop
            } catch { Write-Verbose "Magic packet filter unavailable for $($nic.Name): $_" }
        }
        $details = if ($applied.Count) { " ($($applied -join ', '))" }
        "$($nic.Name) [$vendor] $status$details"
    }
})
$rdp = 'Skipped'
$termState = $null
$tcp3389Listening = $null
if (!$SkipRdp) {
    $edition = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID
    if ($edition -match '^(Professional|Enterprise|Education|IoTEnterprise)') {
        $ts = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
        Set-ItemProperty "$ts\WinStations\RDP-Tcp" UserAuthentication 1
        Set-ItemProperty $ts fDenyTSConnections 0
        Enable-NetFirewallRule -Name RemoteDesktop-UserMode-In-TCP,RemoteDesktop-UserMode-In-UDP
        try {
            if ((Get-Service TermService).StartType -eq 'Disabled') {
                Set-Service TermService -StartupType Manual
            }
            Start-Service TermService
        } catch { $rdp = "TermService startup failed ($($_.Exception.Message))" }
        $termState = (Get-Service TermService).Status.ToString()
        $termPid = (Get-CimInstance Win32_Service -Filter "Name='TermService'").ProcessId
        $tcp3389Listening = $termPid -gt 0 -and [bool](Get-NetTCPConnection -State Listen -LocalPort 3389 -ErrorAction SilentlyContinue |
            Where-Object { $_.OwningProcess -eq $termPid })
        if ($rdp -eq 'Skipped') {
            if ($termState -eq 'Running' -and $tcp3389Listening) { $rdp = "Enabled with NLA ($edition)" }
            else { $rdp = "Configured with NLA, awaiting service or listener ($edition)" }
        }
    } else { $rdp = "Skipped RDP host setup for edition $edition" }
}
$pendingComputerName = $null
$renameNote = $null
if (!$SkipRename) {
    $namePattern = '^[A-Za-z0-9](?:[A-Za-z0-9-]{0,13}[A-Za-z0-9])?$'
    $candidate = $null
    if ($ComputerName) {
        $candidate = $ComputerName.Trim()
        if ($candidate -cnotmatch $namePattern -or $candidate -match '^\d+$') {
            throw 'Invalid -ComputerName. Use 1-15 ASCII letters, digits or hyphens, with no leading or trailing hyphen and not all digits.'
        }
    } elseif ($env:COMPUTERNAME -cmatch '^DESKTOP-[A-Z0-9]{7}$') {
        $suffix = ($env:USERNAME -creplace '[^A-Za-z0-9-]', '').Trim('-').ToUpperInvariant()
        if ($suffix) {
            $candidate = 'WIN-' + $suffix.Substring(0, [Math]::Min(11, $suffix.Length)).TrimEnd('-')
        }
    }
    if ($candidate -cmatch $namePattern -and $candidate -ine $env:COMPUTERNAME) {
        try {
            Rename-Computer -NewName $candidate -Force -ErrorAction Stop -WarningAction SilentlyContinue
            $pendingComputerName = $candidate
        } catch {
            if ($ComputerName) { throw }
            $renameNote = "Automatic rename to $candidate failed ($($_.Exception.Message))"
            $warningText = (@($warningText, $renameNote) -ne $null) -join ' '
            if (!$Json) { Write-Warning $renameNote }
        }
    }
}
$summary = [pscustomobject]@{
    ComputerName = $env:COMPUTERNAME
    PendingComputerName = $pendingComputerName
    IPv4 = @(Get-NetIPConfiguration | Where-Object { $_.NetAdapter.Status -eq 'Up' } | ForEach-Object { $_.IPv4Address.IPAddress } | Where-Object { $_ })
    Sshd = if ($sshdPendingReboot) { 'InstallPending (auto-finish on boot)' } else { (Get-Service sshd).Status.ToString() }
    RebootRequired = [bool]($sshdPendingReboot -or $pendingComputerName)
    Tcp22Listening = [bool](Get-NetTCPConnection -State Listen -LocalPort 22 -ErrorAction SilentlyContinue)
    AdminKeyCount = $lines.Count
    AdminKeyAcl = $aclStatus
    TermService = $termState
    Tcp3389Listening = $tcp3389Listening
    Rdp = $rdp
    Wol = $wol
    Warning = $warningText
}
if ($Json) { $summary | ConvertTo-Json } else { $summary | Format-List | Out-Host }

if ($isInteractive -and ($sshdPendingReboot -or $pendingComputerName)) {
    Write-Host 'A reboot is required to complete setup (OpenSSH Server / computer name). After reboot, SSH will be ready automatically without logging in.' -ForegroundColor Yellow
    $ans = Read-Host 'Reboot Windows now? (Y/N)'
    if ($ans -match '^[Yy]') {
        Invoke-SystemTool shutdown.exe @('/r','/t','5','/c','Complete remote-access setup')
    }
}
