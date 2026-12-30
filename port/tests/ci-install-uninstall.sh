#!/usr/bin/env bash
# ARM64-only install, basic startup, reinstall, and uninstall test.
# Run as root on an Ubuntu 22.04+ ARM64 machine or GitHub Actions arm64 runner:
#   sudo bash port/tests/ci-install-uninstall.sh [dist-dir]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DIST="${1:-$ROOT/dist}"

if [[ "$(uname -m)" != "aarch64" && "$(uname -m)" != "arm64" ]]; then
  echo "ci-install-uninstall: this test requires a native ARM64 host (got $(uname -m))" >&2
  exit 1
fi
if [[ "$(id -u)" != "0" ]]; then
  echo "ci-install-uninstall: run as root (sudo)" >&2
  exit 1
fi

DEB="$(find "$DIST" -maxdepth 1 -name 'dsh_*_arm64.deb' | sort | head -1)"
if [[ -z "$DEB" ]]; then
  echo "ci-install-uninstall: no dsh_*_arm64.deb in $DIST" >&2
  exit 1
fi
DEB="$(realpath "$DEB")"
echo "ci-install-uninstall: installing $DEB"
export DEBIAN_FRONTEND=noninteractive
apt-get install -y "$DEB"

dpkg -s dsh >/dev/null
test -x /usr/bin/dsh
test -x /usr/bin/dsh-proot
test -x /usr/bin/deepseek-harness
test -x /opt/deepseek-harness/deepseek-harness
test -f /opt/deepseek-harness/resources/app.asar
test -f /usr/share/applications/deepseek-harness.desktop

# CLI path (Electron in Node mode through the bundled launcher).
set +e
CLI_OUT="$(timeout 90s /usr/bin/dsh --help 2>&1)"
CLI_RC=$?
set -e
if [[ $CLI_RC -ne 0 ]]; then
  echo "ci-install-uninstall: dsh --help failed (rc=$CLI_RC)" >&2
  echo "$CLI_OUT" >&2
  exit 1
fi
printf '%s\n' "$CLI_OUT" | sed -n '1,20p'

# GUI startup smoke under Xvfb. This checks that the window process starts and
# stays alive without fatal errors; full visual/interactive QA still requires a
# real device/Termux test.
TEST_HOME="$(mktemp -d)"
mkdir -p "$TEST_HOME/.dsh" "$TEST_HOME/.config" "$TEST_HOME/.cache" "$TEST_HOME/.local/share"
echo "keep-me-across-uninstall" > "$TEST_HOME/.dsh/user-data-marker"
GUI_LOG="$(mktemp -d)/gui.log"

set +e
HOME="$TEST_HOME" XDG_CONFIG_HOME="$TEST_HOME/.config" XDG_CACHE_HOME="$TEST_HOME/.cache" XDG_DATA_HOME="$TEST_HOME/.local/share" \
  timeout 25s xvfb-run -a /opt/deepseek-harness/deepseek-harness --no-sandbox --disable-gpu >"$GUI_LOG" 2>&1
GUI_RC=$?
set -e
if [[ $GUI_RC -ne 124 ]]; then
  echo "ci-install-uninstall: GUI smoke did not stay running (rc=$GUI_RC)" >&2
  cat "$GUI_LOG" >&2
  exit 1
fi
if grep -qE '(^|[^A-Za-z])FATAL([^A-Za-z]|$)|Segmentation fault|core dumped' "$GUI_LOG"; then
  echo "ci-install-uninstall: GUI log contains fatal errors" >&2
  cat "$GUI_LOG" >&2
  exit 1
fi
echo "ci-install-uninstall: GUI stayed alive for 25s under Xvfb"

# Reinstall exercises postinst on an installed package (upgrade path).
apt-get install --reinstall -y "$DEB"
dpkg -s dsh >/dev/null

# Uninstall must remove the application and commands but preserve user data.
apt-get remove -y dsh
PKG_STATUS="$(dpkg-query -W -f='${Status}' dsh 2>/dev/null || true)"
if [[ "$PKG_STATUS" == "install ok installed" ]]; then
  echo "ci-install-uninstall: package still installed after remove" >&2
  exit 1
fi
test ! -e /opt/deepseek-harness
test ! -e /usr/bin/dsh
test ! -e /usr/bin/dsh-proot
test ! -e /usr/share/applications/deepseek-harness.desktop
test -f "$TEST_HOME/.dsh/user-data-marker"
grep -q 'keep-me-across-uninstall' "$TEST_HOME/.dsh/user-data-marker"
echo "ci-install-uninstall: uninstall removed app and preserved user data"
rm -rf "$TEST_HOME" "$(dirname "$GUI_LOG")"
