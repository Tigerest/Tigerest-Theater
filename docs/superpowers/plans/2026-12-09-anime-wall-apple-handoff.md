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

1. [x] `native/animeIndex.js` 的计算部分，不碰网络和存储：把 Emby 的列表拼成片库记录（合并重复条目、日期加 12 小时）、每季的统计、卡片、筛选和计数、排序和按季度分组、卡片上的文字、时间表、合并后端资料。连同 `tests/test_anime_index.js`（18 项，CTest 里叫 `test_anime_index`）和对照数据。**2026-12-09 完成。** 验证到哪一步：和演示的算法在真实片库快照上逐项对照没有差异（731 部剧、194 部电影、14 部真人剧，有后端资料和只有 Emby 各一遍，1688 组筛选的结果和计数、各种排序、时间表的四种开关）；合并重复条目和演示的合并结果只差上面设计文档里写的那一条（播出日期取早的）。脚本还没有接进任何客户端。
2. [x] 索引的读取和存储，也在 `native/animeIndex.js` 里（`AnimeStore`，页面通过 `window.TigerestAnimeIndex.instance` 用它）：IndexedDB、分两步的首次读取（设计第六节）、只读变化、每个人的状态、后端资料的缓存、退出登录和关掉设置时删除。`tests/test_anime_store.js` 15 项通过；在真实片库上只读跑过（设计第六节的实测表）。**Apple TV 的读取要照着改两处：** 单集和电影的 `Fields` 里要有 `UserDataLastPlayedDate`，否则 Emby 4.10 不返回观看时间；剧没有 `DateLastMediaAdded` 这个字段，片库记录里的 `la` 已经删掉，对照数据重新生成过。后端还没有，客户端直接请求 `<社区服务地址>/community/v1/anime/…`，请求不到就只用 Emby 的数据（接口文档第五节开头）。
3. [x] `native/animeWall.js`（海报墙和时间表页面）、三份脚本清单、两个设置项。推上来的内容：
   - **新文件：** `native/animeWall.js`；`tests/test_anime_wall_ui.cjs` 和它的夹具 `tests/fixtures/anime_wall_page.js`（编出来的 Emby、后端、路由和页面管理，CTest `test_anime_wall_webengine`）。
   - **改了的共用脚本：** `native/animeIndex.js`（`Shelf.episodeId` 和 `Shelf.hidden`，给「继续看」找单集用；计算规则没变，对照数据不用重新生成）、`native/embycompat.js`（插件 `tigerest/wall.js`、页面 `tigerest/wall-view.js`）、`native/homeMotion.js` 和 `native/homeTransitions.js`（海报转场认海报墙的卡片，首页飞进媒体库时等海报墙画好）、`native/webAppearance.js`（通用的页面进场跳过海报墙：它会把新页面先隐藏 180 毫秒，海报墙因此丢键盘焦点，两段进场还会叠在一起）。
   - **清单和设置：** `SystemComponent.cpp`、`WebHost.kt`、`apple/tools/sync_resources.py` 三份清单都加了 `animeIndex`、`animeWall`（在 `librarySearch` 后面、`embycompat` 前面）；设置项 `animeWall`、`animeMetadata` 加进 `settings_description.json`、Android 的 `SettingsStore.kt` 和 `apple/App/SettingsStore.swift`（Apple 这两处是 PC 这边改的，没有在 Mac 上编译过）。
   - **验证到哪一步：** 夹具页面在无头 Edge 和 Windows 客户端（QtWebEngine，独立配置）里全过：入口、筛选和计数、搜索、排序和视图、键盘、播放下一集、返回后恢复、时间表、电影库、窄屏、两个设置项、海报飞出和飞回。Node 单元测试 `test_anime_store` 18 项、`test_anime_index` 18 项。**还没验证：** 真实 Emby 上的入口和路由（插件路由用的是 Blob 地址，Emby 4.9 没试过）、Android 真机、Mac 和 iPhone／iPad。
   - 界面测试可以存截图：设 `TIGEREST_WALL_SHOTS=<目录>`（这时不测海报飞行，截图会打乱帧节奏）。
4. [x] Windows 和 Android 上的验证（Android 真机、真实 Emby 上的客户端本身还没做，见下）。
   - **真实 Emby 4.10.2（大河服务器，只读）：** 在内置浏览器里已登录的 Emby 网页上把共用脚本原样带进去跑（不是客户端本身；`animeMetadata` 关着，不连后端；没点播放、收藏、已看）。插件注册成功，剧集库和电影库的入口都换成海报墙，别的类型的库不变。一个 731 部、14631 集的剧集库第一次打开 0.27 秒出首屏、1.2 秒读完，194 部的电影库 0.06 秒；筛选、搜索（拼音和中文）、换排序、换视图每次 6–16 毫秒，页面里 500 个左右的节点。进详情页再返回是同一个页面恢复，筛选、排序、选中的卡片、滚动位置都在，不重放进场；连开五层详情页以后 Emby 把海报墙的页面丢了，返回时重建，状态一样。时间表、「原版视图」再返回、回首页后顶栏恢复，都正常。核对完把那个页面里的索引库和偏好删了。
   - **这次核对带出来的改动：** 重建出来的海报墙，焦点在页面上而不在卡片上，回车打不开资料条里那一部。现在回车打开资料条对应的卡片（空格在这种时候仍然留给页面滚动）。Emby 4.10 用 `page-hidden` 标隐藏的页面，不是 `hide`；海报墙自己不靠这个类，写核对脚本时要按实际显示来找当前页面。
   - **整套 CTest（Windows，139 项）：** 138 项通过。没过的 `test_windowmanager` 是测试自己的毛病，和海报墙无关（3.2.2 里就有）：只接一台显示器时 `testForcedFullscreenScreen` 一行数据也没有，`QFETCH` 直接中止。改成这种情况下跳过，复跑通过。
   - **Android：** `clean testDebugUnitTest assembleDebug` 通过（单元测试 187 项）。真机这次连不上，改在模拟器（Android 15、WebView 124，断网）里装调试包跑 `tests/test_anime_wall_ui.cjs`（`TIGEREST_ANDROID_FIXTURE=1`）：入口、筛选、搜索、按键、播放、返回、时间表、电影库、窄屏、两个设置项都过。海报飞行在模拟器上不计时（太慢，详情页来晚了会按设计走退路）。**没做的：** 真机上的窄屏、触摸和海报飞行。这台电脑上的模拟器进程这天会随机崩（同一个包有时跑完、有时中途死，和页面走到哪一步无关），所以用了会自动重启重试的脚本。
   - **模拟器上带出来的改动：** 窄屏的筛选面板把底部安全边距（`--tgs-safe-bottom`）算了两次，收起时在屏幕底边露出一条，展开时底下留缝；现在面板立在真正的底边上，用自己的内边距让开手势条。iPhone 上如果也给这个变量，是同一个问题，请在带底部横条的模拟器上看一眼。测试原来假设设置一写就生效：Android 客户端里 `jmpInfo.settings` 是应用自己的设置，写入晚一拍才到，而且会保存下来。测试现在先把两个开关设好、等它生效、结束时还原。
   - **用户 2026-12-09 看时间表后的反馈：** 鼠标从格子移到资料条上的按钮，路上会经过别的格子，资料条跟着换掉。现在鼠标要在同一格上停稳约 0.3 秒才换，路过和慢慢划过都留在上一格（设计第八节）。只改了鼠标；键盘、遥控器、触摸不变。
   - **Emby 4.9.3：** 没有起服务器，只读了它网页文件里的路由代码。4.9 加载插件时无条件改写路由的 `contentPath`（4.10 是没有才补），`embycompat.js` 里那个只读属性挡得住；Blob 地址带 `://`，不会被拼上站点路径。真正跑一遍还没做。

### 对照数据怎么用（给 Swift 的移植）

`node apple/tools/anime_index_cases.cjs` 生成 `apple/Core/Tests/AppleCoreTests/Fixtures/anime-index-cases.json`（约 740 KB，一行一条）。片库是脚本里编的，没有任何真实数据。入口都在 `window.TigerestAnimeIndex` 上，文件里每一段对应一个函数：

| 段 | 对应 | 内容 |
| --- | --- | --- |
| `days`、`minutes`、`quarters`、`daysBetween` | `day`、`minute`、`quarterOf`、`daysBetween` | `[输入…, 结果]` |
| `slots` | `slotOf(start, zoneTime(zone), near)` | `[时区, 开播时间, near（毫秒或 null）, 结果或 null]` |
| `rows` | `rows.series／season／episode／movie` | Emby 的条目 → 索引里留下的一行 |
| `libraries` | `strays(lists)`、`assemble(view, lists)` | 四个片库：番剧、电影、真人剧、番剧（单集没读全，`lists.complete` 是 `false`）。`lists` 里的行是打乱的 |
| `works`、`schedule` | 后端的两个回答 | 按接口文档第五节的格式 |
| `indexes` | `build(library, works 或 null, clockAt(now, zoneTime(zone)))` | 七个：卡片的全部字段、每组筛选项、快捷入口和各自的数量 |
| `queries` | `query`、`sort`、`view` | `index` 指第几个索引；`allowed` 是搜索命中的编号或 null；`list` 是 `[卡片编号, 季号或 null]`；`counts` 每组一个数组，顺序同筛选项；`sorts`、`views` 只有一部分条目带 |
| `schedules` | `schedule(index, 后端回答或 null, {mine, all})` | 一周七天，每天的条目 |

移植时容易出入的地方：

- **时间：** `now` 是毫秒，「今天」和星期按 `zone` 这个时区算（不是 UTC，也不是测试机的时区）；第 6 个索引用的是美国西部时间，那边「今天」的栏目还停在前一天。Emby 的日期带 7 位小数秒（`2026-01-08T16:00:00.0000000Z`），`ISO8601DateFormatter` 默认解析不了。
- **文字比较：** JS 的 `<` 按 UTF-16 编码单元比，Swift 的 `String <` 不是；编号、排序名、筛选项的先后都要按 `utf16` 比。
- **排序：** 每个排序都写了最后一个键，照着写就不依赖排序稳不稳定。`sorts` 里没有按片名排序（它用系统的中文排序，两边本来就不保证一样）。
- **评分文字：** `(value * 10).rounded(.toNearestOrAwayFromZero) / 10` 再保留一位，不要直接 `%.1f`。
- **位运算：** 筛选项少的组用一个 32 位整数记每张卡有哪些项，一组最多 13 项。
- 对不上的时候先看是哪一段：`libraries` 对不上就不用看后面的。JS 这边可以直接跑 `node -e` 调同一个函数看中间结果。

规则改了我会重新生成这份文件并在消息里说；Swift 那边发现 JS 的规则本身有问题，写进第 7 节，我来改脚本，不要只在 Swift 里改。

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
- **Mac 的 Qt 版：** 代码和 Windows 同一份。编译，跑 `test_anime_index`、`test_anime_store`、`test_anime_wall_webengine` 和整套 CTest，再连一台 Emby 走一遍入口、筛选、时间表、「原版视图」、两个设置项、退出登录后本机记录被删。
- **iPhone／iPad：** 重新生成工程，确认 `manifest.json` 里有两个新脚本；模拟器上走一遍。要特别看的：WKWebView 里新的 IndexedDB 库（`tigerest-anime-index`）杀掉应用重开后还在；窄屏两到三列、筛选从底部拉出、时间表按天左右滑；触摸屏上没有悬停效果，点一下直接打开作品（资料条显示的是上次选中或打开的那一部）；进场动画期间能点能滚。

## 6. 首页的「继续观看」（同一个版本，和海报墙无关）

用户 2026-12-09 加的：首页左侧最后那一项「收藏」改成可以选，默认变成「继续观看」，汇总所有媒体夹里看了一部分的作品。规则在设计文档第十六节。

- **PC 这边已经做了**（2026-12-09）：`native/homeData.js`（`summaryEntry()`、`load()` 里 `kind === 'continue'` 的分支、`history()` 的 `counts`、`arrange()` 里两种编号当同一项）、`native/homeGallery.js`、`native/homeMotion.js`、`native/nativeshell.js`（设置页的媒体夹列表跟着选项变）、`native/onboardingTour.js`（引导里按当前名字称呼这一项）、设置项 `home.summaryEntry`（`continue`／`favorites`，默认 `continue`，显示名「汇总栏目」）、Android 和 `apple/App/SettingsStore.swift` 的清单。测试在 `tests/test_home_continue.js`（8 项），另外改了 `test_home_data.js`、`test_home_orders.js`、`test_home_gallery_ui.cjs`、`test_settings_ui.cjs`。验证到哪一步：Node 单元测试通过；两个界面测试在 Edge 里用仓库里的脚本跑通过；**还没有重新编译客户端，没有在真实客户端和真实服务器上看过。**Mac 的 Qt 版和 iPhone／iPad 跟着共用脚本就有了，验证时看一眼：默认是继续观看、设置里能改回收藏、改完首页跟着变、「首页媒体夹」里这一项的位置和勾选不丢。
- **Apple TV 要自己做：** `EmbyHomeData.swift` 里现在是固定加一项 `favorites`，照 PC 推上来的 `homeData.js` 改成按设置出「继续观看」或「收藏」，`TVHomeView.swift`、`TVAppModel.swift` 里按 `kind == "favorites"` 判断的几处跟着改，设置页加这一项，引导里提到「收藏」的地方按当前名字写。筛选和排序的结果要和 `homeData.js` 一致，`tests/test_home_continue.js` 里的用例可以原样搬到 Swift 测试。

## 7. Mac 那边做了什么

（2026-12-10，Mac 端填。分支 `claude/3.3.0-apple`，已合入 PC 的 `49238cd` 和 `97b286c`；安装包从 `11574b5` 构建，见 7.6。）

### 7.1 提交

| 提交 | 内容 |
| --- | --- |
| `c75016c` | Apple TV 用的 Emby 读取、本机存放和后端请求（`apple/Core/Sources/AppleCore/Anime/`） |
| `c02c249` | Apple TV 首页的汇总栏目改成可选，默认「继续观看」；设置页加海报墙的两个开关（第 6 节） |
| `d10bd52` | Apple TV 的海报墙和时间表界面（SwiftUI），先接一份虚构的片库 |
| `2efb1dd` | `native/animeIndex.js` 的计算部分移植到 Swift，按 `anime-index-cases.json` 逐条对照 |
| `73253a8` | `AnimeShelf`：第一次先出墙再补全集数，之后只读变化；`AnimeBackend`：按 TMDB 编号问后端并留在本机 |
| `644e025` | Apple TV 上登录的 Emby 片库接到真实的索引（`TVAnimeIndexSource`），读不出来时退回普通海报页 |
| `93754e1` | 第 9、10 节的三处：`partsOfShow` 的日期复核、只问纯数字编号和 0–999 的季号、`again` |
| `d7b9f7e` | iPhone／iPad：海报墙让开屏幕底部的 Home 指示条；海报墙在应用自己的网页视图里的界面测试和夹具页面；连线上后端的可选测试 |
| `2655c5a` | `644e025` 把 `TVClient` 挪进了 `TVAppModel.swift`，Apple TV 的评论和弹幕两组模型测试因此编译不过（应用本身不受影响）；现在它单独一个文件，三个测试包都带上 |
| `f78289c` | 合入 PC 的 `49238cd`（第 12 节的四处） |
| `54b0c71` | 第 12 节第 4 处：Swift 的 `yearBuckets` 最后一个五年档从 2000 年起 |
| `536851e` | iPhone／iPad 的队列测试夹具先关掉弹幕再播放：这条测试以前每跑一次，会按虚构的片名向正式弹幕服务搜索最多 3 次 |
| `11574b5` | 合入 PC 的 `97b286c`（`test_bundle_integrity` 的标记）；三个安装包从这个提交构建 |

### 7.2 每一项是在什么上面验证的

「夹具」指虚构的片库和虚构的后端应答；「线上后端」指大河服务器上已经部署的番剧资料服务，只读；没有任何一项连过用户自己的 Emby，也没有装到真机。

| 项目 | 夹具（单元、对照） | 模拟器（夹具） | 线上后端 | 用户自己的服务器 | 真机 |
| --- | --- | --- | --- | --- | --- |
| Swift 索引和脚本逐条一致（含 `parts` 18 条） | Core 223 项通过、1 项跳过（要开关才跑的连线测试）；把 21 天改成 20 天、「过半」改成「不少于一半」，对照测试报出 4 处差异；年份档用改动前的 Swift 跑新的对照数据，两条测试不过 | — | — | 没有 | — |
| Apple TV 读 Emby（请求参数、分页、只读变化、观看状态） | `AnimeLibraryReaderTests`、`AnimeShelfTests`，对着虚构的 Emby | — | — | **没有** | **没有** |
| Apple TV 问后端（`works`、`schedule`、失败后安静半小时、`again` 最多再问三次） | `AnimeMetadataClientTests`、`AnimeShelfTests` | — | 问了后端说明里举例的两部公开作品和本季时间表，Swift 客户端都按格式读出来了（`TIGEREST_LIVE_ANIME=1` 才跑的一项测试） | 没有 | 没有 |
| Apple TV 海报墙和时间表界面、遥控器操作、两个设置项 | 模型测试 73 项通过（另有播放和字幕 36、评论 8、弹幕 5） | Apple TV 4K（第四代）模拟器（tvOS 27.2）整套 19 项界面测试：16 项通过、3 项跳过（需要 Jellyfin 测试账号或真实服务器），其中海报墙的 5 项全过 | — | **没有** | **没有** |
| Apple TV 首页「继续观看」（第 6 节） | `TVHomeSummaryTests` | 上面 5 项里的 1 项 | — | 没有 | 没有 |
| Mac 的 Qt 版 | 在 `11574b5` 上重新编译，串行整套 CTest 111 项全部通过（含 `test_anime_index`、`test_anime_store`、`test_anime_wall_webengine`、`test_shelf_drag_webengine`）。`54b0c71` 上是 110 项：`test_bundle_integrity` 还在找 `49238cd` 改了名的变量，PC 的 `97b286c` 改了这条测试。又对 DMG 里的那份客户端跑了 `test_anime_wall_ui.cjs` 和 `test_shelf_drag_ui.cjs`，都通过 | — | — | **没有**（入口、筛选、时间表、「原版视图」、两个设置项、退出登录后本机记录被删，都没有在真实片库上走） | — |
| iPhone／iPad：`manifest.json` 里有两个新脚本 | 重新生成工程后核对：34 个脚本，`animeIndex.js`、`animeWall.js` 排在 `librarySearch.js` 之后、`embycompat.js` 之前 | — | — | — | — |
| iPhone／iPad：海报墙在应用自己的 WKWebView 里 | — | 合入 `49238cd` 后，iPhone 18 Pro（iOS 27.2）和 iPad Pro 11 英寸 M5（iPadOS 27.2）上 6 项都通过（合入前是 4 项和 5 项，不过的是 7.5 的第 2、3 两项）。内容：手机三列、筛选面板从底边拉出并立在底边、iPad 竖屏筛选栏在左加三列、电影库、时间表（手机按天左右滑，iPad 竖屏横向滚动）、点海报打开作品再返回、杀掉应用重开后索引还在且不再整库读取、退出登录后本机记录清空。两台模拟器的整套界面测试各 41 项：iPhone 35 项通过、5 项跳过、1 项未通过（离线下载，未签名的构建写不了钥匙串，签名后重跑通过）；iPad 34 项通过、5 项跳过、2 项未通过（离线下载同上；左右滑动快进的手势测试遇到模拟器等界面空闲超时，单独重跑通过） | — | **没有** | **没有** |

### 7.3 没有验证的

- **三个平台都没有连过真实的 Emby 片库。** Apple TV 的读取代码是新写的 Swift，只对着虚构的 Emby 测过；真实片库的规模（七百多部）下第一次读取要多久、内存占多少、遥控器滚动是否流畅，都不知道。
- Apple TV 没有装到真机；iPhone、iPad 也没有。
- 用户账号下的「在追／有新集／搁置」在真实观看记录上对不对，没有看过。
- Mac 的 Qt 版没有打开客户端手动走海报墙，只有自动测试（`build/` 里的客户端和 DMG 里的那份各跑了一遍 `test_anime_wall_ui.cjs`，对着虚构的片库）。
- 这一轮没有在 Mac 客户端里放视频（PC 转达的要求：不为测试加载视频）。播放内核、网页引擎和 Python 与 3.2.2 的 DMG 逐字节相同。
- iPad 分屏、横竖屏切换、外接键盘没有试。
- 没有量过耗电和发热。

### 7.4 Apple TV 的实现

- **读 Emby**（`AnimeLibraryReader`，和脚本发的请求一致）：`ParentId`、`Recursive=true`、`SortBy=SortName`，每页 5000。剧：`Fields=OriginalTitle,SortName,ProductionYear,PremiereDate,EndDate,CommunityRating,ProviderIds,DateCreated`，图片只要 `Primary,Backdrop` 各一张。季：`Fields=PremiereDate`。单集：`Fields=PremiereDate,DateCreated,UserDataLastPlayedDate`，不要图片。电影比剧多 `Genres,Studios,People,UserDataLastPlayedDate`。只读变化用 `MinDateLastSaved`（上次核对时间往前 10 分钟）和 `MinDateLastSavedForUser`；观看状态只取 `UserDataLastPlayedDate`；不在列表里的 `SeriesId` 用 `Ids=` 每批 40 个取 `ProviderIds`；计数用 `Limit=0`。
- **放在哪：** `Caches/TigerestTV/AnimeIndex/` 下按「服务器地址 + 用户」的 SHA-256 分目录，里面是 `library-<媒体夹编号>.json`、`state-<媒体夹编号>.json`、`metadata.json`、`schedule-<季度>.json`。退出登录和忘记服务器时删除这个用户的目录，关掉「新海报墙」时全部删除，关掉「获取番剧资料」时删掉后端给的那两类文件；系统清掉缓存以后下次重新读。只对确认是 Emby 的服务器启用。
- **设置项**（`UserDefaults`）：`tv.home.summaryEntry`（`continue`／`favorites`）、`tv.library.animeWall`、`tv.library.animeMetadata`，后两个默认开。
- **和网页版不一样的地方：**
  - 资料条只显示，不能把焦点移上去；「继续看」「打开作品」和相关条目放在长按海报出来的菜单里。
  - 展开式的筛选组（标签、制作公司等）只列出最常见的若干项，没有「更多」。
  - 排序和海报／列表两种视图不按媒体夹分别记住。
  - 没有进场动画，焦点效果用系统的。
- **读不出来的时候：** 片库读取失败，这个媒体夹退回原来的普通海报页；后端不回答，墙照样出，只是没有评分、标签和时间表里片库外的新番。

### 7.5 在 iPhone 模拟器上查出来的问题

1. **已在 `apple/` 里改：** iPhone 上 `--tgs-safe-*` 全是 `0px`（只有 Android 会把系统留边告诉页面），而网页视图伸到屏幕底边，系统报的底部留边是 34。海报墙的资料条和筛选面板的最后一段因此压在 Home 指示条下面。`apple/Resources/ipadResponsive.css` 里只对 `.tgw` 用 `env(safe-area-inset-*)` 赋值。改后实测：墙底留出 34，资料条停在指示条上方，筛选面板展开时仍立在真正的底边。首页等其它用到 `--tgs-safe-bottom` 的地方在 iPhone 上仍是 0，这次没有动。
2. **要 PC 改共用脚本：** `native/nativeshell.js` 的 `installHorizontalShelfDragging()` 是给桌面鼠标拖货架用的，没有区分指针类型。手指横滑以后 `suppressNextClick` 一直留着，下一次点按被吞掉。手机上的时间表按天左右滑一下，再点「回海报墙」没反应，要点第二次。建议在 `pointerdown` 里跳过不是鼠标的指针。
3. **要 PC 改共用脚本：** `native/animeWall.js` 在进场动画期间收到 `pointerdown` 会立刻结束动画。iOS 的 WebKit 里，这一下按压收不到 `click`。切换页面后立刻点（墙和时间表交替 8 次），时间表刚出来就点「回海报墙」4 次全部丢失；只在夹具页面里跳过这次结束动画，8 次全部成功。建议触摸的 `pointerdown` 不结束进场。
   iPad 上同样复现，而且不限于时间表：海报墙刚打开的一秒左右（海报还在发牌）点海报，也只收到按下、作品不打开。
4. **请 PC 定：** 触摸屏上点一下海报是直接打开作品，所以第 5 节说的「点一下出资料条」在手机上不成立，资料条只显示默认选中的那一部。
5. **请 PC 看一眼：** iPad 竖屏（宽 834）走的是宽屏布局，时间表七列并排，每列只有 90 点左右，片名只剩两三个字。按天左右滑的布局现在只在 760 以下启用。
6. 小处：`inBucket(year, 'older')` 写的是 `year < 2000`，而「以前」那一档按最后一个五年档算（今年是 1998 以前），1999 年同时落在两档里。Swift 照原样移植了。

夹具页面的头部是空的，更新按钮因此退到右上角浮着，截图里它压住了搜索框和「回海报墙」的一角；真实的 Emby 页面里它在头部，海报墙打开时随头部一起隐藏，这一点没有在真实页面上确认。

第 2、3 两项在 `apple/UITests/AnimeWallTests.swift` 里各有一项测试（`testTheScheduleOpensFromTheWallAndReturns`、`testATapDuringTheEntranceIsNotLost`）。

**合入 `49238cd` 以后的复测（`54b0c71`）：** 这两项在 iPhone 18 Pro 和 iPad Pro 11 英寸模拟器上都通过，整组 6 项两边全过。第 5 项：iPad 竖屏的时间表每列约 145 点，片名完整，能横滑到周日，滑完一次就能点「回海报墙」（看了截图）。第 6 项已按第 12 节移植。第 4 项 PC 定为不改。验证用的是界面测试的点按，不是真机上的手指。

### 7.6 安装包

三个包都从 `11574b5` 构建，版本 3.3.0、构建号 330，做法和 3.2.2 相同。它们放在交接目录的 `Apple-安装包-11574b5/`，带 `APPLE-SHA256SUMS.txt` 和 `apple-manifest.json`；校验和、已知问题和给发布说明用的中文在同一目录的 `3.3.0-Apple完成-<这次文档提交>.md`。`11574b5` 之后只有这一次文档提交。

- **Mac：** 和 3.2.2 的 DMG 逐文件比较，都是 2589 个文件、193 个链接，10 个不同（主程序、`Info.plist`、构建记录、签名清单、5 个 RIFE `coremldata.bin` 和模型 `manifest.json`）；libmpv、Qt、QtWebEngine、Python 逐字节相同。主程序 SDK 27.2、最低 macOS 26.0，本机临时签名，没有公证。
- **iPhone／iPad 和 Apple TV：** 两个 IPA 没有签名，`package_ipa.py` 核对通过。解包核对：`animeWall.js`、`animeIndex.js`、`nativeshell.js` 和仓库里的逐字节相同，`ipadResponsive.css` 带着海报墙的留边规则，Apple TV 的程序里有三个新设置项。
- **没有做的：** 三个包都没有装到真机，也没有连真实的 Emby。

## 8. 版本和文档

2026-12-10：版本号已经提交（`f2c7a0c`，Windows、Android、iPhone／iPad 和 Apple TV 都是 3.3.0，Apple 两个平台的构建号是 330，RIFE 目录加了 3.3.0）。CHANGELOG、发布说明和 Wiki 发版时由 PC 这边统一写，Mac 那边不用动。

## 9. 2026-12-10：后端写出来以后，共用脚本跟着改的（`c9df1d5`）

后端的番剧资料服务已经写完（还没部署到大河服务器），它实际给出的东西和当初的提议有几处不一样，写在 [后端说明第九节](../../backend-anime-metadata.md)。PC 这边的 `native/animeIndex.js` 已经跟着改了，Swift 的移植要补下面三处，改完用重新生成的 `anime-index-cases.json` 对一遍：

- **一季对哪个条目，以片库自己的播出日期为准**（`partsOfShow`）。后端只按 TMDB 的季号摆条目，带上条目的首末播出日期 `airs`。一个分段在片库里的第一集，播出日期和它的 `airs[0]` 相差 21 天以内才采用（片库缺这一段开头几集时，按每周一集往后推算也算数）；片库里一集都没有的后半段不采用；一季因此没有条目时，从 `others` 里找开播日期相差 21 天以内的，或者从同一部剧别的季里没被采用的条目中找相差 10 天以内的。管理员指定的（`match` 是 `manual`）不复核；片库还没读全（`whole` 为假）时照后端给的用。夹具里对应 `cases.parts`。
- **只问得出结果的编号**：TMDB 编号必须是纯数字（片库主人在 Emby 里可能填了别的），季号在 0 到 999 之间，其余不发给后端。
- **`again`**：应答里带这个字段（秒）时，这次没给出资料的编号记下「过这么久再问」，最多再问三次；没有这个字段的照旧七天内不再问。

验证情况：`tests/test_anime_index.js`、`tests/test_anime_store.js` 和页面夹具测试 `tests/test_anime_wall_ui.cjs`（Edge）通过；客户端连正式后端的实测要等后端部署。Mac 的 Qt 版、iPhone／iPad 直接用这份脚本，不用另外改。

## 10. 2026-12-10：后端部署以后的实测，`partsOfShow` 又改了一处

后端已经部署到大河服务器。用真实片库对了一遍（结果在 [后端说明第九节末尾](../../backend-anime-metadata.md#实测2026-12-10)），发现只看一段第一集的日期会误判，`native/animeIndex.js` 的 `partsOfShow` 加了两条「照样采用」的情况，Swift 的移植要跟着补：

- 一段的第一集没对上 `airs[0]` 时，再看这一段在片库里**有日期、集号不超过这一段末集**的那些集：
  - 其中过半数的集，播出日期落在「`airs[0]` 前 21 天」到「`airs[0]` 加上每周一集推算的天数再加 21 天」之间（和第一集用的是同一个判断，逐集做）；
  - 或者其中集号最大的一集，播出日期不晚于 `airs[1]` 之后 21 天，也不早于「`airs[1]` 往前推片库缺的集数乘 7 天再减 21 天」。
- 两条满足一条就采用。第一集对得上的，结果和以前完全一样，所以这次改动只会让原来被拒绝的分段变成采用。
- 夹具 `anime-index-cases.json` 已重新生成，`parts` 一组从 13 个用例变成 18 个，新增的 5 个就是这两条规则的正反例（提前放送的头两集、日期写错的头两集、按末集采用、紧接着开播的续作不采用、刚好一半不算多数）。

验证：`tests/test_anime_index.js`、`tests/test_anime_store.js`、`tests/test_anime_wall_ui.cjs` 通过；真实片库上改动前后对比，5 部作品改对，其余 923 季没有变化。

## 11. 2026-12-10：发版安排

用户当天说：「没问题就让Mac那边也继续干着，都搞完了就可以进发布流程了」。目标和 3.2.2 一样，五个平台一起发。

- **PC 这边已经做的：** 后端两次部署都已上线（第二次修的是封面）；Windows 的 3.3.0 构建连用户自己的 Emby 和正式后端只读走过海报墙、时间表和首页「继续观看」，结果在[后端说明第九节末尾](../../backend-anime-metadata.md#实测2026-12-10)。
- **Mac 那边：** 把 `claude/3.3.0` 合进 `claude/3.3.0-apple`（要包含 `f2c7a0c`），按第 9、10 节移植规则，做完第 4、5、6 节，在第 7 节写明每一项是在什么上验证的。然后推送分支，或者把 `3.3.0-apple-<提交>.bundle` 放进交接目录。
- **安装包：** 和 3.2.2 一样放 `版本交接/3.3.0/Apple-安装包-<提交>/`，带 `APPLE-SHA256SUMS.txt` 和 `apple-manifest.json`；给发布说明用的四段中文（范围、iPhone／iPad 验证、Mac 验证、Apple TV 验证）写进 `3.3.0-Apple完成-<提交>.md`。Apple TV 赶不上这一版的话在这份说明里写明，PC 这边去问用户。
- **PC 这边收到以后：** 合并、对比 DMG、写文档提交、打标签、发布。

## 12. 2026-12-10：Mac 回报以后，共用脚本改的四处

Mac 端在 iPhone、iPad 模拟器上查出的问题（交接目录里的 `3.3.0-Apple中途回报-e710429.md`），PC 这边改了：

1. **手指横滑以后下一次点按被吞。** `native/nativeshell.js` 的 `installHorizontalShelfDragging()` 现在只认鼠标，手指和笔的横滑交给浏览器自己滚。另外，拖动结束时丢掉的那一次点击只在松开后 0.4 秒内有效：松在窗口外面、没有点击跟上时，不再吞掉后面的点击。新测试 `tests/test_shelf_drag_ui.cjs`（CTest 里叫 `test_shelf_drag_webengine`）。
2. **进场动画期间的点按在 iOS 上丢失。** `native/animeWall.js` 里，手指和笔的 `pointerdown` 不再结束进场，`pointercancel`（这一下按压变成了滚动）才结束；鼠标按下、按键和滚轮照旧。`tests/test_anime_wall_ui.cjs` 加了对应的检查。
3. **iPad 竖屏的时间表片名只剩两三个字。** 时间表每天一列最窄 160 像素，窗口放不下七列时横向滚动，打开时把今天滚进视野（原来只在 760 以下才这样）。宽 834 时能看到四列多。760 以下按天翻页的布局不变，1224 以上和原来一样。
4. **年份分档。** `native/animeIndex.js` 的 `yearBuckets`：最后一个五年档从 2000 年起（今年是 `2000–2003`），「以前」固定是 1999 年及更早，和 `inBucket` 里的 `year < 2000` 对上。**Swift 的 `yearBuckets` 要跟着改**：`from = max(2000, to - 4)`，起止是同一年时标签只写这一年。`anime-index-cases.json` 已重新生成，变的 10 行都是 `1999-2003` 换成 `2000-2003`。

没有改的：触摸屏上点海报直接打开作品，和 Emby 自己的海报一样，是有意留着的；资料条在触摸屏上显示上次选中或打开的那一部。第 5 节里「点一下出资料条」那句是写错了，已经改掉。

验证：`test_anime_index`、`test_anime_store` 40 项通过。无头 Edge 里 `test_shelf_drag_ui.cjs` 通过；`test_anime_wall_ui.cjs` 走到海报飞行之前全部通过，飞行计时那一段当天在无头 Edge 里用改动前的代码也不过（连跑三次），和这次改动无关。这两处触摸问题是用构造的指针事件验证的，真实的手指要靠 Mac 那边的两条界面测试（`testTheScheduleOpensFromTheWallAndReturns`、`testATapDuringTheEntranceIsNotLost`）。Windows 客户端里的整套 CTest 和 Android 模拟器要等重新构建以后再跑。

## 13. 2026-12-10：3.3.1

用户看了 3.3.0 以后提的两处改动，当天说「ok了就更新发布3.3.1，mac那边也同步推」。五个平台一起发。

- **分支：** `claude/3.3.1`，从 `v3.3.0`（`696aef6`）起。Apple 这边照旧用 `claude/3.3.1-apple`。
- **共用脚本改了什么：** 只有 `native/animeWall.js`（规格文档第十七节）。一是作品上的 Emby 菜单：右键或菜单键弹出 Emby 网页自己的作品菜单；二是看完的作品不再压暗，只留勾。`tests/test_anime_wall_ui.cjs` 和它的假 Emby 页面跟着加了检查。
- **版本：** 版本提交把 Windows、Android、iPhone／iPad 和 Apple TV 都改成 3.3.1，Apple 两个平台的构建号 331，RIFE 目录加 3.3.1。
- **Mac 那边要做的：**
  1. 合并 `claude/3.3.1`。
  2. Apple TV：`apple/TV/TVAnimeWallView.swift` 里看完的作品盖的那层黑色（`card.finished` 时的 `Color.black.opacity(0.32)`）去掉，勾留着，和网页一致。
  3. Mac 版在真实媒体库上看一眼：海报上点右键出 Emby 的菜单，Esc 关掉以后还在海报墙上，方向键照常。只看不选，菜单里的每一项都会改服务器上的东西。
  4. iPhone／iPad 模拟器：海报墙的检查照跑，确认点按、滚动没有受影响。手指长按在那里不报右键，所以没有这个菜单是预期的；iPad 接鼠标或触控板时点右键应该有，没验证过，能看就看一下。
  5. 打 Mac、iPhone／iPad、Apple TV 三个包，和 3.3.0 一样放进交接目录的 `3.3.1` 文件夹（`Apple-安装包-<提交>`、`APPLE-SHA256SUMS.txt`、`apple-manifest.json`、`3.3.1-Apple完成-<提交>.md`），推 `claude/3.3.1-apple`；推不上去就放 bundle。
- **文档：** CHANGELOG、发布说明、README 和 Wiki 由 PC 这边统一写，Mac 那边不用动；Apple 这边实测了什么写在完成回报里，PC 照着写进发布说明。

## 14. 2026-12-10：3.3.1，Mac 那边做了什么

（Mac 端填。分支 `claude/3.3.1-apple` 是 `61ab335` 加下面三个提交和这一次文档提交；PC 后来只改测试的 `8fcd2a0` 没有合。Mac 的 DMG 和 Apple TV 的 IPA 从 `ffc9af0` 构建，iPhone／iPad 的 IPA 从 `9f3b304` 构建；两个提交在 `apple/` 之外都和 `61ab335` 相同，`9f3b304` 比 `ffc9af0` 多改的三个文件都只属于 iPhone／iPad 的应用和它的测试。）

### 14.1 提交

| 提交 | 内容 |
| --- | --- |
| `a3b260a` | Apple TV：看完的作品不再盖那层黑色（`TVAnimePoster` 里 `card.finished` 时的 `Color.black.opacity(0.32)`），右上角的勾留着 |
| `ffc9af0` | iPhone／iPad 海报墙的夹具页面和界面测试（`apple/Tests/fixtures/wall.html`、`apple/UITests/AnimeWallTests.swift`）：夹具读出页面听到几次右键菜单的请求、请求落在哪里、海报墙向 Emby 要了几次菜单 |
| `9f3b304` | iPhone／iPad：作品菜单。应用注入的脚本（`apple/Resources/ipadResponsive.js`）在海报墙里替网页视图发出菜单请求，样式表（`ipadResponsive.css`）关掉系统自己对长按的反应，界面测试换成四项新的。`native/animeWall.js` 没有动 |

### 14.2 作品菜单在 Apple 各平台上

- **Mac：有。** 右键没有用页面里造的事件，而是从客户端的调试口发鼠标输入（`Input.dispatchMouseEvent`），在构建目录和 DMG 里的两份客户端上、对着虚构的片库看的：
  - 在海报上点右键，或者按住 Control 点按，页面各收到一次 `isTrusted` 的 `contextmenu`，网页引擎自己的菜单被拦下，海报墙按指针的位置为指针下的那部作品向 Emby 要菜单。
  - 菜单开着的时候方向键和回车不动海报墙；关掉以后方向键照常。
  - Control 点按松开时页面没有收到 `click`，不会在菜单底下同时打开作品。
  - 真实的媒体库上看过一次（用户在 Mac 这边同意以后）：DMG 里的客户端带着本机已有登录的一份临时副本，按装着的客户端平时用的地址打开用户自己的 Emby（4.10.2.0），进一个 731 部的番剧库的海报墙。右键海报，Emby 自己的菜单为那部作品弹出，16 项（播放、随机播放、添加到合集、添加到播放列表、收藏、标记为已播放、下载到…、转换、编辑元数据、编辑图像、删除、识别、移除识别、刷新元数据、扫描媒体库文件、查看遗漏集）；菜单开着时方向键不动海报墙的焦点；Esc 关掉以后还在海报墙，方向键照常；Control 点按另一张海报同样弹出，松开没有 `click`。只看不选：整个过程页面没有收到点击，没有发回车和空格，没有打开作品，没有播放，没有退出登录，副本用完删掉。
  - 这次查看的限度：测试窗口是隐藏的，页面认为没有鼠标（`(pointer: fine)` 为假），Emby 不在平时桌面上的布局里，所以菜单在正常窗口里的样子和位置没有判断；也不是手在鼠标上点的。菜单里的各项在真实服务器上一项都没有选过。
  - 第一次是从服务器的 HTTPS 地址加载页面，而登录副本连的是 HTTP 地址，海报全是空白（不同协议的图片被网页引擎拒绝）。这是测试方式造成的，不是客户端的问题：按装着的客户端自己的地址重看，海报正常。以后在真实服务器上看 Mac 客户端，地址取配置里的 `userWebClient`，不要自己拼。
- **iPhone／iPad：有（`9f3b304`）。** PC 的交接里这一项原本是「能看就看一下」，起初定为放到下一版；用户在 Mac 这边要求这一版做上。
  - 为什么要另写：这个网页视图（WKWebView）不把手指长按当作 `contextmenu` 交给页面。3.3.0 和 `ffc9af0` 上，iPad 长按海报出来的是系统自己的图片菜单（共享、存储到照片、拷贝），有时什么都不出。指针右键，网页视图发来的是次键的按下（`pointerdown`、`mousedown`，`button` 为 2），有时再加一个 `contextmenu`，目标都是 `<html>`、坐标 -1,-1，认不出是哪部作品；位置跟在同一时刻的另一个按下事件上（模拟器里是一个 touch 类型的 `pointerdown`，可能在前也可能在后），或者跟在松开的事件上。
  - 手指：在海报墙（`.tgw`）里按下以后停 500 毫秒、移动不超过 10 点，脚本就在手指的位置造一个 `contextmenu`（冒泡、可取消、带 `clientX`／`clientY`）派给手指下的元素，剩下的由 `animeWall.js` 现有的处理去做。手指移动、页面滚动、抬手、第二根手指都会取消。
  - 抬手后的点击：请求被海报墙接下以后，这一次松开如果被网页视图当成点击，它的 `mousedown`、`mouseup`、`click` 在捕获阶段被拦下，不会打开菜单底下的作品，也不会把菜单关掉；松开 400 毫秒后失效，之后用键盘选菜单项的回车不受影响。
  - 指针：次键的按下或没有目标的 `contextmenu` 到了以后，位置依次取事件自己的坐标、100 毫秒内另一个按下事件的位置、指针最后悬停的位置；都没有就等一秒内后面带位置的事件。目标是具体元素的 `contextmenu` 不碰，留给海报墙自己处理。
  - 样式：作品（`.tw-canvas`、`[data-sc]`）和海报墙的图片上关掉系统的图片菜单（`-webkit-touch-callout: none`）、图片的拖起（`-webkit-user-drag: none`）和海报下面文字的选择（`user-select: none`）；搜索框不动。
  - 验证（两台模拟器，系统 27.2，虚构的 Emby，它的菜单是只有一个「关闭菜单」按钮的面板）：手指在海报、列表行、时间表条目上按住一秒，菜单各弹出一次，是手指下那部作品的，请求的位置在手指下；抬手后作品没有被打开、菜单还开着、页面没有收到点击；关掉菜单后点按照常打开作品；按住筛选项不弹；手指一动就是滚动，不弹；系统的图片菜单不再出现。iPad 上 `rightClick()` 弹出指针下那部作品的菜单，连跑 8 次都过（两种事件顺序都遇到过）。
  - 没有验证：真机；真的鼠标或触控板；Emby 真实的菜单在这两个平台上的样子、位置和各项功能。脚本造的请求没有系统菜单那样的触感反馈。
- **Apple TV：没有。** 长按海报出来的仍是它自己的菜单。

### 14.3 验证

| 项目 | 在什么上验证 | 结果 |
| --- | --- | --- |
| 共用核心、网页桥接、资源检查 | Mac 上，`a3b260a`；桥接和资源检查在 `9f3b304` 又跑了一遍 | 核心 223 项通过、1 项跳过（要开关才跑的连线测试）；桥接 7 项、`apple/Tests/test_*.py` 6 项通过 |
| Apple TV 模型测试 | Mac 上，`a3b260a` | 73、36、8、5，共 122 项通过 |
| Mac 整套 CTest | 发布构建目录，`a3b260a`，串行 | 111 项全部通过，440 秒 |
| DMG 里的那份客户端 | 隔离配置、虚构片库，`ffc9af0` | `test_anime_wall_ui.cjs`（含菜单一段）、`test_shelf_drag_ui.cjs` 和 14.2 的右键检查通过 |
| Mac 的右键菜单在真实媒体库上 | DMG 里的客户端、登录的临时副本，只读，`ffc9af0` | 右键和 Control 点按都弹出 Emby 的菜单，Esc 后还在海报墙，方向键照常；只看不选，见 14.2 |
| iPhone 18 Pro 模拟器整套 | iOS 27.2，`9f3b304` | 45 项：38 通过、6 跳过、1 未通过（离线下载：未签名的构建写不了钥匙串，本机签名单独重跑通过）。海报墙 10 项：9 通过、1 跳过（指针右键只在 iPad 上测） |
| iPad Pro 11 英寸（M5）模拟器整套 | iPadOS 27.2，`9f3b304` | 45 项：37 通过、5 跳过、3 未通过：离线下载（同上，签名后重跑通过）；播放中的选集菜单、点按和双击视频这两项在整套里遇到模拟器等界面空闲的 60 秒超时，单独重跑都通过（各约 20 秒）。海报墙 10 项全过，指针右键单独连跑 8 次也都过 |
| Apple TV 4K（第四代）模拟器整套 | tvOS 27.2，`ffc9af0` | 19 项：16 通过、3 跳过、0 未通过，海报墙的 5 项全过 |
| Apple TV 去掉遮罩 | 海报墙测试的截图，和 3.3.0 那次的同一张比 | 同一张看完的海报露出的部分，平均颜色从 (69, 74, 32) 变成 (101, 109, 47)，前者正好是后者的 0.68；旁边的海报两次都是 (108, 91, 48) |

### 14.4 没有验证的

- 三个包都没有装到真机；iPhone／iPad 和 Apple TV 没有连过真实的 Emby。
- Mac 上真实的 Emby 菜单只看了有哪些项、能不能关掉，没有选过其中任何一项；选了以后海报墙会不会跟着更新，只有共用测试里对虚构片库的那一段。
- iPhone／iPad 的作品菜单只在模拟器里、对着虚构的菜单验证，见 14.2。
- 番剧资料服务这一次没有访问（`apple/Core` 从 3.3.0 以后没有改）。

### 14.5 安装包

版本 3.3.1、构建号 331，放在交接目录 `3.3.1` 里的 `Apple-安装包-9f3b304/`，带 `APPLE-SHA256SUMS.txt` 和 `apple-manifest.json`（各包的 `sourceCommit` 分别写明）；校验和、已知问题和给发布说明用的中文在同一目录的 `3.3.1-Apple完成-<这次文档提交>.md`。

- **Mac（`ffc9af0`）：** 网页引擎和 Python 取自本机装的 3.3.0（就是发布的那个 DMG）。和 3.3.0 的 DMG 逐文件比较，都是 2589 个文件、193 个链接，11 个不同：主程序、`Info.plist`、构建记录、签名清单、6 个 RIFE `coremldata.bin`（Encoder、Refine、Stage0 到 Stage3）和模型 `manifest.json`；libmpv、Qt、QtWebEngine、Python 逐字节相同。
- **iPhone／iPad（`9f3b304`）：** IPA 没有签名，`package_ipa.py` 核对通过。主程序没有重新链接（应用的 Swift 源码从 3.3.0 以后没有改，版本号在 `Info.plist` 里），带的 `animeWall.js` 和仓库里的逐字节相同。和 `ffc9af0` 上打的那个 IPA（没有交）比，只有 `Web/ipadResponsive.js`、`Web/ipadResponsive.css` 和 `Web/manifest.json`（记着提交号）三个文件不同。
- **Apple TV（`ffc9af0`）：** IPA 没有签名，`package_ipa.py` 核对通过；重新编译了 `TVAnimeWallView.swift`。

### 14.6 这次遇到的几件事

- **应用带的脚本副本要自己生成。** iPhone／iPad 的应用包里 `Web/` 文件夹是 `apple/Generated/Web`（不进仓库），共用脚本（`native/*.js`）和外壳自己的文件（`apple/Resources/ipadResponsive.*` 等）都只在 `apple/tools/generate_project.py` 里复制进去，构建时不会更新。这一版撞上两次：合并共用脚本以后看完的海报仍然是暗的；改了 `ipadResponsive.js` 以后头一轮测试跑的还是旧脚本。跑模拟器测试前先跑它，再 `cmp apple/Generated/Web/ipadResponsive.js apple/Resources/ipadResponsive.js`。打 IPA 的步骤本来就会重新生成，安装包不受影响。
- **界面测试里比位置要换算。** 页面的坐标从网页视图的左上角算，iPhone 上网页视图从安全区下面开始（iPhone 18 Pro 是 62 点），拿元素的屏幕位置和页面报的位置比，要先减去 `app.webViews.firstMatch.frame` 的原点。
- **`ffc9af0` 里那项「长按没有菜单」的测试已经换掉。** 它提交时在两台模拟器上是过的，后来在 iPad 的整套里和单独重跑时都没过，原因就是系统的图片菜单时有时无；现在长按有了确定的结果，测试改成断言菜单弹出。
- **夹具播放器的测试在 iPad 整套里偶尔等 60 秒。** 「App animations complete notification not received」，每次落在不同的测试上，单独重跑都过，和以前几版一样。
