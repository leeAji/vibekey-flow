<div align="center">

# VibeKey Flow

**Lightweight Native macOS Gesture & Profile Controller for Ulanzi AU05 / Vibe Key**

Pure Swift + AppKit · Zero Dependencies · ~2.9 MB · Turn 3 Keys + 1 Dial into 18 Fluid Gestures

**English** · [简体中文](./README.md) · [Quick Start](#-quick-start) · [Keymap Guide](#-built-in-profiles--keymap-guide) · [FAQ](#-faq)

![Platform](https://img.shields.io/badge/macOS-13%2B%20(Apple%20Silicon%20%2F%20Intel)-000000?logo=apple&logoColor=white)
![Language](https://img.shields.io/badge/Swift-Pure%20Native-F05138?logo=swift&logoColor=white)
![Dependencies](https://img.shields.io/badge/Dependencies-Zero-2ea44f)
![Tests](https://img.shields.io/badge/Unit%20Tests-83%20Passing-2ea44f)
![License](https://img.shields.io/badge/License-MIT-blue)

</div>

---

**VibeKey Flow** replaces bulky vendor desktop suites with a featherweight macOS menu-bar utility for the **Ulanzi AU05 / Vibe Key (2.4GHz wireless voice keypad)**. It expands the 3 mechanical keys + 1 clickable rotary encoder into **18 conflict-free gestures and chords**, automatically switches profiles per frontmost application, guards rapid back-to-back voice dictation against dropped triggers, controls onboard hardware settings, and exposes a localhost HTTP API for AI agent integrations.

> [!NOTE]
> Independent community project, not affiliated with Ulanzi. Low-level AU05 HID protocol work is derived from [elliclee/ulanzi-au05-keys](https://github.com/elliclee/ulanzi-au05-keys) under the MIT License.
> Using a **Xiaomi Bluetooth Voice Remote 2 Pro (RC003) + SayAll**? Check out the companion repo **[leeAji/sayall-vibe-coding](https://github.com/leeAji/sayall-vibe-coding)**, which shares the same `⌃⌥*` command bridge protocol.

---

## ✨ Highlights

| Challenge | How VibeKey Flow Solves It |
| :--- | :--- |
| Heavy Electron vendor apps | Pure Apple frameworks (`Swift`, `AppKit`, `IOKit`, `CoreAudio`), ~2.9 MB native app, zero third-party dependencies |
| Only 3 buttons + 1 dial | **18-slot gesture & chord engine**: single/double/triple click, long press, 180ms continuous repeat backspace, **hold-dial + rotate**, **hold-key3 + rotate**, with automatic post-chord release suppression |
| Rapid back-to-back voice presses dropped by IME | 0ms hold-through `Fn` paired with a built-in **`620ms` IME cooldown re-press buffer** so rapid utterances never drop |
| Switching apps manually | Auto-detects frontmost app (`Antigravity`, `Codex (ChatGPT)`, `WeChat`, `Global Default`) with inline shortcut recording & single-file JSON import/export |
| Custom-rendered apps (e.g. Qt WeChat) ignore background scroll | **Smart window-targeted scrolling** (scrolls the active chat pane even when your pointer is outside the window) + **native macOS AX menu bar invocation** |
| Multi-monitor (4K / 5K) HUD overlap | Non-activating frosted HUD pill positioned dynamically on the active display's `visibleFrame` (toggleable) |
| Moving across Macs | Builds from source with just Xcode Command Line Tools — no Homebrew, CocoaPods, or SwiftPM required |

---

## 📦 Quick Start

### Requirements
- macOS 13.0+ (Apple Silicon `arm64` & Intel `x86_64`)
- Xcode Command Line Tools (`xcode-select --install`)
- Ulanzi AU05 / Vibe Key 2.4GHz USB-C receiver

### Build, Test & Install in 2 Commands

```zsh
git clone https://github.com/leeAji/vibekey-flow.git
cd vibekey-flow

# Run all 83 unit tests, compile native app, install to /Applications/VibeKey Flow.app & launch
zsh build.sh --install --launch
```

Build a universal (`arm64 + x86_64`) release bundle:

```zsh
zsh build.sh --universal
```

---

## 🚀 3-Step First-Time Setup

1. **Quit `Ulanzi Studio` (if running)** — VibeKey Flow automatically yields while the official app is open and takes over within 2 seconds once it quits.
2. **Grant Accessibility permission** — Click **Open Accessibility** in the setup window and enable **VibeKey Flow**. The app auto-detects permission and connects within 1–2 seconds with live battery percentage in the menu bar.
3. **Tune Voice Input & Mic Gain**:
   - In your dictation / IME app, select **`AU05`** as the microphone and bind Hold-to-Talk to **`Fn`** (offline ASR models give the snappiest turnaround).
   - Open **System Settings → Sound → Input → `AU05`** and set input volume around **70%** to avoid clipping/noise floor.
   - In VibeKey Flow's **Microphone & Device** tab, enable **Hardware Noise Reduction** and set **Auto Power-Off** to `1 hour` or `Never` to prevent wake-up dropped presses.

---

## 🎮 Built-in Profiles & Keymap Guide

Open **Menu Bar → Settings → Profiles & Gestures** anytime to customize or record any shortcut inline.

### 1. Global Default (All Other Apps)
- **Voice Key (Hold)**: `Fn` push-to-talk
- **Confirm / Key 3**: `↩` / `⎋`
- **Dial Rotate**: Smooth vertical scrolling

### 2. WeChat (`com.tencent.xinWeChat` · Works Out of the Box)

| Physical Gesture | Action | Signal / Mechanism |
| :--- | :--- | :--- |
| **Voice Key · Hold** | Hold-to-talk dictation | `Fn` (0ms + 620ms re-press guard) |
| **Confirm ✓ · Click / Long** | Send message / Insert newline | `↩` / `⇧↩` |
| **Key 3 × · Click / Double** | Escape / Cycle apps (`AGY → Codex → WeChat`) | `⎋` / native `cycleApps` |
| **Key 3 × · Long (0.40s)** | **Continuous Backspace delete** | `Repeat ⌫ (180ms)` |
| **Dial · Rotate Left / Right** | **Smart chat scrolling** (even with cursor outside window) | Smart Scroll `±64px` |
| **Dial · Hold + Rotate** | **Previous / Next chat session** | Native AX Menu (`Show › Prev/Next Chat`) |
| **Dial · Click / Double** | Search chats / **Jump to next unread chat** | `⌘F` / Native AX Menu |
| **Dial · Triple / Long** | Cycle apps (`AGY → Codex → WeChat`) / Close window | `cycleApps` / `⌘W` |

### 3. Codex / ChatGPT Desktop (`com.openai.codex` · Zero-Plugin Setup)

> [!TIP]
> To enable **Key 3 Double / Triple-click reasoning effort stepping** in ChatGPT Desktop, add these two native bindings to `~/.codex/keybindings.json` (restart ChatGPT once if already open):
> ```json
> [
>   { "command": "composer.increaseReasoningEffort", "key": "Ctrl+Alt+]" },
>   { "command": "composer.decreaseReasoningEffort", "key": "Ctrl+Alt+[" }
> ]
> ```

| Physical Gesture | Action | Signal / Mechanism |
| :--- | :--- | :--- |
| **Voice Key · Hold** | Hold-to-talk dictation | `Fn` (0ms + 620ms re-press guard) |
| **Confirm ✓ · Click** | Send message / approve action (no double-click to prevent misfire) | `↩` |
| **Confirm ✓ · Long (0.45s)** | **Jump to bottom** (auto-targets content pane with rapid downward wheel burst) | Native `scrollToBottom` |
| **Key 3 × · Click** | Dismiss overlay / stop generation | `⎋` |
| **Key 3 × · Double / Triple** | **Reasoning effort Up ↑ / Down ↓** (same muscle memory as Antigravity) | `⌃⌥]` / `⌃⌥[` |
| **Key 3 × · Long (0.40s)** | **Continuous Backspace delete** | `Repeat ⌫ (180ms)` |
| **Dial · Rotate Left / Right** | Mouse-independent smooth scrolling | Smart Scroll `±64px` |
| **Dial · Hold + Rotate** | **Previous / Next sidebar thread** | `⌘⌥[` / `⌘⌥]` (200ms throttle) |
| **Dial · Click / Long** | Unbound (prevents accidental triggers) | None |
| **Dial · Double** | New conversation | `⌘N` |
| **Dial · Triple** | **Cycle `AGY → Codex → WeChat`** (0ms) | Native `cycleApps` |

### 4. Antigravity (`com.google.antigravity` · One-Handed Workflow)

> [!TIP]
> Voice (`Fn`), `⎋`, continuous repeat delete, and `AGY → Codex → WeChat` app cycling work natively everywhere.
> The `⌃⌥*` commands follow the shared [Vibe Coding Remote Bridge Protocol](https://github.com/leeAji/sayall-vibe-coding/blob/main/bridge/PROTOCOL.md). Using Claude Code, CodeBuddy, or Cursor? Add a per-app profile and record any shortcut inline in Settings.

| Physical Gesture | Action | Signal |
| :--- | :--- | :--- |
| **Voice Key · Hold** | Hold-to-talk dictation | `Fn` (0ms + 620ms re-press guard) |
| **Confirm ✓ · Click** | Smart OK (focus / send / confirm; no double-click to prevent misfire) | `⌃⌥↩` (0ms) |
| **Confirm ✓ · Long (0.45s)** | Chat: jump to bottom · New chat: open project picker | `⌃⌥→` |
| **Key 3 × · Click** | Dismiss overlay / blur editor | `⎋` |
| **Key 3 × · Double / Triple** | **Headless reasoning effort Up ↑ / Down ↓** | `⌃⌥]` / `⌃⌥[` |
| **Key 3 × · Long (0.40s)** | **Continuous Backspace delete** | `Repeat ⌫ (180ms)` |
| **Dial · Rotate Left / Right** | Mouse-independent scroll / navigate overlay items | `⌃⌥,` / `⌃⌥.` |
| **Dial · Hold + Rotate** | Switch prev/next chat · **Model panel open: adjust reasoning effort** | `⌃⌥↑` / `⌃⌥↓` (180ms throttle) |
| **Dial · Click** | Toggle Model & Reasoning panel / confirm open overlay | `⌃⌥M` |
| **Dial · Double** | New conversation (press again on new chat to pick project) | `⌃⌥N` |
| **Dial · Triple** | **Cycle `AGY → Codex → WeChat`** (0ms) | Native `cycleApps` |
| **Dial · Long (1.20s)** | Stop active generation / New chat project picker | `⌃⌥P` |

---

## 🔌 Localhost HTTP API (`127.0.0.1:41905`)

Loopback-only and toggleable under **General & Integration**:

```zsh
# Status, battery, active profile & hardware toggles
curl -s http://127.0.0.1:41905/status

# LED mode (0 = off, 1 = always on, 2 = active mode)
curl -s -X POST http://127.0.0.1:41905/light -d '{"mode":1}'

# Trigger frosted HUD notification
curl -s -X POST http://127.0.0.1:41905/hud -d '{"title":"Build Passed","subtitle":"VibeKey Flow"}'

# Lock profile or restore auto switching (auto / antigravity / codex / wechat / default)
curl -s -X POST http://127.0.0.1:41905/profile -d '{"id":"auto"}'
```

---

## 🛠️ Configuration & Development

- **Config file**: `~/Library/Application Support/VibeKeyFlow/profiles.json` (export/import via Settings UI)
- **Logs**: `~/Library/Logs/VibeKey Flow.log`
- **Run unit tests standalone**:
  ```zsh
  swiftc -O -parse-as-library \
    Sources/ActionModel.swift Sources/HIDProtocol.swift Sources/GestureEngine.swift \
    Sources/ProfileStore.swift Sources/LocalAPIProtocol.swift Tests/VibeKeyFlowTests.swift \
    -o /tmp/vkf_tests && /tmp/vkf_tests && rm -f /tmp/vkf_tests
  ```

---

## ❓ FAQ

<details>
<summary><strong>1. After rebuilding from source, Accessibility is still toggled ON but keys stopped working.</strong></summary>

Ad-hoc development builds change the binary CDHash on every compile, and macOS TCC caches the previous signature. Open **System Settings → Privacy & Security → Accessibility**, select `VibeKey Flow`, click **`-`** to remove it completely, then click **`+`** to re-add `/Applications/VibeKey Flow.app`. Editing keybindings via Settings or `profiles.json` never invalidates permissions.
</details>

<details>
<summary><strong>2. Can the side power button be remapped, or per-key RGB configured?</strong></summary>

Hardware limits: the side power button is physical-only (no USB HID events), and the device only has single-color warm-yellow global LED modes (`0/1/2`), not per-key RGB.
</details>

<details>
<summary><strong>3. Device doesn't connect or shows "Yielding to Ulanzi Studio".</strong></summary>

Only one host process can hold the AU05 HID session. Quit `Ulanzi Studio` completely and VibeKey Flow will reconnect automatically within ~2 seconds.
</details>

---

## 🔒 Privacy & License

- **Zero telemetry · Zero network calls · Zero audio capture** — everything stays strictly local.
- **MIT License** — see [LICENSE](./LICENSE). Credits to [elliclee/ulanzi-au05-keys](https://github.com/elliclee/ulanzi-au05-keys).
