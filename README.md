# 大河影院 · Tigerest Theater

<p align="center"><img src="screenshots/poster.webp" alt="大河影院宣传海报：夜晚河边的露天放映场，灯牌写着大河影院 Tigerest Theater，大银幕、笔记本、平板和手机上分别是首页、海报墙、作品页和手机首页"></p>

Emby／Jellyfin 客户端，把媒体库、新番时间表、MPV 播放器、弹幕和评论放在一个软件里。支持 Windows、Apple Silicon Mac、Android、iPhone／iPad、Apple TV 和 Android TV。

**[下载安装包](#下载与安装)** · [宣传 PV](https://www.bilibili.com/video/BV1ra2zz2EYh) · [使用教程](https://github.com/Tigerest/Tigerest-Theater/wiki) · [更新记录](CHANGELOG.md) · [反馈问题](https://github.com/Tigerest/Tigerest-Theater/issues) · [作者 B站](https://space.bilibili.com/12562485)

<p align="center"><img src="screenshots/poster-wall-tour.webp" alt="海报墙的实际操作：点「本季新番」和「没看完的」，在左栏选「7 分以上」，再点「随机一部」抽出一部，打开它的作品页"></p>

当前版本是 **3.5.1**，各平台相同。客户端不包含影视资源，你需要有 Emby 或 Jellyfin 服务器的地址和账号；能看什么、能不能下载，由所连接的服务器决定。本项目是非官方客户端，与 Emby LLC 及 Jellyfin 项目无隶属关系。

## 功能

[首页](#首页) · [海报墙和搜索](#海报墙和搜索) · [新番时间表](#新番时间表) · [作品页](#作品页) · [播放器和弹幕](#播放器和弹幕) · [专业模式](#专业模式windows-与-mac) · [画质](#画质) · [一起看和评论](#一起看和评论) · [手机、平板和电视](#手机平板和电视) · [离线和更新](#离线和更新) · [补帧](#补帧) · [各平台功能对照](#各平台功能对照)

### 首页

<p align="center"><img src="screenshots/home.webp" alt="桌面首页：大图是看到一半的《少女乐队的呐喊》，按钮写着「从 1:07 继续」；右边的今日放送列出今晚更新的四部番；下面是番剧、电影、电视剧和我的收藏四个入口，再下面一排是继续观看"></p>

- **接着看：** 大图轮播你看到一半的作品，按钮上写着「从 1:07 继续」，点了直接播。
- **今日放送：** 列出今天更新的番，几点播、第几集、片库里有没有。
- **媒体库入口：** 横幅可以换成自己的图片，只存在本机。最下面一排在「继续观看」和「我的收藏」之间切换。
- **主题色：** 12 种，首页、海报墙、时间表、作品页和播放界面一起变，默认是日光橙。

<p align="center"><img src="screenshots/accent-colors.webp" width="640" alt="海报墙上同一个按钮的 12 种主题色"></p>

### 海报墙和搜索

打开剧集或电影媒体库，看到的就是海报墙。

<p align="center"><img src="screenshots/library-wall.webp" alt="海报墙：顶上一排预设选中了「没看完的」，左栏按我的状态、放送、年份、季度、每周几和标签筛选，海报上标着评分、观看进度和还有几集没看，底部是选中作品的简介和「继续看第 5 集」"></p>

- **一点就筛好：** 顶上一排是追番更新、本季新番、在追、没看完的、没看过的高分和最近入库，不知道看什么就点「随机一部」。
- **按条件挑：** 左栏可以选我的状态、放送、年份、季度、每周几、标签、原作、动画制作、监督、评分、集数和缺集，每个选项后面写着还剩几部。排序有八种，也可以换成列表。
- **不用打对字：** 片名中间的字、原名、别名、拼音和首字母都能搜；读音对、字不对也行，「鲁鲁修」能找到《反叛的鲁路修》。连接 Emby 时，顶栏的放大镜也这样搜，范围是所有媒体库。
- **看到哪了：** 海报上有 Bangumi 评分、更新到第几集和还有几集没看；选中一部，底部出现它的简介和「继续看第 N 集」。
- **作品菜单：** 在海报上点右键（手机和平板上长按），可以标记已播放、收藏；连接 Emby 时还能加入合集、编辑资料。

番剧资料来自 [Bangumi 番组计划](https://bgm.tv/)、[bangumi-data](https://github.com/bangumi-data/bangumi-data) 和 [TMDB](https://www.themoviedb.org/)，由大河的社区服务整理。客户端只发送片库里作品的 TMDB 编号和季号；不想用，可以在「设置 → 客户端」里关掉「获取番剧资料」。

### 新番时间表

<p align="center"><img src="screenshots/anime-schedule.webp" alt="新番时间表：2026 秋在播的番按周一到周日排成七列，今天那一列高亮，每条写着更新时间、第几集、是否已入库和还有几集没看，底部是选中作品的资料"></p>

这一季在播的番排成周一到周日七列，每条写着几点更新、这周第几集、片库里有没有、还有几集没看。一天从早上 5 点算起，深夜档写成 25:30。可以只看在追的，也可以展示这一季的全部新番，包括片库里没有的。

### 作品页

<p align="center"><img src="screenshots/work-page.webp" alt="《孤独摇滚！》的作品页：上方是剧照、评分和简介，按钮是「继续观看第 8 集」「一起看」、收藏和已看，下方分成剧集、评论、演职人员、作品资料和相关推荐五个标签"></p>

剧集、评论、演职人员、作品资料和相关推荐分成五个标签，主按钮接着上次看到的那一集播。音乐、播放列表、照片、书籍和合集也在同一套页面里打开，照片可以左右滑动看下一张。

首页、海报墙、时间表和作品页都是客户端自己画的，不是网页，连接 Emby 或 Jellyfin 10.9 及以上版本时可用。Windows、Mac、Android 和 iPhone／iPad 上是同一套；想用服务器自带的网页，在「设置 → 客户端 → 媒体库」里关掉「原生页面」。

### 播放器和弹幕

<p align="center"><img src="screenshots/player.webp" alt="桌面播放器：画面下方是进度条和两排控制按钮，有暂停、上一集、下一集、音量、字幕、倍速、弹幕、选集、设置和专业模式，右上角是画质、统计等按钮"></p>

软件里自带 MPV，不用另装播放器。

<table>
  <tr>
    <td width="50%"><img src="screenshots/player-episodes.webp" alt="播放时打开选集：画面缩到左上角继续播，右边是这一集的标题和简介，下面一排是各集的画面"></td>
    <td width="50%"><img src="screenshots/danmaku.webp" alt="桌面播放时的满屏弹幕"></td>
  </tr>
  <tr>
    <td valign="top"><b>选集和设置</b>：画面缩小后继续播，边看边挑。连接 Emby 时，鼠标移到进度条上能看到那个时间的画面，最后十秒会显示下一集。</td>
    <td valign="top"><b>弹幕</b>：按作品、季度、集标题和集数自动找，也能手动搜索、换来源、调时间和样式。匹配错了，大河用户纠正一次，其他人看这一集时就能用上。</td>
  </tr>
</table>

- **跳过片头：** 各平台都有，可以手动或自动。需要连接 Emby，并且服务器有 Emby Premiere、做过片头检测。
- **本地视频（Windows 与 Mac）：** 把视频拖进窗口就能播，不用连服务器；字幕和 XML／JSON 弹幕文件也能拖进去。
- **快捷键（Windows 与 Mac）：** 41 个动作都能改键，还可以在 `input-custom.conf` 里给任意按键绑定 mpv 命令。
- **HDR：** 屏幕支持 HDR 时，Windows、Mac、Android 和 iPad 直接输出 HDR。Windows 会自动打开系统 HDR，放完再关掉。
- **杜比全景声（Mac、iPhone 和 iPad）：** Dolby Digital Plus 音轨由苹果系统解码成 7.1.4。TrueHD 的全景声不支持，按普通环绕声播放。

### 专业模式（Windows 与 Mac）

<p align="center"><img src="screenshots/pro-mode.webp" alt="专业模式：左边是正在播放的画面，右边是画质面板，列出处理顺序、画质档位、着色器链和缩放参数，下方是信号、GPU 渲染耗时、帧率与节奏和各环节负载"></p>

播放时按 `F2`。画面缩到左边继续播，右边分页列出画质、补帧、色彩、声音、字幕、弹幕、画面和快捷键，改了马上生效。

- **对比：** 按住按钮，看改动之前的画面，或者去掉所有着色器和调整的原始画面。「细节」可以放大到 2 倍、4 倍。
- **查掉帧：** 下方实时列出从解码到输出的每一步、各阶段的渲染耗时、视频和屏幕实际的帧率、CPU 和显卡占用。「测 15 秒」会记下结果，和上一次并排比较。
- **保存：** 写回当前档位，或者另存成新档位，以后每次播放都用它；也可以复制成 mpv.conf。

### 画质

<p align="center"><img src="screenshots/mpvconf-shaders.webp" alt="宣传图：妹抖酱在放映机前装滤镜，三片滤镜的铭牌写着 KrigBilateral 重建色彩、Anime4K Restore 修复线条、Anime4K Upscale 放大 2 倍，右边的银幕是一帧用这三个着色器渲染的画面，墙上的牌子写着内置 87 个着色器"></p>

Windows 和 Mac 内置 87 个着色器：Anime4K 52 个、ArtCNN 17 个、FSRCNNX 8 个、CfL 6 个、RAVU 2 个、SSim 2 个。已经配好四档，播放时随时切换：

| 档位 | 快捷键 | 说明 |
| --- | --- | --- |
| 默认（Anime AA 高强度） | `Alt+1` | 看动画用。重建色彩、放大并抗锯齿、去色带 |
| 真人影视高画质 | `Alt+2` | 看电影和电视剧用 |
| 激进测试 | `Alt+3` | Anime4K 完整链，显卡负担大，用来比较和测试 |
| 原片（不加滤镜） | 在菜单里选 | 显卡负担最小 |

<p align="center"><img src="screenshots/quality-compare.webp" alt="同一帧睫毛特写的四种渲染：网页播放（双线性放大）边缘发虚，默认档与真人影视档边缘更干净，激进测试档线条最细最锐"></p>

上图是同一帧里睫毛的特写，局部放大 3 倍：最左是网页播放器常见的双线性放大，右边依次是默认、真人影视和激进测试。点开可以看原图。

想自己搭滤镜链，或者让 AI 帮忙改，见[自定义 MPV 配置](#自定义-mpv-配置)。iPad 和 Apple TV 也能选用桌面的画质预设。

**NVIDIA 显卡（Windows）** 还可以把画面交给显卡驱动处理。RTX 视频超分辨率（VSR）把视频放大到屏幕的分辨率，RTX Video HDR 把 SDR 视频转换成 HDR，两项都需要 RTX 20 系或更新的显卡，并在 NVIDIA App 里打开对应的开关。帧生成（VFG）见[补帧](#补帧)。

<p align="center"><img src="screenshots/rtx-settings.webp" width="720" alt="设置里的 NVIDIA 画面增强：帧生成 VFG 和它的倍数、RTX 视频超分辨率 VSR、RTX Video HDR，每一项都写着作用和显卡要求"></p>

### 一起看和评论

<table>
  <tr>
    <td width="50%"><img src="screenshots/watch-together.webp" alt="一起看房间（示例内容）：六位房间码、正在看的影片、开始放映按钮和三位成员"></td>
    <td width="50%"><img src="screenshots/comments.webp" alt="作品页右边拉出的评论区（示例内容）：发表评论的输入框和几条带回复的评论"></td>
  </tr>
  <tr>
    <td valign="top"><b>一起看</b>：目前只对大河 EMBY 用户开放。建好房间，把 6 位房间码发给朋友，最多 4 人一起看，每个人都要有自己的大河账号。谁都能暂停、拖动和换片，进度自动对齐。</td>
    <td valign="top"><b>公共评论</b>：不同服务器的观众可以讨论同一部作品、同一集，收到的回复集中在消息中心。自建服务器的用户要另外注册评论账号，服务器的密码不会交给评论服务。</td>
  </tr>
</table>

### 手机、平板和电视

<p align="center">
  <img src="screenshots/phone-home.webp" width="24%" alt="手机首页：大图、媒体库入口和今日放送">
  <img src="screenshots/phone-wall.webp" width="24%" alt="手机海报墙：预设、筛选和三列海报">
  <img src="screenshots/phone-schedule.webp" width="24%" alt="手机新番时间表：周五和周六两列">
  <img src="screenshots/phone-work.webp" width="24%" alt="手机作品页：剧照、简介、继续观看和选集">
</p>

Android 和 iPhone／iPad 的页面与电脑版是同一套：点一下选中，再点一下打开，长按出菜单，滚动最高 120 Hz。播放时横滑跳转，左右两侧上下滑调亮度和音量，长按临时倍速。离开应用时，Android 会把视频缩成小窗继续播，iPhone／iPad 可以在设置里打开这一项。

<p align="center"><img src="screenshots/tablet-wall.webp" width="720" alt="平板上的海报墙：左栏筛选，中间五列海报，底部是选中作品的资料"></p>

Apple TV 和 Android TV 是单独做的电视应用，用遥控器操作，有海报墙、新番时间表、弹幕、评论、音轨和字幕选择、倍速、跳过片头和下一集。Android TV 3.5.0 是测试版，3.5.1 起是正式版。

### 离线和更新

- **离线下载（Windows、Mac 和 iPhone／iPad）：** 服务器允许下载时，可以把影片存到本机再看，任务能暂停和继续。
- **应用内更新（Windows、Mac 和 Android）：** 下载后按 SHA-256 核对文件，中断了能续传。iPhone／iPad 只提示有新版本。

### 补帧

补帧默认关闭，在「设置 → 视频」里打开，Windows 和 Mac 播放时也能在专业模式里切换。

<p align="center"><img src="screenshots/rife-settings.webp" width="720" alt="设置里的 AI 补帧：开关、RIFE 模型 4.25、目标帧率 60"></p>

| 方式 | 平台 | 能补什么 |
| --- | --- | --- |
| RIFE | Windows（支持 Vulkan 的显卡） | 最高 4K／60 fps，SDR、HDR10 和 HLG；默认用 rife.cpp，NVIDIA 显卡可自动切换到 TensorRT |
| RIFE | Mac（自带） | 最高 1080p／30 fps，SDR、HDR10 和 HLG，两倍帧率 |
| RIFE | iPad（自带） | 1920×1080、23–30 fps 的 SDR，两倍帧率 |
| NVIDIA VFG 帧生成 | Windows（RTX 40／50 系） | 1.5–5 倍，每 0.5 倍一档 |
| 系统原生补帧 | Mac、iPhone／iPad、Apple TV | 1080p、30 fps 以内的 SDR；Mac 还能补 HDR10 和 HLG |

Windows 默认用 rife.cpp，由它自动选择显卡。首次开启 RIFE 时，客户端会在后台下载约 12 MB 的扩展。升级前已开启补帧的用户，启动客户端时就会下载。下载期间，原有的 TensorRT 照常补帧。装好后从下一部影片起使用 rife.cpp。

在支持 TensorRT 的 NVIDIA 显卡上，rife.cpp 出错时会自动切换到已安装的 TensorRT。尚未安装时，可在「设置 → 视频」下载。手动选定 TensorRT 后，客户端会保留选择，跳过 rife.cpp 的自动下载。

用 VapourSynth 把 24 fps 补到 60 fps，按生成一帧的平均耗时计算，rife.cpp 比 TensorRT [1080p 约快 9 倍，4K 约快 30 倍（Quadro RTX 6000，Linux）](https://github.com/playeriv65/rife.cpp/blob/main/docs/numbers.md)。

杜比视界一律保持原帧。显卡要求、目标帧率怎么算、不流畅时怎么调，见 [RIFE 补帧](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE)。

### 各平台功能对照

| 功能 | Windows | Mac | Android | iPhone／iPad | Apple TV | Android TV |
| --- | :---: | :---: | :---: | :---: | :---: | :---: |
| 首页、海报墙、作品页 | ✓ | ✓ | ✓ | ✓ | 电视界面 | 电视界面 |
| 新番时间表 | ✓ | ✓ | ✓ | ✓ | 连接 Emby 时 | 连接 Emby 时 |
| 弹幕 | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| 公共评论 | ✓ | ✓ | ✓ | ✓ | 不能注册 | 不能注册 |
| 一起看（大河用户） | ✓ | ✓ | ✓ | ✓ | — | — |
| 跳过片头（Emby） | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| 专业模式 | ✓ | ✓ | — | — | — | — |
| 画质预设 | 四档 | 四档 | 去色带开关 | 可选桌面预设 | 三档 | — |
| 自己写 mpv.conf | ✓ | ✓ | — | 可以导入 | — | — |
| 补帧 | RIFE、VFG | RIFE、系统原生 | — | 系统原生，iPad 还有 RIFE | 系统原生 | — |
| RTX VSR、RTX Video HDR | ✓ | — | — | — | — | — |
| 输出 HDR | ✓ | ✓ | ✓ | iPad | 未适配 | 看设备 |
| 播放本机视频 | ✓ | ✓ | — | 先导入 | — | — |
| 离线下载 | ✓ | ✓ | — | ✓ | — | — |
| 小窗播放 | — | — | ✓ | ✓ | — | — |
| 应用内更新 | ✓ | ✓ | ✓ | 只提示 | — | — |

## 下载与安装

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.5.1 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.5.1 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-x64.zip) | 同上；完整解压后运行 |
| Android | [3.5.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Android TV | [3.5.1 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-androidtv.apk) | Android TV 9+ 的电视或盒子，arm64-v8a / armeabi-v7a |
| Apple Silicon Mac | [3.5.1 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.5.1 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.5.1 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

安装包里已经有 MPV 和运行库，不用另装播放器。Mac 版只支持 Apple Silicon。Windows 包里还带着帧生成（VFG）用的 NVIDIA 运行库和 VapourSynth，分别约 200 MB 和 32 MB，按各自的许可原样分发，许可文件在安装目录的 `licenses\nvidia-vfx` 和 `licenses\vapoursynth`。RIFE 扩展在「设置 → 视频」里下载或导入。

- **iPad／iPhone 与 Apple TV：** IPA 都没有签名，要用自己的 Apple 身份签名后安装。两种包不能互换，也没有上架 App Store 和 TestFlight。见 [iPad / iPhone 安装说明](docs/apple/INSTALL.md)和 [Apple TV 安装与构建](apple/TV/README.md)。
- **Android TV：** 它和手机的 Android 版不是同一个安装包，没有画面增强滤镜、补帧、一起看和应用内更新。范围和反馈办法见 [Android TV 教程](https://github.com/Tigerest/Tigerest-Theater/wiki/Android-TV)。
- **打不开 GitHub：** 从[夸克网盘](https://pan.quark.cn/s/88e6f7a795b4)或[百度网盘](https://pan.baidu.com/s/58azzOU4piiB3miyZqA1dig)下载，文件和发行页的附件相同。3.5.1 的全部安装包在 `3.5.1` 文件夹里。四位数的小版本（如 3.2.0.2）放在前三位版本号的文件夹里，只留最新一个；更早的版本请到[发行页](https://github.com/Tigerest/Tigerest-Theater/releases)找。
- **核对文件：** 各平台共用一份 [3.5.1 SHA-256 校验清单](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.1/TigerestTheater-3.5.1-SHA256SUMS.txt)，来源和验证记录在发行页的 `RELEASE-MANIFEST.json` 里。

### 第一次使用

1. 安装：Windows 安装版运行向导，便携版完整解压后运行；Mac 把应用拖进「应用程序」；Android 直接安装 APK；iPad／iPhone 和 Apple TV 按上面的说明签名安装。
2. 打开客户端，选「连接大河李斯特专属 EMBY 服务器」，或者选择连接自己的 Emby／Jellyfin 服务器。
3. 自己的服务器要填完整地址，例如 `http://192.168.1.100:8096`、`https://example.com/emby` 或 `https://example.com/jellyfin`，再用服务器的账号登录。
4. 打开一部作品，点播放。顶栏的齿轮是设置，电脑上也可以按 `Ctrl+,`（Mac 是 `⌘,`）；Apple TV 从首页顶部的「播放设置」进入。
5. 想发评论时，大河用户直接打开评论区；自建服务器的用户点「评论账号」注册或登录。Apple TV 和 Android TV 上不能注册，请先在其他设备上注册。

大河专属服务器怎么开通，见[作者 B站主页](https://space.bilibili.com/12562485)的充电说明；下载客户端不会自动获得服务器权限。

Windows 安装包没有 Authenticode 签名；Mac 版用 ad-hoc 签名，没有经过 Apple 公证。系统拦下来时，先确认文件来自本项目，再按提示放行（Mac 在「系统设置 → 隐私与安全性」里）。详细步骤见[安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation)。

### 从旧版更新

- **Windows、Mac 和 Android：** 有新版本时，打开软件会弹窗提示，可以直接下载、从网盘下载，或者忽略这个版本。也可以在「设置 → 客户端」里点「检查客户端更新」。Windows 安装版会自己关闭、安装再打开；Android 下载完交给系统安装。
- **iPad／iPhone：** 应用里只提示有新版本，要重新签名后覆盖安装。
- **Apple TV 和 Android TV：** 没有更新提示，请到发行页看。Apple TV 重新签名后覆盖安装，保留原来的应用标识和签名身份；Android TV 直接覆盖安装。两种都不要先卸载。
- **手动更新：** 先完全退出客户端，Windows 还要退出托盘图标。安装版覆盖安装；便携版备份并保留 `data` 文件夹，其余换成新版；Mac 替换应用。
- **还在用 2.9.4 或更早的版本：** 大河专属服务器从 2.9.5 起改用加密连接，旧地址关闭后旧版连不上，也不能发表和回复评论，请尽快升级。升级后要重新登录一次 Emby，Apple TV 不用。

跳过版本、断点续传、从很旧的版本升级等情况，见[安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation)。

### 已知问题

部分 Windows 高刷新率电脑上，不开补帧、「音画同步模式」用默认的「显示重采样」时，窗口播放可能一直卡顿、丢帧，全屏正常。遇到时请先用全屏播放，其他办法见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting)。

## 自定义 MPV 配置

Windows 与 Mac 版把播放器的配置开放给你：缩放算法、去色带、HDR 色调映射、着色器链、FFmpeg 滤镜和整套画质档位，都用标准的 mpv.conf 语法来写，没有错误时自动保存并立即生效，不用重启。入口在「设置 → MPV 画质与插件」页面下方的编辑器。

目前开放的是配置、GLSL 着色器、vf 滤镜和画质档位，**不能加载自己的 Lua／JavaScript 脚本**：uosc、弹幕和中文统计这些内置脚本由客户端按设置页的开关加载，相关配置项不开放。快捷键在「设置 → 快捷键」或专业模式的「快捷键」页修改，见[修改快捷键](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#修改快捷键windows-与-mac-311-起)；还可以在 mpv.conf 旁边的 `input-custom.conf` 里用 input.conf 的写法给键盘按键绑定任意 mpv 命令，例如 `1 set window-scale 1.0`，见[自定义按键文件](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#自定义按键文件windows-与-mac-335-起)。

### 一份文件，看得到完整链路

客户端只读取自己目录里的这一份 mpv.conf，不读系统里的 mpv 配置。软件注入的配置也写在这份文件里并附中文说明，你和 AI 都能看到完整内容。

| 区域 | 内容 | 能否修改 |
| --- | --- | --- |
| 头部管理区（灰色） | 配置版本和默认配置校验值 | 只读 |
| 用户区 | 全局选项；公共基础 `[tigerest-quality-base]`；内置档位 `[tigerest-default]`、`[tigerest-liveaction]`、`[tigerest-original]`、`[tigerest-aggressive-test]`；你自建的 `[tigerest-user-*]` | 可以自由修改 |
| 尾部管理区（灰色） | 由软件和「视频」「字幕」「音频」设置页决定的配置，以及播放时软件会执行的动作 | 只读，要改值请到对应设置页 |

mpv 按顺序解析，后写的同名项生效。尾部写在用户区之后，所以软件管理的配置总是以尾部为准。

<p align="center"><img src="screenshots/mpvconf-editor.webp" width="640" alt="mpv.conf 编辑器：上方是「复制给 AI」「打开我的着色器目录」「恢复默认配置」，中间是带行号和「+」的用户区，头部和尾部管理区已折叠，下方显示已保存"></p>

### 编辑器帮你做的事

- **表单和文本实时同步：** 上方表单改的是「画质预设」选中的那一档，下方可以直接写文本，改一边另一边马上跟着变。
- **不用背配置名：** 左侧每两行之间的「+」可以插入画质参数、着色器、vf 滤镜或新建档位，面板会写明插入到哪一段。
- **逐行校验：** 配置项名称和取值按当前 mpv 自己的选项表检查，着色器文件和 `profile=` 引用的档位也会核对。写错的行标红并列出原因，点击可以跳到那一行；有错误时不保存。
- **随手查着色器：** 「内置滤镜库清单」列出每个内置着色器的作用、触发条件、开销和强度。

<p align="center"><img src="screenshots/mpvconf-errors.webp" width="640" alt="写错的三行被标红，下方逐条列出原因：script 由软件管理、deband 只能写 yes 或 no、找不到着色器文件；有错误时尚未保存"></p>

### 新建自己的画质档位

档位是最实用的自定义方式：一组参数加一条着色器链，播放时随时切换。点「+」选「自定义档位」，填上名称、选好基础档位，软件会生成开头几行，再把要改的项接在后面；也可以整段直接写在用户区末尾：

```ini
# 自定义档位：老动画修复
[tigerest-user-old-anime]
# UOSC 和设置页显示的档位名称。
profile-desc=老动画修复
# 以「tigerest-default」为基础，下面写的项会覆盖它。
profile=tigerest-default
# 老片色带更明显，提高去色带阈值。
deband-threshold=40
# 先清空继承来的着色器，再按顺序逐个追加。
glsl-shaders=
# 用亮度信息重建色度。
glsl-shader=~~/shaders/CfL/KrigBilateral.glsl
# 修复压缩痕迹和模糊。
glsl-shader=~~/shaders/Anime4K/Anime4K_Restore_CNN_M.glsl
# 放大两倍，只在输出比片源大时运行。
glsl-shader=~~/shaders/Anime4K/Anime4K_Upscale_CNN_x2_M.glsl
```

- 档位名必须以 `tigerest-user-` 开头，并写 `profile-desc`。建好后出现在「画质预设」和播放时 uosc 的「滤镜」菜单里；`Alt+1`～`Alt+3` 固定对应默认、真人和激进测试三档。
- `profile=` 表示继承，只需要写要改的项。
- 切档时客户端先清空着色器，再按顺序执行这一档（含继承）的内容。着色器要写在档位里，写在全局部分的会在切档时被清空。

<p align="center"><img src="screenshots/mpvconf-profile.webp" width="640" alt="新建的「老动画修复」出现在画质预设里，表单标出每个参数继承自哪个档位的第几行"></p>

### 着色器和 vf 滤镜

**内置着色器（87 个）：** Anime4K、ArtCNN、FSRCNNX、RAVU、SSimDownscaler／SSimSuperRes、KrigBilateral 等，写成 `glsl-shader=~~/shaders/<组>/<文件>.glsl`，按书写顺序执行。作用于同一阶段的着色器不要叠加，例如两个亮度放大。

<p align="center"><img src="screenshots/mpvconf-picker.webp" width="640" alt="「+」面板的着色器页：按来源分组，每个着色器写明文件、作用、触发条件、开销和强度，点「添加」写进当前档位"></p>

**自己的着色器：** 把 `.glsl` 放进「打开我的着色器目录」打开的文件夹，写成 `glsl-shader=~~/shaders/user/文件名.glsl`，升级不会改动这个目录。想改内置着色器，先复制到这里再改，直接改内置文件会在升级时被覆盖。

**vf 视频滤镜：** 只能写在全局部分（第一个档位之前），每个滤镜带唯一的 `@user-` 标签，用「+」添加时软件会自动加上：

```ini
# 轻度锐化。
vf-append=@user-1:cas=strength=0.4
```

大多数 FFmpeg 滤镜在 CPU 上运行，需要把「视频 → 硬件解码」改成回读（copy）模式。执行顺序是你的滤镜在前，RIFE 或 SVP 在后。

### 让 AI 帮你改

不熟悉 mpv 参数也没关系，可以把需求交给 ChatGPT、Claude 这类 AI：

1. 点「复制给 AI」。复制的内容包括按当前版本和设置生成的修改规则（哪些能改、哪些不能改、可用的着色器和写法）和你完整的 mpv.conf。
2. 粘贴给 AI，写下需求，例如「帮我新建一个适合老动画的档位，降噪强一点、线条细一点」，并要求它只返回修改后的完整 mpv.conf 文本。
3. 把返回的全文粘贴到编辑区。编辑器先显示用户区的逐行变化，确认后才替换；AI 对灰色管理区的改动会被忽略。
4. 有标红的行时，把报错原文发给 AI，让它修改后再给一份完整文本。

<p align="center"><img src="screenshots/mpvconf-ai.webp" alt="宣传图：软木板上钉着两张纸。左边写着「复制给 AI」里有修改规则、可以用的着色器和写法、整份 mpv.conf，妹抖酱说：帮我新建一个适合老动画的档位，降噪强一点、线条细一点。右边是 AI 返回的配置，降噪和线条收细两个着色器被红笔圈了出来"></p>

<p align="center"><img src="screenshots/mpvconf-paste.webp" width="640" alt="粘贴整份配置后的确认窗口：逐行显示用户区的变化，包括改动的一行和新增的「夜间观影」档位，并提示对只读管理区的改动会被忽略"></p>

不要让 AI 或其他程序直接改磁盘上的 mpv.conf：客户端每次启动都会重写两块管理区，并把用户区里不允许的行注释掉。

<details>
<summary><b>哪些配置由软件管理</b></summary>

下面这些配置项决定播放器能否正常工作，不能写在用户区。编辑器里会标红；如果仍然出现在文件里，客户端会把这一行改成 `#[已忽略:原因] 原内容`，不会执行。

| 配置项 | 由谁决定 |
| --- | --- |
| `script`、`scripts`、`load-scripts`、`script-opts`、`script-opt` | 客户端按 uosc、弹幕设置加载脚本和脚本参数 |
| `input-conf`、`input-default-bindings` | 客户端内置的 input.conf |
| `vo`、`wid`、`gpu-context`、`gpu-api` | 客户端窗口和「视频渲染后端」设置 |
| `config`、`config-dir`、`include` | 只读取这一份 mpv.conf，不能再引入其他配置文件 |
| `input-ipc-server` | SVP 连接接口，由客户端按 RIFE 设置开关 |
| `osc`、`load-stats-overlay`、`load-console`、`load-commands`、`load-osd-console` | 播放界面、统计页和控制台由客户端管理 |
| `idle`、`keep-open`、`force-window`、`save-position-on-quit`、`reset-on-next-file`、`log-file` | 播放器生命周期跟随 Emby 播放会话 |
| `volume`、`mute`、`audio-delay`、`sub-delay` | 由播放界面实时调整并保存 |

「视频」「字幕」「音频」设置页决定的配置项（例如 `hwdec`、`video-sync`、`sub-font`、`audio-device`）要到对应设置页修改。全局的 `profile=` 由「画质预设」决定；档位段里的 `profile=` 用于继承，可以写。

开启 RIFE 时，改变帧率或插帧的行（`fps`、`framerate`、`minterpolate`、`vapoursynth` 滤镜，名称或参数含 `svp`、`rife` 的滤镜，以及 `interpolation=yes`）会标黄并变成 `#[暂停执行:RIFE] 原内容`，关闭 RIFE 后自动恢复，不要删除这种标记行。

</details>

### 写坏了怎么办

- 点「恢复默认配置」把用户区换回默认内容，原来的内容备份为 `mpv.conf.before-restore`。
- 离开设置页时还有错误，可以选「返回修改」，或者「强行使用」让 mpv 跳过它不认识的行。
- mpv 无法用你的配置启动时，客户端自动改用默认配置，并提示你回来检查。
- 新版默认配置有变化时，编辑器会出现「查看新版默认配置的变化」，对比后选择保留自己的配置或换成新版默认。

### 各平台支持情况

| 平台 | 自定义能力 |
| --- | --- |
| Windows、Mac | 上面介绍的完整编辑器 |
| iPad／iPhone | 「画质设置」里可以导入 `.glsl`／`.hook` 着色器或 mpv.conf，只接受缩放、去色带、色调映射、插帧和部分字幕选项 |
| Apple TV | 只能选择内置画质预设 |
| Android、Android TV | 暂不支持 |

更多操作细节见 Wiki 的[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。

## 中文 Wiki

| 我想要…… | 教程 |
| --- | --- |
| 从头开始使用 | [教程首页](https://github.com/Tigerest/Tigerest-Theater/wiki/Home) |
| 安装、更新、核验下载 | [安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation) |
| 连接自己的服务器或更换账号 | [服务器与登录](https://github.com/Tigerest/Tigerest-Theater/wiki/Server) |
| 和朋友一起看同一部影片 | [一起看](https://github.com/Tigerest/Tigerest-Theater/wiki/Watch-Together) |
| 注册评论账号、改密码、更新头像 | [公共评论与头像](https://github.com/Tigerest/Tigerest-Theater/wiki/Community) |
| 找回复、查看修复通知、上报问题 | [消息与私人报错](https://github.com/Tigerest/Tigerest-Theater/wiki/Messages-and-Reports) |
| 弹幕匹配错集、调时间或来源 | [弹幕教程](https://github.com/Tigerest/Tigerest-Theater/wiki/Danmaku) |
| 调播放、声音、画质或 Android 手势 | [播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback) |
| 自己写 mpv.conf、着色器和画质档位 | [自定义 mpv.conf](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#自定义-mpvconfwindows-与-mac) |
| 选择字幕、修正延迟、保留 ASS 特效 | [字幕教程](https://github.com/Tigerest/Tigerest-Theater/wiki/Subtitles) |
| 安装与调试 AI 补帧 | [RIFE 教程](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE) |
| 下载作品并离线播放 | [下载管理](https://github.com/Tigerest/Tigerest-Theater/wiki/Downloads) |
| 在电视上使用 | [Apple TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Apple-TV) · [Android TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Android-TV) |
| 解决异常或准备反馈 | [故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting) · [常见问题](https://github.com/Tigerest/Tigerest-Theater/wiki/FAQ) |
| 了解各客户端的实现与架构 | [技术原理](https://github.com/Tigerest/Tigerest-Theater/wiki/Architecture) |
| 查看用到的开源项目和许可证 | [引用来源与鸣谢](https://github.com/Tigerest/Tigerest-Theater/wiki/Credits) |

## 反馈与支持

播放器问题请提交 [GitHub Issue](https://github.com/Tigerest/Tigerest-Theater/issues)，写明客户端版本、系统、复现步骤与错误提示。日志和截图请先删除密码、访问令牌及私人服务器信息。大河某部作品的播放或字幕问题，可直接在详情页「上报问题」中提交（开着「原生页面」时先点「评论」）。

项目动态与支持入口：[大河李斯特视频工作室 / 大老师的 B站主页](https://space.bilibili.com/12562485)。

## Star 趋势

觉得好用的话，欢迎点个 Star。

<a href="https://www.star-history.com/#Tigerest/Tigerest-Theater&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=Tigerest/Tigerest-Theater&type=Date&theme=dark">
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=Tigerest/Tigerest-Theater&type=Date">
    <img alt="Tigerest Theater 的 GitHub Star 数随时间变化的折线图" src="https://api.star-history.com/svg?repos=Tigerest/Tigerest-Theater&type=Date">
  </picture>
</a>

## 贡献者

- [大河李斯特（Tigerest）](https://github.com/Tigerest)：项目维护、开发与发布。
- [Claude](https://github.com/claude)：AI 辅助开发。
- [Codex](https://github.com/codex)：AI 辅助开发、调试与验证，绘制宣传图。

## 开发与许可

客户端源码在本仓库维护，评论和弹幕服务端单独维护。公开客户端源码不包含服务器资源、账号或访问权限。

- [Windows 构建](dev/windows/README.md)
- [macOS 构建](dev/macos/README.md)
- [Android 构建](android/README.md)
- [iPad / iPhone 安装与构建](docs/apple/INSTALL.md)
- [Apple TV 安装与构建](apple/TV/README.md)
- [Windows 测试环境要求](dev/windows/TESTING.md)
- [版本变化](CHANGELOG.md)和[每一版的发布说明](docs/releases)

Windows 每次运行原生测试前，都必须在同一个 PowerShell 调用中加载测试环境脚本并完成运行库预检。测试、包启动检查、生产 API 联调和真实媒体播放的覆盖范围分别记录，不能互相替代。

主项目许可证见 [LICENSE](LICENSE)（GNU GPL v2）；第三方组件按各自许可证分发，具体来源、修改及许可文件随源码和发行包提供。

## 引用来源与鸣谢

Tigerest Theater 建立在许多开源项目之上。下面按用途列出直接使用或改造的主要项目，不是完整清单；各组件的版本、来源、修改和许可证随源码与发行包提供（桌面见 [licenses.txt](resources/misc/licenses.txt)，Android 见 [licenses](android/app/src/main/assets/licenses/NOTICE.txt)，Windows 补帧扩展见 [extension-NOTICE.txt](dev/windows/rife/extension-NOTICE.txt)）。完整列表和许可证见 Wiki 的[引用来源与鸣谢](https://github.com/Tigerest/Tigerest-Theater/wiki/Credits)。

**客户端与界面**

- [Jellyfin Desktop](https://github.com/jellyfin/jellyfin-desktop)：Windows 与 Mac 客户端的 Qt 架构和代码基础，连同其中的 mpvqt、HIDRemote、LetsMove 等组件。
- [Qt](https://www.qt.io/) 与 QtWebEngine：桌面界面和网页层，以及 Android 与 iPhone／iPad 的原生页面；Windows 与 Mac 使用打过补丁的 QtWebEngine，让网页动画跟随显示器刷新率。
- [Emby](https://emby.media/) 与 [Jellyfin](https://jellyfin.org/)：Windows、Mac、Android 和 iPhone／iPad 里的登录、直播等网页，以及关掉「原生页面」后的媒体库页面，是所连接服务器自带的网页端；部分界面文字取自 [jellyfin-web](https://github.com/jellyfin/jellyfin-web) 的翻译。

**播放核心**

- [mpv](https://mpv.io/) 与 [FFmpeg](https://ffmpeg.org/)：各平台的播放和解码内核，字幕与渲染还用到 libass、libplacebo、dav1d、HarfBuzz、FreeType、FriBidi 等。
- [mpv-winbuild-cmake](https://github.com/shinchiro/mpv-winbuild-cmake)（shinchiro）：Windows 的 libmpv；补帧用的 libmpv 也按这套配方加补丁自建。
- [mpv-android](https://github.com/mpv-android/mpv-android)：Android 内置的 libmpv 与 JNI 桥，原样使用正式版。
- [MPVKit](https://github.com/mpvkit/MPVKit)：iPhone、iPad 与 Apple TV 的 libmpv、FFmpeg 及依赖。
- [MoltenVK](https://github.com/KhronosGroup/MoltenVK)：在 Mac 和苹果设备上把 Vulkan 渲染转到 Metal。
- [uosc](https://github.com/tomasklaen/uosc)（tomasklaen）：桌面播放器的控制界面。

**弹幕**

- [uosc_danmaku](https://github.com/Tony15246/uosc_danmaku)（Tony15246）：桌面弹幕插件，本项目在它的基础上修改；插件里也用到 rkscv/danmaku（原仓库已下线）等项目的代码。
- [弹弹play](https://www.dandanplay.com/)：弹幕搜索和下载沿用弹弹play 开放平台的接口格式。

**番剧资料（由大河的社区服务提供）**

- [Bangumi 番组计划](https://bgm.tv/)：条目、标签、评分、制作人员和每一集的播出日期，取自它公开的每周数据包（[bangumi/Archive](https://github.com/bangumi/Archive)）；时间表里片库没有的番，封面取自 Bangumi。
- [bangumi-data](https://github.com/bangumi-data/bangumi-data)：每季新番的播出时间。
- [TMDB](https://www.themoviedb.org/)：把片库里的作品对到 Bangumi 条目时，用它的原名和开播日期核对。本产品使用 TMDB 的 API，但未经 TMDB 认可或认证。

**画质着色器**

- [Anime4K](https://github.com/bloc97/Anime4K)（bloc97）
- [ArtCNN](https://github.com/Artoriuz/ArtCNN) 与 CfL 色度预测（João Chrisóstomo 等）
- [FSRCNNX](https://github.com/igv/FSRCNN-TensorFlow)、SSimDownscaler 与 SSimSuperRes（igv）
- [RAVU](https://github.com/bjin/mpv-prescalers)（bjin）与 KrigBilateral（Shiandow）
- 着色器的整理版本和参数说明参考 [mpv_PlayKit](https://github.com/hooke007/mpv_PlayKit)（hooke007）。

**AI 补帧（RIFE）**

- [Practical-RIFE](https://github.com/hzwer/Practical-RIFE)（hzwer）：RIFE 补帧模型；Mac 与 iPad 上转换为 Core ML 运行。
- [VapourSynth](https://github.com/vapoursynth/vapoursynth)：Windows 与 Mac 补帧的视频处理框架。
- [vs-mlrt](https://github.com/AmusementClub/vs-mlrt)（AmusementClub）：Windows NVIDIA 补帧扩展的 TensorRT 推理和 ONNX 模型；NVIDIA TensorRT 与 CUDA 运行库按 NVIDIA 许可原样分发。
- [rife.cpp](https://github.com/playeriv65/rife.cpp)（playeriv65）：Windows 的补帧扩展，NVIDIA、AMD 和核显都能用，用 Vulkan 推理，Apache 2.0，从它的发行页原样下载。
- NVIDIA Video Effects SDK（[nvidia-vfx](https://pypi.nvidia.com/nvidia-vfx/)）：Windows 的 VFG 帧生成运行库，取自 NVIDIA 发布的 nvidia-vfx 0.2.0.0，按 NVIDIA 许可原样分发。

**字体与其他**

- [思源宋体](https://github.com/adobe-fonts/source-han-serif)与[思源黑体](https://github.com/adobe-fonts/source-han-sans)（Adobe）：桌面内置字体，以及 iPad 与 Apple TV 的默认字幕字体。
- [得意黑](https://github.com/atelier-anchor/smiley-sans)（atelierAnchor）：宣传图上的字。
- [Noto Emoji](https://github.com/google/fonts/tree/main/ofl/notoemoji)（Google）：Mac 桌面版弹幕里的 emoji。
- Kotlin、AndroidX 与 [OkHttp](https://github.com/square/okhttp)：Android 客户端；[OpenSSL](https://www.openssl.org/)：Windows 和 Android 原生页面的加密连接；[Inno Setup](https://jrsoftware.org/isinfo.php)：Windows 安装程序。

感谢以上项目的作者和贡献者，也感谢 Emby 与 Jellyfin 社区。感谢在 GitHub Issue、B站和客户端「上报问题」里反馈问题的用户。截图和宣传图里的作品画面、海报归各自的权利人所有。上述名称和商标归各自所有者所有，本项目与它们没有隶属关系。
