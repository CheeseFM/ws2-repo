# README Portfolio - Deel 2: IIS met SQL failover
---
> **Naam**: Jelle De Vreeze - **Klasgroep**: `3B1` - **Domein**: `WS26-JDV.hogent`

## Opstarten
---
> Vereisten: een werkende omgeving van deel 1 *(zie [README](README.md))*, `Virtualbox Versie 7.2.X`, `Vagrant 2.4.9`, `PowerShell 7.6.6`

Deel 2 bouwt verder op deel 1: een SQL Server failover cluster op `server2` en `server3`, met de database van een webapplicatie op `server1`.

### Stappenplan
1. De SQL Server ISO *(`SQLServer2025-x64-ENU.iso`)* in `scripts/iso/` zetten. De hash moet `439402EDEBF34CDEE8D7C231E761077FBC23C70FCEFF92910854AC6E42F09087` zijn.
2. Open je terminal en ga in de scripts folder `cd scripts`
3. De licenties lezen en aanvaarden *(SQL Server, SSMS en de .NET Hosting Bundle)*

```
pwsh accept-eula.ps1
```

4. De uitrol starten

```
./deploy-deel2.ps1
```
- Mislukt een stap, dan kan je vanaf die stap hervatten: `./deploy-deel2.ps1 -From 6`

>[!warning] Mogelijke problemen
>- Het script weigert te starten zolang de licenties niet aanvaard zijn.
>- De SQL ISO is niet langer te downloaden via Academic Software, maar de Evaluation webinstaller *(`SQL2025-SSEI-Eval.exe` -> Download Media -> ISO)* geeft dezelfde ISO. De Evaluation is 180 dagen geldig.
>- Voor EP3 moet je SQL dus opnieuw installeren.

### Opbouw deploy script

| Stap | Script                                                       | Actie                                                                                                                                                                                                                                                     | VM                   |
| ---- | ------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------- |
| 0    | _(controle)_                                                 | Controleert of de licenties aanvaard zijn, of de ISO bestaat en of `server2` en `server3` 4 GB RAM hebben *(na het terugzetten van een snapshot is dat weer 2 GB: dan `vagrant reload`)*.                                                                  | _host_               |
| 1    | `vagrant provision server1 --provision-with ous,iscsi-target` | `03-ous.ps1` maakt ook het service-account `sqlsvc` aan. `07-iscsi-target.ps1` installeert de iSCSI Target, maakt twee virtuele schijven *(10 GB data, 1 GB witness)* en de target `sqlcluster`.                                                            | `server1`            |
| 2    | `vagrant provision server2/server3 --provision-with iscsi,failover` | `iscsi-initiator.ps1` verbindt de node persistent met de target *(op `server2` met `-Format`: de schijven eenmalig formatteren)*. `failover-feature.ps1` installeert Failover Clustering.                                                                 | `server2`, `server3` |
| 3    | `vagrant provision server2 --provision-with cluster-test,cluster` | `02-cluster.ps1` valideert de nodes en maakt de cluster `WS2CLU` aan *(vast IP `192.168.26.40`, NAT netwerk genegeerd)*. De schijven worden toegevoegd, de witness wordt ingesteld en het PTR-record wordt aangemaakt.                                      | `server2`            |
| 4    | `vagrant provision server2/server3 --provision-with sql-prepare` | `sql-fci.ps1 -Step Prepare` kopieert de ISO lokaal, zet NetBIOS uit en installeert enkel de SQL binaries. `server3` draait als achtergrondjob, dat duurt ongeveer 10 minuten per node.                                                                    | `server2`, `server3` |
| 5    | `vagrant provision server2 --provision-with guest-additions` | `03-guest-additions.ps1` kopieert de scripts naar `C:\ws2`, verwijdert de VirtualBox Guest Additions en herstart. Daarna wacht het script tot `server2` terug `Up` is in de cluster.                                                                         | `server2`            |
| 6    | `vagrant provision server2 --provision-with sql-complete`    | `sql-fci.ps1 -Step Complete` *(vanuit `C:\ws2`)* verplaatst de schijf naar `server2`, geeft ze letter `S:`, maakt de SQL instantie `sqlclu` *(`192.168.26.50`)* aan en het PTR-record.                                                                    | `server2`            |
| 7    | `vagrant provision <vm> --provision-with firewall`           | `firewall.ps1` stelt de firewall in, nu met SQL *(1433)*, iSCSI *(3260)*, HTTPS *(443)* en de clustergroep.                                                                                                                                                | alle servers         |
| 8    | `vagrant provision client --provision-with ssms`             | `02-ssms.ps1` installeert SSMS via winget, of via de directe download als winget faalt.                                                                                                                                                                    | `client`             |
| 9    | `vagrant provision server1 --provision-with webapp,iis-https` | `08-webapp.ps1` installeert de Hosting Bundle, maakt `hogent_db` en de login `webapp` aan op de cluster en zet de app in IIS. `06-iis-https.ps1` vraagt een certificaat aan bij de CA en zet de HTTPS binding.                                              | `server1`            |

### Wat doen de scipts
*provisioning scripts*
- **client** ->
	- `02-ssms.ps1`: SSMS installeren
	- `03-test-sql.ps1`: SQL testen via `sa` en een domeinlogin, toont de **actieve node** *(voor de demo)*
	- `04-test-web.ps1`: HTTPS + databank van de webapp testen *(voor de demo)*
- **common** ->
	- `iscsi-initiator.ps1`: Node verbinden met de iSCSI target, eventueel de schijven formatteren
	- `failover-feature.ps1`: Failover Clustering installeren
	- `sql-fci.ps1`: SQL Server als Failover Cluster Instance installeren in twee stappen *(`Prepare` en `Complete`)*
	- `eula.ps1`: Controle of de licenties aanvaard zijn, zie [Problemen tegengekomen](#Problemen%20tegengekomen)
- **server1** ->
	- `07-iscsi-target.ps1`: iSCSI Target + schijven *(opslag voor de cluster)*
	- `08-webapp.ps1`: Blazor webapp in IIS, database op de cluster
- **server2** ->
	- `02-cluster.ps1`: Cluster valideren en aanmaken
	- `03-guest-additions.ps1`: Guest Additions verwijderen *(zie [Problemen tegengekomen](#Problemen%20tegengekomen))*

*andere scripts*
- `deploy-deel2.ps1` -> elke stap van deel 2 automatisch uitvoeren
- `accept-eula.ps1` -> toont de licentievoorwaarden en legt de aanvaarding vast in `eula-accepted.json`
- `Vagrantfile` -> aangevuld met de provision steps van deel 2

#### Centrale configuratie
1. `config.psd1`: twee nieuwe secties
	- `Iscsi`: naam van de target, de map en de grootte van de schijven
	- `Cluster`: naam en IP van de cluster, de nodes, het genegeerde NAT netwerk en alles over SQL *(virtuele naam, IP, accounts, database, app-login)*
2. `ous.psd1`: het service-account `sqlsvc` is toegevoegd

### Overzicht gebruikers
*Service accounts*

| Account                  | Wachtwoord       | Waarvoor                                                 |
| ------------------------ | ---------------- | -------------------------------------------------------- |
| `WS26-JDV\sqlsvc`        | `Sql123!Service` | De SQL Server service en SQL Agent *(domeinaccount)*      |
| `sa` *(SQL)*             | `Sa123!Sql2025`  | SQL beheerder *(gemengde modus)*                         |
| `webapp` *(SQL)*         | `Webapp123!`     | Login van de webapp, `db_owner` op `hogent_db`           |

De domeingebruikers uit deel 1 blijven bestaan. De Domain Admins `jelle.devreeze` en `jeroen.janssens` zijn ook sysadmin op de SQL instantie *(wachtwoord `Admin123!`)*.

### Firewall
Aanvulling op de firewall van deel 1, via [config](scripts/config.psd1). [firewall](scripts/common/firewall.ps1) ondersteunt nu ook TCP regels met een poort.

| Server                | Toegelaten inkomend             | Poort(en)             | Waarom                                                          |
| --------------------- | ------------------------------- | --------------------- | --------------------------------------------------------------- |
| `server1`             | `WS2-iSCSI-Target-In` *(eigen)* | 3260 *(host-only)*    | De nodes verbinden met de gedeelde schijven                     |
| `server1`             | Secure World Wide Web Services (HTTPS) | 443            | De webapp via `https://intranet.WS26-JDV.hogent`                |
| `server2` + `server3` | Failover Clusters               | RPC, SMB, 3343, ...   | Heartbeats en beheer tussen de nodes                            |
| `server2` + `server3` | `WS2-SQL-In` *(eigen)*          | 1433                  | SQL Server voor de client, de webapp en SSMS                    |

## Status project
---
*Af*
- Uitrol via [deploy-deel2](scripts/deploy-deel2.ps1) vanaf de snapshot van deel 1 *(volledige test van nul vanaf de snapshot van deel 1: 38 minuten, zonder tussenkomst)*
- iSCSI opslag, failover cluster `WS2CLU` met schijf-witness, SQL Server als FCI `sqlclu`
- Webapp op `https://intranet.WS26-JDV.hogent` met een certificaat van de eigen CA, database `hogent_db` op de cluster
- Failover getest in de volledig herbouwde omgeving: de actieve node hard uitzetten, SQL en de webapp werken verder *(±50 seconden, in beide richtingen)*

*Niet af*
- Redundante opslag: de iSCSI schijven staan op `server1`, dat is een single point of failure
- Meerdere netwerkpaden tussen de nodes: de opdracht laat geen extra adapters toe *(de validatie geeft hier een waarschuwing voor)*

### Problemen tegengekomen

#### 1. Gedeelde opslag in VirtualBox
- Probleem: Een SQL FCI heeft opslag nodig die beide nodes kunnen gebruiken. Een gedeelde VDI faalt in de cluster validatie, VirtualBox ondersteunt geen SCSI-3 persistent reservations.
- Oplossing: `server1` speelt SAN met de iSCSI Target Server. De nodes verbinden via het host-only netwerk, er zijn geen extra adapters nodig.

#### 2. Het NAT netwerk in de cluster
**Duplicaat IP**
- Probleem: Elke VirtualBox NAT adapter krijgt `10.0.2.15`. De cluster validatie faalt hierop en `New-Cluster` maakte zelfs een IP-resource voor het NAT netwerk, dat niet online kon.
- Oplossing: `-IgnoreNetwork 10.0.2.0/24`, daarna de NAT IP-resources *(IPv4 en IPv6)* verwijderen. De cluster naam hangt dan enkel af van het host-only IP.

**Geen netwerk voor het cluster IP**
- Probleem: Een cluster geeft de rol *Cluster en Clients* enkel aan netwerken met een standaardgateway, het host-only netwerk heeft er geen.
- Oplossing: Tijdelijk een dummy gateway met een hoge metric *(het internet blijft via NAT)*, de cluster aanmaken en de route weer verwijderen. De rol blijft behouden.

#### 3. SQL setup: "The network address is invalid"
- Probleem: `CompleteFailoverCluster` controleert of de netwerknaam vrij is met `NetServerGetInfo` en verwacht fout 53. Met NetBIOS over TCP/IP aan op de NAT- en de cluster adapter geeft dat 1707 voor elke korte naam. Zelfs met NetBIOS uit bleef dezelfde fout.
- Oplossing: NetBIOS uitzetten op beide nodes **en** de VirtualBox Guest Additions verwijderen op `server2` *([03-guest-additions](scripts/server2/03-guest-additions.ps1))*.
- Opmerking: Dat de Guest Additions de oorzaak zijn is een vermoeden, geen bewijs. Een pakketcapture en eigen tests toonden niets afwijkends. Bij een herhaling vanaf de snapshot faalde de setup mét Guest Additions telkens, zonder slaagde ze. Ze verdwijnen daarom uit het script voor `server2`, waardoor de shared folder weg is *(zie 4)*.

#### 4. Shared folder verdwijnt op server2
- Probleem: Zonder Guest Additions bestaat `C:\vagrant` niet meer.
- Oplossing: [03-guest-additions](scripts/server2/03-guest-additions.ps1) kopieert eerst alle scripts naar `C:\ws2`, de provisioners `sql-complete` en `firewall-ws2` draaien vanuit `C:\ws2`.

#### 5. Kleinere problemen bij de SQL installatie
- `Cluster_VerifyForErrors` faalt door het duplicaat NAT IP -> enkel die regel overslaan met `/SKIPRULES`.
- `Start-Process` plakt de argumenten zonder aanhalingstekens aan elkaar -> waarden met spaties *(`Cluster Network 1`)* zelf tussen aanhalingstekens zetten.
- `Complete` weigert wachtwoordparameters -> de service accounts liggen vast sinds `Prepare`.
- Setup zoekt de data op `S:\`, Windows gaf de schijf soms `D:` -> het script zet de letter altijd op `S:`.
- `Complete` werkt enkel op de node die de schijf bezit -> het script verplaatst de groep zelf.
- *"The network path was not found"* tijdens `Complete`: setup leest het register van de andere node, dat lukte niet direct na de herstart van `server2` -> in [deploy-deel2](scripts/deploy-deel2.ps1) na de herstart wachten tot de node `Up` is plus 60 seconden.
- Het PTR-record van de cluster en van `sqlclu` maakt de cluster niet zelf aan -> de scripts voegen ze toe.
- Regel `Cluster_IsWMIServiceOperational` faalde: setup draaide net na de herstart van `server2`, voordat WMI klaar was *(ook al meldde de cluster de node al `Up`)*. Een vaste wachttijd bleek een gok -> [sql-fci](scripts/common/sql-fci.ps1) wacht nu zelf tot WMI op alle nodes antwoordt.

#### 6. iSCSI sessie komt na een herstart niet terug
- Probleem: De target kende de nodes enkel op IP *(`IPAddress:192.168.26.20`)*. Bij het opstarten kan een node een ander bronadres gebruiken en wordt de login geweigerd *(iScsiPrt event 10)*. Daardoor kon de andere node bij een failover de schijf niet overnemen.
- Oplossing: De nodes herkennen op hun IQN *(naast het IP)* in [07-iscsi-target](scripts/server1/07-iscsi-target.ps1).

#### 7. Firewall en SQL
- Probleem: Verbinden met `sqlclu` gaf een timeout, de firewall van deel 1 laat poort 1433 niet door.
- Oplossing: Regel `WS2-SQL-In` in [config](scripts/config.psd1), de firewall is dus een stap **vóór** de verbindingstest.

#### 8. HTTPS met de CA
**Variabele die zichzelf overschreef**
- Probleem: `Get-Certificate` vond het template niet: *"Cannot find object or property"*. PowerShell variabelen zijn niet hoofdlettergevoelig, `$template` *(het AD-pad)* overschreef `$Template` *(`WebServer`)* in [06-iis-https](scripts/server1/06-iis-https.ps1).
- Oplossing: De variabele hernoemen naar `$templatePath`.

**Tijdelijke 503**
- Probleem: Na het toevoegen van de binding herstart de app-pool, de eerste aanvraag geeft `503`.
- Oplossing: Het script probeert tot 8 keer met 5 seconden pauze.

#### 9. De webapp
- Probleem: Het migratie-endpoint *(`/ApplyDatabaseMigrations`)* gaf `400`.
- Oplossing: De app heeft het niet nodig, ze maakt haar schema zelf aan bij het eerste databasegebruik. De app draait gewoon in `Production`. Een SQL login met `db_owner` op alleen `hogent_db` is voldoende, `sa` is niet nodig.

#### 10. SSMS installeren
- Probleem: winget faalde met *"Failed when opening source(s)"* en *"Data required by the source is missing"*, ook na `source reset`. De CDN was wel bereikbaar.
- Oplossing: [02-ssms](scripts/client/02-ssms.ps1) valt terug op de officiële download *(`aka.ms/ssms/22/release/vs_SSMS.exe`)*, met controle van de handtekening.

#### 11. Licenties
- Probleem: SQL Server, SSMS en de Hosting Bundle vragen om licentievoorwaarden *(`/IACCEPTSQLSERVERLICENSETERMS`, `--accept-package-agreements`, `/quiet`)*. Een script mag die niet zomaar namens iemand aanvaarden.
- Oplossing: [accept-eula](scripts/accept-eula.ps1) toont de echte licentietekst en legt de aanvaarding vast. De installatiescripts en [deploy-deel2](scripts/deploy-deel2.ps1) weigeren te starten zonder aanvaarding.

#### 12. Paden op Linux
- Probleem: `vagrant upload ..\src\testapp-iis.zip` faalde met *"source path cannot be found"* en het logbestand van de achtergrondjob belandde naast `.vagrant` i.p.v. erin. Een pad met backslashes bestaat niet op Linux.
- Oplossing: `Join-Path` en `/` voor paden op de host in [deploy-deel2](scripts/deploy-deel2.ps1). *(Paden op de VM's blijven Windows paden.)*

#### 13. Kleinere PowerShell problemen
- `CompleteFailoverCluster` heeft een **default instance**: clients verbinden altijd met de virtuele naam `sqlclu`, nooit met een node.
- `Clustered` is een gereserveerd woord in T-SQL en mag niet als alias.
- `Move-ClusterGroup` doet niets zonder foutmelding als de schijf niet verbonden is *(`DiskNotConnected`)*.
- De cmdlets verwachten de computernaam *(`SEC-DNS`)*, niet de Vagrant naam *(`server2`)*.

## Conclusie
---
**Wat heb je geleerd uit dit deel van het project?**
- Hoe een failover cluster werkt: heartbeats, quorum, witness en gedeelde opslag, en waarom een FCI de logins automatisch meeneemt *(een Availability Group repliceert enkel databases)*.
- Problemen isoleren met pakketcaptures, eventlogs en de logs van de SQL setup, in plaats van te blijven gokken.
- Dat een omgeving opnieuw opbouwen vanaf een snapshot de beste test is: er bleken meerdere stappen nog handmatig of afhankelijk van de volgorde.

**Wat zou je in de toekomst anders doen?**
- Na elke grote stap een snapshot nemen, niet enkel aan het begin.
- Eerder nagaan of VirtualBox specifieke zaken *(Guest Additions, duplicaat NAT IP)* de cluster kunnen storen.
- De iSCSI toegang van in het begin op IQN instellen.

**Aan welke zaken heb je (te) veel tijd verloren?**
- De netwerknaamcontrole van de SQL setup: veel hypotheses getest, de exacte oorzaak is nooit bewezen.
- De iSCSI sessie die na een herstart niet terugkwam.
- Wachten: de SQL installatie duurt ±10 minuten per stap en SSMS ±8 minuten, een volledige uitrol ±38 minuten.
