# YoseiDesk (RustDesk iOS Fork)

A Yosei-inspired fork of the RustDesk iOS client paired with a native macOS `CGVirtualDisplay` companion helper, designed to turn your iPhone into a crisp, edge-to-edge Mac display over Wi-Fi or Tailscale while keeping your existing RustDesk Mac host untouched.

## What's New vs Stock RustDesk iOS

### 1. Redesigned Yosei-Style iOS UI (`flutter/lib/mobile/yosei/`)
- **Obsidian Dark Craft (`yosei_theme.dart`):** Replaces RustDesk's dated Material 2 blue bars and clunky floating action buttons with a dark-first, frosted-glass iOS aesthetic and warm bronze accents.
- **Mac Hero Cards Home Screen (`yosei_home_page.dart`):** Clean iOS large-title home screen with saved Mac cards, live display-helper reachability status, quick **Beside Your Mac / Only This Screen** switch, one-tap Connect, Quick Connect Direct IP / ID bar, and recent RustDesk peers.
- **Edge-to-Edge Full-Bleed Session (`remote_page.dart`, `yosei_session_overlay.dart`):**
  - Removes `SafeArea` black bars when edge-to-edge mode is enabled.
  - Dynamic-Island-aware floating frosted-glass control pill (auto-collapses into a subtle top pill; **4-finger tap** anywhere toggles controls).
  - **Yosei Mac Keyboard Bar:** Frosted-glass Mac modifier & shortcut dock (`Esc`, `Tab`, `⌃`, `⌥`, `⌘`, `⇧`, `fn`, `⌘Space`, `⌘Tab`, `⌘C`/`⌘V`/`⌘Z`/`⌘W`/`⌘T`, arrows, `⏎`) replacing RustDesk's cramped `KeyHelpTools`.

### 2. Native macOS Multi-Touch Gestures (`yosei_gestures.dart`)
- **3-finger swipe left / right:** Switch macOS Spaces (`⌃←` / `⌃→`)
- **3-finger swipe up:** Mission Control (`⌃↑`)
- **3-finger swipe down:** App Exposé (`⌃↓`)
- **4-finger swipe left / right:** Switch macOS Apps (`⌘Tab` / `⌘⇧Tab`)
- **4-finger tap:** Show / hide session controls pill

### 3. iPhone-Shaped HiDPI Virtual Display on macOS (`macos-display-helper/`)
- Native Swift daemon (`yoseidesk-helper`) using Apple's `CGVirtualDisplay` API.
- Runs as a lightweight macOS LaunchAgent on TCP port `7719` (reachable over LAN or Tailscale).
- Automatically creates a **2x Retina HiDPI virtual display** shaped to match your iPhone's exact aspect ratio in **portrait or landscape**, and switches RustDesk to that display automatically.
- Supports **Beside Your Mac** (second screen) and **Only This Screen** (moves primary menu bar & Dock to iPhone), plus **Larger / Balanced / More Space** HiDPI density presets.
- Automatically cleans up the virtual display on disconnect (plus a 60s heartbeat watchdog).

## Setup & Deployment

### Mac Display Helper
```bash
swift build --package-path macos-display-helper -c release
cp macos-display-helper/.build/release/yoseidesk-helper ~/.local/bin/yoseidesk-helper
```

### iOS Build & Deploy
```bash
chmod +x scripts/fetch_ios_core.sh scripts/deploy_yoseidesk.sh
./scripts/fetch_ios_core.sh
./scripts/deploy_yoseidesk.sh
```

### RustDesk Mac Host Prerequisites
- In RustDesk on macOS, open **Settings → Network** and enable **Direct IP access** (listens on TCP port `21118` over LAN / Tailscale).
- Set a permanent password under **Settings → Security** for unattended access.
