# Server 2 - Stap 3: VirtualBox Guest Additions verwijderen
# Zonder dit faalt de SQL setup (CompleteFailoverCluster) op de netwerknaamcontrole: "The network address is invalid".
# De oorzaak is niet bewezen, maar mét Guest Additions faalt het steeds, zonder lukt het (zie README deel 2).
# Gevolg: de shared folder (C:\vagrant) bestaat daarna niet meer. Daarom eerst alle scripts naar C:\ws2 kopieren,
# de volgende stappen op server2 draaien vanuit C:\ws2.

$ErrorActionPreference = 'Stop' # Stoppen bij fout

# Variabelen
$root = Split-Path $PSScriptRoot -Parent       # C:\vagrant (de scripts folder)
$uninstall = 'C:\Program Files\Oracle\VirtualBox Guest Additions\uninst.exe'

# Start
Write-Host '[X] Guest Additions verwijderen op server2'

# Scripts lokaal bewaren (zonder .vagrant, de ISO en de installers)
# https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/robocopy
if ($root -ne 'C:\ws2') {
    robocopy $root C:\ws2 /E /XD .vagrant iso tools /NFL /NDL /NJH /NJS | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy mislukt (exit code $LASTEXITCODE)" }
}

# Uninstall (stil) en wachten tot de Guest Additions uit de lijst van programma's zijn
if (Test-Path $uninstall) {
    Start-Process $uninstall -ArgumentList '/S'
    for ($i = 1; $i -le 24; $i++) {
        Start-Sleep -Seconds 5
        if (-not (Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' | Get-ItemProperty | Where-Object DisplayName -like '*Guest Additions*')) { break }
    }
}

# Herstarten zodat de VBoxSF service weg is. Via een apart proces, anders valt de verbinding van vagrant weg voor het script klaar is
Start-Process shutdown -ArgumentList '/r', '/t', '10', '/c', '"Guest Additions verwijderd"'

# Klaar
Write-Host '[V] Guest Additions verwijderd, server2 herstart over 10 seconden'
