# 媒体库搜索增强：交给 Mac 那边（Mac 的 Qt 版、iPhone／iPad、Apple TV）

日期：2026-12-01（Asia/Shanghai）

设计、做法和 Windows 上的验证结果在 [媒体库搜索增强（设计与验证）](../specs/2026-12-01-library-search-design.md)，先看那份。这里只写 Mac 那边要做的事。

## 1. 已经做好的部分

| 文件 | 作用 |
| --- | --- |
| `native/librarySearch.js` | 片名列表（下载、只读变化、存 IndexedDB）、折叠、拼音和谐音匹配、接管 Emby 的 `getItems`／`getItemTypes`；侧边栏顶部搜索框的下拉补全保持 Emby 原样 |
| `native/librarySearchData.js` | 字表，由 `tools/generate_search_tables.py` 生成，不要手改 |
| `native/embycompat.js` | 多注册一个 Emby 插件 `tigerest/search.js` |
| `native/webAppearance.js` | 藏掉 Emby 侧边栏展开时顶部的搜索框，改为显示「搜索」入口；搜索页自己的框始终显示 |
| `resources/settings/settings_description.json` | `main.localSearch`，「增强媒体库搜索」，默认开 |
| `src/system/SystemComponent.cpp`、`android/.../WebHost.kt`、`apple/tools/sync_resources.py` | 三份脚本清单，两个新脚本排在 `embycompat` 前面 |
| `android/.../SettingsStore.kt`、`apple/App/SettingsStore.swift` | 设置项加进各自的可见清单 |
| `tests/test_library_search.js` | CTest `test_library_search`，20 项，不需要客户端和服务器 |
| `dev/windows/library-search/` | 对着本机临时 Emby 复验的脚本和说明（Windows 上用；Mac 上换成 Mac 的 Emby 包也能跑） |

Windows 上做过的验证：单元测试，以及真实客户端连本机临时装的 Emby 4.10.2.0（桌面布局和 TV 布局的搜索页、侧边栏搜索框、片名列表的下载和更新、媒体库内搜索、翻页、退出登录）。**Mac、iPhone／iPad 和 Android 上都没有运行过。**

## 2. Mac 的 Qt 版：编译和验证

代码和 Windows 是同一份，不用改。

1. 编译后跑 `test_library_search` 和整套 CTest。
2. 连一台 Emby，登录后等几秒，点侧边栏的放大镜进搜索页试：片名中间的字、繁体／简体、拼音全拼、首字母、谐音（比如「鲁鲁修」）。日志里应该有一行 `library search knows N titles`。侧边栏展开时顶部不应该有搜索框，而是和收起时一样有一个「搜索」入口；点它进搜索页，页面顶部的搜索框应该在，光标在框里。
3. 在「设置 → 客户端」里关掉「增强媒体库搜索」，搜索应该回到服务器自己的结果；再打开，几秒后恢复。
4. 退出登录后，网页检查器里 IndexedDB 的 `tigerest-library-search` 库应该是空的。

## 3. iPhone／iPad：重新生成工程后验证

1. 跑 `python apple/tools/generate_project.py`，让 `apple/Generated/Web` 带上两个新脚本，`manifest.json` 的 `scripts` 里 `librarySearchData.js`、`librarySearch.js` 应该排在 `embycompat.js` 前面。
2. 真机上按第 2 节的第 2–4 步验证。另外确认两件 Windows 上验证不了的事：
   - WKWebView 里 IndexedDB 可用（片名列表在杀掉应用重开后还在，第二次启动不会整份重下）。读写失败时功能照常工作，只是每次启动都要重新下载，所以要看请求确认。
   - 设置页里能看到并切换「增强媒体库搜索」。
3. iPhone 上屏幕键盘打拼音时会先输入未上屏的字母，确认搜索框在上屏前后都不出错（上屏前按字母搜拼音，正好是这个功能的用法）。

## 4. Apple TV：还没做，需要用 Swift 写

Apple TV 现在只有「搜索这个媒体库」：`TVRootView` 里的输入框，提交后 `TVAppModel.searchLibrary` → `EmbyClient.libraryItems(in:search:)`，把搜索词作为 `SearchTerm` 交给服务器，所以和 Emby 一样搜不到片名中间的字。

建议的做法，和网页脚本保持同样的结果：

- **字表：** 不要用系统的拼音转换（`applyingTransform(.mandarinToLatin)`），它对多音字只给一个读音，结果会和其他平台不一样。直接用 `native/librarySearchData.js` 里的两段字符串：生成工程时（`apple/tools/generate_tv_project.py`）把它们抽成一个 JSON 资源放进包里；AppleCore 的类型用 `init(fold:pinyin:)` 接收，测试里从仓库的 `native/librarySearchData.js` 用正则读出来。
- **匹配：** 把 `native/librarySearch.js` 里的 `fold`、`walk`、`soundsLike`、`TitleIndex.scan`、`TitleIndex.match` 照着移植到 AppleCore（建议 `Sources/AppleCore/Search/`）。
  - 按 UTF-16 码元处理（`Array(string.utf16)`），和 JavaScript 的下标一致。
  - 折叠用 `decomposedStringWithCompatibilityMapping` → 去掉 U+0300–U+036F → `precomposedStringWithCompatibilityMapping` → `lowercased()` → 用 `NSRegularExpression` 的 `[^\p{L}\p{N}\p{M}]+` 删掉其余字符 → 查折叠表。
  - 排序的数值和 JS 里一样（直接匹配 0–5，几个词分开但都直接匹配 6–7，完整音节或谐音差一个字 8 起，半个音节或差两个字 16 起，声母或差三个字 24 起，其余的多个词 40 起）。小于 8 的算「照输入的字找到的」。
- **测试：** 把 `tests/test_library_search.js` 里「a search matches anywhere…」「a search typed in Chinese also finds titles that only sound the same」「results are ranked…」「the list takes added, renamed and removed titles…」四项的输入和期望结果原样搬到 `AppleCoreTests`，两边的结果必须一致。
- **片名列表：** 请求参数、只读变化的规则和整份重读的条件见设计文档第二节第 1 点。存在 Caches 目录，按「服务器地址 + 用户」的 SHA-256 分目录（和 `TVDanmakuHost` 的弹幕缓存同一种命名）；**退出登录时删除**（`TVAppModel.logout`）。登录后（`commitServer`）在后台任务里下载。
- **接进搜索：** `libraryItems(in:search:)` 有搜索词而且片名列表可用时：
  1. 本机按这个库的类型（`IncludeItemTypes` 那一串）找出命中的片，最多 200 部。
  2. 用 `Ids=` 加这个库的 `ParentId`、`Recursive=true` 让服务器筛掉不属于这个库的（不带图片和观看状态的轻请求）。
  3. 结果的顺序是「照输入的字直接匹配到的 → 服务器自己的结果 → 靠拼音或谐音找到的」，去重。海报墙每批 80 部，翻页时顺序要保持一致：做法见 `librarySearch.js` 的 `items()` 和 `fill()`。
  4. 片名列表还没下载完、或任何一步失败时，退回现在的做法。
- 这一步做完后可以考虑给 Apple TV 加一个不限媒体库的搜索入口，现在没有。

## 5. 版本和文档

版本号、CHANGELOG、发布说明和 Wiki 的用户说明都还没有动，等确定随哪个版本发布再写。Wiki 里只改了「引用来源与鸣谢」（加了 Unihan 和 OpenCC）。

## 6. Mac 那边做了什么（2026-12-02）

在 Mac（macOS 27.2，Xcode 27 的 SDK）上做的，改动提交在 `claude/library-search`。**都没有上真机。** 三个平台都连过用户自己的服务器（Emby 4.10.2.0；用户同意后做的，只读取和搜索）：Mac 用真实客户端，iPhone 和 Apple TV 用模拟器。下面每一项都写明是在什么上面验证的。**有两处请 PC 那边留意**（都在第 3 节）：iPhone 的拼音键盘在字母上屏前按首字母搜不到，用户同意后已经改了共用的匹配（`native/librarySearch.js` 也动了）；手机布局的侧边菜单里没有搜索，PC 那边核对后确认 Emby 原版就是这样，不是这次改出来的。

### 第 2 节：Mac 的 Qt 版

- **编译和 CTest：** 编译通过。`test_library_search` 通过。整套串行 CTest 105 项里 103 项通过（470 秒）。失败的两项都和搜索无关：`test_mpvconf_editor_webengine` 是 Mac 上早就有的失败（239 对 240 行，3.1.1 的发布说明里记过）；`test_appupdater` 的 `repeatedPrefixesDoNotRefillRetryBudget(weak-etag)` 这次读到的重试次数是 2 不是 3，单独重跑两次都通过。
- **真实客户端 + 夹具页**（隔离配置；不是真实 Emby）：页面是 `apple/Tests/fixtures/search.html`，由 `apple/tools/fixture_server.py` 提供，它给搜索脚本一个和 Emby 页面一样的连接，服务器只会从片名开头匹配。走通了：
  1. 首次登录下载 6 部片名（一次整份读取，加一次「认不认 `MinDateLastSaved`」的试探），IndexedDB 里有一条记录，页面控制台有一行 `library search knows 6 titles`。
  2. `jjdjr`、`巨人`、`changan`、`長安`、`鲁鲁修` 都搜到对应的片，`没有这部` 没有结果。
  3. 同一个连接上再建一个搜索（相当于重启后）：从 IndexedDB 读出 6 部，没有发请求。
  4. 关掉「增强媒体库搜索」（`api.settings.setValue`）：`jjdjr` 没有结果，`进击` 和服务器一样，IndexedDB 里的记录被删；再打开，重新下载并存回。
  5. 退出登录后记录被删。
- **真实客户端 + 用户自己的服务器**（Emby 4.10.2.0；用户同意后做的，只读取和搜索，没有改名、加片、删片、扫库，也没有退出登录）。测试客户端用隔离配置，登录是把已安装客户端的网页存储复制一份进去，测试结束时连同临时配置一起删除。
  1. 登录后下载了 2961 部片名（两页，加一次试探），IndexedDB 里一条记录，条数相同。
  2. 从片库里随机取片名现做了 15 个搜索：片名中间的三个字、把这三个字换成繁体、前三个字的全拼、整个片名的首字母、把第二个字换成同音字，各 3 个。15 个都搜到了要找的片（14 个排第一，1 个排第二）；同样的词直接问服务器，一个也搜不到。
  3. 在 Emby 自己的搜索页（`list/list.html?type=search`）里把这 15 个词逐个打进搜索框：要找的片都在海报墙第一张，类型标签（热门结果、影片、节目、集）正常；搜不到的词显示「未找到符合您搜索条件的项目。」
  4. 关掉「增强媒体库搜索」：15 个词的结果都和服务器自己的一样，IndexedDB 里的记录被删；再打开，重新下载 2961 部并存回。
  5. 侧边栏（在媒体库页面上看的；客户端自己的首页上没有 Emby 的侧边栏）：截图确认展开的侧边栏里是「首页」「搜索」两个入口，顶部没有搜索框。用鼠标点「搜索」打开了搜索页，搜索框在。
- **没有确认的：**
  - **打开搜索页后光标在不在框里。** 测试窗口里时在时不在：用脚本点入口 3 次里 2 次在框里，用鼠标点 2 次都不在（看过一次，焦点留在被点的入口上）。测试窗口里网页认为没有鼠标（`(pointer: fine)` 不成立，虽然这台 Mac 配了触控板），Emby 用的不是平时的桌面布局，所以这一条要在正常窗口里看一眼。
  - 收起的侧边栏：同样因为布局不同，没有在真实的收起状态下点过。
  - 退出登录后清除：在夹具页上验证过；连用户的服务器时不能退出，否则已安装的客户端也会掉线。
  - 用网页检查器看 IndexedDB、在设置页里点那个开关（都是用页面脚本做的）。
- **顺带看到的两件事**（都没有深究）：这次运行的客户端日志文件里没有网页控制台的输出，所以第 2 节说的那行日志是在页面控制台里确认的，不是在日志文件里；用调试端口的 `Page.navigate` 连续跳转时，每隔一个文档的页面脚本不执行（页面元素都在，`<script>` 不在 DOM 里），所以检查脚本没有用「重新载入」那一步。

### 第 3 节：iPhone／iPad

- **第 1 步：** `python3 apple/tools/generate_project.py` 之后，`apple/Generated/Web/manifest.json` 的 `scripts` 里 `librarySearchData.js`（第 28 个）、`librarySearch.js`（第 29 个）排在 `embycompat.js`（第 30 个）前面。
- **模拟器上的界面测试**（新加的 `apple/UITests/LibrarySearchTests.swift`，同一个夹具页；iPhone 18 Pro 和 iPad Pro 11 英寸，iOS 27.2，都通过）：
  - **WKWebView 里的 IndexedDB 可用。** 首次登录下载并存了一条记录；把应用关掉重开（保留配置）后，片名列表在发任何列表请求之前就有 6 部，马上能搜；随后只发了「变化」和「总数」两个请求，没有整份重下。
  - **设置页里能看到并切换「增强媒体库搜索」**（在「客户端」分类里，排在「启动时检查更新」后面）。关掉后片名列表和本机记录都没有了，搜索回到服务器自己的结果；再打开，重新下载。
  - 在搜索框里打 `jjdjr`、`巨人`、`changan`、`鲁鲁修` 都搜到对应的片。退出登录后本机记录被删。
- **整套界面测试**（iPhone 18 Pro 模拟器，共 28 项）：见本节最后的「模拟器整套测试」。
- **模拟器 + 用户自己的服务器**（iPhone 18 Pro；用户自己在模拟器里登录）。新加的 `apple/UITests/SignedInSearchTests.swift` 在应用已登录的状态下操作 Emby 自己的搜索页，不给搜索词时跳过。12 个词逐个打进搜索框，要找的片都显示出来：首字母 3 个、片名中间的字 2 个、繁体 2 个、全拼 2 个、谐音 3 个。进搜索页的路是首页的「查看更多」→ 媒体库页面底部标签栏的「搜索」；进去以后搜索框没有自动拿到焦点，键盘不会自己弹出来。
- **手机布局的侧边菜单里没有搜索，Emby 原版就是这样。** 点左上角菜单滑出来的侧边菜单里只有「首页」和各个媒体库，手机上搜索从底部标签栏进。Mac 这边起初以为是这次的样式把搜索框藏掉的，请 PC 那边和用户定。PC 那边（2026-12-03）对照 Emby 4.10.2.0 原版的样式 `modules/navdrawer/navdrawer_nontv.css` 确认不是：原版在滑出来的（不固定的）侧边菜单里本来就藏着搜索框（`.mainDrawer:not(.drawer-docked) .navDrawerSearchForm{display:none!important}`），页面窄于 50em 时也藏着「搜索」入口（`@media not all and (min-width:50em){.drawer-search{display:none!important}}`）。这次的样式没有改变手机上的样子，不需要另外决定。这是读样式得出的，没有拿不带这次改动的客户端在手机上对比过。
- **第 3 步，屏幕键盘打拼音：发现字母上屏前按首字母搜不到，已修。**
  - **现象：** 用模拟器的简体拼音键盘在真实的搜索页里逐键打 `xrhh`，字母还没上屏时输入法交给页面的是用空格隔开的 `x r h h`。搜索把每个字母当成一个单独的词，片名或原名里同时含这几个字母的片算「照输入的字找到的」排在最前面，按首字母对上的那部片排到它们和服务器的结果之后，这一页里没有出现。打全拼（`xia ri huan hun`）时没有这个问题。上屏前后页面都没有出错。
  - **改法（用户同意后做的）：** `TitleIndex.match` 里，用空格分开的词中只要有一个是单独一个字母（a–z），就不再做「几个词分开匹配」，整串只当成一个词。`native/librarySearch.js` 和 AppleCore 的 `TitleIndex.swift` 一起改了，两边的测试加了同样的几行，对照数据重新生成（多了三种带空格的拼音输入）。代价：带单独一个字母、又倒着写的搜索搜不到了（`计划 a` 找不到「A计划」，`a 计划` 仍然能）。
  - **复验：** 同一个操作在真实的搜索页上，字母未上屏时就显示出要找的片（`SignedInSearchTests` 新加的一项，要给 `TIGEREST_SEARCH_PINYIN`）。夹具页上也加了一项不依赖真实服务器的（`LibrarySearchTests`，用拼音键盘打 `jjdjr`）；为了让它在没有这个修正时确实失败，夹具片库加了一部含 j、d、r 的英文片名，片库从 6 部变成 7 部（上面 Mac 那一段记的 6 部是当时的数）。模拟器没有简体拼音键盘时这两项会跳过。
- **没有验证的：**
  - 真机。
  - 在真实服务器的页面上切换设置（夹具页上验证过；真实页面顶部的「客户端」按钮在辅助功能里读不到名字，测试没有点到它）。
  - iPad 没有连真实的服务器，只在夹具页上跑过。

### 第 4 节：Apple TV

已经做了，做法和与网页脚本不同的地方写在[设计文档](../specs/2026-12-01-library-search-design.md)第二节第 4 点。这里只列和上面第 4 节的建议不一样、或者要注意的：

- 字表、匹配、测试都照建议做了。除了点名的四项，`tests/test_library_search.js` 的前两项（字表、折叠）也搬了；另外加了一份由 JS 算出的对照数据，Swift 逐条比对（320 次搜索、567 个折叠字符串），还单独跑过 6 千、3 万、10 万部片名的大样本，全部一致。**以后改 `native/librarySearch.js` 的匹配或者重新生成字表，要跑一次 `node apple/tools/library_search_cases.cjs` 并把生成的文件一起提交**，不然 AppleCore 的这项测试会失败。
- 折叠的小写没有用 `lowercased()`：它和 JavaScript 在希腊字母词尾的 Σ 上结果不同，改用了不带语言规则的 `lowercased(with:)`。
- 片名列表按建议存在 Caches、退出登录时删除、登录后在后台下载。多做了一点：在服务器列表里忘记一台服务器时也删它的列表。
- 只对会话里已经确认是 Emby 的服务器启用。
- 接在 `libraryItems(in:…search:titles:)` 上，`TVAppModel` 把当前账号的片名列表传进去。顺序、每批 80 部和翻页都照 `items()`、`fill()`；海报墙换排序时服务器自己那一段会按新的排序重读。
- **没有做的：** 不限媒体库的搜索入口；播放设置里的开关（Apple TV 上这个功能一直是开的）。
- **测试：** AppleCore 158＋3 项通过（原来 142＋3）；`python3 apple/Tests/run_tv_home_model_tests.py` 45 项通过（原来 42），新加的 `TVLibrarySearchTests` 用真的 `TVAppModel` 和 `EmbyClient` 对着一个只会从开头匹配的假服务器，搜 `巨人`、`jjdjr`、`長安`、`changan`、`鲁鲁修` 都得到对应的片，退出登录后列表文件被删，Jellyfin 和没有识别出类型的会话不请求片名列表。Apple TV 4K 模拟器上的界面测试 13 项里 11 项通过、2 项按设计跳过（和改动前一样）；模拟器构建的包里有 `Web/library_search_tables.json`。
- **模拟器 + 用户自己的服务器**（Apple TV 4K 模拟器；本机临时签名的构建，否则登录存不进钥匙串；用户自己登录）。新加的 `apple/TVUITests/TVSignedInSearchTests.swift` 用遥控器从首页进媒体库，在「搜索这个媒体库」里输入并提交，不给搜索词时跳过。两个媒体库里的 6 个词都在海报墙上显示出要找的片：首字母 2 个，片名中间的字、全拼、繁体、谐音各 1 个；搜不到的词海报墙是空的。这些词直接问服务器都搜不到（在 Mac 上核对过）。
- **没有验证的：** Apple TV 真机；真机上的速度；退出登录后列表被删（模型测试里验证过，这里没有退出）。

### 模拟器整套测试

iPhone 18 Pro 模拟器上把 28 项界面测试整套跑了两遍，看共用脚本的改动有没有碰到别的功能。每一遍里新加的搜索测试、引导的 4 项和其余大多数都通过，2 项按设计跳过，离线下载那一项照旧不通过（未签名的模拟器构建写不了钥匙串，3.1.1 时就是这样）。另外有播放相关的测试没等到应用「动画结束」的通知，每次操作白等 60 秒，12 秒的片段早就播完了：

| | 因此不通过的 | 因此变慢但通过的 |
| --- | --- | --- |
| 第一遍 | `testTouchLockRequiresLongPressToUnlock` | `testQueueSelectionUsesWebPlaylistId`（801 秒） |
| 第二遍 | `testSpacePausesAfterOSDAutoHideWithoutReloading` | `testBundledArtSettingsDanmakuAndReturnTransition`（138 秒） |

这四项单独重跑都按正常时间通过（其中空格那一项单独重跑时先失败过一次，之后两次通过）。每一遍出问题的不是同一项；3.1.1 的 iPad 整套测试里出现过同样的等待超时，当时的 iPhone 整套里没有。原因没有查明，不能确定和这条分支有没有关系：两遍跑的时候这台 Mac 都很忙（测试自己的负载之外，系统的 `fseventsd` 和 `cloudd` 一直占着一个多核）。iPad 模拟器上只跑了新加的搜索测试，没有跑整套。
