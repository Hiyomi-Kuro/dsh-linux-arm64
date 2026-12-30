#!/usr/bin/env bash
# Check whether upstream deepseek-harness has newer commits or dsh-v* tags.
# Read-only: does not fetch into or modify the project source tree.
#
# Usage: port/scripts/check-upstream.sh [--json] [--github-output]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LOCK="$ROOT/UPSTREAM.lock.json"
JSON=0
GITHUB_OUTPUT_MODE=0
for arg in "$@"; do
  case "$arg" in
    --json) JSON=1 ;;
    --github-output) GITHUB_OUTPUT_MODE=1 ;;
    *) echo "check-upstream: unknown argument $arg" >&2; exit 2 ;;
  esac
done

read -r REPO LOCK_COMMIT LOCK_TAG LOCK_VERSION < <(python3 - "$LOCK" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(d["repository"], d["commit"], d.get("tag", ""), d.get("version", ""))
PY
)

MASTER_LINE="$(git ls-remote "$REPO" refs/heads/master)"
MASTER_COMMIT="$(printf '%s\n' "$MASTER_LINE" | awk '{print $1}')"
if [[ -z "$MASTER_COMMIT" ]]; then
  echo "check-upstream: could not resolve upstream master" >&2
  exit 1
fi

# Collect dsh-v* tags and choose the highest version using version-aware sorting.
mapfile -t TAGS < <(git ls-remote --tags --refs "$REPO" 'refs/tags/dsh-v*' | awk '{print $2}' | sed 's#^refs/tags/##' | sort -V)
LATEST_TAG="${TAGS[${#TAGS[@]}-1]:-}"
LATEST_TAG_COMMIT=""
if [[ -n "$LATEST_TAG" ]]; then
  LATEST_TAG_COMMIT="$(git ls-remote "$REPO" "refs/tags/${LATEST_TAG}^{}" | awk '{print $1}')"
  if [[ -z "$LATEST_TAG_COMMIT" ]]; then
    LATEST_TAG_COMMIT="$(git ls-remote "$REPO" "refs/tags/${LATEST_TAG}" | awk '{print $1}')"
  fi
fi

CHANGED=false
if [[ "$MASTER_COMMIT" != "$LOCK_COMMIT" || ( -n "$LATEST_TAG_COMMIT" && "$LATEST_TAG_COMMIT" != "$LOCK_COMMIT" ) ]]; then
  CHANGED=true
fi

if [[ "$JSON" -eq 1 ]]; then
  python3 - "$CHANGED" "$REPO" "$LOCK_COMMIT" "$LOCK_TAG" "$LOCK_VERSION" "$MASTER_COMMIT" "$LATEST_TAG" "$LATEST_TAG_COMMIT" <<'PY'
import json, sys
changed, repo, lock_commit, lock_tag, lock_version, master, latest_tag, latest_tag_commit = sys.argv[1:]
print(json.dumps({
    "changed": changed == "true",
    "repository": repo,
    "lockedCommit": lock_commit,
    "lockedTag": lock_tag,
    "lockedVersion": lock_version,
    "masterCommit": master,
    "latestTag": latest_tag,
    "latestTagCommit": latest_tag_commit,
}, indent=2))
PY
else
  echo "Upstream repository: $REPO"
  echo "Locked commit:       $LOCK_COMMIT ($LOCK_TAG, $LOCK_VERSION)"
  echo "Upstream master:     $MASTER_COMMIT"
  echo "Latest dsh-v* tag:   ${LATEST_TAG:-<none>} (${LATEST_TAG_COMMIT:-<none>})"
  if [[ "$CHANGED" == "true" ]]; then
    echo "Status:              UPSTREAM UPDATE AVAILABLE"
    echo "Compare:             https://github.com/deepseek-ai/deepseek-harness/compare/${LOCK_COMMIT}...${MASTER_COMMIT}"
    echo "Sync:                port/scripts/sync-upstream.py ${LATEST_TAG:-master}"
  else
    echo "Status:              up to date"
  fi
fi

if [[ "$GITHUB_OUTPUT_MODE" -eq 1 && -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "upstream_changed=$CHANGED"
    echo "locked_commit=$LOCK_COMMIT"
    echo "locked_tag=$LOCK_TAG"
    echo "master_commit=$MASTER_COMMIT"
    echo "latest_tag=$LATEST_TAG"
    echo "latest_tag_commit=$LATEST_TAG_COMMIT"
  } >> "$GITHUB_OUTPUT"
fi
