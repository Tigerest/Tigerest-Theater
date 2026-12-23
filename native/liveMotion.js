// How the client's own windows, menus, lists and messages move: window.TigerestMotion.
//
// One place decides whether anything moves: the setting appearance.motion
// (full | calm | off; a client without it has full), the system's own switch
// and a hidden page. calm keeps fades and reordering; off is the page as it
// was without this script. <html data-tigerest-motion> carries the decision to
// style sheets and to webAppearance.js, which runs in a world of its own.
//
// Only opacity, translate and scale change (translate and scale stand beside
// an element's own transform). The page's state never waits: a closed dialog
// is closed at once, gives the focus back and lets every click through; only
// its picture stays a moment longer, as .tg-leaving. Scripts that ask whether
// something is open must leave .tg-leaving out. Ends are timed, never awaited:
// a hidden window draws no frame and its animations never finish.
//
//   level()                         'full' | 'calm' | 'off'
//   still()                         true: do it at once
//   refresh()                       the setting has changed
//   flow(list, keyOf, change, {moved})   change() rebuilds the list; its rows travel to their new places
//   open(node, {from, box, whole})       after showModal() or appendChild(); box is the window when node is the
//                                   shade around it, whole a window that covers the page
//   close(node, done, {box, whole, quick, to})   closes a dialog; done(), by default node.remove(), when it is out of
//                                   sight; to is where it goes ('100% 0'), '' for nowhere
//   finish(node)                    end a closing now, for a window that is wanted again; true when there was one
//   afterwards(done)                what a closing window still needs to be seen (its styles) goes then
//   menu(node, anchor, items)       a fixed box with left and top, once it is on the page
//   arrive(nodes, {step, max, rise})     the first answer of a list, never a refresh
//   enter(node, {x, y, time})       a page or tab that comes in
//   toast(node)                     after appendChild(); older ones move up
//   from({x, y, w, h})              the place a window grows from, when it was not a click on this page
(function () {
    'use strict';
    if (window.TigerestMotion) return;
    const SOFT = 'cubic-bezier(.2,.8,.2,1)', GLIDE = 'cubic-bezier(.22,1,.36,1)', AWAY = 'cubic-bezier(.4,0,1,1)', SPRING = 'cubic-bezier(.34,1.56,.64,1)';
    const reduced = window.matchMedia?.('(prefers-reduced-motion: reduce)') || {matches: false};
    const PRESSED = ':is(#tigerest-settings-overlay, .tgs-confirm-modal, .tgs-conf-modal, #tigerest-messages, #tigerest-report-form, #tigerest-report-detail,'
        + ' #tigerest-community, #tigerest-community-account, #tigerest-watch, #tigerest-update-dialog, #tigerest-tour, #tigerestOfflineLibrary, .tg-home-dialog, #connect-form) button,'
        + ' #tigerest-client-menu [role="menuitem"], #tigerest-message-entry, #tigerest-watch-entry, #tigerest-update-button, #settings-button,'
        + ' .server-option, .saved-server-action, .primary-action, .secondary-action, .text-button';
    // On a touch screen a card or a row is also pressed when a scroll starts on it.
    const ROWS = '.tgs-nav-item, [role="menuitem"], .server-option, .tw-pick';
    const PRESSED_IN_PRO = 'button:not(.step)';
    const root = () => document.documentElement;

    const level = () => {
        if (reduced.matches) return 'off';
        const chosen = window.jmpInfo?.settings?.appearance?.motion;
        return chosen === 'calm' || chosen === 'off' ? chosen : 'full';
    };
    const still = () => level() === 'off' || document.hidden || typeof Element.prototype.animate !== 'function';
    const refresh = () => root()?.setAttribute('data-tigerest-motion', level());

    const visible = box => box.width > 0 && box.height > 0 && box.bottom > 0 && box.right > 0 && box.top < innerHeight && box.left < innerWidth;
    const clamp = (value, most) => Math.max(-most, Math.min(most, value));
    const centre = box => [box.left + box.width / 2, box.top + box.height / 2];

    // ---- where a window comes from: the last thing pressed ------------------
    let pressed = null;
    const from = ({x, y, w = 0, h = 0}) => { pressed = {box: {left: x, top: y, width: w, height: h}, at: performance.now()}; };
    const origin = given => {
        if (given?.getBoundingClientRect) { const box = given.getBoundingClientRect(); return box.width ? box : null; }
        return pressed && performance.now() - pressed.at < 1500 ? pressed.box : null;
    };
    document.addEventListener('click', event => {
        const node = event.composedPath?.()[0] || event.target;
        const box = (node?.closest?.('button, a, summary, [role="button"], [role="menuitem"]') || node)?.getBoundingClientRect?.();
        if (box?.width) pressed = {box, at: performance.now()};
    }, {capture: true, passive: true});

    // ---- reordering -----------------------------------------------------------
    const flowing = new WeakMap();
    // Places are read inside the list, so a page that scrolls with the focus does not count as movement.
    const places = (list, keyOf) => {
        const base = list.getBoundingClientRect(), found = new Map();
        for (const row of list.children) {
            const key = keyOf(row);
            if (key == null || found.has(String(key))) continue;
            const box = row.getBoundingClientRect();
            const [x, y] = centre(box);
            found.set(String(key), {row, x: x - base.left + list.scrollLeft, y: y - base.top + list.scrollTop, seen: visible(box)});
        }
        return found;
    };
    function flow(list, keyOf, change, {duration = 320, moved = null} = {}) {
        if (!list || still() || list.childElementCount > 240) { change(); return; }
        const before = places(list, keyOf);
        change();
        for (const row of list.children) { flowing.get(row)?.cancel(); flowing.delete(row); }
        if (!before.size) return;
        for (const [key, now] of places(list, keyOf)) {
            const old = before.get(key), lifted = moved != null && String(moved) === key && level() === 'full';
            if (!old) {
                if (now.seen) now.row.animate([{opacity: 0, translate: level() === 'full' ? '0 10px' : '0 0'}, {}], {duration: 240, easing: SOFT});
                continue;
            }
            const x = old.x - now.x, y = old.y - now.y;
            if (!old.seen && !now.seen || Math.abs(x) < .5 && Math.abs(y) < .5) continue;
            const animation = now.row.animate([{translate: `${x}px ${y}px`}, {translate: '0 0'}], {duration, easing: GLIDE});
            flowing.set(now.row, animation);
            // Rows are see-through: the ones that are passed step back, or two titles would stand on each other.
            if (moved != null && !lifted) now.row.animate([{}, {opacity: .15, offset: .12}, {opacity: .3, offset: .3}, {}], {duration});
            if (!lifted) continue;
            now.row.animate([{}, {scale: '1.02', offset: .4}, {}], {duration, easing: 'ease-out'});
            // Over its neighbours while it passes them. Apart from the others, which the compositor runs alone.
            now.row.animate([{zIndex: 1}, {zIndex: 1}], {duration});
        }
    }

    // ---- windows ------------------------------------------------------------
    const leaving = new Map();
    // Fades a dialog's backdrop. A blurred one keeps still: fading it blurs the whole page again in every frame.
    const backdrop = (node, frames, options) => {
        if (node.localName !== 'dialog') return null;
        const style = getComputedStyle(node, '::backdrop');
        if ([style.backdropFilter, style.webkitBackdropFilter].some(value => value && value !== 'none')) return null;
        try { return node.animate(frames, {...options, pseudoElement: '::backdrop'}); } catch (error) { return null; }
    };
    const now = node => { const style = getComputedStyle(node); return {opacity: style.opacity, translate: style.translate || 'none', scale: style.scale || 'none'}; };

    // One of the same name that is still leaving makes room.
    const room = node => { for (const [other, settle] of [...leaving]) if (other !== node && node.id && other.id === node.id) settle(); };

    function open(node, {from: place = null, box = node, whole = false} = {}) {
        room(node);
        if (!node.isConnected || still()) return;
        // What covers the page is there sooner than it has settled.
        const fade = {duration: whole ? 120 : 160, easing: 'ease-out'};
        node.animate([{opacity: 0}, {}], fade);
        if (!whole) backdrop(node, [{opacity: 0}, {}], fade);
        if (level() === 'calm') return;
        if (whole) { box.animate([{scale: '.985'}, {}], {duration: 220, easing: SOFT}); return; }
        const own = centre(box.getBoundingClientRect()), source = origin(place);
        const [x, y] = source ? centre(source).map((value, index) => clamp((value - own[index]) * .12, 40)) : [0, 14];
        box.animate([{translate: `${x}px ${y}px`, scale: '.94'}, {}], {duration: 240, easing: SOFT});
    }

    // Where the engine cannot keep a closed dialog in the top layer (WebKit), it stands at its place as a plain box.
    const keepsTop = () => !!window.CSS?.supports?.('overlay', 'auto');
    const hush = event => event.stopImmediatePropagation();
    function close(node, done = () => node.remove(), {box = node, whole = false, quick = false, to = null} = {}) {
        const dialog = node.localName === 'dialog';
        const shut = () => { if (dialog && node.open) node.close(); };
        // Told twice, it goes on leaving.
        if (leaving.has(node)) { shut(); return; }
        if (still() || !node.isConnected || !node.getClientRects().length) { shut(); done(); return; }
        const calm = level() === 'calm', timing = {duration: quick ? 90 : 140, fill: 'forwards'}, parts = new Set([node, box]);
        const last = new Map([...parts].map(part => [part, now(part)])), saved = new Map(), inert = node.inert;
        let curtain = null;
        for (const part of parts) for (const animation of part.getAnimations()) if (!animation.transitionProperty && !animation.animationName) animation.cancel();
        node.classList.add('tg-leaving');
        if (dialog) {
            // Its box as laid out: a window still on its way in is smaller than that.
            const at = node.getBoundingClientRect(), {display, zIndex} = getComputedStyle(node), held = {display, position: 'fixed', left: `${at.left}px`, top: `${at.top}px`,
                right: 'auto', bottom: 'auto', width: `${at.width}px`, height: `${at.height}px`, 'max-width': 'none', 'max-height': 'none', margin: '0', 'box-sizing': 'border-box',
                'z-index': keepsTop() ? zIndex : '2147483647', visibility: 'visible'};
            if (!keepsTop()) {
                curtain = document.createElement('div');
                curtain.className = 'tg-leaving';
                curtain.style.cssText = `position:fixed;inset:0;z-index:2147483646;background:${getComputedStyle(node, '::backdrop').backgroundColor}`;
                node.before(curtain);
            }
            for (const [name, value] of Object.entries(held)) {
                saved.set(name, [node.style.getPropertyValue(name), node.style.getPropertyPriority(name)]);
                node.style.setProperty(name, value, 'important');
            }
            shut();
        } else if (node.contains(document.activeElement)) {
            // A field that is taken away reports nothing; one that loses the focus would.
            for (const type of ['change', 'blur', 'focusout']) node.addEventListener(type, hush, true);
            document.activeElement.blur();
        }
        node.inert = true;
        const moved = to ? {translate: to} : to === null && !quick ? {scale: whole ? '.985' : '.97'} : {}, {opacity, ...place} = last.get(box);
        const animations = [node.animate([{opacity: last.get(node).opacity}, {opacity: 0}], {...timing, easing: 'ease-in'}),
            calm ? null : box.animate([place, {...place, ...moved}], {...timing, easing: AWAY}),
            curtain ? curtain.animate([{}, {opacity: 0}], timing) : backdrop(node, [{}, {opacity: 0}], {...timing, easing: 'ease-in'})];
        const settle = (run = true) => {
            clearTimeout(timer);
            leaving.delete(node);
            if (run) done();
            for (const animation of animations) animation?.cancel();
            curtain?.remove();
            for (const type of ['change', 'blur', 'focusout']) node.removeEventListener(type, hush, true);
            node.classList.remove('tg-leaving');
            node.inert = inert;
            for (const [name, [value, priority]] of saved) node.style.setProperty(name, value, priority);
            if (toasts.delete(node)) arrange();
        };
        const timer = setTimeout(settle, timing.duration + 10);
        leaving.set(node, settle);
    }
    const finish = node => { const settle = leaving.get(node); settle?.(); return !!settle; };
    const afterwards = done => { if (still()) done(); else setTimeout(done, 200); };

    // ---- menus, answers, pages --------------------------------------------------
    function menu(node, anchor = null, items = node.querySelectorAll('[role^="menuitem"]')) {
        room(node);
        if (still()) return;
        node.animate([{opacity: 0}, {}], {duration: 110, easing: 'ease-out'});
        if (level() === 'calm') return;
        const source = origin(anchor);
        // Once the caller has finished placing it.
        if (source) Promise.resolve().then(() => {
            const [x, y] = centre(source), [left, top] = [Number.parseFloat(getComputedStyle(node).left) || 0, Number.parseFloat(getComputedStyle(node).top) || 0];
            const within = (value, start, size) => Math.max(0, Math.min(size, value - start));
            node.style.transformOrigin = `${within(x, left, node.offsetWidth)}px ${within(y, top, node.offsetHeight)}px`;
        });
        node.animate([{scale: '.92'}, {}], {duration: 150, easing: SOFT});
        [...items].slice(0, 8).forEach((item, index) => item.animate([{opacity: 0, translate: '0 6px'}, {}], {duration: 150, delay: 14 * index, easing: SOFT, fill: 'backwards'}));
    }
    function arrive(nodes, {step = 24, max = 12, rise = 12, duration = 300} = {}) {
        if (still()) return;
        const calm = level() === 'calm';
        let index = 0;
        for (const node of [...nodes].filter(node => node.isConnected && visible(node.getBoundingClientRect())).slice(0, 40))
            node.animate([calm ? {opacity: 0} : {opacity: 0, translate: `0 ${rise}px`}, {}],
                {duration: calm ? 160 : duration, delay: calm ? 0 : step * Math.min(index++, max - 1), easing: SOFT, fill: 'backwards'});
    }
    function enter(node, {x = 0, y = 0, time = 200, easing = SOFT, fade: dim = true} = {}) {
        if (still()) return;
        const calm = level() === 'calm';
        if (calm || dim) node.animate([{opacity: 0}, {}], {duration: calm ? 140 : time, easing: calm ? 'ease-out' : easing});
        if (!calm && (x || y)) node.animate([{translate: `${typeof x === 'number' ? x + 'px' : x} ${typeof y === 'number' ? y + 'px' : y}`}, {translate: '0 0'}], {duration: time, easing});
    }

    // ---- messages at the foot of the page -----------------------------------------
    // node -> how far it stands above its own place. The newest is the last.
    const toasts = new Map();
    function arrange() {
        let above = 0;
        for (const [node, lift] of [...toasts].reverse()) {
            if (!node.isConnected) { toasts.delete(node); continue; }
            if (leaving.has(node)) continue;
            if (lift !== above) {
                const start = getComputedStyle(node).translate;
                node.style.translate = above ? `0 ${-above}px` : '';
                toasts.set(node, above);
                if (!still()) node.animate([{translate: start === 'none' ? '0 0' : start}, {}], {duration: 240, easing: GLIDE});
            }
            above += node.offsetHeight + 10;
        }
    }
    function toast(node) {
        if (still()) return;
        toasts.delete(node);
        toasts.set(node, 0);
        node.animate([{opacity: 0, ...(level() === 'full' && {translate: '0 16px'})}, {}], {duration: 200, easing: SOFT});
        arrange();
    }

    // ---- pressing -----------------------------------------------------------------
    let held = null;
    const release = () => {
        if (!held) return;
        const {node, depth, down} = held;
        held = null;
        const at = getComputedStyle(node).scale;
        down.cancel();
        // A quick tap has hardly begun to go down; it goes the rest of the way first.
        const quick = Number.parseFloat(at) > depth + (1 - depth) / 2 || at === 'none';
        if (node.isConnected) node.animate([{scale: at === 'none' ? '1' : at, easing: quick ? 'ease-out' : SPRING}, ...(quick ? [{scale: String(depth), offset: .22, easing: SPRING}] : []), {scale: '1'}], {duration: quick ? 320 : 260});
    };
    document.addEventListener('pointerdown', event => {
        release();
        if (event.button || level() !== 'full' || still()) return;
        const path = event.composedPath?.() || [event.target], target = path[0];
        const node = target?.closest?.(path.some(part => part.id === 'tigerest-pro-mode') ? PRESSED_IN_PRO : PRESSED);
        if (!node || node.disabled || event.pointerType === 'touch' && node.matches(ROWS)) return;
        // A wide button goes in by as many pixels as a small one, not by as many percent.
        const depth = Math.max(.96, 1 - 8 / Math.max(node.offsetWidth, 1)), box = node.getBoundingClientRect();
        // Pressed on its very edge it stays as it is, or the finger would come up beside it.
        const inside = (at, start, size) => Math.min(at - start, start + size - at) > size * (1 - depth) / 2 + 3;
        if (!inside(event.clientX, box.left, box.width) || !inside(event.clientY, box.top, box.height)) return;
        held = {node, depth, down: node.animate([{}, {scale: String(depth)}], {duration: 90, easing: 'ease-out', fill: 'forwards'})};
    }, {capture: true, passive: true});
    for (const type of ['pointerup', 'pointercancel', 'dragstart']) document.addEventListener(type, release, {capture: true, passive: true});
    window.addEventListener('blur', release);

    window.TigerestMotion = Object.freeze({level, still, refresh, flow, open, close, finish, afterwards, menu, arrive, enter, toast, from});

    const mount = () => {
        refresh();
        const style = document.createElement('style');
        style.id = 'tigerest-live-motion-style';
        // allow-discrete keeps a closed dialog, and its backdrop, above everything until the timer above lets it go.
        style.textContent = `.tg-leaving { pointer-events: none !important; }
            dialog.tg-leaving, dialog.tg-leaving::backdrop { transition: overlay 1s allow-discrete, display 1s allow-discrete !important; }`;
        document.head.appendChild(style);
    };
    refresh();
    if (document.head) mount();
    else document.addEventListener('DOMContentLoaded', mount, {once: true});
    reduced.addEventListener?.('change', refresh);
})();
