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
    // The letter is the one the layout types, as Qt names it for the player:
    // German QWERTZ has "z" where the US layout has "y", French AZERTY has "a"
    // on the Q key, "m" beside L and a comma on the US layout's M key.
    assert.equal(keyFromEvent(press('z', 'KeyY')), 'z');
    assert.equal(keyFromEvent(press('z', 'KeyY', {ctrlKey: true})), 'Ctrl+z');
    assert.equal(keyFromEvent(press('A', 'KeyQ', {shiftKey: true})), 'A');
    assert.equal(keyFromEvent(press('m', 'Semicolon')), 'm');
    assert.equal(keyFromEvent(press(',', 'KeyM')), ',');
    assert.equal(keyFromEvent(press(',', 'KeyM', {ctrlKey: true})), 'Ctrl+,');
    // Caps Lock types a capital; the player still hears the plain letter.
    assert.equal(keyFromEvent(press('M', 'KeyM')), 'm');
    assert.equal(keyFromEvent(press('M', 'Semicolon')), 'm');
    assert.equal(keyFromEvent(press('m', 'KeyM', {shiftKey: true})), 'M');
    // A Cyrillic letter or AltGr's symbol names no key of the player's: the physical letter.
    assert.equal(keyFromEvent(press('я', 'KeyZ')), 'z');
    assert.equal(keyFromEvent(press('@', 'KeyQ', {ctrlKey: true, altKey: true})), 'Ctrl+Alt+q');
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

test('on the Mac the player names the character keys', async () => {
    const {keyFromEvent, loadState} = load();
    // What a Mac's page hears before the player has named the keys: Option's
    // character, which the playback window never sends.
    assert.equal(keyFromEvent(press('¡', 'Digit1', {altKey: true})), 'Alt+¡');
    const keyNames = {KeyD: ['d', 'D'], KeyY: ['z', 'Z'], Digit1: ['1', '!'], Digit3: ['3', '#'], Comma: [',', '<'],
        Minus: ['-', '_'], Backquote: ['`', '~'], Quote: ['', '']};
    const state = await loadState({shortcutState: async () => ({platform: 'mac', actions: [], keyNames})});
    assert.equal(state.platform, 'mac');
    // Option turns the key into another character on the page only.
    assert.equal(keyFromEvent(press('¡', 'Digit1', {altKey: true})), 'Alt+1');
    assert.equal(keyFromEvent(press('⁄', 'Digit1', {altKey: true, shiftKey: true})), 'Alt+!');
    assert.equal(keyFromEvent(press('≤', 'Comma', {altKey: true})), 'Alt+,');
    assert.equal(keyFromEvent(press('–', 'Minus', {altKey: true})), 'Alt+-');
    assert.equal(keyFromEvent(press('∂', 'KeyD', {altKey: true})), 'Alt+d');
    assert.equal(keyFromEvent(press('Î', 'KeyD', {altKey: true, shiftKey: true})), 'Alt+D');
    // A Chinese input source types full-width punctuation on the same keys.
    assert.equal(keyFromEvent(press('，', 'Comma')), ',');
    assert.equal(keyFromEvent(press('《', 'Comma', {shiftKey: true})), '<');
    assert.equal(keyFromEvent(press('·', 'Backquote')), '`');
    assert.equal(keyFromEvent(press('！', 'Digit1', {shiftKey: true})), '!');
    assert.equal(keyFromEvent(press('#', 'Digit3', {shiftKey: true})), 'SHARP');
    // Option+E starts an accent: the page may call the key "Dead".
    assert.equal(keyFromEvent(press('Dead', 'KeyD', {altKey: true})), 'Alt+d');
    assert.equal(keyFromEvent(press('Dead', 'Backquote', {altKey: true})), 'Alt+`');
    assert.equal(keyFromEvent(press('Dead', 'Quote', {altKey: true})), null, 'a dead key the player did not name');
    // Option+Space types a no-break space.
    assert.equal(keyFromEvent(press('\u00a0', 'Space', {altKey: true})), 'Alt+SPACE');
    // The layout's letter, not the position's (QWERTZ has z where y is printed).
    assert.equal(keyFromEvent(press('z', 'KeyY')), 'z');
    assert.equal(keyFromEvent(press('\u000a', 'KeyD', {ctrlKey: true})), 'Ctrl+d');
    assert.equal(keyFromEvent(press('d', 'KeyD', {metaKey: true})), 'Meta+d');
    // Keys the player did not name, and keys with names of their own, are unchanged.
    assert.equal(keyFromEvent(press("'", 'Quote')), "'");
    assert.equal(keyFromEvent(press(' ', 'Space')), 'SPACE');
    assert.equal(keyFromEvent(press('5', 'Numpad5')), 'KP5');
    assert.equal(keyFromEvent(press('F2', 'F2')), 'F2');
    assert.equal(keyFromEvent(press('ArrowLeft', 'ArrowLeft', {altKey: true})), 'Alt+LEFT');
    assert.equal(keyFromEvent(press('Alt', 'AltLeft', {altKey: true})), null);
    // Windows sends no key names and keeps its own reading of the event.
    await loadState({shortcutState: async () => ({platform: 'windows', actions: []})});
    assert.equal(keyFromEvent(press('Dead', 'KeyD', {altKey: true})), null);
    assert.equal(keyFromEvent(press('\u00a0', 'Space', {altKey: true})), '');
    assert.equal(keyFromEvent(press('¡', 'Digit1', {altKey: true})), 'Alt+¡');
    assert.equal(keyFromEvent(press('1', 'Digit1', {altKey: true})), 'Alt+1');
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

test('a seek step is worded like the player and kept in its range', () => {
    const {seekTitle, seekSeconds} = load(), range = {minimum: 0.1, maximum: 3600};
    assert.equal(seekTitle({back: true}, {seconds: 3, exact: true}), '后退 3 秒（精确）');
    assert.equal(seekTitle({back: false}, {seconds: 2.5, exact: false}), '前进 2.5 秒');
    for (const [text, seconds] of [['2', 2], [' 3 ', 3], ['0.5', 0.5], ['2,5', 2.5], ['2。5', 2.5], ['85.04', 85], ['3600', 3600],
        ['', null], ['0', null], ['0.04', null], ['-3', null], ['3601', null], ['3 exact', null], ['abc', null]]) {
        assert.equal(seekSeconds(text, range), seconds, JSON.stringify(text));
    }
});

test('the key map lists every bound key once', () => {
    const {keyMapOf} = load();
    const map = keyMapOf({actions: [{id: 'pause', keys: ['SPACE', 'p']}, {id: 'stop', keys: ['ESC']}, {id: 'menu', keys: []}]});
    assert.equal(JSON.stringify([...map]), JSON.stringify([['SPACE', 'pause'], ['p', 'pause'], ['ESC', 'stop']]));
    assert.equal(keyMapOf(null).size, 0);
});
