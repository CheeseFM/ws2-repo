Introductie		
	"Gebruikte architectuur* wordt duidelijk toegelicht"	
		*Koos je voor FCI of  een Always On Availability Group? Waarom?
	Hoe werd de SQL cluster geïnstalleerd en geconfigureerd?	
Quorum/witness		
	Concept wordt toegelicht	
	Er wordt getoond hoe dit is geconfigureerd	
Windows Failover Cluster 		
	Failover Cluster Manager wordt geopend op client	
	Beide nodes (server2 en server3) staan op Up	
	DNS record van de cluster wordt getoond (vast IP-adres buiten DHCP-scope)	
	Cluster is gezond en de actieve node wordt getoond	
SQL Server		
	SSMS op de client verbindt met de clusternaam	
	Je kan inloggen via SSMS met een domeingebruiker	
	Logins en app-gebruiker werken op elke node 	
	Databank IIS applicatie is zichtbaar in cluster	
	Databank is zichtbaar op beide nodes (bij FCI op de actieve node)	
IIS 		
	Website bereikbaar via https://intranet.<domein>	
	Certificaat wordt getoond en is correct 	
	Certificaat is zichtbaar bij issued certificates op CA	
	Geen certificaat warnings/errors in browser client	
Failover		
	Beginsituatie	
		Actieve node wordt getoond
	Actieve node wordt uitgeschakeld	
		Actieve node wordt opnieuw getoond
		Client kan nog steeds inloggen via SSMS/ databank is intact
		Webapplicatie werkt nog steeds
	Node wordt opnieuw opgestart	
		Beide nodes (server2 en server3) staan terug op Up
		Actieve node wordt getoond, dit is nu de andere server
	Actieve node wordt uitgeschakeld	
		Actieve node wordt getoond. Dit is nu terug de node die eerst actief was
		Client kan nog steeds inloggen via SSMS/ databank is intact
		Webapplicatie werkt nog steeds
Varia		
	Toelichting problemen & oplossing	
	Video overschrijft de limiet van 6 minuten niet (enkel de eerste 6' worden bekeken)	
	Video is gestructureerd	
	Student geeft duidelijke uitleg bij alles	
	Presentatie demo is verzorgd	