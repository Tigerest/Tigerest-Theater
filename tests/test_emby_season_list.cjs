// The native episode list offers what the queue lacks of the season: around a lone episode,
// and before the one Emby starts a show from.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
class Signal {
    constructor() { this.handlers = new Set(); }
    connect(fn) { this.handlers.add(fn); }
    disconnect(fn) { this.handlers.delete(fn); }
    emit(...args) { for (const fn of this.handlers) fn(...args); }
}
const settle = () => new Promise(r => setImmediate(r));
const episode = (id, n, season = 'season1', extra = {}) => ({Id: id, Name: 'Episode ' + n, IndexNumber: n, ParentIndexNumber: 1,
    Type: 'Episode', SeriesId: 'series', SeasonId: season, ServerId: 'server', ...extra});
(async () => {
    const sources = new Map(), snapshots = [], queueStates = [], plays = [], commands = [], requests = [], intervals = new Map();
    let playlist = [{...episode('e2', 2), PlaylistItemId: 'playlistItem0'}], current = 'playlistItem0', timer = 0;
    const seasons = {
        season1: [episode('e1', 1), episode('e2', 2), episode('e3', 3), episode('e4', 4, 'season1', {LocationType: 'Virtual'})],
        season2: [episode('f1', 1, 'season2'), episode('f2', 2, 'season2')],
    };
    const manager = {
        _currentPlayer: {id: 'native'},
        _playQueueManager: {getPlaylist: () => playlist, getCurrentPlaylistIndex: () => playlist.findIndex(item => item.PlaylistItemId === current)},
        getCurrentPlaylistItemId: () => current, getPlayerState: () => ({NowPlayingItem: {MediaType: 'Video'}}),
        currentTime: () => 0, duration: () => 100000000,
        setCurrentPlaylistItem: id => { plays.push(['queue', id]); return Promise.resolve(); },
        play: options => { plays.push(['play', JSON.parse(JSON.stringify(options))]); return Promise.resolve(); },
        previousTrack: () => commands.push('previousTrack'),
        isPlayingAudio: () => false,
    };
    const apiClient = {
        getCurrentUserId: () => 'user',
        getEpisodes: (seriesId, query) => {
            requests.push([seriesId, JSON.parse(JSON.stringify(query))]);
            return Promise.resolve({Items: seasons[query.SeasonId]});
        },
    };
    const api = {
        system: {hello() {}},
        player: new Proxy({streamingBitrateRequested: new Signal(), playbackRateChanged: new Signal(),
            setWebPlaylist: (list, id) => snapshots.push({ids: Array.from(list, item => item.PlaylistItemId), names: Array.from(list, item => item.Name), id}),
            notifyQueueChange: (next, previous) => queueStates.push([next, previous])}, {get: (target, key) => target[key] || (() => {})}),
        input: {hostInput: new Signal(), volumeChanged: new Signal(), rateChanged: new Signal(), positionSeek: new Signal()},
    };
    const events = {
        on(source, event, fn) { if (!sources.has(source)) sources.set(source, new Map()); sources.get(source).set(event, fn); },
        off() {}, trigger(source, event, ...args) { sources.get(source)?.get(event)?.({}, ...args); },
    };
    const sandbox = {console, Promise, Number, Object, setInterval: fn => { intervals.set(++timer, fn); return timer; }, clearInterval: id => intervals.delete(id),
        window: {api, apiPromise: Promise.resolve(api), Events: events, jmpInfo: {settings: {main: {fullscreen: false}}, settingsUpdate: []}}};
    vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../native/inputPlugin.js'), 'utf8'), sandbox);
    const plugin = new sandbox.window._inputPlugin({inputManager: {handleCommand: command => commands.push(command)}, playbackManager: manager,
        connectionManager: {getApiClient: item => item.ServerId === 'server' ? apiClient : null}});
    await settle();

    events.trigger(manager, 'playbackstart', manager._currentPlayer);
    assert.deepEqual(snapshots[0].ids, ['playlistItem0'], 'the Emby queue is published at once');
    await settle();
    assert.deepEqual(requests, [['series', {UserId: 'user', IsMissing: false, IsVirtualUnaired: false, SeasonId: 'season1'}]],
        'the season is read once for its own series');
    assert.deepEqual(snapshots.at(-1), {ids: ['season-episode:e1', 'playlistItem0', 'season-episode:e3'],
        names: ['Episode 1', 'Episode 2', 'Episode 3'], id: 'playlistItem0'}, 'the list offers the season, virtual episodes left out');
    assert.deepEqual(queueStates.at(-1), [true, true], 'taskbar and media keys see a previous and a next episode');

    const published = snapshots.length;
    events.trigger(manager._currentPlayer, 'playing');
    [...intervals.values()].forEach(poll => poll());
    await settle();
    assert.equal(requests.length, 1, 'polls reuse the season already read');
    assert.equal(snapshots.length, published + 1, 'only the forced sync on playing republishes the list');

    api.input.hostInput.emit(['playlist-item:season-episode:e3', 'playlist-item:season-episode:missing', 'playlist-item:playlistItem0']);
    await settle();
    assert.deepEqual(plays, [['play', {ids: ['e3'], serverId: 'server', fullscreen: true}], ['queue', 'playlistItem0']],
        'a season episode starts as a new queue; stale choices are ignored');
    plays.length = 0;
    api.input.hostInput.emit(['next', 'previous']);
    await settle();
    assert.deepEqual(plays.map(([, options]) => options.ids[0]), ['e3', 'e1'], 'next and previous move through the season');
    assert.deepEqual(commands, [], 'Emby does not also step its one-item queue');

    // Emby's own queue takes over once it holds more than the one episode.
    playlist = seasons.season1.slice(0, 3).map((item, i) => ({...item, PlaylistItemId: 'playlistItem' + (i + 1)}));
    current = 'playlistItem3';
    events.trigger(manager, 'playlistitemchange');
    assert.deepEqual(snapshots.at(-1).ids, ['playlistItem1', 'playlistItem2', 'playlistItem3'], 'a full Emby queue is the list');
    assert.deepEqual(queueStates.at(-1), [false, true]);
    plays.length = 0;
    api.input.hostInput.emit(['next', 'previous', 'playlist-item:season-episode:e1']);
    await settle();
    assert.deepEqual(commands, ['next', 'previousTrack'], 'previous / next go back to Emby');
    assert.deepEqual(plays, [], 'season choices no longer apply');

    // Another lone episode in another season reads that season.
    playlist = [{...seasons.season2[1], PlaylistItemId: 'playlistItem9'}];
    current = 'playlistItem9';
    events.trigger(manager, 'playlistitemchange');
    await settle();
    assert.equal(requests.at(-1)[1].SeasonId, 'season2');
    assert.deepEqual(snapshots.at(-1).ids, ['season-episode:f1', 'playlistItem9']);
    assert.deepEqual(queueStates.at(-1), [false, true], 'the last episode has no next');
    commands.length = 0;
    api.input.hostInput.emit(['next']);
    await settle();
    assert.deepEqual(commands, ['next'], 'past the season end Emby decides');

    // A single movie, or an episode missing from its season listing, stays Emby's queue.
    playlist = [{Id: 'movie', PlaylistItemId: 'playlistItem10', Type: 'Movie', ServerId: 'server', Name: 'Movie'}];
    current = 'playlistItem10';
    events.trigger(manager, 'playlistitemchange');
    await settle();
    assert.deepEqual(snapshots.at(-1).ids, ['playlistItem10']);
    playlist = [{...episode('gone', 7, 'season2'), PlaylistItemId: 'playlistItem11'}];
    current = 'playlistItem11';
    events.trigger(manager, 'playlistitemchange');
    await settle();
    assert.deepEqual(snapshots.at(-1).ids, ['playlistItem11']);
    assert.equal(requests.length, 2, 'the season already read is not read again');

    // Started from the show: Emby queues the episode that is next to watch and
    // those after it, on into the next season. The list has the ones before too.
    const start = async (asked, items, at) => {
        manager.play(asked);
        playlist = items.map((item, i) => ({...item, PlaylistItemId: 'show' + ++started + '-' + i}));
        current = playlist[at].PlaylistItemId;
        plays.length = commands.length = 0;
        events.trigger(manager, 'playbackstart', manager._currentPlayer);
        await settle();
    };
    let started = 0;
    const own = () => playlist.map(item => item.PlaylistItemId), all = [...seasons.season1.slice(0, 3), ...seasons.season2];
    await start({items: [{Id: 'series', Type: 'Series'}], fullscreen: true}, all.slice(1), 0);
    assert.deepEqual(snapshots.at(-1), {ids: ['season-episode:e1', ...own()], names: ['Episode 1', 'Episode 2', 'Episode 3', 'Episode 1', 'Episode 2'], id: own()[0]},
        'the earlier episodes of the season lead the queue, the current one in its place');
    assert.deepEqual(queueStates.at(-1), [true, true]);
    api.input.hostInput.emit(['next', 'previous', 'playlist-item:' + own()[2], 'playlist-item:season-episode:e1']);
    await settle();
    assert.deepEqual(commands, ['next'], 'on through its queue Emby goes by itself');
    assert.deepEqual(plays, [['play', {ids: ['e1'], serverId: 'server', fullscreen: true}], ['queue', own()[2]], ['play', {ids: ['e1'], serverId: 'server', fullscreen: true}]],
        'an earlier episode starts as a new queue, the others are chosen within this one');
    // On to the third episode: still in its place, and back within the queue is Emby's.
    await start({ids: ['series']}, all.slice(1), 0);
    current = own()[1];
    events.trigger(manager, 'playlistitemchange');
    await settle();
    assert.deepEqual([snapshots.at(-1).ids, snapshots.at(-1).id], [['season-episode:e1', ...own()], own()[1]]);
    commands.length = plays.length = 0;
    api.input.hostInput.emit(['previous']);
    await settle();
    assert.deepEqual([commands, plays], [['previousTrack'], []]);
    // The old queue is still there while Emby fetches the next one.
    manager.play({ids: ['e1']});
    events.trigger(manager._currentPlayer, 'playing');
    assert.deepEqual(snapshots.at(-1).ids, ['season-episode:e1', ...own()], 'the list stays until the next queue comes');
    // From an episode Emby queues the whole show and starts in the middle: nothing is missing.
    await start({ids: ['e2']}, all, 1);
    assert.deepEqual(snapshots.at(-1).ids, own());
    // Not filled in by Emby from one work: picked by hand, a playlist, shuffled, or another show in it.
    for (const [asked, items] of [[{ids: ['e2', 'e3']}, all.slice(1, 3)], [{ids: ['playlist']}, all.slice(1)], [{ids: ['series'], shuffle: true}, [all[2], all[1]]],
        [{ids: ['series']}, [all[1], {...all[2], SeriesId: 'other'}]]]) {
        await start(asked, items, 0);
        assert.deepEqual(snapshots.at(-1).ids, own(), JSON.stringify(asked));
    }

    playlist = []; current = '';
    events.trigger(manager, 'playbackstop', {});
    assert.deepEqual(snapshots.at(-1).ids, [], 'stopping clears the list');
    plugin.destroy();
    console.log('PASS: the list offers what a queue lacks of its season');
})().catch(error => { console.error(error); process.exitCode = 1; });
