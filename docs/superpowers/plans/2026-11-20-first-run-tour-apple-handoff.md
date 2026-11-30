# 首次使用引导：交给 Mac 那边（iPhone / iPad、Apple TV、Mac 的 Qt 版）

日期：2026-11-20（Asia/Shanghai）；2026-11-22 更新：播放器几步加了实拍配图，修正了评论区很高时的气泡位置。

## 1. 分支和基线

| 项 | 内容 |
| --- | --- |
| 分支 | `claude/first-run-tour`，在 Windows 电脑上提交，还没推送 |
| 基线 | `origin/main` 的 `eacd1b4`（3.0.0 之后） |
| 设计文档 | [docs/superpowers/specs/2026-11-20-first-run-tour-design.md](../specs/2026-11-20-first-run-tour-design.md)，步骤和文案以它为准 |
| 版本号 | 没有改动 |

## 2. 已经做好的部分（所有平台共用）

| 文件 | 作用 |
| --- | --- |
| `native/onboardingTour.js` | 引导本身：遮罩只亮出讲解的部分，旁边是气泡（粗体标题、两三行说明、「2 / 14」、上一步／下一步、右上角 ×）。不依赖第三方库，离线可用，跟随深浅色 |
| `native/nativeshell.js` | 「客户端 → 客户端设置」加「重新打开引导」（只在加载了引导脚本时出现）；`tigerestClientMenuBack()` 先交给引导 |
| `native/inputPlugin.js` | 引导打开时，遥控器、手柄和 CEC 的按键先交给引导 |
| `resources/settings/settings_description.json` | 隐藏设置 `main.onboardingTour`，默认空字符串 |
| `src/settings/SettingsComponent.cpp`、`src/system/SystemComponent.cpp` | Qt 版判断新老用户，注入脚本，并用 `jmpInfo.tourArtPath` 给出配图路径（Mac 的 Qt 版自动带上） |
| `native/tour-art/*.webp` | 播放器、专业模式、补帧三步的实拍配图，只在桌面显示。和 `native/` 下其他文件一起进 qrc；Android 的资源同步不带这个目录 |
| `dev/windows/tour-art/` | 重做配图的脚本：`compose.py clip` 做演示片，`capture.cjs` 在隔离配置的真实客户端里截图，`compose.py` 合成 WebP |
| `android/.../SettingsStore.kt`、`WebHost.kt` | Android 判断新老用户，并注入脚本 |
| `tests/test_onboarding_tour_ui.cjs` | CTest `test_onboarding_tour_webengine`；`TIGEREST_ANDROID_FIXTURE=1` 时也能在 Android 夹具上跑（跳过 Qt 才有的第 1 部分，不检查配图） |

`main.onboardingTour` 的取值，各平台必须一致：

| 值 | 含义 |
| --- | --- |
| `new` | 新装或新建配置档：进首页自动开始，**不能跳过**（没有 ×，第一张卡只有「开始」，Esc／返回键退回上一步） |
| `upgrade` | 从旧版本升级：自动开始，可以跳过 |
| 空字符串 | 平台没判断出来，按 `upgrade` 处理 |
| `replay` | 用户点了「重新打开引导」：可以跳过 |
| `done` / `skipped` | 走完／跳过，不再自动出现 |
| `off` | 测试用，永不自动出现，「重新打开引导」照常能用 |

中途被打断（开始播放、离开首页或作品页）时不写状态，下次回到首页重新开始；新用户中断后仍然不能跳过。

## 3. Mac 的 Qt 版：只需编译和验证

代码和 Windows 是同一份，不用改。Mac 上的区别由脚本自己判断：

- 第 9 步快捷键写成 ⌘, 和 ⌘O；
- 补帧一步叫「补帧」，`api.player.mpvDiagnostics()` 返回 `rife` 或 `native` 时才出现，不提 RTX 和 VFG。

要做的：

1. 编译后跑 `test_onboarding_tour_webengine` 和整套 CTest。测试夹具默认写入 `off`，其他测试不会被引导挡住。
2. 用隔离配置档连真实服务器走一遍，逐步截图。
3. 核对两处文案：
   - 专业模式那步写的是「播放时按 F2」。Mac 键盘可能要按 fn+F2，需要的话改成「fn+F2」或只写面板图标。
   - 「窗口与全屏」一步亮出的是首页左上的窗口按钮。
4. 核对配图。播放器和专业模式两步显示 Windows 上截的图，控制栏和专业模式两边是同一份代码。补帧一步在 Mac 上不配图。
   - **能载入：** `test_onboarding_tour_webengine` 在夹具里按 Windows 环境走，会检查三张图都从 qrc 载入。
   - **和 Mac 一致：** 在真实客户端里对照 Mac 的控制栏按钮，看序号指的位置对不对。
   - **不一致时：** 要么在 Mac 上重截，要么在 `ART` 里去掉那一步的图，改回纯文字。`capture.cjs` 现在只支持 Windows，因为它通过 Windows 命名管道连 mpv 的 IPC。

## 4. iPhone / iPad：四处小改

### 4.1 同步清单

`apple/tools/sync_resources.py` 的 `SCRIPTS` 在 `homeMotion` 后面加 `onboardingTour`。顺序和桌面、Android 保持一致：homeMotion → onboardingTour → embycompat。

`native/tour-art` 不用同步：iPhone/iPad 按触屏处理，播放器一步讲手势，不放图，也没有专业模式一步。以后哪一步要在 iOS 上放图，`sync_resources.py` 要像 `native/home-art` 一样把它拷进去。脚本默认从 `scriptPath + '/tour-art'` 读图，也可以由 `jmpInfo.tourArtPath` 指定。

### 4.2 `apple/App/SettingsStore.swift`

**这一处必须和 4.1 同一次提交。** 现在 `values` 已经带着描述文件里这个隐藏项的默认值（空字符串），`WebHost` 又把 `values` 原样交给 `jmpInfo.settings`。如果只同步了脚本而没改这里：

- 引导会按升级用户自动开始；
- 结束时写 `done` 会被 `set` 以 `invalidSetting` 拒绝；
- 结果是每次启动都会再弹一次。

要改两处：

1. `supported["main"]` 加 `"onboardingTour"`。
2. 在 `init` 里恢复完已保存的值之后，判断新老用户。第 107 行的 `saved` 是在 shaderPreset 迁移写文件之前读的，所以 `saved == nil` 就是新装或新配置档：

   ```swift
   // The first-run usage tour cannot be skipped on a new install or profile;
   // settings an earlier version saved belong to an upgraded user.
   if saved?["main"]?["onboardingTour"] == nil {
       values["main"]?["onboardingTour"] = .string(saved == nil ? "new" : "upgrade")
       try JSONEncoder().encode(values).write(to: file, options: .atomic)
   }
   ```

   这段要放在 shaderPreset 迁移那段的后面，或者和那次写文件合并，保证迁移写文件不会把 `saved == nil` 的判断提前改掉。

### 4.3 测试开关

`--ui-testing` 下默认把这个值设成 `off`，用启动参数覆盖：

```swift
// UI tests keep the usage tour off unless one asks for it (-TigerestOnboardingTour new).
if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
    values["main"]?["onboardingTour"] = .string(UserDefaults.standard.string(forKey: "TigerestOnboardingTour") ?? "off")
}
```

这样现有的 `WebHostTests` 不用改。新的引导测试传 `-TigerestOnboardingTour new` 或 `upgrade`，写法和现有的 `-TigerestPlaybackGesturesSeen YES` 一样。

### 4.4 真机核对

脚本靠 `window.tigerestIPadApi` 或 `api.system.isIPad` 认出 iOS，按触屏处理：

- 欢迎卡写「随时可以点 × 退出」；
- 客户端菜单一步多写「下载与离线媒体」；
- 播放器一步只讲手势。

要核对的几处：

1. **手势文案。** 现在写的是：「第一次播放时会先教你手势：双击暂停，横着滑快进快退，左右两侧上下滑调亮度和音量，长按画面临时两倍速。」对照 `PlayerView.swift` 的「播放手势」说明（左侧亮度、右侧音量、长按 2×），目前一致。如果想提播放器里的「手势教程」按钮，就在 `buildSteps()` 的 iOS 分支加一句。
2. **补帧一步。** 只看 `jmpInfo.capabilities.rife`，也就是只有 `RIFE_NATIVE` 的构建才出现。只有 Apple 原生补帧（`NATIVE_VTFI`）的构建如果也要这一步，有两处要改：
   - `WebHost` 的 capabilities 加一个标志，比如 `nativeInterpolation`；
   - `environment()` 里 iOS 那行改成 `caps.rife || caps.nativeInterpolation`。
3. **返回手势。** iPhone/iPad 左边缘右滑走的是 `WebHost.backScript`，它先调 `tigerestClientMenuBack()`，引导已经接在那里。效果：
   - 升级用户和重新打开的引导：关闭引导；
   - 新用户：退回上一步。
4. **位置。** iPhone 竖屏宽度小于 600px，气泡贴在屏幕上方或下方，并让开 `--tgs-safe-*` 留出的安全区；iPad 横屏时气泡放在目标旁边。两种都要截图确认。顶栏把「一起看」收进「⋯」时，说明会改成「在顶栏「⋯」里的「一起看」输入」。
5. **测试。** 新建一个 UI 测试，用 `-TigerestOnboardingTour new` 启动，然后检查：
   - 走完全部步骤；
   - 关掉 App 再打开不再出现；
   - 用 `upgrade` 启动时可以按 × 跳过。

## 5. Apple TV：原生 SwiftUI 引导

Apple TV 没有网页，要用 SwiftUI 另写一个外观相同的引导。步骤见设计文档第六节「Apple TV」，共 8 步。下面是实现要点。

### 5.1 外观

和网页版一致，只用深色：

| 部分 | 颜色 |
| --- | --- |
| 遮罩 | `rgba(6,7,10,.66)` |
| 气泡底色 | `rgba(24,23,21,.98)` |
| 气泡边框 | `rgba(239,195,110,.32)` |
| 标题文字 | `#f1ece3` |
| 说明文字 | `#d6cfc2` |
| 计数 | `#a39b8d` |
| 主按钮 | 底色 `#efc36e`，文字 `#1d1912` |
| 亮出区域的描边 | `#efc36e` |

亮出区域用 `anchorPreference` 收集目标的 bounds，在遮罩上挖洞。目标按下面的 `accessibilityIdentifier` 找。

### 5.2 状态

存在 `UserDefaults` 的 `tv.onboardingTour`，取值同第 2 节。

- **新老用户：** 这个版本第一次启动时，满足任一条件就记 `upgrade`，否则记 `new`：
  - `TVSessionStore` 里有登录记录；
  - 已经存在 `tv.home.displayOrder`、`tv.library.sort` 或 `tv.qualityPreset`。
- **测试：** `--tv-fixture` 下默认 `off`，`-TigerestOnboardingTour <值>` 可以覆盖。和 `tv.home.displayOrder` 一样，`fixtureMode` 时只存在内存里，不写进 `UserDefaults.standard`。

### 5.3 何时开始

登录后回到首页、媒体库加载完、焦点稳定约 1 秒时开始。

开始播放或跳到别的页面时，引导结束但不写状态，下次回到首页重新开始。

### 5.4 遥控器

| 按键 | 作用 |
| --- | --- |
| 左右（`onMoveCommand`） | 切换步骤 |
| 触控板按下 | 按下聚焦的按钮 |
| Menu／返回（`onExitCommand`） | 升级用户和重新打开的引导：关闭，记 `skipped`；新用户：退回上一步，第一步什么也不做 |

新用户的第一张卡只有「开始」。其他情况第一张卡是「跳过／开始」。tvOS 上 × 不好聚焦，可以不做，用「跳过」和 Menu 键代替。

### 5.5 各步的目标

| # | 目标 | 说明 |
| --- | --- | --- |
| 2 | 顶栏：「服务器」「播放设置」`tv.quality`、「刷新」`tv.refresh`、「退出登录」`tv.logout` | 「服务器」按钮（`TVRootView.swift` 第 72 行）现在没有标识，做的时候补一个 `tv.servers`。亮出整行按钮的合并范围 |
| 3 | 媒体库一列 `tv.library.<id>` | 合并所有媒体库按钮的范围 |
| 4 | `tv.home.hero` | |
| 5 | `tv.home.order` 和 `tv.home.more` | |
| 8 | `tv.quality` | |

第 1、6、7 步居中，不亮出任何东西。哪个目标不存在（比如没有作品时没有 `tv.home.hero`），就跳过那一步并重算总步数。

### 5.6 重看入口

在「播放设置」（`TVPlaybackSettings`）底部加「重新打开引导」：

1. 写 `replay`；
2. 关闭设置，回到首页开始。

### 5.7 测试

在 `TVUITests` 里用 `XCUIRemote` 写两个测试：

- **新用户：** 用 `-TigerestOnboardingTour new` 启动，走完 8 步；检查计数、Menu 退回上一步；重启后不再出现。
- **升级用户：** 用 `upgrade` 启动，按 Menu 关闭，检查状态是 `skipped`。

## 6. 这台电脑上的测试情况

截至 2026-11-22：

- **Windows 夹具：** `test_onboarding_tour_webengine` 通过，整套 CTest 131 项全部通过。这些都跑在夹具页面上，不连真实服务器。
- **Windows 真实客户端：** 用隔离配置档连真实服务器，测试账号由用户本人登录。
  - 14 步都出现了，新用户的引导自动开始。
  - 新用户按 Esc 退回上一步；点「完成」后记为 `done`。
  - 在非首页点「重新打开引导」，会先回到首页再开始，卡片上有「跳过」和 ×。
  - 重新打开的引导按 Esc 记为 `skipped`，刷新后不再出现。
  - 播放器、专业模式、补帧三步的配图都能载入，序号位置正确。
  - 走查时发现评论区被气泡挡住，修正后重走确认。
  - 浅色主题只在夹具里看过。真实服务器要改账号的显示设置才能切到浅色，这次没改。
- **配图脚本：**
  - `compose.py` 用同一批截图，能逐字节重现提交的三张图。
  - 用 `capture.cjs` 重新截图后，版面和提交的图一致；只有画面和统计数字不同，因为截到的帧和时刻不一样。
- **Android：**
  - 编译、166 个单元测试（2 个跳过）和 lint 在 2026-11-20 通过。
  - 之后只改了共用脚本：`test_android_shared_scripts.cjs` 通过，APK 没有重新编译。
  - 测试手机没连上，真机走查还没做。

## 7. Mac 那边的完成情况（2026-11-30）

第 4、5 节已经做完，在分支 `claude/apple-3.1.1` 上（接在 3.1.1 的 Windows 提交和 Mac 的三个快捷键提交之后）。下面只写和上面的建议不一样的地方、顺带改掉的问题和测试结果。

### 7.1 iPhone / iPad

| 项 | 做法 |
| --- | --- |
| 4.1 同步清单 | 照做：homeMotion → onboardingTour → embycompat |
| 4.2 新老用户 | 规则放进 `AppleCore` 的 `OnboardingTourProgress.decide`，`SettingsStore.swift` 只调用它。**按 `settings.json` 是否存在判断**，不按能否解码：文件读不出来的老用户不会被当成新用户。和 shaderPreset 的迁移合成一次写文件 |
| 4.3 测试开关 | `-TigerestOnboardingTour <值>` **只代替还没存过值的配置档的判断**，不是每次启动都覆盖。这样保留配置档重启后读到的是上一次存下的 `done`，才能测「不再出现」。不带参数是 `off`；`auto` 表示按正式规则判断 |
| 4.4 手势文案 | 和 `PlayerView.swift` 的「播放手势」一致。iOS 多一句「想再看一遍，点播放器右上角的手势图标。」 |
| 4.4 补帧一步 | `WebHost` 的 capabilities 加了 `nativeInterpolation`，脚本里 iOS 那行改成 `caps.rife \|\| caps.nativeInterpolation` |
| 4.4 返回手势、位置、测试 | 都做了，见 7.4 |

顺带改掉的两处：

- **设置页一打开就弹键盘（`native/nativeshell.js`，只影响 iPhone/iPad）。** 设置页打开时会聚焦搜索框，iPhone 上屏幕键盘随即弹出，盖住下半页，「重新打开引导」那一排按钮要先收起键盘才看得到。现在 `window.tigerestIPadApi` 存在时把焦点放在对话框本身，不聚焦搜索框；Shift+Tab 从对话框本身出发时也留在设置页里。桌面和 Android 走原来的分支。**Android 没有改也没有测**，如果手机上同样弹键盘，可以照这个改。
- **「恢复本页默认值」会让引导再弹一次，还会清掉服务器（`apple/App/SettingsStore.swift`）。** iOS 的 `reset` 原来把整节换成默认值，隐藏项也一起清空：`onboardingTour` 变回空字符串（脚本当成升级用户，引导重新开始），`userWebClient`、`knownServers` 也没了。现在隐藏项保留，和 Qt 版的 `resetValues(true)` 一致。**Android 的 `SettingsStore.kt` 的 `reset` 是同样的写法（按 `supported` 逐项恢复，包括这三项），请 PC 那边核实。**

### 7.2 Apple TV

| 文件 | 内容 |
| --- | --- |
| `apple/Core/Sources/AppleCore/OnboardingTour.swift` | `TVTour`：8 步的文案、哪一步亮什么、缺目标时跳过并重算总数、遥控器各键做什么。纯逻辑 |
| `apple/TV/TVTourStore.swift` | `tv.onboardingTour` 的存取和新老用户判断 |
| `apple/TV/TVTourView.swift` | 界面：遮罩挖洞、金色描边、气泡和指向亮区的小箭头，颜色用 5.1 的表 |
| `TVRootView.swift`、`TVHomeView.swift`、`TVQualitySettings.swift`、`TVAppModel.swift` | 报告各部分的位置、开始和打断的条件、「重新打开引导」、回首页的 `goHome()` |

和第 5 节不一样的地方：

- **盖在首页上的方式。** 没有用 `overlayPreferenceValue` 在同一棵视图里盖一层，而是一层透明的全屏覆盖（`fullScreenCover` 加 `presentationBackground(.clear)`）。同一棵视图里盖一层挡不住焦点，遥控器会移到底下的按钮上；要挡住只能把首页设成 disabled，亮出的按钮就成了灰的。各部分的位置用屏幕坐标报给根视图，再传进覆盖层。
- **卡片上只有一个能聚焦的东西。** 两个按钮并排时，系统会把左右键用来在两个按钮之间移动，没法再切换步骤。所以卡片里只有一个看不见的焦点宿主，哪个按钮「聚焦」由引导自己记：左右切换步骤，上下在按钮之间移动，按下触控板按当前那个（默认「下一步」）。
- **欢迎卡的文案。** 能跳过时写「返回键随时退出，以后在「播放设置」里可以重新打开。」，比设计文档多了后半句。
- **什么时候开始。** 首页空闲并且焦点 1 秒没动才开始；首页的排序对话框开着、播放器或「播放提示」在屏幕上时不开始。
- **夹具的进度。** 存在夹具自己的一份偏好里，不碰正式的偏好；每次启动清空，带 `--tv-fixture-keep-tour` 时保留，用来测重启后不再出现。
- **`tv.servers` 标识已经有了**，没有再补。

### 7.3 共用文件的改动（请在 Windows 上重新编译并跑 CTest）

- `native/onboardingTour.js`：只动了 `platform === 'ios'` 的两处（补帧的判断、播放器一步的文案）。
- `native/nativeshell.js`：设置页打开时的聚焦和 Shift+Tab，见 7.1。
- `resources/`、`src/`、`android/` 没有改。

### 7.4 测试结果（2026-11-30，Xcode 27.2 beta，模拟器）

| 范围 | 结果 |
| --- | --- |
| `AppleCore`（`swift test`） | 全部通过，其中引导 7 项 |
| Apple TV 模型和进度（`run_tv_home_model_tests.py`） | 42 项通过，其中引导进度 4 项、`goHome` 1 项 |
| iPhone 18 Pro 模拟器，`OnboardingTourTests` | 4 项通过：新配置档走完 12 步、不能跳过、右滑退回上一步、重启后不再出现；升级配置档用 ×、「跳过」、右滑退出，恢复默认值后不重弹，从客户端设置重新打开时不弹键盘；不带参数时关闭；`auto` 判断为新用户 |
| iPad Pro 11 寸模拟器，`OnboardingTourTests` | 同样 4 项通过，新配置档一项横屏跑 |
| Apple TV 4K 模拟器，`TVOnboardingTourTests` | 3 项通过：新用户 8 步、返回键退回上一步、上下选按钮、重启后不再出现；升级用户返回键退出、从作品墙进「播放设置」重新打开并跳过；夹具默认关闭 |
| Apple TV 全部界面测试 | 13 项里 11 项通过，2 项要真实服务器所以跳过 |
| Mac 的 Qt 版 CTest（串行 104 项） | 103 项通过，失败的是已知的 `test_mpvconf_editor_webengine`；`test_onboarding_tour_webengine` 通过 |

截图逐张看过：iPhone 竖屏的气泡贴在屏幕上方或下方并让开安全区；iPad 竖屏和横屏的气泡在目标旁边；Apple TV 的亮区、描边和气泡位置对得上。

走查中发现并改掉的两个问题：

- **Apple TV 的气泡没有画出来。** 第一版用 preference 量气泡大小，量不到，气泡一直是透明的；无障碍元素都在，所以只查元素的测试全部通过，是看截图才发现的。改用 `onGeometryChange`，并让测试从截图里取色：主按钮必须是金色，「顶栏」一步的按钮必须比被遮住时亮。把气泡故意隐藏后这项测试会失败。
- **iPhone 上点不到「重新打开引导」。** 就是 7.1 的弹键盘问题。

### 7.5 还没做的

- **真实服务器和真机。** 以上都在模拟器和夹具页上跑。连真实服务器、在真的 iPhone、iPad、Apple TV 上走一遍还没做，要用户本人登录。
- **iPad 模拟器上的 `WebHostTests`（2026-12-01 更正）。** 当时记的「原有 8 项失败」多数是夹具片段用错了：`fixture_server.py --media` 给的是 45 秒的 Apple TV 片段，手势那几项按 12 秒的片段检查。换成 12 秒的片段后，iPad 上整套 27 项里 22 项通过、2 项按设计跳过、3 项不通过：离线下载要写钥匙串，未签名的模拟器构建写不了，本机临时签名重跑通过；「播放中的选集菜单」和「连接卡片上切换服务器」在整套测试里不通过，单独运行通过（后一项每次整套运行都这样，撤掉引导的改动也一样）。
- **Apple TV 新用户的第一张卡吞掉返回键。** 按设计，新用户在第一张卡上按返回键没有反应，也退不出应用（长按电视键仍然可以）。如果以后上架 App Store，这一点可能被审核提出。
- **Apple TV 引导被打断后重来**（引导中途开始播放或离开首页）只有代码，没有测试：引导开着时遥控器被它接住，测试里触发不了。
- **发布。** iPhone/iPad 和 Apple TV 的安装包没有重打，版本号没有动。
