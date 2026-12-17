# 首页媒体夹横幅

3.3.6 起的四张默认横幅，原图 2172 × 724（3:1），由内置 imagegen 生成（2026-12-18），打包时缩到 1500 × 500。图中没有文字和箭头，媒体库名称由首页按服务器上的真实名称绘制；图片不绑定服务器、媒体库 ID 或作品。

用途：`anime` 给名称像动漫的库，`movies` 给电影库，`series` 给其他库，`favorites` 给「我的收藏」和「继续观看」。桌面从 Qt 资源加载，Android 通过 WebViewAssetLoader，iPhone / iPad 和 Apple TV 由 `apple/tools` 下的脚本拷进包里。

用户可以在首页为某个媒体库换一张自己的图（右键、长按、Shift+F10 或「整理首页」）。那张图只存在本机，按服务器、用户和媒体库 ID 分开保存，不上传、不写日志；「恢复默认」回到这里的图。

| 图 | 主体位置 | 默认裁切焦点 |
| --- | --- | --- |
| anime | 右侧 73% 处的飞行员 | 横向 73%、纵向 50% |
| movies | 右侧 73% 处的行星与宇航员 | 横向 73%、纵向 50% |
| series | 右侧 73% 处撑伞的侦探 | 横向 73%、纵向 50% |
| favorites | 右侧的海边剧照和小书签 | 横向 92%、纵向 50%（窄卡片保留书签） |

## anime

Create ONE borderless full bleed panoramic artwork for an ultra-wide media library category banner, 3:1 landscape aspect ratio, edge to edge. No text or lettering anywhere, absolutely no graphics, logos, UI elements or frames. Very important art direction: put the clear iconic focal subject at 73% horizontally, 50% vertically, within the central 55% of height for wide cropping. Keep left 40% intentionally quiet with darker low contrast natural atmospheric scenery so white interface text can be overlaid later. Large confident shapes, clean fresh colors and luminous edges, beautifully readable at 320x110. No black letterboxing or hard cut to black. Stylish Japanese animation still. Original young adult female pilot, windswept short navy hair lit in peach and pink, crimson-orange flight jacket, side profile looking left into the open sky. White contrails sweep into the depth of a luminous blue sky, huge rose-tipped clouds and distant sea. Lyrical and energetic, painted cel animation.

## movies

Create ONE borderless full bleed panoramic artwork for an ultra-wide media library category banner, 3:1 landscape aspect ratio, edge to edge. No text or lettering anywhere, absolutely no graphics, logos, UI elements or frames. Very important art direction: put the clear iconic focal subject at 73% horizontally, 50% vertically, within the central 55% of height for wide cropping. Keep left 40% intentionally quiet with darker low contrast natural atmospheric scenery so white interface text can be overlaid later. Large confident shapes, clean fresh colors and luminous edges, beautifully readable at 320x110. No black letterboxing or hard cut to black. Epic widescreen sci-fi movie still, large luminous rust-red desert planet and a solitary tiny astronaut in a chalk-white spacesuit striding over a windswept burnt orange dune ridge toward its light, long shadow. Far away blue mountains. Epic sense of scale. Deep burnt sienna, ember and dusk violet. Restrained, photoreal cinematic 70mm lighting.

## series

Create ONE borderless full bleed panoramic artwork for an ultra-wide media library category banner, 3:1 landscape aspect ratio, edge to edge. No text or lettering anywhere, absolutely no graphics, logos, UI elements or frames. Very important art direction: put the clear iconic focal subject at 73% horizontally, 50% vertically, within the central 55% of height for wide cropping. Keep left 40% intentionally quiet with darker low contrast natural atmospheric scenery so white interface text can be overlaid later. Large confident shapes, clean fresh colors and luminous edges, beautifully readable at 320x110. No black letterboxing or hard cut to black. Atmospheric live-action prestige noir TV series still, a single detective with dark coat seen from the back under a transparent umbrella on a narrow Tokyo pedestrian overpass, distinctive amber street lights on the far right, layers of rain and soft teal city lights of high rises in the distance. Rain-reflected cyan and teal, midnight petrol and small touches of coral. Cinematic, gentle halation, mysterious.

## favorites

Create one borderless cinematic photograph, very wide panoramic landscape 3:1, full bleed, a quiet banner background for the Favorites collection of a film and anime app. A close, carefully art-directed overhead shot of an open, dark slate-indigo linen film album. On the RIGHT half, two loose slightly overlapping analog movie still prints with fine off-white paper borders, resting on its textured page. The upper print shows a tranquil evening sea and distant layers of silhouetted headlands with a small sun low in muted apricot dusk; rotated very slightly clockwise. A small, flat, finely woven muted burnt-orange ribbon bookmark with a simple V-notched end hangs over the top-right edge of the print, at 77% of frame width. The ribbon feels tactile, subdued, about 6 percent of the canvas width. The left half of the panorama is just deep midnight blue linen in soft shadow, dark, low contrast, empty space for a later UI label. Serene, understated, expensive editorial still-life, soft side lighting, matte paper, realistic fabric, fine grain, delicate shadows. Keep the main message readable as a small 270 x 140 crop by placing the landscape and bookmark to the right of centre. No words or lettering or markings anywhere. No heart, no pink, no jewelry, no sparkles, no icon overlays, no 3D gloss or glow, no stars, no people, no clutter, no interface, no frame around the entire artwork.
