Demo automatisatie (5-6 minuten)		
	Uitleg scripts:	
		Overlopen VagrantFile
		Toelichting PS scripts server1, server2 en server3
		Toelichting PS scripts client
	Uitrol van je omgeving via vagrant + PowerShell aan de hand van de deploymentguide	
		Opbrengen omgeving via vagrant up
		Deployment servers
		Deployment client
Demo functionaliteit (Toon zoveel mogelijk zaken via de GUI (RSAT) op de client - 4-5 minuten)		
	DC:	
		Management tools (RSAT) geopend vanaf client
		AD-structuur overlopen (OU's, gebruikers, ...)
		Inloggen met verschillende gebruikers
	DNS:	
		Management tools geopend vanaf client
		Zones zichtbaar op beide DNS-servers
		Beide zones (forward & reverse lookup) worden getoond (op beide servers)
		Records in zones zijn OK
		Automatische synchronisatie wordt getoond
		nslookup via primaire en secundaire server OK
	DHCP:	
		Management tools geopend vanaf client
		DHCP-scope (range, exclusion) is OK
		DHCP-leases worden getoond
		DHCP-opties zijn correct ingesteld, en worden kort toegelicht
		IP-configuratie client wordt getoond
		Client krijgt nieuw IP via DHCP
	IIS:	
		Client kan surfen naar http://intranet.ws26-xxx.hogent
	CA:	
		Management tools geopend vanaf client
		Root certificaat wordt getoond
		Client vertrouwt root CA (mmc -> certificates)
		GPO wordt getoond die dit verdeelt
		Web enrollment werkt, bereikbaar vanaf client
	Firewall:	
		Configuratie firewall getoond via PowerShell
		Firewall actief & default policy OK voor alle servers
		Inbound rules voor servers OK
Varia		
	Video overschrijft de limiet van 10 minuten niet (enkel eerste 10' worden bekeken)	
	Video is gestructureerd	
	Student geeft duidelijke uitleg bij alles	
	Presentatie demo is verzorgd	