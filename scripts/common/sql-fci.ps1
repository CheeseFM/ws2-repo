# Installeert SQL Server als Failover Cluster Instance (FCI) in twee stappen (advanced cluster install)
#   -Step Prepare   op server2 EN server3: enkel de SQL binaries + service accounts, nog geen cluster resources
#   -Step Complete  op server2 (die de schijf bezit): netwerknaam, IP en schijf in de cluster aanmaken
# Een gewone 'InstallFailoverCluster' + 'AddNode' faalde in onze omgeving op de netwerknaamcontrole (zie README deel 2)
param(
    [Parameter(Mandatory)]
    [ValidateSet('server2', 'server3')]
    [string]$Node,
    [Parameter(Mandatory)]
    [ValidateSet('Prepare', 'Complete')]
    [string]$Step
)
$ErrorActionPreference = 'Stop' # Stoppen bij fout

# Afhalen nodige functies
. "$PSScriptRoot\config.ps1"
. "$PSScriptRoot\as-domain-admin.ps1"
. "$PSScriptRoot\eula.ps1"

# Licentie moet eerst aanvaard zijn (pwsh accept-eula.ps1 op de host)
Assert-EulaAccepted -Id 'sqlserver' -Product 'Microsoft SQL Server 2025'

# Variabelen
$cfg = Get-LabConfig
$sql = $cfg.Cluster.Sql
$dom = $cfg.Domain.NetBiosName
$me  = $cfg.Nodes[$Node]
if ($env:COMPUTERNAME -ne $me.Hostname.ToUpper()) { throw "Dit script draait op $env:COMPUTERNAME, niet op $Node ($($me.Hostname))" }

# Start
Write-Host "[X] SQL Server $Step op $Node"

# De ISO moet LOKAAL staan: de gedeelde map is na het toevoegen aan het domein niet altijd bereikbaar
New-Item -ItemType Directory -Force C:\ws2 | Out-Null
if (-not (Test-Path C:\ws2\sql.iso)) {
    $isoSource = Join-Path (Split-Path $PSScriptRoot -Parent) 'iso\SQLServer2025-x64-ENU.iso'
    if (-not (Test-Path $isoSource)) { throw "ISO niet gevonden: $isoSource (zet de ISO in scripts\iso\ of kopieer hem naar C:\ws2\sql.iso)" }
    Write-Host '[X] ISO lokaal kopieren naar C:\ws2\sql.iso'
    Copy-Item $isoSource C:\ws2\sql.iso
}

# Complete: de schijf SQLData heeft een stationsletter (S:) nodig en moet op DEZE node staan
if ($Step -eq 'Complete') {
    Import-Module FailoverClusters
    $disk = Get-ClusterResource SQLData
    if ($disk.OwnerNode.Name -ne $env:COMPUTERNAME) {
        # CompleteFailoverCluster werkt enkel op de node die de schijf bezit: groep hierheen verplaatsen
        Write-Host "[X] SQLData staat op $($disk.OwnerNode.Name): groep '$($disk.OwnerGroup.Name)' verplaatsen naar $env:COMPUTERNAME"
        Move-ClusterGroup -Name $disk.OwnerGroup.Name -Node $env:COMPUTERNAME -Wait 120 | Out-Null
        Move-ClusterGroup -Name 'Cluster Group' -Node $env:COMPUTERNAME -Wait 120 -ErrorAction SilentlyContinue | Out-Null
        $disk = Get-ClusterResource SQLData
        if ($disk.OwnerNode.Name -ne $env:COMPUTERNAME) { throw "Verplaatsen mislukt: SQLData staat nog op $($disk.OwnerNode.Name)" }
    }
    $guid = (Get-ClusterParameter -InputObject $disk -Name DiskIdGuid).Value
    $d = Get-Disk | Where-Object { $_.Guid -in $guid, "{$guid}" }
    $p = Get-Partition -DiskNumber $d.Number | Where-Object Type -eq Basic
    # Setup zoekt de databestanden op S:\ ; Windows geeft de schijf soms zelf een andere letter (bv. D:)
    if ($p.DriveLetter -ne 'S') {
        Set-Partition -DiskNumber $d.Number -PartitionNumber $p.PartitionNumber -NewDriveLetter S
        Write-Host "Stationsletter S: toegekend (was: $(if ($p.DriveLetter) { $p.DriveLetter } else { 'geen' }))"
    }
}

# Setup controleert of de netwerknaam vrij is met NetServerGetInfo (verwacht fout 53 = niet gevonden).
# Met NetBIOS over TCP/IP aan op de NAT adapter en de virtuele cluster adapter geeft dat fout 1707
# ("The network address is invalid") voor ELKE korte naam -> setup faalt. Uitzetten lost het op.
# Het host-only netwerk (DNS) blijft ongemoeid. 2 = NetBIOS over TCP/IP uitgeschakeld.
Get-CimInstance Win32_NetworkAdapterConfiguration |
    Where-Object { $_.IPEnabled -and -not ($_.IPAddress -like '192.168.26.*') } |
    ForEach-Object { Invoke-CimMethod -InputObject $_ -MethodName SetTcpipNetbios -Arguments @{ TcpipNetbiosOptions = [uint32]2 } | Out-Null }

Invoke-AsDomainAdmin -Config $cfg -Parameters @{
    Step = $Step; Dom = $dom; Name = $sql.NetworkName; Ip = $sql.IP
    Svc = $sql.ServiceAccount; SvcPw = $sql.ServicePassword; SaPw = $sql.SaPassword
    AllNodes = (($cfg.Cluster.Nodes | ForEach-Object { $cfg.Nodes[$_].Hostname }) -join ',')
    DnsHost = $cfg.Nodes[$cfg.Dns.PrimaryNode].Hostname; Zone = $cfg.Dns.ReverseZone; DomainName = $cfg.Domain.Name
} -ScriptBlock {
    # Setup controleert bij Complete de WMI service op ALLE nodes (regel Cluster_IsWMIServiceOperational) en leest ook
    # het register van de andere node. Vlak na een herstart zijn die nog niet klaar: eerst wachten tot WMI overal antwoordt
    # https://learn.microsoft.com/en-us/powershell/module/cimcmdlets/get-ciminstance
    foreach ($n in $AllNodes -split ',') {
        for ($i = 1; $i -le 36; $i++) {
            try { Get-CimInstance Win32_OperatingSystem -ComputerName $n -ErrorAction Stop | Out-Null; Write-Output "WMI op $n beschikbaar"; break }
            catch {
                if ($i -eq 36) { throw "WMI op $n bleef onbereikbaar (3 minuten): $($_.Exception.Message)" }
                Write-Output "Wachten op WMI van $n ($i/36)"
                Start-Sleep -Seconds 5
            }
        }
    }

    # ISO mounten en de driveletter opzoeken
    $img = Mount-DiskImage -ImagePath C:\ws2\sql.iso -PassThru
    $drive = ($img | Get-Volume).DriveLetter
    Write-Output "ISO gemount op ${drive}:"

    if ($Step -eq 'Prepare') {
        # Enkel binaries + service accounts. Geen netwerknaam/IP/schijf: dat doet Complete.
        $args = @(
            '/Q', '/IACCEPTSQLSERVERLICENSETERMS', '/INDICATEPROGRESS', '/UPDATEENABLED=False',
            '/SKIPRULES=Cluster_VerifyForErrors',
            '/ACTION=PrepareFailoverCluster', '/FEATURES=SQLENGINE', '/INSTANCENAME=MSSQLSERVER',
            "/SQLSVCACCOUNT=$Dom\$Svc", "/SQLSVCPASSWORD=$SvcPw",
            "/AGTSVCACCOUNT=$Dom\$Svc", "/AGTSVCPASSWORD=$SvcPw"
        )
    }
    else {
        # Complete: de cluster resources aanmaken op de node die de schijf bezit.
        # Service accounts/wachtwoorden mogen hier NIET meer mee: die staan al vast sinds Prepare.
        $args = @(
            '/Q', '/INDICATEPROGRESS', '/SKIPRULES=Cluster_VerifyForErrors',
            '/ACTION=CompleteFailoverCluster', '/INSTANCENAME=MSSQLSERVER',
            '/FAILOVERCLUSTERGROUP="SQL Server (MSSQLSERVER)"',
            '/FAILOVERCLUSTERDISKS=SQLData', '/INSTALLSQLDATADIR=S:\',
            "/FAILOVERCLUSTERIPADDRESSES=`"IPv4;$Ip;Cluster Network 1;255.255.255.0`"",
            "/FAILOVERCLUSTERNETWORKNAME=$Name",
            "/SQLSYSADMINACCOUNTS=`"$Dom\Domain Admins`"",
            '/SECURITYMODE=SQL', "/SAPWD=$SaPw"
        )
    }

    # Setup draaien. Wachtwoorden niet naar de output schrijven.
    $p = Start-Process -FilePath "${drive}:\setup.exe" -ArgumentList $args -Wait -PassThru -NoNewWindow
    Write-Output "setup.exe exit code: $($p.ExitCode)"
    Dismount-DiskImage -ImagePath C:\ws2\sql.iso | Out-Null
    if ($Step -eq 'Complete' -and $p.ExitCode -eq 0) {
        # De cluster maakt het A-record van de netwerknaam zelf aan, het PTR-record niet
        $last = ($Ip -split '\.')[-1]
        if (-not (Get-DnsServerResourceRecord -ComputerName $DnsHost -ZoneName $Zone -Name $last -ErrorAction SilentlyContinue)) {
            Add-DnsServerResourceRecordPtr -ComputerName $DnsHost -ZoneName $Zone -Name $last -PtrDomainName "$Name.$DomainName"
            Write-Output "PTR $last -> $Name.$DomainName"
        }
    }
    if ($p.ExitCode -notin 0, 3010) {
        Write-Output (Get-ChildItem 'C:\Program Files\Microsoft SQL Server\*\Setup Bootstrap\Log\Summary.txt' | Sort-Object LastWriteTime | Select-Object -Last 1 | Get-Content -Tail 40 | Out-String)
        throw "SQL setup mislukt (exit code $($p.ExitCode))"
    }
}
