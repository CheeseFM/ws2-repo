# Bestand voor alle configuratie, ips, ... die gebruikt worden zodat ze hier kunnen aangepast woren
# PSD1-bestand -> Data file voor powershell met @{} structuur, waar we een soort hashtabel kunnen oproepen
@{
    Domain = @{
        # https://learn.microsoft.com/nl-nl/windows-server/identity/ad-ds/deploy/install-active-directory-domain-services--level-100-
        Name = 'WS26-JDV.hogent'
        NetBiosName = 'WS26-JDV'
        ForestMode = 'Win2025'
        DomainMode = 'Win2025'
        SafeModePassword = 'Vagrant123!'
        AdministratorPassword = 'Vagrant123!'
    }

    Network = @{
        # Host-only network
        NetworkId = '192.168.26.0'
        PrefixLength = 24

        # VirtualBox NAT always geeft ons 10.0.2.x;
        NatSubnet = '10.0.2.*'
    }

    # Per server het juiste IP en host naam
    Nodes = @{
        server1 = @{
            Hostname = 'ad-web-dns'
            IP = '192.168.26.10'
        }
        server2 = @{
            Hostname = 'sec-dns'
            IP = '192.168.26.20'
        }
        server3 = @{
            Hostname = 'ca-dhcp'
            IP = '192.168.26.30'
        }
        client = @{
            Hostname = 'client'
            IP = $null    # dynamic, via DHCP op server3
        }
    }

    Dns = @{
        PrimaryNode = 'server1'
        SecondaryNode = 'server2'
        ReverseZone = '26.168.192.in-addr.arpa'
        Forwarders = @()
        Records = @(
            @{ Name = 'intranet'; Type = 'CNAME'; Target = 'ad-web-dns' }
        )
    }

    Dhcp = @{
        ScopeName = 'Host-only clients'
        StartRange = '192.168.26.100'
        EndRange = '192.168.26.200'
        SubnetMask = '255.255.255.0'
        ExclusionStart = '192.168.26.151'
        ExclusionEnd = '192.168.26.200'
        LeaseDuration = '8.00:00:00'
    }

    # Server3 CA
    Ca = @{
        CommonName = 'WS26-JDV-Root-CA'
        Type = 'EnterpriseRootCa'
        ValidityYears = 5
        GpoName = 'Trust WS26-JDV Root CA'
    }

    # Webserver (IIS) op server1
    Iis = @{
        HostName = 'intranet'   # -> intranet.WS26-JDV.hogent (CNAME hierboven)
        SiteName = 'Intranet'   # naam van de site in IIS, ook gebruikt voor C:\inetpub\intranet
        Port = 80
        HttpsPort = 443               # server1\06-iis-https.ps1 (deel 2)
        CertTemplate = 'WebServer'    # template op de CA voor het certificaat
    }

    # Deel 2: iSCSI opslag voor de SQL cluster (server1 = target, server2 + server3 = initiators)
    # Waarom iSCSI: VirtualBox ondersteunt geen SCSI-3 persistent reservations, een gedeelde VDI faalt in de cluster validatie
    Iscsi = @{
        TargetName = 'sqlcluster'
        Store      = 'C:\iSCSIVirtualDisks'
        Disks      = @(
            @{ Name = 'sqldata'; SizeGB = 10 }    # SQL databestanden (S:)
            @{ Name = 'witness'; SizeGB = 1 }     # quorum witness
        )
    }

    # Deel 2: failover cluster + SQL Server
    Cluster = @{
        Name  = 'WS2CLU'
        IP    = '192.168.26.40'     # buiten de DHCP scope (.100-.200)
        Nodes = @('server2', 'server3')
        # NAT netwerk (10.0.2.15 op beide nodes)
        IgnoreNetworks = @('10.0.2.0/24')
        Sql   = @{
            NetworkName     = 'sqlclu'          # virtuele naam waarmee clients verbinden
            IP              = '192.168.26.50'   # buiten de DHCP scope
            ServiceAccount  = 'sqlsvc'          # domeinaccount (ous.psd1)
            ServicePassword = 'Sql123!Service'
            SaPassword      = 'Sa123!Sql2025'   # gemengde modus: ook SQL login 'sa'
            Database        = 'hogent_db'
            AppLogin        = 'webapp'          # SQL login voor de IIS webapplicatie
            AppPassword     = 'Webapp123!'
        }
    }

    # RSAT tools op de client (client\01-rsat.ps1), enkel wat nodig is
    Client = @{
        RsatTools = @(
            'Rsat.ActiveDirectory.DS-LDS.Tools'      # Users and Computers + AD PowerShell
            'Rsat.Dns.Tools'                         # DNS Manager
            'Rsat.DHCP.Tools'                        # DHCP console
            'Rsat.CertificateServices.Tools'         # Certification Authority console
            'Rsat.GroupPolicy.Management.Tools'      # Group Policy Management
            'Rsat.FailoverCluster.Management.Tools'  # Failover Cluster Manager (deel 2)
        )
    }

    # Firewall per server (common\firewall.ps1)
    # Inkomend standaard geblokkeerd, uitgaand toegelaten. Enkel wat hieronder staat mag binnen,
    # alle andere inkomende allow-regels (Remote Desktop, File and Printer Sharing, ...) gaan uit.
    #   Groups        = ingebouwde Windows regelgroepen (DisplayGroup), sommige bestaan pas na de rol
    #   Rules         = eigen regels als er geen ingebouwde groep voor is
    #   DisabledRules = regels (Name) die UIT blijven, ook al staat hun groep open
    # De client houdt zijn standaard firewall (opdracht: enkel servers).
    Firewall = @{
        DefaultInbound  = 'Block'
        DefaultOutbound = 'Allow'

        # Op elke server
        Common = @{
            Groups = @(
                'Windows Remote Management'    # 5985: Vagrant + remote PowerShell
                'Core Networking'              # DHCP client op de NAT adapter, IPv6 basis
                'OpenSSH Server'               # 22: vagrant ssh
            )
            Rules = @(
                @{ Name = 'WS2-Ping-In'; Protocol = 'ICMPv4'; IcmpType = '8' }    # ping (echo request)
            )
        }

        server1 = @{
            Groups = @(
                'Active Directory Domain Services'    # LDAP, GC, RPC, SMB 445 (SYSVOL/GPO), tijd, ...
                'Active Directory Web Services'       # 9389: AD PowerShell / RSAT
                'Kerberos Key Distribution Center'    # 88: authenticatie
                'DNS Service'                         # 53 + zone transfer + RPC voor DNS Manager
                'World Wide Web Services (HTTP)'      # 80: intranet site
                'Secure World Wide Web Services (HTTPS)'      # 443: intranet site via https (deel 2)
            )
            # Deel 2: iSCSI target (opslag voor de SQL cluster), enkel vanuit het host-only netwerk
            Rules = @(
                @{ Name = 'WS2-iSCSI-Target-In'; Protocol = 'TCP'; LocalPort = '3260'; RemoteAddress = '192.168.26.0/24' }
            )
        }

        server2 = @{
            Groups = @(
                'DNS Service'                         # 53 + notify van server1 + RPC voor DNS Manager
                'Failover Clusters'                   # deel 2: cluster heartbeats, RPC, WMI, SMB tussen de nodes
            )
            # SQL Server (default instance) luistert op TCP 1433
            Rules = @(
                @{ Name = 'WS2-SQL-In'; Protocol = 'TCP'; LocalPort = '1433' }
            )
        }

        server3 = @{
            Groups = @(
                'DHCP Server'                         # 67/68: leases uitdelen
                'DHCP Server Management'              # RPC voor de DHCP console
                'Certification Authority'             # DCOM/RPC: certificaat aanvragen + CA console
                'World Wide Web Services (HTTP)'      # 80: /CertSrv
                'Failover Clusters'                   # deel 2: cluster node
            )
            # SQL Server (default instance) luistert op TCP 1433
            Rules = @(
                @{ Name = 'WS2-SQL-In'; Protocol = 'TCP'; LocalPort = '1433' }
            )
            # Beide groepen openen SMB (445), maar de consoles werken ook zonder -> SMB dicht
            DisabledRules = @(
                'Microsoft-Windows-CertificateServices-CertSvc-RPC-NP-In'
                'Microsoft-Windows-DHCP-SMB-TCP-In'
            )
        }
    }

}