# 番剧海报墙（3.3.0）：交给 Mac 那边（Mac 的 Qt 版、iPhone／iPad、Apple TV）

日期：2026-12-09（Asia/Shanghai）

设计在 [番剧海报墙、筛选与新番时间表](../specs/2026-12-04-anime-wall-design.md)，后端接口在 [番剧资料服务：给后端的提议](../../backend-anime-metadata.md)，先看这两份。这里只写分工、先后顺序和 Mac 那边要做的事。

用户 2026-12-09：「mac那边我remote control也开好了，可以让apple侧也一起推进，你来主控（windows和安卓你来做）」。PC 这边做 Windows、Android 和四个平台共用的网页脚本，并负责合并；Mac 那边做 Apple 侧。

## 1. 分支和分工

- 基线是 `claude/3.3.0`（从 v3.2.2 开出，PC 这边推送）。Mac 那边从它开 `claude/3.3.0-apple`，在上面提交和推送；PC 这边把它合回 `claude/3.3.0`，和媒体库搜索那次一样。PC 这边每推一批共用脚本会通知，Mac 那边把 `claude/3.3.0` 合进自己的分支。
- **PC 这边改：** `native/`、`resources/settings/settings_description.json`、`src/`、`android/`、`tests/` 下的 JS 测试，以及 `apple/` 里两处一行的清单：`apple/tools/sync_resources.py` 的 `SCRIPTS`、`apple/App/SettingsStore.swift` 的可见清单。
- **Mac 那边改：** `apple/` 下其余所有东西，以及这份文档的第 7 节。
- 共用脚本在 Apple 平台上有问题时，照上次拼音键盘那样处理：在第 7 节写清现象和复现办法，由 PC 这边改；着急的话经用户同意后 Mac 那边改，并在第 7 节写明改了什么。

## 2. 现在有什么（2026-12-09）

只有设计，**客户端和后端都还没有做**：

- 设计文档第二节的补测和第十五节，是拿真实片库做演示时量到的数和由此改的规则；第七节第 8 点是界面样式、悬浮效果和进场动画（用户在演示里看过）。
- 演示没有进仓库（里面有用户片库的数据）。它验证过的算法会搬进 `native/animeIndex.js`。
- 后端的接口只是提议，谁来做、什么时候上线还没定。客户端要按设计第十节做：后端没有回答时只用 Emby 的数据，照样能用。

## 3. PC 这边接下来的顺序

每一步推到 `claude/3.3.0` 以后在这里打勾并通知 Mac 那边。

1. [ ] `native/animeIndex.js` 的计算部分，不碰网络和存储：把 Emby 的列表拼成片库记录（合并重复条目、日期加 12 小时）、每季的统计、卡片、筛选和计数、排序和按季度分组、时间表分组、合并后端资料。连同 `tests/test_anime_index.js` 和一份由它算出的对照数据（给 Swift 逐条比对用）。
2. [ ] 索引的读取和存储：IndexedDB、分三步的首次读取、只读变化、每个人的状态、后端资料的缓存、退出登录和关掉设置时删除。
3. [ ] `native/animeWall.js`（海报墙和时间表页面）、三份脚本清单、两个设置项。
4. [ ] Windows 和 Android 上的验证。

## 4. Mac 那边现在就能做的

这些只依赖两份设计文档，不用等第 3 节。都在 Apple TV 上，因为它不加载网页脚本：

- **Emby 的读取**（`EmbyClient`）：设计第六节列的几种请求——剧和电影的索引字段、季、单集（整份和只读变化，`MinDateLastSaved` 往前留 10 分钟）、不在列表里的 `SeriesId` 用 `Ids=` 每批 40 个取 TMDB 编号、每个人的观看状态和看过的单集。参数和量到的大小、耗时在第二节补测和第六节。
- **索引放在哪：** `Caches/TigerestTV/` 下按「服务器地址 + 用户」的 SHA-256 分目录，退出登录和忘记服务器时删除，只对确认是 Emby 的服务器启用（设计第九节第 2 点）。
- **后端的请求：** `POST …/community/v1/anime/works` 和 `GET …/community/v1/anime/schedule`，格式在后端提议第五节。后端还没有，先照文档里的例子造数据测；失败、超时、429 时什么都不显示，不重试到影响界面。
- **界面骨架**（SwiftUI）：卡片、选中时的资料条、左边的筛选栏、海报和列表两种视图、新番时间表的七列（设计第七、八节和第九节第 2 点）。先接一份假的模型，字段名等 `native/animeIndex.js` 推上来以后以它为准。
- **两个设置项**放进 Apple TV 的设置页（设计第十二节）。
- 焦点效果优先用系统的（浮起加随手指倾斜），不照搬网页版跟着鼠标倾斜的做法（设计第七节第 8 点）。

**先不要做的：** 把设计文档里的规则直接写成 Swift 算法（季度、放送状态、在追／有新集／搁置、筛选计数、合并重复条目）。这些以 `native/animeIndex.js` 为准，等第 3 节第 1 步的脚本和对照数据推上来再移植，两边结果必须逐条一致；照文字各写一遍一定会有出入。

## 5. 等共用脚本推上来以后

- **Apple TV：** 把计算部分移植到 `apple/Core/Sources/AppleCore/`，用对照数据逐条比对（做法照媒体库搜索的 `library_search_cases.cjs`）；搜索用已有的 `TitleIndex` 加别名。
- **Mac 的 Qt 版：** 代码和 Windows 同一份。编译，跑 `test_anime_index` 和整套 CTest，再连一台 Emby 走一遍入口、筛选、时间表、「原版视图」、两个设置项、退出登录后本机记录被删。
- **iPhone／iPad：** 重新生成工程，确认 `manifest.json` 里有两个新脚本；模拟器上走一遍。要特别看的：WKWebView 里新的 IndexedDB 库（`tigerest-anime-index`）杀掉应用重开后还在；窄屏两到三列、筛选从底部拉出、时间表按天左右滑；触摸屏上没有悬停效果，点一下出资料条；进场动画期间能点能滚。

## 6. 首页的「继续观看」（同一个版本，和海报墙无关）

用户 2026-12-09 加的：首页左侧最后那一项「收藏」改成可以选，默认变成「继续观看」，汇总所有媒体夹里看了一部分的作品。规则在设计文档第十六节。

- **PC 这边已经做了**（2026-12-09）：`native/homeData.js`（`summaryEntry()`、`load()` 里 `kind === 'continue'` 的分支、`history()` 的 `counts`、`arrange()` 里两种编号当同一项）、`native/homeGallery.js`、`native/homeMotion.js`、`native/nativeshell.js`（设置页的媒体夹列表跟着选项变）、`native/onboardingTour.js`（引导里按当前名字称呼这一项）、设置项 `home.summaryEntry`（`continue`／`favorites`，默认 `continue`，显示名「汇总栏目」）、Android 和 `apple/App/SettingsStore.swift` 的清单。测试在 `tests/test_home_continue.js`（8 项），另外改了 `test_home_data.js`、`test_home_orders.js`、`test_home_gallery_ui.cjs`、`test_settings_ui.cjs`。验证到哪一步：Node 单元测试通过；两个界面测试在 Edge 里用仓库里的脚本跑通过；**还没有重新编译客户端，没有在真实客户端和真实服务器上看过。**Mac 的 Qt 版和 iPhone／iPad 跟着共用脚本就有了，验证时看一眼：默认是继续观看、设置里能改回收藏、改完首页跟着变、「首页媒体夹」里这一项的位置和勾选不丢。
- **Apple TV 要自己做：** `EmbyHomeData.swift` 里现在是固定加一项 `favorites`，照 PC 推上来的 `homeData.js` 改成按设置出「继续观看」或「收藏」，`TVHomeView.swift`、`TVAppModel.swift` 里按 `kind == "favorites"` 判断的几处跟着改，设置页加这一项，引导里提到「收藏」的地方按当前名字写。筛选和排序的结果要和 `homeData.js` 一致，`tests/test_home_continue.js` 里的用例可以原样搬到 Swift 测试。

## 7. Mac 那边做了什么

（Mac 那边填。和上次一样，每一项写明是在什么上面验证的：夹具、模拟器、用户自己的服务器、真机；没验证的单独列出来。）

## 8. 版本和文档

版本号、CHANGELOG、发布说明和 Wiki 都还没有动，发版时由 PC 这边统一写。
