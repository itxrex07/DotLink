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

# 3. HTML title + i18n rebranding, Servers/Split/Delete labels (stale keys pruned after Step 7)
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

SPLIT_LABEL = {
    "en.ts": "Split",
    "ar.ts": "تقسيم",
    "es.ts": "Dividir",
    "hi.ts": "स्प्लिट",
    "pt.ts": "Dividir",
    "ru.ts": "Сплит",
    "vi.ts": "Tách app",
    "zh.ts": "分流",
}

DELETE_ALL_LABEL = {
    "en.ts": "Delete all",
    "ar.ts": "حذف الكل",
    "es.ts": "Eliminar todo",
    "hi.ts": "सभी हटाएं",
    "pt.ts": "Excluir tudo",
    "ru.ts": "Удалить все",
    "vi.ts": "Xóa tất cả",
    "zh.ts": "删除全部",
}

DEDUP_LABEL = {
    "en.ts": "Remove duplicates",
    "ar.ts": "إزالة المكررة",
    "es.ts": "Eliminar duplicados",
    "hi.ts": "डुप्लिकेट हटाएं",
    "pt.ts": "Remover duplicados",
    "ru.ts": "Удалить дубликаты",
    "vi.ts": "Xóa trùng lặp",
    "zh.ts": "移除重复项",
}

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
        src = src.replace('"overview.running": "Service running"', '"overview.running": "Connected"')
        src = src.replace('"overview.stopped": "Service stopped"', '"overview.stopped": "Disconnected"')

    if '"nav.split":' not in src:
        split_val = SPLIT_LABEL.get(path.name, "Split")
        anchor = '  "nav.settings":'
        if anchor not in src:
            raise SystemExit(f"Could not find nav.settings in {path.name}")
        src = src.replace(anchor, f'  "nav.split": "{split_val}",\n{anchor}', 1)

    if '"profiles.menu.deleteAll":' not in src:
        del_all_val = DELETE_ALL_LABEL.get(path.name, "Delete all")
        dedup_val = DEDUP_LABEL.get(path.name, "Remove duplicates")
        anchor = '  "profiles.bulkDelete":'
        if anchor not in src:
            raise SystemExit(f"Could not find profiles.bulkDelete in {path.name}")
        src = src.replace(
            anchor,
            f'  "profiles.menu.deleteAll": "{del_all_val}",\n'
            f'  "profiles.menu.removeDuplicates": "{dedup_val}",\n'
            f'{anchor}',
            1,
        )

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

# 7. UI Layout & Navigation Overhaul
python3 - "$TARGET" "$BRAND_NAME" <<'PY'
import re, sys
from pathlib import Path

target = Path(sys.argv[1])
brand = sys.argv[2]

# ---------------------------------------------------------------------------
# 7a. App.tsx: Replace "subs" navbar tab with "split", route #subs -> #settings/subs,
#              brand siderail as DotLink, pass onOpenGroup into Settings.
# ---------------------------------------------------------------------------
app_path = target / "frontend/src/App.tsx"
app = app_path.read_text(encoding="utf-8")

app = app.replace(
    'const Subscriptions = lazy(() => import("./features/subscriptions/Subscriptions"));\n',
    "",
    1,
)
app = app.replace(
    'type Tab = "overview" | "profiles" | "subs" | "settings";',
    'type Tab = "overview" | "profiles" | "split" | "settings";\ntype NavTarget = Tab | "settings/subs";',
    1,
)

old_init_tab = '''function getInitialTab(): Tab {
  if (typeof window !== "undefined") {
    const hash = window.location.hash.replace("#", "");
    if (hash === "profiles" || hash === "subs") return hash;
    // Settings pages live under "settings/<page>".
    if (hash === "settings" || hash.startsWith("settings/")) return "settings";
  }
  return "overview";
}'''

new_init_tab = '''function getInitialTab(): Tab {
  if (typeof window !== "undefined") {
    const hash = window.location.hash.replace("#", "");
    if (hash === "profiles" || hash === "split") return hash;
    if (hash === "subs") {
      window.location.hash = "settings/subs";
      return "settings";
    }
    // Settings pages live under "settings/<page>".
    if (hash === "settings" || hash.startsWith("settings/")) return "settings";
  }
  return "overview";
}'''

if old_init_tab not in app:
    raise SystemExit("Failed to match getInitialTab in App.tsx")
app = app.replace(old_init_tab, new_init_tab, 1)

app = app.replace('  const [appFilterOpen, setAppFilterOpen] = useState(false);\n', "", 1)

old_nav_usememo = '''      go(next: Tab, group: string | null = null) {
        // Sent to a group from another screen: Profiles opens on that group
        // alone, without a search left from before hiding some of it.
        if (group) useProfilesView.setState({ groupFilter: group, query: "", searchOpen: false });
        setEditorId(null);
        setBackupOpen(false);
        setLogsOpen(false);
        setAppFilterOpen(false);
        setTab(next);
        window.location.hash = next;
      },'''

new_nav_usememo = '''      go(next: NavTarget, group: string | null = null) {
        // Sent to a group from another screen: Profiles opens on that group
        // alone, without a search left from before hiding some of it.
        if (group) useProfilesView.setState({ groupFilter: group, query: "", searchOpen: false });
        setEditorId(null);
        setBackupOpen(false);
        setLogsOpen(false);
        const tabTarget: Tab = next === "settings/subs" ? "settings" : next;
        setTab(tabTarget);
        window.location.hash = next;
      },'''

if old_nav_usememo not in app:
    raise SystemExit("Failed to match nav.go in App.tsx")
app = app.replace(old_nav_usememo, new_nav_usememo, 1)

app = app.replace(
    '''      openAppFilter() {
        setAppFilterOpen(true);
      },''',
    '''      openAppFilter() {
        setEditorId(null);
        setBackupOpen(false);
        setLogsOpen(false);
        setTab("split");
        window.location.hash = "split";
      },''',
    1,
)

old_nav_items = '''  const navItems: Array<{
    id: Tab;
    icon: string;
    labelKey: "nav.overview" | "nav.profiles" | "nav.subs" | "nav.settings";
  }> = [
    { id: "overview", icon: "space_dashboard", labelKey: "nav.overview" },
    { id: "profiles", icon: "dns", labelKey: "nav.profiles" },
    { id: "subs", icon: "cloud_sync", labelKey: "nav.subs" },
    { id: "settings", icon: "tune", labelKey: "nav.settings" },
  ];'''

new_nav_items = '''  const navItems: Array<{
    id: Tab;
    icon: string;
    labelKey: "nav.overview" | "nav.profiles" | "nav.split" | "nav.settings";
  }> = [
    { id: "overview", icon: "space_dashboard", labelKey: "nav.overview" },
    { id: "profiles", icon: "dns", labelKey: "nav.profiles" },
    { id: "split", icon: "alt_route", labelKey: "nav.split" },
    { id: "settings", icon: "tune", labelKey: "nav.settings" },
  ];'''

if old_nav_items not in app:
    raise SystemExit("Failed to match navItems in App.tsx")
app = app.replace(old_nav_items, new_nav_items, 1)

app = app.replace(
    'const navVisible = !editorId && !backupOpen && !logsOpen && !appFilterOpen;',
    'const navVisible = !editorId && !backupOpen && !logsOpen;',
    1,
)

old_current_screen = '''  const currentScreen =
    tab === "overview" ? (
      <Overview onNavigate={nav.go} onOpenLogs={nav.openLogs} onOpenBackup={nav.openBackup} />
    ) : tab === "profiles" ? (
      <Profiles onOpenEditor={nav.openEditor} />
    ) : tab === "subs" ? (
      <Subscriptions onOpenGroup={(group) => nav.go("profiles", group)} />
    ) : (
      <Settings
        onOpenBackup={nav.openBackup}
        onOpenLogs={nav.openLogs}
        onOpenAppFilter={nav.openAppFilter}
      />
    );'''

new_current_screen = '''  const currentScreen =
    tab === "overview" ? (
      <Overview onNavigate={nav.go} onOpenLogs={nav.openLogs} onOpenBackup={nav.openBackup} />
    ) : tab === "profiles" ? (
      <Profiles onOpenEditor={nav.openEditor} />
    ) : tab === "split" ? (
      <AppFilterPage embedded />
    ) : (
      <Settings
        onOpenBackup={nav.openBackup}
        onOpenLogs={nav.openLogs}
        onOpenAppFilter={nav.openAppFilter}
        onOpenGroup={(group) => nav.go("profiles", group)}
      />
    );'''

if old_current_screen not in app:
    raise SystemExit("Failed to match currentScreen in App.tsx")
app = app.replace(old_current_screen, new_current_screen, 1)

app = app.replace('<div className="siderail-brand">kasumi</div>', f'<div className="siderail-brand">{brand}</div>', 1)

old_app_filter_modal = '''      {appFilterOpen && (
        <Suspense fallback={null}>
          <AppFilterPage onBack={() => setAppFilterOpen(false)} />
        </Suspense>
      )}
'''
if old_app_filter_modal not in app:
    raise SystemExit("Failed to remove appFilterOpen modal in App.tsx")
app = app.replace(old_app_filter_modal, "", 1)

app_path.write_text(app, encoding="utf-8")

# ---------------------------------------------------------------------------
# 7b. Settings pages.ts, Settings.tsx, Subscriptions.tsx (move Subscriptions into Settings)
# ---------------------------------------------------------------------------
pages_path = target / "frontend/src/features/settings/pages.ts"
pages = pages_path.read_text(encoding="utf-8")
old_pages = '  { id: "routing", icon: "alt_route", titleKey: "settings.page.routing" },'
new_pages = (
    '  { id: "routing", icon: "alt_route", titleKey: "settings.page.routing" },\n'
    '  { id: "subs", icon: "cloud_sync", titleKey: "subs.title" },'
)
if old_pages not in pages:
    raise SystemExit("Failed to match SETTINGS_PAGES in pages.ts")
pages_path.write_text(pages.replace(old_pages, new_pages, 1), encoding="utf-8")

settings_path = target / "frontend/src/features/settings/Settings.tsx"
st = settings_path.read_text(encoding="utf-8")

old_asset_lazy = '''const AssetFileSheet = lazy(() =>
  import("./AssetFileSheet").then((module) => ({ default: module.AssetFileSheet })),
);'''
new_lazy = (
    old_asset_lazy
    + '\nconst Subscriptions = lazy(() => import("../subscriptions/Subscriptions"));'
)
if old_asset_lazy not in st:
    raise SystemExit("Failed to match AssetFileSheet lazy import in Settings.tsx")
st = st.replace(old_asset_lazy, new_lazy, 1)

old_settings_sig = '''export default function Settings({
  onOpenBackup,
  onOpenLogs,
  onOpenAppFilter,
}: {
  onOpenBackup: () => void;
  onOpenLogs: () => void;
  onOpenAppFilter: () => void;
}) {'''

new_settings_sig = '''export default function Settings({
  onOpenBackup,
  onOpenLogs,
  onOpenAppFilter,
  onOpenGroup,
}: {
  onOpenBackup: () => void;
  onOpenLogs: () => void;
  onOpenAppFilter: () => void;
  onOpenGroup: (groupId: string) => void;
}) {'''

if old_settings_sig not in st:
    raise SystemExit("Failed to match Settings signature")
st = st.replace(old_settings_sig, new_settings_sig, 1)

old_summary = '''  const summary: Record<SettingsPage, string> = {
    routing:'''
new_summary = '''  const enabledSubsCount = subscriptions.filter((s) => s.enabled).length;
  const importedSubsCount = subscriptions.reduce((n, s) => n + s.count, 0);
  const summary: Record<SettingsPage, string> = {
    subs: t("subs.subtitle", { active: enabledSubsCount, imported: importedSubsCount }),
    routing:'''
if old_summary not in st:
    raise SystemExit("Failed to match summary in Settings.tsx")
st = st.replace(old_summary, new_summary, 1)

old_pagebody = '''      case "routing":
        return (
          <RoutingSection
            settings={settings}
            set={set}
            setRoutingMode={setRoutingMode}
            onOpenAppFilter={onOpenAppFilter}
          />
        );'''

new_pagebody = old_pagebody + '''
      case "subs":
        return (
          <Suspense fallback={null}>
            <Subscriptions embedded onOpenGroup={onOpenGroup} />
          </Suspense>
        );'''

if old_pagebody not in st:
    raise SystemExit("Failed to match case routing in Settings.tsx")
st = st.replace(old_pagebody, new_pagebody, 1)
settings_path.write_text(st, encoding="utf-8")

subs_path = target / "frontend/src/features/subscriptions/Subscriptions.tsx"
subs = subs_path.read_text(encoding="utf-8")

old_subs_sig = '''export default function Subscriptions({
  onOpenGroup,
}: {
  /** Show the group's profiles on the Profiles screen. */
  onOpenGroup: (groupId: string) => void;
}) {'''

new_subs_sig = '''export default function Subscriptions({
  onOpenGroup,
  embedded = false,
}: {
  /** Show the group's profiles on the Profiles screen. */
  onOpenGroup: (groupId: string) => void;
  embedded?: boolean;
}) {'''

if old_subs_sig not in subs:
    raise SystemExit("Failed to match Subscriptions signature")
subs = subs.replace(old_subs_sig, new_subs_sig, 1)

old_subs_ret = '''  return (
    <div className="app-region screen-enter">
      <AppBar
        title={t("subs.title")}
        subtitle={t("subs.subtitle", { active: enabledCount, imported: importedCount })}
        actions={
          <>
            <IconBtn
              name="folder_managed"
              title={t("profiles.manageGroups")}
              onClick={() => setManageGroupsOpen(true)}
            />
            <IconBtn
              name="ios_share"
              title={t("subs.export")}
              onClick={() => setExportOpen(true)}
            />
            <IconBtn
              name="cloud_sync"
              title={t("subs.updateAll")}
              onClick={() => void updateAllSubs()}
              disabled={updatingSubs.size > 0}
              spinning={updatingSubs.size > 0}
            />
            <IconBtn name="add" title={t("subs.add")} onClick={() => setAddOpen(true)} />
          </>
        }
      />

      <div className="scroll">'''

new_subs_ret = '''  const actionBtns = (
    <>
      <IconBtn
        name="folder_managed"
        title={t("profiles.manageGroups")}
        onClick={() => setManageGroupsOpen(true)}
      />
      <IconBtn name="ios_share" title={t("subs.export")} onClick={() => setExportOpen(true)} />
      <IconBtn
        name="cloud_sync"
        title={t("subs.updateAll")}
        onClick={() => void updateAllSubs()}
        disabled={updatingSubs.size > 0}
        spinning={updatingSubs.size > 0}
      />
      <IconBtn name="add" title={t("subs.add")} onClick={() => setAddOpen(true)} />
    </>
  );

  const listBody = (
    <>'''

if old_subs_ret not in subs:
    raise SystemExit("Failed to match Subscriptions return header")
subs = subs.replace(old_subs_ret, new_subs_ret, 1)

old_subs_scroll_end = '''        <Card
          className="flat"
          style={{ marginTop: 14, display: "flex", gap: 12, alignItems: "flex-start" }}
        >
          <Icon name="info" style={{ color: "var(--on-surface-faint)", fontSize: 20 }} />
          <div style={{ fontSize: 12.5, color: "var(--on-surface-variant)", lineHeight: 1.5 }}>
            {t("subs.infoText")}
          </div>
        </Card>
      </div>

      <AddSheet'''

new_subs_scroll_end = '''        <Card
          className="flat"
          style={{ marginTop: 14, display: "flex", gap: 12, alignItems: "flex-start" }}
        >
          <Icon name="info" style={{ color: "var(--on-surface-faint)", fontSize: 20 }} />
          <div style={{ fontSize: 12.5, color: "var(--on-surface-variant)", lineHeight: 1.5 }}>
            {t("subs.infoText")}
          </div>
        </Card>
    </>
  );

  const overlays = (
    <>
      <AddSheet'''

if old_subs_scroll_end not in subs:
    raise SystemExit("Failed to match Subscriptions scroll end")
subs = subs.replace(old_subs_scroll_end, new_subs_scroll_end, 1)

old_subs_tail = '''      {manageGroupsOpen && (
        <Suspense fallback={null}>
          <ManageGroupsSheet open onClose={() => setManageGroupsOpen(false)} />
        </Suspense>
      )}
    </div>
  );
}'''

new_subs_tail = '''      {manageGroupsOpen && (
        <Suspense fallback={null}>
          <ManageGroupsSheet open onClose={() => setManageGroupsOpen(false)} />
        </Suspense>
      )}
    </>
  );

  if (embedded) {
    return (
      <>
        <div className="dl-subs-bar">
          <span className="dl-subs-bar-meta">
            {t("subs.subtitle", { active: enabledCount, imported: importedCount })}
          </span>
          <div className="dl-subs-bar-actions">{actionBtns}</div>
        </div>
        {listBody}
        {overlays}
      </>
    );
  }

  return (
    <div className="app-region screen-enter">
      <AppBar
        title={t("subs.title")}
        subtitle={t("subs.subtitle", { active: enabledCount, imported: importedCount })}
        actions={actionBtns}
      />
      <div className="scroll">{listBody}</div>
      {overlays}
    </div>
  );
}'''

if old_subs_tail not in subs:
    raise SystemExit("Failed to match Subscriptions tail")
subs = subs.replace(old_subs_tail, new_subs_tail, 1)
subs_path.write_text(subs, encoding="utf-8")

# ---------------------------------------------------------------------------
# 7c. Overview.tsx: Clean Home Screen (no xray/core text, no EngineTag, no recentActivity feed,
#     no Quick Actions, clean Nothing OS hero, Subs counter -> settings/subs)
# ---------------------------------------------------------------------------
ov_path = target / "frontend/src/features/overview/Overview.tsx"
ov = ov_path.read_text(encoding="utf-8")

ov = ov.replace('import { useEffect, useRef, useState } from "react";\n', "", 1)
ov = ov.replace("  EngineTag,\n", "", 1)
ov = ov.replace("  SectionLabel,\n", "", 1)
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
  onNavigate: (screen: "overview" | "profiles" | "split" | "settings" | "settings/subs") => void;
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

ov, n_act = re.subn(
    r'  const recentActivity = useAppStore\(\(s\) => s\.recentActivity\);\n.*?  \}, \[\]\);\n\n',
    "",
    ov,
    count=1,
    flags=re.DOTALL,
)
if n_act != 1:
    raise SystemExit("Failed to remove recentActivity/tick hook from Overview.tsx")

ov, n_res = re.subn(
    r'  // Backend-resolved core of the active profile.*?\n  const resolvedCore = useAppStore\(.*?\n  \);\n',
    "",
    ov,
    count=1,
    flags=re.DOTALL,
)
if n_res != 1:
    raise SystemExit("Failed to remove resolvedCore from Overview.tsx")

ov, n_csum = re.subn(
    r'  const coreSummary =\n    up && service\.core \? service\.core : \(resolvedCore \?\? service\.core \?\? t\("common\.xrayCore"\)\);\n\n  const now = Date\.now\(\);.*?  \};\n',
    "",
    ov,
    count=1,
    flags=re.DOTALL,
)
if n_csum != 1:
    raise SystemExit("Failed to remove coreSummary & relTime from Overview.tsx")

ov = ov.replace(
    '                  : "transparent",',
    '                  : "radial-gradient(110% 110% at 100% 0%, var(--nothing-red-soft), transparent 58%)",',
    1,
)

# Remove coreSummary span on top-right of status row
old_core_span = '''              <div
                style={{
                  marginLeft: "auto",
                  display: "flex",
                  alignItems: "center",
                  gap: 8,
                  minWidth: 0,
                }}
              >
                <span
                  className="mono"
                  style={{ fontSize: 11.5, color: "var(--on-surface-variant)" }}
                >
                  {coreSummary}
                </span>
              </div>'''
if old_core_span not in ov:
    raise SystemExit("Failed to match coreSummary span in Overview.tsx")
ov = ov.replace(old_core_span, "", 1)

# Remove EngineTag next to ProtoTag in Hero card
old_engine_tag = '''                  {/* While running show the engine that actually runs (PID truth
                      from status); resolveCore is only the intent for next start. */}
                  <EngineTag engine={(up && service.engine) || resolvedCore || "xray"} />
'''
if old_engine_tag not in ov:
    raise SystemExit("Failed to match EngineTag in Overview.tsx")
ov = ov.replace(old_engine_tag, "", 1)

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

ov = ov.replace('onClick={() => onNavigate("subs")}', 'onClick={() => onNavigate("settings/subs")}', 1)

# Remove Quick Actions + PingActionsSheet + recentActivity feed from Overview JSX
ov, q_n = re.subn(
    r'        <SectionLabel>\{t\("overview\.quickActions"\)\}</SectionLabel>.*?        <div style=\{\{ height: 8 \}\} />',
    '        <div style={{ height: 8 }} />',
    ov,
    count=1,
    flags=re.DOTALL,
)
if q_n != 1:
    raise SystemExit("Failed to remove QuickActions + recentActivity blocks from Overview.tsx")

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

# ---------------------------------------------------------------------------
# 7d. ProfilesToolbar.tsx, ProfileRow.tsx, ProfilesList.tsx, Profiles.tsx
#     - Anchored 3-dot dropdown popup in header (Sort, Manage Groups, Bulk, Delete options)
#     - Single 3-dot button on each server card (Edit inside row's anchored 3-dot popup)
# ---------------------------------------------------------------------------
pt_path = target / "frontend/src/features/profiles/ProfilesToolbar.tsx"
pt = pt_path.read_text(encoding="utf-8")

old_imp = 'import { AppBar, Btn, Card, Chip, GroupPicker, Icon, IconBtn } from "../../components";'
if old_imp not in pt:
    raise SystemExit("Failed to match ProfilesToolbar components import")
pt = pt.replace(
    old_imp,
    'import { useEffect, useState } from "react";\nimport { createPortal } from "react-dom";\nimport { AppBar, Btn, Card, Chip, GroupPicker, Icon, IconBtn } from "../../components";',
    1,
)

pt = pt.replace(
    '  onBulkDedup,\n}: {',
    '  onBulkDedup,\n  onDeleteUnreachable,\n  onDeleteAllVisible,\n}: {',
    1,
)
pt = pt.replace(
    '  onBulkDedup: () => void;\n})',
    '  onBulkDedup: () => void;\n  onDeleteUnreachable: () => void;\n  onDeleteAllVisible: () => void;\n})',
    1,
)

old_bulk = '  const bulkDisabled = selectedCount === 0;\n'
if old_bulk not in pt:
    raise SystemExit("Failed to match bulkDisabled in ProfilesToolbar.tsx")
pt = pt.replace(
    old_bulk,
    '''  const [menuRect, setMenuRect] = useState<DOMRect | null>(null);
  const bulkDisabled = selectedCount === 0;
  useEffect(() => {
    if (!menuRect) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") setMenuRect(null);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [menuRect]);
''',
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
            <button
              type="button"
              className="icon-btn"
              title={t("profiles.row.more")}
              aria-haspopup="menu"
              aria-expanded={!!menuRect}
              onClick={(e) => {
                const rect = e.currentTarget.getBoundingClientRect();
                setMenuRect((prev) => (prev ? null : rect));
              }}
            >
              <Icon name="more_vert" />
            </button>
          </>
        }'''

if old_actions not in pt:
    raise SystemExit("Failed to match ProfilesToolbar actions block")
pt = pt.replace(old_actions, new_actions, 1)

new_group_only_bar = '''      {/* Single compact Group filter row (Sort & actions in anchored 3-dot menu) */}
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

anchored_menu = '''      {menuRect &&
        createPortal(
          <>
            <div className="dl-menu-backdrop" onClick={() => setMenuRect(null)} />
            <div
              className="dl-menu-pop"
              role="menu"
              style={{
                top: Math.max(8, Math.min(menuRect.bottom + 4, window.innerHeight - 360)),
                right: Math.max(10, window.innerWidth - menuRect.right),
              }}
            >
              <div className="dl-menu-section">{t("profiles.filterSort")}</div>
              <button
                type="button"
                role="menuitem"
                className={`dl-menu-item${sort === "name" ? " active" : ""}`}
                onClick={() => {
                  setSort("name");
                  setMenuRect(null);
                }}
              >
                <Icon name="swap_vert" />
                <span style={{ flex: 1 }}>{t("profiles.sortName")}</span>
                {sort === "name" && <Icon name="check" style={{ color: "var(--nothing-red)" }} />}
              </button>
              <button
                type="button"
                role="menuitem"
                className={`dl-menu-item${sort === "ping" ? " active" : ""}`}
                onClick={() => {
                  setSort("ping");
                  setMenuRect(null);
                }}
              >
                <Icon name="bolt" />
                <span style={{ flex: 1 }}>{t("profiles.sortPing")}</span>
                {sort === "ping" && <Icon name="check" style={{ color: "var(--nothing-red)" }} />}
              </button>
              <div className="dl-menu-div" />
              <button
                type="button"
                role="menuitem"
                className="dl-menu-item"
                onClick={() => {
                  setMenuRect(null);
                  onManageGroups();
                }}
              >
                <Icon name="folder_managed" />
                <span>{t("profiles.manageGroups")}</span>
              </button>
              <button
                type="button"
                role="menuitem"
                className="dl-menu-item"
                onClick={() => {
                  setMenuRect(null);
                  onToggleBulk();
                }}
              >
                <Icon name={bulkMode ? "close" : "select_all"} />
                <span>{bulkMode ? t("profiles.closeBulk") : t("profiles.bulk")}</span>
              </button>
              <div className="dl-menu-div" />
              <div className="dl-menu-section">{t("profiles.bulkDelete")}</div>
              <button
                type="button"
                role="menuitem"
                className="dl-menu-item danger"
                disabled={profileCount === 0}
                onClick={() => {
                  setMenuRect(null);
                  onDeleteUnreachable();
                }}
              >
                <Icon name="wifi_off" />
                <span>{t("profiles.pingSheet.deleteUnreachable")}</span>
              </button>
              <button
                type="button"
                role="menuitem"
                className="dl-menu-item danger"
                disabled={profileCount === 0}
                onClick={() => {
                  setMenuRect(null);
                  onBulkDedup();
                }}
              >
                <Icon name="block" />
                <span>{t("profiles.menu.removeDuplicates")}</span>
              </button>
              <button
                type="button"
                role="menuitem"
                className="dl-menu-item danger"
                disabled={visibleCount === 0}
                onClick={() => {
                  setMenuRect(null);
                  onDeleteAllVisible();
                }}
              >
                <Icon name="delete" />
                <span>{t("profiles.menu.deleteAll")}</span>
              </button>
            </div>
          </>,
          document.body,
        )}
    </>'''

if "    </>\n  );\n}" not in pt:
    raise SystemExit("Failed to find closing fragment in ProfilesToolbar.tsx")
pt = pt.replace("    </>\n  );\n}", anchored_menu + "\n  );\n}", 1)
pt_path.write_text(pt, encoding="utf-8")

# ProfileRow.tsx: remove standalone Edit pencil button, pass DOMRect to onMore, and mark active rows for contrast
pr_path = target / "frontend/src/features/profiles/ProfileRow.tsx"
pr = pr_path.read_text(encoding="utf-8")
pr = pr.replace("  onEdit,\n", "", 1)
pr = pr.replace("  onEdit: () => void;\n  onMore: () => void;", "  onMore: (rect: DOMRect) => void;", 1)
pr = pr.replace(
    '    <Card\n      className="flat"',
    '    <Card\n      className={active ? "flat dl-row-active" : "flat"}',
    1,
)
pr = pr.replace(
    '''        <div
          style={{
            width: 4,
            alignSelf: "stretch",
            borderRadius: 3,
            background: active ? "var(--primary)" : "transparent",
            flex: "0 0 auto",
          }}
        />''',
    '''        <div
          className={active ? "dl-row-bar" : undefined}
          style={{
            width: 4,
            alignSelf: "stretch",
            borderRadius: 3,
            background: active ? "var(--primary)" : "transparent",
            flex: "0 0 auto",
          }}
        />''',
    1,
)
pr = pr.replace(
    '''            {active && (
              <Icon
                name="check_circle"
                style={{ fontSize: 16, color: "var(--primary)", flex: "0 0 auto" }}
              />
            )}''',
    '''            {active && (
              <Icon
                name="check_circle"
                className="dl-row-check"
                style={{ fontSize: 16, color: "var(--primary)", flex: "0 0 auto" }}
              />
            )}''',
    1,
)

old_row_btns = '''      {!bulkMode && (
        <div
          style={{
            display: "flex",
            flexDirection: "column",
            borderLeft: "1px solid oklch(1 0 0 / 0.05)",
          }}
        >
          <button
            type="button"
            className="icon-btn sm"
            style={{ borderRadius: 0, flex: 1, width: 44 }}
            onClick={onEdit}
            title={t("profiles.row.edit")}
          >
            <Icon name="edit" style={{ fontSize: 19 }} />
          </button>
          <button
            type="button"
            className="icon-btn sm"
            style={{
              borderRadius: 0,
              flex: 1,
              width: 44,
              borderTop: "1px solid oklch(1 0 0 / 0.05)",
            }}
            onClick={onMore}
            title={t("profiles.row.more")}
          >
            <Icon name="more_vert" style={{ fontSize: 19 }} />
          </button>
        </div>
      )}'''

new_row_btns = '''      {!bulkMode && (
        <button
          type="button"
          className="icon-btn sm"
          style={{
            borderRadius: 0,
            width: 44,
            borderLeft: active
              ? "1px solid rgba(0, 0, 0, 0.12)"
              : "1px solid oklch(1 0 0 / 0.05)",
          }}
          onClick={(e) => onMore(e.currentTarget.getBoundingClientRect())}
          title={t("profiles.row.more")}
        >
          <Icon name="more_vert" style={{ fontSize: 19 }} />
        </button>
      )}'''

if old_row_btns not in pr:
    raise SystemExit("Failed to match row action buttons in ProfileRow.tsx")
pr = pr.replace(old_row_btns, new_row_btns, 1)
pr_path.write_text(pr, encoding="utf-8")

# ProfilesList.tsx: remove onEdit forwarding, forward (profile, rect) onMore
pl_path = target / "frontend/src/features/profiles/ProfilesList.tsx"
pl = pl_path.read_text(encoding="utf-8")
pl = pl.replace("  onEdit,\n", "", 1)
pl = pl.replace("  onEdit: (id: string) => void;\n  onMore: (profile: Profile) => void;", "  onMore: (profile: Profile, rect: DOMRect) => void;", 1)
pl = pl.replace("                      onEdit={() => onEdit(profile.meta.id)}\n", "", 1)
pl = pl.replace("                      onMore={() => onMore(profile)}", "                      onMore={(rect) => onMore(profile, rect)}", 1)
pl_path.write_text(pl, encoding="utf-8")

# Profiles.tsx: replace ProfileActionsSheet with anchored 3-dot dropdown + wire Delete All & Delete Unreachable
pf_path = target / "frontend/src/features/profiles/Profiles.tsx"
pf = pf_path.read_text(encoding="utf-8")

pf = pf.replace(
    'import { lazy, Suspense, useEffect, useMemo, useRef, useState } from "react";',
    'import { lazy, Suspense, useEffect, useMemo, useRef, useState } from "react";\nimport { createPortal } from "react-dom";',
    1,
)
pf, _ = re.subn(
    r'const ProfileActionsSheet = lazy\(\(\) =>\n  import\("\./ProfileActionsSheet"\)\.then\(\(module\) => \(\{ default: module\.ProfileActionsSheet \}\)\),\n\);\n',
    "",
    pf,
    count=1,
)

pf = pf.replace(
    '  const [sheetProfile, setSheetProfile] = useState<Profile | null>(null);',
    '''  const [menuAnchor, setMenuAnchor] = useState<{ profile: Profile; rect: DOMRect } | null>(null);
  useEffect(() => {
    if (!menuAnchor) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") setMenuAnchor(null);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [menuAnchor]);''',
    1,
)

pf = pf.replace("  const closeSheetProfile = () => setSheetProfile(null);\n", "", 1)

old_dedup_fn = '''  async function doBulkDedup() {
    const ok = await confirm({
      icon: "content_cut",
      title: t("confirm.dedup.title"),
      body: groupFilter === "all" ? t("confirm.dedup.bodyAll") : t("confirm.dedup.bodyGroup"),
      confirmLabel: t("confirm.dedup.action"),
    });
    if (ok) await removeDuplicates(groupFilter);
  }'''

new_delete_fns = old_dedup_fn + '''
  async function doDeleteAllVisible() {
    const count = visibleIds.length;
    if (!count) return;
    const ok = await confirm({
      title: t("confirm.bulkDelete.title", { count }),
      body: t("confirm.bulkDelete.body"),
      confirmLabel: t("profiles.confirmDel.delete"),
    });
    if (!ok) return;
    await removeProfiles(visibleIds);
    setSelected({});
    notify(t("profiles.bulkDeleteDone", { count }));
  }'''

if old_dedup_fn not in pf:
    raise SystemExit("Failed to match doBulkDedup in Profiles.tsx")
pf = pf.replace(old_dedup_fn, new_delete_fns, 1)

pf = pf.replace(
    "        onBulkDedup={() => void doBulkDedup()}\n      />",
    '''        onBulkDedup={() => void doBulkDedup()}
        onDeleteUnreachable={() => {
          void askRemoveUnreachable(groupFilter).then((ok) => {
            if (ok) void removeUnreachable(groupFilter);
          });
        }}
        onDeleteAllVisible={() => void doDeleteAllVisible()}
      />''',
    1,
)

pf = pf.replace("        onEdit={onOpenEditor}\n", "", 1)
pf = pf.replace(
    "        onMore={setSheetProfile}",
    "        onMore={(profile, rect) => setMenuAnchor({ profile, rect })}",
    1,
)

old_sheet_jsx = re.search(
    r'      \{sheetProfile && \(\n        <Suspense fallback=\{null\}>\n          <ProfileActionsSheet.*?</Suspense>\n      \)\}\n',
    pf,
    flags=re.DOTALL,
)
if not old_sheet_jsx:
    raise SystemExit("Failed to match ProfileActionsSheet JSX in Profiles.tsx")

anchored_row_menu = '''      {menuAnchor &&
        createPortal(
          (() => {
            const p = menuAnchor.profile;
            const rect = menuAnchor.rect;
            const openUp = window.innerHeight - rect.bottom < 340 && rect.top > 280;
            const rowBusy = pinging.has(p.meta.id) || speedTesting.has(p.meta.id);
            const closeMenu = () => setMenuAnchor(null);
            return (
              <>
                <div className="dl-menu-backdrop" onClick={closeMenu} />
                <div
                  className="dl-menu-pop"
                  role="menu"
                  style={{
                    ...(openUp
                      ? { bottom: Math.max(12, window.innerHeight - rect.top + 4) }
                      : { top: Math.max(8, Math.min(rect.bottom + 4, window.innerHeight - 360)) }),
                    right: Math.max(10, window.innerWidth - rect.right),
                  }}
                >
                  <button
                    type="button"
                    role="menuitem"
                    className="dl-menu-item"
                    onClick={() => {
                      void setActive(p.meta.id);
                      closeMenu();
                    }}
                  >
                    <Icon name="check_circle" />
                    <span>{t("profiles.sheet.useProfile")}</span>
                  </button>
                  <button
                    type="button"
                    role="menuitem"
                    className="dl-menu-item"
                    onClick={() => {
                      onOpenEditor(p.meta.id);
                      closeMenu();
                    }}
                  >
                    <Icon name="edit" />
                    <span>{t("profiles.sheet.edit")}</span>
                  </button>
                  <div className="dl-menu-div" />
                  <button
                    type="button"
                    role="menuitem"
                    className="dl-menu-item"
                    disabled={rowBusy}
                    onClick={() => {
                      void testProfile(p.meta.id, "tcpPing");
                      closeMenu();
                    }}
                  >
                    <Icon name="lan" />
                    <span>{t("profiles.sheet.latency")}</span>
                  </button>
                  <button
                    type="button"
                    role="menuitem"
                    className="dl-menu-item"
                    disabled={rowBusy}
                    onClick={() => {
                      void testProfile(p.meta.id, "realPing");
                      closeMenu();
                    }}
                  >
                    <Icon name="travel_explore" />
                    <span>{t("profiles.sheet.realLatency")}</span>
                  </button>
                  <button
                    type="button"
                    role="menuitem"
                    className="dl-menu-item"
                    disabled={rowBusy}
                    onClick={() => {
                      void testProfile(p.meta.id, "speed");
                      closeMenu();
                    }}
                  >
                    <Icon name="speed" />
                    <span>{t("profiles.sheet.speedtest")}</span>
                  </button>
                  <div className="dl-menu-div" />
                  <button
                    type="button"
                    role="menuitem"
                    className="dl-menu-item"
                    onClick={() => {
                      cloneProfile(p.meta.id);
                      closeMenu();
                      notify(t("profiles.cloneDone"));
                    }}
                  >
                    <Icon name="content_copy" />
                    <span>{t("profiles.sheet.clone")}</span>
                  </button>
                  <button
                    type="button"
                    role="menuitem"
                    className="dl-menu-item"
                    onClick={() => {
                      void doShare(p);
                      closeMenu();
                    }}
                  >
                    <Icon name="ios_share" />
                    <span>{t("profiles.sheet.share")}</span>
                  </button>
                  <button
                    type="button"
                    role="menuitem"
                    className="dl-menu-item"
                    onClick={() => {
                      void openProfileQr(p);
                      closeMenu();
                    }}
                  >
                    <Icon name="qr_code_2" />
                    <span>{t("profiles.sheet.qr")}</span>
                  </button>
                  <div className="dl-menu-div" />
                  <button
                    type="button"
                    role="menuitem"
                    className="dl-menu-item danger"
                    onClick={() => {
                      setConfirmDel(p);
                      closeMenu();
                    }}
                  >
                    <Icon name="delete" />
                    <span>{t("profiles.sheet.delete")}</span>
                  </button>
                </div>
              </>
            );
          })(),
          document.body,
        )}
'''

pf = pf[:old_sheet_jsx.start()] + anchored_row_menu + pf[old_sheet_jsx.end():]
pf_path.write_text(pf, encoding="utf-8")

# ---------------------------------------------------------------------------
# 7e. AppFilterPage.tsx: Nothing OS APP SPLIT Page
# ---------------------------------------------------------------------------
af_path = target / "frontend/src/features/appfilter/AppFilterPage.tsx"
af_code = '''// ============================================================
// features/appfilter/AppFilterPage.tsx
// Nothing OS APP SPLIT — Whole Phone Mode vs Proxy Only / Skip Proxy.
// ============================================================

import { useCallback, useEffect, useMemo, useState } from "react";
import { AppBar, Btn, Card, Chip, Icon, ListRow, Sheet } from "../../components";
import { IconBtn } from "../../components/icons";
import { type Translate, useT } from "../../i18n";
import type { AppEntry } from "../../lib/bridge";
import { bridge } from "../../lib/bridge-provider";
import { fuzzyScore, NO_MATCH } from "../../lib/fuzzy";
import { getRuntimeBridgeMode } from "../../lib/ksu-webui";
import { useEscapeToClose } from "../../lib/useEscapeToClose";
import { errorMessage } from "../../store/errors";
import { useAppStore } from "../../store/useAppStore";

const BACKUP_KEY = "dotlink.splitBackup";
const filterKey = (app: AppEntry) => (app.exe ? `exe:${app.exe}` : `${app.pkg}:${app.uid}`);

const profileLabel = (app: AppEntry, t: Translate): string | null => {
  if (app.exe) return null;
  const userId = Math.floor(app.uid / 100000);
  return userId > 0 ? t("appFilter.userProfile", { n: userId }) : null;
};

const fallbackLabelFromKey = (key: string): string => {
  if (key.startsWith("exe:")) return key.slice(4);
  const colon = key.lastIndexOf(":");
  return colon > 0 ? key.slice(0, colon) : key;
};

export default function AppFilterPage({
  onBack,
  embedded = false,
}: {
  onBack?: () => void;
  embedded?: boolean;
}) {
  const t = useT();
  const settings = useAppStore((s) => s.settings);
  const setSetting = useAppStore((s) => s.setSetting);
  const setAppFilterMode = useAppStore((s) => s.setAppFilterMode);
  // Desktop: a core behind an external tun helper only sees the helper's connections.
  // Android routes per-app by UID via iptables, so App Split is always available there.
  const isDesktop = getRuntimeBridgeMode() === "tauri";
  const unavailable = useAppStore((s) =>
    isDesktop && s.activeId
      ? s.coreResolutions[s.activeId]?.seesProcesses === false
      : false,
  );

  useEscapeToClose(!embedded && !!onBack, onBack ?? (() => {}));

  const captureMode = settings.appCaptureMode ?? "all";
  const appFilter = settings.appFilter ?? {};
  const activeRule = captureMode === "none" ? "force-proxy" : "bypass";
  const selectedKeys = useMemo(
    () =>
      Object.entries(appFilter)
        .filter(([, mode]) => mode === activeRule)
        .map(([k]) => k),
    [appFilter, activeRule],
  );
  const hasActiveConfig = Object.keys(appFilter).length > 0 || captureMode === "none";

  const [splitOpen, setSplitOpen] = useState<boolean>(hasActiveConfig);
  useEffect(() => {
    if (hasActiveConfig) setSplitOpen(true);
  }, [hasActiveConfig]);

  const enabled = splitOpen || hasActiveConfig;

  const [apps, setApps] = useState<AppEntry[]>([]);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [pickerOpen, setPickerOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [showSystem, setShowSystem] = useState(false);

  const loadApps = useCallback(() => {
    setLoading(true);
    setLoadError(null);
    bridge
      .listApps()
      .then((list) => {
        const seen = new Set<string>();
        setApps(
          list.filter((a) => {
            const k = filterKey(a);
            return seen.has(k) ? false : seen.add(k);
          }),
        );
      })
      .catch((e: unknown) => {
        setApps([]);
        setLoadError(errorMessage(e));
      })
      .finally(() => setLoading(false));
  }, []);

  useEffect(() => {
    loadApps();
  }, [loadApps]);

  const appByKey = useMemo(() => {
    const map = new Map<string, AppEntry>();
    for (const a of apps) map.set(filterKey(a), a);
    return map;
  }, [apps]);

  const sortedSelectedKeys = useMemo(() => {
    return [...selectedKeys].sort((a, b) => {
      const la = appByKey.get(a)?.label ?? fallbackLabelFromKey(a);
      const lb = appByKey.get(b)?.label ?? fallbackLabelFromKey(b);
      return la.localeCompare(lb);
    });
  }, [selectedKeys, appByKey]);

  const pickerApps = useMemo(() => {
    const q = query.trim();
    const base = showSystem || q ? apps : apps.filter((a) => !a.system || appFilter[filterKey(a)]);
    if (q) {
      return base
        .map((app) => ({
          app,
          score: fuzzyScore(`${app.label ?? ""} ${app.pkg} ${app.exe ?? ""}`, q),
        }))
        .filter((entry) => entry.score > NO_MATCH)
        .sort((a, b) => b.score - a.score || a.app.pkg.localeCompare(b.app.pkg))
        .map((entry) => entry.app);
    }
    return [...base].sort((a, b) => {
      const sa = appFilter[filterKey(a)] === activeRule ? 0 : 1;
      const sb = appFilter[filterKey(b)] === activeRule ? 0 : 1;
      if (sa !== sb) return sa - sb;
      if (a.system !== b.system) return a.system ? 1 : -1;
      const la = a.label ?? a.pkg;
      const lb = b.label ?? b.pkg;
      return la.localeCompare(lb) || a.uid - b.uid;
    });
  }, [apps, query, showSystem, appFilter, activeRule]);

  const toggleSplit = (next: boolean) => {
    if (next) {
      setSplitOpen(true);
      try {
        const raw = localStorage.getItem(BACKUP_KEY);
        if (raw) {
          const parsed = JSON.parse(raw) as {
            captureMode?: "all" | "none";
            appFilter?: Record<string, "bypass" | "force-proxy">;
          };
          localStorage.removeItem(BACKUP_KEY);
          if (parsed.captureMode) void setSetting("appCaptureMode", parsed.captureMode);
          if (parsed.appFilter && Object.keys(parsed.appFilter).length > 0) {
            void setSetting("appFilter", parsed.appFilter);
          }
        }
      } catch {
        /* ignore corrupted backup */
      }
    } else {
      if (Object.keys(appFilter).length > 0 || captureMode === "none") {
        try {
          localStorage.setItem(BACKUP_KEY, JSON.stringify({ captureMode, appFilter }));
        } catch {
          /* ignore storage errors */
        }
      }
      setSplitOpen(false);
      void setSetting("appCaptureMode", "all");
      void setSetting("appFilter", {});
    }
  };

  const switchMode = (target: "proxyOnly" | "skipProxy") => {
    const nextCapture = target === "proxyOnly" ? "none" : "all";
    if (nextCapture === captureMode) return;
    const nextRule = target === "proxyOnly" ? "force-proxy" : "bypass";
    const converted: Record<string, "bypass" | "force-proxy"> = {};
    for (const k of Object.keys(appFilter)) converted[k] = nextRule;
    void setSetting("appCaptureMode", nextCapture);
    void setSetting("appFilter", converted);
  };

  const modeLabel = captureMode === "none" ? "Proxy Only" : "Skip Proxy";
  const deviceWord = isDesktop ? "device" : "phone";
  const statusSub = enabled
    ? `On · ${modeLabel} (${sortedSelectedKeys.length} selected)`
    : `Off · Whole ${deviceWord} routes via active policy`;

  const body = (
    <div className="scroll">
      <div className="dl-split-toggle-card">
        <div className="dl-split-grid-ico">
          <Icon name="layers" style={{ fontSize: 22 }} />
        </div>
        <div style={{ flex: 1, minWidth: 0 }}>
          <div style={{ fontSize: 15.5, fontWeight: 700, color: "#ffffff" }}>Enable App Split</div>
          <div style={{ fontSize: 12, color: "var(--on-surface-variant)", marginTop: 2 }}>
            {statusSub}
          </div>
        </div>
        <button
          type="button"
          className={`switch dl-switch-red${enabled ? " on" : ""}`}
          role="switch"
          aria-checked={enabled}
          aria-label="Enable App Split"
          onClick={() => toggleSplit(!enabled)}
        />
      </div>

      {unavailable && (
        <div className="dl-split-warn-banner" role="status">
          <Icon
            name="gpp_maybe"
            style={{ fontSize: 19, color: "var(--warn)", flex: "0 0 auto", marginTop: 1 }}
          />
          <span style={{ flex: 1, minWidth: 0 }}>{t("appFilter.unavailableTun")}</span>
        </div>
      )}

      {!enabled ? (
        <div className="dl-split-empty-card">
          <div className="dl-split-empty-ico">
            <Icon name="devices" style={{ fontSize: 24 }} />
          </div>
          <div className="dl-split-empty-title">
            {isDesktop ? "Whole Device Mode" : "Whole Phone Mode"}
          </div>
          <div className="dl-split-empty-desc">
            Every installed app routes automatically through your selected Routing mode. Enable App
            Split to whitelist or bypass individual apps.
          </div>
          <button type="button" className="dl-split-cta" onClick={() => toggleSplit(true)}>
            Enable App Split
          </button>
        </div>
      ) : (
        <>
          <div className="dl-split-pills" role="tablist" aria-label="App split mode">
            <button
              type="button"
              role="tab"
              aria-selected={captureMode === "none"}
              className={`dl-split-pill-btn${captureMode === "none" ? " active" : ""}`}
              onClick={() => switchMode("proxyOnly")}
            >
              <span className="dl-split-pill-dot" />
              Proxy Only
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={captureMode === "all"}
              className={`dl-split-pill-btn${captureMode === "all" ? " active" : ""}`}
              onClick={() => switchMode("skipProxy")}
            >
              <span className="dl-split-pill-dot" />
              Skip Proxy
            </button>
          </div>

          <div className="dl-split-mode-desc">
            {captureMode === "all"
              ? `Apps listed below bypass the proxy directly; all other ${deviceWord} apps use the proxy.`
              : `Only the apps listed below use the proxy; all other ${deviceWord} apps connect directly.`}
          </div>

          {loadError && !pickerOpen && (
            <div className="dl-split-err-banner" role="alert">
              <Icon name="error" style={{ fontSize: 18, color: "var(--error)", flex: "0 0 auto" }} />
              <span style={{ flex: 1, minWidth: 0 }}>
                {t("appFilter.loadFailed", { error: loadError })}
              </span>
              <Btn variant="outline" sm icon="refresh" onClick={loadApps}>
                {t("common.retry")}
              </Btn>
            </div>
          )}

          <div className="dl-split-section-head">
            <div>
              <div className="dl-split-section-kicker">
                {captureMode === "all"
                  ? `SKIPPED APPS (${sortedSelectedKeys.length})`
                  : `PROXIED APPS (${sortedSelectedKeys.length})`}
              </div>
              <div className="dl-split-section-sub">
                {captureMode === "all" ? "Direct bypass" : "Proxy forced"}
              </div>
            </div>
            <button
              type="button"
              className="dl-split-add-btn"
              onClick={() => {
                setPickerOpen(true);
                if (apps.length === 0 && !loading) loadApps();
              }}
              disabled={unavailable}
            >
              <Icon name="add" style={{ fontSize: 17 }} />
              Add App
            </button>
          </div>

          {sortedSelectedKeys.length === 0 ? (
            <Card className="flat" style={{ padding: "20px 16px", textAlign: "center", marginTop: 6 }}>
              <div style={{ fontSize: 13.5, color: "var(--on-surface-variant)" }}>
                No apps added yet. Tap <b>+ Add App</b> to select apps.
              </div>
            </Card>
          ) : (
            <div
              className="dl-split-list"
              style={unavailable ? { opacity: 0.5, pointerEvents: "none" } : undefined}
              aria-disabled={unavailable || undefined}
            >
              {sortedSelectedKeys.map((key) => {
                const app = appByKey.get(key);
                const label = app?.label ?? fallbackLabelFromKey(key);
                const pLabel = app ? profileLabel(app, t) : null;
                const subParts = app
                  ? [app.exe ?? `${app.pkg} · UID ${app.uid}`, pLabel].filter(Boolean)
                  : [key];
                return (
                  <div key={key} className="dl-split-row">
                    <div className="dl-split-app-ico">
                      {app?.iconUrl ? (
                        <img src={app.iconUrl} alt="" loading="lazy" decoding="async" />
                      ) : (
                        <Icon
                          name={app?.system ? "shield_moon" : "smart_toy"}
                          style={{ fontSize: 20, color: "var(--on-surface-variant)" }}
                        />
                      )}
                    </div>
                    <div className="dl-split-app-main">
                      <div className="dl-split-app-name">{label}</div>
                      <div className="dl-split-app-pkg">{subParts.join(" · ")}</div>
                    </div>
                    <span
                      className={
                        captureMode === "all" ? "dl-split-badge direct" : "dl-split-badge proxy"
                      }
                    >
                      <span className="dl-split-badge-dot" />
                      {captureMode === "all" ? "Direct" : "Proxy"}
                    </span>
                    <button
                      type="button"
                      className="dl-split-remove"
                      title={t("common.close")}
                      onClick={() => void setAppFilterMode(key, null)}
                    >
                      <Icon name="close" style={{ fontSize: 18 }} />
                    </button>
                  </div>
                );
              })}
            </div>
          )}
        </>
      )}

      <div style={{ height: 16 }} />
    </div>
  );

  const pickerSheet = (
    <Sheet
      open={pickerOpen}
      full
      title="Add App"
      headRight={
        <Chip active={showSystem} onClick={() => setShowSystem((v) => !v)}>
          {t("appFilter.systemApp")}
        </Chip>
      }
      onClose={() => setPickerOpen(false)}
    >
      <input
        className="input"
        placeholder={t("appFilter.search")}
        value={query}
        onChange={(e) => setQuery(e.target.value)}
        style={{ marginBottom: 10 }}
      />
      {loading ? (
        <div style={{ padding: 24, textAlign: "center", color: "var(--on-surface-faint)" }}>
          {t("app.loading")}
        </div>
      ) : loadError ? (
        <div style={{ padding: 24, textAlign: "center", color: "var(--on-surface-faint)" }}>
          <div style={{ marginBottom: 12 }}>{t("appFilter.loadFailed", { error: loadError })}</div>
          <Btn variant="outline" icon="refresh" onClick={loadApps}>
            {t("common.retry")}
          </Btn>
        </div>
      ) : pickerApps.length === 0 ? (
        <div style={{ padding: 24, textAlign: "center", color: "var(--on-surface-faint)" }}>
          {t("appFilter.empty")}
        </div>
      ) : (
        <div style={{ display: "flex", flexDirection: "column" }}>
          {pickerApps.map((app) => {
            const key = filterKey(app);
            const picked = appFilter[key] === activeRule;
            const pLabel = profileLabel(app, t);
            return (
              <ListRow
                key={key}
                icon={app.iconUrl ? undefined : app.system ? "shield_moon" : "smart_toy"}
                iconSlot={
                  app.iconUrl ? (
                    <img
                      src={app.iconUrl}
                      alt=""
                      loading="lazy"
                      decoding="async"
                      style={{ width: 36, height: 36, borderRadius: 10, flexShrink: 0 }}
                    />
                  ) : undefined
                }
                title={app.label ?? app.pkg}
                sub={[app.exe ?? app.pkg, pLabel, app.system ? t("appFilter.systemApp") : null]
                  .filter(Boolean)
                  .join(" · ")}
                onClick={() => void setAppFilterMode(key, picked ? null : activeRule)}
                right={
                  <Icon
                    name={picked ? "check_circle" : "add_circle"}
                    style={{
                      fontSize: 22,
                      color: picked ? "var(--nothing-red)" : "var(--on-surface-faint)",
                    }}
                  />
                }
              />
            );
          })}
        </div>
      )}
    </Sheet>
  );

  if (embedded) {
    return (
      <div className="app-region screen-enter">
        <div className="dl-split-head">
          <div className="dl-split-title">APP SPLIT</div>
        </div>
        {body}
        {pickerSheet}
      </div>
    );
  }

  return (
    <div className="fullpage screen-enter">
      <AppBar
        title={t("appFilter.title")}
        subtitle={
          sortedSelectedKeys.length > 0
            ? t("appFilter.subtitle", { n: sortedSelectedKeys.length })
            : undefined
        }
        left={<IconBtn name="arrow_back" title={t("editor.cancel")} onClick={() => onBack?.()} />}
      />
      {body}
      {pickerSheet}
    </div>
  );
}
'''
af_path.write_text(af_code, encoding="utf-8")

# ---------------------------------------------------------------------------
# 7f. Prune obsolete i18n keys that are no longer referenced anywhere in frontend/src
#     (exact match to check-i18n.ts quoted-literal scan)
# ---------------------------------------------------------------------------
src_dir = target / "frontend/src"
haystack_parts = []
for f in src_dir.rglob("*"):
    if not f.is_file() or f.suffix not in (".ts", ".tsx"):
        continue
    rel = f.relative_to(src_dir)
    if rel.parts[0] in ("i18n", "generated"):
        continue
    haystack_parts.append(f.read_text(encoding="utf-8"))
defaults_ts = src_dir / "generated/defaults.ts"
if defaults_ts.exists():
    haystack_parts.append(defaults_ts.read_text(encoding="utf-8"))
haystack = "\n".join(haystack_parts)

candidate_obsolete = (
    "nav.subs",
    "overview.quickActions",
    "overview.openProfiles",
    "overview.updateAllSubs",
    "overview.pingAll",
    "overview.backupRestore",
    "overview.recentActivity",
    "time.now",
    "time.ago",
    "time.unit.m",
    "time.unit.h",
    "common.xrayCore",
    "profiles.row.edit",
    "appFilter.title",
    "appFilter.captureMode",
    "appFilter.captureAllHint",
    "appFilter.captureNoneHint",
    "appFilter.default",
    "appFilter.bypass",
    "appFilter.forceProxy",
)
stale_to_drop = {
    k
    for k in candidate_obsolete
    if f'"{k}"' not in haystack and f"'{k}'" not in haystack and f"`{k}`" not in haystack
}

def strip_i18n_keys(text: str, drop_keys: set[str]) -> str:
    if not drop_keys:
        return text
    out = []
    i = 0
    n = len(text)
    key_pat = re.compile(r'^[ \t]*"([^"]+)":')
    while i < n:
        line_end = text.find("\n", i)
        if line_end == -1:
            line_end = n
        line = text[i:line_end]
        m = key_pat.match(line)
        if m and m.group(1) in drop_keys:
            # Advance across this property value cleanly until top-level ',' + '\n'
            j = i + len(m.group(0))
            depth = 0
            in_str = None
            esc = False
            while j < n:
                ch = text[j]
                if in_str:
                    if esc:
                        esc = False
                    elif ch == "\\":
                        esc = True
                    elif ch == in_str:
                        in_str = None
                else:
                    if ch in ('"', "'", "`"):
                        in_str = ch
                    elif ch in ("(", "{", "["):
                        depth += 1
                    elif ch in (")", "}", "]"):
                        depth = max(0, depth - 1)
                    elif ch == "," and depth == 0:
                        j += 1
                        if j < n and text[j] == "\n":
                            j += 1
                        break
                    elif ch == "\n" and depth == 0:
                        # Check if value actually started on this line or next line
                        rest = text[i + len(m.group(0)):j].strip()
                        if rest:
                            j += 1
                            break
                j += 1
            i = j
            continue
        out.append(text[i:line_end + (1 if line_end < n else 0)])
        i = line_end + 1
    return "".join(out)

i18n_dir = target / "frontend/src/i18n"
for path in sorted(i18n_dir.glob("*.ts")):
    if path.name in ("index.ts", "messages.ts", "runtime.ts", "types.ts"):
        continue
    path.write_text(strip_i18n_keys(path.read_text(encoding="utf-8"), stale_to_drop), encoding="utf-8")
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
