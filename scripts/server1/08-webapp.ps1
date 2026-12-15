# Server 1 - Stap 8: webapplicatie (Blazor, .NET 6) op IIS, met de database op de SQL cluster
#   -Step Bundle    ASP.NET Core Hosting Bundle 6 installeren (de brug tussen IIS en .NET 6)
#   -Step Database  database + SQL login voor de app aanmaken op de cluster (sqlclu)
#   -Step Deploy    app uitpakken, connection string -> sqlclu, de IIS site laten verwijzen naar de app
#   -Step Verify    de site aanspreken: de app maakt zijn tabellen zelf aan bij het eerste databasegebruik
# De zip met de app moet op server1 staan: C:\ws2\testapp-iis.zip (src\testapp-iis.zip)

param(
    [ValidateSet('Bundle', 'Database', 'Deploy', 'Verify', 'All')]
    [string]$Step = 'All'
)

$ErrorActionPreference = 'Stop' # Stoppen bij fout

. "$PSScriptRoot\..\common\config.ps1"
. "$PSScriptRoot\..\common\eula.ps1"
$cfg  = Get-LabConfig
$sql  = $cfg.Cluster.Sql
$iis  = $cfg.Iis
$fqdn = "$($iis.HostName).$($cfg.Domain.Name)".ToLower()
$app  = 'C:\inetpub\intranet-app'
$zip  = 'C:\ws2\testapp-iis.zip'
$bundleVersion = '6.0.36'     # laatste 6.0 release

function Invoke-Sql($query, $database = 'master') {
    $c = New-Object System.Data.SqlClient.SqlConnection "Server=$($sql.NetworkName);Database=$database;User Id=sa;Password=$($sql.SaPassword);TrustServerCertificate=True;Connect Timeout=15"
    $c.Open(); $q = $c.CreateCommand(); $q.CommandText = $query; $q.ExecuteNonQuery() | Out-Null; $c.Close()
}

function Install-Bundle {
    if (Test-Path 'C:\Program Files\dotnet\shared\Microsoft.AspNetCore.App\6.*') { Write-Host 'Hosting Bundle 6 staat er al'; return }
    # Licentie moet eerst aanvaard zijn (pwsh accept-eula.ps1 op de host)
    Assert-EulaAccepted -Id 'dotnet-hosting' -Product 'ASP.NET Core Hosting Bundle 6'
    $file = "C:\ws2\dotnet-hosting-$bundleVersion-win.exe"
    $url  = "https://builds.dotnet.microsoft.com/dotnet/aspnetcore/Runtime/$bundleVersion/dotnet-hosting-$bundleVersion-win.exe"
    Write-Host "[X] Hosting Bundle $bundleVersion downloaden"
    Invoke-WebRequest -Uri $url -OutFile $file -UseBasicParsing
    # Enkel installeren als de handtekening van Microsoft is
    $sig = Get-AuthenticodeSignature $file
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Microsoft') { throw "Handtekening ongeldig: $($sig.Status) $($sig.SignerCertificate.Subject)" }
    # /quiet = geen licentiescherm: de licentie is daarom vooraf aanvaard via accept-eula.ps1
    $p = Start-Process $file -ArgumentList '/install', '/quiet', '/norestart' -Wait -PassThru
    if ($p.ExitCode -notin 0, 3010) { throw "Hosting Bundle installatie mislukt (exit code $($p.ExitCode))" }
    # IIS moet de nieuwe module (AspNetCoreModuleV2) inladen
    net stop was /y | Out-Null; net start w3svc | Out-Null
    Write-Host '[V] Hosting Bundle klaar'
}

function New-AppDatabase {
    Write-Host "[X] Database $($sql.Database) en login $($sql.AppLogin) op $($sql.NetworkName)"
    Invoke-Sql "IF DB_ID('$($sql.Database)') IS NULL CREATE DATABASE [$($sql.Database)];"
    # SQL login (staat in master op de gedeelde schijf: werkt dus op elke node na een failover)
    Invoke-Sql "IF SUSER_ID('$($sql.AppLogin)') IS NULL CREATE LOGIN [$($sql.AppLogin)] WITH PASSWORD = '$($sql.AppPassword)', CHECK_POLICY = OFF;"
    # db_owner: de migraties moeten tabellen kunnen aanmaken
    Invoke-Sql "IF USER_ID('$($sql.AppLogin)') IS NULL CREATE USER [$($sql.AppLogin)] FOR LOGIN [$($sql.AppLogin)]; ALTER ROLE db_owner ADD MEMBER [$($sql.AppLogin)];" $sql.Database
    Write-Host '[V] Database klaar'
}

function Deploy-App([string]$Environment = 'Production') {   # Development zou foutdetails tonen: niet nodig
    Import-Module WebAdministration
    Write-Host "[X] App uitpakken naar $app ($Environment)"
    if (-not (Test-Path $app)) {
        New-Item -ItemType Directory -Force $app | Out-Null
        Expand-Archive -Path $zip -DestinationPath $app -Force
    }
    # Connection string: de cluster (virtuele naam), nooit een node
    $conn = "Server=$($sql.NetworkName);Database=$($sql.Database);User Id=$($sql.AppLogin);Password=$($sql.AppPassword);TrustServerCertificate=True;MultipleActiveResultSets=true"
    $json = Get-Content "$app\appsettings.json" -Raw | ConvertFrom-Json
    $json.ConnectionStrings.DefaultConnection = $conn
    $json | ConvertTo-Json -Depth 10 | Set-Content "$app\appsettings.json" -Encoding UTF8

    # Omgeving (Development toont het MigrationsEndPoint) via web.config
    $webConfig = "$app\web.config"
    [xml]$x = Get-Content $webConfig
    $asp = $x.configuration.location.'system.webServer'.aspNetCore
    $env = $asp.SelectSingleNode('environmentVariables')
    if (-not $env) { $env = $x.CreateElement('environmentVariables'); $asp.AppendChild($env) | Out-Null }
    $env.RemoveAll()
    $e = $x.CreateElement('environmentVariable'); $e.SetAttribute('name', 'ASPNETCORE_ENVIRONMENT'); $e.SetAttribute('value', $Environment)
    $env.AppendChild($e) | Out-Null
    $x.Save($webConfig)

    # De bestaande site (Hello World uit deel 1) laten verwijzen naar de app
    Set-ItemProperty "IIS:\Sites\$($iis.SiteName)" -Name physicalPath -Value $app
    $pool = (Get-Website -Name $iis.SiteName).applicationPool
    Set-ItemProperty "IIS:\AppPools\$pool" -Name managedRuntimeVersion -Value ''     # geen .NET CLR: .NET Core draait in-process
    Restart-WebAppPool $pool
    Write-Host '[V] App uitgerold'
}

function Test-App {
    # De app maakt zijn schema zelf aan (EnsureCreated, dus geen __EFMigrationsHistory) bij het eerste
    # databasegebruik. We controleren de site en tonen daarna de tabellen op de cluster.
    $r = Invoke-WebRequest -Uri "http://$fqdn" -UseBasicParsing
    if ($r.StatusCode -ne 200) { throw "http://$fqdn gaf HTTP $($r.StatusCode)" }
    Write-Host "http://$fqdn werkt (HTTP $($r.StatusCode))"
    $c = New-Object System.Data.SqlClient.SqlConnection "Server=$($sql.NetworkName);Database=$($sql.Database);User Id=$($sql.AppLogin);Password=$($sql.AppPassword);TrustServerCertificate=True"
    $c.Open(); $q = $c.CreateCommand()
    $q.CommandText = "SELECT COUNT(*) FROM sys.tables"; Write-Host "Tabellen in $($sql.Database): $($q.ExecuteScalar()) (via login $($sql.AppLogin))"
    $c.Close()
}

if ($Step -in 'Bundle', 'All')   { Install-Bundle }
if ($Step -in 'Database', 'All') { New-AppDatabase }
if ($Step -in 'Deploy', 'All')   { Deploy-App 'Production' }
if ($Step -in 'Verify', 'All')   { Test-App }
