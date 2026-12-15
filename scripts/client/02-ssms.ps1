# Client - Stap 2: SQL Server Management Studio (SSMS)
# De servers hebben geen GUI, dus we beheren en testen de SQL cluster vanaf de Windows 11 client.
# https://learn.microsoft.com/en-us/ssms/install/install

$ErrorActionPreference = 'Stop' # Stoppen bij fout

# Al geinstalleerd?
$ssms = Get-ChildItem 'C:\Program Files*\Microsoft SQL Server Management Studio*\Release\Common7\IDE\Ssms.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($ssms) { Write-Host "SSMS staat al op de client: $($ssms.FullName)"; return }

# Licentie moet eerst aanvaard zijn (pwsh accept-eula.ps1 op de host)
. "$PSScriptRoot\..\common\eula.ps1"
Assert-EulaAccepted -Id 'ssms' -Product 'SQL Server Management Studio 22'

# Eerst winget proberen. Faalt dat (bv. 'Failed when opening source(s)' of 'Data required by the source is
# missing', wat na het terugzetten van een snapshot voorkomt), dan het installatieprogramma van Microsoft
# rechtstreeks downloaden. De licentie is in beide gevallen dezelfde (aanvaard via accept-eula.ps1).
$wingetOk = $false
try {
    winget source update --disable-interactivity 2>&1 | Out-Null
    winget install --id Microsoft.SQLServerManagementStudio.22 --source winget --silent `
        --accept-package-agreements --accept-source-agreements --disable-interactivity
    $wingetOk = ($LASTEXITCODE -eq 0)
}
catch { $wingetOk = $false }

if (-not $wingetOk) {
    Write-Host "winget faalde (exit code $LASTEXITCODE): SSMS rechtstreeks van Microsoft downloaden"
    New-Item -ItemType Directory -Force C:\ws2 | Out-Null
    $installer = 'C:\ws2\vs_SSMS.exe'
    # Officiele downloadlink uit de SSMS-documentatie (altijd de laatste 22.x release)
    Invoke-WebRequest -Uri 'https://aka.ms/ssms/22/release/vs_SSMS.exe' -OutFile $installer -UseBasicParsing
    $sig = Get-AuthenticodeSignature $installer
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Microsoft') { throw "Handtekening ongeldig: $($sig.Status)" }
    $p = Start-Process $installer -ArgumentList '--quiet', '--norestart', '--noUpdateInstaller' -Wait -PassThru
    if ($p.ExitCode -notin 0, 3010) { throw "SSMS installatie mislukt (exit code $($p.ExitCode))" }
}
Write-Host '[V] SSMS klaar'
