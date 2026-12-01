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
