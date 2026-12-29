#!/usr/bin/env python3
"""Stop installing proprietary files that a Wi-Fi tablet does not need.

Edits sm8150-common-vendor.mk and Android.bp in vendor/xiaomi/sm8150-common in place. The
files stay in the repository, they are just no longer part of the images. The definitions in
Android.bp have to go as well, some of them need libraries that only LineageOS has. After the edit, the
dynamic dependencies of all remaining ELF files are checked: a removed library that
something still needs is an error, not a warning. The same goes for a removed program that an
installed start file runs, unless trim-vendor-unused-services.txt lists it.

Usage: trim_vendor.py [--check] <device common tree> <vendor common tree> [other vendor trees...]
"""
import argparse
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent


def read_sections(path):
    sections, current = {}, None
    for raw in path.read_text().splitlines():
        line = raw.strip()
        if line.startswith("# "):
            current = line[2:]
            sections.setdefault(current, [])
        elif line and not line.startswith("#"):
            source = re.split(r"[;|]", line)[0].lstrip("-")
            sections[current].append(source.split(":")[-1])
    return sections


def read_denylist(path):
    out = []
    for line in path.read_text().splitlines():
        if line.strip() and not line.startswith("#"):
            out.append(line.rsplit(" | ", 1)[0].strip())
    return out


def read_modules(blueprint):
    """Maps a module name to the proprietary paths it is built from."""
    modules = {}
    for block in re.split(r"\n(?=[a-z_]+ \{\n)", blueprint.read_text()):
        name = re.search(r'\n    name: "([^"]+)"', block)
        if not name:
            continue
        sources = re.findall(r'"proprietary/([^"]+)"', block)
        if sources:
            modules[name[1]] = set(sources)
    return modules


def drop_modules(text, names):
    """Removes the definitions of these modules from the text of a blueprint."""
    blocks = re.split(r"\n(?=[a-z_]+ \{\n)", text)
    kept = [b for b in blocks
            if not ((name := re.search(r'\n    name: "([^"]+)"', b)) and name[1] in names)]
    if len(blocks) - len(kept) != len(names):
        sys.exit("some definitions in Android.bp were not found or exist twice")
    return "\n".join(kept)


def needed(path):
    result = subprocess.run(["readelf", "-dW", str(path)], capture_output=True, text=True)
    if result.returncode:
        sys.exit(f"readelf can't read {path}: {result.stderr.strip()}")
    return set(re.findall(r"\(NEEDED\).*\[([^\]]+)\]", result.stdout))


def started_programs(start_files):
    """The vendor programs that these start files run."""
    programs = set()
    for path in start_files:
        for program in re.findall(r"^\s*service\s+\S+\s+(\S+)", path.read_text(), re.M):
            programs.add(program.removeprefix("/system").removeprefix("/"))
    return programs


def is_elf(path):
    with path.open("rb") as f:
        return f.read(4) == b"\x7fELF"


def bits(path):
    with path.open("rb") as f:
        return 64 if f.read(5)[4] == 2 else 32


def key(root, path, name=None):
    """Programs only find libraries on their own side, vendor or system."""
    vendor = path.relative_to(root).parts[0] in ("vendor", "odm")
    return bits(path), vendor, name or path.name


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="only check, do not write")
    parser.add_argument("device_tree", type=Path)
    parser.add_argument("vendor_tree", type=Path)
    parser.add_argument("other_vendor_trees", type=Path, nargs="*")
    args = parser.parse_args()

    sections = read_sections(args.device_tree / "proprietary-files.txt")
    removed = set()
    for name in read_denylist(HERE / "trim-vendor-sections.txt"):
        if name not in sections:
            sys.exit(f"section '{name}' does not exist, upstream has changed")
        removed.update(sections[name])

    keep_file = HERE / "trim-vendor-keep.txt"
    keep = {l.split("#")[0].strip() for l in keep_file.read_text().splitlines()} - {""}
    unknown = keep - removed
    if unknown:
        sys.exit(f"entries in {keep_file.name} are not needed: {sorted(unknown)}")
    removed -= keep

    modules = read_modules(args.vendor_tree / "Android.bp")
    dropped, partial = set(), set()
    for name, sources in modules.items():
        if sources <= removed:
            dropped.add(name)
        elif sources & removed:
            partial.add(name)
    if partial:
        sys.exit(f"modules are only partly covered by the list: {sorted(partial)}")

    makefile = next(args.vendor_tree.glob("*-vendor.mk"))
    kept_lines, count = [], 0
    for line in makefile.read_text().splitlines():
        entry = line.strip().rstrip("\\").strip()
        copy = re.match(r"vendor/xiaomi/[^/]+/proprietary/([^:]+):", entry)
        if (copy and copy[1] in removed) or entry in dropped or entry.split(":")[-1] in dropped:
            count += 1
            continue
        kept_lines.append(line)

    # The makefile leaves these out already, but some of them need files that were just removed.
    fm = {p for v in read_sections(args.device_tree / "proprietary-files-fm.txt").values() for p in v}
    unused = {name for name, sources in modules.items() if sources <= fm}

    installed_paths = {p for n, s in modules.items() if n not in dropped | unused for p in s}
    installed_paths |= {m[1] for l in kept_lines
                        if (m := re.match(r"\s*vendor/xiaomi/[^/]+/proprietary/([^:]+):", l))} - fm
    root = args.vendor_tree / "proprietary"
    removed_libs = {key(root, root / p) for p in removed
                    if (root / p).is_file() and is_elf(root / p)}
    files = [(root, root / p) for p in installed_paths if (root / p).is_file()]
    for tree in args.other_vendor_trees:
        files += [(tree / "proprietary", p) for p in (tree / "proprietary").rglob("*") if p.is_file()]

    idle = set(read_denylist(HERE / "trim-vendor-unused-services.txt"))
    start_files = [*args.device_tree.rglob("*.rc"), *(f for _, f in files if f.suffix == ".rc")]
    started = started_programs(start_files) & removed
    if started != idle:
        sys.exit("trim-vendor-unused-services.txt does not match the start files: "
                 f"{sorted(started ^ idle)}")

    files = sorted((r, f) for r, f in files if is_elf(f))
    installed_libs = {key(r, f) for r, f in files}
    errors = []
    for r, f in files:
        for lib in needed(f):
            wanted = key(r, f, lib)
            if wanted in removed_libs and wanted not in installed_libs:
                errors.append(f"{f} needs {lib}")
    if errors:
        print("\n".join(errors))
        sys.exit(f"{len(errors)} dependencies on removed files")

    blueprint = args.vendor_tree / "Android.bp"
    definitions = drop_modules(blueprint.read_text(), dropped | unused)
    if not args.check:
        blueprint.write_text(definitions)
        makefile.write_text("\n".join(kept_lines) + "\n")
    print(f"removed {count} entries, {len(removed)} files; "
          f"{len(installed_libs)} ELF files left, no broken dependency")


if __name__ == "__main__":
    main()
