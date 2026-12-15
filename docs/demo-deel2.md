Voorbereiding (client, vooraf openen)
- Failover Cluster Manager: `Win+R` -> `cluadmin.msc` -> verbinden met `WS2CLU`
- SSMS: server `sqlclu`, *Trust server certificate* aanvinken
- Edge: `https://intranet.ws26-jdv.hogent`, aangemeld met de testgebruiker
- CA console: `Win+R` -> `certsrv.msc` -> *Issued Certificates*
- VirtualBox Manager zichtbaar

---
Cluster
1. Nodes + actieve node
vagrant powershell server3 -c "Import-Module FailoverClusters; Get-ClusterNode; Get-ClusterGroup"

2. Quorum / witness
vagrant powershell server3 -c "Get-ClusterQuorum | Format-List Cluster, QuorumResource, QuorumType"

3. DNS record van de cluster (vast IP buiten de DHCP scope)
vagrant powershell server1 -c "Get-DnsServerResourceRecord -ZoneName WS26-JDV.hogent -Name WS2CLU"
vagrant powershell server1 -c "Get-DnsServerResourceRecord -ZoneName WS26-JDV.hogent -Name sqlclu"

---
SQL
1. Inloggen via sa + domeinlogin, toont de actieve node
vagrant powershell client -c "C:\vagrant\client\03-test-sql.ps1"

2. In SSMS: Databases -> hogent_db -> Tables -> dbo.AspNetUsers -> Select Top 1000 Rows
3. In SSMS: Security -> Logins -> webapp

---
IIS
1. Webapp + databank
vagrant powershell client -c "C:\vagrant\client\04-test-web.ps1"

2. Certificaat in de browser (slotje) en bij de CA: certsrv.msc -> Issued Certificates -> intranet.ws26-jdv.hogent
3. Root CA vertrouwd door de client
vagrant powershell client -c 'Get-ChildItem Cert:\LocalMachine\Root | Where-Object Subject -like "*WS26-JDV-Root-CA*"'

---
Failover (Panopto pauzeren tijdens het wachten, ±1 minuut per node)

1. Beginsituatie: actieve node tonen
vagrant powershell client -c "C:\vagrant\client\03-test-sql.ps1"

2. Actieve node hard uitzetten (VirtualBox -> Machine -> Close -> Power Off)
vagrant powershell client -c "C:\vagrant\client\03-test-sql.ps1"
vagrant powershell client -c "C:\vagrant\client\04-test-web.ps1"
In SSMS: bestaande verbinding sterft -> nieuwe verbinding met sqlclu (komt op de andere node uit)
In de browser: afmelden en opnieuw aanmelden (bewijst dat de databank werkt)

3. Node opnieuw opstarten (±80 seconden), beide nodes Up
vagrant powershell server3 -c "Import-Module FailoverClusters; Get-ClusterNode"

4. De nieuwe actieve node uitzetten, stap 2 herhalen

---
Tips
- De cluster zet SQL niet vanzelf terug naar de vorige node (geen failback)
- De eerste paginalading na een failover kan traag zijn, ververs na enkele seconden
- Webcam + microfoon aan, video delen met jeroen.courtens@hogent.be en pieterjan.maenhaut@hogent.be
- Indienen op Orion voor zondag 13/12 om 15:00
