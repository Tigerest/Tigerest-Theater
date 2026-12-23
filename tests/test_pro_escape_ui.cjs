// The panels of professional mode around a stand-in player: Esc pressed in the video (PlayerComponent::proEscape, sent
// by plugins/tigerest_pro.lua) does what Esc does in the panels. An open sheet closes, otherwise the mode ends, and
// one press is one step however long the key is held. test_pro_escape.py has mpv's side of it.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const withBrowser = require('./community_browser.cjs');

// The client's own copy of the script runs in every page: this one keeps to names of its own.
const native = name => ({body: '(() => {' + fs.readFileSync(path.join(__dirname, '../native', name), 'utf8')
    .replaceAll('window.tigerestProMode', 'window.panels').replaceAll('window.apiPromise', 'window.standIn') + '\n})()'});
const routes = {
    '/': {type: 'text/html; charset=utf-8', body: `<!doctype html><title>Professional mode: Esc</title><body><script>
const signal = () => { const heard = []; return {connect: fn => heard.push(fn), emit: (...args) => heard.forEach(fn => fn(...args))}; };
window.asked = [];
window.player = new Proxy({proModeChanged: signal(), proOptions: signal(), proStats: signal(), proLoad: signal(), proSetFailed: signal(), proEscape: signal(),
    proModeActive: () => true, setProMode: on => { asked.push(on); player.proModeChanged.emit(on); },
    mpvConfState: async () => ({catalog: {options: []}, shaders: {shaders: []}, profiles: []})},
{get: (own, name) => name in own ? own[name] : async () => null});
window.standIn = Promise.resolve({player});
</script><script src="shortcutEditor.js"></script><script src="proMode.js"></script>`},
    '/proMode.js': native('proMode.js'),
    '/shortcutEditor.js': native('shortcutEditor.js')
};

withBrowser(routes, async ({evaluate}) => {
    const wait = async (check, what) => {
        for (let i = 0; i < 100; i++) { if (await evaluate(check)) return; await new Promise(done => setTimeout(done, 50)); }
        throw Error('Timed out: ' + what);
    };
    await evaluate(`window.root = () => panels.host.shadowRoot;
        window.sheet = () => Boolean(root().querySelector('.sheet'));
        window.openPicker = () => [...root().querySelectorAll('button')].find(button => button.textContent.trim() === '+ 挂载着色器').click();
        window.key = repeat => window.dispatchEvent(new KeyboardEvent('keydown', {key: 'Escape', code: 'Escape', repeat, bubbles: true, cancelable: true}));0`);
    await wait(`window.panels?.isActive() && [...root().querySelectorAll('button')].some(button => button.textContent.trim() === '+ 挂载着色器')`, 'the panels');

    await evaluate('openPicker()');
    await wait('sheet()', 'the picker');
    await evaluate('player.proEscape.emit()');
    assert.deepEqual(await evaluate('[sheet(), panels.isActive(), asked]'), [false, true, []], 'the open sheet closes and the mode stays');
    await evaluate('player.proEscape.emit()');
    assert.deepEqual(await evaluate('[panels.isActive(), asked]'), [false, [false]], 'without a sheet the mode ends');
    await evaluate('player.proEscape.emit()');
    assert.equal(await evaluate('asked.includes(true) || panels.isActive()'), false, 'one that comes late brings nothing back');

    // The same key in the panels.
    await evaluate('asked.length = 0; player.setProMode(true)');
    await wait(`[...root().querySelectorAll('button')].some(button => button.textContent.trim() === '+ 挂载着色器')`, 'the panels again');
    await evaluate('asked.length = 0; openPicker()');
    await wait('sheet()', 'the picker again');
    await evaluate('key(false); key(true); key(true)');
    assert.deepEqual(await evaluate('[sheet(), panels.isActive(), asked]'), [false, true, []], 'a key held down closes the sheet and no more');
    await evaluate('key(false)');
    assert.deepEqual(await evaluate('[panels.isActive(), asked]'), [false, [false]], 'the next press ends the mode');
    console.log('ok');
}).catch(error => { console.error(error); process.exitCode = 1; });
