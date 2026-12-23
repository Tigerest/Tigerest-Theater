// native/liveMotion.js in a real page: what moves, and that the state of the page never waits for it.
// Animations are read and set by hand: a test window may draw no frame at all.
const assert = require('node:assert/strict'), path = require('node:path');
const withBrowser = require('./community_browser.cjs');
const page = `<!doctype html><meta charset="utf-8"><style>
    body { margin: 0; font: 16px/1.5 sans-serif; } #start { position: fixed; left: 40px; top: 20px; width: 120px; height: 40px; border: 0; padding: 0; }
    #list { list-style: none; margin: 100px 40px; padding: 0; width: 400px; display: grid; gap: 10px; } #list li { height: 40px; background: #ddd; }
    .toast { position: fixed; left: 40px; bottom: 40px; height: 40px; width: 300px; background: #ccd; }
    dialog { width: 400px; height: 200px; } dialog.glass::backdrop { backdrop-filter: blur(4px); }
    </style><button id="start">打开</button><ol id="list"></ol>
    <script>window.jmpInfo ||= {settings: {appearance: {motion: 'full'}}};</script><script src="/live.js"></script>
    <script>
    window.wait = ms => new Promise(resolve => setTimeout(resolve, ms));
    window.running = node => node.getAnimations({subtree: false}).filter(animation => !animation.transitionProperty);
    window.first = node => running(node).map(animation => animation.effect.getKeyframes()[0]);
    window.fill = names => list.replaceChildren(...names.map(name => { const row = document.createElement('li'); row.dataset.key = row.textContent = name; row.tabIndex = -1; return row; }));
    window.rowOf = name => list.querySelector('[data-key="' + name + '"]');
    window.dialogWith = (id, className = '') => { const node = document.createElement('dialog'); node.id = id; node.className = className; node.innerHTML = '<input><button>x</button>'; document.body.append(node); return node; };
    </script>`;
withBrowser({'/': {type: 'text/html', body: page}, '/live.js': {path: path.resolve(__dirname, '../native/liveMotion.js')}}, async ({evaluate, call}) => {
    const media = value => call('Emulation.setEmulatedMedia', {features: [{name: 'prefers-reduced-motion', value}]});
    const run = body => evaluate(`(async () => { ${body} })()`);
    const level = value => run(`jmpInfo.settings.appearance = {motion: ${JSON.stringify(value)}}; TigerestMotion.refresh(); return [TigerestMotion.level(), document.documentElement.getAttribute('data-tigerest-motion')];`);
    await media('no-preference');
    await call('Emulation.setDeviceMetricsOverride', {width: 1000, height: 800, deviceScaleFactor: 1, mobile: false});

    // ---- one place decides
    assert.deepEqual(await level('calm'), ['calm', 'calm']);
    assert.deepEqual(await level(undefined), ['full', 'full'], 'a client without the setting moves');
    await media('reduce');
    assert.deepEqual(await level('full'), ['off', 'off'], 'the system decides over the setting');
    await media('no-preference');
    assert.deepEqual(await level('full'), ['full', 'full']);

    // ---- a dialog grows out of what was pressed; closing it changes the page at once
    assert.deepEqual(await run(`start.focus(); start.click(); const node = window.box = dialogWith('one'); node.showModal(); TigerestMotion.open(node);
        const frames = running(node).map(animation => animation.effect.getKeyframes()[0]); return [frames[0].opacity, frames.at(-1).translate, frames.at(-1).scale];`),
        ['0', '-40px -40px', '0.94'], 'from the side of the button, forty pixels at the most');
    assert.deepEqual(await run(`const before = box.getBoundingClientRect(); TigerestMotion.close(box); const now = [box.open, document.activeElement.id, box.isConnected, box.matches('.tg-leaving'), box.inert,
        document.elementFromPoint(500, 400).id !== 'one'];
        for (const animation of running(box)) { animation.pause(); animation.currentTime = 0; }
        await wait(20); const after = box.getBoundingClientRect(); now.push(getComputedStyle(box).display, Math.abs(after.left + after.width / 2 - before.left - before.width / 2) < 45); await wait(250); return [...now, box.isConnected];`),
        [false, 'start', true, true, true, true, 'block', true, false], 'closed, focus back, clicks go through; the picture stays a moment and goes');
    // The same dialog again while it is still leaving, as the update window does.
    assert.deepEqual(await run(`const node = dialogWith('again'); node.style.width = '333px'; node.showModal(); TigerestMotion.open(node); TigerestMotion.close(node, () => {}); TigerestMotion.close(node, () => {});
        const twice = node.matches('.tg-leaving'), ended = TigerestMotion.finish(node); node.showModal(); TigerestMotion.open(node);
        const state = [twice, ended, node.open, node.matches('.tg-leaving'), node.inert, node.getAttribute('style'), node.contains(document.activeElement)];
        await wait(250); state.push(node.open, node.isConnected); node.close(); node.remove(); return state;`),
        [true, true, true, false, false, 'width: 333px;', true, true, true]);
    assert.deepEqual(await run(`const first = dialogWith('same'), second = dialogWith('same'); first.showModal(); TigerestMotion.close(first); second.showModal(); TigerestMotion.open(second);
        const left = document.querySelectorAll('#same').length; second.close(); second.remove(); return left;`), 1, 'one of the same name makes room');
    assert.deepEqual(await run(`const node = dialogWith('glass', 'glass'); node.showModal(); TigerestMotion.open(node);
        const parts = document.getAnimations().map(animation => animation.effect.pseudoElement).filter(Boolean); node.close(); node.remove(); return parts;`), [], 'a blurred backdrop is not faded');
    // A window that is no dialog: what was typed and not confirmed is not reported as it goes.
    await run(`window.told = []; const shade = window.shade = document.createElement('div'); shade.innerHTML = '<div><input></div>'; shade.style.cssText = 'position:fixed;inset:0';
        document.body.append(shade); const input = shade.querySelector('input'); for (const type of ['change', 'blur']) input.addEventListener(type, () => told.push(type)); input.focus();`);
    await call('Input.insertText', {text: 'abc'});
    assert.deepEqual(await run(`const value = shade.querySelector('input').value; TigerestMotion.close(shade, undefined, {box: shade.firstElementChild}); const active = document.activeElement.localName;
        await wait(250); return [value, active, told, shade.isConnected];`), ['abc', 'body', [], false]);

    // ---- rows travel to their new places
    assert.deepEqual(await run(`fill(['a', 'b', 'c', 'd']); TigerestMotion.flow(list, row => row.dataset.key, () => { fill(['b', 'a', 'c', 'e']); }, {moved: 'a'}); rowOf('a').focus();
        const from = name => first(rowOf(name)).map(frame => frame.translate).find(Boolean) || ''; return [from('a'), from('b'), from('c'), from('e'), first(rowOf('e'))[0].opacity,
        running(rowOf('a')).some(animation => animation.effect.getKeyframes().some(frame => frame.scale === '1.02')), document.activeElement.dataset.key];`),
        ['0px -50px', '0px 50px', '', '0px 10px', '0', true, 'a']);
    assert.ok(await run(`for (const animation of running(rowOf('a'))) { animation.pause(); animation.currentTime = 60; }
        const at = rowOf('a').getBoundingClientRect(), middle = at.top + at.height / 2;
        TigerestMotion.flow(list, row => row.dataset.key, () => fill(['a', 'b', 'c', 'e'])); const moving = running(rowOf('a'))[0]; moving.pause(); moving.currentTime = 0;
        const next = rowOf('a').getBoundingClientRect(); return Math.abs(next.top + next.height / 2 - middle) < 1;`), 'moved again on its way, it goes on from where it is');

    // ---- the first answer of a list, a dozen at the most, one after the other
    assert.deepEqual(await run(`fill(Array.from({length: 30}, (_, index) => 'r' + index)); TigerestMotion.arrive(list.children); const delays = [...list.children].map(row => running(row)[0]?.effect.getTiming().delay ?? null);
        return [delays[0], delays[1], Math.max(...delays), delays.at(-1)];`), [0, 24, 264, null], 'nothing outside the window moves');

    // ---- messages stand on each other
    assert.deepEqual(await run(`const add = () => { const node = document.createElement('div'); node.className = 'toast'; document.body.append(node); TigerestMotion.toast(node); return node; };
        const old = add(), fresh = add(), lifted = [old.style.translate === '0px ' + -(fresh.offsetHeight + 10) + 'px', fresh.style.translate]; TigerestMotion.close(fresh, undefined, {to: ''}); await wait(250);
        lifted.push(old.style.translate, fresh.isConnected); old.remove(); return lifted;`), [true, '', '', false]);

    // ---- a pressed button goes in and still gets its click, also on its edge
    await run(`list.replaceChildren(); const box = document.createElement('div'); box.className = 'tgs-confirm-modal'; box.innerHTML = '<button style="position:fixed;left:300px;top:500px;width:200px;height:40px;border:0">好</button>';
        document.body.append(box); window.target = box.firstElementChild; window.clicks = 0; target.onclick = () => clicks++;`);
    const mouse = (type, x, y) => call('Input.dispatchMouseEvent', {type, x, y, button: 'left', buttons: type === 'mousePressed' ? 1 : 0, clickCount: 1});
    await mouse('mousePressed', 400, 520);
    assert.equal(await run(`return running(target)[0]?.effect.getKeyframes().at(-1).scale`), '0.96');
    await mouse('mouseReleased', 400, 520);
    await run(`await wait(20); for (const animation of running(target)) animation.cancel();`);
    await mouse('mousePressed', 301, 520);
    assert.equal(await run('return running(target).length'), 0, 'on its very edge it would slip away from under the pointer');
    await mouse('mouseReleased', 301, 520);
    assert.equal(await run('return clicks'), 2);

    // ---- calm: fades and reordering; off: as if this script were not there
    await level('calm');
    assert.deepEqual(await run(`fill(['a', 'b']); TigerestMotion.flow(list, row => row.dataset.key, () => fill(['b', 'a'])); const moved = running(rowOf('a')).length;
        fill(['a', 'b']); TigerestMotion.arrive(list.children); const node = dialogWith('calm'); node.showModal(); TigerestMotion.open(node);
        const names = [...first(rowOf('b')), ...first(node)].flatMap(frame => Object.keys(frame)).filter(name => ['translate', 'scale', 'transform'].includes(name)); node.close(); node.remove(); return [moved, names];`), [1, []]);
    await level('off');
    assert.deepEqual(await run(`fill(['a', 'b']); TigerestMotion.flow(list, row => row.dataset.key, () => fill(['b', 'a'])); TigerestMotion.arrive(list.children); const node = dialogWith('off'); node.showModal(); TigerestMotion.open(node);
        const count = document.getAnimations().length; TigerestMotion.close(node); return [count, node.isConnected];`), [0, false]);

    // ---- nothing but opacity, translate and scale (zIndex lifts the moved row)
    await level('full');
    assert.deepEqual(await run(`fill(['a', 'b', 'c']); TigerestMotion.flow(list, row => row.dataset.key, () => fill(['c', 'a', 'b', 'd']), {moved: 'c'}); const node = dialogWith('all'); node.showModal(); TigerestMotion.open(node);
        TigerestMotion.enter(list, {x: 20}); const menu = document.createElement('div'); menu.style.cssText = 'position:fixed;left:10px;top:10px'; menu.innerHTML = '<button role="menuitem">x</button>'; document.body.append(menu); TigerestMotion.menu(menu, start);
        const names = new Set(document.getAnimations().filter(animation => !animation.transitionProperty).flatMap(animation => animation.effect.getKeyframes().flatMap(frame => Object.keys(frame))));
        for (const name of ['offset', 'computedOffset', 'easing', 'composite']) names.delete(name); return [...names].sort();`), ['opacity', 'scale', 'translate', 'zIndex']);
    console.log('live motion: level, dialogs, windows, rows, lists, messages, buttons, calm and off passed');
}, {settings: {appearance: {motion: 'full'}}}).catch(error => { console.error(error); process.exitCode = 1; });
