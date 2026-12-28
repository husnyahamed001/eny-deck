# eNY Deck — Unified Desk Control Deck (Android Tablet `.apk` + iOS `.ipa`)

A macOS frosted-glass Desk Control Deck built in **Flutter** for **Samsung Galaxy Tab S9 FE+** (Landscape, Portrait, Samsung Multi-Window / Split-Screen / Pop-up View / DeX, native S Pen) and **iPhone 11** (iOS `.ipa`), paired with **eNY island** on Windows 11 (`port 8765`).

## Key Features (Phases 1–8 Complete)
- **Zero-Notch macOS Glass Chrome**: Top-left traffic-light controls (Red = Disconnect/Hosts, Yellow = Compact Mini Mode, Green = Immersive Fullscreen) + 4 switchable themes (`macOS Dark Glass`, `macOS Light Frosted`, `Midnight OLED`, `Slate`).
- **Always-On Control Deck**: Live CPU/RAM/Battery rings, Brightness & Master Volume sliders, Desktop Controls, Quick Launch, Laptop Media Control + Synced Lyrics & Ambient Soundscapes, Pomodoro, 20-20-20 Eye Break, Hydration tracker, OLED StandBy Clock, and Flip-Mirror Teleprompter.
- **Macro Pad & Auto-Switching App Profiles**: Configurable `2–6` column grid, swipeable folders, Tap / Double-Tap / Long-Press triggers, multi-step chains with delays, and automatic profile switching (`General`, `VS Code`, `Browser`, `Studio`).
- **Live Screen, S Pen Windows Ink & Presenter**: Full-screen or Single-Window live mirror, S Pen pressure/tilt HUD with palm rejection, Pen/Highlighter/Laser/Eraser annotation overlay, Precision Multi-Touch Trackpad + soft keyboard, and Presentation Remote.
- **Audio Studio**: Live 48kHz WASAPI loopback audio stream bridge, Wireless PC Mic (Always-On / Push-to-Talk + Noise Gate), 3×2 Instant Soundpad, Windows Output Device Switcher, and Per-App Volume Mixer.
- **Pocket & Live Monitor**: Instant two-way Clipboard Handoff, Pocket File Shelf, Synced Scratchpad Note, Live AI Agent & Build Monitor, Notification Bridge, Find My Device Ping, and UDP Wake-on-LAN.
- **Android Native Extras**: One UI **Quick Settings Tile** (`eNY Deck`) and **4×2 Home Screen Live Widget** (`eNY Deck Live`).

## Building `.apk` & `.ipa` via GitHub Actions
1. Push `C:\My Creations\eNY Deck` to a GitHub repository (`main` branch).
2. Open the **Actions** tab → **Build eNY Deck (Android APK & iOS IPA)** runs automatically (or click **Run workflow**).
3. Download both artifacts:
   - **`eNY-Deck-Android-APK`** → install directly on your Galaxy Tab S9 FE+.
   - **`eNY-Deck-iOS-IPA`** → sideload onto your iPhone 11 via **Sidelight / LiveContainer**.

## Zero-Latency USB Direct Mode (Android)
Connect your Galaxy Tab S9 FE+ via USB-C and double-click `C:\My Creations\eNY island\usb_direct.bat` (`adb reverse tcp:8765 tcp:8765`), then toggle **USB Direct** inside eNY Deck's Pairing Sheet.
