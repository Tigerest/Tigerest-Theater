(function () {
    'use strict';

    const callSystem = (method, ...args) => window.api.system[method](...args);

    // What a download address is: an item's media, one of its subtitle tracks
    // (Emby's media info offers those for download), or neither.
    function parseDownload(rawUrl) {
        try {
            const url = new URL(rawUrl, window.location.href);
            const media = url.pathname.match(/\/(?:emby\/)?Items\/([^/]+)\/Download$/i);
            if (media) return {itemId: decodeURIComponent(media[1])};
            const subtitle = url.pathname.match(/\/Videos\/([^/]+)\/([^/]+)\/Subtitles\/(\d+)\/(?:\d+\/)?Stream\.([A-Za-z0-9]+)$/i);
            if (subtitle) return {itemId: decodeURIComponent(subtitle[1]), subtitle: {index: Number(subtitle[3]), codec: subtitle[4].toLowerCase()}};
        } catch (_) { /* not an address */ }
        return null;
    }
    const getNativeDownloadId = rawUrl => parseDownload(rawUrl)?.itemId || null;
    const SUBTITLE_FILE = /\.(srt|ass|ssa|vtt|sub|smi|sup|ttml|lrc)$/i;

    // A subtitle track is saved as itself, named after its video: never swapped for the media.
    async function enqueueSubtitleDownload(rawUrl, {itemId, subtitle}) {
        let item = null;
        try {
            if (window.ApiClient && typeof window.ApiClient.getItem === 'function')
                item = await window.ApiClient.getItem(window.ApiClient.getCurrentUserId(), itemId);
        } catch (_) { /* named from the address alone */ }
        const streams = (item?.MediaSources || []).flatMap(source => source.MediaStreams || []);
        const stream = streams.find(one => one.Type === 'Subtitle' && one.Index === subtitle.index);
        const base = String(item?.FileName || item?.Name || `媒体 ${itemId}`).replace(/\.[A-Za-z0-9]{1,5}$/, '');
        const label = stream?.Language || String(subtitle.index);
        await window.NativeShell.downloadFile({
            url: new URL(rawUrl, window.location.href).href,
            itemId,
            title: `${item?.Name || base} · 字幕 ${stream?.DisplayTitle || label}`,
            fileName: `${base}.${label}.${subtitle.codec}`
        });
        window.tigerestOpenOfflineLibrary();
        return true;
    }

    // Returns false when the address is not a media download this library manages.
    async function enqueueNativeDownload(rawUrl) {
        const parsed = parseDownload(rawUrl);
        if (!parsed) return false;
        if (parsed.subtitle) return enqueueSubtitleDownload(rawUrl, parsed);
        const itemId = parsed.itemId;

        let item = null;
        let downloadUrl = rawUrl;
        let sourceContainer = '';
        try {
            if (window.ApiClient && typeof window.ApiClient.getItem === 'function') {
                item = await window.ApiClient.getItem(window.ApiClient.getCurrentUserId(), itemId);
            }

            if (item?.MediaType && typeof window.ApiClient.getPlaybackInfo === 'function') {
                const options = {
                    UserId: window.ApiClient.getCurrentUserId(),
                    EnableDirectPlay: true,
                    EnableDirectStream: true,
                    EnableTranscoding: false,
                    AutoOpenLiveStream: false,
                    MaxStreamingBitrate: 200000000,
                    StartTimeTicks: 0
                };
                const profile = window.NativeShell.AppHost.getDeviceProfile(item, options);
                const playbackInfo = await window.ApiClient.getPlaybackInfo(itemId, options, profile);
                const source = playbackInfo?.MediaSources?.find(mediaSource => mediaSource.SupportsDirectPlay && mediaSource.DirectStreamUrl);
                if (source) {
                    sourceContainer = source.Container || '';
                    const serverAddress = window.ApiClient.serverAddress().replace(/\/+$/, '');
                    const directPath = source.DirectStreamUrl;
                    const relative = directPath.startsWith('/') ? directPath : '/' + directPath;
                    // Emby's API lives under /emby; Jellyfin 12 removed that prefix.
                    downloadUrl = /^https?:\/\//i.test(directPath) ? directPath
                        : window.TigerestServer?.isJellyfin?.() || /^\/emby\//i.test(relative) ? serverAddress + relative
                        : serverAddress + '/emby' + relative;
                }
            }
        } catch (_) {
            // The download can still proceed with a safe fallback name.
        }

        // A .strm item is a link: Emby reports the link's name and container
        // until playback info probes the stream, but the download is the media.
        const container = [sourceContainer, item?.Container, item?.MediaSources?.[0]?.Container]
            .map(value => String(value || '').split(',')[0].trim()).find(value => value && value.toLowerCase() !== 'strm') || 'media';
        const title = item?.Name || `媒体 ${itemId}`;
        const fileName = (item?.FileName || `${title}.${container}`).replace(/\.strm$/i, `.${container}`);
        await window.NativeShell.downloadFile({
            url: downloadUrl,
            itemId,
            title,
            fileName
        });
        window.tigerestOpenOfflineLibrary();
        return true;
    }
    // Jellyfin hands its downloads to NativeShell.downloadFile instead.
    window.tigerestEnqueueDownload = async rawUrl => {
        if (!await enqueueNativeDownload(rawUrl)) return window.api.system.startDownload({url: rawUrl});
    };

    // Emby 4.9 implements its Download command by dispatching a click on a
    // detached <a download> element.  Route those media URLs into the native
    // resumable/offline manager instead of Chromium's unmanaged download UI.
    const nativeAnchorDispatch = HTMLAnchorElement.prototype.dispatchEvent;
    if (!nativeAnchorDispatch.__tigerestDownloadHook) {
        const hookedAnchorDispatch = function(event) {
            if (event?.type === 'click' && getNativeDownloadId(this.href)) {
                enqueueNativeDownload(this.href).catch(() => {
                    console.error('Tigerest Theater: unable to start offline download');
                });
                return true;
            }
            return nativeAnchorDispatch.call(this, event);
        };
        hookedAnchorDispatch.__tigerestDownloadHook = true;
        HTMLAnchorElement.prototype.dispatchEvent = hookedAnchorDispatch;
    }

    // As the download manager calls them.
    const STATES = {queued: '等待下载', downloading: '正在下载', paused: '已暂停', completed: '已下载', error: '下载失败', missing: '找不到文件'};

    function formatBytes(value) {
        const bytes = Number(value || 0);
        if (bytes < 1024) return `${bytes} B`;
        if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KiB`;
        if (bytes < 1024 * 1024 * 1024) return `${(bytes / 1024 / 1024).toFixed(1)} MiB`;
        return `${(bytes / 1024 / 1024 / 1024).toFixed(2)} GiB`;
    }

    // On the desktop, downloaded media plays as a local file (localPlayer.js):
    // mpv picks the tracks, and no online service runs. Bundles without the
    // local player (Android, iPad) keep loading the file directly.
    async function playOffline(id, close) {
        const item = await callSystem('downloadInfo', id);
        if (!item || !item.localUrl) return;
        close();
        const title = item.title || item.fileName;
        if (window.tigerestPlayLocalMedia) return window.tigerestPlayLocalMedia([{url: item.localUrl, title}]);
        window.api.player.setVideoOnlyMode(true);
        window.api.player.load(item.localUrl, {
            autoplay: true,
            startMilliseconds: 0
        }, {
            type: 'video',
            title,
            metadata: { Name: title }
        }, null, null);
    }

    function createButton(text, handler, destructive) {
        const button = document.createElement('button');
        button.className = 'raised block emby-button';
        button.textContent = text;
        button.style.margin = '.35em';
        button.style.width = 'auto';
        if (destructive) button.style.background = '#b3261e';
        button.addEventListener('click', handler);
        return button;
    }

    async function openOfflineLibrary() {
        if (window.tigerestIPadApi) return window.tigerestIPadApi.system.openOfflineLibrary();
        await window.apiPromise;
        const motion = window.TigerestMotion;
        document.getElementById('tigerestOfflineLibrary')?.remove();

        const overlay = document.createElement('div');
        overlay.id = 'tigerestOfflineLibrary';
        Object.assign(overlay.style, {
            position: 'fixed', inset: '0', zIndex: '999999', overflow: 'auto', outline: 'none',
            background: 'var(--tgs-backdrop, none), var(--tgs-bg, #10131A)', color: '#eee', padding: 'min(5vw,48px)',
            fontFamily: '-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif'
        });
        for (const [name, value] of [['role', 'dialog'], ['aria-modal', 'true'], ['aria-label', '离线媒体']]) overlay.setAttribute(name, value);
        overlay.tabIndex = -1;
        const opener = document.activeElement;
        const close = () => {
            if (motion) motion.close(overlay, undefined, {whole: true}); else overlay.remove();
            if (opener?.isConnected) opener.focus({preventScroll: true});
            if (window.__tigerestOfflineRender === render) {
                window.__tigerestOfflineRender = null;
            }
        };

        // The page below hears none of the keys: Escape is Back to it.
        overlay.addEventListener('keydown', event => {
            event.stopPropagation();
            if (event.key === 'Escape') { event.preventDefault(); close(); }
            if (event.key !== 'Tab') return;
            const buttons = overlay.querySelectorAll('button'), first = buttons[0], last = buttons[buttons.length - 1], at = document.activeElement;
            if (event.shiftKey ? at === first || at === overlay : at === last) { event.preventDefault(); (event.shiftKey ? last : first)?.focus(); }
        });

        const heading = document.createElement('h1');
        heading.textContent = '离线媒体';
        overlay.appendChild(heading);
        const hint = document.createElement('p');
        hint.textContent = '下载文件只保存在当前客户端用户目录中，不会修改服务器媒体。';
        overlay.appendChild(hint);

        const list = document.createElement('div');
        overlay.appendChild(list);
        overlay.appendChild(createButton('关闭', close));
        document.body.appendChild(overlay);
        overlay.focus({preventScroll: true});
        motion?.open(overlay, {whole: true});

        // The keys are heard while the focus is in here: it does not fall to the
        // page below with the button or the row it stood on.
        const keepFocus = (part, change, next) => {
            const held = document.activeElement, inside = part.contains(held);
            change();
            if (inside && document.activeElement !== held) (held.isConnected ? held : next?.() || overlay).focus({preventScroll: true});
        };

        // A row stays while its download goes on; only the text, the bar and,
        // when the state changes, the buttons are new.
        const rows = new Map();
        const buildRow = () => {
            const row = document.createElement('section'), title = document.createElement('h3'), progress = document.createElement('div'),
                bar = document.createElement('div'), done = document.createElement('div'), controls = document.createElement('div');
            Object.assign(row.style, {
                margin: '1em 0', padding: '1em', borderRadius: '14px', background: 'var(--tgs-glass, #202126)'
            });
            title.style.margin = '0 0 .5em';
            Object.assign(bar.style, {height: '4px', margin: '.6em 0 0', borderRadius: '2px', background: '#ffffff1f', overflow: 'hidden'});
            Object.assign(done.style, {height: '100%', background: 'var(--tgs-accent, #FFB638)', transformOrigin: '0 50%', transform: 'scaleX(0)'});
            controls.style.marginTop = '.6em';
            bar.appendChild(done);
            for (const part of [title, progress, bar, controls]) row.appendChild(part);
            return {row, title, progress, bar, done, controls, state: null};
        };
        const fillRow = ({title, progress, bar, done, controls}, item, changed) => {
            title.textContent = item.title || item.fileName;
            const total = Number(item.total || -1);
            const received = Number(item.received || 0);
            progress.textContent = `${STATES[item.status] || item.status} · ${formatBytes(received)}` +
                (total > 0 ? ` / ${formatBytes(total)}` : '') +
                (item.error ? ` · ${item.error}` : '');
            bar.style.display = total > 0 && item.status !== 'completed' ? '' : 'none';
            done.style.transition = motion && !motion.still() ? 'transform .25s linear' : '';
            done.style.transform = `scaleX(${total > 0 ? Math.min(1, received / total) : 0})`;
            if (changed) keepFocus(controls, () => {
                controls.replaceChildren();
                if (item.status === 'completed' && SUBTITLE_FILE.test(item.fileName || '')) {
                    // A subtitle is not played on its own: show where it was saved.
                    if (window.api.system.revealDownload)
                        controls.appendChild(createButton('打开所在文件夹', () => window.api.system.revealDownload(item.id)));
                } else if (item.status === 'completed') {
                    controls.appendChild(createButton('播放', () => playOffline(item.id, close)));
                } else if (item.status === 'downloading') {
                    controls.appendChild(createButton('暂停', () => window.api.system.pauseDownload(item.id)));
                } else if (item.status === 'paused') {
                    controls.appendChild(createButton('继续', () => window.api.system.resumeDownload(item.id)));
                }
                controls.appendChild(createButton('删除', () => window.api.system.removeDownload(item.id), true));
            }, () => controls.firstChild);
        };
        let shown = null;
        const render = async supplied => {
            const items = supplied || await callSystem('downloads');
            const order = JSON.stringify(items.map(item => item.id)), first = shown === null;
            for (const item of items) {
                if (!rows.has(item.id)) rows.set(item.id, buildRow());
                const entry = rows.get(item.id), state = JSON.stringify([item.status, item.fileName]);
                fillRow(entry, item, state !== entry.state);
                entry.state = state;
            }
            if (order === shown) return;
            shown = order;
            const ids = new Set(items.map(item => item.id));
            for (const id of [...rows.keys()]) if (!ids.has(id)) rows.delete(id);
            const place = () => keepFocus(list, () => {
                list.replaceChildren();
                if (!items.length) {
                    const empty = document.createElement('p');
                    empty.textContent = '暂无离线媒体。请在媒体详情页使用下载按钮。';
                    list.appendChild(empty);
                }
                for (const item of items) list.appendChild(rows.get(item.id).row);
            });
            if (first || !motion) { place(); motion?.arrive(list.children); return; }
            const names = new Map(items.map(item => [rows.get(item.id).row, item.id]));
            motion.flow(list, row => names.get(row), place);
        };

        window.__tigerestOfflineRender = render;
        await render();
        const system = window.api.system;
        if (system.downloadsChanged && !system.__tigerestOfflineConnected) {
            system.__tigerestOfflineConnected = true;
            system.downloadsChanged.connect(items => {
                const activeRender = window.__tigerestOfflineRender;
                if (typeof activeRender === 'function') activeRender(items);
            });
        }

        // Very small files can finish between the initial render and signal
        // connection.  Refresh once after wiring the listener so their final
        // state and Play action are visible without reopening this overlay.
        setTimeout(() => {
            if (document.body.contains(overlay)) render();
        }, 500);
    }

    window.tigerestOpenOfflineLibrary = openOfflineLibrary;

    // localPlayer.js ends its own playback; it is injected after this script.
    window.apiPromise.then(api => {
        if (!window.tigerestPlayLocalMedia && api.player && api.player.stopped) {
            api.player.stopped.connect(() => api.player.setVideoOnlyMode(false));
        }
    });
})();
