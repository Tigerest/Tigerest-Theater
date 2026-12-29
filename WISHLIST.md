# 愿望单

自己备忘：以后想改、想加的点先记在这里，免得忘了。

**状态说明：** 💭 想法　🔍 调研中　🚧 正在做　✅ 已发布（移到页底「已实现」）

最近核对：2026-12-29，对照到 3.5.0。

## 播放与画质

| 状态 | 想法 | 平台 | 备注 |
| --- | --- | --- | --- |
| 🔍 | 修复高刷新率屏幕上窗口播放卡顿、输出丢帧 | Windows | 3.5.0 仍是已知问题，全屏正常；开 RIFE 补帧时不受影响。底层原因还没查清 |
| 💭 | 开始播放时提示动态范围（HDR／杜比视界） | Windows | Mac、iPad、Android 2.9.3 起已有。代码是共用的，只是在 Windows 上没启用；专业模式的「色彩」一行能看 HDR10 和 HLG，看不出杜比视界 |
| 💭 | 补帧达到实时：4K 片源、4K60→120、1080p→240 | Windows | 3.3.5 在 RTX 4090 上实测，4K 片源只有约 0.23–0.39 倍速，NVIDIA VFG 也跟不上；1080p→240 从 10 月起没重测 |
| 💭 | 「播放时自动全屏」开关 | Mac | [#58](https://github.com/Tigerest/Tigerest-Theater/issues/58)，Windows 3.5.0 起已有 |
| 💭 | 本地路径映射：直接播放挂载硬盘里的文件，照常回传进度 | Windows、Mac | [#59](https://github.com/Tigerest/Tigerest-Theater/issues/59)；要先处理硬盘休眠、断开和文件不一致 |
| 💭 | 本地视频记住看到哪里 | Windows、Mac | 3.4.0 已经能把视频拖进窗口播放，还不记进度 |
| 💭 | 小窗播放：默认自动进入，支持杜比视界 Profile 5 | iPhone、iPad | [#46](https://github.com/Tigerest/Tigerest-Theater/issues/46)，小窗 3.2.2 已发布。自动进入默认关着，要先测耗电 |
| 💭 | HDR 输出 | Apple TV | Mac 和 iPad 2.9.3 起已有，Apple TV 还没有适配 |

## 音频

| 状态 | 想法 | 平台 | 备注 |
| --- | --- | --- | --- |
| 💭 | 杜比全景声：流媒体版（DD+ Atmos） | Apple TV | Mac、iPhone、iPad 3.5.0 起已有。Apple TV 要先接功放试听 |
| 💭 | 杜比全景声：蓝光版（TrueHD Atmos） | Mac、iPhone、iPad、Apple TV | 苹果系统不能解，仍按 7.1 播放。自己解对象音频牵涉杜比授权；Mac 接 HDMI 功放也许可以直通 |
| 🔍 | 修复闲置很久后第一次放片时，开头声音断一下 | Mac | 约 0.04 到 0.3 秒，自己恢复。3.5.0 测试中遇到过两次，原因还没查清 |

## 字幕与弹幕

| 状态 | 想法 | 平台 | 备注 |
| --- | --- | --- | --- |
|  |  |  |  |

## 界面

| 状态 | 想法 | 平台 | 备注 |
| --- | --- | --- | --- |
| 🚧 | 所有页面都换成原生界面 | Windows、Mac、Android、iPhone、iPad | 4.0.0 的目标。3.5.0 起，首页、海报墙、时间表、作品页、收藏和搜索都是原生的；登录、评论、直播和设置还是网页 |
| 🔍 | 修复换页后几秒里鼠标指针走走停停 | Windows | [#55](https://github.com/Tigerest/Tigerest-Theater/issues/55)，高刷新率屏幕、窗口模式。3.5.0 还没解决；3.4.0 留了临时开关，等反馈者对比 |
| 💭 | 首页和作品页也能换回服务器自己的界面，只用这里的播放器 | 全平台（Apple TV 除外） | [#51](https://github.com/Tigerest/Tigerest-Theater/issues/51)，媒体库已经可以换回 |
| 💭 | 全局搜索也认别名（搜「海贼王」找到《航海王》） | 全平台（Apple TV 除外） | 海报墙里已经能搜 |
| 💭 | 新番时间表里给片库没有的番点「想看」，汇总给管理员 | 全平台，大河服务器 | 需要社区服务支持 |

## 一起看

| 状态 | 想法 | 平台 | 备注 |
| --- | --- | --- | --- |
| 💭 | Apple TV 支持一起看 | Apple TV | 房间服务还不接受 Apple TV；现有的一起看是网页脚本，要用原生代码重写 |
| 💭 | 全房间倍速播放 | 全平台 | 协议已预留 `rate` 字段，客户端和房间服务都要改；不是 1 倍速时补帧会停 |
| 🔍 | 真实多设备验证 | Windows、Mac、iPhone、iPad、Android | 有记录的真实测试只有同一台 Windows 电脑开两个客户端（2.8.0），之后的修复都没有在真房间里专门试过 |

## 服务器兼容

| 状态 | 想法 | 平台 | 备注 |
| --- | --- | --- | --- |
| 💭 | 连接 Jellyfin 时也能跳过片头 | 全平台 | [#39](https://github.com/Tigerest/Tigerest-Theater/issues/39)，连接 Emby 时已有 |
| 💭 | 连接 Jellyfin 时补齐播放器 | Windows、Mac | 选集页的剧照和简介、下一集页、进度条预览图、特别篇顺序。连接 Emby 时 3.3.7 起已有 |

## 安装与分发

| 状态 | 想法 | 平台 | 备注 |
| --- | --- | --- | --- |
| 🚧 | 通过 TestFlight 安装，不用自己签名 | iPhone、iPad、Apple TV | 3.5.0 已经上传，还没有对外的安装入口 |
| 💭 | Mac 经过 Apple 公证 | Mac | 目前为 ad-hoc 签名。付费开发者账号已经有了，还缺 Developer ID 证书和公证步骤 |
| 💭 | Windows 安装包 Authenticode 签名 | Windows | 减少系统拦截提示；要先有代码签名证书 |

## 其他想法

| 状态 | 想法 | 平台 | 备注 |
| --- | --- | --- | --- |
|  |  |  |  |

## 已实现

完成的条目移到这里，并注明发布版本。

| 想法 | 版本 |
| --- | --- |
| 杜比全景声：流媒体版（DD+ Atmos），Mac、iPhone、iPad | 3.5.0 |
| 画质预设「原片（不加滤镜）」，Windows、Mac（[#58](https://github.com/Tigerest/Tigerest-Theater/issues/58)） | 3.5.0 |
| 「播放时自动全屏」开关，Windows（[#58](https://github.com/Tigerest/Tigerest-Theater/issues/58)） | 3.5.0 |
| 「打开字体目录」按钮，Windows、Mac（[#59](https://github.com/Tigerest/Tigerest-Theater/issues/59)） | 3.5.0 |
| XML、JSON 弹幕文件直接拖进画面，Windows、Mac（[#59](https://github.com/Tigerest/Tigerest-Theater/issues/59)） | 3.5.0 |
| 修复插拔耳机等声音设备时客户端崩溃，Mac | 3.5.0 |
| Mac、iPad、Apple TV 连接 Jellyfin | 2.9.3 |
