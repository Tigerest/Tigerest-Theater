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

async function flushPromises() {
    await new Promise(resolve => setImmediate(resolve));
    await new Promise(resolve => setImmediate(resolve));
}

async function main() {
    const currentPlayer = {id: 'mpv-player'};
    const calls = [];
    const results = [];
    let switchImplementation = () => Promise.resolve();

    const playbackManager = {
        _currentPlayer: currentPlayer,
        setMaxStreamingBitrate(options, player) {
            calls.push({options, player});
            return switchImplementation(options, player);
        },
    };

    const playerApi = {
        streamingBitrateRequested: new Signal(),
        playbackRateChanged: new Signal(),
        notifyStreamingBitrateResult(bitrate, success, message) {
            results.push({bitrate, success, message});
        },
    };
    const inputApi = {
        hostInput: new Signal(),
        volumeChanged: new Signal(),
        rateChanged: new Signal(),
        positionSeek: new Signal(),
    };
    const api = {
        player: playerApi,
        input: inputApi,
        system: {hello() {}},
    };
    const Events = {on() {}, off() {}, trigger() {}};
    const context = {
        console,
        Promise,
        Number,
        setTimeout,
        setInterval,
        clearInterval,
        window: {
            api,
            apiPromise: Promise.resolve(api),
            Events,
            playbackManager,
            jmpInfo: {
                settings: {main: {fullscreen: false}},
                settingsUpdate: [],
            },
        },
    };

    vm.createContext(context);
    const source = fs.readFileSync(path.join(__dirname, '..', 'native', 'inputPlugin.js'), 'utf8');
    vm.runInContext(source, context, {filename: 'inputPlugin.js'});
    const Plugin = context.window._inputPlugin;
    const instance = new Plugin({inputManager: {handleCommand() {}}, playbackManager});
    await flushPromises();

    assert.strictEqual(playerApi.streamingBitrateRequested.handlers.size, 1,
        'streaming bitrate bridge was not connected exactly once');

    playerApi.streamingBitrateRequested.emit(15_000_000);
    await flushPromises();
    assert.strictEqual(calls[0].player, currentPlayer);
    assert.strictEqual(calls[0].options.enableAutomaticBitrateDetection, false);
    assert.strictEqual(calls[0].options.maxBitrate, 15_000_000);
    assert.deepStrictEqual(results[0], {bitrate: 15_000_000, success: true, message: ''});

    playerApi.streamingBitrateRequested.emit(0);
    await flushPromises();
    assert.strictEqual(calls[1].options.enableAutomaticBitrateDetection, true);
    assert.strictEqual(calls[1].options.maxBitrate, 0);
    assert.strictEqual(results[1].success, true, 'automatic bitrate request did not complete');

    switchImplementation = () => Promise.reject(new Error('network failed'));
    playerApi.streamingBitrateRequested.emit(8_000_000);
    await flushPromises();
    assert.deepStrictEqual(results[2], {
        bitrate: 8_000_000,
        success: false,
        message: 'network failed',
    });

    let finishDeferred;
    switchImplementation = () => new Promise(resolve => { finishDeferred = resolve; });
    playerApi.streamingBitrateRequested.emit(5_000_000);
    playerApi.streamingBitrateRequested.emit(4_000_000);
    await flushPromises();
    assert.strictEqual(calls.length, 4, 'overlapping request reached Emby playback manager');
    assert.deepStrictEqual(results[3], {
        bitrate: 4_000_000,
        success: false,
        message: '上一次品质切换尚未完成',
    });
    finishDeferred();
    await flushPromises();
    assert.strictEqual(results[4].success, true, 'first deferred quality request did not finish');

    playbackManager._currentPlayer = null;
    playerApi.streamingBitrateRequested.emit(3_000_000);
    await flushPromises();
    assert.strictEqual(results[5].success, false, 'no-player request was reported as successful');
    assert.match(results[5].message, /Emby/);

    // A track chosen in the player's own menu: the playback manager keeps it. Emby's answers with a promise,
    // Jellyfin's with nothing; both switch in place what the stream has.
    const select = (type, index) => context.window.tigerestSelectTrack(type, index);
    assert.strictEqual(select('Audio', 2), false, 'nothing plays: the native player is told to do it itself');
    const done = [];
    const native = playbackManager._currentPlayer = {
        setAudioStreamIndex: index => { done.push(['mpv audio', index]); }, setSubtitleStreamIndex: index => { done.push(['mpv subtitle', index]); }};
    assert.strictEqual(select('Audio', 2), false, 'a manager without the call cannot take it');
    for (const answer of [() => Promise.resolve(), () => undefined]) {
        done.length = 0;
        playbackManager.setAudioStreamIndex = (index, player) => { done.push(['audio', index, player === native]); return answer(); };
        playbackManager.setSubtitleStreamIndex = (index, player) => { done.push(['subtitle', index, player === native]); return answer(); };
        assert.strictEqual(select('Audio', 2), true);
        assert.strictEqual(select('Subtitle', -1), true);
        await flushPromises();
        assert.deepStrictEqual(done, [['audio', 2, true], ['subtitle', -1, true]], 'asked once, and mpv only by the manager');
    }
    for (const failure of [() => { throw new Error('no such stream'); }, () => Promise.reject(new Error('network failed'))]) {
        done.length = 0;
        playbackManager.setAudioStreamIndex = failure;
        assert.strictEqual(select('Audio', 1), true);
        await flushPromises();
        assert.deepStrictEqual(done, [['mpv audio', 1]], 'the viewer still gets the track');
        // A transcode has no other track, and a stream that came meanwhile has tracks of its own.
        done.length = 0;
        playerApi.showMessage = text => { done.push(text); };
        native._currentPlayOptions = {playMethod: 'Transcode'};
        select('Audio', 1);
        await flushPromises();
        assert.deepStrictEqual(done, ['没有换成这条音轨，请稍后再试']);
        done.length = 0;
        select('Audio', 1);
        native._currentPlayOptions = {playMethod: 'DirectPlay'};
        await flushPromises();
        assert.deepStrictEqual(done, [], 'an answer that came too late');
        delete native._currentPlayOptions;
    }

    // From burnt-in subtitles to a text: Emby's manager takes a third argument and gets the stream with it at once,
    // Jellyfin's has none; it gets one without any first and is asked again when that plays.
    const film = streams => ({playMethod: 'Transcode', item: {Id: 'film'}, mediaSource: {MediaStreams: streams}});
    const subtitles = [{Type: 'Subtitle', Index: 3, DeliveryMethod: 'Encode'}, {Type: 'Subtitle', Index: 4, DeliveryMethod: 'External'}, {Type: 'Subtitle', Index: 5, DeliveryMethod: 'Encode'}];
    let used = 3;
    playbackManager.getSubtitleStreamIndex = () => used;
    native._currentPlayOptions = film(subtitles);
    done.length = 0;
    playbackManager.setSubtitleStreamIndex = (index, player, refresh) => { done.push([index, refresh]); return Promise.resolve(); };
    for (const index of [4, 5, -1]) select('Subtitle', index);
    await flushPromises();
    used = 4;
    select('Subtitle', 3);
    await flushPromises();
    assert.deepStrictEqual(done, [[4, true], [5, undefined], [-1, undefined], [3, undefined]], 'only the way out of the picture is special');
    const soon = () => new Promise(resolve => setTimeout(resolve, 450));
    playbackManager.setSubtitleStreamIndex = (index, player) => { done.push(index); };
    for (const [change, expected] of [
        [() => { native._currentPlayOptions = film(subtitles); }, [-1, 4]],
        [() => { native._currentPlayOptions = {...film(subtitles), item: {Id: 'next'}}; }, [-1]],     // another episode by now
        [() => { select('Subtitle', 5); native._currentPlayOptions = film(subtitles); }, [-1, 5]],     // another choice by now
        [() => { playbackManager._currentPlayer = null; }, [-1]],
    ]) {
        used = 3;
        playbackManager._currentPlayer = native;
        native._currentPlayOptions = film(subtitles);
        done.length = 0;
        select('Subtitle', 4);
        await flushPromises();
        assert.deepStrictEqual(done, [-1]);
        change();
        await soon();
        assert.deepStrictEqual(done, expected);
    }
    playbackManager._currentPlayer = native;
    delete native._currentPlayOptions;

    // The next episode starts at the speed the player reported last (a held 2x is over with its episode).
    native._playRate = 1;
    for (const rate of [2, 1.25]) playerApi.playbackRateChanged.emit(rate);
    assert.strictEqual(native._playRate, 1.25);

    instance.destroy();
    assert.strictEqual(context.window.tigerestSelectTrack, undefined, 'the choice outlived its plugin');
    assert.strictEqual(playerApi.streamingBitrateRequested.handlers.size, 0,
        'streaming bitrate bridge leaked after plugin destruction');

    console.log('stream quality bridge: all checks passed');
}

main().catch(error => {
    console.error(error);
    process.exitCode = 1;
});
