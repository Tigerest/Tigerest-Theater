# iPhone / iPad 小窗播放（画中画）实施计划（2026-12-07，目标 3.2.2）

来源：[#46](https://github.com/Tigerest/Tigerest-Theater/issues/46)。状态：只有方案，代码一行没写。Swift 部分要在 Mac 上编译，画中画要在真机上试（模拟器不算数）。

## 一、要做成什么

1. 播放器控制栏有「小窗」按钮，点了把视频缩成系统悬浮小窗。
2. 正在播放时上滑回桌面或切到别的应用，自动进小窗。设置里有开关。
3. 小窗里能播放／暂停、快进／快退、回到全屏。

第一版不做：弹幕进小窗（弹幕是盖在视频上的另一层界面，见 `PlayerView.swift` 的 `DanmakuOverlay`），小窗播放时在应用里继续逛媒体库，Apple TV。

## 二、现状和难点

- 画面由 mpv 的 `gpu-next`（MoltenVK）画到 `MetalSurface` 的 `CAMetalLayer`（`MPVEngine.swift`）。系统画中画不接受这种图层，只接受 `AVPlayerLayer` 或 `AVSampleBufferDisplayLayer`。
- 应用进后台后不能提交 GPU 命令，所以小窗期间不能再走 Metal 输出，着色器、RIFE 也跑不了。
- 现在一进后台就设 `vid=no`，只留声音（`PlaybackController.applicationBackgrounded`）。原因写在那里的注释里：VideoToolbox 会话在后台失效，mpv 会整片退回软解。小窗要绕开这段，又不能让老问题回来。
- `Info.plist` 已经有后台模式 `audio`，画中画用的就是它，不用加权限。最低系统是 iOS 26，画中画接口全部可用。

## 三、做法

平时播放不变，仍是 `gpu-next`。进小窗时把 mpv 的视频输出换成一个往 `AVSampleBufferDisplayLayer` 送帧的输出，出小窗再换回来。

**为什么能换：** mpv 的 `vo` 选项带 `UPDATE_VO`，播放中改它会关掉旧输出、重建视频链，再在原位置精确定位一次（钉住的版本 `41f6a645`，`player/command.c` 第 7952 行起）。`wid` 也带这个标记，先后改两个会重建两次，所以显示图层的地址不走 `wid`，用新输出自己的选项传。

**新输出从哪来：** 上游 mpv 没有。现成的实现有三份，都是公开代码：

| 来源 | 内容 | 字幕怎么进画面 |
| --- | --- | --- |
| [streamyfin/MPVKit](https://github.com/streamyfin/MPVKit) 的 `0004-avfoundation-video-output.patch`（LGPL 2.1+） | 完整的 `vo_avfoundation`，硬解帧零拷贝送显，支持 P010 | Core Image 合成，用 GPU |
| [Drvolks/MPVKit](https://github.com/Drvolks/MPVKit) 的 `vo_pixelbuffer` 和 `0008` 补丁 | 把帧用回调交给 Swift | mpv 自己的 `mp_draw_sub` 画，用 CPU |
| [lumtub #161](https://github.com/0x696c757a696f/lumtub/pull/161) | 把第一份移到 mpv 0.41，加了画中画控制的 Swift 代码 | 同第一份。作者写明没在真机上试过 |

以第一份为底，保留版权声明和来源。字幕合成按第四节探针 3 的结果选。

**怎么编进来：** 先用项目现有的办法。`prepare_native_filters.py` 把改过的 `filters/user_filters.c` 编进应用，链接时盖过静态库里的那份。对 `video/out/vo.c` 做同样的事：驱动列表里加上新输出，连同 `vo_avfoundation.m` 一起编进应用。前提是复制的 `vo.c` 导出的符号和库里那份一致，`config.h` 里影响驱动列表的 `HAVE_*` 也一致，否则会重复定义或少掉输出。走不通再按 lumtub 的 `build_libmpv.sh` 重编 libmpv。

## 四、先做探针

放在 `apple/Probes`，真机上跑，四个问题都有答案再写正式代码：

1. `vo.c` 的覆盖链接能不能成。平时的 `gpu-next` 播放、HDR、RIFE、系统补帧都不能变。
2. 播放中从 `gpu-next` 换到新输出再换回来：各花多久，声音断不断，换回来画面尺寸对不对（`outputMismatched` 那段处理的老问题）。
3. 小窗开着、应用在后台时：
   - VideoToolbox 能不能继续硬解。进后台的瞬间会话可能失效，`allowDecoderRestart` 已有放宽软解回退的办法，可以照用。
   - Core Image 合成字幕会不会因为后台不许用 GPU 而黑屏。会的话改用 `mp_draw_sub`，只在有字幕时拷贝帧。
   - HDR 片源（P010，带 PQ／HLG 标记）颜色对不对。
4. 自动进小窗。系统要求离开应用的那一刻，画中画用的图层正在应用里显示内容（`canStartPictureInPictureAutomaticallyFromInline`），而平时显示的是 Metal 图层。依次试：
   - a. 收到 `willResignActive` 时换输出并调用 `startPictureInPicture()`。最省事，系统可能不允许，或来不及出第一帧。
   - b. 开关打开且正在播放时，一直给垫在 Metal 图层下面的显示图层送同一批硬解帧。零拷贝，被盖住不参与合成。量 1080p 和 4K 各播 30 分钟多耗多少电。
   - c. 两种都不行：先只做按钮，自动进小窗留到以后，回复里说明原因。

## 五、正式代码

- **`MPVEngine.swift`**：`enterPictureInPicture(layer:)` / `leavePictureInPicture()`。进：去掉 RIFE 和系统补帧滤镜，换 `vo`；出：换回 `gpu-next`，按设置恢复滤镜和画质档位。
- **新文件 `PictureInPicture.swift`**：持有显示图层和 `AVPictureInPictureController`（`ContentSource(sampleBufferDisplayLayer:playbackDelegate:)`）。图层的 `controlTimebase` 跟 `time-pos`、`speed`、暂停状态走，小窗的进度条靠它。暂停、时长、倍速变化时调用 `invalidatePlaybackState()`。
- **小窗按钮**：播放／暂停、快进／快退全部走 `PlaybackController.dispatch`，这样进度上报、一起看同步和控制栏操作完全一样。
- **进后台**：小窗开着时不设 `vid=no`。小窗在后台被关掉（点 ×）就暂停，并补做 `vid=no`。没开小窗的行为不变。
- **回到全屏**：`restoreUserInterface…` 里先换回 `gpu-next`，等新输出有画面再调完成回调，免得闪黑。
- **播完、切集、退出播放、出错**：先关小窗再动引擎。自动连播下一集时小窗要保留，因为每次 `load` 都新建 `MPVEngine`，显示图层和控制器必须放在引擎外面，新引擎直接用新输出启动。
- **`PlayerView.swift`**：顶栏锁定按钮旁边加「小窗」（`pip.enter`），设备不支持、锁定中、放音乐时不显示。小窗开着时，播放器里显示「正在小窗播放」和返回按钮。
- **设置**：`settings_description.json` 的 `video` 组加 `autoPictureInPicture`「离开应用时自动小窗播放」，只在 `SettingsStore.swift` 的支持列表里放开。桌面和 Android 不显示，它们各有自己的支持判断，改完跑 `tests/test_settings_ui.cjs`。默认值：探针 4b 量出的耗电可以忽略就默认开，否则默认关。

## 六、验收

真机 iPhone 和 iPad 各一遍，记下系统版本：

- 按钮进小窗、回全屏，各 10 次：位置不跳，声音不断超过 0.3 秒，画面尺寸对。
- 播放中上滑回桌面自动进小窗；开关关掉后只留声音，和 3.2.1 一样。
- 小窗里暂停、继续、快退、快进，服务器上的进度跟着变。
- 锁屏再解锁、来电打断、拔耳机。
- SRT、ASS、图形字幕各一个片源，小窗里看得到字幕。
- SDR 1080p、HDR10 4K、杜比视界各一个片源，回全屏后仍是硬解（`hwdec-current`），HDR 提示和补帧恢复。
- 自动播放下一集时小窗不断。
- 没进过小窗的普通播放，帧率、丢帧和 3.2.1 对比没有变差。

做完更新 `docs/wiki/Playback.md`、`docs/wiki/Architecture.md`（现在写着切到后台、不提供画中画的是 Android 一段，iOS 另起一条）和 README 的功能表。
