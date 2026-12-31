# Tests

| Test | Needs | Checks |
|---|---|---|
| `check_kernel_config.py` | kernel `.config` | Android requirements for 4.14 and the hardening options. `build-kernel.sh` runs it |
| `kernel/run_qemu.sh` | QEMU, aarch64 GCC, a kernel built with `kernel/qemu.config`, compiled policy | Boots the kernel and runs 28 checks of the ported functions |
| `check_sepolicy.py` | source tree, `checkpolicy` of the same release | Compiles the complete policy with all neverallow rules |
| `check_product_config.sh` | source tree | Evaluates product and board configuration with ckati |
| `verify_release.py` | signed images | Keys, flags, rollback index and hashes. `release.sh` runs it |
| `test_bootmenu.py` | C compiler | Layout of the kernel with the start menu, reading the keys against a model of the PMIC arbiter, reaction of the menu to keys and time, no menu for the recovery and while charging, both rotations of the picture |
| `bootmenu/run_qemu.py` | QEMU, clang, lld, llvm-objcopy, kernel `Image` | Runs the start menu in front of the real kernel, presses keys, saves pictures. The UEFI is replaced by a small program |
| `test_verify_release.py` | `avbtool` | Checks that `verify_release.py` rejects bad images |
| `test_generate_keys.py` | `avbtool`, GrapheneOS' `script` | Checks that `generate-keys.sh` encrypts the keys with the passphrase |
| `test_scripts.py` | nothing | Backup, build, upload, release and Azure scripts with replaced `adb`, `az`, `curl` and Android build |
| `test_windows.py` | PowerShell | Preparation and backup scripts for Windows with replaced `adb`, `curl` and `tar`. Runs on GitHub with Windows PowerShell 5.1 |
| `test_trim_vendor.py` | `readelf` | Checks that `trim_vendor.py` keeps every program that a start file runs |
| `test_look.py` | nothing | Home screen, icons, fonts and modules in `device/basalt/look` fit together, permissions of the own apps |
| `test_apps.py` | nothing, or the fetched apps in `APPS` | Pins, signers and modules in `device/basalt/apps` |
| `test_note.py` | JDK 17 | Format of one-time notes in `device/basalt/note`, compared with results that Cryptgeon could read |
| `test_boot_sound.py` | `g++`, patched `frameworks/base` | Runs the class that plays the boot sound with a simulated audio service |
| `recovery/run.sh` | clang, `bootable/recovery` with the patches | Runs BasaltRecovery on the computer: keys, touch, messages, pictures. Only display and input are replaced |
| `duress/run_vold_test.sh` | patched `system/vold`, root, Clang | Overwrites a storage key on an ext4 image and searches the block device for it |
| `duress/run_java_test.sh` | patched `frameworks/base`, JDK | Order of the duress wipe, also when vold or KeyMint fail or hang |
| `check_source.sh` | ShellCheck, xmllint | Scripts, manifest, patch format, no keys or unknown binaries |

`test_bootmenu.py` and the last twelve run on GitHub for every pull request and every push to a `claude/` branch (`.github/workflows/checks.yml`).

Kernel for `run_qemu.sh`: `cuttlefish_defconfig`, then `basalt-hardening.config` and `qemu.config` appended to
`.config`, `make olddefconfig`, `make Image`, with the variables of `scripts/build-kernel.sh`.
