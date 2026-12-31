#!/usr/bin/env python3
"""Run the boot menu in QEMU in front of a kernel Image and press keys.

Checks which system starts and saves the screen. The emulator has neither the display nor the
buttons of the tablet: the menu is built with KEYS=qemu, and the picture is read from memory.

Usage: run_qemu.py <kernel Image> <directory for pictures>
"""
import concurrent.futures
import pathlib
import socket
import subprocess
import sys
import tempfile
import time

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import add_bootmenu  # noqa: E402

WIDTH, HEIGHT = 1600, 2560
FB, RAM, RAM_SIZE = 0x9C000000, 0x40000000, 0xC0000000
# The bootloader adds this option for a start of Android, see is_normal_boot in menu.c
NORMAL = "androidboot.force_normal_boot=1"
# Log of a kernel that has started (Image files keep the text only as a format string)
BOOTED = b"Booting Linux on physical CPU 0x0"


class Machine:
    def __init__(self, image, work, append):
        self.work = work
        self.monitor_path, self.serial_path = work / "monitor", work / "serial"
        for path in (self.monitor_path, self.serial_path):
            path.unlink(missing_ok=True)
        self.process = subprocess.Popen(
            ["qemu-system-aarch64", "-M", "virt,gic-version=3", "-cpu", "cortex-a76", "-m", "3072",
             "-display", "none", "-no-reboot", "-no-shutdown", "-nic", "none", "-kernel", str(image), "-append", append,
             "-serial", f"unix:{self.serial_path},server=on,wait=off",
             "-monitor", f"unix:{self.monitor_path},server=on,wait=off"])
        self.serial, self.monitor = self.connect(self.serial_path), self.connect(self.monitor_path)
        self.read_until_prompt()

    def connect(self, path):
        for _ in range(100):
            try:
                sock = socket.socket(socket.AF_UNIX)
                sock.connect(str(path))
                return sock
            except OSError:
                time.sleep(0.05)
        raise RuntimeError("QEMU did not start")

    def read_until_prompt(self):
        data = b""
        self.monitor.settimeout(30)
        while not data.endswith(b"(qemu) "):
            data += self.monitor.recv(4096)

    def memory(self, address, size):
        path = self.work / "memory"
        self.monitor.sendall(f'pmemsave {address:#x} {size:#x} "{path}"\n'.encode())
        self.read_until_prompt()
        return path.read_bytes()

    def keys(self, keys):
        for key in keys:
            self.serial.sendall(key.encode())
            time.sleep(0.4)

    def output(self):
        self.serial.setblocking(False)
        try:
            return self.serial.recv(65536)
        except BlockingIOError:
            return b""

    def close(self):
        self.process.kill()
        self.process.wait()


def picture(machine, path):
    data = machine.memory(FB, WIDTH * HEIGHT * 4)
    rgb = bytearray(WIDTH * HEIGHT * 3)
    for channel in range(3):
        rgb[channel::3] = data[2 - channel::4]
    path.write_bytes(b"P6 %d %d 255\n" % (WIDTH, HEIGHT) + rgb)


def run(image, keys, wait, append="", shot=None, held=""):
    with tempfile.TemporaryDirectory() as directory:
        machine = Machine(image, pathlib.Path(directory), append)
        try:
            # Waits in the serial port, so the menu sees this key from its first moment
            machine.keys(held)
            time.sleep(1.5)
            machine.keys(keys)
            if shot:
                picture(machine, shot)
            time.sleep(wait)
            uefi = b"FAKE-UEFI OK" in machine.output()
            linux = BOOTED in machine.memory(RAM, 0x10000000)
            return "windows" if uefi and not linux else "basalt" if linux and not uefi else "menu"
        finally:
            machine.close()


def main():
    kernel, pictures = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    pictures.mkdir(parents=True, exist_ok=True)
    failed = 0
    with tempfile.TemporaryDirectory() as directory:
        work = pathlib.Path(directory)
        subprocess.run(["make", "-s", "-C", ROOT / "bootmenu", "KEYS=qemu", f"OUT={work}/menu"], check=True)
        subprocess.run(["clang", "--target=aarch64-linux-gnu", "-c", "-o", work / "uefi.o",
                        HERE / "fake_uefi.S"], check=True)
        subprocess.run(["llvm-objcopy", "-O", "binary", work / "uefi.o", work / "uefi.fd"], check=True)
        image = work / "Image"
        image.write_bytes(add_bootmenu.combine(
            kernel.read_bytes(), (work / "menu/bootmenu.bin").read_bytes(),
            add_bootmenu.firmware_volume((work / "uefi.fd").read_bytes())))

        cases = [
            # name, keys, seconds to wait afterwards, kernel command line, picture, expected, key held at the start
            ("no key, before the end of the countdown", "", 0.5, NORMAL, "start.ppm", "menu"),
            ("no key: Basalt after the countdown", "", 7, NORMAL, None, "basalt"),
            ("power: Basalt", "p", 2, NORMAL, None, "basalt"),
            ("volume down: menu stays open", "d", 7, NORMAL, "windows.ppm", "menu"),
            ("volume down, power: Windows", "dp", 2, NORMAL, None, "windows"),
            ("volume up, power: Windows", "up", 2, NORMAL, None, "windows"),
            ("down, up, power: Basalt", "dup", 2, NORMAL, None, "basalt"),
            ("charging while off: no menu", "", 0.5, NORMAL + " androidboot.mode=charger", None, "basalt"),
            ("recovery and fastbootd: no menu", "", 0.5, "", None, "basalt"),
            ("power still held from switching on: menu stays", "", 0.5, NORMAL, None, "menu", "p"),
            ("volume still held from switching on: Basalt", "p", 2, NORMAL, None, "basalt", "d"),
        ]
        with concurrent.futures.ThreadPoolExecutor(3) as pool:
            results = list(pool.map(lambda case: run(
                image, *case[1:4], pictures / case[4] if case[4] else None, *case[6:]), cases))
        for (name, _, _, _, _, expected, *_), result in zip(cases, results):
            failed += result != expected
            print(f"{'PASS' if result == expected else 'FAIL'} {name} ({result})", flush=True)
    print(f"RESULT {failed} failed")
    sys.exit(bool(failed))


if __name__ == "__main__":
    main()
