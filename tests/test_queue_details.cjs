// What the player's episode page gets: plots, lengths and stills, and whether the next one is offered.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const settle = async () => { for (let i = 0; i < 8; i++) await new Promise(r => setImmediate(r)); };
const plain = value => JSON.parse(JSON.stringify(value));

const entry = n => ({PlaylistItemId: 'q' + n, Id: 'e' + n, Name: 'Episode ' + n, IndexNumber: n, ParentIndexNumber: 1});
const known = (n, more = {}) => ({Id: 'e' + n, Type: 'Episode', SeriesName: 'The Show', Overview: `Plot <b>${n}</b>`, RunTimeTicks: 24 * 600000000,
    ImageTags: {Primary: 'tag' + n}, UserData: {Played: n < 3}, ...more});

function start({user = {}, settings = {}, uosc = true, items = n => known(n), fail = false, repeat = 'RepeatNone', native = true, hold = () => null} = {}) {
    const asked = [], given = [];
    const sandbox = {console: {...console, warn() {}}, Promise, setTimeout, clearTimeout, AbortController, setInterval: () => 1, clearInterval() {},
        window: {apiPromise: new Promise(() => {}), jmpInfo: {settings: {mpv: {enableUosc: uosc}}},
            Emby: {importModule: async () => ({default: {hideEpisodeSpoilerInfo: () => false, enableNextVideoInfoOverlay: () => true, ...settings}})}}};
    vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../native/inputPlugin.js'), 'utf8') + '', sandbox);
    const apiClient = {getCurrentUserId: () => 'user', getCurrentUser: async () => ({Configuration: user}),
        getItems: async (id, query) => { asked.push(query); if (fail) throw Error('offline'); await hold(asked.length); return {Items: query.Ids.split(',').map(one => items(Number(one.slice(1))))}; },
        getImageUrl: (id, o) => `http://emby/Items/${id}/Images/${o.type}?tag=${o.tag}&maxWidth=${o.maxWidth}`};
    const details = new sandbox.window._inputPlugin.QueueDetails({getRepeatMode: () => repeat}, {getApiClient: () => apiClient});
    const player = native ? {setPlaylistDetails: value => given.push(plain(value))} : {};
    const update = async (entries, current, playlist = entries.map(one => ({...one, ServerId: 'server', MediaType: 'Video', Type: 'Episode'})), force = false) => {
        await details.update(player, entries, current, playlist, force);
        await settle();
    };
    return {asked, given, update};
}

(async () => {
    const season = [1, 2, 3, 4, 5].map(entry);
    let run = start();
    await run.update(season, 'q3');
    assert.equal(run.asked.length, 1, 'one request for the season');
    assert.equal(run.asked[0].Ids, 'e1,e2,e3,e4,e5');
    const told = run.given.at(-1);
    assert.equal(told.series, 'The Show');
    assert.deepEqual([told.offerNext, told.autoNext], [true, true]);
    assert.deepEqual(told.items.q4, {played: false, minutes: 24, plot: 'Plot  4', picture: 'http://emby/Items/e4/Images/Primary?tag=tag4&maxWidth=640',
        large: 'http://emby/Items/e4/Images/Primary?tag=tag4&maxWidth=1920'});
    assert.equal(told.items.q1.played, true);
    assert.ok(run.asked[0].Fields.split(',').includes('PremiereDate'));
    await run.update(season, 'q3');
    assert.equal(run.given.length, 1, 'nothing changed, nothing sent');
    await run.update(season, 'q4');
    assert.deepEqual(run.asked.map(query => query.Ids), ['e1,e2,e3,e4,e5', 'e3'], 'only the one just watched is asked for again');
    assert.equal(run.given.length, 2);

    // Once playback has ended they are asked for anew: they may have been watched elsewhere since.
    await run.update([], '');
    assert.deepEqual(run.given.at(-1), {});
    await run.update(season, 'q4');
    assert.equal(run.asked.at(-1).Ids, 'e1,e2,e3,e4,e5', 'a new playback does not go by what was known before');

    // An answer that comes after the end is not kept for the next playback either.
    let release, watched = 3;
    run = start({items: n => known(n, {UserData: {Played: n < watched}}), hold: n => n === 1 && new Promise(r => release = r)});
    const late = run.update(season, 'q3');
    await settle();
    await run.update([], '');
    const again = run.update(season, 'q3');     // the same list again, while the first question is still out
    watched = 5; await again;
    release(); await late;
    assert.deepEqual(run.asked.map(query => query.Ids), ['e1,e2,e3,e4,e5', 'e1,e2,e3,e4,e5'], 'asked anew');
    assert.deepEqual(run.given.map(one => one.items?.q4?.played), [undefined, true], 'and only the new answer is shown');

    // When it was first shown, as a day here; nothing where Emby has none.
    const day = new Date(2026, 6, 3, 1, 30);
    run = start({items: n => known(n, n === 2 ? {PremiereDate: day.toISOString()} : n === 3 ? {PremiereDate: 'unknown'} : {})});
    await run.update(season, 'q3');
    assert.equal(run.given[0].items.q2.date, '2026-07-03');
    assert.ok(!('date' in run.given[0].items.q1) && !('date' in run.given[0].items.q3));

    run = start({user: {EnableNextEpisodeAutoPlay: false}, settings: {enableNextVideoInfoOverlay: () => false}});
    await run.update(season, 'q3');
    assert.deepEqual([run.given[0].offerNext, run.given[0].autoNext], [false, false], "Emby's own switches count");
    run = start({repeat: 'RepeatOne'});
    await run.update(season, 'q3');
    assert.equal(run.given[0].offerNext, false, 'the same one plays again');

    // Spoilers: what has not been watched keeps its plot and picture to itself.
    run = start({settings: {hideEpisodeSpoilerInfo: () => true}, items: n => known(n, n === 4 ? {UserData: {PlaybackPositionTicks: 5}} : {})});
    await run.update(season, 'q3');
    const items = run.given[0].items;
    assert.deepEqual(['q1', 'q2', 'q3', 'q4', 'q5'].map(id => [!!items[id].plot, !!items[id].picture].join()), ['true,true', 'true,true', 'true,true', 'true,true', 'false,false']);

    // A film's poster is upright; its wide pictures are used.
    run = start({items: () => ({Id: 'e1', Type: 'Movie', ImageTags: {Primary: 'poster', Thumb: 'wide'}})});
    await run.update([entry(1)], 'q1');
    assert.match(run.given[0].items.q1.picture, /Images\/Thumb\?tag=wide/);
    assert.equal(run.given[0].offerNext, false);

    // A long queue: what is near.
    const long = Array.from({length: 300}, (_, i) => entry(i + 1));
    run = start();
    await run.update(long, 'q150');
    assert.equal(run.asked[0].Ids.split(',').length, 61);

    // Music, another player, a server that does not answer.
    run = start();
    await run.update([entry(1)], 'q1', [{...entry(1), ServerId: 'server', MediaType: 'Audio'}]);
    assert.deepEqual([run.asked.length, run.given], [0, [{}]]);
    run = start({uosc: false});
    await run.update(season, 'q3');
    assert.deepEqual([run.asked.length, run.given.length], [0, 0], "Emby's own controls have their own list");
    run = start({native: false});
    await run.update(season, 'q3');
    assert.equal(run.asked.length, 0, 'phones do without');
    run = start({fail: true});
    await run.update(season, 'q3');
    assert.equal(run.given.length, 0);
    await run.update(season, 'q4');
    assert.equal(run.asked.length, 2, 'the next change asks again');
    console.log('queue details: ok');
})().catch(error => { console.error(error); process.exit(1); });
