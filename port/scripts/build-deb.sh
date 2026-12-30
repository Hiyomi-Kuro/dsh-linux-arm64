#!/usr/bin/env bash
# End-to-end local build of dsh_<version>_arm64.deb.
#
# On an ARM64 Linux host this builds the complete Electron/DSH payload natively
# (including official packaged runtime smoke checks). On an x86_64 Linux host
# it cross-packages the ARM64 payload and defers target-CPU execution checks;
# use the GitHub Actions ARM64 workflow or an ARM64 host for native runtime tests.
#
# Environment:
#   DSH_SKIP_DESKTOP_BUILD=1  reuse apps/desktop/.desktop-build/targets/linux-arm64/unsigned-artifacts/linux-arm64-unpacked
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export DSH_TELEMETRY_DISABLED=1

if [[ "${DSH_SKIP_DESKTOP_BUILD:-0}" != "1" ]]; then
  if [[ "$(uname -s)" != "Linux" ]]; then
    echo "build-deb: Linux is required (use the GitHub Actions ubuntu-22.04-arm runner on other hosts)" >&2
    exit 1
  fi
  if ! command -v pnpm >/dev/null 2>&1; then
    echo "build-deb: pnpm 11.28.5 is required (packageManager in package.json)" >&2
    exit 1
  fi
  echo "build-deb: host $(uname -srm), node $(node --version), pnpm $(pnpm --version)"
  (
    cd "$ROOT/apps/desktop"
    pnpm run package:linux:arm64:local -- --dir
  )
fi

UNPACKED="$ROOT/apps/desktop/.desktop-build/targets/linux-arm64/unsigned-artifacts/linux-arm64-unpacked"
"$ROOT/port/scripts/package-deb.sh" "$UNPACKED" "$ROOT/dist"
echo "build-deb: done"
