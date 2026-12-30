#!/usr/bin/env bash
# Static and launcher-wrapper checks that do not require an ARM64 host.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

for script in port/scripts/*.sh port/tests/*.sh port/packaging/dsh port/packaging/dsh-proot \
  port/packaging/postinst port/packaging/postrm; do
  bash -n "$script"
done
PYTHONPYCACHEPREFIX="${TMPDIR:-/tmp}/dsh-pycache" python3 - <<'PY'
import ast, pathlib
for path in [pathlib.Path('port/scripts/verify-package.py'),
             pathlib.Path('port/scripts/sync-upstream.py'),
             pathlib.Path('port/scripts/refresh-upstream-manifest.py')]:
    ast.parse(path.read_text(), filename=str(path))
print('port-tests: shell/python syntax OK')
PY

python3 - <<'PY'
import json, pathlib, sys
root = pathlib.Path('.')
lock = json.loads((root / 'UPSTREAM.lock.json').read_text())
pkg = json.loads((root / 'package.json').read_text())
desktop = json.loads((root / 'apps/desktop/package.json').read_text())
assert lock['version'] == pkg['version'] == desktop['version'], (lock['version'], pkg['version'], desktop['version'])
assert len(lock['commit']) == 40
for required in ['README.md', 'README_zh-CN.md', 'UPSTREAM.md', 'LICENSE', 'THIRD_PARTY_NOTICES.md',
                 'docs/upstream/README.md', 'docs/upstream/README.zh.md',
                 'docs/arm64/LICENSE_AUDIT.md', 'docs/arm64/TESTING.md',
                 'port/patches/0001-add-linux-arm64-desktop-target.patch',
                 'port/upstream-files.txt', 'port/upstream-manifest.sha256']:
    assert (root / required).exists(), f'missing {required}'
print('port-tests: metadata and documentation presence OK')
PY

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
APP="$TMP/app"
mkdir -p "$APP/resources/runtime/cli/bin"
cat > "$APP/deepseek-harness" <<'EOF'
#!/bin/sh
printf 'GUI'
for arg in "$@"; do printf ' [%s]' "$arg"; done
printf '\n'
EOF
cat > "$APP/resources/runtime/cli/bin/dsh" <<'EOF'
#!/bin/sh
printf 'CLI'
for arg in "$@"; do printf ' [%s]' "$arg"; done
printf '\n'
EOF
chmod +x "$APP/deepseek-harness" "$APP/resources/runtime/cli/bin/dsh"

out="$(DSH_APP_DIR="$APP" port/packaging/dsh)"
[[ "$out" == "GUI" ]] || { echo "bad dsh no-arg: $out" >&2; exit 1; }
out="$(DSH_APP_DIR="$APP" port/packaging/dsh web --no-open)"
[[ "$out" == "CLI [web] [--no-open]" ]] || { echo "bad dsh cli: $out" >&2; exit 1; }

set +e
out="$(env -u DISPLAY -u WAYLAND_DISPLAY DSH_APP_DIR="$APP" port/packaging/dsh-proot 2>&1)"
rc=$?
set -e
[[ $rc -ne 0 && "$out" == *"no graphical display"* ]] || { echo "dsh-proot should require a display: rc=$rc $out" >&2; exit 1; }

out="$(DISPLAY=:0 DSH_APP_DIR="$APP" port/packaging/dsh-proot)"
for flag in --no-sandbox --disable-dev-shm-usage --disable-gpu-sandbox --disable-gpu --ozone-platform=x11; do
  [[ "$out" == *"[$flag]"* ]] || { echo "dsh-proot missing $flag: $out" >&2; exit 1; }
done
out="$(DISPLAY=:0 DSH_PROOT_ALLOW_GPU=1 DSH_PROOT_EXTRA_ARGS='--in-process-gpu --foo' DSH_APP_DIR="$APP" port/packaging/dsh-proot)"
[[ "$out" != *"[--disable-gpu]"* ]] || { echo "dsh-proot forced disable-gpu despite ALLOW_GPU: $out" >&2; exit 1; }
[[ "$out" == *"[--in-process-gpu]"* && "$out" == *"[--foo]"* ]] || { echo "dsh-proot extra args missing: $out" >&2; exit 1; }

echo "port-tests: launcher wrapper behavior OK"
