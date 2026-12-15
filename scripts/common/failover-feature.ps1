# Installeert de Failover Clustering rol (op server2 en server3)

$ErrorActionPreference = 'Stop' # Stoppen bij fout

# Start
Write-Host '[X] Failover Clustering installeren'

# https://learn.microsoft.com/en-us/powershell/module/servermanager/install-windowsfeature
if (-not (Get-WindowsFeature Failover-Clustering).Installed) {
    Install-WindowsFeature Failover-Clustering -IncludeManagementTools | Out-Null
}

# Klaar
Write-Host '[V] Failover Clustering klaar'
