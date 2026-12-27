// Emby's own windows and menus with the client's look (native/webAppearance.js): they stand on a solid ground over
// a native page, move as the client's windows do, and Emby still hears the end of the closing move it waits for.
// The markup and the animations of the stand-in are those of Emby 4.9's dialoghelper.
const assert = require('node:assert/strict'), path = require('node:path');
const withBrowser = require('./community_browser.cjs');
const fades = ['slidedownfade', 'slideupfade', 'slideup', 'slidedown', 'scaleup2', 'scaledown', 'toast-fade-in', 'toast-slide', 'toast-fade-out'];
const page = `<!doctype html><meta charset="utf-8"><style>
    body { margin: 0; background: #123; } ${fades.map(name => `@keyframes ${name} { from { opacity: .5; } to { opacity: 1; } }`).join('\n')}
    .dialog { position: fixed; left: 200px; top: 100px; width: 500px; height: 300px; }
    .dialog-animated { animation: slidedownfade .2s ease-out normal both; } .dialog-close { animation: slideupfade .2s ease-out normal both; }
    @media not all and (pointer: fine) { .dialog-fullscreen-lowres { animation: slideup .3s ease-out normal both; } .dialog-close.dialog-fullscreen-lowres { animation: slidedown .3s ease-out normal both; } }
    .dialog-transformorigin-righttop { animation: scaleup2 .2s ease-out normal both; } .dialog-transformorigin-righttop.dialog-close { animation: scaledown .2s ease-out normal both; }
    output.toast { animation: toast-fade-in .3s ease, toast-slide .3s ease, toast-fade-out .3s ease 3s; }
    .thin { height: 80px; width: 100px; overflow-y: scroll; scrollbar-width: thin; scrollbar-color: #434954 transparent; } #tigerest-community-drawer .tc-drawer-body { scrollbar-width: thin; } .thin i { display: block; height: 400px; }
    </style><body>
    <div class="dialog dialog-animated dialog-fixedSize dialog-fullscreen-lowres formDialog" id="edit"><div class="formDialogHeader">编辑</div><div class="formDialogFooter">保存</div></div>
    <div class="dialog dialog-animated formDialog" id="ask"><div class="formDialogHeader formDialogHeader-clear">无法播放</div><div class="formDialogFooter formDialogFooter-clear">取消</div></div>
    <div class="dialog dialog-animated dialog-fullscreen-lowres dialog-transformorigin-righttop actionSheet" id="menu">菜单</div>
    <div class="dialog dialog-animated dialog-fullscreen" id="whole">整页</div>
    <div class="dialog dialog-animated dialog-noanimation" id="plain">不动的</div>
    <output class="toast" id="toast">已加入</output>
    <div class="thin tg-home-host" id="home"><i></i></div><div class="thin tgs-content" id="ours"><i></i></div><div id="tigerest-community-drawer"><div class="thin tc-drawer-body" id="comments"><i></i></div></div>
    <div class="mainAnimatedPage" id="library"><button class="btnSort">标题</button><div class="itemsContainer"></div></div>
    <div class="dialogContainer" style="display:none"><button id="byDate">加入日期</button></div>
    <script>window.draw = () => { document.querySelector('#library .itemsContainer').innerHTML = '<div class="card" style="height:60px;width:200px">片</div>'.repeat(60); };
    // The client brings the script along, so there each card has the move twice.
    window.waves = () => [...document.querySelectorAll('#library .card')].map(card => card.getAnimations().slice(0, 1).map(one => [Object.keys(one.effect.getKeyframes()[0]).filter(name => ['opacity', 'translate'].includes(name)).sort().join('+'), one.effect.getTiming().delay]).join()).filter(Boolean);</script>
    <script>window.jmpInfo ||= {settings: {appearance: {motion: 'full'}}};</script><script src="/live.js"></script><script src="/look.js"></script><script>window.apiPromise ||= new Promise(() => {});</script><script src="/offline.js"></script></body>`;
const native = name => ({path: path.resolve(__dirname, '../native/' + name)});
withBrowser({'/': {type: 'text/html; charset=utf-8', body: page}, '/live.js': native('liveMotion.js'), '/look.js': native('webAppearance.js'), '/offline.js': native('offline.js')}, async ({evaluate, call}) => {
    const level = value => evaluate(`(() => { jmpInfo.settings.appearance = {motion: '${value}'}; TigerestMotion.refresh(); return document.documentElement.dataset.tigerestMotion; })()`);
    const moves = (id, closing) => evaluate(`(() => { const node = document.getElementById('${id}'); node.classList.toggle('dialog-close', ${!!closing}); const look = getComputedStyle(node), out = [look.animationName, look.animationDuration]; node.classList.remove('dialog-close'); return out.join(' '); })()`);
    const ground = selector => evaluate(`(() => { const look = getComputedStyle(document.querySelector('${selector}')); return [look.backgroundColor, look.backdropFilter]; })()`);
    const size = (width, height, touch) => call('Emulation.setDeviceMetricsOverride', {width, height, deviceScaleFactor: 1, mobile: !!touch}).then(() => call('Emulation.setTouchEmulationEnabled', {enabled: !!touch}));
    await call('Emulation.setEmulatedMedia', {features: [{name: 'prefers-reduced-motion', value: 'no-preference'}]});
    await size(1280, 800);
    for (let i = 0; i < 100 && !await evaluate(`document.body.classList.contains('tigerest-appearance-ready')`); i++) await new Promise(r => setTimeout(r, 20));

    // ---- the ground: glass over a page of the web, solid over a native one
    const glass = await ground('#edit');
    assert.match(glass[0], /^rgba\(/, 'over the web page the window stays of glass'); assert.match(glass[1], /blur/);
    await evaluate(`document.documentElement.classList.add('tg-native-cover')`);
    for (const [selector, colour] of [['#edit', 'rgb(26, 31, 41)'], ['#edit .formDialogHeader', 'rgb(29, 34, 44)'], ['#edit .formDialogFooter', 'rgb(29, 34, 44)'], ['#menu', 'rgb(32, 37, 47)'], ['#toast', 'rgb(32, 37, 47)']])
        assert.deepEqual(await ground(selector), [colour, 'none'], selector + ' is solid over a native page');
    // A short question (Jellyfin's) has no bars of their own for its title and its buttons, over whatever page.
    const bars = `['#ask .formDialogHeader', '#ask .formDialogFooter'].map(one => { const style = getComputedStyle(document.querySelector(one)); return [style.backgroundColor, style.borderTopWidth, style.boxShadow, style.backdropFilter]; })`;
    const bare = ['rgba(0, 0, 0, 0)', '0px', 'none', 'none'];
    assert.deepEqual(await evaluate(bars), [bare, bare]);
    await evaluate(`document.documentElement.classList.remove('tg-native-cover')`);
    assert.deepEqual(await evaluate(bars), [bare, bare]);
    assert.deepEqual(await ground('#edit'), glass);

    // ---- the move, for each choice of appearance.motion
    assert.equal(await level('full'), 'full');
    assert.deepEqual([await moves('edit'), await moves('edit', true)], ['tigerestDialogOpen 0.24s', 'tigerestDialogClose 0.14s']);
    assert.deepEqual([await moves('menu'), await moves('menu', true)], ['tigerestMenuOpen 0.15s', 'tigerestFadeLeave 0.09s']);
    assert.deepEqual([await moves('whole'), await moves('whole', true)], ['tigerestWindowOpen 0.22s', 'tigerestWindowClose 0.14s']);
    const plain = await moves('plain');
    assert.equal(plain, 'slidedownfade 0.2s', 'what Emby shows without a move is left alone');
    assert.match(await moves('toast'), /toast-fade-in, toast-slide, toast-fade-out/);
    await level('calm');
    for (const id of ['edit', 'menu', 'whole']) assert.deepEqual([await moves(id), await moves(id, true)], ['tigerestFadeEnter 0.16s', 'tigerestFadeLeave 0.12s'], id + ' fades when calm');
    assert.equal(await moves('toast'), 'toast-fade-in, toast-fade-out 0.2s, 0.2s');
    await level('off');
    for (const id of ['edit', 'menu', 'whole']) assert.deepEqual([await moves(id), await moves(id, true)], ['tigerestFadeEnter 0.06s', 'tigerestFadeLeave 0.06s'], id + ' is there at once');
    assert.equal(await moves('toast'), 'toast-fade-in, toast-fade-out 0.06s, 0.06s');

    // ---- dialoghelper takes a window away at the end of the animation
    for (const value of ['full', 'calm', 'off']) {
        await level(value);
        assert.ok(await evaluate(`new Promise(done => { const node = document.getElementById('edit'), timer = setTimeout(() => done(''), 3000);
            node.getAnimations().forEach(one => one.finish());
            requestAnimationFrame(() => requestAnimationFrame(() => { node.addEventListener('animationend', event => { clearTimeout(timer); node.classList.remove('dialog-close'); done(event.animationName); }, {once: true}); node.classList.add('dialog-close'); node.getAnimations().at(-1).finish(); })); })`), 'the end of the closing move is heard: ' + value);
    }

    // ---- a touch screen and a small window keep what Emby has
    await level('full');
    await size(400, 800, true);
    assert.deepEqual([await moves('edit'), await moves('edit', true)], ['slideup 0.3s', 'slidedown 0.3s'], 'pulled down as ever');
    assert.equal(await evaluate(`getComputedStyle(document.getElementById('ours')).scrollbarWidth`), 'thin');
    await size(500, 800);
    assert.equal(await moves('edit'), 'slidedownfade 0.2s');

    // ---- a list that is drawn again after its order was chosen rises, one that is drawn by itself does not
    await size(1280, 800);
    const drawn = chosen => evaluate(`(async () => { draw(); await new Promise(r => setTimeout(r, 30)); if (${chosen}) { document.querySelector('#library .btnSort').click(); document.getElementById('byDate').click(); }
        document.querySelector('#library .card').append('浮标'); await new Promise(r => setTimeout(r, 30)); draw(); await new Promise(r => setTimeout(r, 0)); return waves(); })()`);
    assert.deepEqual(await drawn(false), []);
    await evaluate(`scrollTo(0, 0), document.getElementById('library').style.cssText = 'position:fixed;inset:0;overflow:hidden', true`);
    let risen = await drawn(true);
    assert.deepEqual(risen.slice(0, 3), ['opacity+translate,0', 'opacity+translate,24', 'opacity+translate,48']);
    assert.ok(risen.length > 8 && risen.length < 20, 'only what stands in the window: ' + risen.length);
    assert.deepEqual(await drawn(false), [], 'and once for each choice');
    // The dialog was closed without a choice, and scrolling brings more cards.
    for (const type of ['wheel', 'pointerdown', 'keydown']) assert.deepEqual(await evaluate(`(async () => { draw(); await new Promise(r => setTimeout(r, 30));
        document.querySelector('#library .btnSort').click(); document.getElementById('byDate').click(); document.querySelector('#library .card').dispatchEvent(new Event('${type}', {bubbles: true}));
        draw(); await new Promise(r => setTimeout(r, 0)); return waves(); })()`), [], 'nothing rises under the hand: ' + type);
    await level('calm');
    risen = await drawn(true);
    assert.deepEqual([risen[0], risen[1]], ['opacity,0', 'opacity,0']);
    await level('off');
    assert.deepEqual(await drawn(true), []);
    await level('full');

    // ---- offline media: a button that goes with what it did does not take the keys to the page below along
    await evaluate(`(async () => { let items = [['a', 'downloading'], ['b', 'completed']].map(([id, status]) => ({id, status, title: id, fileName: id + '.mkv', received: 1, total: 2}));
        const tell = next => { items = next; return window.__tigerestOfflineRender(items); }, as = status => id => tell(items.map(item => item.id === id ? {...item, status} : item));
        window.api = {system: {downloads: done => done ? done(items) : Promise.resolve(items), pauseDownload: as('paused'), resumeDownload: as('downloading'), removeDownload: id => tell(items.filter(item => item.id !== id))}};
        window.apiPromise = Promise.resolve(window.api); window.below = []; document.addEventListener('keydown', event => below.push(event.key));
        await window.tigerestOpenOfflineLibrary(); await new Promise(r => setTimeout(r, 60)); return true; })()`);
    const press = text => evaluate(`(async () => { const button = [...document.querySelectorAll('#tigerestOfflineLibrary button')].find(one => one.textContent === '${text}'); button.focus(); button.click();
        await new Promise(r => setTimeout(r, 60)); return document.activeElement.id || document.activeElement.textContent; })()`);
    assert.deepEqual(await evaluate(`[...document.querySelectorAll('#tigerestOfflineLibrary h3 + div')].map(node => node.textContent)`), ['正在下载 · 1 B / 2 B', '已下载 · 1 B / 2 B']);
    assert.deepEqual([await press('暂停'), await press('继续'), await press('删除'), await press('删除')], ['继续', '暂停', 'tigerestOfflineLibrary', 'tigerestOfflineLibrary']);
    assert.deepEqual(await evaluate(`(async () => { document.activeElement.dispatchEvent(new KeyboardEvent('keydown', {key: 'Escape', bubbles: true, cancelable: true})); await new Promise(r => setTimeout(r, 500));
        return [!!document.getElementById('tigerestOfflineLibrary'), below]; })()`), [false, []], 'Escape closes it, and is not Back to the page below');

    // ---- the lists of the client's own windows
    await size(1280, 800);
    if (process.platform !== 'darwin') for (const id of ['ours', 'home', 'comments']) assert.deepEqual(await evaluate(`(() => { const node = document.getElementById('${id}'), look = getComputedStyle(node), thumb = getComputedStyle(node, '::-webkit-scrollbar-thumb'); return [look.scrollbarWidth, look.scrollbarColor, thumb.backgroundColor, node.offsetWidth - node.clientWidth]; })()`),
        ['auto', 'auto', 'rgba(220, 226, 238, 0.28)', 9], id + ': the bar is ours, not the grey one of the system');
    console.log('web windows: grounds, moves, lists, offline media and bars passed');
}, {settings: {appearance: {motion: 'full'}}}).catch(error => { console.error(error); process.exitCode = 1; });
