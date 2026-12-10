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
cp -f "$OVERLAY_ROOT/custom/fonts/space_grotesk.ttf" "$TARGET/frontend/src/styles/fonts/space_grotesk.ttf"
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

# 3. HTML title + i18n rebranding & Servers rename (preserves all remaining keys for check-i18n.ts)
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

removed_keys = (
    "overview.quickActions",
    "overview.openProfiles",
    "overview.updateAllSubs",
    "overview.pingAll",
    "overview.backupRestore",
)

i18n_dir = target / "frontend/src/i18n"
for path in sorted(i18n_dir.glob("*.ts")):
    if path.name in ("index.ts", "messages.ts", "runtime.ts", "types.ts"):
        continue
    src = path.read_text(encoding="utf-8")
    src = src.replace("Kasumi Proxy", brand)
    src = re.sub(r"\bKasumi\b", brand, src)

    if path.name == "en.ts":
        src = src.replace('"nav.profiles": "Profiles"', '"nav.profiles": "Servers"')
        src = src.replace('"profiles.title": "Profiles"', '"profiles.title": "Servers"')
        src = src.replace('"overview.profilesCounter": "Profiles"', '"overview.profilesCounter": "Servers"')

    # Remove unused quick-action keys so check-i18n.ts stays clean
    for key in removed_keys:
        src = re.sub(rf'^\s*"{re.escape(key)}":\s*"[^"]*",?\n', "", src, flags=re.MULTILINE)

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

# 5b. Sync Android module directory paths in Rust daemon & WebUI fallback with MODULE_ID
python3 - "$TARGET" "$MODULE_ID" <<'PY'
import sys
from pathlib import Path

target = Path(sys.argv[1])
mod_id = sys.argv[2]

paths_rs = target / "crates/kasumi-daemon/src/android/paths.rs"
p_src = paths_rs.read_text(encoding="utf-8")
old_mod = "/data/adb/modules/kasumi-proxy"
new_mod = f"/data/adb/modules/{mod_id}"
count = p_src.count(old_mod)
if count == 0:
    raise SystemExit("Failed to find /data/adb/modules/kasumi-proxy in android/paths.rs")
paths_rs.write_text(p_src.replace(old_mod, new_mod), encoding="utf-8")

run_rs = target / "crates/kasumi-daemon/src/run.rs"
r_src = run_rs.read_text(encoding="utf-8")
old_exe = '"/data/adb/kasumi-proxy/bin/kasumi-proxy"'
if old_exe in r_src:
    run_rs.write_text(
        r_src.replace(old_exe, f'"/data/adb/modules/{mod_id}/bin/kasumi-proxy"'),
        encoding="utf-8",
    )

ksu_ts = target / "frontend/src/lib/ksu-webui.ts"
k_src = ksu_ts.read_text(encoding="utf-8")
if 'defaultId = "kasumi-proxy"' in k_src:
    ksu_ts.write_text(
        k_src.replace('defaultId = "kasumi-proxy"', f'defaultId = "{mod_id}"', 1),
        encoding="utf-8",
    )

ws_ts = target / "frontend/src/lib/ws-rpc.ts"
w_src = ws_ts.read_text(encoding="utf-8")
if 'getModuleId("kasumi-proxy")' in w_src:
    ws_ts.write_text(
        w_src.replace('getModuleId("kasumi-proxy")', f'getModuleId("{mod_id}")', 1),
        encoding="utf-8",
    )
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

# 7. UI Layout Enhancements (Servers 3-dot menu + single Group bar + clean Nothing OS Overview)
python3 - "$TARGET" <<'PY'
import re, sys
from pathlib import Path

target = Path(sys.argv[1])

# 7a. ProfilesToolbar.tsx: 4 header icons (Search, Test, Add, 3-dot menu) + Sort/Groups/Bulk inside 3-dot Sheet
pt_path = target / "frontend/src/features/profiles/ProfilesToolbar.tsx"
pt = pt_path.read_text(encoding="utf-8")

old_imp = 'import { AppBar, Btn, Card, Chip, GroupPicker, Icon, IconBtn } from "../../components";'
if old_imp not in pt:
    raise SystemExit("Failed to match ProfilesToolbar components import")
pt = pt.replace(
    old_imp,
    'import { useState } from "react";\nimport {\n  AppBar,\n  Btn,\n  Card,\n  Chip,\n  GroupPicker,\n  Icon,\n  IconBtn,\n  SectionLabel,\n  Sheet,\n  SheetAction,\n} from "../../components";',
    1,
)

old_bulk = '  const bulkDisabled = selectedCount === 0;\n'
if old_bulk not in pt:
    raise SystemExit("Failed to match bulkDisabled in ProfilesToolbar.tsx")
pt = pt.replace(
    old_bulk,
    '  const [menuOpen, setMenuOpen] = useState(false);\n  const bulkDisabled = selectedCount === 0;\n',
    1,
)

old_actions = '''        actions={
          <>
            <IconBtn
              name={searchOpen ? "search_off" : "search"}
              title={t("profiles.search")}
              onClick={onToggleSearch}
            />
            <IconBtn name="speed" title={t("profiles.pingAll")} onClick={onOpenPingSheet} />
            <IconBtn
              name="folder_managed"
              title={t("profiles.manageGroups")}
              onClick={onManageGroups}
            />
            <IconBtn
              name={bulkMode ? "close" : "select_all"}
              title={bulkMode ? t("profiles.closeBulk") : t("profiles.bulk")}
              onClick={onToggleBulk}
            />
            <IconBtn name="add" title={t("profiles.newProfile")} onClick={onOpenAdd} />
          </>
        }'''

new_actions = '''        actions={
          <>
            <IconBtn
              name={searchOpen ? "search_off" : "search"}
              title={t("profiles.search")}
              onClick={onToggleSearch}
            />
            <IconBtn name="speed" title={t("profiles.pingAll")} onClick={onOpenPingSheet} />
            <IconBtn name="add" title={t("profiles.newProfile")} onClick={onOpenAdd} />
            <IconBtn
              name="more_vert"
              title={t("profiles.filterSort")}
              onClick={() => setMenuOpen(true)}
            />
          </>
        }'''

if old_actions not in pt:
    raise SystemExit("Failed to match ProfilesToolbar actions block")
pt = pt.replace(old_actions, new_actions, 1)

new_group_only_bar = '''      {/* Single compact Group filter row (Sort moved into 3-dot menu) */}
      <div className="dl-filter-row">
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

pt, n = re.subn(
    r'      \{/\* Sort row \*/\}.*?      \{bulkMode && \(',
    new_group_only_bar + '      {bulkMode && (',
    pt,
    count=1,
    flags=re.DOTALL,
)
if n != 1:
    raise SystemExit("Failed to match ProfilesToolbar Sort+Group filter block")

menu_sheet = '''      <Sheet open={menuOpen} title={t("profiles.title")} onClose={() => setMenuOpen(false)}>
        <SectionLabel>{t("profiles.filterSort")}</SectionLabel>
        <div className="segmented" style={{ marginBottom: 14 }}>
          <button
            type="button"
            className={sort === "name" ? "active" : ""}
            onClick={() => {
              setSort("name");
              setMenuOpen(false);
            }}
          >
            {t("profiles.sortName")}
          </button>
          <button
            type="button"
            className={sort === "ping" ? "active" : ""}
            onClick={() => {
              setSort("ping");
              setMenuOpen(false);
            }}
          >
            {t("profiles.sortPing")}
          </button>
        </div>
        <SheetAction
          icon="folder_managed"
          label={t("profiles.manageGroups")}
          onClick={() => {
            setMenuOpen(false);
            onManageGroups();
          }}
        />
        <SheetAction
          icon={bulkMode ? "close" : "select_all"}
          label={bulkMode ? t("profiles.closeBulk") : t("profiles.bulk")}
          onClick={() => {
            setMenuOpen(false);
            onToggleBulk();
          }}
        />
      </Sheet>
    </>'''

if not pt.rstrip().endswith("</>  );}") and "    </>\n  );\n}" not in pt:
    raise SystemExit("Failed to find closing fragment in ProfilesToolbar.tsx")
pt = pt.replace("    </>\n  );\n}", menu_sheet + "\n  );\n}", 1)
pt_path.write_text(pt, encoding="utf-8")

# 7b. Overview.tsx: Nothing OS Home Dashboard colors, modular telemetry, remove Quick Actions, normal Counter font
ov_path = target / "frontend/src/features/overview/Overview.tsx"
ov = ov_path.read_text(encoding="utf-8")

ov = ov.replace('import { askRemoveUnreachable } from "../profiles/confirmations";\n', "", 1)
ov = ov.replace('import { PingActionsSheet } from "../profiles/PingActionsSheet";\n', "", 1)

ov = ov.replace(
    '''export default function Overview({
  onNavigate,
  onOpenLogs,
  onOpenBackup,
}: {
  onNavigate: (screen: "overview" | "profiles" | "subs" | "settings") => void;
  onOpenLogs: () => void;
  onOpenBackup: () => void;
}) {''',
    '''export default function Overview({
  onNavigate,
  onOpenLogs,
}: {
  onNavigate: (screen: "overview" | "profiles" | "subs" | "settings") => void;
  onOpenLogs: () => void;
  onOpenBackup?: () => void;
}) {''',
    1,
)

for dead_line in (
    "  const testAll = useAppStore((s) => s.testAll);\n",
    "  const speedTesting = useAppStore((s) => s.speedTesting);\n",
    "  const removeUnreachable = useAppStore((s) => s.removeUnreachable);\n",
    "  const selectBest = useAppStore((s) => s.selectBest);\n",
    "  const [pingSheetOpen, setPingSheetOpen] = useState(false);\n",
    "  const updateAllSubs = useAppStore((s) => s.updateAllSubs);\n",
):
    ov = ov.replace(dead_line, "", 1)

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

# Remove Quick Actions section + PingActionsSheet from Overview JSX
ov, q_n = re.subn(
    r'        <SectionLabel>\{t\("overview\.quickActions"\)\}</SectionLabel>.*?<PingActionsSheet.*?        />\n',
    "",
    ov,
    count=1,
    flags=re.DOTALL,
)
if q_n != 1:
    raise SystemExit("Failed to remove QuickActions block from Overview.tsx")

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

# Remove unused QuickAction component at bottom of Overview.tsx
ov, qa_n = re.subn(
    r'\nfunction QuickAction\(.*?\}\n*$',
    "\n",
    ov,
    count=1,
    flags=re.DOTALL,
)
if qa_n != 1:
    raise SystemExit("Failed to remove QuickAction helper from Overview.tsx")

ov_path.write_text(ov, encoding="utf-8")
PY

# 8. Install split-CPU packaging & update manifest scripts
cp -f "$OVERLAY_ROOT/scripts/artifact-name.sh" "$TARGET/scripts/artifact-name.sh"
cp -f "$OVERLAY_ROOT/scripts/package-release.sh" "$TARGET/scripts/package-release.sh"
cp -f "$OVERLAY_ROOT/scripts/gen-update-json.sh" "$TARGET/scripts/gen-update-json.sh"
chmod +x "$TARGET/scripts/artifact-name.sh" "$TARGET/scripts/package-release.sh" "$TARGET/scripts/gen-update-json.sh"

# 9. Settings responsiveness: optimistic UI writes + concurrent cached device_facts on Android
python3 - "$TARGET" <<'PY'
import sys
from pathlib import Path

target = Path(sys.argv[1])

# 9a. Optimistic settings & route mutations in frontend/src/store/useAppStore.ts
store_path = target / "frontend/src/store/useAppStore.ts"
store = store_path.read_text(encoding="utf-8")

old_apply_settings = '        settings: mergeSettings(next.settings),'
new_apply_settings = (
    '        settings: settingsPatch\n'
    '          ? { ...mergeSettings(next.settings), ...settingsPatch }\n'
    '          : mergeSettings(next.settings),'
)
if old_apply_settings not in store:
    raise SystemExit("Failed to find settings merge in applyState")
store = store.replace(old_apply_settings, new_apply_settings, 1)

old_write_settings = '''  let settingsPatch: Partial<AdvancedSettings> | null = null;
  let settingsChain: Promise<void> = Promise.resolve();
  const writeSettings = (patch: Partial<AdvancedSettings>): Promise<void> => {
    const startsFlush = settingsPatch === null;
    settingsPatch = { ...(settingsPatch ?? {}), ...patch };
    if (startsFlush) {
      settingsChain = settingsChain
        .catch(() => {})
        .then(() => {
          const merged = settingsPatch ?? {};
          settingsPatch = null;
          return mutate({ kind: "setSettings", settings: { ...get().settings, ...merged } });
        });
    }
    return settingsChain;
  };'''

new_write_settings = '''  let settingsPatch: Partial<AdvancedSettings> | null = null;
  let settingsChain: Promise<void> = Promise.resolve();
  let settingsSnapshot: AdvancedSettings | null = null;
  let settingsWriteSeq = 0;
  const writeSettings = (patch: Partial<AdvancedSettings>): Promise<void> => {
    if (settingsSnapshot === null) settingsSnapshot = get().settings;
    settingsWriteSeq += 1;
    // Optimistically update store immediately so toggles/segmented controls respond with zero lag.
    set((s) => ({ settings: { ...s.settings, ...patch } }));
    const startsFlush = settingsPatch === null;
    settingsPatch = { ...(settingsPatch ?? {}), ...patch };
    if (startsFlush) {
      settingsChain = settingsChain
        .catch(() => {})
        .then(() => {
          const merged = settingsPatch ?? {};
          settingsPatch = null;
          const flushSeq = settingsWriteSeq;
          return mutate({ kind: "setSettings", settings: { ...get().settings, ...merged } })
            .catch((e: unknown) => {
              if (flushSeq === settingsWriteSeq && settingsSnapshot) {
                set({ settings: settingsSnapshot });
              }
              throw e;
            })
            .finally(() => {
              if (flushSeq === settingsWriteSeq && settingsPatch === null) {
                settingsSnapshot = null;
              }
            });
        });
    }
    return settingsChain;
  };'''

if old_write_settings not in store:
    raise SystemExit("Failed to find writeSettings in useAppStore.ts")
store = store.replace(old_write_settings, new_write_settings, 1)

old_save_route = '''    saveRoute(route) {
      return mutate({ kind: "upsertRoute", route });
    },'''
new_save_route = '''    saveRoute(route) {
      const prev = get().routes;
      if (prev.some((r) => r.id === route.id)) {
        set({ routes: prev.map((r) => (r.id === route.id ? route : r)) });
      }
      return mutate({ kind: "upsertRoute", route }).catch((e: unknown) => {
        set({ routes: prev });
        throw e;
      });
    },'''
if old_save_route not in store:
    raise SystemExit("Failed to find saveRoute in useAppStore.ts")
store = store.replace(old_save_route, new_save_route, 1)

store_path.write_text(store, encoding="utf-8")

# 9b. Concurrent + cached Android device_facts so DNS & Connection does not stall state_write with 10 serial getprop spawns
plat_path = target / "crates/kasumi-daemon/src/android/platform.rs"
plat = plat_path.read_text(encoding="utf-8")

old_facts = '''    async fn device_facts(&self) -> DeviceFacts {
        let mut locale = getprop("persist.sys.locale").await;
        if locale.is_empty() {
            locale = getprop("ro.product.locale").await;
        }
        // Happ reports TV builds as their own OS.
        let tv = getprop("ro.build.characteristics")
            .await
            .split(',')
            .any(|c| c.trim() == "tv");
        DeviceFacts {
            os: if tv { "AndroidTV" } else { "Android" }.into(),
            os_version: getprop("ro.build.version.release").await,
            model: getprop("ro.product.model").await,
            locale,
            build: AndroidBuild {
                manufacturer: getprop("ro.product.manufacturer").await,
                brand: getprop("ro.product.brand").await,
                device: getprop("ro.product.device").await,
                product: getprop("ro.product.name").await,
                board: getprop("ro.product.board").await,
                hardware: getprop("ro.hardware").await,
            },
            desktop: None,
        }
    }'''

new_facts = '''    async fn device_facts(&self) -> DeviceFacts {
        static CACHE: tokio::sync::OnceCell<DeviceFacts> = tokio::sync::OnceCell::const_new();
        CACHE
            .get_or_init(|| async {
                let (
                    persist_locale,
                    product_locale,
                    characteristics,
                    os_version,
                    model,
                    manufacturer,
                    brand,
                    device,
                    product,
                    board,
                    hardware,
                ) = tokio::join!(
                    getprop("persist.sys.locale"),
                    getprop("ro.product.locale"),
                    getprop("ro.build.characteristics"),
                    getprop("ro.build.version.release"),
                    getprop("ro.product.model"),
                    getprop("ro.product.manufacturer"),
                    getprop("ro.product.brand"),
                    getprop("ro.product.device"),
                    getprop("ro.product.name"),
                    getprop("ro.product.board"),
                    getprop("ro.hardware"),
                );
                let locale = if persist_locale.is_empty() {
                    product_locale
                } else {
                    persist_locale
                };
                // Happ reports TV builds as their own OS.
                let tv = characteristics.split(',').any(|c| c.trim() == "tv");
                DeviceFacts {
                    os: if tv { "AndroidTV" } else { "Android" }.into(),
                    os_version,
                    model,
                    locale,
                    build: AndroidBuild {
                        manufacturer,
                        brand,
                        device,
                        product,
                        board,
                        hardware,
                    },
                    desktop: None,
                }
            })
            .await
            .clone()
    }'''

if old_facts not in plat:
    raise SystemExit("Failed to find device_facts in android/platform.rs")
plat = plat.replace(old_facts, new_facts, 1)
plat_path.write_text(plat, encoding="utf-8")
PY

echo "✅ DotLink overlay applied cleanly."
