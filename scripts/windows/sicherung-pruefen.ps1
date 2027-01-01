# Prueft die Sicherung von sichern.ps1 und auf Wunsch ihre zweite Kopie. Liest nur, auch das Tablet wird nicht
# gebraucht. Die Ausgabe enthaelt nur Namen, Groessen und Ergebnisse, keine Inhalte und keine Pruefsummen.
#
# Aufruf: powershell -ExecutionPolicy Bypass -File sicherung-pruefen.ps1 [-Ordner <Sicherung>] [-Kopie <zweite Kopie>]
param(
    [string]$Ordner = (Join-Path $PSScriptRoot 'tablet-sicherung'),
    [string]$Kopie = ''
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

function Stopp([string]$Text) { [Console]::Error.WriteLine("FEHLER: $Text"); exit 1 }
# Get-FileHash is missing when PowerShell 7 starts Windows PowerShell 5.1.
function Hash([string]$Datei) {
    $rechner = [System.Security.Cryptography.SHA256]::Create()
    $strom = [System.IO.File]::OpenRead($Datei)
    try { return [BitConverter]::ToString($rechner.ComputeHash($strom)).Replace('-', '').ToLower() }
    finally { $strom.Dispose(); $rechner.Dispose() }
}
function Nur-Nullen([string]$Datei) {
    $puffer = New-Object byte[] 1048576
    $nullen = New-Object byte[] 1048576
    $strom = [System.IO.File]::OpenRead($Datei)
    try {
        while (($n = $strom.Read($puffer, 0, $puffer.Length)) -gt 0) {
            if ([BitConverter]::ToString($puffer, 0, 16) -ne [BitConverter]::ToString($nullen, 0, 16)) { return $false }
            if ([Convert]::ToBase64String($puffer, 0, $n) -cne [Convert]::ToBase64String($nullen, 0, $n)) { return $false }
        }
    } finally { $strom.Dispose() }
    return $true
}
function Zeilen([string]$Datei) {
    return @([System.IO.File]::ReadAllText($Datei) -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

if (-not (Test-Path -LiteralPath $Ordner -PathType Container)) { Stopp "$Ordner fehlt" }
$Ordner = (Resolve-Path -LiteralPath $Ordner).ProviderPath
foreach ($name in 'COMPLETE', 'SHA256SUMS', 'partitions.txt', 'proc-partitions.txt') {
    if (-not (Test-Path -LiteralPath (Join-Path $Ordner $name))) { Stopp "$name fehlt, die Sicherung ist nicht vollstaendig" }
}
Write-Host "Sicherung: $Ordner"
Write-Host 'COMPLETE ist vorhanden'

# What has to be there, and how big: only from the two lists of the tablet, not from the files themselves
$kern = @{}
foreach ($zeile in Zeilen (Join-Path $Ordner 'proc-partitions.txt')) {
    if ($zeile -cmatch '^[0-9]+ +[0-9]+ +([0-9]+) +(sd[a-z][0-9]*)$') { $kern[$Matches[2]] = 1024 * [long]$Matches[1] }
}
$soll = @{}
$benannt = @()
foreach ($zeile in Zeilen (Join-Path $Ordner 'partitions.txt')) {
    if ($zeile -cnotmatch '(^|.* )([^ ]+) -> (.*/)?([^/ ]+)$') { continue }
    $name = $Matches[2]; $knoten = $Matches[4]
    $benannt += $knoten
    if ($name -cmatch '^(userdata|super|sd[a-z]|mmcblk.*|loop.*|dm-.*|zram.*)$') { continue }
    if (-not $kern.ContainsKey($knoten)) { Stopp "Die Groesse von $name steht nicht in der Liste des Kernels" }
    $soll["$name.img"] = $kern[$knoten]
}
foreach ($knoten in $kern.Keys) {
    if ($knoten -cmatch '^sd[a-z]$') {
        $soll["gpt-main-$knoten.img"] = [long]24576
        $soll["gpt-backup-$knoten.img"] = [long]20480
    } elseif ($benannt -cnotcontains $knoten) { $soll["$knoten.img"] = $kern[$knoten] }
}
if (-not $soll.ContainsKey('persist.img')) { Stopp 'Die Partition persist fehlt in der Liste' }

$summen = @{}
foreach ($zeile in Zeilen (Join-Path $Ordner 'SHA256SUMS')) {
    if ($zeile -cnotmatch '^([0-9a-f]{64})  ([^/\\]+)$' -or $summen.ContainsKey($Matches[2])) { Stopp 'SHA256SUMS ist unlesbar' }
    $summen[$Matches[2]] = $Matches[1]
}

$fehler = New-Object System.Collections.Generic.List[string]
function Vergleichen([string]$Wo, [string]$Was) {
    $gut = 0; $bytes = [long]0
    foreach ($name in $soll.Keys | Sort-Object) {
        $datei = Join-Path $Wo $name
        $grund = if (-not $summen.ContainsKey($name)) { 'fehlt in SHA256SUMS' }
        elseif (-not (Test-Path -LiteralPath $datei)) { 'fehlt' }
        elseif ((Get-Item -LiteralPath $datei).Length -ne $soll[$name]) { "hat $((Get-Item -LiteralPath $datei).Length) statt $($soll[$name]) Bytes" }
        elseif ((Hash $datei) -cne $summen[$name]) { 'hat eine andere Pruefsumme' }
        else { '' }
        if ($grund) { $fehler.Add("$Was`: $name $grund"); continue }
        $gut++; $bytes += $soll[$name]
        if ($Was -eq 'Sicherung') { Write-Host "stimmt: $name ($($soll[$name]) Bytes)" }
    }
    Write-Host "${Was}: $gut von $($soll.Count) Dateien stimmen in Groesse und SHA-256 ($bytes Bytes)"
}
foreach ($name in $summen.Keys) {
    if (-not $soll.ContainsKey($name)) { $fehler.Add("SHA256SUMS nennt $name, das Tablet kennt es nicht") }
}
if (Get-ChildItem -LiteralPath $Ordner -Filter '*.partial') { $fehler.Add('Sicherung: eine Kopie ist unfertig (*.partial)') }
Vergleichen $Ordner 'Sicherung'
$persist = Join-Path $Ordner 'persist.img'
if ((Test-Path -LiteralPath $persist) -and (Nur-Nullen $persist)) { $fehler.Add('Sicherung: persist.img enthaelt nur Nullen') }

if ($Kopie) {
    if (-not (Test-Path -LiteralPath $Kopie -PathType Container)) { Stopp "$Kopie fehlt" }
    $Kopie = (Resolve-Path -LiteralPath $Kopie).ProviderPath
    Write-Host "Zweite Kopie: $Kopie"
    Vergleichen $Kopie 'Zweite Kopie'
    foreach ($name in 'COMPLETE', 'SHA256SUMS', 'partitions.txt', 'proc-partitions.txt') {
        $datei = Join-Path $Kopie $name
        if (-not (Test-Path -LiteralPath $datei) -or (Hash $datei) -cne (Hash (Join-Path $Ordner $name))) {
            $fehler.Add("Zweite Kopie: $name fehlt oder ist anders")
        }
    }
    $laufwerke = @($Ordner, $Kopie | ForEach-Object { [System.IO.Path]::GetPathRoot($_).ToUpper() })
    if ($Kopie -eq $Ordner) { $fehler.Add('Zweite Kopie: das ist derselbe Ordner') }
    elseif ($laufwerke[0] -match '^[A-Z]:') {
        $gleich = $laufwerke[0] -eq $laufwerke[1]
        if (-not $gleich) {
            # Two letters can be two parts of the same disk.
            try {
                $platten = @($laufwerke | ForEach-Object { (Get-Partition -DriveLetter $_[0] -ErrorAction Stop).DiskNumber })
                $gleich = $platten[0] -eq $platten[1]
            } catch { Write-Host 'Hinweis: Ob beide Laufwerke verschiedene Datentraeger sind, liess sich nicht feststellen' }
        }
        if ($gleich) { $fehler.Add('Zweite Kopie: sie liegt auf demselben Datentraeger wie die Sicherung') }
    }
} else { Write-Host 'Zweite Kopie: nicht geprueft' }

if ($fehler.Count -gt 0) {
    $fehler | ForEach-Object { [Console]::Error.WriteLine("FEHLER: $_") }
    Stopp 'NICHT IN ORDNUNG, nicht mit der Installation weitermachen'
}
Write-Host ''
if ($Kopie) { Write-Host 'In Ordnung: Sicherung und zweite Kopie sind vollstaendig. Es wurde nichts geaendert.' }
else { Write-Host 'In Ordnung: Die Sicherung ist vollstaendig. Die zweite Kopie fehlt noch. Es wurde nichts geaendert.' }
