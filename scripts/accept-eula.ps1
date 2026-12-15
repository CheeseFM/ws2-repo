#!/usr/bin/env pwsh
# Licentievoorwaarden (EULA) van deel 2 tonen en vastleggen. Uitvoeren op de HOST, in de map scripts:
#   pwsh accept-eula.ps1               toon elke licentie, vraag per licentie om bevestiging
#   pwsh accept-eula.ps1 -Status       toon wat al aanvaard is
#   pwsh accept-eula.ps1 -ShowText:$false   zonder de licentietekst op te halen (enkel de link)
#   pwsh accept-eula.ps1 -AcceptAll    alles aanvaarden zonder te vragen (jij kiest dit bewust)
#   pwsh accept-eula.ps1 -Reset        aanvaarding wissen
# Drie installaties in deel 2 vragen om licentievoorwaarden: SQL Server, SSMS en de .NET Hosting Bundle.
# De scripts die ze installeren (common/sql-fci, client/02-ssms, server1/08-webapp) weigeren te starten tot de licentie hier is aanvaard.

param(
    [switch]$Status,
    [switch]$AcceptAll,
    [switch]$Reset,
    [bool]$ShowText = $true,
    [string]$RecordPath          # alleen om te testen: ander registratiebestand
)

$ErrorActionPreference = 'Stop' # Stoppen bij fout
. "$PSScriptRoot/common/eula.ps1"
if (-not $RecordPath) { $RecordPath = Get-EulaRecordPath }

# Wat er wordt geinstalleerd, door welk script, waar de volledige tekst staat
$licenses = @(
    @{
        Id        = 'sqlserver'
        Product   = 'Microsoft SQL Server 2025 (Evaluation)'
        Script    = 'common/sql-fci.ps1 (op server2 en server3)'
        Accepted  = 'setup.exe met /IACCEPTSQLSERVERLICENSETERMS'
        Terms     = 'Microsoft Software License Terms (SQL Server)'
        Url       = 'https://www.microsoft.com/en-us/useterms'
        LocalHint = 'Volledige tekst: license.rtf in de SQL-ISO (x64) en na installatie in C:\Program Files\Microsoft SQL Server\170\Setup Bootstrap\SQL2025\1033_ENU_LP\x64\1033\'
        TextUrl   = $null
        IsoText   = @{ Iso = 'iso/SQLServer2025-x64-ENU.iso'; Path = '1033_ENU_LP/x64/1033/license.rtf' }
    }
    @{
        Id        = 'ssms'
        Product   = 'SQL Server Management Studio 22'
        Script    = 'client/02-ssms.ps1 (op de client)'
        Accepted  = 'winget --accept-package-agreements --accept-source-agreements'
        Terms     = 'Microsoft Release Software License (volgens winget)'
        Url       = 'https://aka.ms/ssms-license'
        LocalHint = 'winget toont dezelfde link: winget show --id Microsoft.SQLServerManagementStudio.22'
        TextUrl   = 'https://aka.ms/ssms-license'
    }
    @{
        Id        = 'dotnet-hosting'
        Product   = 'ASP.NET Core Hosting Bundle 6.0.36'
        Script    = 'server1/08-webapp.ps1 -Step Bundle (op server1)'
        Accepted  = 'installer met /quiet (geen licentiescherm)'
        Terms     = 'Microsoft .NET Library License'
        Url       = 'https://dotnet.microsoft.com/dotnet_library_license.htm'
        LocalHint = 'Na installatie staat de tekst in C:\Program Files\dotnet\LICENSE.txt'
        TextUrl   = 'https://dotnet.microsoft.com/dotnet_library_license.htm'
    }
)

function Get-Record { if (Test-Path $RecordPath) { Get-Content $RecordPath -Raw | ConvertFrom-Json -AsHashtable } else { @{} } }
function Save-Record($record) { $record | ConvertTo-Json -Depth 5 | Set-Content -Path $RecordPath -Encoding UTF8 }

# Tekst leesbaar maken en laten beginnen bij de eigenlijke licentiekop (paginamenu's en RTF-code overslaan)
function Format-LicenseLines($text, [int]$count = 40, [string]$pattern = '(?i)(SOFTWARE LICENSE|LICENSE TERMS)') {
    $lines = $text -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_.Length -gt 3 }
    $start = 0
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match $pattern) { $start = $i; break } }
    return ($lines | Select-Object -Skip $start -First $count) -join "`n"
}

# Licentietekst ophalen van de website (HTML naar tekst). Mislukt dit, dan blijft de link over.
function Get-LicenseText($url) {
    try {
        $html = (Invoke-WebRequest -Uri $url -TimeoutSec 15 -UseBasicParsing).Content
        $html = [regex]::Replace($html, '(?is)<(script|style|head)[^>]*>.*?</\1>', ' ')
        $text = [System.Net.WebUtility]::HtmlDecode(([regex]::Replace($html, '<[^>]+>', "`n")))
        # Webpagina's: pas beginnen bij de eigenlijke kop (de paginatitel bevat ook 'License Terms')
        return Format-LicenseLines $text 40 '(?i)^MICROSOFT SOFTWARE LICENSE TERMS'
    }
    catch { return $null }
}

# Licentietekst (RTF) rechtstreeks uit de ISO lezen met 7z, en RTF naar gewone tekst omzetten
function Get-IsoLicenseText($iso, $path) {
    try {
        $sevenZip = (Get-Command 7z, 7zz, 7za -ErrorAction SilentlyContinue | Select-Object -First 1)
        $isoFile = Join-Path $PSScriptRoot $iso
        if (-not $sevenZip -or -not (Test-Path $isoFile)) { return $null }
        $rtf = (& $sevenZip.Source e -so $isoFile $path 2>$null) -join "`n"
        if (-not $rtf) { return $null }
        $t = [regex]::Replace($rtf, '\\par[d]?\b', "`n")
        $t = [regex]::Replace($t, '\{\\\*[^{}]*\}', '')              # verborgen groepen
        $t = [regex]::Replace($t, "\\'[0-9a-fA-F]{2}", '')            # speciale tekens
        $t = [regex]::Replace($t, '\\[a-zA-Z]+-?\d* ?', '')            # RTF-codes
        $t = [regex]::Replace($t, '[{}]', '')
        return Format-LicenseLines $t
    }
    catch { return $null }
}

if ($Reset) {
    if (Test-Path $RecordPath) { Remove-Item $RecordPath }
    Write-Host 'Aanvaarding gewist.' -ForegroundColor Yellow
    return
}

$record = Get-Record

if ($Status) {
    Write-Host "Registratiebestand: $RecordPath"
    foreach ($l in $licenses) {
        if ($record.ContainsKey($l.Id)) { Write-Host ("[V] {0,-45} aanvaard op {1} door {2}" -f $l.Product, $record[$l.Id].accepted, $record[$l.Id].by) -ForegroundColor Green }
        else { Write-Host ("[ ] {0,-45} NIET aanvaard" -f $l.Product) -ForegroundColor Yellow }
    }
    return
}

Write-Host ''
Write-Host '=== Licentievoorwaarden deel 2 ===' -ForegroundColor Cyan
Write-Host 'Drie producten vragen om licentievoorwaarden. Lees ze, en aanvaard ze enkel als je akkoord gaat.'

foreach ($l in $licenses) {
    Write-Host ''
    Write-Host ('-' * 78)
    Write-Host $l.Product -ForegroundColor Cyan
    Write-Host ("  Geinstalleerd door : {0}" -f $l.Script)
    Write-Host ("  Aanvaarding via    : {0}" -f $l.Accepted)
    Write-Host ("  Licentie           : {0}" -f $l.Terms)
    Write-Host ("  Volledige tekst    : {0}" -f $l.Url)
    Write-Host ("  Ook lokaal         : {0}" -f $l.LocalHint)

    if ($record.ContainsKey($l.Id)) {
        Write-Host ("  [V] al aanvaard op {0} door {1}" -f $record[$l.Id].accepted, $record[$l.Id].by) -ForegroundColor Green
        continue
    }

    if ($ShowText -and ($l.TextUrl -or $l.IsoText)) {
        $text = if ($l.IsoText) { Get-IsoLicenseText $l.IsoText.Iso $l.IsoText.Path } else { $null }
        if (-not $text -and $l.TextUrl) { $text = Get-LicenseText $l.TextUrl }
        Write-Host '  --- begin van de licentietekst (volledige tekst via de link) ---' -ForegroundColor DarkGray
        if ($text) { $text -split "`n" | ForEach-Object { Write-Host "  | $_" -ForegroundColor DarkGray } }
        else { Write-Host '  (tekst niet opgehaald, open de link hierboven)' -ForegroundColor DarkGray }
    }

    $ok = $AcceptAll
    if (-not $AcceptAll) {
        $answer = Read-Host "Aanvaard je de licentievoorwaarden van '$($l.Product)'? (j/n)"
        $ok = $answer -match '^(j|ja|y|yes)$'
    }
    if ($ok) {
        $record[$l.Id] = @{
            product  = $l.Product
            accepted = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            by       = "$([Environment]::UserName)@$([Environment]::MachineName)"
            via      = if ($AcceptAll) { '-AcceptAll' } else { 'bevestigd op de vraag' }
        }
        Save-Record $record
        Write-Host "  [V] aanvaard" -ForegroundColor Green
    }
    else { Write-Host '  [ ] NIET aanvaard: het script dat dit installeert zal weigeren te starten.' -ForegroundColor Yellow }
}

Write-Host ''
Write-Host ('=' * 78)
foreach ($l in $licenses) {
    $mark = if ($record.ContainsKey($l.Id)) { '[V]' } else { '[ ]' }
    Write-Host ("{0} {1}" -f $mark, $l.Product)
}
Write-Host "Vastgelegd in: $RecordPath"
Write-Host 'Server2 heeft geen gedeelde map: het bestand wordt door server2\03-guest-additions.ps1 mee naar C:\ws2 gekopieerd'
