#!/usr/bin/env bash
# ============================================================
# scripts/artifact-name.sh (DotLink)
# Single source of truth for DotLink release-artifact zip filenames.
# Variants:
#   module-arm64-v8a | module-x86_64 | module | windows-portable | linux-portable
# ============================================================
set -euo pipefail

ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
variant="${1:?usage: artifact-name.sh <variant> (module-arm64-v8a|module-x86_64|module|windows-portable|linux-portable)}"
ver="$(grep -m1 '^version=' "$ROOT/module/module.prop" | cut -d= -f2)"

echo "dotlink-${variant}-${ver}.zip"
