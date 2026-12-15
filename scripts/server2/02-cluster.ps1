# Server 2 - Stap 2: failover cluster valideren (-Step Test) en aanmaken (-Step Create)
# De cluster maakt een computeraccount (CNO) in AD aan: dat kan enkel een domein admin,
# vagrant is een lokale gebruiker -> Invoke-AsDomainAdmin (zie common\as-domain-admin.ps1)

param(
    [ValidateSet('Test', 'Create')]
    [string]$Step = 'Create'
)

$ErrorActionPreference = 'Stop' # Stoppen bij fout

. "$PSScriptRoot\..\common\config.ps1"
. "$PSScriptRoot\..\common\as-domain-admin.ps1"

$cfg = Get-LabConfig
$c   = $cfg.Cluster
# Nodes met hun echte computernaam (niet server2/server3)
$nodes = @($cfg.Nodes[$c.Nodes[0]].Hostname, $cfg.Nodes[$c.Nodes[1]].Hostname) -join ','

Invoke-AsDomainAdmin -Config $cfg -Parameters @{ Step = $Step; Nodes = $nodes; Name = $c.Name; Ip = $c.IP; Ignore = ($c.IgnoreNetworks -join ','); ReverseZone = $cfg.Dns.ReverseZone; Dns = $cfg.Nodes[$cfg.Dns.PrimaryNode].Hostname; Domain = $cfg.Domain.Name } -ScriptBlock {
    Import-Module FailoverClusters
    $nodeList = $Nodes -split ','

    if ($Step -eq 'Test') {
        # Valideert hardware, software, netwerk en opslag van de nodes. Rapport (.htm) in C:\ws2
        # https://learn.microsoft.com/en-us/powershell/module/failoverclusters/test-cluster
        $r = Test-Cluster -Node $nodeList -ReportName C:\ws2\validation
        Write-Output "Rapport: $($r.FullName)"
    }

    if ($Step -eq 'Create') {
        # Een cluster geeft de rol "Cluster en Clients" enkel aan netwerken MET standaardgateway.
        # Het host-only netwerk heeft er geen, dus zetten we TIJDELIJK een dummy gateway met een
        # extreem hoge metric (internet blijft via NAT lopen). De rol blijft na het verwijderen behouden.
        $hostOnly = { Get-NetIPAddress -AddressFamily IPv4 | Where-Object IPAddress -like '192.168.26.*' }
        foreach ($n in $nodeList) {
            Invoke-Command -ComputerName $n -ArgumentList ((& $hostOnly).InterfaceIndex) -ScriptBlock {
                param($unused)
                $idx = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object IPAddress -like '192.168.26.*').InterfaceIndex
                New-NetRoute -DestinationPrefix 0.0.0.0/0 -InterfaceIndex $idx -NextHop 192.168.26.1 -RouteMetric 9000 | Out-Null
            }
        }
        try {
            # -StaticAddress: vast IP in het host-only netwerk, buiten de DHCP-scope (.100-.200)
            # -NoStorage: de iSCSI schijven voegen we daarna zelf toe (witness)
            # -IgnoreNetwork: het NAT netwerk (10.0.2.0/24): beide nodes hebben daar hetzelfde IP (10.0.2.15),
            #   de validatie meldt dit als fout. De cluster mag enkel het host-only netwerk gebruiken.
            # https://learn.microsoft.com/en-us/powershell/module/failoverclusters/new-cluster
            New-Cluster -Name $Name -Node $nodeList -StaticAddress $Ip -NoStorage -IgnoreNetwork ($Ignore -split ',') | Format-Table Name, Domain -AutoSize
        }
        finally {
            foreach ($n in $nodeList) {
                Invoke-Command -ComputerName $n -ScriptBlock {
                    Remove-NetRoute -DestinationPrefix 0.0.0.0/0 -NextHop 192.168.26.1 -Confirm:$false -ErrorAction SilentlyContinue
                }
            }
        }

        # Elk netwerk dat NIET het host-only netwerk is (bv. het IPv6 NAT netwerk) uitsluiten:
        # Role 0 = niet gebruiken voor de cluster, 3 = cluster + clients
        # https://learn.microsoft.com/en-us/powershell/module/failoverclusters/get-clusternetwork
        foreach ($net in Get-ClusterNetwork) {
            $net.Role = if ($net.Address -eq '192.168.26.0') { 3 } else { 0 }
        }
        Get-ClusterNetwork | Format-Table Name, Address, Role, State -AutoSize

        # New-Cluster maakt ook IP-resources voor het NAT netwerk (IPv4 + IPv6). Die falen (dubbel IP)
        # en zouden een AAAA record in DNS zetten: verwijderen, enkel het host-only IP blijft over.
        foreach ($r in Get-ClusterResource | Where-Object { $_.ResourceType -like 'IP*Address' -and $_.Name -ne 'Cluster IP Address' }) {
            Stop-ClusterResource -Name $r.Name -ErrorAction SilentlyContinue | Out-Null
            Remove-ClusterResource -Name $r.Name -Force
        }
        # Cluster naam opnieuw registreren in DNS: het A-record maakt de cluster zelf aan
        Get-ClusterResource 'Cluster Name' | Update-ClusterNetworkNameResource
        # Het PTR-record maakt de cluster NIET aan: zelf toevoegen op de primaire DNS server
        $last = ($Ip -split '\.')[-1]
        $zone = $ReverseZone
        if (-not (Get-DnsServerResourceRecord -ComputerName $Dns -ZoneName $zone -Name $last -ErrorAction SilentlyContinue)) {
            Add-DnsServerResourceRecordPtr -ComputerName $Dns -ZoneName $zone -Name $last -PtrDomainName "$Name.$Domain"
            Write-Output "PTR $last -> $Name.$Domain"
        }

        # iSCSI schijven toevoegen: 1 GB = witness (quorum), 10 GB = SQL data
        Get-ClusterAvailableDisk | Add-ClusterDisk | Out-Null
        foreach ($d in Get-ClusterResource | Where-Object ResourceType -eq 'Physical Disk') {
            $guid = (Get-ClusterParameter -InputObject $d -Name DiskIdGuid).Value
            $size = (Get-Disk | Where-Object { $_.Guid -in $guid, "{$guid}" }).Size
            $d.Name = if ($size -lt 5GB) { 'Witness' } else { 'SQLData' }
        }
        # Quorum: 2 nodes + witness schijf = 3 stemmen, de cluster blijft draaien bij uitval van 1 node
        Set-ClusterQuorum -DiskWitness 'Witness' | Format-Table Cluster, QuorumResource, QuorumType -AutoSize
        Get-ClusterResource | Format-Table Name, State, OwnerGroup, ResourceType -AutoSize
    }
}
