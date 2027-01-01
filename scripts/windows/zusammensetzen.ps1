# Setzt die Teile einer signierten Version (*.part-*) zusammen und vergleicht alles mit SHA256SUMS in ihrem
# Ordner. Aendert nichts am Tablet und nichts in anderen Ordnern. Kann jederzeit noch einmal gestartet werden.
#
# Aufruf: powershell -ExecutionPolicy Bypass -File zusammensetzen.ps1 [Ordner der Version] [-NurStartdateien]
# Mit -NurStartdateien darf die Update-Datei fehlen. Fuer Recovery und Sicherung reichen die vier Images.
param([string]$Version = (Join-Path $PSScriptRoot 'neue-version'), [switch]$NurStartdateien)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

function Stopp([string]$Text) { [Console]::Error.WriteLine("FEHLER: $Text"); exit 1 }
# Get-FileHash is missing when PowerShell 7 starts Windows PowerShell 5.1.
function Pruefen([string]$Datei, [string]$Summe) {
    if (-not (Test-Path -LiteralPath $Datei)) { return $false }
    $rechner = [System.Security.Cryptography.SHA256]::Create()
    $strom = [System.IO.File]::OpenRead($Datei)
    try { return [BitConverter]::ToString($rechner.ComputeHash($strom)).Replace('-', '').ToLower() -eq $Summe }
    finally { $strom.Dispose(); $rechner.Dispose() }
}

$liste = Join-Path $Version 'SHA256SUMS'
if (-not (Test-Path -LiteralPath $liste)) { Stopp "$liste fehlt" }
$Version = (Resolve-Path -LiteralPath $Version).ProviderPath
$dateien = @(foreach ($zeile in Get-Content -LiteralPath $liste) {
    if ($zeile -notmatch '^([0-9a-f]{64}) [ *]([A-Za-z0-9_.-]+)$') { Stopp 'SHA256SUMS ist unlesbar' }
    [pscustomobject]@{ Summe = $Matches[1]; Name = $Matches[2] }
})
# A list that was cut off would hide missing files.
$pflicht = @('dtbo.img', 'boot.img', 'vendor_boot.img', 'vbmeta.img')
if (-not $NurStartdateien) { $pflicht += 'nabu-ota_update-*.zip' }
foreach ($noetig in $pflicht) {
    if (@($dateien | Where-Object { $_.Name -like $noetig }).Count -ne 1) { Stopp "SHA256SUMS ist unvollstaendig, $noetig fehlt" }
}
foreach ($eintrag in $dateien) {
    $name = $eintrag.Name; $datei = Join-Path $Version $name
    $teile = @(Get-ChildItem -LiteralPath $Version -Filter "$name.part-*" | Sort-Object Name)
    if (-not (Pruefen $datei $eintrag.Summe)) {
        if ($teile.Count -eq 0) {
            if (Test-Path -LiteralPath $datei) { Stopp "$name ist beschaedigt" } else { Stopp "$name fehlt" }
        }
        $aus = [System.IO.File]::Create("$datei.partial")
        try {
            foreach ($teil in $teile) {
                $ein = [System.IO.File]::OpenRead($teil.FullName)
                try { $ein.CopyTo($aus) } finally { $ein.Dispose() }
            }
        } finally { $aus.Dispose() }
        if (-not (Pruefen "$datei.partial" $eintrag.Summe)) {
            Remove-Item -LiteralPath "$datei.partial"
            Stopp "Die Teile von $name sind unvollstaendig oder beschaedigt"
        }
        Move-Item -Force -LiteralPath "$datei.partial" -Destination $datei
    }
    # Only the parts of a file that is complete now
    $teile | Remove-Item
    Write-Host "in Ordnung: $name"
}
Write-Host ''
Write-Host "Fertig, $(if ($NurStartdateien) { 'die Startdateien sind' } else { 'die Version ist' }) vollstaendig. Am Tablet wurde nichts geaendert."
