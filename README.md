# Tigerest Theater

<p align="center"><img src="screenshots/library-wall.webp" alt="新海报墙：左边一栏按原作、动画制作、监督、评分和集数筛选，顶上一行是追番更新、本季新番、在追、没看完的等预设，中间的海报标着 Bangumi 评分、更新到第几集和还有几集没看，底部是选中作品的资料、简介和「从第 1 集开始」"></p>

**3.3.0 新增 · 新海报墙与新番时间表（连接 Emby 时）：** 打开剧集或电影媒体库，进的是客户端自己的海报墙。左边一栏按我的状态、放送、季度、标签、原作、动画制作、监督、评分和集数筛选，每个选项后面写着还剩几部；顶上一行是「追番更新」「本季新番」「没看完的」这类预设，点一下就是一组筛选加一种排序；片名、拼音、谐音和别名都能搜，也可以搜标签和制作公司。海报上标着 Bangumi 评分、更新到第几集和还有几集没看，选中一部时底部显示它的资料和「继续看第 N 集」。剧集库顶栏的「新番时间表」（下图）把这一季在播的番排成周一到周日七列，写着几点更新、这周第几集、片库里有没有。首页、海报墙和作品页由客户端自己画，不是网页：Windows 和 Mac 连接 Emby 时 3.3.8 起、连接 Jellyfin 10.9 或更高版本时 3.4.0 起，Android 和 iPhone／iPad 3.5.0 起；Apple TV 是用遥控器操作的另一套界面。[详细介绍](#浏览与播放)

<p align="center"><img src="screenshots/anime-schedule.webp" alt="新番时间表：2026 秋这一季在播的番按周一到周日排成七列，今天那一列高亮，每一条写着更新时间、这周第几集、是否已入库和还有几集没看，底部是选中作品的资料和简介"></p>

https://github.com/user-attachments/assets/00231384-980f-45f0-b61b-c0989a566bca

<p align="center"><img src="screenshots/poster.webp" alt="大河影院 · Tigerest Theater 宣传海报：电脑、平板、折叠屏与手机上的沉浸式首页"></p>

把 Emby／Jellyfin 媒体库、MPV 播放器、弹幕和作品讨论放在一起。支持 Windows、Apple Silicon Mac、iPad／iPhone、Android 与 Apple TV，另有 Android TV 测试版，提供 MPV 播放、弹幕和对应平台的画质选项。

[下载正式版](https://github.com/Tigerest/Tigerest-Theater/releases/latest) · [使用教程](https://github.com/Tigerest/Tigerest-Theater/wiki) · [更新记录](CHANGELOG.md) · [反馈问题](https://github.com/Tigerest/Tigerest-Theater/issues) · [作者 B站](https://space.bilibili.com/12562485)

**当前版本：Windows、Android、Mac、iPhone／iPad 与 Apple TV 3.5.0。** 2.9.5 起大河专属服务器的公网连接改用加密连接，升级后需要重新登录一次 Emby（Apple TV 不用）；2.9.4 及更早的版本在旧地址关闭后无法从公网连接，请尽快升级。Wiki 由 [docs/wiki](docs/wiki/Home.md) 自动同步，修改请提交到这里。

**已知问题：** 不开补帧、「音画同步模式」用默认的「显示重采样」时，部分 Windows 高刷新率环境下窗口播放可能持续卡顿、增加输出丢帧，而全屏正常。3.5.0 仍未修复；遇到此现象请先使用全屏播放。详见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting)。评论服务已停用旧的专属评论接口，2.9.4 及更早版本中大河用户无法发表或回复评论，升级到 2.9.5 后恢复。

客户端不包含影视资源。你需要已有的 Emby 或 Jellyfin 服务器地址和账号；媒体库、播放与下载权限由所连接的服务器提供。本项目是非官方客户端，与 Emby LLC 及 Jellyfin 项目无隶属关系。

## 项目特色

<p align="center"><img src="screenshots/pro-mode.webp" alt="Windows 专业模式：左边是正在播放的画面和弹幕，右边是画质面板，列出处理顺序、画质档位、着色器链和缩放参数，下方是信号、GPU 渲染耗时、帧率与节奏和各环节负载"></p>

**专业模式（Windows 与 Mac，3.0.0 起）：** 播放时按 `F2`，画面缩到左边，右边列出能调的画质、补帧、色彩、字幕和弹幕选项，改动立即作用到画面。按住按钮可以对比改动前的画面，或去掉所有着色器和调整后的原始画面。下方实时显示解码到输出的每一步、各阶段的渲染耗时、视频帧率与屏幕实际呈现的帧率、CPU／GPU 占用和丢帧。调好后保存回当前画质档位或另存为新档位，以后每次播放都生效。3.0.0 还加入了 NVIDIA VFG 帧生成补帧（RTX 40／50 系）、RTX 视频超分辨率（VSR）和 RTX Video HDR（Windows），以及 Mac、iPhone／iPad 与 Apple TV 的系统原生补帧（VideoToolbox，不用下载模型）。[详细介绍](#专业模式windows-与-mac)

<table>
  <tr>
    <td>
      <b>mpv.conf 开放给你，AI 也能帮你改</b><br>
      Windows 与 Mac 可以直接编辑播放器使用的 mpv.conf：自建画质档位，自由组合 87 个内置着色器和自己的 .glsl，再加 FFmpeg 滤镜。编辑器按当前 mpv 的选项表逐行校验，写错的行当场标红，没有错误时自动保存并立即生效；点「复制给 AI」可以把软件生成的修改规则和完整配置一起交给 ChatGPT、Claude，写坏了也能一键恢复。<a href="#自定义-mpv-配置">完整说明</a><br><br>
      <img src="screenshots/mpvconf-shaders.webp" width="49%" alt="宣传动画画面：87 个内置着色器，Anime4K 52、ArtCNN 17、CfL 6、FSRCNNX 8、RAISR 2、SSim 2，并可添加自定义着色器">
      <img src="screenshots/mpvconf-ai.webp" width="49%" alt="宣传动画画面：在 mpv.conf 编辑器里点「复制给 AI」，复制的内容是软件生成的提示词加完整 mpv.conf">
    </td>
  </tr>
</table>

<p align="center"><img src="screenshots/home.webp" alt="3.3.5 及早期版本的桌面首页，左侧为媒体库，右侧为作品轮播"></p>

**3.3.6 的首页**把媒体库入口放在大图下方。选中一个媒体库，顶部大图和下方片单一起换。鼠标点击海报进入详情。触屏上轻点未选中的海报可以预览，再点一次进入详情。上图为改版前的界面。

<table>
  <tr>
    <td width="50%">
      <b>五个平台都能用，画质开箱即用</b><br>
      Windows、Apple Silicon Mac、iPad／iPhone、Android 与 Apple TV 都能连接自己的 Emby 或 Jellyfin，各端内置 MPV 播放核心，无需另装播放器。桌面内置 shader 滤镜和画质调整，一键切换画质预设：默认档用 SSimDownscaler 改善缩小、KrigBilateral 重建色度、RAVU Zoom 放大并抗锯齿，再配合去色带与 EWA Lanczos 缩放；iPad 与 Apple TV 也能选用这套桌面预设。
    </td>
    <td width="50%"><img src="screenshots/quality-settings.webp" alt="MPV 画质与插件设置：GPU-Next 渲染后端、uosc 与弹幕插件开关、mpv.conf 说明与画质预设"></td>
  </tr>
  <tr>
    <td colspan="2">
      <b>三档画质预设与网页播放的对比</b><br>
      动画里睫毛和上眼线的特写，同一帧局部放大 3 倍：最左是网页播放器常见的双线性放大，右边三张由 mpv 按客户端默认配置的三个档位渲染。播放时用 <code>Alt+1</code>～<code>Alt+3</code> 切换，点开图片可以看原始大小。<br><br>
      <img src="screenshots/quality-compare.webp" alt="同一帧睫毛特写的四种渲染：网页播放（双线性放大）边缘发虚，默认档与真人影视档边缘更干净，激进测试档线条最细最锐">
    </td>
  </tr>
  <tr>
    <td width="50%"><img src="screenshots/watch-together.webp" alt="一起看房间：房间码、当前影片、开始放映与成员列表"></td>
    <td width="50%">
      <b>一起看（目前仅对大河 EMBY 用户开放）</b><br>
      房间里每个人都要用自己的大河 EMBY 账号登录，并有权限播放这部影片；连接自建 Emby 服务器时不显示入口。<br><br>
      创建房间后把 6 位房间码发给朋友，每个房间最多 4 人（服务器管理员账号创建的房间最多 20 人）。点「开始放映」后成员一起进入播放器、同时开始；所有人都能播放、暂停、拖动和换片，各端自动对齐进度。Windows、Android、Mac 与 iPad 2.8.0 起可用，Apple TV 暂不支持。
    </td>
  </tr>
  <tr>
    <td width="50%">
      <b>跨服务器公共评论</b><br>
      不同 Emby 服务器的观众可以讨论同一部作品，按 TMDB 与播出季集关联到「作品评论」「本集评论」，收到的回复集中在消息中心。自建服务器的登录凭据不会交给评论服务；大河用户还能在详情页直接上报播放或字幕问题。
    </td>
    <td width="50%"><img src="screenshots/comments.webp" alt="详情页评论区：评论账号、作品评论、上报问题与评论列表"></td>
  </tr>
  <tr>
    <td colspan="2">
      <b>弹幕自动匹配，纠正一次大家受益</b><br>
      播放时按作品、季度、集标题与集数自动找弹幕，五个平台都能显示，也可以和字幕同屏，并支持搜索、切换来源和调整时间偏移。匹配错了，大河用户手动纠正一次，所有用户都能读取这份共享对应关系。<br><br>
      <img src="screenshots/danmaku.webp" width="49%" alt="桌面播放时的满屏弹幕">
      <img src="screenshots/danmaku-subtitles.webp" width="49%" alt="桌面播放：弹幕与字幕同屏">
    </td>
  </tr>
  <tr>
    <td colspan="2">
      <b>手机、折叠屏和平板同样顺手</b><br>
      Android 适配手机、折叠屏和平板的横竖屏与可变窗口；Android 与 iPad 支持横滑跳转、亮度／音量手势、长按倍速和锁定；Android 与 iPhone／iPad 可以小窗播放（画中画），手机播放视频时自动横屏。3.5.0 起，Android 与 iPhone／iPad 的首页、海报墙和作品页也由客户端自己画，和电脑版是同一套。Apple TV 用遥控器浏览海报墙和选集，3.5.0 起可以换音轨、调倍速、跳过片头和自动播放下一集。<br><br>
      <img src="screenshots/android-home.webp" width="32%" alt="Android 竖屏首页：媒体库入口、作品大图与继续观看">
      <img src="screenshots/android-watch-together.webp" width="32%" alt="Android 一起看房间">
      <img src="screenshots/android-messages.webp" width="32%" alt="Android 消息中心：收到的回复与原发言">
      <br><br>
      <img src="screenshots/android-tablet-detail.webp" width="32%" alt="Android 折叠屏剧集详情页：播放、一起看入口与选集">
      <img src="screenshots/android-tablet-comments.webp" width="32%" alt="Android 折叠屏单集详情与本集评论">
      <img src="screenshots/android-tablet-danmaku.webp" width="32%" alt="Android 折叠屏播放：弹幕与字幕同屏">
    </td>
  </tr>
</table>

- **桌面离线与窗口操作：** 服务器允许时可下载作品离线播放；Windows 支持边缘吸附与一键全屏／窗口切换。
- **安心更新与完整中文教程：** Windows、Mac 与 Android 应用内更新核验 SHA-256，支持暂停与断点续传；安装、一起看、弹幕、字幕、补帧和故障排查都有独立的[中文 Wiki](https://github.com/Tigerest/Tigerest-Theater/wiki)。

<table>
  <tr>
    <td width="50%"><img src="screenshots/rife-settings.webp" alt="视频设置中的 AI 补帧开关、RIFE 模型与目标帧率"></td>
    <td width="50%">
      <b>可选 RIFE AI 补帧</b><br>
      Windows NVIDIA 最高支持 4K / 60 fps 输入，可选模型并自定目标帧率；Apple Silicon Mac 与 iPad 使用 Core ML / Metal，为 1080p / 30 fps 级别的片源输出两倍帧率。3.3.5 起 Windows 与 Mac 也补 HDR10 和 HLG（杜比视界保持原帧），iPad 只补 SDR。默认关闭。
    </td>
  </tr>
</table>

## 下载与安装

| 平台 | 安装包 | 系统要求 |
| --- | --- | --- |
| Windows 安装版 | [3.5.0 EXE](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-x64.exe) | Windows 10 1903+ / Windows 11，x64 |
| Windows 便携版 | [3.5.0 ZIP](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-x64.zip) | 同上；完整解压后运行 |
| Android | [3.5.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-android.apk) | Android 15+，arm64-v8a / x86_64 |
| Android TV（测试版） | [3.5.0 APK](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-androidtv-beta.apk) | Android TV 9+ 的电视或盒子，arm64-v8a / armeabi-v7a |
| Apple Silicon Mac | [3.5.0 DMG](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-arm64.dmg) | macOS 26+，M 系列芯片 |
| iPad / iPhone | [3.5.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-universal.ipa) | iPadOS / iOS 26+，须自行签名安装 |
| Apple TV | [3.5.0 IPA](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-tvos.ipa) | tvOS 26+，须为 Apple TV 签名安装 |

包内已包含 MPV 和基础运行库，无需另装播放器。Windows RIFE 大型组件是可选扩展；已有 NVIDIA 1.0.0 扩展可以继续使用。Windows 包里还带有 NVIDIA VFG 帧生成用的 NVIDIA 运行库（约 200 MB，按 NVIDIA 的许可原样分发，许可文件在安装目录的 `licenses\nvidia-vfx`）；3.1.0 起还带有 VFG 用的 Python 和 VapourSynth（约 32 MB，许可文件在 `licenses\vapoursynth`），VFG 不再需要 RIFE 扩展。正式 Mac 下载仅提供 Apple Silicon 版本。

**Android TV 是测试版（2026-12-30 起）：** 单独做的电视应用，用遥控器操作，和手机的 Android 版不是同一个安装包。只在模拟器上试过，没有画面增强滤镜、补帧、一起看和应用内更新，范围和反馈办法见 [Android TV 教程](https://github.com/Tigerest/Tigerest-Theater/wiki/Android-TV)。

iPad／iPhone 与 Apple TV 的 IPA 均未签名，需使用自己的 Apple 身份签名安装；两种设备包不能互换，也不提供 App Store／TestFlight 分发。见 [iPad / iPhone 安装说明](docs/apple/INSTALL.md)与 [Apple TV 安装与构建](apple/TV/README.md)。

无法访问 GitHub 时，可从[夸克网盘](https://pan.quark.cn/s/88e6f7a795b4)或[百度网盘](https://pan.baidu.com/s/58azzOU4piiB3miyZqA1dig)下载 Windows／Android 安装包，3.1.1 起也有 Mac、iPhone／iPad 与 Apple TV 的安装包，按版本号分文件夹（3.5.0 在 `3.5.0` 文件夹，五个平台和 Android TV 测试版的安装包都在里面），文件与发行页的附件相同。小版本（如 3.2.0.2、2.9.5.8）放在前三位版本号的文件夹（`3.2.0`、`2.9.5`）里，并替换同一平台的上一个版本；被替换的版本，以及 3.0.0 及更早版本的 Mac、iPad 与 Apple TV 安装包在 GitHub 发行页。

五个平台和 Android TV 测试版都使用同一份 [3.5.0 SHA-256 校验清单](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-SHA256SUMS.txt)，它覆盖这一版发行页的全部文件。来源与验证记录见各发行页的 `RELEASE-MANIFEST.json` 附件。

### 第一次使用

1. 下载对应平台安装包。Windows 安装版运行向导；便携版完整解压；Mac 将应用拖入「应用程序」；Android 安装 APK；iPad／iPhone 与 Apple TV 按上述说明签名并安装对应 IPA。
2. 打开客户端，选择「连接大河李斯特专属 EMBY 服务器」，或选择连接自建 Emby / Jellyfin 服务器的入口。
3. 自建 Emby／Jellyfin 服务器填写完整地址，例如 `http://192.168.1.100:8096`、`https://example.com/emby` 或 `https://example.com/jellyfin`，然后使用该服务器账号登录。
4. 进入作品详情并播放。桌面与移动端点顶栏的齿轮打开设置，在「播放」一组里调整播放选项（桌面快捷键 `Ctrl+,`，Mac 上是 `⌘,`）；Apple TV 使用原生页面和播放器菜单，画质和播放设置从页面顶部「播放设置」进入。
5. 想参与公共讨论时，大河用户可直接进入评论区；自建用户点击「评论账号」注册或登录；Apple TV 请使用已有的公共评论账号登录。

专属服务器的权限与开通说明请查看[作者 B站主页](https://space.bilibili.com/12562485)中的充电说明；下载客户端不会自动获得服务器权限。

Windows 安装包目前未做 Authenticode 签名。Mac 使用 ad-hoc 签名，尚未经过 Apple 公证；确认文件来自本项目后，可按系统提示在「系统设置 → 隐私与安全性」中允许打开。详细步骤见 [安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation)。

### 从旧版更新

Windows、Mac 与 Android 客户端启动时后台检查正式版本；有新版本时每次打开软件弹窗一次，可「直接下载」（先经 GitHub 下载加速镜像，最后才连 GitHub 原址）、展开「备用下载」从夸克或百度网盘获取，或「忽略本次更新」直到下一个版本，右上角更新图标也会显示红点（手机上放不下这个图标时，红点在账户头像上，更新在头像菜单里）。也可在「客户端设置」中点击「检查客户端更新」。下载会按 GitHub 给出的文件大小与 SHA-256 核验，支持暂停、继续和中断后的续传。Windows 安装版点「安装更新」后自动关闭、安装并重新打开（从 2.9.3 及更早版本升级的这一次仍是安装向导）；Android 下载完成后直接交给系统安装，装好后从桌面重新打开。

手动更新前完全退出客户端，包括 Windows 托盘。安装版覆盖安装；便携版备份并保留 `data`，使用完整新版文件；Mac 替换应用；Android 使用同签名正式 APK 覆盖安装。Apple TV 重新签名后覆盖安装，保留原应用标识和签名身份，不要先卸载。iPad 从 2.9.3 及更早的 `ipad.ipa` 换到 2.9.4 的 `universal.ipa` 时会作为新应用安装，登录、设置和离线媒体需要重新来，确认新版正常后可手动删除旧版；之后的通用包更新同样重新签名覆盖安装。

iPad／iPhone 应用内仅检查和提示更新，不自动替换安装；Apple TV 暂无内置更新检查，请从发行页获取新版。

旧版 Windows 的内置下载若反复失败，可从发行页手动安装一次。具体操作、跳过版本和校验方式见 [安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation)。

## 能做什么

### 浏览与播放

在桌面、手机和平板上，点首页第一排作品的标题，可在「继续观看」和「我的收藏」之间切换。第二排展示选中媒体库的作品，可在「首页设置 → 展示顺序」里选择继续观看、最近入库、发行时间或评分。内置 MPV 支持音轨、字幕、播放队列、选集和观看进度回传。

剧集海报上写着「4 集未看」，下方写着「已看 8 / 12 集」，表示当前服务器已有 12 集，你看完了其中 8 集。播放返回后会刷新进度。窗口较窄时，点海报两侧的箭头，或直接拖动、滑动就能翻看这一排。

**原生页面（Windows 与 Mac 连接 Emby 时 3.3.8 起，连接 Jellyfin 时 3.4.0 起；Android 与 iPhone／iPad 3.5.0 起）：** 首页、海报墙、新番时间表、作品页和单集页由客户端自己画，不再是网页。换筛选条件或排序时，海报滑到新的位置；动画走到一半就可以点别的。评论改成从右边拉出来。手机和平板上点一下选中，再点一下打开，长按出菜单。想用回网页版，关掉「设置 → 客户端 → 媒体库 → 原生页面（首页、海报墙、作品页）」。Windows 和 Mac 可以在「设置 → 外观 → 动态效果」里减少或关掉动画，手机和平板跟随系统的设置。Jellyfin 需要 10.9 或更高版本。

3.5.0 起，搜索、收藏、合集、音乐、播放列表、照片、书籍和混合内容的媒体库也在这套页面里打开，能搜索、筛选和排序；照片可以左右滑动看下一张，双指放大。登录、直播和设置仍是网页。

**换横幅和主题色（3.3.6 起）：** 右键或长按媒体库横幅，或在「整理首页」里点缩略图，就能换图、调整构图和恢复默认。自选图只存在本机，按服务器、账号和媒体库分别保存。「设置 → 外观 → 主题色」有 12 种预设，默认日光橙；每个页面的背景是主题色的渐变光晕，首页、作品页和海报墙再叠一层模糊的作品图。设置是客户端自己的窗口，每个页面顶栏的齿轮都能打开。

**新海报墙与新番时间表（连接 Emby 时 3.3.0 起；连接 Jellyfin 时，Windows 与 Mac 3.4.0 起，Android 与 iPhone／iPad 3.5.0 起）：** 打开剧集或电影媒体库时，进的是客户端自己的海报墙：按我的状态、放送、季度、每周几、标签、原作、动画制作、监督、评分和集数筛选，每个选项后面写着还剩几部；片名、拼音、谐音和别名都能搜；八种排序，海报和列表两种视图；选中一部时底部显示它的资料和「继续看第 N 集」。剧集库顶栏的「新番时间表」把这一季在播的番排成周一到周日七列。标签、Bangumi 评分、制作和播出时间由大河的社区服务提供（资料来自 Bangumi 番组计划的公开数据、bangumi-data 和 TMDB），客户端只发送片库里作品的 TMDB 编号和季号；「设置 → 客户端」里的「新海报墙」和「获取番剧资料」可以分别关掉；关掉新海报墙后媒体库按名称列出，「原生页面」也关掉就回到服务器自带的页面。3.3.1 起在海报上点右键，可以用 Emby 自己的作品命令（标记为已播放、添加到合集或收藏、编辑元数据等）；首页的海报也可以点右键（Windows 和 Mac 3.3.8 起），手机和平板上是长按（3.5.0 起）。用法见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。

**媒体库搜索（连接 Emby 时，3.2.0 起）：** Emby 自己的搜索只从片名的第一个字找起，不认拼音，繁体和简体也当成不同的字。客户端自己记一份片库里的片名，输入片名中间的字（「巨人」找到《进击的巨人》）、全拼或首字母（`jinjidejuren`、`jjdjr`）、繁体／简体／日文汉字（「长安」和「長安」搜到同一批），或者读音相同的字（「鲁鲁修」找到《反叛的鲁路修》）都能搜到。3.5.0 起，搜索页也由客户端自己画：点顶栏的放大镜，在所有媒体库里找，边输入边出结果；关掉「原生页面」时仍是 Emby 自己的搜索页，一样能这样搜。只在连接 Emby 时启用，Jellyfin 不受影响；「设置 → 客户端 → 增强媒体库搜索」默认打开，关掉后和 Emby 原来的搜索完全一样。详见[媒体库搜索](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#媒体库搜索连接-emby-时320-起)。

Apple TV 没有 Emby 的搜索页，这项增强用在媒体库海报墙上方的「搜索这个媒体库」里：输入后确认，只在当前媒体库里找。Apple TV 上没有开关，连接 Emby 时一直生效。

桌面默认使用 GPU-Next，并提供 Render API 兼容模式。Windows 播放画面嵌入主窗口，Mac 使用独立播放窗口。设置是客户端自己的窗口（3.3.6 起），分「界面」「播放」「账号与客户端」三组（播放一组有视频、音频、字幕、弹幕样式、MPV 画质与插件，Windows 与 Mac 3.1.1 起还有快捷键），支持搜索、即时保存与分类恢复默认值；高级用户可以在 MPV 画质与插件页直接编辑 mpv.conf，见[自定义 MPV 配置](#自定义-mpv-配置)。

Android 提供双击暂停、横滑跳转、左右侧亮度／音量调节、长按临时倍速、防误触锁及选集。手机播放视频时自动横屏，播放器里有横竖屏切换按钮，不受系统旋转锁定影响；离开应用时视频缩成系统小窗继续播放（3.2.2 起）。3.5.0 起，选过的音轨和字幕在换清晰度、看下一集时接着用；视频中途断流时停下来并提示，不再直接跳到下一集。详见 [播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。

iPad 支持横滑跳转、左右侧亮度／音量调节、长按临时倍速、锁定和季集选择，播放时隐藏系统状态栏；接妙控键盘时上／下键调音量、左／右键快退／快进 15 秒、按住右键临时倍速。戴 AirPods 播放 5.1／7.1 音轨时保留多声道，可开启系统空间音频。3.2.2 起 iPhone／iPad 可以小窗播放（画中画），也可以设成离开应用时自动打开小窗；iPhone 播放时自动横屏，播放器里有横竖屏按钮，不受系统方向锁定影响。3.5.0 起播放器重新排过：选集、弹幕、倍速、字幕、音轨在画面底部，画质、字幕偏移和导入字幕在「更多」里；连接 Emby 时可以跳过片头。

Mac 与 iPad 在支持 HDR 的屏幕上把 HDR10 与杜比视界直接以 HDR 输出，开始播放时提示输出方式和色彩空间；SDR 屏幕保持色调映射。Apple TV 使用遥控器操作首页与海报墙，支持选季选集、上一集／下一集、字幕选择和详情页内评论；3.5.0 起还可以换音轨、调倍速、把声音提前或延后、按章节跳转，连接 Emby 时跳过片头，也可以打开自动播放下一集。电视端暂不提供离线下载、直播或服务端转码，完整范围见 [电视端说明](apple/TV/README.md)。

### 公共评论、头像与消息

电影和剧集按可靠的 TMDB 标识关联公共讨论；单集还需要明确的播出季集编号。详情页区分「作品评论」「本集评论」，每页 10 条主评论，可回复和删除自己的内容，正文最多 2000 字。

自建用户必须登录独立评论账号后才能读取或发送评论。这个账号与 Emby 账号分开；头像来自当前 Emby 的本人头像，发言时检查变化并按需同步。大河用户免注册，头像由服务端同步。

顶栏「消息」提供收到的消息与我的发言；大河用户还可查看我的报错及修复通知。详情页不再切换公共／本服评论；大河自动使用统一评论入口，保留旧回复、管理工具和私人问题上报，自建服务器使用公共评论账号。

缺少可靠作品编号或使用不支持的集序时，客户端会说明原因，避免把不同集数混到一起。参见 [评论账号与头像](https://github.com/Tigerest/Tigerest-Theater/wiki/Community) 和 [消息与私人报错](https://github.com/Tigerest/Tigerest-Theater/wiki/Messages-and-Reports)。

Apple TV 使用原生详情页评论区，支持作品／单集切换、分页、回复和管理自己的评论；公共账号需使用已有账号登录，暂不提供公共账号注册、管理审核或与桌面相同的顶栏消息页。

### 弹幕与共享校准

新配置默认启用弹幕，已有明确关闭的设置会保留。播放时先查共享匹配，再按作品、季度、集标题与集数自动识别；仍有歧义时可手动选择。

桌面与 Android 均可搜索、管理来源、调整时间偏移和样式。大河用户手动选择正确的作品与集数后，可使用当前 Emby 登录保存共享对应关系；保存失败仍能加载本次选择，并显示提示。自建用户可读取共享结果。

桌面内置弹幕下载和共享查询遇到超时或临时网络故障会等待 1 秒后自动重试一次；空结果和限流不反复请求，切集或手动换源会取消旧请求。

视频来自你的 Emby；弹幕搜索和匹配信息会发送到所用弹幕服务。手动配置的第三方来源保留原设置。操作示例见 [弹幕匹配与纠正](https://github.com/Tigerest/Tigerest-Theater/wiki/Danmaku)。

iPad 与 Apple TV 复用作品搜索和匹配规则，提供原生弹幕渲染，以及搜索、来源和时间偏移调整。

### 专业模式（Windows 与 Mac）

播放时按 `F2`，或点控制条上的「专业模式」，进入专业模式；再按 `F2` 或点右上角「退出专业模式」回到普通播放。画面缩到左边继续播放，右边按分页列出能调的选项，下方是实时统计。

- **右侧面板：** 「画质」页列出处理顺序（从输入、解码、滤镜、着色器、缩放到输出的每一步）、画质档位、着色器链（可以临时卸下某一个、调整顺序或挂载新的）、缩放、NVIDIA RTX 视频增强、去色带与抖动；「补帧」页是 RIFE、NVIDIA VFG 和 mpv 时间插帧；「色彩」页是亮度、对比度等画面调整和 HDR 与色彩管理；「声音」「字幕」「弹幕」「画面」页分别是音量与延迟、字幕字体和位置、弹幕样式、同步模式与缩放平移。改动立即作用到画面。
- **对比：** 按住「按住对比改动前」看改动之前的画面；按住「按住看原始画面」看关掉所有着色器、去色带和画面调整，只用双线性缩放的画面（色彩管理保持不变）。松开恢复，暂停时也能对比。
- **统计：** 信号一栏列出输入、解码、画面、色彩、显示、同步、缓存和音频；GPU 渲染耗时按输入、滤镜、缩放、去色带、色彩、补帧分阶段列出，并和每帧的时间预算比较，3.3.7 起画成一条「一帧能用的时间」；视频帧率、屏幕实际呈现的帧率和渲染一帧的耗时（3.3.7 起）各有一条曲线；补帧、渲染、呈现、GPU 与 CPU 占用和丢帧画成负载环，用来找丢帧出在哪一步。
- **保存：** 「保存」把画质参数和着色器链写回当前档位；「保存为新档位…」另存一个继承当前档位的新档位，自己建的档位可以删除。同步模式、字幕字体、显示器 ICC、VFG 和 RTX 这类客户端设置写回「设置」里对应的项。「复制为 mpv.conf」导出改动的配置行，「重置改动」回到改动之前。没保存的改动只对这次播放有效。
- **Mac（3.0.0 起）：** 进入、退出和面板与 Windows 相同，窗口和全屏都能用。Mac 没有 VFG 和 RTX 视频增强；「补帧」页是 RIFE 的状态、系统原生补帧和 mpv 时间插帧。

### 画质与 AI 补帧

桌面内置默认 Anime AA、真人影视、原片（不加滤镜，3.5.0 起）、激进测试 Anime4K 四档画质；可以从菜单切换，默认、真人和激进测试也可以用 `Alt+1`～`Alt+3`。日常先使用默认档，再按片源和设备调整。

Windows 3.0.0 起还可以用显卡驱动处理画面，两项默认关闭，在「设置 → 视频」或专业模式的「画质」页打开，切换立即生效：

- **NVIDIA RTX 视频超分辨率（VSR）：** 由驱动把视频放大到屏幕的分辨率（最多 4 倍），代替 mpv 的放大算法；视频不比屏幕小时不处理。需要 RTX 20 系或更新的显卡，并在 NVIDIA App「系统 → 视频 → RTX 视频增强」里打开「超分辨率」。
- **NVIDIA RTX Video HDR：** 由驱动把 SDR 视频转换成 HDR 输出，HDR 片源不受影响。需要屏幕开着 Windows HDR，并在 NVIDIA App 里打开「HDR」；打开「播放 HDR 时自动开启系统 HDR」后，客户端会为 SDR 视频也开启系统 HDR。

两项都排在所有滤镜和补帧之后，作用于补帧后的画面。

RIFE 默认关闭：

| 平台 | RIFE 方式 | 输入范围 |
| --- | --- | --- |
| Windows NVIDIA | 下载或离线导入 NVIDIA 1.0.0 扩展；三个 4.25 系列模型与可调目标帧率 | 最高逐行 4K / 60 fps，SDR、HDR10 与 HLG（HDR 3.3.5 起）；实际实时性能取决于设备和设置 |
| Windows 支持 Vulkan 的显卡（NVIDIA、AMD、核显） | 下载或离线导入 rife.cpp 扩展（约 13 MB，Vulkan）；自带一个模型，按显卡速度自动选档，目标帧率可调 | 同上 |
| Apple Silicon Mac | 模型与插件随包提供，使用 Core ML / Metal | 最高逐行 1080p / 30 fps、恒定帧率，SDR、HDR10 与 HLG（HDR 3.3.5 起），输出两倍帧率 |
| iPad | 随包 Core ML / Metal 原生滤镜，默认关闭 | 1920×1080、BT.709 SDR（8 位或 10 位）、23–30 fps，固定两倍；其他规格原帧通过 |
| Android | 暂不提供 RIFE | 使用基础播放 |
| Apple TV | 暂不提供 RIFE | 可选原生、轻量增强及桌面画质预设 |

Apple TV 的轻量增强会在高帧率视频或持续渲染掉帧时暂时降低当前视频的处理负载，并保留所选设置。完整桌面滤镜在较早电视设备上仍可能掉帧。

**NVIDIA VFG 帧生成（Windows 3.0.0 起）：** NVIDIA Video Frame Generation 是 RIFE 之外的另一种补帧，用显卡里的帧生成模型按 0.5 倍一档把帧率提高到源帧率的 1.5–5 倍，分低、中、高三档质量。需要 RTX 40 或 RTX 50 系显卡（驱动 570.65 或更新），硬件解码要用回读（copy）或软解；3.1.0 起不再需要 RIFE 扩展，VFG 用的 VapourSynth 运行库随安装包提供。在「设置 → 视频」选档位和倍数，从下一个视频起生效；播放中在专业模式的「补帧」页切换，立即生效。开启后这一集的 RIFE 会让出。NVIDIA 的运行库也随安装包提供，按 NVIDIA 的许可原样分发。

**系统原生补帧（Mac、iPhone／iPad、Apple TV 3.0.0 起）：** 用 Apple VideoToolbox 的帧处理器补帧，系统自带，不需要下载模型。「画质优先」用帧率转换，鬼影最少；「低功耗」用低延迟插帧，更省电，只有 2 倍和 4 倍。处理 1080p 以内、30 fps 以内的 SDR 视频（Mac 的「画质优先」3.3.5 起也补 HDR10 与 HLG），镜头切换和停住的画面不补，跟不上时先改用低功耗、再恢复原帧；停住的画面省下的时间留给下一张新画面（3.3.5 起），一拍二、一拍三的动画不会被判成跟不上。Mac 与 iPhone／iPad 在「设置 → 视频」选方式和输出帧率（2 倍、60 fps、跟随屏幕刷新率），开启后代替 RIFE；Apple TV 在「播放设置」里开启，固定低延迟插帧 2 倍。

首次 Windows 引擎准备可能需要数分钟。高目标帧率、4K 和重型模型会增加负载；屏幕刷新率不代表补帧推理能力。详细安装、目标帧率计算和排查见 [RIFE 补帧](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE)。

### 桌面离线媒体

服务器允许下载时，可创建下载任务，暂停、恢复或删除，并从下载与离线媒体管理中播放已完成文件。Android 当前不提供离线下载，也没有只留声音的后台播放。参见 [下载与离线播放](https://github.com/Tigerest/Tigerest-Theater/wiki/Downloads)。

## 自定义 MPV 配置

Windows 与 Mac 版（2.9.4 起）把播放器的配置开放给你：缩放算法、去色带、HDR 色调映射、着色器链、FFmpeg 滤镜和整套画质档位，都用标准的 mpv.conf 语法来写，没有错误时自动保存并立即生效，不用重启。入口在「设置 → MPV 画质与插件」页面下方的编辑器。

目前开放的是配置、GLSL 着色器、vf 滤镜和画质档位，**不能加载自己的 Lua／JavaScript 脚本**：uosc、弹幕和中文统计这些内置脚本由客户端按设置页的开关加载，相关配置项不开放。Windows 与 Mac 3.1.1 起，快捷键在「设置 → 快捷键」或专业模式的「快捷键」页修改，见[修改快捷键](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#修改快捷键windows-与-mac-311-起)；3.3.5 起还可以在 mpv.conf 旁边的 `input-custom.conf` 里用 input.conf 的写法给键盘按键绑定任意 mpv 命令，例如 `1 set window-scale 1.0`，见[自定义按键文件](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#自定义按键文件windows-与-mac-335-起)。

### 一份文件，看得到完整链路

客户端只读取自己目录里的这一份 mpv.conf，不读系统里的 mpv 配置。软件注入的配置也写在这份文件里并附中文说明，你和 AI 都能看到完整内容。

| 区域 | 内容 | 能否修改 |
| --- | --- | --- |
| 头部管理区（灰色） | 配置版本和默认配置校验值 | 只读 |
| 用户区 | 全局选项；公共基础 `[tigerest-quality-base]`；内置档位 `[tigerest-default]`、`[tigerest-liveaction]`、`[tigerest-original]`（3.5.0 起）、`[tigerest-aggressive-test]`；你自建的 `[tigerest-user-*]` | 可以自由修改 |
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

<p align="center"><img src="screenshots/mpvconf-paste.webp" width="640" alt="粘贴整份配置后的确认窗口：逐行显示用户区的变化，包括改动的一行和新增的「夜间观影」档位，并提示对只读管理区的改动会被忽略"></p>

不要让 AI 或其他程序直接改磁盘上的 mpv.conf：客户端每次启动都会重写两块管理区，并把用户区里不允许的行注释掉。

### 哪些配置由软件管理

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
| Android | 暂不支持 |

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
| 在 Apple TV 上使用 | [Apple TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Apple-TV) |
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
- [Codex](https://github.com/codex)：AI 辅助开发、调试与验证。

## 开发与许可

客户端源码在本仓库维护，评论和弹幕服务端单独维护。公开客户端源码不包含服务器资源、账号或访问权限。

- [Windows 构建](dev/windows/README.md)
- [macOS 构建](dev/macos/README.md)
- [Android 构建](android/README.md)
- [iPad / iPhone 安装与构建](docs/apple/INSTALL.md)
- [Apple TV 安装与构建](apple/TV/README.md)
- [Windows 测试环境要求](dev/windows/TESTING.md)
- [版本变化](CHANGELOG.md)与本次发布说明（[3.5.0](docs/releases/2026-12-29-v3.5.0.md)、[3.4.0](docs/releases/2026-12-25-v3.4.0.md)、[3.3.9](docs/releases/2026-12-24-v3.3.9.md)、[3.3.8](docs/releases/2026-12-24-v3.3.8.md)、[3.3.7](docs/releases/2026-12-23-v3.3.7.md)、[3.3.6](docs/releases/2026-12-22-v3.3.6.md)、[3.3.5](docs/releases/2026-12-16-v3.3.5.md)、[3.3.4](docs/releases/2026-12-15-v3.3.4.md)、[3.3.3](docs/releases/2026-12-14-v3.3.3.md)、[3.3.2](docs/releases/2026-12-10-v3.3.2.md)、[3.3.1](docs/releases/2026-12-10-v3.3.1.md)、[3.3.0](docs/releases/2026-12-10-v3.3.0.md)、[3.2.2](docs/releases/2026-12-09-v3.2.2.md)、[3.2.1](docs/releases/2026-12-07-v3.2.1.md)、[3.2.0.2](docs/releases/2026-12-03-v3.2.0.2.md)、[3.2.0.1](docs/releases/2026-12-03-v3.2.0.1.md)、[3.2.0](docs/releases/2026-12-03-v3.2.0.md)、[3.1.1](docs/releases/2026-12-01-v3.1.1.md)、[3.1.0](docs/releases/2026-11-24-v3.1.0.md)、[3.0.0](docs/releases/2026-11-18-v3.0.0.md)、[2.9.5.9](docs/releases/2026-11-15-v2.9.5.9.md)、[2.9.5.8](docs/releases/2026-11-14-v2.9.5.8.md)、[2.9.5.7](docs/releases/2026-11-12-v2.9.5.7.md)、[2.9.5.6](docs/releases/2026-11-10-v2.9.5.6.md)、[2.9.5.5](docs/releases/2026-11-09-v2.9.5.5.md)、[2.9.5.4](docs/releases/2026-11-09-v2.9.5.4.md)、[2.9.5.3](docs/releases/2026-11-04-v2.9.5.3.md)、[2.9.5.2](docs/releases/2026-11-03-v2.9.5.2.md)、[2.9.5.1](docs/releases/2026-10-30-v2.9.5.1.md)、[2.9.5](docs/releases/2026-10-27-v2.9.5.md)、[2.9.4](docs/releases/2026-10-23-v2.9.4.md)、[2.9.3](docs/releases/2026-10-21-v2.9.3.md)、[2.9.1](docs/releases/2026-10-20-v2.9.1.md)、[2.9.0](docs/releases/2026-10-19-v2.9.0.md)、[2.8.0](docs/releases/2026-10-16-v2.8.0.md)）

Windows 每次运行原生测试前，都必须在同一个 PowerShell 调用中加载测试环境脚本并完成运行库预检。测试、包启动检查、生产 API 联调和真实媒体播放的覆盖范围分别记录，不能互相替代。

主项目许可证见 [LICENSE](LICENSE)（GNU GPL v2）；第三方组件按各自许可证分发，具体来源、修改及许可文件随源码和发行包提供。

## 引用来源与鸣谢

Tigerest Theater 建立在许多开源项目之上。下面按用途列出直接使用或改造的主要项目，不是完整清单；各组件的版本、来源、修改和许可证随源码与发行包提供（桌面见 [licenses.txt](resources/misc/licenses.txt)，Android 见 [licenses](android/app/src/main/assets/licenses/NOTICE.txt)，Windows 补帧扩展见 [extension-NOTICE.txt](dev/windows/rife/extension-NOTICE.txt)）。完整列表和许可证见 Wiki 的[引用来源与鸣谢](https://github.com/Tigerest/Tigerest-Theater/wiki/Credits)。

**客户端与界面**

- [Jellyfin Desktop](https://github.com/jellyfin/jellyfin-desktop)：Windows 与 Mac 客户端的 Qt 架构和代码基础，连同其中的 mpvqt、HIDRemote、LetsMove 等组件。
- [Qt](https://www.qt.io/) 与 QtWebEngine：桌面界面和网页层，以及 Android 与 iPhone／iPad 的原生页面（3.5.0 起）；Windows 与 Mac 使用打过补丁的 QtWebEngine，让网页动画跟随显示器刷新率。
- [Emby](https://emby.media/) 与 [Jellyfin](https://jellyfin.org/)：Windows、Mac、Android 和 iPhone／iPad 里的登录、直播等网页，以及关掉「原生页面」后的媒体库页面，是所连接服务器自带的网页端；部分界面文字取自 [jellyfin-web](https://github.com/jellyfin/jellyfin-web) 的翻译。

**播放核心**

- [mpv](https://mpv.io/) 与 [FFmpeg](https://ffmpeg.org/)：各平台的播放和解码内核，字幕与渲染还用到 libass、libplacebo、dav1d、HarfBuzz、FreeType、FriBidi 等。
- [mpv-winbuild-cmake](https://github.com/shinchiro/mpv-winbuild-cmake)（shinchiro）：Windows 的 libmpv；补帧用的 libmpv 也按这套配方加补丁自建。
- [mpv-android](https://github.com/mpv-android/mpv-android)：Android 内置的 libmpv 与 JNI 桥，原样使用正式版。
- [MPVKit](https://github.com/mpvkit/MPVKit)：iPhone、iPad 与 Apple TV 的 libmpv、FFmpeg 及依赖。
- [MoltenVK](https://github.com/KhronosGroup/MoltenVK)：在 Mac 和苹果设备上把 Vulkan 渲染转到 Metal。
- [uosc](https://github.com/tomasklaen/uosc)（tomasklaen）：桌面播放器的控制界面。

**弹幕**

- [uosc_danmaku](https://github.com/Tony15246/uosc_danmaku)（Tony15246）：桌面弹幕插件，本项目在它的基础上修改；插件里也用到 [rkscv/danmaku](https://github.com/rkscv/danmaku) 等项目的代码。
- [弹弹play](https://www.dandanplay.com/)：弹幕搜索和下载沿用弹弹play 开放平台的接口格式。

**番剧资料（3.3.0 起，由大河的社区服务提供）**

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
- [Noto Emoji](https://github.com/googlefonts/emoji-bw)（Google）：Mac 桌面版弹幕里的 emoji。
- Kotlin、AndroidX 与 [OkHttp](https://github.com/square/okhttp)：Android 客户端；[OpenSSL](https://www.openssl.org/)：Windows 和 Android 原生页面（3.5.0 起）的加密连接；[Inno Setup](https://jrsoftware.org/isinfo.php)：Windows 安装程序。

感谢以上项目的作者和贡献者，也感谢 Emby 与 Jellyfin 社区。感谢在 GitHub Issue、B站和客户端「上报问题」里反馈问题的用户。上述名称和商标归各自所有者所有，本项目与它们没有隶属关系。
