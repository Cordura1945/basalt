# Fragt das Tablet im Modus FASTBOOT ab, bevor die Firmware von Xiaomi geschrieben wird. Liest nur.
#
# Noetig, weil flash_all.bat einen fehlenden Anti-Rollback-Stand wie 0 behandelt und die Pfade ohne
# Anfuehrungszeichen verwendet: Mit einem Leerzeichen im Pfad bricht es erst ab, wenn boot schon geloescht ist.
#
# Vor dem Schreiben der Testversion noch einmal mit "-ErwarteterSlot a" starten: fastboot schreibt dort nur in
# den aktiven Slot, und flash_all.bat hat zuletzt a aktiv gesetzt.
#
# Aufruf: powershell -ExecutionPolicy Bypass -File pruefen.ps1 [-ErwarteterSlot a]
param(
    [string]$Ordner = $PSScriptRoot,
    [string]$Fastboot = (Join-Path $PSScriptRoot 'platform-tools\fastboot.exe'),
    [string]$ErwarteterSlot = ''
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$paketAnti = 1  # CURRENT_ANTI_VER in flash_all.bat, das Paket hat keine Datei anti_version.txt

function Stopp([string]$Text) { [Console]::Error.WriteLine("STOPP: $Text"); exit 1 }

# Returns stdout and stderr, fastboot writes the values to stderr.
function Fragen([string]$Argumente) {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $Fastboot
    $info.Arguments = $Argumente
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $prozess = [System.Diagnostics.Process]::Start($info)
    $aus = $prozess.StandardOutput.ReadToEndAsync()
    $fehler = $prozess.StandardError.ReadToEndAsync()
    # fastboot waits forever if there is no tablet.
    if (-not $prozess.WaitForExit(15000)) { $prozess.Kill(); Stopp "Keine Antwort auf: fastboot $Argumente" }
    $text = ($aus.Result + "`n" + $fehler.Result) -replace "`r", ''
    if ($prozess.ExitCode -ne 0) { Stopp "Fehler bei: fastboot $Argumente`n$($text.Trim())" }
    return $text
}
function Wert([string]$Name) {
    foreach ($zeile in (Fragen "getvar $Name") -split "`n") {
        if ($zeile -match "^(\(bootloader\) )?$([regex]::Escape($Name)): *(.*)$") { return $Matches[2].Trim() }
    }
    return ''
}

$xiaomi = Join-Path $Ordner 'xiaomi'
if ($xiaomi -notmatch '^[A-Za-z]:[A-Za-z0-9_.\\-]+$') { Stopp "Im Pfad $xiaomi sind Leerzeichen oder Sonderzeichen" }
if (-not (Test-Path -LiteralPath $Fastboot)) { Stopp "$Fastboot fehlt, zuerst vorbereiten.ps1 starten" }
$skript = Join-Path $xiaomi 'flash_all.bat'
if (-not (Test-Path -LiteralPath $skript)) { Stopp "$skript fehlt, zuerst vorbereiten.ps1 starten" }
if (Test-Path -LiteralPath (Join-Path $xiaomi 'images\anti_version.txt')) { Stopp 'Unerwartete Datei anti_version.txt im Paket' }
# Get-FileHash is missing when PowerShell 7 starts Windows PowerShell 5.1.
$rechner = [System.Security.Cryptography.SHA256]::Create()
if ([BitConverter]::ToString($rechner.ComputeHash([System.IO.File]::ReadAllBytes($skript))).Replace('-', '') -ne '637dcacd1f4baad34abd42796b5aae888b54314f5d118521436041e86da9c2b2') {
    Stopp 'flash_all.bat ist nicht die gepruefte Datei von Xiaomi'
}

$geraete = @((Fragen 'devices') -split "`n" | Where-Object { $_ -match '\sfastboot\s*$' })
if ($geraete.Count -eq 0) { Stopp 'Kein Tablet gefunden. Zeigt es FASTBOOT? Sonst fehlt der USB-Treiber' }
if ($geraete.Count -gt 1) { Stopp 'Mehr als ein Geraet angeschlossen, bitte nur das Tablet' }

$product = Wert 'product'; $unlocked = Wert 'unlocked'; $anti = Wert 'anti'; $slot = Wert 'current-slot'
Write-Host "product:      $product"
Write-Host "unlocked:     $unlocked"
Write-Host "anti:         $anti"
Write-Host "current-slot: $slot"
if ($product -cne 'nabu') { Stopp 'Das ist kein Xiaomi Pad 5 (nabu)' }
if ($unlocked -cne 'yes') { Stopp 'Der Bootloader ist nicht entsperrt' }
if ($anti -notmatch '^[0-9]{1,4}$') { Stopp 'Das Tablet nennt keinen Anti-Rollback-Stand' }
if ([int]$anti -gt $paketAnti) { Stopp "Der Anti-Rollback-Stand $anti ist hoeher als der des Pakets ($paketAnti)" }
# Some bootloaders write _a instead of a.
$slot = $slot -creplace '^_', ''
if ($slot -cnotmatch '^[ab]$') { Stopp 'Das Tablet nennt keinen aktiven Slot (a oder b)' }
if ($ErwarteterSlot -and $slot -cne $ErwarteterSlot) { Stopp "Aktiv ist Slot $slot statt $ErwarteterSlot" }
Write-Host ''
Write-Host 'In Ordnung. Es wurde nichts geaendert. Weiter erst nach der Freigabe.'
