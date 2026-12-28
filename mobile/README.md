# 3.5.0 移动端页面

Android、iPhone 和 iPad 共用 `src/ui/native` 中的首页、海报墙、新番时间表、收藏、搜索、作品和单集详情。登录、路由、设置及网页对话框继续由服务器网页和现有插件处理。各端播放器仍负责解码、字幕、弹幕、画中画与播放控制。Apple TV 使用独立的 SwiftUI 工程，和 iPhone、iPad 共用 AppleCore 的片头判断。

## 接入与回退

- Android 的 `QuickPages` 把 QtQuickView 放在 WebView 上方。iOS 的 `QuickPageHost` 把 Qt 子窗口放在透明的 WKWebView 后方。只有当前服务器的主文档能连接。
- Android 上 Qt 画在纹理里，系统不会替它对齐屏幕刷新。`FramePacer` 让它每次刷新只画一帧，等窗口取走上一帧后再开始。Qt 自带的高分屏缩放已关闭，像素换算只在 `MobileStage.qml` 里做一次。
- `native/mobilePages.js` 负责传递网页模型和 QML 命令。每次握手都带文档标识，握手成功后用会话编号过滤过期消息。大媒体库按顺序分块传输。
- `MobileStage.qml` 在播放期间暂停页面。返回时依次退出菜单、筛选、文件预览和当前目录。其他原生子页调用与工具栏相同的路由返回，首页交还系统处理。页面重载、切换服务器和注销会清空旧状态。
- 关闭客户端设置中的「原生页面」即可恢复网页浏览。播放时改动会等到退出播放后再重载。Qt 不可用或握手超时也会保留网页。

## 海报墙和时间表

- 重新进墙时等待本次排序数据再显示缓存海报。从详情返回或收到服务器恢复通知时直接恢复已有选框和滚动位置。
- iPhone 和 iPad 使用安全区内的逻辑点尺寸。手机横屏将搜索移到标题旁，保留筛选按钮。iPad 分屏随窗口宽度切换侧栏和紧凑模式。
- 所有媒体库共用 `WallPage`、`PosterField` 和列表视图。电影、剧集使用原有索引。家庭视频、相册、音乐、混合库和其他未索引内容由 `LibraryPage` 通过 `wall.browse` 每次请求 60 项。搜索与收藏也使用这套视图。
- 默认按目录显示。搜索名称和筛选媒体类型可递归查找。未提供的评分、季度和筛选计数不显示。可以逐级打开文件夹、查看照片、播放视频和音频，其他文件只展示文件信息。缺少封面时使用类型图标。
- 新番时间表在手机宽度下保留并排日期列。左右划动后按整列吸附，末尾保留完整的最后几列，纵向滚动位置不随横划改变。

## 构建与验证

[Android 构建与模拟器测试](../android/README.md) · [iOS 和 iPadOS 构建与验收](../docs/apple/INSTALL.md) · [Apple TV 构建与遥控器测试](../apple/TV/README.md)

在仓库根目录运行以下命令可检查网页消息、模型及 Apple 的资源清单。

```sh
node --test tests/test_anime_index.js tests/test_mobile_pages.js tests/test_native_pages.js tests/test_home_model.js tests/test_wall_model.js tests/test_work_model.js tests/test_jellyfin_pages.js tests/test_jellyfin_compat.js tests/test_native_settings_registration.js tests/test_server_onboarding.js tests/test_player_lifecycle.js apple/Tests/bridge.test.cjs android/tests/test_android_bridge.cjs
python -m unittest discover -s apple/Tests -p test_native_pages.py
python -m unittest discover -s apple/Tests -p test_quality_resources.py
```

用 Qt 6.9.3 桌面开发包和 C++20 编译器可独立加载共享 QML。需要同版 Qt Gui 私有头文件、Quick Templates 和 Qt Test。将 `CMAKE_PREFIX_PATH` 指向 Qt 安装目录，再运行以下命令。

```sh
cmake -S mobile -B build-mobile -G Ninja -DCMAKE_BUILD_TYPE=Release -DTIGEREST_MOBILE_TESTS=ON
cmake --build build-mobile
```

在 Windows 上先阅读 [Windows 测试说明](../dev/windows/TESTING.md)。在同一 PowerShell 会话里完成运行库检查后再启动测试，`-BuildDirectory` 指向已备好运行库的桌面构建目录。

```powershell
$ErrorActionPreference = 'Stop'
Get-Content dev/windows/TESTING.md
. ./dev/windows/Enter-TestEnvironment.ps1 -BuildDirectory ./build
$env:QML_IMPORT_PATH = "$taskQt/qml"
ctest --test-dir build-mobile --output-on-failure
```

## 设备验收

| 操作 | 预期 |
| --- | --- |
| 同一测试库分别进入首页、媒体库、时间表和详情 | 海报、文字和按钮完整，窄屏用底栏，宽屏用顶栏 |
| 轻点未选中的媒体库、海报、列表行、放送卡或剧集 | 只移动选框并显示预览。再点同一项进入，原本已选中时点一次即可进入 |
| 时间表在两列宽度横划，切到周末，竖滑后再横划 | 日期标题、卡片、今天的高亮同时跟手，停在完整两列，周末显示周六和周日 |
| 目录库内切换海报、列表、排序、筛选，查看第 60 项之后的照片并返回 | 保留查询、选框和所在位置，不打开服务器的旧媒体库网页 |
| 首页进入收藏，再进作品详情后按系统返回 | 回到收藏，选框仍在原作品上 |
| 手指在卡片上滑动后松开 | 页面滚动，不打开详情或菜单 |
| Android 折叠屏反复开合，或连接投屏后再旋转 | 页面大小和点按位置都不变，窄屏首页末尾的河岸图停在底栏上方 |
| 在 120Hz 屏幕上拖动和快速滑动首页、海报墙 | 画面逐帧移动，不跳帧也不重复 |
| 冷启动恢复账号后长按媒体库，再选择「更换封面」 | 长按只显示菜单。明确选择后打开该库的编辑器，取消后回到首页 |
| 交替使用触屏与外接鼠标 | 触屏先选中，鼠标单击直接进入，右键菜单可用 |
| 切换「没看过的高分」等海报墙筛选项 | 高光滑动、淡入时两端与中间颜色均匀 |
| 长按海报、返回、再轻点海报 | 关闭菜单后停在原位置，轻点进入详情 |
| 打开设置、搜索或收藏后返回 | 触摸只交给当前可见的层 |
| 连续两次播放并退出、切集、进入和退出小窗 | 播放时没有浏览层遮挡，退出后能继续操作原页面 |
| 横竖屏切换、iPad 分屏及合并 | 安全区、点击位置和菜单范围正确 |
| 退出账号、切服、同地址刷新 | 没有上一位用户的海报、菜单或延迟回调 |
| Emby 提供片头标记的剧集 | 验证账户配置、权限、手动跳过、自动跳过和拖动后的状态 |
| Apple TV 切音轨、调倍速与音画偏移、跳章节、同季连播 | 焦点可达，播放状态正确，连播默认关闭，季末自动结束 |

共享测试可以验证消息顺序和 QML 布局。GPU 绘制、系统手势、播放器及真实服务器权限还需要分别在设备和测试服务器上验证。
