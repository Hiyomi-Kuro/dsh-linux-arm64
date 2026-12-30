#!/usr/bin/env python3
"""Regenerate port/upstream-files.txt and port/upstream-manifest.sha256.

Used by maintainers after updating port/patches or changing project-owned files.
Reads the baseline source clone at .tmp/deepseek-harness (or UPSTREAM.lock.json's
sourcePath) to enumerate upstream files, then hashes the corresponding files in
the project tree.
"""

from __future__ import annotations

import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LOCK = json.loads((ROOT / "UPSTREAM.lock.json").read_text())
SOURCE = ROOT / LOCK.get("sourcePath", ".tmp/deepseek-harness")
ROOT_REPLACED = {"README.md", "README.zh.md"}


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    if not (SOURCE / ".git").exists():
        print(f"refresh-upstream-manifest: baseline clone not found at {SOURCE}", file=sys.stderr)
        return 1
    raw = subprocess.run(
        ["git", "-C", str(SOURCE), "ls-tree", "-r", "-z", "--name-only", LOCK["commit"]],
        check=True, capture_output=True,
    ).stdout
    files = sorted(part.decode("utf-8") for part in raw.split(b"\0") if part)
    (ROOT / "port" / "upstream-files.txt").write_text("\n".join(files) + "\n")

    missing = []
    rows = []
    for rel in files:
        if rel in ROOT_REPLACED:
            continue
        path = ROOT / rel
        if not path.exists():
            missing.append(rel)
            continue
        if path.is_symlink():
            rows.append(f"symlink:{path.readlink()}  {rel}")
        else:
            rows.append(f"{sha256_file(path)}  {rel}")
    if missing:
        print("refresh-upstream-manifest: missing project files:\n  " + "\n  ".join(missing), file=sys.stderr)
        return 1
    (ROOT / "port" / "upstream-manifest.sha256").write_text("\n".join(rows) + "\n")
    print(f"refresh-upstream-manifest: wrote {len(files)} upstream file paths and {len(rows)} manifest entries")
    return 0


if __name__ == "__main__":
    sys.exit(main())
