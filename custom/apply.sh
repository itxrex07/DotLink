#!/usr/bin/env bash
# ==========================================================================
# custom/apply.sh
# Applies DotLink branding, Nothing OS theme, icons/fonts, and split-CPU
# packaging patches cleanly onto an upstream Kasumi-Proxy checkout.
#
# Usage:
#   DOTLINK_REPO="youruser/DotLink" bash custom/apply.sh /path/to/upstream
# ==========================================================================
set -euo pipefail

OVERLAY_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-$PWD}"
DOTLINK_REPO="${DOTLINK_REPO:-${GITHUB_REPOSITORY:-youruser/DotLink}}"
BRAND_NAME="${BRAND_NAME:-DotLink}"
MODULE_ID="${MODULE_ID:-dotlink}"
APP_IDENTIFIER="${APP_IDENTIFIER:-app.dotlink.proxy}"

if [ ! -f "$TARGET/module/module.prop" ] || [ ! -d "$TARGET/frontend/src" ]; then
  echo "❌ Target does not look like a Kasumi-Proxy checkout: $TARGET" >&2
  exit 1
fi

echo "→ Applying DotLink Nothing-OS overlay onto: $TARGET"
echo "  repo=$DOTLINK_REPO brand=$BRAND_NAME id=$MODULE_ID"

# 1. Fonts & Nothing OS CSS theme
mkdir -p "$TARGET/frontend/src/styles/fonts"
cp -f "$OVERLAY_ROOT/custom/fonts/doto.ttf" "$TARGET/frontend/src/styles/fonts/doto.ttf"
cp -f "$OVERLAY_ROOT/custom/fonts/jetbrains_mono.ttf" "$TARGET/frontend/src/styles/fonts/jetbrains_mono.ttf"
cp -f "$OVERLAY_ROOT/custom/nothing-theme.css" "$TARGET/frontend/src/styles/nothing-theme.css"

python3 - "$TARGET/frontend/src/main.tsx" <<'PY'
import sys
from pathlib import Path

p = Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
line = 'import "./styles/nothing-theme.css";'
if line not in text:
    anchor = 'import "./styles/globals.css";'
    if anchor not in text:
        raise SystemExit("Could not find globals.css import in main.tsx")
    text = text.replace(anchor, f"{anchor}\n{line}", 1)
    p.write_text(text, encoding="utf-8")
PY

# 2. Icons & Logos (Android Module + Web Favicon + Windows/Tauri)
cp -f "$OVERLAY_ROOT/custom/icons/module-logo.png" "$TARGET/module/logo.png"
cp -f "$OVERLAY_ROOT/custom/icons/favicon.png" "$TARGET/frontend/public/favicon.png"
for icon_file in "$OVERLAY_ROOT"/custom/icons/*.png "$OVERLAY_ROOT"/custom/icons/icon.ico; do
  name="$(basename "$icon_file")"
  case "$name" in
    module-logo.png|favicon.png) continue ;;
  esac
  cp -f "$icon_file" "$TARGET/src-tauri/icons/$name"
done

# 3. HTML title + i18n rebranding (preserves all keys for check-i18n.ts)
python3 - "$TARGET" "$BRAND_NAME" <<'PY'
import re, sys
from pathlib import Path

target = Path(sys.argv[1])
brand = sys.argv[2]

html = target / "frontend/index.html"
html.write_text(
    html.read_text(encoding="utf-8").replace("<title>Kasumi Proxy</title>", f"<title>{brand}</title>"),
    encoding="utf-8",
)

i18n_dir = target / "frontend/src/i18n"
for path in sorted(i18n_dir.glob("*.ts")):
    if path.name in ("index.ts", "messages.ts", "runtime.ts", "types.ts"):
        continue
    src = path.read_text(encoding="utf-8")
    # Replace brand name occurrences cleanly inside dictionary files
    src = src.replace("Kasumi Proxy", brand)
    src = re.sub(r"\bKasumi\b", brand, src)
    path.write_text(src, encoding="utf-8")
PY

# 4. Windows/Tauri user-facing config & tray strings
python3 - "$TARGET" "$BRAND_NAME" "$APP_IDENTIFIER" "$DOTLINK_REPO" "${TAURI_SIGNING_PUBLIC_KEY:-}" <<'PY'
import json, sys
from pathlib import Path

target = Path(sys.argv[1])
brand, identifier, repo, pubkey = sys.argv[2:6]

conf_path = target / "src-tauri/tauri.conf.json"
conf = json.loads(conf_path.read_text(encoding="utf-8"))
conf["productName"] = brand
conf["identifier"] = identifier
for win in conf.get("app", {}).get("windows", []):
    win["title"] = brand

bundle = conf.setdefault("bundle", {})
bundle["shortDescription"] = f"{brand} — System-wide transparent proxy (Xray-core / sing-box)."
bundle["longDescription"] = (
    f"{brand} routes traffic through Xray-core or sing-box with a native TUN and policy routing."
)
bundle["publisher"] = brand
bundle["homepage"] = f"https://github.com/{repo}"

updater = conf.setdefault("plugins", {}).setdefault("updater", {})
updater["endpoints"] = [f"https://github.com/{repo}/releases/latest/download/latest.json"]
if pubkey.strip():
    updater["pubkey"] = pubkey.strip()
    bundle["createUpdaterArtifacts"] = True
else:
    bundle["createUpdaterArtifacts"] = False

conf_path.write_text(json.dumps(conf, indent=2) + "\n", encoding="utf-8")

lib_rs = target / "src-tauri/src/lib.rs"
rs_src = lib_rs.read_text(encoding="utf-8")
rs_src = rs_src.replace('"Show Kasumi Proxy"', f'"Show {brand}"')
rs_src = rs_src.replace('.tooltip("Kasumi Proxy")', f'.tooltip("{brand}")')
rs_src = rs_src.replace('"Kasumi Proxy — startup failed"', f'"{brand} — startup failed"')
lib_rs.write_text(rs_src, encoding="utf-8")
PY

# 5. Android module.prop rebrand (keeps upstream version & versionCode)
python3 - "$TARGET/module/module.prop" "$MODULE_ID" "$BRAND_NAME" "$DOTLINK_REPO" <<'PY'
import re, sys
from pathlib import Path

prop = Path(sys.argv[1])
mod_id, brand, repo = sys.argv[2:5]
lines = prop.read_text(encoding="utf-8").splitlines()
out = []
for line in lines:
    if line.startswith("id="):
        out.append(f"id={mod_id}")
    elif line.startswith("name="):
        out.append(f"name={brand}")
    elif line.startswith("author="):
        out.append(f"author={brand}")
    elif line.startswith("description="):
        out.append(
            f"description=Nothing-inspired system-wide transparent proxy engine using Xray-core / sing-box."
        )
    elif line.startswith("updateJson="):
        out.append(f"updateJson=https://raw.githubusercontent.com/{repo}/main/update-arm64.json")
    else:
        out.append(line)
prop.write_text("\n".join(out) + "\n", encoding="utf-8")
PY

# 6. Guard module/customize.sh against flashing the wrong CPU zip
python3 - "$TARGET/module/customize.sh" "$BRAND_NAME" <<'PY'
import sys
from pathlib import Path

p = Path(sys.argv[1])
brand = sys.argv[2]
text = p.read_text(encoding="utf-8")

guard_arm64 = '''arm64)
\tif ! unzip -l "$ZIPFILE" "bin/arm64-v8a/*" >/dev/null 2>&1; then
\t\tui_print "❌ This zip does not contain arm64-v8a binaries."
\t\tabort "Download the arm64-v8a build for this device!"
\tfi'''

guard_x64 = '''x64)
\tif ! unzip -l "$ZIPFILE" "bin/x86_64/*" >/dev/null 2>&1; then
\t\tui_print "❌ This zip does not contain x86_64 binaries."
\t\tabort "Download the x86_64 build for this device!"
\tfi'''

if "This zip does not contain arm64-v8a binaries" not in text:
    text = text.replace("arm64)", guard_arm64, 1)
    text = text.replace("x64)", guard_x64, 1)

text = text.replace("Kasumi Proxy configuration deployment complete!", f"{brand} deployment complete!")
p.write_text(text, encoding="utf-8")
PY

# 7. UI Layout Enhancements (Unified Profiles filter row + Nothing OS Home Dashboard)
python3 - "$TARGET" <<'PY'
import sys
from pathlib import Path

target = Path(sys.argv[1])

# 7a. ProfilesToolbar.tsx: combine Sort + Group into one compact horizontal row
pt_path = target / "frontend/src/features/profiles/ProfilesToolbar.tsx"
pt = pt_path.read_text(encoding="utf-8")

new_filter_block = '''      {/* Unified Sort + Group filter row */}
      <div className="dl-filter-row">
        <div className="dl-sort-seg" role="group" aria-label={t("profiles.filterSort")}>
          <button
            type="button"
            className={`dl-sort-btn${sort === "name" ? " active" : ""}`}
            onClick={() => setSort("name")}
          >
            {t("profiles.sortName")}
          </button>
          <button
            type="button"
            className={`dl-sort-btn${sort === "ping" ? " active" : ""}`}
            onClick={() => setSort("ping")}
          >
            {t("profiles.sortPing")}
          </button>
        </div>
        <span className="dl-filter-divider" aria-hidden="true" />
        <div className="dl-group-scroll" role="group" aria-label={t("profiles.filterGroup")}>
          <Chip active={groupFilter === "all"} onClick={() => setGroupFilter("all")}>
            {t("profiles.filterAll")}
          </Chip>
          {groups.map((group) => (
            <Chip
              key={group.id}
              active={groupFilter === group.id}
              onClick={() => setGroupFilter(group.id)}
            >
              {group.name}
            </Chip>
          ))}
        </div>
      </div>

'''

import re
pt_new, n = re.subn(
    r'      \{/\* Sort row \*/\}.*?      \{bulkMode && \(',
    new_filter_block + '      {bulkMode && (',
    pt,
    count=1,
    flags=re.DOTALL,
)
if n != 1:
    raise SystemExit("Failed to match ProfilesToolbar Sort+Group filter block")
pt_path.write_text(pt_new, encoding="utf-8")

# 7b. Overview.tsx: Nothing OS Home Dashboard colors, modular telemetry grid & Doto counters
ov_path = target / "frontend/src/features/overview/Overview.tsx"
ov = ov_path.read_text(encoding="utf-8")

ov = ov.replace(
    '                  : "transparent",',
    '                  : "radial-gradient(110% 110% at 100% 0%, var(--nothing-red-soft), transparent 58%)",',
    1,
)
ov = ov.replace(
    '<div style={{ display: "flex", gap: 22, marginTop: 18, flexWrap: "wrap" }}>',
    '<div className="dl-hero-stats">',
    1,
)
ov = ov.replace(
    '''                  ...(stoppable
                    ? {}
                    : { background: "var(--running)", color: "var(--on-running)" }),''',
    '                  /* Nothing OS: stark white Start CTA, Nothing Red Stop CTA */',
    1,
)
ov = ov.replace(
    '''    <Card onClick={onClick} style={{ cursor: "pointer", padding: 14, textAlign: "left" }}>
      <Icon name={icon} style={{ fontSize: 20, color: "var(--primary)" }} />
      <div style={{ fontSize: 26, fontWeight: 700, marginTop: 6, lineHeight: 1 }}>{n}</div>
      <div style={{ fontSize: 12, color: "var(--on-surface-variant)", marginTop: 3 }}>{label}</div>
    </Card>''',
    '''    <Card onClick={onClick} style={{ cursor: "pointer", padding: 14, textAlign: "left" }}>
      <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", marginBottom: 8 }}>
        <Icon name={icon} style={{ fontSize: 18, color: "var(--on-surface-variant)" }} />
        <span style={{ width: 5, height: 5, borderRadius: "50%", background: "var(--nothing-red)" }} />
      </div>
      <div className="dl-counter-num">{n}</div>
      <div className="dl-counter-label">{label}</div>
    </Card>''',
    1,
)
ov = ov.replace(
    '''      <div
        style={{
          width: 38,
          height: 38,
          borderRadius: 11,
          background: "var(--primary-container)",
          color: "var(--on-primary-container)",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          flex: "0 0 auto",
        }}
      >''',
    '      <div className="dl-quick-icon">',
    1,
)
ov_path.write_text(ov, encoding="utf-8")
PY

# 8. Install split-CPU packaging & update manifest scripts
cp -f "$OVERLAY_ROOT/scripts/artifact-name.sh" "$TARGET/scripts/artifact-name.sh"
cp -f "$OVERLAY_ROOT/scripts/package-release.sh" "$TARGET/scripts/package-release.sh"
cp -f "$OVERLAY_ROOT/scripts/gen-update-json.sh" "$TARGET/scripts/gen-update-json.sh"
chmod +x "$TARGET/scripts/artifact-name.sh" "$TARGET/scripts/package-release.sh" "$TARGET/scripts/gen-update-json.sh"

echo "✅ DotLink overlay applied cleanly."
