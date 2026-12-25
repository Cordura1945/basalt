#!/usr/bin/env python3
"""Check a kernel .config against the Android requirements and Basalt's hardening list.

Usage: check_kernel_config.py <.config> <kernel/configs/t/android-4.14> <basalt-hardening.config>
"""
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path


def parse(path):
    config = {}
    for line in Path(path).read_text().splitlines():
        if m := re.fullmatch(r"(CONFIG_\w+)=(.*)", line.strip()):
            config[m[1]] = m[2]
        elif m := re.fullmatch(r"# (CONFIG_\w+) is not set", line.strip()):
            config[m[1]] = "n"
    return config


def main():
    config_path, android_dir, hardening = sys.argv[1:]
    config = parse(config_path)
    errors = []

    def compare(source, key, wanted):
        value = config.get(key, "n")
        if value != wanted and not (wanted == "y" and value == "m"):
            errors.append(f"{source}: {key} is {value}, required {wanted}")

    count = 0
    android_dir = Path(android_dir)
    for key, wanted in parse(android_dir / "android-base.config").items():
        compare("android-base", key, wanted)
        count += 1
    # The file has no root element.
    conditional = (android_dir / "android-base-conditional.xml").read_text()
    for group in ET.fromstring(f"<matrix>{conditional}</matrix>").iter("group"):
        conditions = [(c.findtext("key"), c.findtext("value"))
                      for c in group.findall("conditions/config")]
        if all(config.get(k, "n") == v for k, v in conditions):
            for item in group.findall("config"):
                compare("android-base-conditional", item.findtext("key"), item.findtext("value"))
                count += 1
    for key, wanted in parse(hardening).items():
        compare("basalt-hardening", key, wanted)
        count += 1

    print("\n".join(errors))
    print(f"{count} options checked, {len(errors)} differ")
    sys.exit(bool(errors))


if __name__ == "__main__":
    main()
