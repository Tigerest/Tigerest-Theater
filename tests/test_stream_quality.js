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
// `refused`: the server gives no stream for that request; the client's own clock then runs 50 times as fast.
async function subtitles(source, kind, steps, first = 3, refused = -1) {
    const streams = [3, 4, 5, 6].map(Index => ({Type: 'Subtitle', Index, DeliveryMethod: Index % 2 ? 'Encode' : 'External'}));
    const burnt = index => index > 0 && index % 2 === 1, wait = ms => new Promise(resolve => setTimeout(resolve, ms));
    const film = (sub, id = 'film') => ({playMethod: 'Transcode', item: {Id: id}, mediaSource: {DefaultSubtitleStreamIndex: sub, MediaStreams: streams}});
    const player = {_currentPlayOptions: film(first), seen: {picture: burnt(first) ? first : -1, text: burnt(first) ? -1 : first}, streams: 0, told: [],
        load(sub, id) { player.streams++; player._currentPlayOptions = film(sub, id); player.seen = {picture: burnt(sub) ? sub : -1, text: burnt(sub) ? -1 : sub}; },
        setSubtitleStreamIndex(index) { player.seen.text = index; }, setAudioStreamIndex() {}};
    let held = first, asked = 0;
    // The first answer is the slowest: without order the stream of the first choice would come last.
    const another = async sub => { const film = () => player._currentPlayOptions.item.Id === 'film', number = asked++; await wait(number ? 100 : 250); if (number === refused) { if (kind === 'Emby') throw new Error('refused'); return; } if (film()) held = sub; await wait(50); if (film()) player.load(sub); };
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
        setAudioStreamIndex() { const answer = another(held); return kind === 'Emby' ? answer : undefined; },
        setMaxStreamingBitrate() { const answer = another(held); return kind === 'Emby' ? answer : undefined; }};
    const signal = () => new Signal(), api = {system: {hello() {}}, player: {streamingBitrateRequested: signal(), playbackRateChanged: signal(), notifyStreamingBitrateResult(bitrate, success) { player.told.push(bitrate, success); }, showMessage(text) { player.told.push(text); }},
        input: {hostInput: signal(), volumeChanged: signal(), rateChanged: signal(), positionSeek: signal()}};
    const context = vm.createContext({console, Promise, Number, setTimeout: refused < 0 ? setTimeout : (call, ms) => setTimeout(call, ms / 50), setInterval, clearInterval, window: {api, apiPromise: Promise.resolve(api), playbackManager,
        Events: {on() {}, off() {}, trigger() {}}, jmpInfo: {settings: {main: {fullscreen: false}}, settingsUpdate: []}}});
    vm.runInContext(source, context, {filename: 'inputPlugin.js'});
    const plugin = new context.window._inputPlugin({inputManager: {handleCommand() {}}, playbackManager});
    await flushPromises();
    for (const step of steps) {
        if (step.wait) await wait(step.wait);
        else if (step.next) player.load(held = -1, 'next');
        else if (step.told) while (!player.told.length) await wait(20);                    // the client gave up
        else if (step.again) player.load(held = -1);                              // the same film from the start, without any
        else if (step.quality) api.player.streamingBitrateRequested.emit(step.quality);
        else if (step.other) playbackManager.setSubtitleStreamIndex(step.other, player); // from another device
        else context.window.tigerestSelectTrack(step.sound ? 'Audio' : 'Subtitle', step.sound || step.text);
    }
    await wait(1500);
    plugin.destroy();
    return {...player.seen, streams: player.streams, ...(refused < 0 && !steps.some(step => step.quality) ? {} : {told: player.told.join(' ')})};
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
        notifyQueueChange() {}, notifyPlaybackStop() {},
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
    let giveUp;
    const heard = {}, Events = {on(object, name, handler) { if (object === playbackManager) heard[name] = handler; }, off() {}, trigger() {}};
    const context = {
        console,
        Promise,
        Number,
        setTimeout: (call, ms) => { if (ms === 30000) giveUp = call; else setTimeout(call, ms); },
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
    const commands = [];
    const instance = new Plugin({inputManager: {handleCommand(command) { commands.push(command); }}, playbackManager});
    await flushPromises();

    // While a film starts in black its buttons are not for the page as well.
    context.window.TigerestStart = {takesInput: () => true};
    inputApi.hostInput.emit(['back']);
    context.window.TigerestStart = {takesInput: () => false};
    inputApi.hostInput.emit(['back']);
    assert.deepStrictEqual(commands, ['back']);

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

    // Emby never answers when the viewer declines the new stream: with the end of the film the choice is over. What it says
    // of that one later is not about the next.
    switchImplementation = () => new Promise(resolve => { finishDeferred = resolve; });
    playerApi.streamingBitrateRequested.emit(5_000_000);
    await flushPromises();
    const late = finishDeferred;
    heard.playbackstop({}, {});
    assert.deepStrictEqual(results.splice(5), [{bitrate: 5_000_000, success: false, message: '播放已经停止，没有切换品质'}]);
    playerApi.streamingBitrateRequested.emit(4_000_000);
    await flushPromises();
    late();
    await flushPromises();
    playerApi.streamingBitrateRequested.emit(3_000_000);
    await flushPromises();
    assert.deepStrictEqual(results.splice(5), [{bitrate: 3_000_000, success: false, message: '上一次品质切换尚未完成'}]);
    finishDeferred();
    await flushPromises();
    heard.playbackstop({}, {});
    assert.deepStrictEqual(results.splice(5), [{bitrate: 4_000_000, success: true, message: ''}]);
    playerApi.streamingBitrateRequested.emit(5_000_000);
    await flushPromises();
    Object.assign(playbackManager, {getPlayerState: () => null, duration: () => 0});
    heard.playbackstart({}, currentPlayer);
    assert.deepStrictEqual(results.splice(5), [], 'the start of the film itself says nothing of the new stream');
    heard.playbackstop({}, {nextMediaType: 'Video'});
    assert.deepStrictEqual(results.splice(5), [], 'an episode that waits need not follow');
    heard.playbackstart({}, currentPlayer);
    assert.deepStrictEqual(results.splice(5), [{bitrate: 5_000_000, success: true, message: ''}], 'the next episode has the new quality');
    finishDeferred(); giveUp();
    await flushPromises();
    // It ends with an error, or does not go on by itself.
    let fail;
    switchImplementation = () => new Promise((resolve, reject) => { fail = reject; });
    for (const [end, message] of [[() => fail(new Error('no stream')), 'no stream'], [() => giveUp(), '播放已经停止，没有切换品质']]) {
        playerApi.streamingBitrateRequested.emit(5_000_000);
        await flushPromises();
        heard.playbackstop({}, {nextMediaType: 'Video'});
        end();
        await flushPromises();
        heard.playbackstart({}, currentPlayer);
        assert.deepStrictEqual(results.splice(5), [{bitrate: 5_000_000, success: false, message}]);
        fail(new Error('late'));
        await flushPromises();
    }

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
        // A transcode has no other track.
        done.length = 0;
        playerApi.showMessage = text => { done.push(text); };
        native._currentPlayOptions = {playMethod: 'Transcode'};
        select('Audio', 1);
        await flushPromises();
        assert.deepStrictEqual(done, ['没有换成这条音轨，请稍后再试']);
        delete native._currentPlayOptions;
    }
    // A stream that came meanwhile has tracks of its own.
    let refuse;
    done.length = 0;
    native._currentPlayOptions = {playMethod: 'Transcode'};
    playbackManager.setAudioStreamIndex = () => new Promise((resolve, reject) => { refuse = reject; });
    select('Audio', 1);
    await flushPromises();
    native._currentPlayOptions = {playMethod: 'DirectPlay'};
    refuse(new Error('network failed'));
    await flushPromises();
    assert.deepStrictEqual(done, [], 'an answer that came too late');
    delete native._currentPlayOptions;

    // A choice counts although the stream of the one before is still on its way: before the server has answered (50 ms) and
    // after (270 ms). `streams`: how often the film was loaded for that.
    const text = index => ({text: index}), pause = ms => ({wait: ms}), none = {text: -1}, sound = {sound: 2}, quality = {quality: 4000000}, cases = [];
    const add = (first, steps, picture, words, streams) => {
        for (const kind of ['Emby', 'Jellyfin']) cases.push(subtitles(source, kind, steps, first).then(seen => ({first, kind, steps, seen}),
            error => ({first, kind, steps, seen: String(error)})).then(result => ({...result, expected: {picture, text: words, streams}})));
    };
    add(3, [text(4)], -1, 4, 1);
    add(3, [text(5)], 5, -1, 1);
    add(3, [none], -1, -1, 1);
    add(4, [text(6)], -1, 6, 0);
    add(3, [text(4), pause(50), {next: true}, pause(50), text(6)], -1, 6, 1);     // the next episode, and a choice in that
    add(3, [text(4), pause(50), text(5), pause(50), text(4)], -1, 4, 1);          // there and back again
    add(3, [text(4), pause(600), {other: 3}], 3, -1, 2);                          // another device has the last word
    for (const ms of [50, 270]) {
        add(3, [text(4), pause(ms), text(4)], -1, 4, 1);
        add(3, [text(4), pause(ms), text(6)], -1, 6, 1);
        add(3, [text(4), pause(ms), none], -1, -1, 1);
        add(3, [text(4), pause(ms), text(5)], 5, -1, 2);
        add(3, [text(4), pause(ms), sound], -1, 4, 2);
        add(3, [none, pause(ms), text(4)], -1, 4, 1);
        add(3, [text(5), pause(ms), text(4)], -1, 4, 2);
        for (const first of [-1, 4]) {                                           // the burnt-in ones by mistake
            add(first, [text(3), pause(ms), none], -1, -1, 2);
            add(first, [text(3), pause(ms), text(4)], -1, 4, 2);
            add(first, [text(3), pause(ms), sound], 3, -1, 2);
        }
    }
    const one = async (kind, steps, refused, expected, first = 3) => { cases.push({first, kind, steps, seen: await subtitles(source, kind, steps, first, refused), expected}); };
    const failed = '没有换成这条字幕，请稍后再试';
    await Promise.all([
        ...['Emby', 'Jellyfin'].flatMap(kind => [50, 270].map(ms => one(kind, [quality, pause(ms), text(4)], -1, {picture: -1, text: 4, streams: 2, told: '4000000 true'}))),
        one('Emby', [sound, pause(50), text(4), pause(50), quality], -1, {picture: -1, text: 4, streams: 3, told: '4000000 true'}),
        // Of three qualities the last one: Jellyfin does not tell when the first is there, so the second waits and gives way.
        one('Jellyfin', [quality, pause(50), {quality: 3000000}, pause(50), {quality: 2000000}], -1, {picture: 3, text: -1, streams: 2, told: '4000000 true 3000000 true 2000000 true'}),
        // Refused: what is chosen next is done after all, and Jellyfin gets the text back that it has forgotten, for that film alone.
        one('Emby', [text(4), pause(50), sound, {told: true}], 0, {picture: 3, text: -1, streams: 1, told: failed}),
        one('Jellyfin', [text(4), pause(50), sound, {told: true}], 0, {picture: -1, text: 4, streams: 1, told: failed}),
        one('Jellyfin', [text(4), {told: true}, sound], 0, {picture: -1, text: 4, streams: 1, told: failed}),
        one('Jellyfin', [text(4), {told: true}, {again: true}, pause(50), sound], 0, {picture: -1, text: -1, streams: 2, told: failed}),
        one('Jellyfin', [text(3), pause(50), text(6), pause(4000)], 0, {picture: -1, text: 6, streams: 1, told: ''}, 4),
    ]);
    const wrong = (await Promise.all(cases)).filter(one => JSON.stringify(one.seen) !== JSON.stringify(one.expected));
    assert.deepStrictEqual(wrong.map(one => JSON.stringify(one)), []);

    // The next episode starts at the speed the player reported last (a held 2x is over with its episode).
    native._playRate = 1;
    for (const rate of [2, 1.25]) playerApi.playbackRateChanged.emit(rate);
    assert.strictEqual(native._playRate, 1.25);
    // What a room does to close a gap is not the viewer's choice.
    context.window.TigerestWatch = {ownRate: rate => rate === 0.975};
    for (const [rate, kept] of [[0.975, 1], [1.5, 1.5], [0.975, 1]]) { playerApi.playbackRateChanged.emit(rate); assert.strictEqual(native._playRate, kept); }
    delete context.window.TigerestWatch;

    instance.destroy();
    assert.strictEqual(context.window.tigerestSelectTrack, undefined, 'the choice outlived its plugin');
    assert.strictEqual(playerApi.streamingBitrateRequested.handlers.size, 0,
        'streaming bitrate bridge leaked after plugin destruction');

    console.log('stream quality bridge: all checks passed');
}

main().catch(error => {
    console.error(error);
    process.exit(1);                    // a plugin still attached would keep its timers, and the test, going
});
