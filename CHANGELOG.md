# 更新记录

## 尚未发布

- **AI 补帧（Windows）：** 默认使用 rife.cpp，支持 NVIDIA、AMD 和 Intel 显卡。开启补帧只下载约 12 MB 的扩展，由 rife.cpp 自动选择显卡。使用 NVIDIA 显卡的电脑上，rife.cpp 无法使用时，可以下载 TensorRT 作为备用。已安装的 TensorRT 会自动接替补帧。

## v3.5.1 — 2027-01-01

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.5.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.5.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-x64.zip) | 同上；完整解压后运行 |
| Android | [3.5.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Android TV | [3.5.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-androidtv.apk) | Android TV 9+ 的电视或盒子，arm64-v8a / armeabi-v7a |
| Apple Silicon Mac | [3.5.1 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.5.1 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.5.1 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

六个客户端一起更新到 3.5.1，Android TV 从这一版起是正式版。完整说明见[发布说明](docs/releases/2027-01-01-v3.5.1.md)。

- **黑场开播（全部平台）：** 按下播放后页面渐变到黑，妹抖酱站在中间忙活，第一帧画面从黑里淡入。六个动作轮着来，下面是她的话和网速；等久了说清楚在等什么、怎么退出。接着放下一集时固定是「下一集马上端来，妹抖酱早有准备~」。服务器 75 秒不回应就结束黑场并提示（电视版按各自的时限）。
- **4K 影片不再自动补帧（Windows）：** 避免黑屏和画面跟不上声音。设置里新增「4K 视频也用 RIFE 补帧」，默认关闭；播放时可以手动开关「NVIDIA 帧生成」，跟不上时自动关掉并提示。
- **字幕：**
  - 影片自带的字幕直接从文件里读，不再等服务器提取（全部平台）。
  - Windows 和 Mac 开播前最多等外挂字幕 1 秒，加载好后自动显示，失败会提示。Android 手机也能先播放再显示外挂字幕。
  - 字幕菜单列出服务器上这部影片的全部外挂字幕，名字用服务器上的（Windows、Mac，[#61](https://github.com/Tigerest/Tigerest-Theater/issues/61)）。
- **自动重连（全部平台）：** 连不上服务器时自己隔一会儿再试，网络恢复或切回客户端时马上再试；DDNS 换了地址时丢掉旧记录再查，确认是原来那台服务器才连过去。
- **Android TV 正式版：** 安装包改名为 `TigerestTheater-3.5.1-androidtv.apk`，可以覆盖安装测试版。普通媒体库也有新海报墙，去掉「普通海报墙」入口；新增「上报问题」和「我的报错」；字幕、加载提示、评论、重播都修过。
- **Apple TV：** 所有媒体库都有新海报墙；新增全服搜索、上报问题、按住快进快退、选择影片版本、相似作品、弹幕外观、服务器改名、快结束时提示下一集；字幕按 0.1 秒提前或推后；进度条标出章节和片头片尾；焦点所在的那一行完整显示。
- **排序方向（全部平台）：** 海报墙和媒体库可以选升序或降序。
- **新番时间表（全部平台）：** 这一季已经播完的和还没开播的各收成一个按钮，点开是带海报的列表，写着哪天播完、还有几集没看。
- **更新窗口（Windows、Mac、Android、iPhone／iPad）：** 更新说明按标题、表格和列表排版，从 3.5.1 更新到下一版时看得到。
- **修复：**
  - 播放中途断线且距片尾超过 1 分钟时，不再直接标记已看、跳到下一集（Windows、Mac）。
  - 评论打开就停在能发言的那一栏；有 TMDB 编号的作品不再显示「缺少可靠的 TMDB 信息」。
  - 很大的媒体库自动改用目录浏览打开，不再停在「重试」（Windows、Mac、Android、iPhone／iPad）。
  - 开着 RIFE 时放音乐，不用再等补帧引擎启动（Windows、Mac）。
  - 用鼠标打开菜单后按上方向键，不再跳过最后一项（Windows、Mac）。
  - 影片只有声音、放不出画面时会提示，不再一直黑着（Android、Android TV）。
  - 遇到空白登录页时提示服务器没有开放网页端，目前仍需要服务器提供网页（Windows、Mac、Android、iPhone／iPad）。

## v3.5.0 — 2026-12-29

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.5.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.5.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-x64.zip) | 同上；完整解压后运行 |
| Android | [3.5.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Android TV（测试版） | [3.5.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-androidtv-beta.apk) | Android TV 9+ 的电视或盒子，arm64-v8a / armeabi-v7a |
| Apple Silicon Mac | [3.5.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.5.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.5.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

五个平台一起更新到 3.5.0。上一个安装包：Windows、Mac 和 Android 是 3.4.0，iPhone／iPad 是 3.3.8，Apple TV 是 3.3.7。完整说明见[发布说明](docs/releases/2026-12-29-v3.5.0.md)。

- **手机和平板也用上原生页面（Android、iPhone／iPad）：** 首页、海报墙、新番时间表、作品页和单集页不再是网页，和 Windows、Mac 是同一套，连接 Emby 和 Jellyfin 10.9 以上都有。点一下选中，再点一下打开，长按出菜单；看完视频回来停在原处。滑动和动画跟着屏幕刷新率走，最高 120 Hz。想用回网页版，关掉「设置 → 客户端 → 媒体库 → 原生页面」。连接 Jellyfin 时，海报墙会把作品的 TMDB 编号和季号发给大河的社区服务，取回标签和评分，可以关掉「获取番剧资料」。
- **播放（Android、iPhone／iPad）：** 选过的音轨和字幕，换清晰度、看下一集时接着用；转码播放时，从图形字幕（PGS）换成文字字幕，选一次就生效；中途断流时停下来并提示，不再直接跳到下一集；看片时打开播放器设置，关掉后接着放。
- **Android：**
  - 服务器连不上时可以重试或换服务器，并写明原因；系统因为内存不够关掉网页时，客户端不再跟着退出，正在放的视频继续放（之后的进度不会记到服务器上）。
  - 按返回先关最上面的窗口，从首页打开的网页退回首页，不再退到桌面。
- **iPhone 和 iPad：**
  - 播放器重新做过：选集、弹幕、倍速、字幕、音轨都在画面底部。播放时戴上或摘下耳机，声音不再断三秒左右；听歌或锁屏听影片时能听到结尾。播放中改声道，进度不再往前跳。
  - 连接 Emby 时可以跳过片头，手动或自动（需要服务器有 Emby Premiere）。
  - 影片打不开的提示改成中文；从「收藏」回首页不再空白（Emby 4.10）；从左边缘滑动返回时，只关掉最上面的窗口；打开客户端时不再闪白屏。
- **Apple TV：**
  - 新增换音轨、倍速、声音延迟、章节、跳过片头（连接 Emby 时），以及自动播放下一集（默认关闭）。
  - 网络中断不再被当成看完；刚打开就退出，看了一半的进度不会丢。
- **Android TV 测试版（12 月 30 日补上）：** 给电视和盒子单独做的应用，Android 9 起就能装，用遥控器浏览、搜索、播放，有弹幕、评论、换音轨和字幕、倍速、跳过片头和下一集。没有转码、画面增强滤镜、补帧、一起看和应用内更新。只在模拟器上试过，没有在真实的电视上用过。
- **杜比全景声（Mac、iPhone 和 iPad）：** Dolby Digital Plus 的全景声音轨交给苹果系统解码成 7.1.4，默认打开，可以在设置里关掉；TrueHD 的全景声不支持，仍按普通环绕声播放。
- **更多媒体库用原生海报墙（Apple TV 除外）：** 音乐、播放列表、照片、书籍、合集、混合内容这些库，还有收藏和搜索，都在原生海报墙里打开，能搜索、筛选和排序。照片可以左右滑动、双指放大。
- **一起看（只限大河服务器，Apple TV 没有）：** 有人打开得慢时，不再把整个房间带回去；从头看时等大家都打开了再开始；有人换清晰度或音轨时，房间等他换好再继续（最多 15 秒）；有人的影片打不开时不再干等。
- **Windows 和 Mac：**
  - 画质预设多一档「原片（不加滤镜）」，显卡负担最小。
  - 新增开关「播放时自动全屏」（Windows），默认打开；关掉后，服务器上的视频在当前窗口里播放。
  - 「打开字体目录」：把字幕要用的字体放进去就能用，不用装到系统里。
  - 弹幕文件（XML、JSON）可以直接拖进正在播放的画面（Windows 和 Mac）。自己加的弹幕，换清晰度、换成外网地址后还在。
- **弹幕请求带上评论账号：** 登录了评论账号时（大河服务器的用户会自动用 Emby 账号登录），向大河弹幕服务请求弹幕会带上这个账号，方便查问题。Windows、Mac 和 Android 从这一版开始，苹果的手机、平板和电视以前就是这样。
- **首页和新番时间表：** 今天没有更新时，「今日放送」不再整块消失，由妹抖酱占住位置，点一下她会冒出小爱心（Apple TV 除外）。「本季新番」不再混进往季的番（所有平台）。
- **修复：**
  - 影片打不开时点「取消」就是取消，不再自己改成转码放起来（Apple TV 除外）。
  - 看了一半的视频，画面还没出来就退出，续播位置不再丢失（所有平台）。
  - Windows 和 Mac：转码播放时选了第一条以外的音轨，不再没有声音。
  - 从海报打开作品页，每次都渐变成背景，不再从第二次起在最后跳一下（Windows、Mac）。
  - Mac：接上或断开 AirPods、耳机这类声音设备，客户端不再崩溃；静音、音量和倍速更快生效；换耳机或音箱后，画面不再往前跳；选了具体的输出设备，不再出现没有声音又自动暂停。
  - Windows：能播放网络共享里的本地视频。

**验证范围**

- **Windows**　255 项自动测试（186 项不启动客户端，69 项启动客户端）全部一次通过。便携版解压到新文件夹后，21 项检查全部通过。
- **Android**　单元测试没有失败（调试版 234 项，正式版 231 项，分别有 2 项和 4 项按条件跳过）。模拟器（Android 15）上的 22 组设备测试都通过了，其中 5 组重跑后才通过。模拟器上遇到过网页组件崩溃、画面刷新慢等情况。从 3.4.0 覆盖升级后能正常打开。
- **Mac**　整套自动测试 214 项一次通过。更早一轮有两项和编译同时进行时没过，单独重跑都通过了。正式 DMG 里的客户端通过了 13 项页面检查，其中首页动画和海报墙两项单独重跑才通过。静音播放两部影片，第一轮开播时声音中断过一次，跳转后音画相差 65 毫秒，第二轮通过，音画相差 20 毫秒。没有测到全景声和补帧同时生效。
- **iPhone／iPad**　模拟器界面测试合计 iPhone 89 项通过、9 项跳过，iPad 94 项通过、4 项跳过。其中在最终代码上跑的分别是 52 项通过、4 项跳过和 44 项通过、2 项跳过，其余沿用不涉及播放器的测试结果。较早一轮 iPhone 有 3 项、iPad 有 9 项没过，其中两台各有一项是改声道时跳错位置，已修好，其余项目因测试工具空等 60 秒而错过提示，单独重跑都通过了。这些项目在最终代码上都一次通过。修复后在 iPhone 模拟器上重启客户端 21 次、换声道 126 次，位置都对。最终代码又在两台模拟器上合计换了 42 次，也都对。正式安装包没有装到真机上试过。
- **Apple TV**　模拟器上的界面测试 29 项通过、3 项跳过，播放单元测试 50 项全部通过。没有在真机上试过，换声音设备只用模拟的播放引擎测过。
- 影片打不开、重试和换清晰度这些情形由程序模拟过。一起看没有用几台真设备在真房间里试过。
- 在小米折叠屏手机、iPhone 17 Pro 和 iPad Pro 上用过测试版，也在 Mac 上听过声音。苹果设备上试听的是较早的测试包，之后的改动没有再用真机试听。Windows 和 Apple TV 的新包只做了自动检查。

## v3.4.0 — 2026-12-25

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.4.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.4.0/TigerestTheater-3.4.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.4.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.4.0/TigerestTheater-3.4.0-x64.zip) | 同上；完整解压后运行 |
| Android | [3.4.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.4.0/TigerestTheater-3.4.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.4.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.4.0/TigerestTheater-3.4.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.8 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.8/TigerestTheater-3.3.8-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.7 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.7/TigerestTheater-3.3.7-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

Windows、Mac 和 Android 更新到 3.4.0。iPhone／iPad 仍用 3.3.8，Apple TV 仍用 3.3.7。完整说明见[发布说明](docs/releases/2026-12-25-v3.4.0.md)。

- **Android** 沿用手机版界面。连接 Emby 时，作品页右上角显示账户头像，点头像再选「媒体库」能看到所有库，长菜单能滚到最后一项。修复从收藏返回首页时页面空白、反复切换页面后首页短暂黑屏和背景图串页的问题。播放时的触摸和按键会告诉 Emby 你还在看。视频提前结束超过一分钟时，会提示大约还剩几分钟。

**Windows 和 Mac**

- **连接 Jellyfin 时也有原生页面。** 首页、海报墙、新番时间表、作品页和单集页，和连接 Emby 时是同一套。需要 Jellyfin 10.9 或更高版本；想用回网页版，关掉「设置 → 客户端 → 媒体库 → 原生页面（首页、海报墙、作品页）」。海报墙会把作品的 TMDB 编号和季号发给大河的社区服务，取回标签和评分，可以在「设置 → 客户端」里关掉「获取番剧资料」。
- **弹幕搜索能用输入法：** 播放时在弹幕搜索框里可以用拼音、日文罗马字等输入法打字，不用再先复制再粘贴；Windows 上打字时按空格和 P 也不会暂停视频。
- **窗口里滚动更顺（Windows）：** 客户端没有最大化时，海报墙、首页这些页面滚动掉帧少了。在 240 Hz 的屏幕上，1920×1080 的窗口从平均约 190 帧提高到约 230 帧。
- **拖入视频：** 本机的视频可以直接拖进开着的窗口播放，正在放片时也行；放片时拖入字幕，会加到正在看的视频上。
- **播放：**
  - 开着 RIFE 补帧时，视频偶尔卡一下以后会接着补帧，不再停到这一集结束。
  - 全屏连着看时，换集不再先缩回小窗口（Windows）；下一集接得很快时，不再停在小窗口里（Mac）。
  - 视频打不开时改用中文提示。Windows 上还写明原因；连不上服务器时，可以先点「重试」用原来的地址再连一次，还不行再选转码。
  - 连着看满四个小时，不会再在你还看着的时候停播：四小时里有过操作就算有人在看（连接 Emby 时；Mac 上只移动鼠标不算）。
  - 换流媒体品质时菜单如果还开着，画面不再被它整个盖住。
- **全屏和最小化：** 设置了「启动时自动全屏」时，顶栏的全屏按钮点了没有反应，修好了。全屏时它的旁边多一个最小化按钮，从任务栏点回来仍是全屏；在任务栏上点客户端的图标也能最小化（Windows）。
- **从「收藏」回首页：** 连接 Emby 4.10 时，点「收藏」再点「首页」，画面不再一片空白。
- **换媒体库：** 点顶栏的「媒体库」，或者海报墙左上角的库名（开着「原生页面」时），列出这个账号能看到的全部媒体库，首页没有显示的也在里面。桌面版的头像菜单里不再列出媒体库。
- **页面：** 从首页打开作品、再返回海报墙时，停在这部作品上，不再停在最上面；在客户端里删掉的作品马上从海报墙上消失；刚打开就按刷新，不会再只剩网页版；换到很慢的服务器、等待时按刷新，选择服务器的页面不再没有反应。

**验证：** Windows 整套测试 240 项通过，最后两次小修改之后又跑了 203 项，也都通过；Mac 整套 204 项一次通过。Windows 正式包由脚本在一台真实的 Emby 4.10.3 上打开各种页面再返回（没有播放影片），在五个版本的 Jellyfin 测试服务器上打开页面、播放、标记，都通过。Mac 没有连过真实服务器。Android 在 Android 15 模拟器上验证了从 3.3.8 覆盖安装、页面操作和本地视频播放，未在真机上测试。发布前没有人用手试过这一版。

## v3.3.9 — 2026-12-24

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.3.9 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.9/TigerestTheater-3.3.9-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.3.9 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.9/TigerestTheater-3.3.9-x64.zip) | 同上；完整解压后运行 |
| Android | [3.3.8 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.8/TigerestTheater-3.3.8-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.3.9 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.9/TigerestTheater-3.3.9-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.8 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.8/TigerestTheater-3.3.8-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.7 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.7/TigerestTheater-3.3.7-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

只更新 Windows 和 Mac，主要修好 3.3.8 首页「今日放送」空白的问题；下面各条主要是连接 Emby、开着「原生页面」（默认开着）时的情况。Android 和 iPhone／iPad 停在 3.3.8，Apple TV 停在 3.3.7，它们没有用上 3.3.8 的新页面，不受影响。完整说明见[发布说明](docs/releases/2026-12-24-v3.3.9.md)。

- **「今日放送」空白：** 3.3.8 的新首页上，今天明明有番剧播出，这一栏却只有标题，下面是空的。现在正常列出。
- **「今日放送」跟着时间和片库走：** 首页一直开着时，过了播出时间会改成「已播出」，到了第二天会换成当天的节目；新一集入库或标记看过以后也会更新。播出时间资料读得很慢时，如果电脑里存着本季度上次读到的，等 2 秒就先按它显示。
- **首页：** 首页或作品页开着时服务器换了连接地址，页面不再停住不响应；换另一个账号登录后，海报上不会再出现上一个账号的「几集未看」。
- **作品页：** 同一部作品先后打开过几次，再一步步退回去时，季和选集是当时的样子，点选集不会播错集；「演职人员」「章节」这些部分也一样。
- **海报墙：** 同一个媒体库的海报墙先后打开过几次，再一步步退回去时，看到的是当时的筛选结果；筛选面板开着时片库有更新，选项会跟着更新；读取失败时，方向键能走到「重试」。
- **动画和窗口大小：** 长的一季往下滚动后切换网格和列表、首页下面那一排横着滚动后换媒体库、海报墙上方的已选条件增减时，卡片和标签滑到新位置，不再一下子跳过去；改变窗口大小时，首页的几排和作品页的按钮、选集直接到位，不再盖住文字；列表换了位置而鼠标没动时，高亮落到鼠标下面的那一项。
- **网页版首页**（关掉了「原生页面」，或者连接 Jellyfin 时）：服务器换了连接地址，页面同样不再停住；连接 Emby 时，「今日放送」也跟着时间更新。

**验证：** Windows 整套测试 234 项，233 项通过；没通过的 1 项和专业模式的 RTX Video HDR 有关，同样环境下 3.3.8 也通不过。Mac 198 项都通过（1 项先超时，单独重跑通过）。另外由脚本操作这次发布的 Windows 客户端，连一台真实的 Emby 4.10.3，逐页打开检查，「今日放送」正常列出；没有播放影片，也没有改动服务器上的东西。Mac 没有连过真实服务器。没有人用手试过这一版。

## v3.3.8 — 2026-12-24

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.3.8 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.8/TigerestTheater-3.3.8-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.3.8 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.8/TigerestTheater-3.3.8-x64.zip) | 同上；完整解压后运行 |
| Android | [3.3.8 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.8/TigerestTheater-3.3.8-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.3.8 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.8/TigerestTheater-3.3.8-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.8 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.8/TigerestTheater-3.3.8-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.7 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.7/TigerestTheater-3.3.7-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

Windows、Mac、Android 和 iPhone／iPad 一起更新到 3.3.8。Apple TV 没有改动，停在 3.3.7。完整说明见[发布说明](docs/releases/2026-12-24-v3.3.8.md)。

- **原生页面（Windows、Mac，连接 Emby 时）：** 首页、海报墙、新番时间表、作品页和单集页由客户端自己画，不再是网页。样子和功能跟 3.3.7 差不多，变的主要是动画。连接 Jellyfin 时，以及 Android 和 iPhone／iPad 上仍是网页。
  - 海报墙换筛选、排序或预设时，留下的海报滑到新位置，新来的依次出现；换季或换媒体库时，原来的淡出，新的依次出现。海报墙从海报换成列表时，海报飞进列表的那一行，换回来时再飞回去；点开一集时，剧照放大成顶部的大图。
  - 动画走到一半就可以点别的、返回或滚动。点开作品马上进作品页，标题和海报先出来，其余资料随后补上；哪一部分没有读到，可以在那里点「重新读取」。
  - 评论改成从右边拉出来：点作品页上的「评论」，「评论账号」「上报问题」也在里面。
  - 作品页有 Bangumi 评分时显示它，没有时显示 Emby 的评分；电影页分成「演职人员」「评论」「作品资料」「相关推荐」几栏；「删除」和编辑在「更多」里。
  - 顶栏没有「客户端」按钮了：设置用齿轮打开，切换服务器、离线媒体和打开本地文件在右上角的账户头像里。
  - 首页的海报可以点右键了，菜单里有「作品详情」和 Emby 的命令。
  - 想用回网页版：关掉「设置 → 客户端 → 媒体库 → 原生页面（首页、海报墙、作品页）」。显卡或驱动画不了这些页面时，会自动使用网页版。
- **动态效果（Windows、Mac）：** 新设置「设置 → 外观 → 动态效果」，可选完整、简洁、关闭。设置、消息、更新、整理首页、一起看这些窗口和各种菜单，打开和关闭用同一种动画，连接 Jellyfin 时也有。
- **手机和平板（Android、iPhone／iPad）：** 页面没有换样子。窗口和菜单打开、关闭有了新的动画；在 Emby 自己的列表页换排序或筛选后，卡片依次出现；有新评论时其他评论让出位置；「公共评论账号」窗口换了样子。
- **修复：**
  - Windows、Mac：播放时打开设置或菜单，播放诊断、弹幕加载提示、切换滤镜这类提示不再盖住标题；停止播放时还开着的菜单，下次播放时不再出现；看竖屏视频时，下一集页和设置页里的文字和按钮不再被盖住。
  - Windows、Mac：专业模式里按 Esc 先退出专业模式，不再直接停止播放；按 Tab 在面板里循环，不会走到面板外面回不来。
  - Windows、Mac：开着原生页面时，在「消息中心」和「客户端更新」窗口里按 Esc 只关这个窗口；在设置里取消「恢复本页默认值」后按 Esc 只关闭设置。以前后面的页面会跟着退回一步。离线媒体窗口可以按 Esc 关闭，任务状态改成中文。
  - Mac：全屏按钮的提示写成 ⌃⌘F，不再是 F11；服务器的一个地址拒绝连接时，马上改试另一个地址。
  - 网页版首页（Android、iPhone／iPad、Jellyfin，或关掉原生页面时）：很快地换到另一个媒体库又换回来，下面那一排不再停在旧内容上。
  - 评论（Apple TV 除外）：第一次读取失败后，「正在加载…」不再一直留着。

**验证：** Windows 上完整的 CTest 227 项全部通过；开发中的客户端连一台临时搭的 Emby 4.9.3（虚构的片库、720p 短片）走了 48 步，全部通过，最后几处修复之后用正式构建重走一遍，48 步仍然全部通过，另外 9 项播放器检查和 2 项界面检查也都通过；便携版逐个文件核对过，解压出来的客户端跑了 17 项启动和页面测试，全部通过，安装版没有实际安装试过；真实的 Emby 服务器只在 Windows 上由程序打开过页面：用正式构建连一台 Emby 4.10.3，打开首页、海报墙、作品页、单集页和新番时间表，都正常；没有在上面播放、标记或改动任何东西。Mac 整套自动测试 191 项全部通过，DMG 里的客户端跑了 13 项界面测试，全部通过；又用本机的测试视频播放过，补帧和不补帧都试了，没有连真实服务器。Android 单元测试没有失败（各跳过 2 项），模拟器上覆盖安装正常，首页、海报墙、选集、评论和播放的测试通过（几项重跑后通过），另有 4 项按电脑窗口写的测试在手机屏幕上不通过，3.3.7 也一样；没有用真机。iPhone／iPad 模拟器上的整套界面测试各 79 项，iPhone 失败 3 项、iPad 失败 6 项，查明原因后重跑都通过，没有装到真机。其他版本的 Emby 和真实的 Jellyfin 上没有试过。已知问题见发布说明。

## v3.3.7 — 2026-12-23

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.3.7 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.7/TigerestTheater-3.3.7-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.3.7 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.7/TigerestTheater-3.3.7-x64.zip) | 同上；完整解压后运行 |
| Android | [3.3.7 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.7/TigerestTheater-3.3.7-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.3.7 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.7/TigerestTheater-3.3.7-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.7 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.7/TigerestTheater-3.3.7-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.7 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.7/TigerestTheater-3.3.7-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

五个平台一起更新到 3.3.7。Apple TV 没有功能改动。完整说明见[发布说明](docs/releases/2026-12-23-v3.3.7.md)。

- **新的播放界面（Windows、Mac）：**
  - 控制条重新排过：鼠标靠近画面底部或顶部时上下两排一起展开，离开就收起。原来的按钮都在。
  - 「选集」「设置」和片尾的「下一集」都在缩小的画面旁边打开，边看边选、边看边调。
  - 新增进度条预览图（用 Emby 服务器生成好的图）和画面左边的亮度滑杆；倍速平时只显示数字，鼠标移上去才出现刻度条，可以直接点。
  - 连接 Jellyfin 时，选集页暂时只有集名和集号，没有下一集页和进度条预览图。
- **专业模式（Windows、Mac）：** 「测 15 秒」并排比较两次的帧率、渲染耗时、占用和丢帧；「细节」放大看画面的九个位置；「掉拍」改按真正跳过的刷新来算，画面流畅时不再显示 7%～10%。
- **特别篇的播放顺序（Windows、Mac、Android、iPhone／iPad，连接 Emby 时）：** 按集号播放，不再是 E2、E1、E4、E3；从某一集开始播放时，续集性质的特别篇接在它所属的那一季后面。
- **选集列表和作品页（同上）：** 接着看到一半的那一集时，列表里也有这一季前面的集数。选季从下拉栏改成各季并排显示。
- **服务器很慢时继续等（Windows、Mac、Android、iPhone／iPad）：** 75 秒还没有开始播放、但服务器还在传数据时继续等，最多 5 分钟左右，不再直接报「播放器启动超时」。
- **首页（Windows、Mac、Android、iPhone／iPad）：** 在媒体库之间切换时，下面那一排不再闪空白。
- **修复：**
  - Windows 和 Mac：同名作品和名字只多一个字符的续作并存时，弹幕不能自动加载；在按钮上连点两下会变成暂停。
  - Mac：播放窗口正在关闭时收到暂停或跳转，客户端可能一直卡住。
  - iPhone／iPad：打开客户端或换服务器后，首页可能只占屏幕上方很矮的一截。
  - 一起看：有人打开文件很慢时，整个房间可能被误暂停。
  - Android：在服务器选择页点服务器时可能直接退出；服务器打不开时停在错误页上。
  - Windows：下载完更新包时窗口卡住十几秒；鼠标指针现在按 `cursor-autohide` 隐藏，默认 0.8 秒。

**验证：** Windows 发布构建上完整的 CTest 155 项里 154 项通过，没过的一项（下载更新包）是测试在电脑很忙时认错了请求，单独跑都通过，测试已经改正；便携版跑的十项页面测试和四组实际播放检查都通过。Android 的单元测试没有失败，模拟器上的覆盖安装和界面测试通过，没有在真机上运行。Mac 整套自动测试 127 项全部通过，DMG 里的客户端 13 项界面测试通过；播放测试里有一次开头掉了 15 帧，和 3.3.6 对比后没有看出是新带来的，见发布说明。iPhone／iPad 和 Apple TV 在模拟器上跑了整套界面测试，失败过的几项换成签名构建或单独重跑后都通过，没有装到真机。开发中的 Windows 客户端在一台真实的 Emby 上播放过，各平台的安装包没有连真实服务器整体走一遍。

## v3.3.6 — 2026-12-22

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.3.6 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.6/TigerestTheater-3.3.6-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.3.6 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.6/TigerestTheater-3.3.6-x64.zip) | 同上；完整解压后运行 |
| Android | [3.3.6 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.6/TigerestTheater-3.3.6-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.3.6 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.6/TigerestTheater-3.3.6-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.6 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.6/TigerestTheater-3.3.6-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.6 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.6/TigerestTheater-3.3.6-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

五个平台一起更新到 3.3.6。这一版重做了整个界面。完整说明见[发布说明](docs/releases/2026-12-22-v3.3.6.md)。

- **新首页（Windows、Mac、Android、iPhone／iPad）：**
  - 顶部大图轮播正在看的作品，可以直接接着播。连接 Emby 并开着「获取番剧资料」时，大图右边列出今日放送。
  - 大图下面是一排媒体库横幅，再下面一排作品，点这一排的标题可以在「继续观看」和「我的收藏」之间切换。
  - 横幅可以换成自己的图片：右键或长按横幅，或在「整理首页」里点缩略图。图片只存在本机。
  - 加了原创的夜空、河流和妹抖酱装饰图。
- **作品页（连接 Emby 时）：** 剧集、季、单集和电影用同一套布局，标题、资料和播放按钮放在一起。服务器没认出的单集，不再把文件名当集名显示。单集卡片上用进度条和剩余分钟标出看到哪里。季和单集之间切换时淡入淡出。
- **主题色和背景：** 「设置 → 外观 → 主题色」有 12 种预设，默认日光橙。选中项、播放进度和键盘焦点都用主题色，桌面播放器的进度条、音量和菜单选中项也跟着变；Android 播放器的进度条也一样。每个页面的背景改为主题色的渐变光晕，有作品图的页面再叠一层模糊的作品图，面板改成半透明。
- **设置窗口：** 设置不再嵌在 Emby 的页面里，改成客户端自己的窗口：所有分类排在左边，可以一起搜索。Emby 的账号选项（外观、首页、播放、音频、字幕、账号、通知）也在这个窗口里，仍按 Emby 的方式保存。每个页面的顶栏都有齿轮按钮，`Ctrl+,`（Mac 上是 `⌘,`）打开上次看的那一页。
- **海报墙和新番时间表：**
  - 标签默认一次选一个，旁边的开关可以改成「同时满足」或「满足其一」。
  - 「全部筛选」面板里可以跨组组合条件，底部写着能找到几部，点「查看」才会应用。
  - 新番时间表在海报上写「在追」。
  - 海报墙顶栏去掉了「原版视图」按钮。
- **其他：** 顶栏的标签页切换时左右滑动。海报墙、新番时间表和作品页的返回按钮放在同一个位置。弹幕插件没加载或播放本地视频时，桌面播放器不再显示弹幕按钮。
- **Apple TV：** 主题色、新横幅、新作品页和海报墙卡片，单集用标题显示，标签选法和网页一样。Apple TV 没有毛玻璃背景，见已知问题。

**验证：** Windows 发布构建上完整的 CTest 151 项里 149 项通过：没过的两项，一项单独重跑都通过，另一项只在关掉 GPU 时失败，测试已改成只在有硬件 GPU 时数帧；便携版试运行的九项测试通过。Android 的单元测试没有失败；模拟器上覆盖安装、共用脚本和设置页测试通过，没有在真机上运行。Mac 整套自动测试 121 项全部通过，DMG 里的客户端 8 项界面测试通过，AI 补帧和不补帧各实际播放 25 秒（播放测试脚本的门槛按 60 Hz 屏幕写，在这台 120 Hz 的 Mac 上判了不通过，见发布说明）。iPhone／iPad 和 Apple TV 在模拟器上跑了整套界面测试，iPad 上切换服务器没有核实。各平台都没有装到真机，测试也没有连真实的 Emby 或 Jellyfin 服务器。

## v3.3.5 — 2026-12-16

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.3.5 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.5/TigerestTheater-3.3.5-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.3.5 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.5/TigerestTheater-3.3.5-x64.zip) | 同上；完整解压后运行 |
| Android | [3.3.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.5/TigerestTheater-3.3.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.3.5 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.5/TigerestTheater-3.3.5-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.5/TigerestTheater-3.3.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.5/TigerestTheater-3.3.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

五个平台一起更新到 3.3.5。完整说明见[发布说明](docs/releases/2026-12-16-v3.3.5.md)。

- **AI 补帧也补 HDR10 和 HLG（Windows、Mac）：** Windows 的 RIFE 和 VFG、Mac 的 RIFE 和系统原生补帧（「画质优先」）直接在 HDR 信号上补帧，色彩空间和 HDR 元数据原样交给显示，已装的 RIFE 扩展不用重新下载。杜比视界仍保持原帧。
  - HDR 的镜头切换按同一画面在 SDR 下的样子判断：直接按 HDR 的编码值判断，大多数切换认不出来，会补出鬼影。
- **Mac 系统原生补帧：** 「画质优先」不再把一拍二、一拍三的动画判成跟不上（原来几秒后就改用低功耗）。现在停住的画面省下的时间留给下一张新画面，整体落后了才算跟不上。iPhone／iPad 和 Apple TV 用同一个规则。
- **自定义按键文件（Windows、Mac）：** 在 mpv.conf 旁边的 `input-custom.conf` 里，用 input.conf 的写法给键盘按键绑定任意 mpv 命令。在快捷键设置页最下面新建和打开，保存就生效。
  - `set window-scale 倍数` 会把客户端窗口缩放成视频大小的倍数。
- **Android 弹幕：**
  - 社区服务的登录状态变化（例如刚打开客户端时登录完成）不再作废正在播放的这一集的自动匹配，修掉了有时不自动加载弹幕的问题。
  - 底部弹幕改为在滚动轨道里滚过，不再挡住字幕。
- **Mac：** 上一集开着补帧时，自动连播的下一集不再被误判成「已有外部补帧滤镜」而不补帧。

**验证：** Windows 发布构建上完整的 CTest 143 项全部通过；SDR、HDR10、HLG 连着播放时，RIFE 和 VFG 都跟得上实时、没有掉帧；便携版试运行的六项测试通过。Android 的单元测试没有失败；模拟器上覆盖安装、弹幕测试和新写的换账号测试通过，换账号测试在 3.3.4 的代码上失败；没有在真机上运行。Mac 整套自动测试 115 项里 114 项通过（「跳过片头」按钮的测试因为屏幕锁着失败，同样的代码在屏幕没锁时通过）；DMG 里的客户端实际播放了原生补帧和 AI 补帧（SDR、HDR10），没有掉帧。iPhone／iPad 和 Apple TV 从新源码构建，Apple TV 模拟器的 3 项播放界面测试通过。各平台都没有装到真机，也没有连真实的 Emby 或 Jellyfin 服务器。

## v3.3.4 — 2026-12-15

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.3.4 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.4/TigerestTheater-3.3.4-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.3.4 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.4/TigerestTheater-3.3.4-x64.zip) | 同上；完整解压后运行 |
| Android | [3.3.4 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.4/TigerestTheater-3.3.4-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.3.4 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.4/TigerestTheater-3.3.4-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.4 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.4/TigerestTheater-3.3.4-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.4 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.4/TigerestTheater-3.3.4-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

五个平台一起更新到 3.3.4（Apple TV 从 3.3.2 跟上来）。完整说明见[发布说明](docs/releases/2026-12-15-v3.3.4.md)。

- **海报墙顶栏有了全屏、消息和客户端更新按钮：** 海报墙和新番时间表打开时会藏起 Emby 的顶栏，这三个按钮原来就跟着不见了；现在它们放进了海报墙自己的顶栏，未读条数和更新红点照常显示。全屏只在 Windows 和 Mac 上有。
- **弹幕里的反斜杠（Windows、Mac）：** 一道 `\` 不再显示成两道。只在反斜杠会被 libass 当成转义的地方（后面紧跟 N、n、h 或花括号）插一个看不见的字符，弹幕原文里的 `\N` 仍照原样显示，不会换行。
- **海报墙：** 同一个 TMDB 编号在 Emby 里对应两个剧集时，不再反复向社区服务请求资料；第一次读片库中途失败时，显示「集数没有读完」和「重试」，回到海报墙时也会重新读，不再停在半截。五个平台都改了。
- **安全：** 服务器网页不能再让 Windows 和 Mac 的播放器执行任意 mpv 命令（`player.userCommand` 不再对网页开放），交给系统打开的链接只接受 http 和 https；Windows、Mac、Android 和 iPhone／iPad 上，网页不能再修改客户端连接哪台服务器，只能给记住的服务器改名。
- **离线下载：** 下载字幕时下载的是字幕本身，不再变成下载整部视频，Windows 和 Mac 上可以「打开所在文件夹」；离线记录只存文件名，Windows 便携版连同 `data` 搬到新文件夹后，离线文件跟着新位置走，删除也不会删到旧文件夹。
- **Android：** 「弹幕来源」对话框开着时换了集，再点「屏蔽此源」或「显示此源」不再闪退。
- **iPhone／iPad：** 离线视频看完后再播，不再从结尾开始、一闪就关。
- **Apple TV：** 本机记下的旧进度不再盖掉服务器上的进度；在别的设备上看过之后，回到 Apple TV 显示服务器上的位置。
- **音乐：** 音量调到 0 后，下一首不再变成 100。

**验证：** Windows 发布构建上完整的 CTest 141 项全部通过，便携版试运行的六项页面测试通过。Android 的单元测试没有失败；模拟器上覆盖安装、弹幕测试和新写的弹幕来源对话框测试通过，把对话框的代码退回 3.3.3 时同一个测试复现了闪退；没有在真机上运行。Mac 整套自动测试 114 项里 111 项一次通过（两项单独重跑通过，一项是以前就有的已知问题），三个 Lua 弹幕测试（含反斜杠）通过。iPhone／iPad 在模拟器上验证了离线视频看完后从头播（换上 3.3.3 的代码就失败）和服务器管理；Apple TV 模拟器的界面测试没有失败，海报墙的两项新测试在 3.3.3 的代码上失败、在这一版上通过。各平台都没有装到真机，也没有连真实的 Emby 或 Jellyfin 服务器。

## v3.3.3 — 2026-12-14

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.3.3 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.3/TigerestTheater-3.3.3-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.3.3 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.3/TigerestTheater-3.3.3-x64.zip) | 同上；完整解压后运行 |
| Android | [3.3.3 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.3/TigerestTheater-3.3.3-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.3.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.3/TigerestTheater-3.3.3-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.3 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.3/TigerestTheater-3.3.3-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.2 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.2/TigerestTheater-3.3.2-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

Windows、Android、Mac 与 iPhone／iPad 一起更新到 3.3.3；Apple TV 这一版没有改动，仍是 3.3.2。完整说明见[发布说明](docs/releases/2026-12-14-v3.3.3.md)。

- **手机上，海报墙和新番时间表的顶部跟着滚动收起：** 窗口宽度不超过 760 像素时（手机竖屏，以及横过来仍不到这个宽度的手机），海报墙的标题栏、排序和视图、搜索、预设和筛选，以及时间表的标题栏和概况，往下滑时跟着内容移走，往回滑立刻回来，停在半截时按最后的方向收完或展开完；搜索框有焦点时不收，时间表的星期标题始终留在上面。390×780 的屏幕上海报墙多出约 285 像素，时间表约 245 像素。更宽的横屏、平板和桌面不变。
- **海报墙不再把其余卡片变暗：** 鼠标指着一张卡片时，其余卡片不再一起暗下去；指着的卡片照旧抬起，上面有跟着鼠标走的高光。
- **Android 弹幕菜单显示开关和状态：** 菜单最上面是「弹幕」开关，下面一行写着已开启还是已关闭、这个视频加载了多少条弹幕，或者为什么没有（正在匹配、没有匹配到、弹幕服务给出的原因）。视频开始后才打开弹幕时，立刻为正在放的视频匹配，不用等下一个视频。
- **Mac 弹幕里的 emoji：** emoji 不再显示成方块，emoji 多的片段也不再因为反复查找字体而掉帧；内置单色的 Noto Emoji 字体来画。Windows 的画法不变，安装包里多了这份字体。

**验证：** Windows 发布构建上完整的 CTest 141 项里 140 项通过；失败的一项是这一版新加的手机滚动检查，它用的合成手势在客户端自己的网页引擎里不会结束，改了测试（没有改页面脚本）以后通过。便携版试运行的五项页面测试通过；Windows 客户端实际播放 360 条带 emoji 的本机弹幕，显示正常、丢帧 0。Android 的单元测试没有失败；模拟器上覆盖安装、弹幕菜单和海报墙测试（含顶部随滚动收起）通过，其中海报墙那一项前 10 次因为模拟器自己退出没有跑完；没有在真机上运行。Mac 安装包里的客户端播放同样数量的本机弹幕，libass 回退失败 0 次、丢 13 帧（3.3.2 是 15569 次、2138 帧），海报墙测试两次通过。iPhone／iPad 在模拟器上跑了海报墙的界面测试，顶部随滚动收起在 iOS 27.2 和 26.0 上都看过。各平台都没有装到真机，也没有连真实的片库。

## v3.3.2 — 2026-12-10

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.3.2 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.2/TigerestTheater-3.3.2-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.3.2 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.2/TigerestTheater-3.3.2-x64.zip) | 同上；完整解压后运行 |
| Android | [3.3.2 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.2/TigerestTheater-3.3.2-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.3.2 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.2/TigerestTheater-3.3.2-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.2 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.2/TigerestTheater-3.3.2-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.2 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.2/TigerestTheater-3.3.2-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

Windows、Android、Mac、iPhone／iPad 与 Apple TV 一起更新到 3.3.2，只改了新海报墙上的一处。完整说明见[发布说明](docs/releases/2026-12-10-v3.3.2.md)。

- **海报墙的封面和作品页一致：** 开着年份或季度筛选时（「本季新番」这类预设也算），3.3.0 和 3.3.1 的海报墙把一部作品的封面换成了 Emby 里那一季自己的海报，和 Emby 的媒体库、点进去的剧集页面不是同一张，只有一季的番也会这样。现在海报、列表行、下方的信息条和新番时间表里片库有的条目一律用整部剧的封面，开不开筛选都一样；整部剧没有封面时才用这一季的。卡片上的文字照旧写选中的那一季。Apple TV 的原生海报墙也有年份和季度筛选，用的是照着同一条规则改的 Swift 代码，这一版同样改用整部剧的封面（只由自动测试覆盖，没有在屏幕上看过）。

**验证：** 这一版只跑了和这处改动有关的测试。Windows 发布构建上 14 项自动测试（海报墙、更新与版本、补帧扩展、安装包完整性）全部通过；发布构建连一台真实的 Emby 只读地看过：和反馈里同样的筛选下，画出来的 24 张卡片全部是整部剧的封面。Android 只做了构建和安装包核对（共用脚本与提交一致），没有在模拟器或真机上运行。Apple 这边对照数据的 11 项测试通过（Apple TV 的 Swift 实现和脚本一致），Mac 客户端对着虚构片库的海报墙测试通过，没有在模拟器、真机或真实片库上看过。完整的自动测试、便携版试运行和模拟器测试这一版都没有跑。

## v3.3.1 — 2026-12-10

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.3.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.1/TigerestTheater-3.3.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.3.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.1/TigerestTheater-3.3.1-x64.zip) | 同上；完整解压后运行 |
| Android | [3.3.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.1/TigerestTheater-3.3.1-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.3.1 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.1/TigerestTheater-3.3.1-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.1 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.1/TigerestTheater-3.3.1-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.1 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.1/TigerestTheater-3.3.1-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

Windows、Android、Mac、iPhone／iPad 与 Apple TV 一起更新到 3.3.1，只改了新海报墙上的两处。完整说明见[发布说明](docs/releases/2026-12-10-v3.3.1.md)。

- **海报墙上的右键菜单：** 在海报、列表视图的一行，或者新番时间表里片库有的条目上点右键（Mac 上按住 Control 点按也一样），弹出 Emby 网页自己的作品菜单（播放、添加到合集／播放列表／收藏、标记为已播放、编辑元数据、刷新元数据、删除等），和在 Emby 的媒体库页上点右键是同一个；有哪几项由 Emby 按服务器版本和账号权限决定。焦点在海报上时按键盘的菜单键也能打开。做完以后海报墙马上读一遍变化。Android 上长按海报弹出同一个菜单（在模拟器里用测试页面验证过）。iPhone／iPad 上，手指在海报、列表行或时间表条目上按住约半秒弹出，抬手不会打开作品；iPad 接鼠标或触控板点右键也弹出；以前长按海报出来的系统图片菜单（共享、存储到照片、拷贝）不再出现（只在模拟器里对着虚构的菜单验证过，没有在真机和真的触控板上试）。Apple TV 没有这个菜单，长按海报出来的仍是它自己的菜单。
- **看完的作品不再变暗：** 3.3.0 把看完的作品的海报调暗、降低了饱和度，看起来像封面的颜色出了问题。现在只在右上角打勾。Apple TV 上盖在看完的作品上的那层黑色也去掉了，勾保留。
- 片库里的作品，海报墙用的一直是 Emby 媒体库自己的封面，这一版没有改；Bangumi 的封面只用在新番时间表里片库没有的番上。

**验证：** Windows 发布构建上的完整 CTest 140 项全部通过，便携版试运行的 5 个页面测试通过；发布构建连一台真实的 Emby 4.10 只读地核对了海报、列表和时间表上的右键、菜单键和 Esc，没有在真实服务器上选菜单里的任何一项。Android 的单元测试、模拟器上的海报墙测试（含真实触摸的长按）和从 3.3.0 的覆盖安装通过，没有在真机上试。Mac 的 111 项自动测试通过，右键和 Control 点按在虚构片库上用真实的鼠标输入验证过，并在一台真实的 Emby 上只读地看过一次。iPhone／iPad 的两台模拟器各跑了整套 45 项界面测试（未通过的几项单独重跑都通过），长按和 iPad 指针右键只在模拟器里对着虚构的菜单验证过。Apple TV 模拟器上 19 项界面测试 16 项通过、3 项跳过。iPhone／iPad 和 Apple TV 的安装包没有装到真机。

## v3.3.0 — 2026-12-10

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.3.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.0/TigerestTheater-3.3.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.3.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.0/TigerestTheater-3.3.0-x64.zip) | 同上；完整解压后运行 |
| Android | [3.3.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.0/TigerestTheater-3.3.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.3.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.0/TigerestTheater-3.3.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.3.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.0/TigerestTheater-3.3.0-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.3.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.3.0/TigerestTheater-3.3.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

五个平台一起更新到 3.3.0。

**新海报墙与新番时间表，首页可以放「继续观看」**

- 连接 Emby 时，剧集和电影媒体库打开的是客户端自己的海报墙：按观看状态、放送、季度、每周几、标签、原作、动画制作、评分、集数筛选，选项后面带剩余部数；片名、拼音、谐音、别名搜索；八种排序；海报和列表两种视图；选中一部时底部显示资料和「继续看第 N 集」。右上角「原版视图」回 Emby 自己的页面，「设置 → 客户端 → 新海报墙」可以关。
- 剧集库有「新番时间表」：这一季在播的番按周一到周日排成七列，写着几点更新、这周第几集、片库里有没有；可以只看在追的，也可以展示全部当季新番。
- 标签、Bangumi 评分、制作和播出时间由大河的社区服务提供（资料来自 Bangumi 番组计划的公开数据、bangumi-data 和 TMDB）。客户端只发送 TMDB 编号和季号；「设置 → 客户端 → 获取番剧资料」可以关，关掉后只用 Emby 的资料。
- 首页最后一项原来固定是「收藏」，现在可以在「设置 → 首页 → 汇总栏目」里选，默认是「继续观看」：汇总所有媒体夹里看了一部分的作品。
- Jellyfin：装了 Media Bar 插件的服务器上，它的横幅不再盖住沉浸式首页（[#51](https://github.com/Tigerest/Tigerest-Theater/issues/51)）。
- 触摸屏：用手指横滑一排内容（首页的横排、新番时间表）之后，下一次点按不再没反应。

## v3.2.2 — 2026-12-09

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.2.2 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.2/TigerestTheater-3.2.2-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.2.2 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.2/TigerestTheater-3.2.2-x64.zip) | 同上；完整解压后运行 |
| Android | [3.2.2 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.2/TigerestTheater-3.2.2-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.2.2 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.2/TigerestTheater-3.2.2-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.2.2 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.2/TigerestTheater-3.2.2-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.2.2 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.2/TigerestTheater-3.2.2-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

五个平台一起更新到 3.2.2（Apple TV 的上一版是 3.2.0，其余是 3.2.1）。

**手机小窗播放、自动横屏，跳转秒数可调**

- Android、iPhone／iPad 可以小窗播放（画中画，[#46](https://github.com/Tigerest/Tigerest-Theater/issues/46)）：播放器里有「小窗」按钮，小窗里有字幕，能播放／暂停、快退、快进，自动播放下一集时不关。离开应用时也能自动进小窗，Android 默认打开，iPhone／iPad 默认关闭。
- 手机播放视频时自动横屏，不受系统旋转锁定影响；播放器里有横竖屏切换按钮。竖着拍的视频保持竖屏，平板不自动旋转。
- iPhone／iPad 与 Apple TV 可以连接 `http://` 公网域名的自建服务器了（[#52](https://github.com/Tigerest/Tigerest-Theater/issues/52)）。
- Windows 与 Mac：快捷键里的六个跳转动作可以各自设置秒数（0.1 到 3600）和是否精确跳转（[#47](https://github.com/Tigerest/Tigerest-Theater/issues/47)）。
- Windows 与 Mac：更新后自动删除旧的安装包（开发机上攒了约 5.3 GB）；核对安装包时窗口不再卡住几秒。
- Android：播放器显示控制栏时不再一直重复排版；播放状态只在变化时报告给系统，以前每帧一次。
- iPhone／iPad：在后台暂停、回来再播放时，画面不再比声音晚约 3.5 秒；转屏后画面偶尔只露出一角的问题已修复。

## v3.2.1 — 2026-12-07

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.2.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.1/TigerestTheater-3.2.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.2.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.1/TigerestTheater-3.2.1-x64.zip) | 同上；完整解压后运行 |
| Android | [3.2.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.1/TigerestTheater-3.2.1-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.2.1 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.1/TigerestTheater-3.2.1-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.2.1 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.1/TigerestTheater-3.2.1-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.2.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

Windows、Android、Mac 与 iPhone／iPad 一起更新到 3.2.1（Windows 的上一版是 3.2.0.2，其余是 3.2.0）。Apple TV 不用网页脚本，这些修复不涉及它，仍是 3.2.0。

**海报落点、主题曲、打开本地视频等修复**

- 连接 Emby 4.9 时，竖屏或窄窗口里从媒体库点开剧集或电影，海报飞到了详情页顶部的背景图上：Emby 4.9 先显示背景图、约 0.1 秒后才放海报，客户端在海报出来之前就定了落点。现在等海报出来再落（只有单集这种图被 Emby 藏起来的页面才落在背景图上）。
- 连接 Emby 时剧集页的主题曲又能播放了（4.8 不再弹「播放错误」），flac、m4a 等主题曲不转码；「设置 → 首页」新增「播放主题曲」开关，默认打开。
- 退出登录后在登录页按返回，现在会打开客户端的服务器列表，不再一直停在登录页。
- Windows：部分 Windows 11 上点「打开本地视频」或按 `Ctrl+O` 没有反应（[#50](https://github.com/Tigerest/Tigerest-Theater/issues/50)）：Qt 在另一个线程里打开系统的选择文件窗口，被系统拒绝。现在选择窗口（包括导入 RIFE 扩展包）在主线程里打开。
- Windows：播放时整个窗口「未响应」几秒到几分钟：任务栏代码每次播放位置变化都同步向播放内核问片长，内核卡住时界面跟着等。现在改用内核主动报告的片长。内核本身卡住（开着 RTX 视频增强、显示器切到 23.976 Hz 时）的原因还没查清，列为已知问题。

## v3.2.0.2 — 2026-12-03

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.2.0.2 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0.2/TigerestTheater-3.2.0.2-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.2.0.2 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0.2/TigerestTheater-3.2.0.2-x64.zip) | 同上；完整解压后运行 |
| Android | [3.2.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.2.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.2.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.2.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

只发布 Windows（安装版和便携版）；Android、Mac、iPhone／iPad 与 Apple TV 仍是 3.2.0，检查更新不会提示这一版。

**RTX Video HDR 中间调偏亮、颜色偏淡**

- 开着「NVIDIA RTX Video HDR」时，中间调偏亮、整体发白，红、蓝、品红这类饱和的颜色偏淡。RTX 已经按屏幕峰值把画面转换成了 HDR，播放器测到的峰值和屏幕一样高，又用 BT.2446A 做了一次色调映射。现在 RTX Video HDR 转换画面时「HDR 色调映射」暂时固定为「直接裁切高光」，关掉后恢复原来的设置；专业模式里这一项这时不能改，并写明原因。
- 开发机上用逐像素生成的测试卡截取实际送给屏幕的画面：灰阶 128 从 74 尼特回到 51 尼特（应为 51），红、蓝、品红的色度偏差从 0.021、0.025、0.012 降到 0.0022、0.0061、0.0055。HDR 片源、RTX 超分辨率和关掉 RTX 时的画面不变；播放内核和 3.2.0.1 相同。
- 只在开发机（RTX 4090，峰值 560 尼特的 HDR 显示器）上实测，峰值更高的显示器和其他显卡没有验证。

## v3.2.0.1 — 2026-12-03

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.2.0.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0.1/TigerestTheater-3.2.0.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.2.0.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0.1/TigerestTheater-3.2.0.1-x64.zip) | 同上；完整解压后运行 |
| Android | [3.2.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.2.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.2.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.2.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

只发布 Windows（安装版和便携版）；Android、Mac、iPhone／iPad 与 Apple TV 仍是 3.2.0，检查更新不会提示这一版。

**RTX Video HDR 画面发灰**

- 开着「NVIDIA RTX Video HDR」播放内嵌 ICC 色彩配置文件的 SDR 视频时，整个画面发灰：暗部被抬亮，白色变暗，颜色淡了一半左右。播放内核把视频里说明「按 sRGB 编码」的配置文件带到了 RTX 输出的 HDR10 画面上，渲染器于是按 sRGB 曲线去读 HDR 的数值。现在 RTX Video HDR 改变了画面的编码时，播放内核丢掉这份配置文件。
- 全范围 BT.601 矩阵的高清视频交给显卡时被当成 BT.709 矩阵，颜色略偏；现在先按矩阵选显卡的色彩空间。
- 没有内嵌 ICC、有限范围的普通视频（大多数番剧和电影）画面不变，RTX 超分辨率也不受影响。新播放内核的原始构建产物 `Tigerest-mpv-rife-x64-a64903e.zip` 在 3.2.0.1 发行页。
- 颜色修正只在开发机（RTX 4090）上用一段内嵌 sRGB ICC 的视频实测过，其他显卡和内嵌其他配置文件的视频没有验证。

## v3.2.0 — 2026-12-03

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.2.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.2.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-x64.zip) | 同上；完整解压后运行 |
| Android | [3.2.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.2.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.2.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.2.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.2.0/TigerestTheater-3.2.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

Windows、Android、Mac、iPhone／iPad 与 Apple TV 一起更新到 3.2.0。Android 的上一个安装包是 3.1.0，其余平台是 3.1.1。

**媒体库搜索增强（连接 Emby 时）**

- Emby 自己的搜索只从片名的第一个字找起，不认拼音，繁体和简体也当成不同的字。这一版起，客户端自己记一份片库里的片名（电影、剧集、合集和视频），在 Emby 的搜索页里输入时用它来找：
  - 片名中间的字（「巨人」找到《进击的巨人》），作品的原名同样能搜；
  - 拼音：全拼、最后一个音节只打了一半、首字母（`jjdjr`），多音字的每个读音都算；
  - 繁体、简体和日文汉字写法当成同一个字（「长安」和「長安」）；
  - 谐音：读音相同、字不一样也能找到（「鲁鲁修」找到《反叛的鲁路修》）；
  - 用空格分开的几个词可以分别出现在片名的不同位置。
- 界面仍是 Emby 自己的搜索页，海报墙、类型标签和近期搜索都没有变。媒体库内的搜索和「一起看」选片页的搜索同样生效。
- 结果的顺序：片名里直接含有所输入文字的排在最前，接着是服务器自己搜到的其他结果（单集、人物等），最后是靠拼音或谐音找到的。
- 片名列表在登录后自动下载并存在本机，之后只读取变化的部分；退出登录时删除。「设置 → 客户端 → 增强媒体库搜索」默认打开，关掉以后和 Emby 原来的搜索完全一样。
- 只在连接 Emby 时启用；单集的名字、人物和音乐仍按 Emby 的规则搜。
- **侧边栏（Windows、Mac 与 iPad）：** Emby 放在展开的侧边栏顶部的搜索框换成了「搜索」入口，和侧边栏收起时一样点它进搜索页，搜索框在搜索页上。

- **Apple TV：** 没有 Emby 的搜索页，这项增强用在媒体库海报墙上方的「搜索这个媒体库」里。进入一个媒体库，在搜索框里输入后确认，只在这个媒体库里找；片名中间的字、全拼、首字母、繁体和谐音都能搜到，结果的顺序和上面相同。片名列表在登录后自动下载，退出登录或在服务器列表里移除这台服务器时删除。Apple TV 上没有开关，连接 Emby 时一直生效。

**Android**

Android 上一个安装包是 3.1.0。除了上面的搜索，这个安装包还带上：

- 设置页打开时不再自动选中搜索框。以前屏幕键盘会立刻弹出来，盖住下半页。
- 「恢复本页默认值」只恢复这一页列出的设置。以前在「客户端」页点它，服务器地址、记住的服务器和引导的进度会一起被清掉。
- 3.1.1 的播放启动超时提示：视频文件的开头 75 秒还没有从服务器传完时，写明「视频文件一直没有打开，服务器传来的数据太慢」。

**Mac、iPhone／iPad 与 Apple TV**

Mac、iPhone／iPad 与 Apple TV 的上一个安装包是 3.1.1，这一版多的就是上面的搜索：

- **Mac：** 搜索在 Emby 的搜索页里，从侧边栏的「搜索」入口进。
- **iPhone／iPad：** 搜索在 Emby 的搜索页里，iPhone 上从底部标签栏的「搜索」进。用拼音键盘时不用先选字：字母还没变成汉字就能按拼音和首字母搜到。
- **Apple TV：** 见上面「Apple TV」一条。

## v3.1.1 — 2026-12-01

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.1.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.1.1/TigerestTheater-3.1.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.1.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.1.1/TigerestTheater-3.1.1-x64.zip) | 同上；完整解压后运行 |
| Android | [3.1.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.1.0/TigerestTheater-3.1.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.1.1 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.1.1/TigerestTheater-3.1.1-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.1.1 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.1.1/TigerestTheater-3.1.1-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.1.1 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.1.1/TigerestTheater-3.1.1-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

Windows、Mac、iPhone／iPad 与 Apple TV 更新到 3.1.1，Android 仍是 3.1.0。Mac、iPhone／iPad 与 Apple TV 的上一个安装包是 3.0.0：3.1.0 的首次使用引导从这一版起也在这三个平台上，Mac 还带上 3.1.0 的第三方弹幕服务。

**自定义快捷键（Windows 与 Mac）**

- 「设置 → 播放器设置」新增「快捷键」页，专业模式右侧栏最后也多了「快捷键」页，两处是同一份设置。播放、跳转、逐帧与倍速、声音、字幕与弹幕、画质与截图、界面七组共 39 个动作，每个动作列出它的按键。
- 点动作右边的「＋ 按键」，按下新的键或组合键就加上了：立即保存，正在播放的视频马上用新键，不用重启。点键上的 × 去掉这个键（去掉的默认键按了不再有反应），↺ 恢复这一项的默认键，页面的「恢复默认」恢复全部。设置页的搜索框也能按动作名称找到快捷键。
- 一个键只属于一个动作：按下的键已经属于别的动作时，写出是哪一个，点「改给这一项」才移过来。Alt+F4 留给关闭窗口，不能设为快捷键；只按 Ctrl、Shift 这些修饰键会继续等下一个键，点到别处就取消。
- 后退／前进 90 秒、切换字幕、字幕提前／推后 0.1 秒和打开播放器菜单这 6 个动作原来没有快捷键，现在可以自己分配。
- 需要 uosc 播放界面或弹幕插件的动作，插件关着时写明要在「设置 → MPV 画质与插件」里启用什么。uosc 菜单里的按键提示跟着改，去掉的默认键不再列出；切换画质档位和开关专业模式的按键在菜单里显示中文名称。
- 专业模式里录键时，按下的键只交给编辑器，不会退出专业模式或暂停；改了进出专业模式的键，右上角的退出按钮写出新的键。
- 只保存和默认不同的动作，以后版本调整默认键时，没改过的动作跟着新的默认键走。
- **Mac：** 修饰键写成 ⌃ ⌥ ⇧ ⌘；⌘Q、⌘W 这些菜单和窗口已经占用的组合键不能设为快捷键。按键按键盘上的键记名：⌥1 记成 ⌥1（不是它打出的「¡」），换成中文输入法也还是同一个键，小键盘的 + - * / 和主键盘上的同名键是同一个键。Mac 自带键盘的顶排默认是亮度和音量，进出专业模式的 F2 要同时按住 fn。

**自动故障报告（Windows）**

后台有两份「主线程卡住」的自动报告写着附带了线程调用栈，实际却没有日志。这一版改了三处：

- 客户端自己的诊断日志写满 2 MB 后，以前每写一行日志都要把整个文件重写一遍（约 1.4 毫秒，期间其他线程写日志都要等）。现在写满时一次删到 1.25 MB，之后照常追加。
- 自动报告等客户端交出日志的时间从 5 秒放宽到 20 秒；日志上传遇到网络错误、限流或服务器错误时，等几秒再试一次。
- 报告先读日志再发送，文字照实写：附上了日志才写「附带线程调用栈」；没附上时写明原因，例如「客户端 20 秒内没有交出日志」「最近 10 分钟没有日志」。

**播放启动超时的提示（Windows）**

- 后台有一份启动超时的报告：等了 75 秒，视频文件的开头还没有从服务器传完（例如内嵌大量字体的 MKV，文件头有几 MB）。这种情况的提示现在写明「视频文件一直没有打开，服务器传来的数据太慢」，建议在播放菜单的「流媒体品质」里选低一些的码率，或稍后再试。文件已经打开、卡在别处时，提示和以前一样。

**首次使用引导（Mac、iPhone／iPad 与 Apple TV）**

- 3.1.0 在 Windows 和 Android 上加入的引导，这一版起 Mac、iPhone／iPad 和 Apple TV 也有。新安装或新建配置后自动开始，要看完；从 3.0.0 或更早的版本升级后也会出现一次，可以跳过。Mac 和 iPhone／iPad 上，开始播放或离开页面会中断引导，下次回到首页时重新开始。
- **Mac：** 步骤和 Windows 相同，「播放器」「专业模式」两步配有截图（截图取自 Windows 客户端，编号和说明对得上）。专业模式一步写明 Mac 自带的键盘按 F2 要同时按住 fn。「客户端 → 客户端设置 → 重新打开引导」随时再看一遍。
- **iPhone／iPad：** 介绍媒体库、推荐海报、作品列表、作品页、一起看、评论区、客户端菜单、消息和播放器手势，设备能补帧时多一步「补帧」。新安装时从屏幕左边右滑是回到上一步；升级后点 × 或「跳过」退出。竖屏的 iPhone 上气泡横排在屏幕上方或下方。同样在「客户端 → 客户端设置 → 重新打开引导」再看一遍。
- **Apple TV：** 原生的 8 张卡片：欢迎、顶栏、媒体库、推荐海报、作品列表、作品页、遥控器播放和结束。讲到的部分保持亮着，卡片在它旁边。遥控器左右翻页，按下触控板继续；新安装时返回键回到上一张，升级后返回键或「跳过」退出。「播放设置 → 重新打开引导」再看一遍。

**Mac**

Mac 上一个安装包是 3.0.0。除了上面的快捷键和引导，这个安装包还带上：

- **第三方弹幕服务（3.1.0，#44）：** 「设置 → 弹幕样式 → 弹幕服务地址」可以填写兼容弹弹play API 的第三方弹幕服务，用法和 Windows 相同。
- **中文输入法下的标点键：** 简体拼音这类输入法下，逗号、句号、`<`、`>` 这些键打出的是全角标点，播放窗口以前把它们原样交给播放内核，上一帧、下一帧、上一集、下一集按了没有反应。现在按键盘上的键取名，换输入法不影响快捷键。
- **播放启动超时的提示**和 Windows 相同。诊断日志写满后不再每写一行都重写整个文件；自动故障报告仍只在 Windows 上。

**iPhone／iPad**

- 设置页打开时不再自动选中搜索框。以前 iPhone 上屏幕键盘会立刻弹出来，盖住下半页。
- 「恢复本页默认值」只恢复这一页列出的设置。以前在「客户端」页点它，服务器地址和记住的服务器会一起被清掉。

## v3.1.0 — 2026-11-24

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.1.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.1.0/TigerestTheater-3.1.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.1.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.1.0/TigerestTheater-3.1.0-x64.zip) | 同上；完整解压后运行 |
| Android | [3.1.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.1.0/TigerestTheater-3.1.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.0.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.0.0/TigerestTheater-3.0.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.0.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.0.0/TigerestTheater-3.0.0-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.0.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.0.0/TigerestTheater-3.0.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

Windows 与 Android 更新到 3.1.0。Mac、iPhone／iPad 与 Apple TV 这次没有新版本，仍是 3.0.0。

**首次使用引导（Windows 与 Android）**

- 新安装或新建配置后，客户端用一段引导介绍媒体库、推荐海报、作品列表、作品页、一起看、评论区、客户端菜单、消息和播放器，Windows 还有专业模式和补帧：页面变暗，正在讲的部分保持亮着，旁边的气泡写着标题、两三行说明和进度，用「上一步」「下一步」翻页。
- 新安装和新配置要看完引导（Esc 和返回键回到上一步）；从旧版升级后也会出现同一段引导，可以点 × 跳过。「客户端 → 客户端设置 → 重新打开引导」随时再看一遍。
- Windows 的「播放器」「专业模式」「补帧」三步配有真实客户端的截图，图上的编号和说明对应；窗口太小放不下图时只显示文字。Android 的播放器一步讲手势。
- 页面上没有的部分（例如还没有作品、窗口太窄时收起的顶栏按钮）直接跳过，进度跟着变。开始播放或离开页面会中断引导，下次回到首页时重新开始。

**第三方弹幕服务（#44）**

- Windows 的「设置 → 弹幕样式」新增「弹幕服务地址」：留空照旧使用大河弹幕服务；也可以填写兼容弹弹play API 的第三方弹幕服务，例如自己部署的 misaka_danmu_server 或 danmu_api。地址可以带路径，比如部署时设的令牌。
- 可以填多个接口，按顺序用逗号分隔，地址后可以用 `|` 或 `#` 加备注。自动匹配同时查询所有接口；手动搜索按填写顺序列出各接口的结果。填写后只使用列出的接口；共享匹配和共享校准只来自大河弹幕服务。
- 设置页会检查地址：带账号、查询参数或缺少 `http(s)://` 时提示原因，不保存。新地址从下一个视频开始使用。第三方服务只收到匹配要用的作品名、集数和「从源添加弹幕」里填的网址，收不到 Emby 登录信息或大河账号。
- Android 原来就有这一项，仍只读取一个地址；说明里补上了地址可以带路径。

**NVIDIA VFG 帧生成不再需要 RIFE 扩展（Windows）**

- 安装包自带 VFG 用的 Python 3.13.15 和 VapourSynth R79（程序目录的 `vapoursynth`，约 32 MB，许可文件在 `licenses\vapoursynth`），没装 RIFE 扩展也能用 VFG。装了 RIFE 扩展时，VFG 仍用扩展里同一版本的 VapourSynth。安装版因此从约 377 MB 增大到约 389 MB，便携包从约 502 MB 增大到约 518 MB。
- 没有 RIFE 扩展时，显卡是否支持 VFG 改为直接问 NVIDIA 驱动。不能用时设置页写明原因，例如显卡不是 RTX 40／50 系、没有找到 NVIDIA 的驱动。
- RTX 视频超分辨率（VSR）和 RTX Video HDR 由显卡驱动通过 mpv 的 d3d11vpp 滤镜处理，一直不需要 RIFE 扩展。

**全屏显示器（Windows）**

- 「设置 → 指定全屏显示器」选了另一块屏幕时，全屏以前留在窗口所在的屏幕，退出全屏时窗口才跳到选中的屏幕；刷新率又按选中的屏幕设置，两块屏幕刷新率不同时会大量丢帧。现在全屏直接出现在选中的屏幕上，退出后窗口回到原来的位置，播放内核也按这块屏幕读取刷新率和 ICC 配置。

**专业模式与着色器（Windows）**

- 「信号」卡片的「显示」一行在刷新率后面加上显卡送给这块屏幕的位深度和编码，例如「240.00 Hz · 10 bit RGB」，可以看出 10 bit 视频是否真的送到屏幕，或者 HDR 是否因为线材带宽不够只能输出 8 bit。
- 首次编译超过 5 秒的着色器（例如 ArtCNN C4F32 约 110 秒、C4F16 约 16 秒），在着色器库、「＋」选择列表、专业模式和 AI 指南里注明「首次启用要编译约 N 秒，期间画面停住，之后有缓存」。时间是在 i9-14900K 上测的。
- 播放内核修正了 libplacebo 在 Direct3D 11 上分配常量缓冲区的方式：FSRCNNX_x2_56_16_4_1 和四个 ArtCNN_Legacy_C4F32 着色器以前在 Windows 上编译失败（「Too many constant buffers in shader」），现在可以正常使用。原来能编译的着色器得到同样的结果，已有的着色器缓存继续有效。

## v3.0.0 — 2026-11-18

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.0.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.0.0/TigerestTheater-3.0.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.0.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.0.0/TigerestTheater-3.0.0-x64.zip) | 同上；完整解压后运行 |
| Android | [3.0.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.0.0/TigerestTheater-3.0.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [3.0.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.0.0/TigerestTheater-3.0.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.0.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.0.0/TigerestTheater-3.0.0-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.0.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.0.0/TigerestTheater-3.0.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

全部平台都是 3.0.0：Windows 与 Android 先发布，Mac、iPhone／iPad 与 Apple TV 随后加到同一个发行页。Windows 2.9.5.3 到 2.9.5.8 里 Android 也用得上的改动从这一版起进入 Android 安装包；Windows 这一版的一起看、首页和设置改动也随 Mac 安装包到 Mac 上。

**专业模式（Windows）**

- 播放时按 `F2`，或点 uosc 控制栏里的仪表盘按钮进入，再按 `F2` 或点右上角「退出专业模式」退出。画面缩到左边继续播放，右边分「画质」「补帧」「色彩」「声音」「字幕」「弹幕」「画面」七页列出能调的选项，改动立即作用到画面。
- 「画质」页显示处理顺序（从输入、解码、滤镜、着色器、缩放到输出），可以切换画质档位，在着色器链里临时卸下某个着色器、调整顺序或挂载新的。
- 按住「按住对比改动前」看改动前的画面；按住「按住看原始画面」看关掉所有着色器、去色带和画面调整，只用双线性缩放的画面。暂停时也能对比。
- 下方实时统计：信号（输入、解码、画面、色彩、显示、同步、缓存、音频）；GPU 渲染耗时按阶段列出，并和每帧的时间预算比较；视频帧率和屏幕实际呈现的帧率两条曲线；补帧、渲染、呈现、GPU 与 CPU 占用和丢帧的负载环。
- 「保存」把画质参数和着色器链写回当前档位，「保存为新档位…」另存一个继承当前档位的新档位，自己建的档位可以删除。同步模式、字幕字体／粗体／大小／垂直位置、显示器 ICC、VFG 和 RTX 写回「设置」里对应的项；弹幕样式的改动直接保存到「设置 → 弹幕样式」。「复制为 mpv.conf」导出改动的配置行。

**NVIDIA VFG 帧生成（Windows）**

- RIFE 之外的另一种补帧：NVIDIA Video Frame Generation。按 0.5 倍一档把帧率提高到源帧率的 1.5–5 倍（「自动」按 RIFE 目标帧率选最接近的一档），分低、中、高三档质量。
- 需要 RTX 40 或 RTX 50 系显卡（驱动 570.65 或更新）和已安装的 Windows RIFE 扩展（借用其中的 VapourSynth 运行库），硬件解码用回读（copy）或软解。显卡不支持时，设置页写明原因。
- 在「设置 → 视频」的「NVIDIA 帧生成（VFG）」和「VFG 倍数」里设置，重新打开视频后生效；播放中可以在专业模式的「补帧」页切换，立即生效。开启后这一集的 RIFE 让出。
- NVIDIA 的运行库（nvidia-vfx 0.2.0.0 里的 5 个 DLL，约 200 MB）随安装包放在 `vfg\nvidia`，按 NVIDIA 的许可原样分发，许可文件在 `licenses\nvidia-vfx`。打包时每个文件都按 NVIDIA 软件源公布的哈希校验。安装版因此从约 235 MB 增大到约 360 MB，便携包从约 300 MB 增大到约 479 MB。

**NVIDIA RTX 视频增强（Windows）**

- 「设置 → 视频」新增「NVIDIA RTX 视频超分辨率（VSR）」和「NVIDIA RTX Video HDR」，默认关闭；播放中改动立即生效，专业模式的「画质」页也能切换。
- VSR 由显卡驱动把视频放大到屏幕的分辨率（最多 4 倍），代替 mpv 的放大算法；视频不比屏幕小时不处理。RTX Video HDR 把 SDR 视频转换成 HDR 输出，HDR 片源不受影响，需要屏幕开着 Windows HDR；同时开着「播放 HDR 时自动开启系统 HDR」时，从下一个视频起 SDR 视频也会自动开启系统 HDR。
- 两项通过 mpv 的 d3d11vpp 滤镜交给驱动，排在所有滤镜和补帧之后。需要 RTX 20 系或更新的显卡，并在 NVIDIA App「系统 → 视频 → RTX 视频增强」里打开对应的开关。没有生效时，专业模式写出原因（视频不比屏幕小、屏幕没开 HDR、驱动不接受等）。

**设置与首页（Windows）**

- 「设置 → 视频」新增「显示器 ICC 色彩配置」：自动（默认）、始终使用、不使用。「自动」读取显示器的 ICC 配置文件，但系统已经在为这块屏幕管理色彩时（开着 Windows HDR 或「自动管理应用的颜色」）不读，免得校正两次。以前由画质档位里的 `icc-profile-auto` 决定，现在它只在开启「高级覆盖」时生效。
- 「设置 → 字幕」新增「字幕垂直位置」。
- 没有选定服务器时，打开后先选择使用方式：「本地播放」（本机文件、局域网共享、离线媒体）或「连接媒体服务器」（Emby／Jellyfin）。右上角固定有「设置」按钮。
- 播放时 `Ctrl+V` 能粘贴进 uosc 的输入框了（例如弹幕的「添加弹幕源」）；粘贴的文字去掉换行和首尾空格。

**专业模式（Mac）**

- 和 Windows 一样，播放时按 `F2` 或点 uosc 控制栏里的仪表盘按钮进入，再按 `F2` 或点右上角「退出专业模式」退出；窗口和全屏都能用，全屏进入的退出后仍是全屏。画面缩到左边继续播放，右边七页面板、下方实时统计、对比、保存和「复制为 mpv.conf」与 Windows 相同。
- Mac 上没有 NVIDIA VFG 和 RTX 视频增强，这两组不显示。「补帧」页是 RIFE 的状态、系统原生补帧（播放中切换方式和输出帧率，立即生效）和 mpv 时间插帧；负载环里的 GPU 占用读自系统的图形处理器统计。

**系统原生补帧（Mac、iPhone／iPad、Apple TV）**

- 新的补帧方式，用 Apple VideoToolbox 的帧处理器在图形处理器和神经引擎上补帧，不需要下载模型。「画质优先」用帧率转换，鬼影最少；「低功耗」用低延迟插帧，只有 2 倍和 4 倍，更省电。
- 处理 1080p 以内、30 fps 以内的 SDR 视频，其他片源和倍速播放保持原帧；镜头切换和停住的画面不补。跟不上播放时「画质优先」先改用低功耗，再跟不上就恢复原帧，并提示原因。
- Mac：「设置 → 视频」的「系统原生补帧」和「原生补帧输出帧率」（2 倍、60 fps、跟随屏幕刷新率），重新打开视频后生效，也可以在专业模式里切换。开启后由它代替 RIFE。
- iPhone／iPad：同样两项在「设置 → 视频」，ProMotion 屏幕「跟随屏幕刷新率」补到 120 fps；iPad 上开启后代替 RIFE。
- Apple TV：「播放设置 → 原生补帧」，只有低延迟插帧的 2 倍（tvOS 没有帧率转换）。
- 一起看：开着原生补帧时和 RIFE 一样靠停帧对齐，不再微调倍速。原生补帧在快于 1 倍时保持原帧，微调追进度时画面会在补帧和原帧之间来回切换。

**Mac**

- 首次打开先选择「本地播放」或「连接媒体服务器」，右上角固定有「设置」按钮。
- 「设置 → 视频 → 显示器 ICC 色彩配置」：「自动」在支持 EDR 的屏幕上不读 ICC，交给系统色彩管理（和 2.9.x 相同），其他屏幕读取；「始终使用」和「不使用」不看屏幕。「设置 → 字幕」新增「字幕垂直位置」。
- 一起看的改动（连续跳转只同步最后一次、房间一起换集、片尾、跟不上实时等）从这一版起也在 Mac 上。Mac 跳到关键帧后报告的落点改为画面实际所在的位置：以前报告的是跳转的目标（例如目标 20.010 秒、关键帧在 20.042 秒，报告 20.009 秒），关键帧间隔长的片源上会和画面实际的位置差出几秒，直到下一次位置报告。
- 专业模式里点过 uosc 控制栏的全屏按钮（或按 F11）以后，换集或停止播放时整个客户端会卡住、点不动，只能强制退出；现在不会了。专业模式里换画质或从 uosc 播放列表换集时，客户端窗口也不再被切出全屏。这两项修复在 11 月 19 日重新上传的 Mac 安装包里。

**iPhone／iPad**

- 下放桌面版的设置：「设置 → 视频」的系统原生补帧和输出帧率；「设置 → MPV」的画质参数（放大、色度放大、缩小算法、时间插帧、去色带的轮数／阈值／范围／颗粒、S 形放大、线性缩小、抗振铃、色域映射、HDR 峰值估算、抖动位深、字幕混合）和回退缓存，画质参数只在打开「用下方高级参数覆盖当前档位」时覆盖档位，和桌面版相同；「设置 → 字幕」的「字幕粗体」和「字幕垂直位置」。
- 连接时可以换服务器（#42）：打开应用后连接上次的服务器超过 1 秒，画面中间显示「正在连接」，可以点「切换服务器」中断这次连接、打开服务器列表，点「改用 …」直接连接另一个记住的服务器（例如在家用的局域网地址和在外用的 ZeroTier 地址），或打开离线媒体。自建服务器的地址没有回应时约 8 秒就停止并提示（以前要等页面加载超时，约 1 分钟），提示页上同样可以一键改用其他服务器。
- 锁屏或切到别的应用后回来，画面不再停住（以前声音继续、画面冻结在一帧上）：在后台时暂停视频解码，回来后恢复硬件解码和原生补帧。双击播放／暂停的提示 1 秒后自动消失（以前要等下一次手势）。这两项修复在 iPhone／iPad 安装包重新上传的构建 301 里。

**Apple TV**

- 首页右上角的「画质」改为「播放设置」：画质档位之外，加入桌面版也有的原生补帧、音画同步模式、画面比例、视频去隔行、HDR 色调映射、网络缓存、回退缓存、缓存不足时自动暂停、最大输出声道、音量标准化、音画偏移，以及字幕的字号、文字颜色、边框粗细和颜色、背景、位置、垂直位置、粗体、ASS 样式覆盖。设置保存在这台 Apple TV 上，从下一个视频起生效；默认值保持以前的播放方式。
- 有设置没能应用，或原生补帧保持原帧时，播放控制栏下方写出原因。

**一起看（Windows、Mac 与 Android）**

- 在房间里点击或拖动进度条、按住方向键连续跳转时，房间只收到最后一次跳转（Windows 上取它之前最近的关键帧）；本机先停在那里，等所有人都解出画面后一起开始。以前点一下进度条，其他人会依次收到暂停、跳转和播放。
- Windows：开着 RIFE 补帧时，跳到关键帧约 0.25 秒就能解出画面，跳到任意位置要 1.6–7 秒。需要对齐的成员改为停在房间前方的关键帧上，等房间播到那里。
- 同步对本机做了什么（在等谁、多久后开始、和房间差了多少）会在画面上提示。
- 房间里播放时点「下一集」「上一集」、自动播放下一集或在播放列表里选集，整个房间一起换过去；2.9.5.8 只有自己换了。
- 片子在房间里已经播完时，不再反复跳到文件末尾之后的位置。
- 跟不上实时播放的成员（例如显卡忙时补帧只有 0.5–0.75 倍速）45 秒内第 4 次落后时，先在后面接着播 1 分钟，并提示原因。
- Mac 2.9.5.9 的一起看修复（解出画面才开始、比房间快一点时停在当前画面等房间、跳转 4 次没赶上先接着播）这一版起也在 Windows 和 Android 上。
- Windows 暂停 5 秒以上再继续时，补帧的预热不再让本机比房间晚一秒以上开始。

**Android**

- 跳过片头（#39）：按 Emby 的「片头跳过模式」在画面右下角显示「跳过片头」按钮（控制栏出现时移到它上方，用遥控器或键盘时自动获得焦点），或者直接跳过并提示「已跳过片头」，条件和 Windows 2.9.5.8 相同。
- 外挂字幕：服务器单独提供的字幕改到后台加载，不再占着界面线程。选中的外挂字幕还在由服务器准备时，显示「正在加载字幕…」，最多等 10 秒就先开始播放，准备好后自动显示；最后没有拿到时提示加载失败，可以在字幕菜单里重新选择。
- 「设置 → 字幕」新增「字幕粗体」（Android 默认关闭）和「字幕垂直位置」，HDR 直出时客户端自己绘制的字幕也按这两项显示。
- 一起看的提示按各自的时长显示（1.5–16 秒，以前一律 3 秒），改用原生提示框，HDR 直出时也看得到（以前看不到）。播放器向页面报告跳转的开始和结束，一起看可以等画面解出再开始。
- 诊断日志记下播放是怎么结束的、结束在什么位置，随故障报告上传。

**Windows 2.9.5.3–2.9.5.8 里 Android 也用得上的改动**

- 播放启动：服务器响应慢时启动计时放宽到 75 秒，缓存还在增长时继续等；播放出错后在询问是否重试的对话框里选择不重试时，Emby 网页不再抛出内部错误。
- 连接 Emby 4.8–4.10 时不再运行服务器写进网页的脚本和样式表（#33），其他版本只隐藏美化脚本的加载遮罩。
- 评论：评论服务没有回应时自动再发一次，不会重复发表；发送被取消时提示「评论没有发出去，请再点一次」。
- 首页（#38）：快速划过底部海报时主视觉不再重影、断层。
- 弹幕：大河服务器 API 额度用完时直接提示。

## v2.9.5.9 — 2026-11-15

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.5.8 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.8/TigerestTheater-2.9.5.8-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.5.8 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.8/TigerestTheater-2.9.5.8-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.5.9 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.9/TigerestTheater-2.9.5.9-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

只发布 Mac；Windows 仍是 2.9.5.8，Android、iPhone／iPad 与 Apple TV 仍是 2.9.5，这些平台的检查更新不会提示这一版。Windows 2.9.5.4 到 2.9.5.8 里和 Mac 共用的改动从这一版起进入 Mac 安装包。

**一起看**

- 开着补帧（RIFE）在一起看房间里看片时，播放不再自己反复暂停、跳转、恢复，也不再因此让整个房间暂停等「缓冲」。以前客户端对齐进度时，播放器一报告跳到了位置就到点开始，而画面还要从前一个关键帧解码过来（一份 Mac 日志里是 0.2–3.3 秒），实际开始得晚，又要再对齐，连着重来最多 8 次。现在等画面解码出来才开始，也才向房间报告「准备好了」。
- 本机只是比房间快了一点时不再跳转，停在当前画面等房间赶上来。「显示器重采样」在 120 Hz 屏幕上播放 23.976 帧的视频比房间快 0.1%，开着补帧时每 5 分钟要对齐一次，现在是停顿约 0.3 秒。
- 跳转连着 4 次没赶上房间时，先从跳到的位置继续播放，30 秒后再对齐。
- 修复在 Windows 和 Mac 共用的代码里，Windows 要等下一个 Windows 安装包；在那之前 Windows 上可以在一起看时先关闭补帧。这一版没有在真实的一起看房间里验证：依据是那份日志、同步引擎的模拟测试和真实客户端里对新信号的检查。

**跳过片头（#39）**

- Mac 的内置播放器现在按 Emby 的「片头跳过模式」显示「跳过片头」按钮或自动跳过，条件和 Windows 2.9.5.8 相同。

**Windows 2.9.5.4–2.9.5.7 里 Mac 也用得上的改动**

- 播放启动：服务器响应慢时启动计时放宽到 75 秒；选中的外挂字幕还在由服务器准备时，最多等 10 秒就先开始播放；连续打不开视频时每次都马上报错。
- 评论和连接服务器：服务器域名带着连不通的 IPv6 地址时不再卡住或超时；评论服务没有回应时自动再发一次。
- 首页（#38）：快速划过底部海报时主视觉不再重影、断层。
- 连接 Emby 4.8–4.10 时不再运行服务器写进网页的脚本和样式表（#33）。
- 截图（#36）：没有设置截图目录时保存到「图片」文件夹里的 Tigerest Theater 文件夹，保存失败有提示。
- 弹幕：大河服务器 API 额度用完时直接提示。mpv.conf 编辑器的「复制给 AI」先用系统剪贴板。
- 图标（#34）：主体从 1016 px 缩到 824 px，和系统自带应用一样大。

## v2.9.5.8 — 2026-11-14

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.5.8 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.8/TigerestTheater-2.9.5.8-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.5.8 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.8/TigerestTheater-2.9.5.8-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.5.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.3/TigerestTheater-2.9.5.3-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

只发布 Windows（安装版和便携版）；Mac 仍是 2.9.5.3，Android、iPhone／iPad 与 Apple TV 仍是 2.9.5，检查更新不会提示这一版。这一版修的是 GitHub 上的 #39。

**跳过片头（#39）**

- 内置播放器现在按 Emby 的「片头跳过模式」处理服务器检测到的片头。以前这个设置在内置播放器里不起作用：Emby 的跳过按钮和自动跳过都写在它的网页播放界面里，内置播放器的画面由 uosc 接管，那个界面不显示。
- 选「显示跳过片头按钮」时，进入片头后画面右下角、控制栏上方出现「跳过片头」按钮，点击跳到片头结束；选「自动跳过片头」时直接跳过，并提示「已跳过片头」。
- 条件和 Emby 自带的网页播放器相同：服务器启用了片头检测，并且 Emby Premiere 有效。在一起看房间里不会自动跳过，只显示按钮。
- 片尾不会自动跳过；Jellyfin 服务器的片头跳过还没有做；Mac 版要等下一个 Mac 安装包。
- 这一版没有连着真实的 Emby 服务器播放验证过：按钮和自动跳过在真实客户端里用本地片段测过，读取片头标记和 Emby Premiere 校验只有单元测试。

## v2.9.5.7 — 2026-11-12

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.5.7 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.7/TigerestTheater-2.9.5.7-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.5.7 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.7/TigerestTheater-2.9.5.7-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.5.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.3/TigerestTheater-2.9.5.3-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

只发布 Windows（安装版和便携版）；Mac 仍是 2.9.5.3，Android、iPhone／iPad 与 Apple TV 仍是 2.9.5，检查更新不会提示这一版。这一版修的是后台 11 月 11 日收到的故障报告和 GitHub 上的 #38、#34。

**评论和连接服务器（IPv6 连不通时）**

- 服务器域名同时有 IPv4 和 IPv6 地址、而 IPv6 那个地址连不通时，客户端自己发出的请求不再卡住。有用户反馈看完一集后第一次发表评论仍然发不出去；2.9.5.6 的日志和服务端记录显示，第一次发送等满 15 秒，服务端没有收到任何请求。原因是这类请求走 HTTP/2 时只用一条连接、先连 IPv6，要等 30 秒才换 IPv4。现在改走 HTTP/1.1，先连 IPv6、0.3 秒后同时尝试 IPv4，哪个先连上用哪个。
- 评论、头像、连接服务器时的检测（以前这种情况下报「连接超时（5 秒）」）、专辑封面和下载都一样处理。电脑没有 IPv6 的不受影响；网页界面和播放本来就会同时尝试两种地址。
- 评论请求没有得到回应时，日志里多记一行它停在哪一步（未连接、连接中、已连接、请求已发出、开始收到回应），随故障报告上传。
- 这一版没有在 IPv6 连不通的网络上实测：开发机的网络不返回这个域名的 IPv6 地址，依据是服务端记录和 Qt 的连接逻辑。

**首页（#38）**

- 鼠标快速划过首页底部的海报、或按住方向键连续切换时，主视觉不再出现重影、水平断层和背景透出。以前每经过一张海报就加载并叠上一层大图和一层背景，旧图层要等新图显示 0.9 秒后才清除，连续划动时图层只增不减。现在文字和计数马上跟着变，大图等停留 0.12 秒才加载；大图一次只淡入一张，淡入完成就移除下面的旧图，任何时刻最多两层可见。

**Mac 图标（#34，随下一个 Mac 安装包生效）**

- 图标主体从 1016 px 缩到 824 px（1024 px 画布），和系统自带应用一样大；以前在程序坞、启动台和访达里比别的应用大一圈。这一版没有发布 Mac 安装包。#34 里的 macOS 15 支持没有变化，最低仍是 macOS 26。

## v2.9.5.6 — 2026-11-10

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.5.6 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.6/TigerestTheater-2.9.5.6-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.5.6 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.6/TigerestTheater-2.9.5.6-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.5.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.3/TigerestTheater-2.9.5.3-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

只发布 Windows（安装版和便携版）；Mac 仍是 2.9.5.3，Android、iPhone／iPad 与 Apple TV 仍是 2.9.5，检查更新不会提示这一版。这一版修的是后台 11 月 9 日收到的三类故障报告。

**播放启动**

- 选中的外挂字幕还在由服务器准备时，不再一直等到报「播放器启动超时（75 秒）」。两份报告里，服务器 73 秒都没有把一部 24 GB 电影的字幕交出来，播放一直没有开始。现在最多等 10 秒，之后先开始播放并提示「服务器还在准备字幕」，字幕准备好后自动显示；最后没有拿到时提示加载失败，可以在字幕菜单里重新选择。
- 服务器准备字幕慢这件事本身没有变，这种情况下开头一段没有字幕。

**音画同步**

- 垂直同步没有生效的电脑上（例如显卡驱动里关了垂直同步，或部分双显卡笔记本），默认的「显示重采样」会让画面越来越领先声音；一份报告的日志里画面比声音快 0.5–1.6 秒。现在播放中发现声音和画面持续相差 0.2 秒以上、同时不断有帧没有对上屏幕刷新时，自动改为跟随音频时钟并在画面上提示。这次运行里之后的视频也跟随音频时钟，直到修改「音画同步模式」。显示同步正常的电脑不受影响。
- 这一版是发现之后再改用音频时钟：每次打开客户端后的第一个视频仍可能先偏差 5 秒左右，画面再停顿一两秒对齐；改用音频时钟期间弹幕按视频帧率移动。报告里的那台电脑没有实测，修复是在本机模拟同样的情况验证的。经常遇到时可以直接把「音画同步模式」改成「跟随音频时钟」。

**评论**

- 发表评论时评论服务没有回应的，自动再发一次，不会重复发表；仍然失败才提示。发送被取消时提示「评论没有发出去，请再点一次」，以前按钮解锁后没有任何提示。
- 有用户反馈看完一集后第一次发表有时发不出去。这份报告的日志里没有录到失败的过程，原因没有确认；这一版起，发送失败的原因会记在日志里，随下一份故障报告一起上传。

## v2.9.5.5 — 2026-11-09

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.5.5 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.5/TigerestTheater-2.9.5.5-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.5.5 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.5/TigerestTheater-2.9.5.5-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.5.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.3/TigerestTheater-2.9.5.3-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

只发布 Windows（安装版和便携版）；Mac 仍是 2.9.5.3，Android、iPhone／iPad 与 Apple TV 仍是 2.9.5，检查更新不会提示这一版。

**服务器写进网页的美化和扩展（#33）**

- 连接 Emby 4.8–4.10 时，客户端不再运行服务器写进网页的脚本和样式表，例如 emby-crx 这类美化、网页版弹幕和外部播放器按钮。这些内容是给 Emby 自带网页写的，本客户端有自己的首页、弹幕和播放器；2.9.5.4 只隐藏了美化脚本的加载遮罩，脚本本身还在运行。服务器不用改，用浏览器打开的 Emby 网页端不受影响。
- Emby 4.11 及以后、4.8 以前和 Jellyfin 的网页不做改动，仍只隐藏加载遮罩。

## v2.9.5.4 — 2026-11-09

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.5.4 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.4/TigerestTheater-2.9.5.4-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.5.4 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.4/TigerestTheater-2.9.5.4-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.5.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.3/TigerestTheater-2.9.5.3-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

只发布 Windows（安装版和便携版）；Mac 仍是 2.9.5.3，Android、iPhone／iPad 与 Apple TV 仍是 2.9.5，检查更新不会提示这一版。

**播放启动**

- 服务器第一次响应慢时，不再 30 秒就报「播放器启动超时（30 秒）」并停止播放，现在等到 75 秒。后台收到的 14 份启动超时报告都发生在 2.9.5.3 上，日志里播放内核还在等服务器返回数据（一次读取等了 15–29 秒）。这一版只是多等一会儿，服务器响应慢这件事本身没有变，开始播放仍可能要等较久；服务器完全不回应时，也要等到 75 秒才报超时。
- 连续几次打不开视频时（例如服务器地址解析失败），每一次都会马上报错。以前后面的某一次可能收不到失败的消息，要干等到超时。
- 播放出错后，在询问是否重试的对话框里选择不重试时，Emby 网页不再抛出内部错误、跳过停止播放的处理。

**弹幕（#32）**

- 部分 Windows 自带的 curl 不支持压缩，弹幕请求发出之前就失败，表现为搜索结果为空、哔哩哔哩来源加载失败。现在 curl 不支持时不再要求压缩，哔哩哔哩的弹幕内容由客户端解压。
- 大河服务器的 API 额度用完时，提示「大河服务器API额度已耗尽，请明日重试」，不再显示重试倒计时。

**截图（#36）**

- 没有设置截图目录时，截图保存到系统「图片」文件夹里的 Tigerest Theater 文件夹。以前默认写到程序目录，安装版没有写入权限，截图不会保存。mpv.conf 里设置的 `screenshot-directory` 仍然优先。
- 截图保存失败时，画面上会提示「截图保存失败，请检查截图目录是否可以写入」。以前失败只记在日志里。

**mpv.conf 编辑器**

- 「复制给 AI」改用系统剪贴板，不再受网页剪贴板权限影响。

**服务器美化脚本（#33）**

- 服务器用了 emby-crx 这类改写网页的美化脚本时，登录后不再一直转圈、无法点击。这类脚本的全屏加载遮罩要等 Emby 原版首页出现才会移除，本客户端的首页不满足条件；现在客户端直接隐藏这个遮罩。

**色彩**

- Windows 开着「自动颜色管理」（ACM）时，mpv 不再自动读取显示器的 ICC 配置文件，避免颜色被校正两次。打开「用下方高级参数覆盖当前档位」时仍以高级参数为准。

**诊断报告**

- mpv 提示音画不同步时，日志里多记一组数字（音画偏差、显示器帧率、丢帧数等），提示当时和 3 秒后各记一次。有用户反馈的音画不同步这一版没有修复，这组数字用来查原因。

## v2.9.5.3 — 2026-11-04

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.5.3 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.3/TigerestTheater-2.9.5.3-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.5.3 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.3/TigerestTheater-2.9.5.3-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.5.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.3/TigerestTheater-2.9.5.3-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

发布 Mac 与 Windows（安装版和便携版）；Android、iPhone／iPad 与 Apple TV 仍是 2.9.5，检查更新不会提示这一版。Mac 版先发布，Windows 版随后加入同一个发行页。

**RIFE 补帧（Mac）**

- 开着补帧播放部分视频时，不再一开始播放就闪退。帧率带零头的视频会触发这个问题，例如容器标的是 23.9988 帧（23.976、24、25 这些常见帧率不受影响）：补帧插件算出的输出帧率不合规，补帧滤镜创建失败，插件又没有释放输入画面，播放内核清理滤镜时直接退出。现在输出帧率合规，帧率真正固定的这类视频可以正常补帧；补帧滤镜以后再因为别的原因创建失败，也只是不补帧，不会闪退。每帧实际时长和容器标的帧率对不上的视频（例如容器标 23.9988 帧、实际每帧 40 毫秒）仍会提示「变帧率视频保持原帧播放」。


**播放窗口的鼠标（Mac）**

- 播放时鼠标停住不动，会按 mpv.conf 里的 `cursor-autohide`（默认 0.8 秒）自动隐藏；移到底部进度条等控件上时照常显示。以前 Mac 的播放窗口里鼠标一直不隐藏：客户端给 mpv 注册的快捷键（F11、Ctrl+J、ESC 停止等）没有声明不需要鼠标，mpv 因此一直认为鼠标在被使用。Windows 由客户端自己隐藏鼠标，不受影响。


**播放启动（Windows、Mac）**

- 网速慢、缓存还在加载时，不再在 30 秒时报「播放器启动超时（30 秒）」并停止播放。以前开始播放满 30 秒，即使画面已经出来、缓存正在往上涨，也会被当成启动失败；现在只要缓存在 10 秒内有增长就继续等，缓存长时间不涨才报超时。


**外挂字幕和音轨（Windows、Mac）**

- 选用 Emby 的外挂字幕（例如服务器要从视频里现提取的字幕）时，窗口不再卡住。以前要等服务器把字幕传回来窗口才响应，服务器慢时会冻住好几秒（诊断报告里有一次 8 秒）。现在字幕在后台加载，窗口照常响应；视频仍然等选中的字幕加载好再开始，开头不会缺字幕。字幕加载期间换了别的字幕或关掉字幕，迟到的那一条不会把选择改回去。外挂音轨同样处理。


**画质档位（Windows、Mac）**

- 切换画质档位时窗口不再卡住。以前每改一项设置都要等视频输出重新编译着色器，暂停时切换会冻住好几秒（诊断报告里有一次 5.6 秒）。现在各项设置按顺序在后台生效，窗口照常响应；有设置不被接受时照旧提示。着色器重新编译期间，画面和 mpv 菜单仍可能顿一下。


**诊断报告（Windows）**

- 日志里的中文不再是乱码。以前报错信息、文件路径等中文在诊断报告里显示成乱码，现在原样保留。

## v2.9.5.2 — 2026-11-03

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.5.2 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.2/TigerestTheater-2.9.5.2-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.5.2 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.2/TigerestTheater-2.9.5.2-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.5.2 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.2/TigerestTheater-2.9.5.2-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

发布 Windows（安装版和便携版）与 Mac；Android、iPhone／iPad 与 Apple TV 仍是 2.9.5，检查更新不会提示这一版。

**mpv.conf 编辑器（Windows、Mac）**

- 长行自动换行，不再左右滚动。以前编辑器不换行，一行太长时整个编辑区可以被左右拖动，行首的字符被挡住，长的中文注释最明显。现在超出宽度的行在编辑器里折行显示，行号、错误和警告标记、「+」插入按钮都跟着折行后的行对齐；客户端维护的头部和尾部，以及恢复默认配置和粘贴时显示的改动对比，也改为折行。折行只影响显示，保存的 mpv.conf 不变。

## v2.9.5.1 — 2026-10-30

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.5.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.1/TigerestTheater-2.9.5.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.5.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.1/TigerestTheater-2.9.5.1-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.5.1 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5.1/TigerestTheater-2.9.5.1-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

发布 Windows（安装版和便携版）与 Mac；Android、iPhone／iPad 与 Apple TV 仍是 2.9.5，检查更新不会提示这一版。

**高刷新率播放节奏（Windows）**

- 按音频时钟播放时（RIFE 窗口补帧，或音画同步选了「音频」），mpv 翻页不对齐屏幕刷新，240 Hz 屏幕上 59.94 帧在 3 次、5 次刷新之间交替，移动的弹幕看起来一顿一顿的。播放内核（libmpv）加了 Windows 翻页补丁：精确等到翻页时刻，再把每一帧对准屏幕刷新提交；窗口由系统合成时，按每一帧实际上屏的那次刷新，在两个提交位置之间自动选择更稳的一个。测到的刷新周期和标称值相差 5% 以上（例如可变刷新率生效）时不对齐。「显示器重采样」不受影响。
- 实测（4K 240 Hz、RTX 4090，RIFE 4.25 把 23.976 帧补到 59.94 帧，开着弹幕）：每分钟交替从 316–343 对降到全屏 7.5–9.5 对、窗口 18.5–47.5 对；晚一次刷新才显示的帧，全屏从约 18% 降到 0，窗口从 7–9% 降到 0.4–1.1%；都没有掉帧。
- 播放内核换成 GitHub Actions 构建的 `Tigerest-mpv-rife-x64-5122104.zip`（随本版发布），打包时按 `dev/windows/rife/mpv-runtime-lock.json` 核对。

**RIFE 补帧（Windows）**

- 全屏补帧时保留设置里的「显示器重采样」，弹幕每次屏幕刷新都移动（2.9.5 在全屏和窗口都改用音频时钟）；窗口仍用音频时钟，因为显示器重采样在系统合成下会掉帧。全屏被系统合成、显示器重采样持续错时（例如有置顶的小窗口盖在视频上），这一集自动改回音频时钟，不弹性能提示，下一集再试。
- 暂停 5 秒以上再继续时，先在当前位置重新准备画面（期间显示缓冲，约 1–3 秒），不再落后 70–150 ms、掉 9–24 帧。

**弹幕（Windows）**

- 音频时钟下弹幕跟着每一帧画面绘制，不再每 16.7 秒顿一下或跳一步。
- 显示器重采样使用系统报告的精确刷新率（例如 59.94 Hz，不再取整成 59 Hz），开始播放时音频速度不会被取整误差带偏。

**字幕字体（Windows）**

- 默认字幕字体从 Segoe UI 改为微软雅黑粗体。Segoe UI 没有中文字形，中文逐字回退到不同的系统字体，同一行粗细不一。
- 新增「字幕粗体」设置，默认开启，只作用于 SRT 等纯文本字幕；ASS 字幕仍按脚本自带的样式。
- 字幕字体还是原来默认的 Segoe UI 的，升级后自动换成微软雅黑一次；自己选的字体不变。弹幕也改用微软雅黑。

**字幕字体（Mac）**

- 默认字幕字体从 Segoe UI 改为冬青黑体（Hiragino Sans GB），粗体用它的 W6。Mac 没有 Segoe UI，中文只能逐字回退到系统里的其他字体，同一行粗细不一；冬青黑体是每台 Mac 都自带的系统字体，简体中文字形完整，粗细和字面大小接近微软雅黑粗体。弹幕也改用冬青黑体。
- 新增「字幕粗体」设置，默认开启，只作用于 SRT 等纯文本字幕；ASS 字幕仍按脚本自带的样式。
- 字幕字体还是原来默认的 Segoe UI 的，升级后自动换成冬青黑体一次；自己选的字体不变。字体列表里也可以改选苹方。

**弹幕（Mac）**

- 音画同步选了「音频」时，弹幕跟着每一帧画面绘制，不再每隔一段时间顿一下或跳一步。默认的「显示器重采样」不受影响。

## v2.9.5 — 2026-10-27

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.5 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.5 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.5 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.5 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.5 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.5/TigerestTheater-2.9.5-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

**本地播放器（Windows）**

- **直接播放本地视频：** 在资源管理器里对视频文件右键「打开方式」选大河影院，或把视频拖到大河影院的快捷方式上，不用连接媒体服务器就能播放。安装版会把大河影院加进 mkv、mp4、mov、avi、ts、m2ts、rmvb 等 24 种视频格式的「打开方式」列表，不改动现有的默认播放器；想默认用大河影院打开，在 Windows 的「默认应用」里选择即可。
- **播放列表：** 单独打开一集时，同一文件夹里的视频按文件名排成播放列表（第 2 集在第 10 集前面），从打开的这一集开始播，播完自动接下一集；一次选中多个文件打开时，列表就是选中的这些文件。控制栏的播放列表、上一个／下一个，以及任务栏缩略图和键盘媒体键的上一个／下一个，都在这个列表里切换。
- 大河影院已经开着时再打开文件，会交给已经打开的窗口播放，不会多开一个。
- 服务器选择页和客户端菜单新增「打开本地视频」，快捷键 Ctrl+O。
- **不使用在线服务：** 本地播放不搜索、不加载弹幕（弹幕按钮隐藏），不上报播放进度，也没有评论和一起看。用视频文件启动时不会自动连接上次的服务器；需要媒体库时，在选择页点要连接的服务器。
- 正在播放服务器上的视频时打开本地文件，原来的播放先正常结束，进度照常保存，本地文件的播放不会记到那个条目上。
- 音轨和字幕由 mpv 自动选择，和视频同名的外挂字幕（如 `.srt`、`.ass`）会自动加载。列表最后一个播完或停止后回到服务器选择页；打不开的文件会提示文件名，并接着播下一个。
- 修复 mpv 不经过客户端、自己换到另一个文件时（例如从 uosc 的文件浏览里选择）只有声音、画面黑屏。

**服务器播放选集（所有平台）**

- 从剧集页点「播放」继续看下一集时，Emby 只把这一集排进播放队列，播放列表里也只有这一集，没法选别的集。现在队列里只有一集时，播放列表列出这一季的各集并标出当前集；在列表里选别的集，或按上一个／下一个（包括任务栏和键盘媒体键），都会换到对应的一集。

**页面转场（Android）**

- 点下海报或媒体库后，下一个页面在 0.7 秒内就能操作：首页→详情、海报墙与详情之间约 0.61–0.68 秒，首页→媒体库约 0.58–0.64 秒，返回首页约 0.35–0.39 秒（2.9.4 约 0.95–2.2 秒）。海报按下就起飞，飞行方式和桌面相同，不再先抬起、等新页面稳定再飞。
- 页面背景的模糊光晕改为预先画好的小图（和 Mac 相同），切换页面时不再整片重新绘制。
- 修复转场中的闪烁：返回时海报空白三帧、落地时卡片或详情海报空白一帧、按下的首页封面位置空白三帧；滚动过的海报墙飞出时变成列表顶部的空白（这一处在各平台共用的转场脚本里，桌面一并修复）。

**客户端信息（Windows、Mac 与 Android）**

- 注册或登录评论账号、用 Emby 账号登录评论、创建一起看房间，以及向大河弹幕服务请求弹幕时，附上客户端名称、版本和平台（例如 Tigerest Theater 2.9.5 Windows），后台据此记录用的是哪个客户端。不包含设备标识、账号或密码；向其他弹幕源请求时不附带。

**加密连接（Windows、Mac 与 Android）**

- 大河专属服务器的公网连接改用 HTTPS：Emby 页面、评论、弹幕、一起看和检查更新都走加密连接。在 NAS 所在的局域网里仍然直接连接，不受影响。
- 升级后第一次打开会换到新的加密地址，需要重新登录一次 Emby（新地址对网页来说是另一个网站，原来保存的登录不会带过来）。
- 旧版客户端使用的公网地址还会保留一段时间，之后关闭；关闭后 2.9.4 及更早的版本无法从公网连接，请尽快升级。

**版本号与构建号（Windows、Mac 与 Android）**

- 之后的小修复用四段版本号（例如 2.9.5.1），可以只给需要的平台发修复版，不必全平台一起升级。2.9.5 起检查更新能识别这类版本，没有当前平台安装包的修复版不会提示；2.9.4 及更早的版本识别不了，需要先升级到 2.9.5。
- 更新窗口在「当前版本」下面显示构建号，方便确认装的是哪个包：Windows 和 Mac 为提交编号和构建日期，Android 为版本代码和提交编号。Android 版本代码的末两位就是第四段版本号（2.9.5 为 2090500，2.9.5.1 为 2090501）。

**播放统计（Windows 与 Mac）**

- mpv 统计信息的第 2 页（帧耗时）默认在各渲染步骤的数字旁画出最近的耗时曲线。在 4K 240 Hz 屏幕、默认着色器档位下实测，曲线每帧只多用约 17 µs 的叠加层 GPU 时间。

**离线媒体（Windows 与 Mac）**

- 修复播放离线下载的视频时没有声音和字幕：离线播放改用本地播放流程，自动选择音轨和字幕，同样不加载弹幕、不上报进度。

**设置菜单（Windows 与 Mac）**

- 没有连接服务器时也能打开完整设置：服务器选择页新增「设置」按钮。
- 独立打开的设置窗口改为和连上服务器时一样的左侧分组菜单：「播放器设置」（客户端、视频、音频、字幕、MPV 画质与插件、弹幕样式）在前，「媒体库设置」在后；窗口较窄时改用同样分组的下拉菜单。

**本地播放器（Mac）**

- 在访达里对视频选「打开方式 → 大河影院」，或把视频拖到程序坞里的大河影院图标上，不用连接媒体服务器就能播放。和 Windows 一样，24 种视频格式只加进「打开方式」，不改动默认播放器；想默认用大河影院打开，在视频的「显示简介 → 打开方式」里选择后点「全部更改」。
- 播放列表、不使用在线服务、打不开的文件提示文件名等规则和 Windows 相同；大河影院已经开着时再打开文件，交给已经打开的窗口播放；在访达里一次选中多个文件打开，列表就是这些文件。
- 「打开本地视频」的快捷键是 ⌘O，播放器设置是 ⌘,。

**iPhone、iPad 与 Apple TV**

- 加密连接：和 Windows、Android 一样，大河专属服务器的公网连接改用 HTTPS，评论、弹幕和检查更新都走加密连接，iPhone 与 iPad 的 Emby 页面和一起看也是；局域网不变。iPhone 与 iPad 升级后需要重新登录一次 Emby；Apple TV 的登录会自动换到新地址，不用重新登录。
- 客户端信息：评论登录、一起看建房和大河弹幕请求同样附上客户端名称、版本和平台（iOS、iPadOS 或 tvOS）。
- 检查更新能识别四段版本号；iPhone 与 iPad 的更新窗口显示构建号（构建编号和提交编号）。Apple TV 没有应用内更新检查。
- Apple TV 播放时的选集列表不再列出服务器上缺失的集。

## v2.9.4 — 2026-10-23

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.4 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.4/TigerestTheater-2.9.4-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.4 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.4/TigerestTheater-2.9.4-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.4 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.4/TigerestTheater-2.9.4-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.4 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.4/TigerestTheater-2.9.4-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [2.9.4 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.4/TigerestTheater-2.9.4-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [2.9.4 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.4/TigerestTheater-2.9.4-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

**更新（Windows、Android 与 Mac）**

- **更新下载更快：** 更新窗口里的「从GitHub获取更新」改叫「直接下载」，默认从 GitHub 加速镜像下（先 gh-proxy.com，不行换 ghproxy.net，再不行才连 GitHub），进度旁边能看到正在用哪个。下完仍按 GitHub 上的 SHA-256 核对，对不上就直接从 GitHub 重下一次。Mac 下载 DMG 同样走镜像。
- 夸克和百度网盘的按钮收进「备用下载」，点开才显示；直接下载失败时自动展开。
- **Windows 自动安装更新：** 点「安装更新」后大河影院自己关掉，装完自动重新打开，不用再手动关旧版、点安装向导。装在「所有用户」目录时还会有一次系统权限提示。这一版本身还得按老办法装一次，之后的更新才是全自动的；便携版仍要手动替换。
- **Android 安装更新：** 下载好后直接交给系统安装，只剩系统的安装提示要点；第一次需要允许大河影院安装应用。装好后从桌面重新打开（Android 不让应用更新后自己启动）。正在播放时会等播完再装。
- **检查更新更稳：** 版本信息改为先从社区服务器获取，服务器签名、客户端验签，不再占用 GitHub 的访问额度，也就不容易再看到「GitHub 请求受限」。社区服务器连不上时自动改问 GitHub，和以前一样。iPad／iPhone 也改为这样检查。
- **Windows RIFE 组件：** 设置里下载 RIFE 补帧组件也先走加速镜像，下完照样核对大小和 SHA-256。

**MPV 配置与设置菜单（Windows 与 Mac）**

- **一份可以直接改的 mpv.conf：** 客户端只读取自己配置目录里的一份 `mpv.conf`，在「设置 → 播放器设置 → MPV 画质与插件」下方的编辑器里修改：表单和文本同步，逐行检查并标出错误，可以恢复默认、粘贴整份配置前先看差异，也可以「复制给 AI」（附带修改规则）。原来的内置／自动／系统三种配置模式、「高级」页的手动 MPV 配置和 `user-overrides.conf` 不再使用。
- **升级时自动迁移：** 第一次打开 2.9.4 时写入新的默认配置；旧的 `user-overrides.conf`、高级选项和画质覆盖参数原样备份到配置目录的「旧版自定义配置备份.txt」，需要时照着加回 mpv.conf。
- **改完立即生效：** 保存后不用重启；设置页的画质预设、uosc「滤镜」菜单和 Alt+1/2/3 切档都按当前的 mpv.conf 执行。
- **RIFE 开启时：** 自己写的改帧率滤镜和 `interpolation=yes` 暂时注释成 `#[暂停执行:RIFE]`，关闭 RIFE 后恢复，设置页底部会提示。
- **着色器：** 新增 `shaders/user/` 放自己的着色器，升级不会动它；旧版留在着色器根目录、没有改过的 52 个重复 Anime4K 文件自动删除。滤镜库清单写明每个着色器的作用、开销和在 M4 Pro 上实测的耗时。
- mpv 用当前配置启动失败时改用默认配置并提示，不再直接退出。
- **设置菜单：** 左侧菜单新增「播放器设置」分组（客户端、视频、音频、字幕、MPV 画质与插件、弹幕样式），原来的分组改名「媒体库设置」，Android 的左侧菜单也一样分组；「高级」页隐藏。「恢复本页默认值」改在页面里确认，以前的系统确认框可能弹在看不见的地方，把设置页卡住。

**海报转场（Windows、Mac 与 Android）**

- 点海报后海报直接飞向详情页的落点，不再停在半空等新页面；页面按时出现时约 0.6–0.7 秒落地。落点取上次记住的位置、离开时卡片的位置，或按 Emby／Jellyfin 详情页布局算出的位置。
- 从详情页返回海报墙时提前请求海报墙数据，Emby 直接加载屏幕上需要的部分，揭开时不再出现空行。返回一面这次还没显示过的海报墙时，服务器回应较慢，仍要约 0.8–0.9 秒。
- 修复进入详情页时偶尔闪白，以及起飞时被点的卡片位置先空一两帧。
- **Android（10 月 24 日更新的安装包）：** 海报直接飞向详情页的落点，约 0.6 秒落地；新页面等海报落地后才打开，飞行途中不再被加载中的页面卡住（手机上会卡住移动中的海报）。进详情页整个转场约 1.0–1.2 秒，返回海报墙约 0.9 秒（2.9.3 为 1.2–1.7 秒）。预测不到落点时仍先把海报抬起，等新页面稳定后再飞。
- iPad 与 iPhone 改用桌面流程，见下文。
- **Windows：** 修补版 QtWebEngine 把 GPU 着色器缓存保存在当前配置的缓存目录（`GPUCache`）里，重启后第一次转场不用再现编译着色器（以前会多卡约 65 ms）。

**Android 图标（10 月 24 日更新的安装包）**

- 桌面图标换成和其它平台一样的黑金 Tigerest 图标（原来是占位的黄色播放三角），也支持 Android 的主题图标。

**弹幕（Windows、Mac、iPad 与 Apple TV）**

- **弹幕不遮字幕：** 底部弹幕改为和普通弹幕一样滚动显示，不再固定压在画面最下方；画面底部 20% 始终留给字幕，「弹幕显示范围」选 85% 或 100% 时按 80% 显示。
- 修正弹弹play 备用格式里顶部、底部弹幕类型颠倒的问题。

**iPad 与 iPhone**

- iPad 版改为 iPhone／iPad 通用：iPhone 上网页按窄屏排版，竖屏播放器的控制栏分成时间和按钮两行，在 iPhone 上不再自称 iPad。
- 安装包改名为 `universal.ipa`，应用标识改为 `top.tigerest.theater.universal`：会作为新应用安装，不覆盖旧的 iPad 版，登录、设置和离线媒体需要重新来；旧版可在确认新版正常后手动删除。
- 转屏后画面正确铺满（iPad 也一样）。
- 开着 RIFE 持续掉帧时按桌面规则提示，画质设置里能看到丢帧数和推理 p95。
- 播放中打开「硬件解码」不会再偶尔退回软解。
- 海报转场改用与 Mac、Windows 相同的流程：按下即起飞，约 600 ms 落地（原来 1.1–1.5 秒）；网页动画从 60 帧提到 120 帧。从详情页回海报墙时停在离开的位置，不再自己滚动、海报不再中途改道；点海报和回首页时画面不再闪暗。
- 从屏幕左边缘向右滑动即返回上一层（与顶栏返回相同，带转场），在首页不再退出到空白页面。
- 设置页（手机从「设置」进入的那一页）与桌面菜单一样分成「媒体库设置」和「播放器设置」两组。
- 登录等输入框获得焦点时不再把页面放大且不恢复。

**Apple TV**

- 遥控器返回键先收起播放控制栏，再按一次才退出播放。
- 媒体库海报墙可以排序（名称、最近添加、发行时间、评分）和搜索。
- 海报和剧集卡片显示「N 集未看」「✓ 已看」和观看进度条，详情页显示已看完、看到百分之几或未看。
- 文字字幕放大约 15%。

## v2.9.3 — 2026-10-21

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.3 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.3/TigerestTheater-2.9.3-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.3 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.3/TigerestTheater-2.9.3-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.3 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.3/TigerestTheater-2.9.3-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.9.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.3/TigerestTheater-2.9.3-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad | [2.9.3 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.3/TigerestTheater-2.9.3-ipad.ipa) | iPadOS 26+，须自行签名安装 |
| Apple TV | [2.9.3 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.3/TigerestTheater-2.9.3-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

**Windows、Android、Mac、iPad 与 Apple TV**（苹果三端由 2.8.0 直接升到 2.9.3，同日补充到发行页）

- **HDR：** Windows 播放 HDR 片源时，显示器支持 HDR 而系统未开启会自动开启，结束后恢复（「播放 HDR 时自动开启系统 HDR」，默认开启），并以真正的 HDR10 输出；Android 在 HDR 屏幕上把 HDR 视频直接交给系统显示，开始播放时与 Mac、iPad 一样提示 HDR／SDR 输出方式，旋转屏幕不再重启解码。
- **更新提醒：** 有新版本时每次打开软件弹窗一次，检查在后台进行、不拖慢启动；可「从GitHub获取更新」、从夸克或百度网盘下载，或「忽略本次更新」直到下一个版本。
- **Windows 卡死报告：** 播放器主线程卡住或视频启动超时时，自动向服务器管理员发送附带诊断日志和线程调用栈的故障报告（每次运行最多 3 份，可在客户端设置中关闭）；卡顿刚结束时开始的播放不再被误判为启动超时。
- **Mac、iPad 与 Apple TV · Jellyfin：** 三端都可以连接 Jellyfin（Mac、iPad 用网页界面，Apple TV 用原生页面），在 10.9.11、10.10.7、10.11.0、10.11.11 与 12.2 的根路径和 `/jellyfin` 子路径上用真机完成登录、浏览和播放；记住连接过的服务器，新地址可用后才替换原连接。
- **Mac、iPad · HDR：** 支持 HDR 的屏幕上 HDR10 与杜比视界直接以 HDR 输出，SDR 屏幕保持原来的色调映射；开始播放时提示输出方式（Mac 在右上角）。
- **Mac：** 更新提醒与 Windows 规则相同（每次打开弹窗一次、GitHub／夸克／百度下载、「忽略本次更新」）；主线程卡住或启动超时时同样自动发送故障报告（不含线程调用栈，可关闭）；继续使用修补版 QtWebEngine，界面跟随显示器刷新率。修复 2.9.3 新增的主线程看门狗在 macOS 上无法编译的问题。
- **iPad：** 10 位 SDR 片源的 RIFE 颜色转换改用 Metal，修复长时间播放后持续掉帧；戴 AirPods 时保留 5.1／7.1 多声道交给系统做空间音频；妙控键盘可调音量、快进快退、按住右键临时倍速。
- **Apple TV：** 恢复构建（共享播放器代码里的 EDR 设置在 tvOS 上不可用）；与 iPad 一样，戴 AirPods 时 5.1／7.1 音轨可用空间音频；仍不包含「一起看」和 RIFE。

## v2.9.1 — 2026-10-20

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.1/TigerestTheater-2.9.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.1/TigerestTheater-2.9.1-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.1/TigerestTheater-2.9.1-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.8.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad | [2.8.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-ipad.ipa) | iPadOS 26+，须自行签名安装 |
| Apple TV | [2.8.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

**Windows 与 Android**（Mac、iPad 与 Apple TV 的 2.9.x 随后在 Mac 上构建验证后补充）

- Jellyfin：服务器提供的自定义 CSS 默认禁用（相当于在 Jellyfin「显示」设置里勾选「禁用服务器提供的自定义 CSS」），客户端按 Jellyfin 默认主题统一外观；在该设置里取消勾选会保留你的选择。
- Jellyfin 默认主题下海报圆角外不再露出深色直角；触屏设备上标签栏下方不再出现灰色滚动条。
- Jellyfin 首页在触屏上横滑海报轨、媒体库行或主视觉时不再误切到「我的最爱」标签。
- Jellyfin 手机与窄窗口：详情页顶部空着的横幅区补上作品的横向背景图（单集用所属剧集的背景图），与 Jellyfin 手机布局一致；在 Jellyfin「显示」设置里关闭「详情横幅」即不显示。
- 海报飞行动画等新页面的内容加载告一段落后再起飞：Android 上进出详情页的飞行过程不再卡顿（实测飞行中最长帧由 50–58 ms 降到约 17 ms），也不会因页面后续插入内容而落到旧位置。
- Emby 手机竖屏：单集与作品页顶部的图片完整显示在顶栏下方，不再被顶栏切掉上半部分；从作品详情点单集时，海报飞到这张图上，不再中途消失。
- 触屏设备恢复系统的悬浮滚动条，Emby 页面右侧不再留出 8 px 空白。
- 合入 Mac 回传的共享修复：原生桥更早就绪、客户端菜单与服务器标签在页面切换后仍可点击、无演员详情页的评论区对齐、剧集列表图片的飞入动画、Modern 布局卡片链接走同一套跳转动画，以及 iPad 宽屏详情页海报与标题的布局隔离。

## v2.9.0 — 2026-10-20

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.9.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.0/TigerestTheater-2.9.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.9.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.0/TigerestTheater-2.9.0-x64.zip) | 同上；完整解压后运行 |
| Android | [2.9.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.9.0/TigerestTheater-2.9.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.8.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad | [2.8.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-ipad.ipa) | iPadOS 26+，须自行签名安装 |
| Apple TV | [2.8.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

**Windows 与 Android**（Mac、iPad 与 Apple TV 随后补充到同一发行页）

- 新增 Jellyfin 服务器支持：在「自建服务器」里填写 Jellyfin 地址（反向代理子路径要保留），用该服务器账号登录。Windows 与 Android 上实际测试了 Jellyfin 10.9.11、10.10.7、10.11.0、10.11.11 与 12.2 的登录、首页、播放、音轨／字幕、跳转与续播；12.2 另测 Modern／Legacy 两种布局。
- 切换服务器页面记住连接过的自建 Emby／Jellyfin 服务器：点卡片切换（整张卡都可点击，悬停高亮），也可以编辑地址或移除。顶栏的 MPV 设置和切换服务器合并为一个「客户端」菜单。
- Windows：修复首页轮播空闲、窗口被其他窗口遮挡时偶发的整页花屏和闪屏。修补版 QtWebEngine 在 Chromium 与 Qt 之间增加双向 GPU fence 同步，同条件 6 分钟抓帧中整页花屏帧由 5–26 帧降到 0。
- 首页轮播换作品时新旧海报交叉淡化，不再闪暗；进入媒体库时整页飞入，不再先显示加载圈。
- Jellyfin 顶栏头像完整显示（此前只显示为空白圆）；Jellyfin 自带的顶栏、详情页和独立页面布局适配深色主题。
- Android：视频在播放器画面就绪后才开始；Jellyfin 页面切换时原生桥保持连接。折叠屏在外屏启动后，Jellyfin 不再切到手机布局：媒体库首行不再被标签栏盖住，展开后详情页海报不再压住标题。
- 包含原定 2.8.1 的首页去重（2.8.1 未单独发布）。

**已知问题：** 部分 Windows 高刷新率环境下窗口播放掉帧的问题仍未修复，请先使用全屏播放。

## v2.8.1 — 2026-10-17（未单独发布，并入 2.9.0）

**Windows 与 Android**

- 修复首页同一作品出现两次：服务器上同一部作品有两个条目（Item Id 不同、Emby 作品身份相同）时，首页按服务器的作品身份合并为一张卡，保留最近一次播放的继续观看进度和最新入库的一集；同名的不同作品不合并。继续观看、最近添加、评分和上映日期排序都按合并后的作品计算数量。
- 已安装的 Windows RIFE 扩展可以继续用于 2.8.1。Android 原生部分与 2.8.0 相同。
- Mac、iPad 与 Apple TV 的 2.8.0 补充附件已包含这项修复，本次不更新。

**已知问题：** 部分 Windows 高刷新率环境下窗口播放掉帧的问题仍未修复，请先使用全屏播放。

## v2.8.0 — 2026-10-16

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.8.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.8.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-x64.zip) | 同上；完整解压后运行 |
| Android | [2.8.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.8.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad | [2.8.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-ipad.ipa) | iPadOS 26+，须自行签名安装 |
| Apple TV | [2.8.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.8.0/TigerestTheater-2.8.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

**Windows 与 Android**（Mac、iPad 与 Apple TV 随后补充到同一发行页，见下方）

- 新增「一起看」（大河服务器）：创建房间后把 6 位房间码发给朋友，每个房间最多 4 人，服务器管理员账号最多 20 人。所有成员都可以播放、暂停、拖动和换片，房主可以移出成员和解散房间。
- 「开始放映」后，房间页上的成员一起进入播放器，全部加载完成后同时开始；各客户端按服务器时间对齐，小差距微调播放速度，大差距直接跳转，中途加入和断线重连会自动追上。
- 入口在顶栏「消息」左边和详情页「播放」旁边；详情页显示「一起看」时隐藏「预告片」按钮。选片页列出当前页面、本剧其他集、继续观看和最近添加，也可以搜索。
- 独立评论账号可以在「评论账号」里修改显示昵称和密码；注册和改密码时需要再输入一次密码确认。改名后，已发的评论和消息也显示新昵称。
- 新增「首页 → 首页媒体夹」：按服务器和账号选择首页显示哪些媒体夹并调整顺序，只保存在本机。大河服务器只能在三个媒体夹和「收藏」之间调整。
- 修复：服务器返回的播放地址不带令牌时（Emby 的 AddApiKeyToDirectStreamUrl 关闭），视频无法播放并报 401。现在客户端只给本服务器的播放地址补上令牌；播放被 302 跳转到网盘 CDN 等其他主机时，令牌不再跟着发过去。

**Mac、iPad 与 Apple TV**

- Mac 与 iPad 接入一起看、评论账号自助修改和首页媒体夹设置；Mac 保留高刷新率界面运行时。
- iPad 开启 RIFE 时，一起看用跳转校正进度，不再反复微调倍速打断补帧；支持的 NV12 视频由 Metal 完成 RIFE 输入颜色转换，配合有上限的异步队列，持续补帧更稳定。
- 苹果三端首页按服务器的作品身份合并重复条目，修复同一作品出现两次，合并时保留继续观看信息。
- Apple TV 更新版本与作品去重；暂不提供一起看（线上房间服务尚不接受 tvOS）和 RIFE。
- 发行页补充 Mac arm64 DMG、iPad 与 Apple TV 未签名 IPA，以及独立的 Apple 源码包、清单和校验文件。

**已知问题：** 部分 Windows 高刷新率环境下窗口播放掉帧的问题仍未修复，请先使用全屏播放。

## v2.7.0 — 2026-10-15

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.7.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.7.0/TigerestTheater-2.7.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.7.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.7.0/TigerestTheater-2.7.0-x64.zip) | 同上；完整解压后运行 |
| Android | [2.7.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.7.0/TigerestTheater-2.7.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.7.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.7.0/TigerestTheater-2.7.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad | [2.7.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.7.0/TigerestTheater-2.7.0-ipad.ipa) | iPadOS 26+，须自行签名安装 |
| Apple TV | [2.7.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.7.0/TigerestTheater-2.7.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

**Windows 与 Android**（Mac、iPad 随后补充，10 月 16 日补充 Apple TV 首版，见下方）

- 首页「继续观看」按观看记录排序：看过的作品按最近一次观看在前，看过后又有未看新集入库的剧集随之提前，从未播放的作品按最近入库在后；进度条只跟随最近一次播放，首页大图标出未看的新一集。
- 修复 Emby 4.8–4.10 上看了一半的电影和单集不出现在继续观看里（2.6.1 同样受影响）。
- 剧集／单集详情页点击单集缩略图时，缩略图飞到单集详情大图，返回时飞回原卡片。
- 新配置首次选择「自建 EMBY」时，直接打开该服务器自己的登录页，不再转到 Emby Connect。
- 兼容 Emby 4.8–4.10：修复 4.8 登录卡住、4.8 继续观看顺序和首页只占半个窗口，修复 4.9 上「Tigerest Theater 设置」入口打不开；宽窗口下设置页与 Emby 设置表单居中。
- 确认 .strm 媒体库可以播放、拖动和续播（局域网与 302 链接、服务器内部地址、本地路径、中文与空格地址、剧集、外挂字幕、emby2alist 类代理）；Windows 离线下载 .strm 条目时按实际媒体格式命名，不再保存为 .strm。

**Mac、iPad 与 Apple TV**

- Mac 同步共享界面与 Emby 兼容性修复，保留高刷新率网页引擎和转场优化。
- iPad 补帧的部分模型改用 CPU／神经网络引擎，减少 GPU 争用；倍速时直接输出原帧，回到 1 倍速后短暂稳定时钟再恢复插帧，避免音画漂移。
- 新增 Apple TV（tvOS 26+）首版：大河首页、媒体库海报墙、选季选集、详情、弹幕、详情页评论和字幕选择；遥控器可暂停、快进快退和切换上一集／下一集。画质提供原生、轻量增强和完整桌面滤镜，不包含 RIFE。
- iPad 与 Apple TV 使用黑金应用图标。IPA 均未签名，需要为自己的设备签名安装。

**已知问题：** 部分 Windows 高刷新率环境下窗口播放掉帧的问题仍未修复，请先使用全屏播放。

## v2.6.1 — 2026-10-14

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.6.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.6.1/TigerestTheater-2.6.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.6.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.6.1/TigerestTheater-2.6.1-x64.zip) | 同上；完整解压后运行 |
| Android | [2.6.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.6.1/TigerestTheater-2.6.1-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.6.1 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.6.1/TigerestTheater-2.6.1-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad | [2.6.1 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.6.1/TigerestTheater-2.6.1-ipad.ipa) | iPadOS 26+，须自行签名安装 |

**Windows 与 Android**

- Windows：网页界面不再固定 60 帧。自建 QtWebEngine 增加补丁，把窗口所在屏幕的刷新率交给网页合成器；240 Hz 屏上首页、媒体库、详情页转场由 43–60 帧提升到约 110–210 帧，120／144 Hz 屏幕按各自刷新率运行。
- Windows：打开 QtWebEngine 默认关闭的平滑滚动，鼠标滚轮和网页内平滑滚动有过渡动画；每格滚动距离由 60 px 加大到 150 px，仍跟随系统“每次滚动行数”设置。
- Windows／Android：同步本轮共用网页界面的转场优化（复用已解码的作品图片、减少转场开始和快照中的工作、停止过时的预热）；启动时的更新检查不再阻塞网页接口就绪。
- Windows：弹幕作品别名匹配与 iPad 一致，弱标题详情查询每接口最多五个，减少宽泛搜索时的自动匹配等待。
- 运行库构建脚本、配置和打包校验支持多个 QtWebEngine 补丁，运行库清单逐个记录补丁哈希。
- Android 原生部分与 2.6.0 相同，随版本号一同发布。

**Mac 与 iPad**

- Mac 修复网页合成器的 60 Hz 回退，GPU-Next 界面使用 Metal；后台准备小图片与模糊背景，复用有界图片缓存，减少转场快照的控件初始化和整页样式重算。
- 新增 iPadOS 26+ 客户端：服务器选择、原生 MPV、弹幕、画质设置、离线媒体及检查更新；IPA 须使用自己的 Apple 身份签名后安装。
- iPad 支持滑动定位、左右音量／亮度手势、长按倍速和锁定，修复空格快捷键、切集和状态栏，选集显示 SXXEXX。
- iPad 弹幕改用独立显示时钟和文字图层缓存，修复 CJK 描边；PC／iPad 作品别名匹配保持一致，弱标题详情查询每接口最多五个。
- iPad 可选内置 shader 与 RIFE：默认关闭补帧，当前限定 1080p BT.709 SDR 23–30 fps、固定两倍；其他输入原帧播放。
- Mac／iPad 最低系统均为 26。Mac 本机重复转场约 117–119 帧，首次详情准备仍可能短暂停顿，不承诺所有场景恒定 120 帧。
- 发行页提供 Windows 安装版／便携版、Android APK、Mac arm64 DMG、未签名 iPad IPA 和校验清单；Windows 与 Android 包在 Mac／iPad 之后补充发布。

**已知问题：** 部分 Windows 高刷新率环境下窗口播放掉帧的问题仍未修复，请先使用全屏播放。真实媒体库里剧集页进入详情时仍可能出现 80–270 ms 的单帧停顿，来自网页端主线程工作，后续优化。

## v2.6.0 — 2026-10-13

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.6.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.6.0/TigerestTheater-2.6.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.6.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.6.0/TigerestTheater-2.6.0-x64.zip) | 同上；完整解压后运行 |
| Android | [2.6.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.6.0/TigerestTheater-2.6.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.6.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.6.0/TigerestTheater-2.6.0-arm64.dmg) | macOS 26+，M 系列芯片 |

- 新增跨服务器公共评论：大河 Emby 登录自动建立评论身份；自建 Emby 用户注册／登录独立评论账号后查看和发送评论，自己的 Emby 凭据不交给中央评论服务。
- 公共讨论按可靠 TMDB 和播出季集关联，缺少元数据或集序不明确时显示原因；评论入口自动适配服务器，移除公共／本服切换，保留旧回复、私人报错和统一消息，外服使用公共消息。
- 注册和改密按服务端能力显示密码规则：新服务为 8–128 个 Unicode 码点，旧服务保持 12–128；允许中文、emoji、普通空格，禁止控制字符，已有密码登录不受新注册规则影响。
- 新增发言时的头像同步：大河由服务端同步，自建用户从本人 Emby 头像生成图片并按需上传。头像失败可单独重试，成功评论不会重发；账号切换清理旧评论与图片。
- 普通大河用户手动纠正弹幕时使用当前 Emby 会话保存共享绑定，无需额外管理员 JSON；共享读取仍匿名，保存失败不影响本次弹幕加载。
- 桌面内置弹幕 API 增加 5 秒连接、20 秒总超时；共享查询保留 35 秒。弹幕下载和只读共享查询遇到超时、断流或 HTTP 408／502／503／504 时等待 1 秒重试一次；空结果、权限错误及限流不自动重试，换集／手动换源／换账号会取消旧请求，保存绑定不重复提交。
- 桌面共享匹配保留普通匹配的三行 OSD：第一行作品和集名末尾追加「（共享）」，保留弹幕数量与手动纠正说明。
- 修复退出后音量可能错误保存为 0；首次默认 100，旧版遗留的 0 恢复一次，之后记住手动设置，包括主动设为 0。
- 首页海报增加未观看红点；剧集显示「观看进度：8/12」，异步读取已看／现有集数，播放返回时刷新。
- 修复 Windows 视频播放期间退出卡住；Alt+F4 完整退出，等待原生视频窗口释放后结束进程，退出期间忽略继续播放和调节请求。
- Windows 支持左右边缘吸附、顶边最大化和拖出还原；修复自动隐藏任务栏时最大化可能被误判为全屏的问题。
- 首页增加全屏／窗口切换，统一顶部按钮样式；「首页 → 启动时自动全屏」默认关闭，仅影响下次启动，手动切换不修改偏好。
- 重写 README，新增安装、账号、消息、弹幕、字幕、补帧、下载和排查等中文 Wiki 教程。

**已知问题：** 部分 Windows 高刷新率环境下，窗口播放可能持续卡顿、增加输出丢帧，而全屏正常。2.6.0 尚未修复；遇到此现象请先使用全屏播放。详见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting)。

PR #5 的提前路由性能改动未纳入本次发布。

## v2.5.3 — 2026-10-10（转场点击响应优化）

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.5.3 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.3/TigerestTheater-2.5.3-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.5.3 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.3/TigerestTheater-2.5.3-x64.zip) | 同上；完整解压后运行 |
| Android | [2.5.3 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.3/TigerestTheater-2.5.3-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.5.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.3/TigerestTheater-2.5.3-arm64.dmg) | macOS 26+，M 系列芯片 |

- 采用 PR #3 的转场准备方案：海报转场优先使用预热的低分辨率背景位图，减少点击时复制整页和重新布局的开销。
- 悬停切换作品后立即点击时，不再等待标题与简介入场动画结束才准备背景。
- 缓存未就绪时先模糊当前页面，目标页使用实时毛玻璃衔接，减少海报起飞前的页面复制和图片解码。
- 首页进入媒体夹时直接动画导航栏、舞台和轮播；返回首页原地显示已预热的清晰快照，保留原开屏动效。
- 保留现有海报落点校准、首页排序、触屏聚焦点击与媒体夹返回逻辑；Windows RIFE 扩展继续兼容。

## v2.5.2 — 2026-10-10（首页排序与海报转场）

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.5.2 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.2/TigerestTheater-2.5.2-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.5.2 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.2/TigerestTheater-2.5.2-x64.zip) | 同上；完整解压后运行 |
| Android | [2.5.2 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.2/TigerestTheater-2.5.2-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.5.2 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.2/TigerestTheater-2.5.2-arm64.dmg) | macOS 26+，M 系列芯片 |

- 首页默认展示继续观看，不足时按近期入库补足；新增「首页」设置，可改为最近入库、发行时间或评分排序。
- 首页进入作品详情后，返回对应媒体夹；底部轮播右上方增加「查看更多」入口。
- 触屏首页点击当前聚焦作品或媒体夹直接进入；点击其他项先切换选择，再次点击进入。
- 首页及媒体夹进入详情时，以竖版海报衔接位置并平滑过渡背景；详情返回媒体夹时海报缩回原位置。首页与媒体夹之间加入飞出、中央放大淡入及返回动画，保留原首页开屏动效。
- 提前生成并缓存当前页面的低分辨率背景，点击后海报先开始连续变化；修复背景副本首帧偏移、模糊边缘透底与返回重影。
- 更新弹窗右上角增加 GitHub 项目与作者 B站主页图标，点击使用系统浏览器打开。
- Windows RIFE 扩展与模型继续兼容，无需重新下载。

## v2.5.1 — 2026-10-09（更新下载与弹幕识别修复）

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.5.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.1/TigerestTheater-2.5.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.5.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.1/TigerestTheater-2.5.1-x64.zip) | 同上；完整解压后运行 |
| Android | [2.5.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.1/TigerestTheater-2.5.1-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.5.1 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.1/TigerestTheater-2.5.1-arm64.dmg) | macOS 26+，M 系列芯片 |

- **本次 Windows 请手动更新**：旧版 2.4.4～2.5.0 的内置更新下载可能中断，请从发行页面手动下载 Windows 安装包并在退出客户端后安装。安装修复版后，后续更新可继续使用内置下载。
- Windows 正式包内置并校验 OpenSSL 及 Qt TLS 插件，使应用更新和 RIFE 扩展下载使用一致的网络后端，不再依赖开发机器的运行库。
- 桌面和 Android 更新下载支持暂停、继续及退出后续传。断流后按 2/5/10/20/30 秒重连，取得新进度就重置重试预算；连续五次重试没有新进度才提示失败。
- 桌面取消下载固定 30 分钟时限，只使用 30 秒无数据超时，慢速但仍持续传输时可继续下载。
- 下载界面显示大小、速度和重试状态；服务端文件变化或忽略续传请求时安全重下，完成及安装前均检查 SHA-256。
- RIFE 扩展包原有断点续传继续保留，同步验证正式包的 HTTPS 下载路径。
- 弹幕自动识别不再依赖上映／首播日期；按作品、季度和集数匹配，在对应作品与季度内，唯一匹配的集标题优先于集数。标题未匹配时按集数识别，多个同等候选保留手动选择。
- 补充发布 Apple Silicon Mac 2.5.1，合并桌面更新器及无日期弹幕策略，并支持“第二期／第2期”等季度名称，修复《转生成为魔剑了》S02E02 的匹配案例。

## v2.5.0 — 2026-10-09

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.5.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.0/TigerestTheater-2.5.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.5.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.0/TigerestTheater-2.5.0-x64.zip) | 同上；完整解压后运行 |
| Android | [2.5.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.0/TigerestTheater-2.5.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.5.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.5.0/TigerestTheater-2.5.0-arm64.dmg) | macOS 26+，M 系列芯片 |

- 重建沉浸式首页：左侧媒体库入口、右侧大海报及底部作品轮播；悬停切换预览，点击媒体库或作品后沿用原有页面。作品按最新一集入库时间排列，展示作品简介，海报与文字独立过渡。
- 首页媒体库与当前账号权限对应；大河服务器保留前三个指定媒体库及收藏，自建服务器展示自己的媒体库与收藏。首页隐藏原有菜单、顶栏及底部导航，其他页面的首页入口统一返回新首页。
- 增强首页进入动画：媒体入口从顶部、轮播从右侧飞入，完成后海报、标题及简介分步显示；桌面登录进入首页自动全屏，横竖屏及不同窗口比例自适应。
- Windows 使用自绘细顶栏，支持拖动、双击最大化、调整窗口大小和窗口按钮；全屏自动隐藏。
- Android 系统关闭自动旋转时保留当前方向，横屏锁定在切集及浏览页面时继续有效；重新开启系统自动旋转恢复系统控制。
- Android 播放页增加防误触锁，仅保留长按解锁入口；选集、上一集和下一集直接显示在控制栏。
- 修复 Android、Windows 和 Mac 的切集队列同步；按 Emby 队列身份选择剧集并等待旧播放停止，避免按钮灰色、列表错误或切集后返回详情而声音继续。桌面上一集、选集和下一集接入同一队列；退出时的页面清理保留停止通知，避免已经停止却报超时。
- 播放诊断改用随包字体包含的统计图标，修复按钮没有图标的问题。
- 手机登录及浏览页面始终显示系统状态栏，仅全屏播放时隐藏；首页为状态栏、挖孔及底部手势区保留安全间距。键盘聚焦时结束首页入场动画，确保目标媒体库与封面进入可见区域。
- 桌面记住播放器面板及滚轮调整后的音量，包含静音音量；切集保持当前音量。Windows 原生播放画面鼠标闲置约 3 秒后隐藏，进入或移动时恢复箭头，避免沿用窗口缩放或链接的指针；离开后恢复页面控件指针。

- 桌面和 Android 弹幕自动识别排除 C1/C2 片头片尾条目，按作品、集数、单集标题和日期选择可用候选，降低重复候选、译名差异或其他接口失败造成的漏匹配；已知日期仍限制在一周内。OSD 显示匹配内容并提示手动纠正。
- 报错说明的客户端最低长度从 10 字降至 3 字，保留 2000 字上限。
- 接入 NAS 共享弹幕校准：播放先查询共享规则，手动选集可保存当前集起的对应关系，失败沿用原有弹幕流程。
- 报错默认附带最近约 10 分钟的脱敏应用日志，可取消；报错与日志分别提交，日志失败支持单独重试。

- 修正报错时 Windows／macOS 的平台识别，优先使用原生平台信息；无法识别的平台不再默认为 Linux。
- 报错的发生时间改为“分钟＋秒”填写，仍按秒提交，保留未填写与 0 秒的区别。

## v2.4.4 — 2026-10-08

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.4.4 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.4/TigerestTheater-2.4.4-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.4.4 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.4/TigerestTheater-2.4.4-x64.zip) | 同上；完整解压后运行 |
| Android | [2.4.4 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.4/TigerestTheater-2.4.4-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.4.4 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.4/TigerestTheater-2.4.4-arm64.dmg) | macOS 26+，M 系列芯片 |

- 消息中心接入统一消息接口，合并收到的回复与报错修复通知；支持单条及快照全部已读，媒体失效时仍可查看修复说明。
- 电影、剧集和单集详情新增「上报问题」，支持播放异常、字幕缺失、字幕错误和其他问题；消息中心新增「我的报错」及处理详情。发送失败保留草稿与提交标识，退出详情或切换账号清理草稿。
- Android 窄屏顶栏换行后靠右对齐；整排按钮无法容纳时保留消息、更新、头像和「更多」，其余操作收入二级菜单。
- Windows 修复 RIFE 每次重建滤镜后未注销 DLL 搜索目录的泄漏，避免多次跳转、换片后因 WinError 206 加载失败。性能不足仍保留补帧；真实滤镜错误单独提示加载或运行失败。
- 现有 NVIDIA RIFE 扩展加入 2.4.4 兼容清单，无需重新下载模型。更新后完全退出并重启客户端，清除旧进程已有的 DLL 目录注册。
- Alt+1 恢复当前默认画质时保留正在运行的 RIFE 滤镜和播放时钟；未开启 RIFE 时不会添加补帧。其他画质切档同样保留当前补帧状态。
- 桌面弹幕自动匹配优先核对精确首播日期；日期相差不超过 7 天时核对集数和真实单集标题。只有「第 8 集」等占位标题时，改为核对作品与集数；只有候选唯一才自动加载。候选有歧义或接口未完整返回时保留手动匹配提示，修复首次自动匹配失败、直接再次搜索却能找到，以及缺少单集标题时重进仍无法加载的问题。

## v2.4.3 — 2026-10-08

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.4.3 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.3/TigerestTheater-2.4.3-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.4.3 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.3/TigerestTheater-2.4.3-x64.zip) | 同上；完整解压后运行 |
| Android | [2.4.3 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.3/TigerestTheater-2.4.3-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.4.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.3/TigerestTheater-2.4.3-arm64.dmg) | macOS 26+，M 系列芯片 |

- Android 移除网页多层叠加的安全区留白，详情、首页和评论使用同一侧边距；窄屏顶栏按实际高度排列，避免按钮重叠。
- Android 播放打开及缓冲时显示加载转圈；播放画面长按临时至少 2 倍速，松手、取消、退到后台或换片后恢复原倍速。
- Android 修复无效媒体地址触发外部解析器回退导致的崩溃；播放操作与界面事件统一顺序，避免换片时旧会话遮盖新画面。
- Windows、Mac 和 Android 评论区左对齐并优先放到演职人员上方，主评论每页 10 条，支持上一页、下一页及消息定位。
- 客户端设置分类直接并入 Emby 左侧菜单，配套独立小图标，移除重复的父级按钮；保留搜索、重置、即时保存与原有配置项。
- 更新入口移至右上角，有可用新版本时显示红点；启动检查不再自动弹出更新窗口，点击入口后查看并下载。
- Android 长按倍速不再在画面中央显示提示，避免遮挡内容。
- 修复 Windows 网页鼠标移动时的闪烁／花屏，并修正顶栏右侧空边和原生 D3D11 全屏窗口边框。
- 桌面弹幕默认开启，保留用户主动关闭的选择；改进同名新旧作品及连续集号的自动匹配。
- Windows RIFE 支持 1.5、2.5、3.5 等半整数倍率；消除监控滤镜对上游推理的串行阻塞，优化并发队列。
- Windows TensorRT RIFE 在默认显示重采样设置下暂用音频时钟，停止或退出补帧后恢复原设置；统一异步状态及弹幕时钟归属，减少正式窗口和全屏播放的持续掉帧。保留用户显式选择的其他同步方式。
- 现有 NVIDIA RIFE 扩展继续兼容，无需重新下载模型。RTX 4090 标准 4.25、1080p 23.976→59.94 fps、真实弹幕和字幕场景的预热后采样中，窗口 61 秒与全屏 122 秒均无新增解码／输出丢帧；不代表启动及跳转阶段零丢帧。

## v2.4.2 — 2026-10-07

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.4.2 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.2/TigerestTheater-2.4.2-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.4.2 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.2/TigerestTheater-2.4.2-x64.zip) | 同上；完整解压后运行 |
| Android | [2.4.2 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.2/TigerestTheater-2.4.2-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.4.2 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.2/TigerestTheater-2.4.2-arm64.dmg) | macOS 26+，M 系列芯片 |

- Windows、Apple Silicon Mac 和 Android 在每次启动时后台检查正式发布，只提示包含对应平台安装包的新版本；支持稍后、跳过版本、关闭自动检查及设置中手动检查。
- 新增与现有深色金色界面一致的更新窗口、下载进度、取消和重试；首次服务器选择页面也可检查更新，导航和窗口变化保留下载状态。
- 在应用内下载，校验长度和 SHA-256 后打开系统安装器或 ZIP／DMG；Android 额外验证包名、签名、版本和设备兼容性。安装确认由系统处理，取消后可再次尝试。
- 下载完成后的安装操作由原生状态记录并仅自动交接一次，避免网页切换丢失升级操作或重复弹出安装器。
- 原有 NVIDIA RIFE 扩展继续兼容 2.4.2，无需重新下载。

## v2.4.1 Android 正式版 — 2026-10-06

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.4.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.1/TigerestTheater-2.4.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.4.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.1/TigerestTheater-2.4.1-x64.zip) | 同上；完整解压后运行 |
| Android | [2.4.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.1/TigerestTheater-2.4.1-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.3.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.3/TigerestTheater-2.3.3-arm64.dmg) | macOS 26+，M 系列芯片 |

- 新增 Android 15+ 客户端，内置 mpv，复用现有网页、深色金色样式、消息中心、评论和基础客户端设置，加入现有 v2.4.1 发布页。
- 支持手机、折叠内外屏、平板、横竖屏和可变窗口；视频延伸至挖孔区域，交互控件避让系统区域，移除手机上不适用的桌面窗口按钮。
- 修复弹幕虽高频重绘却随视频帧率移动的问题：用显示帧时钟插值媒体时间，暂停、缓冲、跳转和倍速同步；恢复播放等待媒体时间实际推进。
- 新增双击播放／暂停、水平滑动预览并提交跳转、左侧亮度和右侧媒体音量手势，提供首次教程及菜单重看；离开播放恢复窗口亮度，保留教程期间新的暂停指令。
- APK 使用原 Android 预览版签名，可覆盖升级；版本号统一为 2.4.1，versionCode 2040103。发布附件包含对应源码、来源清单和 SHA-256 校验。

## v2.4.1 — 2026-10-05

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.4.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.1/TigerestTheater-2.4.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.4.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.1/TigerestTheater-2.4.1-x64.zip) | 同上；完整解压后运行 |
| Android | [2.4.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.4.1/TigerestTheater-2.4.1-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Apple Silicon Mac | [2.3.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.3/TigerestTheater-2.3.3-arm64.dmg) | macOS 26+，M 系列芯片 |

- 持续丢帧或音画偏差只显示 OSD 提示，不再自动移除 RIFE 滤镜、降帧率或修改解码链路；用户可自行调低目标、选择较轻模型或关闭补帧。引擎故障和格式限制仍单独处理。
- 移除高刷自动切音频及 RIFE 强制音频时钟策略，保留用户选择的显示同步。音频模式开启弹幕时采用不重采样音频的 `display-vdrop` 呈现，关闭弹幕后恢复原模式，使弹幕可在视频帧之间按屏幕刷新绘制。
- Windows RIFE 目标可输入 24–360 的整数或 0（两倍），实际取最接近目标的 2–15 倍；设置页补充帧率、刷新率及推理开销的例子，并拦截无效输入。
- 内置 stats 中文化，增加排障帮助；区分视频帧率、显示刷新率与丢帧，避免将音频模式遗留的刷新估计和 jitter 当作有效实时测量。
- NVIDIA RIFE 现有扩展继续兼容 2.4.1，无需为本次升级重新下载模型。

## v2.4.0 — 2026-10-05

- 新增顶栏消息中心：汇总我的评论与回复、收到的直接回复，显示未读数量并支持单条／全部已读；接入正式 `/me/comments` 与 `/me/replies` 接口。
- 使用服务端不透明快照标记全部已读，保留之后到达的新回复；服务暂不可用时保留最近列表与计数，退出、切换账号和登录失效立即清空。
- 消息可跳转至对应作品／单集及原评论，通过带 Item 授权的锚点分页定位；删除、隐藏和无权访问使用占位，失效目标回到当前可访问讨论。
- Windows 新增默认开启的「高刷新率兼容」：超过 120 Hz 时将显示重采样切换到音频时钟，不修改显示器刷新率、AI 补帧目标或保护阈值；可关闭，系统配置及高级覆盖优先。
- 移动窗口到另一显示器时重新应用同步与刷新率配置；保留 Windows RIFE 准备和播放期间的独立音频时钟策略及退出恢复。
- 现有 NVIDIA RIFE 1.0.0 完整包与各显卡适配包加入 2.4.0 兼容清单，无需重新下载模型。
- 固化 Windows 原生测试的 DLL／Qt 插件预检和启动说明，避免缺依赖的测试反复弹系统错误框。

## v2.3.3 正式版 — 2026-10-03

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.3.3 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.3/TigerestTheater-2.3.3-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.3.3 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.3/TigerestTheater-2.3.3-x64.zip) | 同上；完整解压后运行 |
| Apple Silicon Mac | [2.3.3 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.3/TigerestTheater-2.3.3-arm64.dmg) | macOS 26+，M 系列芯片 |

- 根据真实 Emby 网络视频、全屏和弹幕组合复现 Windows 补帧回退；补帧期间采用音频时钟同步，结束后恢复原同步设置，保留现有性能保护。
- 首次引擎准备暂停当前视频并显示准备阶段、估算进度和耗时；完成后在当前播放中启用，无需重新打开，保留用户主动暂停与停止操作。
- 重做启动核验窗口：深色主题、完整对齐的进度轨道、文件核验与运行库探测分阶段显示，快速完成时不闪窗。
- 提供七种 NVIDIA 架构适配包，保留全部三模型、公共库及 PTX；自动识别匹配包，未知或多显卡环境使用完整兼容包。原完整 1.0.0 扩展仍可使用。
- README 补充适配包选择、离线导入、更换显卡、引擎缓存及 Mac／Windows 包体差异说明，并修正先前测试覆盖范围的表述。

## v2.3.2 正式版 — 2026-10-03

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.3.2 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.2/TigerestTheater-2.3.2-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.3.2 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.2/TigerestTheater-2.3.2-x64.zip) | 同上；完整解压后运行 |
| Apple Silicon Mac | [2.3.2 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.2/TigerestTheater-2.3.2-arm64.dmg) | macOS 26+，M 系列芯片 |

- 修复 Windows 下 23.976 fps 在「约 60 fps」预设中误选 3 倍补帧的问题；与 24 fps 采用相同的 2 倍档位，避免无意增加一倍插帧推理次数。
- 性能回退排除输出帧率高于显示器刷新率时的正常帧率适配丢帧；持续异常音画偏差或额外丢帧仍会恢复原帧播放，并记录回退时的指标。
- 缓存已通过完整校验的 RIFE 扩展：使用本机用户保护的校验记录和本地 NTFS 文件标识、大小及变更日志检查，未变化文件不再反复读取；损坏、缺失、多余文件及校验记录异常继续重新核验或拒绝加载。ReFS、网络盘及变更日志不可用时保留完整校验。
- 扩展管理器已完成校验后直接执行隔离运行库和显卡探测，避免重复校验同一份约 2.7 GB 运行库。现有 NVIDIA 1.0.0 扩展和引擎缓存可继续使用。
- README 补充实际补帧倍率、首次完整核验、后续快速检查和 Windows 回退排查说明。

## v2.3.1 正式版 — 2026-10-01

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.3.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.1/TigerestTheater-2.3.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.3.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.1/TigerestTheater-2.3.1-x64.zip) | 同上；完整解压后运行 |
| Apple Silicon Mac | [2.3.1 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.1/TigerestTheater-2.3.1-arm64.dmg) | macOS 26+，M 系列芯片 |

- MPV 设置合并到 Emby 客户端设置页，新增「MPV 播放设置」菜单与侧栏入口；顶栏 MPV 按钮和 Ctrl/Cmd+, 跳转到同一页面，保留分类、搜索、即时保存和恢复默认值。
- 修复正式版被 RIFE 扩展兼容范围排除，导致「下载扩展」「导入离线包」不可用的问题；继续使用完整校验的 NVIDIA 1.0.0 扩展。
- 补齐 Windows WebEngine 文件选择器运行库，修复头像「浏览」无法打开文件选择窗口。
- 去掉媒体封面中央的大号绿色播放按钮，保留详情页播放入口；修复鼠标按下拖动后选集卡片保持上移的问题，保留键盘焦点反馈。
- 优化选集翻页按钮、季度与选集间距及滚动条；Windows 原生标题栏采用与应用一致的深色主题。
- README 补充在线安装、离线 ZIP 导入、哈希核验、完全重启、配置选择、缓存和卸载说明。

## v2.3.0 正式版 — 2026-10-01

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.3.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.0/TigerestTheater-2.3.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.3.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.0/TigerestTheater-2.3.0-x64.zip) | 同上；完整解压后运行 |
| Apple Silicon Mac | [2.3.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.3.0/TigerestTheater-2.3.0-arm64.dmg) | macOS 26+，M 系列芯片 |

- 新增大河专属 Emby 详情页评论区：作品评论、本集评论、回复、头像与名称、分页和纯文本发言，沿用现有登录身份。
- 支持本人删除、管理员删除单条／整条讨论、禁言与解除禁言、管理记录；权限由服务端校验。
- 评论与弹幕共用同一个服务地址，按局域网／域名连接路由；头像带认证头加载，退出或切换账号／页面时取消旧请求并清空草稿。
- 网络失败后可保留草稿并使用同一提交标识重试，避免重复发言；频率限制提示等待时间，评论故障不阻断详情页和播放。
- 合并 Windows NVIDIA TensorRT RIFE 扩展和 Apple Silicon Core ML／Metal 补帧。Windows 支持三模型、下载／离线导入、引擎准备和性能回退，Mac 保留随包组件及原有输入门槛。
- 保留 v2.2.0 的播放结束、seek、暂停重开、渲染切换和固定运行库修复；重写 README，补充各平台补帧使用方式、评论管理与性能限制。

评论服务当前仅接入大河专属 Emby。Windows 1080p→240、原生 4K60→120 仍为实验预设；最高格式门槛不等于实时性能保证。服务端源码继续独立闭源维护。

## v2.2.0 RIFE 预览版 — 2026-10-01

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.2.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.2.0/TigerestTheater-2.2.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.2.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.2.0/TigerestTheater-2.2.0-x64.zip) | 同上；完整解压后运行 |
| Apple Silicon Mac | [2.2.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.2.0/TigerestTheater-2.2.0-arm64.dmg) | macOS 26+，M 系列芯片 |

- Windows NVIDIA 增加可选 RIFE TensorRT 扩展：4.25 lite、4.25、4.25 heavy 可选，提供均衡、画质优先、高帧率和 4K 流畅预设，无需配置 SVP、Python 或 CUDA Toolkit。
- 支持整数倍补帧，接近 60／120／240 fps；首次准备引擎时先按原帧播放，准备完成后重新打开视频生效。扩展独立下载或离线导入，主安装包不包含大型 AI 运行库。
- 性能不足、倍速或不支持的格式保持原帧播放。Windows 最高支持逐行 SDR 4K／60 fps 输入，不自动降低推理分辨率或转换 HDR。
- 保留 Mac 现有 Core ML／Metal 补帧及播放结束、停止和退出修复。
- 修复 Render API 同步诊断停滞、重开时视频项隐藏以及源格式信息过早判定；暂停重开和纯音频切换已在完整 Windows 便携包验证。
- Windows 编译 SDK 与播放内核来源固定并校验；Mac 构建和发行包固定使用匹配的 VapourSynth R79，避免本机其他版本及构建缓存混入。

RTX 4090 上三模型均通过合成运动素材的 1080p30→60、默认画质处理后输出 4K 的 10 分钟测试。1080p→240 与原生 4K60→120 尚未达到实时目标，会触发性能回退；这两个预设属于实验选项。完整兼容性及干净系统验收结果见实施报告。

## v2.1.2 Mac 预览版 — 2026-09-29

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.0.18 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.18/TigerestTheater-2.0.18-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.0.18 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.18/TigerestTheater-2.0.18-x64.zip) | 同上；完整解压后运行 |
| Apple Silicon Mac | [2.1.2 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.1.2/TigerestTheater-2.1.2-arm64.dmg) | macOS 26+，M 系列芯片 |

- 修复 Mac 原生播放窗口在补帧播放结束、停止或退出客户端时可能卡住的问题。
- 停止后立即打开下一段视频时，等待旧播放窗口关闭后再加载；修正播放列表自动切集时补帧状态未恢复的问题。

## v2.1.1 Mac 预览版 — 2026-09-29

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.0.18 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.18/TigerestTheater-2.0.18-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.0.18 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.18/TigerestTheater-2.0.18-x64.zip) | 同上；完整解压后运行 |
| Apple Silicon Mac | [2.1.1 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.1.1/TigerestTheater-2.1.1-arm64.dmg) | macOS 26+，M 系列芯片 |

- 修复安装了外部 VapourSynth 时，开启内置 RIFE 仍提示“补帧组件不可用”的问题。启用 RIFE 后会优先使用应用包内匹配的运行时。
- 视频设置页区分开关状态与当前视频状态，并在组件未加载时提示完全重启客户端。

## v2.1.0 Mac 预览版 — 2026-09-29

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.0.18 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.18/TigerestTheater-2.0.18-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.0.18 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.18/TigerestTheater-2.0.18-x64.zip) | 同上；完整解压后运行 |
| Apple Silicon Mac | [2.1.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.1.0/TigerestTheater-2.1.0-arm64.dmg) | macOS 26+，M 系列芯片 |

- M 系列 Mac 增加内置「AI 补帧（RIFE）」开关，默认关闭，无需另装 SVP、Python 或模型。
- 支持最高 1080p、30 fps 的逐行 SDR 恒定帧率视频，以两倍帧率播放。HDR、4K、变帧率及色彩信息不完整的视频保持原帧播放。
- 编码和细化阶段使用 Neural Engine，配合 GPU 与 Metal 完成运动估计和画面合成；性能不足时自动恢复原帧播放。
- 改善原生播放窗口初始化与补帧模型准备时的播放时序。

此预览版仅提供 Apple Silicon Mac 安装包；Windows 用户继续使用 v2.0.18。实际补帧能力取决于芯片、输出分辨率和画质滤镜负载。

## v2.0.18 正式版 — 2026-09-29

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [2.0.18 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.18/TigerestTheater-2.0.18-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [2.0.18 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.18/TigerestTheater-2.0.18-x64.zip) | 同上；完整解压后运行 |
| Apple Silicon Mac | [2.0.18 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v2.0.18/TigerestTheater-2.0.18-arm64.dmg) | macOS 26+，M 系列芯片 |

本次以正式版发布，版本号移除 `-dev` 标记，沿用已有的 2.x 编号。

- 首次启动可选择「大河李斯特专属 EMBY」或「自建 EMBY」，悬停及键盘聚焦时显示说明。专属服务器权限详见 B站充电页面；自建入口由每位用户填写自己的服务器地址。
- 自建服务器连接失败时保留原地址并显示具体 HTTP 或网络错误。改进转发端口、反向代理路径、API 重定向和 IPv6 地址处理。
- 内置弹幕服务随初始 Emby 连接选择局域网或域名；连接自建 Emby 时使用弹幕服务域名。应用密钥保存在弹幕转发服务端。
- 迁移旧弹幕服务地址，保留历史来源的屏蔽状态和时间偏移；手动配置的第三方来源保持原设置。
- 更新 README，补充下载、首次连接、升级方法和常见问题。

本版继续包含此前的 Windows 媒体库 D3D11 同步修复、全屏状态修复、MPV 控制台开关、中文快捷键说明，以及内置画质、字幕与离线播放功能。

### 下载

- Windows 10 1903+ / Windows 11 x64：EXE 安装版或 ZIP 便携版。
- macOS 26+，Apple Silicon（M 系列）：提供 DMG 安装包，内含 Qt、MPV 和原生 GPU-Next 播放所需的 MoltenVK 驱动；无需另装 Homebrew。本版暂未提供 Intel Mac 安装包。
- 附带 `TigerestTheater-2.0.18-SHA256SUMS.txt`，可核验下载文件。

### 升级说明

已保存服务器的用户仍会自动连接原地址；需要重新选择时，使用客户端设置里的「重置已保存的服务器地址」。便携版更新前备份 `data` 目录，并完整解压新版。

本应用只是播放器，不包含服务器或影视资源。跨路由网络中的个别连接问题仍需结合现场错误排查，不能将此次地址处理改进视为对所有网络故障的保证。
