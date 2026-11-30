// Playback keyboard shortcuts: the editor shown in 「设置 → 快捷键」 and in the
// professional mode's 「快捷键」 tab, and the key names both share with the
// player.
//
// The player owns the catalog (src/player/PlaybackShortcuts.cpp): the
// actions, their default keys and the mpv input section built from the
// user's choices. player.shortcutState() describes it; the editor writes the
// setting shortcuts.bindings, a JSON object {"version":1,"actions":{id:[keys]}}
// listing only the actions whose keys differ from the defaults, and the
// player applies it at once. Key names are mpv's, in the one spelling
// normalizeKey gives (the same function as PlaybackShortcuts::normalizeKey):
// "Ctrl+Alt+Meta+Shift+BASE", a letter typed with Shift is its capital, '#'
// is SHARP.
//
// While a key is being recorded the editor takes every key press itself, so
// the settings page's Esc or the professional mode's F2 does not fire. The
// professional mode swallows keys before anything else sees them and hands
// them over through handleKey().
(function () {
    'use strict';

    const NAMED = new Map();
    for (const name of ['SPACE', 'LEFT', 'RIGHT', 'UP', 'DOWN', 'ENTER', 'KP_ENTER', 'ESC', 'BS', 'TAB',
        'HOME', 'END', 'PGUP', 'PGDWN', 'DEL', 'INS', 'SHARP', 'PLAY', 'PAUSE', 'PLAYPAUSE',
        'STOP', 'NEXT', 'PREV', 'FORWARD', 'REWIND', 'MUTE', 'VOLUME_UP', 'VOLUME_DOWN',
        'KP0', 'KP1', 'KP2', 'KP3', 'KP4', 'KP5', 'KP6', 'KP7', 'KP8', 'KP9', 'KP_DEC']) NAMED.set(name, name);
    for (let i = 1; i <= 24; i += 1) NAMED.set(`F${i}`, `F${i}`);
    for (const [alias, name] of [['ESCAPE', 'ESC'], ['BACKSPACE', 'BS'], ['RETURN', 'ENTER'], ['PAGEUP', 'PGUP'],
        ['PGDN', 'PGDWN'], ['PAGEDOWN', 'PGDWN'], ['DELETE', 'DEL'], ['INSERT', 'INS']]) NAMED.set(alias, name);
    const MODIFIERS = new Set(['CTRL', 'ALT', 'META', 'SHIFT']);
    const RESERVED = new Set(['Alt+F4']);

    function normalizeKey(input) {
        const text = String(input ?? '').trim();
        if (!text || text.length > 40 || /[\s\p{Cc}]/u.test(text)) return '';
        let base, modifierPart = '';
        if (text === '+') base = '+';
        else if (text.endsWith('++')) { base = '+'; modifierPart = text.slice(0, -2); }
        else {
            const split = text.lastIndexOf('+');
            if (split < 0) base = text;
            else { base = text.slice(split + 1); modifierPart = text.slice(0, split); }
        }
        if (!base) return '';
        let ctrl = false, alt = false, meta = false, shift = false;
        if (modifierPart) {
            for (const part of modifierPart.split('+')) {
                const name = part.toUpperCase();
                if (!MODIFIERS.has(name)) return '';
                ctrl ||= name === 'CTRL';
                alt ||= name === 'ALT';
                meta ||= name === 'META';
                shift ||= name === 'SHIFT';
            }
        }
        if (base.length === 1) {
            if (base === '#') { base = 'SHARP'; shift = false; }
            else if (/^[a-zA-Z]$/.test(base)) {
                if (shift) base = base.toUpperCase();
                shift = false;
            } else if (/^[\p{L}\p{N}\p{P}\p{S}\p{M}]$/u.test(base)) shift = false;
            else return '';
        } else {
            const named = NAMED.get(base.toUpperCase());
            if (!named) return '';
            base = named;
            if (base === 'SHARP') shift = false;
        }
        const parts = [];
        if (ctrl) parts.push('Ctrl');
        if (alt) parts.push('Alt');
        if (meta) parts.push('Meta');
        if (shift) parts.push('Shift');
        parts.push(base);
        return parts.join('+');
    }

    // KeyboardEvent.key values and the mpv names the player's key handler sends.
    const EVENT_KEYS = {
        ' ': 'SPACE', Spacebar: 'SPACE', ArrowLeft: 'LEFT', ArrowRight: 'RIGHT', ArrowUp: 'UP', ArrowDown: 'DOWN',
        Enter: 'ENTER', Escape: 'ESC', Backspace: 'BS', Tab: 'TAB', Home: 'HOME', End: 'END',
        PageUp: 'PGUP', PageDown: 'PGDWN', Delete: 'DEL', Insert: 'INS',
        MediaPlayPause: 'PLAYPAUSE', MediaPlay: 'PLAY', MediaPause: 'PAUSE', MediaStop: 'STOP',
        MediaTrackNext: 'NEXT', MediaTrackPrevious: 'PREV', MediaFastForward: 'FORWARD', MediaRewind: 'REWIND',
        AudioVolumeUp: 'VOLUME_UP', AudioVolumeDown: 'VOLUME_DOWN', AudioVolumeMute: 'MUTE'
    };
    const MODIFIER_KEYS = new Set(['Control', 'Shift', 'Alt', 'AltGraph', 'Meta', 'OS', 'Super', 'Hyper',
        'CapsLock', 'NumLock', 'ScrollLock', 'Fn', 'FnLock', 'Dead', 'Process', 'Compose']);

    // The Mac player's own names of the letter, digit and punctuation keys
    // (shortcutState().keyNames: KeyboardEvent.code -> [alone, with Shift]).
    // There the page's character is not the playback window's: Option turns
    // "1" into "¡" and "," into "≤", and a Chinese input source types a
    // full-width comma, while the playback window hears "1" and ",".
    let keyNames = null;

    // The key a keydown names, as the player sees it; null while only a
    // modifier is held, '' for a key the player cannot bind.
    function keyFromEvent(event) {
        const key = event.key || '', code = event.code || '';
        const named = keyNames?.[code]?.[event.shiftKey ? 1 : 0];
        // A dead key (Option+E on a Mac) is a key the player names, not a modifier.
        if (MODIFIER_KEYS.has(key) && !(key === 'Dead' && named)) return null;
        let base = '';
        if (/^Numpad\d$/.test(code) && /^\d$/.test(key)) base = `KP${key}`;
        else if (code === 'NumpadDecimal' && (key === '.' || key === ',')) base = 'KP_DEC';
        else if (code === 'NumpadEnter') base = 'KP_ENTER';
        // Option+Space types a no-break space on the Mac.
        else if (keyNames && code === 'Space') base = 'SPACE';
        else if (EVENT_KEYS[key]) base = EVENT_KEYS[key];
        else if (/^F([1-9]|1\d|2[0-4])$/.test(key)) base = key;
        else if (typeof named === 'string' && named) base = named;
        else if (/^[a-zA-Z]$/.test(key)) {
            // The letter this keyboard layout types: Qt names the key by the
            // layout too (the key next to T is "z" on a German keyboard), and
            // Caps Lock does not make it a capital there.
            base = event.shiftKey ? key.toUpperCase() : key.toLowerCase();
        } else if (/^Key[A-Z]$/.test(code) && (!/^[!-~]$/.test(key) || (event.ctrlKey && event.altKey))) {
            // No character to go by (Ctrl's control code, AltGr's symbol, a
            // Cyrillic letter): the physical letter.
            const letter = code[3].toLowerCase();
            base = event.shiftKey ? letter.toUpperCase() : letter;
        } else if (key.length === 1) base = key;
        else if (/^Digit\d$/.test(code)) base = code[5];
        if (!base) return '';
        const parts = [];
        if (event.ctrlKey) parts.push('Ctrl');
        if (event.altKey) parts.push('Alt');
        if (event.metaKey) parts.push('Meta');
        if (event.shiftKey) parts.push('Shift');
        parts.push(base);
        return normalizeKey(parts.join('+'));
    }

    const DISPLAY = {
        SPACE: '空格', LEFT: '←', RIGHT: '→', UP: '↑', DOWN: '↓', ENTER: '回车', KP_ENTER: '小键盘回车',
        ESC: 'Esc', BS: '退格', TAB: 'Tab', HOME: 'Home', END: 'End', PGUP: 'PgUp', PGDWN: 'PgDn',
        DEL: 'Delete', INS: 'Insert', SHARP: '#', PLAY: '播放键', PAUSE: '暂停键', PLAYPAUSE: '播放/暂停键',
        STOP: '停止键', NEXT: '下一曲键', PREV: '上一曲键', FORWARD: '快进键', REWIND: '快退键',
        MUTE: '静音键', VOLUME_UP: '音量+键', VOLUME_DOWN: '音量−键', KP_DEC: '小键盘 .'
    };

    function displayKey(key, platform) {
        const text = normalizeKey(key);
        if (!text) return String(key ?? '');
        let base = text, mods = [];
        if (text !== '+') {
            const split = text.endsWith('++') ? text.length - 2 : text.lastIndexOf('+');
            if (split > 0) { base = text.slice(split + 1); mods = text.slice(0, split).split('+'); }
        }
        if (/^[a-z]$/.test(base)) base = base.toUpperCase();
        else if (/^[A-Z]$/.test(base)) mods.push('Shift');
        else if (/^KP\d$/.test(base)) base = `小键盘 ${base.slice(2)}`;
        else base = DISPLAY[base] || base;
        const mac = platform === 'mac';
        const names = mac ? {Ctrl: '⌃', Alt: '⌥', Meta: '⌘', Shift: '⇧'} : {Ctrl: 'Ctrl', Alt: 'Alt', Meta: 'Win', Shift: 'Shift'};
        const shown = ['Ctrl', 'Alt', 'Shift', 'Meta'].filter(name => mods.includes(name)).map(name => names[name]);
        return mac ? shown.join('') + (shown.length ? ' ' : '') + base : [...shown, base].join(' + ');
    }

    function sameKeys(a, b) {
        if (a.length !== b.length) return false;
        const set = new Set(a);
        return b.every(key => set.has(key));
    }

    // key -> action id, from shortcutState().
    function keyMapOf(state) {
        const map = new Map();
        for (const action of state?.actions || []) for (const key of action.keys || []) map.set(key, action.id);
        return map;
    }

    async function loadState(player) {
        if (!player || typeof player.shortcutState !== 'function') return null;
        const state = await player.shortcutState();
        if (!state || !Array.isArray(state.actions)) return null;
        keyNames = state.keyNames && typeof state.keyNames === 'object' ? state.keyNames : null;
        return state;
    }

    // The names follow the keyboard layout, which can change while the page is
    // open: ask again when a key is about to be recorded.
    function refreshKeyNames(player) {
        if (!keyNames) return;
        Promise.resolve().then(() => player.shortcutState()).then(state => {
            if (state?.keyNames && typeof state.keyNames === 'object') keyNames = state.keyNames;
        }).catch(() => {});
    }

    function defaultSave(json) {
        const stored = window.jmpInfo?.settings?.shortcuts;
        if (stored && 'bindings' in stored) stored.bindings = json;
        else window.api?.settings?.setValue?.('shortcuts', 'bindings', json);
    }

    const STYLE = `
.tsc-root { --tsc-accent: #ffbe38; --tsc-line: rgba(255,255,255,.08); --tsc-muted: #9a9792; font-size: 14px; line-height: 1.5; }
.tsc-root.tsc-compact { font-size: 12px; }
.tsc-root .tsc-toolbar { display: flex; flex-wrap: wrap; align-items: center; gap: 8px 12px; margin: 0 0 14px; }
.tsc-root .tsc-note { flex: 1 1 220px; margin: 0; color: var(--tsc-muted); font-size: .93em; line-height: 1.6; }
.tsc-root .tsc-group { margin: 0 0 22px; }
.tsc-root.tsc-compact .tsc-group { margin: 0 0 10px; }
.tsc-root .tsc-group > h3 { margin: 0 0 2px; color: #e6c27a; font-size: 1em; font-weight: 500; }
.tsc-root .tsc-row { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 4px 14px; align-items: center;
    margin: 0; padding: 9px 0; border-bottom: 1px solid var(--tsc-line); }
.tsc-root.tsc-compact .tsc-row { grid-template-columns: minmax(0, 1fr); padding: 6px 0; }
.tsc-root .tsc-title { min-width: 0; }
.tsc-root .tsc-title small { display: block; color: var(--tsc-muted); font-size: .86em; line-height: 1.5; }
.tsc-root .tsc-row.tsc-changed .tsc-title > span::before { content: ''; display: inline-block; width: 6px; height: 6px;
    margin-right: 6px; border-radius: 50%; background: var(--tsc-accent); vertical-align: 2px; }
.tsc-root .tsc-row.tsc-off .tsc-title > span, .tsc-root .tsc-row.tsc-off .tsc-keys { opacity: .55; }
.tsc-root .tsc-keys { display: flex; flex-wrap: wrap; justify-content: flex-end; align-items: center; gap: 5px; }
.tsc-root.tsc-compact .tsc-keys { justify-content: flex-start; }
.tsc-root .tsc-key { display: inline-flex; align-items: center; gap: 1px; min-height: 26px; padding: 0 1px 0 8px;
    border: 1px solid #4a4a4e; border-radius: 4px; background: #232326; color: #e8e6e1;
    font: .93em Consolas, "Microsoft YaHei", monospace; white-space: nowrap; }
.tsc-root .tsc-icon { width: 22px; height: 22px; padding: 0; border: 0; border-radius: 3px; background: none;
    color: var(--tsc-muted); font: 13px/22px "Segoe UI", "Microsoft YaHei", sans-serif; cursor: pointer; }
.tsc-root .tsc-icon:hover { color: var(--tsc-accent); background: #2e2e31; }
.tsc-root .tsc-none { color: var(--tsc-muted); font-size: .93em; }
.tsc-root .tsc-add { min-height: 26px; padding: 0 9px; border: 1px dashed #5a5a5e; border-radius: 4px; background: none;
    color: #cfccc6; font: inherit; font-size: .93em; cursor: pointer; white-space: nowrap; }
.tsc-root .tsc-add:hover { border-color: var(--tsc-accent); color: var(--tsc-accent); }
.tsc-root .tsc-add.tsc-recording { border-style: solid; border-color: var(--tsc-accent); background: var(--tsc-accent); color: #171717; }
.tsc-root .tsc-message { grid-column: 1 / -1; display: flex; flex-wrap: wrap; align-items: center; gap: 6px 10px;
    color: #ffd98a; font-size: .93em; }
.tsc-root .tsc-message.tsc-error { color: #ff8b84; }
.tsc-root .tsc-button { min-height: 28px; padding: 3px 12px; border: 1px solid #3a3a3c; border-radius: 3px;
    background: #1c1c1e; color: #e8e6e1; font: inherit; font-size: .93em; cursor: pointer; white-space: nowrap; }
.tsc-root .tsc-button:hover:not(:disabled) { border-color: #6a6a6e; background: #252528; }
.tsc-root .tsc-button.tsc-primary { border-color: var(--tsc-accent); background: var(--tsc-accent); color: #171717; }
.tsc-root .tsc-button:disabled { opacity: .4; cursor: default; }
.tsc-root button:focus-visible { outline: 2px solid var(--tsc-accent); outline-offset: 1px; }
`;

    const REQUIRES = {
        uosc: '需要在「设置 → MPV 画质与插件」里启用 uosc 界面。',
        danmaku: '需要在「设置 → MPV 画质与插件」里启用弹幕。'
    };

    // options: player, save(json) (default: the shortcuts.bindings setting),
    // notify(message, error), compact (professional mode), showResetAll,
    // rowClass and searchPrefix (the settings page's search), onChange(keyMap, platform).
    function createEditor(options = {}) {
        const player = options.player;
        if (!player || typeof player.shortcutState !== 'function') return null;
        const save = options.save || defaultSave;
        const notify = options.notify || (() => {});
        const el = (tag, className, text) => {
            const node = document.createElement(tag);
            if (className) node.className = className;
            if (text !== undefined) node.textContent = text;
            return node;
        };

        const root = el('div', `tsc-root${options.compact ? ' tsc-compact' : ''}`);
        const style = el('style');
        style.textContent = STYLE;
        const content = el('div', 'tsc-content');
        content.appendChild(el('p', 'tsc-note', '正在读取快捷键…'));
        root.append(style, content);

        let state = null, platform = 'windows';
        let current = new Map();     // action id -> keys
        const rows = new Map();      // action id -> row
        const messages = new Map();  // action id -> {text, error, confirm}
        let recording = null;        // {id, button}
        let disposed = false;
        let resetAllButton = null;

        const actionById = id => state.actions.find(action => action.id === id);
        const ownerOf = key => {
            for (const [id, keys] of current) if (keys.includes(key)) return id;
            return '';
        };
        const show = key => displayKey(key, platform);
        const changed = action => !sameKeys(current.get(action.id) || [], action.defaults || []);

        function serialize() {
            const actions = {};
            for (const action of state.actions) if (changed(action)) actions[action.id] = [...current.get(action.id)];
            return Object.keys(actions).length ? JSON.stringify({version: 1, actions}) : '';
        }

        function commit(ids, message) {
            save(serialize());
            for (const id of new Set(ids)) renderRow(id);
            if (resetAllButton) resetAllButton.disabled = !state.actions.some(changed);
            if (message) notify(message);
            options.onChange?.(keyMap(), platform);
        }

        function keyMap() {
            const map = new Map();
            for (const [id, keys] of current) for (const key of keys) map.set(key, id);
            return map;
        }

        function stopRecording() {
            if (!recording) return;
            const {button, onBlur} = recording;
            recording = null;
            button.removeEventListener('blur', onBlur);
            window.removeEventListener('keydown', handleKey, true);
            window.removeEventListener('keyup', handleKey, true);
        }

        function startRecording(id) {
            stopRecording();
            refreshKeyNames(player);
            messages.delete(id);
            renderRow(id);
            const fresh = rows.get(id).querySelector('.tsc-add');
            fresh.classList.add('tsc-recording');
            fresh.textContent = '按下新按键…';
            fresh.setAttribute('aria-label', `为「${actionById(id).title}」按下新按键；点别处取消`);
            const onBlur = () => { stopRecording(); renderRow(id); };
            recording = {id, button: fresh, onBlur};
            fresh.focus();
            fresh.addEventListener('blur', onBlur);
            window.addEventListener('keydown', handleKey, true);
            window.addEventListener('keyup', handleKey, true);
        }

        // A key press while recording; true when the editor took it.
        function handleKey(event) {
            if (!recording) return false;
            event.preventDefault();
            event.stopImmediatePropagation();
            if (event.type !== 'keydown' || event.repeat) return true;
            const key = keyFromEvent(event);
            if (key === null) return true;
            const id = recording.id;
            if (!key) {
                messages.set(id, {text: '播放器认不出这个键，请换一个。', error: true});
                stopRecording();
                renderRow(id, true);
                return true;
            }
            stopRecording();
            if (RESERVED.has(key) || (state.reserved || []).includes(key)) {
                messages.set(id, {text: `${show(key)} 留给关闭窗口，不能设为快捷键。`, error: true});
                renderRow(id, true);
                return true;
            }
            if ((current.get(id) || []).includes(key)) {
                messages.set(id, {text: `${show(key)} 已经是这一项的按键。`});
                renderRow(id, true);
                return true;
            }
            const owner = ownerOf(key);
            if (owner) {
                messages.set(id, {text: `${show(key)} 已用于「${actionById(owner).title}」。`, confirm: {key, owner}});
                renderRow(id, true);
                return true;
            }
            assign(id, key);
            return true;
        }

        function assign(id, key) {
            const touched = [id];
            const owner = ownerOf(key);
            if (owner && owner !== id) {
                current.set(owner, current.get(owner).filter(item => item !== key));
                touched.push(owner);
            }
            current.set(id, [...(current.get(id) || []), key]);
            messages.delete(id);
            const action = actionById(id);
            commit(touched, owner && owner !== id
                ? `${show(key)} 改给「${action.title}」，「${actionById(owner).title}」不再用它。`
                : `「${action.title}」加上 ${show(key)}。`);
            rows.get(id)?.querySelector('.tsc-add')?.focus();
        }

        function remove(id, key) {
            current.set(id, current.get(id).filter(item => item !== key));
            messages.delete(id);
            commit([id], `「${actionById(id).title}」去掉 ${show(key)}。`);
            rows.get(id)?.querySelector('.tsc-add')?.focus();
        }

        function restore(id) {
            const action = actionById(id);
            const touched = [id], moved = [];
            for (const key of action.defaults) {
                const owner = ownerOf(key);
                if (owner && owner !== id) {
                    current.set(owner, current.get(owner).filter(item => item !== key));
                    touched.push(owner);
                    moved.push(`${show(key)}（原来给「${actionById(owner).title}」）`);
                }
            }
            current.set(id, [...action.defaults]);
            messages.delete(id);
            commit(touched, `「${action.title}」恢复默认按键${moved.length ? `；${moved.join('、')}` : ''}。`);
        }

        function resetAll() {
            if (!state) return;
            stopRecording();
            messages.clear();
            for (const action of state.actions) current.set(action.id, [...action.defaults]);
            commit(state.actions.map(action => action.id), '快捷键已全部恢复默认。');
        }

        function renderRow(id, focusMessage) {
            const action = actionById(id);
            const old = rows.get(id);
            const row = el('div', `tsc-row${options.rowClass ? ` ${options.rowClass}` : ''}`);
            row.dataset.action = id;
            row.classList.toggle('tsc-changed', changed(action));
            row.classList.toggle('tsc-off', action.available === false);
            const keys = current.get(id) || [];

            const title = el('div', 'tsc-title');
            title.appendChild(el('span', '', action.title));
            const help = [action.help, action.available === false ? REQUIRES[action.requires] : ''].filter(Boolean).join(' ');
            if (help) title.appendChild(el('small', '', help));

            const box = el('div', 'tsc-keys');
            if (!keys.length) box.appendChild(el('span', 'tsc-none', '未设置'));
            for (const key of keys) {
                const chip = el('span', 'tsc-key');
                chip.appendChild(el('kbd', '', show(key)));
                const drop = el('button', 'tsc-icon', '×');
                drop.type = 'button';
                drop.title = `去掉 ${show(key)}`;
                drop.setAttribute('aria-label', `「${action.title}」去掉 ${show(key)}`);
                drop.addEventListener('click', () => remove(id, key));
                chip.appendChild(drop);
                box.appendChild(chip);
            }
            const add = el('button', 'tsc-add', '＋ 按键');
            add.type = 'button';
            add.setAttribute('aria-label', `为「${action.title}」添加按键`);
            add.addEventListener('click', () => startRecording(id));
            box.appendChild(add);
            if (changed(action)) {
                const back = el('button', 'tsc-icon', '↺');
                back.type = 'button';
                back.title = `恢复默认：${action.defaults.length ? action.defaults.map(show).join('、') : '不设按键'}`;
                back.setAttribute('aria-label', `「${action.title}」${back.title}`);
                back.addEventListener('click', () => restore(id));
                box.appendChild(back);
            }
            row.append(title, box);

            const message = messages.get(id);
            if (message) {
                const line = el('div', `tsc-message${message.error ? ' tsc-error' : ''}`);
                line.setAttribute('role', 'status');
                line.appendChild(el('span', '', message.text));
                if (message.confirm) {
                    const take = el('button', 'tsc-button tsc-primary', '改给这一项');
                    take.type = 'button';
                    take.addEventListener('click', () => assign(id, message.confirm.key));
                    const keep = el('button', 'tsc-button', '不改');
                    keep.type = 'button';
                    keep.addEventListener('click', () => { messages.delete(id); renderRow(id); rows.get(id)?.querySelector('.tsc-add')?.focus(); });
                    line.append(take, keep);
                }
                row.appendChild(line);
            }
            row.dataset.search = [options.searchPrefix || '', action.title, action.help || '', ...keys.map(show), id]
                .join(' ').toLowerCase();
            if (old) {
                row.style.display = old.style.display;
                old.replaceWith(row);
            }
            rows.set(id, row);
            if (focusMessage) (row.querySelector('.tsc-message .tsc-primary') || row.querySelector('.tsc-add'))?.focus();
            return row;
        }

        function render() {
            content.replaceChildren();
            rows.clear();
            const toolbar = el('div', 'tsc-toolbar');
            toolbar.appendChild(el('p', 'tsc-note', options.compact
                ? '改动立即生效，并保存到「设置 → 快捷键」。点「＋ 按键」后按下新按键，按的时候把鼠标留在这一栏。'
                : platform === 'mac'
                    ? '播放视频时的键盘快捷键，改动立即生效。点「＋ 按键」后按下新按键（可以带 ⌃、⌥、⇧、⌘），点 × 去掉。一个按键只能给一项；⌘Q、⌘W 这些菜单和窗口已经占用的组合键不能设为快捷键。'
                    : '播放视频时的键盘快捷键，改动立即生效。点「＋ 按键」后按下新按键（可以带 Ctrl、Alt、Shift），点 × 去掉。一个按键只能给一项；Alt+F4 留给关闭窗口。'));
            if (options.showResetAll) {
                resetAllButton = el('button', 'tsc-button', '全部恢复默认');
                resetAllButton.type = 'button';
                resetAllButton.disabled = !state.actions.some(changed);
                resetAllButton.addEventListener('click', resetAll);
                toolbar.appendChild(resetAllButton);
            }
            content.appendChild(toolbar);
            for (const group of state.groups || []) {
                const actions = state.actions.filter(action => action.group === group.id);
                if (!actions.length) continue;
                const node = el('section', 'tsc-group');
                node.appendChild(el('h3', '', group.title));
                for (const action of actions) node.appendChild(renderRow(action.id));
                content.appendChild(node);
            }
        }

        Promise.resolve().then(() => loadState(player)).then(loaded => {
            if (disposed) return;
            if (!loaded) {
                content.replaceChildren(el('p', 'tsc-note', '这个版本的播放器不支持修改快捷键。'));
                return;
            }
            state = loaded;
            platform = state.platform || 'windows';
            current = new Map(state.actions.map(action => [action.id, [...(action.keys || [])]]));
            render();
            options.onChange?.(keyMap(), platform);
        }).catch(error => {
            console.warn('[shortcuts] state unavailable', error);
            if (!disposed) content.replaceChildren(el('p', 'tsc-note', '读取快捷键失败，请关闭后重新打开。'));
        });

        return {
            node: root,
            resetAll,
            handleKey,
            isRecording: () => Boolean(recording),
            keyMap,
            dispose: () => {
                disposed = true;
                stopRecording();
            }
        };
    }

    window.TigerestShortcuts = {normalizeKey, keyFromEvent, displayKey, keyMapOf, loadState, createEditor};
})();
