// The poster wall (native/animeWall.js) in a real web view, around a made-up
// Emby (tests/fixtures/anime_wall_page.js): every way into a library leads to
// it, it draws only the rows in view, filters, search and order work on the
// device, the info strip follows the focus, a work opens and plays, the way
// back finds the page as it was left, the schedule, both settings, and the
// poster that flies out of the wall and back.
//
//   node tests/test_anime_wall_ui.cjs <browser or client> [--webengine]
//   TIGEREST_WALL_SHOTS=<folder> keeps pictures of the page along the way.
const assert = require('node:assert/strict'), fs = require('node:fs'), path = require('node:path');
const withBrowser = require('./community_browser.cjs'), cases = require('../apple/tools/anime_index_cases.cjs');
const root = path.resolve(__dirname, '..'), native = name => ({path: path.join(root, 'native', name)});
// The client and the Android app bring their own copies of the scripts.
const embedded = process.argv.includes('--webengine') || Boolean(process.env.TIGEREST_ANDROID_FIXTURE);
const data = {...cases.fixture(), zone: cases.ZONE}, shots = process.env.TIGEREST_WALL_SHOTS || '';
const scripts = ['librarySearchData.js', 'librarySearch.js', 'animeIndex.js', 'wallModel.js', 'animeWall.js', 'homeTransitions.js', 'homeMotion.js', 'homeData.js', 'homeGallery.js'];
const routes = {
    '/': {type: 'text/html', body: `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>
html,body{margin:0;height:100%;background:#101216;color:#eee;font:14px sans-serif;overflow:hidden}
.skinHeader{position:fixed;top:0;left:0;right:0;height:56px;background:#223;z-index:5}
.mainDrawer{position:fixed;top:0;bottom:0;left:0;width:238px;background:#1a1c22;z-index:4}
.mainAnimatedPages{position:absolute;inset:0}
.view{position:absolute;inset:0 0 0 238px;contain:strict;padding-top:56px;box-sizing:border-box}
.hide{display:none!important}
.detailImageContainer{width:240px;height:360px;margin:40px}.detailImageContainer img{width:100%;height:100%;object-fit:cover;display:block}
</style><div class="skinHeader"></div><div class="mainDrawer"></div><div class="mainAnimatedPages"></div>
<script src="/data.js"></script>${embedded ? '' : scripts.map(name => `<script src="/native/${name}"></script>`).join('')}<script src="/fixture.js"></script>`},
    '/data.js': {body: 'window.WALL_DATA=' + JSON.stringify(data) + ';'},
    '/fixture.js': {path: path.join(__dirname, 'fixtures/anime_wall_page.js')},
};
for (const name of scripts) routes['/native/' + name] = native(name);
// What the library does not hold shows the backend's picture of it.
for (const item of data.schedule.items) routes['/community/v1/anime/images/' + item.subject] = {type: 'image/svg+xml',
    body: '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="300"><rect width="200" height="300" fill="#556"/></svg>'};

const run = async ({evaluate, call}) => {
    const size = (width, height) => call('Emulation.setDeviceMetricsOverride', {width, height, deviceScaleFactor: 1, mobile: false});
    const wait = async (expression, message, limit = 8000) => {
        for (const until = Date.now() + limit; Date.now() < until;) {
            // TIGEREST_WALL_TRACE=1 prints how far the run got: a device that gives up says nothing itself.
            if (await evaluate(`Boolean(${expression})`)) { if (process.env.TIGEREST_WALL_TRACE) console.log('reached: ' + message); return; }
            await new Promise(done => setTimeout(done, 25));
        }
        assert.fail(message + ': ' + expression + ' / ' + JSON.stringify(await evaluate('(() => { const p = fixture.page(); return p ? {error: p.shelf?.error, cards: p.shelf?.index?.cards.length, page: p.state?.page, app: p.app.textContent.slice(0, 120)} : fixture.stack.map(e => e.url); })()')));
    };
    // The wall has drawn again after what was just done to it.
    const frames = () => evaluate('new Promise(done => requestAnimationFrame(() => requestAnimationFrame(() => done(true))))');
    const idle = async () => { assert.ok(await evaluate('fixture.idle()'), 'the library was read'); await frames(); };
    const click = async selector => { assert.ok(await evaluate(`(() => { const node = document.querySelector(${JSON.stringify(selector)}); if (!node) return false; node.click(); return true; })()`), 'there is ' + selector); await frames(); };
    const key = async (name, code = 0) => {
        for (const type of ['rawKeyDown', 'keyUp']) await call('Input.dispatchKeyEvent', {type, key: name, code: name, windowsVirtualKeyCode: code, nativeVirtualKeyCode: code});
        await frames();
    };
    const shot = async name => {
        if (!shots) return;
        fs.mkdirSync(shots, {recursive: true});
        // Headless Edge can hand over stale tiles after the window changed size: the page is painted afresh first.
        await evaluate(`document.documentElement.style.opacity = '.999'`);
        await new Promise(done => setTimeout(done, 700));
        await evaluate(`document.documentElement.style.opacity = ''`);
        await frames();
        fs.writeFileSync(path.join(shots, name + '.png'), Buffer.from((await call('Page.captureScreenshot', {format: 'png'})).data, 'base64'));
    };
    const texts = selector => evaluate(`[...document.querySelectorAll(${JSON.stringify(selector)})].map(node => node.textContent.trim())`);
    const view = () => evaluate(`(() => { const p = fixture.page(), wall = p.wall; return {page: p.state.page, sort: p.state.sort, look: p.state.view, selection: p.state.selection, text: p.state.text, total: p.shown.length,
        drawn: document.querySelectorAll('.tw-card,.tw-line').length, top: wall ? Math.round(wall.scroll.scrollTop) : null, focus: wall ? p.shown[wall.focus]?.card.name : null, strip: document.querySelector('.tw-strip-title b')?.textContent || '',
        count: document.querySelector('.tw-count')?.textContent || '', brand: document.querySelector('.tw-brand')?.textContent.replace(/\\s+/g, ' ').trim() || '', entering: p.entrance.length}; })()`);
    const stillIn = process.env.TIGEREST_ANDROID_FIXTURE ? null : await withBrowser.softwareRenderer(evaluate);
    await wait('fixture.store.enabled() && fixture.store.metadata()', 'both switches are on');
    await call('Emulation.setEmulatedMedia', {features: [{name: 'prefers-reduced-motion', value: 'no-preference'}]});
    await size(1440, 900);
    await evaluate(`fixture.router.show('/home')`);

    // ---- every way into a library leads to the wall ----
    assert.match(await evaluate('fixture.router.getRouteUrl(fixture.library(0))'), /^\/plugins\/tigerest-anime-wall\/wall\.html\?serverId=S&parentId=11&type=tvshows$/, 'a link to a library of shows is a link to the wall');
    assert.match(await evaluate('fixture.router.getRouteUrl(fixture.library(1))'), /parentId=22&type=movies$/);
    assert.equal(await evaluate(`fixture.router.getRouteUrl({Id: '9', Type: 'CollectionFolder', CollectionType: 'music'})`), '/tv?serverId=S&parentId=9', 'other libraries keep Emby\'s page');
    assert.equal(await evaluate(`fixture.router.getRouteUrl({Id: '1001', Type: 'Series'})`), '/item?id=1001&serverId=S');
    await evaluate('fixture.openLibrary(0)');
    await wait('fixture.page()?.wall', 'the wall is drawn');
    // A key ends the entrance where it is; so does a press or the wheel.
    const entering = await evaluate('fixture.page().entrance.length');
    if (!stillIn) assert.ok(entering > 10, 'the page makes an entrance: ' + entering);
    // The client's entrance for Emby's pages (webAppearance.js) hides a new page for a moment and
    // fades it in: not this one, which would lose the focus to it and come in twice.
    assert.deepEqual(await evaluate(`(() => { const view = fixture.page().view; return [view.classList.contains('tigerest-page-pending'), view.classList.contains('tigerest-page-enter'), getComputedStyle(view).visibility, fixture.page().root === document.activeElement]; })()`),
        [false, false, 'visible', true], 'the page is shown at once and has the keys');
    await new Promise(done => setTimeout(done, 260));
    assert.deepEqual(await evaluate(`(() => { const view = fixture.page().view; return [view.classList.contains('tigerest-page-pending'), view.classList.contains('tigerest-page-enter'), fixture.page().root.contains(document.activeElement)]; })()`),
        [false, false, true], 'and is left alone afterwards');
    await key('Shift', 16);
    assert.equal(await evaluate('fixture.page().entrance.length'), 0, 'a key ends the entrance');
    // So does the press of a mouse. Not the press of a finger or a pen: iOS gives no click for a
    // press under which the page changed. Their scroll (the press is cancelled) ends it.
    const pressed = await evaluate(`(() => { const p = fixture.page(), fire = (type, pointerType) => { p.root.dispatchEvent(new PointerEvent(type, {bubbles: true, pointerType, isPrimary: true, clientX: 300, clientY: 300})); return p.entrance.length; };
        p.enter(); const begun = p.entrance.length, finger = fire('pointerdown', 'touch'), pen = fire('pointerdown', 'pen'), scrolled = fire('pointercancel', 'touch');
        p.enter(); const again = p.entrance.length, mouse = fire('pointerdown', 'mouse');
        return {begun, finger, pen, scrolled, again, mouse}; })()`);
    if (!stillIn) assert.ok(pressed.begun > 10 && pressed.again > 10, 'the entrance can be played again: ' + JSON.stringify(pressed));
    assert.deepEqual([pressed.finger, pressed.pen, pressed.scrolled, pressed.mouse], [pressed.begun, pressed.begun, 0, 0], "a finger's press leaves the entrance alone: " + JSON.stringify(pressed));
    await idle();
    const layout = await evaluate(`(() => { const box = node => { const r = document.querySelector(node).getBoundingClientRect(); return [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)]; };
        return {active: document.body.classList.contains('tigerest-wall-active'), header: getComputedStyle(document.querySelector('.skinHeader')).display, drawer: getComputedStyle(document.querySelector('.mainDrawer')).display,
            view: box('.view:not(.hide)'), root: box('.tgw'), top: box('.tw-top'), rail: box('.tw-rail'), scroll: box('.tw-scroll'), strip: box('.tw-strip'),
            // What a phone or a television keeps clear at the edges (the Android client's --tgs-safe-*); nothing on a desktop.
            safe: (style => ['Top', 'Right', 'Bottom', 'Left'].map(side => Math.round(parseFloat(style['padding' + side]))))(getComputedStyle(document.querySelector('.tgw'))), focused: document.activeElement?.className || document.activeElement?.tagName}; })()`);
    assert.deepEqual([layout.active, layout.header, layout.drawer], [true, 'none', 'none'], 'the page takes the whole window: ' + JSON.stringify(layout));
    assert.deepEqual(layout.view, [0, 0, 1440, 900]);
    assert.deepEqual(layout.root, [0, 0, 1440, 900]);
    const [safeTop, safeRight, safeBottom, safeLeft] = layout.safe;
    if (!process.env.TIGEREST_ANDROID_FIXTURE) assert.deepEqual(layout.safe, [0, 0, 0, 0], 'a desktop window keeps nothing clear');
    assert.ok(layout.top[1] === safeTop && layout.rail[0] === safeLeft && layout.rail[2] === 264 && layout.scroll[0] === safeLeft + 264
        && layout.scroll[0] + layout.scroll[2] === 1440 - safeRight && layout.strip[1] + layout.strip[3] === 900 - safeBottom,
        'filters on the left, the info strip at the bottom, inside what the device keeps clear: ' + JSON.stringify(layout));
    let seen = await view();
    assert.equal(seen.total, 34, 'one card for each show');
    assert.match(seen.brand, /^Library番剧34 部 · \d+ 集$/, 'the name of the library and what it holds: ' + seen.brand);
    assert.equal(seen.count, '共 34 部');
    // The page hides Emby's header and the client's buttons in it; the top here carries copies for the
    // client's scripts to fill (communityMessages.js, updatePlugin.js, nativeshell.js). None of them is
    // on this page, and none of the copies is shown empty.
    if (!embedded) assert.deepEqual(await evaluate(`[...document.querySelectorAll('.tw-top .tw-tools .tw-host')].map(node => [Object.keys(node.dataset)[0], node.hidden, node.getClientRects().length])`),
        [['tigerestMessages', true, 0], ['tigerestUpdate', true, 0], ['tigerestSettings', true, 0], ['tigerestWindowMode', true, 0]], 'the top holds the client\'s buttons, hidden until a script fills them');
    assert.ok(seen.strip && seen.strip === seen.focus, 'the info strip is about the first card: ' + JSON.stringify(seen));
    assert.deepEqual(await texts('.tw-preset'), ['追番更新' + await evaluate(`fixture.page().current.presets.find(one => one.key === 'new').count`), '本季新番' + await evaluate(`fixture.page().current.presets.find(one => one.key === 'quarter').count`),
        '在追' + await evaluate(`fixture.page().current.presets.find(one => one.key === 'following').count`), '没看完的' + await evaluate(`fixture.page().current.presets.find(one => one.key === 'partly').count`),
        '没看过的高分' + await evaluate(`fixture.page().current.presets.find(one => one.key === 'unseen').count`), '最近入库', '随机一部']);
    assert.equal(await evaluate('fixture.page().current.index.enriched'), true, 'the backend\'s answer is in');
    assert.ok((await texts('.tw-facet h3')).some(text => text.startsWith('标签')), 'tags come from the backend');
    assert.equal(await evaluate(`document.querySelectorAll('.tw-card img.in').length > 0`), true, 'posters are shown once they have loaded');
    // The pointer on a card lifts it and puts the light where the pointer is. The rest of the wall
    // stays as bright as it was (until 3.3.3 it stepped back). The first card, which the info strip
    // is about already: resting on another would move the strip to it.
    if (!process.env.TIGEREST_ANDROID_FIXTURE) {
        const spot = await evaluate(`(() => { const box = document.querySelector('.tw-card').getBoundingClientRect(); return {x: Math.round(box.left + box.width * .75), y: Math.round(box.top + box.height * .25), still: matchMedia('(prefers-reduced-motion: reduce)').matches}; })()`);
        await call('Input.dispatchMouseEvent', {type: 'mouseMoved', x: spot.x, y: spot.y});
        await wait(`document.querySelector('.tw-card').matches(':hover')`, 'the pointer is on the first card');
        await new Promise(done => setTimeout(done, 450));
        const lit = await evaluate(`(() => { const cards = [...document.querySelectorAll('.tw-card')], poster = cards[0].firstElementChild;
            return {cards: cards.length, dim: cards.filter(card => getComputedStyle(card).opacity !== '1').length, light: getComputedStyle(poster, '::after').opacity,
                px: Number(poster.style.getPropertyValue('--px')), py: Number(poster.style.getPropertyValue('--py')), lifted: getComputedStyle(poster).transform !== 'none'}; })()`);
        assert.ok(lit.cards > 6 && lit.dim === 0 && lit.light === '1' && lit.lifted, 'a card under the pointer is lit and lifted, and no other card steps back: ' + JSON.stringify(lit));
        if (!spot.still) assert.ok(lit.px > .2 && lit.py < -.2, 'the light is where the pointer is: ' + JSON.stringify(lit));
        await call('Input.dispatchMouseEvent', {type: 'mouseMoved', x: 2, y: 2});
        await wait(`!document.querySelector('.tw-card:hover')`, 'the pointer has left the wall');
        assert.equal((await view()).focus, seen.focus, 'the info strip is about the same card');
        // With less movement chosen in the settings: no tilt, no light that follows, and rows that do not rise.
        const moved = () => evaluate(`(() => { const card = document.querySelector('.tw-card'), poster = card.firstElementChild, row = card.closest('.tw-row'); row.classList.add('rise');
            const now = {tilt: poster.style.getPropertyValue('--px') !== '', light: getComputedStyle(poster, '::after').content !== 'none', rise: getComputedStyle(row).animationName, slow: getComputedStyle(poster).transitionDuration !== '0s'};
            row.classList.remove('rise'); return now; })()`);
        for (const [level, wanted] of [['calm', {tilt: false, light: false, rise: 'none', slow: true}], ['off', {tilt: false, light: true, rise: 'none', slow: false}], ['full', {tilt: true, light: true, rise: 'tgw-rise', slow: true}]]) {
            await withBrowser.setMotion(evaluate, level);
            await call('Input.dispatchMouseEvent', {type: 'mouseMoved', x: spot.x, y: spot.y});
            await wait(`document.querySelector('.tw-card').matches(':hover')`, 'the pointer is on the first card again');
            await frames();
            if (!spot.still) assert.deepEqual(await moved(), wanted, level);
            await call('Input.dispatchMouseEvent', {type: 'mouseMoved', x: 2, y: 2});
            await wait(`!document.querySelector('.tw-card:hover')`, 'the pointer has left the wall again');
        }
        await withBrowser.setMotion(evaluate);
    }
    const keptKeys = async () => (await evaluate('fixture.keptKeys()')).sort();
    for (const until = Date.now() + 4000; Date.now() < until && (await keptKeys()).length < 2;) await new Promise(done => setTimeout(done, 100));
    assert.deepEqual(await keptKeys(), ['S|U|#works', 'S|U|11'], 'the library and what the backend answered are kept on the device');
    await shot('01-wall');
    if (!process.env.TIGEREST_ANDROID_FIXTURE) {
        assert.equal(await evaluate('fixture.page().wall.columns'), 7, 'the 1440px wall fits seven columns');
        assert.deepEqual(await evaluate(`[...document.querySelectorAll('.tw-ribbon')].filter(n=>n.scrollWidth>n.clientWidth+1).map(n=>n.textContent)`),
            [], 'the denser poster row keeps the season and episode total visible');
    }

    // The fixed filter rail leaves little width on a portrait tablet. Both
    // buttons must keep their text and padding, including a season number.
    if (!process.env.TIGEREST_ANDROID_FIXTURE) {
        for (const width of [768, 820, 834]) {
            await size(width, 1080); await frames();
            const clipped = await evaluate(`(() => {
                const row = document.querySelector('.tw-strip-actions'), play = row.querySelector('.primary');
                const original = play.textContent, errors = [];
                try {
                    for (const label of [original, '继续看 第 8 集', '继续看 第 2 季 第 12 集', '继续看 第 12 季 第 123 集']) {
                        play.textContent = label;
                        const strip = row.closest('.tw-strip').getBoundingClientRect();
                        for (const button of row.querySelectorAll('button')) {
                            const range = document.createRange(); range.selectNodeContents(button);
                            const text = range.getBoundingClientRect(), box = button.getBoundingClientRect();
                            if (!box.width || text.right > box.right - 6 || text.left < box.left + 6 || box.right > strip.right)
                                errors.push(button.textContent);
                        }
                    }
                    // Reproduce the iPad case without changing the fixture's ranking or filter data.
                    play.textContent = '继续看 第 2 季 第 12 集';
                    const main = row.closest('.tw-strip').querySelector('.tw-strip-main');
                    const copy = main.cloneNode(true);
                    main.replaceWith(copy);
                    try {
                        const title = copy.querySelector('.tw-strip-title b'), facts = copy.querySelector('.tw-strip-facts');
                        title.textContent = '花城物语';
                        copy.querySelector('.tw-strip-title span').textContent = 'はなまち物語';
                        const votes = facts.querySelector('.tw-strip-votes');
                        if (!votes) return ['missing vote count'];
                        votes.previousSibling.textContent = ' Bangumi #520 ';
                        votes.textContent = '· 1200人评分';
                        // Judge the glyphs, not the line box: the row clips at 21px and
                        // its line box is taller, so the box's empty descent can reach
                        // past the clip by a pixel with fonts like Arial or DejaVu
                        // while every glyph is whole. A zero-size inline-block sits
                        // on the baseline; the canvas gives the ink above and below it.
                        const style = getComputedStyle(votes), pen = document.createElement('canvas').getContext('2d');
                        pen.font = [style.fontStyle, style.fontWeight, style.fontSize, style.fontFamily].join(' ');
                        const ink = pen.measureText(votes.textContent), mark = document.createElement('span');
                        mark.style.cssText = 'display:inline-block;width:0;height:0';
                        votes.append(mark);
                        const bounds = facts.getBoundingClientRect(), group = votes.getBoundingClientRect(), baseline = mark.getBoundingClientRect().bottom;
                        if (title.scrollWidth > title.clientWidth) errors.push(title.textContent);
                        const visible = baseline - ink.actualBoundingBoxAscent < bounds.bottom;
                        const fits = group.right <= bounds.right + 0.5 && baseline + ink.actualBoundingBoxDescent <= bounds.bottom + 0.5;
                        if ((visible && !fits) || (!visible && innerWidth >= 834)) {
                            const at = value => Math.round((value - bounds.top) * 10) / 10;
                            errors.push(votes.textContent + ' ' + JSON.stringify({
                                inkTop: at(baseline - ink.actualBoundingBoxAscent), inkBottom: at(baseline + ink.actualBoundingBoxDescent),
                                boxBottom: at(group.bottom), clip: at(bounds.bottom), overRight: Math.round((group.right - bounds.right) * 10) / 10,
                                font: style.fontFamily }));
                        }
                    } finally { copy.replaceWith(main); }
                } finally { play.textContent = original; }
                return errors;
            })()`);
            assert.deepEqual(clipped, [], 'the wall preserves both actions and never shows a partial vote count at ' + width);
        }
        await size(1440, 900); await frames();
    }

    // ---- filters, shortcuts, order and view ----
    const options = facet => evaluate(`[...document.querySelectorAll('.tw-opt[data-facet="${facet}"]')].map(node => [node.dataset.value, Number(node.querySelector('em').textContent), node.classList.contains('on')])`);
    const tags = await options('tag'), first = tags[0];
    // Quick picks commit immediately. The full editor must keep its own draft,
    // including when switching groups, and have a bounded list for large facets.
    await click('.tw-facet h3 [data-more="tag"]');
    const full = '.tw-filters[open]', pick = value => full + ' [data-option="' + value + '"]';
    const findOption = async value => {
        await evaluate(`(() => { const input = document.querySelector('.tw-filters input'); input.value = ${JSON.stringify(value)}; input.dispatchEvent(new Event('input', {bubbles: true})); })()`);
        await frames();
    };
    const draftTotal = () => evaluate("Number(document.querySelector('.tw-filters [data-filter-apply]').textContent.match(/[0-9]+/)[0])");
    await click(pick(first[0]));
    assert.equal(await draftTotal(), first[1], 'the draft count uses the index');
    await shot('01-filter-draft');
    await click(full + ' [data-filter-group="year"]');
    // In the client, which brings TigerestMotion along, the options of another group come in.
    assert.equal(await evaluate(`(() => { if (window.TigerestMotion?.level() !== 'full') return true;
        document.querySelector('.tw-filters [data-filter-group="year"]').click(); return document.querySelector('.tw-filters .tw-filter-options').getAnimations().length > 0; })()`), true, 'the options come in');
    await click(pick('2024'));
    await click(full + ' [data-filter-group="tag"]');
    assert.equal(await evaluate(`document.querySelector(${JSON.stringify(pick(first[0]))}).getAttribute('aria-pressed')`), 'true', 'switching groups keeps the draft');
    assert.deepEqual((await view()).selection, {}, 'the open sheet never changes the wall');
    await key('Escape', 27);
    await wait(`!document.querySelector('.tw-filters')`, 'the panel has gone');
    assert.ok(await evaluate(`!document.querySelector('.tw-filters') && document.activeElement?.dataset.more === 'tag'`), 'Escape discards and restores focus');
    assert.equal((await view()).total, 34);
    if (!process.env.TIGEREST_ANDROID_FIXTURE) {
        // Opened by a real click (or a tap), the panel holds the focus, not ×: WebKit
        // rings what showModal focuses and on a phone that reads as chosen. Tab still
        // reaches × first. Opened from the keyboard, × takes the focus as before.
        const opener = '.tw-all-filters';
        const at = await evaluate(`(() => { const node = document.querySelector('${opener}'); node.scrollIntoView({block: 'center'}); const r = node.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()`);
        for (const type of ['mousePressed', 'mouseReleased']) await call('Input.dispatchMouseEvent', {type, x: at[0], y: at[1], button: 'left', clickCount: 1});
        await wait(`document.querySelector('.tw-filters[open]')`, 'a click opens the panel');
        assert.deepEqual(await evaluate(`(() => { const d = document.querySelector('.tw-filters'); return [document.activeElement === d, d.querySelector('[data-filter-close]').matches(':focus'), getComputedStyle(d).outlineStyle]; })()`),
            [true, false, 'none'], 'a click leaves the focus on the panel, with no ring');
        await key('Tab', 9);
        assert.equal(await evaluate(`document.activeElement?.hasAttribute('data-filter-close') && document.activeElement.matches(':focus-visible')`), true, 'Tab reaches × first, ringed');
        await key('Escape', 27);
        await wait(`!document.querySelector('.tw-filters')`, 'the panel has gone');
        assert.ok(await evaluate(`!document.querySelector('.tw-filters') && document.activeElement === document.querySelector('${opener}')`), 'Escape still closes and gives the focus back');
        assert.equal(await evaluate(`document.activeElement.matches(':focus-visible')`), true, 'closed from the keyboard, the opener is ringed');
        for (const type of ['keyDown', 'keyUp']) await call('Input.dispatchKeyEvent', {type, key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, nativeVirtualKeyCode: 13, ...(type === 'keyDown' ? {text: '\r'} : {})});
        await wait(`document.querySelector('.tw-filters[open]')`, 'Enter opens the panel');
        assert.equal(await evaluate(`document.activeElement?.hasAttribute('data-filter-close')`), true, 'from the keyboard × takes the focus');
        await key('Escape', 27);
        await wait(`!document.querySelector('.tw-filters')`, 'the panel has gone');
        // Closed by a click (or a tap), the opener takes the focus back unringed.
        // Chromium leaves it bare on its own but WebKit rings it (iPad), so the
        // give-back itself has to ask for no ring.
        await evaluate(`(() => { const node = document.querySelector('${opener}'), focus = node.focus; window.giveBack = []; node.focus = function (options) { window.giveBack.push(options || null); return focus.call(this, options); }; })()`);
        const press = async selector => {
            const point = await evaluate(`(() => { const r = document.querySelector(${JSON.stringify(selector)}).getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()`);
            for (const type of ['mousePressed', 'mouseReleased']) await call('Input.dispatchMouseEvent', {type, x: point[0], y: point[1], button: 'left', clickCount: 1});
        };
        await press(opener);
        await wait(`document.querySelector('.tw-filters[open]') && !document.querySelector('.tw-filters').getAnimations().length`, 'a click opens the panel again');
        await press('.tw-filters [data-filter-close]');
        await wait(`!document.querySelector('.tw-filters')`, 'a click on × closes the panel');
        assert.deepEqual(await evaluate(`[document.activeElement === document.querySelector('${opener}'), document.activeElement.matches(':focus-visible'), window.giveBack.map(options => options && options.focusVisible)]`),
            [true, false, [false]], 'closed by a click, the opener has the focus back and asks for no ring');
        await evaluate(`delete document.querySelector('${opener}').focus; delete window.giveBack`);
    }
    const largeTagIndex = () => evaluate(`(() => {
        const {cards,facets} = fixture.page().current.index, facet = facets.find(f => f.key === 'tag');
        const {options,index} = facet, lists = cards[0].lists, original = lists.tag;
        const extras = Array.from({length: 3500}, (_, i) => ({label:'附加名称' + i, value:'extra' + i}));
        facet.options = options.concat(extras);
        facet.index = new Map(facet.options.map((opt,at)=>[opt.value,at]));
        lists.tag = original.concat(extras.slice(-30).map(opt=>facet.index.get(opt.value)));
        fixture.restoreTags = () => { facet.options = options; facet.index = index; lists.tag = original; };
        return cards[0].id;
    })()`);
    const taggedId = await largeTagIndex();
    await click('.tw-all-filters');
    await click(full + ' [data-filter-group="tag"]');
    assert.ok(await evaluate("document.querySelectorAll('.tw-filters [data-option]').length <= 48"), 'thousands of names are not rendered all at once');
    await click(full + ' [data-filter-next]');
    assert.ok(await evaluate("document.querySelector('.tw-filters [data-option]').textContent.includes('附加名称')"), 'options beyond the first page are reachable');
    await findOption('附加名称3499');
    assert.equal(await evaluate("document.querySelector('.tw-filters [data-option]').dataset.option"), 'extra3499', 'search finds the very last name');
    await click(pick('extra3499'));
    assert.equal(await draftTotal(), 1);
    await click(full + ' [data-filter-apply]');
    assert.deepEqual(await evaluate('fixture.page().shown.map(e=>e.card.id)'), [taggedId], 'the last option filters by its actual index');
    await evaluate('fixture.restoreTags()');
    await click('.tw-reset');
    await click(`.tw-opt[data-facet="tag"][data-value="${first[0]}"]`);
    seen = await view();
    assert.equal(seen.total, first[1], 'a tag leaves the cards it was counted for');
    assert.deepEqual(seen.selection, {tag: [first[0]]});
    assert.equal(seen.count, `${first[1]} / 34 部`);
    assert.deepEqual(await texts('.tw-chip:not(.suggest)'), [first[0]], 'the choice shows above the wall');
    // One tag at a time: a second one takes the first one's place, as its count said.
    const tagButton = value => `.tw-opt[data-facet="tag"][data-value="${value}"]`, tagMode = value => `.tw-rail [data-tag-mode="${value}"]`;
    const modes = selector => evaluate(`[...document.querySelectorAll(${JSON.stringify(selector)})].map(node => node.getAttribute('aria-pressed') === 'true')`);
    const holding = rule => evaluate(`fixture.page().current.index.cards.filter(card => [${JSON.stringify(first[0])}, ${JSON.stringify(second[0])}].${rule}(tag => card.tags.includes(tag))).length`);
    assert.deepEqual(await modes('.tw-rail [data-tag-mode]'), [true, false, false], 'tags start one at a time');
    const second = (await options('tag')).find(option => !option[2] && option[1] > 0);
    await click(tagButton(second[0]));
    seen = await view();
    assert.deepEqual([seen.selection, seen.total], [{tag: [second[0]]}, second[1]], 'a second tag takes the place of the first');
    // Several: all of them, then any of them.
    await click(tagMode('all'));
    await click(tagButton(first[0]));
    seen = await view();
    assert.deepEqual([seen.selection, seen.total], [{tag: [second[0], first[0]]}, await holding('every')], 'all of the tags');
    await shot('02-tag-modes');
    await click(tagMode('any'));
    assert.deepEqual([(await view()).total, await modes('.tw-rail [data-tag-mode]')], [await holding('some'), [false, false, true]], 'any of the tags');
    assert.ok(await evaluate(`Object.values(JSON.parse(localStorage.getItem('tigerest-wall-prefs'))).some(prefs => prefs.tagMode === 'any')`), 'the way of choosing is remembered');
    await click('.tw-chip[data-facet="tag"]');
    assert.deepEqual((await view()).selection, {tag: [first[0]]}, 'a chip takes its filter away');
    await click(tagButton(second[0]));
    // Back to one at a time: the tag chosen last stays.
    await click(tagMode('one'));
    assert.deepEqual([(await view()).selection, (await view()).total], [{tag: [second[0]]}, second[1]], 'back to one, the last tag stays');
    // The full editor has the same switch, and it is part of the draft there.
    await click('.tw-facet h3 [data-more="tag"]');
    assert.deepEqual(await modes(full + ' [data-filter-mode]'), [true, false, false]);
    await click(pick(first[0]));
    assert.deepEqual(await evaluate(`[...document.querySelectorAll('.tw-filters [data-option][aria-pressed=true]')].map(node => node.dataset.option)`), [first[0]], 'one at a time in the editor too');
    await click(full + ' [data-filter-mode="all"]');
    await click(pick(second[0]));
    assert.equal(await draftTotal(), await holding('every'));
    await shot('03-tag-modes-editor');
    assert.equal(await evaluate('fixture.page().state.tagMode'), 'one', 'the wall keeps its way until the draft is applied');
    await click(full + ' [data-filter-group="year"]');
    assert.equal(await evaluate(`document.querySelector('.tw-filters .tw-filter-mode').hidden`), true, 'only tags have the switch');
    await click(full + ' [data-filter-group="tag"]');
    await click(full + ' [data-filter-apply]');
    seen = await view();
    assert.deepEqual([seen.selection, seen.total, await evaluate('fixture.page().state.tagMode')], [{tag: [first[0], second[0]]}, await holding('every'), 'all'], 'applied with the draft');
    await click(tagMode('one'));
    await click('.tw-reset');
    assert.deepEqual([(await view()).total, (await view()).selection], [34, {}], 'everything is cleared at once');
    // A year narrows a show to its season of that year. The card tells that season, under the poster of the show: the one
    // Emby's library and the page the card opens show, not the season's own.
    await click('.tw-opt[data-facet="year"][data-value="2024"]');
    const told = await evaluate(`(() => { const p = fixture.page(), entry = p.shown.find(one => one.card.name === '花城物语'), node = entry && document.querySelector('.tw-card[data-id="' + entry.card.id + '"]');
        return {season: entry?.season?.i, own: Boolean(entry?.season?.img), ribbon: node?.querySelector('.tw-ribbon')?.textContent || node?.textContent.trim().slice(0, 40), picture: node?.querySelector('.tw-poster img')?.getAttribute('src'),
            ofShow: p.image({id: entry.card.id, tag: entry.card.img}, 300), ofSeason: p.image({id: entry.season.id, tag: entry.season.img}, 300)}; })()`);
    assert.ok(told.season === 1 && told.own && told.ofShow !== told.ofSeason, 'the first season was asked for, and has a poster of its own: ' + JSON.stringify({season: told.season, own: told.own, ribbon: told.ribbon}));
    assert.equal(told.picture, told.ofShow, 'a card that stands for one season keeps the poster of its show');
    await click('.tw-reset');
    assert.deepEqual([(await view()).total, (await view()).selection], [34, {}]);
    // A shortcut sets filters and order, and lifts them when pressed again.
    await click('.tw-preset[data-preset="following"]');
    seen = await view();
    assert.deepEqual([seen.selection, seen.sort], [{my: ['following']}, 'played']);
    assert.equal(seen.total, await evaluate(`fixture.page().current.presets.find(one => one.key === 'following').count`));
    assert.equal(await evaluate(`document.querySelector('.tw-preset.on')?.dataset.preset`), 'following');
    await click('.tw-preset[data-preset="following"]');
    assert.deepEqual([(await view()).selection, (await view()).sort], [{}, 'recent']);
    // Ordered by first broadcast the wall is in quarters.
    await evaluate(`(() => { const sort = document.querySelector('.tw-sort'); sort.value = 'premiere'; sort.dispatchEvent(new Event('change', {bubbles: true})); })()`);
    await frames();
    const heads = await texts('.tw-head b');
    assert.ok(heads.length > 1 && heads.every(head => /^\d{4} [冬春夏秋]$/.test(head)), 'quarters head the rows: ' + heads.slice(0, 3).join(' | '));
    assert.equal(await evaluate(`JSON.parse(localStorage.getItem('tigerest-wall-prefs'))['S|U|11'].sort`), 'premiere', 'the order of a library is remembered');
    await shot('02-quarters');
    // Under the orders stands the direction: the one in force is marked, and an arrow says it in the closed list.
    const order = async value => { await evaluate(`(() => { const sort = document.querySelector('.tw-sort'); sort.value = ${JSON.stringify(value)}; sort.dispatchEvent(new Event('change', {bubbles: true})); })()`); await frames(); };
    const sortMenu = () => evaluate(`(() => { const sort = document.querySelector('.tw-sort'); return {shown: sort.selectedOptions[0].textContent, value: sort.value, ways: [...sort.querySelectorAll('optgroup option')].map(one => one.value + ' ' + one.textContent), last: sort.lastElementChild.tagName, height: sort.getBoundingClientRect().height,
        kept: JSON.parse(localStorage.getItem('tigerest-wall-prefs'))['S|U|11']}; })()`);
    let menu = await sortMenu();
    assert.deepEqual([menu.shown, menu.ways, menu.last, menu.kept.direction], ['开播时间 ↓', ['asc 升序', 'desc 降序 ✓'], 'OPTGROUP', '']);
    await order('asc');
    menu = await sortMenu();
    assert.deepEqual([menu.shown, menu.value, menu.ways, menu.kept.sort, menu.kept.direction], ['开播时间 ↑', 'premiere', ['asc 升序 ✓', 'desc 降序'], 'premiere', 'asc']);
    assert.deepEqual(await texts('.tw-head b').then(all => all.slice(0, 3)), await evaluate(`[...new Set(fixture.page().shown.map(entry => TigerestAnimeIndex.groupOf(entry.premiere)))].slice(0, 3)`), 'the headings go the same way');
    assert.ok((await texts('.tw-head b'))[0] < heads[0], 'the oldest quarter first');
    await shot('02-quarters-oldest');
    await order('asc');
    assert.deepEqual([(await sortMenu()).shown, (await sortMenu()).value], ['开播时间 ↑', 'premiere'], 'the direction it has already, chosen again, leaves the list on the order');
    await order('name');
    assert.deepEqual([(await sortMenu()).shown, (await sortMenu()).kept.direction], ['片名 ↑', ''], 'another order begins in its own direction');
    await order('premiere');
    assert.equal((await sortMenu()).shown, '开播时间 ↓');
    await click('.tw-seg [data-view="list"]');
    seen = await view();
    assert.equal(seen.look, 'list');
    assert.equal(await evaluate(`document.querySelectorAll('.tw-line').length`) > 0 && await evaluate(`document.querySelectorAll('.tw-card').length`), 0, 'the list has rows and no cards');
    assert.equal(await evaluate(`document.querySelector('.tw-listhead.on button.on')?.dataset.sort`), 'premiere');
    await click('.tw-listhead button[data-sort="score"]');
    assert.equal((await view()).sort, 'score', 'a column head orders the list');
    const scores = await evaluate(`[...document.querySelectorAll('.tw-line .c-score')].map(node => Number(node.textContent) || 0).slice(0, 8)`);
    assert.deepEqual(scores, [...scores].sort((a, b) => b - a), 'highest score first: ' + scores);
    await shot('03-list');
    // Pressed again the column turns round; works without a score stay at the end.
    const head = () => evaluate(`(() => { const on = document.querySelector('.tw-listhead button.on'); return [on.dataset.sort, on.textContent, on.title, document.activeElement === on]; })()`);
    assert.deepEqual((await head()).slice(0, 3), ['score', '评分 ↓', '改为升序']);
    await click('.tw-listhead button[data-sort="score"]');
    assert.deepEqual((await head()).slice(0, 3), ['score', '评分 ↑', '改为降序']);
    const rising = await evaluate(`[...document.querySelectorAll('.tw-line .c-score')].map(node => Number(node.textContent) || 0).slice(0, 8)`);
    assert.ok(rising[0] > 0, 'no work without a score at the head of the list: ' + rising);
    assert.deepEqual(rising, [...rising].sort((a, b) => a - b), 'lowest score first: ' + rising);
    assert.deepEqual(await evaluate(`fixture.page().shown.slice(-3).map(entry => entry.card.votes >= 50 ? entry.card.score : 0)`), [0, 0, 0]);
    await shot('03-list-rising');
    await evaluate(`(() => { const on = document.querySelector('.tw-listhead button.on'); on.focus(); on.click(); })()`);
    assert.deepEqual(await head(), ['score', '评分 ↓', '改为升序', true], 'turned from the keyboard, the head keeps the focus');
    await evaluate('document.activeElement.blur()');
    await click('.tw-seg [data-view="poster"]');
    await evaluate(`(() => { const sort = document.querySelector('.tw-sort'); sort.value = 'recent'; sort.dispatchEvent(new Event('change', {bubbles: true})); })()`);

    // ---- search on the device ----
    const type = async text => { await evaluate(`(() => { const input = document.querySelector('.tw-search input'); input.focus(); input.value = ${JSON.stringify(text)}; input.dispatchEvent(new Event('input', {bubbles: true})); })()`); await frames(); };
    await type('xinghai');
    seen = await view();
    assert.ok(seen.total >= 1 && seen.total < 34 && seen.focus === '星海旅团', 'pinyin finds a title: ' + JSON.stringify(seen));
    assert.equal(seen.sort, 'match', 'what was typed is ordered by how well it matches');
    assert.deepEqual([(await sortMenu()).shown, (await sortMenu()).ways], ['匹配度', []], 'which has no direction');
    await click('.tw-facet h3 [data-more="tag"]');
    assert.equal(await draftTotal(), seen.total, 'the wall search restricts the draft count');
    const searchedTag = await evaluate("Array.from(document.querySelectorAll('.tw-filters [data-option]')).find(n=>Number(n.querySelector('em').textContent)>0).dataset.option");
    await findOption(searchedTag);
    await click(pick(searchedTag));
    const chosenCount = await draftTotal();
    await click(full + ' [data-filter-apply]');
    const applied = await view();
    assert.deepEqual([applied.selection, applied.text, applied.sort, applied.look, applied.total], [{tag:[searchedTag]}, 'xinghai', 'match', seen.look, chosenCount], 'applying changes only filters');
    await click('.tw-all-filters');
    await click(full + ' [data-filter-reset]');
    await click(full + ' [data-filter-apply]');
    assert.deepEqual([(await view()).selection, (await view()).text], [{}, 'xinghai'], 'reset keeps the query');
    await type('ほしうみ');
    assert.equal((await view()).focus, '星海旅团', 'the original title finds it too');
    const tagName = first[0];
    await type(tagName);
    assert.ok((await texts('.tw-chip.suggest')).some(text => text === '标签：' + tagName), 'a tag that was typed is offered as a filter');
    await click('.tw-chip.suggest[data-facet="tag"]');
    seen = await view();
    assert.deepEqual([seen.selection, seen.text, seen.sort], [{tag: [tagName]}, '', 'recent'], 'taking the offer turns the words into the filter');
    assert.equal(await evaluate(`document.querySelector('.tw-search input').value`), '');
    await click('.tw-reset');
    await evaluate('document.activeElement.blur()');

    // ---- keys walk the wall; the info strip follows ----
    // Nothing has the focus here (the search box gave it up): the keys are the wall's all the same.
    assert.equal(await evaluate('document.activeElement === document.body'), true);
    const start = (await view()).focus, columns = await evaluate('fixture.page().wall.columns');
    await key('ArrowRight', 39);
    seen = await view();
    assert.ok(seen.focus !== start && seen.strip === seen.focus, 'right moves to the next card and the strip with it: ' + JSON.stringify(seen));
    assert.equal(await evaluate(`document.activeElement.classList.contains('tw-card') && document.activeElement.classList.contains('focus')`), true);
    await key('ArrowDown', 40);
    assert.equal(await evaluate('fixture.page().wall.focus'), 1 + columns, 'down keeps the column');
    await key('ArrowLeft', 37); await key('ArrowUp', 38);
    assert.equal((await view()).focus, start);
    assert.equal(await evaluate(`document.querySelector('.tw-strip-summary').textContent.length > 0`), true, 'the strip tells what the work is about');
    // Enter opens the card the strip is about, also with the focus on nothing (a wall made again holds it itself).
    const chosen = await evaluate(`(() => { const p = fixture.page(); document.activeElement.blur(); return {id: p.shown[p.wall.focus].card.id, body: document.activeElement === document.body}; })()`);
    assert.equal(chosen.body, true);
    await key('Enter', 13);
    await wait(`fixture.stack.at(-1).path === '/item'`, 'Enter opens the chosen card');
    assert.equal(await evaluate('fixture.stack.at(-1).params.id'), chosen.id);
    await evaluate('fixture.router.back()');
    await wait('fixture.page()?.wall', 'and back');
    assert.equal((await view()).focus, start, 'with the same card chosen');
    await key('/', 191);
    assert.equal(await evaluate(`document.activeElement === document.querySelector('.tw-search input')`), true, 'the slash goes to the search box');
    await key('Escape', 27);
    assert.equal(await evaluate(`document.activeElement !== document.querySelector('.tw-search input')`), true);

    // ---- Emby's own menu on a work: a right click, the menu key, a long press ----
    const menuOn = await evaluate(`(() => { const p = fixture.page(), card = [...document.querySelectorAll('.tw-canvas .tw-card')].find(node => p.shown[Number(node.dataset.at)].card.unwatched > 0);
        const box = card.getBoundingClientRect(), x = Math.round(box.left + 30), y = Math.round(box.top + 40), event = new MouseEvent('contextmenu', {bubbles: true, cancelable: true, clientX: x, clientY: y});
        const focus = p.wall.focus; card.dispatchEvent(event);
        return {id: card.dataset.id, at: Number(card.dataset.at), kept: event.defaultPrevented, x, y, focus, unwatched: p.shown[Number(card.dataset.at)].card.unwatched}; })()`);
    assert.equal(menuOn.kept, true, 'the web view keeps its own menu to itself');
    await wait('fixture.state.menu', 'Emby was asked for its menu');
    assert.deepEqual(await evaluate('fixture.state.menus'), [{ids: [menuOn.id], type: 'Series', user: 'U', play: true, x: menuOn.x, y: menuOn.y, anchor: menuOn.id}], 'for the work of the card, where the pointer is');
    assert.equal(await evaluate('fixture.page().wall.focus'), menuOn.at, 'the card is the chosen one');
    // While it is open the keys are the menu's: Enter does not open the work underneath.
    await evaluate('document.activeElement.blur()');
    await key('Enter', 13);
    assert.notEqual(await evaluate('fixture.stack.at(-1).path'), '/item');
    // The user marks the show as watched there: the wall reads it from the server at once.
    await evaluate(`(() => { const episodes = fixture.items.filter(item => item.Type === 'Episode' && item.SeriesId === ${JSON.stringify(menuOn.id)} && !item.UserData?.Played);
        window.menuSaved = episodes.map(item => [item.Id, item.UserData]); fixture.state.now += 1000; fixture.watch(...episodes.map(item => item.Id)); fixture.state.menu.choose('markplayed'); })()`);
    await wait(`fixture.page().shelf.index.byId.get(${JSON.stringify(menuOn.id)}).unwatched === 0`, 'what the menu did shows on the card');
    await idle();
    // Opened with the menu key it stands by the card; closed without a choice, nothing is read again.
    const asks = await evaluate(`(() => { const count = fixture.log.length; document.querySelector('.tw-canvas .tw-card').dispatchEvent(new MouseEvent('contextmenu', {bubbles: true, cancelable: true})); return count; })()`);
    await wait('fixture.state.menu', 'the menu once more');
    assert.deepEqual(await evaluate('[fixture.state.menus.length, fixture.state.menus[1].x, fixture.state.menus[1].y, Boolean(fixture.state.menus[1].anchor)]'), [2, null, null, true]);
    await evaluate('fixture.state.menu.close()');
    await wait('!fixture.page().menuFor', 'the menu is closed');
    await frames();
    assert.equal(await evaluate('fixture.log.length'), asks, 'a menu closed without a choice reads nothing');
    // The page is left under an open menu (Emby plays from it) and that menu never answers: back on the wall the keys are heard again,
    // and when the old menu answers at last it does not take the hold of a newer one away.
    const firstCard = "document.querySelector('.tw-canvas .tw-card').dispatchEvent(new MouseEvent('contextmenu', {bubbles: true, cancelable: true}))";
    await evaluate(firstCard);
    await wait('fixture.state.menus.length === 3 && fixture.state.menu', 'a menu that will be left open');
    assert.equal(await evaluate('Boolean(fixture.page().menuFor)'), true);
    await evaluate('(() => { window.menuLeft = fixture.state.menu; const entry = fixture.stack.at(-1); entry.controller.pause(); entry.controller.resume(entry.params, {refresh: false, back: true}); })()');
    assert.equal(await evaluate('Boolean(fixture.page().menuFor)'), false, 'a page that was left does not wait for its menu');
    await idle();
    await evaluate(firstCard);
    await wait('fixture.state.menus.length === 4 && fixture.state.menu', 'a newer menu');
    await evaluate('(() => { window.menuNewer = fixture.state.menu; window.menuLeft.close(); })()');
    await frames();
    assert.equal(await evaluate('Boolean(fixture.page().menuFor)'), true, 'the newer menu keeps the keys');
    await evaluate('window.menuNewer.close()');
    await wait('!fixture.page().menuFor', 'the newer menu is closed');
    await idle();
    // The library is put back as it was for what follows.
    await evaluate(`(() => { fixture.state.now += 1000; fixture.unwatch(window.menuSaved); const p = fixture.page(); p.wall.setFocus(${menuOn.focus}, false); return p.shelf.refresh(true); })()`);
    await wait(`fixture.page().shelf.index.byId.get(${JSON.stringify(menuOn.id)}).unwatched === ${menuOn.unwatched}`, 'the show is unwatched again');
    await idle();

    // ---- a work opens, and plays from where it was left ----
    await click('.tw-preset[data-preset="following"]');
    const following = await evaluate(`(() => { const p = fixture.page(), entry = p.shown[p.wall.focus], card = entry.card; return {id: card.id, name: card.name, next: card.next, unwatched: card.unwatched, button: document.querySelector('.tw-btn.primary').textContent}; })()`);
    assert.match(following.button, /^继续看 (第 \d+ 季 )?第 \d+ 集$/, 'the strip offers the next episode: ' + following.button);
    await evaluate(`fixture.state.positions = {}`);
    await click('.tw-btn.primary');
    await wait('fixture.state.played.length === 1', 'playback was asked for');
    const played = await evaluate('fixture.state.played[0]'), episode = await evaluate(`(() => { const item = fixture.byId(${JSON.stringify(played.ids[0])}); return {series: item.SeriesId, number: item.IndexNumber, season: item.ParentIndexNumber, played: Boolean(item.UserData?.Played)}; })()`);
    assert.deepEqual([played.serverId, played.fullscreen, episode.number, episode.played], ['S', true, following.next.e, false], 'the next episode not watched yet: ' + JSON.stringify([played, episode, following]));
    // The top bar's count, filters and scroll survive a visit to the work's own page.
    await evaluate(`fixture.page().wall.scroll.scrollTop = 0`);
    await click('.tw-preset[data-preset="following"]');
    await size(1440, 560);
    await frames();
    const far = await evaluate(`(() => { const p = fixture.page(), at = p.shown.length - 3; p.wall.setFocus(at, true); return {name: p.shown[at].card.name, id: p.shown[at].card.id, top: Math.round(p.wall.scroll.scrollTop)}; })()`);
    assert.ok(far.top > 200, 'the wall scrolled to the card: ' + JSON.stringify(far));
    const before = far.top;
    await evaluate(`document.querySelector('.tw-card.focus').click()`);
    await wait(`fixture.stack.at(-1).path === '/item'`, 'the card opens the work\'s own page');
    assert.equal(await evaluate('fixture.stack.at(-1).params.id'), far.id);
    assert.equal(await evaluate(`document.body.classList.contains('tigerest-wall-active')`), false, 'Emby\'s header is back on its own pages');
    // The user watches an episode there; back on the wall only that is read again.
    const watched = await evaluate(`(() => { const card = fixture.store.shelves.get('11').index.byId.get(${JSON.stringify(far.id)}); const episode = fixture.items.find(item => item.Type === 'Episode' && item.SeriesId === card.id && item.ParentIndexNumber > 0 && item.IndexNumber > 0 && !item.UserData?.Played);
        if (episode) fixture.watch(episode.Id); return {had: card.unwatched, watched: card.watched, any: Boolean(episode), episode: episode && [episode.Id, episode.ParentIndexNumber, episode.IndexNumber, episode.PremiereDate]}; })()`);
    const asked = await evaluate('fixture.log.length');
    await evaluate(`fixture.state.now += 25e3`);
    await evaluate('fixture.router.back()');
    await idle();
    seen = await view();
    assert.deepEqual([seen.top, seen.focus, seen.entering], [before, far.name, 0], 'the wall is where it was left, without an entrance: ' + JSON.stringify(seen));
    if (watched.any) assert.equal(await evaluate(`fixture.page().shelf.index.byId.get(${JSON.stringify(far.id)}).watched`), watched.watched + 1, 'what was watched meanwhile shows on the card: '
        + JSON.stringify([watched, await evaluate(`[fixture.page().shelf.rows.episodes.get(${JSON.stringify(watched.episode[0])})?.v, fixture.page().shelf.meta, fixture.page().shelf.checked, fixture.state.now, fixture.log.slice(${asked})]`)]));
    const reread = await evaluate(`fixture.log.slice(${asked}).map(query => query.IncludeItemTypes + (query.Limit === '0' ? ' count' : ''))`);
    assert.ok(reread.length > 0 && reread.length <= 12, 'only what changed is read: ' + reread.join(', '));
    // Emby drops pages that are far behind; the wall made again stands where it stood.
    await click('.tw-preset[data-preset="partly"]');
    const kept = await evaluate(`(() => { const p = fixture.page(), at = Math.min(p.shown.length - 1, 9); p.wall.setFocus(at, true); return {id: p.shown[at].card.id, name: p.shown[at].card.name, top: Math.round(p.wall.scroll.scrollTop), total: p.shown.length}; })()`);
    await evaluate(`document.querySelector('.tw-card.focus').click()`);
    await wait(`fixture.stack.at(-1).path === '/item'`, 'the second work opens');
    await evaluate('fixture.dropHidden(); fixture.router.back()');
    await wait('fixture.page()?.wall', 'the wall is made again');
    seen = await view();
    assert.deepEqual([seen.selection, seen.sort, seen.total, seen.focus, seen.top, seen.entering], [{my: ['following', 'shelved']}, 'played', kept.total, kept.name, kept.top, 0], 'filters, order, place and focus come back: ' + JSON.stringify(seen));
    // Opening the library afresh starts from its own view.
    await evaluate('fixture.fresh(0)');
    await wait('fixture.page()?.wall', 'the wall again');
    await key('Shift', 16);
    seen = await view();
    assert.deepEqual([seen.selection, seen.sort, seen.top], [{}, 'recent', 0], 'a new visit does not start in the old filters');
    // The wall of the earlier visit was dropped behind this one.
    assert.deepEqual(await evaluate(`[document.body.classList.contains('tigerest-wall-active'), getComputedStyle(document.querySelector('.skinHeader')).display, document.querySelectorAll('.tgw').length]`), [true, 'none', 1],
        'a wall that is dropped later leaves the window to the one on show');
    await size(1440, 900);
    await frames();

    // ---- the schedule ----
    assert.deepEqual(await texts('.tw-link'), ['新番时间表']);
    await click('.tw-link[data-page="schedule"]');
    await wait(`document.querySelectorAll('.sc-day').length === 7`, 'seven days');
    await wait(`fixture.backend.some(call => call.path.startsWith('/anime/schedule'))`, 'the backend\'s list for the quarter is asked for');
    await wait(`document.querySelectorAll('.sc-item').length > 0 && document.querySelector('.tw-toggle[data-toggle="all"]')`, 'what airs this week, as the backend lists it');
    await key('Shift', 16);
    const week = await evaluate(`({days: [...document.querySelectorAll('.sc-day h3')].map(node => node.firstChild.textContent), today: document.querySelector('.sc-day.today h3')?.textContent, items: document.querySelectorAll('.sc-item').length,
        absent: document.querySelectorAll('.sc-item.absent').length, mine: document.querySelectorAll('.sc-item.mine').length, title: document.querySelector('.tw-brand b').textContent, toggles: [...document.querySelectorAll('.tw-toggle')].map(node => node.textContent.trim())})`);
    assert.deepEqual(week.days, ['周一', '周二', '周三', '周四', '周五', '周六', '周日']);
    assert.match(week.today, /周三.*今天/, 'the day the cases are set on');
    // No home was opened before: an empty day has its picture all the same.
    assert.deepEqual(await evaluate(`['today-off', 'week-off-1', 'week-off-2'].map(name => getComputedStyle(document.documentElement).getPropertyValue('--tg-art-' + name).includes('/' + name + '.png'))`), [true, true, true]);
    assert.deepEqual([week.title, week.absent, week.toggles], ['新番时间表', 0, ['只看我在追的', '展示全部当季新番', '回海报墙']], 'only what the library holds, until asked: ' + JSON.stringify(week));
    // A plain frame in the colour of today said nothing about what it marks.
    const marks = await evaluate(`[...document.querySelectorAll('.sc-item')].map(node => [node.classList.contains('mine'), node.querySelector('.sc-mine')?.textContent || ''])`);
    assert.ok(marks.some(([mine]) => mine) && marks.every(([mine, tag]) => tag === (mine ? '在追' : '')), 'what is being followed says so: ' + JSON.stringify(marks));
    await shot('04-schedule');
    // A window too narrow for seven readable days (a tablet held upright) scrolls sideways, today in view.
    await size(834, 1100);
    await click('.tw-toggle[data-page="wall"]');
    await wait('fixture.page()?.wall', 'the wall, in a narrower window');
    await click('.tw-link[data-page="schedule"]');
    await wait(`document.querySelectorAll('.sc-day').length === 7 && document.querySelectorAll('.sc-item').length > 0`, 'the schedule in a narrower window');
    await key('Shift', 16);
    const upright = await evaluate(`(() => { const grid = document.querySelector('.sc-grid'), today = document.querySelector('.sc-day.today').getBoundingClientRect(), name = document.querySelector('.sc-item b').getBoundingClientRect();
        return {window: innerWidth, days: [...document.querySelectorAll('.sc-day')].map(node => Math.round(node.getBoundingClientRect().width)), sideways: grid.scrollWidth > grid.clientWidth, today: [Math.round(today.left), Math.round(today.right)],
            name: Math.round(name.width), page: document.documentElement.scrollWidth}; })()`);
    assert.ok(upright.days.every(width => width >= 160) && upright.sideways && upright.today[0] >= 0 && upright.today[1] <= upright.window && upright.name >= 60 && upright.page <= upright.window,
        'seven days of a readable width, the page itself no wider than the window: ' + JSON.stringify(upright));
    await shot('04-schedule-upright');
    await size(1440, 900);
    await frames();
    assert.equal(await evaluate(`document.querySelector('.sc-grid').scrollWidth <= document.querySelector('.sc-grid').clientWidth`), true, 'and all seven side by side again in a wide one');
    await click('.tw-toggle[data-toggle="all"]');
    const all = await evaluate(`({items: document.querySelectorAll('.sc-item').length, absent: document.querySelectorAll('.sc-item.absent').length, pictures: [...document.querySelectorAll('.sc-item.absent img')].map(node => new URL(node.src).pathname).slice(0, 2)})`);
    assert.ok(all.absent > 0 && all.items > week.items, 'the whole quarter, greyed where the library has none: ' + JSON.stringify(all));
    assert.ok(all.pictures.every(one => one.startsWith('/community/v1/anime/images/')), 'their pictures come through the backend: ' + all.pictures);
    await evaluate(`document.querySelector('.sc-item.absent').click()`);
    await frames();
    assert.equal(await evaluate(`document.querySelector('.tw-strip-progress').textContent`), '片库里没有这部');
    assert.equal(await evaluate(`fixture.stack.at(-1).path`), '/plugins/tigerest-anime-wall/wall.html', 'what the library does not hold opens nothing');
    await click('.tw-toggle[data-toggle="mine"]');
    assert.equal(await evaluate(`document.querySelectorAll('.sc-item:not(.mine)').length`), 0, 'only what is being followed');
    // A directly opened library is not part of a home transition. Use the
    // actual WebView back entry point before the host pops its history.
    assert.equal(await evaluate('TigerestHomeMotion.handleNativeBack()'), true);
    await wait(`fixture.page().state.page === 'wall' && fixture.page().wall`, 'back on the wall');
    assert.equal(await evaluate('TigerestHomeMotion.handleNativeBack()'), false, 'on the wall Back is Emby\'s');
    await key('Shift', 16);
    // A schedule entry the library holds opens that work.
    await evaluate('Object.assign(fixture.page().state, {mine: false, all: false})');
    await click('.tw-link[data-page="schedule"]');
    await wait(`document.querySelectorAll('.sc-item[data-id]').length > 0`, 'entries of the library');
    await key('Shift', 16);
    const entry = await evaluate(`document.querySelector('.sc-item[data-id]').dataset.id`);
    await evaluate(`document.querySelector('.sc-item[data-id]').click()`);
    await wait(`fixture.stack.at(-1).path === '/item'`, 'a schedule entry opens its work');
    assert.equal(await evaluate('fixture.stack.at(-1).params.id'), entry);
    await evaluate('fixture.dropHidden(); fixture.router.back()');
    await wait(`fixture.page()?.state?.page === 'schedule' && document.querySelectorAll('.sc-day').length === 7`, 'back on the schedule');
    await key('Shift', 16);
    // The strip turns to an entry the mouse rests on, and keeps it while the mouse crosses
    // other entries on its way to the strip's buttons, however slowly.
    const [one, two] = await evaluate(`(() => { const seen = new Set(), out = []; for (const node of document.querySelectorAll('.sc-item[data-id]')) if (!seen.has(node.dataset.id)) { seen.add(node.dataset.id); out.push({at: node.dataset.sc, id: node.dataset.id}); } return out; })()`);
    assert.ok(one && two, 'two works of the library on the schedule');
    const mouse = (type, at, {dy = 0, to = ''} = {}) => evaluate(`(() => { const node = document.querySelector('[data-sc="${at}"]'), box = node.getBoundingClientRect();
        node.dispatchEvent(new PointerEvent(${JSON.stringify(type)}, {bubbles: true, pointerType: 'mouse', clientX: box.left + box.width / 2, clientY: box.top + 4 + ${dy}, relatedTarget: ${to ? `document.querySelector(${JSON.stringify(to)})` : 'null'}})); })()`);
    const pause = ms => new Promise(done => setTimeout(done, ms));
    const shownOnStrip = () => evaluate(`(() => { const p = fixture.page(), focus = document.querySelectorAll('.sc-item.focus'); return {id: p.peeked?.card.id, focus: focus.length === 1 ? focus[0].dataset.sc : focus.length, button: Boolean(document.querySelector('.tw-strip .tw-btn.primary'))}; })()`);
    await mouse('pointerover', one.at);
    await pause(120);
    assert.notEqual((await shownOnStrip()).id, one.id, 'not at once');
    await pause(320);
    assert.deepEqual(await shownOnStrip(), {id: one.id, focus: one.at, button: true}, 'the entry the mouse rests on');
    await mouse('pointerout', one.at, {to: `[data-sc="${two.at}"]`});
    await mouse('pointerover', two.at);
    await pause(90);
    await mouse('pointerout', two.at, {to: '.tw-strip'});
    await pause(420);
    assert.equal((await shownOnStrip()).id, one.id, 'an entry the mouse only passed keeps the strip as it was');
    await mouse('pointerover', two.at);
    for (let step = 1; step <= 5; step++) { await pause(110); await mouse('pointermove', two.at, {dy: step * 11}); }
    await mouse('pointerout', two.at, {to: '.tw-strip'});
    await pause(420);
    assert.equal((await shownOnStrip()).id, one.id, 'and so does one it crossed slowly');
    await mouse('pointerover', two.at);
    await pause(100);
    await mouse('pointermove', two.at, {dy: 3});
    await pause(330);
    assert.deepEqual(await shownOnStrip(), {id: two.id, focus: two.at, button: true}, 'a hand that only trembles is at rest');
    assert.equal(await evaluate('TigerestAnimeWall.back()'), true);
    await wait(`fixture.page().wall`, 'and from there on the wall');
    await key('Shift', 16);

    // ---- 3.3.6: no 原版视图 button; switching the wall off (below) still leads to Emby's own page ----
    assert.equal(await evaluate(`document.querySelectorAll('.tgw [data-act="original"], .tgw .tw-link.ghost').length`), 0, 'the wall offers no original-view button');
    assert.equal(await evaluate(`[...document.querySelectorAll('.tgw button')].some(button => button.textContent.includes('原版视图'))`), false, 'nor any button by that name');

    // ---- a library of films ----
    await evaluate('fixture.fresh(1)');
    await wait('fixture.page()?.wall', 'the wall of films');
    await key('Shift', 16);
    await idle();
    seen = await view();
    assert.equal(seen.total, 14);
    assert.match(seen.brand, /^Library动画电影14 部$/, seen.brand);
    assert.deepEqual(await texts('.tw-link'), [], 'films have no schedule');
    assert.deepEqual(await texts('.tw-preset'), ['没看过的高分' + await evaluate(`fixture.page().current.presets.find(one => one.key === 'unseen').count`), '最近入库', '随机一部']);
    const film = await evaluate(`(() => { const p = fixture.page(), card = p.shown[p.wall.focus].card; return {id: card.id, button: document.querySelector('.tw-btn.primary').textContent, watched: card.watched}; })()`);
    assert.equal(film.button, film.watched ? '再看一遍' : '播放');
    await click('.tw-btn.primary');
    await wait('fixture.state.played.length === 2', 'the film plays');
    assert.deepEqual(await evaluate('fixture.state.played[1].ids'), [film.id]);
    await shot('05-films');

    // ---- a phone ----
    await size(390, 780);
    // A phone keeps a strip clear at the bottom for its gesture bar (the Android client says how much; elsewhere the test does).
    if (!process.env.TIGEREST_ANDROID_FIXTURE) await evaluate(`document.documentElement.style.setProperty('--tgs-safe-bottom', '24px')`);
    // The narrow layout hides the persistent rail and uses the same draft
    // editor as desktop, entirely within the device's gesture-safe bounds.
    const sheet = `(() => { const dialog=document.querySelector('.tw-filters[open]'), box=dialog?.getBoundingClientRect();
        return {columns:fixture.page().wall.columns, rail:getComputedStyle(document.querySelector('.tw-rail')).display, top:box?.top, bottom:box?.bottom, window:[innerWidth,innerHeight],
            clear:parseFloat(getComputedStyle(document.querySelector('.tgw')).paddingBottom), inside:dialog&&dialog.scrollWidth<=dialog.clientWidth+1,
            button:getComputedStyle(document.querySelector('.tw-filter-button')).display, overflow:document.documentElement.scrollWidth}; })()`;
    await wait(`innerWidth === 390 && fixture.page().wall.columns === 3`, 'the window became a phone');
    const phone = await evaluate(sheet);
    assert.ok(phone.columns === 3 && phone.rail === 'none' && phone.button !== 'none' && phone.overflow <= 390, 'three columns and the filters in a sheet: ' + JSON.stringify(phone));
    const beforeSheet = await view();
    await click('.tw-filter-button');
    await wait(`document.querySelector('.tw-filters[open]') && !document.querySelector('.tw-filters').getAnimations().length`, 'the sheet comes up');
    const raised = await evaluate(sheet);
    assert.ok(raised.top > 0 && raised.top < raised.bottom && raised.clear > 0 && raised.bottom <= raised.window[1] - raised.clear && raised.inside,
        'the filter sheet and its buttons stay clear of the gesture bar: ' + JSON.stringify(raised));
    await click(full + ' [data-filter-group="tag"]');
    await click(full + ' [data-option]');
    await shot('06-phone-filters');
    assert.equal(await evaluate('TigerestHomeMotion.handleNativeBack()'), true, 'Back closes the sheet first');
    await wait(`!document.querySelector('.tw-filters')`, 'the panel has gone');
    assert.deepEqual((await view()).selection, beforeSheet.selection, 'back leaves no partial changes on a phone');
    // Only the rows near the window are in the page.
    await evaluate('fixture.fresh(0)');
    await wait('fixture.page()?.wall', 'the wall on a phone');
    await largeTagIndex();
    await evaluate(`(() => {
        const p = fixture.page();
        p.state.selection = {tag: Array.from({length:30}, (_,i)=>'extra'+(3470+i))};
        p.refresh();
    })()`);
    await frames();
    assert.ok(await evaluate(`(() => {
        const chips=document.querySelector('.tw-chips'), strip=document.querySelector('.tw-strip');
        return fixture.page().shown.length===1 && chips.getBoundingClientRect().bottom+175<=strip.getBoundingClientRect().top;
    })()`), 'a large selection leaves room for the first row on a phone');
    await click('.tw-chip[data-more="tag"]');
    assert.equal(await evaluate("document.querySelector('.tw-filters nav [aria-pressed=true] em').textContent"), '30');
    await click(full + ' [data-filter-clear]');
    await click(full + ' [data-filter-apply]');
    assert.equal((await view()).total, 34);
    await evaluate('fixture.restoreTags()');
    await evaluate('fixture.page().refresh()');
    await key('Shift', 16);
    await idle();
    // The top of the page (bar, presets, chips) goes away with the wall, at its pace, and comes back as soon as it scrolls back.
    // Each step is read before the scroller can say it has stopped, which sends the top on (below).
    const lid = `(() => { const wall = fixture.page().wall, scroll = wall.scroll, parts = ['.tw-top', '.tw-chips'].map(s => document.querySelector(s).getBoundingClientRect()), card = document.querySelector('.tw-card[data-at="0"]')?.getBoundingClientRect();
        return {inset: wall.inset, scroller: Math.round(scroll.getBoundingClientRect().top), app: Math.round(document.querySelector('.tw').getBoundingClientRect().top), top: Math.round(parts[0].top), bottom: Math.round(parts[1].bottom),
            card: card ? Math.round(card.top) : null, over: document.querySelector('.tw-top').classList.contains('tw-over')}; })()`;
    const scrollTo = top => evaluate(`(() => { const page = fixture.page(); page.wall.scroll.scrollTop = ${top}; page.tuck.scrolled(); page.wall.draw(); return ${lid}; })()`);
    const settled = (selector, edge, at) => `(() => { const part = document.querySelector('${selector}'); return Math.round(part.getBoundingClientRect().${edge}) ${at} && !part.getAnimations().length; })()`;
    await wait(`![...document.querySelectorAll('.tw-card')].some(card => card.getAnimations({subtree: true}).some(motion => motion.effect?.getComputedTiming().endTime < Infinity))`, 'the cards have come in');
    const rest = await evaluate(lid);
    assert.ok(rest.inset > 150 && rest.inset === rest.bottom - rest.app && rest.scroller === rest.app && rest.top === rest.app && rest.card >= rest.bottom && !rest.over,
        'on a phone the wall reaches up under the top of the page and begins below it: ' + JSON.stringify(rest));
    const along = await scrollTo(100);
    assert.ok(along.top === rest.top - 100 && along.card === rest.card - 100 && along.bottom === rest.bottom - 100, 'the top goes up with the wall: ' + JSON.stringify(along));
    const gone = await scrollTo(1200);
    assert.ok(gone.bottom <= gone.app, 'and out of sight once the wall has gone that far: ' + JSON.stringify(gone));
    const back = await scrollTo(1160);
    assert.ok(back.bottom === back.app + 40 && back.over, 'scrolled back, it comes back as far, over the cards with a ground of its own: ' + JSON.stringify(back));
    // Stopped part of the way, it goes on the way the wall last went (the scroller says when it stops; without that, a moment after).
    await evaluate('fixture.page().tuck.settle()');
    await wait(settled('.tw-top', 'top', '=== ' + rest.app), 'stopped on the way back, it comes back all the way');
    assert.equal((await scrollTo(1260)).top, rest.app - 100, 'going down again, it goes again');
    await evaluate('fixture.page().tuck.settle()');
    await wait(settled('.tw-chips', 'bottom', '<= ' + rest.app), 'stopped on the way down, it goes all the way');
    await scrollTo(1100);
    await shot('07-phone-over');
    // The search box with the focus keeps the top in sight.
    await evaluate(`document.querySelector('.tw-search input').focus()`);
    await wait(settled('.tw-top', 'top', '=== ' + rest.app), 'the search box brings the top back when it gets the focus');
    assert.equal((await scrollTo(1600)).top, rest.app, 'and keeps it while it has it');
    await evaluate(`document.querySelector('.tw-search input').blur()`);
    const home = await scrollTo(0);
    assert.ok(home.top === rest.app && !home.over, 'back at the beginning the top is where it was: ' + JSON.stringify(home));
    // The first row comes into view again, and rises into its place below the top.
    await wait(`(() => { const card = document.querySelector('.tw-card[data-at="0"]'); return card && !card.getAnimations({subtree: true}).some(motion => motion.effect?.getComputedTiming().endTime < Infinity) && Math.round(card.getBoundingClientRect().top) === ${rest.card}; })()`, 'and so is the first row');
    // Scrolled for real, with the wheel: the top goes with the page, and a short way back brings all of it back once the
    // scroller has come to rest. (Android's web view takes no synthetic wheel; a real finger does it there, further down.)
    if (!process.env.TIGEREST_ANDROID_FIXTURE) {
        // The client's own web engine never finishes a synthesized gesture; it does take the wheel itself, a notch at a time.
        const swipe = embedded ? async (y, distance) => { for (let left = Math.abs(distance); left > 0; left -= 120) await call('Input.dispatchMouseEvent', {type: 'mouseWheel', x: 195, y, deltaX: 0, deltaY: -Math.sign(distance) * Math.min(120, left)}); }
            : (y, distance) => call('Input.synthesizeScrollGesture', {x: 195, y, yDistance: distance, speed: 1200, gestureSourceType: 'mouse'});
        await swipe(400, -480);
        await wait(settled('.tw-chips', 'bottom', '<= ' + rest.app) + ' && fixture.page().wall.scroll.scrollTop >= 400', 'scrolled down, the top goes with the page');
        await swipe(400, 90);
        await wait(settled('.tw-top', 'top', '=== ' + rest.app) + ' && fixture.page().wall.scroll.scrollTop < 400', 'a short way back brings all of it back');
    }
    // A work opened from the wall and back: the top is as it was left, gone or there, whether Emby kept the page or it is made again.
    for (const [far, dropped, there] of [[1200, false, false], [1200, true, false], [1400, false, true]]) {
        await scrollTo(far);
        if (there) await evaluate('fixture.page().tuck.set(0, false)');
        const left = await evaluate(lid);
        // A card in sight: below the top of the page where that is, above the strip.
        await evaluate(`(() => { const floor = Math.max(document.querySelector('.tw').getBoundingClientRect().top, document.querySelector('.tw-chips').getBoundingClientRect().bottom), ceiling = document.querySelector('.tw-strip').getBoundingClientRect().top;
            [...document.querySelectorAll('.tw-card')].find(card => { const box = card.getBoundingClientRect(); return box.bottom > floor + 40 && box.top < ceiling - 40; }).click(); })()`);
        await wait(`fixture.stack.at(-1).path === '/item'`, 'a work opens from the phone\'s wall');
        await frames();
        await evaluate(`${dropped ? 'fixture.dropHidden(); ' : ''}fixture.router.back()`);
        await wait(`fixture.page()?.wall && fixture.stack.at(-1).path !== '/item' && !document.querySelector('.tw-top').getAnimations().length`, 'back on the wall');
        await frames();
        const again = {...await evaluate(lid), at: Math.round(await evaluate('fixture.page().wall.scroll.scrollTop'))};
        assert.ok(again.top === left.top && again.inset === left.inset && again.at === far,
            `back from a work (the page ${dropped ? 'made again' : 'kept'}) the top is as it was left: ` + JSON.stringify({far, left, again}));
    }
    await scrollTo(0);
    await frames();
    await shot('07-phone-top');
    const virtual = await evaluate(`(() => { const p = fixture.page(), wall = p.wall, first = document.querySelectorAll('.tw-card').length; wall.scroll.scrollTop = wall.scroll.scrollHeight; wall.draw();
        return {total: p.shown.length, first, rows: wall.rows.length, after: document.querySelectorAll('.tw-card').length, last: Boolean(document.querySelector('.tw-card[data-at="' + (p.shown.length - 1) + '"]')), head: Boolean(document.querySelector('.tw-card[data-at="0"]'))}; })()`);
    assert.ok(virtual.first < virtual.total && virtual.last && !virtual.head, 'the wall draws the rows in view: ' + JSON.stringify(virtual));
    await shot('07-phone');
    // The schedule on a phone: its bar and the week's summary go away with the days in the same way, and the days' names stay right below them.
    await click('.tw-link[data-page="schedule"]');
    const resting = `!document.querySelector('.tgw').getAnimations({subtree: true}).some(motion => motion.playState !== 'finished' && motion.effect?.getComputedTiming().endTime < Infinity)`;
    await wait(`fixture.page().state.page === 'schedule' && document.querySelectorAll('.sc-day').length === 7 && document.querySelectorAll('.sc-item').length > 0 && ${resting}`, 'the schedule on a phone');
    await evaluate(`(() => {
        const actions = Array.from(document.querySelectorAll('.tw-top .tw-host'));
        const hidden = actions.map(button => button.hidden);
        fixture.restoreActions = () => actions.forEach((button, i) => {button.hidden = hidden[i];});
        actions.forEach(button => {button.hidden = false;});
        if (!actions[0].textContent) actions[0].textContent = '消息 · 99+';
    })()`);
    await frames();
    const fit = await evaluate(`(() => {
        const title = document.querySelector('.tw-brand b'), toggles = [...document.querySelectorAll('.tw-toggle[data-toggle]')];
        return {title:title.scrollWidth<=title.clientWidth+1, secondRow:toggles.every(n=>n.getBoundingClientRect().top>title.getBoundingClientRect().bottom),
            together:Math.abs(toggles[0].getBoundingClientRect().top-toggles[1].getBoundingClientRect().top)<1,
            fallback:!!document.querySelector('#tigerest-update-button.tg-update-fallback')?.getClientRects().length};
    })()`);
    assert.deepEqual(fit, {title:true,secondRow:true,together:true,fallback:false}, 'schedule switches do not squeeze out the phone title');
    await evaluate('fixture.restoreActions()');
    await click('.sc-time-help');
    assert.ok(await evaluate("document.querySelector('.sc-summary small').offsetHeight > 0"), 'time explanation opens');
    await click('.sc-time-help');
    await wait(`!document.querySelector('.sc-summary small').offsetHeight && ${resting}`, 'time explanation folds');
    // The end of a season: what has finished is one line, and unfolded it scrolls by itself, below the days.
    assert.equal(await evaluate(`document.querySelector('.sc-beside').clientHeight < 60 && !document.querySelector('.sc-shelf')`), true, 'folded, what has finished takes one line');
    await click('.sc-fold[data-beside="finished"]');
    await wait(`document.querySelector('.sc-fold[data-beside="finished"][aria-expanded="true"]') === document.activeElement && document.querySelectorAll('.sc-shelf .sc-item').length > 0`, 'a press shows the works, and the button keeps the focus');
    assert.ok(await evaluate(`(() => {
        const shelf=document.querySelector('.sc-shelf'), before=shelf.innerHTML, grid=document.querySelector('.sc-grid');
        try {
            shelf.innerHTML=Array.from({length:90},()=>shelf.firstElementChild.outerHTML).join('');
            shelf.scrollTop=shelf.scrollHeight;
            return grid.clientHeight>160 && shelf.scrollTop>0 && shelf.scrollHeight-shelf.scrollTop<=shelf.clientHeight+1;
        } finally { shelf.innerHTML=before; shelf.scrollTop=0; }
    })()`), 'a long end-of-season list stays readable without pushing the phone schedule out of view');
    await shot('08-phone-schedule-finished');
    await click('.sc-fold[data-beside="finished"]');
    await wait(`!document.querySelector('.sc-shelf') && ${resting}`, 'and another puts them away');
    // A week with more on it than the window holds.
    await evaluate(`document.head.insertAdjacentHTML('beforeend', '<style id="test-long-week">.tgw .sc-day { min-height: 1800px; }</style>')`);
    await frames();
    const days = `(() => { const p = fixture.page(), grid = document.querySelector('.sc-grid'), port = grid.getBoundingClientRect(), today = document.querySelector('.sc-day.today').getBoundingClientRect();
        return {inset: p.tuck.height, scrolled: Math.round(grid.scrollTop), app: Math.round(document.querySelector('.tw').getBoundingClientRect().top), grid: Math.round(port.top), top: Math.round(document.querySelector('.tw-top').getBoundingClientRect().top),
            bottom: Math.round(document.querySelector('.sc-summary').getBoundingClientRect().bottom), names: [...new Set([...document.querySelectorAll('.sc-day h3')].map(name => Math.round(name.getBoundingClientRect().top)))],
            middle: Math.round(today.left + today.width / 2 - port.left - grid.clientLeft - grid.clientWidth / 2), over: document.querySelector('.tw-top').classList.contains('tw-over')}; })()`;
    const scrollDays = top => evaluate(`(() => { document.querySelector('.sc-grid').scrollTop = ${top}; fixture.page().tuck.scrolled(); return ${days}; })()`);
    // At fractional display scales, each part can round up even though
    // their combined height rounds down. The top must still tuck flush.
    await evaluate(`document.head.insertAdjacentHTML('beforeend','<style id="test-fractional-bar">.tgw .tw-top { height:112.625px } .tgw .sc-summary { height:64.625px }</style>')`);
    await frames();
    const fractional = await evaluate(days);
    assert.ok(fractional.grid === fractional.app && fractional.inset === fractional.bottom - fractional.app
        && fractional.names[0] === fractional.bottom, 'the full bar is measured before rounding: ' + JSON.stringify(fractional));
    await evaluate("document.getElementById('test-fractional-bar').remove()");
    await frames();
    const opened = await evaluate(days);
    assert.ok(opened.inset > 100 && opened.inset === opened.bottom - opened.app && opened.grid === opened.app && opened.top === opened.app && opened.scrolled === 0 && !opened.over
        && opened.names.length === 1 && opened.names[0] === opened.bottom && Math.abs(opened.middle) <= 2,
        'on a phone the days reach up under the bar and the summary and begin below them, today in the middle: ' + JSON.stringify(opened));
    await shot('08-phone-schedule-top');
    const down = await scrollDays(100);
    assert.ok(down.top === opened.top - 100 && down.bottom === opened.bottom - 100 && down.names.length === 1 && down.names[0] === down.bottom,
        'the bar and the summary go up with the days, the days\' names right below them: ' + JSON.stringify(down));
    const away = await scrollDays(1200);
    assert.ok(away.bottom <= away.app && away.names[0] === away.app, 'and out of sight once the days have gone that far, the names at the top: ' + JSON.stringify(away));
    const pulled = await scrollDays(1160);
    assert.ok(pulled.bottom === pulled.app + 40 && pulled.names[0] === pulled.bottom && pulled.over, 'scrolled back, they come back as far, the names below them: ' + JSON.stringify(pulled));
    await evaluate('fixture.page().tuck.settle()');
    await wait(`(() => { const d = ${days}; return d.top === d.app && d.names[0] === d.bottom && ${resting}; })()`, 'stopped on the way back, the bar and the summary come back all the way, the names with them');
    await scrollDays(1300);
    await evaluate('fixture.page().tuck.settle()');
    await wait(`(() => { const d = ${days}; return d.bottom <= d.app && d.names[0] === d.app && ${resting}; })()`, 'stopped on the way down, they go all the way');
    await shot('08-phone-schedule');
    // A swipe to the next day leaves the top as it is.
    const sideways = await evaluate(`(() => { const grid = document.querySelector('.sc-grid'), before = grid.scrollLeft; grid.scrollLeft += grid.clientWidth; fixture.page().tuck.scrolled(); return {moved: grid.scrollLeft !== before, hidden: fixture.page().tuck.hidden, ...${days}}; })()`);
    assert.ok(sideways.moved && sideways.hidden === sideways.inset && sideways.names[0] === sideways.app, 'a swipe to another day leaves the top where it is: ' + JSON.stringify(sideways));
    // A work opened from the schedule and back: the top as it was left when Emby kept the page; made again, the schedule begins at its top.
    for (const dropped of [false, true]) {
        const left = await evaluate(days);
        await evaluate(`document.querySelector('.sc-item[data-id]').click()`);
        await wait(`fixture.stack.at(-1).path === '/item'`, 'a work opens from the phone\'s schedule');
        await frames();
        await evaluate(`${dropped ? 'fixture.dropHidden(); ' : ''}fixture.router.back()`);
        await wait(`fixture.page()?.state?.page === 'schedule' && fixture.stack.at(-1).path !== '/item' && document.querySelectorAll('.sc-day').length === 7 && ${resting}`, 'back on the phone\'s schedule');
        await frames();
        const again = await evaluate(days);
        assert.ok(dropped ? again.top === again.app && again.scrolled === 0 && again.names[0] === again.bottom : again.top === left.top && again.scrolled === left.scrolled && again.names[0] === left.names[0],
            `back from a work (the schedule ${dropped ? 'made again' : 'kept'}): ` + JSON.stringify({left, again}));
    }
    await evaluate(`document.getElementById('test-long-week').remove()`);
    assert.equal(await evaluate('TigerestHomeMotion.handleNativeBack()'), true, 'Back leaves the phone\'s schedule');
    await wait(`fixture.page().state.page === 'wall' && fixture.page().wall && ${resting}`, 'back on the phone\'s wall');
    await evaluate(`document.documentElement.style.removeProperty('--tgs-safe-bottom')`);
    await size(1440, 900);
    await frames();
    await wait(`fixture.page().wall.inset === 0 && !fixture.page().wall.scroll.style.paddingTop && !document.querySelector('.tw-top').style.translate`, 'a wide window keeps the top of the page in its place');

    // ---- a finger held on a poster (the Android client only: a real touch, on the device's own window) ----
    // Android's web view reports a long press as a right click, so Emby's menu opens for the work under the finger,
    // and the press is not a tap as well.
    if (process.env.TIGEREST_ANDROID_FIXTURE) {
        const adb = require('../android/tests/cdp.cjs').run;
        await call('Emulation.clearDeviceMetricsOverride');
        await wait(`innerWidth < 1440 && fixture.page().wall && !document.querySelector('.tw-rail').getAnimations().length`, 'the device has its own window again').catch(() => {});
        await idle();
        const held = await evaluate(`(() => { const p = fixture.page(); p.wall.scroll.scrollTop = 0; p.wall.draw();
            const card = [...document.querySelectorAll('.tw-canvas .tw-card')].find(node => { const box = node.getBoundingClientRect(); return box.top > 100 && box.bottom < innerHeight - 120; });
            const box = card.querySelector('.tw-poster').getBoundingClientRect();
            return {id: card.dataset.id, x: Math.round((box.left + box.width / 2) * devicePixelRatio), y: Math.round((box.top + box.height / 2) * devicePixelRatio), menus: fixture.state.menus.length, path: fixture.stack.at(-1).path,
                window: [innerWidth, innerHeight, devicePixelRatio]}; })()`);
        console.log('a finger is held on a poster at ' + held.x + ',' + held.y + ' of a window ' + held.window.join(' x '));
        adb('shell', 'input', 'swipe', String(held.x), String(held.y), String(held.x), String(held.y), '900');
        await wait(`fixture.state.menus.length === ${held.menus + 1} && fixture.state.menu`, 'a held finger asks Emby for its menu', 6000);
        assert.deepEqual(await evaluate('[fixture.state.menus.at(-1).ids[0], fixture.stack.at(-1).path]'), [held.id, held.path], 'the menu of the work under the finger, and the press opened nothing');
        await evaluate('fixture.state.menu.close()');
        await wait('!fixture.page().menuFor', 'that menu is closed');
        // A finger drags the wall up: the top of the page goes with it (the device's window is a phone's), and
        // a short pull back brings all of it back once the finger has let go.
        const [width, height, scale] = held.window, x = String(Math.round(width / 2 * scale)), y = share => String(Math.round(height * share * scale));
        const edge = `(() => { const app = document.querySelector('.tw').getBoundingClientRect().top, top = document.querySelector('.tw-top'), chips = document.querySelector('.tw-chips');
            return {app, top: top.getBoundingClientRect().top, bottom: chips.getBoundingClientRect().bottom, scrolled: fixture.page().wall.scroll.scrollTop, still: !top.getAnimations().length}; })()`;
        adb('shell', 'input', 'swipe', x, y(.7), x, y(.25), '400');
        await wait(`(e => e.scrolled > 200 && e.bottom <= e.app + 1 && e.still)(${edge})`, 'a finger drags the top away with the wall', 6000);
        adb('shell', 'input', 'swipe', x, y(.4), x, y(.48), '350');
        await wait(`(e => Math.abs(e.top - e.app) < 1 && e.scrolled > 0 && e.still)(${edge})`, 'a short pull back brings all of it back once the finger has let go', 6000);
        // The same on the schedule: the bar and the week's summary go with the days, the days' names stay right below them.
        await click('.tw-link[data-page="schedule"]');
        await wait(`fixture.page().state.page === 'schedule' && document.querySelectorAll('.sc-day').length === 7 && ${resting}`, 'the schedule on the device');
        await evaluate(`document.head.insertAdjacentHTML('beforeend', '<style id="test-long-week">.tgw .sc-day { min-height: 1800px; }</style>')`);
        await frames();
        const names = `(() => { const app = document.querySelector('.tw').getBoundingClientRect().top, top = document.querySelector('.tw-top');
            return {app, top: top.getBoundingClientRect().top, bottom: document.querySelector('.sc-summary').getBoundingClientRect().bottom, name: document.querySelector('.sc-day.today h3').getBoundingClientRect().top,
                scrolled: document.querySelector('.sc-grid').scrollTop, still: !top.getAnimations().length}; })()`;
        adb('shell', 'input', 'swipe', x, y(.7), x, y(.25), '400');
        await wait(`(e => e.scrolled > 200 && e.bottom <= e.app + 1 && Math.abs(e.name - e.app) < 1 && e.still)(${names})`, 'a finger drags the schedule\'s top away, the days\' names left at the top', 6000);
        adb('shell', 'input', 'swipe', x, y(.4), x, y(.48), '350');
        await wait(`(e => Math.abs(e.top - e.app) < 1 && Math.abs(e.name - e.bottom) < 1 && e.scrolled > 0 && e.still)(${names})`, 'a short pull back brings it all back, the names below it', 6000);
        await evaluate(`document.getElementById('test-long-week').remove()`);
        assert.equal(await evaluate('TigerestHomeMotion.handleNativeBack()'), true, 'Back leaves the device\'s schedule');
        await wait(`fixture.page().state.page === 'wall' && fixture.page().wall && ${resting}`, 'back on the device\'s wall');
        await size(1440, 900);
        await wait(`innerWidth === 1440 && !document.querySelector('.tw-rail').getAnimations().length`, 'the test has its window back').catch(() => {});
        await idle();
    }

    // ---- the poster flies out of the wall and back to its card ----
    // Taking a picture holds the page's frames back for a second some moments later (seen
    // in headless Edge): a flight timed across that is cut short, so it is not timed then.
    // An emulator is slow enough for the work's page to come late, and the flight then gives way by design.
    const emulator = Boolean(process.env.TIGEREST_ANDROID_FIXTURE) && /^emulator-/.test(process.env.ANDROID_SERIAL || '');
    const untimed = stillIn ? 'on a software renderer (' + stillIn + ')' : shots ? 'while pictures are taken' : emulator ? 'on an emulator' : '';
    if (untimed) console.log('the poster flight is not checked ' + untimed);
    else {
        await evaluate('fixture.motion()');
        await evaluate(`fixture.page().wall.scroll.scrollTop = 0; fixture.page().wall.draw()`);
        await frames();
        const card = await evaluate(`(() => { const node = document.querySelector('.tw-card[data-at="3"]'), box = node.querySelector('.tw-poster').getBoundingClientRect(); return {id: node.dataset.id, x: box.left + box.width / 2, y: box.top + box.height / 2}; })()`);
        for (const type of ['mousePressed', 'mouseReleased']) await call('Input.dispatchMouseEvent', {type, x: card.x, y: card.y, button: 'left', clickCount: 1});
        await wait(`fixture.stack.at(-1).path === '/item' && !TigerestHomeTransitions.busy`, 'the poster flew to the work\'s page', 6000);
        const out = await evaluate('TigerestHomeTransitions.last');
        assert.ok(out.kind === 'poster' && !out.fallback, 'a flight, not a plain change of page: ' + JSON.stringify(out));
        assert.equal(await evaluate('TigerestHomeMotion.entry?.itemId'), card.id);
        await evaluate('fixture.router.back()');
        await wait(`fixture.page()?.wall && !TigerestHomeTransitions.busy`, 'the poster flew back', 6000);
        const home = await evaluate('TigerestHomeTransitions.last');
        assert.ok(home.kind === 'poster' && home.landingErrorPx < 3, 'it lands on its card: ' + JSON.stringify(home));
        assert.equal(await evaluate(`document.querySelectorAll('.tigerest-motion-layer,[data-tigerest-poster-held]').length`), 0, 'nothing of the flight is left over');
        // A wall that Emby dropped is made again with the card in view.
        await evaluate(`(() => { const p = fixture.page(); p.wall.setFocus(p.shown.length - 2, true); })()`);
        await frames();
        const low = await evaluate(`(() => { const node = document.querySelector('.tw-card.focus'), box = node.querySelector('.tw-poster').getBoundingClientRect(); return {id: node.dataset.id, x: box.left + box.width / 2, y: box.top + 40}; })()`);
        for (const type of ['mousePressed', 'mouseReleased']) await call('Input.dispatchMouseEvent', {type, x: low.x, y: low.y, button: 'left', clickCount: 1});
        await wait(`fixture.stack.at(-1).path === '/item' && !TigerestHomeTransitions.busy`, 'a card far down opens', 6000);
        await evaluate('fixture.dropHidden(); fixture.router.back()');
        await wait(`fixture.page()?.wall && !TigerestHomeTransitions.busy`, 'back on a wall made again', 6000);
        const again = await evaluate(`({last: TigerestHomeTransitions.last, there: Boolean(document.querySelector('.tw-card[data-id="${low.id}"]')), entering: fixture.page().entrance.length})`);
        assert.ok(again.there && again.last.kind === 'poster' && again.last.landingErrorPx < 3 && again.entering === 0, 'the card is there for the poster to land on: ' + JSON.stringify(again));
        const figures = flight => ['firstFrameMs', 'targetMs', 'landedMs', 'aimErrorPx', 'landingErrorPx'].filter(name => Number.isFinite(flight[name])).map(name => name + ' ' + Math.round(flight[name] * 10) / 10).join(', ') + (flight.fallback ? ', ' + flight.fallback : '');
        for (const [name, flight] of [['out', out], ['back', home], ['back to a wall made again', again.last]]) console.log(name + ': ' + figures(flight));
    }

    // ---- without the backend the wall goes by Emby alone ----
    await evaluate(`jmpInfo.settings.main.animeMetadata = false`);
    await wait('!fixture.store.metadata()', 'the backend is switched off');
    await evaluate('fixture.store.watch()');
    await wait(`fixture.page().current?.index.enriched === false || fixture.page().shelf.index.enriched === false`, 'the index without the backend');
    await frames();
    assert.ok((await texts('.tw-facet h3')).every(text => !text.startsWith('标签')), 'no tags without the backend');
    assert.deepEqual(await texts('.tw-link'), ['更新时间表']);
    assert.equal(await evaluate(`document.querySelector('.tw-search input').placeholder`), '片名、拼音');
    assert.ok(await evaluate(`[...document.querySelectorAll('.tw-score')].every(node => node.classList.contains('tmdb'))`), 'scores are TMDB\'s and say so');
    await shot('08-emby-only');
    await click('.tw-link[data-page="schedule"]');
    await wait(`document.querySelectorAll('.sc-day').length === 7`, 'the schedule from Emby alone');
    await key('Shift', 16);
    assert.deepEqual(await evaluate(`[...document.querySelectorAll('.tw-toggle')].map(node => node.textContent.trim())`), ['只看我在追的', '回海报墙'], 'nothing to show beyond the library');
    assert.equal(await evaluate('TigerestAnimeWall.back()'), true);
    await evaluate(`jmpInfo.settings.main.animeMetadata = true`);
    await wait('fixture.store.metadata()', 'and on again');
    await evaluate('fixture.store.watch()');

    // ---- switched off, libraries open on Emby's own page again ----
    await evaluate(`jmpInfo.settings.main.animeWall = false`);
    await wait('!fixture.store.enabled()', 'the wall is switched off');
    assert.equal(await evaluate('fixture.router.getRouteUrl(fixture.library(0))'), '/tv?serverId=S&parentId=11');
    await evaluate('fixture.fresh(0)');
    assert.equal(await evaluate('fixture.stack.at(-1).url'), '/tv?serverId=S&parentId=11');
    // An address of the wall that is still about gives way to Emby's page.
    const depth = await evaluate('fixture.stack.length');
    await evaluate(`fixture.router.show(TigerestAnimeWall.PATH + '?serverId=S&parentId=11&type=tvshows')`);
    await wait(`fixture.stack.length === ${depth + 1} && fixture.stack.at(-1).url === '/tv?serverId=S&parentId=11'`, 'the wall hands over, and does not stay behind in the history');
    assert.equal(await evaluate(`document.body.classList.contains('tigerest-wall-active')`), false);
    for (const until = Date.now() + 4000; Date.now() < until && (await keptKeys()).length;) await new Promise(done => setTimeout(done, 100));
    assert.deepEqual(await keptKeys(), [], 'what was kept on the device is deleted');
    console.log('the poster wall: entry, filters, search, keys, the menu of Emby, playback, the way back, the schedule, films, a phone, both settings' + (untimed ? '' : ', the poster flight'));
};
// In the Android client a page's settings are the app's own: what it sets is kept, and arrives
// a moment later. Both switches start on, and are put back as they were, also after a failure.
withBrowser(routes, async tools => {
    const switches = `({animeWall: jmpInfo.settings.main.animeWall, animeMetadata: jmpInfo.settings.main.animeMetadata})`, before = await tools.evaluate(switches);
    const set = values => tools.evaluate(`Object.assign(jmpInfo.settings.main, ${JSON.stringify(Object.fromEntries(Object.entries(values).filter(([, value]) => typeof value === 'boolean')))})`);
    try {
        await set({animeWall: true, animeMetadata: true});
        await run(tools);
    } finally {
        await set(before).catch(() => {});
    }
}, {gpu: true, settings: {appearance: {motion: 'full'}}}).catch(error => { console.error(error); process.exitCode = 1; });
