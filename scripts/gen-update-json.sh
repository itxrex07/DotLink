#!/usr/bin/env bash
# ============================================================
# scripts/gen-update-json.sh (DotLink — Split CPU Manifests)
# Generates:
#   - update-arm64.json  (for arm64-v8a module zip)
#   - update-x86_64.json (for x86_64 module zip)
#   - update.json        (alias pointing to arm64-v8a)
# ============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROP="$ROOT/module/module.prop"

repo="${1:-${GITHUB_REPOSITORY:?repo slug required (owner/name or $GITHUB_REPOSITORY)}}"
server="${GITHUB_SERVER_URL:-https://github.com}"

ver="$(grep -m1 '^version=' "$PROP" | cut -d= -f2)"
code="$(grep -m1 '^versionCode=' "$PROP" | cut -d= -f2)"
code="$((10#$code))"

raw="https://raw.githubusercontent.com/${repo}/main"

write_manifest() {
  local out="$1"
  local variant="$2"
  local zip_name
  zip_name="$("$ROOT/scripts/artifact-name.sh" "$variant")"
  cat >"$out" <<EOF
{
  "version": "${ver}",
  "versionCode": ${code},
  "zipUrl": "${server}/${repo}/releases/download/${ver}/${zip_name}",
  "changelog": "${raw}/CHANGELOG.md"
}
EOF
  echo "→ wrote $out (variant=${variant} version=${ver} versionCode=${code})"
}

write_manifest "$ROOT/update-arm64.json" "module-arm64-v8a"
write_manifest "$ROOT/update-x86_64.json" "module-x86_64"
cp -f "$ROOT/update-arm64.json" "$ROOT/update.json"
