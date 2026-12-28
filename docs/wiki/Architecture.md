# 技术原理

这一页介绍 Tigerest Theater 的实现方式：五个客户端各用什么技术、哪些代码是共用的，以及播放、一起看、评论、弹幕和更新的数据怎样流动。内容对应 2.9.5；Windows 的 VFG、RTX 视频增强和专业模式，以及一起看的跳转、换集和关键帧对齐对应 3.0.0；手机和平板的原生页面，以及一起看等人的规则对应 3.5.0。日常使用不需要读这一页，操作说明见[教程首页](https://github.com/Tigerest/Tigerest-Theater/wiki/Home)。

## 总览

```mermaid
flowchart TB
  subgraph clients["Tigerest Theater 客户端"]
    W["Windows<br/>Qt + libmpv"]
    M["Mac<br/>Qt + libmpv"]
    A["Android<br/>WebView + Qt Quick + libmpv"]
    P["iPad / iPhone<br/>WKWebView + Qt Quick + MPVKit"]
    T["Apple TV<br/>SwiftUI + MPVKit"]
  end
  E["你的 Emby／Jellyfin 服务器<br/>媒体库、账号、播放地址、进度"]
  S["大河社区服务<br/>评论 · 消息 · 弹幕 · 一起看 · 签名版本列表"]
  G["GitHub Releases<br/>安装包；版本信息备用"]
  CDN["网盘 / CDN<br/>服务器 302 跳转时"]
  D["弹幕来源"]
  clients -->|"网页界面、接口、视频流"| E
  clients -->|"评论、消息、弹幕、房间、检查更新"| S
  clients -->|"下载安装包（经加速镜像）；版本列表不可用时检查更新"| G
  E -.->|"302"| CDN
  S --> D
```

- **客户端不带媒体，视频也不经过本项目的服务。** 播放器直接从你连接的 Emby 或 Jellyfin 服务器拉流；服务器把请求 302 跳转到网盘或 CDN 时，播放器跟着跳转。媒体库、账号权限和观看进度都由 Emby 管理。
- **社区服务**是本项目自己维护的服务端，源码不随客户端公开。评论、消息、弹幕网关、共享弹幕匹配和一起看运行在同一个进程里，只处理文字、匹配关系和房间状态，不接触视频流。社区服务暂时不可用时，浏览和播放不受影响。
- **更新检查**先读社区服务签名的版本列表，连不上或验签失败时再读 GitHub Releases 的公开接口；安装包从 GitHub 发行页下载（经加速镜像），按 GitHub 给出的 SHA-256 核验。见下文[更新](#更新)。
- **加密连接：** 2.9.5 起，大河专属服务器的公网连接（Emby 网页、评论、弹幕、一起看和版本列表）都走 HTTPS；在 NAS 所在的局域网里仍然直接连接。保存了旧公网地址的专属服务器配置在启动时换到新地址，自建服务器模式里手动填写的地址不改。新地址对网页来说是另一个网站，所以网页端的 Emby 登录要重新做一次；Apple TV 不用网页，登录随地址一起迁移。iPhone、iPad 与 Apple TV 在系统层面（ATS）也不允许以明文连接公网。

## 代码在哪里

客户端源码都在[项目仓库](https://github.com/Tigerest/Tigerest-Theater)里：

| 目录 | 内容 | 用于 |
| --- | --- | --- |
| `src/` | Qt / C++ 桌面程序：窗口、原生页面（`src/ui/native/`，3.3.8 起）、播放器组件、设置、更新器、评论桥、RIFE 控制 | Windows、Mac；原生页面也用于 Android、iPad／iPhone（3.5.0 起） |
| `mobile/` | 把 `src/ui/native/` 的原生页面放进手机和平板应用：建立页面、和网页交换数据和命令（3.5.0 起） | Android、iPad／iPhone |
| `native/` | 注入 Emby／Jellyfin 网页的扩展脚本：播放器插件、首页、评论、一起看、设置页、更新提示，以及给原生页面准备数据的脚本（3.3.8 起） | Windows、Mac、Android、iPad／iPhone |
| `resources/mpv/` | 内置 MPV 配置和 Lua 插件：uosc 控制栏、uosc_danmaku 弹幕、画质菜单、播放统计 | Windows、Mac |
| `android/` | Kotlin 应用：网页宿主、原生桥、播放器、手势、弹幕、更新 | Android |
| `apple/Core/` | AppleCore Swift 包：Emby／Jellyfin 接口、首页数据、评论、弹幕匹配与排版、设置规则 | iPad／iPhone、Apple TV |
| `apple/App/` | iPad／iPhone 通用应用：网页宿主、原生桥、播放器、下载、弹幕 | iPad／iPhone |
| `apple/TV/` | Apple TV 的原生界面与播放 | Apple TV |
| `apple/NativeRIFE/` | iPad 的 RIFE 视频滤镜 | iPad |

桌面程序沿用 [Jellyfin Desktop](https://github.com/jellyfin/jellyfin-desktop) 的 Qt 架构改造而来。播放内核在各平台都是 [MPV](https://mpv.io/)：桌面使用 libmpv，Android 使用 [mpv-android](https://github.com/mpv-android/mpv-android) 正式包中的 libmpv，iPad 和 Apple TV 使用 [MPVKit](https://github.com/mpvkit/MPVKit)。各平台依赖都固定版本并记录哈希。

## 共用的网页界面

Windows、Mac、Android 和 iPad／iPhone 都打开服务器自带的网页端：连接 Emby 时是 Emby 网页，连接 Jellyfin 时是 Jellyfin 网页。客户端打开服务器的 `web/index.html`，在页面自己的脚本运行之前注入本项目的扩展脚本。所以登录、直播这些页面，以及关掉「原生页面」以后的浏览、搜索和详情，都跟随服务器版本（Emby 兼容 4.8–4.10，Jellyfin 兼容 10.9–12.2，包括 12.2 的 Modern 与 Legacy 两种布局），而沉浸式首页、评论区、一起看、「播放器设置」分组和更新提示是扩展脚本加上去的。

首页、海报墙、新番时间表、作品页和单集页改由客户端用 Qt Quick 画（Windows、Mac 和 Android 上盖在网页上面，iPad／iPhone 上画在透明的网页后面）：Windows 和 Mac 连接 Emby 时 3.3.8 起、连接 Jellyfin 10.9 及以上版本时 3.4.0 起，Android 和 iPad／iPhone 3.5.0 起。3.5.0 起，搜索、收藏、人物、合集、音乐、照片等其他媒体库也在同一套海报墙里。网页仍在下面运行：登录、读取片库、播放队列、右键菜单里的服务器命令都由它完成，扩展脚本把数据整理好交给原生页面；Jellyfin 的路由、消息和菜单与 Emby 不同，由 `jellyfinPages.js` 换成同一种说法。设置、消息、评论、一起看这些窗口仍是网页，打开时升到原生页面上面。在设置里关掉「原生页面」时，或显卡画不了时，显示的就是网页。四个平台用同一份 QML 页面；手机和平板上，网页把整理好的数据经原生层转交给 Qt Quick，大媒体库分块传输，服务器页面重新载入或换服务器时清空旧状态。播放视频时原生页面暂停，退出播放后停在原来的位置。

3.2.0 的媒体库搜索增强（只在连接 Emby 时启用）也是扩展脚本做的，不改服务器：`native/librarySearch.js` 登录后用用户自己的登录分页读取他能看到的电影、剧集、合集和视频的片名与原名，整理好后存在网页的 IndexedDB 里，每个「服务器 + 用户」一条，退出登录时删除；之后按 `MinDateLastSaved` 只读变化，再核对总数，对不上时整份重读。片名和搜索词都先「折叠」再比较：去掉标点和空格、全角转半角、转小写，繁体字和日文汉字换成简体；拼音和多音字也在本机比对。字表在 `native/librarySearchData.js`，由 `tools/generate_search_tables.py` 从 Unihan 的读音数据和 OpenCC 的繁简、日文新字体表生成，随客户端发布，不联网。脚本只包住当前连接的 `getItems` 和 `getItemTypes`：带搜索词的请求先在本机匹配，再用 `Ids=` 向服务器取找到的片（图片和观看状态由服务器给），和服务器自己的搜索结果合并排序；带其他筛选条件（比如在某个媒体库里搜）时先让服务器按同样的条件筛一遍，所以筛选、权限和搜索页本身仍是 Emby 的，Emby 的页面一行不改。本机没找到或取片失败时，请求原样交给服务器。Apple TV 是原生界面，用 Swift 把同一套匹配、片名列表和合并顺序移植到了 `apple/Core/Sources/AppleCore/Search/`，接在海报墙的「搜索这个媒体库」上。

Windows 2.9.5.5 起，连接 Emby 4.8–4.10 时，客户端在解析网页的过程中去掉服务器额外写进 `index.html` 的脚本和样式表（例如 emby-crx）。这些版本的原版网页只有内联 importmap 和 `apploader.js` 两个脚本，其余模块由 `apploader.js` 在解析完成后加载，所以不受影响。其他版本和 Jellyfin 的网页不做改动。

两种网页加载扩展的方式不同：Emby 把功能注册成 AMD 模块（`embycompat.js`），Jellyfin 通过自己的 NativeShell 插件接口创建插件（`jellyfinPlugin.js`），并按地址里的 hash 而不是 Emby 的页面管理器切换视图。扩展脚本据此分别接入首页、转场和播放器；同一份播放器插件在两边都注册为 MPV 播放器。

```mermaid
flowchart TD
  start["启动客户端"] --> chooser["随包的服务器选择页"]
  chooser -->|"读取 /System/Info/Public 识别 Emby 或 Jellyfin"| load["打开服务器的网页端"]
  load --> inject["页面开始加载时注入扩展脚本<br/>只对已保存的服务器地址生效"]
  inject --> compat["兼容层<br/>Emby 4.8–4.10 · Jellyfin 10.9–12.2"]
  inject --> players["播放器插件<br/>向网页注册 MPV 视频和音频播放器"]
  inject --> features["首页 · 评论 · 一起看 · 设置页 · 更新提示"]
  players -->|"window.api.player"| bridge["原生桥"]
  features -->|"window.api.system / settings"| bridge
  bridge --> native["原生功能<br/>MPV、设置存储、安全存储、评论请求、下载、更新"]
```

四个平台运行同一份扩展脚本。脚本只调用 `window.api` 这一组接口，各平台在背后用自己的方式实现：

| 平台 | 网页引擎 | 页面与原生之间怎样通信 |
| --- | --- | --- |
| Windows / Mac | QtWebEngine（Chromium） | Qt WebChannel：C++ 组件直接注册成页面里的对象 |
| Android | Android System WebView | 页面开始加载时注入脚本；用 WebMessageListener 收发 JSON 消息，由 androidBridge.js 包装成同样的 `window.api` |
| iPad／iPhone | WKWebView | 用 WKUserScript 注入脚本；用 WKScriptMessageHandler 接收、`callAsyncJavaScript` 回传，由 ipadBridge.js 包装成同样的 `window.api` |

原生层在启动时告诉页面本平台有哪些能力（能否下载、能否补帧、能否自动安装更新等），脚本据此显示或隐藏对应功能。Android 和 iPad／iPhone 构建时从 `native/` 复制这些脚本，不另写一份。

原生桥只接受当前服务器来源、主框架页面发来的消息。切换服务器或页面重新加载时，上一页还没完成的请求一律作废，旧页面的回复不会送到新页面。

## 播放链路

```mermaid
sequenceDiagram
  participant U as 用户
  participant W as 网页播放管理
  participant P as MPV 播放器插件
  participant N as 原生播放器 libmpv
  participant E as Emby／Jellyfin 服务器
  U->>W: 点击播放
  W->>E: 请求 PlaybackInfo
  E-->>W: 播放地址
  W->>P: 交给已注册的 MPV 播放器
  P->>P: 本服务器地址缺令牌时补上
  P->>N: 加载地址和起始位置
  N->>E: 拉流
  E-->>N: 视频数据，或 302 跳到其他主机
  N-->>P: 播放、进度、结束等事件
  P-->>W: 转成网页播放器事件
  W->>E: 回报播放进度和观看状态
```

- 网页的播放管理器（Emby 与 Jellyfin 的流程相同）通过 PlaybackInfo 选择媒体源、音轨、字幕以及直接播放还是转码，并负责播放队列、上一集和下一集，以及向服务器回报进度。客户端向它注册一个 MPV 播放器，接管真正的解码和显示。
- **选集：** 从剧集页继续看下一集时，Emby 只把这一集排进队列。2.9.5 起队列里只有一集时，扩展脚本（`inputPlugin.js`）向服务器取这一季的各集放进播放列表并标出当前集；在列表里选别的集或按上一个／下一个，就从那一集重新开始播放。队列里本来就有多集时，3.3.7 起在前面补上这一季已经放过的各集，特别篇按集号排，续集性质的特别篇接在那一季后面（连接 Emby 时）；播放列表、多选播放和随机播放仍按 Emby 的队列。
- **令牌：** 服务器给的播放地址不带令牌时（Emby 关闭了 AddApiKeyToDirectStreamUrl），插件只给与当前服务器同一来源的地址补上令牌，其他主机的地址原样交给播放器。桌面端再把令牌从地址里移到 `Authorization` 请求头；MPV 跟随 302 跳到其他主机时会丢掉这个请求头，所以令牌不会发给网盘或 CDN。日志里的令牌会被打码。
- **字幕：** 内嵌字幕由 MPV 直接读取；Emby 的外挂字幕按地址交给 MPV 加载。ASS 字幕由 libass 渲染，保留脚本自带的样式和字体。
- **画质预设：** 桌面、iPad 和 Apple TV 的画质档位是一组 MPV 着色器和缩放参数，在播放器里切换，不改变 Emby 返回的视频。

## 本地视频（Windows 与 Mac）

2.9.5 起桌面端可以不连服务器直接播放本机的视频文件：

- **文件从哪来：** Windows 从启动参数里取文件（资源管理器的「打开方式」、拖到程序或快捷方式上）。客户端已经开着时，后启动的进程在创建 WebEngine 之前，通过本机进程间通道把文件交给已运行的进程，然后退出（`UniqueApplication`），所以不会多开一个窗口。Mac 的访达用 Apple Event 把文件交给正在运行的进程，客户端在 `QFileOpenEvent` 里接收；启动过程中到达的文件算作启动文件，服务器选择页不会自动连接上次的服务器。两边也都可以从「打开本地视频」的文件对话框选择；3.4.0 起还可以拖进开着的窗口，放片时也由客户端接收，不交给 MPV。
- **播放列表：** `LocalMedia` 把单独打开的一个文件扩展成同一文件夹里的视频，按文件名排序，数字按数值比较（第 2 集在第 10 集前）；一次打开多个文件时只排这些文件。
- **播放：** 列表交给扩展脚本 `localPlayer.js`，它用同一个 MPV 播放器插件播放，并把列表作为网页播放器的队列公布，uosc 的播放列表和上一个／下一个都回到这里。本地播放不请求媒体服务器、弹幕和社区服务，也不上报进度；离线下载的视频走同一流程。
- **文件关联：** 安装版只把 24 种视频扩展名登记为「打开方式」的候选，不改默认程序；Mac 在应用的 Info.plist 里声明为备选（Alternate）处理程序，同样不抢默认播放器。

## 各客户端

### Windows

```mermaid
flowchart TB
  subgraph window["主窗口 Qt Quick"]
    chrome["自绘标题栏"]
    web["WebEngineView<br/>服务器网页 + 扩展脚本"]
    pages["原生页面<br/>首页 · 海报墙 · 新番时间表 · 作品页"]
    video["视频区域<br/>MPV 原生子窗口"]
  end
  web <-->|"WebChannel"| comps["C++ 组件<br/>player · settings · system · window · input"]
  web <-->|"片库数据、操作"| pages
  comps --> mpv["libmpv"]
  mpv -->|"GPU-Next 渲染"| video
  mpv --> lua["Lua 插件<br/>uosc 控制栏 · uosc_danmaku 弹幕 · 画质菜单 · 统计 · 专业模式数据"]
  mpv -.->|"开启 RIFE 时"| vs["VapourSynth 滤镜<br/>vs-mlrt + TensorRT"]
  mpv -.->|"开启 VFG 时"| vfg["VapourSynth 滤镜 tigerest-vfg-vs<br/>程序目录或 RIFE 扩展的 VapourSynth + NVIDIA 运行库"]
  mpv -.->|"开启 RTX 视频增强时"| rtx["d3d11vpp 滤镜，排在最后<br/>显卡驱动做 VSR / RTX Video HDR"]
  comps --> upd["更新器<br/>GitHub Releases"]
  comps --> store["Windows 凭据管理器<br/>保存评论登录"]
```

- **网页层：** 使用自建的 QtWebEngine 6.9，带本项目的补丁，例如把窗口所在屏幕的刷新率交给网页合成器，界面动画不再固定 60 帧。
- **视频层：** 默认由 MPV 的 GPU-Next 直接渲染到嵌在主窗口里的原生子窗口（`--wid`），播放时由 uosc 接管鼠标和键盘，网页在下面保持就绪，停止后立即回到媒体库。「libmpv Render API 兼容模式」改为把画面渲染进 Qt 场景，用于排查兼容问题。
- **播放控件和弹幕**由 MPV 里的 Lua 插件绘制，不是网页元素：uosc 提供控制栏和菜单，uosc_danmaku 用 MPV 的 ASS 叠加层显示弹幕。
- **配置档：** 每个配置档有独立的设置、网页数据和日志。安装版放在 `%LOCALAPPDATA%\Tigerest Theater`，便携版放在程序目录的 `data`。
- **RIFE：** 可选的 NVIDIA 扩展包含 Python、VapourSynth、vs-mlrt（TensorRT）和三个模型。开启后 MPV 通过 VapourSynth 滤镜把视频交给推理链；第一次使用某个模型和尺寸时构建 TensorRT 引擎并缓存。客户端负责下载、校验扩展和判断片源是否符合条件。
- **VFG（3.0.0 起）：** 同样是 MPV 的 VapourSynth 滤镜。`tigerest-vfg-vs` 插件和脚本随包放在程序目录的 `vfg`，从 `vfg\nvidia` 加载 NVIDIA 的 Video Effects 运行库（原样随包分发，打包时逐个文件核对锁定的哈希）。它跑在私有的 Python 和 VapourSynth 上：一个进程只能加载一份，启动关卡在创建 MPV 之前选定——RIFE 扩展的运行库验证通过就用扩展的，否则用程序目录 `vapoursynth` 里随包的那份（3.1.0 起；CPython 嵌入包和 VapourSynth 便携包原样分发，和扩展里的是同一版本，打包时逐个文件核对锁定的哈希，许可文件在 `licenses\vapoursynth`）。加滤镜前客户端检查这些文件、VapourSynth 运行库是否已加载、显卡的 CUDA 算力（至少 8.9，即 RTX 40 系起；有 RIFE 扩展的探测结果就用它，否则直接问 NVIDIA 驱动）和解码方式（滤镜从内存取帧，要软解或回读）；这一集的 RIFE 随之让出。滤镜把画面转成 RGB 交给 NVIDIA 的帧生成，再转回原来的格式；杜比视界、隔行和变帧率的输入只重复原帧（HDR10 和 HLG 3.3.5 起照常生成）。
- **RTX 视频增强（3.0.0 起）：** VSR 和 RTX Video HDR 由显卡驱动在 D3D11 视频处理器里完成。客户端在滤镜链里加 MPV 的 `d3d11vpp` 滤镜：VSR 用 `scaling-mode=nvidia` 和按屏幕分辨率算出的放大倍数（最多 4 倍），RTX Video HDR 用 `nvidia-true-hdr`。RIFE、VFG 和 SVP 的滤镜从内存取帧，而 d3d11vpp 把画面留在显存里交下去，所以客户端始终把它挪回滤镜链最后。每个视频开始后按它的尺寸和当前屏幕重新计算；驱动没有接受时，客户端从 MPV 日志里读出原因，显示在专业模式里。
- **专业模式（3.0.0 起）：** 面板是扩展脚本 `native/proMode.js` 画的，原生层把视频子窗口缩到面板报告的区域里。MPV 里的数据脚本 `tigerest_pro.lua` 只在模式开着时工作：每 0.5 秒把渲染统计（各渲染步骤的耗时、帧率、丢帧、缓存、音频参数和滤镜链）写进 MPV 的 `user-data`，面板显示的选项一有变化也写一次，客户端观察这两个属性转给页面。CPU 与 GPU 占用由客户端每秒采样：GPU 读 Windows 性能计数器「GPU Engine」的利用率，CPU 按系统的处理器时间计算。面板里的改动通过原生桥直接写给正在播放的 MPV；「保存」时画质参数和着色器链经 mpv.conf 编辑器的同一套接口写进画质档位，其他写进客户端设置。
- **打包：** CMake + MSVC 构建，Inno Setup 制作安装器；便携 ZIP 与安装版内容相同，都自带运行库。

### Mac

Mac 与 Windows 是同一套 Qt 代码，区别主要在视频输出和补帧：

- **独立播放窗口：** macOS 的 Cocoa 不支持 MPV 的 `--wid` 嵌入，所以默认使用独立的 GPU-Next 播放窗口（Metal），停止后回到媒体库窗口。
- **随包 RIFE：** 同样通过 MPV 的 VapourSynth 滤镜接入，但滤镜是本项目自己的插件：Core ML 负责推理，Metal 负责光流变形等图像处理。只处理 1080p、30 fps 以内的逐行恒定帧率视频（SDR，3.3.5 起也包括 HDR10 和 HLG；杜比视界除外），输出两倍帧率；其他视频原帧播放。
- **网页层：** 与 Windows 一样使用打过补丁的 QtWebEngine：补丁把播放窗口所在屏幕的 display link 交给 Chromium，网页动画跟随显示器刷新率（120 Hz 屏上约 120 帧）。Qt SDK 自带的引擎拿不到屏幕信息，只能固定 60 帧，所以打包脚本从验证过的发行包复制修补版引擎，前后核对它的 UUID，并把来源写进 `build-provenance.json`。
- **HDR：** 每次加载视频时，客户端检查播放窗口所在屏幕能否显示超过 SDR 白的亮度（EDR 余量）。能显示时（如 XDR 屏）关闭 MPV 的自动 ICC 配置，MPV 按片源选择 HDR10（PQ）交换链，并把 HDR 元数据交给 Core Animation，由系统映射到屏幕；普通 SDR 屏保留 ICC 色彩管理和 MPV 的色调映射。开始播放时用 MPV 的独立叠加层在右上角提示 4 秒输出方式，不占用弹幕插件使用的左上角消息位置。
- **更新：** 与 Windows 共用同一个 C++ 更新器和更新窗口，规则相同，只是选择 `arm64.dmg`，校验后打开 DMG。
- 评论登录保存在 Keychain。正式包只提供 Apple Silicon 版本，使用临时签名，未经 Apple 公证。

### Android

```mermaid
flowchart TB
  act["MainActivity"] --> host["网页宿主<br/>Android System WebView"]
  host -->|"注入 androidBridge.js 和扩展脚本"| page["服务器网页"]
  page <-->|"页面数据和命令（3.5.0 起）"| quick["原生页面<br/>Qt Quick"]
  page <-->|"WebMessageListener JSON 消息"| disp["桥接分发"]
  disp --> pc["播放控制<br/>libmpv + SurfaceView"]
  disp --> set["设置存储"]
  disp --> com["评论请求<br/>OkHttp + Android Keystore"]
  disp --> upd["更新<br/>下载 APK → 系统安装器"]
  pc --> ctl["原生控制栏与手势"]
  pc --> dm["原生弹幕层"]
```

- 一个 Activity 承载全部界面：最下面是网页，中间是 Qt Quick 画的原生页面（3.5.0 起；关掉「原生页面」时由网页负责浏览和详情），播放时原生播放层盖在最上面。Qt 用不了，或者没有在时限内准备好时，显示的就是网页。
- 系统因为内存不够结束网页进程时，应用不跟着退出：正在放的视频继续放，网页在之后重新载入（3.5.0 起）。
- libmpv 和 FFmpeg 动态库取自固定版本的 mpv-android 正式包，构建时核对哈希，并检查 16 KB 内存页对齐，以兼容使用 16 KB 页的新设备。
- 桥接请求按类型分线程：播放、设置和窗口操作在主线程上按顺序执行，避免旧影片的结束事件和新影片的加载交错；弹幕下载等网络请求在后台线程。
- 控制栏、手势（双击暂停、横滑跳转、亮度和音量、长按倍速、防误触锁）和弹幕都是 Kotlin 原生实现，不依赖 MPV 的 Lua 插件。
- 播放视频时由 `PlaybackOrientation` 决定屏幕方向：手机请求 `SENSOR_LANDSCAPE`（不受系统旋转锁定影响，重力只换横屏朝向），竖屏按钮请求 `PORTRAIT`；播放以外交还系统（`SystemRotationPolicy`）。开始播放时先转屏，再创建视频画面并加载，避免刚开播就重建输出和解码器；两集之间最多等 3 秒再转回去。
- 小窗用系统的画中画（3.2.2 起）：整个 Activity 缩小，mpv 继续画在原来的 SurfaceView 上。画布保持全屏时的大小，只整体缩放到画面填满小窗（`SmallWindow`），所以输出和解码器都不重建，进出小窗不黑屏。小窗里只留画面和字幕；网页在后面保持原来的尺寸，照常上报进度和切下一集。
- 锁屏、耳机和手表看到的播放状态（MediaSession）只在系统自己推算不出时上报：播放、暂停、停止、变速、跳转，或者卡顿让时间差超过 0.5 秒（`SessionClock`，3.2.2 起；以前每帧一次）。
- 没有小窗时，切到后台就暂停播放。暂不提供只留声音的后台播放、离线下载和 RIFE。
- 应用内保留脱敏的诊断日志，「上报问题」时可以附带，不需要 ADB。

### iPad / iPhone

2.9.4 起同一个应用改为 iPhone／iPad 通用包（`universal.ipa`，应用标识 `top.tigerest.theater.universal`）。下文所说的 iPad 同样适用于 iPhone：网页在 iPhone 上按窄屏排版，竖屏播放器的控制栏分成时间和按钮两部分，按钮排成三列（3.5.0 起）。

```mermaid
flowchart TB
  app["SwiftUI 应用"] --> host["网页宿主 WKWebView<br/>每个配置档独立的网站数据"]
  host -->|"注入 ipadBridge.js 和扩展脚本"| page["服务器网页"]
  page <-->|"页面数据和命令（3.5.0 起）"| quick["原生页面<br/>Qt Quick"]
  page <-->|"脚本消息"| bridge["原生桥"]
  bridge --> player["播放控制<br/>MPVKit + Metal"]
  bridge --> dl["下载与离线媒体"]
  bridge --> com["评论请求 + Keychain"]
  bridge --> upd["更新检查"]
  player --> ui["原生播放界面与手势"]
  player --> dm["原生弹幕层"]
  player -.->|"开启 RIFE 时"| rife["tigerest-rife 视频滤镜<br/>Core ML + Metal"]
```

- 随包的页面和资源通过自定义的 `tigerest://` 协议提供；扩展脚本只注入到当前服务器的页面。
- **原生页面（3.5.0 起）：** Qt Quick 编译成应用里的一个 framework，画在透明的 WKWebView 后面；设置、评论这些网页窗口打开时，触摸交给网页。播放画面仍是原来的 Metal 视图。
- **跳过片头（3.5.0 起）：** 片头的判断写在 AppleCore 里，iPad／iPhone 与 Apple TV 共用，条件和 Emby 自带的网页播放器相同。
- 播放、手势、弹幕和离线媒体是 Swift 原生实现。弹幕使用独立的显示时钟和文字图层缓存，与 Apple TV 共用 AppleCore 中的匹配和排版代码。
- **RIFE：** 编译成 MPV 的视频滤镜，排在字幕和着色器之前，在独立线程上运行，经过有上限的异步队列与播放线程交换画面。VideoToolbox 解码出的 NV12（8 位）和 P010（10 位）画面由 Metal 转换成模型需要的浮点 RGB：P010 的 16 位采样先换算成 8 位刻度的浮点值，保留 10 位精度，再走与 NV12 相同的计算，结果与固定版本 swscale 逐像素一致（误差在 1/4096 以内）。其他格式或 Metal 失败时退回 swscale。随后由 Core ML 推理生成中间帧。只处理 1920×1080、BT.709 SDR、23–30 fps 的视频，固定两倍；其他格式原帧通过。在 23.976 fps 下每帧的处理预算是 41.7 毫秒：CPU 转换要 9–16 毫秒，整帧会接近或超过预算，Metal 转换约 3 毫秒，整帧约 30 毫秒。
- **HDR：** 屏幕的 EDR 余量大于 1（iPad Pro）时，MPV 打开色彩空间提示，播放图层允许 EDR，HDR10 与杜比视界以 10 位 PQ 输出；其他 iPad 色调映射到 SDR。开始播放时在画面上提示输出方式。
- **音频：** 优先使用 MPV 的 avfoundation 输出（AVSampleBufferAudioRenderer），保留 5.1／7.1 的声道布局交给系统，AirPods 等设备可以做空间音频；以前的 RemoteIO 输出在这类线路上只拿到两个声道。音频会话声明多声道内容，耳机或 AirPlay 连接变化时重新协商声道数。
- **小窗播放（画中画，3.2.2 起）：** 系统的画中画只接受 `AVSampleBufferDisplayLayer` 这类图层，而播放画面由 MPV 画在 Metal 图层上。小窗期间不切换 MPV 的视频输出，解码器和声音都不重建：应用编译了一份加了几处调用的 `vo.c`，链接时代替 MPV 库里的那一份，每一帧可以送给 `gpu-next`、送给小窗图层，或者两边都送。小窗里的字幕由 CPU 混进画面（后台不能使用 GPU），HDR 和杜比视界按底层画面的颜色标记。进入后台而没有小窗时，和以前一样停掉视频解码，只留声音。
- **横竖屏（iPhone，3.2.2 起）：** 播放视频时应用只允许横屏，或者只允许竖屏，由播放器的按钮决定，所以系统的方向锁定不起作用。横屏时用加速度计判断手机哪一边朝上，只在两种横屏之间翻转。打开文件后发现画面是竖的，就改成竖屏。
- **键盘：** 接实体键盘时，方向键调音量、快进快退和按住倍速，空格播放／暂停；带修饰键的方向键保持系统作用。
- **更新：** 应用内只检查和提示新版本，版本信息同样先读社区服务签名的列表，连不上再问 GitHub。IPA 未签名，需要用自己的 Apple 身份签名安装，所以不能自动替换。

### Apple TV

tvOS 没有 WebKit，Apple TV 因此不加载服务器网页，全部界面用 SwiftUI 原生实现。

```mermaid
flowchart TB
  root["SwiftUI 界面<br/>首页 · 海报墙 · 详情 · 选集 · 评论 · 画质"] --> model["应用状态"]
  model --> core["AppleCore<br/>Emby／Jellyfin 接口 · 首页数据 · 评论 · 弹幕匹配"]
  core -->|"REST"| emby["Emby／Jellyfin 服务器"]
  core -->|"评论"| svc["社区服务"]
  model --> play["播放控制<br/>MPVKit + Metal"]
  play --> extra["字幕 · 弹幕 · 画质预设"]
  play -->|"回报进度"| emby
```

- 登录、首页、条目、PlaybackInfo 和进度回报由 AppleCore 直接调用服务器接口完成，与 iPad 共用同一个 Swift 包。AppleCore 从 `/System/Info/Public` 的产品名和版本号判断是 Emby 还是 Jellyfin，Jellyfin 下改用它的字段参数和条目类型。连接过的服务器保存在列表里，新地址确认可用后才替换当前会话。登录会话保存在 Keychain，不保存密码。
- 遥控器操作首页、海报墙和播放：播放和暂停、前后跳转 10 秒、上一集和下一集、选季选集。3.5.0 起还有音轨、倍速、声音偏移、章节、跳过片头和自动播放下一集；自动播放只在同一季里往下走，由客户端自己向服务器要下一集，不经过网页的播放队列。
- 画质分三档：原生、轻量增强、完整桌面滤镜。高帧率视频或持续掉帧时，轻量增强会临时降低当前视频的处理负载，选择本身不变。
- 播放器与 iPad 共用 MPV 引擎代码：音频同样优先使用 avfoundation 输出并声明多声道内容，AirPods 可以做空间音频；不启用 EDR 图层（tvOS 没有这个属性）。
- 不包含 RIFE 和一起看，也没有应用内更新检查。

## 一起看

一起看的客户端代码全部在共用扩展脚本里，所以 Windows、Mac、Android 和 iPad 用的是同一份实现：

- `watchTogetherClient.js`：REST 请求、WebSocket 连接、校时和断线重连；
- `watchTogetherSync.js`：同步引擎，让本机播放器跟上房间时间线；
- `watchTogether.js`：房间页、选片页、播放器里的提示。Android 3.0.0 起，提示由原生层按各自的时长画在画面上，HDR 直出时也看得到。

Apple TV 没有网页层，线上房间服务也还不接受 tvOS 客户端，暂不提供。

```mermaid
flowchart LR
  subgraph room["一起看服务（内存中）"]
    state["房间快照<br/>影片 · 播放状态 · 位置 · 时间锚点 · 版本号"]
  end
  A["成员 A"] <-->|"WebSocket：命令、状态、校时"| room
  B["成员 B"] <-->|"WebSocket"| room
  C["成员 C"] <-->|"WebSocket"| room
  A -->|"各自拉流、各自回报进度"| E["Emby 服务器"]
  B --> E
  C --> E
  room -->|"用每个成员自己的会话核对片源权限"| E
```

- **服务端是房间状态的唯一来源。** 它保存当前影片、播放状态，以及「某个服务器时刻对应的播放位置」这个时间锚点，按到达顺序处理命令再广播给所有人。房间只保存在内存里，服务重启后房间结束。
- **服务端不转发视频。** 每个成员各自从 Emby 拉流，各自回报观看进度。换片时服务端用每个成员自己的 Emby 会话核对能否播放新片，有人无权播放就拒绝换片。
- **身份：** REST 请求带当前大河 Emby 会话，服务端向 Emby 核实令牌的主人；WebSocket 连接使用一次性票据，令牌和票据都不放进网址。成员之间只能看到评论区的昵称、头像和客户端平台，看不到 Emby 用户 ID、设备 ID 或 IP。

### 一起开始

```mermaid
sequenceDiagram
  participant A as 成员 A
  participant S as 一起看服务
  participant B as 成员 B
  A->>S: 创建房间（选好的影片）
  S-->>A: 房间码和连接票据
  B->>S: 用房间码加入
  S-->>B: 连接票据
  A->>S: WebSocket hello
  B->>S: WebSocket hello
  S-->>A: welcome 房间快照
  S-->>B: welcome 房间快照
  Note over A,B: 连接后先连续校时，之后每 5 秒一次
  A->>S: 开始放映（用当前影片发换片命令）
  S->>S: 用每个成员的会话核对能否播放
  S-->>A: 进入等待，名单 A、B
  S-->>B: 进入等待，名单 A、B
  Note over A,B: 打开房间页的成员进入播放器，加载后停在同一位置
  A->>S: 状态 ready
  B->>S: 状态 ready
  S-->>A: 播放：从位置 P 开始，服务器时刻 T
  S-->>B: 播放：从位置 P 开始，服务器时刻 T
  Note over A,B: 各自换算成本机时间，在同一时刻开始
```

- **校时：** 客户端在本机时刻 t0 发出 ping，服务端在 r 收到、在 s 回复，客户端在 t3 收到回复。往返时间 = (t3 − t0) − (s − r)，时钟差 = ((r − t0) + (s − t3)) ÷ 2。客户端取最近 8 次中往返最短的一次作为时钟差，往返越短，估算越准。ping 同时充当心跳。
- **提前量：** 服务端把开始时刻定在「现在 + 提前量」，提前量 = 1.5 × 在线成员最大往返时间 + 150 ms，限制在 300–1200 ms，保证所有人在开始前收到消息。
- **加载等待：** 开始放映、拖动、换片时房间进入等待，所有人加载到同一位置后上报 ready。最多等 15 秒，没准备好的成员标为「落后」，其他人先开始，落后的成员准备好后自己跳到应处位置追上。

### 播放中的校正

```mermaid
flowchart TD
  pos["本机播放位置更新"] --> expect["应处位置 = 房间位置 + 自时间锚点经过的时间"]
  expect --> drift["实际与应处位置的偏差<br/>取 1.5 秒窗口估算"]
  drift --> rife{"开启了 RIFE？<br/>Windows / Mac / iPad"}
  rife -->|"否，小于 50 ms"| keep["不处理"]
  rife -->|"否，50 ms 到 2 秒"| rate["在 0.95–1.05 倍之间调速追平<br/>偏差小于 15 ms 时恢复 1 倍"]
  rife -->|"否，超过 2 秒"| hold["跳到比房间稍前的位置并暂停<br/>画面解码出来后，在房间到达这一刻时开始"]
  rife -->|"是，不超过 300 ms"| keep
  rife -->|"是，落后超过 300 ms"| hold
  rife -->|"是，超前 300 ms 到 2.5 秒"| still["停在当前画面<br/>房间到达这一刻时继续"]
```

- 调速每秒最多调整一次，步长 0.5%。这些校正不发命令、不改变房间版本，只影响本机。
- 开启 RIFE 时，任何非 1 倍速都会让补帧暂停，所以 Windows、Mac、iPad 开启 RIFE 后不调速，偏差超过 300 ms 时用暂停或跳转对齐。「显示器重采样」在 120 Hz 屏幕上把 23.976 帧的视频按 24 帧播放，比房间快 0.1%，这种对齐大约每 5 分钟一次。
- 本机超前不多（不开 RIFE 时也一样，上限 2.5 秒）时不跳转：停在当前画面，房间走到这里时继续，不用重新解码。
- 大偏差不直接跳到房间位置：先跳到稍前的位置暂停，等这一帧准备好，再在房间走到那里时开始播放，跳转本身耗时多久都不会影响结果。
- 「这一帧准备好」不能只看播放位置：mpv 一跳转就报告新位置，然后才从前一个关键帧解码过来，开着 RIFE 时要几秒。Windows 和 Mac 的播放器会在 mpv 发出 `MPV_EVENT_SEEK` 到 `MPV_EVENT_PLAYBACK_RESTART` 之间告诉同步引擎「还在跳转」，在那之前不开始播放，也不向房间上报 ready；Android 3.0.0 起也这样报告。iPhone／iPad 的播放器不报告，仍按位置判断。
- 房间先走过了目标位置时，下一次跳转多留 50% 的时间（最多 8 秒），成功一次减 10%。连着 4 次都没赶上时，先从跳到的位置继续播放，30 秒后再对齐。
- **对齐到关键帧（Windows 3.0.0 起，开着 RIFE 时）：** 跳到关键帧约 0.25 秒就能解出画面，跳到任意位置要从前一个关键帧解码过来（TensorRT RIFE 实测 1.6–7 秒）。桌面播放器提供「跳到关键帧并回报落点」（`seekToKeyframe` / `keyframeSeekLanded`），落后的成员跳到房间前方 0.6 秒之后的第一个关键帧，停在那里等房间播到；房间又先走过了这个关键帧时，下一次的提前量加倍（最多 8 秒）。Mac 的同一份实现要等下一个 Mac 安装包。
- **跟不上实时的成员（3.0.0 起）：** 有的播放器跑不到 1 倍速（例如显卡忙时补帧只有 0.5–0.75 倍速），每次对齐后几秒又落后。45 秒内第 4 次落后时，引擎让它在后面接着播 60 秒，并提示原因。
- **片尾（3.0.0 起）：** 房间的时钟在片子播完后还在走；房间的应处位置到了片长前 1 秒以内时，引擎认为这部片子在房间里已经播完，不再对齐，避免反复跳到文件末尾之后。

### 跳转和换集（3.0.0 起）

- **连续跳转合成一次：** 点击或拖动进度条、按住方向键时，播放器会连着发出多次跳转。间隔不到 0.25 秒的跳转算同一次，本机先暂停，房间只收到最后一次。桌面播放器再把它对到之前最近的关键帧（最多等 3 秒），房间位置取关键帧后 0.15 秒，这样开着补帧的成员只需解几帧；Android 没有关键帧跳转，房间位置就是跳到的位置。之后房间进入等待，所有人解出画面后一起开始。
- **换集跟着房间走：** Emby 为「下一集」「上一集」、自动播放下一集或播放列表选集停止当前影片时，会在停止事件里带上接下来的媒体类型。客户端据此把 8 秒内在同一个播放器里开始的电影或单集当作房间换片，发出换片命令；关掉播放器之后再开始的播放仍是私人的。

### 影片还没打开时、换流和打不开时（3.5.0 起）

- **没有位置的成员：** 影片打开之前，播放器报出的位置不可信：可能是 0，也可能是上一部影片的位置。以前同步引擎把它当成用户拖了进度，整个房间跟着跳。现在影片打开以前，成员没有位置，状态是「加载中」；打开以后才按实际位置对齐。桌面和 Android 的播放器在被问到时直接回答「还没打开」，iPhone／iPad 则等第一个可信的位置。
- **从头一起看：** 等每个人的影片都打开了再开始，规则对 Windows 和 Mac 也一样。
- **换清晰度或音轨：** 换的是同一部影片的另一条流。这个成员在原来的位置上报「缓冲」，房间等他，最多 15 秒；新的流打开后接着放。
- **打不开的影片：** 成员上报「出错」，房间不等他回答屏幕上的提示。重试算作重新加载。
- **落后很多的成员：** 画面卡住时上报「加载中」而不是「缓冲」，房间不会退回到他的位置。
- **不能播放的时候：** 手机在通话时，播放器告诉同步引擎现在不能放；引擎每 10 秒再试一次，不计入「没跟上」，挂断后自动跟上。

这些规则用各平台播放器的模型在程序里模拟过，没有在真房间里试过。

### 操作与冲突

- 任何成员暂停、播放、拖动或换片时，本机先执行，再把命令发给服务端。命令带上客户端看到的房间版本号；两个人同时操作时，后到的命令版本已经过期，会被拒绝，客户端按最新状态显示并提示。
- 同步引擎自己执行的暂停和跳转会记为「预期动作」，播放器回报这些动作时不会被当成用户操作再发出去，避免互相回声。
- 某个成员连续缓冲 1.5 秒，全房间退回到他卡住的位置等待；同一个人 30 秒内再次缓冲时只把他标为落后，不再拖住所有人。
- 断线后自动申请新票据重连，用收到的完整快照恢复。断线成员的座位保留 60 秒；所有人都断线时房间保留 5 分钟。关闭播放器或 Android、iPad 切到后台时上报「未在观看」，不会让整个房间暂停；Android、iPhone／iPad 开着小窗时不算切到后台。

## 公共评论与消息

```mermaid
flowchart TD
  page["评论区和消息<br/>网页扩展"] -->|"评论请求"| nb["原生层<br/>只放行社区服务的已知路径"]
  nb -->|"大河用户：附带 Emby 会话"| svc["社区服务"]
  nb -->|"自建用户：附带公共账号令牌"| svc
  svc -->|"核实令牌属于谁"| emby["大河 Emby"]
  nb --- vault["系统安全存储<br/>凭据管理器 · Keychain · Keystore"]
```

- **请求经过原生层：** 网页不直接请求社区服务，而是把请求交给原生层。原生层只放行社区服务的已知路径，从系统安全存储取出公共账号令牌加到请求上，令牌不进入网页存储。
- **客户端信息：** 2.9.5 起，评论账号的注册与登录、创建一起看房间和向大河弹幕服务请求弹幕时，附上客户端名称、版本和平台（如 Tigerest Theater 2.9.5 Windows），不含设备标识、账号或密码；向其他弹幕来源请求时不附带。
- **弹幕请求里的评论账号：** Windows、Mac 和 Android 3.5.0 起（iPhone、iPad 与 Apple TV 以前就是这样），已经登录评论账号时，向大河弹幕服务请求弹幕会一并附上这个账号的登录凭据，服务端的调用记录因此能对应到用户，方便排查“弹幕加载失败”这类反馈。没有登录时不附带，也不会为此自动登录；其他弹幕来源和自己填写的弹幕服务都收不到它。
- **大河用户**带当前 Emby 会话的身份信息，社区服务向大河 Emby 核实令牌真正属于哪个用户，所以不需要注册。
- **自建用户**使用独立的公共账号，用用户名和密码换取访问令牌，过期前自动刷新。自建 Emby 的令牌、用户 ID 和地址不会发给社区服务。
- **话题匹配：** 电影和剧集按 TMDB 编号对应同一个公共话题，单集还要加上播出季集号。匹配不可靠时不合并，避免把不同作品混在一起。
- **头像：** 自建用户发言时，客户端读取自己 Emby 上的本人头像，生成小尺寸 PNG，只有服务端需要新图时才上传。
- Apple TV 没有网页层，由 AppleCore 的评论客户端直接请求，公共账号令牌单独保存在 Keychain。

## 弹幕

```mermaid
flowchart TD
  play["开始播放"] --> shared{"查询共享匹配<br/>作品 + 季 + 集"}
  shared -->|"命中"| load["加载弹幕"]
  shared -->|"没有或服务不可用"| auto{"自动识别<br/>作品 → 季 → 集标题 / 集数"}
  auto -->|"唯一候选"| load
  auto -->|"有歧义或信息不足"| manual["提示手动搜索并选集"]
  manual --> load
  manual -->|"大河用户手动选定"| save["保存共享匹配<br/>从当前集起生效"]
  load --> render["按平台渲染"]
```

- **来源：** 大河弹幕网关提供与弹弹play 相同格式的搜索和下载接口，另有共享匹配接口；也可以添加视频网站来源或导入本地弹幕文件。
- **共享匹配**由服务端保存「原视频的季集」与「弹幕集」的对应关系，后续集数自动沿用，同一网关下的客户端共享。读取共享匹配不需要登录；保存需要大河 Emby 会话。
- **渲染：**

| 平台 | 弹幕怎样显示 |
| --- | --- |
| Windows、Mac | MPV 的 Lua 插件 uosc_danmaku，用 ASS 叠加层绘制 |
| Android | Kotlin 原生弹幕层，叠在播放画面上 |
| iPad、Apple TV | AppleCore 负责排版，原生文字图层绘制，使用独立的显示时钟 |

## 设置与配置档

- 设置项定义在一份描述文件里：分类、默认值、取值范围和说明。设置窗口里客户端自己的分类（3.3.6 起；以前是 Emby 设置页里的「播放器设置」分组和「媒体库设置」里的首页分类）按这份描述生成；连接 Emby 时，同一窗口里的 Emby 账号选项由 `embySettings.js` 画出，仍按 Emby 的接口保存。支持搜索、即时保存和恢复默认；设置值保存在原生层，Android 和 iPad／iPhone 只显示本平台支持的项。
- 桌面每个配置档有独立的设置、网页数据、缓存、离线文件和日志；iPad 每个配置档有独立的网站数据。
- 桌面只使用客户端目录中的一份 mpv.conf：头部和尾部管理区由 `MpvConfigManager` 在启动和相关设置变化时重写，中间的用户区由设置页编辑器修改。解析、校验和编辑在 `MpvConfDocument`，配置项归属（锁定、由其他设置页决定、RIFE 开启时暂停）定义在 `resources/mpvconf/options.json`。画质档由客户端按文件内容执行，保存后无需重启。

## 更新

```mermaid
flowchart TD
  check["启动时后台检查或手动检查"] --> feed["社区服务器的版本列表<br/>（Ed25519 签名）"]
  feed -->|"验签、新鲜度通过"| pick
  feed -->|"连不上、超时或不可信"| api["GitHub Releases 接口<br/>最近 30 个发行"]
  api --> pick["选出比当前版本高、<br/>且带本平台安装包的正式版"]
  pick --> dot["更新图标显示红点；<br/>用户操作前完成则弹窗一次"]
  pick --> remember["记住这个发行；<br/>下次启动先弹窗，再后台刷新"]
  dot --> dl["下载：gh-proxy.com → ghproxy.net → GitHub 原址<br/>可暂停、续传、断线重连"]
  dl --> verify["核对大小和 SHA-256"]
  verify --> install["Windows 安装器或便携 ZIP<br/>Mac DMG · Android 系统安装器"]
```

版本信息先向社区服务器要：服务器定时读取 GitHub 的发行列表，用 Ed25519 签名后提供给客户端，客户端用内置公钥验签，再检查数据新鲜度（最近一次读取 GitHub 不超过 72 小时）。连不上、10 秒内没有回应、被重定向、超过 2 MiB、验签失败或数据过期时，改为直接请求 GitHub 接口，用户看不到区别。这样多数用户不再占用 GitHub 的匿名额度，也不会再遇到「GitHub 请求受限」。签名只保证列表出自我们的服务器；安装包仍只从 GitHub 发行页（经加速镜像）下载，并按列表里的 SHA-256 核验。Windows 与 Mac 的验签代码在 `src/system/ReleaseFeed.cpp` 和 `Ed25519.cpp`，Android 在 `ReleaseFeed.kt` 和 `Ed25519.kt`，iPad／iPhone 在 AppleCore 的 `ReleaseFeed.swift`（用 CryptoKit 验签）；规则见 `docs/backend-app-release-feed.md`。

安装包依次从 GitHub 下载加速镜像 `gh-proxy.com`、`ghproxy.net` 和 GitHub 原址下载。正在出数据的来源断线后先在原处续传；还没出数据就失败、返回错误状态、不受信任的跳转或长度不对时立刻换下一个。镜像只负责传输：大小和 SHA-256 只取自版本信息（GitHub 接口或社区服务器签名转发的原值），经镜像下载的文件校验不通过时丢弃，只从 GitHub 原址重新下载一次。两个镜像转发 GitHub 的 ETag，续传可以跨来源；gh-proxy.com 对超过约 512 MB 的文件不支持断点续传，会从头重新下载。Windows RIFE 扩展的下载使用同一组镜像，校验值来自客户端内置的扩展目录。

版本号可以有四段（如 2.9.5.1）：第四段用于只给部分平台发的小修复，更新器按四段比较，2.9.4 及更早的版本只认三段。Android 的版本代码是 主版本 × 1000000 + 次版本 × 10000 + 修订号 × 100 + 第四段（2.9.5 为 2090500）。更新窗口在「当前版本」下显示构建号：Windows 与 Mac 为构建时的提交编号和日期，Android 为版本代码和提交编号，iPhone 与 iPad 为构建编号和提交编号。

发行页没有本平台安装包时，更新器直接跳过这个版本。Windows 与 Mac 共用同一个 C++ 更新器（`src/system/AppUpdater.cpp`）和网页更新窗口；Android 用 Kotlin 实现同样的规则。iPad／iPhone 只检查和提示，不下载安装；Apple TV 没有应用内更新检查。

找到的发行连同它的说明保存在本机偏好设置里（Windows/Mac：配置目录的 `app-update-preferences.json`；Android：`app-updates` 偏好）。下次启动先用完整的发行规则重新核对这份记录，已安装或已忽略的版本不会显示；后台刷新失败时保留记录和弹窗，刷新结果变化时替换或删除记录。

下载好的安装包放在缓存目录的 `updates` 里（Android：应用缓存的 `app-updates`），每个版本按 SHA-256 单独存放，没下完的可以续传。只保留当前提示的那个版本：查到新的版本信息或开始下载时，删掉其他版本的安装包和没下完的部分；Windows 与 Mac 每次启动也清理一次，关了自动检查更新也一样，所以装好新版本后，它的安装包会在下次启动时删掉。另一个窗口正在下载的、还被安装程序占用的先留着，下次再删。

下载完成后和打开安装包之前都核对一次大小与 SHA-256。Windows 与 Mac 在后台线程里读文件核对，400 MB 的包要几秒，这期间界面照常响应；核对没有通过的包不会打开。

客户端内置夸克和百度网盘的固定分享文件夹，里面按三段版本号分子文件夹（如 `2.9.3`）。四段的小版本（如 2.9.5.6）放在对应的三段文件夹（`2.9.5`）里，替换上一个小版本，没有自己的文件夹；客户端按完整版本号找文件夹，所以小版本会走下面「找不到」的情况，打开整个分享。点网盘按钮时，客户端先匿名读取分享的文件列表（只读，不登录），在分享根目录及其下一层中找到这个版本的文件夹，再用浏览器打开它的网页（Windows/Mac：夸克 `#/list/share/<fid>`，百度 `/s/<分享码>#list/path=<路径>`；Android：百度手机页 `/wap/link?surl=<分享码>#/home/%2F/<路径>`。夸克手机页没有子文件夹地址，Android 上直接打开分享首页）；找不到、超时（10 秒）或网盘拒绝时打开整个分享。下载在网盘网页或应用里登录后进行，客户端不经手网盘账号。

需要换分享时，在 GitHub 发行说明里写一行隐藏注释，不在页面上显示：

```html
<!-- tigerest-mirrors {"quark":"https://pan.quark.cn/s/分享码","baidu":"https://pan.baidu.com/s/分享码?pwd=提取码"} -->
```

只接受 `https://pan.quark.cn/s/…` 和 `https://pan.baidu.com/s/…`（可带四位 `pwd`），其他地址被忽略并使用内置分享。带提取码的百度分享直接打开分享页，由网页要求输入提取码。每次发布时把发行文件上传到固定分享文件夹中以三段版本号命名的子文件夹；四段的小版本替换其中上一个小版本的同平台安装包。

## 隐私与安全边界

- 视频直接从 Emby 拉流，不经过本项目的服务。弹幕匹配会把作品名和季集发给弹幕服务，公共评论会用到作品的 TMDB 编号和季集；一起看服务只保存房间里的影片和播放状态。
- 日志里的令牌、密码和认证头会被打码；播放请求跳到其他主机时不带令牌。
- 社区服务收不到自建 Emby 的令牌、用户 ID 或地址；Emby 令牌不会发给公共评论和第三方弹幕来源。
- 原生桥只接受当前服务器来源的主框架页面，切换服务器后旧页面的请求作废。
- 「上报问题」附带的日志先脱敏，只有报错本人和后台所有者能读取，默认保存 30 天。

## 构建与测试

| 平台 | 构建 | 自动测试 |
| --- | --- | --- |
| Windows | CMake + MSVC，Qt 6.9 与自建 QtWebEngine，Inno Setup 打包 | CTest：C++ 单元测试、扩展脚本测试、QtWebEngine 界面测试、真实 MPV 播放测试、安装包检查 |
| Mac | 同一套 CMake 工程；打包时换入修补版 QtWebEngine | 同一套测试中适用于 Mac 的部分（2.9.5 共 92 项，含更新窗口界面测试）、打包检查 |
| Android | Gradle + Kotlin | JVM 单元测试、lint、签名和 16 KB 对齐检查 |
| iPad／iPhone、Apple TV | 由脚本生成 Xcode 工程，固定 MPVKit 版本 | AppleCore 的 Swift 测试、XCTest、Apple TV 遥控器界面测试、RIFE 调度测试、Metal 颜色转换与 swscale 的逐像素对照 |

每次发行附带 `RELEASE-MANIFEST.json`（2.9.5 起一份覆盖全部平台，此前苹果三端另有 `APPLE-RELEASE-MANIFEST.json`），记录来源提交、测试结果和验证范围；测试用模拟数据还是真实服务器、真实播放，分开记录。构建说明见仓库中的 [Windows](https://github.com/Tigerest/Tigerest-Theater/blob/main/dev/windows/README.md)、[macOS](https://github.com/Tigerest/Tigerest-Theater/blob/main/dev/macos/README.md)、[Android](https://github.com/Tigerest/Tigerest-Theater/blob/main/android/README.md)、[iPad / iPhone](https://github.com/Tigerest/Tigerest-Theater/blob/main/docs/apple/INSTALL.md) 和 [Apple TV](https://github.com/Tigerest/Tigerest-Theater/blob/main/apple/TV/README.md)。
