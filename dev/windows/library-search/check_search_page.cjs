// Types searches into Emby's own search page, in the real client, against the
// local test Emby (see README.md), and checks what the page shows.
//
//   . ./dev/windows/Enter-TestEnvironment.ps1
//   node dev/windows/library-search/check_search_page.cjs "build/output/Tigerest Theater.exe" --webengine <session.json>
//   node dev/windows/library-search/check_search_page.cjs "build/output/Tigerest Theater.exe" --webengine <session.json> --setting=off
//   node dev/windows/library-search/check_search_page.cjs "build/output/Tigerest Theater.exe" --webengine <session.json> --page=tv
//
// The page is the one the side menu's search button opens (a wall of posters
// with a tab for each kind of item). --page=tv checks the page Emby uses in its
// TV layout instead (rows of cards).
const assert = require('node:assert/strict');
const withClient = require('./emby_client.cjs');

const off = process.argv.includes('--setting=off'), tv = process.argv.includes('--page=tv');
// Titles the results have to start with; the library is the one make_media.py writes.
// Emby alone finds only 进击, 長安 (one script) and the Latin titles.
const ON = [
    ['巨人', ['进击的巨人', '进击的巨人 剧场版 前篇']],
    ['jjdjr', ['进击的巨人', '进击的巨人 剧场版 前篇']],
    ['jinji', ['进击的巨人', '进击的巨人 剧场版 前篇']],
    ['changan', ['长安三万里', '長安十二時辰']],
    ['長安', ['长安三万里', '長安十二時辰']],
    ['qianlong', ['乾隆王朝']],
    ['yunxi', ['芸汐传']],
    ['shiershichen', ['長安十二時辰']],
    ['pokemon', ['Pokémon: The First Movie']],
    ['piece', ['航海王', '航海王：红发歌姬']],
    ['a计划', ['Ａ計劃']],
    ['进击', ['进击的巨人', '进击的巨人 剧场版 前篇']],
    // Characters that only sound like the title's.
    ['鲁鲁修', ['反叛的鲁路修']],
    ['长按', ['长安三万里', '長安十二時辰']],
    ['没有这部片', []],
];
const OFF = [['巨人', []], ['jjdjr', []], ['鲁鲁修', []], ['进击', ['进击的巨人']], ['长安', ['长安三万里']]];

withClient(async ({evaluate, until, delay, SEARCH}) => {
    await until(`/home/.test(location.hash)&&!!document.querySelector('.skinHeader')`, 'home page');
    if (off) {
        await delay(4000);
        assert.equal(await evaluate(`${SEARCH}.state().titles`), null);
        assert.equal(await evaluate(`performance.getEntriesByType('resource').filter(e=>/IncludeItemTypes=Movie%2CSeries%2CBoxSet%2CVideo/.test(e.name)).length`), 0,
            'switched off, the title list is never requested');
    } else {
        console.log('title list:', await until(`(()=>{const s=${SEARCH}.state();return s.titles?JSON.stringify(s):null})()`, 'title list downloaded'));
    }
    const requests = () => evaluate(`JSON.stringify(performance.getEntriesByType('resource').map(e=>new URL(e.name)).filter(u=>/\\/Items$/.test(u.pathname)&&(u.searchParams.has('SearchTerm')||u.searchParams.has('Ids')))
        .map(u=>u.searchParams.has('Ids')?'ids':'search limit '+u.searchParams.get('Limit')))`).then(JSON.parse);

    // Emby heads its open side menu with a search box. The client shows the menu's Search
    // entry instead, open or collapsed; the box is on the search page.
    let entry = false;
    if (!tv) {
        await until(`!!document.querySelector('.mainDrawer .drawer-search')`, 'side menu');
        const menu = JSON.parse(await evaluate(`JSON.stringify((()=>{const drawer=document.querySelector('.mainDrawer'),was=drawer.classList.contains('mainDrawer-mini');
            const shown=selector=>{const e=document.querySelector(selector);return !!e&&getComputedStyle(e).display!=='none'};
            const read=()=>({box:shown('.navDrawerSearchForm'),entry:shown('.mainDrawer .drawer-search')});
            drawer.classList.remove('mainDrawer-mini');const open=read();
            drawer.classList.add('mainDrawer-mini');const mini=read();
            drawer.classList.toggle('mainDrawer-mini',was);
            return {docked:drawer.classList.contains('drawer-docked'),collapsed:was,box:!!document.querySelector('.navDrawerSearchForm'),
                wide:matchMedia('(pointer: fine) and (min-width: 50em)').matches,open,mini}})())`));
        console.log('side menu:', JSON.stringify(menu));
        assert.equal(menu.open.box, false, 'no search box in the open side menu');
        assert.equal(menu.mini.box, false, 'no search box in the collapsed side menu');
        if (menu.docked && menu.wide) {
            assert.equal(menu.open.entry, true, 'the open side menu has its Search entry');
            assert.equal(menu.mini.entry, true, 'the collapsed side menu has its Search entry');
            entry = true;
        }
    }

    // The box is still in the page, hidden. Whatever it completes stays Emby's own:
    // its list keeps the server's answers.
    if (!off && !tv && await evaluate(`!!document.querySelector('.txtNavDrawerSearch')`)) {
        let asked = [];
        for (const term of ['jjdjr', 'jinji']) {
            await evaluate(`performance.clearResourceTimings();(()=>{const input=document.querySelector('.txtNavDrawerSearch');input.focus();input.value=${JSON.stringify(term)};
                input.dispatchEvent(new Event('input',{bubbles:true}));})();true`);
            for (let i = 0; i < 60 && !asked.length; i++) { await delay(100); asked = await requests(); }
            await delay(800);
            asked = await requests();
            await evaluate(`(()=>{const input=document.querySelector('.txtNavDrawerSearch');if(input.closeSelectionDialog)input.closeSelectionDialog();input.value='';})();true`);
            if (asked.length) break;
        }
        if (asked.length) {
            assert.deepEqual(asked, ['search limit 30'], 'the completion list asks the server only');
            console.log('hidden side menu box: its completion list asked the server alone');
        } else console.log('hidden side menu box: the completion list did not open in this window; not checked');
    }

    // The Search entry opens the search page, with the box on it.
    if (entry) {
        await evaluate(`document.querySelector('.mainDrawer .drawer-search').click();true`);
        await until(`/list\\/list\\.html\\?type=search/.test(location.hash)`, 'the Search entry opens the search page');
        console.log('side menu: the Search entry opened', await evaluate('location.hash'));
    } else await evaluate(`location.hash=${JSON.stringify(tv ? '#!/search' : '#!/list/list.html?type=search')};true`);
    await until(`!!document.querySelector('.view:not(.hide) .searchfields-txtSearch')`, 'search field');
    await delay(1500);
    // The page's own box is there to type into, with the side menu open as well as collapsed.
    if (!tv) {
        const box = JSON.parse(await evaluate(`JSON.stringify((()=>{const drawer=document.querySelector('.mainDrawer'),was=drawer.classList.contains('mainDrawer-mini');
            const read=()=>{const input=document.querySelector('.view:not(.hide) .searchfields-txtSearch'),r=input.getBoundingClientRect();return r.width>100&&r.height>10&&getComputedStyle(input.closest('.searchInputContainer')).display!=='none'};
            drawer.classList.remove('mainDrawer-mini');const open=read();
            drawer.classList.add('mainDrawer-mini');const mini=read();
            drawer.classList.toggle('mainDrawer-mini',was);
            return {open,mini,focused:document.activeElement===document.querySelector('.view:not(.hide) .searchfields-txtSearch')}})())`));
        console.log('search page box:', JSON.stringify(box));
        assert.equal(box.open, true, 'the search page shows its box with the side menu open');
        assert.equal(box.mini, true, 'the search page shows its box with the side menu collapsed');
    }
    const shown = () => evaluate(tv
        ? `JSON.stringify((()=>{const rows=Array.from(document.querySelectorAll('.view:not(.hide) .verticalSection')).filter(s=>!s.classList.contains('hide')&&s.offsetParent&&!s.classList.contains('searchSuggestions'))
            .map(s=>({title:((s.querySelector('.sectionTitle')||{}).textContent||'').trim(),items:Array.from(s.querySelectorAll('.card,.listItem')).map(c=>(c.querySelector('.cardText,.listItemBodyText')||c).textContent.trim()),
                text:s.querySelector('.card,.listItem')?'':s.textContent.trim()})).filter(s=>s.items.length||s.text);
            return {items:rows[0]?rows[0].items:[],text:rows.length===1&&!rows[0].items.length?rows[0].text:'',tabs:rows.map(r=>r.title)}})())`
        // The list page puts its "nothing found" message inside the items container.
        : `JSON.stringify((()=>{const lists=Array.from(document.querySelectorAll('.view:not(.hide) .itemsContainer:not(.suggestionsItemsContainer)'));
            const cards=lists.flatMap(list=>Array.from(list.querySelectorAll('.card,.listItem')));
            return {items:cards.map(c=>(c.querySelector('.cardText,.listItemBodyText')||c).textContent.trim()),text:cards.length?'':lists.map(list=>list.textContent.trim()).filter(Boolean).join(' '),
                tabs:Array.from(document.querySelectorAll('.view:not(.hide) .emby-search-tab-button')).map(b=>b.textContent.trim())}})())`).then(JSON.parse);
    for (const [term, expected] of off ? OFF : ON) {
        await evaluate(`(()=>{const input=document.querySelector('.view:not(.hide) .searchfields-txtSearch');input.value=${JSON.stringify(term)};
            input.dispatchEvent(new CustomEvent('input',{bubbles:true}));})();true`);
        // The page of a hidden test window takes a few seconds over its first search.
        let page = {items: [], text: '', tabs: []}, matched = false;
        for (let i = 0; i < 300 && !matched; i++) {
            await delay(100);
            page = await shown();
            matched = expected.length ? expected.every((name, at) => page.items[at] === name) : !page.items.length && !!page.text;
        }
        console.log('== ' + term + (page.tabs.length ? '   [' + page.tabs.join(' | ') + ']' : ''));
        console.log('   ' + (page.items.length ? page.items.slice(0, 8).join(' | ') : page.text));
        assert.ok(matched, term + ': expected ' + (expected.length ? expected.join(', ') + ' first' : 'the page to say nothing was found'));
    }
    console.log((tv ? 'TV-layout search page' : 'search page') + ': all ' + (off ? OFF : ON).length + ' searches as expected' + (off ? ' with the setting off' : ''));
}, {settings: off ? {main: {localSearch: false}} : {}}).catch(error => { console.error(error); process.exitCode = 1; });
