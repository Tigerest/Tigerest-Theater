// The shelf dragging of native/nativeshell.js: a mouse drags a horizontal shelf and the click
// that ends the drag is not a click on a card; a finger's or a pen's scroll is the browser's own
// and must not cost the next tap (it did: the scroll ends in pointercancel and no click follows).
const assert = require('node:assert/strict'), fs = require('node:fs'), path = require('node:path');
const withBrowser = require('./community_browser.cjs');
const shell = fs.readFileSync(path.join(__dirname, '../native/nativeshell.js'), 'utf8');
const dragging = shell.slice(shell.indexOf('function installHorizontalShelfDragging()'), shell.indexOf('\nfunction installHeaderControlsStyle()'));
assert.ok(dragging.startsWith('function installHorizontalShelfDragging()') && dragging.length > 500, 'the function is where it was');
const page = `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<style>body{margin:0;background:#151923;color:#fff;font:16px sans-serif}.itemsContainer{display:flex;gap:8px;width:320px;overflow-x:auto}.card{flex:0 0 140px;height:80px}</style><body>
<div class="itemsContainer">${Array.from({length: 12}, (_, at) => `<button class="card" data-at="${at}">${at}</button>`).join('')}</div>
<button id="outside">outside</button>
<script>
window.clicks = [];
document.body.addEventListener('click', event => { const node = event.target.closest('button'); if (node) clicks.push(node.id || node.dataset.at); });
${dragging}
installHorizontalShelfDragging();
</script>`;
// Run in a same-origin child realm: Qt injects its own native shell into the top frame.
const host = '<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><style>html,body,iframe{margin:0;width:100%;height:100%;border:0}iframe{display:block}</style><iframe id="fixture" src="/shelf.html"></iframe>';
withBrowser({'/': {type: 'text/html', body: host}, '/shelf.html': {type: 'text/html', body: page}}, async ({evaluate: rawEvaluate}) => {
    const evaluate = expression => rawEvaluate(`document.getElementById('fixture').contentWindow.eval(${JSON.stringify(expression)})`);
    const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
    for (let i = 0; i < 60 && !await evaluate('Array.isArray(window.clicks)').catch(() => false); i++) await wait(50);
    // One gesture on the third card: press, move by dx, and how it ends. Returns what the shelf did.
    const gesture = (pointerType, dx, end) => evaluate(`(() => { const shelf = document.querySelector('.itemsContainer'), card = shelf.children[2], box = card.getBoundingClientRect();
        const fire = (type, x) => card.dispatchEvent(new PointerEvent(type, {bubbles: true, cancelable: true, composed: true, button: 0, isPrimary: true, pointerId: 7, pointerType: ${JSON.stringify(pointerType)}, clientX: x, clientY: box.top + 20}));
        shelf.scrollLeft = 100; const x = box.left + 60;
        fire('pointerdown', x); fire('pointermove', x + ${dx} / 2); fire('pointermove', x + ${dx});
        const during = {left: Math.round(shelf.scrollLeft), dragging: shelf.classList.contains('tigerest-shelf-dragging')};
        fire(${JSON.stringify(end)}, x + ${dx});
        return {...during, after: shelf.classList.contains('tigerest-shelf-dragging')}; })()`);
    const click = selector => evaluate(`(() => { clicks.length = 0; document.querySelector(${JSON.stringify(selector)}).click(); return clicks.slice(); })()`);

    // ---- a mouse ----
    assert.deepEqual(await gesture('mouse', -60, 'pointerup'), {left: 160, dragging: true, after: false}, 'a mouse drags the shelf along');
    assert.deepEqual(await click('.card[data-at="2"]'), [], 'the click that ends a drag is not a click on the card');
    assert.deepEqual(await click('.card[data-at="2"]'), ['2'], 'the next one is');
    assert.deepEqual(await gesture('mouse', -3, 'pointerup'), {left: 100, dragging: false, after: false}, 'a press that hardly moves is no drag');
    assert.deepEqual(await click('.card[data-at="2"]'), ['2']);
    assert.deepEqual((await gesture('mouse', -60, 'pointerup')).dragging, true);
    await wait(520);
    assert.deepEqual(await click('#outside'), ['outside'], 'a drag let go where no click came (outside the window) does not cost a later click');
    assert.deepEqual((await gesture('mouse', -60, 'pointercancel')).dragging, true);
    assert.deepEqual(await click('#outside'), ['outside'], 'nor does a drag that was cancelled');

    // A zoomed cover overflows its clipped button. The row should still own the drag.
    await evaluate(`(() => {
        const card = document.querySelector('.card[data-at="2"]');
        card.style.overflow = 'hidden';
        card.innerHTML = '<span style="display:block;transform:scale(1.35)">cover</span>';
    })()`);
    assert.deepEqual(await gesture('mouse', -64, 'pointerup'), {left: 164, dragging: true, after: false},
        'a clipped image does not consume a horizontal drag');
    assert.deepEqual(await click('.card[data-at="2"]'), [], 'the release does not enter the library');

    // ---- a finger, a pen: the scroll is the browser's, and no click follows it ----
    for (const pointerType of ['touch', 'pen']) {
        assert.deepEqual(await gesture(pointerType, -60, 'pointercancel'), {left: 100, dragging: false, after: false}, pointerType + ': the script leaves the shelf to the browser');
        assert.deepEqual(await click('#outside'), ['outside'], pointerType + ': the tap after a swipe is a tap');
        assert.deepEqual((await gesture(pointerType, -60, 'pointerup')).dragging, false);
        assert.deepEqual(await click('.card[data-at="2"]'), ['2'], pointerType + ': and so is one on the shelf');
    }
    console.log('shelf dragging: a mouse drags and its click is dropped once, for a moment; a finger and a pen are left alone');
}).catch(error => { console.error(error); process.exitCode = 1; });
