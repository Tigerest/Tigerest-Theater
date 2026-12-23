# 3.3.8 原生页面：首页、海报墙、作品详情、单集详情（设计，2026-12-23）

状态：设计稿，正在实现。这是 4.0.0「全部改用 Qt Quick」的第一步（路线图 `docs/superpowers/plans/2026-12-23-qt-quick-4.0.0.md`）。

现状的细节不在这里重复，见 `D:/CodexDeps/release-3.3.8/notes/`：`home.md`、`wall.md`、`detail.md`、`bridge.md`、`shell.md`、`motion.md`、`render.md`。这份文档只写**决定**；和笔记冲突时以这里为准。

## 一、用户要什么

原话：「先把PC的首页、海报墙、作品详情、单集详情都先做成qt quick，海报墙改成批量绘制，加上刚才测试的时候那些重排序之类的动画，我感觉看着效果很好，其他页面以及其他动画也都可以同样优化一下，让整个UI都跟生动一点」。一直有效的要求：**原本的功能都不能减少**。

- 这一版只有电脑（Windows、Mac；Linux 能编译、能退回网页）。手机、iPad、Apple TV 不变：它们也加载 `native/*.js`，每处改动都要用「有没有原生页面」隔开。
- 只在 **Emby** 上启用。Jellyfin 没有 `itemshow`、没有海报墙和今日放送，这一版继续用网页。

## 二、总的分工

```
Emby 网页（继续运行，看不见）             C++                         QML（z 150，盖在网页上）
登录、会话、路由、播放队列、进度上报   ←→  NativePages（桥）      ←→  NativeStage
homeModel / wallModel / workModel        NativePagesHost              首页 · 海报墙 · 时间表 · 作品 · 单集
（数据、规则、文字，全部是现成的代码）     图片库、批量绘制的画布         （排版、绘制、动画、键盘鼠标）
```

1. **网页是唯一的主人。** 登录、路由、播放、已看／收藏、设置都还走网页里现成的调用。原生页面不直接连服务器取数据，只取图片。
2. **规则和文字只有一份。** 哪些作品符合筛选、角标写什么、按钮叫什么，都由网页脚本算好发过来；QML 不判断业务。
3. **动画、排版、悬停、滚动是原生的。** 网页不知道卡片在哪里。

## 三、图层和「网页的窗口」

| 层 | z |
|---|---|
| 网页（平时） | 100 |
| **原生页面** `Loader`，`qrc:/native/NativeStage.qml` | 150 |
| 网页（有自己的窗口要给人看时） | 160 |
| 视频 | 200 |
| 启动画面 | 300 |
| 标题栏 | 1000 |

设置、消息、更新、一起看、导览、Emby 的对话框和提示都还是网页画的。做法是**把网页抬到原生页面上面，网页只画那个窗口**：

- 网页视图的底色本来就是透明的。`<html>` 上加 `tg-native-cover` 时，页面本身的内容 `visibility:hidden`（不用 `display:none`，量尺寸还要用），文档和 `body` 底色透明。
- 有窗口打开：桥发 `overlay {open:true, input:true}`，QML 把网页抬到 160 并启用；关上就放回 100 并禁用。提示条（toast）是 `{open:true, input:false}`：看得见，不接鼠标键盘。
- 原生页面留在下面，可以略微变暗，窗口因此看起来是叠在原生页面上的。
- **第一件事是验证这样叠加颜色和透明度对不对**（D3D11、OpenGL）。不行的退路：打开窗口前把原生页面抓成一张图，交给网页当背景。桥上的消息不变。

原生页面盖着时：网页 `enabled:false`、`visible` 保持 `true`（隐藏会停掉计时器）。原生页面被视频、网页窗口或别的网页盖住时停掉所有动画，静止时**一帧都不画**。

## 四、桥

按 `bridge.md` 第 9 节实现：`NativePages`（给网页，`attach / answer / publish`，信号 `requested / cancelled / covering`）和 `NativePagesHost`（QML 的 `nativePages`）。补充和修改：

- 网页一侧：`window.TigerestNativePages = {enabled(), ready, covering(), send(topic, data), methods}`。`ready` 是 Promise，最多等 1.5 s；`enabled()` 为假时所有脚本走现在的路。
- `overlay` 的内容是 `{open, input, why}`。
- `view` 的 `phase:'before'` 带 `from`（可空）：`{rect:{x,y,w,h}, picture, title}`，是在**网页**上按下的那张卡片，让原生页面可以从网页卡片的位置起飞。
- `ui` 增加 `comments`（作品的评论面板，作为右侧抽屉打开）、`homeBanner {id}`、`homeOrganize`。这三样 3.3.8 仍由网页画。
- `prefs` 里有 `motion: 'full'|'calm'|'off'`（设置 `appearance.motion` 和系统的「减少动态效果」合成的结果）和 `accent {accent, hi, deep, ink}`。
- 各页的主题名和方法名以页名开头：`home.*`、`wall.*`、`work.*`。`wall.*` 用 `wall.md` 9.2／9.3 的格式（主题名就是那里的 `t`，去掉 `t` 字段）；`home.*` 从 `home.md` 19 节来，`work.*` 从 `detail.md` 13 节来，最终格式写在各自脚本开头的注释里，并各配一套样本（第九节）。
- QML 一侧的样子（预览程序的假主机也要实现同样的一套）：

```
nativePages.connected / session / view / playback / prefs / bar / overlay
nativePages.call(method, args, function(ok, result) {}) -> id
nativePages.cancel(id)
nativePages.setCovering(bool, page)
signal message(string topic, var data)
```

大的 `wall.works`、`wall.view` 直接进 C++ 的 `WallData`，不经过 QML 的 `var`。

### 打开和返回

- 点一张卡片：原生页面**立刻**开始动画（用卡片上已有的海报和片名），同时 `open`。资料到了再填进去。`open` 失败或 30 s 没有结果（服务器的硬盘可能要先醒过来）：退回原来的页面，说一句「没能打开，请再试一次」。
- 网页还没到作品就按了返回：原来的页面**立刻**回来；网页到了以后再自己退回去（`back {left}`，从首页打开的退回首页，不绕进片库），这期间要去别处的请求等它退完再发。
- 从网页的列表打开作品：等 `itemshow` 知道是支持的类型（Series、Season、Episode、Movie），再盖上去；不支持的类型始终显示网页。网页事先不知道类型时，`view`（`shown`）在 `itemshow` 之后带着类型再发一次。
- 返回只有一条路：Esc、Backspace（不在输入框里）、Alt+Left、鼠标后退键、键盘后退键、遥控器后退 → 先问原生页面自己（关菜单、关筛选、从时间表回海报墙）→ 桥的 `back` → 网页的 `router.back()`。
- 播放：`play` 的回答不代表成功。`playback.requested` → 等待状态；`player.windowVisible(true)` → 画面出来；`stopped`（没有下一集）或 `cancelled` → 恢复，焦点回原生页面。
- 音乐、人物、合集、搜索、收藏、设置页、Emby 自己的列表：网页。切换时原生页面淡出 220 ms。

## 五、QML 的结构

`src/ui/native/`（必须在 `src/ui` 下面，打包工具才扫得到）：

```
NativeStage.qml      舞台：背景、当前页、返回栈、共用顶栏、飞行的海报、菜单、提示
kit/                 共用零件（Theme 单例、Picture、Ground、TopBar、按钮、菜单、滚动……）
home/  wall/  work/  各页
```

- **舞台**按 `view` 决定画哪一页，保留首页、每个片库的海报墙、最近 3 个作品页的实例，返回时滚动位置和选中项都在。
- **顶栏**由舞台画，首页和作品页共用一条，切页时不动，金色标记在链接之间滑。海报墙有自己的顶部（搜索、预设、视图），样式一致。
- **缩放**：整个舞台按 `web.zoomFactor` 缩放（内容尺寸除以缩放），`Ctrl+滚轮`、`Ctrl+=/-/0` 照旧。
- **颜色、字号、间距**以 `motion.md` A 部分的现行数值为准，全部放进 `Theme`。无衬线字体一套；作品大标题用 `Theme.serif`。
- **图标**用现成的 SVG 路径，插图用 `qrc:/web-client/extension/home-art/*.png`。
- 所有服务器来的文字用 `Text.PlainText`。

### C++ 零件（`src/ui/native/`）

| 类 | 作用 |
|---|---|
| `PictureStore` | 下载、解码、缩小、磁盘缓存（上限 300 MB，放在缓存目录）。工作线程上做。要 JPEG 或 PNG，不要 WebP（Windows 的 Qt 没有 WebP 插件）。遵守 `ignoreSSLErrors` 和代理设置。地址不进日志 |
| `Picture`（QML 元件） | 圆角、裁切、内部放大、渐入、描边、阴影、底部渐暗，一次绘制 |
| `PosterField`、`PosterSprite` | 批量绘制的海报墙和飞行的海报，从 `scratch-render` 搬来 |
| `Ground` 用的小图 | 模糊背景：缩到很小再放大，不做实时模糊 |
| `WallData` | 解析 `wall.works`、`wall.view`，喂给 `PosterField` 和列表视图 |

着色器提交烤好的 `.qsb`（`resources/shaders/`，`--qsbversion 64`，HLSL 50、MSL 12、GLSL `300 es,130,150`（130 给 OpenGL 3.0，更旧的留在网页），`-b -c`），附源文件和校验测试；构建机器都没有 `qsb`。

## 六、动画

用户点名喜欢的是原型里的重排。规格在 `motion.md` A12 和 `render.md` 5.4。统一的规则：

| 场合 | 动画 |
|---|---|
| 筛选、排序、换预设 | 留下的卡片流到新位置 520 ms OutQuint；新出现的依次升起；离开的淡出 180 ms |
| 换片库、换「继续观看／收藏」、换季、换集数排序、媒体库换顺序 | 同一套重排，按 id 对应 |
| 数据更新（没有人动手） | 不动，只换内容；进度条和数字平滑过去 |
| 打开作品 | 海报飞到作品页 520 ms，原页面后退变暗；标题、信息、简介、按钮依次到位 |
| 作品 → 单集、单集 → 单集 | 集数卡片的截图放大成顶部大图；同一页内换内容，不闪 |
| 返回 | 反过来，420 ms，飞回原来那张卡片 |
| 首页、时间表、收藏之间 | 顶栏不动，标记滑动，页面左右平移 |
| 悬停、按下 | 卡片抬起、倾斜、跟着指针；按钮按下 .96，弹回 |
| 首页大图轮换 | 交叉淡入加极慢的推近；文字错开更新 |

- `motion: calm`：没有倾斜、甩动、镭射、依次升起，保留重排和淡入。`off`：全部换成 110 ms 淡入。
- 任何动画都能被下一次操作打断并从当前位置接着走，不排队、不锁输入。
- 只动位移、缩放、透明度和着色器参数，不动会触发重新排版的尺寸。

**性能线**（4K、开发机）：海报墙滚动和筛选时界面线程、渲染线程各 < 4.2 ms；首页、作品页滚动各 < 6 ms；静止 0 帧。

## 七、网页留下的部分

仍由网页画，但也要更生动：设置窗口、消息、更新、筛选以外的对话框、收藏页、搜索页、Emby 自己的列表、服务器选择页。按 `motion.md` B2 的建议做，用一个共用的小工具 `native/liveMotion.js`。手机和 iPad 会一起受益，要同样加进 Android 和 Apple 的脚本清单，并保持轻量。

## 八、开关和退路

- 设置 `main.nativePages`，默认开，名称「原生页面（首页、海报墙、作品页）」；只在电脑上显示。关掉后重新载入网页，回到 3.3.7 的样子。
- 自动退回网页，并在日志里写一行原因：QML 载入失败；显卡没有纹理数组（`PosterField.unsupported()`）；软件渲染；桥版本不符；Jellyfin。
- 退回后所有功能和 3.3.7 完全一样。网页版的首页、海报墙、作品页代码**保留**，不删。

## 九、怎么测

| 层 | 办法 |
|---|---|
| 模型脚本 | Node 测试，和现有的一样。规则函数不改，Swift 对照用例不变 |
| 桥（C++） | Qt Test：身份检查、换代、编号、大小、超时 |
| QML 页面 | 预览程序 `native_pages_preview`：假主机按样本回放消息，QML 可以从源码目录直接载入，能截图、能模拟鼠标键盘、能量每帧两个线程的耗时 |
| 样本 | 合成的样本进仓库：`tests/fixtures/native-pages/<页>/`；真实片库的样本只放 `D:/CodexDeps/release-3.3.8/fixtures-private/`，**不进仓库** |
| 整个客户端 | 现有的测试默认关掉原生页面（`tests/community_browser.cjs`），行为应与 3.3.7 相同；另加几项打开原生页面的测试 |
| 真机 | 本地一次性的 Emby，再到用户的服务器上只读走一遍 |

## 十、这一版不做

- 在 C++ 里重写筛选和搜索规则。
- 评论、横幅编辑、首页整理的原生版（功能照旧，网页画）。
- Jellyfin、手机、iPad 的原生页面。
