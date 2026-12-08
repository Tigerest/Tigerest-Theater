# 常见问题

## 客户端自带影片或服务器账号吗？

不包含。你需要已有的 Emby 地址和访问权限。大河入口的开通说明见[作者 B站主页](https://space.bilibili.com/12562485)；自己的服务器使用自己的账号。

## 自建 Emby 可以使用吗？

可以浏览和播放自己的媒体库，也可以使用弹幕。2.6.0 起可通过独立评论账号加入公共讨论；查看和发送评论都要求评论登录有效。「一起看」目前只在大河服务器上提供。

## 为什么以前用中文搜片，不从片名开头打就搜不到？

搜索交给的是 Emby 自己的搜索，它只从片名的第一个字找起，不认拼音，繁体和简体也当成不同的字：搜「巨人」找不到《进击的巨人》，搜「长安」找不到《長安十二時辰》。3.2.0 起连接 Emby 时，客户端自己记一份片库里的片名，片名中间的字、拼音和首字母、繁简和日文汉字、读音相同的字都能搜到，界面仍是 Emby 自己的搜索页。Jellyfin 自己的搜索已经能搜到片名中间的字，客户端不介入。见[媒体库搜索](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback#媒体库搜索连接-emby-时320-起)。

## 为什么已经登录 Emby，还要登录评论？

自建 Emby 的账号由自己的服务器管理，公共讨论使用独立身份。这样无需把外服的 Emby 登录凭据交给中央评论服务。大河用户使用已验证的服务器身份自动登录，无需单独注册。

## 公共评论账号能帮我获得大河播放权限吗？

不能。公共评论、媒体访问和共享弹幕写入分别按服务权限处理。公共讨论中看到另一位用户的作品消息，也不代表可以播放其服务器上的视频。

## 为什么没有公共／本服评论切换？

详情页统一显示「评论区」，自动按当前服务器选择入口。可靠 TMDB 和播出季集关联同一公共话题；大河同时保留原有讨论、旧回复和管理工具。消息跳转会打开对应讨论，无需手动选频道。私人报错不会被公开到公共评论。

## 为什么某部作品不能开公共评论？

需要可靠的作品编号；单集还要有明确播出集序。缺少 TMDB、未知集序、DVD 或合并集、身份冲突都可能阻止关联。大河会继续使用原有作品讨论；自建用户请检查 Emby 元数据。

## 密码到底至少 8 位还是 12 位？

新服务公布 8–128 个字符，旧服务没有新策略时客户端保持 12–128。以注册／改密输入框旁的范围为准，已有账号登录使用原密码。这不会改变 Emby 自己的密码要求。

## 忘记独立评论密码怎么办？

当前客户端提供登录后填写旧密码再修改新密码，没有自助“忘记密码”入口。可向评论服务维护者咨询处理方式；不要把密码或访问令牌发到公开 Issue。

## 怎样更换评论头像？

修改当前 Emby 账号的本人头像，再发表主评论或回复。大河由服务端同步，自建用户由客户端按需同步。评论成功但头像失败时点「重试头像同步」，详见[头像教程](https://github.com/Tigerest/Tigerest-Theater/wiki/Community)。

## 每次评论都会重新上传头像吗？

每次发言会检查当前来源头像；图片未变化时无需重新上传。明确删除源头像才清除旧图，网络或解码失败会保留原图。

## 我需要配置共享弹幕管理员令牌吗？

普通大河用户不需要。登录大河 Emby 后，手动选择正确作品与集数即可使用当前会话保存。读取共享匹配仍可匿名；自建 Emby 和独立评论账号不提供大河映射写入权限。

## 弹幕出现“绑定未保存”，要重新播放吗？

这表示本次弹幕已加载，但共享保存没有成功。先看当前集是否对应，再按提示检查登录或网络。详情见[共享校准](https://github.com/Tigerest/Tigerest-Theater/wiki/Danmaku)。

## 升级后音量还是 0，修复没生效吗？

新版首次默认 100。旧版遗留的 0 会在新音量记录首次初始化时恢复为 100，旧版非零音量继续保留；之后手动设为 0 会正常记住。如果已安装早期预览，请换用包含此迁移修复的预览包。

## 安装客户端后还需要安装 MPV 吗？

基础包已经包含 MPV。Windows RIFE 的大型组件按需另装扩展；Mac 和 iPad 的 RIFE 模型随包提供。需要自定义 mpv 配置时，在「设置 → MPV 画质与插件」的编辑器里修改客户端自己的 mpv.conf；客户端不读取系统里的 mpv 配置。

## RIFE 和画质预设、显示器高刷是一回事吗？

RIFE 生成中间帧；画质预设处理缩放、边缘和色彩等画面效果；显示器刷新率是显示设备的能力。三者会共同影响体验，开启最高档不保证更流畅。先从低目标和较轻模型开始。

## 各平台的功能完全一样吗？

浏览、播放、评论和弹幕为共同能力。主要区别：

- **RIFE：** Windows 使用 NVIDIA 可选扩展；Mac 和 iPad 随包提供，格式范围不同；Android 和 Apple TV 暂无。
- **一起看：** Windows、Mac、Android、iPad／iPhone 可用，Apple TV 暂不支持。
- **离线下载：** Windows、Mac、iPad／iPhone 可用；Android 和 Apple TV 暂无。
- **界面：** Windows、Mac、Android、iPad／iPhone 使用服务器的 Emby／Jellyfin 网页界面加原生播放器；Apple TV 是独立的原生电视界面，没有「播放器设置」「媒体库设置」页面。
- **HDR：** Windows 自动开启系统 HDR；Android、Mac 和 iPad 在支持 HDR 的屏幕上直接输出；Apple TV 未专门适配。
- **小窗播放（画中画）：** Android、iPhone／iPad 3.2.2 起可用，见[播放与设置](https://github.com/Tigerest/Tigerest-Theater/wiki/Playback)。没有小窗时切到后台，iPhone／iPad 只留声音，Android 暂停。
- 正式 Mac 附件只提供 Apple Silicon。

完整对照见[教程首页](https://github.com/Tigerest/Tigerest-Theater/wiki/Home#各平台功能范围)，实现方式见[技术原理](https://github.com/Tigerest/Tigerest-Theater/wiki/Architecture)。

## 一起看可以和自建服务器的朋友一起用吗？

暂时不行。一起看只在大河服务器上提供，房间里每个人都要用自己的大河 Emby 账号登录，并且有权限播放房间里的影片。视频由每个人各自从 Emby 播放，一起看服务只同步进度，不转发视频。见[一起看](https://github.com/Tigerest/Tigerest-Theater/wiki/Watch-Together)。

## iPad、iPhone 和 Apple TV 为什么要自己签名？

发行页的 IPA 不含作者的签名、证书或设备名单，不是 App Store 或 TestFlight 安装包。需要用自己的 Apple 身份签名后才能装到自己的设备上；免费账号的签名有有效期，到期后需要重新签名。见[安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation#ipad--iphone)。

## 便携版更新最需要保留什么？

保留并备份 `data`，新版程序完整解压。它包含当前客户端配置档和相关数据，不能只替换一个 EXE。见[安装与更新](https://github.com/Tigerest/Tigerest-Theater/wiki/Installation)。

## 报错附日志会公开我的记录吗？

应用内问题上报的附件按权限仅供报错本人和后台所有者读取，默认保存 30 天；提交前可取消附带日志。公开 GitHub Issue 是另一个渠道，上传内容前仍要检查隐私。

## 我应该在哪里反馈？

大河具体影片或字幕问题用详情页「上报问题」；客户端问题到[GitHub Issues](https://github.com/Tigerest/Tigerest-Theater/issues)。请提供版本、系统、复现步骤和脱敏错误信息，见[故障排查](https://github.com/Tigerest/Tigerest-Theater/wiki/Troubleshooting)。
