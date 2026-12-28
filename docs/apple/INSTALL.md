# iPad / iPhone 安装与构建

3.5.0 的系统要求为 iPadOS / iOS 26 及以后版本。发行附件 [`TigerestTheater-3.5.0-universal.ipa`](https://github.com/Tigerest/Tigerest-Theater/releases/download/v3.5.0/TigerestTheater-3.5.0-universal.ipa) 是 iPad 与 iPhone 通用的完整设备版应用，但**未签名，必须先用自己的 Apple 身份重签名才能安装**。它不含作者的个人开发签名、设备名单、证书或账号。不是 App Store 或 TestFlight 安装包，也不能直接在“文件”中点开安装。

已有侧载签名工具的用户，可以导入 IPA 并使用自己的账号签名。免费账号的签名有有效期，需要按 Apple 的规则续签。覆盖更新时保持原来的应用标识与签名身份；不要先卸载应用，以免丢失配置和离线媒体。

2.9.4 起应用标识改为 `top.tigerest.theater.universal`，安装包改名为 `universal.ipa`。系统会把它当成新应用：不会覆盖 2.9.3 及更早的 iPad 版，登录、服务器列表、设置和离线媒体不会迁移，需要重新登录；确认新版正常后可以手动删除旧版。

2.9.5 到 3.5.0 沿用同一个应用标识，可以覆盖 2.9.4 及以后的版本安装。大河专属服务器的公网连接从 2.9.5 起改用加密连接，升级后第一次连接需要重新登录一次 Emby，服务器列表、设置和离线媒体保留。

## 使用 Mac 与 Xcode 27

从源码构建可以直接使用 Xcode 的 Personal Team。首次需准备固定的 MPVKit 与 RIFE 依赖，详见[移植验证与构建记录](2026-10-14-ipad-feedback-verification.md)中的“构建与复现”。未准备 RIFE 依赖时仍可构建基础播放器，但不会提供补帧选项。

1. 选择 Xcode 27，按下文准备 Qt for iOS 并生成工程。
2. 打开 `apple/TigerestTheater.xcodeproj`，选择 TigerestTheater → Signing & Capabilities → Team，选自己的 Personal Team。
3. 选择已配对的 iPad 或 iPhone；首次配对、开发者模式及设备信任需在设备上确认。
4. 点击运行。后续可以通过已配对的无线设备连接覆盖安装；可用性取决于设备与 Mac 的连接状态。

账户和密码在 Xcode／设备上自行输入，不需要写进源码。个人签名配置保持本地，不提交或附加到发行包。

### 3.5.0 的 Qt Quick 页面

iPhone 和 iPad 共用一个目标。请在 Mac 准备 Xcode 27、Python 3.9 以上、CMake 3.22 以上、Qt 6.9.3 静态 iOS 工具包和同版本 macOS 工具。Qt 需要包含 Quick、Quick Templates、QmlModels、QmlWorkerScript 和 Gui 的私有头文件。第一次构建还需要 SwiftPM 能解析固定版本的 MPVKit 及其二进制依赖。

在仓库或已解压的源码包根目录运行以下命令，按实际情况修改 Qt 路径。第一条构建命令默认生成无签名的真机调试版。

```sh
export QT_IOS_ROOT="$HOME/Qt/6.9.3/ios"
python3 apple/tools/build.py
```

如要在 Xcode 里选择签名和设备，运行 `python3 apple/tools/generate_project.py`，再打开 `apple/TigerestTheater.xcodeproj`。生成器会先用 [Qt 的 iOS 工具链](https://doc.qt.io/qt-6/ios.html) 编译 `TigerestPages.framework`，再写入应用和 UI 测试目标。也可用 `--qt-ios` 直接传入工具包路径。基础构建不含需要另外准备的插帧与画中画依赖。

模拟器用 `python3 apple/tools/build.py --simulator`。生成器会根据 Qt 库选择模拟器架构，必要时可指定 `--simulator-arch arm64` 或 `--simulator-arch x86_64`。在真机和模拟器间切换，或修改 QML、C++、资源和共享脚本后，重新运行相应命令。

默认构建必须包含原生页面。未提供 Qt 路径时，生成器只接受与当前 SDK、架构和源文件匹配的已有框架。缺失或过期会停止生成。仅调试网页时可显式传入 `--web-only`。正式通用 IPA 校验要求 Qt 框架和网页桥接资源完整。

SwiftUI 管理生命周期，[Qt 子窗口](https://doc.qt.io/qt-6/mixing-qt-with-other-ui-toolkits.html) 使用当前窗口的安全区域和逻辑点尺寸。原生搜索框弹出停靠键盘时，页面缩小到键盘上沿。网页弹窗使用 WKWebView 接收输入，播放期间暂停原生页面。播放器继续使用原有的 Metal 视图。

用隔离测试配置及至少 12 秒的本地 MP4 启动 `python3 apple/tools/fixture_server.py --media <文件>`。在真机或模拟器运行 `TigerestUITests/WebHostTests/testQuickLibraryPlaybackAndIntroSkip`，检查原生首页、手动和自动跳过片头、退出播放、横竖屏、切回前台及左边缘返回。测试直接提供片头标记。另需在 iPad 分屏拖动分隔线，检查海报选框、时间表列对齐、停靠或浮动键盘及手势。连接实际服务器后再确认片头权限、进度上报和切服、注销后的内容清理。

## 播放与更新

首页、海报墙和作品页由客户端自己画（3.5.0 起），在「设置 → 客户端 → 媒体库」里关掉「原生页面」可以用回网页。播放器支持定位、音量、亮度、长按倍速、锁定、季集选择和跳过片头（3.5.0 起，连接 Emby 时）；视频播放时隐藏系统状态栏。客户端主设置中提供画质预设与 RIFE。RIFE 默认关闭，当前为1920×1080、BT.709 SDR、23–30 fps输入和固定两倍输出；不支持的输入保留原帧。

应用内可以检查新版本、阅读说明和跳过版本。免费开发签名安装不提供应用内自动替换，更新需重新签名或通过 Xcode 覆盖安装。

## 生成无签名发行 IPA

先生成普通工程，以 Release、`generic/platform=iOS`、`CODE_SIGNING_ALLOWED=NO` 构建，再执行：

```sh
python3 apple/tools/package_ipa.py --app /path/to/Release-iphoneos/TigerestTheater.app --output /path/to/release
```

打包器只修改临时副本，验证设备架构、系统版本、普通入口、Web资源和RIFE模型，移除签名与描述文件，拒绝私钥和个人构建配置。输出校验报告明确区分包检查与真机播放测试。
