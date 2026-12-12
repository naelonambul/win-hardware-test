@echo off
setlocal DisableDelayedExpansion
set "setupScript=%~dp0setup-remote-access.ps1"
set "ps=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
cd /d "%SystemRoot%\System32"
set "setupOption="
if /i "%~1"=="-NonInteractive" set "setupOption=-NonInteractive"
net session >nul 2>&1
if errorlevel 1 goto elevate
"%ps%" -NoProfile -ExecutionPolicy Bypass -File "%setupScript%" %setupOption%
goto finish
:elevate
"%ps%" -NoProfile -Command "try { $q = [char]39; $path = $env:setupScript.Replace([string]$q,([string]$q + $q)); $cmd = '& powershell.exe -NoProfile -ExecutionPolicy Bypass -File ' + $q + $path + $q + ' ' + $env:setupOption + '; $rc = $LASTEXITCODE; '; if (!$env:setupOption) { $cmd += 'Read-Host ''Press Enter to close''; ' }; $cmd += 'exit $rc'; $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd)); $p = Start-Process -FilePath $env:ps -ArgumentList ('-NoProfile -EncodedCommand ' + $encoded) -Verb RunAs -Wait -PassThru; exit $p.ExitCode } catch { Write-Error $_; exit 1 }"
if not errorlevel 1 exit /b 0
:finish
set "rc=%errorlevel%"
if defined setupOption exit /b %rc%
pause
exit /b %rc%
