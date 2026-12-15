# Server 1 - Stap 7: iSCSI target (gedeelde opslag voor de SQL cluster)

$ErrorActionPreference = 'Stop' # Stoppen bij fout

# Afhalen nodige functies
. "$PSScriptRoot\..\common\config.ps1"

# Variabelen
$cfg   = Get-LabConfig
$iscsi = $cfg.Iscsi

# Nodes herkennen op hun iSCSI naam (IQN) EN op IP. Enkel op IP werkt niet: bij het opstarten kan een node een
# ander bronadres gebruiken (bv. het cluster IP), dan weigert de target de login en komt de sessie na een herstart niet terug
$initiators = foreach ($node in $cfg.Cluster.Nodes) {
    "IQN:iqn.1991-05.com.microsoft:$($cfg.Nodes[$node].Hostname).$($cfg.Domain.Name)".ToLower()
    "IPAddress:$($cfg.Nodes[$node].IP)"
}

# Start
Write-Host "[X] iSCSI target $($iscsi.TargetName) wordt geconfigureerd"

# Rol installeren indien nodig
if (-not (Get-WindowsFeature FS-iSCSITarget-Server).Installed) {
    Write-Host 'Installing FS-iSCSITarget-Server'
    Install-WindowsFeature FS-iSCSITarget-Server | Out-Null
}
New-Item -ItemType Directory -Force $iscsi.Store | Out-Null

# Target: wie mag verbinden
# https://learn.microsoft.com/en-us/powershell/module/iscsitarget/new-iscsiservertarget
if (-not (Get-IscsiServerTarget -TargetName $iscsi.TargetName -ErrorAction SilentlyContinue)) {
    Write-Host "Creating target $($iscsi.TargetName)"
    New-IscsiServerTarget -TargetName $iscsi.TargetName -InitiatorIds $initiators | Out-Null
}
Set-IscsiServerTarget -TargetName $iscsi.TargetName -InitiatorIds $initiators

# Virtuele schijven (VHDX) aanmaken en koppelen aan de target
foreach ($disk in $iscsi.Disks) {
    $path = "$($iscsi.Store)\$($disk.Name).vhdx"
    if (-not (Get-IscsiVirtualDisk -Path $path -ErrorAction SilentlyContinue)) {
        Write-Host "Creating virtual disk $path ($($disk.SizeGB) GB)"
        New-IscsiVirtualDisk -Path $path -SizeBytes ($disk.SizeGB * 1GB) | Out-Null
        Add-IscsiVirtualDiskTargetMapping -TargetName $iscsi.TargetName -Path $path
    }
}

# Firewall: iSCSI target luistert op TCP 3260 (zelfde regel als in config.psd1, zodat firewall.ps1 hem niet uitzet)
if (-not (Get-NetFirewallRule -Name 'WS2-iSCSI-Target-In' -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name 'WS2-iSCSI-Target-In' -DisplayName 'WS2-iSCSI-Target-In' -Direction Inbound -Action Allow `
        -Protocol TCP -LocalPort 3260 -RemoteAddress "$($cfg.Network.NetworkId)/$($cfg.Network.PrefixLength)" -Profile Any | Out-Null
}

# Klaar
Get-IscsiServerTarget | Format-List TargetName, InitiatorIds, LunMappings
Write-Host '[V] iSCSI target klaar'
