#!/usr/bin/env python3
"""Tests the scripts for Windows with replaced programs: no tablet and no download.

Runs with PowerShell 7 on Linux and with Windows PowerShell 5.1, the version of Windows 10 and 11, on
Windows. Set POWERSHELL to choose the program.

Usage: python3 -m unittest tests/test_windows.py
"""
import hashlib
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WINDOWS = os.name == "nt"
POWERSHELL = os.environ.get("POWERSHELL") or shutil.which("powershell" if WINDOWS else "pwsh")

ADB = r'''
import atexit, hashlib, os, re, sys
from pathlib import Path
NODES = {"persist": b"sda1", "modemst1": b"sda2", "super": b"sda3", "userdata": b"sda4"}
case = os.environ["CASE"]
# Bytes that a text pipeline would change
data = {name: (bytes(range(256)) + b"\r\n\n\r\x00\xff\x1a" + name.encode()).ljust(4096, b"\xe4")
        for name in ("persist", "modemst1")}

def dd(command):
    if "count=6" in command:
        return b"\x01" * 24576
    if "count=5" in command:
        return b"\x02" * 20480
    if re.search("/dev/block/sda[26]", command):
        return b"\x06" * 4096
    name = re.search(r"by-name/(\S+)", command).group(1)
    if case == "file-disappears" and name == "modemst1" and mode == "exec-out":
        # As a virus scanner does
        target = Path(os.environ["LOG"]).with_name("file-disappears") / "persist.img"
        if target.exists():
            target.unlink()
    size = {"empty": 0, "short": 1024}.get(case, 4096) if name == "persist" else 4096
    return data[name][:size]

args = sys.argv[1:]
out = sys.stdout.buffer
if args in (["root"], ["wait-for-recovery"]):
    after_root = Path(os.environ["LOG"]).with_name(case + "-root")
    if args == ["root"]:
        after_root.touch()
        sys.exit(case == "root-code")
    sys.exit(case == "no-tablet" or case == "lost-after-root" and after_root.exists())
mode, command = args
# The data is right, only the exit code reports the problem.
for name, start in {"copy-code": "exec-out dd if=/dev/block/by-name/persist", "links-code": "shell ls -l /dev/block",
                    "kernel-code": "shell cat /proc", "disks-code": "shell ls /sys", "names-code": "shell ls /dev/block",
                    "sectors-code": "shell cat /sys", "size-code": "shell blockdev --getsize64 /dev/block/by-name/persist",
                    "device-code": "shell getprop", "id-code": "shell id"}.items():
    if case == name and " ".join(args).startswith(start):
        atexit.register(lambda: (out.flush(), os._exit(1)))
if case == "hash-code" and "by-name/persist" in command and command.endswith("sha256sum"):
    atexit.register(lambda: (out.flush(), os._exit(1)))
names = ["persist", "modemst1", "super", "userdata"]
if case == "no-persist":
    names.remove("persist")
if mode == "exec-out":
    out.write(dd(command))
elif command == "id -u":
    out.write(b"2000\r\n" if case == "no-root" else b"0\r\n")
elif command == "getprop ro.product.device":
    out.write(b"polaris\r\n" if case == "other-device" else b"nabu\r\n")
elif command == "ls -l /dev/block/by-name/":
    # Every name has its own partition. sda6 has no name, as when two disks use the same one.
    if case == "both-lists-shorter":
        names.remove("modemst1")
    if case == "file-disappears":
        Path(os.environ["LOG"]).write_text("list")
    out.write(b"total 0\r\n" + b"".join(b"lrwxrwxrwx 1 root root 15 2026-12-29 01:00 %s -> /dev/block/%s\r\n" % (n.encode(), NODES[n]) for n in names))
elif command == "ls /dev/block/by-name/":
    if case in ("shorter-list", "both-lists-shorter"):
        names.remove("modemst1")
    out.write("".join(n + "\r\n" for n in names).encode())
    sys.exit(case == "disconnected")
elif command == "cat /proc/partitions":
    rows = [b"%4d %8d %10d %s" % (8, i, size, name) for i, (name, size) in enumerate(
        [(b"sda", 1024), (b"sda1", 4), (b"sda2", 4), (b"sda3", 4), (b"sda4", 4), (b"sda6", 4), (b"sdb", 1024)])]
    if case == "cut-kernel-list":
        rows = rows[:2]
    if case == "cut-after-last-disk":
        # Only the partition without a name is missing, no other list shows that.
        rows = [row for row in rows if not row.endswith(b"sda6")]
    out.write(b"major minor  #blocks  name\r\n\r\n" + b"\r\n".join(rows) + b"\r\n")
    out.flush()
    sys.exit(case == "cut-after-last-disk")
elif command == "ls /sys/block":
    out.write(b"loop0\r\n" + (b"" if case == "no-disks" else b"sda\r\n" if case in ("one-disk", "lost-disks") else b"sda\r\nsdb\r\n"))
    sys.exit(case == "lost-disks")
elif command in ("cat /sys/block/sda/size", "cat /sys/block/sdb/size"):
    out.write(b"204\r\n" if case == "cut-size" else b"2048\r\n")
elif command.startswith("blockdev --getsize64 "):
    out.write(b"" if case == "no-size" else b"4096\r\n")
elif command.endswith(" | sha256sum"):
    out.write((b"0" * 64 if case == "changed" else hashlib.sha256(dd(command)).hexdigest().encode()) + b"  -\r\n")
else:
    sys.exit("unexpected: adb " + command)
'''

# Unpacks a directory instead of an archive. "broken-..." stops in the middle.
TAR = r'''
import os, shutil, sys
from pathlib import Path
archive = Path(sys.argv[2])
target = Path(sys.argv[4]) if len(sys.argv) > 4 else Path(".")
open(os.environ["LOG"], "a").write("tar " + archive.name + "\n")
source = Path(os.environ["ARCHIVES"]) / ("tools" if archive.suffix == ".zip" else "xiaomi")
files = sorted(p for p in source.rglob("*") if p.is_file())
broken = os.environ["CASE"] == "broken-tar"
for file in files[:-1] if broken else files:
    to = target / file.relative_to(source)
    to.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(file, to)
sys.exit(broken)
'''

CURL = r'''
import os, sys
open(os.environ["LOG"], "a").write("curl " + sys.argv[-1].rsplit("/", 1)[1] + "\n")
out = sys.argv[sys.argv.index("--output") + 1]
open(out, "wb").write(b"archive")
sys.exit(18 if os.environ["CASE"] == "broken-curl" else 0)
'''


@unittest.skipUnless(POWERSHELL, "needs PowerShell")
class PowerShell(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name).resolve()
        self.log = self.dir / "log"

    def program(self, path, source):
        path = self.dir / path
        path.parent.mkdir(parents=True, exist_ok=True)
        if WINDOWS:
            path.with_suffix(".py").write_text(source, encoding="utf-8")
            path = path.with_suffix(".cmd")
            path.write_text(f'@"{sys.executable}" "%~dpn0.py" %*\n')
        else:
            path.write_text(f"#!{sys.executable}\n{source}")
            path.chmod(0o755)
        return path

    def script(self, name, *args, case="good"):
        return subprocess.run(
            [POWERSHELL, "-NoProfile", "-NonInteractive", *(["-ExecutionPolicy", "Bypass"] if WINDOWS else []),
             "-File", ROOT / "scripts/windows" / name, *args],
            cwd=self.dir, capture_output=True, text=True, errors="replace", timeout=300,
            env={**os.environ, "CASE": case, "LOG": str(self.log), "ARCHIVES": str(self.dir / "archives"),
                 "DOTNET_SYSTEM_GLOBALIZATION_INVARIANT": "1", "POWERSHELL_TELEMETRY_OPTOUT": "1"})

    def assertWorked(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def assertFailed(self, result, message):
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(message, result.stdout + result.stderr)


class Backup(PowerShell):
    def backup(self, case="good", target="backup", adb=None):
        program = self.program("platform tools/adb", ADB)
        result = self.script("sichern.ps1", "-Ziel", self.dir / target, "-Adb", adb or program, case=case)
        self.assertNotIn("unexpected", result.stderr)
        self.saved = sorted(p.name for p in (self.dir / target).iterdir())
        return result

    def test_complete(self):
        self.assertWorked(self.backup())
        self.assertEqual(self.saved, ["COMPLETE", "SHA256SUMS", "gpt-backup-sda.img", "gpt-backup-sdb.img",
                                      "gpt-main-sda.img", "gpt-main-sdb.img", "modemst1.img", "partitions.txt",
                                      "persist.img", "proc-partitions.txt", "sda6.img"])
        data = (self.dir / "backup/persist.img").read_bytes()
        self.assertEqual(data, (bytes(range(256)) + b"\r\n\n\r\x00\xff\x1apersist").ljust(4096, b"\xe4"))
        for line in (self.dir / "backup/SHA256SUMS").read_text().splitlines():
            digest, name = line.split("  ")
            self.assertEqual(hashlib.sha256((self.dir / "backup" / name).read_bytes()).hexdigest(), digest)

    def test_bad_copies(self):
        for case in ("empty", "short", "changed", "no-size", "copy-code", "hash-code", "size-code"):
            with self.subTest(case):
                self.assertFailed(self.backup(case, case), "persist.img")
                self.assertNotIn("persist.img", self.saved)
                self.assertNotIn("COMPLETE", self.saved)

    def test_bad_lists(self):
        for case, message in {"disconnected": "Liste der Partitionen", "no-disks": "Liste der Speicher",
                              "lost-disks": "Liste der Speicher", "no-persist": "persist fehlt",
                              "shorter-list": "sind verschieden", "both-lists-shorter": "",
                              "one-disk": "Listen der Speicher", "cut-kernel-list": "Listen der Speicher",
                              "cut-size": "Groesse von sda", "file-disappears": "persist.img"}.items():
            with self.subTest(case):
                result = self.backup(case, case)
                if case == "both-lists-shorter":
                    # The kernel still knows the partition, it is saved without its name.
                    self.assertWorked(result)
                    self.assertIn("sda2.img", self.saved)
                    continue
                self.assertFailed(result, message)
                self.assertNotIn("COMPLETE", self.saved)

    def test_errors_with_right_data(self):
        for case, message in {"links-code": "Liste der Partitionen", "names-code": "Liste der Partitionen",
                              "kernel-code": "Liste des Kernels", "cut-after-last-disk": "Liste des Kernels",
                              "disks-code": "Liste der Speicher", "sectors-code": "Groesse von sda",
                              "device-code": "kein Xiaomi Pad 5", "id-code": "Kein Root-Zugriff"}.items():
            with self.subTest(case):
                self.assertFailed(self.backup(case, case), message)
                self.assertNotIn("COMPLETE", self.saved)

    def test_wrong_tablet(self):
        for case, message in {"other-device": "sondern: polaris", "no-root": "Kein Root-Zugriff",
                              "no-tablet": "findet das Tablet nicht",
                              "lost-after-root": "nicht wieder erschienen"}.items():
            with self.subTest(case):
                self.assertFailed(self.backup(case, case), message)
                self.assertEqual(self.saved, [])

    def test_exit_code_of_adb_root(self):
        # Only the user id counts, see no-root. adb root can also fail when the tablet has root already.
        self.assertWorked(self.backup("root-code"))
        self.assertIn("COMPLETE", self.saved)

    def test_earlier_backup_stays(self):
        self.assertWorked(self.backup())
        before = (self.dir / "backup/persist.img").read_bytes()
        self.assertFailed(self.backup("empty"), "gibt es schon")
        self.assertEqual((self.dir / "backup/persist.img").read_bytes(), before)

    def check(self, *args):
        before = {p: p.read_bytes() for p in self.dir.rglob("*") if p.is_file()}
        result = self.script("sicherung-pruefen.ps1", "-Ordner", self.dir / "backup", *args)
        self.assertEqual({p: p.read_bytes() for p in self.dir.rglob("*") if p.is_file()}, before)
        return result

    def test_check(self):
        self.assertWorked(self.backup())
        result = self.check()
        self.assertWorked(result)
        self.assertIn("Sicherung: 7 von 7 Dateien stimmen", result.stdout)
        self.assertIn("Die zweite Kopie fehlt noch", result.stdout)
        self.assertFailed(self.check("-Kopie", self.dir / "backup"), "derselbe Ordner")
        self.assertFailed(self.check("-Kopie", self.dir / "missing"), "missing fehlt")
        copy = self.dir / "second copy"
        shutil.copytree(self.dir / "backup", copy)
        result = self.check("-Kopie", copy)
        self.assertIn("Zweite Kopie: 7 von 7 Dateien stimmen", result.stdout)
        if WINDOWS:
            # The test has only one drive.
            self.assertFailed(result, "auf demselben Datentraeger")
            self.assertEqual(result.stderr.count("FEHLER"), 2)
        else:
            self.assertWorked(result)
        (copy / "modemst1.img").write_bytes(b"x" * 4096)
        self.assertFailed(self.check("-Kopie", copy), "Zweite Kopie: modemst1.img hat eine andere Pruefsumme")
        (copy / "modemst1.img").unlink()
        self.assertFailed(self.check("-Kopie", copy), "Zweite Kopie: modemst1.img fehlt")

    def test_check_finds_errors(self):
        self.assertWorked(self.backup())
        backup = self.dir / "backup"
        good = {p.name: p.read_bytes() for p in backup.iterdir()}
        digest = lambda data: hashlib.sha256(data).hexdigest().encode()
        sums = good["SHA256SUMS"]
        persist = digest(good["persist.img"])
        zeros, short = bytes(4096), good["persist.img"][:1024]
        for message, changes in {
                "COMPLETE fehlt": {"COMPLETE": None},
                "persist.img fehlt": {"persist.img": None},
                "andere Pruefsumme": {"sda6.img": b"y" * 4096},
                # Here the checksum fits, only the lists of the tablet show the error.
                "1024 statt 4096": {"persist.img": short, "SHA256SUMS": sums.replace(persist, digest(short))},
                "nur Nullen": {"persist.img": zeros, "SHA256SUMS": sums.replace(persist, digest(zeros))},
                "fehlt in SHA256SUMS": {"SHA256SUMS": b"".join(sums.splitlines(True)[:-1])},
                "SHA256SUMS ist unlesbar": {"SHA256SUMS": sums + b"x\n"},
                "unfertig": {"boot.img.partial": b""}}.items():
            with self.subTest(message):
                for name, data in changes.items():
                    if data is None:
                        (backup / name).unlink()
                    else:
                        (backup / name).write_bytes(data)
                self.assertFailed(self.check(), message)
                for name in changes:
                    (backup / name).unlink(missing_ok=True)
                for name, data in good.items():
                    (backup / name).write_bytes(data)

    def test_relative_path_of_adb(self):
        self.assertWorked(self.backup(adb="platform tools/adb" + (".cmd" if WINDOWS else "")))


class Prepare(PowerShell):
    PACKAGE = "nabu_eea_global_images_OS1.0.6.0.TKXEUXM_13.0"

    def setUp(self):
        super().setUp()
        self.folder = self.dir / "BasaltOS"
        self.folder.mkdir()
        works = "import sys\n"
        for name in ("adb", "fastboot"):
            path = self.program(f"archives/tools/platform-tools/{name}.exe", works)
            # Windows starts no scripts named .exe, any small program is enough.
            if WINDOWS:
                path.unlink()
                path.with_suffix(".py").unlink()
                shutil.copy(Path(os.environ["SystemRoot"]) / "System32/whoami.exe", path.with_suffix(".exe"))
        self.write("archives/tools/platform-tools/z.dll", b"dll")
        self.write(f"archives/xiaomi/{self.PACKAGE}/flash_all.bat", b"fastboot flash x\r\n")
        self.write(f"archives/xiaomi/{self.PACKAGE}/flash_all_lock.bat", b"fastboot flashing lock\r\n")
        self.write(f"archives/xiaomi/{self.PACKAGE}/images/xbl.img", b"firmware")

    def write(self, path, data):
        path = self.dir / path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def prepare(self, case="good"):
        return self.script("vorbereiten.ps1", "-Ordner", self.folder, "-Curl", self.program("curl", CURL),
                           "-Tar", self.program("tar", TAR), "-FreiGB", "0",
                           "-PaketMd5", hashlib.md5(b"archive").hexdigest(), case=case)

    def add_version(self, parts=(b"0123", b"4567", b"89")):
        """Files like those of a signed build, the large one in parts"""
        content = {"boot.img": b"0123456789", "nabu-ota_update-2026122901.zip": b"ota", "dtbo.img": b"dtbo",
                   "vendor_boot.img": b"vendor_boot", "vbmeta.img": b"vbmeta"}
        for name, data in content.items():
            if name == "boot.img":
                for i, part in enumerate(parts):
                    self.write(f"BasaltOS/testversion/{name}.part-{i:02d}", part)
            else:
                self.write(f"BasaltOS/testversion/{name}", data)
        return self.write("BasaltOS/testversion/SHA256SUMS", "".join(
            f"{hashlib.sha256(d).hexdigest()}  {n}\n" for n, d in content.items()).encode())

    def test_everything(self):
        self.add_version()
        self.assertWorked(self.prepare())
        image = self.folder / "testversion/boot.img"
        self.assertEqual(image.read_bytes(), b"0123456789")
        self.assertEqual(list(self.folder.glob("testversion/*.part*")), [])
        self.assertEqual(list(self.folder.rglob("flash_all_lock*")), [])
        self.assertTrue((self.folder / "xiaomi/images/xbl.img").exists())
        log = self.log.read_text()
        self.assertWorked(self.prepare())
        self.assertEqual(self.log.read_text(), log, "loaded or unpacked again")

    def test_without_test_version(self):
        result = self.prepare()
        self.assertWorked(result)
        self.assertIn("Testversion fehlt noch", result.stdout)

    def test_bad_part_can_be_replaced(self):
        self.add_version(parts=(b"0123", b"45", b"89"))
        self.assertFailed(self.prepare(), "boot.img")
        self.assertFalse((self.folder / "testversion/boot.img").exists())
        self.write("BasaltOS/testversion/boot.img.part-01", b"4567")
        self.assertWorked(self.prepare())

    def test_incomplete_checksum_list(self):
        sums = self.add_version()
        complete = sums.read_bytes()
        for data in (b"", complete.splitlines(True)[2], *(complete.replace(line, b"") for line in complete.splitlines(True))):
            with self.subTest(data):
                sums.write_bytes(data)
                self.assertFailed(self.prepare(), "SHA256SUMS")
        sums.unlink()
        self.assertFailed(self.prepare(), "SHA256SUMS")

    def test_changed_test_version(self):
        self.add_version()
        self.assertWorked(self.prepare())
        self.write("BasaltOS/testversion/nabu-ota_update-2026122901.zip", b"otb")
        self.assertFailed(self.prepare(), "nabu-ota_update-2026122901.zip ist beschaedigt")

    def test_interrupted_unpacking(self):
        self.assertFailed(self.prepare("broken-tar"), "entpackt")
        self.assertFalse((self.folder / "platform-tools").exists())
        self.assertWorked(self.prepare())
        self.assertTrue((self.folder / "platform-tools/z.dll").exists())

    def test_interrupted_download(self):
        self.assertFailed(self.prepare("broken-curl"), "nicht geladen")
        self.assertFalse((self.folder / "platform-tools.zip").exists())
        self.assertWorked(self.prepare())

    def test_changed_firmware_is_unpacked_again(self):
        self.assertWorked(self.prepare())
        image = self.folder / "xiaomi/images/xbl.img"
        for change in (lambda: image.write_bytes(b"firmwarX"), image.unlink):
            change()
            self.assertWorked(self.prepare())
            self.assertEqual(image.read_bytes(), b"firmware")

    def test_lock_command(self):
        self.write(f"archives/xiaomi/{self.PACKAGE}/flash_all.sh", b"fastboot oem lock\n")
        self.assertFailed(self.prepare(), "sperren")


@unittest.skipUnless(POWERSHELL, "needs PowerShell")
class JoinTest(unittest.TestCase):
    """zusammensetzen.ps1 joins the parts of a signed version"""

    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="basalt join ")
        self.addCleanup(directory.cleanup)
        self.version = Path(directory.name) / "neue-version"
        self.version.mkdir()
        names = ["boot.img", "dtbo.img", "vendor_boot.img", "vbmeta.img", "nabu-ota_update-2027010100.zip"]
        self.files = {name: (bytes(range(256)) + b"\r\n\x1a" + name.encode()) * 40 for name in names}
        self.parts()
        self.sums("".join(f"{hashlib.sha256(data).hexdigest()}  {name}\n" for name, data in self.files.items()))

    def parts(self):
        for name, data in self.files.items():
            for number in range(0, len(data), 1000):
                (self.version / f"{name}.part-{number // 1000:03}").write_bytes(data[number:number + 1000])

    def sums(self, text):
        (self.version / "SHA256SUMS").write_bytes(text.encode())

    def run_script(self, success, message, *args):
        result = subprocess.run([POWERSHELL, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                                 str(ROOT / "scripts/windows/zusammensetzen.ps1"), str(self.version), *args],
                                capture_output=True, timeout=120)
        output = (result.stdout + result.stderr).decode(errors="replace")
        self.assertEqual(result.returncode == 0, success, output)
        self.assertIn(message, output)

    def test_join_and_repeat(self):
        for _ in range(2):
            self.run_script(True, "Fertig")
            self.assertEqual({p.name: p.read_bytes() for p in self.version.iterdir() if p.name != "SHA256SUMS"}, self.files)

    def test_missing_part(self):
        (self.version / "boot.img.part-003").unlink()
        self.run_script(False, "Die Teile von boot.img sind unvollstaendig")
        self.assertFalse((self.version / "boot.img").exists())
        # The rest can be copied again
        self.parts()
        self.run_script(True, "Fertig")

    def test_damaged_file(self):
        self.run_script(True, "Fertig")
        (self.version / "vbmeta.img").write_bytes(b"other")
        self.run_script(False, "vbmeta.img ist beschaedigt")

    def test_list_cut_off(self):
        self.sums((self.version / "SHA256SUMS").read_text().splitlines()[0] + "\n")
        self.run_script(False, "SHA256SUMS ist unvollstaendig")

    def test_start_files(self):
        lines = (self.version / "SHA256SUMS").read_text().splitlines(True)
        self.sums("".join(lines[:4]))
        self.run_script(False, "nabu-ota_update-*.zip fehlt")
        self.run_script(True, "die Startdateien sind vollstaendig", "-NurStartdateien")
        self.assertEqual((self.version / "boot.img").read_bytes(), self.files["boot.img"])
        self.sums("".join(lines[1:4]))
        self.run_script(False, "boot.img fehlt", "-NurStartdateien")


class LastBoot(PowerShell):
    """startprotokoll.ps1 with a recorded kind of bug report."""

    def report(self, lines, name="bugreport-nabu.txt"):
        path = self.dir / "fixture.zip"
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr(name, "\n".join(
                ["------ SYSTEM LOG (logcat) ------", "secret 1234567", *lines, "------ UPTIME ------", "later"]))
        return path

    def run_script(self, lines, state="device"):
        adb = self.program("adb", f"""import shutil, sys
a = sys.argv[1:]
if a == ['get-state']: print({state!r})
elif a == ['get-serialno']: print('abc123ef')
elif a[0] == 'bugreport': shutil.copy({str(self.report(lines))!r}, a[1]); print('x', file=sys.stderr)
else: sys.exit(1)
""")
        return self.script("startprotokoll.ps1", "-Ordner", self.dir / "log-folder", "-Adb", adb)

    def test_extracts_and_redacts(self):
        result = self.run_script([
            "------ LAST KMSG (/sys/fs/pstore/console-ramoops-0: 2026-01-01) ------",
            "[    0.000000] Linux version 4.14.357 (basalt@basalt)",
            "[    0.000000] Kernel command line: androidboot.slot_suffix=_a androidboot.serialno=abc123ef "
            "androidboot.cpuid=0x77aa55 androidboot.secret=zzz99 loop.max_part=7",
            "[    1.000000] usb: abc123ef SerialNumber: abc123ef", "[    1.100000] wlan 0a:1b:2c:3d:4e:5f",
            "[    2.000000] last line"])
        self.assertWorked(result)
        self.assertIn("vom BasaltOS-Kernel ist gespeichert", result.stdout)
        text = (self.dir / "log-folder/letzter-start.txt").read_text()
        for secret in ("abc123ef", "77aa55", "zzz99", "0a:1b", "1234567", "later"):
            self.assertNotIn(secret, text + result.stdout)
        for wanted in ("androidboot.slot_suffix=_a", "loop.max_part=7", "last line"):
            self.assertIn(wanted, text)

    def test_other_kernel(self):
        result = self.run_script(["------ LAST KMSG (x) ------", *["[ 0.0] Linux version 4.14.180 (builder)"] * 6])
        self.assertWorked(result)
        self.assertIn("nicht vom BasaltOS-Kernel", result.stdout)

    def test_errors(self):
        self.assertFailed(self.run_script([]), "kein Protokoll")
        self.assertFailed(self.run_script([], state="unauthorized"), "meldet sich nicht")


if __name__ == "__main__":
    unittest.main()
