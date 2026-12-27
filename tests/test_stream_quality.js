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

// A film that is being converted, with subtitles 3 burnt into its picture, and what the playback managers of the two web
// clients do with a choice: 3 and 5 can only be burnt in, 4 and 6 are texts. `steps`: choices, and the ms between them.
async function subtitles(source, kind, steps) {
    const streams = [3, 4, 5, 6].map(Index => ({Type: 'Subtitle', Index, DeliveryMethod: Index % 2 ? 'Encode' : 'External'}));
    const burnt = index => index > 0 && index % 2 === 1, wait = ms => new Promise(resolve => setTimeout(resolve, ms));
    const film = (sub, id = 'film') => ({playMethod: 'Transcode', item: {Id: id}, mediaSource: {DefaultSubtitleStreamIndex: sub, MediaStreams: streams}});
    const player = {_currentPlayOptions: film(3), seen: {picture: 3, text: -1},
        load(sub, id) { player._currentPlayOptions = film(sub, id); player.seen = {picture: burnt(sub) ? sub : -1, text: burnt(sub) ? -1 : sub}; },
        setSubtitleStreamIndex(index) { player.seen.text = index; }, setAudioStreamIndex() {}};
    let held = 3;
    const another = async sub => { await wait(150); held = sub; await wait(150); if (player._currentPlayOptions.item.Id === 'film') player.load(sub); };
    const inPlace = index => { player.setSubtitleStreamIndex(index); held = index; };
    const jellyfin = function (index, to) {
        if (burnt(index) || burnt(held)) another(burnt(index) ? index : -1);
        if (index > 0 || held > 0) { to.setSubtitleStreamIndex(burnt(index) ? -1 : index); held = index; }
    };
    const emby = function (index, to, refresh) {
        if (refresh || burnt(index)) return another(index);
        if (burnt(held)) return another(-1);
        if (index > 0 || held > 0) inPlace(index);
    };
    const playbackManager = {_currentPlayer: player, getSubtitleStreamIndex: () => held, setSubtitleStreamIndex: kind === 'Emby' ? emby : jellyfin,
        setAudioStreamIndex() { another(held); }, setMaxStreamingBitrate() {}};
    const signal = () => new Signal(), api = {system: {hello() {}}, player: {streamingBitrateRequested: signal(), playbackRateChanged: signal(), notifyStreamingBitrateResult() {}},
        input: {hostInput: signal(), volumeChanged: signal(), rateChanged: signal(), positionSeek: signal()}};
    const context = vm.createContext({console, Promise, Number, setTimeout, setInterval, clearInterval, window: {api, apiPromise: Promise.resolve(api), playbackManager,
        Events: {on() {}, off() {}, trigger() {}}, jmpInfo: {settings: {main: {fullscreen: false}}, settingsUpdate: []}}});
    vm.runInContext(source, context, {filename: 'inputPlugin.js'});
    const plugin = new context.window._inputPlugin({inputManager: {handleCommand() {}}, playbackManager});
    await flushPromises();
    for (const step of steps) {
        if (step.wait) await wait(step.wait);
        else if (step.next) player.load(-1, 'next');
        else context.window.tigerestSelectTrack(step.sound ? 'Audio' : 'Subtitle', step.sound || step.text);
    }
    await wait(1500);
    plugin.destroy();
    return player.seen;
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

    // A choice counts although the stream of the one before is still on its way: before the server has answered (50 ms) and after (200 ms).
    const text = index => ({text: index}), pause = ms => ({wait: ms}), none = {text: -1}, cases = [];
    for (const [steps, picture, words] of [
        [[text(4)], -1, 4], [[text(5)], 5, -1], [[none], -1, -1], [[text(4), pause(50), {next: true}], -1, -1],
        ...[50, 200].flatMap(ms => [
            [[text(4), pause(ms), text(4)], -1, 4], [[text(4), pause(ms), text(6)], -1, 6], [[text(4), pause(ms), none], -1, -1], [[text(4), pause(ms), text(5)], 5, -1],
            [[none, pause(ms), text(4)], -1, 4], [[text(5), pause(ms), text(4)], -1, 4], [[text(4), pause(ms), {sound: 2}], -1, 4]]),
    ]) for (const kind of ['Emby', 'Jellyfin']) cases.push(subtitles(source, kind, steps).then(seen => ({kind, steps, seen}), error => ({kind, steps, seen: String(error)})).then(result => ({...result, expected: {picture, text: words}})));
    const wrong = (await Promise.all(cases)).filter(one => JSON.stringify(one.seen) !== JSON.stringify(one.expected));
    assert.deepStrictEqual(wrong.map(one => JSON.stringify(one)), []);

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
