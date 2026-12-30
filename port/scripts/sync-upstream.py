#!/usr/bin/env python3
"""Re-apply the DSH Linux ARM64 port onto a new upstream deepseek-harness revision.

Workflow:
  1. Verify every current upstream-managed project file matches the recorded
     manifest (stops before touching anything if local edits are detected).
  2. Mirror/fetch upstream into .cache/upstream-sync/repo.
  3. Export the requested ref into a staging tree and apply port/patches/*.patch.
     Any patch conflict stops here and writes a detailed report; the project
     tree is left completely untouched.
  4. Copy the patched upstream tree over the project (preserving the project's
     own maintenance files, root README.md/README_zh-CN.md, docs/upstream/,
     port/, dist/, and .github workflow additions), update the manifest and
     UPSTREAM.lock.json, and print a summary.

Usage:
  port/scripts/sync-upstream.py <ref> [--dry-run] [--allow-missing-manifest]
"""

from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LOCK_PATH = ROOT / "UPSTREAM.lock.json"
PATCH_DIR = ROOT / "port" / "patches"
MANIFEST_PATH = ROOT / "port" / "upstream-manifest.sha256"
UPSTREAM_FILES_PATH = ROOT / "port" / "upstream-files.txt"
CACHE_ROOT = ROOT / ".cache" / "upstream-sync"
MIRROR_DIR = CACHE_ROOT / "repo.git"
REPORT_DIR = CACHE_ROOT / "reports"

# Upstream files replaced by project-owned documentation at the repository root.
# Their upstream versions are kept under docs/upstream/.
ROOT_REPLACED = {"README.md", "README.zh.md"}

# Project-owned prefixes/paths that an upstream sync must never delete or overwrite.
PROJECT_OWNED_PREFIXES = (
    "port/",
    "docs/upstream/",
    "docs/arm64/",
    "dist/",
    ".tmp/",
    ".tools/",
    ".cache/",
    ".build-logs/",
)
PROJECT_OWNED_PATHS = {
    "README.md",
    "README_zh-CN.md",
    "UPSTREAM.md",
    "UPSTREAM.lock.json",
}


def run(args: list[str], *, cwd: Path | None = None, check: bool = True,
        capture: bool = True, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        args,
        cwd=str(cwd) if cwd else None,
        check=check,
        text=True,
        capture_output=capture,
        env=env,
    )


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def is_project_owned(rel: str) -> bool:
    if rel in PROJECT_OWNED_PATHS:
        return True
    return any(rel == prefix.rstrip("/") or rel.startswith(prefix) for prefix in PROJECT_OWNED_PREFIXES)


def read_manifest(path: Path) -> dict[str, str]:
    result: dict[str, str] = {}
    if not path.exists():
        return result
    for line in path.read_text().splitlines():
        if not line.strip():
            continue
        digest, rel = line.split("  ", 1)
        result[rel] = digest
    return result


def verify_manifest(manifest: dict[str, str], *, allow_missing: bool) -> list[str]:
    if not manifest:
        if allow_missing:
            return []
        raise SystemExit(
            "sync-upstream: port/upstream-manifest.sha256 is empty or missing; "
            "run port/scripts/refresh-upstream-manifest.py first (or pass --allow-missing-manifest)"
        )
    problems: list[str] = []
    for rel, expected in sorted(manifest.items()):
        path = ROOT / rel
        if expected.startswith("symlink:"):
            target = expected[len("symlink:"):]
            if not path.is_symlink():
                problems.append(f"modified (expected symlink): {rel}")
            elif os.readlink(path) != target:
                problems.append(f"modified symlink target: {rel}")
        elif path.is_symlink() or not path.is_file():
            problems.append(f"missing: {rel}")
        elif sha256_file(path) != expected:
            problems.append(f"modified: {rel}")
    if problems:
        details = "\n".join(f"  {line}" for line in problems)
        raise SystemExit(
            "sync-upstream: local modifications detected in upstream-managed files:\n"
            f"{details}\n"
            "Refusing to overwrite local work. Reconcile/commit these changes or update "
            "port/patches/ and the manifest before syncing."
        )
    return problems


def ensure_mirror(repository: str) -> None:
    CACHE_ROOT.mkdir(parents=True, exist_ok=True)
    if not (MIRROR_DIR / "HEAD").exists():
        if MIRROR_DIR.exists():
            shutil.rmtree(MIRROR_DIR)
        print(f"sync-upstream: cloning mirror of {repository} -> {MIRROR_DIR}")
        run(["git", "clone", "--mirror", repository, str(MIRROR_DIR)], capture=False)
    else:
        print("sync-upstream: updating cached upstream mirror")
        run(["git", "-C", str(MIRROR_DIR), "remote", "set-url", "origin", repository])
        run(["git", "-C", str(MIRROR_DIR), "fetch", "--prune", "origin",
             "+refs/heads/*:refs/heads/*", "+refs/tags/*:refs/tags/*"], capture=False)


def resolve_ref(ref: str) -> str:
    proc = run(["git", "-C", str(MIRROR_DIR), "rev-parse", "--verify", f"{ref}^{{commit}}"], check=False)
    if proc.returncode != 0:
        raise SystemExit(f"sync-upstream: cannot resolve upstream ref {ref!r}: {proc.stderr.strip()}")
    return proc.stdout.strip()


def write_conflict_report(stage: str, patch: Path, result: subprocess.CompletedProcess[str], target_sha: str) -> Path:
    REPORT_DIR.mkdir(parents=True, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    report = REPORT_DIR / f"sync-conflict-{stamp}.txt"
    report.write_text(
        f"DSH upstream sync conflict report\n"
        f"Time: {datetime.datetime.now().isoformat()}\n"
        f"Target upstream commit: {target_sha}\n"
        f"Stage: {stage}\n"
        f"Patch: {patch.name}\n"
        f"Command: {' '.join(result.args)}\n"
        f"Exit code: {result.returncode}\n"
        f"\n--- stdout ---\n{result.stdout}\n"
        f"\n--- stderr ---\n{result.stderr}\n"
    )
    return report


def apply_patches(staged: Path, target_sha: str) -> list[str]:
    patches = sorted(PATCH_DIR.glob("*.patch"))
    applied: list[str] = []
    if not patches:
        print("sync-upstream: warning: no patches in port/patches/")
    # Make the staging tree a throwaway git repository so `git apply` can handle
    # additions/deletions and report exact failing paths.
    run(["git", "init", "-q"], cwd=staged)
    run(["git", "config", "user.email", "sync@localhost"], cwd=staged)
    run(["git", "config", "user.name", "Upstream Sync"], cwd=staged)
    run(["git", "add", "-A"], cwd=staged)
    run(["git", "commit", "-qm", "upstream baseline"], cwd=staged)
    for patch in patches:
        check = run(["git", "apply", "--check", "--verbose", str(patch)], cwd=staged, check=False)
        if check.returncode != 0:
            report = write_conflict_report("git apply --check", patch, check, target_sha)
            print(f"sync-upstream: CONFLICT applying {patch.name}; project tree untouched.", file=sys.stderr)
            print(f"sync-upstream: detailed report: {report}", file=sys.stderr)
            print(check.stderr, file=sys.stderr)
            raise SystemExit(2)
        applied_proc = run(["git", "apply", "--whitespace=nowarn", str(patch)], cwd=staged, check=False)
        if applied_proc.returncode != 0:
            report = write_conflict_report("git apply", patch, applied_proc, target_sha)
            print(f"sync-upstream: CONFLICT applying {patch.name}; project tree untouched.", file=sys.stderr)
            print(f"sync-upstream: detailed report: {report}", file=sys.stderr)
            print(applied_proc.stderr, file=sys.stderr)
            raise SystemExit(2)
        applied.append(patch.name)
        print(f"sync-upstream: applied {patch.name}")
    return applied


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("ref", help="upstream branch, tag, or commit")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--allow-missing-manifest", action="store_true")
    args = parser.parse_args()

    lock = json.loads(LOCK_PATH.read_text())
    repository = lock["repository"]
    old_manifest = read_manifest(MANIFEST_PATH)
    verify_manifest(old_manifest, allow_missing=args.allow_missing_manifest)

    old_files = set()
    if UPSTREAM_FILES_PATH.exists():
        old_files = {line.strip() for line in UPSTREAM_FILES_PATH.read_text().splitlines() if line.strip()}

    ensure_mirror(repository)
    target_sha = resolve_ref(args.ref)
    print(f"sync-upstream: target {args.ref} -> {target_sha}")

    # Get the upstream file list from the mirror before patching the staging tree.
    tree_proc = run(["git", "-C", str(MIRROR_DIR), "ls-tree", "-r", "-z", "--name-only", target_sha])
    upstream_files = sorted(part for part in tree_proc.stdout.split("\0") if part)
    managed_new = sorted(path for path in upstream_files if path not in ROOT_REPLACED)

    # Check collision of new upstream paths with project-owned files before copying.
    for rel in managed_new:
        if is_project_owned(rel):
            raise SystemExit(f"sync-upstream: upstream path {rel} collides with a project-owned path; aborting")
        if rel not in old_files and (ROOT / rel).exists() and rel not in old_manifest:
            raise SystemExit(
                f"sync-upstream: new upstream file {rel} collides with an existing project file; aborting"
            )

    work_root = Path(tempfile.mkdtemp(prefix="sync-", dir=str(CACHE_ROOT)))
    staged = work_root / "staged"
    staged.mkdir()
    try:
        proc = subprocess.Popen(
            ["git", "-C", str(MIRROR_DIR), "archive", target_sha],
            stdout=subprocess.PIPE,
        )
        tar = subprocess.Popen(["tar", "-x", "-C", str(staged)], stdin=proc.stdout)
        assert proc.stdout is not None
        proc.stdout.close()
        tar_rc = tar.wait()
        proc_rc = proc.wait()
        if proc_rc != 0 or tar_rc != 0:
            raise SystemExit(f"sync-upstream: failed to export upstream archive (git={proc_rc}, tar={tar_rc})")

        applied = apply_patches(staged, target_sha)

        package = json.loads((staged / "package.json").read_text())
        version = package.get("version", lock.get("version", ""))
        tag_proc = run(["git", "-C", str(MIRROR_DIR), "describe", "--tags", "--exact-match", target_sha], check=False)
        tag = tag_proc.stdout.strip() if tag_proc.returncode == 0 else lock.get("tag", "")

        # Compute new managed manifest from the patched staging tree.
        new_manifest: dict[str, str] = {}
        for rel in managed_new:
            path = staged / rel
            if not path.exists():
                # A patch deleted an upstream file; keep it out of the manifest.
                continue
            if path.is_symlink():
                # Store symlink target deterministically rather than following it.
                new_manifest[rel] = "symlink:" + os.readlink(path)
            else:
                new_manifest[rel] = sha256_file(path)

        added = sorted(set(new_manifest) - set(old_manifest))
        removed = sorted(set(old_manifest) - set(new_manifest))
        modified = sorted(
            rel for rel in sorted(set(new_manifest) & set(old_manifest))
            if new_manifest[rel] != old_manifest[rel]
        )

        print(
            f"sync-upstream: verified {len(applied)} patch(es); changes: "
            f"{len(added)} added, {len(removed)} removed, {len(modified)} modified"
        )
        for rel in added:
            print(f"  A {rel}")
        for rel in removed:
            print(f"  D {rel}")
        for rel in modified:
            print(f"  M {rel}")

        if args.dry_run:
            print("sync-upstream: dry-run complete; project tree untouched")
            return 0

        # Apply staged managed files into the project.
        for rel in new_manifest:
            src = staged / rel
            dst = ROOT / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            if src.is_symlink():
                if dst.exists() or dst.is_symlink():
                    dst.unlink()
                os.symlink(os.readlink(src), dst)
            else:
                shutil.copy2(src, dst)
        for rel in removed:
            path = ROOT / rel
            if path.is_symlink() or path.exists():
                path.unlink()
            parent = path.parent
            while parent != ROOT and parent.is_dir() and not any(parent.iterdir()):
                parent.rmdir()
                parent = parent.parent

        # Keep archived upstream README copies in docs/upstream/.
        docs_upstream = ROOT / "docs" / "upstream"
        docs_upstream.mkdir(parents=True, exist_ok=True)
        for name in sorted(ROOT_REPLACED):
            src = staged / name
            if src.exists():
                shutil.copy2(src, docs_upstream / name)

        # Update maintenance metadata.
        with MANIFEST_PATH.open("w") as handle:
            for rel in sorted(new_manifest):
                handle.write(f"{new_manifest[rel]}  {rel}\n")
        UPSTREAM_FILES_PATH.write_text("\n".join(upstream_files) + "\n")
        new_lock = {
            "repository": repository,
            "ref": args.ref,
            "commit": target_sha,
            "tag": tag,
            "version": version,
            "fetchedAt": datetime.date.today().isoformat(),
            "sourcePath": lock.get("sourcePath", ""),
        }
        LOCK_PATH.write_text(json.dumps(new_lock, indent=2) + "\n")
        print(f"sync-upstream: updated project to {target_sha} ({version}); re-verify build and regenerate any changed adaptation patches")
        return 0
    finally:
        shutil.rmtree(work_root, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
