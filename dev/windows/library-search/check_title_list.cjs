// The stored title list through its life, in the real client against the local
// test Emby (see README.md): first download, a reload, a title renamed, added and
// deleted on the server, a search inside one library, later pages, signing out.
//
//   . ./dev/windows/Enter-TestEnvironment.ps1
//   node dev/windows/library-search/check_title_list.cjs "build/output/Tigerest Theater.exe" --webengine <session.json> <media folder>
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const withClient = require('./emby_client.cjs');

const media = process.argv[5];
assert.ok(media && fs.existsSync(path.join(media, 'Movies')), 'the media folder make_media.py wrote is the fourth argument');

withClient(async ({call, evaluate, until, open, delay, session, EMBY, SEARCH}) => {
    const admin = async (method, route, body) => {
        const response = await fetch(EMBY + '/emby' + route, {method, headers: {'X-Emby-Token': session.token, 'Content-Type': 'application/json'},
            body: body ? JSON.stringify(body) : undefined});
        assert.ok(response.ok, method + ' ' + route + ' -> ' + response.status);
        const text = await response.text();
        return /^[{[]/.test(text) ? JSON.parse(text) : text;
    };
    const scan = async () => {
        await admin('POST', '/Library/Refresh');
        // Only the scan itself: other scheduled tasks of the server may run for minutes.
        for (let i = 0; i < 300; i++) {
            await delay(1000);
            if (i > 1 && (await admin('GET', '/ScheduledTasks')).filter(task => task.Key === 'RefreshLibrary').every(task => task.State === 'Idle')) return;
        }
        throw new Error('the library scan did not finish');
    };
    const titles = () => evaluate(`${SEARCH}.state().titles`);
    const stored = () => evaluate(`new Promise(resolve=>{const open=indexedDB.open('tigerest-library-search',1);
        open.onupgradeneeded=()=>open.result.createObjectStore('titles');
        open.onsuccess=()=>{const all=open.result.transaction('titles').objectStore('titles').getAll();all.onsuccess=()=>resolve(JSON.stringify(all.result.map(r=>r.ids.length)))}})`).then(JSON.parse);
    const find = options => evaluate(`(async()=>{const api=${SEARCH}.connectionManager.currentApiClient();
        const r=await api.getItems(api.getCurrentUserId(),${JSON.stringify({Recursive: true, Limit: 16, ...options})});return JSON.stringify(r.Items.map(i=>i.Name))})()`).then(JSON.parse);
    const listRequests = () => evaluate(`JSON.stringify(performance.getEntriesByType('resource').map(e=>new URL(e.name)).filter(u=>/\\/Items$/.test(u.pathname)&&u.searchParams.get('IncludeItemTypes')==='Movie,Series,BoxSet,Video')
        .map(u=>u.searchParams.has('MinDateLastSaved')?'changes':u.searchParams.get('Limit')==='0'?'count':'page'))`).then(JSON.parse);

    await until(`${SEARCH}.state().titles>0`, 'first download');
    const count = await titles();
    assert.deepEqual(await stored(), [count]);
    console.log('1. first download:', count, 'titles, stored on the device');

    await open();
    await until(`${SEARCH}.state().titles>0`, 'stored list read', 30);
    assert.deepEqual(await listRequests(), [], 'usable from the stored list before any request for it');
    // Five seconds after the start: the changes, then the count.
    await until(`performance.getEntriesByType('resource').some(e=>/IncludeItemTypes=Movie%2CSeries%2CBoxSet%2CVideo/.test(e.name)&&/[?&]Limit=0(&|$)/.test(e.name))`, 'check for changes', 200);
    await delay(500);
    assert.deepEqual(await listRequests(), ['changes', 'count']);
    console.log('2. after a reload: read from the device, then one request for changes and one for the count');

    // A rename and a new title on the server reach the list with the next check.
    const movie = (await admin('GET', `/Users/${session.userId}/Items?SearchTerm=${encodeURIComponent('霸王别姬')}&Recursive=true&IncludeItemTypes=Movie`)).Items[0];
    const edition = String(10 + Math.floor(Math.random() * 89));
    await admin('POST', `/Items/${movie.Id}`, {...await admin('GET', `/Users/${session.userId}/Items/${movie.Id}`), Name: `霸王别姬 第${edition}版`, LockedFields: ['Name']});
    const folder = path.join(media, 'Movies', '99999 新来的片子 (2026)');
    fs.mkdirSync(folder, {recursive: true});
    fs.writeFileSync(path.join(folder, '新来的片子 (2026).strm'), 'http://127.0.0.1:9/none.mkv');
    fs.writeFileSync(path.join(folder, '新来的片子 (2026).nfo'), '<?xml version="1.0" encoding="utf-8"?><movie><title>新来的片子</title><year>2026</year></movie>');
    await scan();
    assert.deepEqual(await find({SearchTerm: 'xinlaide'}), []);
    assert.deepEqual(await find({SearchTerm: `di${edition}ban`}), []);
    await evaluate('performance.clearResourceTimings();true');
    assert.equal(await evaluate(`${SEARCH}.sync(true)`), true);
    await delay(300);
    assert.deepEqual(await listRequests(), ['changes', 'count']);
    assert.equal(await titles(), count + 1);
    assert.deepEqual(await find({SearchTerm: 'xinlaide'}), ['新来的片子']);
    assert.deepEqual(await find({SearchTerm: `di${edition}ban`}), [`霸王别姬 第${edition}版`]);
    assert.deepEqual(await stored(), [count + 1]);
    console.log('3. a renamed and an added title: found after one check, no full download');

    // A title deleted on the server leaves the list when a search meets it.
    fs.rmSync(folder, {recursive: true, force: true});
    await scan();
    assert.deepEqual(await find({SearchTerm: 'xinlaide'}), []);
    assert.equal(await titles(), count);
    console.log('4. a deleted title: gone from the results and from the list');

    const libraries = (await admin('GET', `/Users/${session.userId}/Views`)).Items;
    const movies = libraries.find(view => view.CollectionType === 'movies').Id, shows = libraries.find(view => view.CollectionType === 'tvshows').Id;
    assert.deepEqual(await find({SearchTerm: '巨人'}), ['进击的巨人', '进击的巨人 剧场版 前篇']);
    assert.deepEqual(await find({SearchTerm: '巨人', ParentId: movies}), ['进击的巨人 剧场版 前篇']);
    assert.deepEqual(await find({SearchTerm: '巨人', ParentId: shows}), ['进击的巨人']);
    console.log('5. inside one library: only the titles of that library');

    const pages = [];
    for (const start of [0, 5, 10]) pages.push(...await find({SearchTerm: 'de', IncludeItemTypes: 'Movie', Limit: 5, StartIndex: start}));
    assert.deepEqual(pages, await find({SearchTerm: 'de', IncludeItemTypes: 'Movie', Limit: 15}));
    assert.equal(new Set(pages).size, 15);
    assert.deepEqual(await find({SearchTerm: '进击', Limit: 2, StartIndex: 2}), ['进击的巨人 S01E01', '进击的巨人 S01E02']);
    console.log('6. later pages: the same order as one large page; the server\'s own results follow the titles found');

    await evaluate(`${SEARCH}.connectionManager.logout().then(()=>true,()=>true)`);
    await delay(1500);
    assert.deepEqual(await stored(), []);
    console.log('7. signed out: nothing left on the device');
    console.log('title list: all checks passed');
}).catch(error => { console.error(error); process.exitCode = 1; });
