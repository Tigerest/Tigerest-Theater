// The tabs of the top bar: pages slide the way the tabs stand, the page that
// leaves is the one that was on screen, and the favourites (a page of Emby's)
// wear the home's bar, with the folder menu under the tab that opens it.
const assert = require('node:assert/strict'), fs = require('node:fs'), path = require('node:path');
const withBrowser = require('./community_browser.cjs'), root = path.resolve(__dirname, '..');
const gallery = fs.readFileSync(path.join(root, 'native/homeGallery.js'), 'utf8');
const drawings = JSON.parse(gallery.match(/const DRAWINGS = (\[[^\]]+\])/)[1].replaceAll("'", '"'));
const embedded = process.argv.includes('--webengine') || Boolean(process.env.TIGEREST_ANDROID_FIXTURE);
const scripts = ['homeData', 'homeGallery', 'homeTransitions', 'homeMotion'];
const bar = current => `<div class="tg-home-bar"><nav class="tg-home-links">${[['home', '首页'], ['library', '媒体库'], ['schedule', '新番时间表'], ['favorites', '收藏']]
    .map(([go, name]) => `<button data-go="${go}"${go === current ? ' aria-current="page"' : ''}>${name}</button>`).join('')}</nav></div>`;
const homeView = (name, classes) => `<div class="view mainAnimatedPage view-home-home ${classes}" id="${name}">
    <div class="tabContent is-active tg-home-host" data-index="0"><section class="tg-home">${bar('home')}<h2 class="mark">${name}</h2></section></div>
    <div class="tabContent hide" data-index="1"><div class="sections"><div class="verticalSection"><h2 class="sectionTitle">收藏节目</h2><div class="card">作品</div></div></div></div></div>`;
// Emby has kept an older, hidden home before the one on screen.
const page = `<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;background:#10131a;color:#fff;font:16px sans-serif}.hide,.page-hidden{display:none!important}
    .view{position:absolute;inset:0}.tabContent{height:100%}.mark{margin:200px 60px}</style><body class="tg-home-active">
    ${homeView('old', 'hide')}${homeView('home', '')}
    <div class="view mainAnimatedPage hide" id="schedule"><section class="tg-home">${bar('schedule')}<h2 class="mark">schedule</h2></section></div>
    ${embedded ? '' : scripts.map(name => `<script src="/${name}.js"></script>`).join('')}`;
const routes = {'/': {type: 'text/html; charset=utf-8', body: page}};
for (const name of scripts) routes['/' + name + '.js'] = {path: path.join(root, 'native', name + '.js')};

for (const name of [...drawings, 'anime', 'movies', 'series', 'favorites', 'tigerest'])
    assert.ok(fs.existsSync(path.join(root, 'native/home-art', name + '.png')), 'the drawing ' + name + ' is in the package');
const packed = fs.readdirSync(path.join(root, 'native/home-art')).filter(name => name.endsWith('.png')).reduce((sum, name) => sum + fs.statSync(path.join(root, 'native/home-art', name)).size, 0);
assert.ok(packed < 9e6, 'the pictures stay a small part of the package: ' + packed);

withBrowser(routes, async ({evaluate, call}) => {
    // The pages stand on a full-screen glow of gradients (webAppearance.js).
    // In the client's engine a software renderer paints it at a few frames a
    // second, so the slide is counted only on a hardware GPU there, as in
    // test_home_motion_ui; the favourites below are checked either way.
    const software = embedded ? await withBrowser.softwareRenderer(evaluate) : null;
    await call('Emulation.setDeviceMetricsOverride', {width: 1280, height: 800, deviceScaleFactor: 1, mobile: false});
    await call('Emulation.setEmulatedMedia', {features: [{name: 'prefers-reduced-motion', value: 'no-preference'}]});
    // The resize event comes late, and a resize ends a transition under way.
    await evaluate(`(async () => { const until = performance.now() + 4000;
        while (innerWidth !== 1280 && performance.now() < until) await new Promise(requestAnimationFrame);
        for (let i = 0; i < 3; i++) await new Promise(requestAnimationFrame); })()`);
    assert.equal(await evaluate('innerWidth'), 1280, 'the window has its size');
    const slide = (from, to, direction) => evaluate(`(async () => {
        const node = id => document.getElementById(id), from = node('${from}'), to = node('${to}'), seen = [];
        let running = true;
        (function watch() {
            if (!running) return;
            const copy = document.querySelector('.tigerest-motion-layer .tigerest-motion-frozen'), mark = [...copy?.shadowRoot.querySelectorAll('.mark') || []].find(n => n.getClientRects().length);
            if (copy) seen.push({next: to.classList.contains('hide') ? null : Math.round(to.getBoundingClientRect().left), old: mark ? Math.round(mark.getBoundingClientRect().left - 60) : null, shows: mark?.textContent || null});
            requestAnimationFrame(watch);
        })();
        await TigerestHomeTransitions.slide({direction: ${direction}, navigate: async () => {
            await new Promise(r => setTimeout(r, 60));
            from.classList.add('hide'); to.classList.remove('hide'); document.body.classList.toggle('tg-home-active', to.id === 'home');
        }});
        running = false;
        return {seen, last: TigerestHomeTransitions.last, busy: TigerestHomeTransitions.busy, left: Math.round(to.getBoundingClientRect().left), style: to.getAttribute('style') || '',
            layers: document.querySelectorAll('.tigerest-motion-layer').length, bars: document.querySelectorAll('.tigerest-motion-bar').length};
    })()`);
    if (software) console.log('SKIP the slides: frame counts need a hardware GPU (' + software + ')');
    else for (const [from, to, direction] of [['home', 'schedule', 1], ['schedule', 'home', -1]]) {
        const {seen, last, ...end} = await slide(from, to, direction), label = from + ' to ' + to;
        assert.equal(last.kind, 'slide'); assert.ok(!last.fallback, label + ' ' + last.fallback);
        assert.deepEqual({...end, style: end.style.replace(/\s/g, '').replace('will-change:;', '')}, {busy: false, left: 0, style: '', layers: 0, bars: 0}, label + ' leaves the page as it was');
        assert.ok(seen.length > 8, label + ' is seen moving: ' + seen.length);
        assert.ok(seen.every(step => step.shows === from), label + ': the page that leaves is the one that was on screen ' + JSON.stringify([...new Set(seen.map(step => step.shows))]));
        const moving = seen.filter(step => step.next !== null && step.next * direction > 2);
        assert.ok(moving.length > 4 && moving[0].next * direction > 600, label + ' comes in from the ' + (direction > 0 ? 'right' : 'left') + ': ' + JSON.stringify(moving.slice(0, 3)));
        assert.ok(moving.every((step, i) => !i || step.next * direction <= moving[i - 1].next * direction + 1), label + ' moves one way only');
        assert.ok(moving.at(-1).old * direction < -200, label + ': the old page makes room on the other side ' + JSON.stringify(moving.at(-1)));
    }
    if (!software) console.log('tabs slide the way they stand, with the page that was on screen');

    // ---- Emby's favourites in the home's frame ----
    await evaluate(`(() => {
        window.asked = [];
        const item = (Id, Name, CollectionType) => ({Id, Name, CollectionType, Type: 'CollectionFolder'});
        const api = {serverId: () => 'srv', getCurrentUserId: () => 'one', getUserViews: async () => ({Items: [item('a', '番剧', 'tvshows'), item('m', '电影', 'movies'), item('s', '剧集', 'tvshows')]}), getItems: async () => ({Items: []})};
        window.TigerestHomeMotion = null;
        // The home leaves one out, as on the built-in server; the menu has them all.
        const candidates = TigerestHomeData.prototype.candidates;
        TigerestHomeData.prototype.candidates = async function (...given) { return (await candidates.apply(this, given)).filter(row => row.Id !== 's'); };
        const services = {manager: {currentApiClient: () => api}, router: {goHome: () => asked.push('home'), show: url => asked.push(url), showItem: folder => asked.push('folder ' + folder.Id), showSearch: () => asked.push('search')}};
        document.body.classList.remove('tg-home-active');
        TigerestHomeGallery.favorites.attach(services);
        return true;
    })()`);
    assert.equal(await evaluate(`document.querySelectorAll('.tg-home-frame').length`), 0, 'the home tab gets no second frame');
    await evaluate(`(() => { const [home, favorites] = document.querySelectorAll('#home > .tabContent');
        home.classList.remove('is-active'); home.classList.add('hide'); favorites.classList.remove('hide'); favorites.classList.add('is-active'); })()`);
    const settled = await evaluate(`(async () => {
        for (let i = 0; i < 100 && !document.querySelector('.tg-home-frame'); i++) await new Promise(r => setTimeout(r, 10));
        // The client adds its own buttons once. An observer that answers its
        // own changes would never let the page rest after that.
        let changes = 0; const watch = new MutationObserver(list => changes += list.length); watch.observe(document.body, {subtree: true, childList: true, attributes: true});
        for (const until = performance.now() + 4000; performance.now() < until;) { changes = 0; await new Promise(r => setTimeout(r, 300)); if (!changes) break; }
        watch.disconnect();
        const frame = document.querySelector('.tg-home-frame'), current = frame.querySelector('.tg-home-links [aria-current=page]');
        return {changes, active: document.body.classList.contains('tg-favorites-active'), frames: document.querySelectorAll('.tg-home-frame').length, skies: document.querySelectorAll('#home > .tg-home-sky').length, current: current.textContent,
            bar: frame.querySelector('.tg-home-bar').getBoundingClientRect().top, kept: document.querySelector('.tg-favorites .card').textContent};
    })()`);
    assert.deepEqual(settled, {changes: 0, active: true, frames: 1, skies: 1, current: '收藏', bar: 0, kept: '作品'}, 'one frame around Emby\'s own page, at rest');
    // The title is there from the start; with nothing in any section somebody keeps the place under it, and may be patted.
    const places = await evaluate(`(async () => {
        const sections = document.querySelector('#home .sections'), one = sections.querySelector('.verticalSection'), maid = document.querySelector('.tg-home-frame .tg-favorites-off'), rest = () => new Promise(r => setTimeout(r, 60));
        const tap = () => { const x = innerWidth / 2, y = innerHeight * .08 + 162 + 220 * .54, at = document.elementFromPoint(x, y); for (const type of ['pointerdown', 'pointerup']) at.dispatchEvent(new PointerEvent(type, {clientX: x, clientY: y, button: 0, pointerId: 7, isPrimary: true, bubbles: true, cancelable: true})); return document.querySelectorAll('body > .tg-hearts > svg').length; };
        const say = () => ({title: getComputedStyle(sections, '::before').content, words: getComputedStyle(sections, '::after').content.includes('还没有收藏'), maid: getComputedStyle(maid).display, hearts: tap()});
        const full = say(); one.classList.add('hide'); await rest(); const empty = say(), box = maid.getBoundingClientRect(), art = getComputedStyle(maid).backgroundImage;
        await new Promise(r => setTimeout(r, 1100));
        one.classList.remove('hide'); await rest(); const again = say();
        return {full, empty, again: again.maid, middle: Math.round(box.left + box.width / 2 - document.querySelector('#home').clientWidth / 2), top: Math.round(box.top), size: box.width + 'x' + box.height, art: /empty\\.png/.test(art)};
    })()`);
    assert.deepEqual(places, {full: {title: '"我的收藏"', words: false, maid: 'none', hearts: 0}, empty: {title: '"我的收藏"', words: true, maid: 'block', hearts: 2}, again: 'none', middle: 0, top: 226, size: '220x220', art: true});
    const menu = await evaluate(`(async () => {
        const link = document.querySelector('.tg-home-frame .tg-home-links [data-go=library]'); link.click();
        const menu = document.querySelector('.tg-home-frame .tg-bar-menu'), a = link.getBoundingClientRect(), b = menu.getBoundingClientRect();
        return {items: [...menu.querySelectorAll('button')].map(n => n.textContent), across: Math.round(b.left - a.left), below: Math.round(b.top - a.bottom), expanded: link.getAttribute('aria-expanded')};
    })()`);
    assert.deepEqual(menu.items, ['番剧', '电影', '剧集']); assert.equal(menu.expanded, 'true');
    assert.ok(Math.abs(menu.across) <= 30 && menu.below >= -4 && menu.below <= 40, 'the menu opens under 媒体库, not at the other side: ' + JSON.stringify(menu));
    assert.deepEqual(await evaluate(`(async () => { document.querySelectorAll('.tg-home-frame .tg-bar-menu button')[1].click(); document.querySelector('.tg-home-frame [data-go=home]').click(); await new Promise(r => setTimeout(r, 30)); return asked; })()`), ['folder m', 'home']);
    assert.ok(await evaluate(`(async () => { const [home, favorites] = document.querySelectorAll('#home > .tabContent');
        favorites.classList.add('hide'); favorites.classList.remove('is-active'); home.classList.remove('hide'); home.classList.add('is-active');
        await new Promise(r => setTimeout(r, 60)); return !document.body.classList.contains('tg-favorites-active') && !document.querySelector('.tg-home-frame').getClientRects().length; })()`), 'the frame goes with the favourites');
    // Emby 4.10 keeps the page of the favourites as it is, hidden by another class, and shows a new home; the other way round the same.
    const seen = await evaluate(`(async () => {
        const rest = () => new Promise(r => setTimeout(r, 60)), out = [], node = id => document.getElementById(id);
        const say = () => { const frames = [...document.querySelectorAll('.tg-home-frame')].filter(n => n.getClientRects().length); out.push([document.body.classList.contains('tg-favorites-active'), frames.map(n => n.parentElement.id).join()]); };
        const add = (id, tab) => { const copy = node('old').cloneNode(true); copy.id = id; copy.classList.remove('hide'); copy.querySelectorAll('.tg-home-frame,.tg-home-sky').forEach(n => n.remove());
            [...copy.querySelectorAll(':scope > .tabContent')].forEach((n, i) => { n.classList.toggle('is-active', i === tab); n.classList.toggle('hide', i !== tab); }); document.body.append(copy); };
        node('home').classList.add('page-hidden'); add('first', 1); await rest(); say();
        node('first').classList.add('page-hidden'); add('second', 0); await rest(); say();
        node('second').classList.add('page-hidden'); add('third', 1); await rest(); say();
        node('third').classList.add('page-hidden'); node('second').classList.remove('page-hidden'); await rest(); say();
        return out; })()`);
    assert.deepEqual(seen, [[true, 'first'], [false, ''], [true, 'third'], [false, '']], 'what is on screen decides, not a page Emby has put away');
    console.log('the favourites wear the home\'s bar, with the menu under its tab');
}, embedded ? {gpu: true, visible: true, settings: {appearance: {motion: 'full'}}} : {}).catch(error => { console.error(error); process.exitCode = 1; });
