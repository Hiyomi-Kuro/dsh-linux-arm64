#!/usr/bin/env python3
"""Inspect an unpacked DSH ARM64 tree or extracted package for ELF/glibc compatibility.

Fails on:
  * any ELF binary whose e_machine is not AArch64 (183);
  * any PE/Mach-O binary or foreign-platform library file;
  * GLIBC symbol versions newer than the configured maximum (default 2.35);
  * GLIBCXX/CXXABI symbol versions newer than the configured maximum
    (default GLIBCXX_3.4.30 / CXXABI_1.3.13, Ubuntu 22.04's libstdc++);
  * missing required desktop/runtime files.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

AARCH64 = 183
FOREIGN_EXTENSIONS = {".dll", ".dylib", ".pdb", ".exp", ".lib"}

REQUIRED_PATHS = [
    "usr/bin/dsh",
    "usr/bin/dsh-proot",
    "usr/share/applications/deepseek-harness.desktop",
    "usr/share/icons/hicolor/scalable/apps/deepseek-harness.svg",
    "usr/share/doc/dsh/copyright",
    "usr/share/doc/dsh/THIRD_PARTY_NOTICES.md",
    "opt/deepseek-harness/deepseek-harness",
    "opt/deepseek-harness/resources/app.asar",
    "opt/deepseek-harness/resources/runtime/versions.json",
    "opt/deepseek-harness/resources/runtime/primary-runtime/runtime.json",
    "opt/deepseek-harness/resources/runtime/primary-runtime/dependencies/node/bin/node",
    "opt/deepseek-harness/resources/runtime/cli/bin/dsh",
]


def version_tuple(value: str) -> tuple[int, ...]:
    parts = []
    for piece in value.split("."):
        try:
            parts.append(int(piece))
        except ValueError:
            parts.append(0)
    return tuple(parts)


def parse_max(specs: list[str]) -> tuple[int, ...] | None:
    if not specs:
        return None
    best = max((version_tuple(s) for s in specs))
    return best


def read_file_prefix(path: Path, length: int) -> bytes:
    with path.open("rb") as handle:
        return handle.read(length)


def elf_machine(path: Path) -> tuple[str, int | None, str]:
    """Return (kind, machine, detail). kind is elf/macho/pe/other."""
    head = read_file_prefix(path, 64)
    if head[:4] == b"\x7fELF":
        if len(head) < 20:
            return "elf", None, "truncated ELF"
        elf_class = head[4]
        data = head[5]
        if elf_class != 2 or data != 1:
            return "elf", None, f"unexpected ELF class={elf_class} data={data}"
        machine = struct.unpack_from("<H", head, 18)[0]
        return "elf", machine, "ELF64 little-endian"
    if head[:4] in (b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xce\xfa\xed\xfe"):
        return "macho", None, "Mach-O header"
    if head[:2] == b"MZ" and len(head) >= 0x40:
        pe_offset = struct.unpack_from("<I", head, 0x3C)[0]
        try:
            with path.open("rb") as handle:
                handle.seek(pe_offset)
                sig = handle.read(4)
            if sig == b"PE\x00\x00":
                return "pe", None, "PE/COFF header"
        except OSError:
            pass
    return "other", None, ""


def version_needs(path: Path) -> dict[str, set[str]]:
    result: dict[str, set[str]] = {"GLIBC": set(), "GLIBCXX": set(), "CXXABI": set()}
    proc = subprocess.run(
        ["readelf", "--wide", "--version-info", str(path)],
        capture_output=True, text=True, check=False,
    )
    if proc.returncode != 0:
        return result
    for match in re.finditer(r"Name:\s*(GLIBC|GLIBCXX|CXXABI)_([0-9][0-9.]*)", proc.stdout):
        result[match.group(1)].add(match.group(2).rstrip("."))
    return result


def scan(root: Path, max_glibc: str, max_glibcxx: str, max_cxxabi: str) -> dict:
    elfs = []
    foreign = []
    errors = []
    max_glibc_seen: tuple[int, ...] = (0,)
    max_glibcxx_seen: tuple[int, ...] = (0,)
    max_cxxabi_seen: tuple[int, ...] = (0,)
    glibc_limit = version_tuple(max_glibc)
    glibcxx_limit = version_tuple(max_glibcxx)
    cxxabi_limit = version_tuple(max_cxxabi)

    for dirpath, dirnames, filenames in os.walk(root):
        dirnames.sort()
        for name in sorted(filenames):
            path = Path(dirpath) / name
            if path.is_symlink() or not path.is_file():
                continue
            rel = path.relative_to(root).as_posix()
            suffix = path.suffix.lower()
            if suffix in FOREIGN_EXTENSIONS:
                foreign.append({"path": rel, "reason": f"foreign extension {suffix}"})
                continue
            kind, machine, detail = elf_machine(path)
            if kind == "other":
                continue
            if kind != "elf":
                foreign.append({"path": rel, "reason": detail or kind})
                continue
            if machine != AARCH64:
                errors.append(f"non-AArch64 ELF: {rel} (e_machine={machine}, expected {AARCH64})")
                continue
            needs = version_needs(path)
            all_versions = set()
            for versions in needs.values():
                all_versions.update(versions)
            local_max_glibc = parse_max(sorted(needs["GLIBC"]))
            local_max_glibcxx = parse_max(sorted(needs["GLIBCXX"]))
            local_max_cxxabi = parse_max(sorted(needs["CXXABI"]))
            if local_max_glibc is not None:
                max_glibc_seen = max(max_glibc_seen, local_max_glibc)
                if local_max_glibc > glibc_limit:
                    errors.append(
                        f"GLIBC too new in {rel}: requires GLIBC_{'.'.join(map(str, local_max_glibc))} > {max_glibc}"
                    )
            if local_max_glibcxx is not None:
                max_glibcxx_seen = max(max_glibcxx_seen, local_max_glibcxx)
                if local_max_glibcxx > glibcxx_limit:
                    errors.append(
                        f"GLIBCXX too new in {rel}: requires GLIBCXX_{'.'.join(map(str, local_max_glibcxx))} > {max_glibcxx}"
                    )
            if local_max_cxxabi is not None:
                max_cxxabi_seen = max(max_cxxabi_seen, local_max_cxxabi)
                if local_max_cxxabi > cxxabi_limit:
                    errors.append(
                        f"CXXABI too new in {rel}: requires CXXABI_{'.'.join(map(str, local_max_cxxabi))} > {max_cxxabi}"
                    )
            elfs.append({
                "path": rel,
                "size": path.stat().st_size,
                "machine": "AArch64",
                "glibc": sorted(all_versions, key=version_tuple)[-8:],
            })

    for p in FOREIGN_EXTENSIONS:
        for found in root.rglob(f"*{p}"):
            rel = found.relative_to(root).as_posix()
            if not any(item["path"] == rel for item in foreign):
                foreign.append({"path": rel, "reason": f"foreign extension {p}"})
    for item in foreign:
        errors.append(f"foreign-platform file: {item['path']} ({item['reason']})")

    missing = [p for p in REQUIRED_PATHS if not (root / p).exists()]

    return {
        "root": str(root),
        "elf_count": len(elfs),
        "elfs": elfs,
        "foreign": foreign,
        "missing_required": missing,
        "max_glibc": ".".join(map(str, max_glibc_seen)) if max_glibc_seen != (0,) else None,
        "max_glibcxx": ".".join(map(str, max_glibcxx_seen)) if max_glibcxx_seen != (0,) else None,
        "max_cxxabi": ".".join(map(str, max_cxxabi_seen)) if max_cxxabi_seen != (0,) else None,
        "limits": {"GLIBC": max_glibc, "GLIBCXX": max_glibcxx, "CXXABI": max_cxxabi},
        "errors": errors,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("path", help="extracted package root directory")
    parser.add_argument("--max-glibc", default="2.35")
    parser.add_argument("--max-glibcxx", default="3.4.30")
    parser.add_argument("--max-cxxabi", default="1.3.13")
    parser.add_argument("--report")
    args = parser.parse_args()

    root = Path(args.path).resolve()
    report = scan(root, args.max_glibc, args.max_glibcxx, args.max_cxxabi)
    if args.report:
        Path(args.report).write_text(json.dumps(report, indent=2) + "\n")

    for error in report["errors"]:
        print(f"verify-package: ERROR: {error}", file=sys.stderr)
    for missing in report["missing_required"]:
        print(f"verify-package: ERROR: missing required file: {missing}", file=sys.stderr)

    print(
        "verify-package: "
        f"ELF files={report['elf_count']} arch=AArch64 "
        f"max_GLIBC={report['max_glibc']} max_GLIBCXX={report['max_glibcxx']} "
        f"max_CXXABI={report['max_cxxabi']} foreign={len(report['foreign'])} "
        f"missing={len(report['missing_required'])}"
    )
    if report["errors"] or report["missing_required"]:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
