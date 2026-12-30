#!/usr/bin/env bash
# Patch the Linux ARM64 sharp/libvips payload for Electron's system GLib.
#
# Upstream ships @janhapke/sharp-electron for Linux x64 only. On ARM64 this
# script implements the same isolation at the binary level:
#   1. compile a tiny libsharp-glib-shim.so that forwards the seven GLib calls
#      used by sharp to the GLib embedded in libvips-cpp.so;
#   2. rename those seven undefined symbols in sharp-linux-arm64-*.node to
#      vips_g_* and add the shim as DT_NEEDED (with $ORIGIN in RUNPATH);
#   3. mark libvips-cpp.so DF_SYMBOLIC so its internal GLib calls bind to its
#      own copy instead of Electron's system GLib (electron/electron#46323).
#
# Usage: port/scripts/patch-sharp-arm64.sh <prepared-dsh-runtime-dir>
set -euo pipefail
umask 022

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DSH_ROOT="${1:?usage: patch-sharp-arm64.sh <prepared-dsh-runtime-dir>}"
SRC="$ROOT/port/native/sharp-glib-shim.c"
CACHE="$ROOT/.cache/sharp-arm64"
SHIM="$CACHE/libsharp-glib-shim.so"
HOST_ARCH="$(uname -m)"

ADDON="$(find "$DSH_ROOT/node_modules" -path '*/@img/sharp-linux-arm64/lib/sharp-linux-arm64-*.node' -type f -print -quit 2>/dev/null || true)"
LIBVIPS="$(find "$DSH_ROOT/node_modules" -path '*/@img/sharp-libvips-linux-arm64/lib/libvips-cpp.so.*' -type f -print -quit 2>/dev/null || true)"
if [[ -z "$ADDON" || -z "$LIBVIPS" ]]; then
  echo "patch-sharp-arm64: sharp ARM64 packages not found under $DSH_ROOT/node_modules" >&2
  exit 1
fi

# --- pinned patchelf -------------------------------------------------------
case "$HOST_ARCH" in
  x86_64) PATCHELF_ARCH=x86_64; PATCHELF_SHA=38861b171079e440b25ac86483284f690d0ee7921dba98b0c8fe04a9b0a11667 ;;
  aarch64|arm64) PATCHELF_ARCH=aarch64; PATCHELF_SHA=2281dd071995b449b9ce7c53c71d6d56ec3a280ae1cc66b779442abf624f7c10 ;;
  *) echo "patch-sharp-arm64: unsupported host architecture $HOST_ARCH" >&2; exit 1 ;;
esac
PATCHELF_DIR="$ROOT/.tools/patchelf-$PATCHELF_ARCH"
PATCHELF="$PATCHELF_DIR/bin/patchelf"
if [[ ! -x "$PATCHELF" ]]; then
  if [[ "$PATCHELF_ARCH" == "x86_64" && -x "$ROOT/.tools/patchelf/bin/patchelf" ]]; then
    PATCHELF="$ROOT/.tools/patchelf/bin/patchelf"
  else
    mkdir -p "$ROOT/.tools"
    ARCHIVE="$ROOT/.tools/patchelf-$PATCHELF_ARCH.tar.gz"
    echo "patch-sharp-arm64: downloading patchelf 0.19.3 ($PATCHELF_ARCH)"
    curl -fsSL "https://github.com/NixOS/patchelf/releases/download/0.19.3/patchelf-0.19.3-$PATCHELF_ARCH.tar.gz" -o "$ARCHIVE"
    echo "$PATCHELF_SHA  $ARCHIVE" | sha256sum -c -
    rm -rf "$PATCHELF_DIR"
    mkdir -p "$PATCHELF_DIR"
    tar -xzf "$ARCHIVE" -C "$PATCHELF_DIR"
    rm -f "$ARCHIVE"
  fi
fi

# --- compile the GLib shim for aarch64 ------------------------------------
mkdir -p "$CACHE"
SRC_HASH="$(sha256sum "$SRC" | awk '{print $1}')"
STAMP="$CACHE/shim.source.sha256"
if [[ ! -f "$SHIM" || "$(cat "$STAMP" 2>/dev/null || true)" != "$SRC_HASH" ]]; then
  TMP_SHIM="$CACHE/.libsharp-glib-shim.so.$$"
  if [[ "$HOST_ARCH" == "aarch64" || "$HOST_ARCH" == "arm64" ]]; then
    echo "patch-sharp-arm64: compiling GLib shim natively"
    if ! cc -shared -fPIC -O2 -s -o "$TMP_SHIM" "$SRC" 2>/dev/null; then
      cc -shared -fPIC -O2 -s -o "$TMP_SHIM" "$SRC" -ldl
    fi
  else
    ZIG_VERSION="${ZIG_VERSION:-0.14.1}"
    ZIG_SHA256="${ZIG_SHA256:-24aeeec8af16c381934a6cd7d95c807a8cb2cf7df9fa40d359aa884195c4716c}"
    ZIG_DIR="$ROOT/.tools/zig-x86_64-linux-$ZIG_VERSION"
    ZIG_BIN="$ZIG_DIR/zig"
    if [[ ! -x "$ZIG_BIN" ]]; then
      ARCHIVE="$ROOT/.tools/zig-$ZIG_VERSION.tar.xz"
      echo "patch-sharp-arm64: downloading Zig $ZIG_VERSION for cross-compiling the shim"
      curl -fsSL "https://ziglang.org/download/$ZIG_VERSION/zig-x86_64-linux-$ZIG_VERSION.tar.xz" -o "$ARCHIVE"
      echo "$ZIG_SHA256  $ARCHIVE" | sha256sum -c -
      tar -C "$ROOT/.tools" -xf "$ARCHIVE"
      rm -f "$ARCHIVE"
    fi
    echo "patch-sharp-arm64: cross-compiling GLib shim (glibc 2.35 target)"
    "$ZIG_BIN" cc -target aarch64-linux-gnu.2.35 -shared -fPIC -O2 -s -o "$TMP_SHIM" "$SRC"
  fi
  mv -f "$TMP_SHIM" "$SHIM"
  echo "$SRC_HASH" > "$STAMP"
fi

ADDON_DIR="$(dirname "$ADDON")"
install -m 0644 "$SHIM" "$ADDON_DIR/libsharp-glib-shim.so"

# --- rename the seven undefined GLib symbols in the sharp addon -----------
if ! readelf --wide -Ws --dyn-syms "$ADDON" | awk '{print $8}' | grep -x 'vips_g_object_ref' >/dev/null; then
  MAP="$CACHE/symbol-map.txt"
  cat > "$MAP" <<'EOF'
g_free vips_g_free
g_log_set_handler vips_g_log_set_handler
g_malloc vips_g_malloc
g_object_ref vips_g_object_ref
g_object_unref vips_g_object_unref
g_signal_connect_data vips_g_signal_connect_data
g_utf8_validate vips_g_utf8_validate
EOF
  cp -p "$ADDON" "$CACHE/addon.backup"
  trap 'cp -p "$CACHE/addon.backup" "$ADDON" 2>/dev/null || true' ERR
  "$PATCHELF" --rename-dynamic-symbols "$MAP" "$ADDON"
  for sym in vips_g_free vips_g_log_set_handler vips_g_malloc vips_g_object_ref vips_g_object_unref vips_g_signal_connect_data vips_g_utf8_validate; do
    if ! readelf --wide -Ws --dyn-syms "$ADDON" | awk '{print $8}' | grep -x "$sym" >/dev/null; then
      cp -p "$CACHE/addon.backup" "$ADDON"
      echo "patch-sharp-arm64: missing renamed symbol $sym in addon" >&2
      exit 1
    fi
  done
  trap - ERR
  rm -f "$CACHE/addon.backup"
else
  echo "patch-sharp-arm64: addon already has vips_g_* symbols"
fi

if ! readelf -d "$ADDON" | grep 'Shared library: \[libsharp-glib-shim.so\]' >/dev/null; then
  "$PATCHELF" --add-needed libsharp-glib-shim.so "$ADDON"
fi
CURRENT_RPATH="$("$PATCHELF" --print-rpath "$ADDON" 2>/dev/null || true)"
if [[ ":$CURRENT_RPATH:" != *':$ORIGIN:'* ]]; then
  "$PATCHELF" --add-rpath '$ORIGIN' "$ADDON"
fi

# --- make libvips bind its own bundled GLib (DF_SYMBOLIC / DT_SYMBOLIC) ----
python3 - "$LIBVIPS" <<'PY'
import os, struct, sys
path = sys.argv[1]
data = bytearray(open(path, 'rb').read())
if data[:4] != b'\x7fELF' or data[4] != 2 or data[5] != 1:
    raise SystemExit('patch-sharp-arm64: libvips is not ELF64 little-endian')
e_machine = struct.unpack_from('<H', data, 18)[0]
if e_machine != 183:
    raise SystemExit(f'patch-sharp-arm64: libvips is not AArch64 (e_machine={e_machine})')
e_phoff = struct.unpack_from('<Q', data, 32)[0]
e_phentsize = struct.unpack_from('<H', data, 54)[0]
e_phnum = struct.unpack_from('<H', data, 56)[0]
dyn_off = dyn_sz = None
for i in range(e_phnum):
    off = e_phoff + i * e_phentsize
    p_type, _, p_offset, _, _, p_filesz, _, _ = struct.unpack_from('<IIQQQQQQ', data, off)
    if p_type == 2:
        dyn_off, dyn_sz = p_offset, p_filesz
        break
if dyn_off is None:
    raise SystemExit('patch-sharp-arm64: libvips has no PT_DYNAMIC')
already = False
null_off = None
off = dyn_off
while off < dyn_off + dyn_sz:
    tag, val = struct.unpack_from('<qQ', data, off)
    if tag == 16:  # DT_SYMBOLIC
        already = True
        break
    if tag == 30 and (val & 2):  # DT_FLAGS with DF_SYMBOLIC
        already = True
        break
    if tag == 0 and null_off is None:
        null_off = off
        break
    off += 16
if not already:
    if null_off is None:
        raise SystemExit('patch-sharp-arm64: no spare DT_NULL entry for DT_SYMBOLIC')
    struct.pack_into('<qQ', data, null_off, 16, 0)
    tmp = path + '.dsh-tmp'
    with open(tmp, 'wb') as handle:
        handle.write(data)
    os.chmod(tmp, os.stat(path).st_mode & 0o7777)
    os.replace(tmp, path)
    print('patch-sharp-arm64: added DT_SYMBOLIC to libvips-cpp.so')
else:
    print('patch-sharp-arm64: libvips-cpp.so already marked symbolic')
PY

readelf -d "$ADDON" | grep -E 'NEEDED.*libsharp-glib-shim|RPATH|RUNPATH' | head -3
readelf -d "$LIBVIPS" | grep -E 'SYMBOLIC|FLAGS' | head -3
echo "patch-sharp-arm64: patched $(basename "$ADDON") and $(basename "$LIBVIPS")"
