'use strict';

// The local title search: the character tables, the matching, the stored list
// and the way it joins Emby's own search results. No client, no server.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');

const source = name => fs.readFileSync(path.join(__dirname, '../native', name), 'utf8');
// Values made inside the script's context have that context's prototypes.
const plain = value => JSON.parse(JSON.stringify(value));

function load(settings = {}) {
    const timers = [];
    const context = {console: {info() {}, warn() {}}, AbortController, URL, URLSearchParams,
        setTimeout: task => timers.push(task), clearTimeout() {}, setInterval: () => 0, clearInterval() {},
        jmpInfo: {settings: {main: settings}}};
    context.window = context;
    vm.createContext(context);
    for (const name of ['librarySearchData.js', 'librarySearch.js']) vm.runInContext(source(name), context, {filename: name});
    return {...context.TigerestLibrarySearch, context, timers};
}

const WORKS = [
    ['1', 'Series', '进击的巨人', '進撃の巨人'],
    ['2', 'Movie', '进击的巨人 剧场版 前篇', '劇場版 進撃の巨人 前編'],
    ['3', 'Movie', '长安三万里', ''],
    ['4', 'Series', '長安十二時辰', ''],
    ['5', 'Series', '乾隆王朝', ''],
    ['6', 'Series', '芸汐传', ''],
    ['7', 'Movie', '重庆森林', '重慶森林'],
    ['8', 'Series', 'Re:从零开始的异世界生活', 'Re:ゼロから始める異世界生活'],
    ['9', 'Movie', '巨人', ''],
    ['10', 'Movie', '绿皮书', 'Green Book'],
    ['11', 'Series', '航海王', 'ONE PIECE'],
    ['12', 'Movie', 'The Dark Knight', ''],
    ['13', 'Movie', '女神异闻录3 剧场版', 'PERSONA3 THE MOVIE'],
    ['14', 'BoxSet', '巨人收藏集', ''],
    ['15', 'Movie', 'Pokémon: The First Movie', ''],
    ['16', 'Movie', 'Ａ計劃', 'Project A'],
    ['17', 'Series', '反叛的鲁路修', 'コードギアス 反逆のルルーシュ'],
].map(([Id, Type, Name, OriginalTitle]) => ({Id, Type, Name, OriginalTitle}));

function names(index, term, options) {
    return Array.from(index.search(term, options), position => WORKS.find(work => work.Id === index.ids[position]).Name);
}

test('the tables read traditional and Japanese characters as simplified ones, with every reading', () => {
    const {searchTables} = load(), {fold, readings} = searchTables();
    for (const [from, to] of [['進', '进'], ['撃', '击'], ['擊', '击'], ['長', '长'], ['乾', '干'], ['芸', '艺'], ['気', '气'], ['竜', '龙'], ['戦', '战']])
        assert.equal(fold.get(from), to, from);
    assert.equal(fold.get('进'), undefined);
    const read = char => plain(readings[char.charCodeAt(0) - 0x3007] || []).sort();
    assert.deepEqual(read('长'), ['chang', 'zhang']);
    assert.deepEqual(read('重'), ['chong', 'zhong']);
    assert.deepEqual(read('乐'), ['le', 'yue']);
    // ü is typed as v, and as u after l and n.
    assert.deepEqual(read('女'), ['nu', 'nv']);
    // A character keeps the readings of the forms it stands for.
    assert.ok(read('干').includes('qian') && read('干').includes('gan'));
    assert.ok(read('艺').includes('yun') && read('艺').includes('yi'));
    assert.deepEqual(read('〇'), ['ling']);
    assert.deepEqual(read('長'), [], 'a folded character has no entry of its own');
});

test('titles and searches are compared without case, width, accents, punctuation or script variant', () => {
    const {fold} = load();
    assert.equal(fold('進撃の巨人'), '进击の巨人');
    assert.equal(fold('Re:ゼロから始める異世界生活'), 'reゼロから始める异世界生活');
    assert.equal(fold('２００１太空漫游'), '2001太空漫游');
    assert.equal(fold('Pokémon: The First Movie'), 'pokemonthefirstmovie');
    assert.equal(fold('Ａ計劃'), 'a计划');
    assert.equal(fold('你的名字。'), '你的名字');
    assert.equal(fold('  Dark—Knight!  '), 'darkknight');
    assert.equal(fold('【推しの子】'), '推しの子');
    assert.equal(fold(null), '');
    assert.equal(fold('…！？'), '');
});

test('a search matches anywhere in a title, across scripts, by pinyin and by initials', () => {
    const {TitleIndex} = load(), index = TitleIndex.fromItems(WORKS);
    const found = term => names(index, term);
    // Emby finds none of these three.
    assert.deepEqual(found('巨人'), ['巨人', '巨人收藏集', '进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('十二'), ['長安十二時辰']);
    assert.deepEqual(found('零开始'), ['Re:从零开始的异世界生活']);
    assert.deepEqual(found('長安'), ['长安三万里', '長安十二時辰']);
    assert.deepEqual(found('长安'), ['长安三万里', '長安十二時辰']);
    assert.deepEqual(found('進擊'), ['进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('a计划'), ['Ａ計劃']);
    assert.deepEqual(found('pokemon'), ['Pokémon: The First Movie']);
    // Pinyin: whole syllables, initials, a mix, and a last syllable still being typed.
    assert.deepEqual(found('jinji'), ['进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('jjdjr'), ['进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('jinjdejr'), ['进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('jinjidejur'), ['进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('hhw'), ['航海王']);
    // Either reading of a character with several.
    assert.deepEqual(found('changan'), ['长安三万里', '長安十二時辰']);
    assert.deepEqual(found('zhangan'), ['长安三万里', '長安十二時辰']);
    assert.deepEqual(found('chongqing'), ['重庆森林']);
    assert.deepEqual(found('zhongqing'), ['重庆森林']);
    assert.deepEqual(found('lvpishu'), ['绿皮书']);
    assert.deepEqual(found('lupishu'), ['绿皮书']);
    assert.deepEqual(found('nvshen'), ['女神异闻录3 剧场版']);
    // 乾 and 芸 are read as 干 and 艺, which keep their readings.
    assert.deepEqual(found('qianlong'), ['乾隆王朝']);
    assert.deepEqual(found('乾隆'), ['乾隆王朝']);
    assert.deepEqual(found('yunxi'), ['芸汐传']);
    // zh, ch and sh count as initials too.
    assert.deepEqual(found('sheshch'), ['長安十二時辰']);
    assert.deepEqual(found('caseshch'), ['長安十二時辰']);
    // Letters and digits in a title are typed as they are, among the pinyin.
    assert.deepEqual(found('recongling'), ['Re:从零开始的异世界生活']);
    assert.deepEqual(found('ywl3jcb'), ['女神异闻录3 剧场版']);
    // The original title is searched as well.
    assert.deepEqual(found('piece'), ['航海王']);
    assert.deepEqual(found('greenbook'), ['绿皮书']);
    assert.deepEqual(found('劇場版'), ['进击的巨人 剧场版 前篇', '女神异闻录3 剧场版']);
    // Words may be apart and in any order.
    assert.deepEqual(found('knight dark'), ['The Dark Knight']);
    assert.deepEqual(found('巨人  剧场'), ['进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('jinji qianpian'), ['进击的巨人 剧场版 前篇']);
    // An input method sends the letters it has not yet turned into characters with spaces between
    // its syllables. A letter alone is such a syllable, not a word: the search is read as one.
    assert.deepEqual(found('j j d j r'), ['进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('jin ji de ju ren'), ['进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('jin j d ju r'), ['进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('h h w'), ['航海王']);
    // Without that, every title holding a d and a k would be found.
    assert.deepEqual(found('d k'), []);
    // A digit alone still is a word.
    assert.deepEqual(found('剧场版 3'), ['女神异闻录3 剧场版']);
    // A match never runs from one title into the next, or from a title into its original title.
    assert.deepEqual(found('巨人进击'), []);
    assert.deepEqual(found('里长安'), []);
    assert.deepEqual(found('王one'), []);
    assert.deepEqual(found('hhwo'), []);
    // One letter is not read as pinyin; nothing matches nothing.
    assert.deepEqual(found('q'), []);
    assert.deepEqual(found('   '), []);
    assert.deepEqual(found('。'), []);
});

test('a search typed in Chinese also finds titles that only sound the same', () => {
    const {TitleIndex} = load(), index = TitleIndex.fromItems(WORKS);
    const found = term => names(index, term);
    // 路 and 鲁 are both read lu.
    assert.deepEqual(found('鲁鲁修'), ['反叛的鲁路修']);
    assert.deepEqual(found('卢录秀'), ['反叛的鲁路修']);
    assert.deepEqual(found('反判的鲁路修'), ['反叛的鲁路修']);
    assert.deepEqual(found('近击'), ['进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(found('长按'), ['长安三万里', '長安十二時辰']);
    // Any reading of a character with several: 行 is hang as well as xing.
    assert.deepEqual(found('行海王'), ['航海王']);
    // Letters and digits stay as typed.
    assert.deepEqual(found('re从领开始'), ['Re:从零开始的异世界生活']);
    assert.deepEqual(found('异闻路3'), ['女神异闻录3 剧场版']);
    // A different syllable is a different title; tones are not told apart.
    assert.deepEqual(found('鲁路西'), []);
    assert.deepEqual(found('鲁路羞'), ['反叛的鲁路修']);
    // One character alone is matched as written only.
    assert.deepEqual(found('陆'), []);
    // Never from one title into the next.
    assert.deepEqual(found('修巨'), []);
    // The characters as typed come first, then the fewest that differ.
    const mixed = TitleIndex.fromItems([{Id: 'a', Type: 'Movie', Name: '事件'}, {Id: 'b', Type: 'Movie', Name: '时件'}, {Id: 'c', Type: 'Movie', Name: '时间旅行'},
        {Id: 'd', Type: 'Movie', Name: '时间'}, {Id: 'e', Type: 'Movie', Name: '失联'}]);
    assert.deepEqual(plain(mixed.search('时间').map(position => mixed.ids[position])), ['d', 'c', 'b', 'a']);
    // Words apart may each be matched by sound.
    assert.deepEqual(found('鲁鲁修 反判'), ['反叛的鲁路修']);
});

test('results are ranked by how and where they match, and can be limited to item types', () => {
    const {TitleIndex} = load(), index = TitleIndex.fromItems(WORKS);
    // The whole title, then its start, then inside it; shorter titles first.
    assert.deepEqual(names(index, '巨人'), ['巨人', '巨人收藏集', '进击的巨人', '进击的巨人 剧场版 前篇']);
    // The characters themselves before their pinyin.
    const mixed = TitleIndex.fromItems([{Id: 'a', Type: 'Movie', Name: '居人'}, {Id: 'b', Type: 'Movie', Name: 'Juren'}, {Id: 'c', Type: 'Movie', Name: '机日'}]);
    assert.deepEqual(plain(mixed.search('juren').map(position => mixed.ids[position])), ['b', 'a']);
    assert.deepEqual(plain(mixed.search('jr').map(position => mixed.ids[position])), ['a', 'c']);
    // Whole syllables before a syllable still being typed, and that before initials.
    const typing = TitleIndex.fromItems([{Id: 'a', Type: 'Movie', Name: '云霄'}, {Id: 'b', Type: 'Movie', Name: '芸汐传奇故事'}, {Id: 'c', Type: 'Movie', Name: '云溪'},
        {Id: 'd', Type: 'Movie', Name: '月下'}]);
    assert.deepEqual(plain(typing.search('yunxi').map(position => typing.ids[position])), ['c', 'b', 'a']);
    assert.deepEqual(plain(typing.search('yx').map(position => typing.ids[position])), ['a', 'c', 'd', 'b']);
    // A title before an original title.
    const both = TitleIndex.fromItems([{Id: 'a', Type: 'Movie', Name: '甲', OriginalTitle: '森林'}, {Id: 'b', Type: 'Movie', Name: '森林'}]);
    assert.deepEqual(plain(both.search('森林').map(position => both.ids[position])), ['b', 'a']);
    assert.deepEqual(names(index, '巨人', {types: ['Movie']}), ['巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(names(index, '巨人', {types: ['BoxSet', 'Series']}), ['巨人收藏集', '进击的巨人']);
    assert.deepEqual(names(index, '巨人', {types: ['Episode']}), []);
    assert.deepEqual(names(index, '巨人', {limit: 2}), ['巨人', '巨人收藏集']);
    assert.equal(index.typeName(index.search('hhw')[0]), 'Series');
});

test('the list takes added, renamed and removed titles without being read again', () => {
    const {TitleIndex} = load(), index = TitleIndex.fromItems(WORKS);
    const next = index.merged([{Id: '9', Type: 'Movie', Name: '小人物'}, {Id: '20', Type: 'Series', Name: '三体', OriginalTitle: 'Three-Body'}]);
    assert.equal(next.count, WORKS.length + 1);
    assert.deepEqual(plain(next.search('巨人').map(position => next.ids[position])), ['14', '1', '2']);
    assert.deepEqual(plain(next.search('xiaorenwu').map(position => next.ids[position])), ['9']);
    assert.deepEqual(plain(next.search('threebody').map(position => next.ids[position])), ['20']);
    assert.equal(index.merged([]), index);
    const fewer = next.without(new Set(['1', '20']));
    assert.equal(fewer.count, WORKS.length - 1);
    assert.deepEqual(plain(fewer.search('巨人').map(position => fewer.ids[position])), ['14', '2']);
    assert.deepEqual(plain(fewer.search('santi')), []);
    assert.equal(fewer.without(new Set(['none'])), fewer);
    // A stored list whose parts disagree is refused, not searched.
    assert.throws(() => new TitleIndex(['1', '2'], '11', 'one\u0000'));
    assert.throws(() => new TitleIndex(['1'], '1', 'one\u0000two\u0000'));
});

// An Emby server as far as the search needs it: the item list, ids, types,
// libraries, paging, changes since a date, and a search that matches a title
// only from its start.
function server(works = WORKS) {
    const state = {works: works.map(work => ({Saved: 0, Library: work.Type === 'Series' ? 'tv' : 'movies', ...work})), user: 'user',
        now: Date.parse('2026-12-01T00:00:00Z'), fetches: [], calls: [], typeCalls: 0, fail: false, datedResponses: true, ignoresDates: false};
    const run = raw => {
        const query = Object.fromEntries(Object.entries(raw).filter(([, value]) => value !== undefined && value !== null).map(([name, value]) => [name, String(value)]));
        let list = state.works.slice();
        if (query.Ids) list = query.Ids.split(',').map(id => list.find(work => work.Id === id)).filter(Boolean);
        if (query.IncludeItemTypes) list = list.filter(work => query.IncludeItemTypes.split(',').includes(work.Type));
        if (query.ParentId) list = list.filter(work => work.Library === query.ParentId);
        if (query.SearchTerm) list = list.filter(work => work.Name.startsWith(query.SearchTerm));
        if (query.MinDateLastSaved && !state.ignoresDates) list = list.filter(work => work.Saved >= Date.parse(query.MinDateLastSaved));
        const total = list.length, start = Number(query.StartIndex) || 0;
        list = query.Limit === undefined ? list.slice(start) : list.slice(start, start + Number(query.Limit));
        return {Items: list.map(({Id, Type, Name, OriginalTitle}) => ({Id, Type, Name, ...(OriginalTitle ? {OriginalTitle} : {})})), TotalRecordCount: total};
    };
    const api = {
        serverId: () => 'server', getCurrentUserId: () => state.user, accessToken: () => state.user && 'token',
        getUrl: (name, params) => 'https://emby.test/emby/' + name + '?' + new URLSearchParams(Object.entries(params).map(([key, value]) => [key, String(value)])),
        getItems(user, options) {
            state.calls.push({...options});
            return state.fail ? Promise.reject(new Error('offline')) : Promise.resolve(run(options));
        },
        getItemTypes(user, options) {
            options.userId = user;
            state.typeCalls++;
            const {userId, Limit, ...rest} = options;
            return Promise.resolve({Items: [...new Set(run(rest).Items.map(work => work.Type))].map(Name => ({Name})), TotalRecordCount: 0});
        }
    };
    const fetch = async (address, init) => {
        const url = new URL(address), query = Object.fromEntries(url.searchParams);
        state.fetches.push({path: url.pathname, token: init.headers['X-Emby-Token'], ...query});
        if (state.fail) return {ok: false, status: 503, headers: {get: () => null}};
        return {ok: true, status: 200, headers: {get: name => name === 'Date' && state.datedResponses ? new Date(state.now).toUTCString() : null}, json: async () => run(query)};
    };
    const records = new Map(), storage = {
        read: async key => records.get(key), write: async (key, value) => void records.set(key, plain(value)), remove: async key => void records.delete(key)};
    const events = {handlers: {}, on(target, name, handler) { this.handlers[name] = handler; }};
    const manager = {currentApiClient: () => api};
    return {state, api, fetch, storage, records, events, manager};
}

async function started(works, settings) {
    const loaded = load(settings), fake = server(works);
    const search = new loaded.LibrarySearch({connectionManager: fake.manager, events: fake.events, storage: fake.storage,
        fetch: fake.fetch, now: () => fake.state.now, poll: 0});
    await search.ready;
    await search.sync();
    return {...loaded, ...fake, search};
}
const ids = result => plain(result.Items.map(item => item.Id));

test('the list is read once in pages with the user\'s own token, stored, and then only asked for changes', async () => {
    const works = Array.from({length: 4500}, (_, at) => ({Id: String(at + 1), Type: at % 3 ? 'Movie' : 'Series', Name: '片名' + at}));
    const first = await started(works);
    const pages = first.state.fetches.filter(request => request.Limit === '2000');
    assert.deepEqual(pages.map(request => request.StartIndex), ['0', '2000', '4000']);
    assert.ok(pages.every(request => request.path === '/emby/Users/user/Items' && request.token === 'token' && request.Recursive === 'true'
        && request.IncludeItemTypes === 'Movie,Series,BoxSet,Video' && request.Fields === 'OriginalTitle'
        && request.EnableImages === 'false' && request.EnableUserData === 'false'));
    assert.equal(first.search.state().titles, 4500);
    const record = first.records.get('server|user');
    assert.equal(record.ids.length, 4500);
    assert.equal(record.synced, first.state.now, 'the server\'s clock dates the list');

    // The next start reads the stored list and is usable before any request.
    const second = load(), fake = server(works);
    fake.records.set('server|user', record);
    fake.state.now += 3600 * 1000;
    fake.state.works.push({Id: '9001', Type: 'Movie', Name: '新片', Saved: fake.state.now - 60 * 1000, Library: 'movies'});
    fake.state.works[0] = {...fake.state.works[0], Name: '改名', Saved: fake.state.now - 30 * 1000};
    const search = new second.LibrarySearch({connectionManager: fake.manager, events: fake.events, storage: fake.storage, fetch: fake.fetch, now: () => fake.state.now, poll: 0});
    await search.ready;
    assert.equal(search.state().titles, 4500);
    assert.equal(fake.state.fetches.length, 0);
    await search.sync();
    assert.equal(fake.state.fetches.length, 2, 'the changes, then the count');
    // Ten minutes before the last check, by the server's clock.
    assert.equal(fake.state.fetches[0].MinDateLastSaved, new Date(record.synced - 10 * 60 * 1000).toISOString());
    assert.equal(fake.state.fetches[1].Limit, '0');
    assert.equal(search.state().titles, 4501);
    assert.deepEqual(plain(search.index.search('xinpian').map(position => search.index.ids[position])), ['9001']);
    assert.deepEqual(plain(search.index.search('改名').map(position => search.index.ids[position])), ['1']);
    assert.equal(fake.records.get('server|user').ids.length, 4501);
    // Checked a moment ago: a search does not ask again.
    await search.sync();
    assert.equal(fake.state.fetches.length, 2);
});

test('a list the server has outgrown, or cannot bring up to date, is read again', async () => {
    const {search, state} = await started();
    state.fetches.length = 0;
    // A title the change request missed.
    state.works.push({Id: '50', Type: 'Movie', Name: '漏掉的', Saved: 0, Library: 'movies'});
    await search.sync(true);
    assert.ok(state.fetches.some(request => request.Limit === '2000' && !request.MinDateLastSaved), 'read in full');
    assert.equal(search.state().titles, WORKS.length + 1);

    // A server that ignores MinDateLastSaved is asked for its count, not for the whole list every time.
    const old = server();
    old.state.ignoresDates = true;
    const loaded = load();
    const plainSearch = new loaded.LibrarySearch({connectionManager: old.manager, events: old.events, storage: old.storage, fetch: old.fetch, now: () => old.state.now, poll: 0});
    await plainSearch.ready;
    await plainSearch.sync();
    assert.equal(plainSearch.meta.delta, false);
    old.state.fetches.length = 0;
    await plainSearch.sync(true);
    assert.deepEqual(old.state.fetches.map(request => request.Limit), ['0']);
    old.state.works.push({Id: '51', Type: 'Movie', Name: '又一部', Saved: 0, Library: 'movies'});
    await plainSearch.sync(true);
    assert.equal(plainSearch.state().titles, WORKS.length + 1);

    // A failed request leaves the list as it was and is tried again in five minutes.
    state.fail = true;
    const before = search.state().titles;
    assert.equal(await search.sync(true), false);
    assert.equal(search.state().titles, before);
    state.fail = false;
    state.now += 4 * 60 * 1000;
    assert.equal(await search.sync(), false);
    state.now += 2 * 60 * 1000;
    assert.equal(await search.sync(), true);
});

test('a first download that fails is tried again five minutes later', async () => {
    const loaded = load(), fake = server();
    fake.state.fail = true;
    const search = new loaded.LibrarySearch({connectionManager: fake.manager, events: fake.events, storage: fake.storage, fetch: fake.fetch, now: () => fake.state.now, poll: 0});
    await search.ready;
    // The start-up timer.
    loaded.timers.at(-1)();
    await search.syncing;
    assert.equal(search.state().titles, null);
    const tried = fake.state.fetches.length;
    assert.ok(tried > 0);
    fake.state.fail = false;
    // The client looks at the signed-in user every two seconds.
    search.watch();
    await search.syncing;
    assert.equal(fake.state.fetches.length, tried, 'not before five minutes have passed');
    fake.state.now += 5 * 60 * 1000;
    search.watch();
    await search.syncing;
    assert.equal(search.state().titles, WORKS.length);
});

test('while a long search is read page by page its total stays what the server said, and it goes on past a full page', async () => {
    const many = [...WORKS, ...Array.from({length: 446}, (_, n) => ({Id: String(1000 + n), Type: 'Episode', Name: '巨人 第 ' + n + ' 集'}))];
    const {api} = await started(many), query = {SearchTerm: '巨人', Recursive: true, EnableTotalRecordCount: true}, seen = new Set();
    let start = 0, first = 0;
    for (;;) {
        const page = await api.getItems('user', {...query, StartIndex: start, Limit: 60});
        first ||= page.TotalRecordCount;
        page.Items.forEach(item => seen.add(item.Id));
        start += page.Items.length;
        if (!page.Items.length || start >= page.TotalRecordCount) break;
        assert.ok(page.TotalRecordCount >= first, start + ': ' + page.TotalRecordCount);
    }
    assert.ok(first >= 446);
    assert.equal([...seen].filter(id => Number(id) >= 1000).length, 446);
});

test('a search shows the titles found here first, then the server\'s own results', async () => {
    const {search, api, state} = await started();
    const user = 'user', top = {SearchTerm: '巨人', Recursive: true, Limit: 16, EnableTotalRecordCount: false, Fields: 'BasicSyncInfo', GroupProgramsBySeries: true};
    state.calls.length = 0;
    // The server knows only the titles that start with 巨人.
    let result = await api.getItems(user, {...top});
    assert.deepEqual(ids(result), ['9', '14', '1', '2']);
    assert.equal(result.TotalRecordCount, 4);
    const byIds = state.calls.find(call => call.Ids);
    assert.equal(byIds.Ids, '9,14,1,2');
    assert.equal(byIds.SearchTerm, undefined);
    assert.equal(byIds.Fields, 'BasicSyncInfo', 'the items come from the server as the page asked for them');
    assert.equal(byIds.Limit, 4);
    assert.equal(state.calls.length, 2, 'beside the server\'s own search, one request');

    // Pinyin: the server has nothing.
    result = await api.getItems(user, {...top, SearchTerm: 'jjdjr'});
    assert.deepEqual(ids(result), ['1', '2']);
    // The server's results follow, without the titles already shown.
    const extra = [...WORKS, {Id: '30', Type: 'Episode', Name: '巨人来袭'}, {Id: '31', Type: 'Episode', Name: '巨人之战'}];
    const withEpisodes = await started(extra);
    result = await withEpisodes.api.getItems(user, {...top});
    assert.deepEqual(ids(result), ['9', '14', '1', '2', '30', '31']);
    result = await withEpisodes.api.getItems(user, {...top, Limit: 5});
    assert.deepEqual(ids(result), ['9', '14', '1', '2', '30']);
    result = await withEpisodes.api.getItems(user, {...top, Limit: 3});
    assert.deepEqual(ids(result), ['9', '14', '1']);
    // A row of one type.
    result = await withEpisodes.api.getItems(user, {...top, IncludeItemTypes: 'Movie'});
    assert.deepEqual(ids(result), ['9', '2']);
    result = await withEpisodes.api.getItems(user, {...top, IncludeItemTypes: 'Episode'});
    assert.deepEqual(ids(result), ['30', '31']);
    // Later pages continue the same order.
    result = await withEpisodes.api.getItems(user, {...top, Limit: 2, StartIndex: 2});
    assert.deepEqual(ids(result), ['1', '2']);
    result = await withEpisodes.api.getItems(user, {...top, Limit: 2, StartIndex: 4});
    assert.deepEqual(ids(result), ['30', '31']);
    result = await withEpisodes.api.getItems(user, {...top, Limit: 2, StartIndex: 6});
    assert.deepEqual(ids(result), []);
    // The watch-together picker's search is the same call.
    result = await withEpisodes.api.getItems(user, {SearchTerm: 'hanghaiwang', IncludeItemTypes: 'Movie,Series', Recursive: true, Limit: 30});
    assert.deepEqual(ids(result), ['11']);
});

test('the search page of the desktop layout: best results, a tab for each kind, the server asked as before', async () => {
    const {api, state} = await started([...WORKS, {Id: '30', Type: 'Episode', Name: '巨人来袭'}]);
    // What Emby 4.10's list page sends for its first tab.
    const page = {Fields: 'BasicSyncInfo,PrimaryImageAspectRatio', StartIndex: 0, SortBy: 'SortName', SortOrder: 'Ascending',
        EnableImageTypes: 'Primary,Backdrop,Thumb', ImageTypeLimit: 1, Recursive: true, SearchTerm: 'juren', GroupProgramsBySeries: true, Limit: 50};
    state.calls.length = 0;
    const [items, types] = await Promise.all([api.getItems('user', page), api.getItemTypes('user', page)]);
    assert.deepEqual(ids(items), ['9', '14', '1', '2']);
    assert.deepEqual(plain(types.Items), [{Name: 'Movie'}, {Name: 'Series'}, {Name: 'BoxSet'}]);
    const own = state.calls.find(call => call.SearchTerm);
    assert.equal(own.userId, undefined, 'the server\'s own search is sent as Emby wrote it');
    assert.equal(own.SortBy, 'SortName');
    // A tab asks for one kind and tells Emby not to ask for the kinds again; that is no filter.
    state.calls.length = 0;
    const tab = await api.getItems('user', {...page, IncludeItemTypes: 'Series', IncludeSearchTypes: false});
    assert.deepEqual(ids(tab), ['1']);
    assert.equal(state.calls.length, 2, 'the titles found and the server\'s search, nothing to check first');
    assert.ok(state.calls.every(call => call.EnableImages === undefined));
});

test('the side menu\'s completion list keeps the server\'s own answers', async () => {
    const loaded = load(), fake = server(), listeners = [];
    loaded.context.document = {addEventListener: (type, listener, capture) => listeners.push({type, listener, capture})};
    const search = new loaded.LibrarySearch({connectionManager: fake.manager, events: fake.events, storage: fake.storage, fetch: fake.fetch, now: () => fake.state.now, poll: 0});
    await search.ready;
    await search.sync();
    assert.deepEqual(listeners.map(entry => [entry.type, entry.capture]), [['input', true]]);
    // Emby gives the box a getItems of its own that calls the ApiClient.
    const box = {classList: {contains: name => name === 'txtNavDrawerSearch'}, value: 'juren',
        getItems(query) { return fake.api.getItems('user', {SearchTerm: this.value, Recursive: true, EnableUserData: false, ...query, Limit: 30}); }};
    listeners[0].listener({target: box});
    listeners[0].listener({target: box});
    fake.state.calls.length = 0;
    assert.deepEqual(ids(await box.getItems({})), []);
    assert.equal(fake.state.calls.length, 1);
    box.value = '巨人';
    assert.deepEqual(ids(await box.getItems({})), ['9', '14'], 'titles that start with it, as before');
    // The same search from the search page is still answered with the titles found.
    assert.deepEqual(ids(await fake.api.getItems('user', {SearchTerm: 'juren', Recursive: true, Limit: 30})), ['9', '14', '1', '2']);
    // Other fields that are typed into are left alone.
    const other = {classList: {contains: () => false}, getItems() {}};
    const before = other.getItems;
    listeners[0].listener({target: other});
    assert.equal(other.getItems, before);
});

test('titles that only sound alike or were typed in pinyin come after the server\'s own results', async () => {
    const works = [...WORKS, {Id: '30', Type: 'Episode', Name: '巨人来袭'}, {Id: '31', Type: 'Episode', Name: '巨人之战'}, {Id: '40', Type: 'Movie', Name: '剧人'}];
    const {api, state} = await started(works);
    const top = {SearchTerm: '巨人', Recursive: true, Limit: 16};
    // As typed (9, 14, 1, 2), the server's episodes (30, 31), then 剧人, which is read the same.
    assert.deepEqual(ids(await api.getItems('user', {...top})), ['9', '14', '1', '2', '30', '31', '40']);
    assert.deepEqual(ids(await api.getItems('user', {...top, Limit: 5})), ['9', '14', '1', '2', '30']);
    assert.deepEqual(ids(await api.getItems('user', {...top, Limit: 5, StartIndex: 5})), ['31', '40']);
    assert.deepEqual(ids(await api.getItems('user', {...top, Limit: 2, StartIndex: 4})), ['30', '31']);
    assert.deepEqual(ids(await api.getItems('user', {...top, Limit: 2, StartIndex: 6})), ['40']);
    // While the server has more results than the page holds, they wait.
    assert.deepEqual(ids(await api.getItems('user', {...top, Limit: 3})), ['9', '14', '1']);
    const many = await started([...works, ...Array.from({length: 8}, (_, at) => ({Id: String(50 + at), Type: 'Episode', Name: '巨人第' + at + '集'}))]);
    assert.deepEqual(ids(await many.api.getItems('user', {...top, Limit: 8})), ['9', '14', '1', '2', '30', '31', '50', '51']);
    assert.deepEqual(ids(await many.api.getItems('user', {...top, Limit: 8, StartIndex: 8})), ['52', '53', '54', '55', '56', '57', '40']);
    // Pinyin with nothing typed that way on the server: the titles found are all there is.
    assert.deepEqual(ids(await api.getItems('user', {...top, SearchTerm: 'juren'})), ['9', '40', '14', '1', '2']);
    assert.ok(state.calls.length > 0);
    // Words apart, each as typed, count as typed.
    assert.deepEqual(ids(await api.getItems('user', {...top, SearchTerm: '剧场 巨人'})), ['2']);
});

test('requests the list has nothing to add to reach the server untouched', async () => {
    const {search, api, state, events} = await started();
    const untouched = async (options, user = 'user') => {
        state.calls.length = 0;
        const result = await api.getItems(user, options);
        assert.equal(state.calls.length, 1);
        assert.deepEqual(state.calls[0], options);
        return result;
    };
    await untouched({SearchTerm: '没有这部', Recursive: true, Limit: 16});
    await untouched({ParentId: 'movies', Recursive: true, Limit: 50});
    await untouched({SearchTerm: '巨人', Limit: 16}, 'user');
    await untouched({SearchTerm: '巨人', Recursive: true, Ids: '1'});
    await untouched({SearchTerm: '巨人', Recursive: true, IncludeItemTypes: 'Episode,Audio'});
    await untouched({SearchTerm: '巨人', Recursive: true, Limit: 0, EnableTotalRecordCount: true});
    await untouched({SearchTerm: '巨人', Recursive: true}, 'another-user');
    // Signing out drops the list from memory and from the device.
    events.handlers.localusersignedout();
    assert.equal(search.state().titles, null);
    await new Promise(resolve => setImmediate(resolve));
    await untouched({SearchTerm: '巨人', Recursive: true, Limit: 16});

    const off = await started(WORKS, {localSearch: false});
    assert.equal(off.search.state().titles, null);
    assert.equal(off.state.fetches.length, 0, 'switched off, the list is never read');
    off.state.calls.length = 0;
    assert.deepEqual(ids(await off.api.getItems('user', {SearchTerm: '巨人', Recursive: true})), ['9', '14']);

    // Switching it off while signed in drops the list from memory and from the device.
    const live = await started();
    assert.ok(live.records.has('server|user'));
    live.context.jmpInfo.settings.main.localSearch = false;
    live.search.watch();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(live.search.state().titles, null);
    assert.equal(live.records.size, 0);
    assert.deepEqual(ids(await live.api.getItems('user', {SearchTerm: '巨人', Recursive: true})), ['9', '14']);
    // Switched back on, it is read again.
    live.context.jmpInfo.settings.main.localSearch = true;
    live.search.watch();
    await live.search.ready;
    await live.search.sync();
    assert.equal(live.search.state().titles, WORKS.length);
});

test('signing out removes the stored list', async () => {
    const {records, events} = await started();
    assert.ok(records.has('server|user'));
    events.handlers.localusersignedout();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(records.size, 0);
});

test('a title the server no longer has leaves the list; a filter only hides it', async () => {
    const {search, api, state, records} = await started();
    const top = {SearchTerm: '巨人', Recursive: true, Limit: 16};
    state.works = state.works.filter(work => work.Id !== '14');
    assert.deepEqual(ids(await api.getItems('user', {...top})), ['9', '1', '2']);
    assert.equal(search.state().titles, WORKS.length - 1);
    assert.deepEqual(ids(await api.getItems('user', {...top})), ['9', '1', '2']);

    // Inside one library the server decides which of the titles belong to it.
    state.calls.length = 0;
    assert.deepEqual(ids(await api.getItems('user', {...top, ParentId: 'tv'})), ['1']);
    assert.ok(state.calls.some(call => call.Ids === '9,1,2' && call.ParentId === 'tv' && call.Fields === ''), 'checked with a light request');
    assert.deepEqual(ids(await api.getItems('user', {...top, ParentId: 'movies'})), ['9', '2']);
    assert.deepEqual(ids(await api.getItems('user', {...top, ParentId: 'empty'})), []);
    assert.equal(search.state().titles, WORKS.length - 1, 'filtered out is not gone');
    assert.deepEqual(ids(await api.getItems('user', {...top})), ['9', '1', '2']);
});

test('the results page gets a row for each kind of title found', async () => {
    const {api, state} = await started();
    const top = {SearchTerm: 'juren', Recursive: true, Limit: 16, GroupProgramsBySeries: true};
    // Emby asks for the best results and the kinds with the same options object.
    const [items, types] = await Promise.all([api.getItems('user', top), api.getItemTypes('user', top)]);
    assert.deepEqual(ids(items), ['9', '14', '1', '2']);
    assert.deepEqual(plain(types.Items), [{Name: 'Movie'}, {Name: 'Series'}, {Name: 'BoxSet'}]);
    // Kinds the server found stay, in its order, after the ones added.
    const mixed = await started([...WORKS, {Id: '30', Type: 'Episode', Name: '巨人来袭'}]);
    const kinds = plain((await mixed.api.getItemTypes('user', {SearchTerm: '巨人', Recursive: true})).Items).map(type => type.Name);
    assert.deepEqual(kinds, ['Series', 'Movie', 'BoxSet', 'Episode']);
    // In a library, only the kinds that are in it.
    assert.deepEqual(plain((await api.getItemTypes('user', {SearchTerm: 'juren', Recursive: true, ParentId: 'tv'})).Items), [{Name: 'Series'}]);
    assert.deepEqual(plain((await api.getItemTypes('user', {SearchTerm: 'meiyou', Recursive: true})).Items), []);
    assert.ok(state.typeCalls >= 3);
});

test('when a request for the titles found fails, the server\'s own answer is used', async () => {
    const {api, state} = await started();
    const getItems = api.tigerestSearchItems;
    api.tigerestSearchItems = null;
    let calls = 0;
    // Only the request by ids fails.
    const flaky = {...api, getItems(user, options) { calls++; return options.Ids ? Promise.reject(new Error('refused')) : getItems.call(api, user, options); }};
    const loaded = load(), fake = server();
    const manager = {currentApiClient: () => flaky};
    const search = new loaded.LibrarySearch({connectionManager: manager, events: fake.events, storage: fake.storage, fetch: fake.fetch, now: () => state.now, poll: 0});
    await search.ready;
    await search.sync();
    const result = await flaky.getItems('user', {SearchTerm: '巨人', Recursive: true, Limit: 16});
    assert.deepEqual(ids(result), ['9', '14']);
    assert.ok(calls >= 2);
});

test('Emby loads the search as one of the client\'s plugins', () => {
    const registrations = new Map();
    const context = {console: {info() {}, warn() {}}, location: {origin: 'http://other.invalid', protocol: 'http:', pathname: '/'}, jmpInfo: {version: 'test'},
        NativeShell: {AppHost: {}}, setInterval: () => 1, clearInterval() {}, setTimeout: () => 1, clearTimeout() {}};
    context.window = context;
    context.globalThis = context;
    vm.runInNewContext(source('embycompat.js'), context);
    assert.ok(context.appStartInfo.plugins.includes('tigerest/search.js'));
    // embycompat.js registers its modules the moment Emby's loader defines `define`.
    context.define = (id, dependencies, factory) => registrations.set(id, {dependencies, factory});
    const made = [];
    context._librarySearchPlugin = class { constructor(options) { made.push(options); } };
    const module = registrations.get('tigerest/search.js');
    assert.ok(module, 'registered with the AMD loader');
    assert.deepEqual(plain(module.dependencies), ['connectionManager', 'events']);
    const manager = {}, events = {};
    const Plugin = module.factory({default: manager}, {default: events});
    new Plugin();
    assert.equal(made[0].connectionManager, manager);
    assert.equal(made[0].events, events);
});

test('every client that runs the shared page scripts loads the tables before the search, and both before embycompat.js', () => {
    const root = path.join(__dirname, '..');
    const desktop = fs.readFileSync(path.join(root, 'src/system/SystemComponent.cpp'), 'utf8').match(/extension\/(\w+)\.js/g).map(name => name.slice(10, -3));
    const android = JSON.parse('[' + /val nativeFiles = listOf\(([^)]*)\)/.exec(fs.readFileSync(path.join(root, 'android/app/src/main/java/top/tigerest/theater/WebHost.kt'), 'utf8'))[1] + ']')
        .map(name => name.replace(/\.js$/, ''));
    const apple = /SCRIPTS = '([^']+)'/.exec(fs.readFileSync(path.join(root, 'apple/tools/sync_resources.py'), 'utf8'))[1].split(' ');
    for (const [client, list] of Object.entries({desktop, android, apple})) {
        const data = list.indexOf('librarySearchData'), search = list.indexOf('librarySearch'), compat = list.indexOf('embycompat');
        assert.ok(data >= 0 && data < search && search < compat, client);
    }
    // The setting is shown where the search runs.
    const settings = JSON.parse(fs.readFileSync(path.join(root, 'resources/settings/settings_description.json'), 'utf8'));
    const entry = settings.find(section => section.section === 'main').values.find(value => value.value === 'localSearch');
    assert.equal(entry.default, true);
    assert.ok(entry.display_name && entry.help && !entry.hidden && !entry.platforms);
    assert.match(fs.readFileSync(path.join(root, 'android/app/src/main/java/top/tigerest/theater/SettingsStore.kt'), 'utf8'), /"main" to setOf\([^)]*"localSearch"/);
    assert.match(fs.readFileSync(path.join(root, 'apple/App/SettingsStore.swift'), 'utf8'), /"main": \[[^\]]*"localSearch"/);
});
