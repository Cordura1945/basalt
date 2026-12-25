# Tests

| Test | Needs | Checks |
|---|---|---|
| `check_kernel_config.py` | kernel `.config` | Android requirements for 4.14 and the hardening options. `build-kernel.sh` runs it |
| `kernel/run_qemu.sh` | QEMU, aarch64 GCC, a kernel built with `kernel/qemu.config`, compiled policy | Boots the kernel and runs 28 checks of the ported functions |
| `check_sepolicy.py` | source tree, `checkpolicy` of the same release | Compiles the complete policy with all neverallow rules |
| `check_product_config.sh` | source tree | Evaluates product and board configuration with ckati |
| `verify_release.py` | signed images | Keys, flags, rollback index and hashes. `release.sh` runs it |
| `test_verify_release.py` | `avbtool` | Checks that `verify_release.py` rejects bad images |
| `test_generate_keys.py` | `avbtool`, GrapheneOS' `script` | Checks that `generate-keys.sh` encrypts the keys with the passphrase |
| `check_source.sh` | ShellCheck, xmllint | Scripts, manifest, patch format, no keys or unknown binaries |

The last three run on GitHub for every pull request (`.github/workflows/checks.yml`).
| `duress/run_vold_test.sh` | patched `system/vold`, root, Clang | Overwrites a storage key on an ext4 image and searches the block device for it |
| `duress/run_java_test.sh` | patched `frameworks/base`, JDK | Order of the duress wipe, also when vold or KeyMint fail or hang |

Kernel for `run_qemu.sh`: `cuttlefish_defconfig`, then `basalt-hardening.config` and `qemu.config` appended to
`.config`, `make olddefconfig`, `make Image`, with the variables of `scripts/build-kernel.sh`.
