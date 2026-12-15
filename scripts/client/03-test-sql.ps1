# Client - Stap 3: de SQL cluster testen (voor de demo)
# Toont login, instantie, de ACTIEVE NODE en of de database zichtbaar is, via SQL login (sa) en via een domeinlogin.
# Server = sqlclu (de virtuele naam), nooit een node: bij een FCI draait SQL maar op 1 node tegelijk.

param([string]$Server = 'sqlclu', [string]$Database = 'hogent_db')

. "$PSScriptRoot\..\common\config.ps1"
. "$PSScriptRoot\..\common\as-domain-admin.ps1"
$cfg = Get-LabConfig

function Test-Sql($ConnectionString, $Label) {
    $c = New-Object System.Data.SqlClient.SqlConnection $ConnectionString
    try {
        $c.Open()
        $q = $c.CreateCommand()
        $q.CommandText = "SELECT SUSER_SNAME(), @@SERVERNAME, CAST(SERVERPROPERTY('ComputerNamePhysicalNetBIOS') AS varchar(50)), (SELECT COUNT(*) FROM sys.databases WHERE name = '$Database')"
        $r = $q.ExecuteReader(); $r.Read() | Out-Null
        Write-Host ("{0,-22} login={1} | instantie={2} | ACTIEVE NODE={3} | {4} zichtbaar={5}" -f $Label, $r[0], $r[1], $r[2], $Database, ($r[3] -eq 1))
        $c.Close()
    } catch { Write-Host ("{0,-22} FOUT: {1}" -f $Label, $_.Exception.Message) }
}

# 1. SQL authenticatie (sa)
Test-Sql "Server=$Server;Database=master;User Id=sa;Password=$($cfg.Cluster.Sql.SaPassword);TrustServerCertificate=True;Connect Timeout=10" 'SQL login (sa)'

# 2. Windows authenticatie als domeingebruiker (via scheduled task: vagrant is een lokale gebruiker)
Invoke-AsDomainAdmin -Config $cfg -Parameters @{ Server = $Server; Database = $Database } -ScriptBlock {
    $c = New-Object System.Data.SqlClient.SqlConnection "Server=$Server;Database=master;Integrated Security=True;TrustServerCertificate=True;Connect Timeout=10"
    try {
        $c.Open(); $q = $c.CreateCommand()
        $q.CommandText = "SELECT SUSER_SNAME(), CAST(SERVERPROPERTY('ComputerNamePhysicalNetBIOS') AS varchar(50)), (SELECT COUNT(*) FROM sys.databases WHERE name = '$Database')"
        $r = $q.ExecuteReader(); $r.Read() | Out-Null
        "{0,-22} login={1} | ACTIEVE NODE={2} | {3} zichtbaar={4}" -f 'Windows (domein)', $r[0], $r[1], $Database, ($r[2] -eq 1)
        $c.Close()
    } catch { "Windows (domein)      FOUT: $($_.Exception.Message)" }
}
