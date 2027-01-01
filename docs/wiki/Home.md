# Tigerest Theater 使用教程

这里是 EMBY 大河版的中文使用说明，对应 3.5.1 版。客户端支持 Windows、Apple Silicon Mac、Android、Android TV、iPad／iPhone 和 Apple TV。播放内容和访问权限来自你连接的 Emby 或 Jellyfin 服务器。

## 第一次使用

1. 按设备选择并安装[正式版本](https://github.com/Tigerest/Tigerest-Theater/releases/latest)：见[安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation)。
2. 选择大河专属入口或填写自己的 Emby／Jellyfin 地址：见[服务器与登录](https://github.com/Tigerest/Tigerest-Theater/wiki/Server)。Windows 3.0.0 第一次打开时先选使用方式：要连服务器点「连接媒体服务器」，只播本机文件点「本地播放」。
3. 登录服务器，打开一部作品并播放：见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。Apple TV 的操作方式不同，见 [Apple TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Apple-TV)。
4. 根据需要选择字幕、检查弹幕。先用默认设置播放，再调整画质或启用补帧。
5. 自建 Emby 用户想看公共评论时，打开详情页评论区里的「评论账号」（开着「原生页面」时先点作品页上的「评论」）完成独立注册或登录。

## 按任务查找教程

| 任务 | 页面内容 |
| --- | --- |
| [安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation) | 系统要求、安装版与便携版、iPad／iPhone 与 Apple TV 签名安装、覆盖更新、SHA-256 |
| [服务器与登录](https://github.com/Tigerest/Tigerest-Theater/wiki/Server) | 地址格式、反向代理路径、切换服务器、媒体权限、两种账号 |
| [一起看](https://github.com/Tigerest/Tigerest-Theater/wiki/Watch-Together) | 创建和加入房间、一起开始、同步方式、换片、房主操作 |
| [公共评论与头像](https://github.com/Tigerest/Tigerest-Theater/wiki/Community) | 注册、修改昵称和密码、发言与回复、头像同步 |
| [消息与私人报错](https://github.com/Tigerest/Tigerest-Theater/wiki/Messages-and-Reports) | 回复、我的发言、报错、日志附件、修复通知与已读状态 |
| [弹幕匹配与纠正](https://github.com/Tigerest/Tigerest-Theater/wiki/Danmaku) | 自动匹配、手动选集、共享校准、来源屏蔽与偏移 |
| [播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback) | 设置入口、原生页面与动态效果、其他媒体库和收藏、首页媒体夹、新海报墙与新番时间表、媒体库搜索、声音、画质、专业模式、快捷键、Android 与 iPad／iPhone 手势 |
| [字幕](https://github.com/Tigerest/Tigerest-Theater/wiki/Subtitles) | 选轨、外置字幕、时间偏移、样式与 ASS 特效 |
| [RIFE 补帧](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE) | Windows 扩展、NVIDIA VFG、Mac 与 iPad 内置补帧、目标帧率、性能检查 |
| [下载与离线媒体](https://github.com/Tigerest/Tigerest-Theater/wiki/Downloads) | 下载任务、离线播放、数据保留与权限 |
| [Apple TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Apple-TV) | 电视端登录、遥控器操作、音轨与倍速、跳过片头、字幕、弹幕、评论与画质 |
| [Android TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Android-TV) | 安装、功能范围、遥控器按键、登录、播放和设置、反馈问题 |
| [故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting) | 按现象定位问题、日志目录、提交有效反馈 |
| [常见问题](https://github.com/Tigerest/Tigerest-Theater/wiki/FAQ) | 平台区别、账号范围、补帧与共享功能的常见疑问 |
| [技术原理](https://github.com/Tigerest/Tigerest-Theater/wiki/Architecture) | 各客户端的实现与架构、播放链路、一起看同步、评论和弹幕的数据流 |
| [引用来源与鸣谢](https://github.com/Tigerest/Tigerest-Theater/wiki/Credits) | 用到的开源项目、用途和许可证，源码与许可文件在哪里 |

## 3.5.1 更新了什么

六个客户端一起更新到 3.5.1。Android TV 从这一版起是正式版，可以直接覆盖安装 3.5.0 的测试版。

- **黑场开播：** 按下播放后页面渐变到黑，妹抖酱在中间忙活，第一帧画面从黑里淡入。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。
- **4K 影片不再自动补帧（Windows）：** 减少黑屏和音画不同步。需要时可在设置里打开。见 [RIFE 补帧](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE)。
- **字幕：** 影片自带的字幕选了就换；Windows 和 Mac 的字幕菜单列出服务器上的全部外挂字幕。见[字幕](https://github.com/Tigerest/Tigerest-Theater/wiki/Subtitles)。
- **自动重连：** 连不上服务器时自己隔一会儿再试，家里换了公网地址也不用反复点重试。见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting)。
- **Android TV：** 普通媒体库也有新海报墙，能上报问题，也改进了字幕选择和加载提示。见 [Android TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Android-TV)。
- **Apple TV：** 新增全服搜索、上报问题、弹幕外观、下一集提示，所有媒体库都有新海报墙。见 [Apple TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Apple-TV)。
- **排序方向：** 海报墙和媒体库可以选升序或降序。

## 3.5.0 更新了什么

五个平台一起更新到 3.5.0。上一版是 Windows、Mac 和 Android 的 3.4.0，iPhone／iPad 的 3.3.8，Apple TV 的 3.3.7。

**Android TV（测试版，12 月 30 日补上）**

- 给电视和盒子单独做的应用，用遥控器操作，Android 9 起就能装。只在模拟器上试过，还没有在真实的电视上用过。见 [Android TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Android-TV)。

**Android 和 iPhone／iPad**

- **原生页面：** 首页、海报墙、新番时间表、作品页和单集页由客户端自己画，不再是网页，和 Windows、Mac 是同一套，连接 Emby 或 Jellyfin 10.9 及以上版本时都有。点一下选中，再点一下打开，长按出菜单；看完视频回来，停在原来的位置。想用回网页版，在设置里关掉「原生页面」。见[原生页面与动态效果](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#原生页面与动态效果)。
- **播放：** 选过的音轨和字幕，换清晰度、看下一集时接着用；视频中途断流时停下来并提示，不再直接跳到下一集；暂停两分钟后允许屏幕熄灭。
- **iPhone／iPad 的播放器：** 重新排过，选集、弹幕、倍速、字幕、音轨在画面底部，画质、字幕偏移和导入字幕在「更多」里。连接 Emby 时可以跳过片头，以前的版本没有这个功能。见 [iPhone／iPad 操作](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#iphoneipad-操作)。
- **Android 连不上服务器时：** 一秒后出现「正在连接」，可以重试或换服务器；还是不行就回到选服务器的页面，写明原因。

**Apple TV**

- **「音轨与倍速」：** 播放时可以换音轨、调倍速、把声音提前或延后、按章节跳转。
- **跳过片头和自动播放下一集：** 连接 Emby 时可以跳过片头；自动播放下一集默认关闭，在「播放设置」里打开。见 [Apple TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Apple-TV#播放)。

**更多页面和媒体库（Apple TV 除外）**

- 搜索、收藏、合集、音乐、播放列表、照片、书籍和混合内容的媒体库，也在原生页面里打开，能搜索、筛选和排序；以前是服务器自己的网页。照片可以左右滑动看下一张，双指放大。见[其他媒体库、搜索和收藏](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#其他媒体库搜索和收藏350-起)。

**Windows 和 Mac**

- **画质预设「原片（不加滤镜）」：** 不挂着色器，不去色带，显卡负担最小。见[画质预设](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#画质预设)。
- **播放时自动全屏（Windows）：** 新开关，默认打开；关掉以后，服务器上的视频在当前窗口里播放。
- **字幕字体和弹幕文件：** 「MPV 画质与插件」里多一个「打开字体目录」，字幕要用的字体放进去就能用；Windows 和 Mac 上可以把 XML 或 JSON 弹幕文件直接拖进正在播放的画面。
- **修好的：** 转码播放时选了第一条以外的音轨，不再没有声音；影片打不开时点「取消」就是取消，不再自己改成转码放起来（手机和平板也修了）。

**杜比全景声（Mac、iPhone 和 iPad）**

- Dolby Digital Plus 的全景声音轨交给苹果系统解码成 7.1.4，默认打开，可以在设置的「音频」里关掉；TrueHD 的全景声仍按普通环绕声播放。见[音量与音轨](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#音量与音轨)。

**一起看、弹幕和新番时间表**

- **一起看：** 有人打开得慢时，不再把整个房间带回几秒前或开头；一起从头看时，等每个人的影片都打开了再开始；有人中途换清晰度或音轨时，房间等他换好，最多 15 秒。见[一起看](https://github.com/Tigerest/Tigerest-Theater/wiki/Watch-Together)。
- **「今日放送」：** 今天没有更新时，这一块不再整块消失，由妹抖酱占住位置，点一下她会弹一下。
- **「本季新番」：** 不再混进往季的番；换季那天凌晨 5 点以前，时间表的标题和名单还是上一季的。
- **弹幕：** 登录了评论账号时，向大河弹幕服务请求弹幕会带上这个账号，方便查问题。自己填写的弹幕服务器收不到。

## 3.4.0 更新了什么

Windows、Mac 和 Android 更新到 3.4.0。iPhone／iPad 仍用 3.3.8，Apple TV 仍用 3.3.7。

- **Android** 沿用手机版界面。连接 Emby 时，作品页右上角显示账户头像，点头像再选「媒体库」能看到所有库，长菜单能滚到最后一项。修复从收藏返回首页时页面空白、反复切换页面后首页短暂黑屏和背景图串页的问题。播放时的触摸和按键会告诉 Emby 你还在看。视频提前结束超过一分钟时，会提示大约还剩几分钟。

**Windows 和 Mac**

- **连接 Jellyfin 时也有原生页面。** 首页、海报墙、新番时间表、作品页和单集页和连接 Emby 时是同一套，需要 Jellyfin 10.9 或更高版本。见[连接 Jellyfin 时](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#连接-jellyfin-时)。
- **弹幕搜索能用输入法：** 可以直接用拼音、日文罗马字打字。
- **窗口里滚动更顺（Windows）：** 没有最大化时，海报墙和首页滚动掉帧少了。
- **全屏和最小化：** 设置了「启动时自动全屏」时，顶栏的全屏按钮不再点了没反应；全屏时可以直接最小化，回来仍是全屏（Windows）。
- **从「收藏」回首页：** 连接 Emby 4.10 时，画面不再一片空白。
- **换媒体库：** 点顶栏的「媒体库」，或者海报墙左上角的库名（开着「原生页面」时），列出你能看到的全部媒体库。
- **拖入视频：** 本机的视频可以直接拖进开着的窗口播放；放片时拖入字幕，会加到正在看的视频上。
- **播放：** 开着 RIFE 时，视频偶尔卡一下以后接着补帧；全屏连着看时，换集不再先缩回小窗口（Windows）；视频打不开时改用中文提示，Windows 上还写明原因；连着看四个小时，看的时候有过操作就不会停播（连接 Emby 时；Mac 上只移动鼠标不算）。

## 3.3.9 更新了什么

只更新 Windows 和 Mac；Android 与 iPhone／iPad 停在 3.3.8，Apple TV 停在 3.3.7。

- **「今日放送」：** 修好 3.3.8 新首页上这一栏空白的问题。首页一直开着时，它现在会跟着播出时间、日期和片库更新。
- **新页面的小问题：** 同一部作品或同一个媒体库先后打开过几次，再一步步退回去时，看到的是当时的内容；服务器换了连接地址，页面不再停住；改变窗口大小时，按钮和选集不再盖住文字。

## 3.3.8 更新了什么

- **原生页面（Windows、Mac，连接 Emby 时）：** 首页、海报墙、新番时间表、作品页和单集页由客户端自己画，不再是网页。换筛选条件或排序时，海报滑到新的位置；动画走到一半就可以点别的。评论改成从右边拉出来，首页的海报可以点右键了。想用回网页版，在设置里关掉「原生页面」。见[原生页面与动态效果](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#原生页面与动态效果)。
- **动态效果（Windows、Mac）：** 新设置，可以减少或关掉动画。其他窗口和菜单打开、关闭时也用同一种动画，连接 Jellyfin 时也有。
- **修复（Windows、Mac）：** 播放时打开设置或菜单，播放诊断、弹幕加载提示和切换滤镜这类提示不再盖住标题；停止播放时还开着的菜单，下次播放时不再出现；专业模式里按 Esc 先退出专业模式。
- **手机和平板（Android、iPhone／iPad）：** 页面没有换样子。窗口和菜单有了新的打开、关闭动画；在首页很快地换媒体库再换回来，下面那一排不再停在旧内容上；评论第一次读取失败后，「正在加载…」不再一直留着。
- **Apple TV：** 没有改动，停在 3.3.7。

## 3.3.7 更新了什么

- **新的播放界面（Windows、Mac）：** 控制条重新排过，鼠标靠近画面底部或顶部时上下两排一起展开。「选集」「设置」和片尾的「下一集」都在缩小的画面旁边打开，边看边选、边看边调。新增进度条预览图和亮度滑杆；倍速平时只显示数字，鼠标移上去才出现刻度条，可以直接点。见[播放界面](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#播放界面windows-与-mac-337-起)。
- **特别篇按集号播放（连接 Emby 时）：** 不再是 E2、E1、E4、E3；从某一集开始播放时，续集性质的特别篇接在它所属的那一季后面。选集列表里也有这一季前面的集数。
- **服务器很慢时继续等：** 75 秒还没有开始播放、但服务器还在传数据时继续等，最多 5 分钟左右。见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting)。
- **首页：** 在媒体库之间切换时，下面那一排不再闪空白。**专业模式（Windows、Mac）：** 可以测 15 秒并和上一次比较，可以放大看细节。Apple TV 没有功能改动。

## 3.3.6 更新了什么

- **新界面（Windows、Mac、Android、iPhone／iPad）：** 首页、作品页、海报墙和新番时间表换成同一套新样式。首页顶部大图接着播正在看的作品，下面是媒体库横幅和「继续观看」／「我的收藏」一排，横幅可以换成自己的图片。见[首页媒体夹](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#首页媒体夹)。
- **主题色和背景：** 12 种主题色预设，播放器也跟着变色；每个页面的背景是主题色的渐变光晕，首页、作品页和海报墙再叠一层模糊的作品图，面板半透明。见[更换主题色](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#更换主题色336-起)。
- **设置窗口：** 设置改成客户端自己的窗口，Emby 的账号选项也在里面，每个页面顶栏的齿轮都能打开。见[找到设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#找到设置)。
- **海报墙：** 标签默认一次选一个，可以改成「同时满足」或「满足其一」；新的「全部筛选」面板可以跨组组合条件。**Apple TV：** 主题色、新横幅和新作品页，单集用标题显示，标签选法和网页一样，没有毛玻璃背景。

## 3.3.5 更新了什么

- **HDR 视频也能补帧（Windows、Mac）：** HDR10 和 HLG 直接在 HDR 信号上补帧，色彩空间和 HDR 元数据原样交给显示；杜比视界仍保持原帧。见[RIFE 补帧](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE)。
- **Mac 系统原生补帧：** 「画质优先」不再把一拍二、一拍三的动画判成跟不上。
- **自定义按键文件（Windows、Mac）：** 在 `input-custom.conf` 里给键盘按键绑定任意 mpv 命令，例如 `1 set window-scale 1.0`。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。
- **Android：** 修掉有时不自动加载弹幕的问题；底部弹幕不再挡住字幕。**Mac：** 自动连播的下一集不再被误判成「已有外部补帧滤镜」而不补帧。

## 3.3.4 更新了什么

- **海报墙顶栏有了全屏、消息和客户端更新按钮：** 进了海报墙或新番时间表也能直接打开消息中心、更新窗口和全屏（全屏只在 Windows 和 Mac 上有）。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。
- **弹幕里的反斜杠：** Windows 和 Mac 上，一道 `\` 不再显示成两道。
- **海报墙：** 不再反复向社区服务请求同一部作品的资料；第一次读片库中途失败时可以点「重试」。
- **安全：** 服务器网页不能再让播放器执行任意 mpv 命令，不能让系统打开 http 和 https 以外的链接，也不能修改客户端连接哪台服务器。
- **离线下载：** 下载字幕时下的是字幕本身；Windows 便携版连同 `data` 搬到新文件夹后，离线文件跟着走。见[下载与离线媒体](https://github.com/Tigerest/Tigerest-Theater/wiki/Downloads)。
- **Android：** 「弹幕来源」对话框开着时换了集，不再闪退。**iPhone／iPad：** 离线视频看完后再播从头开始。**Apple TV：** 本机的旧进度不再盖掉服务器上的进度。**音乐：** 音量 0 不再变回 100。

## 3.3.3 更新了什么（Windows、Android、Mac、iPhone／iPad）

- **手机上，顶部跟着滚动收起：** 海报墙的标题栏、搜索、预设和筛选，以及新番时间表的标题栏和概况，在手机上（窗口宽度不超过 760 像素）往下滑时跟着内容移走，往回滑立刻回来，给海报和节目留出更多地方。更宽的横屏、平板和桌面不变。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。
- **海报墙不再把其余卡片变暗：** 鼠标指着一张卡片时，其余卡片不再一起暗下去，只留跟着鼠标走的高光。
- **Android 弹幕菜单显示开关和状态：** 菜单最上面是「弹幕」开关，下面一行写着开没开、这个视频加载了多少条弹幕，或者为什么没有。见[弹幕](https://github.com/Tigerest/Tigerest-Theater/wiki/Danmaku)。
- **Mac 弹幕里的 emoji：** 不再显示成方块，emoji 多的片段也不再掉帧；emoji 是单色的。
- Apple TV 这一版没有改动，仍是 3.3.2。

## 3.3.2 更新了什么

- **海报墙的封面和作品页一致：** 开着年份、季度筛选（或「本季新番」这类预设）时，3.3.0 和 3.3.1 的海报墙把封面换成了 Emby 里那一季自己的海报，和点进去的页面不是同一张。现在一律用整部剧的封面，开不开筛选都一样。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。

## 3.3.1 更新了什么

- **海报墙上的右键菜单：** 在海报、列表视图的一行，或者新番时间表里片库有的条目上点右键，弹出 Emby 网页自己的作品菜单（标记为已播放、添加到合集或收藏、编辑元数据、刷新元数据等），和在 Emby 的媒体库页上点右键是同一个。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。
- **看完的作品不再变暗：** 3.3.0 把看完的作品的海报调暗了，看起来像封面颜色不对；现在只在右上角打勾。

## 3.3.0 更新了什么

- **新海报墙（连接 Emby 时）：** 剧集和电影媒体库打开的是客户端自己的海报墙，可以按观看状态、放送、季度、每周几、标签、原作、动画制作、评分和集数筛选，支持拼音和别名搜索、八种排序、海报和列表两种视图。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。
- **新番时间表：** 剧集库里这一季在播的番按周一到周日排成七列，写着几点更新、这周第几集、片库里有没有。
- **番剧资料：** 标签、Bangumi 评分、制作和播出时间由大河的社区服务提供，客户端只发送 TMDB 编号和季号，可以在设置里关。
- **首页「继续观看」：** 首页最后一项可以在「收藏」和「继续观看」之间选，默认是继续观看，汇总所有媒体夹里看了一部分的作品。
- **Jellyfin：** 装了 Media Bar 插件的服务器上，它的横幅不再盖住沉浸式首页（[#51](https://github.com/Tigerest/Tigerest-Theater/issues/51)）。

## 3.2.2 更新了什么

- **小窗播放（Android、iPhone／iPad）：** 视频可以缩成系统的悬浮小窗，一边看一边用别的应用；也可以在离开应用时自动进小窗。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。
- **自动横屏（手机）：** 播放视频时自动转成横屏，不受系统旋转锁定影响；播放器里有横竖屏切换按钮。
- **http 域名的自建服务器（iPhone／iPad 与 Apple TV）：** 现在可以连接（[#52](https://github.com/Tigerest/Tigerest-Theater/issues/52)），见[服务器与登录](https://github.com/Tigerest/Tigerest-Theater/wiki/Server)。
- **跳转秒数（Windows 与 Mac）：** 快捷键里的六个跳转动作可以各自设置秒数和是否精确跳转（[#47](https://github.com/Tigerest/Tigerest-Theater/issues/47)），见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。
- **更新（Windows 与 Mac）：** 自动删除旧的安装包；核对安装包时窗口不再卡住。

## 3.2.1 更新了什么

- **海报落点（Emby 4.9）：** 竖屏或窄窗口里从媒体库点开剧集或电影，海报不再飞到详情页顶部的背景图上，而是落在详情页的海报上。
- **剧集页的主题曲（Emby）：** Emby 4.8 不再弹「播放错误」，主题曲能正常播放；「设置 → 首页」新增「播放主题曲」开关。
- **退出登录后返回：** 在登录页按返回会打开服务器列表，不再停在登录页。
- **「打开本地视频」点了没反应（Windows）：** 部分 Windows 11 上不弹出选择文件的窗口，现在选择窗口在主线程里打开（[#50](https://github.com/Tigerest/Tigerest-Theater/issues/50)）。
- **播放时整个窗口「未响应」（Windows）：** 播放内核卡住时界面不再跟着卡住。内核本身卡住的原因还在查，见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting#视频卡顿花屏或只有声音)。
- Apple TV 不用网页脚本，这些修复不涉及它，仍是 3.2.0。

## 3.2.0.2 更新了什么（Windows）

- **RTX Video HDR 中间调偏亮、颜色偏淡：** RTX Video HDR 转换画面时，播放器不再做第二次色调映射（「HDR 色调映射」暂时固定为「直接裁切高光」，关掉后恢复），中间调亮度和红、蓝等饱和颜色回到原片的样子。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#nvidia-rtx-视频增强windows-300-起)。

## 3.2.0.1 更新了什么（Windows）

- **RTX Video HDR 画面发灰：** 开着 RTX Video HDR 播放内嵌 ICC 色彩配置文件的视频时，画面不再发灰、褪色。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#nvidia-rtx-视频增强windows-300-起)。

## 3.2.0 更新了什么

- **媒体库搜索增强（连接 Emby 时）：** 客户端自己记一份片库里的片名，在 Emby 的搜索页里输入时用它来找：片名中间的字（「巨人」找到《进击的巨人》）、全拼、只打了一半的最后一个音节和首字母（`jinjidejuren`、`jinj`、`jjdjr`）、繁体／简体／日文汉字（「长安」和「長安」搜到同一批）、读音相同的字（「鲁鲁修」找到《反叛的鲁路修》），用空格分开的几个词顺序不限。界面仍是 Emby 自己的搜索页；「设置 → 客户端 → 增强媒体库搜索」默认打开，关掉后和原来完全一样。Jellyfin 不受影响。见[媒体库搜索](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#媒体库搜索连接-emby-时320-起)。
- **侧边栏的「搜索」入口（Windows、Mac 与 iPad）：** Emby 在展开的侧边栏顶部放的搜索框换成了「搜索」入口，和侧边栏收起时一样，点它进搜索页，搜索框在搜索页上。
- **Android：** 上一个安装包是 3.1.0。设置页打开时不再自动弹出屏幕键盘；「客户端」页的「恢复本页默认值」只恢复这一页列出的设置，不再把服务器地址、记住的服务器和引导的进度一起清掉。3.1.1 的启动超时提示也带上：视频文件一直没有打开时，提示写明是服务器传来的数据太慢。3.1.1 的自定义快捷键是给键盘用的，Android 上没有这一页。
- **Mac、iPhone／iPad 与 Apple TV：** 上一个安装包是 3.1.1，这一版多的就是上面的搜索。iPhone 上从底部标签栏的「搜索」进；Apple TV 用在媒体库海报墙上方的「搜索这个媒体库」里，见 [Apple TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Apple-TV)。

## 3.1.1 更新了什么

- **自定义快捷键（Windows 与 Mac）：** 「设置 → 播放器设置」新增「快捷键」页，专业模式右侧也多了「快捷键」页。39 个播放动作分组列出，可以加键、去掉键、恢复默认，改动立即对正在播放的视频生效；按下的键已经属于别的动作时，问过才移过来。Mac 上修饰键写成 ⌃ ⌥ ⇧ ⌘。见[修改快捷键](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#修改快捷键windows-与-mac-311-起)。
- **首次使用引导（Mac、iPhone／iPad 与 Apple TV）：** 3.1.0 在 Windows 和 Android 上加入的引导，这一版起这三个平台也有。Mac 的步骤和 Windows 相同；iPhone／iPad 介绍首页、作品页、客户端菜单、消息和播放器手势；Apple TV 是原生的 8 张卡片，遥控器左右翻页。新安装要看完，升级后可以跳过。Mac 与 iPhone／iPad 在「客户端 → 客户端设置 → 重新打开引导」、Apple TV 在「播放设置 → 重新打开引导」再看一遍。
- **Mac：** 上一个安装包是 3.0.0，这一版带上 3.1.0 的第三方弹幕服务（见[使用第三方弹幕服务](https://github.com/Tigerest/Tigerest-Theater/wiki/Danmaku#使用第三方弹幕服务)）；中文输入法下，逗号、句号、`<`、`>` 这些标点键的快捷键（上一帧、下一帧、上一集、下一集）不再没有反应。
- **iPhone／iPad：** 设置页打开时不再自动弹出屏幕键盘；「恢复本页默认值」只恢复这一页列出的设置，不再把服务器地址和记住的服务器一起清掉。
- **自动故障报告（Windows）：** 诊断日志写满后不再每写一行都重写整个文件；卡住或启动超时的报告先读日志再发送，附不上日志时写明原因，日志上传失败时再试一次。见[自动故障报告](https://github.com/Tigerest/Tigerest-Theater/wiki/Messages-and-Reports#自动故障报告windows)。
- **启动超时提示（Windows 与 Mac）：** 视频文件一直没有打开时，提示写明是服务器传数据太慢，并建议在播放菜单的「流媒体品质」里选低一些的码率。见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting#播放器启动超时)。

## 3.1.0 更新了什么（Windows、Android）

- **首次使用引导：** 新安装或新建配置后，用一段引导介绍首页、作品页、客户端菜单、消息和播放器，Windows 还有专业模式和补帧（配有真实客户端的截图）。升级后也会出现一次，可以跳过；「客户端 → 客户端设置 → 重新打开引导」随时再看。
- **第三方弹幕服务（Windows，#44）：** 「设置 → 弹幕样式 → 弹幕服务地址」可以填写兼容弹弹play API 的第三方服务，例如自己部署的 misaka_danmu_server 或 danmu_api，多个接口按顺序用逗号分隔。见[使用第三方弹幕服务](https://github.com/Tigerest/Tigerest-Theater/wiki/Danmaku#使用第三方弹幕服务)。
- **VFG 不再需要 RIFE 扩展（Windows）：** 安装包自带 VFG 用的 Python 和 VapourSynth（约 32 MB）。RTX 视频超分辨率和 RTX Video HDR 一直不需要扩展。
- **全屏显示器（Windows）：** 「指定全屏显示器」选了另一块屏幕时，全屏直接出现在那块屏幕上，退出后窗口回到原处，不再因为两块屏幕刷新率不同而大量丢帧。
- **专业模式与着色器（Windows）：** 「信号」卡片的「显示」一行加上屏幕实际收到的位深度和编码（例如「240.00 Hz · 10 bit RGB」）；首次编译很慢的着色器注明大约要等多久；FSRCNNX_x2_56_16_4_1 和四个 ArtCNN_Legacy_C4F32 着色器在 Windows 上可以用了。

## 3.0.0 更新了什么

- **专业模式（Mac）：** 和 Windows 一样按 `F2` 进入，窗口和全屏都能用；Mac 的「补帧」页是 RIFE 状态、系统原生补帧和 mpv 时间插帧。见[专业模式](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#专业模式windows-300-起)。
- **系统原生补帧（Mac、iPhone／iPad、Apple TV）：** 用 Apple VideoToolbox 补帧，不用下载模型：「画质优先」鬼影最少，「低功耗」更省电。Mac 与 iPhone／iPad 在「设置 → 视频」开启，Apple TV 在「播放设置」里开启（2 倍）。见 [RIFE 补帧](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE#系统原生补帧maciphoneipadapple-tv-300-起)。
- **iPhone／iPad：** 设置里加入桌面版的画质参数、回退缓存、字幕粗体和字幕垂直位置；连接上次的服务器时可以直接「改用」另一个记住的服务器或「切换服务器」，自建服务器没有回应时约 8 秒就提示（#42）。见 [iPhone／iPad 操作](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#iphoneipad-操作)。
- **Apple TV：** 「画质」改为「播放设置」，加入原生补帧、同步模式、画面比例、缓存、音频和字幕样式等设置。见 [Apple TV](https://github.com/Tigerest/Tigerest-Theater/wiki/Apple-TV#播放设置)。
- **Mac 也有了 Windows 这一版的共用改动：** 首屏的使用方式选择、「显示器 ICC 色彩配置」（Mac 上「自动」在 EDR 屏幕上交给系统）、「字幕垂直位置」和一起看的改动。

- **专业模式（Windows）：** 播放时按 `F2`，画面缩到左边继续播放，右边分「画质」「补帧」「色彩」「声音」「字幕」「弹幕」「画面」七页列出能调的选项，改动立即作用到画面。可以按住对比改动前或原始画面，下方实时显示各阶段的渲染耗时、视频与屏幕的帧率、CPU／GPU 占用和丢帧。调好后保存回当前画质档位，或另存为新档位。见[专业模式](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#专业模式windows-300-起)。
- **NVIDIA VFG 帧生成（Windows）：** RIFE 之外的另一种补帧，按 0.5 倍一档提高帧率（1.5×–5×，或按 RIFE 目标帧率自动选），分低、中、高三档质量。需要 RTX 40／50 系显卡；NVIDIA 的运行库和 VFG 用的 VapourSynth 都随安装包提供，3.1.0 起不再需要 RIFE 扩展。见 [RIFE 补帧](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE#nvidia-vfg-帧生成windows-300-起)。
- **RTX 视频超分辨率与 RTX Video HDR（Windows）：** 由显卡驱动把视频放大到屏幕的分辨率、把 SDR 视频转换成 HDR 输出。默认关闭，在「设置 → 视频」或专业模式里打开，立即生效；需要 RTX 20 系或更新的显卡，并在 NVIDIA App 里打开对应的开关。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#nvidia-rtx-视频增强windows-300-起)。
- **设置与首页（Windows）：** 新增「显示器 ICC 色彩配置」（系统已经在为屏幕管理色彩时，「自动」不再让 mpv 读取 ICC，免得校正两次）和「字幕垂直位置」。没有选定服务器时，打开后先选「本地播放」或「连接媒体服务器」，右上角固定有「设置」按钮。播放时 `Ctrl+V` 能粘贴进 uosc 的输入框。见[播放本地视频](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#播放本地视频windows-与-mac)。
- **一起看（Windows、Mac、Android）：** 拖动进度条或按住方向键连续跳转时，房间只收到最后一次跳转（Windows 上停在它之前最近的关键帧），都解出画面后一起开始；房间里换上一集、下一集或在播放列表里选集时，整个房间一起换过去；同步在做什么会在画面上提示。Mac 2.9.5.9 的一起看修复这一版起也在 Windows 和 Android 上。见[一起看](https://github.com/Tigerest/Tigerest-Theater/wiki/Watch-Together)。
- **Android：** 上一个安装包是 2.9.5。新增跳过片头按钮和自动跳过（按 Emby 的「片头跳过模式」）、「字幕粗体」和「字幕垂直位置」；外挂字幕改到后台加载，服务器准备字幕时最多等 10 秒就先开始播放；一起看的提示按各自的时长显示，HDR 直出时也看得到。Windows 2.9.5.3–2.9.5.8 里 Android 也用得上的改动（启动超时 75 秒、不再运行 Emby 4.8–4.10 服务器写进网页的美化脚本、评论自动重发、首页海报快速划过不重影、弹幕额度用完的提示）也一并带上。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#android-操作)。

## 2.9.5.9 更新了什么（Mac）

- **一起看：** 开着 RIFE 补帧时，播放不再自己反复暂停、跳转、恢复，也不再因此让整个房间暂停等缓冲。见[一起看](https://github.com/Tigerest/Tigerest-Theater/wiki/Watch-Together#常见问题)。
- **跳过片头：** Mac 的内置播放器也按 Emby 的「片头跳过模式」显示「跳过片头」按钮或自动跳过。
- **Windows 2.9.5.4–2.9.5.7 的改动：** 启动超时放宽到 75 秒、字幕没准备好也先开播、IPv6 连不通时评论和连接检测不再卡住、首页海报快速划过不再重影、不再运行服务器写进网页的美化脚本、截图保存到「图片」文件夹，以及和系统应用一样大的图标，这一版起 Mac 也有。

## 2.9.5.8 更新了什么（Windows）

- **跳过片头：** 内置播放器按 Emby 的「片头跳过模式」处理服务器检测到的片头：显示「跳过片头」按钮，或者自动跳过。见[日常使用](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#跳过片头)。

## 2.9.5.7 更新了什么（Windows）

- **评论和连接服务器：** 服务器域名带着连不通的 IPv6 地址时，发表评论、打开评论区和连接服务器时的检测不再卡住或超时；客户端会在 0.3 秒后同时尝试 IPv4。见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting#公共评论不显示或要求登录)。
- **首页：** 鼠标快速划过底部海报、或按住方向键连续切换时，主视觉不再重影、出现水平断层。

## 2.9.5.6 更新了什么（Windows）

- **播放启动：** 选中的外挂字幕还在由服务器准备时，最多等 10 秒就先开始播放，字幕准备好后自动显示；以前会一直等到报启动超时。
- **音画同步：** 垂直同步没有生效、画面越来越领先声音时，自动改为跟随音频时钟并提示。见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting#windows-画面比声音快)。
- **评论：** 评论服务没有回应时自动再发一次，不会重复发表；发送被取消时有提示。

## 2.9.5.5 更新了什么（Windows）

- **服务器写进网页的美化和扩展：** 连接 Emby 4.8–4.10 时，客户端不再运行服务器写进网页的脚本和样式表（例如 emby-crx）。见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting#服务器的美化或扩展在客户端里没有效果)。

## 2.9.5.4 更新了什么（Windows）

- **播放启动：** 服务器响应慢时不再 30 秒就报启动超时，现在等到 75 秒；连续打不开视频时每次都马上报错。
- **弹幕：** 部分 Windows 自带的 curl 不支持压缩时，弹幕搜索和哔哩哔哩来源也能正常加载；大河服务器 API 额度用完时直接提示。
- **截图：** 没有设置截图目录时保存到系统「图片」文件夹里的 Tigerest Theater，保存失败时画面上有提示。
- **「复制给 AI」：** 改用系统剪贴板。
- **服务器美化脚本：** 服务器用了 emby-crx 这类脚本时，登录后不再一直转圈。
- **色彩：** 开着 Windows 自动颜色管理（ACM）时，mpv 不再自动读取 ICC 配置文件。

## 2.9.5.3 更新了什么（Windows、Mac）

- **补帧不再闪退（Mac）：** 开着 RIFE 播放帧率带零头的视频（例如容器标 23.9988 帧）时，不再一开始播放就闪退；补帧滤镜创建失败时只是不补帧。每帧时长和容器帧率对不上的视频仍保持原帧播放。见 [AI 补帧](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE)。
- **鼠标自动隐藏（Mac）：** 播放窗口里鼠标停住后按 mpv.conf 的 `cursor-autohide`（默认 0.8 秒）隐藏，移到进度条等控件上照常显示。
- **启动超时、外挂字幕和画质档位（Windows、Mac）：** 缓存还在加载时不再 30 秒报启动超时；加载外挂字幕、音轨和切换画质档位时窗口不再卡住，视频仍等选中的字幕加载好再开始。
- **诊断报告（Windows）：** 日志里的中文不再是乱码。

## 2.9.5.2 更新了什么（Windows、Mac）

- **mpv.conf 编辑器自动换行：** 长行在编辑器里折行显示，不再能被左右拖动、挡住行首；行号、错误标记和「+」按钮跟着折行对齐，保存的文件不变。见[自定义 mpv.conf](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#自定义-mpvconfwindows-与-mac)。

## 2.9.5.1 更新了什么（Windows、Mac）

- **高刷新率屏幕上的播放节奏（Windows）：** 按音频时钟播放时（窗口补帧，或音画同步选了「音频」），播放内核把每一帧对准屏幕刷新提交，240 Hz 屏幕上 59.94 帧在 3 次、5 次刷新之间交替的情况大幅减少，弹幕移动更平稳。
- **全屏补帧保留显示器重采样（Windows）：** 弹幕每次屏幕刷新都移动；被系统合成时自动改回音频时钟。补帧暂停 5 秒以上再继续时先重新准备画面，实测恢复后不再掉帧。见 [AI 补帧](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE#windows-的同步方式)。
- **字幕字体：** Windows 默认改为微软雅黑粗体，Mac 改为冬青黑体 W6，中文整行同一字体；新增「字幕粗体」设置。见[字幕](https://github.com/Tigerest/Tigerest-Theater/wiki/Subtitles)。

## 2.9.5 更新了什么

- **加密连接：** 大河专属服务器的公网连接改用 HTTPS，局域网不变。升级后需要重新登录一次 Emby（Apple TV 不用）；2.9.4 及更早的版本在旧地址关闭后无法从公网连接，请尽快升级。
- **本地播放器（Windows 与 Mac）：** Windows 对视频文件右键「打开方式」选大河影院，Mac 在访达里选「打开方式 → 大河影院」，不连服务器就能播放；同一文件夹的视频按文件名排成播放列表，播完接下一集。本地播放不自动加载弹幕、不上报进度。见[播放本地视频](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#播放本地视频windows-与-mac)。
- **服务器播放选集：** 从剧集页点「播放」时 Emby 只排了这一集，播放列表现在列出这一季，可以选集和上一集／下一集。
- **Android 页面转场：** 点下海报或媒体库后，下一个页面在 0.7 秒内就能操作；海报按下就起飞，转场中不再闪烁。
- **离线媒体有声音和字幕（Windows 与 Mac）**；没连服务器时服务器选择页的「设置」也能打开完整设置。
- **统计信息：** 第 2 页默认画出各渲染步骤的耗时曲线（Windows 与 Mac）。
- **版本号与构建号：** 之后的小修复用四段版本号（如 2.9.5.1）；更新窗口显示构建号。

## 2.9.4 更新了什么

- **更新下载与安装：** 「直接下载」先走 GitHub 加速镜像，下完仍按 GitHub 的 SHA-256 核对；Windows 安装版点「安装更新」后自动关闭、安装并重新打开；Android 下载后直接交给系统安装。检查更新改为先问社区服务器（签名验证），连不上再问 GitHub。见[安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation#应用内更新)。
- **一份可以直接改的 mpv.conf（Windows 与 Mac）：** 在「设置 → 播放器设置 → MPV 画质与插件」下方的编辑器里修改，保存后立即生效；原来的配置模式、「高级」页和 `user-overrides.conf` 不再使用，升级时旧内容备份到「旧版自定义配置备份.txt」。见[自定义 mpv.conf](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#自定义-mpvconfwindows-与-mac)。
- **设置菜单：** 左侧菜单分成「播放器设置」和「媒体库设置」两组（Windows、Mac 与 Android；iPad／iPhone 的设置页也一样分组）。
- **海报转场（Windows、Mac 与 Android）：** 点海报后直接飞向详情页，页面按时出现时约 0.6–0.7 秒落地；返回海报墙时不再出现空行。Windows 重启后第一次转场也不用再等着色器编译。Android 10 月 24 日更新的安装包让海报先落地再打开新页面，飞行途中不再卡顿，并换上黑金 Tigerest 图标。
- **弹幕不遮字幕：** 底部弹幕改为滚动显示，画面底部 20% 留给字幕（Windows、Mac、iPad 与 Apple TV）。
- **iPad 与 iPhone：** iPad 版改为 iPhone／iPad 通用包 `universal.ipa`，作为新应用安装（见[安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation#ipad--iphone)）；转屏后画面正确铺满；开着 RIFE 持续掉帧时会提示；海报转场改用桌面流程，约 0.6 秒落地；从屏幕左边缘右滑即可返回上一层。
- **Apple TV：** 返回键先收起控制栏；海报墙可以排序和搜索，并显示观看进度；文字字幕放大约 15%。

## 2.9.3 更新了什么

- **HDR：** Windows 播放 HDR 片源时自动开启系统 HDR 并以 HDR10 输出；Android 在 HDR 屏幕上直接输出 HDR，开始播放时提示 HDR／SDR 输出方式。见[播放与画质](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#hdr-播放)。
- **更新提醒：** 有新版本时每次打开软件弹窗一次，可从 GitHub、夸克网盘或百度网盘获取，或忽略本次更新。见[安装](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation#应用内更新)。
- **Windows 卡死报告：** 播放器卡住或启动超时时自动发送故障报告给服务器管理员，可在客户端设置中关闭。
- **苹果三端（由 2.8.0 直接升级）：** Mac、iPad 与 Apple TV 支持 Jellyfin 并记住连接过的服务器；Mac 与 iPad 在 HDR 屏幕上直接输出 HDR10／杜比视界；Mac 的更新提醒与 Windows 相同。见[服务器与登录](https://github.com/Tigerest/Tigerest-Theater/wiki/Server)和[播放与画质](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#hdr-播放)。
- **iPad 与 Apple TV：** iPad 上 10 位 SDR 片源开启 RIFE 后长时间播放不再持续掉帧，并支持妙控键盘快捷键；iPad 和 Apple TV 戴 AirPods 时多声道音轨都可用空间音频。见 [RIFE 补帧](https://github.com/Tigerest/Tigerest-Theater/wiki/RIFE)。

## 2.9.1 更新了什么（Windows、Android）

- **Jellyfin 默认主题：** 服务器提供的自定义 CSS 默认禁用，按 Jellyfin 默认主题显示；在 Jellyfin「显示」设置里取消勾选「禁用服务器提供的自定义 CSS」即可恢复。
- **详情页与动画：** Jellyfin 手机详情页顶部显示横向背景图；Android 上海报飞行动画不再卡顿；Emby 手机竖屏单集页的顶部图片完整显示，从作品进单集的动画正常落地。
- **细节修复：** 海报圆角外不再露出深色直角，触屏设备上标签栏下方不再出现滚动条；在首页横滑海报不再误切到「我的最爱」标签。

## 2.9.0 更新了什么（Windows、Android）

- **Jellyfin 服务器：** 在「自建服务器」里填写 Jellyfin 地址，用该服务器账号登录。已实测 Jellyfin 10.9.11、10.10.7、10.11.0、10.11.11 与 12.2。见[服务器与登录](https://github.com/Tigerest/Tigerest-Theater/wiki/Server)。
- **服务器列表与「客户端」菜单：** 连接过的自建服务器记在切换服务器页面，点卡片即可切换；顶栏的 MPV 设置和切换服务器合并为「客户端」菜单。
- **Windows 花屏修复：** 首页轮播空闲、窗口被遮挡时偶发的整页花屏和闪屏已修复。
- **首页与媒体库：** 轮播换作品时交叉淡化；进入媒体库时整页飞入。
- **Android 折叠屏：** 在外屏启动后，Jellyfin 媒体库和详情页的布局不再错乱，媒体库滚动更流畅。
- **首页重复作品：** 同一部作品的两个条目合并为一张卡（原定 2.8.1，并入本版）。

苹果三端的 Jellyfin 支持随 2.9.3 发布。

## 2.8.0 更新了什么

- **一起看：** 登录大河服务器后，可以和朋友组一个房间同时观看同一部影片，每个房间最多 4 人。所有成员都可以播放、暂停、拖动和换片，各客户端自动对齐进度。Windows、Mac、Android、iPad 可用，Apple TV 暂不支持。见[一起看](https://github.com/Tigerest/Tigerest-Theater/wiki/Watch-Together)。
- **评论账号自助修改：** 独立评论账号可以在「评论账号」里修改显示昵称和密码；注册和改密码时要再输入一次密码确认。见[公共评论](https://github.com/Tigerest/Tigerest-Theater/wiki/Community)。
- **首页媒体夹：** 「首页 → 首页媒体夹」可以隐藏媒体夹、调整顺序，按服务器和账号保存在本机。见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#首页媒体夹)。
- **播放修复：** 服务器给出的播放地址不带令牌时不再报 401；播放请求 302 跳转到其他主机时不再把令牌带过去。
- **iPad：** 持续补帧更稳定；开启 RIFE 时，一起看不再反复微调倍速打断补帧。
- **苹果三端首页：** 修复同一作品在首页出现两次。

2.6.1 起 Windows 网页界面按屏幕刷新率运行，并新增 iPad 客户端；2.7.0 起首页「继续观看」按观看记录排序，兼容 Emby 4.8–4.10 和 .strm 媒体库，并补充了 Apple TV 首版。完整记录见[更新记录](https://github.com/Tigerest/Tigerest-Theater/blob/main/CHANGELOG.md)。

**已知问题：** 不开补帧、「音画同步模式」用默认的「显示重采样」时，部分 Windows 高刷新率环境下窗口播放可能持续卡顿、增加输出丢帧，而全屏正常。3.5.0 仍未修复；遇到此现象请先使用全屏播放。详见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting)。评论服务已停用旧的专属评论接口，2.9.4 及更早版本中大河用户无法发表或回复评论，升级到 2.9.5 后恢复。

## 各平台功能范围

| 功能 | Windows | Apple Silicon Mac | Android | iPad / iPhone | Apple TV |
| --- | --- | --- | --- | --- | --- |
| Emby／Jellyfin 浏览、MPV 播放、弹幕、公共评论 | 支持 | 支持 | 支持 | 支持 | 支持，原生电视界面；公共评论需已有账号 |
| 首页、海报墙、作品页 | 连接 Emby（3.3.8 起）或 Jellyfin 10.9 及以上版本（3.4.0 起）时由客户端自己画，可换回网页版 | 同 Windows | 3.5.0 起由客户端自己画（Jellyfin 要 10.9 及以上版本），可换回网页版 | 同 Android | 原生电视界面 |
| 跳过片头（连接 Emby 时） | 2.9.5.8 起 | 2.9.5.9 起 | 3.0.0 起 | 3.5.0 起 | 3.5.0 起 |
| HDR 直接输出 | 自动开启系统 HDR，HDR10 输出 | 支持 HDR 的屏幕上输出 | 支持 HDR 的屏幕上输出 | 支持 HDR 的屏幕上输出 | 未专门适配 |
| 一起看 | 支持 | 支持 | 支持 | 支持 | 暂无 |
| 小窗播放（画中画） | 暂无 | 暂无 | 3.2.2 起支持 | 3.2.2 起支持 | 暂无 |
| 画质预设 | 四档桌面预设 | 四档桌面预设 | 使用 Android 可用设置 | 支持 | 原生、轻量增强、完整桌面滤镜 |
| RIFE 补帧 | NVIDIA 可选扩展 | 随包，Core ML / Metal | 暂无 | 随包，1080p 8／10 位 SDR 固定两倍 | 暂无 |
| 下载与离线媒体 | 支持 | 支持 | 暂无 | 支持 | 暂无 |
| 应用内更新 | 下载并安装 | 下载 DMG 后替换应用 | 下载并交给系统安装器 | 只检查和提示 | 暂无 |
| 安装包签名 | 未做 Authenticode 签名 | 临时签名，未公证 | 正式签名 | 未签名，需自行签名 | 未签名，需自行签名 |

具体安装包和验证范围以[对应版本发行页](https://github.com/Tigerest/Tigerest-Theater/releases)为准。遇到问题先看[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting)；想了解实现方式见[技术原理](https://github.com/Tigerest/Tigerest-Theater/wiki/Architecture)。项目与支持入口见[项目主页](https://github.com/Tigerest/Tigerest-Theater)和[作者 B站](https://space.bilibili.com/12562485)。
