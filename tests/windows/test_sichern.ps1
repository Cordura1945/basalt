# Tests sichern.ps1 with a stand-in for adb.exe, under the Windows PowerShell that is part of Windows.
# Never talks to a tablet.
$ErrorActionPreference = 'Stop'
$skript = Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'scripts\windows\sichern.ps1'
$ordner = Join-Path ([System.IO.Path]::GetTempPath()) ('sichern-test-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory $ordner)
$adb = Join-Path $ordner 'adb.exe'
Add-Type -OutputType ConsoleApplication -OutputAssembly $adb -TypeDefinition @'
using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;
class Adb {
    static string fall = Environment.GetEnvironmentVariable("ADB_CASE");
    // Every byte value occurs, also the ones that a text mode would change.
    static byte[] Data(string command) {
        int size = command.Contains("count=6") ? 24576 : command.Contains("count=5") ? 20480 : 5000001;
        if (command.Contains("by-name/persist")) {
            if (fall == "empty") size = 0;
            if (fall == "short") size = 1024;
        }
        byte[] data = new byte[size];
        new Random(command.Contains("persist") ? 1 : 2).NextBytes(data);
        return data;
    }
    static int Main(string[] args) {
        string all = string.Join(" ", args);
        Stream o = Console.OpenStandardOutput();
        if (all.StartsWith("exec-out dd ")) {
            byte[] data = Data(all);
            o.Write(data, 0, data.Length);
            return 0;
        }
        string text;
        if (all == "root" || all == "wait-for-recovery") text = "";
        else if (all == "shell id -u") text = fall == "no-root" ? "2000\n" : "0\n";
        else if (all == "shell ls -l /dev/block/by-name/") {
            text = "total 0\n";
            foreach (string name in new string[] { "persist", "modemst1", "super", "userdata" })
                if (fall != "no-persist" || name != "persist")
                    text += "lrwxrwxrwx 1 root root 15 2026-12-29 01:00 " + name + " -> /dev/block/sda1\r\n";
        }
        else if (all == "shell cat /proc/partitions") text = "8 1 4 sda1\n";
        else if (all == "shell ls /sys/block") text = fall == "no-disks" ? "" : "loop0\r\nsda\r\n";
        else if (all == "shell cat /sys/block/sda/size") text = "2048\n";
        else if (all == "shell ls /dev/block/by-name/") {
            if (fall == "disconnected") return 1;
            text = (fall == "no-persist" ? "" : "persist\n") + (fall == "shorter-list" ? "" : "modemst1\r\n") + "super\r\nuserdata\r\n";
        }
        else if (all.StartsWith("shell blockdev --getsize64 ")) text = fall == "no-size" ? "" : "5000001\r\n";
        else if (all.StartsWith("shell dd ") && all.EndsWith(" | sha256sum")) {
            byte[] sum = SHA256.Create().ComputeHash(Data(all));
            text = fall == "changed" ? "0  -\n" : BitConverter.ToString(sum).Replace("-", "").ToLower() + "  -\n";
        }
        else { Console.Error.WriteLine("unexpected: adb " + all); return 97; }
        byte[] bytes = Encoding.ASCII.GetBytes(text);
        o.Write(bytes, 0, bytes.Length);
        return 0;
    }
}
'@

$powershell = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$fehler = 0
foreach ($fall in 'good', 'empty', 'short', 'changed', 'no-size', 'no-root', 'no-disks', 'no-persist', 'shorter-list', 'disconnected') {
    $env:ADB_CASE = $fall
    $ziel = Join-Path $ordner $fall
    # The errors of the script are expected, they must not end this test.
    $ErrorActionPreference = 'Continue'
    $ausgabe = & $powershell -NoProfile -ExecutionPolicy Bypass -File $skript -Ziel $ziel -Adb $adb 2>&1 | Out-String
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $fertig = Test-Path (Join-Path $ziel 'COMPLETE')
    $gut = if ($fall -eq 'good') { $code -eq 0 -and $fertig } else { $code -ne 0 -and -not $fertig }
    if ($fall -eq 'good' -and $gut) {
        $zeilen = @(Get-Content (Join-Path $ziel 'SHA256SUMS'))
        $gut = $zeilen.Count -eq 4 -and (Get-Item (Join-Path $ziel 'persist.img')).Length -eq 5000001
        foreach ($zeile in $zeilen) {
            $summe, $name = $zeile -split '  '
            if ((Get-FileHash (Join-Path $ziel $name) -Algorithm SHA256).Hash -ne $summe) { $gut = $false }
        }
        if (Test-Path (Join-Path $ziel 'userdata.img')) { $gut = $false }
    }
    if ($gut) { Write-Host "ok: $fall" } else { $fehler++; Write-Host "FAILED: $fall (exit code $code)"; Write-Host $ausgabe }
}
Remove-Item -Recurse $ordner
if ($fehler -gt 0) { exit 1 }
exit 0  # not the exit code of the last case
