#!/usr/bin/env python3
"""Tests backup-partitions.sh, build.sh, release.sh and azure-start.sh with replaced programs.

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
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
START = "2026-12-29 01:00:00"

ADB = r"""
stream() {
    case $1 in
    *count=6*) head -c 24576 /dev/zero ;;
    *skip=251*) head -c 20480 /dev/zero ;;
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
root | wait-for-recovery) ;;
"shell id -u") echo 0 ;;
"shell ls -l /dev/block/by-name/")
    echo "total 0"
    for name in persist modemst1 super userdata; do
        [[ $CASE != no-persist || $name != persist ]] || continue
        printf 'lrwxrwxrwx 1 root root 15 2026-12-29 01:00 %s -> /dev/block/sda1\r\n' "$name"
    done ;;
"shell cat /proc/partitions") echo "8 1 4 sda1" ;;
"shell ls /sys/block") [[ $CASE == no-disks ]] || printf 'loop0\r\nsda\r\n' ;;
"shell cat /sys/block/sda/size") echo 2048 ;;
"shell ls /dev/block/by-name/")
    [[ $CASE != disconnected ]] || exit 1
    [[ $CASE == no-persist ]] || echo persist
    [[ $CASE == shorter-list ]] || printf 'modemst1\r\n'
    printf 'super\r\nuserdata\r\n' ;;
"shell blockdev --getsize64 "*) [[ $CASE == no-size ]] || printf '4096\r\n' ;;
"shell dd "*" | sha256sum") [[ $CASE != changed ]] && stream "$2" | sha256sum || echo 0 - ;;
"exec-out dd "*) stream "$2" ;;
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
                         ["gpt-backup-sda.img", "gpt-main-sda.img", "modemst1.img", "persist.img"])
        subprocess.run(["sha256sum", "--check", "--quiet", "SHA256SUMS"], cwd=self.dir / "backup", check=True)

    def test_bad_copies(self):
        for case in ("empty", "short", "changed", "no-size"):
            with self.subTest(case):
                self.setUp()
                self.assertFailed(self.backup(case), "persist.img")
                self.assertNotIn("persist.img", self.saved)
                self.assertNotIn("COMPLETE", self.saved)

    def test_other_partitions_are_saved_after_an_error(self):
        self.assertFailed(self.backup("empty"), "Missing: persist.img")
        self.assertIn("modemst1.img", self.saved)

    def test_bad_lists(self):
        for case, message in {"disconnected": "list the partitions", "no-disks": "list the disks",
                              "no-persist": "no partition persist", "shorter-list": "lists of the partitions differ"}.items():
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
        # Writes to the same place as script/finalize.sh of GrapheneOS
        self.write("tree/script/finalize.sh", """#!/usr/bin/env python3
import os, pathlib, zipfile
number = os.environ["BUILD_NUMBER"]
release = pathlib.Path("releases", number)
release.mkdir(parents=True)
with zipfile.ZipFile(release / "nabu-target_files.zip", "w") as z:
    z.writestr("variant", os.environ["variant"])
    z.writestr("SYSTEM/build.prop", f"ro.build.version.incremental={number}\\n")
    z.writestr("VENDOR/build.prop",
               f"ro.vendor.build.version.incremental={os.environ.get('VENDOR_NUMBER', number)}\\n")
""", True)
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

    def test_partitions_with_different_numbers(self):
        # The first complete build had the number of the day before in vendor.
        result = self.run_script("build.sh", self.tree, "user", VENDOR_NUMBER="2026122800")
        self.assertFailed(result, "different build numbers: 2026122800 2026122900")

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


class Release(Tree):
    NUMBER = "2026122900"

    def setUp(self):
        super().setUp()
        self.release_dir = self.tree / "releases" / self.NUMBER
        self.publish = self.release_dir / "publish"
        base = f"tree/releases/{self.NUMBER}"
        self.write(f"{base}/build-info.txt", "VARIANT=user\n")
        self.write(f"{base}/manifest.xml", "<manifest/>")
        self.write("tree/keys/nabu/avb_pkmd.bin", "key")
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
        return subprocess.run([self.dir / "copy/scripts/release.sh", self.NUMBER, self.tree],
                              env=self.env, capture_output=True, text=True)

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
