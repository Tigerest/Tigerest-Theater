// A show's specials play by episode number, and after the season they carry on from.
// EMBY_QUEUE_MANAGER=<Emby's playqueuemanager.js> runs the same checks on Emby's own queue.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const settle = async () => { for (let i = 0; i < 5; i++) await new Promise(r => setImmediate(r)); };

class Queue {
    constructor() { this.list = []; this.current = null; this.shuffle = false; }
    getPlaylist() { return this.list.slice(); }
    setPlaylist(items) { this.list = items.slice(); this.list.forEach(item => { item.PlaylistItemId ||= 'playlistItem' + Queue.next++; }); this.shuffle = false; }
    setPlaylistState(id) { this.current = id; }
    getCurrentPlaylistItemId() { return this.current; }
    getCurrentPlaylistIndex() { return this.list.findIndex(item => item.PlaylistItemId === this.current); }
    getShuffle() { return this.shuffle; }
    setShuffle(value) { this.shuffle = value; }
    movePlaylistItem(id, to) { const from = this.list.findIndex(item => item.PlaylistItemId === id); this.list.splice(to, 0, this.list.splice(from, 1)[0]); }
    getNextItemInfo() { const item = this.list[this.getCurrentPlaylistIndex() + 1]; return item ? {item} : null; }
}
Queue.next = 0;
let QueueClass = Queue;
if (process.env.EMBY_QUEUE_MANAGER) {
    const exported = {};
    vm.runInNewContext(fs.readFileSync(process.env.EMBY_QUEUE_MANAGER, 'utf8'), {define: (_, factory) => factory(exported), console: {log() {}}, Object, Error, Math});
    QueueClass = exported.default;
}

// Hunter x Hunter (1999): what the backend answered on 2026-12-22, and TMDB's dates of the specials.
const DISCS = ['2002-01-17', '2002-02-20', '2002-03-20', '2002-04-17', '2003-02-05', '2003-03-05', '2003-03-19', '2003-04-16',
    '2004-03-03', '2004-03-17', '2004-04-07', '2004-05-19', '2004-06-16', '2004-07-14', '2004-08-18'];
const LISTED = [2, 1, 4, 3, 5, 6, 7, 8, 10, 9, 12, 11, 14, 13, 15, 16, 18, 17, 20, 19, 22, 21, 24, 23, 25, 26, 27, 28, 29, 30];
const part = (subject, episodes, airs, match = 'medium') => ({subject, episodes, airs, match});
const hunter = () => ({
    tv: {45952: {seasons: {
        0: [part('10356', [1, 8], ['2002-01-18', '2002-04-17']), part('10357', [9, 16], ['2003-02-06', '2003-04-16']), part('10358', [17, 30], ['2004-03-04', '2004-08-18'])],
        1: [part('1704', [1, 62], ['1999-10-17', '2001-03-31'])],
    }}},
    subjects: {
        1704: {relations: [{type: '续集', subject: '10356'}, {type: '不同演绎', subject: '21032'}]},
        10356: {relations: [{type: '前传', subject: '1704'}, {type: '续集', subject: '10357'}]},
        10357: {relations: [{type: '前传', subject: '10356'}, {type: '续集', subject: '10358'}]},
        10358: {relations: [{type: '前传', subject: '10357'}]},
    },
});
const episode = (s, n, date) => ({Id: `s${s}e${n}`, Name: `S${s} E${n}`, Type: 'Episode', MediaType: 'Video', ServerId: 'server', SeriesId: 'series', SeasonId: 'season' + s,
    ParentIndexNumber: s, IndexNumber: n, PremiereDate: date && date + 'T00:00:00.0000000Z'});
const weekly = (s, count, start) => Array.from({length: count}, (_, i) => episode(s, i + 1, new Date(Date.parse(start) + i * 7 * 86400e3 * (s === 1 ? 1.22 : 1)).toISOString().slice(0, 10)));
const specials = () => LISTED.map(n => episode(0, n, DISCS[Math.ceil(n / 2) - 1]));
const library = () => [...specials(), ...weekly(1, 62, '1999-10-16')];
const range = (s, from, to) => Array.from({length: to - from + 1}, (_, i) => `s${s}e${from + i}`);

async function start({items = library(), play, at, answer = hunter(), settings = {}, series = {}, hold = null, shuffled = false}) {
    const posts = [], published = [], moves = [], handlers = new Map();
    const signal = () => { const list = new Set(); return {connect: fn => list.add(fn), disconnect: fn => list.delete(fn), emit: (...args) => list.forEach(fn => fn(...args))}; };
    const queue = new QueueClass(), player = {isLocalPlayer: true};
    const begin = (list, id) => { queue.setPlaylist(list); queue.setPlaylistState(list.find(item => item.Id === id).PlaylistItemId); };
    const original = () => Promise.resolve();
    const manager = {_currentPlayer: player, _playQueueManager: queue, play: original, getCurrentPlaylistItemId: () => queue.getCurrentPlaylistItemId(),
        getPlayerState: () => ({NowPlayingItem: {MediaType: 'Video'}}), currentTime: () => 0, duration: () => 1e8, isPlayingAudio: () => false};
    const apiClient = {getCurrentUserId: () => 'user', serverAddress: () => 'http://emby', getEpisodes: () => Promise.resolve({Items: []}), getCurrentUser: async () => ({}), getItems: async () => ({Items: []}),
        getItem: () => Promise.resolve({ProviderIds: {Tmdb: '45952'}, Genres: ['动画'], ...series})};
    const api = {system: {hello() {}}, input: {hostInput: signal(), volumeChanged: signal(), rateChanged: signal(), positionSeek: signal()},
        player: new Proxy({streamingBitrateRequested: signal(), playbackRateChanged: signal(), setWebPlaylist: list => published.push(list.map(item => item.Id))}, {get: (target, key) => target[key] || (() => {})})};
    const events = {on: (source, event, fn) => handlers.set(event, fn), off() {}, trigger: (source, event) => { if (event === 'playlistitemmove') moves.push(event); }};
    const sandbox = {console: {...console, info() {}}, Promise, setInterval: () => 1, clearInterval() {}, setTimeout, clearTimeout, AbortController,
        window: {api, apiPromise: Promise.resolve(api), Events: events, jmpInfo: {settings: {main: {fullscreen: false, ...settings}}, settingsUpdate: []},
            TigerestCommunityClient: {baseFor: () => 'http://backend/community/v1'},
            fetch: async (url, options) => { posts.push([url, JSON.parse(options.body), options.credentials]); await hold; if (!answer) throw Error('offline'); return {ok: true, json: async () => ({data: answer})}; }}};
    vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../native/inputPlugin.js'), 'utf8'), sandbox);
    const plugin = new sandbox.window._inputPlugin({inputManager: {}, playbackManager: manager, connectionManager: {getApiClient: () => apiClient}});
    await settle();
    await manager.play(play);
    begin(items, at);
    if (shuffled) queue.setShuffle(true);
    const before = queue.getPlaylist().map(item => item.Id);
    const tick = async () => { handlers.get('playlistitemchange')(); await settle(); };
    await tick();
    const ids = () => queue.getPlaylist().map(item => item.Id);
    return {queue, manager, plugin, original, posts, published, moves, before, tick, ids, begin, next: () => queue.getNextItemInfo()?.item.Id,
        go: id => queue.setPlaylistState(queue.getPlaylist().find(item => item.Id === id).PlaylistItemId)};
}
const same = (actual, expected, message) => assert.deepEqual([...actual], [...expected], message);

(async () => {
    const watched = [...range(1, 1, 62), ...range(0, 1, 30)], numbered = [...range(0, 1, 30), ...range(1, 1, 62)];

    let run = await start({play: {ids: ['s0e2'], serverId: 'server'}, at: 's0e2'});
    same(run.ids(), watched, 'the specials follow the season they carry on from, by number');
    same(run.published.at(-1), watched, 'the episode list shows the queue as it is');
    assert.equal(run.queue.getCurrentPlaylistItemId(), run.queue.getPlaylist()[63].PlaylistItemId, 'the playing episode stays the current one');
    assert.equal(run.queue.getCurrentPlaylistIndex(), 63);
    assert.equal(run.next(), 's0e3', 'what plays next by itself');
    run.go('s1e62');
    assert.equal(run.next(), 's0e1', 'the last regular episode goes on to the first special');
    assert.deepEqual(run.posts, [['http://backend/community/v1/anime/works', {tv: [{id: '45952', seasons: [0, 1]}], movie: []}, 'omit']], 'only the TMDB id and season numbers are sent');
    // Moved by the user afterwards: left alone.
    run.queue.movePlaylistItem(run.queue.getPlaylist()[0].PlaylistItemId, 5);
    const moved = run.ids();
    await run.tick();
    same(run.ids(), moved);
    run.plugin.destroy();
    assert.equal(run.manager.play, run.original);

    for (const [id, name] of [['series', 'the show'], ['season1', 'a season']])
        same((await start({play: {items: [{Id: id}]}, at: 's1e1'})).ids(), watched, 'started from ' + name);
    same((await start({items: specials(), play: {items: [{Id: 'season0'}]}, at: 's0e2'})).ids(), range(0, 1, 30), 'the specials alone');

    // Without the backend: by number, where Emby has them.
    for (const [name, options] of Object.entries({
        offline: {answer: null}, 'nothing known': {answer: {tv: {}, subjects: {}}}, 'switched off': {settings: {animeMetadata: false}},
        'no TMDB id': {series: {ProviderIds: {}}}, 'no anime': {series: {Genres: ['Drama']}},
    })) {
        run = await start({play: {ids: ['s0e2']}, at: 's0e2', ...options});
        same(run.ids(), numbered, name);
        assert.equal(run.posts.length, ['offline', 'nothing known'].includes(name) ? 1 : 0, name);
    }
    // A relation or a date that does not bear it out.
    const unrelated = hunter();
    for (const subject of Object.values(unrelated.subjects)) for (const one of subject.relations) one.type = '番外篇';
    same((await start({play: {ids: ['s0e2']}, at: 's0e2', answer: unrelated})).ids(), numbered, 'a side story is not a sequel');
    const undated = library().map(item => item.ParentIndexNumber ? item : {...item, PremiereDate: undefined});
    same((await start({items: undated, play: {ids: ['s0e2']}, at: 's0e2'})).ids(), numbered, 'no dates in the library');
    const other = library().map(item => item.ParentIndexNumber ? item : {...item, PremiereDate: '2010-01-01T00:00:00Z'});
    same((await start({items: other, play: {ids: ['s0e2']}, at: 's0e2'})).ids(), numbered, 'dates of another work');
    // A later season: the specials go before it when they came out before it, and stay when it had begun.
    same((await start({items: [...library(), ...weekly(2, 3, '2011-10-02')], play: {ids: ['s1e1']}, at: 's1e1'})).ids(), [...watched, ...range(2, 1, 3)]);
    same((await start({items: [...library(), ...weekly(2, 3, '2001-10-02')], play: {ids: ['s1e1']}, at: 's1e1'})).ids(), [...numbered, ...range(2, 1, 3)]);

    // A special between two regular episodes stays there.
    const between = [episode(1, 1, '2020-01-01'), episode(0, 2, '2020-01-03'), episode(0, 1, '2020-01-03'), episode(1, 2, '2020-01-08'), episode(0, 3, '2020-01-09')];
    same((await start({items: between, play: {ids: ['s1e1']}, at: 's1e1', answer: null})).ids(), ['s1e1', 's0e1', 's0e2', 's1e2', 's0e3']);

    // Queues that are the user's own.
    for (const [name, options] of Object.entries({
        'picked by hand': {play: {ids: ['s0e2', 's0e1']}}, playlist: {play: {items: [{Id: 'playlist', Type: 'Playlist'}]}}, 'started shuffled': {play: {items: [{Id: 'series'}], shuffle: true}, shuffled: true},
        'two shows': {play: {ids: ['s0e2']}, items: [...specials(), {...episode(1, 1, '2000-01-01'), SeriesId: 'another'}]},
    })) {
        run = await start({at: 's0e2', ...options});
        same(run.ids(), run.before, name);
        assert.equal(run.posts.length, 0, name);
    }

    // An intro plays first: nothing moves until the chosen episode does, and it is still the one that follows.
    run = await start({items: [{Id: 'intro', Type: 'Video', MediaType: 'Video', ServerId: 'server'}, ...library()], play: {ids: ['s0e2']}, at: 'intro'});
    same(run.ids(), run.before);
    assert.equal(run.next(), 's0e2');
    run.go('s0e2');
    await run.tick();
    same(run.ids(), ['intro', ...watched]);

    // The answer comes after another queue has begun.
    let release;
    run = await start({play: {ids: ['s0e2']}, at: 's0e2', hold: new Promise(r => { release = r; })});
    same(run.ids(), numbered, 'by number at once');
    await run.manager.play({ids: ['s0e2', 's0e1']});
    run.begin([episode(0, 2, DISCS[0]), episode(0, 1, DISCS[0])], 's0e2');
    release();
    await settle();
    same(run.ids(), ['s0e2', 's0e1'], 'a late answer does not touch another queue');
    console.log('PASS: specials play by number, after the season they carry on from');
})().catch(error => { console.error(error); process.exitCode = 1; });
