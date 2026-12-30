const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');

class Signal {
    constructor() { this.handlers = new Set(); }
    connect(handler) { this.handlers.add(handler); }
    disconnect(handler) { this.handlers.delete(handler); }
    emit(...args) { for (const handler of [...this.handlers]) handler(...args); }
}

function makeElement() {
    const classes = new Set();
    return {
        style: {},
        classList: {
            add: (...names) => names.forEach(name => classes.add(name)),
            remove: (...names) => names.forEach(name => classes.delete(name)),
        },
        parentNode: null,
        innerHTML: '',
        children: [],
        listeners: {},
        setAttribute() {},
        addEventListener(name, listener) { this.listeners[name] = listener; },
        append(...children) { this.children.push(...children); },
        remove() { this.parentNode?.removeChild(this); },
    };
}

async function main() {
    const timers = new Map();
    const timerDelays = new Map();
    let now = 0;
    let timerId = 0;
    let videoDialog = null;
    const bodyClasses = new Set();
    const body = {
        firstChild: null,
        classList: {
            add: name => bodyClasses.add(name),
            remove: name => bodyClasses.delete(name),
        },
        notices: [],
        insertBefore(element) {
            element.parentNode = body;
            videoDialog = element;
        },
        appendChild(element) {
            element.parentNode = body;
            body.notices.push(element);
        },
        removeChild(element) {
            body.notices = body.notices.filter(notice => notice !== element);
            if (videoDialog === element) videoDialog = null;
            element.parentNode = null;
        },
    };

    const signalNames = [
        'playing', 'positionUpdate', 'finished', 'canceled', 'stopped',
        'updateDuration', 'error', 'paused', 'bufferedRangesUpdated',
        'buffering', 'stateChanged', 'videoPlaybackActive', 'windowVisible',
        'onVideoRecangleChanged', 'onMetaData', 'volumeChanged',
    ];
    const player = Object.fromEntries(signalNames.map(name => [name, new Signal()]));
    let nativeStops = 0;
    let loads = 0;
    let nextLoadResult = true;
    let lastSeekMilliseconds = null;
    let nativeVolume = 100;
    const volumesAtLoad = [];
    const introSkips = [];
    const premiereChecks = [];
    let premiere = true;
    let premiereGate = null;
    let introSkipMode = 'ShowButton';
    const loadUrls = [];
    Object.assign(player, {
        load(...args) { loads += 1; loadUrls.push(args[0]); volumesAtLoad.push(nativeVolume); args.at(-1)(nextLoadResult); },
        stop() { nativeStops += 1; player.stopped.emit(); },
        seekTo(milliseconds) { lastSeekMilliseconds = milliseconds; },
        getPosition() { return Promise.resolve(23456); },
        setVideoRectangle() {},
        setVolume(value) { nativeVolume = value; },
        setPlaybackRate() {},
        notifyRateChange() {},
        setSubtitleStream() {},
        setAudioStream() {},
        setSubtitleDelay() {},
        setIntroSkip(intro) { introSkips.push(intro); },
    });

    let windowBegins = 0;
    let windowEnds = 0;
    const fullscreenRequests = [];
    const windowActions = [];
    const windowApi = {
        beginPlaybackSession() { windowBegins += 1; windowActions.push('begin'); },
        endPlaybackSession() { windowEnds += 1; windowActions.push('end'); },
        requestPlaybackFullScreen() {
            fullscreenRequests.push(true);
            windowActions.push('playback-fullscreen');
        },
        setFullScreen() {
            assert.fail('playback must route fullscreen through the native playback window owner');
        },
    };
    const triggered = [];
    const loading = {showCount: 0, hideCount: 0, show() { this.showCount += 1; }, hide() { this.hideCount += 1; }};
    const context = {
        console,
        URL,
        Date: {now: () => now},
        setTimeout(callback, delay) {
            const id = ++timerId;
            timers.set(id, callback);
            timerDelays.set(id, delay);
            return id;
        },
        clearTimeout(id) { timers.delete(id); timerDelays.delete(id); },
        document: {
            body,
            querySelector(selector) { return selector === '.videoPlayerContainer' ? videoDialog : null; },
            createElement() { return makeElement(); },
            webkitIsFullScreen: false,
        },
        window: {
            api: {player, window: windowApi},
            jmpInfo: null,
            // Emby's own registration module, as its video OSD imports it.
            Emby: {importModule: async name => {
                assert.strictEqual(name, './modules/registrationservices/registrationservices.js');
                return {default: {validateFeature: async (feature, checkOptions) => {
                    premiereChecks.push({feature, options: checkOptions});
                    if (premiereGate) await premiereGate;
                    if (!premiere) throw undefined;
                }}};
            }},
        },
        jmpInfo: {
            userAgent: 'Tigerest lifecycle test',
            settings: {mpv: {enableUosc: true}, video: {default_playback_speed: 1}},
            settingsDescriptions: {video: []},
        },
    };
    context.window.jmpInfo = context.jmpInfo;
    vm.createContext(context);
    const source = fs.readFileSync(path.join(__dirname, '..', 'native', 'mpvVideoPlayer.js'), 'utf8');
    vm.runInContext(source, context, {filename: 'mpvVideoPlayer.js'});

    const Player = context.window._mpvVideoPlayer;
    const savedSettings = new Map([['volume', 0.28]]);
    // Jellyfin's playback manager (10.11 and 12.2 bundles) ignores the stop
    // info: its 'stopped' handler queues the next item whenever its own
    // _playNextAfterEnded flag is set and the stop is not an error string.
    // Only its stop()/onAppClose() clear the flag; each playback start sets it.
    const jellyfin = {_playNextAfterEnded: true, nextItems: 0};
    const instance = new Player({
        events: {trigger(target, name, args) {
            triggered.push({target, name, args});
            if (name === 'stopped' && jellyfin._playNextAfterEnded && typeof args?.[0] !== 'string') jellyfin.nextItems++;
        }},
        playbackManager: jellyfin,
        loading,
        appRouter: {showVideoOsd() {}},
        globalize: {translate(value) { return value; }},
        appHost: {},
        appSettings: {get(key) { return savedSettings.get(key); }, set(key, value) { savedSettings.set(key, value); }},
        confirm: async () => { throw new Error('declined'); },
        dashboard: {default: {setBackdropTransparency() {}}},
        connectionManager: {
            getApiClient(id) {
                return id === 'lifecycle-server'
                    ? {serverAddress: () => 'http://127.0.0.1', accessToken: () => 'lifecycle-token',
                        getUrl: (name, query) => 'http://127.0.0.1/emby/' + name + '?' + new URLSearchParams(query),
                        getCurrentUser: async () => ({Configuration: {IntroSkipMode: introSkipMode}})} : null;
            },
        },
    });
    const options = {
        url: 'http://127.0.0.1/video.mkv',
        fullscreen: true,
        playerStartPositionTicks: 0,
        item: {Name: 'Lifecycle test', ServerId: 'lifecycle-server'},
        mediaSource: {DefaultSubtitleStreamIndex: null, DefaultAudioStreamIndex: 0, MediaStreams: []},
    };

    await instance.play(options);
    assert.ok(Math.abs(volumesAtLoad[0] - 28) < 1e-8,
        'remembered volume must be restored before autoplay can emit its first audio');
    assert.strictEqual(loads, 1);
    assert.strictEqual(loadUrls[0], 'http://127.0.0.1/video.mkv?api_key=lifecycle-token',
        'a same-server stream without credentials must reach the native player with the session token');
    assert.strictEqual(instance._currentSrc, 'http://127.0.0.1/video.mkv',
        'the web player must keep the server URL without the token');
    assert.strictEqual(windowBegins, 1);
    assert.deepStrictEqual(windowActions.slice(0, 2), ['begin', 'playback-fullscreen'],
        'fullscreen playback must snapshot the window session before entering native fullscreen');
    assert.deepStrictEqual(fullscreenRequests, [true],
        'an explicit fullscreen playback request did not enter system fullscreen');
    assert.strictEqual(timers.size, 1, 'startup watchdog was not armed');
    for (const name of signalNames)
        assert.strictEqual(player[name].handlers.size, 1, `${name} was not connected exactly once`);

    instance.onPlaying();
    nativeVolume = 23.5; // UOSC modifies the native core before sending its observation.
    player.volumeChanged.emit(23.5);
    assert.strictEqual(instance.getVolume(), 23.5, 'UOSC volume did not reach the web player');
    assert.strictEqual(savedSettings.get('volume'), 0.235, 'UOSC volume was not persisted');
    const volumeEvents = triggered.filter(event => event.name === 'volumechange').length;
    player.volumeChanged.emit(NaN);
    player.volumeChanged.emit(-1);
    assert.strictEqual(instance.getVolume(), 23.5, 'invalid native volume changed the remembered value');
    assert.strictEqual(triggered.filter(event => event.name === 'volumechange').length, volumeEvents);
    assert.strictEqual(timers.size, 0, 'startup watchdog was not cleared by playing');
    player.positionUpdate.emit(12345);
    player.updateDuration.emit(90000);
    assert.strictEqual(instance.currentTime(), 12345, 'Emby player position must remain in milliseconds');
    assert.strictEqual(instance.duration(), 90000, 'Emby player duration must remain in milliseconds');
    assert.strictEqual(instance.currentTime() * 10000, 123450000,
        'Emby milliseconds were not convertible to server ticks');
    instance.currentTime(7500);
    assert.strictEqual(lastSeekMilliseconds, 7500, 'Emby seek milliseconds were changed at the native boundary');
    assert.strictEqual(await instance.currentTimeAsync(), 23456,
        'async Emby player position must remain in milliseconds');

    player.canceled.emit();
    assert.strictEqual(triggered.filter(event => event.name === 'stopped').length, 1);
    assert.strictEqual(jellyfin.nextItems, 0, 'native Back/cancel let Jellyfin start the next episode');
    const canceledStop = triggered.filter(event => event.name === 'stopped').at(-1).args[0];
    assert.strictEqual(canceledStop.playNext, false, 'native cancel would auto-play the next queue item');
    assert.strictEqual(canceledStop.resetPlayQueue, true, 'native cancel did not clear the stale play queue');
    assert.strictEqual(nativeStops, 0, 'native cancel issued a duplicate stop during signal cleanup');
    assert.strictEqual(windowEnds, 1);
    assert.strictEqual(videoDialog, null);
    player.canceled.emit();
    assert.strictEqual(triggered.filter(event => event.name === 'stopped').length, 1, 'cancel cleanup was not idempotent');

    jellyfin._playNextAfterEnded = true; // Jellyfin's playback start
    await instance.play(options);
    assert.strictEqual(volumesAtLoad[1], 23.5, 'switching episodes restored an older louder volume');
    assert.strictEqual(loads, 2);
    assert.strictEqual(windowBegins, 2);
    for (const name of signalNames)
        assert.strictEqual(player[name].handlers.size, 1, `${name} accumulated a duplicate connection`);

    player.finished.emit();
    assert.strictEqual(triggered.filter(event => event.name === 'stopped').length, 2);
    const naturalStop = triggered.filter(event => event.name === 'stopped').at(-1).args[0];
    assert.strictEqual(naturalStop.playNext, undefined, 'natural completion no longer advances the queue');
    assert.strictEqual(jellyfin.nextItems, 1, 'natural completion must still let Jellyfin play the next episode');
    assert.strictEqual(nativeStops, 0, 'natural completion issued a duplicate stop during signal cleanup');
    assert.strictEqual(windowEnds, 2, 'natural completion did not end the window session');
    assert.strictEqual(videoDialog, null, 'natural completion left the media container mounted');
    nativeVolume = 0;
    player.volumeChanged.emit(0);
    assert.strictEqual(savedSettings.get('volume'), 0, 'zero volume was not persisted');

    await instance.play(options);
    assert.strictEqual(volumesAtLoad[2], 0, 'zero volume was treated as an absent setting');
    instance.onPlaying();
    assert.strictEqual(nativeVolume, 0, 'playing restored full volume over remembered silence');
    assert.strictEqual(loads, 3);
    assert.strictEqual(windowBegins, 3);
    await instance.stop(false);
    assert.strictEqual(nativeStops, 1);
    const explicitStop = triggered.filter(event => event.name === 'stopped').at(-1).args[0];
    assert.strictEqual(explicitStop.playNext, false, 'explicit stop would auto-play the next queue item');
    assert.strictEqual(explicitStop.resetPlayQueue, true, 'explicit stop did not clear the stale play queue');
    assert.strictEqual(windowEnds, 3, 'stop(false) did not end the window session');
    assert.strictEqual(videoDialog, null, 'stop(false) left the media container mounted');

    await instance.play(options);
    const timeoutCallback = [...timers.values()][0];
    timeoutCallback();
    await new Promise(resolve => setImmediate(resolve));
    assert.strictEqual(windowEnds, 4, 'startup timeout did not end the window session');
    assert.strictEqual(videoDialog, null, 'startup timeout left the media container mounted');
    assert.strictEqual(nativeStops, 2, 'startup timeout did not stop native playback exactly once');

    nextLoadResult = false;
    let answered = false;
    instance.play(options).then(() => { answered = true; }, () => { answered = true; });
    for (let turn = 0; turn < 8; turn++) await new Promise(resolve => setImmediate(resolve));
    assert.strictEqual(answered, false, 'declined, and told to the server once more');
    nextLoadResult = true;
    assert.strictEqual(windowEnds, 5, 'load-command error did not end the window session');
    assert.strictEqual(videoDialog, null, 'load-command error left the media container mounted');
    assert.strictEqual(nativeStops, 3, 'load-command error did not stop native playback exactly once');

    for (let cycle = 0; cycle < 10; cycle += 1) {
        await instance.play(options);
        instance.onPlaying();
        await instance.stop(false);
        for (const name of signalNames)
            assert.strictEqual(player[name].handlers.size, 1, `${name} accumulated during replay cycle ${cycle + 1}`);
    }
    assert.strictEqual(loads, 15, 'ten immediate replay cycles did not all load');
    assert.strictEqual(nativeStops, 13, 'ten immediate replay cycles did not stop exactly once each');
    assert.strictEqual(windowBegins, 15);
    assert.strictEqual(windowEnds, 15);

    await instance.play(options);
    assert.strictEqual(loads, 16);
    assert.strictEqual(windowBegins, 16);

    await instance.stop(true);
    assert.strictEqual(nativeStops, 14, 'stop/destroy called native stop more than once per session');
    assert.strictEqual(windowEnds, 16);
    for (const name of signalNames)
        assert.strictEqual(player[name].handlers.size, 0, `${name} was not disconnected`);

    assert.strictEqual(fullscreenRequests.length, 16,
        'each explicit fullscreen playback session must request native fullscreen');
    assert.ok(fullscreenRequests.every(value => value === true),
        'native fullscreen was requested with a value other than true');

    const failureParts = {
        events: {trigger(target, name, args) { triggered.push({target, name, args}); }},
        loading,
        appRouter: {showVideoOsd() {}},
        globalize: {translate(value) { return value; }},
        appHost: {},
        appSettings: {get(key) { return savedSettings.get(key); }, set(key, value) { savedSettings.set(key, value); }},
        confirm: async () => { throw new Error('declined'); },
        dashboard: {default: {setBackdropTransparency() {}}},
    };
    const nonFullscreenInstance = new Player(failureParts);
    const fullscreenCountBeforeWindowedPlayback = fullscreenRequests.length;
    await nonFullscreenInstance.play({...options, fullscreen: false});
    assert.strictEqual(nativeVolume, 0, 'a new player session lost the persisted zero volume');
    nonFullscreenInstance.setVolume(0);
    assert.strictEqual(savedSettings.get('volume'), 0, 'web volume controls cannot save zero');
    assert.strictEqual(fullscreenRequests.length, fullscreenCountBeforeWindowedPlayback,
        'fullscreen=false unexpectedly requested system fullscreen');
    await nonFullscreenInstance.stop(false);

    await nonFullscreenInstance.play({...options, fullscreen: 'true'});
    assert.strictEqual(fullscreenRequests.length, fullscreenCountBeforeWindowedPlayback,
        'a truthy non-boolean fullscreen value unexpectedly requested system fullscreen');
    await nonFullscreenInstance.stop(true);

    // Between two episodes the window waits in full screen; when nothing follows, it leaves at once.
    windowApi.endPlaybackSessionSoon = ended => windowActions.push(ended === true ? 'soon' : 'replaced');
    windowActions.length = 0;
    await nonFullscreenInstance.play(options);
    player.finished.emit();
    await nonFullscreenInstance.play(options);
    await nonFullscreenInstance.stop(false);
    await nonFullscreenInstance.play(options);
    await nonFullscreenInstance.stop(true);
    await nonFullscreenInstance.play(options);
    player.finished.emit();
    nonFullscreenInstance.destroy();
    nonFullscreenInstance.destroy();
    assert.deepStrictEqual(windowActions, ['begin', 'playback-fullscreen', 'soon', 'begin', 'playback-fullscreen', 'replaced',
        'begin', 'playback-fullscreen', 'end', 'begin', 'playback-fullscreen', 'soon', 'end']);
    // Another quality loads the same film anew: a window that has left full screen stays a window.
    windowActions.length = 0;
    await nonFullscreenInstance.play(options);
    await nonFullscreenInstance.play(options);
    assert.deepStrictEqual(windowActions, ['begin', 'playback-fullscreen']);
    await nonFullscreenInstance.stop(true);
    delete windowApi.endPlaybackSessionSoon;

    const flush = () => new Promise(resolve => setImmediate(resolve));
    async function fireNextTimer() {
        const [id, callback] = timers.entries().next().value;
        now += timerDelays.get(id);
        timers.delete(id);
        timerDelays.delete(id);
        callback();
        await flush();
    }
    // A real native preparation hold may exceed the ordinary startup window.
    // It must not be stopped or replaced with a transcode retry.
    const preparationInstance = nonFullscreenInstance;
    player.rifeExtensionStatus = async () => ({runtime: {
        startupWaiting: true, enginePreparing: true, preparingForItem: true,
        preparationElapsedMs: 30000,
    }});
    await preparationInstance.play(options);
    const stopsBeforePreparation = nativeStops;
    await fireNextTimer();
    assert.strictEqual(nativeStops, stopsBeforePreparation,
        'the startup watchdog aborted a valid native RIFE preparation hold');
    assert.ok(videoDialog, 'preparation removed the playback surface');
    assert.strictEqual(timers.size, 1, 'preparation lost its bounded startup watchdog');
    await fireNextTimer();
    assert.strictEqual(nativeStops, stopsBeforePreparation, 'a preparation recheck aborted the same item');
    preparationInstance.onPlaying();
    assert.strictEqual(timers.size, 0, 'successful preparation left a watchdog armed');
    await preparationInstance.stop(false);

    // Explicit pause is a user state, including when the engine becomes ready
    // while paused. It is never an unresponsive autoplay attempt.
    await preparationInstance.play(options);
    const stopsBeforePause = nativeStops;
    player.paused.emit();
    assert.strictEqual(timers.size, 0, 'explicit pause left the autoplay watchdog armed');
    assert.strictEqual(nativeStops, stopsBeforePause);
    await preparationInstance.stop(false);

    for (const runtime of [
        {startupWaiting: false, preparationElapsedMs: 30000},
        {startupWaiting: true, preparationElapsedMs: NaN},
        {startupWaiting: true, preparationElapsedMs: -1},
        {startupWaiting: true, preparationElapsedMs: 1000000},
    ]) {
        player.rifeExtensionStatus = async () => ({runtime});
        await preparationInstance.play(options);
        const stopsBeforeInvalidStatus = nativeStops;
        await fireNextTimer();
        assert.strictEqual(nativeStops, stopsBeforeInvalidStatus + 1,
            'absent, invalid or expired native preparation suppressed startup failure');
        assert.strictEqual(timers.size, 0);
    }

    player.rifeExtensionStatus = async () => { throw new Error('native status unavailable'); };
    await preparationInstance.play(options);
    const stopsBeforeRejection = nativeStops;
    await fireNextTimer();
    assert.strictEqual(nativeStops, stopsBeforeRejection + 1, 'status rejection disabled startup protection');

    let finishStatus;
    player.rifeExtensionStatus = () => new Promise(resolve => { finishStatus = resolve; });
    await preparationInstance.play(options);
    const stopsBeforeHungStatus = nativeStops;
    await fireNextTimer();
    assert.strictEqual(nativeStops, stopsBeforeHungStatus);
    assert.strictEqual(timers.size, 1, 'an unresponsive native bridge has no deadline');
    await fireNextTimer();
    assert.strictEqual(nativeStops, stopsBeforeHungStatus + 1, 'an unresponsive bridge hung autoplay forever');
    finishStatus({runtime: {startupWaiting: true, preparationElapsedMs: 30000}});
    await flush();
    assert.strictEqual(timers.size, 0, 'late native status resurrected failed playback');

    // A frozen native main thread answers late; its queued load starts right
    // after. Wait for it instead of stopping it, then report a real timeout.
    const faults = [];
    context.window.TigerestFaultReports = {record: fault => faults.push(fault), setPlayback() {}};
    player.rifeExtensionStatus = () => new Promise(resolve => { finishStatus = resolve; });
    await preparationInstance.play(options);
    const stopsBeforeFrozen = nativeStops;
    await fireNextTimer();
    now += 29000;
    finishStatus({runtime: {startupWaiting: false, preparationElapsedMs: 0}});
    await flush();
    assert.strictEqual(nativeStops, stopsBeforeFrozen, 'a late native answer stopped a load that had just resumed');
    assert.strictEqual(timers.size, 1, 'the resumed load has no bounded grace period');
    assert.strictEqual(faults.length, 0, 'a recovered startup was reported as a timeout');
    player.rifeExtensionStatus = async () => ({runtime: {startupWaiting: false, preparationElapsedMs: 0}});
    let given = 0; context.window.TigerestWatch = {failed: () => { given += 1; }};
    await fireNextTimer();
    assert.strictEqual(given, 1, 'the others in the room are not told that the film was given up');
    delete context.window.TigerestWatch;
    assert.strictEqual(nativeStops, stopsBeforeFrozen + 1, 'the grace period never ends');
    assert.strictEqual(faults.length, 1, 'a startup timeout was not reported');
    assert.strictEqual(faults[0].kind, 'startup-timeout');
    // No duration arrived for this load: mpv never opened the file.
    assert.strictEqual(faults[0].message, '播放器启动超时（114 秒）：视频文件一直没有打开，服务器传来的数据太慢。可以在播放菜单的「流媒体品质」里选低一些的码率，或稍后再试',
        'the timeout message must state the real wait and that the file never opened');
    assert.ok(faults[0].nativeDelayMs >= 29000, 'the report omits how long the native side was silent');
    player.rifeExtensionStatus = () => new Promise(resolve => { finishStatus = resolve; });
    await preparationInstance.play(options);
    await fireNextTimer();
    now += 5000;
    finishStatus({runtime: {startupWaiting: false, preparationElapsedMs: 0}});
    await flush();
    preparationInstance.onPlaying();
    assert.strictEqual(timers.size, 0, 'playback after a late answer left a watchdog armed');
    assert.strictEqual(faults.length, 1, 'a load that started after the freeze was reported');
    await preparationInstance.stop(false);
    delete context.window.TigerestFaultReports;

    await preparationInstance.play(options);
    await fireNextTimer();
    const oldStatus = finishStatus;
    await preparationInstance.stop(false);
    await preparationInstance.play(options);
    const currentTimer = [...timers.keys()][0];
    const stopsBeforeLateStatus = nativeStops;
    oldStatus({runtime: {startupWaiting: false, preparationElapsedMs: 0}});
    await flush();
    assert.strictEqual(nativeStops, stopsBeforeLateStatus, 'stale native status stopped a replacement item');
    assert.deepStrictEqual([...timers.keys()], [currentTimer], 'stale status changed the new startup watchdog');
    await preparationInstance.stop(false);

    // Single reads from a slow server took 15-29 s in reports; the watchdog
    // has to leave room for several of them.
    const STARTUP_DEADLINE = 75000;
    // A cold server: the moov-at-end MP4 opens slowly, the resume seek shows
    // the first frame just before the deadline and mpv refills its cache past it.
    async function fireTimerAt(time) {
        const [id, callback] = timers.entries().next().value;
        now = time;
        timers.delete(id);
        timerDelays.delete(id);
        callback();
        await flush();
    }
    player.rifeExtensionStatus = async () => ({runtime: {startupWaiting: false, preparationElapsedMs: 0}});
    await preparationInstance.play(options);
    const slowStart = now;
    const stopsBeforeSlowStart = nativeStops;
    assert.deepStrictEqual([...timerDelays.values()], [STARTUP_DEADLINE], 'the watchdog must leave room for several slow reads');
    now = slowStart + STARTUP_DEADLINE - 1500;
    player.buffering.emit(0);
    player.buffering.emit(3);
    player.buffering.emit(48);
    await fireTimerAt(slowStart + STARTUP_DEADLINE);
    assert.strictEqual(nativeStops, stopsBeforeSlowStart, 'the startup watchdog stopped a filling cache');
    assert.deepStrictEqual([...timerDelays.values()], [10000], 'a filling cache was not rechecked');
    now = slowStart + STARTUP_DEADLINE + 5000;
    player.buffering.emit(60);
    await fireTimerAt(slowStart + STARTUP_DEADLINE + 10000);
    assert.strictEqual(nativeStops, stopsBeforeSlowStart, 'continued cache progress was stopped');
    await fireTimerAt(slowStart + STARTUP_DEADLINE + 20000);
    assert.strictEqual(nativeStops, stopsBeforeSlowStart + 1, 'a cache that stopped filling never timed out');
    assert.strictEqual(timers.size, 0);

    // Progress belongs to one session: the next load starts from 0 %.
    await preparationInstance.play(options);
    const nextStart = now;
    now = nextStart + STARTUP_DEADLINE - 1000;
    player.buffering.emit(5);
    await fireTimerAt(nextStart + STARTUP_DEADLINE);
    assert.strictEqual(nativeStops, stopsBeforeSlowStart + 1, 'cache progress of the new load was ignored');
    preparationInstance.onPlaying();
    assert.strictEqual(timers.size, 0, 'playing after a slow start left a watchdog armed');
    await preparationInstance.stop(false);
    await preparationInstance.play(options);
    const repeatStart = now;
    await fireTimerAt(repeatStart + STARTUP_DEADLINE);
    assert.strictEqual(nativeStops, stopsBeforeSlowStart + 3,
        'old cache progress kept a new load without progress alive');

    player.rifeExtensionStatus = async () => ({runtime: {startupWaiting: true, preparationElapsedMs: 30000}});
    await preparationInstance.play(options);
    const stopsBeforeStuckPreparation = nativeStops;
    await fireNextTimer();
    now += 1000000;
    await fireNextTimer();
    assert.strictEqual(nativeStops, stopsBeforeStuckPreparation + 1,
        'a stale native elapsed value allowed an unlimited preparation hold');
    await preparationInstance.stop(true);

    // Reports 45e72bdb, bc5aeabd, 16b2e2ce, 81be97b7 and 20447485: the deadline
    // ended loads whose data was still arriving. The server is asked first.
    const requests = [];
    let serverAnswer = null;
    context.AbortController = AbortController;
    context.fetch = async (url, request = {}) => {
        requests.push({url, ...request});
        return serverAnswer(url, request);
    };
    const sends = (chunks, extra = {}) => () => {
        const left = [...chunks];
        return {ok: true, status: 206, type: 'basic', ...extra, body: {getReader: () => ({
            read: async () => left.length ? {done: false, value: {length: left.shift()}} : {done: true},
        })}};
    };
    const hangs = (url, request) => new Promise((resolve, reject) =>
        request.signal.addEventListener('abort', () => reject(new Error('aborted'))));
    const slowFaults = [];
    context.window.TigerestFaultReports = {record: fault => slowFaults.push(fault), setPlayback() {}};
    player.rifeExtensionStatus = async () => ({runtime: {startupWaiting: false, preparationElapsedMs: 0}});
    const settle = async () => { for (let turn = 0; turn < 4; turn++) await flush(); };
    async function openSlowly(answer, extra = {}) {
        requests.length = 0;
        serverAnswer = answer;
        await preparationInstance.play({...options, ...extra});
        const startedAt = now, stops = nativeStops;
        await fireNextTimer();
        await settle();
        return {startedAt, stopped: () => nativeStops - stops};
    }

    preparationInstance.connectionManager = instance.connectionManager;
    let load = await openSlowly(sends([40000, 40000]));
    assert.strictEqual(load.stopped(), 0, 'a load whose data still arrives was stopped at the deadline');
    const words = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures/wait-words.json'), 'utf8'));
    const slowNotice = words.long.file.replace('{leave}', words.leaveWays.desktopVideo);
    assert.strictEqual(requests.length, 1);
    assert.strictEqual(requests[0].url, 'http://127.0.0.1/video.mkv?api_key=lifecycle-token',
        'the server must be asked for the same file the player opens');
    assert.strictEqual(requests[0].headers.Range, 'bytes=0-65535', 'the question must stay small');
    assert.ok(requests[0].signal.aborted, 'the rest of the answer was left running beside the player');
    assert.deepStrictEqual([...timerDelays.values()], [20000], 'the server is not asked again');
    assert.strictEqual(body.notices.length, 1, 'the longer wait is not shown');
    assert.strictEqual(body.notices[0].children[0].textContent, slowNotice.split('。')[0]);
    await fireNextTimer();
    await settle();
    assert.strictEqual(requests.length, 2);
    assert.strictEqual(body.notices.length, 1, 'the notice was shown twice');
    preparationInstance.onPlaying();
    assert.strictEqual(body.notices.length, 0, 'playing left the notice on the screen');
    assert.strictEqual(timers.size, 0, 'playing left the longer wait armed');
    assert.strictEqual(slowFaults.length, 0, 'a load that started was reported');
    await preparationInstance.stop(false);

    // The wait has an end, and the message says what was seen.
    load = await openSlowly(sends([65536]));
    while (!load.stopped()) {
        assert.ok(now - load.startedAt < 330000, 'a file that never opens is waited for without end');
        await fireNextTimer();
        await settle();
    }
    assert.ok(now - load.startedAt >= 300000, 'the wait ended before a slow line could deliver the header');
    assert.match(slowFaults.at(-1).message, /^播放器启动超时（\d+ 秒）：视频文件一直没有打开，服务器传来的数据太慢。可以在播放菜单的「流媒体品质」里选低一些的码率，或稍后再试$/);
    assert.strictEqual(body.notices.length, 0, 'the timeout left the notice on the screen');

    // The user can end it at any time; the usual dialog offers the transcode.
    load = await openSlowly(sends([65536]));
    const stopsBefore = triggered.filter(event => event.name === 'stopped').length;
    body.notices[0].children[1].listeners.click();
    await settle();
    assert.strictEqual(load.stopped(), 1, 'the button does not end the wait');
    assert.strictEqual(triggered.filter(event => event.name === 'stopped').length, stopsBefore + 1);
    assert.strictEqual(timers.size, 0);
    assert.strictEqual(body.notices.length, 0);

    // A resume position in a file without an index: opened, but not playing.
    load = await openSlowly(sends([65536]), {playerStartPositionTicks: 2646300000});
    player.updateDuration.emit(1420000);
    body.notices[0].children[1].listeners.click();
    await settle();
    assert.match(slowFaults.at(-1).message, /：视频已经打开，但一直没有开始播放，可能是服务器传来的数据太慢。有些文件从中间继续播放时要先读完前面的内容，可以从头播放，或在播放菜单的「流媒体品质」里选低一些的码率$/);

    // No data: ended as before, without blaming the speed.
    for (const answer of [sends([]), sends([10], {ok: false, status: 404}), async () => { throw new Error('refused'); }]) {
        load = await openSlowly(answer);
        assert.strictEqual(load.stopped(), 1, 'a server that sends nothing was waited for');
        assert.match(slowFaults.at(-1).message, /（75 秒）：服务器没有传来视频数据。请检查网络和服务器，或稍后再试$/);
        assert.strictEqual(timers.size, 0);
    }
    load = await openSlowly(hangs);
    assert.strictEqual(load.stopped(), 0);
    assert.deepStrictEqual([...timerDelays.values()], [15000], 'a server that never answers has no deadline');
    await fireNextTimer();
    await settle();
    assert.strictEqual(load.stopped(), 1, 'a server that never answers hung the load');
    // Another host whose answer the page may not read.
    load = await openSlowly(async (url, request) => {
        if (request.mode !== 'no-cors') throw new TypeError('Failed to fetch');
        return {ok: false, status: 0, type: 'opaque'};
    });
    assert.strictEqual(load.stopped(), 0, 'media on another host is never waited for');
    // Leaving during the question ends it and never revives the old load.
    await preparationInstance.stop(false);
    load = await openSlowly(hangs);
    const question = requests[0].signal;
    await preparationInstance.stop(false);
    await settle();
    assert.ok(question.aborted, 'leaving left the question running');
    assert.strictEqual(timers.size, 0, 'a late answer armed the watchdog of a load that is gone');
    // The same with a part of the answer there already.
    load = await openSlowly(async (url, request) => {
        let first = true;
        return {ok: true, status: 206, body: {getReader: () => ({read: () => {
            if (first) { first = false; return Promise.resolve({done: false, value: {length: 100}}); }
            return new Promise((resolve, reject) => request.signal.addEventListener('abort', () => reject(new Error('aborted'))));
        }})}};
    });
    await preparationInstance.stop(false);
    await settle();
    assert.strictEqual(timers.size, 0, 'half an answer armed the watchdog of a load that is gone');
    assert.strictEqual(body.notices.length, 0, 'half an answer showed the notice of a load that is gone');

    // The video covers the page while another quality loads: said on the video, until it plays.
    const osd = [];
    player.showOsdText = (text, ms) => { osd.push([text, ms]); };
    player.windowVisible.emit(true);
    load = await openSlowly(sends([65536]));
    assert.strictEqual(body.notices.length, 0, 'a notice under the video was shown');
    assert.deepStrictEqual(osd, [[slowNotice, 35000]]);
    await fireNextTimer();
    await settle();
    assert.strictEqual(osd.length, 2, 'the text runs out while the wait goes on');
    preparationInstance.onPlaying();
    assert.deepStrictEqual(osd.at(-1), ['', 0], 'the text stays over the video that plays');
    await preparationInstance.stop(false);
    assert.strictEqual(osd.length, 3, 'a text that is gone was taken away again');
    player.windowVisible.emit(false);
    delete player.showOsdText;

    // Asking for these would start work on the server.
    for (const extra of [
        {playMethod: 'Transcode'},
        {url: 'http://127.0.0.1/videos/1/master.m3u8?PlaySessionId=2'},
        {mediaSource: {...options.mediaSource, IsInfiniteStream: true}},
        {mediaSource: {...options.mediaSource, LiveStreamId: 'tuner'}},
        {url: 'file:///D:/offline.mkv'},
        {url: 'http://viewer:secret@127.0.0.1/film.mkv'}, // no page may ask this one
    ]) {
        load = await openSlowly(sends([65536]), extra);
        assert.strictEqual(requests.length, 0, `asked the server for ${JSON.stringify(extra)}`);
        assert.strictEqual(load.stopped(), 1);
    }

    // The engine was ready long before a slow file opened: not its fault.
    player.rifeExtensionStatus = async () => ({runtime: {startupWaiting: true, preparationElapsedMs: 30000}});
    load = await openSlowly(sends([65536]));
    player.rifeExtensionStatus = async () => ({runtime: {startupWaiting: false, preparationElapsedMs: 0}});
    await fireNextTimer();
    await settle();
    assert.strictEqual(load.stopped(), 0, 'a finished RIFE preparation ended a slow load');
    assert.strictEqual(body.notices.length, 1);
    await preparationInstance.stop(false);
    assert.strictEqual(body.notices.length, 0, 'stopping left the notice on the screen');

    // Phones and tablets have no RIFE status and show their own loading sign.
    const rifeExtensionStatus = player.rifeExtensionStatus;
    delete player.rifeExtensionStatus;
    for (const system of [{isAndroid: true}, {isAndroid: false, isIPad: true}]) {
        context.window.api.system = system;
        load = await openSlowly(sends([65536]));
        assert.strictEqual(load.stopped(), 0, `${JSON.stringify(system)} still stops a load whose data arrives`);
        assert.strictEqual(body.notices.length, 0, 'a notice nobody can see was shown');
        preparationInstance.onPlaying();
        await preparationInstance.stop(false);
        // What to do about it is said in the words of that player's own menu.
        load = await openSlowly(sends([65536]));
        while (!load.stopped()) { await fireNextTimer(); await settle(); }
        assert.match(slowFaults.at(-1).message, system.isIPad ? /太慢。可以在播放器的「码率」里选低一些，或稍后再试$/ : /太慢。可以稍后再试$/);
    }
    // The web views of phones and tablets keep a secure page from asking a plain address; the desktop's does not.
    context.window.location = {protocol: 'https:'};
    for (const system of [{isAndroid: true}, {isAndroid: false, isIPad: true}, {isAndroid: false}]) {
        const mobile = system.isAndroid || system.isIPad;
        context.window.api.system = system;
        load = await openSlowly(sends([65536]));
        assert.strictEqual(requests.length, mobile ? 0 : 1);
        if (mobile) assert.match(slowFaults.at(-1).message, /视频文件一直没有打开/, 'blamed the server for a question nobody could ask');
        await preparationInstance.stop(false);
    }
    delete context.window.location;
    player.rifeExtensionStatus = rifeExtensionStatus;
    delete context.window.api.system;
    delete context.window.TigerestFaultReports;
    delete context.fetch;

    // Emby unbinds its stopped handler, awaits stop(false), then rebinds and
    // loads the selected episode. Resolving early lets an old cancel end it.
    for (const android of [true, false]) {
        context.window.api.system = {isAndroid: android};
        let finishNativeStop, completed = false;
        player.stop = () => android ? new Promise(resolve => {finishNativeStop = resolve;}) : undefined;
        await preparationInstance.play(options);
        const stopped = preparationInstance.stop(false).then(() => {completed = true;});
        await flush();
        assert.strictEqual(completed, false, `${android ? 'Android' : 'desktop'} stop resolved before native completion`);
        player.canceled.emit();
        player.stopped.emit();
        finishNativeStop?.(true);
        await stopped;
        await preparationInstance.play(options);
        assert.strictEqual(preparationInstance._sessionActive, true, 'old stop ended the selected episode');
        player.finished.emit();
    }
    preparationInstance.destroy();

    // Native END_FILE_ERROR ends playback without emitting stopped on desktop.
    // It must not arm a stop barrier that prevents every later play request.
    context.window.api.system = {isAndroid:false};
    player.stop = () => assert.fail('native error already ended the file; do not stop the idle core again');
    await preparationInstance.play(options);
    const errorsSoFar = triggered.filter(event => event.name === 'error').length;
    player.error.emit('unplayable URL');
    await flush();
    assert.strictEqual(preparationInstance._nativeStopPromise, null);
    // Declining the retry ends playback as if it had been stopped: an 'error' would open a second dialog or go on to
    // the next item.
    assert.strictEqual(triggered.filter(event => event.name === 'error').length, errorsSoFar);
    const declinedStop = triggered.filter(event => event.name === 'stopped').at(-1).args[0];
    assert.deepStrictEqual([declinedStop.playNext, declinedStop.resetPlayQueue], [false, true]);
    await preparationInstance.play(options);
    assert.strictEqual(preparationInstance._sessionActive,true,'a native error permanently blocked playback recovery');
    player.finished.emit();
    preparationInstance.destroy();

    // What the dialog says of a file that did not open, and what its button does then.
    {
        const asked = [], loads = [], errors = () => triggered.filter(event => event.name === 'error').length;
        let answer = null;
        const failing = new Player({...failureParts, confirm: question => { asked.push(question);
            return answer ? answer() : Promise.reject(new Error('declined')); }});
        const load = player.load;
        player.load = (...args) => { loads.push(args[0]); return load(...args); };
        const settle = async () => { for (let turn = 0; turn < 4; turn++) await flush(); };
        const fail = async (text, waitedMs = 0) => {
            await failing.play({...options, playerStartPositionTicks: 600000000});
            now += waitedMs;
            player.error.emit(text);
            await settle();
            return asked.at(-1);
        };
        // Until the first picture it stands where it will begin: another stream asked for by then goes on from there.
        await failing.play({...options, playerStartPositionTicks: 600000000});
        assert.strictEqual(failing.currentTime(), 60000);
        const updates = () => triggered.filter(event => event.name === 'timeupdate').length, told = updates();
        player.positionUpdate.emit(0);
        assert.strictEqual(failing.currentTime(), 60000, 'a report from before the first picture');
        assert.strictEqual(updates(), told, 'Jellyfin would skip an intro in a file that is not open');
        const wrapped = player.load;
        player.load = (...args) => { player.positionUpdate.emit(60010); return wrapped(...args); }; // the last word of the stream before
        await failing.play({...options, playerStartPositionTicks: 600000000});
        player.load = wrapped;
        player.positionUpdate.emit(0);
        assert.strictEqual(failing.currentTime(), 60000);
        for (const time of [60040, 0]) {
            player.positionUpdate.emit(time);
            assert.strictEqual(failing.currentTime(), time);
        }
        // The connection: the reason in words, and a second try of the same, not a transcode.
        for (const [cause, said] of [
            ['Timeout was reached', /^播放器连不上视频所在的服务器，等了 21 秒没有回应。网页还能打开，不代表新的连接也能连上。可以稍后再试，.*代理或 VPN，也可以开关一下再试。$/],
            ['Could not connect to server', /^播放器连不上视频所在的服务器。可以稍后再试/],
            ['Could not resolve hostname', /^播放器查不到服务器的地址（域名解析失败）。/],
            ['SSL peer certificate or SSH remote key was not OK', /^播放器和服务器之间没能建立加密连接（SSL peer/],
            ['Server returned nothing (no headers, no data)', /^播放器和服务器之间的连接断了（Server returned nothing/],
        ]) {
            const question = await fail(`loading failed: ${cause}`, 21040);
            assert.strictEqual(question.title, '无法播放');
            assert.match(question.text, said);
            assert.strictEqual(question.confirmText, '重试');
            assert.doesNotMatch(question.text, /转码/, 'a transcode mostly comes over the same connection');
        }
        // A phone call: nothing is wrong with the film. It may be tried as often as it takes, a transcode helps nobody.
        for (let i = 0; i < 3; i++) {
            answer = async () => {};
            const before = loads.length, question = await fail('正在通话，挂断后再播放');
            assert.deepStrictEqual([question.text, question.confirmText], ['正在通话，挂断后再播放。', '重试']);
            assert.strictEqual(loads.length, before + 2, 'not asked for again');
        }
        // The iPhone says so and then refuses the load: play() waits for the viewer's answer and follows it.
        const given = player.load;
        const refuse = times => { player.load = (...args) => { if (!times--) { player.load = given; return given(...args); } loads.push(args[0]); player.error.emit('正在通话，挂断后再播放'); args.at(-1)(false); return false; }; };
        for (const times of [1, 3]) {
            refuse(times);
            const before = loads.length, questions = asked.length;
            await failing.play({...options, playerStartPositionTicks: 600000000});
            assert.deepStrictEqual([asked.length - questions, loads.length - before], [times, times + 1], 'refused ' + times + ' times');
            assert.strictEqual(failing._sessionActive, true);
        }
        answer = async () => { throw new Error('declined'); };
        // Declined: the server's page hears of it once. A play() that failed as well would have it play a transcode.
        const pendingPlay = () => { const one = {}; failing.play({...options, playerStartPositionTicks: 600000000}).then(() => { one.done = 'played'; }, () => { one.done = 'failed'; }); return one; };
        refuse(1);
        const stops = () => triggered.filter(event => event.name === 'stopped').length;
        let once = asked.length, told1 = errors(), stopped1 = stops(), tried = loads.length, declined = pendingPlay();
        await settle(); await settle();
        assert.deepStrictEqual([asked.length - once, errors() - told1, stops() - stopped1, loads.length - tried, declined.done], [1, 0, 1, 1, undefined]);
        player.load = given;
        // Stopped from elsewhere while the question is open: another try finds nothing to go on with, and says so.
        {
            let say;
            answer = () => new Promise(resolve => { say = resolve; });
            refuse(1);
            const old = pendingPlay();
            await settle();
            player.load = given;
            failing.destroy();
            stopped1 = stops(); tried = loads.length;
            say();
            await settle();
            assert.deepStrictEqual([stops() - stopped1, loads.length - tried, old.done], [1, 0, undefined]);
        }
        // The word of the first load comes when it is being tried again: it is no failure of the second try.
        {
            let late;
            answer = async () => {};
            once = asked.length;
            player.load = (...args) => { player.load = given; late = args.at(-1); loads.push(args[0]); player.error.emit('正在通话，挂断后再播放'); return false; };
            const old = pendingPlay();
            await settle();
            late(false);
            await settle(); await settle();
            assert.deepStrictEqual([asked.length - once, failing._sessionActive, old.done], [1, true, 'played']);
            answer = async () => { throw new Error('declined'); };
        }
        // Jellyfin hears of no stop while it changes the stream of what plays: play() answers first. Also after a second
        // try, and where music was played before the film (it would go on taking that player for the current one), but not
        // for a film that begins by itself.
        context.window.TigerestServer = {isJellyfin: () => true};
        for (const [change, tries, transcoded, music] of [[true, 1], [true, 2], [false, 1], [true, 1, true], [false, 1], [false, 1, false, true]]) {
            failing.playbackManager = music ? {_currentPlayer: {currentSrc: () => null}} : undefined;
            if (change) { answer = null; await failing.play({...options, playerStartPositionTicks: 0}); player.playing.emit(); }
            // It breaks off, and the viewer takes the transcode: that is another stream of the same film too.
            if (transcoded) { answer = async () => {}; player.error.emit('loading failed: HTTP error 500'); await settle(); }
            let changing = change, heard = null, turn = 0;
            const hear = triggered.length;
            answer = async () => { if (++turn >= tries) throw new Error('declined'); };
            refuse(tries);
            const one = {};
            failing.play({...options, playerStartPositionTicks: 600000000}).then(() => { one.done = 'played'; changing = false; heard = triggered.slice(hear).some(event => event.name === 'stopped'); }, () => { one.done = 'failed'; });
            await settle(); await settle();
            for (const [id, run] of [...timers]) if (timerDelays.get(id) === undefined) { timers.delete(id); run(); }
            await settle();
            assert.deepStrictEqual([one.done, heard, changing], change || music ? ['played', false, false] : [undefined, null, false], JSON.stringify([change, tries, music]));
            const last = triggered.slice(hear).filter(event => event.name === 'stopped');
            assert.deepStrictEqual([last.length, last.at(-1).args[0].playNext], [1, false]);
            player.load = given;
        }
        // The question stays while music is started from elsewhere, which takes the video player down: no answer touches
        // what plays now, neither its queue nor by a film that plays beside it.
        const song = {currentSrc: () => 'song'}, over = {currentSrc: () => null};
        for (const [before, current, down, ended] of [[undefined, song, true, 0], [undefined, song, false, 0], [song, song, false, 0], [over, over, false, 1], [undefined, undefined, true, 1]])
        for (const [yes, text] of [[true, 'Timeout was reached'], [false, 'Timeout was reached'], [true, 'HTTP error 500']]) {
            if (yes && ended && (!down || /500/.test(text))) continue;   // tried again: it plays
            let say;
            answer = null;
            failing.playbackManager = {_currentPlayer: before, _playNextAfterEnded: true};
            await failing.play({...options, playerStartPositionTicks: 0});
            answer = () => new Promise((resolve, reject) => { say = () => yes ? resolve() : reject(new Error('declined')); });
            player.error.emit('loading failed: ' + text);
            await settle();
            const count = stops(), told = errors(), opened = loads.length;
            if (down) await failing.stop(true);
            failing.playbackManager._currentPlayer = current;
            say();
            await settle();
            assert.deepStrictEqual([stops() - count, failing.playbackManager._playNextAfterEnded, errors() - told, loads.length - opened], [ended, !ended, 0, 0], JSON.stringify([before?.currentSrc(), current?.currentSrc(), down, yes, text]));
            failing.playbackManager = undefined;
        }
        delete context.window.TigerestServer;
        // Another film was started while the question was open: neither answer touches it.
        for (const yes of [true, false]) {
            let say;
            answer = () => new Promise((resolve, reject) => { say = () => yes ? resolve() : reject(new Error('declined')); });
            refuse(1);
            const old = pendingPlay();
            await settle();
            player.load = given;
            answer = null;
            await failing.play({...options, playerStartPositionTicks: 0});
            const before = [loads.length, errors(), failing._sessionId, nativeStops];
            say();
            await settle(); await settle();
            assert.deepStrictEqual([[loads.length, errors(), failing._sessionId, nativeStops], old.done], [before, undefined], 'answered ' + yes);
        }
        // Everything else is offered a transcode as before.
        for (const [text, said] of [
            ['loading failed: HTTP error 404', /^服务器没有给出这个视频（HTTP 404）：服务器上找不到这个文件。要让服务器转码后再试一次吗？$/],
            ['loading failed: HTTP error 401', /（HTTP 401）：没有权限，或者登录已经失效。/],
            ['loading failed: HTTP error 503', /（HTTP 503）：服务器出错了。/],
            ['loading failed: HTTP error 416', /（HTTP 416）。要让服务器转码/],
            ['loading failed', /^播放器打不开这个视频。要让服务器转码后再试一次吗？$/],
            ['unrecognized file format', /^播放器认不出收到的内容：可能不是视频，或者文件不完整。要让服务器转码后再试一次吗？$/],
            ['no audio or video data played', /^播放器打开了这个视频，但没有放出画面和声音：可能文件里没有，也可能数据没有传完整。要让服务器转码/],
            ['video output initialization failed', /^播放器没能打开画面输出。要让服务器转码/],
            ['not supported', /^not supported。要让服务器转码/],
            ['mpv 无法播放此媒体，请检查地址、格式和网络。', /^mpv 无法播放此媒体，请检查地址、格式和网络。要让服务器转码/],
        ]) {
            const question = await fail(text);
            assert.match(question.text, said);
            assert.strictEqual(question.confirmText, '转码重试');
        }
        // Accepted for the connection: the same address again from the same place, and Emby hears of no error.
        answer = async () => {};
        let before = errors(); loads.length = 0;
        await fail('loading failed: Timeout was reached');
        assert.strictEqual(loads.length, 2, 'the file was not asked for again');
        assert.strictEqual(loads[0], loads[1]);
        assert.strictEqual(failing._sessionActive, true);
        assert.strictEqual(failing._currentPlayOptions.playerStartPositionTicks, 600000000);
        assert.strictEqual(errors(), before, 'Emby would have asked for a transcode');
        // It fails again: the video may be on another host than the server, which can still transcode it.
        const questions = asked.length;
        player.error.emit('loading failed: Could not connect to server');
        await settle();
        assert.strictEqual(asked.length, questions + 1, 'the second failure was not told');
        assert.match(asked.at(-1).text, /^播放器连不上视频所在的服务器。.*再试。已经重试过一次。要改让服务器转码后再试吗？$/);
        assert.strictEqual(asked.at(-1).confirmText, '转码重试');
        assert.strictEqual(loads.length, 2, 'the same address was asked for a third time');
        assert.strictEqual(errors(), before + 1);
        assert.strictEqual(triggered.filter(event => event.name === 'error').at(-1).args[0].streamInfo, undefined, 'Emby reads its own of what was played');
        // Another try later starts anew, and so does one after it has played for a while.
        assert.strictEqual((await fail('loading failed: Timeout was reached')).confirmText, '重试');
        player.playing.emit();
        player.error.emit('loading failed: Timeout was reached');
        await settle();
        assert.strictEqual(asked.at(-1).confirmText, '重试');
        answer = null;
        // Accepted for a transcode: that is Emby's.
        answer = async () => {}; before = errors(); loads.length = 0;
        await fail('loading failed: HTTP error 500');
        assert.strictEqual(loads.length, 1);
        assert.strictEqual(errors(), before + 1);
        // Declined on Jellyfin: it would show a second dialog of its own for an error, so the playback just ends.
        context.window.TigerestServer = {isJellyfin: () => true};
        const ends = () => triggered.filter(event => event.name === 'stopped');
        const endsBefore = ends().length; answer = null; before = errors();
        await fail('loading failed: Timeout was reached');
        assert.strictEqual(errors(), before, 'Jellyfin was told of an error the viewer had answered');
        assert.strictEqual(ends().length, endsBefore + 1);
        assert.strictEqual(ends().at(-1).args[0].playNext, false);
        assert.strictEqual(ends().at(-1).args[0].resetPlayQueue, true);
        assert.strictEqual(failing._currentPlayOptions, null);
        // A transcode is asked for by the name Jellyfin has a text for.
        answer = async () => {};
        await fail('loading failed: HTTP error 500');
        assert.strictEqual(triggered.filter(event => event.name === 'error').at(-1).args[0].type, 'MEDIA_DECODE_ERROR');
        delete context.window.TigerestServer;
        // Another item came up before the question was answered.
        let accept; answer = () => new Promise(resolve => { accept = resolve; });
        loads.length = 0;
        await fail('loading failed: Timeout was reached');
        answer = null;
        await failing.play(options);
        accept(); await settle();
        assert.strictEqual(loads.length, 2, 'the old item was started over the new one');
        // Or the player was closed.
        answer = () => new Promise(resolve => { accept = resolve; });
        loads.length = 0;
        await fail('loading failed: Timeout was reached');
        failing.destroy(); accept(); await settle();
        assert.strictEqual(loads.length, 1, 'a closed player began again');
        player.load = load;
    }

    const idleInstance = new Player({loading, events:{trigger(){}}, appSettings:{get(){},set(){}},
        dashboard:{default:{setBackdropTransparency(){}}}});
    await idleInstance.stop(true); // A never-started native core has no END_FILE to await.

    player.stop = () => undefined;
    await preparationInstance.play(options);
    const timedStop = preparationInstance.stop(true);
    const rejectedStop = assert.rejects(timedStop,/未能完成停止/);
    await fireNextTimer();
    await rejectedStop;
    for (const name of signalNames) assert.strictEqual(player[name].handlers.size,0,'timeout still releases '+name);
    await assert.rejects(preparationInstance.play(options),/未能完成停止/);
    await preparationInstance.play(options);
    assert.strictEqual(preparationInstance._sessionActive,true,'a failed stop promise is cleared for subsequent recovery');
    player.finished.emit();
    preparationInstance.destroy();

    // Emby 4.10 onPlaybackStopped synchronously destroys the player when
    // playNext:false leaves no next player. Native END_FILE arrives afterward.
    const originalEvents = preparationInstance.events;
    preparationInstance.events = {
        trigger(target, name, args) {
            originalEvents.trigger(target, name, args);
            if (name === 'stopped') target.destroy();
        },
    };
    for (const completionSignal of ['stopped', 'error', 'finished']) {
        player.stop = () => undefined;
        await preparationInstance.play(options);
        let completed = false;
        const stopped = preparationInstance.stop(true).then(() => {completed = true;});
        await flush();
        assert.strictEqual(completed, false, 'SDK cleanup cannot acknowledge native completion');
        assert.strictEqual(player.stopped.handlers.size, 1,
            'SDK destroy removed the independent native stop completion listener');
        assert.strictEqual(player.error.handlers.size, 1,
            'SDK destroy removed the independent native error completion listener');
        for (const name of signalNames.filter(name => name !== 'stopped' && name !== 'error'))
            assert.strictEqual(player[name].handlers.size, 0, 'SDK destroy still releases UI signal ' + name);
        const loadsBeforeReplay = loads;
        const replay = preparationInstance.play(options);
        await flush();
        assert.strictEqual(loads, loadsBeforeReplay, 'a new play bypassed the pending native stop');
        player[completionSignal].emit('native file ended');
        if (completionSignal === 'finished') {
            // PlayerComponent emits finished then stopped for native EOF.
            await flush();
            assert.strictEqual(completed, false, 'EOF bypassed the native stopped completion barrier');
            assert.strictEqual(loads, loadsBeforeReplay, 'EOF started replacement before native stopped');
            player.stopped.emit();
        }
        await stopped;
        await replay;
        assert.strictEqual(completed, true, completionSignal + ' did not settle stop after SDK destroy');
        assert.strictEqual(preparationInstance._sessionActive, true, 'SDK cleanup blocked subsequent playback');
        for (const name of signalNames)
            assert.strictEqual(player[name].handlers.size, 1, 'completion leaked a temporary ' + name + ' connection');
        player.finished.emit();
        for (const name of signalNames)
            assert.strictEqual(player[name].handlers.size, 0, 'SDK final cleanup leaked ' + name);
        assert.strictEqual(timers.size, 0, 'native completion retained a stop timeout');
    }

    // A command error and a missing END_FILE also release their private
    // listeners, even though SDK destruction already removed ordinary ones.
    player.stop = () => { throw new Error('native stop command rejected'); };
    await preparationInstance.play(options);
    await assert.rejects(preparationInstance.stop(true), /native stop command rejected/);
    for (const name of signalNames)
        assert.strictEqual(player[name].handlers.size, 0, 'command error leaked ' + name);
    assert.strictEqual(timers.size, 0, 'command error retained the stop timeout');
    await assert.rejects(preparationInstance.play(options), /native stop command rejected/);
    player.stop = () => undefined;
    await preparationInstance.play(options);
    const destroyedTimeout = preparationInstance.stop(true);
    const destroyedRejected = assert.rejects(destroyedTimeout, /未能完成停止/);
    await fireNextTimer();
    await destroyedRejected;
    for (const name of signalNames)
        assert.strictEqual(player[name].handlers.size, 0, 'SDK-destroyed timeout leaked ' + name);
    assert.strictEqual(timers.size, 0, 'SDK-destroyed timeout retained its timer');
    preparationInstance.events = originalEvents;

    // Dynamic range for automatic Windows HDR: Emby and Jellyfin fields, and
    // no guess when the server transcodes.
    const range = (video, extra = {}) => instance.tryGetDynamicRange({url: 'http://s/Videos/1/stream.mkv',
        mediaSource: {MediaStreams: [{Type: 'Audio'}, {Type: 'Video', ...video}], ...extra}});
    assert.strictEqual(range({VideoRange: 'HDR', ExtendedVideoType: 'Hdr10'}), 'hdr');
    assert.strictEqual(range({VideoRange: 'SDR', ExtendedVideoType: 'None'}), 'sdr');
    assert.strictEqual(range({ColorTransfer: 'arib-std-b67'}), 'hdr');
    assert.strictEqual(range({VideoRangeType: 'DOVIWithHDR10', DvProfile: 8, DvBlSignalCompatibilityId: 1}), 'hdr');
    assert.strictEqual(range({VideoRangeType: 'DOVIWithHLG'}), 'hdr');
    assert.strictEqual(range({VideoRange: 'HDR', ExtendedVideoType: 'DolbyVision', ExtendedVideoSubType: 'DoviProfile81'}), 'hdr');
    // Without an HDR10/HLG base layer Android must not hand the stream to MediaCodec.
    assert.strictEqual(range({VideoRangeType: 'DOVI', DvProfile: 5, DvBlSignalCompatibilityId: 0}), 'dovi');
    assert.strictEqual(range({VideoRange: 'HDR', ExtendedVideoType: 'DolbyVision', ExtendedVideoSubType: 'DoviProfile50'}), 'dovi');
    assert.strictEqual(range({VideoRangeType: 'DOVIWithSDR'}), 'dovi');
    assert.strictEqual(range({VideoRangeType: 'SDR', ColorTransfer: 'bt709'}), 'sdr');
    assert.strictEqual(range({VideoRange: 'HDR'}, {TranscodingUrl: '/videos/1/master.m3u8'}), '');
    assert.strictEqual(instance.tryGetDynamicRange({mediaSource: {MediaStreams: [{Type: 'Audio'}]}}), '');

    // Issue 39: Emby's intro markers reach uosc under the conditions of Emby's own button.
    const ticks = seconds => seconds * 1e7;
    const marked = [{StartPositionTicks: 0}, {StartPositionTicks: ticks(12), MarkerType: 'IntroStart'},
        {StartPositionTicks: ticks(101.5), MarkerType: 'IntroEnd'}, {StartPositionTicks: ticks(1300), MarkerType: 'CreditsStart'}];
    const withChapters = (chapters, extra = {}) =>
        ({...options, mediaSource: {...options.mediaSource, Chapters: chapters}, ...extra});
    const published = async playOptions => {
        introSkips.length = 0;
        instance._currentPlayOptions = playOptions;
        instance._sessionActive = true;
        await instance.publishIntroSkip(playOptions);
        return JSON.parse(JSON.stringify(introSkips));
    };
    assert.deepStrictEqual(await published(withChapters(marked)), [{start: 12, end: 101.5, auto: false}],
        'the intro markers were not published in seconds for the button mode');
    assert.deepStrictEqual(JSON.parse(JSON.stringify(premiereChecks.at(-1))),
        {feature: 'dvr', options: {viewOnly: true, showDialog: false, serverId: 'lifecycle-server'}},
        "the check must be Emby's own, without a dialog");
    introSkipMode = 'AutoSkip';
    assert.deepStrictEqual(await published(withChapters(marked)), [{start: 12, end: 101.5, auto: true}]);
    // In a 一起看 room a jump is a seek for everyone: the button stays, nothing skips by itself.
    context.window.TigerestWatch = {inRoom: () => true};
    assert.deepStrictEqual(await published(withChapters(marked)), [{start: 12, end: 101.5, auto: false}]);
    delete context.window.TigerestWatch;
    introSkipMode = undefined; // a user configuration saved before the setting existed
    assert.deepStrictEqual(await published(withChapters(marked)), [{start: 12, end: 101.5, auto: false}]);
    introSkipMode = 'None';
    assert.deepStrictEqual(await published(withChapters(marked)), [], 'the user turned intro skipping off');
    introSkipMode = 'ShowButton';
    // Emby's reading of a start marker without an end marker: the next chapter ends the intro.
    assert.deepStrictEqual(await published(withChapters([{StartPositionTicks: ticks(3), MarkerType: 'IntroStart'},
        {StartPositionTicks: ticks(93)}])), [{start: 3, end: 93, auto: false}]);
    assert.deepStrictEqual(await published({...options, item: {...options.item, Chapters: marked}}),
        [{start: 12, end: 101.5, auto: false}], "the item's chapters stand in for a media source without any");
    const checksBefore = premiereChecks.length;
    assert.deepStrictEqual(await published(withChapters([{StartPositionTicks: 0}, {StartPositionTicks: ticks(90)}])), [],
        'chapters without markers are no intro');
    assert.deepStrictEqual(await published(withChapters([{StartPositionTicks: ticks(12), MarkerType: 'IntroStart'}])), [],
        'an intro needs an end');
    assert.deepStrictEqual(await published(withChapters(marked, {transcodingOffsetTicks: ticks(600)})), [],
        'a transcode that starts at an offset has another clock than the markers');
    assert.strictEqual(premiereChecks.length, checksBefore, 'an item without an intro must not ask about Emby Premiere');
    const warn = console.warn;
    const warnings = [];
    console.warn = message => warnings.push(message);
    try {
        premiere = false;
        assert.deepStrictEqual(await published(withChapters(marked)), [], 'a server without Emby Premiere gets no intro skip');
        assert.deepStrictEqual(warnings, ['[MPV] Intro skip is unavailable: Emby Premiere was not confirmed']);
    } finally {
        console.warn = warn;
        premiere = true;
    }
    // The answer for an item that is no longer the playing one is dropped.
    let openGate;
    premiereGate = new Promise(resolve => { openGate = resolve; });
    const first = withChapters(marked);
    introSkips.length = 0;
    instance._currentPlayOptions = first;
    const pending = instance.publishIntroSkip(first);
    instance._currentPlayOptions = withChapters(marked);
    openGate();
    await pending;
    premiereGate = null;
    assert.deepStrictEqual(introSkips, [], "the previous item's intro reached the next item");
    // Playing an item publishes its marker after the load.
    introSkips.length = 0;
    player.stop = () => { nativeStops += 1; player.stopped.emit(); };
    await instance.play(withChapters(marked));
    await new Promise(resolve => setImmediate(resolve));
    assert.deepStrictEqual(JSON.parse(JSON.stringify(introSkips)), [{start: 12, end: 101.5, auto: false}]);
    // Android and iPad hosts have no such call.
    delete player.setIntroSkip;
    await instance.publishIntroSkip(withChapters(marked));

    // The server's own previews for the seek line: their address, for the item that plays.
    const previews = [];
    player.setSeekPreviews = address => { previews.push(address); };
    const preview = more => { previews.length = 0; instance.publishSeekPreviews({...options, ...more}); return [...previews]; };
    const episode = {...options.item, Id: 'item-1'};
    assert.deepStrictEqual(preview({item: episode}), ['http://127.0.0.1/emby/Videos/item-1/index.bif?Width=320&api_key=lifecycle-token']);
    assert.deepStrictEqual(preview({item: episode, mediaSource: {...options.mediaSource, ItemId: 'version-2'}}),
        ['http://127.0.0.1/emby/Videos/version-2/index.bif?Width=320&api_key=lifecycle-token'], 'another version has pictures of its own');
    assert.deepStrictEqual(preview({item: {...episode, MediaType: 'Audio'}}), []);
    assert.deepStrictEqual(preview({item: episode, transcodingOffsetTicks: ticks(600)}), [], 'another clock than the pictures');
    assert.deepStrictEqual(preview({}), [], 'a file without an item has none');
    context.window.TigerestServer = {isJellyfin: () => true};
    assert.deepStrictEqual(preview({item: episode}), [], 'Jellyfin has another form of them');
    delete context.window.TigerestServer;
    const interfaceBefore = context.window.jmpInfo.settings.mpv;
    context.window.jmpInfo.settings.mpv = {...interfaceBefore, enableUosc: false};
    assert.deepStrictEqual(preview({item: episode}), [], 'nobody would show them');
    context.window.jmpInfo.settings.mpv = interfaceBefore;
    previews.length = 0;
    await instance.play({...options, item: episode});
    assert.strictEqual(previews.length, 1, 'a load does not hand over the address');
    await instance.stop(false);
    delete player.setSeekPreviews;
    instance.publishSeekPreviews({...options, item: episode}); // Android and iPad hosts have no such call

    // Sound tracks and subtitles: what the players of phones and tablets are told for their own menus, and
    // mpv's number of the chosen track. A transcode carries the chosen track alone.
    const sounds = [], subtitles = [], loaded = [], plainLoad = player.load;
    player.load = (...args) => { loaded.push(args.map((value, at) => at === 2 ? JSON.parse(JSON.stringify(value)) : value)); plainLoad(...args); };
    player.setAudioStream = track => { sounds.push(track); };
    player.setSubtitleStream = track => { subtitles.push(track); };
    player.audioStreamRequested = new Signal();
    player.subtitleStreamRequested = new Signal();
    const tracks = [{Index: 0, Type: 'Video'}, {Index: 1, Type: 'Audio', DisplayTitle: 'Japanese AAC', Language: 'jpn'}, {Index: 2, Type: 'Audio', Language: 'chi'},
        {Index: 3, Type: 'Audio', IsExternal: true, DisplayTitle: 'commentary.mka'}, {Index: 4, Type: 'Subtitle', DisplayTitle: '简体中文', Language: 'chi'}, {Index: 5, Type: 'Subtitle'}];
    const withTracks = more => ({...options, mediaSource: {DefaultAudioStreamIndex: 2, DefaultSubtitleStreamIndex: 5, MediaStreams: tracks}, ...more});
    for (const system of [{isAndroid: true}, {isAndroid: false, isIPad: true}, {isAndroid: false}]) {
        context.window.api.system = system;
        instance.destroy();
        await instance.play(withTracks());
        assert.deepStrictEqual(loaded.at(-1)[2].media, system.isAndroid || system.isIPad ? {
            subtitleStreams: [{index: 4, title: '简体中文', language: 'chi'}, {index: 5, title: '字幕', language: ''}],
            audioStreams: [{index: 1, title: 'Japanese AAC', language: 'jpn'}, {index: 2, title: 'chi', language: 'chi'}],
            audioStreamIndex: 2, subtitleStreamIndex: 5,
        } : {}, `${JSON.stringify(system)}: the lists for the native menus`);
        assert.deepStrictEqual(loaded.at(-1).slice(3, 5), [2, 2], 'the tracks of the file itself');
        const chosen = [];
        player.trackChosen = system.isAndroid ? (...track) => { chosen.push(track); } : undefined;      // a player without marks has none
        instance.setSubtitleStreamIndex(4);
        instance.setAudioStreamIndex(1);
        assert.deepStrictEqual(chosen, system.isAndroid ? [['Subtitle', 4], ['Audio', 1]] : [], 'the server\'s numbers, whoever chose them');
        assert.strictEqual(sounds.at(-1), 1);
        instance.setAudioStreamIndex(-1);
        assert.strictEqual(sounds.at(-1), -1);
        // The page's playback manager takes a choice from the native menu; without one the player does it.
        const asked = [];
        context.window.tigerestSelectTrack = (type, index) => { asked.push([type, index]); return true; };
        subtitles.length = 0;
        sounds.length = 0;
        player.subtitleStreamRequested.emit(4);
        player.audioStreamRequested.emit(2);
        assert.deepStrictEqual([asked, subtitles, sounds], [[['Subtitle', 4], ['Audio', 2]], [], []]);
        context.window.tigerestSelectTrack = () => false;
        player.subtitleStreamRequested.emit(4);
        player.audioStreamRequested.emit(2);
        delete context.window.tigerestSelectTrack;
        player.subtitleStreamRequested.emit(-1);
        player.audioStreamRequested.emit(1);
        assert.deepStrictEqual([subtitles, sounds], [[1, -1], [2, 1]]);
        await instance.play(withTracks({playMethod: 'Transcode', mediaSource: {MediaStreams: tracks}}));
        if (system.isAndroid || system.isIPad) assert.deepStrictEqual([loaded.at(-1)[2].media.audioStreamIndex, loaded.at(-1)[2].media.subtitleStreamIndex], [-1, -1], 'none was chosen');
        await instance.play(withTracks({playMethod: 'Transcode'}));
        assert.strictEqual(loaded.at(-1)[3], 1, 'a transcode has one sound track, whichever was chosen');
        instance.setAudioStreamIndex(2);
        assert.strictEqual(sounds.at(-1), 1, 'mpv would fall silent for a track that is not there');
        await instance.stop(false);
    }
    // The desktop player is told of the subtitles the server keeps in files of their own: mpv does not know them
    // before one is chosen. Nothing was chosen at the start here, as when Emby remembers 「off」.
    const beside = [{Index: 0, Type: 'Video'}, {Index: 1, Type: 'Audio'},
        {Index: 2, Type: 'Subtitle', IsExternal: true, DeliveryMethod: 'External', DeliveryUrl: '/Videos/7/s/Subtitles/2/0/Stream.ass?api_key=K', DisplayTitle: 'Chinese (ASS)', Language: 'chi'},
        {Index: 3, Type: 'Subtitle', IsExternal: true, DeliveryMethod: 'External', DeliveryUrl: 'http://files.example/a.srt'},
        {Index: 4, Type: 'Subtitle', IsExternal: true, DeliveryMethod: 'Encode', DisplayTitle: 'burned in'},
        {Index: 5, Type: 'Subtitle', DeliveryMethod: 'External', DeliveryUrl: '/Videos/7/s/Subtitles/5/0/Stream.ass', DisplayTitle: 'inside the video'}];
    const chinese = {index: 2, title: 'Chinese (ASS)', language: 'chi', url: new URL('/Videos/7/s/Subtitles/2/0/Stream.ass?api_key=K', options.url).href},
        other = {index: 3, title: '字幕', language: '', url: 'http://files.example/a.srt'},
        inside = {index: 5, title: 'inside the video', language: '', url: new URL('/Videos/7/s/Subtitles/5/0/Stream.ass', options.url).href};
    for (const [system, playMethod, expected] of [[{}, 'DirectStream', [chinese, other]], [{}, 'Transcode', [chinese, other, inside]],
        [{isAndroid: true}, 'DirectStream'], [{isIPad: true}, 'DirectStream']]) {
        context.window.api.system = system;
        instance.destroy();
        await instance.play({...options, playMethod, mediaSource: {DefaultSubtitleStreamIndex: null, MediaStreams: beside}});
        assert.deepStrictEqual(loaded.at(-1)[2].media.subtitleFiles, expected, `${JSON.stringify(system)} ${playMethod}`);
        assert.strictEqual(loaded.at(-1)[4], -1, 'what the server left off stays off');
        subtitles.length = 0;
        player.subtitleStreamRequested.emit(2);
        assert.deepStrictEqual(subtitles, ['#,' + chinese.url], 'one of them is opened by its address');
        await instance.stop(false);
    }
    // A 27 GB film with nine text subtitles in it: the server says "External" of every one, because it could hand
    // them out as files, and reads the whole film before it can. In the file that plays they are there already, so
    // each is taken by its place among them. Files beside the video do not count, wherever the server lists them.
    const text = (Index, more) => ({Index, Type: 'Subtitle', DeliveryMethod: 'External', DeliveryUrl: `/Videos/8/s/Subtitles/${Index}/0/Stream.srt`, ...more});
    const film = [{Index: 0, Type: 'Video'}, {Index: 1, Type: 'Audio'}, {Index: 2, Type: 'Audio'},
        text(9, {IsExternal: true}), text(3), text(4, {IsExternal: false}), {Index: 5, Type: 'Subtitle', DeliveryMethod: 'Encode'}, text(10, {IsExternal: true}), text(7), text(6)];
    const file = index => '#,' + new URL(`/Videos/8/s/Subtitles/${index}/0/Stream.srt`, options.url).href;
    const direct = {3: 1, 4: 2, 5: 3, 6: 4, 7: 5, 9: file(9), 10: file(10)};
    const converted = {...direct, 3: file(3), 4: file(4), 6: file(6), 7: file(7)};
    for (const system of [{}, {isAndroid: true}, {isIPad: true}]) {
        context.window.api.system = system;
        for (const [playMethod, expected] of [['DirectPlay', direct], ['DirectStream', direct], [undefined, direct], ['Transcode', converted]]) {
            for (const [index, wanted] of Object.entries(expected)) {
                await instance.play({...options, playMethod, mediaSource: {DefaultAudioStreamIndex: 1, DefaultSubtitleStreamIndex: Number(index), MediaStreams: film}});
                assert.strictEqual(loaded.at(-1)[4], wanted, `${JSON.stringify(system)} ${playMethod}: subtitle ${index} at the start`);
            }
            subtitles.length = 0;
            for (const index of Object.keys(expected)) instance.setSubtitleStreamIndex(Number(index));
            instance.setSubtitleStreamIndex(-1);
            instance.setSubtitleStreamIndex(42);
            assert.deepStrictEqual(subtitles, [...Object.values(expected), -1, -1], `${JSON.stringify(system)} ${playMethod}: chosen while it plays`);
            // Another sound track does not change which file or track a subtitle is.
            instance.setAudioStreamIndex(2);
            instance.setSubtitleStreamIndex(7);
            assert.strictEqual(subtitles.at(-1), expected[7]);
            // The desktop's own list has the files and nothing that is a track of the stream: one entry for each of them.
            if (!system.isAndroid && !system.isIPad) assert.deepStrictEqual(
                loaded.at(-1)[2].media.subtitleFiles.map(({index, url}) => [index, '#,' + url]),
                film.filter(stream => String(expected[stream.Index]).startsWith('#')).map(stream => [stream.Index, expected[stream.Index]]));
        }
        await instance.stop(false);
    }
    // Jellyfin answers in the same way, with addresses that lack its Base URL.
    context.window.api.system = {};
    context.window.TigerestServer = {isJellyfin: () => true};
    context.window.ApiClient = {serverAddress: () => 'http://127.0.0.1/jellyfin'};
    for (const [playMethod, index, wanted] of [['DirectPlay', 7, 5], ['DirectPlay', 9, '#,http://127.0.0.1/jellyfin/Videos/8/s/Subtitles/9/0/Stream.srt'],
        ['Transcode', 7, '#,http://127.0.0.1/jellyfin/Videos/8/s/Subtitles/7/0/Stream.srt']]) {
        await instance.play({...options, item: {Name: 'x', ServerId: 'other'}, playMethod, mediaSource: {DefaultSubtitleStreamIndex: index, MediaStreams: film}});
        assert.strictEqual(loaded.at(-1)[4], wanted, `Jellyfin ${playMethod} ${index}`);
    }
    await instance.stop(false);
    delete context.window.TigerestServer; delete context.window.ApiClient;
    context.window.api.system = {isAndroid: false};
    instance.destroy();
    assert.deepStrictEqual([player.audioStreamRequested.handlers.size, player.subtitleStreamRequested.handlers.size], [0, 0], 'a menu of the next player asks once');

    // The desktop's own sign for the time until the first picture: from the request to the server on, and gone when nothing comes of it.
    const manager = {}, waits = [], heard = {};
    const parts = {...failureParts, requests: manager, events: {trigger() {}, on(target, name, handler) {
        assert.strictEqual(target, manager); heard[name] = handler; }}};
    let shown = loading.showCount;
    const phone = new Player(parts);
    heard.playbackrequest({}, phone, {NowPlayingItem: {Id: '8', MediaType: 'Video'}});
    await phone.play({...options, fullscreen: true});
    assert.strictEqual(loading.showCount, ++shown, 'a player without that sign keeps the one of the page');
    await phone.stop(true);
    const follow = [];
    player.expectPlayback = (coming, follows) => { waits.push(coming); follow.push(follows); };
    player.startLeft = new Signal();
    player.startBlackChanged = new Signal();
    const desktop = new Player(parts);
    assert.deepStrictEqual([player.startBlackChanged.handlers.size, waits.length], [1, 0], 'a local file begins without a word of the page, and Back went to the page beneath its black');
    const request = (state, by = desktop) => heard.playbackrequest({}, by, state);
    request({NowPlayingItem: {MediaType: 'Audio'}});
    request({NowPlayingItem: {Id: '8', MediaType: 'Video'}, IsBackgroundPlayback: true});
    request({NowPlayingItem: {Id: '8', MediaType: 'Video'}}, {isLocalPlayer: false});
    // Trailers of the web play in the page, with a player of its own: nothing would ever end the sign over them.
    const tube = {isLocalPlayer: true, canPlayMediaType: () => true};
    request({NowPlayingItem: {MediaType: 'Video', Type: 'Trailer', Url: 'https://example.com/watch?v=1'}}, tube);
    request({NowPlayingItem: {MediaType: 'Video', Type: 'Trailer', Url: 'https://example.com/watch?v=1'}}, null);
    request({NowPlayingItem: {Id: '8', MediaType: 'Video'}}, tube);
    request({});
    request(undefined);
    assert.deepStrictEqual(waits, [], 'music, a video behind a page, another device and another player are not waited for here');
    // The player that was there before can be named, or none yet.
    for (const by of [desktop, null, {isLocalPlayer: true, canPlayMediaType: type => type === 'Audio'}]) {
        request({NowPlayingItem: {Id: '8', MediaType: 'Video'}}, by);
        heard.playbackcancelled();
    }
    assert.deepStrictEqual(waits.splice(2), [true, false, true, false]);
    assert.deepStrictEqual(waits, [true, false]);
    const streams = [{Type: 'Audio'}, {Type: 'Video', Width: 3840, Height: 1608}];
    await desktop.play({...options, playMethod: 'DirectPlay', mediaSource: {...options.mediaSource, MediaStreams: streams}});
    assert.deepStrictEqual(waits, [true, false, true]);
    assert.strictEqual(loading.showCount, shown, 'two signs turned side by side');
    assert.deepStrictEqual([loaded.at(-1)[2].videoWidth, loaded.at(-1)[2].videoHeight, loaded.at(-1)[2].background], [3840, 1608, undefined]);
    player.error.emit('loading failed: HTTP error 404');
    await settle();
    assert.strictEqual(waits.at(-1), false, 'the sign stayed beside the question about the failure');
    await desktop.play({...options, fullscreen: false, playMethod: 'Transcode', mediaSource: {...options.mediaSource, MediaStreams: streams}});
    assert.strictEqual(waits.filter(Boolean).length, 2, 'the video behind a page put a sign over it');
    assert.deepStrictEqual([loaded.at(-1)[2].videoWidth, loaded.at(-1)[2].background], [undefined, true], 'a transcode can be smaller than its source');
    await desktop.stop(true);

    // The viewer goes back while only the server is being asked: the film does not begin when the answer comes, and to
    // the page it is one that was stopped where it would have begun.
    const told = [], leaving = new Player({...parts, events: {...parts.events, trigger: (who, name, info) => told.push([name, info?.[0]?.playNext])}});
    const fullscreen = {...options, fullscreen: true, playerStartPositionTicks: 90000000, item: {...options.item, Id: '8'}};
    const ask = id => request({NowPlayingItem: {Id: id, MediaType: 'Video'}}, leaving);
    waits.length = 0;
    ask('8');
    let begun = loaded.length;
    player.startLeft.emit();
    await leaving.play(fullscreen);
    await fireNextTimer();
    assert.strictEqual(loaded.length, begun, 'a film the viewer had left began');
    assert.deepStrictEqual(told.filter(one => one[0] === 'stopped'), [['stopped', false]]);
    assert.deepStrictEqual(waits, [true]);
    // The same one again is meant.
    ask('8');
    await leaving.play(fullscreen);
    assert.strictEqual(loaded.length, ++begun);
    await leaving.stop(false);
    // From a page of the client it is black before the playback manager knows which film it is; what that says later is of no use to one who has left.
    waits.length = 0;
    const {TigerestStart} = context.window;
    TigerestStart.click();
    player.startLeft.emit();
    ask('8');
    assert.deepStrictEqual(waits, [true], 'black again for a film that was left');
    await leaving.play(fullscreen);
    await fireNextTimer();
    assert.strictEqual(loaded.length, begun);
    // Another film was asked for meanwhile: the answer about the first one says nothing, the second one plays.
    ask('8');
    player.startLeft.emit();
    ask('9');
    told.length = 0;
    let word = false;
    leaving.play(fullscreen).then(() => { word = true; });
    await settle();
    assert.deepStrictEqual([loaded.length, told.length, word], [begun, 0, false]);
    await leaving.play({...fullscreen, item: {...options.item, Id: '9'}});
    assert.strictEqual(loaded.length, ++begun);
    await leaving.stop(false);
    // Left when the address is on its way to mpv: that one is stopped there.
    ask('8');
    await leaving.play(fullscreen);
    const stops = nativeStops;
    player.startLeft.emit();
    assert.strictEqual(nativeStops, stops + 1);
    begun = loaded.length;
    await leaving.stop(false);
    ask('8');
    await leaving.play(fullscreen);
    assert.strictEqual(loaded.length, begun + 1, 'the next film was taken for the one that was left');
    await leaving.stop(false);
    // Left while the film before is still being closed (it takes long on the Mac): there is nothing to stop yet, and nothing begins later.
    ask('8');
    let closed;
    leaving._nativeStopPromise = new Promise(resolve => { closed = resolve; });
    begun = loaded.length;
    told.length = 0;
    const held = leaving.play(fullscreen), stopped = nativeStops;
    await settle();
    player.startLeft.emit();
    closed();
    await held;
    await fireNextTimer();
    assert.deepStrictEqual([loaded.length, nativeStops, told.filter(one => one[0] === 'stopped').length], [begun, stopped, 1], 'a film that was left while the one before closed began');
    // What the viewer left came to nothing, and the page said so. Jellyfin's own page starts the next one without a word before play().
    TigerestStart.click();
    player.startLeft.emit();
    TigerestStart.tell(false);
    await leaving.play({...fullscreen, item: {...options.item, Id: '9'}});
    assert.strictEqual(loaded.length, begun + 1, 'a film was declined for one that never came');
    await leaving.stop(true);

    // The episode after the one that plays or has just run to its end has a line of its own; any other film does not.
    const part = (id, season, index, more) => ({Id: id, MediaType: 'Video', Type: 'Episode', SeriesId: 's1', ParentIndexNumber: season, IndexNumber: index, ...more});
    const series = new Player({...parts, events: {...parts.events, trigger() {}}});
    const asks = item => { follow.length = 0; request({NowPlayingItem: item}, series); return follow.at(-1); };
    const runs = item => series.play({...fullscreen, item: {...options.item, ...item}});
    now = 5e9;
    assert.strictEqual(asks(part('e1', 1, 1)), false, 'the first one follows none');
    await runs(part('e1', 1, 1, {IndexNumberEnd: 2}));
    assert.deepStrictEqual([asks(part('e2', 1, 2)), asks(part('e3', 1, 3)), asks(part('e4', 1, 4)), asks(part('x3', 1, 3, {SeriesId: 's2'})),
        asks({Id: '8', MediaType: 'Video', Type: 'Movie'}), asks(part('f1', 2, 1)), asks(part('f2', 2, 2))], [false, true, false, false, false, true, false]);
    player.finished.emit();
    now += 14000;
    assert.strictEqual(asks(part('e3', 1, 3)), true);
    now += 2000;
    assert.strictEqual(asks(part('e3', 1, 3)), false, 'long after the end the viewer has chosen it');
    await runs(part('e3', 1, 3));
    player.canceled.emit();
    assert.strictEqual(asks(part('e4', 1, 4)), false, 'the viewer had left the one before');
    TigerestStart.tell(false);
    await series.stop(true);

    // A server that never answers: the page says so, and the film does not begin when the answer comes after all.
    const notices = [];
    context.window.TigerestLocalPlayer = {notify: text => notices.push(text)};
    const silent = new Player(parts);
    request({NowPlayingItem: {Id: '8', MediaType: 'Video'}}, silent);
    player.startLeft.emit(false);
    assert.deepStrictEqual(notices, []);
    request({NowPlayingItem: {Id: '8', MediaType: 'Video'}}, silent);
    player.startLeft.emit(true);
    assert.deepStrictEqual(notices, ['服务器一直没有回应，请稍后再试']);
    begun = loaded.length;
    await silent.play(fullscreen);
    await fireNextTimer();
    assert.strictEqual(loaded.length, begun, 'a film began that nobody waited for any more');
    await silent.stop(true);

    // A button of a remote is for the black, the one that ended it too; with the picture there the page has it again.
    now = 1e9;
    assert.strictEqual(TigerestStart.takesInput(), false);
    // The page's own ring is hidden with the click, before the player has said anything, and comes back with the page.
    const root = new Set(), head = [];
    Object.assign(context.document, {head: {appendChild: node => head.push(node)}, documentElement: {classList: {toggle: (name, on) => on ? root.add(name) : root.delete(name)}}});
    TigerestStart.click();
    TigerestStart.click();
    assert.deepStrictEqual([[...root], head.length], [['tigerest-starting'], 1]);
    assert.match(head[0].textContent, /\.tigerest-starting \.docspinner/);
    player.startBlackChanged.emit(false, 200);
    assert.strictEqual(root.size, 0);
    now += 1000;
    player.startBlackChanged.emit(true, 350);
    assert.strictEqual(TigerestStart.takesInput(), true);
    player.startBlackChanged.emit(false, 200);
    assert.strictEqual(TigerestStart.takesInput(), true, 'the page went back as well');
    now += 400;
    assert.strictEqual(TigerestStart.takesInput(), false);
    player.startBlackChanged.emit(true, 350);
    player.windowVisible.emit(true);
    assert.strictEqual(TigerestStart.takesInput(), false, 'Back did nothing while the next episode began');
    player.windowVisible.emit(false);
    player.startBlackChanged.emit(false, 0);

    // The question about a film that did not open is seen; taken for a transcode, the black is there until that one comes.
    const again = new Player({...parts, confirm: async () => {}});
    await again.play(fullscreen);
    waits.length = 0;
    player.error.emit('loading failed: HTTP error 500');
    await settle();
    assert.deepStrictEqual(waits, [false, true]);
    await again.stop(true);
    delete player.expectPlayback;

    console.log('player lifecycle: all checks passed');
    process.exitCode = 0;
}

// A promise that never comes ends Node without a word: that is not a pass.
process.exitCode = 1;
main().catch(error => {
    console.error(error);
    process.exitCode = 1;
});
