[CmdletBinding()]
param(
    [switch] $PurgeSettings,
    [string] $InstallDir = (Join-Path $env:LOCALAPPDATA 'SysBar')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    throw 'uninstall.ps1 supports native Windows only.'
}

$exePath = Join-Path $InstallDir 'SysBar.exe'
$installedUninstallPath = Join-Path $InstallDir 'uninstall.ps1'
$settingsPath = Join-Path $InstallDir 'settings.json'
$shortcutPath = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\SysBar.lnk'
$runKeyPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$uninstallKeyPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\SysBar'

$running = Get-Process -Name 'SysBar' -ErrorAction SilentlyContinue
if ($running) {
    Write-Host 'Stopping running SysBar process...'
    $running | Stop-Process -Force
    $running | Wait-Process -Timeout 10 -ErrorAction SilentlyContinue
}

if (Test-Path -LiteralPath $runKeyPath) {
    Remove-ItemProperty -Path $runKeyPath -Name 'SysBar' -ErrorAction SilentlyContinue
}

# Remove scheduled task if elevated auto-start was configured.
$null = & schtasks.exe /Delete /TN 'SysBar' /F 2>$null

if (Test-Path -LiteralPath $shortcutPath -PathType Leaf) {
    Remove-Item -LiteralPath $shortcutPath -Force
}

if (Test-Path -LiteralPath $uninstallKeyPath) {
    Remove-Item -LiteralPath $uninstallKeyPath -Recurse -Force
}

foreach ($file in $exePath, $installedUninstallPath) {
    if (Test-Path -LiteralPath $file -PathType Leaf) {
        Remove-Item -LiteralPath $file -Force
    }
}

if ($PurgeSettings -and (Test-Path -LiteralPath $settingsPath -PathType Leaf)) {
    Remove-Item -LiteralPath $settingsPath -Force
}

if (Test-Path -LiteralPath $InstallDir -PathType Container) {
    $remaining = @(Get-ChildItem -LiteralPath $InstallDir -Force -ErrorAction SilentlyContinue)
    if ($remaining.Count -eq 0) {
        Remove-Item -LiteralPath $InstallDir -Force
    }
}

Write-Host 'SysBar has been uninstalled.'
