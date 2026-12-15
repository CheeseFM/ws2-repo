# Spiekbriefje demo (max 6 minuten)

Lees gerust letterlijk voor. **KLIK** = wat je doet, **ZEG** = wat je voorleest. Haperen mag.

## Gegevens
| | |
|---|---|
| Aanmelden client | `WS26-JDV\jelle.devreeze` / `Admin123!` |
| Webapp | `demo@ws26.hogent` / `Demo123!` |
| `server2` | heet `sec-dns` |
| `server3` | heet `ca-dhcp` |

## Vóór je op opnemen drukt
- [ ] Dubbelklik **Demo openen** op het bureaublad van de client
- [ ] **Failover Cluster Manager:** *Connect to Cluster* -> `WS2CLU`
- [ ] **DNS:** *Connect to DNS Server* -> `ad-web-dns`
- [ ] **CA:** rechtsklik bovenaan -> *Retarget / Connect to another CA* -> `ca-dhcp`
- [ ] **SSMS:** server `sqlclu`, Windows Authentication, *Trust server certificate* aanvinken
- [ ] **Edge:** aangemeld in de webapp
- [ ] **VirtualBox Manager** open op je laptop
- [ ] Panopto: webcam en microfoon aan

---
## 1. Inleiding (0:00)
**KLIK:** toon het schema in `docs/WS-II-WSFC.md`

**ZEG:**
> "Ik ben Jelle De Vreeze en dit is deel 2: een webapplicatie met haar databank op een SQL failover cluster.
> Server1 draait de website en biedt via iSCSI de gedeelde opslag aan. Server2 en server3 vormen samen de cluster.
> Ik koos voor een Failover Cluster Instance en niet voor een Always On Availability Group. Bij een FCI verhuist de hele instantie mee, ook de logins. Een Availability Group repliceert enkel databases, dan moet je de logins apart synchroniseren.
> Het nadeel is dat de gedeelde opslag een single point of failure is."

## 2. Installatie (0:45)
**KLIK:** scroll door `scripts/deploy-deel2.ps1`

**ZEG:**
> "De installatie is geautomatiseerd met dit script, bovenop deel 1.
> Eerst maakt server1 een iSCSI target met een datadisk en een witnessdisk, en de twee nodes verbinden ermee.
> Daarna wordt de Windows failover cluster gevalideerd en aangemaakt.
> SQL Server installeer ik in twee stappen: Prepare op beide nodes, en Complete op server2, die de netwerknaam, het IP en de schijf aanmaakt.
> Tot slot volgen de firewall, SSMS op de client en de webapplicatie met een certificaat van mijn eigen CA."

## 3. Quorum en witness (1:30)
**KLIK:** Failover Cluster Manager -> **Storage** -> **Disks**, wijs de schijf *Witness* aan

**ZEG:**
> "De cluster heeft twee nodes. Bij twee nodes kan er geen meerderheid zijn als er een wegvalt. Daarom is er een witness: een kleine schijf van 1 GB die een derde stem geeft.
> Valt een node uit, dan blijven er twee stemmen van de drie over en draait de cluster door."

## 4. De cluster (2:00)
**KLIK:** **Nodes** -> daarna **Roles**

**ZEG:**
> "Beide nodes staan op Up en de cluster is gezond. Bij Roles zie je de SQL Server rol, met bij Owner Node de actieve node."

**KLIK:** DNS -> *Forward Lookup Zones* -> `WS26-JDV.hogent` -> record `WS2CLU`

**ZEG:**
> "Dit is het DNS record van de cluster. Hij heeft het vaste IP 192.168.26.40, buiten de DHCP scope die van .100 tot .200 loopt. De SQL netwerknaam sqlclu staat op .50."

## 5. SQL Server (2:30)
**KLIK:** SSMS -> *Databases* -> `hogent_db` -> *Tables* -> rechtsklik `dbo.AspNetUsers` -> *Select Top 1000 Rows*

**ZEG:**
> "Ik ben aangemeld met een domeingebruiker, via de clusternaam sqlclu en niet via een node. De databank van de webapplicatie is zichtbaar, met mijn testgebruiker. Ook inloggen met sa werkt, de instantie staat in gemengde modus."

**KLIK:** *Security* -> *Logins* -> wijs `webapp` aan

**ZEG:**
> "De webapplicatie gebruikt haar eigen login, webapp, en niet sa. Die staat op de gedeelde schijf en werkt dus op elke node."

**KLIK:** *New Query*, voer uit:
```sql
SELECT SERVERPROPERTY('ComputerNamePhysicalNetBIOS')
```
**ZEG:** > "Deze query toont op welke node SQL nu draait."

## 6. Website en certificaat (3:00)
**KLIK:** Edge -> slotje in de adresbalk -> certificaat tonen

**ZEG:**
> "De website is bereikbaar via https op intranet.WS26-JDV.hogent, zonder waarschuwing. Het certificaat komt van de CA van mijn domein."

**KLIK:** `certsrv` -> **Issued Certificates** -> wijs `intranet.ws26-jdv.hogent` aan

**ZEG:**
> "Hier zie je het bij de uitgegeven certificaten. Alle toestellen vertrouwen deze CA via de GPO uit deel 1."

## 7. Failover 1 (3:30)
**KLIK:** kijk eerst bij **Roles** wat de *Owner Node* is

**ZEG:** > "De actieve node is nu ... . Die schakel ik uit."

**KLIK:** VirtualBox Manager -> rechtsklik op die VM -> *Close* -> **Power Off**

**PANOPTO PAUZEREN**, wacht ongeveer 1 minuut, dan weer opnemen.

**KLIK en TOON:**
1. **Roles:** de Owner Node is nu de andere
2. **SSMS:** rechtsklik op de server -> *Disconnect*, dan *Connect* opnieuw, en voer de query uit
3. **Edge:** *Logout* en opnieuw *Login*

**ZEG:**
> "De cluster heeft de uitval gemerkt en SQL op de andere node gestart. Ik kan nog altijd inloggen, de databank is intact en de webapplicatie werkt. De onderbreking is ongeveer een minuut."

## 8. Failover 2 (4:30)
**KLIK:** VirtualBox -> de uitgeschakelde VM -> *Start* -> *Headless Start*

**PANOPTO PAUZEREN**, wacht tot bij **Nodes** beide **Up** staan (±1,5 minuut).

**ZEG:** > "Beide nodes staan terug op Up. SQL gaat niet vanzelf terug, dat is normaal. Nu schakel ik de andere node uit, die nu actief is."

**KLIK:** *Power Off* op de actieve node. **PANOPTO PAUZEREN**, en doe dezelfde drie controles als in stap 7.

**ZEG:** > "SQL draait nu terug op de eerste node, en alles werkt nog."

**KLIK:** start de uitgeschakelde VM weer.

## 9. Problemen en oplossingen (5:30)
**ZEG:**
> "Drie problemen kostten me het meeste tijd.
> Eén: elke VirtualBox NAT adapter krijgt hetzelfde IP, dus dat netwerk laat de cluster links liggen.
> Twee: de SQL setup weigerde de netwerknaam. Dat lukte pas nadat ik NetBIOS uitzette en de Guest Additions op server2 verwijderde. Dat die de oorzaak waren is een vermoeden, geen bewijs.
> Drie: na een herstart kwam de iSCSI verbinding niet terug, tot ik de nodes op hun iSCSI naam liet herkennen in plaats van op IP.
> Bedankt voor het kijken."

---
## Als de lector meer wil weten

### Quorum en witness
> "Een cluster draait alleen als meer dan de helft van de stemmen aanwezig is. Met twee nodes zou bij uitval van een node maar de helft overblijven. Daarom heb ik een witness-schijf als derde stem: valt een node uit, dan zijn er nog twee van de drie en draait alles door. Zo vermijd je ook een split brain, waarbij beide nodes tegelijk op dezelfde data schrijven."

| Situatie | Stemmen | Draait de cluster? |
|---|---|---|
| Alles aan | 3 van 3 | ja |
| Een node uit | 2 van 3 | ja |
| Twee van de drie weg | 1 van 3 | nee |

### Waar staat de witness?
> "De witness-schijf staat op server1, die hem via iSCSI aanbiedt, en wordt vastgehouden door een van de twee nodes. Server1 is wel een single point of failure. In productie zou je daarvoor redundante opslag gebruiken."

### Waarom FCI en niet AG?
> "Beide waren toegelaten. Ik koos voor een FCI omdat de hele instantie, inclusief de logins, automatisch meeverhuist. Met een Availability Group had ik geen gedeelde opslag nodig gehad, maar dan moest ik de logins apart synchroniseren."

- **Voor FCI:** logins (`sa`, domeinlogin, `webapp`) werken op elke node, en er is maar een kopie van de data.
- **Nadeel:** gedeelde opslag nodig (single point of failure), en maar een kopie van de data.

---
## Als er iets misloopt
- **Te lang?** Sla de GUI-details over in blok 2 en 6. De failovers zijn het belangrijkste.
- **SSMS geeft een fout na de failover:** wacht 30 seconden en verbind opnieuw.
- **Website laadt niet:** ververs na enkele seconden.
- **Verspreking:** gewoon verder gaan.

## Indienen (voor 15:00)
- [ ] Video in Panopto delen met `jeroen.courtens@hogent.be` en `pieterjan.maenhaut@hogent.be`
- [ ] Link indienen via Orion
