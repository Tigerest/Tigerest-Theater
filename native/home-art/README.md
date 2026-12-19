# 首页图片

3.3.6 起首页和作品页用的图，全部为本项目原创，由内置 imagegen 生成。图中没有文字和箭头，名称由首页按服务器上的真实名称绘制；图片不绑定服务器、媒体库 ID 或作品。桌面从 Qt 资源加载，Android 通过 WebViewAssetLoader，iPhone / iPad 和 Apple TV 由 `apple/tools` 下的脚本拷进包里。这个文件夹里的 PNG 会全部打包，不要把草稿放进来。

## 媒体夹横幅

四张默认横幅，原图 2172 × 724（3:1），打包时缩到 1500 × 500。`anime` 生成于 2026-12-18；`movies`、`series`、`favorites` 于 2026-12-20 按原来的主体和构图改画成动画画风。

用途：`anime` 给名称像动漫的库，`movies` 给电影库，`series` 给其他库，`favorites` 给「我的收藏」和「继续观看」。

用户可以在首页为某个媒体库换一张自己的图（右键、长按、Shift+F10 或「整理首页」）。那张图只存在本机，按服务器、用户和媒体库 ID 分开保存，不上传、不写日志；「恢复默认」回到这里的图。

| 图 | 主体位置 | 默认裁切焦点 |
| --- | --- | --- |
| anime | 右侧 73% 处的飞行员 | 横向 73%、纵向 50% |
| movies | 右侧 73% 处的行星与宇航员 | 横向 73%、纵向 50% |
| series | 右侧 73% 处撑伞的侦探 | 横向 73%、纵向 50% |
| favorites | 右侧的海边剧照和小书签 | 横向 92%、纵向 50%（窄卡片保留书签） |

## 装饰

2026-12-20 加入。人物是大河李斯特视频工作室自己的角色「妹抖酱」。这些图只是点缀，不接收点击，也不读给屏幕阅读器；名字都列在 `native/homeGallery.js` 的 `DRAWINGS` 里，样式表用 `--tg-art-<名字>` 引用。

| 图 | 打包尺寸 | 用在哪里 |
| --- | --- | --- |
| sky | 1800 × 600 | 首页和收藏页最上方的夜空，往下渐隐 |
| river | 1800 × 600 | 首页页尾的河岸 |
| nap | 480 × 320 | 趴在「继续观看」海报上沿打盹 |
| empty | 480 × 480 | 还没有作品时 |
| lounge | 720 × 374 | 作品页和单集页，趴在「剧集 / 评论」那条线上；手机不显示 |
| reel | 160 × 160 | 「继续观看」标题旁 |
| parcel | 160 × 160 | 「最近入库」标题旁 |
| tv | 160 × 160 | 「今日放送」标题旁 |
| album | 160 × 160 | 「我的收藏」标题旁 |

# 提示词

## anime

Create ONE borderless full bleed panoramic artwork for an ultra-wide media library category banner, 3:1 landscape aspect ratio, edge to edge. No text or lettering anywhere, absolutely no graphics, logos, UI elements or frames. Very important art direction: put the clear iconic focal subject at 73% horizontally, 50% vertically, within the central 55% of height for wide cropping. Keep left 40% intentionally quiet with darker low contrast natural atmospheric scenery so white interface text can be overlaid later. Large confident shapes, clean fresh colors and luminous edges, beautifully readable at 320x110. No black letterboxing or hard cut to black. Stylish Japanese animation still. Original young adult female pilot, windswept short navy hair lit in peach and pink, crimson-orange flight jacket, side profile looking left into the open sky. White contrails sweep into the depth of a luminous blue sky, huge rose-tipped clouds and distant sea. Lyrical and energetic, painted cel animation.

## movies

以第一张为严格构图和配色底稿，以第二张为唯一画风参照。将第一张从头重绘成与第二张属于同一部日本剧场动画的精致手绘赛璐璐剧照。只取第二张的细描线、清爽的分层色块、明亮干净的边缘光和手绘背景笔触，不借用其中的人物、飞机或场景。禁止照片质感、写实渲染和 3D。严格使用 3:1 超宽横幅画布，不透明，图画铺到四边，无黑边。保留左侧整整 40% 深暗、低对比、安静的负空间，只留自然延续的暗色景物，不能出现亮点或明显分割线。图中禁止任何文字、数字、商标、签名、水印、界面、标题和画框。画红色沙漠星球上的孤独远行。画面右方横坐标 74%、纵向约 55% 是唯一一个全身小宇航员背影，约占画高 23%，白色头盔与小型背包，正沿着由左下向右上隆起的橙红沙脊走远，脚印和细长深紫影子向左下延伸。右后方天空被一轮巨大的赤红行星占据，圆弧从上沿切入，右侧有一线金橙逆光，行星表面用手绘赤褐和猩红的概括斑块。逆光照亮薄薄飞沙，沙丘波纹用有节奏的色块和细线，远方蓝紫山峦叠入暗酒红天空，左侧逐渐隐入深紫黑。保持第一张原来的镜头远近和史诗尺度。不要新增卫星、飞船、其他行人或太空服标记。

## series

以第一张为严格构图和配色底稿，以第二张为唯一画风参照。将第一张从头重绘成与第二张属于同一部日本剧场动画的精致手绘赛璐璐剧照。只取第二张的细描线、清爽的分层色块、明亮干净的边缘光和手绘背景笔触，不借用其中的人物、飞机或场景。禁止照片质感、写实渲染和 3D。严格使用 3:1 超宽横幅画布，不透明，图画铺到四边，无黑边。保留左侧整整 40% 深暗、低对比、安静的负空间，只留自然延续的暗色景物，不能出现亮点或明显分割线。图中禁止任何文字、数字、商标、签名、水印、界面、标题和画框。东京雨夜的步行天桥。严格保持原图近景背影，唯一一名黑色短发青年男子站在画幅横向 73% 处，穿深墨蓝风衣背对镜头，衣摆在下边缘外。右手握伞，完整透明圆顶伞位于头顶上方，伞骨放射清晰，能隔着伞面看见雨夜楼灯，伞缘左侧青蓝光、右侧橘粉光，伞上雨点和滴落水珠以手绘细线点出。桥栏杆从左下和右边向远方汇聚。中景楼群有青绿色窗光和一座细小的橙色东京塔，右侧一排弯头暖橙路灯、画面最右边缘几枝粉樱。湿地面倒映青蓝和珊瑚橙灯光。左侧四成是暗青黑的楼影和稀疏细雨。明确的二次元发束和利落的风衣褶皱，富有雨夜空气感，无招牌和其他行人。

## favorites

以第一张为严格构图和配色底稿，以第二张为唯一画风参照。将第一张从头重绘成与第二张属于同一部日本剧场动画的精致手绘赛璐璐剧照。只取第二张的细描线、清爽的分层色块、明亮干净的边缘光和手绘背景笔触，不借用其中的人物、飞机或场景。禁止照片质感、写实渲染和 3D。严格使用 3:1 超宽横幅画布，不透明，图画铺到四边，无黑边。保留左侧整整 40% 深暗、低对比、安静的负空间，只留自然延续的暗色景物，不能出现亮点或明显分割线。图中禁止任何文字、数字、商标、签名、水印、界面、标题和画框。俯拍静物，完全沿用第一张的物件数量、叠放角度、位置和占比。一整本平摊开的深靛蓝布面相册铺满画幅，中央偏左有低调的竖向装订凹槽，左页整片是暗藏青色的素布，只有极细微的手绘织纹和光影。右页横向 77%、竖向居中处叠放恰好两张横构图的海边黄昏相片，细窄暖白相纸边缘完整入画。下面那张略逆时针斜放，露出左角和底边，上面那张略顺时针旋转。相片中的景色也必须明显是日系动画背景画，远处蓝紫色岬角层叠入海，杏橙色落日靠右，天空是暮色粉橙和几丝精致霞云，海面上简洁跳跃的橙色反光，带一点怀旧安静的情绪。最右上方一条橙色织带书签从上沿垂入，燕尾压在上面相片的右上角。相片和织带投下干净明确的赛璐璐薄阴影。无人物、猫爪、蝴蝶结、其他物件、相片日期或题字。

## sky

生成超宽 3:1 横向全幅不透明夜空画，长宽比严格沿用第一张 2048×683 的全景。它是深色页面背后的安静夜幕，只有天空。第一张决定极暗的明度层级和留白，第二张仅借鉴日系剧场动画背景的手绘云边和赛璐璐色块，不引入任何人、物体或日景。比第一张更清晰可见一条细长、斜斜的淡紫蓝银河，从画面中部偏左的半高处延伸向右上角，星尘团时疏时密，朦胧碎云般的星带有暗色裂隙。少数针尖星芒和两颗小小的斜向流星，细而渐隐的短尾。仅右边缘有几小缕蓝紫色卷云，暗部含蓄，最亮的云也低于中灰。全幅以炭蓝黑 #10131A 到深蓝紫 #232A4A 为主，只有少数星点亮。左上角留空，底部整整三分之一没有云和亮星，平滑变暗到最下沿一整条均匀 #10131A，便于无缝融入页面。构图宁静克制，干净无噪点。四边铺满，无地面、地平线、水、山、树、建筑、人物、月亮、极光、星球，不要任何字、数字、图标、标志、水印、界面或边框。

## river

新画一幅极宽 3:1 横向、不透明、边到边的日系动画电影页尾夜景。第一幅是严格构图蓝本，保持它的远景、低地平线、比例和暗调。第二幅为本作原创妹抖酱的造型参考。第三幅只参考日系动画手绘背景的色块造型、轮廓和通透的空气感，不引入飞机或白昼。上方 45% 高度留作极暗近乎纯色的 #10131A 夜空，只有极少几颗暗星，无月无银河无大云。中下部是层层低矮蓝紫远山和远岸安静的小镇，零散橙窗。右侧水平深色钢桁架铁路桥，画幅宽度 60% 到 85% 区间内恰好一列两节相连的小电车侧视，暖黄车窗一排排，微细电线。河水铺满下方，墨蓝水面用清脆水平笔触表现微波，长长的金橙色车窗倒影一直延伸到下沿，点缀细少樱粉碎光与星辉。左下岸堤延入少许，有疏落的芦苇。只在画面横坐标 20% 处画一位很小的 Q 版妹抖酱坐在岸上，侧背向观众，面朝右远望电车，千万要小，从头饰到裙摆约为全图高度的五分之一。紫黑色长双马尾分明、两枚樱粉蝴蝶结、蓬松白色荷叶边女仆头饰、黑裙白围裙和背后束带，双手自然藏在膝前。紧挨她身旁放一盏小小暖黄提灯勾勒她的轮廓。场景为主，安静留白，精细简洁赛璐璐风，避免摄影质感。无其他人、名牌、字、数字、车次、招牌、商标、水印、界面、边框。

## nap

为深色影院首页画一张独立透明 PNG，横向 3:2。只参考提供的原创妹抖酱的脸、发型、服装，重新画成约 2.5 头身的日系 Q 版赛璐璐角色。正面近景，只见趴睡的上半身。她在一条完全隐形的水平边沿后面，前臂舒舒服服交叠平放，头侧倾，一侧软软的脸颊真的压在手臂上，双眼闭成弯弧，嘴角微笑，淡粉腮红。另一只手藏在臂下，只露一只自然放松的小手，四根并排圆润指尖稍微越过边沿下垂，拇指收在内侧。袖子和躯干下沿横平，绝对不画桌面、横线或边沿。大而蓬松的紫黑色双马尾由左右两枚明显的樱粉蝴蝶结高高扎起，在脸的两侧向外散开，只有一条发尾卷到边沿下方。大白荷叶边女仆头饰，她左侧刘海（画面右侧）一枚粉色镂空猫头发夹，黑女仆裙、白围裙、蓬袖、白袖口，胸前大粉蝴蝶结与猫爪圆徽章可被手臂自然遮挡。用清楚的深紫外轮廓、大块两阶阴影和少量柔和暖橙轮廓光，130px 宽仍一眼认出。主体铺满，发尾和头饰完整，四周少量透明空隙。只画人物，真实 alpha，无白色贴纸边、投影、地面、背景、名牌、杯子、托盘、符号、睡眠气泡、任何文字数字、商标、水印、界面、边框。重点修正构图：请稍拉远，务必在完整人物外的上下左右各留约 5% 透明安全边距，不能几乎触边。让画面右边的发尾明显低于手臂，弯曲下垂。务必是很困、已熟睡的神情，安静闭嘴浅浅微笑，头向画面左侧歪斜，下半张脸贴在交叠的前臂上，前臂遮住胸前的蝴蝶结，绝对不要抬起头或张嘴笑。

## empty

1:1 正方形透明 PNG，日系动画 Q 版赛璐璐插画。图一是原创角色妹抖酱定稿，图二是同套 Q 版的脸与色彩、线条示例。这次画她全身端正跪坐在自己的小腿上，黑色裙摆和白花边围裙在膝前轻轻铺开，两边发尾完整。大头短身约 2.5 头身。她怀抱一本朝观众摊开的深靛蓝小相册，左右两页完全空白，暖白纸张只有中缝和页厚，没有照片、图形或线框。两只小手分别自然抓着书的左右下角，各只露出一个拇指压住书页，另外四指藏在书背后。她略歪头，睁着两只闪亮的紫色眼睛，抬眼看向观众，羞涩又期待的浅笑。紫黑长双马尾、左右两枚樱粉发带蝴蝶结，蓬松白色荷叶边女仆头饰，画面右侧刘海上粉色镂空猫头发夹。完整黑白女仆裙，胸前大樱粉蝴蝶结和一枚小小的黑底粉色猫爪圆徽章在书上方露出。温暖的左上光，干净深紫描线、明快大色块，200px 宽仍清晰。主体居中约占画布九成，透明余量包围整个轮廓。只画人物和书，原生透明背景，禁止贴纸白边、外发光、落地阴影、地面、环境、名牌、杯子、任何文字数字、标识、水印、界面、边框或漂浮装饰。

## reel

正方形 1:1 原生透明 PNG。为深蓝黑底的日系动画影院画一枚 Q 版小道具图标，只有一个实物。仿手绘赛璐璐，圆润厚实，外轮廓是粗而流畅的深蓝紫线，内部线条更细，干净大色块、两阶阴影，左上暖白高光，右下紫蓝暗面。轻微俯视的四分之三视角，正面朝左前方，露出一点右侧面。整件道具在正中心，长边约占画布 80%，四周均匀透明留空，缩到 40px 必须轮廓直观、重点突出。没有背景、地面、落地投影、贴纸白边、外发光、漂浮符号、文字、字母、数字、品牌标志、水印、界面或边框。参考图只取靛蓝与暖橙配色。请全新设计一台猫耳迷你老式电影放映机，绝不要画电视或屏幕。标志性剪影是顶上两个并排的圆形浅薰衣草蓝胶片卷盘，每个带几个简洁深色圆孔，下面是深靛蓝圆角小机身，大大的短圆筒镜头朝画面左前方伸出，圆镜片明亮蜜橙金黄，光只在镜片内。机壳上左右两角探出一对可辨认的紫色尖尖小猫耳，内耳樱粉，耳朵与圆片盘错开。小短脚。简化机械细节，不画光束、脸或其他物品。

## parcel

正方形 1:1 原生透明 PNG。为深蓝黑底的日系动画影院画一枚 Q 版小道具图标，只有一个实物。仿手绘赛璐璐，圆润厚实，外轮廓是粗而流畅的深蓝紫线，内部线条更细，干净大色块、两阶阴影，左上暖白高光，右下紫蓝暗面。轻微俯视的四分之三视角，正面朝左前方，露出一点右侧面。整件道具在正中心，长边约占画布 80%，四周均匀透明留空，缩到 40px 必须轮廓直观、重点突出。没有背景、地面、落地投影、贴纸白边、外发光、漂浮符号、文字、字母、数字、品牌标志、水印、界面或边框。参考图是同套图标，请严格沿用它的画风、轮廓粗细、角度与饱和度，只画一个打开的暖杏色牛皮纸小纸箱。箱口四片短纸板向外翻折，露出三张错落竖插、略呈扇形的薄薄光碟盒，外壳为薰衣草紫、靛蓝和蜜橙三种纯色，清晰的硬塑料盒脊和极简反光，盒上完全空白。箱子正面中心系一个饱满醒目的樱粉色大蝴蝶结，带两条短飘带。其他细节尽量少，缩小仍突出开箱和蝴蝶结。不要放映机、卷盘、猫耳、脸、胶带、标签或印刷。

## tv

正方形 1:1 原生透明 PNG。为深蓝黑底的日系动画影院画一枚 Q 版小道具图标，只有一个实物。仿手绘赛璐璐，圆润厚实，外轮廓是粗而流畅的深蓝紫线，内部线条更细，干净大色块、两阶阴影，左上暖白高光，右下紫蓝暗面。轻微俯视的四分之三视角，正面朝左前方，露出一点右侧面。整件道具在正中心，长边约占画布 80%，四周均匀透明留空，缩到 40px 必须轮廓直观、重点突出。没有背景、地面、落地投影、贴纸白边、外发光、漂浮符号、文字、字母、数字、品牌标志、水印、界面或边框。第一张放映机是本套画风和配色基准，第二张电视只参考机壳形状、橙色屏幕和两颗旋钮。只画一台矮胖的深靛蓝复古小电视。顶部两端长出两只分明又圆润的紫色猫耳，三角形内耳樱粉，彻底去掉原来天线。正面是一整块很大的圆角凸面暖橙发亮屏幕，有两笔深紫弯弯闭起的笑眼和一个小猫嘴，简单可爱，留足间距。右边纵向两颗蜜橙旋钮，下方一对短脚。画面简明克制。禁止放映机、卷盘、镜头、天线、电线、屏幕内容或其他物品。

## album

正方形 1:1 原生透明 PNG。为深蓝黑底的日系动画影院画一枚 Q 版小道具图标，只有一个实物。仿手绘赛璐璐，圆润厚实，外轮廓是粗而流畅的深蓝紫线，内部线条更细，干净大色块、两阶阴影，左上暖白高光，右下紫蓝暗面。轻微俯视的四分之三视角，正面朝左前方，露出一点右侧面。整件道具在正中心，长边约占画布 80%，四周均匀透明留空，缩到 40px 必须轮廓直观、重点突出。没有背景、地面、落地投影、贴纸白边、外发光、漂浮符号、文字、字母、数字、品牌标志、水印、界面或边框。两张参考图仅用来统一系列的线条、上色、樱粉和深靛蓝。只画一本合着的厚实硬壳小相册，略微倾斜，露出大面积封面，左边是圆弧书脊，下面和右边看得到厚厚的奶油色纸页断面。深靛蓝偏紫的圆角封面正中一枚大大的樱粉色猫爪印，一块肉垫加四个圆趾垫，造型简洁。靠近书本下缘右侧，从页间伸出一截樱粉丝带书签，带同色小蝴蝶结和短燕尾，蝴蝶结不遮挡爪印。只保留这两处装饰。不要纸箱、光盘、放映机、猫脸、任何标题、照片或其他物品。

## lounge

Landscape panoramic 2:1 canvas, exactly twice as wide as tall. Draw one finished Japanese anime chibi mascot cutout in native transparent RGBA PNG. Reference 1 maid.png defines this original character. Reference 2 maid-nap.png and reference 3 maid-empty.png define the exact chibi art series to match: same huge round head, tiny body, plump rosy cheeks with fine blush ticks, big luminous amethyst gradient eyes with bright catchlights, small delicate mouth, rich precise dark plum ink outlines, smooth layered cel shading with pink and mauve reflected light. Reproduce her scalloped white ruffled maid headband, violet-black bangs with glossy pink facets, a single hollow pink cat-head silhouette barrette with two pins on HER LEFT fringe (viewer RIGHT), exactly two long flowing dark purple ponytails, one tied with a large rose-pink bow on each side, black puff sleeve maid dress with white frilled cuffs and shoulder ruffles, white apron and large pink bow at her throat. Clean warm peach and cool lavender rim highlights painted INSIDE the dark hair and fabric contours so the edges read on a very dark UI. No exterior glow, no sticker border. New pose: she lies fully prone on her tummy watching her favorite anime off frame to the LEFT. Her large head is in the left third, turned three-quarter toward screen LEFT, BOTH beautiful eyes wide open gazing left, smiling sweetly. Her chin is raised. BOTH hands gently cup her cheeks, one hand on each cheek, with small relaxed fingers. Both forearms rise from two elbows planted side by side on the same level. Her short chibi body lies horizontally toward the RIGHT, fully dressed, voluminous dark skirt and white frilly apron neatly draped over hips, thighs and knees. At far RIGHT two small white-stockinged lower legs bend upward behind her at the knees, ankles gently crossed, two distinct black round-toe Mary Jane shoes, toes pointing up. Wholesome modest pose, no exposed thighs or underskirt. Far ponytail spills down behind the left side of her face, near ponytail flows from the right pink bow over her back and curls onto the baseline beside the skirt. At the far left just beside the elbow place a small unbranded pink-and-cream vertically striped popcorn tub filled with golden popcorn, its flat bottom exactly aligned to both elbows, bottom of torso, skirt hem and hair tips. Very important: align all lowest contact points on ONE perfectly level invisible horizontal baseline at 98% canvas height, like a character resting directly on the top edge of a webpage divider. Nothing hangs below that level. Eye-level view with no ground perspective. Fill the frame to within 1-2% of the four edges while keeping every contour intact. All space outside the figure and bucket must be fully transparent. Absolutely NO drawn baseline, floor, cast shadow, contact shadow, ambient haze, glow, backdrop, gradient background, loose crumbs, symbols, text, logos, watermarks or other props. No book, no screen. One single illustration.
