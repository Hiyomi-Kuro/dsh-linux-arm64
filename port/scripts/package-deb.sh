#!/usr/bin/env bash
# Build dist/dsh_<version>_arm64.deb from an unpacked electron-builder directory.
#
# Usage:
#   port/scripts/package-deb.sh [unpacked-linux-arm64-dir] [output-dir]
#
# All staging happens inside the project directory (.cache/deb-build-*).
set -euo pipefail
umask 022

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VERSION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$ROOT/package.json")"
ARCH="arm64"
UNPACKED="${1:-$ROOT/apps/desktop/.desktop-build/targets/linux-arm64/unsigned-artifacts/linux-arm64-unpacked}"
OUT_DIR="${2:-$ROOT/dist}"

if [[ ! -f "$UNPACKED/deepseek-harness" ]]; then
  echo "package-deb: unpacked application not found at $UNPACKED" >&2
  echo "package-deb: run the desktop linux-arm64 packaging step first" >&2
  exit 1
fi
if [[ "$(uname -s)" != "Linux" ]]; then
  echo "package-deb: dpkg-deb requires Linux" >&2
  exit 1
fi

mkdir -p "$ROOT/.cache" "$OUT_DIR"
WORK="$(mktemp -d "$ROOT/.cache/deb-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

STAGE="$WORK/pkg"
APP="$STAGE/opt/deepseek-harness"
DOC="$STAGE/usr/share/doc/dsh"
mkdir -p "$APP" "$STAGE/DEBIAN" \
  "$STAGE/usr/bin" \
  "$STAGE/usr/share/applications" \
  "$STAGE/usr/share/icons/hicolor/scalable/apps" \
  "$STAGE/usr/share/icons/hicolor/1024x1024/apps" \
  "$DOC"

# Preserve symlinks and executable bits, and make the /opt tree readable by
# regular desktop users even if the build host ran with a restrictive umask.
cp -a "$UNPACKED/." "$APP/"

# Upstream pnpm and pip ship Windows-only helper executables (fastlist-*.exe,
# pip distlib t*.exe/w*.exe) in their cross-platform payloads. A Linux-only
# package must not carry foreign executables; remove only those helper files.
FOREIGN_HELPERS="$(find "$APP" -type f \( -iname '*.exe' -o -iname '*.dll' -o -iname '*.dylib' -o -iname '*.pdb' \) -print)"
if [[ -n "$FOREIGN_HELPERS" ]]; then
  echo "package-deb: removing Windows/macOS-only helper executables:"
  echo "$FOREIGN_HELPERS" | sed "s#^$APP/#  #"
  find "$APP" -type f \( -iname '*.exe' -o -iname '*.dll' -o -iname '*.dylib' -o -iname '*.pdb' \) -delete
fi

chmod -R a+rX "$APP"
find "$APP" -type d -exec chmod 0755 {} +
find "$STAGE/DEBIAN" -type d -exec chmod 0755 {} +

# Chromium setuid sandbox helper for the standard launcher. postinst repeats this
# after installation/upgrade; normal launchers keep the sandbox enabled.
if [[ -f "$APP/chrome-sandbox" ]]; then
  chmod 4755 "$APP/chrome-sandbox"
fi

install -m 0755 "$ROOT/port/packaging/dsh" "$STAGE/usr/bin/dsh"
install -m 0755 "$ROOT/port/packaging/dsh-proot" "$STAGE/usr/bin/dsh-proot"
ln -s /opt/deepseek-harness/deepseek-harness "$STAGE/usr/bin/deepseek-harness"

install -m 0644 "$ROOT/port/packaging/deepseek-harness.desktop" \
  "$STAGE/usr/share/applications/deepseek-harness.desktop"
install -m 0644 "$ROOT/apps/desktop/resources/icon.svg" \
  "$STAGE/usr/share/icons/hicolor/scalable/apps/deepseek-harness.svg"
install -m 0644 "$ROOT/apps/desktop/resources/icon-windows.png" \
  "$STAGE/usr/share/icons/hicolor/1024x1024/apps/deepseek-harness.png"

install -m 0644 "$ROOT/LICENSE" "$DOC/LICENSE"
install -m 0644 "$ROOT/THIRD_PARTY_NOTICES.md" "$DOC/THIRD_PARTY_NOTICES.md"
install -m 0644 "$ROOT/docs/upstream/README.md" "$DOC/README.md"
{
  echo "This package is an unofficial Linux ARM64 build of DeepSeek Harness."
  echo "Upstream source: https://github.com/deepseek-ai/deepseek-harness"
  echo "Upstream commit: $(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["commit"])' "$ROOT/UPSTREAM.lock.json")"
  echo
  cat "$ROOT/LICENSE"
  echo
  echo "Third-party notices are installed at /usr/share/doc/dsh/THIRD_PARTY_NOTICES.md."
} > "$DOC/copyright"
chmod 0644 "$DOC/copyright"

install -m 0755 "$ROOT/port/packaging/postinst" "$STAGE/DEBIAN/postinst"
install -m 0755 "$ROOT/port/packaging/postrm" "$STAGE/DEBIAN/postrm"

INSTALLED_KB="$(find "$STAGE" -path "$STAGE/DEBIAN" -prune -o -type f -printf '%s\n' | awk '{s+=$1} END {printf "%d", int((s+1023)/1024)}')"

# Runtime libraries needed by Electron/Chromium on Ubuntu 22.04 (glibc 2.35).
DEPENDS="libgtk-3-0, libnotify4, libnss3, libxss1, libxtst6, xdg-utils, libatspi2.0-0, libuuid1, libsecret-1-0, libgbm1, libasound2, libcups2, libdrm2, libxkbcommon0, libxshmfence1"
RECOMMENDS="libayatana-appindicator3-1, fonts-noto-cjk"
MAINTAINER="Hiyomi-Kuro <Hiyomi-Kuro@users.noreply.github.com>"

cat > "$STAGE/DEBIAN/control" <<EOF
Package: dsh
Version: $VERSION
Section: devel
Priority: optional
Architecture: $ARCH
Maintainer: $MAINTAINER
Installed-Size: $INSTALLED_KB
Depends: $DEPENDS
Recommends: $RECOMMENDS
Homepage: https://github.com/deepseek-ai/deepseek-harness
Description: DeepSeek Harness desktop application and CLI (unofficial ARM64 build)
 DeepSeek Harness is an open-source AI agent harness developed by DeepSeek.
 This package is an unofficial Linux ARM64 port of the Electron desktop
 application and its bundled Node.js/Python command-line runtime. It targets
 Ubuntu 22.04 LTS ARM64 (glibc 2.35) or newer and does not require systemd.
EOF
chmod 0644 "$STAGE/DEBIAN/control"

DEB_NAME="dsh_${VERSION}_${ARCH}.deb"
DEB_PATH="$OUT_DIR/$DEB_NAME"
rm -f "$DEB_PATH"
dpkg-deb --root-owner-group -Zxz -z9 --build "$STAGE" "$DEB_PATH"

(
  cd "$OUT_DIR"
  sha256sum "$DEB_NAME" > "$DEB_NAME.sha256"
  sha256sum "$DEB_NAME" > "SHA256SUMS"
)

echo "package-deb: built $DEB_PATH"
ls -lh "$DEB_PATH"
cat "$OUT_DIR/$DEB_NAME.sha256"

{
  echo "Package: $(dpkg-deb -f "$DEB_PATH" Package)"
  echo "Version: $(dpkg-deb -f "$DEB_PATH" Version)"
  echo "Architecture: $(dpkg-deb -f "$DEB_PATH" Architecture)"
  echo "Maintainer: $(dpkg-deb -f "$DEB_PATH" Maintainer)"
  echo "Installed-Size: $(dpkg-deb -f "$DEB_PATH" Installed-Size)"
  echo "Depends: $(dpkg-deb -f "$DEB_PATH" Depends)"
  echo "SHA256: $(cut -d' ' -f1 "$OUT_DIR/$DEB_NAME.sha256")"
  echo "Bytes: $(stat -c '%s' "$DEB_PATH")"
} > "$OUT_DIR/deb-metadata.txt"
cat "$OUT_DIR/deb-metadata.txt"

if [[ -x "$ROOT/port/scripts/verify-deb.sh" ]]; then
  "$ROOT/port/scripts/verify-deb.sh" "$DEB_PATH" --report "$OUT_DIR/verify-report.json" \
    | tee "$OUT_DIR/verify-deb.txt"
fi
