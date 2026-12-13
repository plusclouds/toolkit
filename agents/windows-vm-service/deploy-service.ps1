#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Installs and starts the PlusClouds agent on a Windows VM.
.DESCRIPTION
    Windows counterpart of agents/vm-service/deploy-service.yml.
    Expects plusclouds.exe and agent.yaml next to this script (the config ISO root).
    Copies them to C:\ProgramData\PlusClouds, registers a SYSTEM scheduled task
    (PlusCloudsAgent) that runs at startup and restarts on failure, then starts it.
    Idempotent: safe to run on every boot. Throws on failure.
#>
param(
    [string]$SourceDir = (Split-Path -Parent $MyInvocation.MyCommand.Path),
    [string]$InstallDir = (Join-Path $env:ProgramData 'PlusClouds')
)

$ErrorActionPreference = 'Stop'
$TaskName = 'PlusCloudsAgent'
$LogDir = Join-Path $InstallDir 'logs'
$Exe = Join-Path $InstallDir 'plusclouds.exe'
$Config = Join-Path $InstallDir 'agent.yaml'

# Create the install dir and lock it down BEFORE any file (agent.yaml holds the API key,
# plusclouds.exe runs as SYSTEM) is written. C:\ProgramData lets any local user create
# subdirectories, so a pre-existing dir may be attacker-owned or a junction.
function Test-Reparse([string]$Path) {
    return [bool]((Get-Item -LiteralPath $Path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)
}
function Test-TrustedOwner([string]$Path) {
    $owner = (Get-Acl -LiteralPath $Path).Owner
    return ($owner -in @('NT AUTHORITY\SYSTEM', 'BUILTIN\Administrators'))
}
if (Test-Path -LiteralPath $InstallDir) {
    $item = Get-Item -LiteralPath $InstallDir -Force
    $bad = (Test-Reparse $InstallDir) -or -not (Test-TrustedOwner $InstallDir)
    if ($bad) {
        # Untrusted pre-existing dir: remove it (junction: remove the link only) and start clean.
        if (Test-Reparse $InstallDir) { $item.Delete() }
        else { Remove-Item -LiteralPath $InstallDir -Recurse -Force }
    }
}
if (-not (Test-Path -LiteralPath $InstallDir)) {
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
}
if (Test-Reparse $InstallDir) { throw "$InstallDir is a reparse point; refusing to continue" }

& icacls.exe $InstallDir /setowner 'SYSTEM' /T /C | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls /setowner failed on $InstallDir (exit $LASTEXITCODE)" }
& icacls.exe $InstallDir /inheritance:r /grant:r 'SYSTEM:(OI)(CI)F' 'Administrators:(OI)(CI)F' /T /C | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls failed on $InstallDir (exit $LASTEXITCODE)" }

# Nothing inside may be a link (a planted junction/symlink could redirect writes).
$links = Get-ChildItem -LiteralPath $InstallDir -Recurse -Force |
    Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }
if ($links) { throw "Reparse point(s) found inside ${InstallDir}: $($links.FullName -join ', ')" }

if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }

# Copy (ISO is read-only, so a move is impossible). Returns $true if the file changed.
function Install-File([string]$Name, [string]$Dest) {
    $src = Join-Path $SourceDir $Name
    if (-not (Test-Path $src)) {
        if (Test-Path $Dest) { return $false }  # already installed on an earlier boot
        throw "$Name not found in $SourceDir and not installed at $Dest"
    }
    if ((Test-Path $Dest) -and
        ((Get-FileHash $src -Algorithm SHA256).Hash -eq (Get-FileHash $Dest -Algorithm SHA256).Hash)) {
        return $false
    }
    Copy-Item $src $Dest -Force
    return $true
}

# Stop a running agent before replacing its binary.
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
$exeChanged = $false
$cfgChanged = $false
$srcExe = Join-Path $SourceDir 'plusclouds.exe'
if ($task -and (Test-Path $srcExe) -and (Test-Path $Exe) -and
    ((Get-FileHash $srcExe -Algorithm SHA256).Hash -ne (Get-FileHash $Exe -Algorithm SHA256).Hash)) {
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    Get-Process -Name 'plusclouds' -ErrorAction SilentlyContinue | Stop-Process -Force
}
$exeChanged = Install-File 'plusclouds.exe' $Exe
$cfgChanged = Install-File 'agent.yaml' $Config

if (-not (Test-Path $Exe)) { throw "Agent binary missing at $Exe" }

$action = New-ScheduledTaskAction -Execute $Exe -WorkingDirectory $InstallDir
$trigger = New-ScheduledTaskTrigger -AtStartup
$settings = New-ScheduledTaskSettingsSet `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
    -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
    -Settings $settings -Principal $principal -Force | Out-Null

$running = Get-Process -Name 'plusclouds' -ErrorAction SilentlyContinue
if ($running -and $cfgChanged) { $running | Stop-Process -Force; $running = $null }
if (-not $running) { Start-ScheduledTask -TaskName $TaskName }

Start-Sleep -Seconds 3
if (-not (Get-Process -Name 'plusclouds' -ErrorAction SilentlyContinue)) {
    throw "plusclouds agent is not running after start (task '$TaskName'); check $LogDir"
}
Write-Host "PlusClouds agent installed at $InstallDir and running (task '$TaskName')."
