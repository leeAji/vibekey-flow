<div align="center">

# VibeKey Flow

**为 Ulanzi AU05 / Vibe Key 打造的 macOS 原生轻量手势控制台**

纯 Swift + AppKit · 零第三方依赖 · 仅 ~2.9 MB · 让 3 颗按键 + 1 颗旋钮解锁 18 路丝滑手势

[English](./README.en.md) · **简体中文** · [快速安装](#-快速安装) · [使用手册](#-内置预设与按键手册) · [常见问题](#-常见问题-faq)

![Platform](https://img.shields.io/badge/macOS-13%2B%20(Apple%20Silicon%20%2F%20Intel)-000000?logo=apple&logoColor=white)
![Language](https://img.shields.io/badge/Swift-Pure%20Native-F05138?logo=swift&logoColor=white)
![Dependencies](https://img.shields.io/badge/Dependencies-Zero-2ea44f)
![Tests](https://img.shields.io/badge/Unit%20Tests-83%20Passing-2ea44f)
![License](https://img.shields.io/badge/License-MIT-blue)

</div>

---

**VibeKey Flow** 让你彻底告别臃肿的官方客户端，常驻 macOS 菜单栏轻量接管 **Ulanzi AU05 / Vibe Key（2.4GHz 无线键盘麦）**。它将 3 颗机械按键 + 1 颗可按压旋钮扩展为 **18 路无冲突多手势与和弦操作**，支持按前台应用自动切换预设（Profile）、极速语音连按防吞麦、硬件降噪/灯光/防休眠控制、多屏自适应 HUD，以及本地 HTTP 联动 API。

> [!NOTE]
> 本项目为独立社区开源软件，与 Ulanzi 官方无隶属关系。底层 AU05 USB HID 通信协议衍生并致谢于 MIT 开源项目 [elliclee/ulanzi-au05-keys](https://github.com/elliclee/ulanzi-au05-keys)。
> 如果你使用的是 **小米蓝牙语音遥控器 2 Pro（RC003）+ 无线麦 SayAll**，欢迎查看同系列兄弟项目：**[leeAji/sayall-vibe-coding](https://github.com/leeAji/sayall-vibe-coding)**。

---

## ✨ 为什么选择 VibeKey Flow？

| 痛点 | VibeKey Flow 的解法 |
| :--- | :--- |
| 官方客户端体积大、资源占用高 | 纯 Apple 原生框架（Swift + AppKit + IOKit + CoreAudio），编译产物仅 **~2.9 MB**，零 Electron、零第三方依赖 |
| 物理键位太少（3 键 + 1 旋钮） | 内置 **18 路多手势 + 和弦引擎**：支持单/双/三击、长按、连发退格（180ms）、**按住旋钮 + 旋转**、**按住第三键 + 旋转**，和弦触发后自动抑制松手误触 |
| 连续快速按语音键容易被输入法吞麦 | 语音键按住 0ms 直通 `Fn`，内置 **`620ms` 极速连按冷却自动补发机制**，实测连续 10 段快说 10/10 零漏麦 |
| 切到不同软件要手动换配置 | 自动监听前台 App 秒切预设，开箱内置 **Antigravity**、**Codex (ChatGPT)**、**微信**、**全局默认**，支持界面内联录制任意快捷键与 JSON 导出/导入 |
| 微信等自绘窗口滚轮/切会话难控 | 内置**智能前台窗口定位滚屏**（鼠标在窗外也能滚聊天区）+ **原生 macOS AX 菜单栏驱动**（无缝切上下会话与未读） |
| 外接 4K/5K 多屏提示错位或抢焦点 | 无抢焦磨砂胶囊 HUD，按当前鼠标所在屏幕 `visibleFrame` 自动居中贴底展示（可关闭） |
| 换台 Mac（家里 MBP ⇄ 公司 Mac mini）要重调 | 一行脚本从源码编译安装，零 Homebrew / SwiftPM 依赖，配置文件单文件迁移 |

---

## 📦 快速安装

### 环境要求
- macOS 13.0 及以上（完整支持 Apple Silicon `arm64` 与 Intel `x86_64`）
- Apple Xcode Command Line Tools（如未安装，在终端运行 `xcode-select --install` 即可）
- Ulanzi AU05 / Vibe Key 2.4GHz USB-C 接收器

### 2 行命令编译并安装

```zsh
git clone https://github.com/leeAji/vibekey-flow.git
cd vibekey-flow

# 运行全部 83 项单元测试 + 编译原生二进制 + 安装到 /Applications/VibeKey Flow.app + 自动启动
zsh build.sh --install --launch
```

如需构建通用二进制包（`arm64 + x86_64`，适合发版分发）：

```zsh
zsh build.sh --universal
```

---

## 🚀 首次上手 3 步走

### 第 1 步：退出官方上位机（避免 HID 冲突）
如果本机正在运行 **Ulanzi Studio**，请先完全退出它。VibeKey Flow 内置礼让机制：检测到 Ulanzi Studio 运行会自动让出硬件，退出后自动接管。

### 第 2 步：授予「辅助功能」权限
首次启动会自动弹出设置窗，点击 **打开辅助功能**，在系统设置中勾选 **VibeKey Flow**。
授权开启后 **1~2 秒内自动握手建连**，顶部菜单栏立即显示实时电量（如 `90%`），无需手动重启。

### 第 3 步：配置语音输入与麦克风甜点参数
1. **输入法设置**（以豆包输入法 / 微信输入法为例）：
   - 麦克风固定选择 **`AU05`**；
   - 长按说话快捷键设为 **`Fn`**；
   - 强烈建议在豆包输入法中下载并切到 **「离线语音模型（专业版）」**，配合内置 `620ms` 防吞麦保护，连说跟手度拉满。
2. **推荐音频调优**：
   - 打开 macOS **系统设置 → 声效（旧版称「声音」）→ 输入 → 选中 `AU05`**，将 **输入音量** 调至约 **70%**（避开 100% 增益底噪爆音）；
   - 在 VibeKey Flow 设置窗 → **麦克风与设备** 中开启 **硬件降噪**，并将 **自动关机时间** 设为 `1 小时` 或 `不自动关机`（根治久置休眠首按吞键）。

---

## 🎮 内置预设与按键手册

VibeKey Flow 随前台应用自动切换以下内置方案，你也可以随时点击菜单栏图标 → **打开设置 → 预设与手势** 自由修改任意槽位（点击快捷键格直接按键录制即可，实时生效）。

### 1. 全局默认（任意应用通用）
- **语音键按住**：`Fn` 按住说话
- **确认键 / 第三键**：`↩` 确认 / `⎋` 取消
- **旋钮直转**：平滑滚屏浏览

### 2. 微信（`com.tencent.xinWeChat` · 开箱即用）

| 物理动作 | 功能说明 | 底层动作 |
| :--- | :--- | :--- |
| **语音键 · 按住** | 按住语音输入，松手上屏 | `Fn`（0ms 直通 + 620ms 防吞麦） |
| **确认键 ✓ · 单击 / 长按** | 发送消息 / 输入框换行 | `↩` / `⇧↩` |
| **第三键 × · 单击** | 退出搜索 / 关闭浮层 | `⎋` |
| **第三键 × · 双击** | 三端统一轮切（`AGY → Codex → 微信`） | 原生 `cycleApps` |
| **第三键 × · 长按（0.40s）** | **连续退格删字**（每 180ms 删一字，松手即停） | `Repeat ⌫ (180ms)` |
| **旋钮 · 左旋 / 右旋** | **免鼠标定位平滑滚屏**（鼠标在微信窗外也能滚消息区） | Smart Scroll `+64px` / `-64px` |
| **旋钮 · 按住 + 左 / 右旋** | **切换上一个 / 下一个聊天会话** | 原生 AX 菜单 `显示 › 上/下一会话` |
| **旋钮 · 单击 / 双击** | 搜索聊天 / **跳转下一条未读会话** | `⌘F` / 原生 AX 菜单 |
| **旋钮 · 三击 / 长按** | 三端统一轮切（`AGY → Codex → 微信`） / 关闭当前窗口 | `cycleApps` / `⌘W` |

### 3. Codex / ChatGPT Desktop（`com.openai.codex` · 零插件直连）

> [!TIP]
> 为在 ChatGPT Desktop 中启用 **第三键双击 / 三击直调思考等级**，在 `~/.codex/keybindings.json` 写入以下两项原生命令映射即可（如已打开 ChatGPT，保存后重启一次生效）：
> ```json
> [
>   { "command": "composer.increaseReasoningEffort", "key": "Ctrl+Alt+]" },
>   { "command": "composer.decreaseReasoningEffort", "key": "Ctrl+Alt+[" }
> ]
> ```

| 物理动作 | 功能说明 | 底层动作 / 信号 |
| :--- | :--- | :--- |
| **语音键 · 按住** | 按住说话，松手上屏 | `Fn`（0ms + 620ms 防吞麦） |
| **确认键 ✓ · 单击** | 发送消息 / 审批确认（不绑双击防误发） | `↩` |
| **确认键 ✓ · 长按（0.45s）** | **一键回到底部**（自动落位内容区连发大步长滚轮） | 原生 `scrollToBottom` |
| **第三键 × · 单击** | 返回 / 关浮层 / 停止生成 | `⎋` |
| **第三键 × · 双击 / 三击** | **思考等级升档 ↑ / 降档 ↓**（与 Antigravity 肌肉记忆统一） | `⌃⌥]` / `⌃⌥[` |
| **第三键 × · 长按（0.40s）** | **丝滑连续退格删字**（180ms 节奏，松手即停） | `Repeat ⌫ (180ms)` |
| **旋钮 · 左旋 / 右旋** | 免鼠标依赖平滑滚屏 | Smart Scroll `±64px` |
| **旋钮 · 按住 + 左 / 右旋** | **切换上 / 下一个侧边栏对话** | `⌘⌥[` / `⌘⌥]`（200ms 节流） |
| **旋钮 · 单击 / 长按** | 留空防误触 | 未绑定 |
| **旋钮 · 双击** | 新建对话 | `⌘N` |
| **旋钮 · 三击** | **三端统一轮切 `AGY → Codex → 微信`**（0ms 瞬发） | 原生 `cycleApps` |

### 4. Antigravity（`com.google.antigravity` · 100% 单手盲操）

> [!TIP]
> 语音键（`Fn`）、`⎋` 取消、长按退格删字、`AGY → Codex → 微信` 三端轮切均为系统原生能力，零配置即用。
> 其余 `⌃⌥*` 进阶快捷键遵循统一的 [Vibe Coding 遥控器指令桥协议](https://github.com/leeAji/sayall-vibe-coding/blob/main/bridge/PROTOCOL.md)，配合支持该协议的桌面端插件即可解锁全套无鼠标盲操（若你使用其他 AI 工具，如 Claude Code / CodeBuddy / Cursor，也可在设置页新增对应预设并自由录制任意快捷键）。

| 物理动作 | 功能说明 | 发送信号 |
| :--- | :--- | :--- |
| **语音键 · 按住** | 按住说话，松手上屏 | `Fn`（0ms + 620ms 防吞麦） |
| **确认键 ✓ · 单击** | 智能 OK（空框聚焦 / 有字发送 / 浮层确认，不绑双击防误发） | `⌃⌥↩`（0ms） |
| **确认键 ✓ · 长按（0.45s）** | 对话页：一键回到底部；新建页：打开项目选择 | `⌃⌥→` |
| **第三键 × · 单击** | 返回 / 关浮层 / 退焦 | `⎋` |
| **第三键 × · 双击 / 三击** | **免弹窗直调思考深度：升档 ↑ / 降档 ↓**（面板开关均生效） | `⌃⌥]` / `⌃⌥[` |
| **第三键 × · 长按（0.40s）** | **丝滑连续退格删字**（180ms 节奏，松手即停） | `Repeat ⌫ (180ms)` |
| **旋钮 · 左旋 / 右旋** | 免鼠标位置依赖滚屏 / 浮层上下选模型或项目 | `⌃⌥,` / `⌃⌥.` |
| **旋钮 · 按住 + 左 / 右旋** | 普通页切上/下对话；**模型面板打开时降/升思考深度** | `⌃⌥↑` / `⌃⌥↓`（180ms 节流） |
| **旋钮 · 单击** | 打开模型面板 / 浮层开着时直接确认收起 | `⌃⌥M` |
| **旋钮 · 双击** | 新建对话（已在新建页再双击直接弹项目菜单） | `⌃⌥N` |
| **旋钮 · 三击** | **三端统一轮切 `AGY → Codex → 微信`**（0ms 瞬发） | 原生 `cycleApps` |
| **旋钮 · 长按（1.20s）** | AI 输出中急停中断 / 新建页弹项目菜单 | `⌃⌥P` |

---

## 🔌 本地 HTTP 联动 API（默认 `127.0.0.1:41905`）

纯本机回环监听（不对外暴露网络），可在「通用与联动」中随时关闭。非常适合接入 AI Agent Hook、Shell 脚本或自动化工作流：

```zsh
# 1. 查询设备连接态、电量、当前激活预设与降噪/灯光状态
curl -s http://127.0.0.1:41905/status

# 2. 切换 AU05 机身状态灯（0 = 全灭省电, 1 = 全亮, 2 = 工作模式）
curl -s -X POST http://127.0.0.1:41905/light -d '{"mode":1}'

# 3. 弹出底部无抢焦磨砂胶囊 HUD
curl -s -X POST http://127.0.0.1:41905/hud -d '{"title":"构建完成","subtitle":"VibeKey Flow"}'

# 4. 锁定指定预设或恢复自动切换（auto / antigravity / codex / wechat / default）
curl -s -X POST http://127.0.0.1:41905/profile -d '{"id":"auto"}'
```

---

## 🛠️ 配置迁移与开发者指南

- **配置文件位置**：`~/Library/Application Support/VibeKeyFlow/profiles.json`（支持在设置页一键导出 / 导入 JSON，实现多台 Mac 无缝同步）
- **运行日志位置**：`~/Library/Logs/VibeKey Flow.log`
- **源码结构**：
  ```text
  vibekey-flow/
  ├── Sources/
  │   ├── HIDProtocol.swift       # AU05 64B TEA 加密协议编解码
  │   ├── HIDDeviceManager.swift  # IOKit HID 热插拔连接与官方软件礼让
  │   ├── GestureEngine.swift     # 18 路多手势 / 三击 / 长按连发 / 和弦 / 语音防吞麦状态机
  │   ├── EventDispatcher.swift   # CGEvent 派发、智能窗口滚屏/一键回底、AX 原生菜单、多应用轮切
  │   ├── ProfileStore.swift      # 预设持久化、Schema 迁移与 JSON 导入导出
  │   ├── AudioInput.swift        # CoreAudio 麦克风枚举与默认输入切换
  │   ├── HUDController.swift     # 多屏自适应无抢焦磨砂胶囊 HUD
  │   ├── LocalAPIServer.swift    # 127.0.0.1:41905 轻量回环 HTTP 服务
  │   ├── SettingsWindow.swift    # 3-Tab 原生 AppKit 设置窗与快捷键录制器
  │   └── App.swift               # 菜单栏主入口与权限自检
  ├── Tests/VibeKeyFlowTests.swift # 83 项核心逻辑单元测试
  └── build.sh                     # 零依赖测试、编译、签名与安装脚本
  ```
- **单独运行单元测试**：
  ```zsh
  swiftc -O -parse-as-library \
    Sources/ActionModel.swift Sources/HIDProtocol.swift Sources/GestureEngine.swift \
    Sources/ProfileStore.swift Sources/LocalAPIProtocol.swift Tests/VibeKeyFlowTests.swift \
    -o /tmp/vkf_tests && /tmp/vkf_tests && rm -f /tmp/vkf_tests
  ```

---

## ❓ 常见问题 (FAQ)

<details>
<summary><strong>1. 我重新编译安装了新版本，怎么辅助功能开关还开着却没反应了？</strong></summary>

本地开发构建默认使用 ad-hoc 签名，重新编译会变更二进制 CDHash，macOS TCC 不会自动刷新旧授权。
解决方法：打开 **系统设置 → 隐私与安全性 → 辅助功能**，选中 `VibeKey Flow` 点左下角 **`-` 号彻底删除**，再点 **`+` 号重新添加** `/Applications/VibeKey Flow.app`（1~2 秒即恢复）。仅调整键位或参数时直接改设置页或 `profiles.json`，不会掉权限。
</details>

<details>
<summary><strong>2. AU05 侧边电源键可以自定义成快捷键吗？三颗机械键支持单键 RGB 变色吗？</strong></summary>

两者均为硬件物理限制：AU05 侧边电源键为纯物理开关，不上报 USB HID 事件；机身按键背光为单色暖黄整机切换（`0=灭 / 1=常亮 / 2=工作模式`），原装非透光键帽在白天视觉较暗，夜晚清晰可见。
</details>

<details>
<summary><strong>3. 为什么开启后菜单栏显示「避让 Ulanzi Studio」或连不上设备？</strong></summary>

同一时间只能有一个程序独占 AU05 HID 会话。完全退出官方 `Ulanzi Studio` 后，VibeKey Flow 会在 2 秒内自动接管设备。若仍未连接，请重新插拔一次 USB-C 2.4GHz 接收器并查看 `~/Library/Logs/VibeKey Flow.log`。
</details>

<details>
<summary><strong>4. 为什么连续说话第二段偶尔出不来字？</strong></summary>

这是因为部分语音输入法在松手收尾上屏阶段会短暂忽略新按下的 `Fn`。VibeKey Flow 已默认内置 `620ms` 重按冷却自动补发，同时建议将豆包输入法设为 **纯离线模型（专业版）** 并将 AU05 系统输入音量控制在 ~70%，即可达到连说零漏麦。
</details>

---

## 🔒 隐私与开源协议

- **零联网 · 零遥测 · 不录音**：全部 HID 通信、按键映射与 HTTP 回环均仅在本机运行。
- **MIT License**：详见 [LICENSE](./LICENSE)。再次致谢上游开源项目 [elliclee/ulanzi-au05-keys](https://github.com/elliclee/ulanzi-au05-keys)。
