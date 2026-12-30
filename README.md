# dsh-linux-arm64

**Unofficial Linux ARM64 port and Debian packaging of
[DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) (`dsh`).**

> **Disclaimer**: This is an unofficial community build. It is not affiliated
> with, endorsed by, or published by DeepSeek. All upstream source code,
> branding inside the unmodified application, and third-party packages remain
> the property of their respective authors. The project name uses the "DSH"
> abbreviation to follow the upstream brand guidelines. See
> [`UPSTREAM.md`](UPSTREAM.md) and
> [`docs/arm64/LICENSE_AUDIT.md`](docs/arm64/LICENSE_AUDIT.md).

- 中文文档：[README_zh-CN.md](README_zh-CN.md)
- Upstream baseline: `deepseek-ai/deepseek-harness` commit
  `c66d0951286d8351e85186dc50d660ae2703ba4c`, tag `dsh-v0.4.1-alpha.1`,
  version `0.4.1-alpha.1`
- License: MIT (upstream and fork changes). Upstream `LICENSE`,
  `THIRD_PARTY_NOTICES.md`, and vendored package licenses are preserved. See
  the license audit for proprietary/MPL/LGPL notes.

## What this repository provides

- The complete upstream `deepseek-harness` source tree at the pinned commit
  (27,228 tracked files; upstream `.git`, caches, keys, and build output are
  not copied into the tree). The original clone remains untouched under
  `.tmp/deepseek-harness/`.
- A native **Linux ARM64** desktop packaging target for the official Electron
  desktop application, bundled DSH runtime, Node.js, Python, and Office
  conversion runtime.
- A reproducible ARM64 `.deb` builder:
  `dist/dsh_0.4.1-alpha.1_arm64.deb` with `dsh` / `dsh-proot` commands, desktop
  entry, icons, maintainer scripts without systemd, and SHA-256 files.
- Linux ARM64 native addon source cross-compilation (`native/system`) and a
  binary-level GLib isolation shim for `sharp` under Linux ARM64 Electron.
- GitHub Actions workflow for native Linux ARM64 builds, install/uninstall
  tests, artifacts, version-tag Releases, and scheduled upstream update checks.
- Patch-based upstream sync tooling (`port/patches/`, manifest, check/sync
  scripts) that stops on conflicts instead of silently overwriting work.

## Supported platforms / compatibility matrix

| Environment | Status | Notes |
| --- | --- | --- |
| Ubuntu 22.04 LTS ARM64 (native or PRoot) | **Target** | glibc 2.35; DEB `Architecture: arm64`; verified in emulated QEMU Ubuntu 22.04 for CLI and sharp runtime; native CI workflow provided. |
| Ubuntu 24.04 ARM64 / Debian 12+ ARM64 | Expected compatible | Package requires glibc >= 2.35 and dependencies available on Ubuntu 22.04+; not separately tested in this session. |
| Ubuntu 22.04/24.04 x86_64 build host | Cross-build supported | Produces and statically verifies the ARM64 DEB; target-CPU runtime smoke is deferred and must run on an ARM64 host or CI. |
| Android Termux **without** proot | Not supported | Android Bionic is not glibc Linux; use Termux + proot-distro Ubuntu ARM64. |
| Termux + proot-distro Ubuntu 22.04 ARM64 | Provided launcher, real-device unverified | Use `dsh-proot`; see [Termux + Ubuntu 22.04](#termux--ubuntu-2204-arm64-proot). Chromium sandbox is disabled only by this dedicated launcher. |
| Native physical ARM64 device / GPU / VNC | Unverified | Full device testing requires real hardware; see test table below. |

## Install the DEB

For an existing ARM64 Ubuntu 22.04+ system (standard Debian package install):

```bash
sha256sum -c dsh_0.4.1-alpha.1_arm64.deb.sha256
sudo apt install ./dsh_0.4.1-alpha.1_arm64.deb
```

Inside a root PRoot Ubuntu 22.04 environment (no `sudo` needed when uid 0):

```bash
sha256sum -c dsh_0.4.1-alpha.1_arm64.deb.sha256
apt install ./dsh_0.4.1-alpha.1_arm64.deb
```

Package metadata:

- Package: `dsh`
- Version: `0.4.1-alpha.1`
- Architecture: `arm64`
- Installed payload: `/opt/deepseek-harness/` (~1.2 GiB unpacked)
- Commands: `/usr/bin/dsh`, `/usr/bin/dsh-proot`, `/usr/bin/deepseek-harness`
- Desktop entry: `/usr/share/applications/deepseek-harness.desktop`
- Icons: `/usr/share/icons/hicolor/scalable/apps/deepseek-harness.svg`
  (plus 1024px PNG)
- License/notices: `/usr/share/doc/dsh/{LICENSE,copyright,THIRD_PARTY_NOTICES.md}`

Launching:

```bash
dsh                     # start the desktop application
dsh web --no-open       # official bundled CLI: Web UI profile
dsh plugin --help       # official bundled CLI plugin commands
dsh --version           # CLI version (0.4.1-alpha.1)
dsh-proot               # PRoot-only desktop launcher (see below)
deepseek-harness        # direct Electron binary (advanced flags)
```

`dsh` with no arguments starts the GUI; arguments are forwarded to the
official DSH CLI (`dsh web`, `dsh plugin ...`). The standard launcher keeps
Chromium's sandbox enabled and the package installs a root-owned setuid
`chrome-sandbox` helper (`postinst` re-applies mode `4755` on upgrade). Do not
run `dsh-proot` on a normal Linux desktop.

Uninstall (user data is deliberately preserved):

```bash
sudo apt remove dsh
# or: sudo apt purge dsh   # removes package files only; ~/.dsh and Electron userData stay
```

Upgrade: install the newer `dsh_<version>_arm64.deb` with the same `apt
install ./...` command; the same package name upgrades in place and keeps
user data.

## Termux + Ubuntu 22.04 ARM64 (PRoot)

> Termux native Android is **not** the same environment as Termux's Ubuntu
> PRoot. Everything below runs inside `proot-distro` Ubuntu 22.04 ARM64.

1. Install Termux (F-Droid recommended), Termux:X11, and a proot-distro
   Ubuntu environment:

   ```bash
   pkg update && pkg upgrade
   pkg install proot-distro termux-x11-nightly
   proot-distro install ubuntu-22.04
   # optional desktop shell inside Ubuntu: apt install -y xfce4 xfce4-terminal
   termux-setup-storage   # optional: expose ~/storage and /sdcard
   ```

2. Copy `dsh_0.4.1-alpha.1_arm64.deb` and `dsh_0.4.1-alpha.1_arm64.deb.sha256`
   to the device (for example `/sdcard/Download/`). Log into Ubuntu:

   ```bash
   proot-distro login ubuntu-22.04 --shared-tmp --bind /sdcard:/mnt/sdcard
   ```

3. Inside Ubuntu (root), update APT and install the package:

   ```bash
   apt update
   apt install ./mnt/sdcard/Download/dsh_0.4.1-alpha.1_arm64.deb
   # or copy the .deb to /root first and run: apt install ./dsh_0.4.1-alpha.1_arm64.deb
   ```

   The package's own maintainer scripts do **not** require systemd.
   `apt` may still install normal Ubuntu GTK/dconf/systemd *library packages* as
   dependencies of `libgtk-3-0`; do not start `systemctl` inside PRoot.

4. Start a graphical server in a separate Termux session, then open
   Termux:X11 (or use VNC):

   **Termux:X11**

   ```bash
   # Termux session A
   termux-x11 :0 -ac
   # Open the Termux:X11 app, then in Ubuntu PRoot:
   export DISPLAY=:0
   export XDG_RUNTIME_DIR="${TMPDIR:-/tmp}/dsh-xdg-runtime-$(id -u)"
   dsh-proot
   ```

   **VNC (alternative)**

   ```bash
   # Inside Ubuntu PRoot:
   apt install -y tigervnc-standalone-server xfce4 dbus-x11
   mkdir -p ~/.vnc
   cat > ~/.vnc/xstartup <<'EOF'
   #!/bin/sh
   unset SESSION_MANAGER
   unset DBUS_SESSION_BUS_ADDRESS
   exec xfce4-session
   EOF
   chmod 0755 ~/.vnc/xstartup
   vncserver :1 -geometry 1280x800 -depth 24 -localhost no
   # Connect a VNC client to 127.0.0.1:5901, then:
   DISPLAY=:1 dsh-proot
   ```

   If TigerVNC fails to allocate a virtual display in your PRoot image, run
   `Xvfb :1 -screen 0 1280x800x24 &` and `DISPLAY=:1 dbus-launch
   xfce4-session &` instead, then start `DISPLAY=:1 dsh-proot`.
   If you prefer hardware/software GPU experiments, set
   `DSH_PROOT_ALLOW_GPU=1`; extra Chromium switches can be passed with
   `DSH_PROOT_EXTRA_ARGS="--in-process-gpu"`.

5. PRoot notes and security:

   - `dsh-proot` passes `--no-sandbox --disable-dev-shm-usage
     --disable-gpu-sandbox --disable-gpu --ozone-platform=x11` by default.
     `--no-sandbox` **disables Chromium's process sandbox for this process
     only**; it is required in unprivileged PRoot where user namespaces and
     setuid helpers are unreliable. The normal `dsh`/desktop entry launchers
     keep the sandbox enabled.
   - `--disable-dev-shm-usage` avoids small/custom `/dev/shm` failures.
   - Run `termux-wake-lock` in Termux and disable Android battery optimization
     for Termux so Android does not kill the Host process in the background.
   - Keep the `.deb` in Termux-accessible storage and copy it into the Ubuntu
     filesystem if `/sdcard` is not mounted.
   - D-Bus/portal warnings in PRoot are usually non-fatal; the dedicated
     launcher provides a private `XDG_RUNTIME_DIR`.
   - The built-in shell/terminal/agent tools run inside Ubuntu PRoot and use
     Ubuntu's glibc userland; they are not Termux Bionic binaries.

## Build from source locally

Prerequisites (build host):

- Linux x86_64 or ARM64 with `bash`, `python3`, `tar`, `xz`, `dpkg-deb`,
  `curl`, `make`, `gcc`/`g++` (Node-API host addon), `git`
- Node.js `24.22.3` (or another version accepted by root `engines`:
  `^24.22.3 || >=26.13.1`)
- pnpm `11.28.5` (pinned by `packageManager` and `pnpm-lock.yaml`)

```bash
pnpm install --frozen-lockfile

# End-to-end build → DEB → SHA-256 → static verification:
port/scripts/build-deb.sh
# Output: dist/dsh_0.4.1-alpha.1_arm64.deb
#         dist/dsh_0.4.1-alpha.1_arm64.deb.sha256
#         dist/SHA256SUMS
#         dist/verify-report.json, dist/verify-deb.txt, dist/deb-metadata.txt

# Re-package/verify an already built unpacked app:
DSH_SKIP_DESKTOP_BUILD=1 port/scripts/build-deb.sh

# Native ARM64 native/system source build (x86_64 cross uses pinned Zig 0.14.1):
port/scripts/build-native-arm64.sh

# Static/launcher checks that work on any host:
port/tests/test-port-scripts.sh
```

The desktop build command underneath is:

```bash
pnpm --filter @deepseek-ai/dsh-desktop run package:linux:arm64:local -- --dir
```

which runs the official full build/typecheck gates, prepares the ARM64
Electron distribution and locked Node.js/Python/pnpm runtime, applies the
ARM64 sharp/GLib fix, verifies the runtime tree, and produces:

```text
apps/desktop/.desktop-build/targets/linux-arm64/unsigned-artifacts/linux-arm64-unpacked/
```

On an x86_64 host, ARM64 runtime execution checks are deferred (mirroring
upstream's Windows cross-build policy) and the package is verified
statically (ELF architecture, glibc bounds, dependency metadata, hashes). On
an ARM64 host the official runtime smoke (Host startup, plugin install/remove,
Office conversion, sharp, PTY, ripgrep, koffi) runs natively.

Pinned build tools downloaded on demand inside the project (ignored by git):

- Zig `0.14.1` for cross-compiling arm64 native addons/shim (SHA-256 pinned in
  the script)
- patchelf `0.19.3` (SHA-256 pinned in `port/scripts/patch-sharp-arm64.sh`)

## GitHub Actions

Workflow: [`.github/workflows/linux-arm64-deb.yml`](.github/workflows/linux-arm64-deb.yml)

- Triggers: `workflow_dispatch`, pushes to `main`/`master`, pull requests, and
  `v*` tag pushes.
- Runner: `ubuntu-22.04-arm` by default (native Linux ARM64, Ubuntu 22.04);
  override with repository variable `DSH_ARM64_RUNNER` if you have a specific
  ARM64 runner label.
- Permissions: default `permissions: {}`; build job only `contents: read`.
- Steps: checkout, locked pnpm/Node setup, dependency cache (pnpm store +
  Electron/runtime download cache), ARM64 native/system build/tests, full DEB
  build + verification, native ARM64 install/GUI smoke/reinstall/uninstall
  (Xvfb) test, artifact upload.
- Artifacts: DEB, `SHA256SUMS`, `.deb.sha256`, verification report/metadata,
  build log. On failure, logs and packaging-run diagnostics are uploaded as a
  separate failure artifact.
- GitHub Release publishing runs on `v*` tag pushes; that job alone has
  `contents: write`. No secrets/tokens are hardcoded.
- Upstream update check: [`.github/workflows/upstream-check.yml`](.github/workflows/upstream-check.yml)
  runs weekly/manually, only reports updates (opens/updates an issue), and
  never auto-merges or publishes packages.

## Upstream source sync

See [`UPSTREAM.md`](UPSTREAM.md) for full details.

```bash
port/scripts/check-upstream.sh          # compare lock with GitHub, no writes
python3 port/scripts/sync-upstream.py dsh-v0.4.1-alpha.1 --dry-run
python3 port/scripts/sync-upstream.py <new-ref>   # verified staging first
python3 port/scripts/refresh-upstream-manifest.py # after changing patches
```

- Adaptation changes are isolated in `port/patches/*.patch` and applied to a
  clean staging export of the requested upstream commit.
- `port/upstream-manifest.sha256` detects local edits to upstream-managed files
  before syncing; `port/upstream-files.txt` records the upstream file list.
- Patch conflicts stop before touching the project and write a detailed report
  under `.cache/upstream-sync/reports/`.

## Known issues and limitations

1. **Auto-update / GitHub Releases for this fork**: upstream's update feed and
   desktop upload pipeline only define `linux-x64` (AppImage) among Linux
   targets. This port builds an unsigned local/dir payload and a `.deb`; it
   does not add an ARM64 update feed. `package:linux:arm64` (signed/release
   mode) is intentionally rejected; use `package:linux:arm64:local`
   (`--unsigned`). Pushing a `v*` tag builds and publishes a GitHub Release.
2. **Sharp/GLib on Linux ARM64**: upstream uses `@janhapke/sharp-electron` on
   Linux x64 because Electron's system GLib collides with libvips's bundled
   GLib; that package has no ARM64 build. This repository applies a local
   binary-level fix (`port/scripts/patch-sharp-arm64.sh` + `port/native/sharp-glib-shim.c`)
   that was verified under emulated QEMU Ubuntu 22.04 ARM64 (PNG/JPEG
   encode/decode/resize with zero GLib critical warnings). Real-device GPU/UI
   image pipeline testing is still recommended.
3. **Electron focus patch**: upstream's pinned Electron focus-patch has
   offsets only for Linux x64 (and macOS/Windows targets), not Linux ARM64.
   ARM64 builds therefore skip that optional patch (upstream
   `isFocusPatchSupported` returns false); core desktop/CLI functionality is
   preserved. Upstream Electron binary hardening/fuses still runs.
4. **Chromium sandbox in PRoot**: disabled only by `dsh-proot` via
   `--no-sandbox`; standard launchers keep the sandbox + setuid helper. Proper
   sandbox support inside PRoot is not possible without a compatible sandbox
   mechanism.
5. **Dependency/systemd in PRoot**: the package's maintainer scripts do not
   call systemd. Standard Ubuntu GTK dependencies may pull `systemd` packages
   via `dconf-service`; in PRoot, do not start systemd. If dependency postinst
   scripts fail in a minimal PRoot image, install dependencies first or run
   `apt -f install` / use a full proot-distro Ubuntu image.
6. **Local QEMU/PRoot test limitation**: our emulated PRoot environment
   cannot fully fake `fchownat`, so third-party dependency postinst scripts
   (`dbus`, `fontconfig`, `systemd`) could not be configured by `apt` in that
   synthetic rootfs; the DSH package itself was configured with
   `dpkg --configure --force-depends` and its CLI/runtime were verified.
   This is a PRoot/QEMU test-harness limitation, not a package postinst
   dependency. Native ARM64 CI (`ubuntu-22.04-arm`) runs the full
   install/uninstall test.
7. **Real device / graphical UI**: Termux:X11, VNC, GPU fallback, tray,
   IME, and interactive UI flows require real Android/Termux hardware testing;
   they are marked unverified below. VNC/X11 flags in `dsh-proot` are
   documented defaults and may be adjusted with `DSH_PROOT_EXTRA_ARGS`.

## Security notes

- No API keys, tokens, or credentials are stored in this repository or
  workflow files. CI uses only the scoped `github.token`.
- A `v*` tag push publishes the package through the release job, which alone
  receives `contents: write`.
- `dsh-proot` is the only launcher that disables the Chromium sandbox; it is
  scoped to PRoot usage and is documented above. `postinst` sets mode `4755`
  on root-owned `chrome-sandbox` for the standard sandboxed launcher.
- Do not commit upstream local secrets, `.env.*`, `auth.json`, `service.json`,
  or user profiles; `.gitignore` covers `/.tmp/`, `/.tools/`, `.build-logs`,
  `dist/`, caches and credential patterns.
- Anthropic Claude Code payload (`@anthropic-ai/claude-agent-sdk*`) is
  proprietary and subject to Anthropic's terms; see the license audit before
  redistributing the `.deb` publicly.

## Actual test results

Detailed record: [`docs/arm64/TESTING.md`](docs/arm64/TESTING.md).

- **Passed locally (x86_64 Debian 13 build host)**: full repository
  `build --profile local` (10/10 gates); ARM64 desktop packaging with electron
  `44.11.5`; DEB built and statically verified; 133 ELF files all AArch64;
  max GLIBC 2.34 (Ubuntu 22.04 provides 2.35); max GLIBCXX 3.4.22; max CXXABI
  1.3.11; no foreign executables; SHA-256 checksum verification PASS.
- **Passed locally (cross-compile + QEMU emulation)**: `native/system` ARM64
  built from source with Zig 0.14.1 (landlock static, glibc/musl node addons),
  architecture verification PASS, glibc addon executed in arm64 Node 24.22.3
  under QEMU (`tryLock` returned errno 0). Emulated Ubuntu 22.04 ARM64:
  package payload installed/upgraded, `dsh --version` = `0.4.1-alpha.1`,
  `dsh --help` exit 0, `dsh web` not observed to become ready within 100s
  under QEMU (too slow/emulated; native CI covers Host smoke).
- **Passed locally (QEMU emulated Ubuntu 22.04 ARM64)**: sharp patched runtime
  encode/decode/resize PNG/JPEG succeeded with zero `GLib-GObject-CRITICAL`
  warnings (unpatched baseline produced 105 critical assertions during the
  same test).
- **Not executed here / unverified**: GitHub Actions remote run; native
  Ubuntu 22.04 ARM64 install/uninstall/GUI smoke; real Termux/proot device;
  Termux:X11/VNC rendering; GPU/hardware acceleration; auto-update (not
  supported); real Anthropic account/LLM calls; upstream `check-upstream`
  workflow schedule (local scripts were exercised successfully).

Final artifact (rebuilt by the full `port/scripts/build-deb.sh` pipeline):

- Path: `dist/dsh_0.4.1-alpha.1_arm64.deb`
- Size: 267540992 bytes (256M)
- SHA-256: `ee1915140ed21a4291d75cdd79373c3f02ce739d169003319615934285bea6d4`
