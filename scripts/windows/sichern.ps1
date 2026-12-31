# Speichert die Partitionen des Tablets, bevor BasaltOS installiert wird. Liest nur vom Tablet.
# Dasselbe wie backup-partitions.sh, aber ohne Ubuntu.
#
# Das Tablet muss die Recovery der Testversion (userdebug) zeigen. userdata und super fehlen: userdata ist
# verschluesselt, super steckt in jedem Systemabbild. Jede Kopie wird mit Groesse und Pruefsumme verglichen.
# Die Datei COMPLETE gibt es nur, wenn nichts fehlt. Die Kopien enthalten Schluessel und Seriennummern des
# Tablets und gehoeren nicht ins Internet.
#
# Aufruf: powershell -ExecutionPolicy Bypass -File sichern.ps1 [-Ziel <neuer Ordner>] [-Adb <Pfad zu adb.exe>]
param(
    [string]$Ziel = (Join-Path $PSScriptRoot 'tablet-sicherung'),
    [string]$Adb = (Join-Path $PSScriptRoot 'platform-tools\adb.exe')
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

# The bytes go directly into the file. The pipeline of PowerShell would change them.
function Adb-Datei([string]$Argumente, [string]$Datei) {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $Adb
    $info.Arguments = $Argumente
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $prozess = [System.Diagnostics.Process]::Start($info)
    $strom = [System.IO.File]::Create($Datei)
    try { $prozess.StandardOutput.BaseStream.CopyTo($strom) } finally { $strom.Dispose() }
    $prozess.WaitForExit()
    return $prozess.ExitCode
}
function Adb-Text([string]$Argumente) {
    $datei = [System.IO.Path]::GetTempFileName()
    try {
        $code = Adb-Datei $Argumente $datei
        $text = [System.IO.File]::ReadAllText($datei) -replace "`r", ''
    } finally { Remove-Item -LiteralPath $datei }
    return [pscustomobject]@{ Code = $code; Text = $text.Trim() }
}
# For lists that the backup depends on: a lost connection must not look like a short list.
function Adb-Liste([string]$Argumente, [string]$Was) {
    $antwort = Adb-Text $Argumente
    if ($antwort.Code -ne 0 -or -not $antwort.Text) { Stopp "$Was ist leer oder unvollstaendig" }
    return $antwort.Text
}
function Zeilen([string]$Text) { return @($Text -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }

if (-not (Test-Path -LiteralPath $Adb)) { Stopp "$Adb fehlt, zuerst vorbereiten.ps1 starten" }
if (Test-Path -LiteralPath $Ziel) { Stopp "$Ziel gibt es schon, bitte zuerst umbenennen" }
$Ziel = (New-Item -ItemType Directory -Path $Ziel).FullName

# adb root needs a connected tablet and disconnects it for a moment. The result shows in the user id below.
Write-Host 'Warte auf das Tablet in der Recovery ...'
if ((Adb-Text 'wait-for-recovery').Code -ne 0) { Stopp 'adb findet das Tablet nicht. Ist nur ein Geraet angeschlossen?' }
[void](Adb-Text 'root')
if ((Adb-Text 'wait-for-recovery').Code -ne 0) { Stopp 'Das Tablet ist nach adb root nicht wieder erschienen' }
$antwort = Adb-Text 'shell "id -u"'
if ($antwort.Code -ne 0 -or $antwort.Text -cne '0') { Stopp 'Kein Root-Zugriff. Zeigt das Tablet die Recovery der Testversion?' }

$antwort = Adb-Text 'shell "getprop ro.product.device"'
if ($antwort.Code -ne 0 -or $antwort.Text -cne 'nabu') { Stopp "Das ist kein Xiaomi Pad 5 (nabu), sondern: $($antwort.Text)" }

$fehlt = New-Object System.Collections.Generic.List[string]
$summen = New-Object System.Collections.Generic.List[string]
function Sichern([string]$Name, [string]$Groesse, [string]$Befehl) {
    $datei = Join-Path $Ziel "$Name.partial"
    # exec-out hides errors of the command on the tablet, but not those of the connection.
    $code = Adb-Datei "exec-out `"$Befehl`"" $datei
    $ist = (Get-Item -LiteralPath $datei).Length
    $summe = Hash $datei
    $antwort = Adb-Text "shell `"$Befehl | sha256sum`""
    $soll = ($antwort.Text -split ' ')[0]
    # The same read error happens twice, so equal checksums alone prove nothing. The exit code of the pipe is that
    # of sha256sum: when dd fails, only the size shows it.
    if ($code -ne 0 -or $antwort.Code -ne 0 -or $Groesse -notmatch '^[1-9][0-9]*$' -or "$ist" -ne $Groesse -or $summe -ne $soll) {
        [Console]::Error.WriteLine("FEHLER: $Name wurde nicht richtig kopiert ($ist von $Groesse Bytes)")
        $fehlt.Add($Name)
        return
    }
    Move-Item -LiteralPath $datei -Destination (Join-Path $Ziel $Name)
    $summen.Add("$summe  $Name")
    Write-Host "gesichert: $Name ($ist Bytes)"
}

$liste = Adb-Liste 'shell "ls -l /dev/block/by-name/"' 'Die Liste der Partitionen'
[System.IO.File]::WriteAllText((Join-Path $Ziel 'partitions.txt'), $liste + "`n")
[System.IO.File]::WriteAllText((Join-Path $Ziel 'proc-partitions.txt'), (Adb-Liste 'shell "cat /proc/partitions"' 'Die Liste des Kernels') + "`n")
$platten = @(Zeilen (Adb-Liste 'shell "ls /sys/block"' 'Die Liste der Speicher') | Where-Object { $_ -cmatch '^sd[a-z]$' })
if ($platten.Count -eq 0) { Stopp 'Die Liste der Speicher ist leer oder unvollstaendig' }
$namen = @(Zeilen (Adb-Liste 'shell "ls /dev/block/by-name/"' 'Die Liste der Partitionen'))
# Both lists come from the same directory, a difference means that one of them was cut off.
$andere = @(Zeilen $liste | ForEach-Object { if ($_ -match '(^|.* )([^ ]+) -> ') { $Matches[2] } })
if ((($namen | Sort-Object) -join ' ') -cne (($andere | Sort-Object) -join ' ')) {
    Stopp 'Zwei Listen der Partitionen sind verschieden, bitte neu starten'
}
# Contains the calibration of this tablet and exists nowhere else.
if ($namen -cnotcontains 'persist') { Stopp 'Die Partition persist fehlt in der Liste' }

# The kernel has its own list, it doesn't depend on the names. Size in blocks of 1024 bytes.
$kern = @{}
foreach ($zeile in Zeilen (Get-Content -Raw (Join-Path $Ziel 'proc-partitions.txt'))) {
    if ($zeile -cmatch '^[0-9]+ +[0-9]+ +([0-9]+) +(sd[a-z][0-9]*)$') { $kern[$Matches[2]] = [long]$Matches[1] }
}
$kernPlatten = @($kern.Keys | Where-Object { $_ -cmatch '^sd[a-z]$' })
if ((($platten | Sort-Object) -join ' ') -cne (($kernPlatten | Sort-Object) -join ' ')) {
    Stopp 'Zwei Listen der Speicher sind verschieden, bitte neu starten'
}
$benannt = @(Zeilen $liste | ForEach-Object { if ($_ -cmatch ' -> (.*/)?(sd[a-z][0-9]+)$') { $Matches[2] } })
foreach ($knoten in $benannt) {
    if (-not $kern.ContainsKey($knoten)) { Stopp 'Die Listen der Speicher und der Partitionen passen nicht zusammen, bitte neu starten' }
}
# Several disks can use the same name, then only one of these partitions has a link.
$unbenannt = @($kern.Keys | Where-Object { $_ -cmatch '[0-9]$' -and $benannt -cnotcontains $_ } | Sort-Object)

# Partition tables: the first 6 and the last 5 blocks of 4096 bytes of every disk
foreach ($platte in $platten) {
    $antwort = Adb-Text "shell `"cat /sys/block/$platte/size`""
    $sektoren = $antwort.Text
    if ($antwort.Code -ne 0 -or $sektoren -notmatch '^[1-9][0-9]*$' -or [long]$sektoren -lt 88 -or [long]$sektoren -ne 2 * $kern[$platte]) { Stopp "Unbekannte Groesse von $platte" }
    $ende = [long][Math]::Floor([long]$sektoren / 8) - 5
    Sichern "gpt-main-$platte.img" '24576' "dd if=/dev/block/$platte bs=4096 count=6 2>/dev/null"
    Sichern "gpt-backup-$platte.img" '20480' "dd if=/dev/block/$platte bs=4096 skip=$ende count=5 2>/dev/null"
}
foreach ($name in $namen) {
    if ($name -cmatch '^(userdata|super|sd[a-z]|mmcblk.*|loop.*|dm-.*|zram.*)$') { continue }
    $antwort = Adb-Text "shell `"blockdev --getsize64 /dev/block/by-name/$name`""
    $groesse = if ($antwort.Code -eq 0) { $antwort.Text } else { '' }
    Sichern "$name.img" $groesse "dd if=/dev/block/by-name/$name bs=1048576 2>/dev/null"
}
foreach ($knoten in $unbenannt) {
    Sichern "$knoten.img" "$(1024 * $kern[$knoten])" "dd if=/dev/block/$knoten bs=1048576 2>/dev/null"
}
[System.IO.File]::WriteAllText((Join-Path $Ziel 'SHA256SUMS'), ($summen -join "`n") + "`n")
if ($fehlt.Count -gt 0) {
    Stopp "DIE SICHERUNG IST UNVOLLSTAENDIG, nicht mit der Installation weitermachen. Es fehlen: $($fehlt -join ', ')"
}
# A virus scanner or a full disk can still damage a file after it was checked.
Write-Host 'Alle Kopien werden noch einmal gelesen ...'
foreach ($zeile in $summen) {
    $name = $zeile.Substring(66); $datei = Join-Path $Ziel $name
    if (-not (Test-Path -LiteralPath $datei) -or (Hash $datei) -ne $zeile.Substring(0, 64)) {
        Stopp "$name hat sich nach dem Kopieren veraendert oder fehlt, nicht mit der Installation weitermachen"
    }
}
[System.IO.File]::WriteAllText((Join-Path $Ziel 'COMPLETE'), '')
Write-Host "Fertig: $Ziel"
Write-Host 'Kopiere den Ordner auf einen zweiten, eigenen Datentraeger.'
