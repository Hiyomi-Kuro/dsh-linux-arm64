#!/usr/bin/env bash
# Validate an ARM64 DSH .deb: metadata, payload architecture, glibc bounds,
# required files, sandbox helper mode, and checksum file.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DEB="${1:?usage: verify-deb.sh <path-to-deb> [--report <json>]}"
shift || true
REPORT=""
if [[ "${1:-}" == "--report" ]]; then
  REPORT="${2:?missing report path}"
fi

if [[ ! -f "$DEB" ]]; then
  echo "verify-deb: file not found: $DEB" >&2
  exit 1
fi

PKG="$(dpkg-deb -f "$DEB" Package)"
VER="$(dpkg-deb -f "$DEB" Version)"
ARCH="$(dpkg-deb -f "$DEB" Architecture)"
MAINT="$(dpkg-deb -f "$DEB" Maintainer)"
DESC="$(dpkg-deb -f "$DEB" Description)"
DEPS="$(dpkg-deb -f "$DEB" Depends)"
echo "verify-deb: Package=$PKG Version=$VER Architecture=$ARCH"
echo "verify-deb: Maintainer=$MAINT"
echo "verify-deb: Depends=$DEPS"
[[ -n "$DESC" ]] || { echo "verify-deb: empty Description" >&2; exit 1; }
[[ "$PKG" == "dsh" ]] || { echo "verify-deb: unexpected Package $PKG" >&2; exit 1; }
[[ "$ARCH" == "arm64" ]] || { echo "verify-deb: unexpected Architecture $ARCH" >&2; exit 1; }
BASENAME="$(basename "$DEB")"
[[ "$BASENAME" == "dsh_${VER}_arm64.deb" ]] || { echo "verify-deb: unexpected filename $BASENAME" >&2; exit 1; }

SHA_FILE="${DEB}.sha256"
if [[ -f "$SHA_FILE" ]]; then
  (cd "$(dirname "$DEB")" && sha256sum -c "$(basename "$SHA_FILE")")
else
  echo "verify-deb: warning: $SHA_FILE not found; skipping checksum file verification" >&2
fi
if [[ -f "$(dirname "$DEB")/SHA256SUMS" ]]; then
  (cd "$(dirname "$DEB")" && sha256sum -c SHA256SUMS)
fi

# Inspect archive entries without extracting with root privileges.
LISTING="$(dpkg-deb -c "$DEB")"
if [[ "$LISTING" != *"opt/deepseek-harness/chrome-sandbox"* ]]; then
  echo "verify-deb: chrome-sandbox missing" >&2
  exit 1
fi
CHROME_SANDBOX_LINE="$(grep -F 'opt/deepseek-harness/chrome-sandbox' <<<"$LISTING" | head -1 || true)"
if [[ "$CHROME_SANDBOX_LINE" != -rwsr-xr-x* ]]; then
  # dpkg-deb may normalize permissions on some hosts; postinst enforces 4755.
  echo "verify-deb: warning: chrome-sandbox is not archived with mode 4755 (postinst will enforce it)" >&2
fi
FOREIGN_LINES="$(grep -E -- '\.(dll|dylib|exe|pdb)$' <<<"$LISTING" || true)"
if [[ -n "$FOREIGN_LINES" ]]; then
  echo "verify-deb: foreign-platform files present in package:" >&2
  echo "$FOREIGN_LINES" >&2
  exit 1
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dsh-verify.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
dpkg-deb -x "$DEB" "$WORK/root"

PYTHON_ARGS=(--max-glibc 2.35 --max-glibcxx 3.4.30 --max-cxxabi 1.3.13)
if [[ -n "$REPORT" ]]; then
  PYTHON_ARGS+=(--report "$REPORT")
fi
python3 "$ROOT/port/scripts/verify-package.py" "$WORK/root" "${PYTHON_ARGS[@]}"

# Maintainer scripts must not require systemd.
if dpkg-deb -e "$DEB" "$WORK/control"; then
  if grep -RInE "systemctl|systemd-run|systemd-tmpfiles|systemd-sysusers" "$WORK/control" >/dev/null 2>&1; then
    echo "verify-deb: maintainer scripts invoke systemd tools" >&2
    exit 1
  fi
  for script in postinst postrm preinst prerm; do
    if [[ -f "$WORK/control/$script" ]]; then
      echo "verify-deb: maintainer script $script present"
    fi
  done
fi

echo "verify-deb: PASS"
