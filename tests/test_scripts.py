#!/usr/bin/env python3
"""Tests backup-partitions.sh, build.sh, release.sh, sign-on-pc.sh, azure-start.sh and the upload with replaced programs.

No tablet, Azure account or source tree is needed: adb, az, curl and the Android build are small
scripts here. That proves the logic of our scripts, not that the real programs behave the same way.
The cases come from a review by ChatGPT (December 2026).

Usage: python3 -m unittest tests/test_scripts.py
"""
import hashlib
import os
import subprocess
import tempfile
import time
import unittest
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
START = "2026-12-29 01:00:00"

ADB = r"""
stream() {
    case $1 in
    *count=6*) head -c 24576 /dev/zero ;;
    *count=5*) head -c 20480 /dev/zero ;;
    *by-name/persist*)
        case $CASE in
        empty) ;;
        short) head -c 1024 /dev/zero ;;
        *) head -c 4096 /dev/zero ;;
        esac ;;
    *) head -c 4096 /dev/zero ;;
    esac
}
case $* in
root) touch "$HOME/root"; [[ $CASE != root-code ]] || exit 1 ;;
wait-for-recovery)
    [[ $CASE != no-tablet ]] || exit 1
    [[ $CASE != lost-after-root || ! -e $HOME/root ]] || exit 1 ;;
"shell id -u")
    [[ $CASE == no-root ]] && echo 2000 || echo 0
    [[ $CASE != id-code ]] || exit 1 ;;
"shell getprop ro.product.device") [[ $CASE == other-device ]] && echo polaris || printf 'nabu\r\n' ;;
"shell ls -l /dev/block/by-name/")
    echo "total 0"
    i=0
    for name in persist modemst1 super userdata; do
        i=$((i + 1))
        [[ $CASE != no-persist || $name != persist ]] || continue
        [[ $CASE != both-lists-shorter || $name != modemst1 ]] || continue
        printf 'lrwxrwxrwx 1 root root 15 2026-12-29 01:00 %s -> /dev/block/sda%s\r\n' "$name" $i
    done ;;
"shell cat /proc/partitions")
    # sda6 has no name, as when two disks use the same one.
    printf 'major minor  #blocks  name\r\n\r\n   8  0  1024 sda\r\n   8  1  4 sda1\r\n'
    [[ $CASE == cut-kernel-list ]] ||
        printf '   8  %s\r\n' '2  4 sda2' '3  4 sda3' '4  4 sda4' '6  4 sda6' '16  1024 sdb'
    [[ $CASE != kernel-code ]] || exit 1 ;;
"shell ls /sys/block")
    [[ $CASE == no-disks ]] || printf 'loop0\r\nsda\r\n'
    [[ $CASE == no-disks || $CASE == one-disk ]] || printf 'sdb\r\n' ;;
"shell cat /sys/block/sd"[ab]"/size") [[ $CASE == cut-size ]] && echo 204 || echo 2048 ;;
"shell ls /dev/block/by-name/")
    [[ $CASE != disconnected ]] || exit 1
    [[ $CASE == no-persist ]] || echo persist
    [[ $CASE == shorter-list || $CASE == both-lists-shorter ]] || printf 'modemst1\r\n'
    printf 'super\r\nuserdata\r\n' ;;
"shell blockdev --getsize64 "*) [[ $CASE == no-size ]] || printf '4096\r\n' ;;
"shell dd "*" | sha256sum") [[ $CASE != changed ]] && stream "$2" | sha256sum || echo 0 -
    [[ $CASE != hash-code || $2 != *by-name/persist* ]] || exit 1 ;;
"exec-out dd "*)
    # As a program does that changes files on the computer
    [[ $CASE != file-disappears || $2 != *modemst1* ]] || rm persist.img
    stream "$2"
    # The data is right, only the exit code reports the problem.
    [[ $CASE != copy-code || $2 != *by-name/persist* ]] || exit 1 ;;
*) echo "unexpected: adb $*" >&2; exit 97 ;;
esac
"""

AZ = r"""
echo "$*" >> "$HOME/az.log"
case $* in
"account show "*) echo subscription ;;
"rest "*) echo "$LIMIT" ;;
"vm list "*) echo basalt-server ;;
"storage account keys list "*) echo key ;;
"storage container generate-sas "*) echo token ;;
"vm deallocate "* | "group delete "*) ;;
"vm identity assign "* | "vm show "* | "role assignment create "* | "vm start "* | "vm restart "*) echo ok ;;
*) echo "unexpected: az $*" >&2; exit 97 ;;
esac
"""


FINALIZE = r"""#!/usr/bin/env python3
import os, pathlib, struct, zipfile
number, case = os.environ["BUILD_NUMBER"], os.environ.get("CASE", "")
variant = "userdebug" if case == "variant" else os.environ["variant"]
debug = int(variant != "user")
# The smallest file that looks like a complete 64-bit ARM program
program = (struct.pack("<16sHHIQQQIHHHHHH", b"\x7fELF\x02\x01\x01", 3, 183, 1, 0, 64, 0, 0, 64, 56, 1, 0, 0, 0)
           + struct.pack("<IIQQQQQQ", 1, 5, 0, 0, 0, 200, 200, 4096) + bytes(80))
bad_programs = {"empty": b"", "cut off": program[:-1], "text": b"program", "wrong machine": program[:18] + b"\x3e" + program[19:]}
old = "2026122800"
release = pathlib.Path("releases", number)
release.mkdir(parents=True)
target = release / "nabu-target_files.zip"
with zipfile.ZipFile(target, "w") as z:
    z.writestr("variant", os.environ["variant"])
    images = "boot dtbo odm product system system_ext vbmeta vendor vendor_boot".split()
    if case != "no partitions":
        z.writestr("META/ab_partitions.txt", "\n".join(images + ["other"] * (case == "partition")) + "\n")
    for name in ("system", "system_ext", "product", "vendor", "odm"):
        bad = case if name == "vendor" else ""
        if bad == "no file":
            continue
        props = f"ro.{name}.build.fingerprint=x/y/z:17/A/{old if bad == 'fingerprint' else number}:{variant}/test-keys\n"
        props += f"ro.{name}.build.type={'userdebug' if bad == 'vendor variant' else variant}\n"
        if name == "system":
            props += f"ro.build.type={variant}\nro.debuggable={1 if case == 'debuggable' else debug}\n"
            props += "ro.secure=1\nro.force.debuggable=0\n" + "ro.adb.secure=1\n" * (case != "adb" and not debug)
        if name == "product" and case != "no kernel version":
            props += f"ro.bpf.kver_override={'5.10.239' if case == 'kernel version' else '5.15.196'}\n"
        if bad != "no number":
            props += f"ro.{name}.build.version.incremental={old if bad in ('number', 'no newline') else number}\n"
        if case == "no newline":
            props += "# the last line has no end"
        z.writestr(name.upper() + ("" if name in ("system", "vendor") else "/etc") + "/build.prop", props + "#" + bad)
    programs = [p for p in ("qrtr-ns", "pd-mapper", "rmt_storage", "tftp_server") if case != p]
    for name in programs:
        z.writestr(f"VENDOR/bin/{name}", bad_programs.get(case, program) if name == "tftp_server" else program)
    for name in ("rmt_storage", "tftp"):
        z.writestr(f"VENDOR/etc/init/vendor.qti.{name}.rc", "")
    kernel = bytes(16) + struct.pack("<Q", 0x5000000 if case == "big kernel" else 0x3000000) + bytes(32) + b"ARMd"
    boot = struct.pack("<8sIIII16xI", b"ANDROID!", 1, 1 << 20, 0, 1580, 3).ljust(4096, b"\0") + kernel.ljust(4096, b"\0")
    z.writestr("IMAGES/boot.img", boot)
    if case != "no vendor_boot":
        z.writestr("IMAGES/vendor_boot.img", struct.pack("<8sIIIII", b"VNDRBOOT", 3, 4096, 0, 0, 1 << 24).ljust(8192, b"\0"))
    services = [p for p in programs if case != "not started " + p]
    z.writestr("VENDOR/etc/init/hw/init.qcom.rc", "".join(f"service {p} /vendor/bin/{p} -f\n" for p in services))
if case == "damaged":
    data = target.read_bytes()
    assert data.count(b"#damaged") == 1
    target.write_bytes(data.replace(b"#damaged", b"#Damaged"))
with zipfile.ZipFile(release / "nabu-otatools.zip", "w") as z:
    z.writestr("tools", "tools" * 100)
"""


class Scripts(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name).resolve()
        self.env = {"PATH": f"{self.dir}/bin:{os.environ['PATH']}", "HOME": str(self.dir),
                    "TMPDIR": str(self.dir), "LC_ALL": "C.UTF-8"}

    def write(self, path, text, executable=False):
        path = self.dir / path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        if executable:
            path.chmod(0o755)
        return path

    def program(self, name, text):
        self.write(f"bin/{name}", "#!/bin/bash\n" + text, True)

    def run_script(self, name, *args, answer="", **env):
        return subprocess.run([ROOT / "scripts" / name, *args], cwd=self.dir, env={**self.env, **env},
                              input=answer, capture_output=True, text=True, timeout=60)

    def assertWorked(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def assertFailed(self, result, message):
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(message, result.stdout + result.stderr)


class Backup(Scripts):
    def backup(self, case):
        self.program("adb", ADB)
        result = self.run_script("backup-partitions.sh", "backup", CASE=case)
        self.assertNotIn("unexpected", result.stderr)
        self.saved = sorted(p.name for p in (self.dir / "backup").iterdir())
        return result

    def test_complete(self):
        self.assertWorked(self.backup("good"))
        self.assertIn("COMPLETE", self.saved)
        self.assertEqual([n for n in self.saved if n.endswith(".img")],
                         ["gpt-backup-sda.img", "gpt-backup-sdb.img", "gpt-main-sda.img", "gpt-main-sdb.img",
                          "modemst1.img", "persist.img", "sda6.img"])
        subprocess.run(["sha256sum", "--check", "--quiet", "SHA256SUMS"], cwd=self.dir / "backup", check=True)

    def test_bad_copies(self):
        for case in ("empty", "short", "changed", "no-size", "copy-code", "hash-code"):
            with self.subTest(case):
                self.setUp()
                self.assertFailed(self.backup(case), "persist.img")
                self.assertNotIn("persist.img", self.saved)
                self.assertNotIn("COMPLETE", self.saved)

    def test_wrong_tablet(self):
        for case, message in {"other-device": "but: polaris", "no-root": "no root", "id-code": "no root",
                              "no-tablet": "", "lost-after-root": "",
                              "kernel-code": ""}.items():
            with self.subTest(case):
                self.setUp()
                self.assertFailed(self.backup(case), message)
                self.assertNotIn("COMPLETE", self.saved)

    def test_exit_code_of_adb_root(self):
        # Only the user id counts. adb root can also fail when the tablet has root already.
        self.assertWorked(self.backup("root-code"))
        self.assertIn("COMPLETE", self.saved)

    def test_other_partitions_are_saved_after_an_error(self):
        self.assertFailed(self.backup("empty"), "Missing: persist.img")
        self.assertIn("modemst1.img", self.saved)

    def test_partition_missing_in_both_lists(self):
        # The kernel still knows it, so it is saved without its name.
        self.assertWorked(self.backup("both-lists-shorter"))
        self.assertIn("sda2.img", self.saved)

    def test_relative_adb_path(self):
        self.write("platform tools/adb.exe", "#!/bin/bash\n" + ADB, True)
        result = self.run_script("backup-partitions.sh", "backup", CASE="good",
                                 ADB="./platform tools/adb.exe")
        self.assertWorked(result)
        self.assertTrue((self.dir / "backup/COMPLETE").is_file())

    def test_bad_lists(self):
        for case, message in {"disconnected": "list the partitions", "no-disks": "list the disks",
                              "no-persist": "no partition persist", "shorter-list": "lists of the partitions differ",
                              "one-disk": "lists of the disks differ", "cut-kernel-list": "lists of the disks differ",
                              "cut-size": "unknown size of sda", "file-disappears": "BACKUP IS DAMAGED"}.items():
            with self.subTest(case):
                self.setUp()
                self.assertFailed(self.backup(case), message)
                self.assertNotIn("COMPLETE", self.saved)


class Tree(Scripts):
    def setUp(self):
        super().setUp()
        self.tree = self.dir / "tree"
        (self.tree / ".repo").mkdir(parents=True)
        self.write("tree/script/generate-release.sh",
                   "true\nsource device/common/generate-factory-images-common.sh\n")


class Build(Tree):
    def setUp(self):
        super().setUp()
        self.write("tree/device/basalt/nabu-kernel/Image", "image")
        self.write("tree/device/basalt/nabu-kernel/SHA256SUMS",
                   hashlib.sha256(b"image").hexdigest() + "  Image\n")
        self.write("tree/build/envsetup.sh", 'lunch() { variant=$3; export variant; }\n'
                   'm() { [[ $1 == installclean ]] || echo built >> "$HOME/m.log"; }\n')
        # Writes to the same place as script/finalize.sh of GrapheneOS. CASE is what goes wrong.
        self.write("tree/script/finalize.sh", FINALIZE, True)
        self.program("repo", "echo '<manifest/>'")
        self.program("date", "[[ $* != '-u +%Y%m%d' ]] || { echo 20261229; exit; }\nexec /usr/bin/date \"$@\"")

    def built(self):
        return {p.parent.name: zipfile.ZipFile(p).read("variant").decode()
                for p in self.tree.glob("releases/*/nabu-target_files.zip")}

    def test_two_builds_on_one_day(self):
        self.assertWorked(self.run_script("build.sh", self.tree, "userdebug"))
        result = self.run_script("build.sh", self.tree, "user")
        self.assertWorked(result)
        self.assertIn("release.sh 2026122901", result.stdout)
        self.assertEqual(self.built(), {"2026122900": "userdebug", "2026122901": "user"})
        self.assertIn("VARIANT=user\n", (self.tree / "releases/2026122901/build-info.txt").read_text())

    def test_two_builds_at_the_same_time(self):
        # The first build waits in the Android build until the second one has ended.
        self.write("tree/build/envsetup.sh", 'lunch() { variant=$3; export variant; }\n'
                   'm() { touch "$HOME/running"; until [[ -e $HOME/go ]]; do sleep 0.05; done; }\n')
        first = subprocess.Popen([ROOT / "scripts/build.sh", self.tree, "userdebug"], env=self.env,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        try:
            for _ in range(200):
                if (self.dir / "running").exists():
                    break
                time.sleep(0.05)
            second = subprocess.Popen([ROOT / "scripts/build.sh", self.tree, "user"], env=self.env,
                                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            try:
                output, _ = second.communicate(timeout=3)
            except subprocess.TimeoutExpired:
                output = "both builds are running"
        finally:
            (self.dir / "go").touch()
            log, _ = first.communicate(timeout=30)
            second.communicate(timeout=30)
        self.assertEqual(first.returncode, 0, log)
        self.assertIn("already running", output)
        self.assertNotEqual(second.returncode, 0)
        self.assertEqual(self.built(), {"2026122900": "userdebug"})
        self.assertWorked(self.run_script("build.sh", self.tree, "user"))

    def test_programs_left_by_a_build_dont_block_the_next(self):
        self.write("tree/build/envsetup.sh", 'lunch() { variant=$3; export variant; }\n'
                   'm() { sleep 20 > /dev/null 2>&1 & }\n')
        self.assertWorked(self.run_script("build.sh", self.tree, "userdebug"))
        self.assertWorked(self.run_script("build.sh", self.tree, "user"))

    def test_bad_target_files(self):
        for case, message in {
            # The first complete build had the number of the day before in vendor.
            "number": "VENDOR/build.prop is not from build 2026122900 (user): ro.vendor.build.version.incremental=2026122800",
            "no newline": "VENDOR/build.prop is not from build 2026122900",
            "fingerprint": "VENDOR/build.prop is not from build 2026122900 (user): ro.vendor.build.fingerprint",
            "variant": "SYSTEM/build.prop is not from build 2026122900 (user): ro.system.build.fingerprint",
            "vendor variant": "VENDOR/build.prop is not from build 2026122900 (user): ro.vendor.build.type=userdebug",
            "debuggable": "ro.debuggable=1",
            "adb": "system doesn't set ro.adb.secure",
            "no file": "vendor has no build.prop",
            "no number": "vendor has no build number",
            "damaged": "can't read",
            "partition": "list of partitions has changed: ['other']",
            "no partitions": "the list of partitions is missing",
            **{case: "VENDOR/bin/tftp_server is not a complete program" for case in ("empty", "cut off", "text", "wrong machine")},
            # Missing in the first complete build, WLAN could not have worked.
            **{p: f"VENDOR/bin/{p} is missing" for p in ("qrtr-ns", "pd-mapper", "rmt_storage", "tftp_server")},
            "kernel version": "ro.bpf.kver_override is 5.10.239", "no kernel version": "ro.bpf.kver_override is not set",
            "big kernel": "bytes too big for the bootloader", "no vendor_boot": "IMAGES/vendor_boot.img is missing",
            **{f"not started {p}": f"no start file runs {p}" for p in ("qrtr-ns", "tftp_server")},
        }.items():
            with self.subTest(case):
                self.setUp()
                self.assertFailed(self.run_script("build.sh", self.tree, "user", CASE=case), message)
                self.assertFalse((self.tree / "releases/2026122900/manifest.xml").exists())
                self.assertFalse((self.tree / "releases/last-build").exists())

    def test_earlier_output(self):
        prop = "tree/out/soong/.intermediates/a/build.prop"
        self.write(prop, "old")
        self.write("tree/out/soong/.intermediates/a/a.o", "object")
        self.assertWorked(self.run_script("build.sh", self.tree, "user"))
        self.assertFalse((self.dir / prop).exists())
        self.assertTrue((self.dir / "tree/out/soong/.intermediates/a/a.o").exists())

    def test_given_number(self):
        self.assertWorked(self.run_script("build.sh", self.tree, "user", BUILD_NUMBER="2026120100"))
        self.assertFailed(self.run_script("build.sh", self.tree, "userdebug", BUILD_NUMBER="2026120100"),
                          "already exists")
        self.assertFailed(self.run_script("build.sh", self.tree, "user", BUILD_NUMBER="../x"), "10 digits")
        self.assertEqual(self.built(), {"2026120100": "user"})
        # Refused before the build, which takes many hours
        self.assertEqual((self.dir / "m.log").read_text(), "built\n")


def server_script(name):
    """A script that server-setup.sh writes, with its fixed paths moved to $HOME."""
    text = (ROOT / "scripts/server-setup.sh").read_text()
    text = text.split(f"cat > /usr/local/bin/{name} <<'EOF'\n")[1].split("\nEOF\n")[0] + "\n"
    for path, new in {"/etc/basalt.conf": "conf", "/var/lib/basalt-report": "state",
                      "/root/basalt-logs.tar.gz": "logs", "/srv/basalt/parts.": "parts."}.items():
        text = text.replace(path, f"$HOME/{new}")
    return text


class Export(Build):
    """The upload of a finished build, with a program that copies files instead of curl."""
    # Only the setup of the class above, not its tests
    test_two_builds_on_one_day = test_two_builds_at_the_same_time = None
    test_programs_left_by_a_build_dont_block_the_next = test_bad_target_files = None
    test_earlier_output = test_given_number = None

    def setUp(self):
        super().setUp()
        self.write("conf", "BASALT_REPORT=mock://\n")
        self.write("steps/build", "")
        (self.dir / "src").symlink_to(self.tree)
        (self.dir / "basalt").symlink_to(ROOT)
        self.write("bin/basalt-report", server_script("basalt-report"), True)
        self.program("curl", r"""
while [[ $# -gt 0 ]]; do
    case $1 in
    "If-None-Match: *") new=1 ;;
    --upload-file) file=$2; shift ;;
    mock://*) dest=$HOME/storage/${1#mock://} ;;
    esac
    shift
done
if [[ -n ${new:-} && -e $dest ]]; then echo 409; exit 22; fi
[[ -z ${new:-} ]] || echo 201
[[ -z $DROP || $dest != *$DROP ]] || exit 22
mkdir -p "$(dirname "$dest")" && cp "$file" "$dest"
""")
        script = server_script("basalt-build")
        script = script[script.index("# The server stops afterwards and nothing"):]
        self.write("export", 'BASE=$HOME VARIANT=user\nas_builder() { "$@"; }\nstatus() { echo "$1"; }\nfinish() { status "$1"; exit "$2"; }\n' + script)
        self.storage = self.dir / "storage/2026122900"

    def build(self, **env):
        self.assertWorked(self.run_script("build.sh", self.tree, "user", **env))

    def export(self, drop=""):
        return subprocess.run(["bash", "-uo", "pipefail", self.dir / "export"], capture_output=True, text=True,
                              env={**self.env, "DROP": drop, "MAX_UPLOAD": "200"}, timeout=30)

    def assertUploaded(self, storage=None):
        storage = storage or self.storage
        self.assertTrue((self.dir / "steps/export").exists())
        for name in ("nabu-otatools.zip", "nabu-target_files.zip"):
            parts = sorted(storage.glob(name + ".part-*"))
            self.assertGreater(len(parts), 1)
            (storage / name).write_bytes(b"".join(p.read_bytes() for p in parts))
        subprocess.run(["sha256sum", "--check", "--quiet", "SHA256SUMS"], cwd=storage, check=True)

    def assertNotUploaded(self, result, message):
        self.assertFailed(result, "export: FAILED")
        log = self.dir / "log"
        self.assertIn(message, log.read_text() if log.exists() else "")
        self.assertFalse((self.dir / "steps/export").exists())
        self.assertFalse((self.storage / "SHA256SUMS").exists())

    def test_upload(self):
        self.build()
        self.assertWorked(self.export())
        self.assertUploaded()

    def test_interrupted_upload(self):
        self.build()
        self.assertNotUploaded(self.export("nabu-target_files.zip.part-01"), "")
        self.assertWorked(self.export())
        self.assertUploaded()
        self.assertEqual(os.listdir(self.dir / "storage"), ["2026122900"])

    def test_number_is_already_in_the_storage(self):
        # Another server had the same number. More parts there would be put together with the new ones.
        for name in ("build-info.txt", "nabu-otatools.zip.part-09", "SHA256SUMS"):
            self.write(f"storage/2026122900/{name}", "other build")
        self.build()
        result = self.export("nabu-target_files.zip.part-01")
        self.assertFailed(result, "export: FAILED")
        result = self.export()
        self.assertWorked(result)
        self.assertIn("uploaded to 2026122900-2/", result.stdout)
        self.assertUploaded(self.dir / "storage/2026122900-2")
        self.assertEqual({p.read_text() for p in self.storage.iterdir()}, {"other build"})
        self.assertEqual(len(os.listdir(self.dir / "storage")), 2)

    def test_other_archive(self):
        for other in ({"BUILD_NUMBER": "2026122999"}, {"variant": "userdebug"}):
            with self.subTest(other):
                self.setUp()
                self.build()
                (self.dir / "other").mkdir()
                subprocess.run([self.write("finalize", FINALIZE, True)], cwd=self.dir / "other", check=True,
                               env={**self.env, "BUILD_NUMBER": "2026122900", "variant": "user", **other})
                next(self.dir.glob("other/releases/*/nabu-target_files.zip")).replace(
                    self.tree / "releases/2026122900/nabu-target_files.zip")
                self.assertNotUploaded(self.export(), "is not from build 2026122900 (user)")

    def test_userdebug_instead_of_user(self):
        self.assertWorked(self.run_script("build.sh", self.tree, "userdebug"))
        self.assertNotUploaded(self.export(), "is a userdebug build")

    def test_address(self):
        self.build()
        self.write("conf", "BASALT_REPORT=''\n")
        self.assertNotUploaded(self.export(), "BASALT_REPORT is empty")
        # Without the setting, no upload is wanted.
        self.write("conf", "")
        result = self.export()
        self.assertWorked(result)
        self.assertIn("export: not set up", result.stdout)
        self.assertFalse((self.dir / "steps/export").exists())

    def test_missing_or_damaged_file(self):
        for name in ("nabu-target_files.zip", "nabu-otatools.zip", "manifest.xml", "build-info.txt"):
            with self.subTest(name):
                self.setUp()
                self.build()
                file = self.tree / "releases/2026122900" / name
                data = file.read_bytes()
                file.unlink()
                message = "can't read" if name in ("nabu-target_files.zip", "build-info.txt") else "is missing"
                self.assertNotUploaded(self.export(), message)
                if name.endswith(".zip"):
                    file.write_bytes(data[:len(data) // 2])
                    self.assertNotUploaded(self.export(), "can't read" if "target" in name else "is damaged")

    def test_the_new_build_is_uploaded(self):
        # An earlier build was given a higher number.
        self.build(BUILD_NUMBER="2026122999")
        self.build()
        self.assertWorked(self.export())
        self.assertUploaded()

    def test_no_build(self):
        self.assertNotUploaded(self.export(), "")


class Release(Tree):
    NUMBER = "2026122900"

    def setUp(self):
        super().setUp()
        self.release_dir = self.tree / "releases" / self.NUMBER
        self.publish = self.release_dir / "publish"
        base = f"tree/releases/{self.NUMBER}"
        self.write(f"{base}/build-info.txt", f"BUILD_NUMBER={self.NUMBER}\nVARIANT=user\n")
        self.write(f"{base}/manifest.xml", "<manifest/>")
        self.write("tree/keys/nabu/avb_pkmd.bin", "key")
        script = self.write("finalize", FINALIZE, True)
        subprocess.run([script], cwd=self.dir, check=True, env={**self.env, "BUILD_NUMBER": self.NUMBER, "variant": "user"})
        (self.dir / "releases" / self.NUMBER / "nabu-target_files.zip").rename(self.release_dir / "nabu-target_files.zip")
        out = f"{base}/release-nabu-{self.NUMBER}"
        for name in (f"ota_update-{self.NUMBER}.zip", "alpha", "beta", "stable", "testing"):
            self.write(f"{out}/nabu-{name}", "new")
        # An archive without images, the real verify_release.py rejects it
        with zipfile.ZipFile(self.dir / out / f"nabu-img-{self.NUMBER}.zip", "w"):
            pass

    def release(self):
        return self.run_script("release.sh", self.NUMBER, self.tree)

    def test_rejected_images(self):
        self.assertFailed(self.release(), "missing images")
        self.assertEqual(list(self.release_dir.glob("publish*")), [])

    def test_rejected_images_keep_the_earlier_result(self):
        old = self.write(f"tree/releases/{self.NUMBER}/publish/old", "old")
        self.assertFailed(self.release(), "missing images")
        self.assertEqual(list(self.publish.iterdir()), [old])
        self.assertEqual(list(self.release_dir.glob("publish.new")), [])

    def release_good(self):
        # The same script, but with a verification that accepts the empty archive
        for name in ("release.sh", "lib.sh"):
            self.write(f"copy/scripts/{name}", (ROOT / "scripts" / name).read_text(), True)
        self.write("copy/tests/verify_release.py", "#!/bin/bash\nexit 0\n", True)
        for name in ("check_target_files.py", "check_boot_space.py"):
            self.write(f"copy/tools/{name}", (ROOT / "tools" / name).read_text(), True)
        return subprocess.run([self.dir / "copy/scripts/release.sh", self.NUMBER, self.tree],
                              env=self.env, capture_output=True, text=True)

    def test_other_build(self):
        with zipfile.ZipFile(self.release_dir / "nabu-target_files.zip", "w"):
            pass
        self.assertFailed(self.release(), "vendor has no build.prop")
        (self.release_dir / "build-info.txt").write_text("BUILD_NUMBER=2026122901\nVARIANT=user\n")
        self.assertFailed(self.release(), "contains build 2026122901")

    def test_good_images_replace_the_earlier_result(self):
        self.write(f"tree/releases/{self.NUMBER}/publish/old", "old")
        self.assertWorked(self.release_good())
        self.assertFalse((self.publish / "old").exists())
        subprocess.run(["sha256sum", "--check", "--quiet", "SHA256SUMS"], cwd=self.publish, check=True)
        self.assertEqual(list(self.release_dir.glob("publish.*")), [])

    def test_failed_rename_keeps_the_earlier_result(self):
        self.write(f"tree/releases/{self.NUMBER}/publish/old", "old")
        self.program("mv", '[[ $* != *publish.new* ]] || { echo "mv: no space" >&2; exit 1; }\nexec /usr/bin/mv "$@"')
        self.assertFailed(self.release_good(), "no space")
        self.assertEqual([p.name for p in self.publish.iterdir()], ["old"])

    def test_interrupted_rename_is_repaired(self):
        # The computer was switched off between the two renames, then the next images are bad.
        self.write(f"tree/releases/{self.NUMBER}/publish.old/old", "old")
        self.assertFailed(self.release(), "missing images")
        self.assertEqual([p.name for p in self.publish.iterdir()], ["old"])


class SignOnPc(Scripts):
    """Download and copying in sign-on-pc.sh. Keys and signatures are stubs here."""

    def setUp(self):
        super().setUp()
        for name in ("sign-on-pc.sh", "lib.sh"):
            self.write(f"copy/scripts/{name}", (ROOT / "scripts" / name).read_text(), True)
        self.write("copy/scripts/generate-keys.sh", """#!/bin/bash
mkdir -p "$1/keys/nabu"; for name in avb.pem avb_pkmd.bin; do echo secret > "$1/keys/nabu/$name"; done
""", True)
        self.write("copy/scripts/release.sh", """#!/bin/bash
cd "$2/releases/$1"; [[ -s ../../development/tools/make_key && -s ../../external/avb/avbtool.py ]] || exit 1
mkdir publish; cp nabu-target_files.zip publish/signed; cd publish; sha256sum signed > SHA256SUMS
""", True)
        self.program("dpkg-query", "echo install ok installed")
        # Git itself is not under test.
        self.program("git", """
if [[ $1 == init ]]; then mkdir -p "$3"; fi
if [[ $3 == checkout ]]; then mkdir -p "$2/$(dirname "$7")"; echo "$5" > "$2/$7"; fi
""")
        self.program("curl", """
while [[ $# -gt 0 ]]; do case $1 in --output) out=$2 ;; esac; shift; done
read -r _ _ url; url=${url//\\"/}; name=${url%%\\?*}; name=${name##*/basalt/}
echo "$name" >> "$HOME/requests"
[[ $url == *"?sig=secret" ]] || { echo 403 >&2; exit 22; }
[[ $name != "$DROP" ]] || { echo reset >&2; exit 56; }
[[ -e $HOME/storage/$name ]] || { echo "The requested URL returned error: 404" >&2; echo 404; exit 22; }
cat "$HOME/storage/$name" > "$out"
""".replace("\\\\", "\\"))
        storage = self.dir / "storage/2026122900"
        project = '<project name="platform_{0}" path="{1}" remote="grapheneos" revision="{2}" upstream="x"/>\n'
        self.write("storage/2026122900/manifest.xml", project.format("development", "development", "a" * 40)
                   + project.format("external_avb", "external/avb", "b" * 40))
        self.write("storage/2026122900/build-info.txt", "BUILD_NUMBER=2026122900\nVARIANT=user\n")
        with zipfile.ZipFile(storage / "nabu-otatools.zip", "w") as z:
            z.writestr("script/common.sh", "")
        self.write("storage/2026122900/nabu-target_files.zip", "0123456789")
        subprocess.run("sha256sum -- * > SHA256SUMS; split -b 4 -d nabu-target_files.zip nabu-target_files.zip.part-;"
                       "rm nabu-target_files.zip", shell=True, cwd=storage, check=True)
        self.write("tree/adresse", "https://account.blob.core.windows.net/basalt?sig=secret\n")

    def sign(self, place="2026122900", drop=""):
        return subprocess.run([self.dir / "copy/scripts/sign-on-pc.sh", place, self.dir / "windows"],
                              capture_output=True, text=True, stdin=subprocess.DEVNULL,
                              env={**self.env, "DROP": drop, "BASALT_NEEDED_GB": "0",
                                   "BASALT_SIGN_DIR": str(self.dir / "tree")})

    def test_parts(self):
        self.assertWorked(self.sign())
        self.assertEqual((self.dir / "windows/2026122900-user/signed").read_text(), "0123456789")
        self.assertEqual(len(list(self.dir.glob("windows/schluessel-sicherung-*.zip"))), 1)
        # The second time nothing is downloaded and the keys stay the same.
        requests = (self.dir / "requests").read_text()
        self.assertWorked(self.sign())
        self.assertEqual((self.dir / "requests").read_text(), requests)

    def test_interrupted_download(self):
        result = self.sign(drop="2026122900/nabu-target_files.zip.part-01")
        self.assertFailed(result, "noch einmal starten")
        self.assertFalse((self.dir / "windows/2026122900-user").exists())
        self.assertWorked(self.sign())
        requests = (self.dir / "requests").read_text().split()
        self.assertEqual(requests.count("2026122900/nabu-target_files.zip.part-00"), 1)

    def test_missing_part(self):
        (self.dir / "storage/2026122900/nabu-target_files.zip.part-02").unlink()
        self.assertFailed(self.sign(), "beschädigt")
        self.assertFalse((self.dir / "windows/2026122900-user").exists())

    def test_unfinished_upload(self):
        (self.dir / "storage/2026122900/SHA256SUMS").unlink()
        self.assertFailed(self.sign(), "nicht (vollständig) im Speicher")
        self.assertFailed(self.sign("../x"), "Aufruf")

    def test_parallel_signing_declined(self):
        # Hold the first invocation at the start of the first download.
        curl = self.dir / "bin/curl"
        curl.write_text(curl.read_text().replace("#!/bin/bash", """#!/bin/bash
if mkdir "$HOME/first-call" 2>/dev/null; then
    for i in {1..300}; do
        if [[ -e $HOME/resume ]]; then break; fi
        sleep 0.05
    done
    [[ -e $HOME/resume ]] || exit 1
fi
"""))
        with ThreadPoolExecutor(max_workers=1) as pool:
            first = pool.submit(self.sign)
            try:
                for _ in range(100):
                    if (self.dir / "first-call").exists():
                        break
                    time.sleep(0.05)
                self.assertTrue((self.dir / "first-call").exists())
                other = self.sign()
                self.assertNotEqual(other.returncode, 0, "two invocations ran together")
                self.assertFalse((self.dir / "requests").exists())
            finally:
                (self.dir / "resume").touch()
            self.assertWorked(first.result(timeout=30))

    def test_partial_checksum_transfer(self):
        # curl can leave an output file even when the transfer failed.
        curl = self.dir / "bin/curl"
        original = curl.read_text()
        marker = 'cat "$HOME/storage/$name" > "$out"'
        self.assertIn(marker, original)
        curl.write_text(original.replace(marker, """
if [[ $name == */SHA256SUMS ]]; then
    head -n 1 "$HOME/storage/$name" > "$out"
    exit 18
fi
""" + marker))
        interrupted = self.sign()
        cached = self.dir / "tree/releases/2026122900"
        self.assertNotEqual(interrupted.returncode, 0)
        self.assertFalse((cached / ".complete").exists(), "partial manifest accepted as complete")
        self.assertFalse((cached / "SHA256SUMS").exists(), "failed download promoted")
        curl.write_text(original)
        self.assertWorked(self.sign())

    def test_incomplete_checksum_list(self):
        sums = self.dir / "storage/2026122900/SHA256SUMS"
        sums.write_bytes(sums.read_bytes().splitlines(keepends=True)[0])
        self.assertNotEqual(self.sign().returncode, 0)
        self.assertFalse((self.dir / "tree/releases/2026122900/.complete").exists())

    def test_partial_part_can_be_retried(self):
        curl = self.dir / "bin/curl"
        original = curl.read_text()
        marker = 'cat "$HOME/storage/$name" > "$out"'
        self.assertIn(marker, original)
        curl.write_text(original.replace(marker, """
if [[ $name == */nabu-target_files.zip.part-01 ]]; then
    head -c 1 "$HOME/storage/$name" > "$out"
    exit 18
fi
""" + marker))
        self.assertNotEqual(self.sign().returncode, 0)
        self.assertFalse((self.dir / "tree/releases/2026122900/nabu-target_files.zip").exists())
        curl.write_text(original)
        self.assertWorked(self.sign())
        self.assertEqual((self.dir / "windows/2026122900-user/signed").read_bytes(), b"0123456789")

    def test_changed_cache_is_not_passed_to_release(self):
        self.assertWorked(self.sign())
        archive = self.dir / "tree/releases/2026122900/nabu-target_files.zip"
        archive.write_bytes(b"012345678X")
        result = self.sign()
        self.assertWorked(result)
        self.assertIn("werden neu geladen", result.stdout)
        self.assertEqual(archive.read_bytes(), b"0123456789")
        self.assertEqual((self.dir / "windows/2026122900-user/signed").read_bytes(), b"0123456789")

    def test_keep_previous_result_on_copy_failure(self):
        self.assertWorked(self.sign())
        result = self.dir / "windows/2026122900-user"
        old = {f.name: f.read_bytes() for f in result.iterdir()}
        self.program("cp", """
if [[ $1 == -R && $2 == */publish ]]; then
    mkdir -p "$3"
    echo short > "$3/signed"
    exit 1
fi
exec /bin/cp "$@"
""")
        self.assertNotEqual(self.sign().returncode, 0)
        self.assertTrue(result.is_dir(), "the previous result was removed before the copy succeeded")
        self.assertEqual(old, {f.name: f.read_bytes() for f in result.iterdir()})
        (self.dir / "bin/cp").unlink()
        self.assertWorked(self.sign())

    def test_keep_previous_result_on_rename_failure(self):
        self.assertWorked(self.sign())
        result = self.dir / "windows/2026122900-user"
        before = (result / "signed").read_bytes()
        self.program("mv", """
if [[ $* == *2026122900-user.partial* ]]; then exit 1; fi
exec /bin/mv "$@"
""")
        self.assertNotEqual(self.sign().returncode, 0)
        self.assertTrue(result.is_dir(), "must roll back the old result")
        self.assertEqual((result / "signed").read_bytes(), before)

    def test_interrupted_rename_is_repaired(self):
        self.assertWorked(self.sign())
        result = self.dir / "windows/2026122900-user"
        result.rename(result.with_name(result.name + ".old"))
        self.assertWorked(self.sign())
        self.assertEqual([p.name for p in result.parent.glob("2026*")], [result.name])

    def test_storage_suffix_in_result(self):
        storage = self.dir / "storage/2026122900"
        storage.rename(storage.with_name("2026122900-2"))
        self.assertWorked(self.sign("2026122900-2"))
        self.assertEqual((self.dir / "windows/2026122900-2-user/signed").read_bytes(), b"0123456789")
        self.assertFalse((self.dir / "windows/2026122900-user").exists())


class Azure(Scripts):
    def azure(self, command, limit="On", status=(), answer=""):
        self.program("az", AZ)
        self.program("curl", 'cat "$HOME/status"')
        self.write("status", "".join(f"{line}\n" for line in status) + "---\nlog\n")
        # The status is newer than the start of the script.
        self.program("date", f"[[ $* != '-u +%F %T' ]] || {{ echo '{START}'; exit; }}\nexec /usr/bin/date \"$@\"")
        result = self.run_script("azure-start.sh", command, answer=answer, LIMIT=limit, POLL_DELAY="0")
        self.assertNotIn("unexpected", result.stderr)
        self.log = (self.dir / "az.log").read_text()
        return result

    def test_retry_shows_the_real_state(self):
        costs = "2026-12-29 01:05:01 UTC  The server costs money until it is stopped or deleted. Download x first."
        for status, code, message in (
            (["2026-12-29 01:05:00 UTC  build: started (attempt 1 of 2)"], 0, "baut jetzt allein weiter"),
            (["2026-12-29 01:05:00 UTC  build: finished", "2026-12-29 01:05:01 UTC  export: started"],
             0, "werden gerade hochgeladen"),
            (["2026-12-29 01:05:00 UTC  export: FAILED", costs], 1, "abgebrochen"),
            (["2026-12-29 01:05:00 UTC  build finished, unsigned files are in x", costs], 0, "war schon fertig"),
            (["2026-12-29 01:05:00 UTC  build finished, unsigned files are in x", costs,
              "2026-12-29 01:20:00 UTC  nothing to do, stopping the server"], 0, "war schon fertig"),
            (["2026-12-29 01:05:00 UTC  build: FAILED", costs], 1, "abgebrochen"),
            (["2026-12-29 01:05:00 UTC  build: FAILED", costs,
              "2026-12-29 01:05:01 UTC  waiting up to 90 minutes for a correction"], 1, "abgebrochen"),
            (["2026-12-29 01:20:00 UTC  nothing to do, stopping the server",
              "2026-12-29 01:20:09 UTC  THE SERVER COULD NOT BE STOPPED and still costs money: x"], 1, "abgebrochen"),
            # Servers from before 29 December 2026 write the time and the message in two lines.
            (["2026-12-29 01:05:00 UTC", "setup: FAILED", "E: some error"], 1, "Einrichtung des Servers"),
            (["2026-12-29 01:05:00 UTC  setup: FAILED"], 1, "Einrichtung des Servers"),
            (["2026-12-29 00:59:00 UTC", "setup: FAILED"], 1, "noch nicht begonnen"),
            (["2026-12-29 01:05:00 UTC", "setup: started"], 1, "setup: started"),
            (["2026-12-29 00:59:00 UTC  build finished, unsigned files are in x"], 1, "noch nicht begonnen"),
        ):
            with self.subTest(status[-1]):
                result = self.azure("retry", status=status)
                self.assertEqual(result.returncode, code, result.stdout + result.stderr)
                self.assertIn(message, result.stdout)

    def test_no_spending_limit(self):
        self.assertWorked(self.azure("pause", limit="Off"))
        self.assertIn("vm deallocate", self.log)
        self.assertWorked(self.azure("link", limit="Off"))
        self.assertWorked(self.azure("delete", limit="Off", answer="LOESCHEN\n"))
        self.assertIn("group delete", self.log)

    def test_no_start_without_spending_limit(self):
        for command in ("start", "retry"):
            with self.subTest(command):
                self.assertFailed(self.azure(command, limit="Off"), "kein Ausgabenlimit")
                self.assertNotRegex(self.log, "vm (create|start|restart)|--method put")


if __name__ == "__main__":
    unittest.main()
