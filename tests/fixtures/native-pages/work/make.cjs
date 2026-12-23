// Writes the samples of the native work and episode page, with the real model (native/workModel.js):
//   node tests/fixtures/native-pages/work/make.cjs
//     the made-up ones, one folder for each case below, beside this file
//   node tests/fixtures/native-pages/work/make.cjs --check
//     says whether they are up to date (tests/test_work_model.js asks)
//   node tests/fixtures/native-pages/work/make.cjs <snapshot> <out>
//     some from a snapshot of a real library (library.json, anime-works.json, covers/).
//     It is private: <out> must not lie in the repository.
//
// A sample is a folder with
//   start.json    [{topic, data}, ...]: `view` as the bridge sends it, then what the model
//                 sent until the page was complete (native/workModel.js says what that is)
//   answers.js    function answer(method, args) for a plain script engine (no modules,
//                 document or timers), in the form of the home's: the answer of the call,
//                 with messages: [{topic, data, after?, key?}] that come of it. after =
//                 milliseconds to wait; a message with a key takes the place of one with
//                 the same key that still waits. A failure is {error: {code, message}}.
// Pictures are sample:<poster|still|backdrop|avatar|logo>/<name>.
const fs = require('node:fs'), path = require('node:path'), {open} = require('./harness.cjs'), library = require('./library.cjs');

const SECTIONS = {Series: ['people', 'info', 'similar', 'lists', 'upcoming'], Season: ['people', 'info'], Episode: ['people', 'info', 'chapters', 'extras', 'lists'], Movie: ['people', 'info', 'chapters', 'similar', 'lists', 'extras', 'parts']};
const offline = name => { if (name === 'episodes' || name === 'similar') throw new Error('offline'); };
// under: the page it was opened from.
const CASES = {
    'series': {id: 'show'}, 'episode': {id: 'show-s1-e4', under: 'show'}, 'movie': {id: 'film'}, 'season': {id: 'show-s2', under: 'show'}, 'bare': {id: 'bare'}, 'long-titles': {id: 'long'},
    'spoilers': {id: 'show-s1-e5', under: 'show', settings: {hideEpisodeSpoilerInfo: () => true}},
    'watched': {id: 'show', change: data => { delete data.next.show; data.items[0].UserData = {Played: true, IsFavorite: true, UnplayedItemCount: 0}; for (const row of [...data.episodes['show-s1'], ...data.episodes['show-s0']]) row.UserData = {Played: true}; for (const row of data.seasons.show) row.UserData = {Played: true, UnplayedItemCount: 0}; }},
    'failed': {id: 'show', gate: offline}, 'loading': {id: 'show', half: true}
};

// ---- answers.js: the calls of a page, on the messages known -------------------------------
function logic(SAMPLE) {
    var sections = {}, open = null, seasons = null, next = null, episodes = null;
    function merge(data) { return Object.assign.apply(Object, [{}].concat(Array.prototype.slice.call(arguments))); }
    function news(data) { return {topic: 'work.change', data: merge({view: SAMPLE.view, id: SAMPLE.id, reason: 'data'}, data)}; }
    function set(keys, more) { open = merge(open, keys); return news(merge({set: keys}, more)); }
    SAMPLE.start.forEach(function (one) {
        var data = one.data;
        if (one.topic === 'work.open') open = data;
        else if (one.topic === 'work.seasons') seasons = data;
        else if (one.topic === 'work.next') next = data;
        else if (one.topic === 'work.episodes') episodes = data;
        else if (one.topic === 'work.section') sections[data.section] = data;
        else if (one.topic === 'work.change') {
            open = merge(open, data.set);
            if (data.rows) episodes = merge(episodes, {rows: episodes.rows.map(function (row) { return data.rows.filter(function (one) { return one.id === row.id; })[0] || row; })});
        }
    });
    function laid(data, reason) {
        var turned = data.order !== episodes.order;
        return merge(data, {reason: reason, order: episodes.order, layout: episodes.layout, rows: turned ? data.rows.slice().reverse() : data.rows});
    }
    // The rows with one of them watched, or not, by hand.
    function mark(played) {
        return function (row) { return merge(row, played ? {kind: 'seen', state: '已看完', seen: true, hidden: false} : {kind: 'new', state: '未观看', seen: false}, {detail: '', position: '', percent: 0}); };
    }
    function counted(rows) { var seen = rows.filter(function (row) { return row.seen; }).length; return {seen: seen, total: rows.length, text: seen + ' / ' + rows.length + ' 集已看'}; }
    function buttons(id, change) { return open.buttons.map(function (one) { return one.id === id ? merge(one, change) : one; }); }
    return function (method, args) {
        args = args || {};
        if (method.indexOf('work.') === 0 && args.view && args.view !== SAMPLE.view) return {error: {code: 'gone', message: 'gone'}};
        if (method === 'work.get') return {view: SAMPLE.view, id: SAMPLE.id, messages: [['work.open', open], ['work.seasons', seasons], ['work.next', next], ['work.episodes', episodes]].concat(Object.keys(sections).map(function (name) { return ['work.section', sections[name]]; }))
            .filter(function (one) { return one[1]; }).map(function (one) { return {topic: one[0], data: one[1]}; })};
        if (method === 'work.season') {
            var season = args.season || (seasons && seasons.selected), rows = SAMPLE.seasons[season];
            if (!rows) return {error: {code: 'failed', message: 'failed'}};
            var reading = {topic: 'work.seasons', data: merge(seasons, {loading: season})};
            seasons = merge(seasons, {selected: season, loading: ''});
            episodes = laid(rows, 'season');
            return {season: season, messages: [reading, {topic: 'work.seasons', data: seasons, after: 260, key: 'seasons'}, {topic: 'work.episodes', data: episodes, after: 260, key: 'episodes'}]};
        }
        if (method === 'work.order' || method === 'work.layout') {
            if (!episodes) return {error: {code: 'invalid', message: 'no episodes'}};
            var turned = method === 'work.order' && args.order !== episodes.order;
            episodes = merge(episodes, method === 'work.order' ? {order: args.order} : {layout: args.layout}, {reason: 'order', rows: turned ? episodes.rows.slice().reverse() : episodes.rows});
            return {order: episodes.order, layout: episodes.layout, messages: [{topic: 'work.episodes', data: episodes}]};
        }
        if (method === 'work.load') {
            var section = SAMPLE.sections[args.section];
            if (!section) return {error: {code: 'invalid', message: 'no such section'}};
            sections[args.section] = section;
            return merge(section, {messages: [{topic: 'work.section', data: merge(section, {state: 'loading', rows: []})}, {topic: 'work.section', data: section, after: 200, key: args.section}]});
        }
        if (method === 'work.track') {
            var tracks = args.kind === 'version' ? SAMPLE.versions[args.value] : open.tracks && merge(open.tracks, {fields: open.tracks.fields.map(function (field) {
                if (field.kind !== args.kind) return field;
                return merge(field, {value: args.value, text: SAMPLE.short[args.kind + ' ' + args.value] || field.options.filter(function (one) { return one.value === args.value; })[0].text});
            })});
            return tracks ? {tracks: tracks, messages: [set({tracks: tracks}, {reason: 'track'})]} : {error: {code: 'invalid', message: 'no such track'}};
        }
        if (method === 'setFavorite') return {itemId: args.id, favorite: args.favorite, messages: args.id !== SAMPLE.id ? [] : [set({favorite: args.favorite,
            buttons: buttons('favorite', {on: args.favorite, tip: args.favorite ? '取消收藏' : '收藏', command: args.favorite ? 'unfavorite' : 'favorite', call: ['setFavorite', {id: args.id, favorite: !args.favorite}]})})]};
        if (method === 'setPlayed') {
            var own = args.id === SAMPLE.id, whole = own && (open.type === 'Series' || open.type === 'Season'), changed = [];
            if (episodes) {
                episodes = merge(episodes, {rows: episodes.rows.map(function (row) { if ((!whole && row.id !== args.id) || !row.play) return row; var now = mark(args.played)(row); changed.push(now); return now; })});
                episodes.count = counted(episodes.rows);
            }
            var data = {reason: args.played ? 'watched' : 'data', rows: changed};
            if (episodes) data.count = episodes.count;
            return {itemId: args.id, played: args.played, messages: [own ? set({played: args.played, buttons: buttons('played', {on: args.played, text: args.played ? '已看' : '未看', tip: args.played ? '标记为未看' : '标记为已看',
                command: args.played ? 'markunplayed' : 'markplayed', call: ['setPlayed', {id: args.id, played: !args.played}]})}, data) : news(data)]};
        }
        if (method === 'menu') return {item: null, commands: [['playfrombeginning', '从头播放'], ['shuffle', '随机播放'], [open.favorite ? 'unfavorite' : 'favorite', open.favorite ? '取消收藏' : '收藏'], [open.played ? 'markunplayed' : 'markplayed', open.played ? '标记为未看' : '标记为已看', true], ['addtoplaylist', '添加到播放列表'], ['addtocollection', '添加到合集', true],
            ['edit', '编辑元数据'], ['editimages', '编辑图像'], ['refresh', '刷新元数据']].map(function (one) { return {id: one[0], name: one[1], icon: '', divider: !!one[2]}; })};
        if (method === 'menuRun') return {command: args.command, updated: false};
        if (method === 'work.play' || method === 'play' || method === 'trailer') return {accepted: true};
        if (method === 'open') return {seq: 2, moved: true};
        if (method === 'back') return {handled: true};
        if (method === 'ui') return {opened: true};
        if (method === 'download') return {queued: true};
        if (method === 'work.split') return {done: true};
        return {error: {code: 'unavailable', message: 'no method ' + method}};
    };
}

// ---- one sample --------------------------------------------------------------------------
// picture(id, type, index) → the address the sample has for it, '' for none.
async function sample({id, under, data, works, settings, gate, half, ...rest}, picture) {
    const home = open({data, works, width: 2560, ratio: 1.5, settings, ...rest}), base = home.api.address, start = [];
    home.api.gate = gate;
    home.go('home');
    if (under) await home.visit(under);
    home.take();
    const view = {seq: 3, name: 'item', phase: 'before', path: '/item?id=' + id, params: {id}, isBack: false, isRestored: false, viewId: 2, itemId: id, itemType: home.item(id).Type, from: null};
    await home.visit(id, {viewId: 2, half});
    start.push({topic: 'view', data: view}, ...home.take(), ...(half ? [] : [{topic: 'view', data: {...view, phase: 'shown'}}]));
    const out = {view: 2, id, start, seasons: {}, sections: {}, versions: {}, short: {}};
    const last = topic => home.take().filter(one => one.topic === topic).at(-1)?.data, type = home.item(id).Type;
    if (!half) {
        for (const name of SECTIONS[type]) out.sections[name] = await home.call('work.load', {section: name});
        for (const season of data.seasons?.[type === 'Movie' ? '' : type === 'Series' ? id : home.item(id).SeriesId] || []) {
            home.take(); await home.call('work.season', {season: season.Id}).catch(() => {});
            const rows = last('work.episodes'); if (rows?.season === season.Id && rows.state === 'ready') out.seasons[season.Id] = {...rows, reason: 'season'};
        }
        const note = tracks => { for (const field of tracks?.fields || []) out.short[field.kind + ' ' + field.value] = field.text; };
        const {tracks} = start.filter(one => one.topic === 'work.change' && one.data.set?.tracks).at(-1)?.data.set || {};
        for (const version of tracks?.fields.find(field => field.kind === 'version')?.options || []) { const {tracks: now} = await home.call('work.track', {kind: 'version', value: version.value}); out.versions[version.value] = now; note(now); }
        for (const field of tracks?.fields || []) if (['audio', 'subtitle'].includes(field.kind) && !Object.keys(out.versions).length) for (const option of field.options) note((await home.call('work.track', {kind: field.kind, value: option.value})).tracks);
    }
    const drawn = text => text.replace(/"http:\/\/fixture\.invalid\/Items\/([^/"]+)\/Images\/(\w+)(?:\/(\d+))?\?[^"]*"/g, (all, item, kind, index) => JSON.stringify(picture(item, kind, index)));
    const lines = list => '[\n' + list.map(one => JSON.stringify(one)).join(',\n') + '\n]\n', plain = drawn(JSON.stringify(out));
    if (plain.includes(base)) throw new Error('a picture of ' + id + ' has no address');
    return {'start.json': drawn(lines(start)), 'answers.js': '// Written by tests/fixtures/native-pages/work/make.cjs; what it may return is said there.\nvar answer = (' + logic.toString().replace(/\r/g, '').replace(/^function logic/, 'function logic') + ')(' + plain + ');\n'};
}

async function madeUp() {
    const out = {};
    for (const [name, {change, ...one}] of Object.entries(CASES)) {
        const data = library(); change?.(data);
        const all = [...data.items, ...Object.values(data.seasons).flat()], title = id => encodeURIComponent(all.find(item => item.Id === id)?.Name || id);
        const files = await sample({...one, data, works: library.works()}, (id, type, index) => type === 'Chapter' ? `sample:still/${id}-c${index}` : type === 'Backdrop' ? 'sample:backdrop/' + id : type.startsWith('Logo') ? 'sample:logo/' + id
            : id.startsWith('person') ? 'sample:avatar/' + id : all.some(item => item.Id === id) ? 'sample:poster/' + title(id) : 'sample:still/' + id);
        for (const [file, text] of Object.entries(files)) out[name + '/' + file] = text;
    }
    return out;
}

// ---- from a snapshot ---------------------------------------------------------------------
// Only what it has: names, dates, marks and overviews. Episodes have no titles, files or cast in it.
async function real(folder, target) {
    const read = name => JSON.parse(fs.readFileSync(path.join(folder, name), 'utf8')), {libraries} = read('library.json'), works = read('anime-works.json'), TICKS = 6e8;
    const covers = new Set(fs.readdirSync(path.join(folder, 'covers'))), shows = libraries.filter(one => one.series).flatMap(one => one.series.map(show => ({...show, next: one.nextUp.find(next => next.sid === show.id)})));
    const cover = show => Object.entries(works.tv[show.tmdb]?.seasons || {}).flatMap(([, list]) => list.map(one => one.subject + '.jpg')).find(name => covers.has(name));
    const named = list => list.map((Name, at) => ({Id: 'n' + at + Name, Name})), item = one => ({Id: one.id, Name: one.n, OriginalTitle: one.o, ServerId: 'fixture', ProductionYear: one.y, PremiereDate: one.p, EndDate: one.e, CommunityRating: one.r, ProviderIds: {Tmdb: one.tmdb}, Overview: one.ov,
        GenreItems: named(one.g || []), Studios: named(one.studios || []), TagItems: [], ImageTags: one.img ? {Primary: one.img} : {}, BackdropImageTags: one.bd ? [one.bd] : [], CanDownload: false, UserData: {Played: !!one.ud?.played, UnplayedItemCount: one.ud?.unplayed || 0, IsFavorite: !!one.ud?.fav}});
    function world(show) {
        const series = {...item(show), Type: 'Series', IsFolder: true, Status: show.st, ChildCount: show.seasons.filter(one => one.i > 0).length, People: (works.subjects[Object.values(works.tv[show.tmdb]?.seasons || {})[0]?.[0]?.subject]?.directors || []).map((Name, at) => ({Id: 'd' + at, Name, Type: 'Director'}))};
        const seasons = show.seasons.map(one => ({Id: one.id, Type: 'Season', Name: one.n, IndexNumber: one.i, SeriesId: show.id, SeriesName: show.n, ServerId: 'fixture', ImageTags: one.img ? {Primary: one.img} : {}, UserData: {Played: one.eps.every(row => row[3]), UnplayedItemCount: one.eps.filter(row => !row[3]).length}}));
        const episodes = Object.fromEntries(show.seasons.map(one => [one.id, one.eps.map(([number, aired, , played]) => ({Id: show.next && show.next.s === one.i && show.next.e === number ? String(show.next.id) : one.id + '-' + number, Type: 'Episode', MediaType: 'Video', Name: show.next && show.next.s === one.i && show.next.e === number ? show.next.n : '第 ' + number + ' 集',
            IndexNumber: number, ParentIndexNumber: one.i, SeriesId: show.id, SeriesName: show.n, SeasonId: one.id, ServerId: 'fixture', PremiereDate: aired, RunTimeTicks: 24 * TICKS, SupportsResume: true, CanDownload: true, ImageTags: {Primary: 'still'}, ParentBackdropItemId: show.id, ParentBackdropImageTags: show.bd ? [show.bd] : [], SeriesPrimaryImageTag: show.img, UserData: {Played: !!played}}))]));
        const next = show.next && Object.values(episodes).flat().find(row => row.Id === String(show.next.id));
        if (next) next.UserData = {Played: false, PlaybackPositionTicks: Math.round(10.7 * TICKS), PlayedPercentage: 44.6};
        return {data: {items: [series, ...alike.map(one => ({...item(one), Type: 'Series'}))], seasons: {[show.id]: seasons}, episodes, next: next ? {[show.id]: next.Id} : {}, similar: {[show.id]: alike.map(one => ({...item(one), Type: 'Series'}))},
            sources: next ? {[next.Id]: [{Id: 'file', Name: '1080p', Container: 'mkv', RunTimeTicks: 24 * TICKS, DefaultAudioStreamIndex: 1, DefaultSubtitleStreamIndex: 2, MediaStreams: [{Type: 'Video', Index: 0, DisplayTitle: '1080p HEVC', Codec: 'hevc', Width: 1920, Height: 1080}, {Type: 'Audio', Index: 1, Language: 'jpn', Codec: 'flac', Channels: 2, DisplayTitle: '日语 FLAC stereo'}, {Type: 'Subtitle', Index: 2, Language: 'chi', Codec: 'ass', DisplayTitle: '简体中文 (ASS)'}]}]} : {}}, next};
    }
    const pictured = shows.filter(cover), alike = pictured.slice(0, 12), most = (list, by) => [...list].sort((a, b) => by(b) - by(a))[0], count = show => show.seasons.reduce((sum, one) => sum + one.eps.length, 0);
    const watching = pictured.filter(show => show.next && show.seasons.some(one => one.i === show.next.s && one.eps.some(row => row[0] === show.next.e))), chosen = {'series': most(watching, show => show.seasons.length), 'many-episodes': most(shows, show => Math.max(...show.seasons.map(one => one.eps.length))), 'long-title': most(shows, show => show.n.length)};
    const picture = (id, type) => { const show = shows.find(one => one.id === id || one.seasons.some(season => season.id === id)), file = show && cover(show); return type === 'Primary' && file ? 'file:///' + path.resolve(folder, 'covers', file).replace(/\\/g, '/') : type === 'Backdrop' ? 'sample:backdrop/' + id : show ? 'sample:poster/' + encodeURIComponent(show.n) : 'sample:still/' + id; };
    const write = async (name, one) => { for (const [file, text] of Object.entries(await sample({...one, works: {names: {}, movie: {}, ...works}}, picture))) save(path.join(target, name, file), text); };
    for (const [name, show] of Object.entries(chosen)) {
        const {data, next} = world(show);
        await write(name, {id: show.id, data});
        if (name === 'series' && next) await write('episode', {id: next.Id, under: show.id, data});
        console.log(name, count(show) + ' episodes');
    }
    const films = libraries.find(one => one.movies)?.movies || [], film = films.find(one => one.bd && one.ov && one.directors) || films[0];
    if (film) await write('movie', {id: film.id, data: {items: [{...item(film), Type: 'Movie', MediaType: 'Video', SupportsResume: true, CanDownload: true, RunTimeTicks: (film.min || 100) * TICKS, UserData: {Played: !!film.ud?.played}, People: (film.directors || []).map((Name, at) => ({Id: 'd' + at, Name, Type: 'Director'}))}], similar: {[film.id]: films.slice(0, 12).map(one => ({...item(one), Type: 'Movie'}))}}});
}

function save(file, text) { fs.mkdirSync(path.dirname(file), {recursive: true}); fs.writeFileSync(file, text); }
module.exports = {madeUp};
if (require.main === module) (async () => {
    const [first, target] = process.argv.slice(2);
    if (target) return real(path.resolve(first), path.resolve(target));
    const files = await madeUp();
    for (const [name, text] of Object.entries(files)) {
        const file = path.join(__dirname, name), old = fs.existsSync(file) ? fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n') : '';
        if (first !== '--check') save(file, text); else if (old !== text) { console.error(name + ' is out of date: node tests/fixtures/native-pages/work/make.cjs'); process.exitCode = 1; }
    }
})().catch(error => { console.error(error); process.exit(1); });
