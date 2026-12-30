#!/usr/bin/env bash
# Build the native/system ARM64 artifacts from source and verify their format.
# On an aarch64 host this uses the workspace build script natively. On x86_64 it
# cross-compiles with a pinned Zig toolchain downloaded into .tools/zig.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ZIG_VERSION="${ZIG_VERSION:-0.14.1}"
ZIG_SHA256="${ZIG_SHA256:-24aeeec8af16c381934a6cd7d95c807a8cb2cf7df9fa40d359aa884195c4716c}"
ZIG_DIR="$ROOT/.tools/zig-x86_64-linux-$ZIG_VERSION"
ZIG_BIN="${ZIG_BIN:-$ZIG_DIR/zig}"
TARGET_PKG="$ROOT/native/system/packages/linux-arm64"

if [[ "$(uname -m)" == "aarch64" || "$(uname -m)" == "arm64" ]]; then
  if ! command -v musl-gcc >/dev/null 2>&1; then
    echo "build-native-arm64: musl-gcc is required on arm64 (apt-get install musl-tools)" >&2
    exit 1
  fi
  cd "$ROOT/native/system"
  pnpm run build:native
else
  if [[ ! -x "$ZIG_BIN" ]]; then
    mkdir -p "$ROOT/.tools"
    URL="https://ziglang.org/download/$ZIG_VERSION/zig-x86_64-linux-$ZIG_VERSION.tar.xz"
    ARCHIVE="$ROOT/.tools/zig-$ZIG_VERSION.tar.xz"
    echo "build-native-arm64: downloading $URL"
    curl -fsSL "$URL" -o "$ARCHIVE"
    echo "$ZIG_SHA256  $ARCHIVE" | sha256sum -c -
    tar -C "$ROOT/.tools" -xf "$ARCHIVE"
    rm -f "$ARCHIVE"
  fi
  NODE_INCLUDE="${DSH_NODE_INCLUDE:-$(node -p "require('node:path').resolve(require('node:path').dirname(process.execPath), '../include/node')")}"
  if [[ ! -f "$NODE_INCLUDE/node_api.h" ]]; then
    echo "build-native-arm64: node_api.h not found at $NODE_INCLUDE; set DSH_NODE_INCLUDE" >&2
    exit 1
  fi
  mkdir -p "$TARGET_PKG/bin/glibc" "$TARGET_PKG/bin/musl"
  echo "build-native-arm64: cross-compiling linux-arm64 with Zig $ZIG_VERSION"
  "$ZIG_BIN" cc -target aarch64-linux-musl -std=c11 -Os -Wall -Wextra -Werror -static -s \
    -o "$TARGET_PKG/bin/landlock-run" "$ROOT/native/system/packages/entry/src/main.c"
  "$ZIG_BIN" cc -target aarch64-linux-gnu.2.35 -std=c11 -O2 -Wall -Wextra -Werror \
    -fPIC -fvisibility=hidden -DNAPI_VERSION=8 -I "$NODE_INCLUDE" -shared \
    -o "$TARGET_PKG/bin/glibc/system.node" "$ROOT/native/system/packages/entry/src/flock.c"
  "$ZIG_BIN" cc -target aarch64-linux-musl -std=c11 -O2 -Wall -Wextra -Werror \
    -fPIC -fvisibility=hidden -DNAPI_VERSION=8 -I "$NODE_INCLUDE" -shared \
    -o "$TARGET_PKG/bin/musl/system.node" "$ROOT/native/system/packages/entry/src/flock.c"
  chmod 0755 "$TARGET_PKG/bin/landlock-run"
  chmod 0644 "$TARGET_PKG/bin/glibc/system.node" "$TARGET_PKG/bin/musl/system.node"
fi

cd "$ROOT/native/system"
node scripts/verify-launcher-binary.mjs packages/linux-arm64
file packages/linux-arm64/bin/landlock-run \
  packages/linux-arm64/bin/glibc/system.node packages/linux-arm64/bin/musl/system.node
