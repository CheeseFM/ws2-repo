# Verbindt een node (server2/server3) met de iSCSI target op server1
# -Format: de schijven eenmalig initialiseren (GPT) en formatteren (NTFS), enkel op EEN node. Daarna gaan ze offline,
# de cluster neemt ze over.
param(
    [Parameter(Mandatory)]
    [string]$Node,
    [switch]$Format
)
$ErrorActionPreference = 'Stop' # Stoppen bij fout (na param)

# Afhalen nodige functies
. "$PSScriptRoot\config.ps1"

# Variabelen
$cfg    = Get-LabConfig
$me     = $cfg.Nodes[$Node]
$target = $cfg.Nodes[$cfg.Dns.PrimaryNode].IP    # server1

# Start
Write-Host "[X] iSCSI initiator $Node/$($me.IP) -> $target"

# Service starten (automatisch), portaal toevoegen en persistent verbinden via het host-only IP
# https://learn.microsoft.com/en-us/powershell/module/iscsi/connect-iscsitarget
Set-Service MSiSCSI -StartupType Automatic
Start-Service MSiSCSI
if (-not (Get-IscsiTargetPortal -ErrorAction SilentlyContinue | Where-Object TargetPortalAddress -eq $target)) {
    New-IscsiTargetPortal -TargetPortalAddress $target -InitiatorPortalAddress $me.IP | Out-Null
}
$iqn = (Get-IscsiTarget | Select-Object -First 1).NodeAddress
if (-not $iqn) { throw "Geen iSCSI target gevonden op $target (is server1\07-iscsi-target.ps1 uitgevoerd?)" }
if (-not (Get-IscsiSession -ErrorAction SilentlyContinue)) {
    Connect-IscsiTarget -NodeAddress $iqn -TargetPortalAddress $target -InitiatorPortalAddress $me.IP -IsPersistent $true | Out-Null
}
Start-Sleep -Seconds 5

# Kleinste schijf = witness, grootste = SQL data
$disks = Get-Disk | Where-Object BusType -eq iSCSI | Sort-Object Size
Write-Host "Disks: $(($disks | ForEach-Object { '{0} GB' -f [math]::Round($_.Size / 1GB) }) -join ', ')"

if ($Format) {
    $labels = @('Witness', 'SQLData')
    for ($i = 0; $i -lt $disks.Count; $i++) {
        $d = $disks[$i]
        Set-Disk -Number $d.Number -IsOffline $false
        Set-Disk -Number $d.Number -IsReadOnly $false
        if ($d.PartitionStyle -eq 'RAW') { Initialize-Disk -Number $d.Number -PartitionStyle GPT }
        if (-not (Get-Partition -DiskNumber $d.Number -ErrorAction SilentlyContinue | Where-Object Type -eq 'Basic')) {
            New-Partition -DiskNumber $d.Number -UseMaximumSize | Format-Volume -FileSystem NTFS -NewFileSystemLabel $labels[$i] -Confirm:$false | Out-Null
        }
        Set-Disk -Number $d.Number -IsOffline $true
        Write-Host "Disk $($d.Number) ($($labels[$i])) formatted and set offline"
    }
}

# Klaar
Write-Host '[V] iSCSI initiator klaar'
