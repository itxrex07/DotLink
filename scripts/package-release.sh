#!/usr/bin/env bash
# ============================================================
# scripts/package-release.sh (DotLink — Split CPU Builds)
# Fetches cores, builds Rust Android daemon + React webroot, and
# produces separate Magisk/KernelSU module zips per CPU architecture:
#   - build/dotlink-module-arm64-v8a-<version>.zip (+ .sha256)
#   - build/dotlink-module-x86_64-<version>.zip    (+ .sha256)
# ============================================================
set -euo pipefail

ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$ROOT"

ABIS="${MODULE_ABIS:-arm64-v8a x86_64}"

echo "→ [1/4] Fetching cores + geodat2srs…"
if [ ! -f "$ROOT/module/bin/arm64-v8a/xray" ] || [ ! -f "$ROOT/module/bin/arm64-v8a/geodat2srs" ] || [ "${FORCE_FETCH:-0}" = "1" ]; then
  bash "$ROOT/scripts/fetch-binaries.sh" android
else
  echo "  bin/ already populated (set FORCE_FETCH=1 to re-download)"
fi

echo "→ [2/4] Cross-building the Rust daemon…"
bash "$ROOT/scripts/build-daemon-android.sh"

echo "→ [3/4] Building the web UI → webroot/…"
bash "$ROOT/scripts/build-webroot.sh"

echo "→ [4/4] Packaging per-ABI module zips…"
mkdir -p "$ROOT/build"

STAGE_BASE="$(mktemp -d)"
trap 'rm -rf "$STAGE_BASE"' EXIT

repo_slug="${GITHUB_REPOSITORY:-}"

for abi in $ABIS; do
  out_name="$("$ROOT/scripts/artifact-name.sh" "module-${abi}")"
  out="$ROOT/build/$out_name"
  sum="$out.sha256"
  rm -f "$out" "$sum"

  stage="$STAGE_BASE/$abi"
  mkdir -p "$stage"
  cp -a "$ROOT/module"/. "$stage/"

  # Keep only the target ABI directory inside bin/
  for d in "$stage/bin"/*/; do
    [ -d "$d" ] || continue
    base="$(basename "$d")"
    if [ "$base" != "$abi" ] && [ "$base" != "licenses" ]; then
      rm -rf "$d"
    fi
  done

  # Point each ABI's module.prop updateJson to its dedicated arch manifest
  if [ -n "$repo_slug" ]; then
    case "$abi" in
      arm64-v8a) manifest="update-arm64.json" ;;
      x86_64)    manifest="update-x86_64.json" ;;
      *)         manifest="update.json" ;;
    esac
    sed -i -E "s|^updateJson=.*|updateJson=https://raw.githubusercontent.com/${repo_slug}/main/${manifest}|" "$stage/module.prop"
  fi

  (cd "$stage" && zip -r -q "$out" \
    META-INF bin webroot \
    module.prop logo.png ./*.sh \
    -x '*.DS_Store')

  (cd "$(dirname "$out")" && sha256sum "$(basename "$out")" > "$(basename "$out").sha256")
  echo "✅ $out_name ($(du -h "$out" | cut -f1)) | sha256: $(cut -d' ' -f1 < "$sum")"
done
