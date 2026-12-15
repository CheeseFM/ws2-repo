# Client - Stap 4: de webapplicatie testen (voor de demo)
# 1. https://intranet.<domein> bereikbaar zonder certificaatfout
# 2. de database werkt: een inlogpoging met een onbestaande gebruiker laat de app de gebruiker opzoeken in hogent_db.
#    Antwoordt de app met "Invalid login attempt" dan lukte de query, bij een databasefout geeft ze HTTP 500.

param([string]$Url = 'https://intranet.ws26-jdv.hogent')

$s = $null
try {
    $g = Invoke-WebRequest "$Url/Identity/Account/Login" -SessionVariable s -UseBasicParsing -TimeoutSec 20
    Write-Host ("HTTPS bereikbaar:      HTTP {0} (certificaat vertrouwd)" -f $g.StatusCode)
    $tok = [regex]::Match($g.Content, 'name="__RequestVerificationToken"[^>]*value="([^"]+)"').Groups[1].Value
    $form = @{ 'Input.Email' = 'bestaat.niet@ws26.hogent'; 'Input.Password' = 'Fout123!x'; '__RequestVerificationToken' = $tok }
    $p = Invoke-WebRequest "$Url/Identity/Account/Login" -Method Post -Body $form -WebSession $s -UseBasicParsing -TimeoutSec 30
    $ok = $p.Content -match 'Invalid login attempt'
    Write-Host ("Database bevraagd:     {0}" -f $(if ($ok) { 'JA, de app zocht de gebruiker op in hogent_db' } else { 'onverwacht antwoord' }))
}
catch { Write-Host "WEB FOUT: $($_.Exception.Message)" }
