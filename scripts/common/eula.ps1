# Hulpfuncties voor de licentievoorwaarden (EULA) van deel 2.
# De aanvaarding wordt vastgelegd door accept-eula.ps1 (op de host) in eula-accepted.json (map scripts/, op de VMs
# zichtbaar als C:\vagrant\ of C:\ws2\s\). Scripts die software installeren controleren dat bestand.
$ErrorActionPreference = 'Stop' # Stoppen bij fout

# Pad naar het registratiebestand: bovenliggende map van common\ (scripts\ op de host, C:\vagrant\ op een VM)
function Get-EulaRecordPath { Join-Path (Split-Path $PSScriptRoot -Parent) 'eula-accepted.json' }

# Is de licentie met deze id aanvaard? ($Path laat testen toe met een ander bestand)
function Test-EulaAccepted {
    param([Parameter(Mandatory)][string]$Id, [string]$Path = (Get-EulaRecordPath))
    if (-not (Test-Path $Path)) { return $false }
    $record = Get-Content $Path -Raw | ConvertFrom-Json
    return [bool]($record.PSObject.Properties.Name -contains $Id)
}

# Stopt het script als de licentie niet aanvaard is, met uitleg wat je moet doen.
function Assert-EulaAccepted {
    param([Parameter(Mandatory)][string]$Id, [Parameter(Mandatory)][string]$Product)
    if (Test-EulaAccepted -Id $Id) { return }
    throw @"
Licentievoorwaarden van '$Product' zijn nog niet aanvaard.
Voer EERST uit op je HOST (in de map scripts):   pwsh accept-eula.ps1
Daar kan je de voorwaarden lezen en aanvaarden. Het resultaat komt in eula-accepted.json (op een VM zonder
gedeelde map, zoals server2: kopieer het bestand mee met 'vagrant upload').
"@
}
