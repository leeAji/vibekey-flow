# VibeKey Flow

> Lightweight native macOS gesture & profile controller for **Ulanzi AU05 / Vibe Key** (pure Swift + AppKit, zero dependencies, ~2 MB)

**English** · [简体中文](./README.md)

**VibeKey Flow** replaces heavy vendor desktop suites with a minimal macOS menu-bar utility. It expands AU05's **3 mechanical buttons + 1 clickable rotary encoder** into **18 conflict-free gestures and chords**, automatically switches profiles per frontmost application, controls onboard hardware settings (noise cancellation, LED mode, auto-sleep), and exposes a localhost HTTP API for AI coding agent integrations.

> Independent community project, not affiliated with Ulanzi. Hardware HID protocol work is derived from [elliclee/ulanzi-au05-keys](https://github.com/elliclee/ulanzi-au05-keys) under the MIT License.

---

## Highlights

- **Zero-latency Voice Key & Rapid Re-Press Guard**: Hold-through `Fn` (0ms latency) directly paired with AU05's native 48kHz USB microphone, plus a built-in `620ms` IME cooldown re-press buffer so rapid back-to-back utterances never drop.
- **18-Slot Gesture & Chord Engine**: Single/double/triple/long press (including 180ms continuous repeat backspace), smart window-targeted smooth pixel scrolling, native AX menu actions, **hold-dial + rotate**, and **hold-key3 + rotate** with automatic chord suppression.
- **Per-App Auto-Switching Profiles**: Built-in presets for **Antigravity**, **WeChat**, and **Global Default**, with an inline shortcut recorder and JSON import/export (`~/Library/Application Support/VibeKeyFlow/profiles.json`).
- **Onboard Hardware Control**: Live menu-bar battery percentage, noise reduction toggle, 3 LED modes, sleep timer (including "Never Auto Power-Off"), and one-click default microphone switching.
- **Multi-Display Adaptive HUD**: Non-activating frosted HUD pill positioned dynamically on the active display (`visibleFrame`).
- **Localhost API (`127.0.0.1:41905`)**: `GET /status`, `POST /light`, `POST /hud`, `POST /profile`.

---

## Quick Start (macOS 13+)

```zsh
git clone https://github.com/leeAji/vibekey-flow.git
cd vibekey-flow

# Run unit tests, compile, install to /Applications/VibeKey Flow.app, and launch
zsh build.sh --install --launch

# Or build universal (arm64 + x86_64) binary
zsh build.sh --universal
```

1. Quit `Ulanzi Studio` if running (VibeKey Flow yields automatically while the official app is open).
2. Grant **Accessibility** permission when prompted — VibeKey Flow auto-detects and connects within 1–2 seconds.
3. Select `AU05` as the microphone in your dictation/IME tool and enjoy zero-latency hold-to-talk.

---

## License

MIT License — see [LICENSE](./LICENSE). Credits to [elliclee/ulanzi-au05-keys](https://github.com/elliclee/ulanzi-au05-keys).
