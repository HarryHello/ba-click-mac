# BA Click for MacOS

> A native macOS version of the **Blue Archive click effect + cursor trail**, written in **Swift + Metal**, based on the [ba-click-fx](https://github.com/CialloKing/ba-click-fx) web effect.
>
> **碧蓝档案点击特效 + 鼠标光迹** 的原生 macOS 版本，使用 **Swift + Metal** 实现，特效来源于 [ba-click-fx](https://github.com/CialloKing/ba-click-fx) 网页版。

It creates transparent, borderless, **click-through** overlays covering all attached screens. AppKit’s local and global event monitors route mouse input to the overlay on the display under the cursor. Metal renders particles/trail with the **original game textures** (`Circle_01` / `Ring3` / `Triangle_02_1` / `Trail_03`) extracted from `ba-click-fx`, plus a ported **MXFinalBloom** glow.

它为所有已连接屏幕创建透明、无边框、**可点击穿透**的覆盖层。AppKit 的本地和全局事件监听器收集鼠标事件，并按光标所在显示器分发给对应覆盖层。Metal 使用从 `ba-click-fx` 解包出的**原始游戏贴图**（`Circle_01` / `Ring3` / `Triangle_02_1` / `Trail_03`）渲染粒子与光迹，并移植了 **MXFinalBloom** 辉光。

---

## Features / 功能

| | English | 中文 |
|---|---|---|
| Overlay | Transparent click-through overlays on all attached screens; never steals focus | 所有屏幕透明可穿透覆盖层；从不抢占焦点 |
| Click effect | Center disk → two arcs (弧光) from random sides spread/converge → disk fades → arcs shrink; flying shards | 中心圆盘 → 随机两侧弧光相向扩散/汇聚 → 圆盘消失 → 弧光收缩；飞散碎片 |
| Trail | Cursor trail with width taper (tail thins, color stays constant) | 鼠标光迹，尾部收细（颜色不变） |
| Glow | Ported original `MXFinalBloom` (multi-level pyramid, prefilter → downsample → upsample → additive) | 移植原版 `MXFinalBloom`（多级金字塔：预过滤 → 降采样 → 升采样 → 叠加） |
| Fullscreen | NSPanel (`fullScreenAuxiliary`) is carried into fullscreen apps' Spaces automatically — works over QQ / Chrome fullscreen video | NSPanel（`fullScreenAuxiliary`）自动进入全屏应用的 Space —— QQ / Chrome 全屏视频下均正常 |
| Live tuning | The panel applies changes live (persisted to `settings.json`); the file itself is read at launch, partial files allowed | 面板实时调参（防抖写入 `settings.json`）；配置文件本身在启动时读取，允许只写要改的键 |
| Power saving | Stops rendering when idle; no GPU work behind hidden fullscreen (`showInFullscreen=false`) | 闲置时停止渲染；隐藏全屏时不产生 GPU 开销（`showInFullscreen=false`） |
| Management panel | Apple-native panel via the menu bar icon: effect on/off, launch at login, trail mode/thickness/glow, click size/brightness/opacity, refresh rate, right/middle-click toggles, power-saver toggle, force topmost, click statistics, auto update check, update status with the running version, reset to defaults, language selector | 菜单栏图标打开的 Apple 原生管理面板：效果开关、开机自启、仅接通电源时启用、强制置顶、尾迹模式/粗细/辉光、点击大小/亮度/透明度、刷新率、右键/中键开关、点击统计、自动检测更新、检查更新 + GitHub 仓库（状态栏常显当前版本号）、恢复默认设置、语言选择 |
| i18n | Chinese/English/Japanese UI with a language selector in the panel (auto-detect by default) | 中/英/日三语界面，面板内置语言选择器（默认跟随系统） |
| No Dock icon | Runs as an `.accessory` app (menu bar only), so the Dock stays clean | `.accessory` 模式运行（仅菜单栏），Dock 干净 |

## Status / 状态

- ✅ Transparent click-through overlay

  透明可穿透覆盖层

- ✅ Global click + mouse-move tracking

  全局点击 + 鼠标移动追踪

- ✅ Click effect: center disk, rotating dissolve arcs, flying shards

  点击特效：中心圆盘、旋转溶解弧光、飞散碎片

- ✅ Cursor trail with width taper

  带收细的鼠标光迹

- ✅ Original game textures + Unity particle curves

  原始游戏贴图 + Unity 粒子曲线

- ✅ Multi-pass MXFinalBloom (HDR scene → pyramid → additive glow)

  多级 MXFinalBloom 辉光（HDR 场景 → 金字塔 → 叠加辉光）

- ✅ Works over fullscreen apps (persistent per-screen NSPanels)

  全屏应用之上正常显示（每屏常驻 NSPanel）

- ✅ Manual vsync render loop, 24–240 fps (display-link stalls fixed)

  手动垂直同步渲染循环，24–240fps（修复 display link 停滞）

- ✅ Idle power saving (render stops when nothing is on screen; displays without active content skip their whole pipeline)

  闲置省电（无内容时停止渲染；无活动粒子的显示器整条渲染管线跳过）

- ✅ Unit tests (`./test.sh`) + CI (`GitHub Actions`)

  单元测试 + CI

- ✅ Menu bar icon + management panel (no Dock icon)

  菜单栏图标 + 管理面板（无 Dock 图标）

- ✅ Right-click + middle-click effects (independently toggleable)

  右键 + 中键点击效果（可独立开关）

- ✅ Update check + self-update (falls back to GitHub Releases)

  检查更新 + 自动更新（失败时跳转 Releases）

- ✅ Optional auto update check (at launch + panel open, throttled & silent)

  可选的自动检测更新（启动 + 打开面板时，节流且静默）

- ✅ Battery saver: run effects only when plugged in

  仅接通电源时启用（电池时自动暂停特效）

- ✅ Force topmost (opt-in, private SkyLight API): renders above Dock/menus/launchers/even the lock screen

  强制置顶（可选，私有 SkyLight API）：显示在 Dock、菜单、启动器甚至锁屏之上

- ✅ Launch at login

  开机自启

- ✅ Multi-monitor overlays, one per attached display

  多显示器覆盖层（每个显示器一个）

> **App icon**: authored in the modern **Icon Composer** (macOS 26+ / Xcode 26) as `icons/icon.icon` (an `icon.json` manifest + layered `Assets/*.svg`). The format is **full-bleed** — macOS applies its own squircle mask (a continuous curve, not a plain rounded corner, and it differs across OS versions) in the Dock/Launchpad, so **do not** bake rounded corners or margins into the artwork. After editing in Icon Composer, regenerate with `./tools/build-icon.sh` (renders via the bundled `ictool` CLI, produces `Resources/icon.png` + `Resources/AppIcon.icns`). Requires `/Applications/Icon Composer.app`.
>
> **应用图标**：用新版 **Icon Composer**（macOS 26+ / Xcode 26）制作，源文件为 `icons/icon.icon`（`icon.json` 清单 + 分层 `Assets/*.svg`）。该格式是**满幅**的——macOS 会在 Dock/Launchpad 自动套上自家的 squircle mask（连续曲线，不是普通圆角，且随系统版本不同），所以**不要**在素材里自己烘焙圆角或边距。在 Icon Composer 里改完用 `./tools/build-icon.sh` 重新生成（内部调用自带的 `ictool` CLI）。需要装有 `/Applications/Icon Composer.app`。
>
> **Menu bar icon**: rendered at 22 pt from `icons/bar_icon.svg`. After editing the SVG, regenerate with
> `./tools/svg2png.sh icons/bar_icon.svg Resources/bar_icon_22.png 22` and
> `./tools/svg2png.sh icons/bar_icon.svg Resources/bar_icon_44.png 44`.
>
> **菜单栏图标**：以 22pt 渲染，源文件为 `icons/bar_icon.svg`。改完 SVG 后用上面的命令重新生成 PNG。

## Install / 安装

**Homebrew** (recommended) — install and upgrade with one command from our tap:

```
brew install --cask harryhello/tap/ba-click
```

Updates go through `brew upgrade --cask ba-click`; the in-app updater detects Homebrew installs (Caskroom path) and points you there instead of replacing the bundle in place.

**Homebrew（推荐）**——一条命令从我们的 tap 安装与升级：

```
brew install --cask harryhello/tap/ba-click
```

升级走 `brew upgrade --cask ba-click`；应用内更新检测到 Homebrew 安装（Caskroom 路径）时会提示改用 brew 升级，而不是就地替换应用包。

**Manual** — download the DMG for your architecture from [GitHub Releases](https://github.com/HarryHello/ba-click-mac/releases/latest) (`arm64` = Apple Silicon, `x64` = Intel), open it and drag **BA Click** into Applications. The builds are self-signed and not notarized: on first launch, right-click the app and choose **Open** (on macOS 15+, use System Settings → Privacy & Security → **Open Anyway**).

**手动安装**——从 [GitHub Releases](https://github.com/HarryHello/ba-click-mac/releases/latest) 下载对应架构的 DMG（`arm64` = Apple Silicon，`x64` = Intel），打开后把 **BA Click** 拖进 Applications。构建为自签名、未公证：首次启动请**右键 → 打开**（macOS 15+ 需在 系统设置 → 隐私与安全性 中点**仍要打开**）。

## Requirements / 环境要求

- macOS 14+ (built with `./build.sh`; the vsync render driver is the floor, macOS 26+ enables the native liquid-glass panel)
  
  macOS 14+（`./build.sh` 构建；macOS 14 起启用 vsync 渲染驱动，macOS 26+ 启用原生液态玻璃面板）

- The x64 (Intel) DMG only runs while macOS still ships Rosetta 2 — macOS 27 is the last major release to support Intel apps, so the x64 build is end-of-life with macOS 28. Apple Silicon users should use the arm64 DMG.
- 
  x64（Intel）DMG 依赖 macOS 自带的 Rosetta 2：macOS 27 是最后支持 Intel 应用的大版本，macOS 28 起 x64 构建将无法运行。Apple Silicon 用户请使用 arm64 DMG。

- Xcode Command Line Tools or Xcode (Swift toolchain)
  
  Xcode Command Line Tools 或 Xcode（Swift 工具链）

- A Metal-capable Mac (any Apple Silicon, most Intel Macs)
 
  需要 Metal 支持的 Mac（Apple Silicon 或大部分 Intel Mac）

- `build.sh` is the single build entry (binary, or `--app` for the .app bundle); there is no SPM `Package.swift` — `test.sh` builds the unit-test harness directly.
  
  `build.sh` 是唯一构建入口（二进制，或 `--app` 构建可双击 .app 包）；无 SPM `Package.swift`——`test.sh` 直接构建单元测试。

## Build, run & test / 构建、运行与测试

```bash
./build.sh            # compile → .build/ba-click-mac
./run.sh              # build (if needed) then run
./test.sh             # unit tests
./test.sh -O          # optimized tests
./build.sh --check-release  # compile both release architectures without signing
```

The default build version comes from `Resources/Version.txt`. Set `BA_CLICK_VERSION` to override it for one build.

构建版本默认取自 `Resources/Version.txt`，可用 `BA_CLICK_VERSION` 临时覆盖。

Or build a double-clickable app bundle / 或构建可双击的 .app 包:

```bash
./build-app.sh        # == ./build.sh --app → build/BaClickMac.app
open build/BaClickMac.app
```

The app runs as an `.accessory` app (no Dock icon, no menu bar) with a **menu bar icon**. Clicking the icon shows a menu: **启用/停用特效 / Enable-Disable Effects** (quick toggle), **打开管理面板 / Open Management Panel** and **退出 BA Click / Quit BA Click**. Quit also via the panel's quit button or `pkill BaClickMac`.

应用以 `.accessory` 模式运行（无 Dock 图标、无菜单栏），只有**菜单栏图标**。点击图标弹出菜单：**启用/停用特效**（快捷开关）、**打开管理面板**与**退出 BA Click**。也可用面板里的**退出 BA Click** 按钮或 `pkill BaClickMac` 退出。

### Isolated click testing / 单独测试点击特效

```bash
BA_CLICK_LOOP=1 ./run.sh   # auto-clicks screen center every 0.9 s
```

## Environment variables / 环境变量

| Variable | Effect | 说明 |
|---|---|---|
| `BA_CLICK_LOOP=1` | Auto-click at screen center every 0.9 s (isolated click-effect testing) | 每 0.9 秒在屏幕中心自动点击（单独测试点击特效） |
| `BA_DEBUG_POINTERS=1` | Log changes of source PID, source state or mouse event type to stderr, without coordinates | 来源或事件类型变化时，在终端输出来源 PID、状态和鼠标事件类型，不输出坐标 |
| `BA_SHOW_HUD=1` | Show the debug HUD (render rates, skip counters, degraded flags, drawAge) in the top-left corner | 在左上角显示调试 HUD（渲染速率、跳过计数、降级标志、drawAge） |
| `BA_DISABLE_BLOOM=1` | Disable bloom entirely (core effect only) | 完全关闭辉光（只画核心特效） |
| `BA_BLOOM_DEBUG_VIEW=1` | Show only the bloom pyramid (no core) — for verifying the glow itself | 只显示辉光金字塔（无核心）—— 用于验证辉光本身 |

## settings.json (live tuning / 实时调参)

The app reads `settings.json` from the **current working directory**, the **executable's folder**, or `~/.ba-click-mac-settings.json` (first found wins) **at launch**. The file is optional: **the defaults below are the tuned "best" values**, so you can run without any settings file — and the management panel IS the live-tuning surface: its changes apply instantly and are written back (debounced) to this file. A full template lives in `settings.example.json`.

应用会从**当前工作目录**、**可执行文件所在目录**或 `~/.ba-click-mac-settings.json`（按顺序取第一个存在的）在**启动时**读取 `settings.json`。该文件是可选的：**下表默认值就是调好的"最佳"参数**，不提供文件也能直接跑——而管理面板才是实时调参的入口：改动即时生效并（防抖）写回此文件。完整模板见 `settings.example.json`。

| Key | Default | Meaning / 含义 |
|---|---|---|
| `themeColor` | `"#00A0FF"` | sRGB theme for all effects, in #RRGGBB / 整套特效的 sRGB 主题色，格式为 #RRGGBB |
| `automaticPointerColors` | `true` | Assign additional pointers colors in order of first use / 按首次出现的顺序为其他光标自动配色 |
| `pointerColors` | `{}` | Custom colors 1–256, e.g. `{"1":"#CC55EE"}` / 按顺序自定义第 1 至 256 个其他光标的颜色 |
| `pointerRules` | `{}` | Bundle ID → `primary`, `automatic` or `#RRGGBB` / 按应用标识指定主光标、自动配色或固定色 |
| `tintedRings` | `false` | Preserve more theme color in bright rings / 增强光环色彩，关闭时保留原版白亮高光 |
| `diskScale` | `0.8` | Center disk size multiplier / 中心圆盘尺寸倍率 |
| `ringScale` | `0.8` | Arc (弧光) radius multiplier / 弧光半径倍率 |
| `shardScale` | `0.8` | Shard size/speed multiplier / 碎片大小与速度倍率 |
| `trailScale` | `2.2` | Trail width multiplier / 光迹宽度倍率 |
| `showInFullscreen` | `true` | Keep overlay over fullscreen apps; `false` = hide + stop rendering | 在全屏应用上显示覆盖层；`false` = 隐藏并停止渲染 |
| `clickBloomStrength` | `0.1` | Click glow-source energy / 点击辉光源能量 |
| `trailBloomStrength` | `3.5` | Trail glow-source energy / 光迹辉光源能量 |
| `bloomStrength` | `1.7` | MXFinalBloom exposure (`2^(strength/10)-1` in composite) / 辉光曝光 |
| `bloomLevels` | `16` | Max pyramid levels (actual count follows the diffusion formula) / 金字塔最大层数（实际层数由扩散公式决定） |
| `bloomDiffusion` | `7.0` | MXFinalBloom diffusion — drives iteration count + sample scale / 扩散度——决定迭代次数与采样尺度 |
| `bloomThreshold` | `1.0` | Brightness threshold (gamma space) for bloom prefilter / 辉光预过滤亮度阈值（伽马空间） |
| `bloomFalloff` | `0.35` | Rational falloff knee `a = lum/(lum+k)` / 有理式衰减拐点 |
| `bloomBoost` | `1.2` | Extra glow overlay brightness / 辉光叠加额外亮度 |
| `enabled` | `true` | Master effect switch / 效果总开关 |
| `powerConnectedOnly` | `false` | Pause on battery power / 仅在接通电源时启用 |
| `autoUpdateCheck` | `true` | Automatically check for updates / 自动检查更新 |
| `language` | `"auto"` | Interface language (auto, zh, en, ja) / 界面语言 |
| `clickCountEnabled` | `false` | Count clicks / 启用点击统计 |
| `clickCount` | `0` | Saved click total / 累计点击次数 |
| `forceTopmost` | `false` | Use the private SkyLight overlay space / 使用私有接口强制置顶 |
| `trailAlwaysVisible` | `true` | Trail on any mouse move; `false` = only while dragging any button / 尾迹始终显示；`false` = 仅按住任意鼠标键拖动时 |
| `rightClickEnabled` | `true` | Spawn the click effect on right-click (button 2) / 右键点击触发效果 |
| `middleClickEnabled` | `true` | Spawn the click effect on middle-click (button 3) / 中键点击触发效果 |
| `clickBrightness` | `1.0` | Click brightness (0–1 adjusts glow only) / 点击效果亮度（0 至 1 只调辉光） |
| `clickDiskOpacity` | `1.0` | Click disk opacity (higher = more opaque) / 点击圆盘不透明度（越高越实） |
| `triangleOpacity` | `1.0` | Triangle particle opacity (higher = more opaque) / 三角粒子不透明度（越高越实） |
| `refreshRate` | `60` | Render refresh rate (30/60/120/240) / 渲染刷新率 |

> **Launch at login** is not persisted in `settings.json` — it's system state (SMAppService / LaunchAgent) toggled by the panel's launch-at-login switch.
>
> **开机自启**不保存在 `settings.json` 里——它是系统状态（SMAppService / LaunchAgent），由面板的开机自启开关控制。
>
> **Lenient parsing** — Missing settings use defaults. Invalid pointer colors and rules are skipped individually. The loader skips unreadable JSON. The first edit backs up a malformed destination file as `*.invalid-<UUID>` before saving atomically.
>
> **解析规则**　缺失字段沿用默认值，错误的光标颜色和应用规则逐条跳过。加载时跳过损坏的 JSON，首次改写前将损坏的文件备份为 `*.invalid-<UUID>`。设置使用原子写入，正常退出前会保存待写改动。
>
> `settings.json` is **git-ignored** (personal tuning stays local); commit changes to `settings.example.json` instead.
>
> `settings.json` 已被 **git 忽略**（个人调参留在本地）；如需提交参数，请改 `settings.example.json`。

## Adding a setting / 新增一个设置项

Every runtime setting touches the same places — keep them in sync:

1. **`FXSettings`** (`Sources/BaClickMac/FXSettings.swift`): add the property, a
   `defaultXxx` constant, wire it in `init()` and `init(from:)`. `CodingKeys`
   is `CaseIterable`, so the "known keys" warning list stays in sync
   automatically — no manual list edit.
2. **Panel control** (`Sources/BaClickMac/SettingsPanel.swift`): bind it via
   `store.binding(\\.field)` (or `clickScaleBinding()` for the unified size
   slider).
3. **Apply it** through `Renderer.applySettings` for visual changes.
   `MouseInput.effect(for:)` decides which events produce effects, and
   `RenderLoop` handles power, fullscreen visibility and frame timing.
4. **L10n** (`Sources/BaClickMac/L10n.swift`): add a `"key": (zh, en)` entry if
   the label is user-facing, plus its Japanese translation in the `ja` table —
   the completeness test fails if a key is missing.
5. **Docs**: `settings.example.json` + this README table.
6. **Tests**: `Tests/main.swift` — assert the new default + (if relevant) the
   persist round-trip.

## How it works / 工作原理

- **Persistent per-screen `NSPanel`s** — each attached display gets a borderless, non-activating overlay panel with `level = .floating`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`, and `ignoresMouseEvents = true`. Per-screen panels avoid macOS/Spaces edge cases where one giant transparent window does not render on every display.
  
  **每屏常驻 `NSPanel`**——每个已连接显示器都有一个无边框、非激活覆盖层，`level = .floating`、`collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`、`ignoresMouseEvents = true`。每屏独立面板可避开 macOS/Spaces 下单个超大透明窗口无法在所有显示器渲染的边缘情况。

- **Manual vsync-synced render loop** — the MTKView's internal display link randomly stalls after Space/fullscreen transitions (the effect appeared "sometimes dead"), so we keep `isPaused = true` and drive `MTKView.draw()` ourselves via a `CADisplayLink` (vsync-synced). Each tick samples the latest movement event for each source. Clicks use their own event coordinates. An App Nap activity (`beginActivity(.userInitiated)`) keeps the background app's driver alive, and a watchdog rebuilds the driver if the tick loop goes silent.
  
  **手动 vsync 同步渲染循环**——MTKView 内部 display link 在 Space/全屏切换后会随机停滞（表现为特效"时有时无"），所以我们保持 `isPaused = true`，用自建 `CADisplayLink`（vsync 同步）驱动 `MTKView.draw()`。每帧分别采样各来源最新的移动事件。点击特效使用点击事件自带的坐标。`beginActivity(.userInitiated)` 防止 App Nap 节流后台应用，看门狗会在 tick 循环沉默时重建它。

- **Idle power saving** — the render loop stops itself as soon as nothing is on screen; clicks / mouse moves / the click-loop wake it. With `showInFullscreen=false`, the overlay hides and rendering fully stops over fullscreen apps.
  
  **闲置省电**——屏幕上没有内容时渲染循环自动停止；点击 / 移动鼠标 / 自动点击循环会唤醒它。`showInFullscreen=false` 时，全屏应用之上会隐藏覆盖层并完全停止渲染。

- **Events** — The global monitor observes mouse input sent to other apps. A local monitor passes BA Click’s own events through unchanged and keeps previews running while the color picker has focus. Local clicks are excluded from click statistics.
  
  **事件**——全局监听器接收发往其他应用的鼠标事件。本地监听器接收发往 BA Click 的事件并原样放行，取色器获得焦点后仍能预览光环和尾迹。应用内点击不计入点击统计。

- **Theme color** — Choose a preset or click **Wheel** to open the macOS color wheel next to the panel. The first preset restores classic blue. The renderer adjusts the disk, ring and shard keyframes relative to the chosen theme in OKLCH, preserving white flashes. The dots preview the first four extra pointers. Assignments follow the cursor across displays. Slots are reclaimed when an app exits or the 512-source cache fills. Turning off automatic colors keeps separate paths.

  **主题色**——点击预设色，或点击右侧的「色轮」按钮，在面板旁打开 macOS 系统色轮。第一枚色块可恢复原版蓝色。圆盘、光环和碎片根据主题色在 OKLCH 色彩空间中调整关键帧，保留初始白色闪光。系统光标使用主题色，其他来源按首次触发特效的顺序分配颜色，右侧圆点预览前四种。光标跨屏时保留颜色。应用退出后回收编号，缓存超过 512 个来源时优先回收最久未使用的编号。关闭自动配色仍会分别绘制各条轨迹。

- **Pointers…** — Open the button beside **Stronger Ring Color**. **Pointer Colors** lets you edit the first four colors, add more, or reset individual colors to follow the theme. **App Rules** lists identified event senders seen while effects were enabled, plus saved rules. **Primary** shares the system trail and color (the default for BetterAndBetter). **Auto** uses the pointer’s order. **Fixed** keeps separate trails and uses the chosen color even with auto-color off. Only overrides are saved by bundle ID. Sources without a bundle ID still use automatic routing.

  **多光标设置…**——入口在「增强光环色彩」右侧。「光标配色」可编辑前四种颜色、添加后续颜色，或单独复原为跟随主题。「应用规则」列出本次启用特效期间识别到的鼠标事件发送方和已保存规则。「主光标」与系统光标共用轨迹和颜色（BetterAndBetter 默认如此）。「自动」按光标出现顺序配色。「固定色」保留独立轨迹，关闭自动配色后仍生效。仅将手动覆盖的规则按应用标识保存。没有应用标识的来源仍自动分配。

- **Multiple pointers** — By default each Quartz source PID and state ID pair has its own trail and shard spacing. To check an automation tool, quit any running copy, run `BA_DEBUG_POINTERS=1 ./run.sh`, then alternate manual and automated movement. Compare the `pid` and `state` fields for motion events. Matching pairs share a trail. A cursor drawn without mouse events cannot be tracked.

  **多光标**——默认按 Quartz 来源 PID 和状态 ID 分别计算尾迹和碎片间距。要验证 Skydive 等自动化工具，先退出正在运行的 BA Click，执行 `BA_DEBUG_POINTERS=1 ./run.sh`，再交替用手和工具移动光标。对比移动事件的 `pid` 和 `state`，任一字段不同就会分开绘制。两项都相同时仍会共用尾迹。纯视觉光标若没有对应的鼠标事件，就无法追踪。

- **Rendering** — offscreen HDR scene (`rgba16Float`) → `MXFinalBloom` pyramid (prefilter → downsample → upsample) → additive composite over the sharp core. Bloom is skipped entirely when nothing is on screen.
  
  **渲染**——离屏 HDR 场景（`rgba16Float`）→ `MXFinalBloom` 金字塔（预过滤 → 降采样 → 升采样）→ 在锐利核心之上做叠加。屏幕无内容时完全跳过辉光。

- **Management panel** — a SwiftUI panel in a **titled, non-activating NSPanel** with a **native Liquid Glass body** (`NSGlassEffectView`, macOS 26+; resolved via `NSClassFromString` so the code still builds against older SDKs). On older systems it falls back to a classic `NSVisualEffectView` (`.menu` material) glass. `titlebarAppearsTransparent` + `fullSizeContentView` keep the native traffic lights and title-bar dragging while the window stays transparent so the glass shows through. Both the settings panel and the system color picker sit below the effect overlay. Clicking the menu bar icon shows a menu (快捷启停特效 / 打开管理面板 / 退出 BA Click). All changes apply to the renderer immediately and persist (debounced) to `settings.json`.
  
  **管理面板**——SwiftUI 面板，放在**带标题栏、非激活 NSPanel** 里，主体为**原生液态玻璃**（`NSGlassEffectView`，macOS 26+；用 `NSClassFromString` 运行时查找，旧 SDK 也能编译）。老系统自动回退经典 `NSVisualEffectView`（`.menu` 材质）玻璃。`titlebarAppearsTransparent` + `fullSizeContentView` 保留原生红绿灯与标题栏拖动，同时窗口透明让玻璃透出。管理面板和系统取色器都位于特效覆盖层下方。点击菜单栏图标弹出菜单（快捷启停特效 / 打开管理面板 / 退出 BA Click）。所有改动即时生效并（防抖）持久化到 `settings.json`。

- **Trail mode** — the "always show trail" toggle (始终显示尾迹) on: trail follows any mouse move. Off: trail only appears while a mouse button is held and dragging (left / right / middle all work).
  
  **尾迹模式**——开启"始终显示尾迹"：尾迹跟随任意鼠标移动；关闭：仅在按住任意鼠标键并拖动时显示尾迹（左键 / 右键 / 中键均可）。
- **Mouse buttons / 鼠标按键** — left, right and middle clicks all spawn the click effect; right/middle are independently toggleable in the panel (`rightClickEnabled` / `middleClickEnabled`).
  
  **鼠标按键**——左键、右键、中键点击都会触发点击特效；右键 / 中键可在面板中独立开关（`rightClickEnabled` / `middleClickEnabled`）。

- **Updates / 更新** — panel's **检查更新 (Check for Updates)** queries the GitHub latest release API and compares versions; **自动检测更新 (Check Automatically)** (on by default) checks once at launch (3s in) and each time the panel opens, throttled to once per 60s and silent on failure — the manual button always checks for real. The status line always shows the running version (e.g. `v1.0.0`) when idle, then "up to date" / "update available" after a check. **立即更新 (Update Now)** downloads the DMG for the running architecture, mounts it, checks the application against the running app’s designated signing requirement, replaces the app bundle via a detached helper (`~/Library/Logs/BA Click/update.log`, rollback on failure) and relaunches. When auto-update isn't possible (raw binary / unwritable location / failure) it opens the GitHub Releases page; Homebrew installs (Caskroom path) get a hint to run `brew upgrade --cask ba-click` instead. The **GitHub 仓库 (GitHub Repo)** button opens the repo home.
  
  **更新**——面板**检查更新**查询 GitHub 最新 release 并与当前版本对比；**自动检测更新**（默认开）在启动 3 秒后和每次打开面板时各检查一次，60 秒节流、失败静默——手动点按钮则始终真实检查。状态栏空闲时常显当前版本号（如 `v1.0.0`），检查后显示 `v1.0.0 已是最新版本` / `发现新版本 vX.Y.Z`。**立即更新**下载对应架构 DMG，挂载后校验新应用是否满足当前应用的指定签名要求，再由独立脚本替换应用包（日志在 `~/Library/Logs/BA Click/update.log`，失败自动回滚）→ 自动重启。无法自动更新（裸二进制 / 目录不可写 / 失败）时跳转 GitHub Releases 页面；Homebrew 安装（Caskroom 路径）则提示改用 `brew upgrade --cask ba-click`；**GitHub 仓库**按钮打开仓库主页。

- **Battery saver / 仅接通电源时启用** — when the toggle is on, all effects pause on battery power and resume the moment AC power returns (IOKit power-source notification). Desktops without a battery count as always plugged in, so the toggle is a no-op there.
  
  **省电**——开关打开后，使用电池时自动暂停全部特效，插回电源立即恢复（IOKit 电源源通知）。没有电池的台式机视为始终接通电源，此开关无副作用。
  
- **GitHub proxies / GitHub 代理** — when the direct connection to `api.github.com` / `github.com` is blocked or fails, the update check and the DMG download fall back to the configured proxies in order (`AppInfo.swift` → `GitHubProxy`). Verified reachable: `gh-proxy.org`, `gh-proxy.com` (API + download), `ghproxy.net`, `ghfast.top` (download only).
  
  **GitHub 代理**——当直连 `api.github.com` / `github.com` 被墙或失败时，检查更新与 DMG 下载会按序回退到配置的代理（`AppInfo.swift` 里的 `GitHubProxy`）。实测可用：`gh-proxy.org`、`gh-proxy.com`（API + 下载）、`ghproxy.net`、`ghfast.top`（仅下载）。

- **Launch at login / 开机自启** — bundled apps register via `SMAppService`, so the entry shows up in System Settings → General → Login Items; registering never launches the app on the spot. The raw binary (run.sh) can't self-register there and falls back to a user LaunchAgent plist, registered dormant (disable → bootstrap → enable). Legacy plist registrations (≤0.2.1) migrate on the next toggle. A `flock` single-instance lock (`~/.ba-click-mac.lock`) makes any double-launch exit immediately.
  
  **开机自启**——捆绑版通过 `SMAppService` 注册，条目出现在 系统设置 → 通用 → 登录项，注册绝不当场启动；裸二进制（run.sh）回退为用户 LaunchAgent plist，以"禁用→注册→启用"方式休眠注册。旧版（≤0.2.1）的 plist 注册在下次切换开关时自动迁移。另有 `flock` 单实例锁（`~/.ba-click-mac.lock`），双开时第二个实例立即退出。

- **Force topmost / 强制置顶** — opt-in (private API): the overlays join a dedicated SkyLight space pinned above the screen-lock level, so the effects render above menus, the Dock, launchers and even the lock screen. Turning it off rebuilds the overlays (windows cannot leave the space otherwise); all calls are guarded and fall back to the normal level.
  
  **强制置顶**——可选功能（私有 API）：把覆盖层窗口移入钉在锁屏层级之上的专属 SkyLight Space，特效显示在菜单、Dock、启动器乃至锁屏之上。关闭时通过重建覆盖层窗口退出该 Space；所有私有调用均有守卫，失败时保持普通层级。

- **GPU-pressure adaptations / GPU 压力自适应** — sampling is never starved: when frames complete slowly (other apps squeezing the GPU), the draw pacer skips every second DRAW, frames whose predecessor is still executing are skipped instead of blocking, and only the glow drops resolution (0.5x → 0.25x native) while the core always renders sharp. Pressure signals and states are visible in the HUD.
  
  **GPU 压力自适应**——采样永远不被饿死：tick 持续超预算时自动隔帧绘制；上一帧未完成时跳帧而非阻塞等待；压力下只有辉光降分辨率（0.5× → 0.25× 原生），核心永远锐利。全部状态可在 HUD 中观察。

## Project layout / 工程结构

```
Sources/BaClickMac/
  main.swift                 App entry, NSApplication + delegate
  AppDelegate.swift          App lifecycle, settings wiring and pointer input
  StatusMenuController.swift Menu bar actions and localized labels
  DisplayObserver.swift      Screen, Space and foreground app notifications
  OverlayManager.swift       Per-display panels, routing and topmost mode
  FullscreenDetector.swift   Frontmost window and display bounds matching
  RenderLoop.swift           Display link, input sampling and per-display draws
  RenderTiming.swift         Stall detection and adaptive glow resolution
  RenderDiagnostics.swift    Optional frame counters and status overlay
  TransparentMTKView.swift   Non-opaque MTKView
  MouseMonitor.swift         Local and global mouse events in screen coordinates
  ScreenGeometry.swift       Global→overlay coordinate conversion + display routing
  ParticleSystem.swift       Click particles + trail simulation
  Renderer.swift             Per-display Metal frame submission and completion
  RenderResources.swift      Pipeline, sampler and texture creation
  ParticleGeometry.swift     CPU vertex generation and palette selection
  ParticlePass.swift         Vertex buffers and particle draw calls
  BloomPass.swift            HDR scene, bloom pyramid and composite
  Shaders.swift              Metal Shader Language source (runtime compiled)
  EffectPalette.swift        Theme keyframes, pointer color order and palette cache
  ThemeControls.swift        Native color picker, presets and pointer color previews
  PointerSettingsView.swift  Pointer palette editor and application rules
  PointerRules.swift         Mouse event senders and app-specific routing
  FXSettings.swift           settings.json loading / defaults (lenient decode)
  PowerMonitor.swift         AC/battery detection + power-state notifications
  SingleInstance.swift       flock-based single-instance guard
  DrawPacer.swift            Adaptive draw pacing (GPU contention → skip draws)
  SkyLightSpace.swift        Private-framework interop for force-topmost mode
  BAEffectData.swift         Unity keyframes / game-derived values
  DebugLog.swift             stderr logging + bail() helper
  ResourceLocator.swift      Shared bundled-resource lookup
  SettingsStore.swift        ObservableObject settings store + launch-at-login
  SettingsPanel.swift        SwiftUI management panel + non-activating NSPanel
  UpdateManager.swift        GitHub update check + self-update (helper script)
  AppInfo.swift              App version + GitHub links
  L10n.swift                 Chinese/English/Japanese strings + language override
Resources/
  Version.txt                Default build version
  AppIcon.icns               macOS app icon (used by the .app bundle)
  icon.png                   App icon bitmap (Dock icon for the raw binary)
  bar_icon_22/44.png         Menu bar icon (1x / 2x template)
  circle/ring/trail/triangle  Game-derived effect textures
  dmg-background.jpg         DMG installer background (generated, committed)
icons/
  icon.icon / bar_icon.svg    Icon sources (Icon Composer package / menu bar SVG)
tools/
  svg2png.sh / svg2png.swift SVG → PNG converter (menu bar icon regeneration)
  build-icon.sh              Regenerate icon.png + AppIcon.icns from icons/icon.icon
  update-homebrew-tap.sh     Update the Homebrew cask after release
  make-dmg-background.sh     Regenerate the DMG background (from ../room_night.png)
Tests/
  main.swift                 Unit tests: BAEval / ParticleSystem / FXSettings / L10n /
                             UpdateManager / SingleInstance
  RenderingTests.swift       Screen routing, fullscreen, frame timing and geometry
.github/workflows/build.yml  CI: build + unit tests on macOS
build.sh                     Build binary, --app for the .app bundle, --release for DMGs
build-app.sh                 Wrapper for ./build.sh --app
run.sh                       Rebuild changed sources and run the binary
test.sh                      Build & run the unit tests
settings.example.json        Template for optional runtime tuning
```

## Permissions / 权限

Global mouse observation via `NSEvent.addGlobalMonitorForEvents` is generally allowed on macOS — no special permission needed. (A future `CGEventTap` would require Accessibility.)

通过 `NSEvent.addGlobalMonitorForEvents` 的全局鼠标监听在 macOS 上一般无需额外权限。（未来若改用 `CGEventTap` 则需要"辅助功能"权限。）

## Troubleshooting / 排障

- **Effect appears randomly**: this used to be the MTKView display link stalling after Space/fullscreen transitions — now fixed by the manual vsync render loop. If it ever looks dead again, the watchdog rebuilds a silent tick loop on its own; the HUD's `tick/s` / `drawAge` show whether it recovered.
  
  **特效随机消失或时有时无**：这曾是 MTKView display link 在 Space/全屏切换后停滞所致——现已通过手动 vsync 渲染循环修复。若再次看起来"死了"，看门狗会重建沉默的 tick 循环；HUD 的 `tick/s` 与 `drawAge` 能显示它是否恢复。

- **App exits immediately with a `FATAL:` message**: Metal device / shader compile / texture load failed — run from a terminal to see the exact reason (resources must exist in `Resources/` with the expected sizes).
  
  **启动即退出并打印 `FATAL:`**：Metal 设备 / Shader 编译 / 纹理加载失败——请从终端运行查看具体原因（`Resources/` 下资源必须存在且尺寸匹配）。

- **No click response at all**: check the main effects switch and the AC power setting. Try a left click in the color picker and another in a different app to test both event monitors.
  
  **点击完全无反应**：检查特效总开关和仅接通电源时启用的设置。可在取色器和其他应用中分别左击，检查两种事件监听是否都能触发特效。

- **HUD shows nothing**: it is off by default — run with `BA_SHOW_HUD=1`.
  
  **HUD 不显示**：默认关闭——用 `BA_SHOW_HUD=1` 运行。

- **Settings not applied**: the file is read at launch — if you edited it while the app was running, restart; for live tuning use the panel. Watch stderr for `[settings] WARNING:` (invalid JSON → defaults; unknown key → ignored).
  
  **设置没生效**：配置文件在启动时读取——应用运行中改文件需重启生效；实时调参请用面板。留意 stderr 的 `[settings] WARNING:`（JSON 非法 → 回退默认值；未知键 → 忽略）。

## Notes / 备注

- The overlay never steals focus; clicks pass through to the apps below.
  
  覆盖层从不抢占焦点；点击穿透到下层应用。

- Coordinates are in AppKit screen points, scaled by screen height (mirroring the web project's 1080p reference).
  
  坐标基于 AppKit 屏幕点，按屏幕高度缩放（对齐网页版的 1080p 参考高度）。

- A from-scratch native implementation; visual parameters are ported from the `ba-click-fx` web project's unpacked Unity data.
  
  原生从零实现；视觉参数移植自 `ba-click-fx` 网页项目解包出的 Unity 数据。
