(()=>{'use strict';function ready(){const meta=document.querySelector('meta[name="viewport"]')||document.head.appendChild(document.createElement('meta'));meta.name='viewport';meta.content='width=device-width, initial-scale=1, maximum-scale=1, viewport-fit=cover';document.documentElement.dataset.tigerestPlatform='ipad';}if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',ready,{once:true});else ready();})();

(()=>{let identity='';const timer=setInterval(()=>{const client=window.ApiClient;if(!client || !window.TigerestCommunityClient || !window.tigerestIPadApi)return;const session=window.TigerestCommunityClient.session(client)||{};const next=JSON.stringify(session);if(next===identity)return;identity=next;window.tigerestIPadApi.system.setEmbySession(session).catch(()=>{identity='';});},1000);const leave=event=>{if(!event.isTrusted||(event.target!==document&&event.target!==window))return;window.removeEventListener('pagehide',leave);clearInterval(timer);};window.addEventListener('pagehide',leave);})();

// Emby's menu on a work of the anime wall, for a finger and for an iPad's pointer. The wall (native/animeWall.js)
// opens that menu when its root hears `contextmenu` on a poster, a line of the list or an entry of the schedule.
// This web view sends the page no such event for a finger held still. For a pointer's secondary click it sends
// the press of the secondary button, sometimes with a `contextmenu`, all naming the document and no place
// (-1,-1); the place comes with another press beside it, before or after, or with the release. What the web
// view shows by itself is the system's own menu for the picture, which ipadResponsive.css turns off on the wall.
// So the request is made here, at the finger or the pointer.
(()=>{
    const HOLD = 500, SLACK = 10;   // how long a finger rests before the menu is asked for, and how far it may wander meanwhile
    const SAME = 100, SOON = 1000;  // presses this close in time are one click; what belongs to a click comes within this
    let held = null, swallow = false, turn = 0, down = null, pointer = null, wanted = -Infinity, answered = -Infinity;
    const wall = node => node instanceof Element ? node.closest('.tgw') : null;
    const placed = event => event.clientX >= 0 && event.clientY >= 0 && (event.clientX > 0 || event.clientY > 0);
    // True when the wall took the request for a work of its own. What the press that asked would do besides
    // is then not done: the click the web view may make of its release would open the work under the menu, or
    // close the menu where it lands beside it.
    const ask = (x, y) => {
        const target = document.elementFromPoint(x, y);
        turn++;
        swallow = Boolean(wall(target)) && !target.dispatchEvent(new MouseEvent('contextmenu',
            {bubbles: true, cancelable: true, composed: true, view: window, clientX: x, clientY: y, screenX: x, screenY: y, button: 2, buttons: 2}));
        return swallow;
    };
    // The click of a release comes at once or not at all; a later one (a key on a keyboard) is somebody's own.
    const expire = after => { const mine = turn; if (swallow) setTimeout(() => { if (turn === mine) swallow = false; }, after); };
    const drop = () => { if (held) clearTimeout(held.timer); held = null; };
    const quiet = event => { event.preventDefault(); event.stopImmediatePropagation(); };

    // A pointer's secondary click, once its place is known. Off the wall it is nobody's here.
    const answer = (at, place, event) => {
        wanted = -Infinity;
        if (!wall(document.elementFromPoint(place.x, place.y))) return;
        answered = at;
        if (event) quiet(event);
        drop();
        // (The button may be up already, or come up later: either way within the second.)
        if (ask(place.x, place.y)) expire(SOON);
    };
    // What the web view sends of a secondary click that names no element: the press of the button, its `contextmenu`.
    const secondary = event => {
        if (event.timeStamp - answered < SOON) { quiet(event); return; }
        const place = placed(event) ? {x: event.clientX, y: event.clientY} : down && event.timeStamp - down.at < SAME ? down : pointer;
        if (place) answer(event.timeStamp, place, event);
        else wanted = event.timeStamp;
    };
    // The place of a secondary click that was waiting for one.
    const settle = event => {
        if (event.timeStamp - wanted > SOON || !placed(event)) return false;
        answer(event.timeStamp, {x: event.clientX, y: event.clientY}, null);
        return true;
    };

    addEventListener('pointerdown', event => {
        const mouse = event.pointerType === 'mouse';
        if (event.isTrusted && mouse && event.button === 2 && !placed(event)) { secondary(event); return; }
        drop(); swallow = false; turn++;
        const x = event.clientX, y = event.clientY;
        down = {x, y, at: event.timeStamp};
        pointer = mouse ? {x, y} : null;
        // A press that came with a secondary click is that click's place, not a finger's.
        if (settle(event) || event.timeStamp - answered < SAME) return;
        if (event.pointerType !== 'touch' || !event.isPrimary || !wall(event.target)) return;
        held = {id: event.pointerId, x, y, timer: setTimeout(() => { held = null; ask(x, y); }, HOLD)};
    }, true);
    addEventListener('pointermove', event => {
        if (event.pointerType === 'mouse') { if (placed(event)) pointer = {x: event.clientX, y: event.clientY}; }
        // The wall scrolls under a finger that moves.
        else if (held && event.pointerId === held.id && Math.hypot(event.clientX - held.x, event.clientY - held.y) > SLACK) drop();
    }, true);
    for (const name of ['pointerup', 'pointercancel']) addEventListener(name, event => { if (event.button === 2) settle(event); drop(); expire(400); }, true);
    addEventListener('scroll', drop, true);
    document.documentElement.addEventListener('pointerleave', event => { if (event.pointerType === 'mouse') pointer = null; });
    for (const name of ['mousedown', 'mouseup', 'click']) addEventListener(name, event => {
        if (event.isTrusted && event.button === 2 && name !== 'click') {
            if (name === 'mouseup') settle(event);
            else if (event.target === document.documentElement) { secondary(event); return; }
        }
        if (!swallow) return;
        if (name === 'click') swallow = false;
        quiet(event);
    }, true);
    // The web view's own request: one that names an element is the wall's to answer as it is. (The request made
    // here is not the web view's and passes.)
    addEventListener('contextmenu', event => { if (event.isTrusted && event.target === document.documentElement) secondary(event); }, true);
})();

// The client's settings window (native/nativeshell.js) ends where the keyboard begins. The keyboard lies over
// this web view without making the page smaller, so the window's lower rows were behind it and could not be
// scrolled out: on the account page 保存密码 and the PIN were reached only after the keyboard was put away.
(()=>{
    const view = window.visualViewport;
    if (!view) return;
    let field = null;
    const fit = () => {
        const settings = document.getElementById('tigerest-settings-overlay');
        if (!settings) { field = null; return; }
        // A keyboard, or only its bar when a hardware one is used; a page zoomed in does not count.
        // Measured against the page's own height: innerHeight shrinks too once WebKit has moved the page up.
        const up = view.scale < 1.01 && document.documentElement.clientHeight - view.height > 20;
        // WebKit moves the page up by the keyboard's height, and the window goes back to where the screen shows it.
        settings.style.top = up ? Math.max(0, view.offsetTop) + 'px' : '';
        settings.style.bottom = up ? 'auto' : '';
        settings.style.height = up ? view.height + 'px' : '';
        // Nothing of the screen's lower edge is left to keep clear of: the lists end at the keyboard.
        settings.style.setProperty('--tgs-bottom', up ? '0px' : '');
        const now = up && settings.contains(document.activeElement) ? document.activeElement : null;
        // Once for each field: the window grew shorter under it. Afterwards the scrolling is the finger's.
        if (now && now !== field && now.matches('input,textarea,select')) now.scrollIntoView({block: 'center'});
        field = now;
    };
    view.addEventListener('resize', fit);
    view.addEventListener('scroll', fit);
    document.addEventListener('focusin', () => requestAnimationFrame(fit));
})();
