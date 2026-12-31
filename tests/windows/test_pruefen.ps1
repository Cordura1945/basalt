# Tests pruefen.ps1 with a stand-in for fastboot.exe. Never talks to a tablet.
$ErrorActionPreference = 'Stop'
$basis = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { [System.IO.Path]::GetTempPath() }
$ordner = Join-Path $basis ('pruefen-test-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory $ordner, (Join-Path $ordner 'xiaomi\images'), (Join-Path $ordner 'platform-tools'))
Add-Type -OutputType ConsoleApplication -OutputAssembly (Join-Path $ordner 'platform-tools\fastboot.exe') -TypeDefinition @'
using System;
class Fastboot {
    static int Main(string[] args) {
        string fall = Environment.GetEnvironmentVariable("FASTBOOT_CASE");
        string all = string.Join(" ", args);
        if (all == "devices") {
            if (fall != "no-device") Console.Write("abc123\t fastboot\r\n");
            if (fall == "two-devices") Console.Write("def456\t fastboot\r\n");
            return fall == "devices-code" ? 1 : 0;
        }
        if (args.Length != 2 || args[0] != "getvar") { Console.Error.WriteLine("unexpected: " + all); return 97; }
        if (fall == "hangs") System.Threading.Thread.Sleep(60000);
        string value = "";
        if (args[1] == "product") value = fall == "other-product" ? "nabu2" : "nabu";
        if (args[1] == "unlocked") value = fall == "locked" ? "no" : "yes";
        if (args[1] == "anti") {
            if (fall == "anti-fails") { Console.Error.Write("getvar:anti FAILED (remote: 'GetVar Variable Not found')\r\n"); return 1; }
            value = fall == "anti-empty" ? "" : fall == "anti-higher" ? "2" : fall == "anti-lower" ? "0" : "1";
        }
        if (args[1] == "current-slot") value = fall == "slot-empty" ? "" : fall == "slot-invalid" ? "c" : fall == "slot-b" ? "b" : fall == "slot-underscore" ? "_a" : "a";
        Console.Error.Write(args[1] + ": " + value + "\r\nFinished. Total time: 0.001s\r\n");
        // The value is right, only the exit code reports the problem.
        return fall == args[1] + "-code" ? 1 : 0;
    }
}
'@
$skript = Join-Path $ordner 'pruefen.ps1'
$bat = Join-Path $ordner 'xiaomi\flash_all.bat'
Set-Content $bat 'stand-in'
# The file of Xiaomi isn't part of the repository.
$quelle = Get-Content -Raw (Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'scripts\windows\pruefen.ps1')
$quelle = $quelle.Replace('637dcacd1f4baad34abd42796b5aae888b54314f5d118521436041e86da9c2b2', (Get-FileHash $bat -Algorithm SHA256).Hash)
Set-Content $skript $quelle

$powershell = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$fehler = 0
function Pruefen([string]$Name, [bool]$Soll, [string]$Datei, [string[]]$Mehr = @()) {
    $env:FASTBOOT_CASE = $Name
    $ErrorActionPreference = 'Continue'
    $ausgabe = & $powershell -NoProfile -ExecutionPolicy Bypass -File $Datei @Mehr 2>&1 | Out-String
    $code = $LASTEXITCODE
    $ist = $code -eq 0 -and $ausgabe.Contains('In Ordnung')
    # Every refusal has to be a deliberate one, not a crash of the script.
    if ($ist -eq $Soll -and ($Soll -or $ausgabe.Contains('STOPP:'))) { Write-Host "ok: $Name" }
    else { $script:fehler++; Write-Host "FAILED: $Name (exit code $code)"; Write-Host $ausgabe }
}
foreach ($fall in 'good', 'anti-lower', 'slot-b', 'slot-underscore') { Pruefen $fall $true $skript }
foreach ($fall in 'no-device', 'two-devices', 'other-product', 'locked', 'anti-fails', 'anti-empty', 'anti-higher', 'hangs',
    'slot-empty', 'slot-invalid', 'devices-code', 'product-code', 'unlocked-code', 'anti-code', 'current-slot-code') {
    Pruefen $fall $false $skript
}
# Before the test version is written
Pruefen 'good' $true $skript '-ErwarteterSlot', 'a'
Pruefen 'slot-b' $false $skript '-ErwarteterSlot', 'a'
$leer = Join-Path $ordner 'mit Leerzeichen'
[void](New-Item -ItemType Directory $leer)
Copy-Item -Recurse (Join-Path $ordner 'xiaomi'), (Join-Path $ordner 'platform-tools'), $skript $leer
Pruefen 'path-with-space' $false (Join-Path $leer 'pruefen.ps1')
Add-Content $bat 'changed'
Pruefen 'changed-file' $false $skript
Remove-Item -Recurse -Force $ordner
if ($fehler -gt 0) { exit 1 }
exit 0  # not the exit code of the last case
