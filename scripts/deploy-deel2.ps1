#!/usr/bin/env pwsh
# Deel 2 uitrollen (SQL failover cluster + webapp) bovenop de omgeving van deel 1. Uitvoeren op de HOST in de scripts map:
#   .\deploy-deel2.ps1            alle stappen
#   .\deploy-deel2.ps1 -From 6    hervatten vanaf stap 6 (bv. na een fout, zonder alles opnieuw te doen)
# Vereist: deploy.ps1 (deel 1) is klaar, de SQL ISO staat in iso\ en je hebt de licenties aanvaard (pwsh accept-eula.ps1)

param([int]$From = 0)
$ErrorActionPreference = 'Stop' # Stoppen bij fout (na param)
Set-Location $PSScriptRoot
$start = Get-Date
$cfg   = Import-PowerShellDataFile "$PSScriptRoot\config.psd1"
$log3  = Join-Path $PSScriptRoot '.vagrant/sql-prepare-server3.log'
$node2 = $cfg.Nodes.server2.Hostname    # computernaam in de cluster (niet "server2")

# Vagrant uitvoeren en stoppen als het mislukt
function Invoke-Vagrant {
    & vagrant @args
    if ($LASTEXITCODE -ne 0) { throw "vagrant $($args -join ' ') mislukt" }
}

# Titel per stap
function Write-Step($text) {
    Write-Host ''
    Write-Host "##### $text ($(Get-Date -Format HH:mm)) #####" -ForegroundColor Cyan
}

if ($From -le 0) {
# 0. Controle: licenties, ISO en RAM
Write-Step '0. Controle: licenties, ISO en RAM'
. "$PSScriptRoot\common\eula.ps1"
foreach ($id in 'sqlserver', 'ssms', 'dotnet-hosting') {
    if (-not (Test-EulaAccepted -Id $id)) { throw "Licentie '$id' is niet aanvaard: voer eerst 'pwsh accept-eula.ps1' uit" }
}
if (-not (Test-Path "$PSScriptRoot\iso\SQLServer2025-x64-ENU.iso")) { throw 'De SQL ISO ontbreekt in scripts\iso\ (zie README)' }
# Na het terugzetten van een snapshot staat het RAM van server2 en server3 terug op 2 GB: de Vagrantfile zet het op 4 GB
foreach ($vm in 'server2', 'server3') {
    $mem = [int](((& VBoxManage showvminfo $vm --machinereadable) | Select-String '^memory=(\d+)').Matches[0].Groups[1].Value)
    if ($mem -lt 4096) { Write-Host "  $vm heeft $mem MB, herstarten met 4096 MB"; Invoke-Vagrant reload $vm --no-provision }
}
}

if ($From -le 1) {
# 1. server1: service-account sqlsvc + iSCSI target
Write-Step '1. server1: sqlsvc + iSCSI target'
Invoke-Vagrant provision server1 --provision-with 'ous,iscsi-target'
}

if ($From -le 2) {
# 2. server2 + server3: iSCSI initiator + Failover Clustering
Write-Step '2. server2 + server3: iSCSI initiator + Failover Clustering'
Invoke-Vagrant provision server2 --provision-with 'iscsi,failover'
Invoke-Vagrant provision server3 --provision-with 'iscsi,failover'
}

if ($From -le 3) {
# 3. server2: cluster valideren en aanmaken
Write-Step '3. server2: cluster valideren en aanmaken'
Invoke-Vagrant provision server2 --provision-with 'cluster-test,cluster'
}

if ($From -le 4) {
# 4. SQL voorbereiden: server3 in de achtergrond (duurt ±10 minuten per node)
Write-Step "4. SQL voorbereiden op server2 + server3 (server3 in de achtergrond, log: $log3)"
$prepare3 = Start-Job {
    Set-Location $using:PSScriptRoot
    vagrant provision server3 --provision-with sql-prepare *> $using:log3
    $LASTEXITCODE
}
Invoke-Vagrant provision server2 --provision-with sql-prepare
$exit3 = Receive-Job (Wait-Job $prepare3) | Select-Object -Last 1
Remove-Job $prepare3
if ($exit3 -ne 0) { throw "SQL voorbereiden op server3 mislukt, zie $log3" }
}

if ($From -le 5) {
# 5. server2: Guest Additions verwijderen en herstarten, dan wachten tot de node terug in de cluster zit
Write-Step '5. server2: Guest Additions verwijderen (SQL setup faalt er anders op de netwerknaamcontrole)'
Invoke-Vagrant provision server2 --provision-with guest-additions
Write-Host '  wachten tot server2 terug Up is in de cluster'
Start-Sleep -Seconds 60
do {
    Start-Sleep -Seconds 15
    $job = Start-Job {
        Set-Location $using:PSScriptRoot
        vagrant winrm server3 -s powershell -c "Import-Module FailoverClusters; (Get-ClusterNode $using:node2).State" 2>$null
    }
    $status = if (Wait-Job $job -Timeout 60) { "$(Receive-Job $job)".Trim() } else { 'geen antwoord' }
    Remove-Job $job -Force
    Write-Host "  $(Get-Date -Format HH:mm:ss) node ${node2}: $status"
} until ($status -match '^Up')
# server2 zelf moet ook antwoorden (WinRM + WMI), anders start setup te vroeg
    do {
        Start-Sleep -Seconds 10
        $wmi = "$(& vagrant winrm server2 -s powershell -c '(Get-Service winmgmt).Status' 2>$null)".Trim()
    } until ($wmi -match 'Running')
    Start-Sleep -Seconds 30
}

if ($From -le 6) {
# 6. server2: SQL afwerken (draait vanuit C:\ws2, de shared folder is weg)
Write-Step '6. server2: SQL afwerken (CompleteFailoverCluster)'
Invoke-Vagrant provision server2 --provision-with sql-complete
}

if ($From -le 7) {
# 7. Firewall (laatste stap per server: poort 1433, 3260, 443, cluster)
Write-Step '7. Firewall op server1, server2 en server3'
Invoke-Vagrant provision server2 --provision-with firewall-ws2
Invoke-Vagrant provision server3 --provision-with firewall
Invoke-Vagrant provision server1 --provision-with firewall
}

if ($From -le 8) {
# 8. client: SSMS
Write-Step '8. client: SSMS'
# rsat opnieuw: Failover Cluster Manager (nieuw in config.psd1, niet aanwezig na deel 1)
Invoke-Vagrant provision client --provision-with 'rsat,ssms'
}

if ($From -le 9) {
# 9. server1: webapp + HTTPS
Write-Step '9. server1: webapp + HTTPS'
Invoke-Vagrant winrm server1 -s powershell -c 'New-Item -ItemType Directory -Force C:\ws2 | Out-Null'
# Join-Path i.p.v. een pad met backslashes: dat werkt ook op Linux
Invoke-Vagrant upload (Join-Path $PSScriptRoot '../src/testapp-iis.zip') 'C:\ws2\testapp-iis.zip' server1
Invoke-Vagrant provision server1 --provision-with 'webapp,iis-https'
Invoke-Vagrant provision server1 --provision-with firewall
}

# Klaar
Write-Host ''
Write-Host "[V] Deel 2 klaar in $([math]::Round(((Get-Date) - $start).TotalMinutes)) minuten" -ForegroundColor Green
Write-Host 'Testen op de client:'
Write-Host '  vagrant winrm client -s powershell -c "C:\vagrant\client\03-test-sql.ps1"'
Write-Host '  vagrant winrm client -s powershell -c "C:\vagrant\client\04-test-web.ps1"'
