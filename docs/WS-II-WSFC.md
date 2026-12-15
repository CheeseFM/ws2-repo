📅 Aangemaakt: 10-12-2026

> https://learn.microsoft.com/en-us/windows-server/failover-clustering/failover-clustering-overview
> https://learn.microsoft.com/en-us/sql/sql-server/failover-clusters/install/create-a-new-sql-server-failover-cluster-setup

>[!quote] 
>Voor het tweede deel is het de bedoeling om een werkende SQL failover cluster omgeving op te zetten, op basis van het resultaat van het eerste deel. Bovendien zal je op de IIS webserver die je aanmaakte in deel 1 een website configureren die gebruikmaakt van HTTPS *(via een certificaat dat je verkregen hebt van de CA)*, en die een databank gebruikt op de SQL cluster.

>[!warning] Deadline: zondag 13/12/2026 om 15:00
>Demo video van maximaal **6 minuten** *(harde limiet)*, gedeeld via Panopto met beide lectoren. De link wordt ingediend via de opdrachten-module op Orion.

# Doel opdracht
---
Een webapplicatie waarvan de databank blijft werken als één SQL node uitvalt. Geen scripts verplicht, maar we automatiseren het toch *(zie [[README-deel2]])*.

```
          client (browser + SSMS)
             │
      https://intranet.WS26-JDV.hogent          sqlclu (virtuele SQL naam)
             │                                        │
          server1 (IIS) ──────────────────────────────┤
             │                                        │
      iSCSI target (opslag) ◄────────┐        ┌── server2 ◄─ één van de twee
                                     └────────┤              is actief
                                              └── server3 ◄─ de andere wacht
```

## VM verdeling

| VM                       | IP                | Nieuwe rol(len) in deel 2                                    |
| ------------------------ | ----------------- | ------------------------------------------------------------ |
| `ad-web-dns` *(server1)* | `192.168.26.10`   | [[#iSCSI opslag\|iSCSI Target]], [[#IIS website\|IIS + webapp over HTTPS]] |
| `sec-dns` *(server2)*    | `192.168.26.20`   | [[#SQL Server Failover Cluster\|Cluster node + SQL FCI]]     |
| `ca-dhcp` *(server3)*    | `192.168.26.30`   | [[#SQL Server Failover Cluster\|Cluster node + SQL FCI]]     |
| `client`                 | DHCP              | SSMS, browser, Failover Cluster Manager                      |
| *cluster* `WS2CLU`       | `192.168.26.40`   | Virtueel, vast IP buiten de DHCP scope                       |
| *SQL* `sqlclu`           | `192.168.26.50`   | Virtueel, de naam waarmee clients verbinden                  |

## iSCSI opslag
Bij een SQL FCI staat de data op **één gedeelde schijf**. De cluster schuift die schijf mee naar de actieve node, SQL draait nooit op beide nodes tegelijk.
- VirtualBox ondersteunt geen SCSI-3 persistent reservations, dus een gedeelde VDI faalt in de cluster validatie.
- `server1` biedt twee virtuele schijven aan via de iSCSI Target Server: **10 GB** voor de data en **1 GB** voor de witness.
- De nodes verbinden via het host-only netwerk, er zijn geen extra adapters nodig.

## SQL Server Failover Cluster
De cluster maakt gebruik van 2 nodes: `server2` en `server3`. Je moet op beide VMs SQL Server installeren.
- Inloggen op de cluster via een domeingebruiker **en** via SQL authenticatie *(`sa`)* -> gemengde modus
- Op de client installeer je **SSMS** en test je de verbinding

### Quorum en witness
Twee nodes + één witness = **drie stemmen**. Valt één node uit, dan blijven er twee van de drie over *(meerderheid)* en draait de cluster door. Zonder witness zou bij uitval van één node de meerderheid *(1 van 2)* ontbreken en gaat de hele cluster offline.

### Keuze: FCI of Always On Availability Group?
De demo checklist vraagt: *"Koos je voor FCI of een AG? Waarom?"*

|             | **FCI**                                           | **Always On AG**                                  |
| ----------- | ------------------------------------------------- | ------------------------------------------------- |
| Beschermt   | de hele **instantie** *(databases, logins, jobs)* | losse **databases**                               |
| Data        | **één kopie** op gedeelde opslag                  | **eigen kopie per node**, gerepliceerd            |
| Opslag      | shared storage nodig                              | niet nodig                                        |
| Clientnaam  | virtuele netwerknaam                              | listener                                          |
| Logins/jobs | zitten in de instantie, gaan automatisch mee      | per replica apart synchroniseren                  |
| Edition     | ook Standard                                      | volledig enkel Enterprise *(Standard = Basic AG)* |

**Gekozen: FCI**
1. De opdracht vraagt een *SQL failover cluster* met WSFC.
2. Logins *(`sa`, domeinlogin, app-login)* staan in de gedeelde systeemdatabases en werken dus automatisch op elke node.
3. Eén kopie van de data, geen synchronisatie of seeding om te bewaken.

*Nadelen*: de gedeelde iSCSI opslag op `server1` is een single point of failure *(in productie een redundant SAN)*, een FCI beschermt niet tegen corrupte data en de failover duurt langer dan bij een AG.

>[!quote] Zin voor de demo
>"Ik koos voor een FCI, omdat de hele instantie inclusief logins automatisch meeverhuist. Een AG repliceert enkel databases en dan moet ik logins apart synchroniseren. Het nadeel is dat de gedeelde opslag een single point of failure is."

### SQL Server ISO
De ISO van Academic Software is niet meer rechtstreeks beschikbaar. De **SQL Server 2025 Evaluation webinstaller** *(`SQL2025-SSEI-Eval.exe`, Download Media -> ISO)* geeft een ISO met dezelfde naam en **dezelfde SHA256 hash** als in de opdracht: `439402EDEBF34CDEE8D7C231E761077FBC23C70FCEFF92910854AC6E42F09087`.

![[img/sql-ssei-1-installatietype.png]]
![[img/sql-ssei-2-iso-locatie.png]]
![[img/sql-ssei-3-download.png]]

>[!warning] Evaluation = 180 dagen
>Setup meldt *Enterprise Evaluation Edition*. Voor EP1 geen probleem, voor EP3 *(23/08/2027)* is de proefperiode verlopen.

## IIS website
Op `server1` een website over **HTTPS** met een certificaat van de CA, die een databank op de cluster gebruikt.
- Blazor webapplicatie `testapp-iis.zip` *(.NET 6)*, dus het **ASP.NET Core Hosting Bundle 6** is nodig
- `appsettings.json` wijst naar `sqlclu` i.p.v. `Server=.`
- De webapp bereiken via `https://intranet.$jouw-domein` vanaf de client, **zonder** certificaatwaarschuwing

## Demo checklist
Bron: `src/checklist/Deel 2.md`. Volgorde mag vrij, maar logisch gestructureerd. Max **6 minuten**.

- [ ] **Introductie**: architectuur uitleggen, [[#Keuze: FCI of Always On Availability Group?|FCI vs AG]], hoe de cluster geïnstalleerd werd
- [ ] **Quorum/witness**: concept + configuratie tonen
- [ ] **Windows Failover Cluster**: Failover Cluster Manager vanaf de client, beide nodes `Up`, DNS record van de cluster *(vast IP buiten de DHCP scope)*, cluster gezond + actieve node
- [ ] **SQL Server**: SSMS naar de clusternaam, domeinlogin, logins/app-gebruiker op elke node, databank van de IIS app zichtbaar *(bij FCI op de actieve node)*
- [ ] **IIS**: `https://intranet.<domein>`, certificaat correct, zichtbaar bij *Issued Certificates* op de CA, geen browserwaarschuwing
- [ ] **Failover**: actieve node uit -> alles werkt nog -> node opnieuw opstarten, beide `Up` -> opnieuw de actieve node uit
- [ ] **Varia**: problemen en oplossingen toelichten, binnen 6 minuten, gestructureerd

>[!tip] Commando's voor de demo
>Zie [[demo-deel2]].
