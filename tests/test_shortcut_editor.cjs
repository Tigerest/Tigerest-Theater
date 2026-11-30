// Key names of native/shortcutEditor.js: the same canonical spelling as
// PlaybackShortcuts::normalizeKey (shared cases in fixtures/shortcut_keys.json),
// the key a browser key press stands for, and how a key is shown.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

function load() {
    const context = {console};
    context.window = context;
    vm.runInNewContext(fs.readFileSync(path.join(__dirname, '..', 'native', 'shortcutEditor.js'), 'utf8'), context);
    return context.TigerestShortcuts;
}

const press = (key, code, modifiers = {}) => Object.assign({key, code, ctrlKey: false, altKey: false,
    metaKey: false, shiftKey: false}, modifiers);

test('normalizeKey agrees with the player on every shared case', () => {
    const {normalizeKey} = load();
    const {cases} = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'shortcut_keys.json'), 'utf8'));
    assert.ok(cases.length > 30);
    for (const [input, expected] of cases) assert.equal(normalizeKey(input), expected, JSON.stringify(input));
});

test('a key press names the key the player sees for it', () => {
    const {keyFromEvent} = load();
    assert.equal(keyFromEvent(press(' ', 'Space')), 'SPACE');
    assert.equal(keyFromEvent(press('p', 'KeyP')), 'p');
    assert.equal(keyFromEvent(press('P', 'KeyP', {shiftKey: true})), 'P');
    // With Ctrl the character can be a control code; the physical letter counts.
    assert.equal(keyFromEvent(press('\u000a', 'KeyJ', {ctrlKey: true})), 'Ctrl+j');
    assert.equal(keyFromEvent(press('J', 'KeyJ', {ctrlKey: true, shiftKey: true})), 'Ctrl+J');
    // macOS Option turns the letter into another character.
    assert.equal(keyFromEvent(press('∂', 'KeyD', {altKey: true})), 'Alt+d');
    assert.equal(keyFromEvent(press('1', 'Digit1', {altKey: true})), 'Alt+1');
    assert.equal(keyFromEvent(press('!', 'Digit1', {shiftKey: true})), '!');
    assert.equal(keyFromEvent(press('#', 'Digit3', {shiftKey: true})), 'SHARP');
    assert.equal(keyFromEvent(press('ArrowLeft', 'ArrowLeft', {shiftKey: true})), 'Shift+LEFT');
    assert.equal(keyFromEvent(press('PageDown', 'PageDown')), 'PGDWN');
    assert.equal(keyFromEvent(press('Escape', 'Escape')), 'ESC');
    assert.equal(keyFromEvent(press('F11', 'F11')), 'F11');
    assert.equal(keyFromEvent(press('5', 'Numpad5')), 'KP5');
    assert.equal(keyFromEvent(press('End', 'Numpad1')), 'END', 'NumLock off');
    assert.equal(keyFromEvent(press('.', 'NumpadDecimal')), 'KP_DEC');
    assert.equal(keyFromEvent(press('Enter', 'NumpadEnter')), 'KP_ENTER');
    assert.equal(keyFromEvent(press('MediaPlayPause', 'MediaPlayPause')), 'PLAYPAUSE');
    assert.equal(keyFromEvent(press('F4', 'F4', {altKey: true})), 'Alt+F4');
    assert.equal(keyFromEvent(press('Control', 'ControlLeft', {ctrlKey: true})), null, 'still waiting for the key');
    assert.equal(keyFromEvent(press('Shift', 'ShiftLeft', {shiftKey: true})), null);
    assert.equal(keyFromEvent(press('Unidentified', '')), '', 'nothing the player can bind');
    assert.equal(keyFromEvent(press('F30', 'F30')), '');
});

test('keys are shown the way a keyboard labels them', () => {
    const {displayKey} = load();
    assert.equal(displayKey('SPACE'), '空格');
    assert.equal(displayKey('p'), 'P');
    assert.equal(displayKey('P'), 'Shift + P');
    assert.equal(displayKey('Ctrl+J'), 'Ctrl + Shift + J');
    assert.equal(displayKey('Ctrl+j'), 'Ctrl + J');
    assert.equal(displayKey('Shift+LEFT'), 'Shift + ←');
    assert.equal(displayKey('PGDWN'), 'PgDn');
    assert.equal(displayKey('SHARP'), '#');
    assert.equal(displayKey('KP5'), '小键盘 5');
    assert.equal(displayKey('Ctrl++'), 'Ctrl + +');
    assert.equal(displayKey('Meta+x'), 'Win + X');
    assert.equal(displayKey('Meta+x', 'mac'), '⌘ X');
    assert.equal(displayKey('Ctrl+Alt+Shift+LEFT', 'mac'), '⌃⌥⇧ ←');
    assert.equal(displayKey('F2', 'mac'), 'F2');
});

test('the key map lists every bound key once', () => {
    const {keyMapOf} = load();
    const map = keyMapOf({actions: [{id: 'pause', keys: ['SPACE', 'p']}, {id: 'stop', keys: ['ESC']}, {id: 'menu', keys: []}]});
    assert.equal(JSON.stringify([...map]), JSON.stringify([['SPACE', 'pause'], ['p', 'pause'], ['ESC', 'stop']]));
    assert.equal(keyMapOf(null).size, 0);
});
