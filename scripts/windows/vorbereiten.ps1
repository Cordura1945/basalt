# Laedt die Programme und das Xiaomi-Paket fuer die Installation und prueft alles. Aendert nichts am Tablet
# und nichts an Windows, alles bleibt im Ordner dieses Skripts.
#
# Liegen dort die Teile der signierten Testversion (testversion\*.part-*), setzt es sie zusammen und
# vergleicht sie mit testversion\SHA256SUMS. Kann jederzeit noch einmal gestartet werden und prueft dann alles neu.
#
# Aufruf: powershell -ExecutionPolicy Bypass -File vorbereiten.ps1
param([string]$Ordner = $PSScriptRoot, [string]$Curl = "$env:SystemRoot\System32\curl.exe",
    [string]$Tar = "$env:SystemRoot\System32\tar.exe", [int]$FreiGB = 20, [string]$PaketMd5 = 'dd27c366778a5a305a2170af3551f428')  # nicht das tar von Git Bash, es kann kein ZIP
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$paket = 'nabu_eea_global_images_OS1.0.6.0.TKXEUXM_20240914.0000.00_13.0_eea_dd27c36677.tgz'

function Stopp([string]$Text) { [Console]::Error.WriteLine("FEHLER: $Text"); exit 1 }
# Get-FileHash is missing when PowerShell 7 starts Windows PowerShell 5.1.
function Hash([string]$Datei, [string]$Art) {
    $rechner = if ($Art -eq 'MD5') { [System.Security.Cryptography.MD5]::Create() } else { [System.Security.Cryptography.SHA256]::Create() }
    $strom = [System.IO.File]::OpenRead($Datei)
    try { return [BitConverter]::ToString($rechner.ComputeHash($strom)).Replace('-', '').ToLower() }
    finally { $strom.Dispose(); $rechner.Dispose() }
}
function Laden([string]$Adresse, [string]$Datei) {
    & $Curl --fail --location --retry 5 --continue-at - --output "$Datei.partial" $Adresse
    if ($LASTEXITCODE -ne 0) { Stopp "$Adresse konnte nicht geladen werden, bitte noch einmal starten" }
    Move-Item -Force -LiteralPath "$Datei.partial" -Destination $Datei
}
# Unpacks into a new directory, so that an interrupted attempt never looks complete.
function Entpacken([string]$Datei) {
    if (Test-Path 'entpacken') { Remove-Item -Recurse -Force 'entpacken' }
    [void](New-Item -ItemType Directory 'entpacken')
    & $Tar -xf $Datei -C 'entpacken'
    if ($LASTEXITCODE -ne 0) { Stopp "$Datei konnte nicht entpackt werden" }
}

Set-Location -LiteralPath $Ordner
$Ordner = (Get-Location).ProviderPath
$frei = [Math]::Floor((New-Object System.IO.DriveInfo ([System.IO.Path]::GetPathRoot($Ordner))).AvailableFreeSpace / 1GB)
if ($frei -lt $FreiGB -and -not (Test-Path 'xiaomi')) { Stopp "Nur $frei GB frei, es braucht $FreiGB GB" }

function Pruefen([string]$Datei, [string]$Summe) {
    return (Test-Path -LiteralPath $Datei) -and (Hash $Datei 'SHA256') -eq $Summe
}
$testversion = Test-Path 'testversion'
if ($testversion) {
    Write-Host '== Testversion von BasaltOS'
    if (-not (Test-Path 'testversion/SHA256SUMS')) { Stopp 'In der Testversion fehlt SHA256SUMS' }
    $dateien = @(foreach ($zeile in Get-Content 'testversion/SHA256SUMS') {
        if ($zeile -notmatch '^([0-9a-f]{64}) [ *]([A-Za-z0-9_.-]+)$') { Stopp 'SHA256SUMS ist unlesbar' }
        [pscustomobject]@{ Summe = $Matches[1]; Name = $Matches[2] }
    })
    # A list that was cut off would hide missing files.
    foreach ($noetig in 'dtbo.img', 'boot.img', 'vendor_boot.img', 'vbmeta.img', 'nabu-ota_update-*.zip') {
        if (@($dateien | Where-Object { $_.Name -like $noetig }).Count -ne 1) { Stopp "SHA256SUMS ist unvollstaendig, $noetig fehlt" }
    }
    foreach ($eintrag in $dateien) {
        $name = $eintrag.Name; $datei = Join-Path (Join-Path $Ordner 'testversion') $name
        $teile = @(Get-ChildItem 'testversion' -Filter "$name.part-*" | Sort-Object Name)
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
        $teile | Remove-Item
        Write-Host "in Ordnung: $name"
    }
}

Write-Host '== Platform-Tools von Google'
if (-not (Test-Path 'platform-tools/adb.exe') -or -not (Test-Path 'platform-tools/fastboot.exe')) {
    Laden 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' (Join-Path $Ordner 'platform-tools.zip')
    Entpacken 'platform-tools.zip'
    if (Test-Path 'platform-tools') { Remove-Item -Recurse -Force 'platform-tools' }
    Move-Item 'entpacken/platform-tools' 'platform-tools'
}
foreach ($programm in 'adb.exe', 'fastboot.exe') {
    if (-not (Test-Path "platform-tools/$programm")) { Stopp "$programm fehlt" }
    if (Get-Command Get-AuthenticodeSignature -ErrorAction SilentlyContinue) {
        $signatur = Get-AuthenticodeSignature "platform-tools/$programm"
        Write-Host "$programm, Signatur: $($signatur.Status)"
        if ($signatur.Status -eq 'HashMismatch') { Stopp "$programm ist veraendert, bitte den Ordner platform-tools loeschen" }
    }
}

Write-Host '== Xiaomi-Paket 1.0.6.0 (4,4 GB)'
# The checksums of the unpacked files, written after the package was checked. The files are compared at every
# start: a damaged image would go into the firmware of the tablet.
function Ist-Xiaomi-Gut {
    if (-not (Test-Path 'xiaomi/flash_all.bat') -or -not (Test-Path 'xiaomi.sha256')) { return $false }
    Write-Host 'Die entpackten Dateien werden geprueft, das dauert ein paar Minuten'
    foreach ($zeile in Get-Content 'xiaomi.sha256') {
        if (-not (Pruefen (Join-Path $Ordner $zeile.Substring(66)) $zeile.Substring(0, 64))) {
            Write-Host "Veraendert: $($zeile.Substring(66))"
            return $false
        }
    }
    return $true
}
if (-not (Ist-Xiaomi-Gut)) {
    if (-not (Test-Path $paket)) { Laden "https://bn.d.miui.com/OS1.0.6.0.TKXEUXM/$paket" (Join-Path $Ordner $paket) }
    if ((Hash (Join-Path $Ordner $paket) 'MD5') -ne $PaketMd5) {
        Remove-Item $paket
        Stopp 'Das Xiaomi-Paket ist beschaedigt, bitte noch einmal starten'
    }
    Entpacken $paket
    $neu = 'entpacken/nabu_eea_global_images_OS1.0.6.0.TKXEUXM_13.0'
    # These would lock the bootloader again.
    Get-ChildItem -Recurse $neu -Filter 'flash_all_lock*' | Remove-Item
    if (-not (Test-Path "$neu/flash_all.bat")) { Stopp 'Im Xiaomi-Paket fehlt flash_all.bat' }
    foreach ($alt in 'xiaomi.sha256', 'xiaomi') { if (Test-Path $alt) { Remove-Item -Recurse -Force $alt } }
    Move-Item $neu 'xiaomi'
    $summen = @(Get-ChildItem -Recurse 'xiaomi' | Where-Object { -not $_.PSIsContainer } | ForEach-Object {
        (Hash $_.FullName 'SHA256') + '  ' + $_.FullName.Substring($Ordner.TrimEnd('\', '/').Length + 1)
    })
    [System.IO.File]::WriteAllLines((Join-Path $Ordner 'xiaomi.sha256.partial'), [string[]]$summen)
    Move-Item 'xiaomi.sha256.partial' 'xiaomi.sha256'
}
if (Test-Path 'entpacken') { Remove-Item -Recurse -Force 'entpacken' }
$sperre = @(Get-ChildItem -Recurse 'xiaomi' -Include '*.bat', '*.sh' | Select-String -Pattern '(flashing|oem) +lock')
if ($sperre.Count -gt 0) { Stopp "Ein Skript wuerde den Bootloader sperren: $($sperre[0].Path)" }
Write-Host 'in Ordnung, kein Skript sperrt den Bootloader'
Write-Host ''
if ($testversion) {
    Write-Host 'Fertig, alles ist vollstaendig. Am Tablet wurde nichts geaendert.'
} else {
    Write-Host 'Programme und Xiaomi-Paket sind fertig. Die Testversion fehlt noch, danach bitte noch einmal starten.'
}
