#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)][string]$Hostname
)

$current = $env:COMPUTERNAME

# $env:COMPUTERNAME is the NetBIOS name: upper-cased and truncated to 15 characters.
# Compare against the same form of the requested name, otherwise a longer or
# mixed-case hostname never matches and Rename-Computer throws NewNameIsOldName.
$netbios = if ($Hostname.Length -gt 15) { $Hostname.Substring(0, 15) } else { $Hostname }

if ($current -ieq $netbios) {
    Write-Host "Hostname already set to '$Hostname', skipping."
    return
}

Write-Host "Changing hostname from '$current' to '$Hostname'..."
Rename-Computer -NewName $Hostname -Force
Write-Host "Hostname changed. A reboot is required to take effect."
