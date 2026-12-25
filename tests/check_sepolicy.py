#!/usr/bin/env python3
"""Compile the complete SELinux policy for nabu with all neverallow rules.

Assembles the sources in the same order and with the same macros as
system/sepolicy/build/soong/policy.go and runs checkpolicy on them. It covers rule
conflicts and neverallow violations. It does not cover the split into system and
vendor policy or the file contexts, the ROM build checks those.

Usage: check_sepolicy.py <source root> [--variant user|userdebug] [--out FILE]
"""
import argparse
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ORDER = ["flagging_macros", "security_classes", "initial_sids", "access_vectors",
         "global_macros", "neverallow_macros", "mls_macros", "mls_decl", "mls",
         "policy_capabilities", "te_macros", "ioctl_defines", "ioctl_macros",
         "nlmsg_defines", "nlmsg_macros", "attributes|*.te", "roles_decl", "roles",
         "users", "initial_sid_contexts", "fs_use", "genfs_contexts", "port_contexts"]
QCOM = "device/qcom/sepolicy_vndr/legacy-um"
DIRS = ["system/sepolicy/flagging", "system/sepolicy/public", "system/sepolicy/private",
        "device/qcom/sepolicy/generic/public",
        "device/qcom/sepolicy/generic/public/attribute", "device/qcom/sepolicy/generic/private",
        "device/qcom/sepolicy/qva/public", "device/qcom/sepolicy/qva/public/attribute",
        "device/qcom/sepolicy/qva/private", "device/qcom/sepolicy/generic/product/public",
        "device/qcom/sepolicy/qva/product/public", "device/qcom/sepolicy/generic/product/private",
        "device/qcom/sepolicy/qva/product/private",
        "device/lineage/sepolicy/libion/system_ext/private",
        "device/xiaomi/sm8150-common/sepolicy/public",
        "device/xiaomi/sm8150-common/sepolicy/private",
        "system/sepolicy/vendor", QCOM, f"{QCOM}/generic/vendor/common",
        f"{QCOM}/generic/vendor/common/attribute", f"{QCOM}/qva/vendor/ssg",
        f"{QCOM}/qva/vendor/common", f"{QCOM}/generic/vendor/common/logdump",
        f"{QCOM}/generic/vendor/msmnile", f"{QCOM}/qva/vendor/msmnile",
        "device/lineage/sepolicy/libion/vendor", "device/lineage/sepolicy/libperfmgr/vendor",
        "device/xiaomi/sm8150-common/sepolicy/vendor", "device/basalt/nabu/sepolicy/vendor"]

TEST_DIRS = [f"{QCOM}/generic/vendor/test", f"{QCOM}/qva/vendor/test",
             f"{QCOM}/qva/vendor/test/sysmonapp", f"{QCOM}/qva/vendor/test/mst_test_app"]


def release_flags(release_dir):
    """Resolves the build flags of the "cur" release config like build/release does."""
    aliases = dict(re.findall(r'name: "(\w+)"\s+target: "(\w+)"',
                              (release_dir / "release_config_map.textproto").read_text()))

    def chain(name):
        name = aliases.get(name, name)
        config = (release_dir / "release_configs" / f"{name}.textproto").read_text()
        out = []
        for parent in re.findall(r'inherits:\s*"(\w+)"', config):
            out += [c for c in chain(parent) if c not in out]
        return out + [name]

    flags = {}
    sources = [release_dir / "flag_declarations"]
    sources += [release_dir / "flag_values" / name for name in chain("cur")]
    for source in sources:
        for f in source.glob("RELEASE_*.textproto"):
            value = re.search(r"bool_value:\s*(true|false)", f.read_text())
            if value:
                flags[f.stem] = value[1]
    return flags


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("root", type=Path)
    parser.add_argument("--variant", default="user", choices=["user", "userdebug"])
    parser.add_argument("--out", type=Path)
    parser.add_argument("--checkpolicy", default="checkpolicy",
                        help="must be built from external/selinux of the same release")
    args = parser.parse_args()

    dirs = DIRS + (TEST_DIRS if args.variant == "userdebug" else [])
    files = []
    for entry in ORDER:
        for pattern in entry.split("|"):
            for d in dirs:
                files += sorted((args.root / d).glob(pattern))

    flags = set()
    for f in files:
        flags.update(re.findall(r"is_flag_(?:en|dis)abled\(`?(RELEASE_\w+)", f.read_text()))
    defines = {"mls_num_sens": 1, "mls_num_cats": 1024, "target_arch": "arm64",
               "target_with_asan": "false", "target_with_dexpreopt": "true",
               "target_with_native_coverage": "false", "target_build_variant": args.variant,
               "is_cts": "false", "target_full_treble": "true",
               "target_compatible_property": "true", "target_treble_sysprop_neverallow": "true",
               "target_enforce_sysprop_owner": "true", "target_exclude_build_test": "false",
               "target_requires_insecure_execmem_for_swiftshader": "false",
               "target_enforce_debugfs_restriction": "true", "target_recovery": "false",
               "target_restricts_ashmem_usage": "false", "target_board_api_level": "202604"}
    known = release_flags(args.root / "build/release")
    defines.update({f"target_flag_{f}": known.get(f, "false") for f in flags})
    command = ["m4", "--fatal-warnings", "-s"]
    for key, value in defines.items():
        command += ["-D", f"{key}={value}"]
    command += [str(f) for f in files]

    with tempfile.TemporaryDirectory() as tmp:
        conf = Path(tmp) / "policy.conf"
        with conf.open("w") as f:
            m4 = subprocess.run(command, stdout=f, stderr=subprocess.PIPE, text=True)
        if m4.returncode:
            sys.exit(m4.stderr)
        out = args.out or Path(tmp) / "policy"
        result = subprocess.run([args.checkpolicy, "-M", "-c", "30", "-o", str(out), str(conf)],
                                capture_output=True, text=True)
        print((result.stdout + result.stderr).strip())
        if result.returncode:
            sys.exit(1)
        print(f"{args.variant}: {len(files)} files, {out.stat().st_size} bytes, no neverallow violation")


if __name__ == "__main__":
    main()
