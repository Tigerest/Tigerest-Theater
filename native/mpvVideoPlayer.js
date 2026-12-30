/* eslint-disable indent */
(function() {
    function getMediaStreamAudioTracks(mediaSource) {
        return mediaSource.MediaStreams.filter(function (s) {
            return s.Type === 'Audio';
        });
    }

    const CREDENTIAL_KEY = /^(api_key|apikey|x-emby-token|x-mediabrowser-token)$/i;

    // A server can take a long time over the first reads (a sleeping disk, a
    // seek for the index at the end of an MKV or MP4). Reports show single reads
    // of 15-29 s, which added up past the old 30 s limit. mpv keeps waiting on a
    // server that never answers, so this is also how long such a server takes
    // to be reported.
    const STARTUP_TIMEOUT_MS = 75000;

    // Past that deadline a slow server is told from a dead one by asking it for
    // the first bytes of the file: mpv gives no sign of progress while it reads
    // the header or looks for the resume position. Reports show 7-23 of 25 MB of
    // embedded fonts received when the deadline ended the load; at 100 KB/s they
    // take over 4 minutes.
    const SLOW_SERVER_LIMIT_MS = 300000;
    const SERVER_PROBE_BYTES = 65536;
    const SERVER_PROBE_TIMEOUT_MS = 15000;
    const SERVER_PROBE_INTERVAL_MS = 20000;
    // As every client says it (tests/fixtures/wait-words.json).
    const SLOW_NOTICE = '影片送得很慢，请检查一下网络和服务器。可以再等等，或者按 Esc 就能开溜';

    // Asking for a transcode, a playlist or a live channel would start work on
    // the server, so only plain files are asked for.
    function canProbe(options) {
        const source = options.mediaSource;
        if (options.playMethod === 'Transcode' || source?.IsInfiniteStream || source?.LiveStreamId ||
            /\.m3u8(\?|$)/i.test(options.url)) return false;
        let url;
        try { url = new URL(options.url); } catch (error) { return false; }
        // A page may not ask an address with a login in it, nor a plain one from a
        // secure page (the desktop allows that): no answer would say nothing of the server.
        const {isAndroid, isIPad} = window.api?.system || {};
        return /^https?:$/.test(url.protocol) && !url.username && !url.password &&
            !((isAndroid || isIPad) && url.protocol === 'http:' && window.location?.protocol === 'https:');
    }

    // Resolves with the number of bytes the server sent before the signal aborted.
    async function probeServer(url, signal) {
        let bytes = 0;
        try {
            const response = await fetch(url,
                {headers: {Range: `bytes=0-${SERVER_PROBE_BYTES - 1}`}, cache: 'no-store', signal});
            if (!response.ok) return 0;
            const reader = response.body.getReader();
            while (bytes < SERVER_PROBE_BYTES) {
                const {done, value} = await reader.read();
                if (done) break;
                bytes += value.length;
            }
            return bytes;
        } catch (error) {
            if (bytes || signal.aborted) return bytes;
        }
        try {
            // Another host that does not share its answers with the page still gives one.
            const response = await fetch(url, {mode: 'no-cors', cache: 'no-store', signal});
            return response.ok || response.type === 'opaque' ? 1 : 0;
        } catch (error) {
            return 0;
        }
    }

    // mpv's own words, where the connection was not what went wrong.
    const MPV_SAYS = {
        'loading failed': '播放器打不开这个视频',
        'unrecognized file format': '播放器认不出收到的内容：可能不是视频，或者文件不完整',
        'no audio or video data played': '播放器打开了这个视频，但没有放出画面和声音：可能文件里没有，也可能数据没有传完整',
        'video output initialization failed': '播放器没能打开画面输出',
        'audio output initialization failed': '播放器没能打开声音输出'
    };
    // What the desktop player says of a file it could not open: "loading failed", and
    // after it what went wrong on the way to the server, if anything did. Returns what
    // to tell the viewer, and whether the connection failed: then the same is worth a
    // second try before a transcode, which mostly has to come over the same connection.
    // Not always: a server may send the player on to a cloud drive that it cannot reach.
    // later: nothing is wrong with the film, only the moment. It may be tried as often as the viewer likes.
    function describeFailure(error, waitedMs) {
        if (/^正在通话/.test(String(error))) return {text: String(error), again: true, later: true};   // iPhone, iPad
        const cause = /^loading failed: (.+)$/.exec(String(error))?.[1];
        if (!cause) return {text: MPV_SAYS[error] || String(error || '未知错误'), again: false};
        const status = Number(/^HTTP error (\d+)/.exec(cause)?.[1]);
        if (status) {
            return {text: `服务器没有给出这个视频（HTTP ${status}）${status === 401 || status === 403 ? '：没有权限，或者登录已经失效'
                : status === 404 ? '：服务器上找不到这个文件' : status >= 500 ? '：服务器出错了' : ''}`, again: false};
        }
        const advice = '可以稍后再试，或者换一个网络；如果开着代理或 VPN，也可以开关一下再试';
        if (/^Timeout was reached/.test(cause)) {
            const seconds = Math.round(waitedMs / 1000);
            return {text: `播放器连不上视频所在的服务器，等了 ${seconds} 秒没有回应。网页还能打开，不代表新的连接也能连上。${advice}`, again: true};
        }
        if (/^Could not connect/.test(cause)) return {text: `播放器连不上视频所在的服务器。${advice}`, again: true};
        if (/^Could not resolve/.test(cause)) return {text: '播放器查不到服务器的地址（域名解析失败）。请检查网络和 DNS 设置，再试一次', again: true};
        if (/SSL|certificate/i.test(cause)) return {text: `播放器和服务器之间没能建立加密连接（${cause}）。请检查服务器的证书和电脑的时间`, again: true};
        return {text: `播放器和服务器之间的连接断了（${cause}）。${advice}`, again: true};
    }

    // Emby returns same-server stream URLs without credentials when
    // AddApiKeyToDirectStreamUrl is off. Add the session token for the item's
    // own server only; the native player moves it from the URL into a header.
    // Jellyfin builds its own URLs with the parameter its version accepts;
    // a missing one is added as ApiKey, the only name Jellyfin 12 still reads.
    function authorizedStreamUrl(url, item, connectionManager) {
        let apiClient;
        try {
            apiClient = (item?.ServerId && connectionManager?.getApiClient?.(item.ServerId)) || window.ApiClient;
        } catch (error) {
            apiClient = window.ApiClient;
        }
        const token = apiClient?.accessToken?.();
        let target, server;
        try {
            target = new URL(url);
            server = new URL(apiClient?.serverAddress?.());
        } catch (error) {
            return url;
        }
        if (!token || target.origin !== server.origin) return url;
        for (const key of target.searchParams.keys()) {
            if (CREDENTIAL_KEY.test(key)) return url;
        }
        const hash = url.indexOf('#');
        const base = hash < 0 ? url : url.slice(0, hash);
        const separator = !base.includes('?') ? '?' : /[?&]$/.test(base) ? '' : '&';
        const parameter = window.TigerestServer?.tokenParameter?.() || 'api_key';
        return base + separator + parameter + '=' + encodeURIComponent(token) + (hash < 0 ? '' : url.slice(hash));
    }
    window._tigerestAuthorizedStreamUrl = authorizedStreamUrl;

    // Emby marks a detected intro with IntroStart / IntroEnd chapter markers.
    // Returns it in seconds on the item's timeline, or null.
    function introMarker(options) {
        // A transcode that starts at an offset runs on its own clock.
        if (options?.transcodingOffsetTicks) return null;
        const chapters = options?.mediaSource?.Chapters || options?.item?.Chapters || [];
        let start, end;
        chapters.forEach((chapter, index) => {
            if (chapter.MarkerType === 'IntroStart') {
                start = chapter.StartPositionTicks;
                // Emby's own reading: the next chapter ends an intro that has no end marker.
                if (index < chapters.length - 1) end = chapters[index + 1].StartPositionTicks;
            } else if (chapter.MarkerType === 'IntroEnd') {
                end = chapter.StartPositionTicks;
            }
        });
        return start >= 0 && end > start ? {start: start / 1e7, end: end / 1e7} : null;
    }

    // The start of a film on the desktop. From the click to the first picture the screen is black and says how far it
    // is (PlayerComponent::expectPlayback), and the viewer can go back at every moment: also while only the page's
    // playback manager knows of the film, which cannot be told to let it be. So it is remembered here until play() comes.
    // The players of the phone and the iPad start in black as well and do most of it themselves: the phone's only hears
    // that a film comes, and the iPad's not even that (it has no expectPlayback).
    const start = window.TigerestStart = (() => {
        const DIALOG = '.dialogContainer,dialog,.MuiModal-root,[role="dialog"],[role="alertdialog"]';
        let film = {}, left = null, heard = null, watch = null;
        let black = false, over = -Infinity, shown = false, style = null;
        // The episode that plays, or that has just run to its end: the one after it has a line of its own.
        let last = null;
        const place = item => item?.Type === 'Episode' && item.SeriesId && item.IndexNumber > 0
            ? {series: item.SeriesId, season: Number(item.ParentIndexNumber) || 0, first: item.IndexNumber, last: item.IndexNumberEnd || item.IndexNumber, over: 0} : null;
        function follows(item) {
            const next = place(item);
            return !!next && !!last && next.series === last.series && (!last.over || Date.now() - last.over < 15000) &&
                (next.season === last.season ? next.first === last.last + 1 : next.season === last.season + 1 && next.first === 1);
        }
        // The page's own ring (Emby and Jellyfin have the same) would turn beside this one until the page is dark.
        function hideRing(on) {
            if (on && !style && document.head) {
                style = document.createElement('style');
                style.textContent = 'html.tigerest-starting .docspinner { visibility: hidden !important; }';
                document.head.appendChild(style);
            }
            document.documentElement?.classList.toggle('tigerest-starting', on);
        }
        // From the beginning on: a local file starts without a word of the page, and its black takes the buttons too.
        function listen() {
            const player = window.api?.player;
            if (typeof player?.expectPlayback !== 'function') return null;
            if (heard === player) return player;
            heard = player;
            player.startLeft?.connect(unanswered => {
                api.onLeft?.();
                // Its address is on the way to mpv: as if it had been there a moment earlier.
                if (film.begun) player.stop();
                else left = film;
                if (unanswered === true) window.TigerestLocalPlayer?.notify?.('服务器一直没有回应，请稍后再试');
            });
            player.startBlackChanged?.connect(on => { black = Boolean(on); if (!black) over = Date.now(); hideRing(black); });
            player.windowVisible?.connect(visible => { shown = Boolean(visible); });
            return player;
        }
        function tell(coming, item) {
            const player = listen();
            if (!player) return false;
            watch?.disconnect();
            watch = null;
            // It came to nothing after the viewer had left it. What is played next is not that one.
            if (!coming && left === film) { left = null; film = {}; }
            // Only the desktop says when its black is over.
            hideRing(coming && !!player.startBlackChanged);
            player.expectPlayback(coming, coming && follows(item));
            // A question or an error of the page about the film has to be seen. Once mpv has it, this ends nothing.
            if (coming && typeof MutationObserver === 'function' && document.body) {
                watch = new MutationObserver(changes => {
                    if (changes.some(change => [...change.addedNodes].some(node => node.matches?.(DIALOG)))) tell(false);
                });
                watch.observe(document.body, {childList: true});
            }
            return true;
        }
        const api = {
            listen, tell,
            // A remote's or gamepad's buttons are for the black then, which takes them itself (onHostInput in webview.qml).
            // Back ends it, and the page may hear of that before it hears of the button.
            takesInput: () => !shown && (black || Date.now() - over < 300),
            // Pressed on a page of the client, which does not know yet what it leads to.
            click() { film = {}; return tell(true); },
            // The playback manager asks the server for this one now.
            request(id, item) {
                // It is what the viewer has turned away from already.
                if (left && left === film && !film.id) { film.id = id; return; }
                if (left?.id === id) left = null;
                if (film.id || film.begun || left === film) film = {};
                film.id = id;
                tell(true, item);
            },
            // It is on its way to mpv, or has come to its end. The viewer who ended it starts anew.
            plays(item) { last = place(item); },
            ended(whole) { if (!whole) last = null; else if (last) last.over = Date.now(); },
            // play() brings the film. Whether the viewer has left it: 'now', or 'before' when another was asked for since.
            wasLeft(id) {
                const gone = left && (left === film ? 'now' : left.id && left.id === id ? 'before' : '');
                if (gone) left = null;
                if (gone === 'now' || film.begun) film = {};
                if (!gone) film.begun = true;
                return gone;
            }
        };
        return api;
    })();

    class mpvVideoPlayer {
        constructor({ events, loading, appRouter, globalize, appHost, appSettings, confirm, dashboard, connectionManager, ServerConnections, playbackManager, requests }) {
            this.events = events;
            // Passed by Jellyfin's plugin manager only.
            this.playbackManager = playbackManager;
            // Jellyfin's plugin manager passes the same API client registry as ServerConnections.
            this.connectionManager = connectionManager || ServerConnections;
            this.loading = loading;
            this.appRouter = appRouter;
            this.globalize = globalize;
            this.appHost = appHost;
            this.appSettings = appSettings;

            this.setTransparency = dashboard.default.setBackdropTransparency.bind(dashboard);

            // Emby's playback manager, for these two alone: it asks the server about a film before it calls play().
            if (requests) {
                events.on(requests, 'playbackrequest', (event, player, state) => {
                    // A trailer of the web has no number: it plays in the page, with the page's own player. Nothing here would
                    // hear of it, and the sign would stay over the picture.
                    const item = state?.NowPlayingItem;
                    const elsewhere = !!player && player !== this && (player.isLocalPlayer === false || !!player.canPlayMediaType?.('Video'));
                    if (item?.MediaType === 'Video' && item.Id && !state.IsBackgroundPlayback && !elsewhere) start.request(String(item.Id), item);
                });
                events.on(requests, 'playbackcancelled', () => start.tell(false));
            }
            start.onLeft = () => this.loading.hide();
            start.listen();

            /**
             * @type {string}
             */
            this.name = 'MPV Video Player';
            /**
             * @type {string}
             */
            this.type = 'mediaplayer';
            /**
             * @type {string}
             */
            this.id = 'mpvvideoplayer';
            this.syncPlayWrapAs = 'htmlvideoplayer';
            this.priority = -1;
            this.useFullSubtitleUrls = true;
            /**
             * @type {boolean}
             */
            this.isLocalPlayer = true;
            /**
             * @type {boolean}
             */
            this.isFetching = false;

            /**
             * @type {HTMLDivElement | null | undefined}
             */
            this._videoDialog = undefined;
            /**
             * @type {number | undefined}
             */
            this._subtitleTrackIndexToSetOnPlaying = undefined;
            /**
             * @type {number | null}
             */
            this._audioTrackIndexToSetOnPlaying = undefined;
            /**
             * @type {boolean | undefined}
             */
            this._showTrackOffset = undefined;
            /**
             * @type {number | undefined}
             */
            this._currentTrackOffset = undefined;
            /**
             * @type {string[] | undefined}
             */
            this._supportedFeatures = undefined;
            /**
             * @type {string | undefined}
             */
            this._currentSrc = undefined;
            /**
             * @type {boolean | undefined}
             */
            this._started = undefined;
            /**
             * @type {boolean | undefined}
             */
            this._timeUpdated = undefined;
            /**
             * @type {number | null | undefined}
             */
            this._currentTime = undefined;
            /**
             * @private (used in other files)
             * @type {any | undefined}
             */
            this._currentPlayOptions = undefined;
            /**
             * @type {any | undefined}
             */
            this._lastProfile = undefined;
            /**
             * @type {number | undefined}
             */
            this._duration = undefined;
            /**
             * @type {boolean}
             */
            this._paused = false;
            /**
             * @type {int}
             */
            this._volume = 100;
            this._volumeInitialized = false;
            /**
             * @type {boolean}
             */
            this._muted = false;
            /**
             * @type {float}
             */
            this._playRate;
            /**
             * @type {boolean}
             */
            this._hasConnection = false;
            this._sessionActive = false;
            this._sessionId = 0;
            this._nativeStopRequested = false;
            this._nativeStopPromise = null;
            this._completeNativeStop = null;
            this._windowSessionActive = false;
            this._windowSessionWaits = false;
            this._startupTimer = null;
            this._load = {answer: null};                   // of each play(): what the viewer answered about it
            this._errorHandling = false;
            this._retriedUrl = null;
            this._bufferingPercent = 0;
            this._bufferingProgressAt = null;
            /**
             * @type {Array<{start: number, end: number}>}
             */
            this._bufferedRanges = [];

            /**
             * @private
             */
            this.onBufferedRangesUpdated = (ranges) => {
                this._bufferedRanges = ranges;
            };

            /**
             * @private
             */
            this.onEnded = () => {
                start.ended(true);
                // MPV has already ended the file. Emby's synchronous stopped
                // handlers can call stop() again while this signal is being
                // delivered, which deadlocks a native macOS VO teardown.
                this._nativeStopRequested = true;
                const endedSessionId = this._sessionId;
                if (this.onEndedInternal() && this._sessionId === endedSessionId) {
                    this.removeMediaDialog(true, true);
                }
            };

            this.onCanceled = () => {
                console.log('[MPV Signal] canceled');
                start.ended(false);
                // CLOSE_WIN/Escape/q already issued stop inside mpv. Mark it
                // before notifying Emby so its cleanup cannot send a second
                // synchronous stop into the terminating native VO.
                this._nativeStopRequested = true;
                const canceledSessionId = this._sessionId;
                if (this._sessionActive) this.declineNextItem();
                if (this.onEndedInternal({playNext: false, resetPlayQueue: true})) {
                    // Native Escape/UOSC stop bypasses the web player's stop()
                    // method.  Explicit user cancellation must also opt out of
                    // Emby's default next-track behavior or playback relaunches
                    // immediately after the native window is hidden.
                    if (this._sessionId === canceledSessionId)
                        this.removeMediaDialog();
                }
            };

            this.onStopped = () => {
                console.log('[MPV Signal] stopped');
                this._completeNativeStop?.();
            };
            this.onNativeError = (error) => {
                // END_FILE_ERROR has already ended the native file. Desktop
                // emits error without stopped; do not wait on an idle-core stop.
                this._nativeStopRequested = true;
                this._completeNativeStop?.();
                this.onError(error);
            };
            // Chosen in the player's own menu: the page's playback manager takes it, see inputPlugin.js.
            const takeTrack = (type, index) => {
                if (!window.tigerestSelectTrack?.(type, Number(index))) this['set' + type + 'StreamIndex'](Number(index));
            };
            this.onAudioStreamRequested = index => takeTrack('Audio', index);
            this.onSubtitleStreamRequested = index => takeTrack('Subtitle', index);
            this.onBuffering = (percent) => {
                console.log(`[MPV Signal] buffering: ${percent}`);
                // mpv reports rising percentages only while it refills its
                // cache after the first frame: data is arriving.
                if (percent > this._bufferingPercent) this._bufferingProgressAt = Date.now();
                this._bufferingPercent = percent;
            };
            this.onStateChanged = (newState, oldState) => console.log(`[MPV Signal] stateChanged: ${oldState} -> ${newState}`);
            this.onVideoPlaybackActive = (active) => console.log(`[MPV Signal] videoPlaybackActive: ${active}`);
            this.onWindowVisible = (visible) => {
                this._videoCoversPage = visible;
                console.log(`[MPV Signal] windowVisible: ${visible}`);
            };
            this.onVideoRectangleChanged = () => console.log('[MPV Signal] onVideoRecangleChanged');
            this.onMetadata = (meta) => console.log(`[MPV Signal] onMetaData: ${meta?.Name || meta?.name || 'media'}`);
            this.onVolumeChanged = (value) => {
                const volume = Number(value);
                if (!this._volumeInitialized || !Number.isFinite(volume) || volume < 0) return;
                const changed = this._volume !== volume;
                this._volume = volume;
                this.saveVolume(volume / 100);
                if (changed) this.events.trigger(this, 'volumechange');
            };

            /**
             * @private
             */
            this.onTimeUpdate = (time) => {
                if (time && !this._timeUpdated) {
                    this._timeUpdated = true;
                }
                // Some report 0 before the first picture: until then it is where it will begin, and nothing plays that could
                // be seeked (Jellyfin skips an intro at such a report).
                if (!this._timeUpdated) return;

                this._currentTime = time;
                this.events.trigger(this, 'timeupdate');
            };

            /**
             * @private
             */
            this.onPlaying = () => {
                this.clearStartupTimer();
                this._retriedUrl = null;
                if (!this._started) {
                    this._started = true;

                    this.loading.hide();

                    this.setPlaybackRate(this.getPlaybackRate());

                    // Hide backdrop when playback starts
                    const dlg = this._videoDialog;
                    if (dlg) {
                        dlg.style.backgroundImage = '';
                    }

                    const useUoscPlaybackUi = jmpInfo.settings?.mpv?.enableUosc !== false;
                    if (useUoscPlaybackUi) {
                        // libmpv/uosc owns the entire playback surface. Keep the
                        // Emby page alive underneath it solely for playback state,
                        // progress reporting, stream selection and SyncPlay events.
                        if (dlg) {
                            dlg.style.zIndex = 'unset';
                        }
                    } else if (this._currentPlayOptions?.fullscreen) {
                        // Disabling uosc is an explicit fallback to Emby's HTML OSD.
                        this.appRouter.showVideoOsd();
                    }
                    window.api.player.setVideoRectangle(0, 0, 0, 0);
                }

                if (this._paused) {
                    this._paused = false;
                    this.events.trigger(this, 'unpause');
                }

                this.events.trigger(this, 'playing');
            };

            /**
             * @private
             */
            this.onPause = () => {
                // An explicit native pause is a valid user state, including
                // preparation completed while the user chose to stay paused.
                this.clearStartupTimer();
                this._paused = true;
                // For Syncplay ready notification
                this.events.trigger(this, 'pause');
            };

            this.onWaiting = () => {
                this.events.trigger(this, 'waiting');
            };

            /**
             * @private
             * Asks the viewer. What a play() still waiting is to do: {retried: play() of the second try}, or
             * {over: true} when nothing more comes of this load; answered: it is to say so at once.
             */
            this.onError = (error) => {
                if (!this._errorHandling) { this._errorHandling = true; this._load.answer = this.handleError(error); }
                return this._load.answer;
            };
            this.handleError = async (error) => {
                window.TigerestWatch?.failed?.();
                start.tell(false);
                this.clearStartupTimer();
                this.loading.hide();
                this._sessionActive = false;
                this.requestNativeStop();
                this.removeMediaDialog();
                console.error(`media error: ${error}`);
                const failure = describeFailure(error, Date.now() - this._loadStartedAt), session = this._sessionId;
                const url = this._currentPlayOptions?.url, retried = !!url && this._retriedUrl === url, again = failure.again && (!retried || failure.later === true);
                this._retriedUrl = null;

                const jellyfin = window.TigerestServer?.isJellyfin?.() === true;
                // Music was started from elsewhere while the question was open: Jellyfin would empty its queue, or go on
                // with this film in its place. The player from before the film is still named when it plays no more.
                const elsewhere = () => {
                    const current = this.playbackManager?._currentPlayer;
                    return !!current && current !== this && (!this._hasConnection || current !== this._playerBefore || current.currentSrc?.() != null);
                };
                // Nothing more comes of it: the end of playback, as if it had been stopped. An 'error' would have the
                // server's page open a dialog of its own or go on to the next item, and the viewer has answered already.
                const end = () => {
                    if (this._sessionId !== session || !this._currentPlayOptions || elsewhere()) return;   // another film by now
                    this._sessionActive = true;
                    this.declineNextItem();
                    this.onEndedInternal({playNext: false, resetPlayQueue: true});
                };
                const over = () => {
                    // Jellyfin hears of no stop before play() has answered while it changes the stream of what plays, and
                    // where another player was before: that one would stay its current player and take no other film.
                    if (jellyfin && this._awaited === session && (this._streamChange || this._playerBefore && this._playerBefore !== this) && !elsewhere()) {
                        setTimeout(end);
                        return {over: true, answered: true};
                    }
                    end();
                    return {over: true};
                };

                try {
                    await confirm({
                        title: '无法播放',
                        text: `${failure.text.replace(/。$/, '')}。${again ? '' : failure.again ? '已经重试过一次。要改让服务器转码后再试吗？' : '要让服务器转码后再试一次吗？'}`,
                        cancelText: '取消',
                        confirmText: again ? '重试' : '转码重试'
                    });
                } catch (ex) {
                    return over();
                }
                if (again) {
                    // It may have been ended from elsewhere.
                    if (this._sessionId !== session || !this._hasConnection || !this._currentPlayOptions || elsewhere()) return over();
                    this._retriedUrl = failure.later && !retried ? null : url;
                    const change = this._streamChange, second = this.play(this._currentPlayOptions);
                    this._streamChange = change;
                    second.catch(ex => console.error('[MPV] retry failed:', ex));
                    return {retried: second};
                }
                if (this._sessionId !== session || elsewhere()) return {over: true};
                // The page asks for another stream of the same film now, as when the viewer takes another quality.
                this._handedOver = true;
                start.click();
                // Both servers show a text for their own name of it only.
                this.events.trigger(this, 'error', [{type: jellyfin ? 'MEDIA_DECODE_ERROR' : 'mediadecodeerror'}]);
            };

            this.onDuration = (duration) => {
                this._duration = duration;
                // mpv knows the duration once it has opened the file.
                if (Number(duration) > 0) this._mediaOpened = true;
            };
        }

        currentSrc() {
            return this._currentSrc;
        }

        async play(options) {
            this._streamChange = this._sessionActive || this._handedOver === true;  // another stream of what plays: nothing stopped it before
            this._handedOver = false;
            this._playerBefore = this.playbackManager?._currentPlayer;
            const previousStop = this._nativeStopPromise;
            if (previousStop) {
                try { await previousStop; }
                finally { if (this._nativeStopPromise === previousStop) this._nativeStopPromise = null; }
            }
            // The last moment at which it can still be left out: from here on the address is on its way.
            const left = options.fullscreen && start.wasLeft(String(options.item?.Id));
            if (left === 'now') return this.declineLeft(options);
            // The other film has the playback manager by now: a word about this one would be taken for one about that.
            if (left) return new Promise(() => {});
            this.clearStartupTimer();
            this.loading.hide();
            this._started = false;
            this._timeUpdated = false;
            this._currentTime = null;
            this._bufferedRanges = [];
            this._bufferingPercent = 0;
            this._bufferingProgressAt = null;
            this._mediaOpened = false;
            this._sessionActive = true;
            this._sessionId += 1;
            this._loadStartedAt = Date.now();
            this._nativeStopRequested = false;
            this._nativeStopPromise = null;
            this._errorHandling = false;
            const session = this._awaited = this._sessionId, load = this._load = {answer: null};

            if (!this._windowSessionActive && window.api.window) {
                this._windowSessionActive = true;
                this._windowSessionWaits = false;
                window.api.window.beginPlaybackSession();
                // Not for the same film in another quality: by then somebody may have left full screen.
                if (options.fullscreen === true) window.api.window.requestPlaybackFullScreen();
            }

            window.TigerestCommunityAccount?.current?.keepUser();
            this.resetSubtitleOffset();
            // The desktop has a sign of its own for the time until the first picture; two would turn side by side.
            if (options.fullscreen) {
                if (!start.tell(true, options.item)) this.loading.show();
                start.plays(options.item);
            }
            window.TigerestFaultReports?.setPlayback({
                itemId: options.item?.Id, serverId: options.item?.ServerId, mediaSourceId: options.mediaSource?.Id
            });
            this.startStartupTimer();
            try {
                const elem = await this.createMediaElement(options);
                await this.setCurrentSrc(elem, options);
                if (this._awaited === session) this._awaited = null;
            } catch (error) {
                // The player may have said already what is wrong, and the viewer is being asked: what comes of that counts.
                // The word of a load that is being tried again by now is not about the second try.
                const answer = await (this._sessionId !== session && load.answer || this.onError(error?.message || error));
                if (answer?.retried) return answer.retried;
                // The server's page knows already. To it a play() that fails now is a new error of whatever is current:
                // it would play the declined film as a transcode, or stop the one that was started meanwhile.
                if (answer?.over) return answer.answered ? undefined : new Promise(() => {});
                throw error;
            }
        }

        /**
         * The viewer went back to the page while the server was being asked for
         * this film. It does not begin then: for the page's playback manager it
         * is stopped at the moment it starts, where it would have begun.
         * @private
         */
        async declineLeft(options) {
            console.log('[MPV] The viewer had left before the server answered');
            this.loading.hide();
            this._started = this._timeUpdated = this._handedOver = false;
            this._sessionActive = true;
            this._nativeStopRequested = true;
            const session = ++this._sessionId;
            this._currentPlayOptions = options;
            this._currentSrc = options.url;
            this._currentTime = (options.playerStartPositionTicks || 0) / 10000 || null;
            setTimeout(() => { if (this._sessionId === session) this.onCanceled(); });
        }

        clearStartupTimer() {
            this._startupCheckId = (this._startupCheckId || 0) + 1;
            if (this._startupTimer != null) {
                clearTimeout(this._startupTimer);
                this._startupTimer = null;
            }
            this._startupUrl = null;
            this._startupProbe?.abort();
            this._startupProbe = null;
            this._slowNotice?.remove();
            this._slowNotice = null;
            if (this._slowOsd) {
                this._slowOsd = false;
                window.api.player.showOsdText('', 0);
            }
        }

        /**
         * Tells that a slow load is still being waited for, and lets the user
         * end the wait. The Android and iPhone/iPad players cover the page and
         * show their own loading sign; leaving the player ends the wait there.
         * @private
         */
        showSlowNotice(stopWaiting) {
            const {system, player} = window.api;
            if (system?.isAndroid || system?.isIPad) return;
            if (this._videoCoversPage && typeof player.showOsdText === 'function') {
                // Another quality of what plays, or a file whose first picture is out:
                // the page cannot be seen. Lasts until the next time the server is asked.
                this._slowOsd = true;
                player.showOsdText(SLOW_NOTICE, SERVER_PROBE_INTERVAL_MS + SERVER_PROBE_TIMEOUT_MS);
                return;
            }
            // On the desktop the page is black: what is awaited, how fast it comes and how to leave stands there already.
            if (this._slowNotice || typeof player.expectPlayback === 'function') return;
            const notice = this._slowNotice = document.createElement('div');
            notice.className = 'tigerest-slow-start';
            notice.setAttribute('role', 'status');
            notice.lang = 'zh-CN';
            notice.style.cssText = 'position:fixed;left:50%;bottom:48px;transform:translateX(-50%);z-index:100000;' +
                'box-sizing:border-box;max-width:min(560px,calc(100vw - 32px));display:flex;align-items:center;gap:16px;' +
                'padding:10px 10px 10px 18px;border-radius:12px;background:#141d2bee;border:1px solid #3a4b62;' +
                'color:#e9eff8;font-size:14px;line-height:1.5;box-shadow:0 12px 40px #0008';
            const text = document.createElement('span');
            // The button beside it is the way out.
            text.textContent = SLOW_NOTICE.split('。')[0];
            const button = document.createElement('button');
            button.type = 'button';
            button.textContent = '不等了';
            button.style.cssText = 'flex:none;padding:6px 14px;border:0;border-radius:8px;background:#ffffff24;' +
                'color:inherit;font:inherit;cursor:pointer';
            button.addEventListener('click', stopWaiting);
            notice.append(text, button);
            document.body.appendChild(notice);
        }

        startStartupTimer() {
            this.clearStartupTimer();
            const startupSessionId = this._sessionId;
            const startupCheckId = this._startupCheckId;
            const startedAt = Date.now();
            let preparing = false;
            let nativeDelayMs = 0;
            let graceUsed = false;
            // Bytes the server sent when it was last asked; null: not asked.
            let serverBytes = null;
            const isCurrent = () => this._sessionId === startupSessionId &&
                this._startupCheckId === startupCheckId && this._sessionActive && !this._started;
            const fail = () => {
                if (!isCurrent()) return;
                const waited = `播放器启动超时（${Math.round((Date.now() - startedAt) / 1000)} 秒）`;
                const {isAndroid, isIPad} = window.api?.system || {};
                // Where the player of this platform has its lower qualities; the Android one has none.
                const lower = isAndroid ? '' : isIPad ? '在播放器的「码率」里选低一些' : '在播放菜单的「流媒体品质」里选低一些的码率';
                let message = waited;
                if (preparing) message = 'RIFE 准备超时，请重试播放';
                else if (serverBytes === 0) {
                    message = `${waited}：服务器没有传来视频数据。请检查网络和服务器，或稍后再试`;
                } else if (!this._mediaOpened) {
                    // Still opening: the file's header (an MKV with many embedded
                    // fonts can need megabytes of it) has not arrived yet.
                    message = `${waited}：视频文件一直没有打开，服务器传来的数据太慢。可以${lower && `${lower}，或`}稍后再试`;
                } else if (serverBytes) {
                    // A file without an index is read from its start to the resume position.
                    const resumed = this._currentPlayOptions?.playerStartPositionTicks > 0;
                    message = `${waited}：视频已经打开，但一直没有开始播放，可能是服务器传来的数据太慢。${resumed
                        ? '有些文件从中间继续播放时要先读完前面的内容，可以从头播放' : '可以稍后再试'}${lower && `，或${lower}`}`;
                }
                window.TigerestFaultReports?.record({kind: 'startup-timeout', message, nativeDelayMs,
                    elapsedMs: Date.now() - startedAt});
                this.onError(message);
            };
            const waitForServer = async () => {
                const url = this._startupUrl;
                if (preparing || !url || typeof fetch !== 'function' ||
                    Date.now() - startedAt >= SLOW_SERVER_LIMIT_MS) {
                    fail();
                    return;
                }
                const asked = Date.now();
                const probe = this._startupProbe = new AbortController();
                this._startupTimer = setTimeout(() => probe.abort(), SERVER_PROBE_TIMEOUT_MS);
                const bytes = await probeServer(url, probe.signal);
                probe.abort();
                if (!isCurrent()) return;
                clearTimeout(this._startupTimer);
                this._startupTimer = null;
                serverBytes = bytes;
                // Kept in the diagnostic log: it tells a slow line from a stuck player.
                console.log(`[MPV] Not playing after ${Math.round((asked - startedAt) / 1000)} s (${this._mediaOpened
                    ? 'file opened' : 'file not opened'}); the server sent ${bytes} bytes in ${Date.now() - asked} ms`);
                if (!bytes) {
                    fail();
                    return;
                }
                this.showSlowNotice(fail);
                this._startupTimer = setTimeout(check, SERVER_PROBE_INTERVAL_MS);
            };
            const check = async () => {
                if (!isCurrent()) return;
                this._startupTimer = null;
                const player = window.api.player;
                // Keep normal startup bounded. Only a growing cache or the
                // native startup hold can extend it, and neither a hung bridge
                // nor a stale native clock can wait forever (worker: 950 s;
                // first-frame gate: 15 s).
                if (Date.now() - startedAt >= 1000000) {
                    fail();
                    return;
                }
                // A slow server can show the first frame near the deadline and
                // still be refilling the cache. Keep waiting while the cache
                // grows; one that stops filling still times out.
                const progressAt = this._bufferingProgressAt;
                if (progressAt != null && Date.now() - progressAt < 10000) {
                    this._startupTimer = setTimeout(check, 10000);
                    return;
                }
                if (!player.rifeExtensionStatus) {
                    await waitForServer();
                    return;
                }
                // The native side answers at once unless its main thread is
                // frozen. Playback queued behind such a freeze usually starts
                // right after it, so wait for the answer (bounded) instead of
                // stopping a load that is about to succeed.
                const asked = Date.now();
                this._startupTimer = setTimeout(fail, 90000);
                let status;
                try {
                    status = await player.rifeExtensionStatus();
                } catch (_) {
                    fail();
                    return;
                }
                if (!isCurrent()) return;
                clearTimeout(this._startupTimer);
                this._startupTimer = null;
                nativeDelayMs = Math.max(nativeDelayMs, Date.now() - asked);
                const runtime = status?.runtime;
                if (runtime?.startupWaiting === true &&
                    Number.isFinite(runtime.preparationElapsedMs) &&
                    runtime.preparationElapsedMs >= 0 && runtime.preparationElapsedMs < 980000) {
                    preparing = true;
                    this._startupTimer = setTimeout(check, 5000);
                } else if (Date.now() - asked > 1500 && !graceUsed) {
                    // The answer was late: the native side has just resumed.
                    graceUsed = true;
                    this._startupTimer = setTimeout(check, 10000);
                } else {
                    // An engine that got ready while the file was still opening held nothing up.
                    preparing = preparing && this._mediaOpened;
                    await waitForServer();
                }
            };
            this._startupTimer = setTimeout(check, STARTUP_TIMEOUT_MS);
        }

        requestNativeStop() {
            if (this._nativeStopRequested) return this._nativeStopPromise || Promise.resolve();
            this._nativeStopRequested = true;
            if (window.api.system?.isAndroid) {
                // Android delivers cancellation signals before this bridge reply.
                this._nativeStopPromise = Promise.resolve(window.api.player.stop());
            } else {
                // Qt's command callback acknowledges stop, but END_FILE (and Mac
                // native VO teardown) can happen later. Wait for its stopped signal.
                this._nativeStopPromise = new Promise((resolve, reject) => {
                    const player = window.api.player;
                    const connected = [];
                    let settled = false;
                    const cleanup = () => {
                        clearTimeout(timer);
                        for (const signal of connected) signal.disconnect(complete);
                        if (this._completeNativeStop === complete) this._completeNativeStop = null;
                    };
                    const complete = () => {
                        if (settled) return;
                        settled = true;
                        cleanup();
                        resolve();
                    };
                    const fail = error => {
                        if (settled) return;
                        settled = true;
                        cleanup();
                        reject(error);
                    };
                    const timer = setTimeout(() => {
                        fail(new Error('mpv 未能完成停止播放'));
                    }, 15000);
                    this._completeNativeStop = complete;
                    try {
                        // Emby's synchronous stopped handler can destroy the
                        // player before native END_FILE arrives. These temporary
                        // connections survive removal of ordinary UI listeners.
                        for (const signal of [player.stopped, player.error]) {
                            signal.connect(complete);
                            connected.push(signal);
                        }
                        player.stop();
                    }
                    catch (error) {
                        fail(error);
                    }
                });
            }
            this._nativeStopPromise.catch(error => console.error('[MPV] stop failed:', error));
            return this._nativeStopPromise;
        }

        getSavedVolume() {
            // The old shared Emby key could be reduced to zero by the volume
            // notification feedback bug. A separate key makes the first
            // corrected initialization distinguishable from intentional zero.
            const current = this.appSettings.get('tigerest-mpv-volume-v2');
            if (current != null && current !== '' && Number.isFinite(Number(current)) && Number(current) >= 0)
                return Number(current);
            const saved = this.appSettings.get('volume');
            if (saved == null || saved === '') return 1;
            const volume = Number(saved);
            return Number.isFinite(volume) && volume > 0 ? volume : 1;
        }


        tryGetFramerate(options) {
            if (options.mediaSource && options.mediaSource.MediaStreams) {
                for (let stream of options.mediaSource.MediaStreams) {
                    if (stream.Type == "Video") {
                        return stream.RealFrameRate || stream.AverageFrameRate || null;
                    }
                }
            }
        }

        /**
         * 'hdr', 'sdr', 'dovi' (Dolby Vision without an HDR10 or HLG base
         * layer, such as profile 5) or '' when a transcode may change it.
         * Emby reports VideoRange/ExtendedVideoType, Jellyfin VideoRangeType
         * and the DV fields; both report the transfer function.
         * @private
         */
        tryGetDynamicRange(options) {
            const source = options.mediaSource;
            if (!source || source.TranscodingUrl || options.url?.includes('/master.m3u8')) return '';
            const video = (source.MediaStreams || []).find(stream => stream.Type === 'Video');
            if (!video) return '';
            const transfer = String(video.ColorTransfer || '').toLowerCase();
            const type = String(video.VideoRangeType || video.ExtendedVideoType || '').toLowerCase();
            const subType = String(video.ExtendedVideoSubType || '').toLowerCase();
            const profile = Number(video.DvProfile) || Number(/doviprofile(\d)/.exec(subType)?.[1]) || 0;
            const dovi = type.startsWith('dovi') || type === 'dolbyvision' || profile > 0;
            if (dovi && (type === 'dovi' || type === 'doviwithsdr' || profile === 5 ||
                (profile > 0 && video.DvBlSignalCompatibilityId === 0))) return 'dovi';
            const hdr = transfer === 'smpte2084' || transfer === 'arib-std-b67' ||
                String(video.VideoRange || '').toUpperCase() === 'HDR' ||
                /hdr|hlg|hyperloggamma|dovi|dolbyvision/.test(type);
            return hdr ? 'hdr' : 'sdr';
        }

        /**
         * How large the picture is that arrives; nothing for a transcode, which
         * can be smaller. A 4K film is not interpolated by itself.
         * @private
         */
        tryGetVideoSize(options) {
            const source = options.mediaSource;
            if (!source || options.playMethod === 'Transcode' || source.TranscodingUrl || options.url?.includes('/master.m3u8')) return {};
            const {Width: videoWidth, Height: videoHeight} = (source.MediaStreams || []).find(stream => stream.Type === 'Video') || {};
            return videoWidth > 0 && videoHeight > 0 ? {videoWidth, videoHeight} : {};
        }

        /**
         * @private
         */
        getStreamByIndex(mediaStreams, jellyIndex) {
            for (const stream of mediaStreams) {
                if (stream.Index == jellyIndex) {
                    return stream;
                }
            }
            return null;
        }

        /**
         * mpv's number for a stream inside the file: its place among those of
         * its type, from 1. Files beside the video do not count, wherever the
         * server lists them.
         * @private
         */
        getRelativeIndexByType(mediaStreams, jellyIndex, streamType) {
            const inside = mediaStreams.filter(stream => stream.Type == streamType && !stream.IsExternal);
            if (!inside.some(stream => stream.Index == jellyIndex)) return null;
            return 1 + inside.filter(stream => Number(stream.Index) < Number(jellyIndex)).length;
        }

        /**
         * The address of a subtitle that has to be fetched as a file; empty for
         * one that mpv finds in the stream it plays. The server says "External"
         * of a text subtitle inside the video as well, because it could hand it
         * out as a file: it would have to read the whole video for that first
         * (27 GB in a report, and the start waited for it). Only a transcode has
         * none of the video's own subtitles in it.
         * @private
         */
        getSubtitleFileUrl(stream, playMethod) {
            if (!stream || stream.DeliveryMethod !== 'External' || !stream.DeliveryUrl) return '';
            if (!stream.IsExternal && playMethod !== 'Transcode') return '';
            return this.getExternalSubtitleUrl(stream.DeliveryUrl, stream);
        }

        /** Resolve Emby's root-relative external subtitle URL for libmpv. */
        getExternalSubtitleUrl(deliveryUrl, stream) {
            // Jellyfin's DeliveryUrl starts after the server's Base URL, which
            // only its API client address includes.
            if (window.TigerestServer?.isJellyfin?.() && !stream?.IsExternalUrl && /^\/(?!\/)/.test(deliveryUrl)) {
                const serverId = this._currentPlayOptions?.item?.ServerId;
                let apiClient = window.ApiClient;
                try { apiClient = (serverId && this.connectionManager?.getApiClient?.(serverId)) || apiClient; } catch (_) { /* current client */ }
                const address = apiClient?.serverAddress?.();
                if (address) return address.replace(/\/+$/, '') + deliveryUrl;
            }
            try {
                return new URL(deliveryUrl, this._currentSrc).href;
            } catch (error) {
                console.warn('[MPV] Could not resolve external subtitle URL');
                return deliveryUrl;
            }
        }

        /**
         * @private
         */
        setCurrentSrc(elem, options) {
            return new Promise((resolve, reject) => {
                const val = options.url;
                this._currentSrc = val;
                console.debug('[MPV] Starting media playback');

                // Convert to seconds
                const ms = (options.playerStartPositionTicks || 0) / 10000;
                this._currentPlayOptions = options;
                // Another stream asked for before the first picture goes on from here, not from the beginning.
                if (ms > 0) this._currentTime = ms;
                this._subtitleTrackIndexToSetOnPlaying = options.mediaSource.DefaultSubtitleStreamIndex == null ? -1 : options.mediaSource.DefaultSubtitleStreamIndex;
                this._audioTrackIndexToSetOnPlaying = options.mediaSource.DefaultAudioStreamIndex;

                console.log('[MPV] Audio track index:', this._audioTrackIndexToSetOnPlaying);
                console.log('[MPV] Subtitle track index:', this._subtitleTrackIndexToSetOnPlaying);

                const streamdata = {type: 'video', headers: {'User-Agent': jmpInfo.userAgent}, metadata: options.item, media: {}};
                const fps = this.tryGetFramerate(options);
                if (fps) {
                    streamdata.frameRate = fps;
                }
                streamdata.dynamicRange = this.tryGetDynamicRange(options);
                Object.assign(streamdata, this.tryGetVideoSize(options));
                // The video behind a page that is read (theme videos): nobody waits for it.
                if (options.fullscreen === false) streamdata.background = true;

                const player = window.api.player;

                const streams = options.mediaSource?.MediaStreams || [];
                // For the player's own menus. A sound track in a file of its own is not in the stream mpv opens.
                if (window.api.system?.isAndroid || window.api.system?.isIPad) {
                    const listed = (type, name) => streams.filter(stream => stream.Type === type && !(type === 'Audio' && stream.IsExternal)).map(stream => ({
                        index: stream.Index,
                        title: stream.DisplayTitle || stream.Title || stream.Language || name,
                        language: stream.Language || ''
                    }));
                    streamdata.media.subtitleStreams = listed('Subtitle', '字幕');
                    streamdata.media.audioStreams = listed('Audio', '音轨');
                    // Which of them it begins with, by the same numbers; -1 is none. Of a converted stream mpv cannot tell.
                    streamdata.media.audioStreamIndex = this._audioTrackIndexToSetOnPlaying ?? -1;
                    streamdata.media.subtitleStreamIndex = this._subtitleTrackIndexToSetOnPlaying;
                } else {
                    // The desktop player lists what mpv has opened, and mpv opens a subtitle in a file of its own only
                    // once it is chosen. So it is told of those too.
                    const files = streams.filter(stream => stream.Type === 'Subtitle').map(stream => ({
                        index: stream.Index,
                        title: stream.DisplayTitle || stream.Title || stream.Language || '字幕',
                        language: stream.Language || '',
                        url: this.getSubtitleFileUrl(stream, options.playMethod)
                    })).filter(file => file.url);
                    if (files.length) streamdata.media.subtitleFiles = files;
                }

                // Handle audio
                const audioRelIndex = this._audioTrackIndexToSetOnPlaying != null && this._audioTrackIndexToSetOnPlaying >= 0
                    ? this.getAudioTrack(streams, this._audioTrackIndexToSetOnPlaying)
                    : 1;

                const subtitleParam = this.getSubtitleSelection(streams, this._subtitleTrackIndexToSetOnPlaying);

                console.log('[MPV] Mapped audio index:', this._audioTrackIndexToSetOnPlaying, '->', audioRelIndex);

                // Restore once, before autoplay can produce audio. Subsequent
                // episodes retain mpv's live volume, including UOSC changes
                // whose web-channel notification may still be queued.
                if (!this._volumeInitialized) {
                    const savedVolume = this.getSavedVolume();
                    this.setVolume(savedVolume * 100, false);
                    this.saveVolume(savedVolume);
                    this._volumeInitialized = true;
                }
                // 一起看 loads room items stopped; the room starts them together.
                const autoplay = !window.TigerestWatch?.loadPaused?.(options.item?.Id);
                const streamUrl = authorizedStreamUrl(val, options.item, this.connectionManager);
                if (this._startupTimer != null && canProbe(options)) this._startupUrl = streamUrl;
                player.load(streamUrl,
                    { startMilliseconds: ms, autoplay },
                    streamdata,
                    audioRelIndex,
                    subtitleParam,
                    (loaded) => {
                        // By now the last report of the stream before has come: it may have been later than the start set above.
                        if (loaded && this._currentPlayOptions === options) {
                            this._timeUpdated = false;
                            if (ms > 0) this._currentTime = ms;
                        }
                        if (loaded) resolve();
                        else reject(new Error('mpv 拒绝了媒体加载命令'));
                    });
                // The load has cleared the previous item's marker and pictures.
                this.publishIntroSkip(options);
                this.publishSeekPreviews(options);
            });
        }

        /**
         * Emby's "skip intro" button belongs to its HTML OSD, which stays
         * hidden while uosc owns the playback surface, so uosc gets the item's
         * intro marker instead. The conditions are those of Emby's button:
         * the user's IntroSkipMode and the server's Emby Premiere.
         * @private
         */
        async publishIntroSkip(options) {
            const player = window.api.player;
            const intro = introMarker(options);
            if (!intro || typeof player.setIntroSkip !== 'function') return;
            try {
                const serverId = options.item?.ServerId;
                const apiClient = (serverId && this.connectionManager?.getApiClient?.(serverId)) || window.ApiClient;
                const mode = (await apiClient.getCurrentUser())?.Configuration?.IntroSkipMode;
                if (mode === 'None') return;
                const services = await window.Emby.importModule('./modules/registrationservices/registrationservices.js');
                await (services.default || services).validateFeature('dvr', {viewOnly: true, showDialog: false, serverId});
                // 一起看 turns a jump into a seek for the whole room: there the
                // button stays, and skipping is left to whoever presses it.
                if (this._currentPlayOptions === options && this._sessionActive)
                    player.setIntroSkip({start: intro.start, end: intro.end,
                        auto: mode === 'AutoSkip' && !window.TigerestWatch?.inRoom?.()});
            } catch (error) {
                // Emby rejects without a reason when the server has no Premiere.
                console.warn('[MPV] Intro skip is unavailable: ' + (error?.message || 'Emby Premiere was not confirmed'));
            }
        }

        /**
         * The pictures over the seek line: Emby keeps the ones it made for an
         * item in one BIF file. The client fetches it once the control bar
         * shows, and hands uosc single pictures.
         * @private
         */
        publishSeekPreviews(options) {
            const player = window.api.player, item = options.item;
            if (typeof player.setSeekPreviews !== 'function' || window.jmpInfo?.settings?.mpv?.enableUosc === false) return;
            // Jellyfin has another form of these. A transcode from an offset runs on its own clock.
            if (!item?.Id || !item.ServerId || item.MediaType === 'Audio' || options.transcodingOffsetTicks || window.TigerestServer?.isJellyfin?.()) return;
            try {
                const apiClient = this.connectionManager?.getApiClient?.(item.ServerId) || window.ApiClient;
                // Another version of a film is an item of its own.
                const id = options.mediaSource?.ItemId || item.Id;
                const url = apiClient.getUrl('Videos/' + encodeURIComponent(id) + '/index.bif', {Width: 320});
                player.setSeekPreviews(authorizedStreamUrl(url, item, this.connectionManager));
            } catch (error) {
                console.warn('[MPV] Seek previews are unavailable: ' + (error?.message || error));
            }
        }

        /**
         * What the native player is told for one of the item's subtitles: a file
         * to fetch, the number of a track inside the stream, or -1 for none.
         * @private
         */
        getSubtitleSelection(streams, index) {
            if (!(index >= 0)) return -1;
            const file = this.getSubtitleFileUrl(this.getStreamByIndex(streams, index), this._currentPlayOptions?.playMethod);
            if (file) {
                console.log('[MPV] Subtitle stream', index, 'comes as a file of its own');
                return '#,' + file;
            }
            const track = this.getRelativeIndexByType(streams, index, 'Subtitle') ?? -1;
            console.log('[MPV] Mapped subtitle index:', index, '->', track);
            return track;
        }

        setSubtitleStreamIndex(index) {
            console.log('[MPV] setSubtitleStreamIndex called with index:', index);
            this._subtitleTrackIndexToSetOnPlaying = index;
            // For the mark in the menus of the native players: whoever chose it, by the server's number.
            window.api.player.trackChosen?.('Subtitle', index);

            const streams = this._currentPlayOptions?.mediaSource?.MediaStreams || [];
            window.api.player.setSubtitleStream(this.getSubtitleSelection(streams, index));
        }

        setSecondarySubtitleStreamIndex(index) {
            // MPV doesn't support secondary subtitles - no-op for compatibility
            console.log('[MPV] setSecondarySubtitleStreamIndex not supported, ignoring index:', index);
        }

        resetSubtitleOffset() {
            this._currentTrackOffset = 0;
            this._showTrackOffset = false;
            window.api.player.setSubtitleDelay(0);
        }

        enableShowingSubtitleOffset() {
            this._showTrackOffset = true;
        }

        disableShowingSubtitleOffset() {
            this._showTrackOffset = false;
        }

        isShowingSubtitleOffsetEnabled() {
            return this._showTrackOffset;
        }

        setSubtitleOffset(offset) {
            const offsetValue = parseFloat(offset);
            this._currentTrackOffset = offsetValue;
            window.api.player.setSubtitleDelay(Math.round(offsetValue * 1000));
        }

        getSubtitleOffset() {
            return this._currentTrackOffset;
        }

        /**
         * @private
         */
        isAudioStreamSupported() {
            return true;
        }

        /**
         * @private
         */
        getSupportedAudioStreams() {
            const profile = this._lastProfile;

            return getMediaStreamAudioTracks(this._currentPlayOptions.mediaSource).filter((stream) => {
                return this.isAudioStreamSupported(stream, profile);
            });
        }

        /**
         * mpv's number for one of the item's sound tracks. A transcode carries
         * that track alone, whatever its place in the file: with the number it
         * has there mpv would find nothing and play without sound.
         * @private
         */
        getAudioTrack(streams, index) {
            return this._currentPlayOptions?.playMethod === 'Transcode' ? 1 : this.getRelativeIndexByType(streams, index, 'Audio');
        }

        setAudioStreamIndex(index) {
            console.log('[MPV] setAudioStreamIndex called with index:', index);
            this._audioTrackIndexToSetOnPlaying = index;
            window.api.player.trackChosen?.('Audio', index);

            const streams = this._currentPlayOptions?.mediaSource?.MediaStreams || [];
            const relIndex = index < 0 ? -1 : this.getAudioTrack(streams, index);
            console.log('[MPV] Mapped audio index:', index, '->', relIndex);
            window.api.player.setAudioStream(relIndex != null ? relIndex : -1);
        }

        // Jellyfin's playback manager ignores the stop info's playNext: its
        // 'stopped' handler starts the next queue item unless its own stop()
        // cleared _playNextAfterEnded first. A native cancel (player or system
        // Back, media-session stop) bypasses that stop(), so clear it the same
        // way. Natural end of file keeps Jellyfin's autoplay setting.
        declineNextItem() {
            const manager = this.playbackManager;
            if (manager && typeof manager._playNextAfterEnded === 'boolean') manager._playNextAfterEnded = false;
        }

        onEndedInternal(stopOptions = {}) {
            if (!this._sessionActive) return false;

            this._sessionActive = this._handedOver = false;
            this.clearStartupTimer();
            this.loading.hide();
            const stopInfo = {
                src: this._currentSrc,
                ...stopOptions
            };

            this.events.trigger(this, 'stopped', [stopInfo]);

            this._currentTime = null;
            this._currentSrc = null;
            this._currentPlayOptions = null;
            return true;
        }

        stop(destroyPlayer) {
            const stopped = this._sessionActive || this._currentSrc
                ? this.requestNativeStop()
                : this._nativeStopPromise || Promise.resolve();
            this.onEndedInternal({playNext: false, resetPlayQueue: true});
            this.removeMediaDialog(!destroyPlayer);

            return stopped.finally(() => {
                if (destroyPlayer) this.destroy();
            });
        }

        // between: the next episode may follow at once, the window waits for it in full screen. When none is to
        // come, the web player takes this one down, which calls here again without it. ended: it ran to its end,
        // nobody chose another film in its place.
        removeMediaDialog(between = false, ended = false) {
            this.clearStartupTimer();
            this.loading.hide();
            window.api.player.setVideoRectangle(-1, 0, 0, 0);

            document.body.classList.remove('hide-scroll');

            const dlg = this._videoDialog;
            if (dlg) {
                this.setTransparency(0); // TRANSPARENCY_LEVEL.None
                this._videoDialog = null;
                dlg.parentNode.removeChild(dlg);
            }

            // Only supporting QtWebEngine here
            if (document.webkitIsFullScreen && document.webkitExitFullscreen) {
                document.webkitExitFullscreen();
            }

            const shell = window.api.window;
            if (this._windowSessionActive && shell) {
                this._windowSessionActive = false;
                this._windowSessionWaits = between && typeof shell.endPlaybackSessionSoon === 'function';
                if (this._windowSessionWaits) shell.endPlaybackSessionSoon(ended);
                else shell.endPlaybackSession();
            } else if (this._windowSessionWaits && !between && shell) {
                this._windowSessionWaits = false;
                shell.endPlaybackSession();
            }
        }

        destroy() {
            if (this._sessionActive || this._currentSrc)
                this.requestNativeStop();
            this.onEndedInternal();
            this.removeMediaDialog();

            const player = window.api.player;
            this._hasConnection = this._handedOver = false;
            this._bufferedRanges = [];
            player.playing.disconnect(this.onPlaying);
            player.positionUpdate.disconnect(this.onTimeUpdate);
            player.finished.disconnect(this.onEnded);
            player.canceled.disconnect(this.onCanceled);
            player.stopped.disconnect(this.onStopped);
            player.audioStreamRequested?.disconnect(this.onAudioStreamRequested);
            player.subtitleStreamRequested?.disconnect(this.onSubtitleStreamRequested);
            this._duration = undefined;
            player.updateDuration.disconnect(this.onDuration);
            player.error.disconnect(this.onNativeError);
            player.paused.disconnect(this.onPause);
            player.bufferedRangesUpdated.disconnect(this.onBufferedRangesUpdated);
            player.buffering.disconnect(this.onBuffering);
            player.stateChanged.disconnect(this.onStateChanged);
            player.videoPlaybackActive.disconnect(this.onVideoPlaybackActive);
            player.windowVisible.disconnect(this.onWindowVisible);
            this._videoCoversPage = false;
            player.onVideoRecangleChanged.disconnect(this.onVideoRectangleChanged);
            player.onMetaData.disconnect(this.onMetadata);
            player.volumeChanged?.disconnect(this.onVolumeChanged);
        }

        /**
         * @private
         */
        createMediaElement(options) {
            const dlg = document.querySelector('.videoPlayerContainer');

            if (!dlg) {
                const dlg = document.createElement('div');

                dlg.classList.add('videoPlayerContainer');
                dlg.style.position = 'fixed';
                dlg.style.top = 0;
                dlg.style.bottom = 0;
                dlg.style.left = 0;
                dlg.style.right = 0;
                dlg.style.display = 'flex';
                dlg.style.alignItems = 'center';

                if (options.fullscreen) {
                    dlg.style.zIndex = 1000;
                }

                const html = '';

                dlg.innerHTML = html;

                // Set backdrop if available
                if (options.backdropUrl) {
                    dlg.style.backgroundImage = `url('${options.backdropUrl}')`;
                    dlg.style.backgroundSize = 'cover';
                    dlg.style.backgroundPosition = 'center';
                }

                document.body.insertBefore(dlg, document.body.firstChild);
                this.setTransparency(2); // TRANSPARENCY_LEVEL.Full
                this._videoDialog = dlg;
                const player = window.api.player;
                if (!this._hasConnection) {
                    this._hasConnection = true;
                    player.playing.connect(this.onPlaying);
                    player.positionUpdate.connect(this.onTimeUpdate);
                    player.finished.connect(this.onEnded);
                    player.canceled.connect(this.onCanceled);
                    player.stopped.connect(this.onStopped);
                    player.audioStreamRequested?.connect(this.onAudioStreamRequested);
                    player.subtitleStreamRequested?.connect(this.onSubtitleStreamRequested);
                    player.updateDuration.connect(this.onDuration);
                    player.error.connect(this.onNativeError);
                    player.paused.connect(this.onPause);
                    player.bufferedRangesUpdated.connect(this.onBufferedRangesUpdated);
                    player.buffering.connect(this.onBuffering);
                    player.stateChanged.connect(this.onStateChanged);
                    player.videoPlaybackActive.connect(this.onVideoPlaybackActive);
                    player.windowVisible.connect(this.onWindowVisible);
                    player.onVideoRecangleChanged.connect(this.onVideoRectangleChanged);
                    player.onMetaData.connect(this.onMetadata);
                    player.volumeChanged?.connect(this.onVolumeChanged);
                }

                if (options.fullscreen) {
                    // At this point, we must hide the scrollbar placeholder, so it's not being displayed while the item is being loaded
                    document.body.classList.add('hide-scroll');
                }
                return Promise.resolve();
            } else {
                // we need to hide scrollbar when starting playback from page with animated background
                if (options.fullscreen) {
                    document.body.classList.add('hide-scroll');
                }

                return Promise.resolve();
            }
        }

    /**
     * @private
     */
    canPlayMediaType(mediaType) {
        return (mediaType || '').toLowerCase() === 'video';
    }

    canPlayItem(item, playOptions) {
        // Delegate to canPlayMediaType - MPV can play any video the media type check passes
        return this.canPlayMediaType(item.MediaType);
    }

    /**
     * @private
     */
    supportsPlayMethod() {
        return true;
    }

    /**
     * @private
     */
    getDeviceProfile(item, options) {
        if (this.appHost.getDeviceProfile) {
            return Promise.resolve(this.appHost.getDeviceProfile(item, options));
        }

        return Promise.resolve({});
    }

    /**
     * @private
     */
    static getSupportedFeatures() {
        return ['PlaybackRate', 'SetAspectRatio'];
    }

    supports(feature) {
        if (!this._supportedFeatures) {
            this._supportedFeatures = mpvVideoPlayer.getSupportedFeatures();
        }

        return this._supportedFeatures.includes(feature);
    }

    isFullscreen() {
        // Check native window fullscreen state
        if (window.jmpInfo && window.jmpInfo.settings && window.jmpInfo.settings.main) {
            return window.jmpInfo.settings.main.fullscreen === true;
        }
        return false;
    }

    toggleFullscreen() {
        if (window.api && window.api.input) {
            window.api.input.executeActions(['host:fullscreen']);
        }
    }

    // Save this for when playback stops, because querying the time at that point might return 0
    currentTime(val) {
        if (val != null) {
            window.api.player.seekTo(val);
            return;
        }

        return this._currentTime;
    }

    currentTimeAsync() {
        return window.api.player.getPosition();
    }

    duration() {
        if (this._duration) {
            return this._duration;
        }

        return null;
    }

    canSetAudioStreamIndex() {
        return true;
    }

    static onPictureInPictureError(err) {
        console.error(`Picture in picture error: ${err}`);
    }

    setPictureInPictureEnabled() {}

    isPictureInPictureEnabled() {
        return false;
    }

    isAirPlayEnabled() {
        return false;
    }

    setAirPlayEnabled() {}

    setBrightness() {}

    getBrightness() {
        return 100;
    }

    seekable() {
        return Boolean(this._duration);
    }

    pause() {
        window.api.player.pause();
    }

    // This is a retry after error
    resume() {
        this._paused = false;
        window.api.player.play();
    }

    unpause() {
        window.api.player.play();
    }

    paused() {
        return this._paused;
    }

    setPlaybackRate(value) {
        let playSpeed = +value; //this comes as a string from player force int for now
        this._playRate = playSpeed;
        window.api.player.setPlaybackRate(playSpeed * 1000);

        if (window.api && window.api.player) {
            window.api.player.notifyRateChange(playSpeed);
        }
    }

    getPlaybackRate() {
        if(!this._playRate) //On startup grab default
        {
            let playRate = window.jmpInfo.settings.video.default_playback_speed;

            if(!playRate) //fallback if default missing
                playRate = 1;

            this._playRate = playRate;
        }
        return this._playRate;
    }

    getSupportedPlaybackRates() {
        return [{
            name: '0.5x',
            id: 0.5
        }, {
            name: '0.75x',
            id: 0.75
        }, {
            name: '1x',
            id: 1.0
        }, {
            name: '1.25x',
            id: 1.25
        }, {
            name: '1.5x',
            id: 1.5
        }, {
            name: '1.75x',
            id: 1.75
        }, {
            name: '2x',
            id: 2.0
        }, {
            name: '2.5x',
            id: 2.5
        }, {
            name: '3x',
            id: 3.0
        }, {
            name: '3.5x',
            id: 3.5
        }, {
            name: '4.0x',
            id: 4.0
        }];
    }

    saveVolume(value) {
        if (Number.isFinite(value) && value >= 0) {
            for (const key of ['tigerest-mpv-volume-v2', 'volume']) {
                try {
                    this.appSettings.set(key, value);
                } catch (error) {
                    // Storage can be unavailable or full; playback and live
                    // volume controls must remain usable in that case.
                    console.warn('[MPV] Could not save volume preference');
                }
            }
        }
    }

    setVolume(val, save = true) {
        val = Number(val);
        if (Number.isFinite(val) && val >= 0) {
            this._volume = val;
            if (save) {
                this.saveVolume(val / 100);
                this.events.trigger(this, 'volumechange');
            }
            window.api.player.setVolume(val);
        }
    }

    getVolume() {
        return this._volume;
    }

    volumeUp() {
        this.setVolume(Math.min(this.getVolume() + 2, 100));
    }

    volumeDown() {
        this.setVolume(Math.max(this.getVolume() - 2, 0));
    }

    setMute(mute, triggerEvent = true) {
        this._muted = mute;
        window.api.player.setMuted(mute);
        if (triggerEvent) {
            this.events.trigger(this, 'volumechange');
        }
    }

    isMuted() {
        return this._muted;
    }

    togglePictureInPicture() {
    }

    toggleAirPlay() {
    }

    getBufferedRanges() {
        return this._bufferedRanges;
    }

    getStats() {
        const playOptions = this._currentPlayOptions || [];
        const categories = [];

        if (!this._currentPlayOptions) {
            return Promise.resolve({
                categories: categories
            });
        }

        const mediaCategory = {
            stats: [],
            type: 'media'
        };
        categories.push(mediaCategory);

        if (playOptions.url) {
            //  create an anchor element (note: no need to append this element to the document)
            let link = document.createElement('a');
            //  set href to any path
            link.setAttribute('href', playOptions.url);
            const protocol = (link.protocol || '').replace(':', '');

            if (protocol) {
                mediaCategory.stats.push({
                    label: this.globalize.translate('LabelProtocol'),
                    value: protocol
                });
            }

            link = null;
        }

        mediaCategory.stats.push({
            label: this.globalize.translate('LabelStreamType'),
            value: 'Video'
        });

        const videoCategory = {
            stats: [],
            type: 'video'
        };
        categories.push(videoCategory);

        const audioCategory = {
            stats: [],
            type: 'audio'
        };
        categories.push(audioCategory);

        return Promise.resolve({
            categories: categories
        });
    }

    getSupportedAspectRatios() {
        const options = window.jmpInfo.settingsDescriptions.video.find(x => x.key == 'aspect').options;
        const current = window.jmpInfo.settings.video.aspect;

        const getOptionName = (option) => {
            const canTranslate = {
                'normal': 'Auto',
                'zoom': 'AspectRatioCover',
                'stretch': 'AspectRatioFill',
            }
            const name = option.replace('video.aspect.', '');
            return canTranslate[name]
                ? this.globalize.translate(canTranslate[name])
                : name;
        }

        return options.map(x => ({
            id: x.value,
            name: getOptionName(x.title),
            selected: x.value == current
        }));
    }

    getAspectRatio() {
        return window.jmpInfo.settings.video.aspect;
    }

    setAspectRatio(value) {
        window.jmpInfo.settings.video.aspect = value;
    }
}
/* eslint-enable indent */

window._mpvVideoPlayer = mpvVideoPlayer;
})();
