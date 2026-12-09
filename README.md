# DotLink

**Nothing OS–themed** distribution of [Kasumi Proxy](https://github.com/loss-and-quick/Kasumi-Proxy) for **rooted Android** (`arm64-v8a` & `x86_64` split modules) and **Windows** (`setup.exe`, `.msi`, and portable `.zip`).

This repository stores **only** the DotLink theme, icons, rebrand script, split-CPU packaging scripts, and GitHub Actions automation — so upstream updates from `loss-and-quick/Kasumi-Proxy` sync automatically without Git merge conflicts.

## What's Included

- **Nothing OS Theme (`custom/nothing-theme.css`)**:
  - Pure OLED black (`#000000`) + neutral matte surfaces (`#0d0d0d` / `#141414`)
  - Crisp `1px` hairline borders & subtle dot-matrix backdrop
  - Stark white (`#ffffff`) active controls + signature Nothing Red (`#d71921`) dot accents & FAB
  - Offline bundled **Doto** dot-matrix display font & **JetBrains Mono**
- **Split-CPU Android Modules**:
  - `dotlink-module-arm64-v8a-<version>.zip` (~54 MB)
  - `dotlink-module-x86_64-<version>.zip` (~55 MB)
  - Dedicated `update-arm64.json` and `update-x86_64.json` OTA manifests + `customize.sh` architecture guard
- **Windows Desktop**:
  - NSIS installer (`*-setup.exe`), `.msi`, portable zip, and Tauri updater `latest.json`
- **Auto-Sync Workflow (`.github/workflows/dotlink-release.yml`)**:
  - Checks `loss-and-quick/Kasumi-Proxy` every 6 hours and builds/publishes new DotLink releases automatically.

## Setup on GitHub

1. Create a new **public** GitHub repository (required by GPL-3.0) and copy the contents of this `dotlink/` folder to the root of that repository.
2. *(Optional, for Windows in-app auto-updates)* Generate a Tauri signing keypair locally:
   ```sh
   tauri signer generate -w ~/.tauri/dotlink.key
   ```
   - Add **`TAURI_SIGNING_PRIVATE_KEY`** (and **`TAURI_SIGNING_PRIVATE_KEY_PASSWORD`** if set) under **Settings → Secrets and variables → Actions → Secrets**.
   - Add **`TAURI_SIGNING_PUBLIC_KEY`** under **Settings → Secrets and variables → Actions → Variables**.
3. Under **Settings → Actions → General → Workflow permissions**, enable **Read and write permissions**.
4. Go to **Actions → DotLink Auto-Sync & Release → Run workflow** to trigger your first build immediately.

## License

Built on top of [Kasumi Proxy](https://github.com/loss-and-quick/Kasumi-Proxy) under **GPL-3.0-or-later**. Keep upstream `LICENSE` and attribution intact when distributing.
