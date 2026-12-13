#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Reads pc-meta-data.json and applies configuration to the Windows VM.
.DESCRIPTION
    Mirrors the Linux apply-configuration.yml behaviour.
    Run at first boot via Task Scheduler (see register-startup-task.ps1).
#>

$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$MetaDataFile = Join-Path $ScriptDir 'pc-meta-data.json'

if (-not (Test-Path $MetaDataFile)) {
    Write-Error "pc-meta-data.json not found at $MetaDataFile"
    exit 1
}

$metadata = Get-Content $MetaDataFile -Raw | ConvertFrom-Json

Write-Host "==> Loaded metadata for: $($metadata.hostname)"

# 1. Hostname
if ($metadata.hostname) {
    & "$ScriptDir\change-hostname.ps1" -Hostname $metadata.hostname
}

# 2. Password
if ($metadata.username -and $metadata.password) {
    & "$ScriptDir\change-password.ps1" -Username $metadata.username -Password $metadata.password
}

# 3. Environment variables
if ($metadata.env_vars -and $metadata.env_vars.PSObject.Properties.Count -gt 0) {
    & "$ScriptDir\apply-env-vars.ps1" -EnvVars $metadata.env_vars
}

# 4. SSH public keys
if ($metadata.ssh_keys -and $metadata.ssh_keys.Count -gt 0) {
    & "$ScriptDir\apply-ssh-keys.ps1" -Username $metadata.username -SshKeys $metadata.ssh_keys
}

# 5. PlusClouds agent (plusclouds.exe + agent.yaml at the ISO root)
# A failure here is logged but does not discard the configuration applied above.
$agentFailed = $false
try {
    & "$ScriptDir\deploy-service.ps1"
} catch {
    $agentFailed = $true
    $msg = "PlusClouds agent deployment failed: $($_.Exception.Message)"
    Write-Warning $msg
    try {
        if ([System.Diagnostics.EventLog]::SourceExists('PlusCloudsConfigure')) {
            Write-EventLog -LogName Application -Source 'PlusCloudsConfigure' -EntryType Error -EventId 2 -Message $msg
        }
    } catch { }
}

if ($agentFailed) { exit 1 }
Write-Host "==> Configuration applied successfully."
