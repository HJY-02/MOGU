# USB demo helper: build/install the demo APK and route each device's 127.0.0.1:8080 to this PC.
# The server stays bound to 127.0.0.1 (nothing is exposed to the network). See docs/DEMO.md.
#
#   .\scripts\demo-usb.ps1                      # forward port 8080 on every connected device, show status
#   .\scripts\demo-usb.ps1 -Build -Install      # build the USB demo APK, install it, forward ports
#   .\scripts\demo-usb.ps1 -Disconnect <serial> # cut one device off the server (network-drop test)
#   .\scripts\demo-usb.ps1 -Reconnect <serial>  # restore it
#   .\scripts\demo-usb.ps1 -KillApp <serial>    # force-stop the app (app-closed test), -LaunchApp to reopen
param(
 [switch]$Build,
 [switch]$Install,
 [string]$Disconnect,
 [string]$Reconnect,
 [string]$KillApp,
 [string]$LaunchApp,
 # Folder that holds .tools\flutter (defaults to the project root).
 [string]$ToolsRoot
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
if (!$ToolsRoot) { $ToolsRoot = $projectRoot }
$package = 'com.mogu.mogu'
$port = 8080
$apk = Join-Path $projectRoot 'mobile\build\app\outputs\flutter-apk\app-debug.apk'

$adb = @(
 (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'),
 $(if ($env:ANDROID_HOME) { Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe' }),
 $(if ($env:ANDROID_SDK_ROOT) { Join-Path $env:ANDROID_SDK_ROOT 'platform-tools\adb.exe' })
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (!$adb) { throw 'adb not found. Install Android SDK platform-tools.' }

function Invoke-Adb([string]$serial, [string[]]$arguments) {
 # adb writes warnings to stderr; judge success by exit code only (Windows PowerShell 5.1 treats stderr as errors).
 $ErrorActionPreference = 'Continue'
 & $adb -s $serial @arguments 2>&1 | ForEach-Object { "$_" }
 if ($LASTEXITCODE -ne 0) { throw "adb $($arguments -join ' ') failed on $serial" }
}

if ($Disconnect) { Invoke-Adb $Disconnect @('reverse', '--remove', "tcp:$port"); Write-Output "$Disconnect is now cut off from the server."; exit 0 }
if ($Reconnect) { Invoke-Adb $Reconnect @('reverse', "tcp:$port", "tcp:$port"); Write-Output "$Reconnect is connected to the server again."; exit 0 }
if ($KillApp) { Invoke-Adb $KillApp @('shell', 'am', 'force-stop', $package); Write-Output "App stopped on $KillApp."; exit 0 }
if ($LaunchApp) { Invoke-Adb $LaunchApp @('shell', 'am', 'start', '-n', "$package/.MainActivity") | Out-Null; Write-Output "App launched on $LaunchApp."; exit 0 }

if ($Build) {
 $flutter = Join-Path $ToolsRoot '.tools\flutter\bin\flutter.bat'
 if (!(Test-Path $flutter)) { throw "Flutter not found at $flutter. Pass -ToolsRoot." }
 Push-Location (Join-Path $projectRoot 'mobile')
 try {
  & $flutter build apk --debug "--dart-define=API_URL=http://127.0.0.1:$port"
  if ($LASTEXITCODE -ne 0) { throw 'APK build failed.' }
 } finally { Pop-Location }
}

$lines = & $adb devices | Select-Object -Skip 1 | Where-Object { $_ -match '\S' }
$ready = @(); $blocked = @()
foreach ($line in $lines) {
 $serial, $state = ($line -split '\s+')[0, 1]
 if ($state -eq 'device') { $ready += $serial } else { $blocked += "$serial ($state)" }
}
foreach ($b in $blocked) { Write-Warning "Not usable: $b. Unlock the phone and accept 'Allow USB debugging'." }
if ($ready.Count -eq 0) { throw 'No usable device. Connect a phone by USB or start an emulator.' }

foreach ($serial in $ready) {
 if ($Install) {
  if (!(Test-Path $apk)) { throw "APK not found at $apk. Run with -Build first." }
  Invoke-Adb $serial @('install', '-r', $apk) | Out-Null
  Write-Output "$serial : installed demo APK"
 }
 # Forwarding is lost when USB or adb restarts, so it is re-applied on every run.
 Invoke-Adb $serial @('reverse', "tcp:$port", "tcp:$port") | Out-Null
 Write-Output "$serial : 127.0.0.1:$port -> this PC"
}

try { $health = (Invoke-RestMethod "http://127.0.0.1:$port/actuator/health" -TimeoutSec 3).status } catch { $health = 'NOT RUNNING' }
Write-Output "Server: $health ($($ready.Count) device(s) ready)"
if ($health -ne 'UP') { Write-Warning 'Start the server first: .\scripts\start-local.ps1 -Portable -Background' }
