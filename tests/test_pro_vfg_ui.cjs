// The panels of professional mode around a stand-in player: what they call an unsaved change when NVIDIA frame
// generation is off. The client leaves it off for a 4K film and switches it off when the card does not keep up;
// saved along with something else, that would turn it off for every film to come.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const withBrowser = require('./community_browser.cjs');

// The client's own copy of the script runs in every page: this one keeps to names of its own.
const native = name => ({body: '(() => {' + fs.readFileSync(path.join(__dirname, '../native', name), 'utf8')
    .replaceAll('window.tigerestProMode', 'window.panels').replaceAll('window.apiPromise', 'window.standIn') + '\n})()'});
const routes = {
    '/': {type: 'text/html; charset=utf-8', body: `<!doctype html><title>Professional mode: VFG</title><body><script>
const signal = () => { const heard = []; return {connect: fn => heard.push(fn), emit: (...args) => heard.forEach(fn => fn(...args))}; };
window.vfg = {configured: true, available: true, reason: '', mode: -1, factor: 0, effectiveFactor: 0, setting: 2, settingFactor: 0};
window.player = new Proxy({proModeChanged: signal(), proOptions: signal(), proStats: signal(), proLoad: signal(), proSetFailed: signal(), proEscape: signal(),
    proModeActive: () => true, setProMode: on => player.proModeChanged.emit(on),
    proVfgState: async () => ({...vfg}),
    proSetVfg: async (mode, factor) => { Object.assign(vfg, {mode, factor: mode < 0 ? 0 : factor, effectiveFactor: mode < 0 ? 0 : 2.5}); return {ok: true}; },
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
        window.level = () => [...root().querySelectorAll('select')].find(select => [...select.options].map(o => o.textContent).join() === '关闭,低,中,高');
        window.listed = () => [...root().querySelectorAll('li')].map(item => item.textContent).filter(text => text.startsWith('VFG'));
        window.pick = value => { level().value = value; level().dispatchEvent(new Event('change')); };0`);
    await wait(`window.panels?.isActive() && [...root().querySelectorAll('button')].some(button => button.textContent.trim() === '补帧')`, 'the panels');
    await evaluate(`[...root().querySelectorAll('button')].find(button => button.textContent.trim() === '补帧').click()`);
    await wait(`level() && !level().disabled && level().value === '-1'`, 'the levels');
    assert.deepEqual(await evaluate('listed()'), [], 'left off for a 4K film');

    await evaluate(`pick('1')`);
    await wait(`listed().length === 1`, 'another level');
    assert.deepEqual(await evaluate('listed()'), ['VFG 档位：高 → 中']);

    // The card does not keep up.
    await evaluate(`Object.assign(vfg, {mode: -1, factor: 0, effectiveFactor: 0}); player.proLoad.emit({})`);
    await wait(`level().value === '-1'`, 'the guard');
    assert.deepEqual(await evaluate('listed()'), [], 'switched off by the client');

    await evaluate(`pick('2')`);
    await wait(`vfg.mode === 2 && level().value === '2'`, 'on again');
    await evaluate(`pick('-1')`);
    await wait(`listed().length === 1`, 'off by hand');
    assert.deepEqual(await evaluate('listed()'), ['VFG 档位：高 → 关闭'], 'off by hand is a change like any other');
    console.log('ok');
}).catch(error => { console.error(error); process.exitCode = 1; });
