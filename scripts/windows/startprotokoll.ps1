# Holt das Kernel-Protokoll des vorherigen Starts aus einem Fehlerbericht von HyperOS. Liest nur, auf dem Tablet wird
# nichts geaendert. Die Seriennummer, Netzwerkadressen und die uebrigen Startangaben des Bootloaders werden entfernt.
#
# Aufruf: powershell -ExecutionPolicy Bypass -File startprotokoll.ps1 [-Bericht <vorhandener Fehlerbericht.zip>]
param(
    [string]$Ordner = (Join-Path $PSScriptRoot 'startprotokoll'),
    [string]$Bericht = '',
    [string]$Adb = (Join-Path $PSScriptRoot 'platform-tools\adb.exe')
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

function Stopp([string]$Text) { [Console]::Error.WriteLine("FEHLER: $Text"); exit 1 }
function Adb-Ausgabe([string[]]$Befehl) {
    # Windows PowerShell turns error output of programs into exceptions with "Stop"
    $ErrorActionPreference = 'Continue'
    return (& $Adb @Befehl 2>$null | Out-String).Trim()
}

New-Item -ItemType Directory -Force -Path $Ordner | Out-Null
$Ordner = (Resolve-Path -LiteralPath $Ordner).ProviderPath
$nummer = ''
if (-not $Bericht) {
    if ((Adb-Ausgabe @('get-state')) -ne 'device') {
        Stopp 'Das Tablet meldet sich nicht. USB-Debugging einschalten und die Frage auf dem Tablet bestaetigen.'
    }
    $nummer = Adb-Ausgabe @('get-serialno')
    $Bericht = Join-Path $Ordner 'fehlerbericht.zip'
    if (Test-Path -LiteralPath $Bericht) { Remove-Item -LiteralPath $Bericht }
    Write-Host 'Der Fehlerbericht wird erstellt, das dauert einige Minuten.'
    Adb-Ausgabe @('bugreport', $Bericht) | Out-Null
}
if (-not (Test-Path -LiteralPath $Bericht)) { Stopp 'Es ist kein Fehlerbericht entstanden.' }
$Bericht = (Resolve-Path -LiteralPath $Bericht).ProviderPath

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zeilen = New-Object System.Collections.Generic.List[string]
$archiv = [System.IO.Compression.ZipFile]::OpenRead($Bericht)
try {
    foreach ($eintrag in $archiv.Entries) {
        $ganz = $eintrag.FullName -match 'pstore/console-ramoops'
        if (-not $ganz -and $eintrag.FullName -notmatch '^(bugreport|dumpstate)[^/]*\.txt$') { continue }
        $leser = New-Object System.IO.StreamReader($eintrag.Open())
        try {
            $drin = $ganz
            while ($null -ne ($zeile = $leser.ReadLine())) {
                if (-not $ganz -and $zeile -match '^------ ') { $drin = $zeile -match '^------ LAST KMSG' }
                if ($drin) { $zeilen.Add($zeile) }
            }
        } finally { $leser.Dispose() }
    }
} finally { $archiv.Dispose() }

$sauber = foreach ($zeile in $zeilen) {
    if ($nummer) { $zeile = $zeile -replace [regex]::Escape($nummer), '[entfernt]' }
    $zeile = $zeile -replace '(?i)\b([0-9a-f]{2}[:-]){5}[0-9a-f]{2}\b', '[entfernt]'
    $zeile = $zeile -replace '(?i)((serial|cpuid|imei|meid|psn|mac)[a-z_.]*\s*[=:]\s*)[^\s,]+', '$1[entfernt]'
    if ($zeile -match 'androidboot\.') {
        $zeile = $zeile -replace '(androidboot\.(?!(hardware|slot_suffix|force_normal_boot|mode|bootreason|verifiedbootstate|fstab_suffix|init_fatal_reboot_target|usbcontroller)=)[^=\s]+=)\S+', '$1[entfernt]'
    }
    $zeile
}
$ziel = Join-Path $Ordner 'letzter-start.txt'
[System.IO.File]::WriteAllLines($ziel, [string[]]@($sauber))
if ($zeilen.Count -lt 5) { Stopp 'Im Fehlerbericht steht kein Protokoll des vorherigen Starts.' }
if (-not (@($sauber) -match 'basalt@basalt')) {
    Write-Host "Gespeichert, $($zeilen.Count) Zeilen. Das Protokoll stammt aber nicht vom BasaltOS-Kernel."
    exit 0
}
Write-Host "Fertig, das Protokoll vom BasaltOS-Kernel ist gespeichert, $($zeilen.Count) Zeilen."
