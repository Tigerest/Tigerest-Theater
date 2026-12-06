# 媒体库搜索：对着真实 Emby 复验

`tests/test_library_search.js` 用模拟的服务器测逻辑。这里的脚本让真实客户端连一台**本机临时装的 Emby**，在 Emby 自带的搜索页里实际搜一遍。换了 Emby 版本、改了 `native/librarySearch.js`，或者发布前，可以照下面重跑。全程不碰任何正式服务器。

## 准备

1. 下载 Emby 的 Windows 便携包并解压（约 130 MB，解压后约 440 MB）：[MediaBrowser/Emby.Releases](https://github.com/MediaBrowser/Emby.Releases/releases) 里的 `embyserver-win-x64-<版本>.7z`。Windows 自带的 `tar -xf` 能解 7z。
2. 生成假片库（2500 部随机片名的电影、300 部剧集，外加一批固定的片名，共 2845 部；都是 `.strm` 加 NFO，不占空间）：

   ```
   python dev/windows/library-search/make_media.py <片库目录>
   ```

3. 启动服务器（端口 8096，数据放在指定目录）：

   ```
   <解压目录>\system\EmbyServer.exe -programdata <数据目录> -noautorunwebapp
   ```

4. 初始化：建一个测试账号（密码随机生成，写进会话文件），加两个不联网刮削的媒体库并扫库。

   ```
   python dev/windows/library-search/emby_setup.py <片库目录> <会话文件.json>
   ```

   扫库要一两分钟。会话文件里有测试账号的密码和令牌，不要放进仓库。

## 检查

先按 [TESTING.md](../TESTING.md) 编译并 `cmake --install build`，然后在同一个 PowerShell 里：

```powershell
. ./dev/windows/Enter-TestEnvironment.ps1
node dev/windows/library-search/check_search_page.cjs "build/output/Tigerest Theater.exe" --webengine <会话文件.json>
node dev/windows/library-search/check_search_page.cjs "build/output/Tigerest Theater.exe" --webengine <会话文件.json> --setting=off
node dev/windows/library-search/check_search_page.cjs "build/output/Tigerest Theater.exe" --webengine <会话文件.json> --page=tv
node dev/windows/library-search/check_title_list.cjs "build/output/Tigerest Theater.exe" --webengine <会话文件.json> <片库目录>
```

- `check_search_page.cjs`：在侧边栏放大镜打开的那个搜索页（`list/list.html?type=search`，海报墙加类型标签）里输入 15 个词（片名中间的字、拼音、首字母、繁简、原名、谐音、搜不到的词），核对最前面的结果。之前先核对侧边栏：展开和收起时都没有搜索框、都有「搜索」入口，点它打开搜索页，页面上的搜索框两种状态下都在；还会用脚本往藏起来的那个框里输入一次，核对它的补全只问了服务器。加 `--setting=off` 时核对关掉开关后和 Emby 原生结果一样，而且不请求片名列表。加 `--page=tv` 时改测 TV 布局的搜索页（`/search`）。
- `check_poster_flight.cjs`（另加 `--size=640x1240`，可选 `--shots=<目录>` 保存截图）：把测试窗口改成指定大小，从首页进剧集媒体库，点一部剧集的海报，再在详情页点一集，核对飞行的海报落在详情页的海报上、单集的缩略图落在它的图上（窄于 50em 时是顶部背景图）。片库要有海报和背景图，`make_media.py` 生成的片库没有图，要自己放 `poster.jpg`、`fanart.jpg`。
- `check_title_list.cjs`：片名列表的首次下载、重新载入后从本机读取、服务器上改名／新增／删除后的更新、媒体库内搜索、翻页、退出登录后清除。它会在片库目录里临时加一部片再删掉，并给「霸王别姬」改名。

Android 手机上的同一类检查（调试版经 `adb reverse` 连这台临时 Emby，在搜索页里搜 9 个词，再核对关掉开关和退出登录；它会让调试版登录再退出，同样不要指向正式服务器）：

```
ADB=<adb.exe> ANDROID_SERIAL=<序列号> node android/tests/check_library_search.cjs <会话文件.json>
```

客户端用隔离的临时配置，结束后自动删除。测试窗口是隐藏的，页面第一次搜索要几秒，脚本会等。

## 收尾

关掉 `EmbyServer.exe`，删除解压目录、数据目录、片库目录和会话文件。

## 备注

- Emby 的登录令牌和申请它的设备绑定，把脚本拿到的令牌塞给客户端不会自动登录。所以脚本让客户端自己用测试账号登录一次。
- Emby 4.10 的页面在登录前没有全局的 `ApiClient`，脚本通过搜索插件拿到连接管理器。
- 测试客户端有时在登录后重新载入页面时停上几分钟才继续，脚本会等（最后仍然通过）。有一次的日志里能看到 Emby 网页在试服务器上报的外网地址，所以脚本登录后把保存的服务器地址改回手动输入的那个；这是不是全部原因没有确认。