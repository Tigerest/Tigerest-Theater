// The library search on the phone: the debug app signs in to the throwaway
// local Emby of dev/windows/library-search/README.md (reached through
// `adb reverse tcp:8096`) and types searches into Emby's own search page.
//
//   ADB=<adb.exe> ANDROID_SERIAL=<serial> node android/tests/check_library_search.cjs <session.json>
//
// Never point this at a real server: it signs the debug app in and out.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const {connect, run, delay} = require('./cdp.cjs');

const EMBY = 'http://127.0.0.1:8096', SEARCH = 'window.TigerestLibrarySearch.instance', APP = 'top.tigerest.theater.debug';
// Titles the results have to start with; the library is the one make_media.py writes.
const ON = [
    ['巨人', ['进击的巨人', '进击的巨人 剧场版 前篇']],
    ['jjdjr', ['进击的巨人', '进击的巨人 剧场版 前篇']],
    ['changan', ['长安三万里', '長安十二時辰']],
    ['長安', ['长安三万里', '長安十二時辰']],
    ['shiershichen', ['長安十二時辰']],
    ['piece', ['航海王', '航海王：红发歌姬']],
    ['鲁鲁修', ['反叛的鲁路修']],
    // What a Pinyin keyboard hands over before the letters are committed.
    ['j j d j r', ['进击的巨人', '进击的巨人 剧场版 前篇']],
    ['没有这部片', []],
];
const OFF = [['巨人', []], ['jjdjr', []], ['进击', ['进击的巨人']]];

(async () => {
    const file = process.argv[2];
    assert.ok(file && fs.existsSync(file), 'usage: node check_library_search.cjs <session.json>');
    const session = JSON.parse(fs.readFileSync(file, 'utf8'));
    let c;
    run('reverse', 'tcp:8096', 'tcp:8096');
    try {
        run('shell', 'am', 'force-stop', APP);
        run('shell', 'am', 'start', '-n', APP + '/top.tigerest.theater.MainActivity', '--es', 'url', EMBY + '/web/index.html');
        c = await connect();
        const {call, evaluate} = c;
        const until = async (expression, label, tries = 600) => {
            for (let i = 0; i < tries; i++) {
                const value = await evaluate(expression).catch(() => null);
                if (value) return value;
                await delay(100);
            }
            throw new Error('timed out: ' + label + ' (page at ' + await evaluate('location.href').catch(() => '?') + ')');
        };
        await until(`document.readyState==="complete"&&!!window.api`, 'page');
        await evaluate(`api.settings.setValue('main','onboardingTour','off');api.settings.setValue('main','localSearch',true);true`);
        console.log('client:', await evaluate(`JSON.stringify({version:window.jmpInfo&&window.jmpInfo.version,android:!!(window.api.system&&window.api.system.isAndroid),width:innerWidth})`));
        const signedIn = `!!(window.TigerestLibrarySearch&&${SEARCH}&&${SEARCH}.connectionManager.currentApiClient()&&${SEARCH}.connectionManager.currentApiClient().getCurrentUserId())`;
        await until(`!!(window.TigerestLibrarySearch&&${SEARCH})&&(/login|startup\\/manuallogin|selectserver/.test(location.hash)||${signedIn})`, 'login page');
        if (!await evaluate(signedIn)) {
            await evaluate(`${SEARCH}.connectionManager.getApiClient(${JSON.stringify(session.serverId)})
                .authenticateUserByName(${JSON.stringify(session.name)},${JSON.stringify(session.password)}).then(()=>true)`);
            await evaluate(`(()=>{const saved=JSON.parse(localStorage.getItem('servercredentials3')||'{}');
                for(const server of saved.Servers||[]){delete server.RemoteAddress;delete server.LocalAddress;server.ManualAddress=${JSON.stringify(EMBY)};server.LastConnectionMode=2;}
                localStorage.setItem('servercredentials3',JSON.stringify(saved));})();true`);
            await call('Page.navigate', {url: EMBY + '/web/index.html'});
            await until(signedIn, 'signed in');
        }
        console.log('title list:', await until(`(()=>{const s=${SEARCH}.state();return s.titles?JSON.stringify(s):null})()`, 'title list downloaded'));

        const shown = () => evaluate(`JSON.stringify((()=>{const lists=Array.from(document.querySelectorAll('.view:not(.hide) .itemsContainer:not(.suggestionsItemsContainer)'));
            const cards=lists.flatMap(list=>Array.from(list.querySelectorAll('.card,.listItem')));
            return {items:cards.map(c=>(c.querySelector('.cardText,.listItemBodyText')||c).textContent.trim()),text:cards.length?'':lists.map(list=>list.textContent.trim()).filter(Boolean).join(' ')}})())`).then(JSON.parse);
        const search = async (list, label) => {
            await evaluate(`location.hash='#!/list/list.html?type=search';true`);
            await until(`!!document.querySelector('.view:not(.hide) .searchfields-txtSearch')`, 'search field');
            await delay(1500);
            console.log('search page:', await evaluate(`JSON.stringify((()=>{const input=document.querySelector('.view:not(.hide) .searchfields-txtSearch'),r=input.getBoundingClientRect();
                return {hash:location.hash,box:r.width>100&&r.height>10,drawerBox:(()=>{const e=document.querySelector('.navDrawerSearchForm');return !!e&&getComputedStyle(e).display!=='none'})()}})())`));
            for (const [term, expected] of list) {
                await evaluate(`(()=>{const input=document.querySelector('.view:not(.hide) .searchfields-txtSearch');input.value=${JSON.stringify(term)};
                    input.dispatchEvent(new CustomEvent('input',{bubbles:true}));})();true`);
                let page = {items: [], text: ''}, matched = false;
                for (let i = 0; i < 300 && !matched; i++) {
                    await delay(100);
                    page = await shown();
                    matched = expected.length ? expected.every((name, at) => page.items[at] === name) : !page.items.length && !!page.text;
                }
                console.log('== ' + term + '\n   ' + (page.items.length ? page.items.slice(0, 6).join(' | ') : page.text));
                assert.ok(matched, label + ' ' + term + ': expected ' + (expected.length ? expected.join(', ') + ' first' : 'the page to say nothing was found'));
            }
        };
        await search(ON, 'on:');
        console.log('phone: all ' + ON.length + ' searches as expected');

        // Switched off: Emby's own answers, and the stored list is gone.
        await evaluate(`api.settings.setValue('main','localSearch',false);true`);
        await until(`!${SEARCH}.state().titles`, 'title list dropped when switched off');
        await search(OFF, 'off:');
        console.log('phone: switched off, the ' + OFF.length + ' searches are the server\'s own');
        await evaluate(`api.settings.setValue('main','localSearch',true);true`);
        console.log('title list again:', await until(`(()=>{const s=${SEARCH}.state();return s.titles?JSON.stringify(s):null})()`, 'title list downloaded again'));

        // Signing out removes the list from the phone.
        const stored = () => evaluate(`new Promise(resolve=>{const open=indexedDB.open('tigerest-library-search');open.onerror=()=>resolve(-1);
            open.onsuccess=()=>{const db=open.result;if(!db.objectStoreNames.contains('titles')){db.close();resolve(0);return;}
                const count=db.transaction('titles').objectStore('titles').count();count.onsuccess=()=>{db.close();resolve(count.result)};count.onerror=()=>{db.close();resolve(-1)};}})`);
        assert.equal(await stored(), 1, 'one stored title list while signed in');
        await evaluate(`${SEARCH}.connectionManager.logout().then(()=>true)`);
        for (let i = 0; i < 100 && await stored() !== 0; i++) await delay(100);
        assert.equal(await stored(), 0, 'signing out removes the stored title list');
        console.log('phone: signed out, nothing stored');
    } finally {
        c?.close();
        try { run('reverse', '--remove', 'tcp:8096'); } catch {}
        try { run('forward', '--remove', 'tcp:9223'); } catch {}
    }
})().catch(error => { console.error(error); process.exitCode = 1; });
