# Test and verification record / 测试与验证记录

Date: 2026-12-30. Build host: Debian GNU/Linux 13 (trixie) x86_64, 5 vCPU,
33 GiB RAM, kernel 6.18.64. No root/sudo on the host, no Docker daemon.
ARM64 execution tests used static QEMU 7.2.0 (`qemu-aarch64-static`) plus
PRoot 5.5.0 and an Ubuntu 22.04.5 ARM64 base rootfs; these are emulated
environments and are **not** equivalent to real device tests.

## Matrix

| # | Check | Result | Evidence / notes |
| --- | --- | --- | --- |
| 1 | Official source migration completeness | **PASS** | All 27,228 Git-tracked files from commit `c66d0951286d8351e85186dc50d660ae2703ba4c` present except intentional root README replacements; archived copies at `docs/upstream/README.md` / `README.zh.md`. 27,226 manifest entries; `sync-upstream.py --dry-run` produced the identical tree. Original `.tmp/deepseek-harness` untouched and clean. |
| 2 | License audit | **PASS with recorded restrictions** | Upstream MIT + `THIRD_PARTY_NOTICES.md` preserved and shipped. Recorded proprietary `@anthropic-ai/claude-agent-sdk*` (Anthropic terms; redistribution warning), MPL-2.0 LibreOffice kit source links, LGPL libvips notice. See `LICENSE_AUDIT.md`. |
| 3 | Full repository build (`--profile local`) | **PASS** | `package-target` ran `scripts/build.ts --stage-dsh-docs --profile local`: 10/10 gates passed; TypeScript host aggregate check separately passed (`tsc -p tsconfig.host.json`). |
| 4 | Targeted upstream desktop tests | **PASS** | `vitest run` on `desktop-build-paths`, `package-target`, `package-target-stages`, `runtime-file-policy`, `runtime-preparation`, `prepared-runtime-smoke`: 126 tests passed after updating `desktop-build-paths` for the new `linux-arm64` target. |
| 5 | ARM64 desktop payload build | **PASS** | Electron 44.11.5 ARM64 downloaded; packaged `resources/app.asar`, unpacked native modules, `resources/runtime/primary-runtime` (Node 24.22.3 + Python 3.12.14 + locked wheels), CLI launchers, `versions.json`. Build log: `.build-logs/pipeline-1.log`. |
| 6 | ARM64 native/system source compile | **PASS** | `port/scripts/build-native-arm64.sh` with pinned Zig 0.14.1 + patchelf 0.19.3: built `landlock-run` (static musl), `glibc/system.node`, `musl/system.node`; `verify-launcher-binary.mjs` passed (3 AArch64 binaries). `glibc/system.node` max GLIBC 2.17; addon loaded and `tryLock` returned errno 0 in arm64 Node 24.22.3 under QEMU. Landlock `--probe` returned 125 ("not enforced") in this container (kernel/LSM environment limitation; same behavior expected on x64). |
| 7 | sharp ARM64 GLib isolation fix | **PASS (emulated)** | Unpatched sharp under ARM64 Electron produced 105 `GLib-GObject-CRITICAL` assertions in PNG/JPEG round-trip; patched package (`libsharp-glib-shim.so` + DF_SYMBOLIC libvips + renamed 7 GLib dynsym refs) produced **0** critical warnings and correct 32x32 RGB decode. |
| 8 | DEB build | **PASS** | `port/scripts/build-deb.sh` → `dist/dsh_0.4.1-alpha.1_arm64.deb`; size 267540992 bytes (256M); SHA-256 `ee1915140ed21a4291d75cdd79373c3f02ce739d169003319615934285bea6d4`. `dpkg-deb -I/-c` valid; Package `dsh`, Version `0.4.1-alpha.1`, Architecture `arm64`; Maintainer/Depends populated; no systemd commands in maintainer scripts. |
| 9 | DEB static architecture/glibc verification | **PASS** | `verify-deb.sh` + `verify-package.py`: 133 ELF files, all AArch64; max GLIBC 2.34 (limit 2.35); max GLIBCXX 3.4.22 (limit 3.4.30); max CXXABI 1.3.11 (limit 1.3.13); 0 PE/Mach-O/foreign extensions; required paths present. Windows-only `pnpm`/`pip` helper `.exe` files removed at packaging. `chrome-sandbox` archived mode 4755. |
| 10 | SHA-256 verification | **PASS** | `sha256sum -c` passed for both `dist/dsh_0.4.1-alpha.1_arm64.deb.sha256` and `dist/SHA256SUMS`. |
| 11 | Emulated Ubuntu 22.04 ARM64 package install/upgrade | **PARTIAL / emulated** | In QEMU+PRoot rootfs (Ubuntu 22.04.5 arm64): `dpkg -i --force-depends` installed and upgraded the package; package `postinst` ran; `dsh --version` → `0.4.1-alpha.1`; `dsh --help` exit 0; patched sharp runtime verified. `apt` dependency configuration could not complete in this synthetic PRoot rootfs because PRoot cannot fake `fchownat` for third-party postinst (`dbus`, `fontconfig`, `systemd`); this is a test-harness limitation. Full `apt install ./dsh...deb` / Xvfb GUI / reinstall / uninstall is implemented in `port/tests/ci-install-uninstall.sh` for native ARM64 CI. |
| 12 | Emulated `dsh web` Host startup | **UNVERIFIED** | Under QEMU the Host process consumed CPU for >100 s without opening its port before the test timeout; too slow/heavy for user-mode emulation. Native CI runs upstream packaged runtime Host smoke (CLI plugin install/remove, Office conversion, frontend HTTP) and Xvfb GUI smoke. |
| 13 | Real Ubuntu 22.04 ARM64 / Termux device | **UNVERIFIED** | No physical ARM64 device or Termux connection in this environment. Steps and expected output documented in README; QR/PRoot/X11/VNC/QEMU emulation results must not be treated as real-device verification. |
| 14 | GUI rendering / UI display | **UNVERIFIED** | Requires X11/Wayland/GPU/real device; CI workflow uses Xvfb for an automated start/stay-alive check only, not visual QA. |
| 15 | PRoot compatibility on real hardware | **UNVERIFIED** | `dsh-proot` flag behavior verified with stub app; emulated PRoot run verified package CLI/sharp. Real Termux + proot-distro + Termux:X11 / VNC remains to be verified on device. |
| 16 | Core functionality under native ARM64 | **PARTIAL (emulated)** | CLI (`--version`, `--help`), Node 24.22.3, Python/Office runtime files, sharp image pipeline and native addon load verified under QEMU. Full native host smoke (plugin install/remove, Office conversion, PTY, ripgrep, koffi, HTML) is configured in CI but not executed in this session. |
| 17 | GitHub Actions workflow | **WRITTEN / NOT EXECUTED** | `.github/workflows/linux-arm64-deb.yml` and `upstream-check.yml` syntax checked locally; no push/remote run performed (task prohibits unauthorized push/release). Release upload is opt-in via `DSH_ARM64_ENABLE_RELEASE=true`. |
| 18 | Upstream check/sync tooling | **PASS (local)** | `check-upstream.sh` against GitHub: up to date. `sync-upstream.py master --dry-run`: 3 patches applied cleanly, 0 differences from project. Conflict simulation: exit 2, project untouched, detailed report written. |
| 19 | Security check | **PASS** | No tokens/keys added; `dsh-proot` is the only sandbox-disabling launcher (scoped, documented); standard launcher uses `chrome-sandbox` 4755; workflow minimal permissions; release write only in opt-in job. |
| 20 | `port/tests/test-port-scripts.sh` | **PASS** | Shell/Python syntax, metadata/docs presence, `dsh`/`dsh-proot` wrapper flag behavior verified via stub app. |

## Exact build/test commands used

```bash
export PATH="$PWD/.tools/pnpm/node_modules/.bin:$HOME/.local/opt/node/bin:$PATH"
pnpm install --frozen-lockfile
port/scripts/build-native-arm64.sh
port/scripts/build-deb.sh

pnpm exec tsc -p tsconfig.host.json
pnpm exec vitest run \
  apps/desktop/tests/desktop-build-paths.spec.ts \
  apps/desktop/tests/package-target.spec.ts \
  apps/desktop/tests/package-target-stages.spec.ts \
  apps/desktop/tests/runtime-file-policy.spec.ts \
  apps/desktop/tests/runtime-preparation.spec.ts \
  apps/desktop/tests/prepared-runtime-smoke.spec.ts

port/scripts/verify-deb.sh dist/dsh_0.4.1-alpha.1_arm64.deb \
  --report dist/verify-report.json
port/tests/test-port-scripts.sh
port/scripts/check-upstream.sh
python3 port/scripts/sync-upstream.py master --dry-run
```

QEMU/proot emulation commands (inside ignored `.tools/arm64-test/`):

```bash
qemu-aarch64-static -L rootfs node -p "process.versions.node + ' ' + process.arch"
# -> 24.22.3 arm64

# arm64 Node + source-built glibc flock addon:
qemu-aarch64-static -L rootfs \
  apps/desktop/.desktop-build/targets/linux-arm64/runtime/primary-runtime/dependencies/node/bin/node \
  /tmp/test-flock.cjs native/system/packages/linux-arm64/bin/glibc/system.node
# -> tryLock errno=0 / flock-ok

# Installed package CLI under emulated Ubuntu 22.04 ARM64:
proot -0 -r rootfs -q "$PWD/qemu-aarch64-static" -b /dev -b /proc -b /sys \
  -w /root /usr/bin/dsh --version
# -> 0.4.1-alpha.1

# Installed package Electron + sharp round-trip (with patched runtime):
ELECTRON_RUN_AS_NODE=1 /opt/deepseek-harness/deepseek-harness /root/sharp-test2.cjs
# -> png 560 / jpg 2401 / decoded 32 32 3 3072; 0 GLib critical warnings
```

## Unverified items and how to verify

1. **Native Ubuntu 22.04 ARM64 CI**: push/run
   `.github/workflows/linux-arm64-deb.yml` (or run `sudo bash
   port/tests/ci-install-uninstall.sh dist` on an ARM64 host). It installs the
   DEB via `apt`, checks CLI, launches the app under Xvfb for 25 s, reinstalls,
   removes, and verifies `~/.dsh` user data survives.
2. **Real Termux + proot-distro**: follow the README steps; verify
   `apt install ./dsh_...deb`, `dsh-proot` with Termux:X11 and VNC, wake-lock,
   and GUI interaction; check `dsh web --no-open` in browser/Termux.
3. **Real LLM/agent/Office/tool flows**: require user credentials (not
   included); upstream tests cover keyless runtime fixtures on native ARM64 CI.
4. **GPU/software rendering**: test with `DSH_PROOT_ALLOW_GPU=1` vs default
   `--disable-gpu`; hardware acceleration is expected unavailable in many
   PRoot/Android setups.
5. **GitHub Release flow**: create a `v*` tag only after setting repository
   variable `DSH_ARM64_ENABLE_RELEASE=true` and confirming redistribution
   rights for all bundled components (especially Anthropic payload).
