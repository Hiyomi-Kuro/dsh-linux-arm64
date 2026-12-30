# Upstream source record / 上游源码记录

This repository is based on the official DeepSeek Harness source repository.
It is not a replacement implementation and does not use third-party desktop
projects.

## Baseline

| Field | Value |
| --- | --- |
| Upstream repository | https://github.com/deepseek-ai/deepseek-harness.git |
| Branch / Ref | `master` |
| Commit | `c66d0951286d8351e85186dc50d660ae2703ba4c` |
| Tag | `dsh-v0.4.1-alpha.1` |
| Product version | `0.4.1-alpha.1` |
| Commit date | 2026-12-29 20:29:57 +0800 |
| Upstream license | MIT (`LICENSE`, Copyright (c) 2026 DeepSeek) |
| Original clone preserved at | `.tmp/deepseek-harness/` (never modified, `.git` intact) |

Machine-readable copy of the baseline: [`UPSTREAM.lock.json`](UPSTREAM.lock.json).
Upstream file list at the baseline: `port/upstream-files.txt` (27,228 tracked
files, NUL-safe listing so Unicode paths are preserved exactly).

## Source migration

1. The complete upstream working tree at the baseline commit was archived
   from `.tmp/deepseek-harness` (excluding `.git`) and extracted into this
   project root. Upstream `.git`, local secrets/credentials, caches, and build
   outputs were not copied.
2. The upstream `README.md` and `README.zh.md` are archived verbatim at
   `docs/upstream/README.md` and `docs/upstream/README.zh.md`. The root
   `README.md` was replaced by this fork's documentation and root
   `README.zh.md` was removed from the root (it remains preserved under
   `docs/upstream/`); both are project-owned documentation paths, not part of
   the upstream managed manifest.
3. All other upstream files are present at their original paths. The port
   manifest records the SHA-256 of every upstream-managed file in the project
   tree (`port/upstream-manifest.sha256`, 27,226 entries = 27,228 upstream files
   minus the two archived root README files).
4. Upstream files that this port intentionally modifies are listed below and
   recorded as patches under `port/patches/`. Project-only maintenance files
   live under `port/`, `docs/arm64/`, `docs/upstream/`, `.github/workflows/`
   (new files only), and root project docs.

## Adaptation patches

Patches apply cleanly to a fresh export of the baseline commit with
`git apply` in ascending order. They are grouped by concern:

1. `port/patches/0001-add-linux-arm64-desktop-target.patch`
   - `apps/desktop/scripts/desktop-build-paths.mjs` and `.d.mts`: add
     `linux-arm64` packaging target, keep upstream auto-update/publishing type
     `DesktopBuildTarget` unchanged and add `DesktopPackagingTarget`; map
     `linux-arm64-unpacked`.
   - `apps/desktop/scripts/package-target.ts`: add `linux-arm64` target
     (`--linux --arm64`), allow Linux x64/ARM64 hosts, reject release/update
     mode for the unofficial target, keep local/unsigned mode working.
   - `package.json`, `apps/desktop/package.json`: add
     `package:desktop:linux:arm64[:local]` and
     `package:linux:arm64[:local]` scripts.
   - `apps/desktop/tests/desktop-build-paths.spec.ts`: cover `linux-arm64` and
     keep unsupported-target rejection covered.
   - `.gitignore`: ignore project build/cache directories (`.tmp`, `.tools`,
     `.build-logs`, `dist`, port cache/reports).
2. `port/patches/0002-cross-arch-runtime-and-smoke.patch`
   - `apps/desktop/scripts/prepare-runtime.ts`: on Linux x64 -> ARM64
     cross-builds, probe Electron's embedded Node version with the workspace
     Electron binary (same pinned Electron release) instead of executing the
     ARM64 binary on the x64 host. Windows behavior preserved.
   - `apps/desktop/scripts/prepare-dsh.ts`: run the runtime pnpm install under
     the host workspace Electron when target CPU differs from host CPU, so the
     target ARM64 runtime packages can be resolved on x64; invoke
     `port/scripts/patch-sharp-arm64.sh` on the materialized runtime before
     manifest sealing/smoke so hashes and smoke checks cover patched files.
   - `apps/desktop/scripts/smoke-prepared-runtime.ts`: defer ARM64 execution on
     an x64 Linux host (same policy as upstream Windows cross-builds) while
     still verifying the runtime descriptor/archive. Native ARM64 hosts run the
     full official smoke.
3. `port/patches/0003-linux-arm64-runtime-packaging.patch`
   - `apps/desktop/scripts/electron-builder-config.mjs`: make the unpack glob
     for `@deepseek-ai/node-addon-system-linux-<arch>/bin/landlock-run`
     architecture-aware instead of hardcoded `linux-x64`.
   - `apps/desktop/scripts/runtime-file-policy.ts`: omit
     `@deepseek-ai/libreoffice-kit/frame-forwarding/prebuilds/<platform>-<arch>`
     directories for other platforms (Linux has no prebuilds for that helper),
     keeping the sealed runtime free of foreign-platform native binaries.

Additional project-only ARM64 assets (not upstream files):

- `port/scripts/patch-sharp-arm64.sh` + `port/native/sharp-glib-shim.c`:
  binary-level GLib isolation for sharp/libvips under ARM64 Electron (upstream
  only ships `@janhapke/sharp-electron` for Linux x64).
- `port/scripts/build-native-arm64.sh`: source build of `native/system` ARM64
  artifacts (Zig 0.14.1 cross-compile on x64; native `musl-gcc` on ARM64).
- `port/scripts/build-deb.sh`, `package-deb.sh`, `verify-deb.sh`,
  `verify-package.py`: reproducible DEB packaging and verification.
- `port/packaging/`: `dsh`, `dsh-proot`, desktop entry, postinst/postrm.
- `port/tests/`: launcher tests and ARM64 install/uninstall CI test.
- `.github/workflows/linux-arm64-deb.yml`,
  `.github/workflows/upstream-check.yml`.
- `docs/arm64/`: license audit, Termux/PRoot/CI/testing records.

## Upstream sync workflow

1. `port/scripts/check-upstream.sh [--json] [--github-output]` compares
   `UPSTREAM.lock.json` with upstream `master` and the latest `dsh-v*` tag; it
   only reads remote refs.
2. `python3 port/scripts/sync-upstream.py <ref> [--dry-run]`:
   - verifies every upstream-managed project file against
     `port/upstream-manifest.sha256` and aborts if local modifications exist;
   - updates a cached mirror in `.cache/upstream-sync/repo.git`;
   - exports the target commit into a throwaway staging tree, initializes a
     temporary Git repo, and applies `port/patches/*.patch` in order;
   - on any patch conflict, stops before touching the project tree and writes a
     detailed report to `.cache/upstream-sync/reports/sync-conflict-*.txt`;
   - after success, copies the patched tree into the project while preserving
     project-owned paths (`port/`, `docs/arm64/`, `docs/upstream/`, `dist/`,
     root fork docs, workflow additions, build caches), updates
     `docs/upstream/README*.md`, `port/upstream-files.txt`,
     `port/upstream-manifest.sha256`, and `UPSTREAM.lock.json`.
3. `python3 port/scripts/refresh-upstream-manifest.py` regenerates the manifest
   and upstream file list from the baseline clone (used after editing patches
   or project files).
4. `port/scripts/refresh-upstream-manifest.py` and sync use NUL-delimited Git
   file lists, preserving Unicode file names exactly.
5. `.github/workflows/upstream-check.yml` runs the check weekly, creates or
   updates a tracking issue when upstream changes, and never merges or
   publishes automatically.

### Verification of sync tooling in this session

- `refresh-upstream-manifest.py` generated 27,228 upstream paths and 27,226
  manifest entries.
- `check-upstream.sh` and `check-upstream.sh --json` against GitHub reported
  the lock at `c66d0951286d8351e85186dc50d660ae2703ba4c` as up to date.
- `sync-upstream.py master --dry-run` verified the manifest, applied all three
  patches to a fresh archive of the baseline commit, and reported `0 added, 0
  removed, 0 modified` (patched baseline equals current tree).
- A synthetic bad patch was injected temporarily and `sync-upstream.py
  --dry-run` exited 2, left the project untouched, and wrote
  `.cache/upstream-sync/reports/sync-conflict-*.txt`; the patch was restored.
- `sync-upstream.py` has not been exercised against a newer upstream commit
  because none exists at the time of this build; maintainers must review and
  rebuild after any real upstream sync.
