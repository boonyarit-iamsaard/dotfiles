[CmdletBinding()]
param(
    [switch] $Startup,
    [switch] $Launch,
    [string] $InstallDir = (Join-Path $env:LOCALAPPDATA 'SysBar')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    throw 'install.ps1 supports native Windows only.'
}

if ($PSVersionTable.PSEdition -ne 'Core' -or $PSVersionTable.PSVersion -lt [Version]'7.0') {
    throw 'PowerShell 7.0 or newer is required. Run install.ps1 with pwsh.exe.'
}

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw 'The .NET SDK (dotnet) is required to build and install SysBar.'
}

$scriptDir = $PSScriptRoot
$projectPath = Join-Path $scriptDir 'SysBar.csproj'
$sourceUninstallPath = Join-Path $scriptDir 'uninstall.ps1'

if (-not (Test-Path -LiteralPath $projectPath -PathType Leaf)) {
    throw "SysBar project not found at '$projectPath'."
}

if (-not (Test-Path -LiteralPath $sourceUninstallPath -PathType Leaf)) {
    throw "Uninstall script not found at '$sourceUninstallPath'."
}

[xml] $projectXml = Get-Content -LiteralPath $projectPath
$versionNode = $projectXml.Project.PropertyGroup.Version | Where-Object { $_ } | Select-Object -First 1
$appVersion = if ($versionNode) { [string] $versionNode } else { '1.0.0' }

$exePath = Join-Path $InstallDir 'SysBar.exe'
$installedUninstallPath = Join-Path $InstallDir 'uninstall.ps1'
$startMenuDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$shortcutPath = Join-Path $startMenuDir 'SysBar.lnk'
$runKeyPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$uninstallKeyPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\SysBar'

# Stop any running SysBar instance before overwriting the binary.
$running = Get-Process -Name 'SysBar' -ErrorAction SilentlyContinue
if ($running) {
    Write-Host 'Stopping running SysBar process...'
    $running | Stop-Process -Force
    $running | Wait-Process -Timeout 10 -ErrorAction SilentlyContinue
}

New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null

Write-Host "Publishing SysBar $appVersion to '$InstallDir'..."
$prevTelemetry = $env:DOTNET_CLI_TELEMETRY_OPTOUT
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
try {
    & dotnet publish $projectPath `
        -c Release `
        -r win-x64 `
        --no-self-contained `
        -p:PublishSingleFile=true `
        -p:DebugType=None `
        -p:DebugSymbols=false `
        -p:EnableSourceControlManagerQueries=false `
        -o $InstallDir

    if ($LASTEXITCODE -ne 0) {
        throw "dotnet publish failed with exit code $LASTEXITCODE."
    }
}
finally {
    if ($null -eq $prevTelemetry) {
        Remove-Item Env:DOTNET_CLI_TELEMETRY_OPTOUT -ErrorAction SilentlyContinue
    }
    else {
        $env:DOTNET_CLI_TELEMETRY_OPTOUT = $prevTelemetry
    }
}

Copy-Item -LiteralPath $sourceUninstallPath -Destination $installedUninstallPath -Force

# Create Start Menu shortcut.
New-Item -ItemType Directory -Force -Path $startMenuDir | Out-Null
$shell = New-Object -ComObject WScript.Shell
try {
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $exePath
    $shortcut.WorkingDirectory = $InstallDir
    $shortcut.IconLocation = "$exePath,0"
    $shortcut.Description = 'SysBar Hardware Monitor'
    $shortcut.Save()
}
finally {
    [void] [System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
}

# Register per-user Installed Apps / Add or Remove Programs entry.
$pwshPath = (Get-Command pwsh -ErrorAction Stop).Source
$uninstallCommand = "`"$pwshPath`" -NoProfile -ExecutionPolicy Bypass -File `"$installedUninstallPath`""

New-Item -Path $uninstallKeyPath -Force | Out-Null
Set-ItemProperty -Path $uninstallKeyPath -Name 'DisplayName' -Value 'SysBar' -Type String
Set-ItemProperty -Path $uninstallKeyPath -Name 'DisplayVersion' -Value $appVersion -Type String
Set-ItemProperty -Path $uninstallKeyPath -Name 'Publisher' -Value 'SysBar' -Type String
Set-ItemProperty -Path $uninstallKeyPath -Name 'DisplayIcon' -Value "$exePath,0" -Type String
Set-ItemProperty -Path $uninstallKeyPath -Name 'InstallLocation' -Value $InstallDir -Type String
Set-ItemProperty -Path $uninstallKeyPath -Name 'UninstallString' -Value $uninstallCommand -Type String
Set-ItemProperty -Path $uninstallKeyPath -Name 'NoModify' -Value 1 -Type DWord
Set-ItemProperty -Path $uninstallKeyPath -Name 'NoRepair' -Value 1 -Type DWord

# Update Windows startup entry if requested or already configured.
$existingStartupItem = Get-ItemProperty -Path $runKeyPath -Name 'SysBar' -ErrorAction SilentlyContinue
$existingStartup = if ($existingStartupItem -and $existingStartupItem.PSObject.Properties['SysBar']) {
    $existingStartupItem.SysBar
}
if ($Startup -or $existingStartup) {
    Set-ItemProperty -Path $runKeyPath -Name 'SysBar' -Value "`"$exePath`"" -Type String
    Write-Host 'Configured SysBar to run on Windows startup.'
}

Write-Host "Installed SysBar $appVersion to '$exePath'."
Write-Host "Start Menu shortcut: '$shortcutPath'"

if ($Launch) {
    Start-Process -FilePath $exePath -WorkingDirectory $InstallDir
    Write-Host 'Launched SysBar.'
}
