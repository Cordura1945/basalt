# Laedt die Programme und das Xiaomi-Paket fuer die Installation und prueft alles. Aendert nichts am Tablet
# und nichts an Windows, alles bleibt im Ordner dieses Skripts.
#
# Liegen dort die Teile der signierten Testversion (testversion\*.part-*), setzt es sie zusammen und
# vergleicht sie mit testversion\SHA256SUMS. Kann nach einem Abbruch noch einmal gestartet werden.
#
# Aufruf: powershell -ExecutionPolicy Bypass -File vorbereiten.ps1
param([string]$Ordner = $PSScriptRoot, [string]$Curl = "$env:SystemRoot\System32\curl.exe",
    [string]$Tar = "$env:SystemRoot\System32\tar.exe", [int]$FreiGB = 20)  # nicht das tar von Git Bash, es kann kein ZIP
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$paket = 'nabu_eea_global_images_OS1.0.6.0.TKXEUXM_20240914.0000.00_13.0_eea_dd27c36677.tgz'
$paketMd5 = 'dd27c366778a5a305a2170af3551f428'

function Stopp([string]$Text) { [Console]::Error.WriteLine("FEHLER: $Text"); exit 1 }
function Laden([string]$Adresse, [string]$Datei) {
    & $Curl --fail --location --retry 5 --continue-at - --output "$Datei.partial" $Adresse
    if ($LASTEXITCODE -ne 0) { Stopp "$Adresse konnte nicht geladen werden, bitte noch einmal starten" }
    Move-Item -Force -LiteralPath "$Datei.partial" -Destination $Datei
}
function Entpacken([string]$Datei) {
    & $Tar -xf $Datei
    if ($LASTEXITCODE -ne 0) { Stopp "$Datei konnte nicht entpackt werden" }
}

Set-Location -LiteralPath $Ordner
$Ordner = (Get-Location).ProviderPath
$frei = [Math]::Floor((New-Object System.IO.DriveInfo ([System.IO.Path]::GetPathRoot($Ordner))).AvailableFreeSpace / 1GB)
if ($frei -lt $FreiGB -and -not (Test-Path 'xiaomi')) { Stopp "Nur $frei GB frei, es braucht $FreiGB GB" }

if (Test-Path 'testversion/SHA256SUMS') {
    Write-Host '== Testversion von BasaltOS'
    foreach ($zeile in Get-Content 'testversion/SHA256SUMS') {
        if ($zeile -notmatch '^([0-9a-f]{64}) [ *]([A-Za-z0-9_.-]+)$') { Stopp 'SHA256SUMS ist unlesbar' }
        $summe = $Matches[1]; $name = $Matches[2]; $datei = Join-Path (Join-Path $Ordner 'testversion') $name
        $teile = @(Get-ChildItem 'testversion' -Filter "$name.part-*" | Sort-Object Name)
        if (-not (Test-Path -LiteralPath $datei) -and $teile.Count -gt 0) {
            $aus = [System.IO.File]::Create("$datei.partial")
            try {
                foreach ($teil in $teile) {
                    $ein = [System.IO.File]::OpenRead($teil.FullName)
                    try { $ein.CopyTo($aus) } finally { $ein.Dispose() }
                }
            } finally { $aus.Dispose() }
            Move-Item -LiteralPath "$datei.partial" -Destination $datei
        }
        if (-not (Test-Path -LiteralPath $datei)) { Stopp "$name fehlt" }
        if ((Get-FileHash -LiteralPath $datei -Algorithm SHA256).Hash -ne $summe) { Stopp "$name ist beschaedigt" }
        $teile | Remove-Item
        Write-Host "in Ordnung: $name"
    }
}

Write-Host '== Platform-Tools von Google'
if (-not (Test-Path 'platform-tools/adb.exe') -or -not (Test-Path 'platform-tools/fastboot.exe')) {
    Laden 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' (Join-Path $Ordner 'platform-tools.zip')
    Entpacken 'platform-tools.zip'
}
foreach ($programm in 'adb.exe', 'fastboot.exe') {
    if (-not (Test-Path "platform-tools/$programm")) { Stopp "$programm fehlt" }
    if (Get-Command Get-AuthenticodeSignature -ErrorAction SilentlyContinue) {
        $signatur = Get-AuthenticodeSignature "platform-tools/$programm"
        Write-Host "$programm, Signatur: $($signatur.Status)"
    }
}

Write-Host '== Xiaomi-Paket 1.0.6.0 (4,4 GB)'
if (-not (Test-Path 'xiaomi/flash_all.bat')) {
    if (-not (Test-Path $paket)) { Laden "https://bn.d.miui.com/OS1.0.6.0.TKXEUXM/$paket" (Join-Path $Ordner $paket) }
    if ((Get-FileHash $paket -Algorithm MD5).Hash -ne $paketMd5) {
        Remove-Item $paket
        Stopp 'Das Xiaomi-Paket ist beschaedigt, bitte noch einmal starten'
    }
    if (Test-Path 'nabu_eea_global_images_OS1.0.6.0.TKXEUXM_13.0') { Remove-Item -Recurse 'nabu_eea_global_images_OS1.0.6.0.TKXEUXM_13.0' }
    Entpacken $paket
    # These would lock the bootloader again.
    Get-ChildItem -Recurse 'nabu_eea_global_images_OS1.0.6.0.TKXEUXM_13.0' -Filter 'flash_all_lock*' | Remove-Item
    if (-not (Test-Path 'nabu_eea_global_images_OS1.0.6.0.TKXEUXM_13.0/flash_all.bat')) { Stopp 'Im Xiaomi-Paket fehlt flash_all.bat' }
    if (Test-Path 'xiaomi') { Remove-Item -Recurse 'xiaomi' }
    Rename-Item 'nabu_eea_global_images_OS1.0.6.0.TKXEUXM_13.0' 'xiaomi'
}
$sperre = @(Get-ChildItem -Recurse 'xiaomi' -Include '*.bat', '*.sh' | Select-String -Pattern '(flashing|oem) +lock')
if ($sperre.Count -gt 0) { Stopp "Ein Skript wuerde den Bootloader sperren: $($sperre[0].Path)" }
Write-Host 'in Ordnung, kein Skript sperrt den Bootloader'
Write-Host ''
Write-Host 'Fertig. Am Tablet wurde nichts geaendert.'
