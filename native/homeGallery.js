(function () {
    'use strict';
    // The home (3.3.6): a top bar; the work being watched beside what airs
    // today; the media folders as banners; then two rows of posters, the
    // summary (continue watching or the favorites) and the works of the chosen
    // folder. The big picture follows whichever row was chosen last.
    const styleId = 'tigerest-home-gallery-style';
    const identity = api => api ? [api.serverAddress(), api.serverId(), api.getCurrentUserId()].join('|') : '';
    // The same without the address: a server that answers at another one is still the same.
    const who = api => api ? api.serverId() + '|' + api.getCurrentUserId() : '';
    // The system's switch, or 动态效果 = 关闭 (liveMotion.js).
    const reduced = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches || window.TigerestMotion?.level() === 'off';
    const hoverable = () => window.matchMedia('(hover: hover)').matches;
    const pad2 = value => String(value).padStart(2, '0');
    const focusVisible = node => { try { return node.matches(':focus-visible'); } catch (error) { return true; } };
    // A pointer or held arrow key crossing a row selects every cover on its
    // way; artwork loads only for the cover it rests on for this long.
    const settleMs = 120;
    // Decoded artwork fades in over FADE_MS, moving the last 12 px. Artwork
    // that has not arrived after STALL_MS lets the previous work fade out.
    const FADE_MS = 320, STALL_MS = 450, ROTATE_MS = 6500, PRESS_MS = 520;
    const FADE_EASE = 'cubic-bezier(.2,.8,.2,1)';
    // A row turns to another folder in one step, once the posters in view are
    // decoded or POSTER_MS have passed. What a folder showed last is kept: older
    // than FRESH_MS it is shown and read again behind it, and the folders not
    // looked at yet are read ahead unless that was done in the last AHEAD_MS.
    const POSTER_MS = 250, FRESH_MS = 60000, AHEAD_MS = 600000, AHEAD_WAIT = 1800;
    const FAVORITES = Object.freeze({Id: 'tigerest-favorites', Name: '我的收藏', kind: 'favorites'});
    // The default banners keep their subject at 73% across; the favorites
    // album keeps its bookmark in frame at 92%.
    const ART_FOCUS = Object.freeze({anime: '73% 50%', movies: '73% 50%', series: '73% 50%', favorites: '92% 50%'});
    const everywhere = library => library?.kind === 'favorites' || library?.kind === 'continue';
    const folderOf = library => everywhere(library) ? FAVORITES : library;
    const artKey = library => everywhere(library) ? 'favorites'
        : /动漫|动画|番剧|新番|[阿啊]你妹|anime|アニメ/i.test(library.Name || '') ? 'anime' : library.CollectionType === 'movies' ? 'movies' : 'series';
    const artBase = options => options.artBase || window.jmpInfo?.homeArtPath || ((window.jmpInfo?.scriptPath || '') + '/home-art');

    // Icons are constant markup; nothing from a server or a person is ever
    // written as HTML here, only as text.
    const PATHS = {
        next: '<path d="M9 6l6 6-6 6"/>', back: '<path d="M15 6l-6 6 6 6"/>', down: '<path d="M6 9l6 6 6-6"/>',
        play: '<path d="M8 5.5v13l10.5-6.5z" fill="currentColor"/>',
        search: '<circle cx="11" cy="11" r="6.5"/><path d="M20 20l-4.2-4.2"/>',
        gear: '<circle cx="12" cy="12" r="3.1"/><path d="M19.4 13.5a7.6 7.6 0 0 0 0-3l1.9-1.5-2-3.4-2.2.9a7.6 7.6 0 0 0-2.6-1.5L14.2 2.7H9.8L9.5 5a7.6 7.6 0 0 0-2.6 1.5l-2.2-.9-2 3.4 1.9 1.5a7.6 7.6 0 0 0 0 3l-1.9 1.5 2 3.4 2.2-.9A7.6 7.6 0 0 0 9.5 19l.3 2.3h4.4l.3-2.3a7.6 7.6 0 0 0 2.6-1.5l2.2.9 2-3.4z"/>',
        tune: '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2"/><circle cx="9" cy="17" r="2"/>',
        bars: '<path d="M5 10v4M9 6v12M13 8.5v7M17 11v2"/>',
        check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
        close: '<path d="M6 6l12 12M18 6L6 18"/>',
        image: '<rect x="3" y="5" width="18" height="14" rx="2"/><circle cx="8.5" cy="10" r="1.5"/><path d="M20 16l-5-5-8 8"/>',
        refresh: '<path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3M19.5 4.5V9H15"/>',
        home: '<path d="M4 11l8-7 8 7v8.5a.5.5 0 0 1-.5.5H15v-6H9v6H4.5a.5.5 0 0 1-.5-.5z"/>',
        library: '<path d="M5 4v16M9.5 4v16M14 5l5 15"/>',
        calendar: '<rect x="4" y="5" width="16" height="15" rx="2"/><path d="M4 10h16M9 3v4M15 3v4"/>',
        heart: '<path d="M12 20s-7.5-4.6-7.5-10.2A4.2 4.2 0 0 1 12 7.3a4.2 4.2 0 0 1 7.5 2.5C19.5 15.4 12 20 12 20z"/>'
    };
    const icon = (name, size = 18) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false">${PATHS[name]}</svg>`;

    function reveal(list, item) {
        const frame = list.getBoundingClientRect(), box = item.getBoundingClientRect();
        if (box.top < frame.top) list.scrollTop += box.top - frame.top;
        else if (box.bottom > frame.bottom) list.scrollTop += box.bottom - frame.bottom;
        if (box.left < frame.left) list.scrollLeft += box.left - frame.left;
        else if (box.right > frame.right) list.scrollLeft += box.right - frame.right;
    }
    // Animations running on the host or its ancestors, such as a page entrance,
    // move it by transforms that getBoundingClientRect includes. Return the top
    // where it settles: undo their translate and scale, outermost first. Static
    // transforms stay; settle() receives each animation to measure again after.
    function settledTop(node, settle) {
        const moving = [];
        let exact = true;
        for (let element = node; element; element = element.parentElement) {
            const running = (element.getAnimations?.() || []).filter(animation => animation.playState !== 'finished');
            running.forEach(settle);
            if (!running.some(animation => animation.effect?.getKeyframes?.().some(frame => 'transform' in frame))) continue;
            const style = getComputedStyle(element);
            if (style.transform === 'none') continue;
            const matrix = new DOMMatrixReadOnly(style.transform);
            if (matrix.b || matrix.m14 || matrix.m24 || matrix.m34 || !(matrix.d > 0)) exact = false;
            else moving.unshift({element, scale: matrix.d, shift: matrix.f, origin: parseFloat(style.transformOrigin.split(' ')[1]) || 0});
        }
        let undo = top => top;
        if (exact) for (const {element, scale, shift, origin} of moving) {
            const outer = undo, start = outer(element.getBoundingClientRect().top) - shift - origin * (1 - scale);
            undo = top => start + origin + (outer(top) - start - origin - shift) / scale;
        }
        return undo(node.getBoundingClientRect().top);
    }

    const css = `
    body.tg-home-active .skinHeader, body.tg-home-active .mainDrawer, body.tg-home-active .appFooter, body.tg-home-active .appfooter { display: none !important; }
    /* Without an Emby header the updater adds a floating entry. Its live
       counterpart already sits in this toolbar, next to the window controls. */
    body.tg-home-active #tigerest-update-button.tg-update-fallback { display: none !important; }
    body.tg-home-active .view-home-home { left: 0 !important; right: 0 !important; width: 100% !important; margin: 0 !important; padding: 0 !important; }
    .tg-home-host { overflow-y: auto; overflow-x: hidden; overscroll-behavior: contain; scrollbar-width: thin; scrollbar-color: #434954 transparent; background: transparent;
        scroll-padding-top: calc(78px + var(--tgs-safe-top, 0px)); }
    .tg-home { --edge: clamp(20px, 3.65vw, 90px); --gutter: clamp(14px, 1.55vw, 30px); --gap: clamp(12px, 1.4vw, 26px);
        --pad-l: calc(var(--edge) + var(--tgs-safe-left, 0px)); --pad-r: calc(var(--edge) + var(--tgs-safe-right, 0px));
        --accent: var(--tgs-accent, #FFB638); --accent-rgb: var(--tgs-accent-rgb, 255 182 56); --on: var(--tgs-text, #F6F8FC); --sub: var(--tgs-text-muted, #A6AEBD);
        box-sizing: border-box; position: relative; isolation: isolate; flex: none; width: 100%; max-width: 2100px; margin: 0 auto; min-height: var(--home-viewport, 100%);
        display: grid; grid-template-columns: minmax(0, 2.12fr) minmax(300px, 1fr); column-gap: var(--gutter); align-content: start;
        grid-template-areas: "bar bar" "stage today" "nav nav" "rail rail" "tabs tabs"; grid-template-rows: auto auto auto 1fr auto;
        padding: 0 var(--pad-r) calc(clamp(96px, 11.5vw, 250px) + var(--tgs-safe-bottom, 0px)) var(--pad-l);
        color: var(--on); text-align: left; font: 15px/1.5 'Segoe UI Variable','Segoe UI','HarmonyOS Sans SC','PingFang SC','Microsoft YaHei UI',system-ui,sans-serif;
        font-variant-numeric: tabular-nums; -webkit-font-smoothing: antialiased; }
    .tg-home.tg-no-today { grid-template-areas: "bar bar" "stage stage" "nav nav" "rail rail" "tabs tabs"; }
    :where(.tg-home, .tg-home-dialog, .tg-detail-bar) *, :where(.tg-home, .tg-home-dialog, .tg-detail-bar) *::before, :where(.tg-home, .tg-home-dialog, .tg-detail-bar) *::after { box-sizing: border-box; }
    :where(.tg-home, .tg-home-dialog, .tg-detail-bar) button { display: inline-flex; align-items: center; justify-content: center; gap: 6px; margin: 0; padding: 0; border: 0; background: none;
        font: inherit; color: inherit; cursor: pointer; -webkit-tap-highlight-color: transparent; }
    :where(.tg-home, .tg-home-dialog) button:disabled { cursor: default; }
    :where(.tg-home, .tg-home-dialog, .tg-detail-bar) button:focus-visible { outline: 2px solid var(--accent, #FFB638); outline-offset: 2px; }
    :where(.tg-home, .tg-home-dialog, .tg-detail-bar) svg { flex: none; }
    .tg-home [hidden], .tg-home-dialog [hidden], .tg-detail-bar [hidden] { display: none !important; }
    .tg-home h2, .tg-home p { margin: 0; }

    .tg-home-bar { grid-area: bar; position: sticky; top: 0; z-index: 5; display: flex; align-items: center; gap: clamp(20px, 4vw, 80px);
        min-height: calc(74px + var(--tgs-safe-top, 0px)); padding: var(--tgs-safe-top, 0px) var(--pad-r) 0 var(--pad-l);
        margin: 0 calc(-1 * var(--pad-r)) 0 calc(-1 * var(--pad-l)); background: rgb(14 18 27 / .74); backdrop-filter: blur(20px) saturate(1.4); -webkit-backdrop-filter: blur(20px) saturate(1.4);
        box-shadow: 0 1px 0 #ffffff12; }
    /* At the top of the page the bar lies on the night sky. */
    .tg-home-bar { transition: background-color .18s ease; }
    .tg-home-host > .tg-home > .tg-home-bar:not(.is-scrolled), .tg-home-frame > .tg-home-bar:not(.is-scrolled) { background: transparent; backdrop-filter: none; -webkit-backdrop-filter: none; }
    .tg-home-brand { display: flex; align-items: center; gap: 10px; font-size: 23px; letter-spacing: -.65px; white-space: nowrap; }
    .tg-home-brand img { display: block; flex: none; width: 30px; height: 30px; }
    .tg-home-brand b { font-weight: 690; }
    .tg-home-links { display: flex; align-items: center; gap: clamp(18px, 2.25vw, 44px); }
    .tg-home-links button { position: relative; height: 40px; color: #d1d6df; font-weight: 500; white-space: nowrap; }
    .tg-home-links button:hover, .tg-home-links button[aria-current=page] { color: #fff; }
    .tg-home-links button[aria-current=page]::after { content: ''; position: absolute; left: 50%; bottom: 0; width: 20px; height: 3px; transform: translateX(-50%); border-radius: 3px; background: var(--accent); }
    /* A menu of the bar hangs from the button that opens it. */
    .tg-bar-menu { position: absolute; z-index: 2; top: calc(100% - 4px); right: var(--pad-r); width: min(272px, calc(100% - 32px)); overflow: auto; overscroll-behavior: contain;
        max-height: calc(100vh - 100px - var(--tgs-safe-top, 0px) - var(--tgs-safe-bottom, 0px)); padding: 7px; border: 1px solid #ffffff20; border-radius: 16px; background: #20252f; box-shadow: 0 18px 60px #0008; }
    .tg-bar-menu button { justify-content: flex-start; width: 100%; min-height: 42px; padding: 8px 13px; border-radius: 10px; text-align: left; overflow-wrap: anywhere; }
    .tg-bar-menu button:is(:hover, :focus-visible) { background: #ffffff12; color: #fff; }
    .tg-bar-menu hr { border: 0; border-top: 1px solid #ffffff18; margin: 6px 10px; }
    .tg-home-tools { margin-left: auto; display: flex; align-items: center; gap: clamp(4px, .7vw, 12px); min-width: 0; }
    .tg-home-tool { width: 40px; min-width: 36px; height: 40px; border-radius: 12px; color: #e7ebf3; }
    .tg-home-tool:hover { background: #ffffff17; }
    .tg-home-tool svg { width: 21px; height: 21px; }
    .tg-home-tools :is([data-tigerest-update], [data-tigerest-messages]) { position: relative; }
    .tg-home-tools [data-update-dot], .tg-home-tools [data-unread]::after { content: ""; position: absolute; top: 5px; right: 5px; width: 7px; height: 7px; border-radius: 50%; background: #ff6872; box-shadow: 0 0 0 2px #171b24; }
    .tg-home-tools [data-tigerest-messages] { width: 40px; min-width: 36px; height: 40px; padding: 0; gap: 0; font-size: 0; }
    .tg-home-tools [data-tigerest-messages] svg { pointer-events: none; }
    .tg-home .tg-home-tools :is(.tigerest-home-server, .tg-home-window-mode) { height: 40px; min-height: 40px; padding: 0 12px; border: 1px solid #ffffff1c;
        border-radius: 12px; background: #ffffff0d; color: #e7ebf3; font-size: 13px; font-weight: 600; line-height: 1; white-space: nowrap; }
    .tg-home .tg-home-tools :is(.tigerest-home-server, .tg-home-window-mode):hover { background: #ffffff1c; border-color: rgb(var(--accent-rgb) / .55); color: #fff; }

    .tg-home-hero { grid-area: stage; position: relative; isolation: isolate; overflow: hidden; height: clamp(320px, 26vw, 480px); margin-top: 6px; min-width: 0;
        border-radius: 20px; background: linear-gradient(105deg, #121a33, #1d2a55); display: flex; flex-direction: column; justify-content: space-between; align-items: flex-start;
        padding: clamp(22px, 2.45vw, 50px); cursor: pointer; touch-action: pan-y pinch-zoom; user-select: none; -webkit-user-select: none; }
    .tg-hero-images { position: absolute; inset: 0; z-index: -2; overflow: hidden; pointer-events: none; }
    .tg-poster-image { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; object-position: 62% 30%; }
    .tg-poster-image.tg-pending { opacity: 0; }
    .tg-poster-image.is-poster { left: auto; width: 61%; object-position: 50% 28%; -webkit-mask-image: linear-gradient(to right, transparent, #000 45%); mask-image: linear-gradient(to right, transparent, #000 45%); }
    .tg-hero-shade { position: absolute; inset: 0; z-index: -1; pointer-events: none;
        background: linear-gradient(90deg, #0b122cd9, #0b122c52 45%, transparent 78%), linear-gradient(0deg, #070b1a66, transparent 48%); }
    .tg-hero-label { position: relative; isolation: isolate; display: flex; align-items: center; gap: 8px; min-width: 0; max-width: 70%; color: #e2e9fe; font-size: 14px; font-weight: 500; text-shadow: 0 1px 6px #090b1844; }
    .tg-hero-label::before { content: ''; position: absolute; inset: -4px -9px; z-index: -1; pointer-events: none; border-radius: 10px; background: #070d1ca8; }
    .tg-hero-label svg { color: var(--accent); stroke-width: 2.7; }
    .tg-hero-kicker { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
    /* Follow the copy as it wraps. Keep the bright side of the still clear. */
    .tg-hero-copy { position: relative; isolation: isolate; min-width: 0; max-width: min(82%, 820px); }
    .tg-hero-copy::before { content: ''; position: absolute; inset: -102px -185px -56px -56px; z-index: -1; pointer-events: none;
        background: linear-gradient(to bottom, transparent, #080d1a82 102px, #080d1ab5 140px, #080d1ab5 calc(100% - 125px), #080d1a58);
        -webkit-mask-image: linear-gradient(90deg, #0003, #000 calc(100% - 185px), transparent);
        mask-image: linear-gradient(90deg, #0003, #000 calc(100% - 185px), transparent); }
    .tg-hero-title { margin: 0 0 10px; font-size: clamp(30px, 3.2vw, 60px); font-weight: 700; letter-spacing: .03em; line-height: 1.22; overflow-wrap: anywhere;
        text-shadow: 0 2px 12px #0003; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; overflow: hidden; }
    .tg-hero-subtitle { font-size: clamp(13px, 1.05vw, 18px); color: #e4e9f6; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tg-hero-overview { margin-top: 10px !important; max-width: 560px; color: #e2e7f2; font-size: 14px; line-height: 1.7; text-shadow: 0 1px 4px #0a0d28b0;
        display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; overflow: hidden; }
    .tg-hero-actions { display: flex; align-items: center; gap: 12px; margin-top: clamp(16px, 1.8vw, 34px); white-space: nowrap; }
    .tg-hero-actions button { height: 45px; padding: 0 22px; border-radius: 23px; font-size: 14px; font-weight: 600; }
    .tg-hero-actions .tg-hero-primary { background: #fff; color: #121621; }
    .tg-hero-actions .tg-hero-primary:hover { box-shadow: 0 0 0 3px rgb(var(--accent-rgb) / .38); }
    .tg-hero-actions .tg-hero-secondary { background: #e1edff1f; color: #fff; backdrop-filter: blur(12px); -webkit-backdrop-filter: blur(12px); }
    .tg-hero-actions .tg-hero-secondary:hover { background: #e1edff40; }
    /* How far the work has been watched, by the button that goes on with it. */
    .tg-hero-watch { display: flex; align-items: center; gap: 12px; margin-top: 14px; color: #e4e9f6; font-size: 13px; line-height: 16px; white-space: nowrap; text-shadow: 0 1px 4px #0a0d28b0; }
    .tg-hero-watch > span:first-child { flex: 0 1 220px; min-width: 90px; height: 5px; overflow: hidden; border-radius: 3px; background: #dfe6fb4a; }
    .tg-hero-watch i { display: block; min-width: 5px; height: 100%; border-radius: 3px; background: var(--accent); }
    .tg-hero-watch:not([hidden]) + .tg-hero-actions { margin-top: clamp(14px, 1.3vw, 24px); }
    /* Turning the pictures: the buttons, the number and the mark between them are one control. */
    .tg-hero-nav { position: absolute; right: 22px; bottom: clamp(24px, 2.5vw, 46px); display: flex; align-items: center; gap: 2px; padding: 3px; border: 1px solid #ffffff20; border-radius: 22px; background: #10162cb8; }
    .tg-hero-nav button { width: 36px; height: 36px; border-radius: 50%; color: #fff; }
    .tg-hero-nav button:hover { background: #ffffff1f; color: var(--accent); }
    .tg-hero-page { display: flex; flex-direction: column; align-items: center; gap: 5px; min-width: 52px; padding: 0 4px; }
    .tg-hero-counter { font-size: 12px; line-height: 14px; letter-spacing: .04em; color: #e4e9f6; white-space: nowrap; }
    .tg-hero-track { position: relative; width: 100%; height: 3px; overflow: hidden; border-radius: 2px; background: #dfe6fb3d; }
    .tg-hero-track i { position: absolute; top: 0; bottom: 0; left: 0; border-radius: 2px; background: var(--accent); transition: left .32s cubic-bezier(.2,.8,.2,1); }
    .tg-home-status { position: absolute; inset: 0; z-index: 2; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 14px;
        padding: 24px; text-align: center; color: #c7ccd8; background: #141a2b; cursor: default; }
    .tg-home-retry { height: 40px; padding: 0 22px !important; border-radius: 20px; background: #ffffff14 !important; border: 1px solid #ffffff2a !important; }

    .tg-today { grid-area: today; display: flex; flex-direction: column; min-width: 0; height: clamp(320px, 26vw, 480px); margin-top: 6px; overflow: hidden;
        border-radius: 20px; background: var(--tgs-glass, #1a1e27); border: 1px solid var(--tgs-glass-border, transparent); box-shadow: var(--tgs-glass-edge, none);
        --side: clamp(14px, 1.6vw, 30px); padding: 0 var(--side) 10px; }
    .tg-today-head { display: flex; align-items: center; gap: 12px; min-height: 58px; flex: none; padding-top: 6px; }
    .tg-today-head h2 { font-size: clamp(17px, 1.37vw, 25px); font-weight: 650; white-space: nowrap; }
    .tg-today-date { min-width: 0; color: var(--sub); font-size: 13px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tg-week { margin-left: auto; min-height: 40px; gap: 3px !important; color: var(--sub); font-size: 14px; white-space: nowrap; }
    .tg-week:hover { color: var(--accent); }
    .tg-broadcasts { flex: 1; min-height: 0; display: grid; grid-template-columns: minmax(0, 1fr); /* a long title ends in an ellipsis, not past the edge */ grid-auto-rows: 25%; overflow: hidden auto; scrollbar-width: none; }
    .tg-broadcasts::-webkit-scrollbar { display: none; }
    /* More than fit: the next one shows its top half, and a scrollbar of our
       own stays in sight on the left, where the system's would hide itself. */
    .tg-today-body { position: relative; flex: 1; min-height: 0; display: flex; flex-direction: column; }
    .tg-today-body.is-more .tg-broadcasts { grid-auto-rows: max(48px, 22.2%); }
    .tg-today-body.is-more .tg-broadcast { min-height: 48px; }
    .tg-today-bar { position: absolute; left: calc(var(--side) / -2 - 8px); top: 4px; bottom: 4px; width: 16px; cursor: pointer; touch-action: none; }
    .tg-today-bar[hidden] { display: none; }
    .tg-today-bar::before, .tg-today-bar i { content: ''; position: absolute; left: 6px; width: 4px; border-radius: 2px; }
    .tg-today-bar::before { top: 0; bottom: 0; background: #ffffff17; }
    .tg-today-bar i { min-height: 24px; background: var(--accent); opacity: .85; }
    .tg-today-bar:hover i, .tg-today-bar.is-held i { opacity: 1; }
    .tg-today-note { align-self: center; color: var(--sub); font-size: 13px; }
    .tg-today-body.is-off .tg-broadcasts { display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 10px; overflow: hidden; }
    .tg-today-off { flex: 0 1 240px; min-height: 0; aspect-ratio: 4 / 3; max-width: 92%; background: var(--tg-art-today-off) center / contain no-repeat; transform-origin: 50% 97%; }
    .tg-today-body.is-off .tg-today-note { flex: none; margin: 0; font-size: 14px; }
    .tg-broadcast { position: relative; width: 100%; min-height: 56px; justify-content: flex-start !important; gap: clamp(10px, 1vw, 20px) !important; text-align: left; }
    .tg-broadcast + .tg-broadcast { border-top: 1px solid #ffffff10; }
    .tg-broadcast time { flex: none; width: 44px; color: #dbe1ec; font-size: 14px; font-weight: 600; line-height: 1.25; }
    .tg-broadcast-art { flex: none; height: 73%; aspect-ratio: 5 / 7; border-radius: 6px; overflow: hidden; background: #262c3a; }
    .tg-broadcast-art img { display: block; width: 100%; height: 100%; object-fit: cover; }
    .tg-broadcast-text { flex: 1; min-width: 0; }
    .tg-broadcast strong, .tg-broadcast small { display: block; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
    .tg-broadcast strong { font-size: clamp(14px, 1.05vw, 18px); font-weight: 600; }
    .tg-broadcast small { margin-top: 4px; font-size: 12px; color: var(--sub); }
    .tg-broadcast .is-new { color: #ffabb6; }
    .tg-broadcast .is-in { color: #8ddbc0; }
    .tg-broadcast .is-wait { color: var(--accent); }
    .tg-broadcast > svg { margin-left: auto; color: #8c96aa; }
    .tg-broadcast:hover strong { color: var(--accent); }

    .tg-home-nav { grid-area: nav; margin: var(--gutter) 0 28px; min-width: 0; }
    .tg-library-list { display: grid; grid-template-columns: repeat(var(--visible, 4), minmax(0, 1fr)); gap: var(--gutter); }
    .tg-home .tg-library { position: relative; isolation: isolate; overflow: hidden; height: clamp(88px, 7.6vw, 152px); padding: 0 8%; border-radius: 14px;
        justify-content: flex-start; text-align: left; background: var(--tgs-glass, #171b24); box-shadow: inset 0 0 0 1px #ffffff12, var(--tgs-glass-edge, 0 0 #0000); touch-action: manipulation; -webkit-touch-callout: none; }
    .tg-library-art { position: absolute; inset: 0; z-index: -2; width: 100%; height: 100%; object-fit: cover; object-position: 73% 50%; pointer-events: none; transition: transform .26s; }
    .tg-library[data-art=favorites] { container-type: inline-size; }
    .tg-library[data-art=favorites] .tg-library-art:not(.is-custom) { object-position: 92% 50%; }
    .tg-library::before { content: ''; position: absolute; inset: 0; z-index: -1; pointer-events: none; background: linear-gradient(90deg, #0d101fab, #0d101f48 43%, transparent 79%); }
    .tg-library-label { display: flex; align-items: center; gap: 6px; min-width: 0; font-size: clamp(18px, 1.38vw, 26px); font-weight: 650; letter-spacing: .025em; text-shadow: 0 2px 8px #0006; }
    .tg-library-art.is-custom + .tg-library-label { position: relative; isolation: isolate; }
    .tg-library-art.is-custom + .tg-library-label::before { content: ''; position: absolute; inset: -152px -64px -152px -100px; z-index: -1; pointer-events: none;
        background: linear-gradient(90deg, #0d101f52 100px, #0d101fa8 calc(100% - 64px), transparent); }
    .tg-library-name { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
    .tg-library-label svg { opacity: .8; }
    .tg-library:hover .tg-library-art { transform: scale(1.06); }
    .tg-library:hover .tg-library-label svg { color: var(--accent); opacity: 1; }
    .tg-home[data-source=recent] .tg-library.is-selected { outline: 2px solid var(--accent); outline-offset: 2px; }
    .tg-home[data-source=recent] .tg-library.is-selected .tg-library-label svg { color: var(--accent); opacity: 1; }
    .tg-library.tg-dragging { opacity: .45; }
    .tg-library.tg-drop-target { outline: 2px dashed rgb(var(--accent-rgb) / .85); outline-offset: 2px; }
    @container (max-width: 185px) { .tg-library-art:not(.is-custom) { -webkit-mask-image: linear-gradient(90deg, #0003 35%, #0006 59%, #000 78%); mask-image: linear-gradient(90deg, #0003 35%, #0006 59%, #000 78%); } }

    .tg-home-rail { grid-area: rail; display: flex; flex-direction: column; gap: 32px; min-width: 0; }
    .tg-home-row { position: relative; min-width: 0; }
    .tg-row-head { position: relative; display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 14px; }
    .tg-row-title { display: flex; align-items: center; min-width: 0; font-size: clamp(18px, 1.45vw, 27px); font-weight: 650; }
    .tg-row-title > span { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
    .tg-row-switch { gap: 4px !important; font-weight: inherit !important; }
    .tg-row-switch svg { color: var(--sub); }
    .tg-row-switch:hover { color: var(--accent); }
    .tg-row-tools { display: flex; align-items: center; gap: 8px; }
    .tg-row-more { gap: 2px !important; min-height: 40px; color: var(--sub); font-size: 14px; white-space: nowrap; }
    .tg-row-more:hover { color: var(--accent); }
    .tg-row-organize { width: 40px; height: 40px; border-radius: 50%; background: #ffffff12 !important; }
    .tg-row-organize:hover { background: #ffffff29 !important; }
    .tg-row-menu { position: absolute; z-index: 6; top: calc(100% + 4px); left: 0; display: flex; flex-direction: column; min-width: 210px; padding: 6px;
        border-radius: 14px; background: #1f2430; border: 1px solid #ffffff1a; box-shadow: 0 16px 40px #0008; }
    .tg-row-menu button { justify-content: flex-start !important; height: 42px; padding: 0 12px !important; border-radius: 9px; gap: 10px !important; font-size: 14px; }
    .tg-row-menu button:hover, .tg-row-menu button:focus-visible { background: #ffffff12 !important; }
    .tg-row-menu [aria-checked=true] { color: var(--accent); }
    .tg-row-menu [aria-checked=false] svg { visibility: hidden; }
    .tg-row-track { position: relative; --rail-middle: 40%; }
    .tg-cover-list { --columns: 8; display: flex; gap: var(--gap); overflow-x: auto; overflow-y: hidden; scrollbar-width: none; scroll-snap-type: x proximity;
        overscroll-behavior-x: contain; scroll-padding-inline: 4px; padding: 4px; margin: -4px; user-select: none; -webkit-user-select: none; }
    .tg-cover-list::-webkit-scrollbar { display: none; }
    .tg-home .tg-cover { display: block; flex: none; width: calc((100% - (var(--columns) - 1) * var(--gap)) / var(--columns)); min-width: 0; text-align: left; border-radius: 12px; scroll-snap-align: start; }
    .tg-cover-poster { position: relative; display: block; aspect-ratio: 2 / 3; border-radius: 12px; overflow: hidden; background: #1d2530; }
    .tg-cover-poster img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; transition: transform .24s; }
    .tg-cover-poster::after { content: ''; position: absolute; inset: 0; z-index: 2; border-radius: inherit; box-shadow: inset 0 0 0 1px #ffffff0d; pointer-events: none; }
    .tg-cover.is-selected .tg-cover-poster::after { box-shadow: inset 0 0 0 2px var(--accent); }
    .tg-cover-label { display: block; min-width: 0; }
    .tg-cover-name, .tg-watch-progress { display: block; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
    .tg-cover-name { margin-top: 10px; font-size: clamp(14px, 1.05vw, 18px); font-weight: 600; }
    .tg-cover.is-selected .tg-cover-name { color: var(--accent); }
    .tg-watch-progress { margin-top: 5px; font-size: 13px; color: #aab3c3; }
    .tg-watch-badge { position: absolute; z-index: 1; top: 8px; right: 8px; padding: 0 6px; border-radius: 5px; background: #10131ad9; color: #fff; font-size: 11px; line-height: 21px;
        backdrop-filter: blur(8px); -webkit-backdrop-filter: blur(8px); }
    .tg-watch-badge.is-dot { width: 9px; height: 9px; padding: 0; border-radius: 50%; background: #ff6b7d; }
    .tg-cover-poster:has(> .tg-resume-progress)::before { content: ''; position: absolute; inset: auto 0 0; z-index: 1; height: 44px; background: linear-gradient(transparent, #06080dc7); }
    .tg-resume-progress { position: absolute; z-index: 1; left: 9px; right: 9px; bottom: 9px; height: 5px; overflow: hidden; border-radius: 3px; background: #ffffff5c; }
    .tg-resume-progress > i { display: block; min-width: 5px; height: 100%; border-radius: 3px; background: var(--accent); }
    .tg-row-empty { padding: 14px 0 4px; color: var(--sub); font-size: 14px; }
    .tg-home-row.is-loading .tg-cover-list:empty { min-height: 60px; }
    /* The folder before this one stays, dimmed, until the new works are there. */
    .tg-home-row.is-loading .tg-cover-list:not(:empty) { opacity: .38; transition: opacity .2s ease .12s; }
    .tg-home .tg-row-arrow { position: absolute; z-index: 3; top: var(--rail-middle); translate: 0 -50%; width: clamp(44px, 3.2vw, 52px); height: clamp(44px, 3.2vw, 52px);
        border-radius: 32%; color: var(--accent); background: #202532eb; border: 1px solid rgb(var(--accent-rgb) / .5); box-shadow: 0 4px 16px #080c1670;
        backdrop-filter: blur(14px) saturate(140%); -webkit-backdrop-filter: blur(14px) saturate(140%); transition: opacity .14s, background-color .14s, transform .14s; touch-action: manipulation; }
    .tg-row-arrow svg { stroke-width: 3; }
    .tg-row-arrow[data-dir="-1"] { left: max(calc(5px - var(--edge)), -24px); }
    .tg-row-arrow[data-dir="1"] { right: max(calc(5px - var(--edge)), -24px); }
    .tg-home .tg-row-arrow:disabled { visibility: hidden; opacity: 0; pointer-events: none; }
    .tg-row-arrow:enabled:active { transform: scale(.92); }
    @media (hover: hover) {
        .tg-cover:hover .tg-cover-poster img { transform: scale(1.045); }
        .tg-cover:hover .tg-cover-poster::after { box-shadow: inset 0 0 0 2px var(--accent); }
        .tg-row-arrow:enabled:hover { background: rgb(var(--accent-rgb) / .24); border-color: var(--accent); transform: scale(1.05); }
        .tg-cover-list.tg-scrollable { cursor: grab; }
    }
    .tg-home-tabs { grid-area: tabs; display: none; }

    /* The drawings: a night sky behind the top of the page, the river at its
       end, a small thing beside each heading, and the maid asleep on the posters. */
    .tg-home-sky, .tg-home-river { position: absolute; left: 50%; z-index: -1; width: var(--home-width, 100%); transform: translateX(-50%); pointer-events: none; background-repeat: no-repeat; }
    .tg-home-sky { top: 0; height: clamp(300px, 34vw, 760px); background-image: var(--tg-art-sky); background-position: 50% 0; background-size: max(100%, 1200px) auto;
        -webkit-mask-image: linear-gradient(#000 45%, transparent); mask-image: linear-gradient(#000 45%, transparent); }
    .tg-home-river { bottom: 0; height: clamp(170px, 21vw, 460px); background-image: var(--tg-art-river); background-position: 60% 100%; background-size: max(100%, 1100px) auto;
        -webkit-mask-image: linear-gradient(transparent, #000 62%); mask-image: linear-gradient(transparent, #000 62%); }
    .tg-sticker { flex: none; width: 40px; height: 40px; margin: -4px 10px -4px 0; background: center / contain no-repeat; pointer-events: none; }
    .tg-sticker[data-art=reel] { background-image: var(--tg-art-reel); }
    .tg-sticker[data-art=parcel] { background-image: var(--tg-art-parcel); }
    .tg-sticker[data-art=tv] { background-image: var(--tg-art-tv); }
    .tg-sticker[data-art=album] { background-image: var(--tg-art-album); }
    .tg-today-head .tg-sticker { width: 34px; height: 34px; margin: -2px -3px -2px -4px; }
    .tg-home-maid { display: none; position: absolute; z-index: 2; right: clamp(64px, 9%, 170px); bottom: 100%; width: clamp(104px, 8vw, 120px); /* fits between the folders and the posters */ aspect-ratio: 3 / 2; pointer-events: none; transform-origin: 50% 100%;
        background: var(--tg-art-nap) center / contain no-repeat; transform: translateY(9.5%); /* the edge she leans on, in the drawing */ }
    .tg-home-row:has(.tg-cover) .tg-home-maid { display: block; }

    /* The favorites: Emby's own page and cards, in the home's frame. */
    body.tg-favorites-active .skinHeader, body.tg-favorites-active .mainDrawer, body.tg-favorites-active .appFooter, body.tg-favorites-active .appfooter, body.tg-favorites-active #tigerest-update-button.tg-update-fallback { display: none !important; }
    body.tg-favorites-active .view-home-home { left: 0 !important; right: 0 !important; width: 100% !important; margin: 0 !important; padding: 0 !important; background: transparent; }
    body:not(.tg-favorites-active) :is(.tg-home-frame, .view-home-home > .tg-home-sky) { display: none; }
    .tg-home.tg-home-frame { position: absolute; inset: 0; z-index: 4; display: flex; flex-direction: column; justify-content: space-between; min-height: 0; padding: 0; pointer-events: none; }
    .tg-home-frame > * { pointer-events: auto; }
    .tg-home.tg-home-frame > :is(.tg-home-bar, .tg-home-tabs) { position: relative; margin: 0; }
    .view-home-home > .tg-home-sky { z-index: 0; }
    .tg-favorites { --edge: clamp(20px, 3.65vw, 90px); --pad-l: calc(max(var(--edge), 50vw - 1050px + var(--edge)) + var(--tgs-safe-left, 0px)); --pad-r: calc(max(var(--edge), 50vw - 1050px + var(--edge)) + var(--tgs-safe-right, 0px));
        --card-gap: min(.74em, max(.38em, 1.06vw)); /* the margin Emby gives its cards */ background: none !important; scrollbar-width: thin; scrollbar-color: #434954 transparent; }
    .tg-favorites > .sections { position: relative; min-height: 100%; padding: calc(98px + var(--tgs-safe-top, 0px)) 0 calc(34px + var(--tgs-safe-bottom, 0px)) !important; }
    .tg-favorites > .sections::before { content: '我的收藏'; display: block; margin: 0 var(--pad-r) 8px calc(var(--pad-l) - 4px); padding-left: 64px; background: var(--tg-art-album) 0 50% / 52px 52px no-repeat;
        color: var(--tgs-text, #F6F8FC); font: 700 clamp(24px, 2.1vw, 38px)/56px 'Segoe UI Variable','Segoe UI','HarmonyOS Sans SC','PingFang SC','Microsoft YaHei UI',system-ui,sans-serif; letter-spacing: .02em; }
    .tg-favorites .padded-left-page { padding-inline-start: calc(var(--pad-l) - var(--card-gap)) !important; padding-inline-end: calc(var(--pad-r) - var(--card-gap)) !important; }
    .tg-favorites .sectionTitleContainer { margin: 14px 0 4px !important; padding-inline: var(--pad-l) var(--pad-r) !important; }
    .tg-favorites .sectionTitle { margin: 0; font-size: clamp(18px, 1.45vw, 27px); font-weight: 650; }
    .tg-favorites .verticalSection { margin: 0 !important; }
    .tg-favorites :is(.countIndicator, .playedIndicator) { background: #0b0e16d1 !important; color: #fff !important; }
    .tg-favorites .cardText { text-align: start; }
    .tg-favorites .cardText-first { font-weight: 600; }
    /* Every section came back empty; they stay hidden until they have something. */
    .tg-home-frame > .tg-favorites-off { display: none; position: absolute; left: 50%; top: calc(162px + 8vh + var(--tgs-safe-top, 0px)); width: 220px; height: 220px; margin-left: -110px; background: var(--tg-art-empty) center / contain no-repeat; transform-origin: 50% 97%; pointer-events: none; animation: tg-appear .3s .9s both; }
    .view-home-home:has(> .tg-favorites > .sections > .verticalSection):not(:has(> .tg-favorites > .sections > .verticalSection:not(.hide))) > .tg-home-frame > .tg-favorites-off { display: block; }
    .tg-favorites > .sections:has(> .verticalSection):not(:has(> .verticalSection:not(.hide)))::after { content: '还没有收藏。在作品页点一下爱心，它就会出现在这里。'; display: block; width: min(100% - 48px, 420px); margin: 8vh auto 0; padding-top: 230px;
        color: var(--tgs-text-muted, #A6AEBD); font: 15px/1.7 'Segoe UI Variable','Segoe UI','HarmonyOS Sans SC','PingFang SC','Microsoft YaHei UI',system-ui,sans-serif; text-align: center;
        animation: tg-appear .3s .9s both; }
    @keyframes tg-appear { from { opacity: 0; } }
    .tg-hearts { position: fixed; inset: 0; z-index: 2147483000; overflow: hidden; pointer-events: none; }
    .tg-hearts svg { position: absolute; opacity: 0; }

    @media (min-width: 1750px) { .tg-cover-list { --columns: 9; } .tg-broadcast time { font-size: 16px; } .tg-broadcast small { font-size: 14px; } }
    @media (max-width: 1280px) { .tg-cover-list { --columns: 7; } .tg-today-date { font-size: 12px; } }
    @media (min-width: 1101px) and (max-width: 1366px) { .tg-home-hero { padding-block: 22px; } .tg-hero-copy:has(.tg-hero-watch:not([hidden])) .tg-hero-overview { -webkit-line-clamp: 1; } }
    @media (max-width: 1100px) {
        .tg-home { --edge: 26px; grid-template-columns: minmax(0, 1.9fr) minmax(290px, 1fr); }
        .tg-favorites { --edge: 26px; }
        .tg-cover-list { --columns: 6; } .tg-broadcast > svg { display: none; } .tg-hero-overview { display: none !important; } .tg-hero-copy { max-width: 94%; }
    }
    @media (max-width: 920px) {
        .tg-home { grid-template-columns: minmax(0, 1fr) 280px; }
        .tg-home-hero, .tg-today { height: 285px; }
        .tg-home-hero { padding: 22px; }
        .tg-cover-list { --columns: 5; }
        .tg-hero-nav { bottom: auto; top: 14px; right: 14px; }
        .tg-hero-label { max-width: calc(100% - 152px); }
        .tg-hero-watch { margin-top: 10px; }
        .tg-hero-title { font-size: 31px; }
        .tg-hero-actions button { height: 42px; padding: 0 16px; }
        .tg-home-links { gap: 16px; }
    }
    @media (min-width: 761px) and (max-width: 980px) {
        .tg-home-bar { gap: 16px; }
    }
    @media (max-width: 460px) {
        .tg-home-bar:has([data-tigerest-messages]:not([hidden])) .tg-home-brand b { display: none; }
    }
    @media (max-width: 360px) {
        .tg-home-brand b { display: none; }
        .tg-home .tg-home-bar { gap: 8px; }
        .tg-home .tg-home-tools { gap: 2px; }
    }
    @media (max-width: 760px) {
        .tg-home-host { scroll-padding-top: calc(64px + var(--tgs-safe-top, 0px)); scroll-padding-bottom: calc(68px + var(--tgs-safe-bottom, 0px)); }
        .tg-home, .tg-home.tg-no-today { --edge: max(16px, 4.5vw); --gutter: 12px; grid-template-columns: minmax(0, 1fr);
            grid-template-areas: "bar" "stage" "nav" "today" "rail" "tabs"; grid-template-rows: auto auto auto auto 1fr auto; padding-bottom: 0; }
        .tg-home-bar { min-height: calc(60px + var(--tgs-safe-top, 0px)); gap: 12px; }
        /* The menu starts 4px above the bottom of the 60px bar. Keep the
           63px bottom tabs and a little space above them clear, even in a short window. */
        .tg-bar-menu { max-height: calc(100vh - 132px - var(--tgs-safe-top, 0px) - var(--tgs-safe-bottom, 0px)); }
        .tg-home-brand { font-size: 19px; gap: 8px; }
        .tg-home-brand img { width: 26px; height: 26px; }
        .tg-home-links { display: none; }
        .tg-home-hero { height: clamp(250px, 53vw, 305px); margin-top: 8px; border-radius: 16px; padding: 20px; }
        .tg-hero-shade { background: linear-gradient(12deg, #0a102ad6, transparent 78%); }
        .tg-hero-nav { top: 12px; right: 12px; }
        .tg-hero-nav button { width: 38px; height: 38px; }
        .tg-hero-page { min-width: 46px; padding: 0 1px; }
        .tg-hero-label { max-width: calc(100% - 146px); font-size: 13px; }
        .tg-hero-watch { gap: 9px; font-size: 12px; }
        .tg-hero-watch > span:first-child { flex-basis: 150px; }
        .tg-hero-title { font-size: clamp(24px, 7vw, 35px); margin-bottom: 8px; }
        .tg-hero-subtitle { font-size: 13px; }
        .tg-hero-copy { width: 100%; max-width: 100%; }
        .tg-hero-copy::before { inset: -72px -20px -35px; -webkit-mask-image: none; mask-image: none;
            background: linear-gradient(0deg, #080d1a26 20px, #080d1a9f 136px, #080d1a84 calc(100% - 72px), transparent); }
        .tg-hero-actions, .tg-hero-watch:not([hidden]) + .tg-hero-actions { margin-top: 12px; gap: 8px; }
        .tg-hero-actions button { height: 41px; padding: 0 15px; font-size: 13px; }
        .tg-home-nav { margin: 12px 0 0; }
        .tg-library-list { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; }
        .tg-home .tg-library { height: clamp(63px, 17vw, 98px); border-radius: 11px; }
        .tg-library-label { font-size: clamp(14px, 4vw, 18px); gap: 2px; }
        .tg-library::before { background: linear-gradient(90deg, #10131dbd, #10131d66 50%, transparent 84%); }
        .tg-today { height: auto; margin-top: 12px; --side: 16px; padding: 0 var(--side) 7px; border-radius: 15px; }
        .tg-today-head { min-height: 48px; gap: 10px; }
        .tg-today-head h2 { font-size: 17px; }
        .tg-today-date { font-size: 12px; }
        .tg-broadcasts { display: block; max-height: 252px; }
        .tg-today-body.is-more .tg-broadcasts { max-height: 284px; }
        .tg-broadcast { height: 63px; }
        .tg-today-body.is-off .tg-broadcasts { flex-direction: row; gap: 16px; padding: 2px 0 8px; }
        .tg-today-off { flex: none; height: 96px; }
        .tg-broadcast > svg { display: block; }
        .tg-broadcast strong { font-size: 14px; }
        .tg-home-rail { margin-top: 22px; gap: 22px; padding-bottom: 116px; }
        .tg-home-river { bottom: calc(62px + var(--tgs-safe-bottom, 0px)); background-position: 74% 100%; background-size: auto 150%; }
        .tg-sticker { width: 32px; height: 32px; margin: -2px 8px -2px -2px; }
        .tg-today-head .tg-sticker { width: 30px; height: 30px; }
        .tg-home-maid { right: 88px; width: 96px; }
        .tg-home-row[data-showing=favorites] .tg-home-maid { display: none; }
        .tg-favorites { --edge: max(16px, 4.5vw); }
        .tg-favorites > .sections { padding: calc(72px + var(--tgs-safe-top, 0px)) 0 calc(84px + var(--tgs-safe-bottom, 0px)) !important; }
        .tg-home-frame > .tg-favorites-off { top: calc(118px + 8vh + var(--tgs-safe-top, 0px)); }
        .tg-favorites > .sections::before { margin-bottom: 2px; padding-left: 50px; background-size: 42px 42px; line-height: 44px; }
        .tg-home .tg-cover { width: clamp(104px, 32vw, 172px); }
        .tg-row-head { margin-bottom: 12px; }
        .tg-home-tabs { display: grid; grid-auto-flow: column; grid-auto-columns: 1fr; position: sticky; bottom: 0; z-index: 5;
            margin: 0 calc(-1 * var(--pad-r)) 0 calc(-1 * var(--pad-l)); padding: 4px var(--pad-r) calc(4px + var(--tgs-safe-bottom, 0px)) var(--pad-l);
            background: rgb(22 26 35 / .96); border-top: 1px solid #ffffff10; backdrop-filter: blur(18px); -webkit-backdrop-filter: blur(18px); }
        .tg-home-tabs button { flex-direction: column; gap: 3px; height: 54px; font-size: 12px; color: #aab3c3; }
        .tg-home-tabs [aria-current=page] { color: var(--accent); }
    }
    @media (max-width: 355px) { .tg-hero-actions button { font-size: 12px; padding: 0 12px; } .tg-broadcast small { font-size: 11px; } }
    @media (prefers-reduced-motion: reduce) {
        .tg-home *, .tg-home *::before { transition: none !important; }
        .tg-home-bar, .tg-hero-track i { transition: none !important; }
        .tg-library:hover .tg-library-art, .tg-cover:hover .tg-cover-poster img, .tg-row-arrow:enabled:is(:hover, :active) { transform: none !important; }
    }
    /* The same when the user has switched movement off in the client. */
    html[data-tigerest-motion="off"] .tg-home *::before, html[data-tigerest-motion="off"] :is(.tg-home *, .tg-home-bar, .tg-hero-track i) { transition: none !important; }
    html[data-tigerest-motion="off"] :is(.tg-library:hover .tg-library-art, .tg-cover:hover .tg-cover-poster img, .tg-row-arrow:enabled:is(:hover, :active)) { transform: none !important; }

    .tg-home-dialog { --accent: var(--tgs-accent, #FFB638); --accent-rgb: var(--tgs-accent-rgb, 255 182 56); width: min(560px, calc(100vw - 32px)); max-height: calc(100vh - 48px);
        padding: 0; border: 1px solid #ffffff1a; border-radius: 18px; background: #1a1f29; color: #F6F8FC; box-shadow: 0 24px 70px #000a; overflow: auto;
        font: 15px/1.5 'Segoe UI Variable','Segoe UI','HarmonyOS Sans SC','PingFang SC','Microsoft YaHei UI',system-ui,sans-serif; }
    .tg-home-dialog::backdrop { background: rgb(8 9 12 / .55); backdrop-filter: blur(4px); }
    .tg-dialog-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 18px 18px 6px 22px; }
    .tg-dialog-head h2 { margin: 0; font-size: 19px; font-weight: 650; }
    .tg-dialog-close { width: 40px; height: 40px; border-radius: 50%; }
    .tg-dialog-close:hover { background: #ffffff14; }
    .tg-dialog-body { padding: 6px 22px 4px; }
    .tg-dialog-hint { margin: 0 0 8px; color: #A6AEBD; font-size: 13px; }
    .tg-dialog-tip { min-height: 20px; margin: 8px 0 0; color: #A6AEBD; font-size: 12px; }
    .tg-dialog-tip.is-error { color: #ff9aa8; }
    .tg-dialog-actions { display: flex; align-items: center; gap: 8px; padding: 14px 22px 20px; }
    .tg-dialog-actions > span { flex: 1; }
    .tg-dialog-button { height: 40px; padding: 0 16px !important; border-radius: 20px; background: #ffffff12 !important; font-size: 14px; white-space: nowrap; }
    .tg-dialog-button:hover:enabled { background: #ffffff22 !important; }
    .tg-dialog-button.is-primary { min-width: 96px; background: var(--accent) !important; color: var(--tgs-accent-ink, #14161C); font-weight: 650; }
    .tg-dialog-button:disabled { opacity: .4; }
    .tg-banner-art { position: relative; isolation: isolate; overflow: hidden; width: 100%; aspect-ratio: 3 / 1; border-radius: 14px; background: #10131a; display: flex; align-items: center; padding: 0 7%; }
    .tg-banner-art img { position: absolute; inset: 0; z-index: -2; width: 100%; height: 100%; object-fit: cover; pointer-events: none; }
    .tg-banner-art::before { content: ''; position: absolute; inset: 0; z-index: -1; background: linear-gradient(90deg, #0d101fab, #0d101f48 43%, transparent 79%); }
    .tg-banner-art.is-movable { cursor: grab; touch-action: none; }
    .tg-banner-art.is-movable:active { cursor: grabbing; }
    .tg-banner-art.is-over { outline: 2px dashed var(--accent); outline-offset: 2px; }
    .tg-banner-label { display: flex; align-items: center; gap: 6px; font-size: 20px; font-weight: 650; text-shadow: 0 2px 8px #0006; }
    .tg-banner-pick { display: flex; align-items: center; flex-wrap: wrap; gap: 10px; margin-top: 14px; }
    .tg-banner-pick small, .tg-banner-framing label { color: #A6AEBD; font-size: 12px; }
    .tg-banner-framing { display: flex; align-items: center; gap: 10px; margin-top: 12px; }
    .tg-banner-framing input { flex: 1; accent-color: var(--accent); }
    .tg-organize-list { margin: 0; padding: 0; list-style: none; }
    .tg-organize-row { display: flex; align-items: center; gap: 6px; padding: 10px 2px; border-top: 1px solid #ffffff14; }
    .tg-organize-row strong { flex: 1; min-width: 0; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; font-weight: 500; }
    .tg-organize-show { width: 24px; height: 24px; border-radius: 7px; background: #ffffff14 !important; color: transparent; }
    .tg-organize-show[aria-pressed=true] { background: var(--accent) !important; color: var(--tgs-accent-ink, #14161C); }
    .tg-organize-banner { position: relative; width: 74px; height: 42px; margin: 0 6px !important; overflow: hidden; border-radius: 7px; flex: none; }
    .tg-organize-banner img { width: 100%; height: 100%; object-fit: cover; }
    .tg-organize-banner svg { position: absolute; right: 0; bottom: 0; width: 20px; height: 20px; padding: 3px; border-radius: 6px 0 0 0; background: #121621dc; }
    .tg-organize-banner:hover { outline: 2px solid var(--accent); }
    .tg-organize-move { width: 34px; height: 36px; border-radius: 8px; }
    .tg-organize-move:hover:enabled { background: #ffffff12 !important; }
    .tg-organize-move:disabled { opacity: .3; }
    .tg-organize-move[data-edit=up] svg { transform: rotate(180deg); }
    @media (max-width: 390px) { .tg-organize-banner { width: 55px; height: 36px; margin: 0 3px !important; } .tg-organize-move { width: 28px; } }
    `;

    function element(tag, className, text) {
        const node = document.createElement(tag);
        if (className) node.className = className;
        if (text != null) node.textContent = text;
        return node;
    }
    function button(className, html, label) {
        const node = element('button', className); node.type = 'button';
        if (html) node.innerHTML = html;
        if (label) { node.setAttribute('aria-label', label); node.title = label; }
        return node;
    }
    // Decode HTML entities after removing markup; the detached textarea
    // treats the remaining content as text and never renders media tags.
    function plainText(html) {
        const plain = document.createElement('textarea'); plain.innerHTML = String(html || '').replace(/<[^>]*>/g, ' ');
        return plain.value.replace(/\s+/g, ' ').trim();
    }
    function clock(ticks) {
        const total = Math.floor(ticks / 1e7), hours = Math.floor(total / 3600), minutes = Math.floor(total / 60) % 60, seconds = total % 60;
        return hours ? hours + ':' + pad2(minutes) + ':' + pad2(seconds) : minutes + ':' + pad2(seconds);
    }
    function counted(card) {
        // Until the server has counted again, the count known from before.
        return [card.watchState, card.lastCount].find(state => state && Number.isInteger(state.played) && Number.isInteger(state.total) && state.total > 0) || null;
    }
    function watchProgress(card) {
        const state = counted(card);
        return state ? '已看 ' + state.played + ' / ' + state.total + ' 集' : '';
    }
    function watchDescription(card) {
        return [card.watchState?.unwatched === true ? '未看' : '', watchProgress(card)].filter(Boolean).join('，');
    }
    // An episode the server has not identified is called by its file name. Its
    // title, if it has one, stands behind the number and before the release.
    function episodeTitle(item) {
        const name = String(item.Name || '').replace(/[\[{(]\s*(?:tmdb|tvdb|imdb)(?:id)?\s*[=-][^\]})]*[\]})]/gi, ' ').trim();
        const file = /(?:^|[^a-z0-9])S(\d{1,3})[ ._-]*E(\d{1,4})(?![0-9])(.*)$/i.exec(name);
        if (!file || Number(file[2]) !== item.IndexNumber || (Number.isInteger(item.ParentIndexNumber) && Number(file[1]) !== item.ParentIndexNumber)) return name.replace(/\s{2,}/g, ' ');
        let rest = file[3].replace(/\.(?:mkv|mp4|m4v|avi|ts|m2ts|mov|wmv|flv|webm|strm|iso)$/i, '').replace(/\[[^\]]*\]|\{[^}]*\}/g, ' ');
        if (!/\s/.test(rest.trim())) rest = rest.replace(/[._]/g, ' ');
        const release = /(?:^|[^a-z0-9])(?:\d{3,4}[pi]|[248]k|uhd|web[ .-]?(?:dl|rip)|blu-?ray|bd(?:rip|remux)?|dvd(?:rip)?|hdtv|remux|[xh][ .]?26[45]|hevc|avc|av1|aac|flac|hdr(?:10)?|(?:8|10)bit)(?![a-z0-9])/i.exec(rest);
        if (release) rest = rest.slice(0, release.index);
        const trim = text => text.replace(/^[\s._–—-]+|[\s._–—-]+$/g, '');
        rest = trim(rest);
        const again = /^第\s*(\d+)\s*[集话話]/.exec(rest);
        if (again && Number(again[1]) === item.IndexNumber) rest = trim(rest.slice(again[0].length));
        return rest.replace(/\s{2,}/g, ' ');
    }
    function episodeName(item) {
        const name = episodeTitle(item);
        // A filename-derived title can just repeat the number already shown.
        const match = /^(?:第\s*(\d+)\s*[集话話]|ep(?:isode)?\s*(\d+))$/i.exec(name);
        return match && Number(match[1] ?? match[2]) === item.IndexNumber ? '' : name;
    }
    function episodeLine(item) {
        if (item?.Type !== 'Episode') return '';
        const season = item.ParentIndexNumber, number = item.IndexNumber;
        const place = [season === 0 ? '特别篇' : Number.isInteger(season) ? '第 ' + season + ' 季' : '', Number.isInteger(number) ? '第 ' + number + ' 集' : ''].filter(Boolean).join(' · ');
        return [place, episodeName(item)].filter(Boolean).join('　');
    }
    function subtitle(card) {
        const episode = card.latestEpisode;
        const latest = episode ? ['S' + (episode.ParentIndexNumber ?? 1) + ':E' + (episode.IndexNumber ?? '?'), episodeName(episode)].filter(Boolean).join(' ') : '';
        return [watchProgress(card), card.item.ProductionYear, latest ? (card.newEpisode === episode ? '新一集未看' : '最新入库') + ' · ' + latest : '',
            card.addedAt ? '入库 ' + card.addedAt.slice(0, 10) : ''].filter(Boolean).join('　·　');
    }
    const hasBackdrop = item => !!(item.BackdropImageTags?.length || item.ParentBackdropImageTags?.length || item.ImageTags?.Thumb);

    // What a cover, the big picture, a row and a broadcast say, as plain data:
    // drawn below by this page, and in Qt Quick by the native one (homeModel.js).
    function coverText(card) {
        const state = counted(card), left = state ? state.total - state.played : 0, seen = watchDescription(card), name = card.item.Name || '未命名作品';
        return {name, line: watchProgress(card) || (card.item.ProductionYear ? String(card.item.ProductionYear) : ''),
            badge: left > 0 ? left + ' 集未看' : '', dot: !state && card.watchState?.unwatched === true,
            percent: card.resumeItem ? Math.max(0, Math.min(100, Number(card.resumeItem.UserData?.PlayedPercentage) || 0)) : 0,
            label: '查看作品：' + name + (seen ? '，' + seen : '')};
    }
    // act: resume, detail or library. A meter at 0 is not shown.
    function heroText(card, {keep, library, index, playable}) {
        const resume = card.resumeItem, ticks = Number(resume?.UserData?.PlaybackPositionTicks) || 0, favorites = library?.kind === 'favorites';
        const title = card.item.Name || '未命名作品', seen = watchDescription(card);
        const detail = {act: 'detail', text: '作品详情'};
        const state = counted(card), percent = resume ? Number(resume.UserData?.PlayedPercentage) || 0 : state ? 100 * state.played / state.total : 0;
        const length = Number(resume?.RunTimeTicks) || 0;
        return {
            kicker: favorites ? '我的收藏' : keep ? (index === 0 && resume ? '上次播放' : '继续观看') : (library?.Name || '媒体库'),
            title, subtitle: (keep && episodeLine(resume)) || subtitle(card), overview: plainText(card.item.Overview),
            primary: playable ? {act: 'resume', text: ticks > 0 ? '从 ' + clock(ticks) + ' 继续' : '继续播放', icon: 'play'} : {...detail, icon: 'next'},
            secondary: playable ? detail : null,
            tertiary: library && (!keep || favorites) && !(playable && keep) ? {act: 'library', text: favorites ? '查看收藏' : '进入媒体库'} : null,
            meter: {percent: Math.max(0, Math.min(100, percent)), text: resume ? (length > ticks && ticks > 0 ? '还剩 ' + Math.max(1, Math.floor((length - ticks) / 6e8)) + ' 分钟' : '已看 ' + Math.max(1, Math.round(percent)) + '%')
                : state ? (state.total > state.played ? '还剩 ' + (state.total - state.played) + ' 集' : '已看完') : ''},
            label: '正在观看：' + title + (seen ? '，' + seen : '')
        };
    }
    // more: the button at the right end of the row, '' when it has none.
    function rowText(kind, library, order) {
        const favorites = library?.kind === 'favorites';
        if (kind === 'keep') return {title: favorites ? '我的收藏' : '继续观看', sticker: favorites ? 'album' : 'reel', more: favorites ? '查看收藏' : ''};
        return {title: !library ? '' : favorites ? '我的收藏' : (library.Name || '媒体库') + ' · ' + window.TigerestHomeData.orders[order],
            sticker: favorites ? 'album' : 'parcel', more: !library ? '' : favorites ? '查看收藏' : '进入媒体库'};
    }
    const emptyText = library => library.kind === 'favorites' ? '还没有收藏作品。' : library.kind === 'continue' ? '还没有看了一半的作品，去上面的媒体夹挑一部吧。' : '这个媒体库还没有可展示的作品。';
    const folderName = (library, index) => library.Name || '媒体库 ' + (index + 1);
    function broadcastText(entry) {
        const number = entry.number ? '第 ' + entry.number + ' 集' : '', state = entry.state?.[1] || '';
        return {time: entry.time || '待定', tip: entry.timeTitle || '', title: entry.title || '', number, state, tone: entry.state?.[0] || '',
            label: [entry.time || '时间待定', entry.title, number, state].filter(Boolean).join('，')};
    }
    const NOTHING_TODAY = '今天没有更新';
    function dayText(day) {
        const [, month, date] = day.day.split('-').map(Number);
        return month + ' 月 ' + date + ' 日 · ' + (window.TigerestAnimeIndex.WEEKDAYS[day.weekday] || '');
    }
    // How the banner is cropped, in percent, for a drawing or a picture of the viewer's own.
    const artFocus = art => ART_FOCUS[art].split(' ').map(parseFloat);

    // Fades one layer in at a time above the layers already shown and removes
    // those once it covers them. A layer that loads during a fade waits for it
    // to end (the fade still running finishes three times faster), and a newer
    // layer replaces one that has not begun to show, so however fast the
    // selection changes at most two layers are ever visible.
    function Crossfade(container) { this.container = container; this.reset(); }
    Crossfade.prototype.reset = function () { this.next = this.fading = null; };
    Crossfade.prototype.cancelPending = function () {
        this.next?.remove();
        this.next = null;
    };
    Crossfade.prototype.queue = function (node) {
        this.next = node; node.tgReady = false; this.container.append(node);
    };
    Crossfade.prototype.loading = function (node) { return node === this.next && !node.tgReady; };
    Crossfade.prototype.loaded = function (node) {
        if (node !== this.next) return;
        node.tgReady = true;
        if (!this.fading) this.advance();
        else this.fading.getAnimations?.().forEach(animation => { animation.playbackRate = 3; });
    };
    Crossfade.prototype.advance = function () {
        const node = this.fading = this.next; this.next = null;
        node.classList.remove('tg-pending'); node.classList.add('is-visible');
        const finish = () => {
            if (this.fading !== node) return;
            for (let prior = node.previousElementSibling; prior; prior = node.previousElementSibling) prior.remove();
            this.fading = null;
            if (this.next?.tgReady) this.advance();
        };
        if (reduced() || !node.animate) { finish(); return; }
        node.animate([{opacity: 0, transform: 'translate3d(12px,0,0)'}, {opacity: 1, transform: 'none'}], {duration: FADE_MS, easing: FADE_EASE}).finished.then(finish, finish);
    };

    // A banner of the viewer's own: kept in this browser profile only, by
    // server, account and media folder, as the client re-encoded it (no
    // original name, metadata or animation). Never sent anywhere or logged.
    const BANNER_BYTES = 900 * 1024;
    const validBanner = record => record && record.blob instanceof Blob && /^image\/(jpeg|webp)$/.test(record.blob.type) && record.blob.size <= BANNER_BYTES * 2
        && [record.x, record.y].every(value => Number.isFinite(value) && value >= 0 && value <= 100) ? record : null;
    const bannerStore = {
        run(mode, work) {
            return new Promise((resolve, reject) => {
                if (!window.indexedDB) { reject(new Error('no storage')); return; }
                const request = indexedDB.open('tigerest-home-banners', 1);
                request.onupgradeneeded = () => request.result.createObjectStore('banners');
                request.onerror = () => reject(request.error);
                request.onsuccess = () => {
                    const database = request.result;
                    try {
                        const transaction = database.transaction('banners', mode), result = work(transaction.objectStore('banners'));
                        transaction.oncomplete = () => { database.close(); resolve(result.result); };
                        transaction.onerror = transaction.onabort = () => { database.close(); reject(transaction.error); };
                    } catch (error) { database.close(); reject(error); }
                };
            });
        },
        read(key) { return this.run('readonly', store => store.get(key)).then(validBanner, () => null); },
        write(key, value) { return this.run('readwrite', store => store.put(value, key)); },
        remove(key) { return this.run('readwrite', store => store.delete(key)); }
    };
    async function bannerImage(file) {
        if (!file || !/^image\/(jpeg|png|webp)$/.test(file.type)) throw new Error('请选择 JPG、PNG 或 WebP 图片。');
        if (file.size > 12 * 1024 * 1024) throw new Error('图片超过 12 MB，请换一张小一些的图片。');
        const url = URL.createObjectURL(file), source = new Image();
        try {
            source.src = url;
            await source.decode().catch(() => { throw new Error('无法读取这张图片，请换一张重试。'); });
            const width = source.naturalWidth, height = source.naturalHeight;
            if (!width || !height || width * height > 36e6 || Math.max(width, height) > 8192) throw new Error('请使用 3600 万像素以内、长边不超过 8192 像素的图片。');
            const canvas = document.createElement('canvas'), context = canvas.getContext('2d', {alpha: false});
            for (const size of [1800, 1400, 1000]) {
                const scale = Math.min(1, size / Math.max(width, height));
                canvas.width = Math.max(1, Math.round(width * scale)); canvas.height = Math.max(1, Math.round(height * scale));
                context.fillStyle = '#171b24'; context.fillRect(0, 0, canvas.width, canvas.height);
                context.drawImage(source, 0, 0, canvas.width, canvas.height);
                let blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/webp', .86));
                if (!blob || blob.type !== 'image/webp') blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/jpeg', .86));
                if (blob && blob.size <= BANNER_BYTES) return blob;
            }
            throw new Error('这张图片压缩后仍然太大，请换一张。');
        } finally { URL.revokeObjectURL(url); }
    }
    // For the native pages, as a JPEG: Qt does not read WebP on every system.
    // known: what was made of it before; mark tells whether it is still that one.
    async function bannerPicture(key, known, width = 1280) {
        const record = await bannerStore.read(key);
        if (!record) return null;
        const mark = [record.blob.type, record.blob.size, record.x, record.y].join(' ');
        if (known?.mark === mark) return known;
        const source = await createImageBitmap(record.blob);
        try {
            const scale = Math.min(1, width / source.width), canvas = document.createElement('canvas');
            canvas.width = Math.max(1, Math.round(source.width * scale)); canvas.height = Math.max(1, Math.round(source.height * scale));
            const context = canvas.getContext('2d', {alpha: false});
            context.imageSmoothingQuality = 'high'; context.drawImage(source, 0, 0, canvas.width, canvas.height);
            return {picture: canvas.toDataURL('image/jpeg', .9), x: record.x, y: record.y, mark};
        } finally { source.close(); }
    }
    // The drawings are named once for every stylesheet rule; the paths are the
    // client's own, never anything from a server.
    const DRAWINGS = ['sky', 'river', 'reel', 'parcel', 'tv', 'album', 'nap', 'empty', 'lounge', 'today-off', 'week-off-1', 'week-off-2'];
    function mountStyle(options) {
        if (document.getElementById(styleId)) return;
        const style = element('style', ''); style.id = styleId; style.textContent = css; document.head.append(style);
        nameDrawings(options);
    }
    // Also asked by the poster wall, which may be opened before any home.
    let named = false;
    function nameDrawings(options = {}) {
        if (named) return;
        named = true;
        hearPats();
        for (const name of DRAWINGS) {
            // As an address it comes out encoded once, whatever folder the client is in.
            let address; try { address = new URL(artBase(options) + '/' + name + '.png', document.baseURI).href; } catch (error) { continue; }
            document.documentElement.style.setProperty('--tg-art-' + name, 'url("' + address + '")');
        }
    }
    // 妹抖酱 may be patted, wherever a page or the settings show her: she gives way and springs back, and hearts go up, more of
    // them when it goes on. (On the native pages: src/ui/native/kit/Maid.qml.) She takes no click away: her drawings let the pointer
    // through, a button under her hair is still pressed, and only where nothing can be pressed is it her.
    const MAIDS = '.tg-home-maid, .tg-today-off, .tg-detail-maid, .tgs-nav-art, .tgs-empty-art, .sc-art, .tg-favorites-off';
    const PRESSED = 'a, button, input, select, textarea, label, summary, [role=button], [role=tab], [role=link], [role=option], [role=menuitem]';
    const patted = new WeakMap();
    let finger = null;
    function maidAt(x, y) {
        for (const node of document.querySelectorAll(MAIDS)) {
            const box = node.getBoundingClientRect(), one = {node, x: box.left, y: box.top, width: box.width, height: box.height};
            if (!one.width || !one.height || Math.hypot((x - one.x - one.width / 2) / (one.width * .47), (y - one.y - one.height * .54) / (one.height * .5)) > 1) continue;
            // Is she on top there, or behind a window or a menu?
            const before = node.style.pointerEvents; node.style.pointerEvents = 'auto';
            const top = document.elementFromPoint(x, y); node.style.pointerEvents = before;
            if (top === node) return one;
        }
        return null;
    }
    function pat(one) {
        const level = window.TigerestMotion?.level?.(), still = level === 'off' || window.matchMedia('(prefers-reduced-motion: reduce)').matches;
        const now = performance.now(), last = patted.get(one.node), count = last && now - last.at < 900 ? last.count + 1 : 1;
        patted.set(one.node, {at: now, count});
        if (!one.node.animate) return;
        try {
            if (still) { one.node.animate([{filter: 'brightness(1)'}, {filter: 'brightness(1.14)'}, {filter: 'brightness(1)'}], {duration: 220}); return; }
            const by = 1 + Math.min(count - 1, 6) * .08, at = soft => `${1 + .07 * soft * by} ${1 - .12 * soft * by}`;
            one.node.animate([{scale: '1 1', easing: 'ease-out'}, {scale: at(1), offset: .1, easing: 'ease-in-out'}, {scale: at(-.42), offset: .34, easing: 'ease-in-out'}, {scale: at(.18), offset: .58, easing: 'ease-in-out'}, {scale: at(-.07), offset: .8, easing: 'ease-in-out'}, {scale: '1 1'}], {duration: 780});
        } catch (error) { return; }                          // an old web view knows no scale of its own
        if (level === 'calm') return;
        let layer = document.querySelector('body > .tg-hearts');
        if (!layer) { layer = element('div', 'tg-hearts'); layer.setAttribute('aria-hidden', 'true'); document.body.append(layer); }
        const many = Math.min(count % 10 ? Math.min(2 + (count >> 1), 6) : 12, 28 - layer.childElementCount), size = Math.max(13, Math.min(one.width * .1, 26));
        for (let i = 0; i < many; i++) {
            const side = (many < 2 ? 0 : i / (many - 1) - .5) + (Math.random() - .5) * .3, far = one.height * (.3 + Math.random() * .22), big = .7 + Math.random() * .5;
            layer.insertAdjacentHTML('beforeend', `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="${['#ff86b0', '#ffa9c7', '#ff6f9f'][i % 3]}"><path d="M12 20s-7.5-4.6-7.5-10.2A4.2 4.2 0 0 1 12 7.3a4.2 4.2 0 0 1 7.5 2.5C19.5 15.4 12 20 12 20z"/></svg>`);
            const heart = layer.lastElementChild, turn = `rotate(${side * 40}deg)`, to = (gone, scale) => `translate(${side * one.width * .25 * gone}px, ${-far * gone}px) ${turn} scale(${scale * big})`;
            heart.style.left = one.x + one.width * (.5 + side * .3) - size / 2 + 'px'; heart.style.top = one.y + one.height * .32 - size / 2 + 'px';
            const flight = heart.animate([{opacity: 0, transform: to(0, .3)}, {opacity: 1, transform: to(.2, 1), offset: .15}, {opacity: 1, transform: to(.75, 1), offset: .55}, {opacity: 0, transform: to(1, 1)}], {duration: 980, delay: i * 45, easing: 'linear', fill: 'both'});
            flight.onfinish = flight.oncancel = () => heart.remove();
        }
    }
    function hearPats() {
        document.addEventListener('pointerdown', event => { finger = event.isPrimary && event.button === 0 && !event.target.closest?.(PRESSED) ? {id: event.pointerId, x: event.clientX, y: event.clientY} : null; }, {capture: true, passive: true});
        document.addEventListener('pointercancel', () => { finger = null; }, {capture: true, passive: true});
        document.addEventListener('pointerup', event => {
            const from = finger; finger = null;
            if (!from || from.id !== event.pointerId || Math.hypot(event.clientX - from.x, event.clientY - from.y) > 10) return;
            const one = maidAt(event.clientX, event.clientY); if (one) pat(one);
        }, {capture: true, passive: true});
    }
    function drawing(className, art) { const node = element('div', className); if (art) node.dataset.art = art; node.setAttribute('aria-hidden', 'true'); return node; }
    function saveHomeSetting(key, value) {
        const home = window.jmpInfo?.settings?.home;
        if (!home) return false;
        try { home[key] = value; return true; } catch (error) { return false; }
    }

    const LINKS = Object.freeze([['home', '首页', 'home'], ['library', '媒体库', 'library'], ['schedule', '新番时间表', 'calendar'], ['favorites', '收藏', 'heart']]);
    function makeLinks(className, withIcons, current = 'home') {
        const nav = element('nav', className); nav.setAttribute('aria-label', '页面');
        for (const [go, text, name] of LINKS) {
            const link = button('');
            link.dataset.go = go;
            if (withIcons) link.innerHTML = icon(name, 21);
            link.append(element('span', '', withIcons && go === 'schedule' ? '新番表' : text));
            if (go === current) link.setAttribute('aria-current', 'page');
            if (go === 'schedule') link.hidden = true;
            nav.append(link);
        }
        return nav;
    }
    // Details can be opened directly, without constructing a home gallery.
    Gallery.episodeTitle = episodeTitle;
    Gallery.createHeader = function (options, current) {
        mountStyle(options);
        // The top bar. The shell fills the host placeholders (messages, update,
        // window mode) and puts the server switch before the window mode.
        const bar = element('header', 'tg-home-bar');
        const brand = element('div', 'tg-home-brand');
        brand.setAttribute('role', 'img'); brand.setAttribute('aria-label', 'Tigerest');
        const logo = element('img'); logo.alt = ''; logo.draggable = false;
        logo.src = artBase(options) + '/tigerest.png';
        brand.append(logo, element('b', '', 'Tigerest'));
        const links = makeLinks('tg-home-links', false, current);
        const tools = element('div', current === 'home' || current === 'favorites' ? 'tg-home-tools tg-home-nav-heading' : 'tg-home-tools');
        const searchButton = button('tg-home-tool', icon('search', 21), '搜索'); searchButton.dataset.go = 'search';
        const messages = element('button', 'tg-home-tool'); messages.type = 'button'; messages.dataset.tigerestMessages = ''; messages.hidden = true;
        const update = element('button', 'tg-home-tool'); update.type = 'button'; update.dataset.tigerestUpdate = ''; update.hidden = true;
        const settingsButton = button('tg-home-tool', icon('gear', 21), '设置'); settingsButton.dataset.go = 'settings';
        settingsButton.hidden = typeof window.tigerestOpenSettings !== 'function';
        tools.append(searchButton, messages, update, settingsButton);
        if (window.jmpInfo?.capabilities?.desktopWindowControls !== false && !window.tigerestAndroidApi && !window.api?.system?.isAndroid) {
            const windowMode = element('button', 'tg-home-window-mode');
            windowMode.type = 'button'; windowMode.dataset.tigerestWindowMode = '';
            windowMode.hidden = true; // The shell reveals this after its native controller mounts.
            tools.append(windowMode);
        }
        bar.append(brand, links, tools);
        return {bar, links, tools, searchButton};
    };
    // A menu of the bar. It opens under the tab that was pressed, with the
    // entries below that tab's name, or at the right under one of the tools.
    Gallery.barMenu = function (bar, signal, fallback) {
        const menu = element('div', 'tg-bar-menu'); menu.hidden = true; bar.append(menu);
        let opener = null;
        const close = (focus = false) => {
            menu.hidden = true;
            opener?.setAttribute('aria-expanded', 'false');
            if (focus) opener?.focus({preventScroll: true});
            opener = null;
            menu.replaceChildren();
        };
        const add = (label, action) => {
            if (label == null) { menu.append(element('hr')); return; }
            const item = element('button', '', label); item.type = 'button';
            item.onclick = event => { event.stopPropagation(); close(); action(); };
            menu.append(item);
        };
        // Pressed again, the button that opened the menu closes it.
        const open = (anchor, fill) => {
            const again = opener === anchor;
            close();
            if (again) return;
            opener = anchor; opener.setAttribute('aria-expanded', 'true');
            fill(add);
            if (!menu.childElementCount) fallback(add);
            menu.hidden = false;
            menu.style.left = menu.style.right = '';
            const frame = bar.getBoundingClientRect(), from = anchor.getBoundingClientRect();
            if (anchor.closest('.tg-home-links')) {
                menu.style.left = Math.max(12, Math.min(from.left - frame.left - 21, frame.width - menu.offsetWidth - 12)) + 'px';
                menu.style.right = 'auto';
            } else menu.style.right = Math.max(12, frame.right - from.right) + 'px';
            window.TigerestMotion?.menu(menu, anchor, menu.children);
            menu.querySelector('button')?.focus({preventScroll: true});
        };
        bar.addEventListener('keydown', event => {
            if (!menu.hidden && event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); close(true); }
        });
        const outside = event => { if (opener && !opener.contains(event.target) && !menu.contains(event.target)) close(); };
        document.addEventListener('pointerdown', outside, {capture: true, signal});
        document.addEventListener('focusin', outside, {signal});
        window.addEventListener('resize', () => close(), {signal});
        return {menu, open, close};
    };
    Gallery.FAVORITES = FAVORITES;
    const leave = (library, navigate, to, from) => window.TigerestHomeMotion ? window.TigerestHomeMotion.openLibrary({library, navigate, to, from}) : navigate();
    const searchable = router => typeof router?.showSearch === 'function' || !!document.querySelector('.mainDrawer .drawer-search, .headerSearchButton');
    const showSearch = router => typeof router?.showSearch === 'function' ? router.showSearch() : document.querySelector('.mainDrawer .drawer-search, .headerSearchButton')?.click();

    // Emby's favorites are the second tab of its home. The page stays Emby's,
    // with its cards, menus and refreshes; it gets the home's bar, heading and
    // colours. A version of Emby that marks its tabs otherwise keeps its own look.
    Gallery.favorites = (() => {
        let services = null, watched = [], frame = null, leaving = null;
        const tabOf = view => view?.querySelector(':scope > .tabContent[data-index="1"]');
        const current = () => {
            if (!services || document.documentElement.classList.contains('layout-tv')) return null;
            // Emby 4.10 opens a home of its own for the way back, and hides the one before it with a class of its own.
            const view = [...document.querySelectorAll('.view-home-home')].find(node => !node.matches('.hide,.page-hidden'));
            return tabOf(view)?.classList.contains('is-active') ? view : null;
        };
        const observer = new MutationObserver(() => sync());
        // The tab's element takes the place of an empty one once its page is loaded.
        function watch() {
            const nodes = [...document.querySelectorAll('.view-home-home, .view-home-home > .tabContent')];
            if (nodes.length === watched.length && nodes.every((node, index) => node === watched[index])) return;
            watched = nodes; observer.disconnect();
            for (const node of nodes) observer.observe(node, {attributes: true, attributeFilter: ['class'], childList: node.matches('.view-home-home')});
        }
        function sync() {
            if (!document.body) return;
            watch();
            const view = current(), tab = tabOf(view);
            // Adding a class that is there already is a change to an observer.
            if (tab && !tab.classList.contains('tg-favorites')) tab.classList.add('tg-favorites');
            if (document.body.classList.contains('tg-favorites-active') !== !!view) document.body.classList.toggle('tg-favorites-active', !!view);
            if (!view) { frame?.menu.close(); return; }
            if (frame?.node.parentElement !== view || frame.tab !== tab) mount(view, tab);
        }
        function mount(view, tab) {
            leaving?.abort(); frame?.node.remove(); frame?.sky.remove();
            const {router, manager} = services, api = manager.currentApiClient?.(), signal = (leaving = new AbortController()).signal;
            const header = Gallery.createHeader({}, 'favorites'), {bar, links} = header, tabs = makeLinks('tg-home-tabs', true, 'favorites');
            const node = element('section', 'tg-home tg-home-frame'); node.setAttribute('aria-label', '我的收藏');
            node.append(bar, drawing('tg-favorites-off'), tabs);
            let folders = [], week = null;
            const home = () => router.goHome ? router.goHome() : router.show('/home');
            const run = action => Promise.resolve().then(action).catch(error => console.warn('Tigerest Theater: unable to leave the favorites', error));
            const open = folder => leave(folder, () => router.showItem({...folder, ServerId: api.serverId()}, api.serverId()), 'library', 'favorites');
            const menu = Gallery.barMenu(bar, signal, add => add('返回首页', () => run(home)));
            const library = links.querySelector('[data-go=library]');
            library.setAttribute('aria-haspopup', 'true'); library.setAttribute('aria-expanded', 'false');
            header.searchButton.hidden = !searchable(router);
            const actions = {
                home, search: () => showSearch(router), settings: () => window.tigerestOpenSettings(),
                favorites: () => tab.scrollTo?.({top: 0, behavior: reduced() ? 'auto' : 'smooth'}),
                schedule: () => week && leave(week, () => window.TigerestAnimeWall.showSchedule({...week, ServerId: api.serverId()}), 'schedule', 'favorites')
            };
            node.addEventListener('click', event => {
                const link = event.target.closest('[data-go]');
                if (!link || window.TigerestHomeMotion?.busy) return;
                const name = link.dataset.go;
                if (name !== 'library') { menu.close(); run(actions[name]); return; }
                // The phone's tabs go straight to the first folder, as they do on the home.
                if (tabs.contains(link)) { run(() => folders.length ? open(folders[0]) : home()); return; }
                menu.open(link, add => { for (const folder of folders) add(folder.Name, () => run(() => open(folder))); });
            });
            const scrolled = () => bar.classList.toggle('is-scrolled', tab.scrollTop > 12);
            tab.addEventListener('scroll', scrolled, {passive: true, signal});
            // The bar ends where the page does, beside its scrollbar, as on the home.
            const width = new ResizeObserver(() => { node.style.right = tab.offsetWidth - tab.clientWidth + 'px'; });
            width.observe(tab); if (tab.firstElementChild) width.observe(tab.firstElementChild);
            signal.addEventListener('abort', () => width.disconnect());
            const sky = drawing('tg-home-sky');
            frame = {node, sky, tab, menu};
            view.prepend(sky); view.append(node);
            scrolled();
            document.dispatchEvent(new Event('tigerest-message-entry-mounted'));
            const data = api && window.TigerestHomeData && new window.TigerestHomeData(api);
            if (data) data.views(signal).then(async all => {
                const rows = await data.candidates(signal, all);
                if (signal.aborted) return;
                folders = all.filter(row => row.Name);
                week = Gallery.scheduleLibrary(rows.filter(row => !row.kind && row.Id && row.Name));
                const ready = week && window.TigerestAnimeIndex?.instance?.enabled?.() && window.TigerestAnimeWall?.showSchedule;
                for (const link of node.querySelectorAll('[data-go=schedule]')) link.hidden = !ready;
            }).catch(() => { /* The other tabs still work. */ });
        }
        for (const type of ['viewbeforeshow', 'viewshow', 'viewhide']) document.addEventListener(type, sync);
        return {
            attach(options) { services = options; sync(); },
            // Something of the page is there: enough to bring it in.
            get ready() { return !!tabOf(current())?.querySelector('.verticalSection:not(.hide)'); }
        };
    })();

    function Gallery(host, options) {
        this.host = host; this.options = options || {};
        this.starting = 0; this.generation = 0; this.selection = 0; this.heroRequest = 0; this.entrance = 0; this.timer = null;
        this.cache = new Map(); this.counts = new Map(); this.banners = new Map(); this.animations = []; this.listeners = [];
        this.libraries = []; this.candidates = []; this.cards = []; this.index = 0; this.source = 'keep';
        host.classList.add('tg-home-host');
        host.replaceChildren();
        // With native pages it is known at the start whether this page is drawn here.
        if (!window.TigerestNativePages) this.build();
    }
    Gallery.prototype.build = function () {
        const {host} = this;
        const root = this.root = element('section', 'tg-home'); root.setAttribute('aria-label', '媒体首页');
        root.dataset.style = 'v3'; root.dataset.source = 'keep';

        Object.assign(this, Gallery.createHeader(this.options, 'home'));
        const {bar} = this, menus = new AbortController();
        this.folderMenu = Gallery.barMenu(bar, menus.signal, () => {});
        this.listeners.push(() => menus.abort());
        if (this.tools.querySelector('[data-tigerest-window-mode]')) root.classList.add('tg-home-has-window-control');

        // The big picture. stage is the part the library transition fades.
        const hero = this.hero = this.stage = element('section', 'tg-home-hero tg-home-stage');
        hero.setAttribute('aria-label', '正在观看'); hero.setAttribute('aria-roledescription', '轮播');
        this.heroImages = element('div', 'tg-hero-images');
        this.art = new Crossfade(this.heroImages);
        const label = element('div', 'tg-hero-label'); label.innerHTML = icon('bars', 18);
        this.kicker = element('span', 'tg-hero-kicker'); label.append(this.kicker);
        this.heroCopy = element('div', 'tg-hero-copy');
        this.title = element('h2', 'tg-hero-title'); this.subtitle = element('div', 'tg-hero-subtitle'); this.overview = element('p', 'tg-hero-overview'); this.overview.hidden = true;
        const actions = element('div', 'tg-hero-actions');
        this.primary = button('tg-hero-primary'); this.secondary = button('tg-hero-secondary'); this.tertiary = button('tg-hero-secondary');
        actions.append(this.primary, this.secondary, this.tertiary);
        // How far the work has been watched belongs to its text; how far the
        // pictures have been turned belongs between the buttons that turn them.
        this.meter = element('div', 'tg-hero-watch'); this.meterFill = element('i'); this.meterText = element('span');
        const watched = element('span'); watched.append(this.meterFill); this.meter.append(watched, this.meterText); this.meter.hidden = true;
        this.heroCopy.append(this.title, this.subtitle, this.overview, this.meter, actions);
        const heroNav = this.heroNav = element('div', 'tg-hero-nav'); heroNav.setAttribute('role', 'group'); heroNav.setAttribute('aria-label', '切换作品');
        const previous = button('', icon('back', 17), '上一部'), following = button('', icon('next', 17), '下一部');
        previous.dataset.hero = 'prev'; following.dataset.hero = 'next';
        const place = element('span', 'tg-hero-page'), track = element('span', 'tg-hero-track');
        this.counter = element('span', 'tg-hero-counter'); this.mark = element('i');
        track.append(this.mark); place.append(this.counter, track); heroNav.append(previous, place, following);
        this.status = element('div', 'tg-home-status'); this.message = element('span', '', '正在载入媒体库…');
        this.retry = button('tg-home-retry'); this.retry.textContent = '重试'; this.retry.hidden = true;
        this.status.append(this.message, this.retry);
        hero.append(this.heroImages, element('div', 'tg-hero-shade'), label, this.heroCopy, heroNav, this.status);

        // Today's broadcasts, from the poster wall's schedule.
        this.today = element('aside', 'tg-today tg-home-today'); this.today.setAttribute('aria-label', '今日放送'); this.today.hidden = true;
        const todayHead = element('div', 'tg-today-head');
        this.todayDate = element('span', 'tg-today-date');
        const week = button('tg-week'); week.append(element('span', '', '整周')); week.insertAdjacentHTML('beforeend', icon('next', 15)); week.setAttribute('aria-label', '查看整周时间表');
        todayHead.append(drawing('tg-sticker', 'tv'), element('h2', '', '今日放送'), this.todayDate, week);
        this.todayList = element('div', 'tg-broadcasts');
        this.todayBar = element('div', 'tg-today-bar'); this.todayBar.setAttribute('aria-hidden', 'true'); this.todayBar.hidden = true; this.todayBar.append(element('i'));
        this.todayBody = element('div', 'tg-today-body'); this.todayBody.append(this.todayBar, this.todayList);
        this.today.append(todayHead, this.todayBody);
        this.todayList.addEventListener('scroll', () => this.syncToday(), {passive: true});
        this.todayBar.onpointerdown = event => {
            if (event.button) return;
            event.preventDefault(); event.stopPropagation();
            const bar = this.todayBar, list = this.todayList, thumb = bar.firstChild.getBoundingClientRect();
            // Beside the thumb, the press brings it there.
            const grip = event.clientY >= thumb.top && event.clientY <= thumb.bottom ? event.clientY - thumb.top : thumb.height / 2;
            const move = at => { const box = bar.getBoundingClientRect(); list.scrollTop = (at.clientY - grip - box.top) / (box.height - thumb.height) * (list.scrollHeight - list.clientHeight); };
            bar.setPointerCapture(event.pointerId); bar.classList.add('is-held'); bar.onpointermove = move;
            bar.onpointerup = bar.onpointercancel = bar.onlostpointercapture = () => { bar.classList.remove('is-held'); bar.onpointermove = bar.onpointerup = bar.onpointercancel = bar.onlostpointercapture = null; };
            move(event);
        };
        root.classList.add('tg-no-today');

        // The media folders.
        this.nav = element('nav', 'tg-home-nav'); this.nav.setAttribute('aria-label', '媒体库');
        this.libraryList = element('div', 'tg-library-list');
        this.nav.append(this.libraryList);

        // The two rows of posters.
        this.rail = element('div', 'tg-home-rail');
        this.rows = {keep: this.makeRow('keep'), recent: this.makeRow('recent')};
        this.rail.append(this.rows.keep.node, this.rows.recent.node);
        this.tabs = makeLinks('tg-home-tabs', true);
        root.append(drawing('tg-home-sky'), bar, hero, this.today, this.nav, this.rail, this.tabs, drawing('tg-home-river'));
        host.append(root);
        document.dispatchEvent(new Event('tigerest-message-entry-mounted'));
        this.listen();
        // A finished or cancelled animation changes no size, so neither observer reports it.
        const settling = new WeakSet(), settle = animation => {
            if (settling.has(animation)) return;
            settling.add(animation); animation.finished.then(this.resize, this.resize);
        };
        // The host scrolls the home: it takes the window's height below where it settles.
        this.resize = () => {
            const height = Math.max(320, window.innerHeight - settledTop(this.host, settle));
            this.host.style.height = height + 'px'; root.style.setProperty('--home-viewport', height + 'px');
            // The scenery reaches past the page's own widest measure, never under the scrollbar.
            root.style.setProperty('--home-width', this.host.clientWidth + 'px');
            // A web view not on the screen yet has no height, and WebKit may not say when it gets
            // one: look again with the next frame. None come while it is hidden.
            if (this.heightFrame) cancelAnimationFrame(this.heightFrame);
            this.heightFrame = window.innerHeight === 0 ? requestAnimationFrame(this.resize) : 0;
        };
        this.on(window, 'resize', this.resize);
        this.on(host, 'scroll', () => bar.classList.toggle('is-scrolled', host.scrollTop > 12), {passive: true});
        this.resizeObserver = new ResizeObserver(this.resize); this.resizeObserver.observe(host);
        this.rowSizes = new ResizeObserver(() => { Object.values(this.rows).forEach(row => this.measureRow(row)); this.fitFolders(); this.syncToday(); });
        this.rowSizes.observe(this.todayList);
        Object.values(this.rows).forEach(row => this.rowSizes.observe(row.track));
        this.rowSizes.observe(this.libraryList);
        try { localStorage.removeItem('tigerest-home-style'); } catch (error) {}
        this.resize();
    };
    Gallery.prototype.unbuild = function () {
        this.resizeObserver?.disconnect(); this.rowSizes?.disconnect(); this.resizeObserver = this.rowSizes = null;
        if (this.heightFrame) cancelAnimationFrame(this.heightFrame);
        this.heightFrame = 0;
        this.listeners.forEach(remove => remove()); this.listeners = [];
        this.host.replaceChildren(); this.host.style.removeProperty('height');
    };

    // ---- the home drawn by the native pages (homeModel.js) ------------------------
    // Nothing is built, read or drawn here. What other scripts look at stays: the
    // class on the body, a page element with tg-entered and tg-ready, the folders,
    // and the two dialogs.
    let live = null;
    Gallery.prototype.goNative = async function (options) {
        const pages = window.TigerestNativePages, ticket = ++this.starting;
        document.body.classList.add('tg-home-active');
        try { await pages.ready; } catch (error) {}
        if (ticket !== this.starting) return true;   // left, or started again, in the meantime
        const native = !!(pages.enabled?.() && window.TigerestHomeModel);
        if (this.root && !!this.native !== native) { this.stop(); this.unbuild(); this.root = this.rows = this.native = null; }
        if (!native) { if (!this.root) this.build(); awaitNative(pages); return false; }
        this.stop();
        if (options.signal?.aborted) return true;
        if (!this.root) {
            this.native = true; mountStyle(this.options);
            this.root = element('section', 'tg-home tg-home-native tg-entered'); this.root.style.display = 'none';
            this.host.append(this.root);
        }
        this.active = true; ++this.generation; live = this;
        document.body.classList.add('tg-home-active');
        this.session = identity(this.api = this.options.apiProvider()); this.user = who(this.api);
        this.model = window.TigerestHomeModel.attach({...this.options, changed: model => this.followModel(model)});
        await this.model.start(options);
        return true;
    };
    Gallery.prototype.followModel = function (model) {
        if (!this.native || !this.active || model !== this.model || !model.valid()) return;
        // The web client can restore sign-in after the native home mounted.
        // The model restarts without recreating the gallery. Retire pending
        // edits before adopting the identity that supplied these folders.
        if (this.user !== model.user) {
            ++this.generation;
            this.closeNativeDialogs();
        }
        Object.assign(this, {api: model.api, user: model.user, session: model.session, order: model.order,
            candidates: model.candidates, layoutRows: model.layoutRows, libraries: model.libraries});
        this.root.classList.toggle('tg-ready', model.state === 'ready');
    };
    Gallery.prototype.closeNativeDialogs = function () {
        for (const dialog of document.querySelectorAll('body > .tg-home-dialog')) { if (dialog.open) dialog.close(); dialog.remove(); }
        this.organizeRefresh = null;
    };
    Gallery.prototype.stopNative = function () {
        const active = this.active;
        this.active = false; ++this.generation;
        if (live && live !== this) return;   // another view of the home has started already
        document.body.classList.remove('tg-home-active');
        if (!active) return;
        this.closeNativeDialogs();
        this.root.classList.remove('tg-ready');
        this.candidates = []; this.layoutRows = null; this.libraries = [];
        this.model.stop(); live = null;
    };
    // The native side answered after pages.ready had given up: draw the home the other
    // way. Switching it off, or a failure of it, loads the page anew.
    let awaited = null;
    function awaitNative(pages) {
        if (awaited === pages) return;
        awaited = pages;
        pages.on?.('attach', () => {
            if (live && !live.native && document.body.classList.contains('tg-home-active'))
                live.start({}).catch(error => console.warn('Tigerest Theater: unable to change over the home', error));
        });
    }
    // The two dialogs of the home, over whichever home is shown. ratio is the
    // width of a folder's card by its height, for the preview of a banner; without
    // one the last that was told counts. True once open.
    Gallery.editBanner = async function (id, ratio) {
        const home = live, library = home?.valid() && home.folder(id);
        if (!library) return false;
        if (ratio > 0) home.cardRatio = ratio;
        await home.editBanner(library);
        return !!document.querySelector('.tg-banner-editor');
    };
    Gallery.organize = function (ratio) {
        if (!live?.valid()) return false;
        if (ratio > 0) live.cardRatio = ratio;
        live.organize();
        return !!document.querySelector('.tg-organize');
    };

    Gallery.prototype.on = function (node, event, fn, options) {
        node.addEventListener(event, fn, options);
        this.listeners.push(() => node.removeEventListener(event, fn, options));
    };
    Gallery.prototype.makeRow = function (kind) {
        const node = element('section', 'tg-home-row'); node.dataset.row = kind;
        const head = element('div', 'tg-row-head'), heading = element('h2', 'tg-row-title');
        const row = {kind, node, cards: [], library: null, token: 0};
        row.label = element('span'); row.sticker = drawing('tg-sticker', kind === 'keep' ? 'reel' : 'parcel'); heading.append(row.sticker);
        row.more = button('tg-row-more'); row.more.dataset.rowAction = 'more';
        row.moreText = element('span'); row.more.append(row.moreText); row.more.insertAdjacentHTML('beforeend', icon('next', 16));
        if (kind === 'keep') {
            row.switch = button('tg-row-switch'); row.switch.dataset.rowAction = 'switch';
            row.switch.setAttribute('aria-haspopup', 'menu'); row.switch.setAttribute('aria-expanded', 'false');
            row.switch.append(row.label); row.switch.insertAdjacentHTML('beforeend', icon('down', 18));
            heading.append(row.switch);
            row.menu = element('div', 'tg-row-menu'); row.menu.setAttribute('role', 'menu'); row.menu.hidden = true;
            for (const [value, text] of [['continue', '继续观看'], ['favorites', '我的收藏']]) {
                const item = button('', icon('check', 16)); item.append(element('span', '', text));
                item.dataset.summary = value; item.setAttribute('role', 'menuitemradio'); row.menu.append(item);
            }
            const organize = button('', icon('tune', 16)); organize.append(element('span', '', '整理首页'));
            organize.dataset.rowAction = 'organize'; organize.setAttribute('role', 'menuitem'); row.menu.append(organize);
            const tools = element('div', 'tg-row-tools');
            const arrange = button('tg-row-organize', icon('tune', 19), '整理首页'); arrange.dataset.rowAction = 'organize';
            tools.append(row.more, arrange);
            head.append(heading, tools, row.menu);
        } else {
            heading.append(row.label);
            head.append(heading, row.more);
        }
        row.track = element('div', 'tg-row-track');
        row.list = element('div', 'tg-cover-list'); row.list.setAttribute('role', 'group');
        row.prev = button('tg-row-arrow', icon('back', 24)); row.prev.dataset.dir = '-1';
        row.next = button('tg-row-arrow', icon('next', 24)); row.next.dataset.dir = '1';
        row.prev.disabled = row.next.disabled = true;
        row.track.append(row.prev, row.list, row.next);
        if (kind === 'keep') row.track.append(drawing('tg-home-maid'));
        row.empty = element('p', 'tg-row-empty'); row.empty.hidden = true;
        node.append(head, row.track, row.empty);
        return row;
    };
    Gallery.prototype.listen = function () {
        const root = this.root;
        // Native scrolling cancels the pointer long before the finger lifts.
        this.on(root, 'touchstart', () => { this.touching = true; }, {capture: true, passive: true});
        const release = event => { this.touching = !!event.touches?.length; };
        for (const type of ['touchend', 'touchcancel']) this.on(window, type, release, {capture: true, passive: true});
        this.on(root, 'pointerdown', event => {
            const node = event.target.closest?.('.tg-library,.tg-cover');
            if (node !== this.tappedFolder) this.tappedFolder = null;
            this.touchPress = event.pointerType === 'touch' && node ? {node, at: event.timeStamp, selected: this.isChosen(node)} : null;
            clearTimeout(this.pressTimer); this.press = null;
            // A finger held on a folder changes its banner (the system's own
            // long press shows no menu here: contextmenu does the same).
            if (event.pointerType !== 'mouse' && event.isPrimary && node?.matches('.tg-library')) {
                const press = this.press = {x: event.clientX, y: event.clientY};
                this.pressTimer = setTimeout(() => {
                    if (this.press !== press) return;
                    this.press = null; this.suppressUntil = performance.now() + 850;
                    this.editBanner(this.folder(node.dataset.libraryId), node);
                }, PRESS_MS);
            }
            this.swipe = event.isPrimary && event.target.closest?.('.tg-home-hero') && !event.target.closest('button') ? {x: event.clientX, y: event.clientY, id: event.pointerId} : null;
            if (!event.target.closest?.('.tg-row-menu,.tg-row-switch')) this.closeMenu();
        }, true);
        this.on(window, 'pointermove', event => {
            if (this.press && Math.hypot(event.clientX - this.press.x, event.clientY - this.press.y) > 10) { clearTimeout(this.pressTimer); this.press = null; }
        }, {passive: true});
        this.on(window, 'pointerup', event => {
            clearTimeout(this.pressTimer); this.press = null;
            const swipe = this.swipe; this.swipe = null;
            if (!swipe || swipe.id !== event.pointerId) return;
            const dx = event.clientX - swipe.x, dy = event.clientY - swipe.y;
            if (Math.abs(dx) > 48 && Math.abs(dx) > Math.abs(dy) * 1.3) { this.swipeUntil = performance.now() + 400; this.advance(dx < 0 ? 1 : -1); }
        });
        this.on(window, 'pointercancel', () => { clearTimeout(this.pressTimer); this.press = this.swipe = null; });
        this.on(root, 'pointerover', event => {
            if (event.pointerType === 'touch' || event.buttons || root.querySelector('.tigerest-shelf-dragging')) return;
            const node = event.target.closest?.('.tg-library,.tg-cover');
            if (!node || node.contains(event.relatedTarget)) return;
            if (node.matches('.tg-library')) this.settleFolder(node.dataset.libraryId);
            else this.choose(node, settleMs);
        });
        this.on(this.libraryList, 'pointerleave', () => clearTimeout(this.folderSettle));
        this.on(root, 'focusin', event => {
            const node = event.target.closest?.('.tg-library,.tg-cover');
            if (!node || this.touchPress?.node === node || !focusVisible(node)) return;
            this.finishEntrance();
            if (node.matches('.tg-library')) this.settleFolder(node.dataset.libraryId);
            else this.choose(node, settleMs);
        });
        this.on(root, 'click', event => this.click(event));
        this.on(root, 'click', event => {
            // The release that ends a long press is not a press of its own.
            if (performance.now() >= (this.suppressUntil || 0)) return;
            event.preventDefault(); event.stopPropagation(); this.suppressUntil = 0;
        }, true);
        this.on(root, 'contextmenu', event => {
            const node = event.target.closest?.('.tg-library');
            if (!node) return;
            event.preventDefault(); clearTimeout(this.pressTimer); this.press = null;
            this.editBanner(this.folder(node.dataset.libraryId), node);
        });
        this.on(root, 'keydown', event => this.keydown(event));
        // Mouse users reorder the folders by dragging one onto another. A
        // drag that scrolls a row (nativeshell) cancels this one first.
        this.on(this.libraryList, 'dragstart', event => {
            const node = event.target.closest?.('.tg-library');
            if (!node || event.defaultPrevented || !this.valid()) return;
            this.moving = node.dataset.libraryId; node.classList.add('tg-dragging');
            event.dataTransfer.effectAllowed = 'move';
            try { event.dataTransfer.setData('text/plain', ''); } catch (error) {}
        });
        this.on(this.libraryList, 'dragover', event => {
            if (!this.moving) return;
            event.preventDefault();
            const target = event.target.closest?.('.tg-library');
            this.libraryList.querySelectorAll('.tg-drop-target').forEach(node => { if (node !== target) node.classList.remove('tg-drop-target'); });
            if (target && target.dataset.libraryId !== this.moving) target.classList.add('tg-drop-target');
        });
        const finishDrag = () => {
            this.moving = null;
            this.libraryList.querySelectorAll('.tg-dragging,.tg-drop-target').forEach(node => node.classList.remove('tg-dragging', 'tg-drop-target'));
        };
        this.on(this.libraryList, 'drop', event => {
            if (!this.moving) return;
            event.preventDefault();
            const moving = this.moving;
            const target = event.target.closest?.('.tg-library')?.dataset.libraryId;
            // Rebuilding the list detaches the drag source before dragend.
            finishDrag();
            if (target && target !== moving) this.moveFolder(moving, target);
        });
        this.on(this.libraryList, 'dragend', finishDrag);
        for (const row of Object.values(this.rows)) {
            this.on(row.list, 'scroll', () => this.syncRow(row), {passive: true});
            // A vertical wheel stays the page's; with Shift it turns the row.
            this.on(row.list, 'wheel', event => {
                const limit = row.list.scrollWidth - row.list.clientWidth;
                if (!event.shiftKey || event.deltaX || event.ctrlKey || !event.deltaY || limit < 2) return;
                event.preventDefault();
                // Small deltas otherwise snap back to the same poster on every event.
                clearTimeout(row.wheelTimer);
                row.list.style.scrollSnapType = 'none';
                row.list.scrollLeft += event.deltaY * (event.deltaMode === 1 ? 24 : event.deltaMode === 2 ? row.list.clientWidth : 1);
                row.wheelTimer = setTimeout(() => { row.list.style.scrollSnapType = ''; }, 180);
            }, {passive: false});
        }
    };
    Gallery.prototype.click = function (event) {
        const target = event.target;
        if (!target.closest) return;
        const go = target.closest('[data-go]');
        // Under 媒体库 are all of them, also those the home leaves out. The phone's tabs go straight to one.
        if (go?.dataset.go === 'library' && this.links.contains(go) && this.everyFolder?.length > 1 && this.valid()) {
            this.folderMenu.open(go, add => { for (const folder of this.everyFolder) add(folder.Name, () => this.openLibrary(folder, 'library')); });
            return;
        }
        if (go) { this.folderMenu.close(); this.go(go.dataset.go); return; }
        const folder = target.closest('.tg-library');
        if (folder) {
            const library = this.folder(folder.dataset.libraryId);
            if (!library || !this.valid()) return;
            const chosen = this.touchPress?.node === folder ? this.touchPress.selected : this.isChosen(folder);
            // A finger picks a folder first and enters it on a second press.
            // A failed or empty preview has no selected poster in the hero.
            const tried = this.tappedFolder === folder && this.rows.recent.library === library && !this.rows.recent.cards.length;
            if (this.isTouchClick(event, folder) && !chosen && !tried) {
                this.tappedFolder = folder;
                clearTimeout(this.folderSettle); this.preview(library.Id); return;
            }
            this.tappedFolder = null;
            this.openLibrary(library);
            return;
        }
        const cover = target.closest('.tg-cover');
        if (cover) {
            const row = this.rows[cover.dataset.row], index = Number(cover.dataset.index), card = row?.cards[index];
            if (!card || !this.valid()) return;
            const chosen = this.touchPress?.node === cover ? this.touchPress.selected : this.isChosen(cover);
            if (this.isTouchClick(event, cover) && !chosen) { this.select(index, false, 0, row.kind); return; }
            this.open(card, cover.querySelector('img'), row.library);
            return;
        }
        const action = target.closest('[data-hero]');
        if (action) {
            const card = this.cards[this.index];
            switch (action.dataset.hero) {
                case 'prev': this.advance(-1); break;
                case 'next': this.advance(1); break;
                case 'resume': this.resume(card); break;
                case 'detail': this.open(card); break;
                case 'library': if (card) this.openLibrary(this.rows[this.source].library); break;
            }
            return;
        }
        if (target.closest('.tg-home-retry')) { this.reload(); return; }
        if (target.closest('.tg-home-hero') && !target.closest('.tg-home-status')) {
            if (performance.now() >= (this.swipeUntil || 0)) this.open(this.cards[this.index]);
            return;
        }
        const arrow = target.closest('.tg-row-arrow');
        if (arrow) { this.slideRow(this.rows[arrow.closest('.tg-home-row').dataset.row], Number(arrow.dataset.dir)); return; }
        const summary = target.closest('[data-summary]');
        if (summary) { this.closeMenu(true); this.useSummary(summary.dataset.summary); return; }
        const rowAction = target.closest('[data-row-action]');
        if (rowAction) {
            const row = this.rows[rowAction.closest('.tg-home-row').dataset.row];
            if (rowAction.dataset.rowAction === 'switch') { row.menu.hidden ? this.openMenu() : this.closeMenu(true); return; }
            if (rowAction.dataset.rowAction === 'organize') { this.closeMenu(); this.organize(rowAction); return; }
            if (rowAction.dataset.rowAction === 'more') this.openLibrary(row.library);
            return;
        }
        const broadcast = target.closest('.tg-broadcast');
        if (broadcast) { this.openBroadcast(this.todayEntries?.[Number(broadcast.dataset.entry)], broadcast); return; }
        if (target.closest('.tg-week')) this.openSchedule();
    };
    Gallery.prototype.keydown = function (event) {
        const folder = event.target.closest?.('.tg-library');
        if (folder && (event.key === 'ContextMenu' || (event.shiftKey && event.key === 'F10'))) {
            event.preventDefault();
            this.editBanner(this.folder(folder.dataset.libraryId), folder);
            return;
        }
        if (event.key === 'Escape' && !this.rows.keep.menu.hidden) { event.preventDefault(); event.stopPropagation(); this.closeMenu(true); return; }
        if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
        const cover = event.target.closest?.('.tg-cover'), item = cover || folder;
        if (!item) return;
        const list = item.parentElement;
        const next = {ArrowLeft: item.previousElementSibling, ArrowRight: item.nextElementSibling, Home: list.firstElementChild, End: list.lastElementChild}[event.key];
        if (!next) return;
        event.preventDefault(); event.stopPropagation();
        next.focus({preventScroll: true});
        if (cover) {
            if (next === list.firstElementChild) list.scrollLeft = 0;
            else if (next === list.lastElementChild) list.scrollLeft = list.scrollWidth;
            else reveal(list, next);
        }
        next.scrollIntoView?.({block: 'nearest', inline: 'nearest'});
    };
    Gallery.prototype.valid = function (generation = this.generation) {
        return this.active && generation === this.generation && who(this.options.apiProvider()) === this.user;
    };
    Gallery.prototype.isTouchClick = function (event, node) {
        const touch = event.pointerType === 'touch' || event.sourceCapabilities?.firesTouchEvents
            || (this.touchPress?.node === node && event.timeStamp - this.touchPress.at < 1500);
        this.touchPress = null;
        return !!touch;
    };
    Gallery.prototype.isChosen = function (node) {
        if (node.matches('.tg-library')) return this.source === 'recent' && node.dataset.libraryId === this.rows.recent.library?.Id;
        return node.dataset.row === this.source && Number(node.dataset.index) === this.index;
    };
    Gallery.prototype.folder = function (id) { return this.libraries.find(library => library.Id === id) || null; };
    Gallery.prototype.firstFolder = function () { return this.libraries.find(library => library.kind !== 'favorites') || this.libraries[0] || null; };
    // The library the week's schedule is read from: one of shows, the anime
    // one if its name says so.
    Gallery.scheduleLibrary = function (candidates) {
        const shows = candidates.filter(library => !everywhere(library) && library.CollectionType === 'tvshows');
        return shows.find(library => artKey(library) === 'anime') || shows[0] || null;
    };
    Gallery.prototype.scheduleLibrary = function () { return Gallery.scheduleLibrary(this.candidates); };
    Gallery.prototype.shownFolders = function () {
        const shown = (this.layoutRows || []).filter(row => row.visible).map(row => row.library);
        return (shown.length ? shown : this.candidates).map(folderOf);
    };

    Gallery.prototype.start = async function (options = {}) {
        if (window.TigerestNativePages && await this.goNative(options)) return;
        this.stop(); this.active = true; const generation = ++this.generation; live = this;
        document.body.classList.add('tg-home-active');
        this.api = this.options.apiProvider();
        const session = identity(this.api), shown = window.TigerestHomeData.normalizeOrder(window.jmpInfo?.settings?.home?.displayOrder);
        // Another account or another order: nothing kept from before applies.
        if (session !== this.session || shown !== this.order) this.forget();
        this.session = session; this.user = who(this.api);
        this.abort = new AbortController(); this.root.classList.remove('tg-entered', 'tg-ready');
        this.resize();
        this.showStatus('正在载入媒体库…');
        if (!this.api || !this.api.getCurrentUserId()) { this.showStatus('请先登录服务器。'); return; }
        const Home = window.TigerestHomeData;
        this.data = new Home(this.api);
        this.order = Home.normalizeOrder(window.jmpInfo?.settings?.home?.displayOrder);
        this.summary = Home.summaryEntry();
        if (options.signal) {
            if (options.signal.aborted) { this.stop(); return; }
            options.signal.addEventListener('abort', () => { if (generation === this.generation) this.stop(); }, { once: true, signal: this.abort.signal });
        }
        this.prepareTools();
        try {
            const views = await this.data.views(this.abort.signal), candidates = await this.data.candidates(this.abort.signal, views);
            if (!this.valid(generation)) return;
            this.everyFolder = views.filter(folder => folder.Name);
            this.candidates = candidates;
            this.layoutRows = Home.arrange(this.candidates, Home.readLayout(Home.layoutKey(this.api)));
            this.libraries = this.shownFolders();
            this.setLibraryControls(true);
            this.renderFolders();
            this.prepareToday();
            this.enter(generation);
            const first = this.firstFolder(), request = ++this.heroRequest;
            await Promise.all([this.loadRow('keep', this.summary, true), first ? this.loadRow('recent', first, true) : null]);
            if (!this.valid(generation)) return;
            this.markFolders();
            this.finishRows(request, 'keep');
            this.rotate(generation);
            this.aheadTimer = setTimeout(() => this.readAhead(generation), AHEAD_WAIT);
            this.todayTimer = setTimeout(() => {
                const run = () => this.loadToday(generation);
                if (window.requestIdleCallback) window.requestIdleCallback(run, {timeout: 1500}); else run();
            }, 300);
        } catch (error) { if (this.valid(generation) && error.name !== 'AbortError') this.showStatus('媒体库加载失败，请重试。', true); }
    };
    Gallery.prototype.setLibraryControls = function (enabled) {
        for (const control of this.root.querySelectorAll('[data-row-action="organize"],[data-row-action="switch"],[data-go="library"]'))
            control.disabled = !enabled;
    };
    // Row tokens protect the lists. This request also orders competing updates
    // from *different* rows against a later choice made by the viewer.
    Gallery.prototype.finishRows = function (request, preferred, index = 0) {
        const {keep, recent} = this.rows;
        if (request !== this.heroRequest && (this.cards.length || keep.loading || recent.loading)) return;
        const row = this.rows[preferred].cards.length ? this.rows[preferred] : keep.cards.length ? keep : recent;
        if (row.cards.length) {
            this.select(Math.min(index, row.cards.length - 1), false, 0, row.kind);
        } else if (!keep.loading && !recent.loading) {
            const failed = keep.failed || recent.failed;
            this.clear();
            this.showStatus(failed ? '作品加载失败，请重试。' : '这里还没有可展示的作品。', failed);
        }
    };
    Gallery.prototype.reload = function () {
        if (!this.valid() || !this.libraries.length) { this.start({}); return; }
        const generation = this.generation, request = ++this.heroRequest, source = this.source, index = this.index;
        Promise.all(['keep', 'recent'].map(kind => this.rows[kind].library && (this.rows[kind].failed || !this.rows[kind].cards.length)
            ? this.loadRow(kind, this.rows[kind].library, true) : null)).then(() => {
            if (!this.valid(generation)) return;
            this.finishRows(request, source, index);
        });
    };
    Gallery.prototype.prepareTools = function () {
        const router = this.options.router;
        this.searchButton.hidden = !searchable(router);
    };
    // The entrance: the parts rise into place once, quickly; the library
    // transition and the way back wait for it (tg-entered).
    Gallery.prototype.enter = function (generation) {
        this.animations.forEach(animation => animation.cancel());
        const entrance = ++this.entrance;
        const done = () => { if (this.valid(generation) && entrance === this.entrance) this.root.classList.add('tg-entered'); };
        // Slid or faded in, the page arrives as a whole.
        if (reduced() || window.TigerestMotion?.level() === 'calm' || !this.hero.animate || window.TigerestHomeTransitions?.carrying) { this.animations = []; done(); return; }
        const rise = (node, delay) => node.animate([{opacity: 0, transform: 'translate3d(0,18px,0)'}, {opacity: 1, transform: 'none'}],
            {duration: 420, delay, easing: FADE_EASE, fill: 'backwards'});
        this.animations = [rise(this.hero, 0), rise(this.today, 40), rise(this.nav, 80), rise(this.rail, 140)];
        Promise.all(this.animations.map(animation => animation.finished)).then(done).catch(() => {});
    };
    Gallery.prototype.finishEntrance = function () {
        // Keyboard focus needs the final layout now, including when a background
        // compositor has paused an entrance.
        this.entrance++;
        this.animations.forEach(animation => animation.cancel()); this.animations = [];
        if (this.valid()) this.root.classList.add('tg-entered');
    };
    Gallery.prototype.showStatus = function (message, retry = false) {
        this.message.textContent = message; this.retry.hidden = !retry; this.status.hidden = false;
        this.hero.removeAttribute('aria-label');
        this.heroCopy.hidden = this.heroNav.hidden = true; this.meter.hidden = true;
    };

    // ---- the folders -----------------------------------------------------------
    Gallery.prototype.renderFolders = function () {
        const base = artBase(this.options);
        this.libraryList.replaceChildren(...this.libraries.map((library, index) => {
            const node = element('button', 'tg-library'); node.type = 'button'; node.dataset.libraryId = library.Id;
            const art = node.dataset.art = artKey(library);
            node.draggable = true;
            const name = folderName(library, index);
            const image = element('img', 'tg-library-art'); image.alt = ''; image.draggable = false;
            image.dataset.default = base + '/' + art + '.png'; image.src = image.dataset.default;
            const label = element('span', 'tg-library-label');
            label.append(element('span', 'tg-library-name', name)); label.insertAdjacentHTML('beforeend', icon('next', 17));
            node.append(image, label);
            node.setAttribute('aria-label', name + '，' + (library.kind === 'favorites' ? '查看收藏' : '进入媒体库'));
            return node;
        }));
        this.fitFolders();
        this.markFolders();
        this.paintBanners();
    };
    // As many banners a row as fit at 220 px or more, in rows of even length.
    Gallery.prototype.fitFolders = function () {
        const count = Math.max(1, this.libraries.length), width = this.libraryList.clientWidth;
        const gap = parseFloat(getComputedStyle(this.libraryList).columnGap) || 0;
        const most = width ? Math.max(1, Math.floor((width + gap) / (220 + gap))) : count;
        const columns = Math.ceil(count / Math.ceil(count / Math.min(most, count)));
        if (this.libraryList.style.getPropertyValue('--visible') !== String(columns)) this.libraryList.style.setProperty('--visible', String(columns));
    };
    Gallery.prototype.markFolders = function () {
        const id = this.rows.recent.library?.Id;
        for (const node of this.libraryList.children) {
            const on = node.dataset.libraryId === id;
            node.classList.toggle('is-selected', on);
            node.setAttribute('aria-current', on && this.source === 'recent' ? 'true' : 'false');
        }
    };
    Gallery.prototype.settleFolder = function (id) {
        clearTimeout(this.folderSettle);
        this.folderSettle = setTimeout(() => this.preview(id), settleMs);
    };
    // Shows a folder's works in the lower row and its first work above.
    Gallery.prototype.preview = async function (id, refresh = false) {
        if (!this.valid()) return;
        const library = this.folder(id);
        if (!library) return;
        const row = this.rows.recent;
        if (!refresh && row.library?.Id === id && row.cards.length && !row.loading) {
            // Back before the row turned to the folder passed over.
            if (row.turning) this.stayRow(row);
            if (this.source !== 'recent') this.select(0, true, 0, 'recent');
            return;
        }
        const generation = this.generation, request = ++this.heroRequest;
        await this.loadRow('recent', library, refresh);
        if (!this.valid(generation) || row.library !== library || row.loading) return;
        row.list.scrollLeft = 0;
        if (row.cards.length || !this.cards.length) this.finishRows(request, 'recent');
    };
    Gallery.prototype.refreshPreferences = function (generation) {
        if (!this.valid(generation) || this.native) return;   // the model hears of them itself
        const Home = window.TigerestHomeData;
        if (Home.normalizeOrder(window.jmpInfo?.settings?.home?.displayOrder) !== this.order ||
            Home.summaryEntry().Id !== this.summary?.Id) {
            this.start().catch(error => console.warn('Unable to refresh home preferences', error));
            return;
        }
        if (!this.layoutRows) return; // start() will read the layout when the folders arrive.
        const rows = Home.arrange(this.candidates, Home.readLayout(Home.layoutKey(this.api)));
        if (rows.some(({library, visible}, i) =>
            library.Id !== this.layoutRows[i]?.library.Id || visible !== this.layoutRows[i].visible)) {
            this.applyLayout(rows, false);
        }
    };
    Gallery.prototype.moveFolder = function (moving, target) {
        const rows = (this.layoutRows || []).slice(), ids = rows.map(row => folderOf(row.library).Id);
        const from = ids.indexOf(moving), to = ids.indexOf(target);
        if (from < 0 || to < 0) return;
        rows.splice(to, 0, ...rows.splice(from, 1));
        this.applyLayout(rows, true);
    };
    Gallery.prototype.applyLayout = function (rows, save) {
        if (!this.valid() || !this.layoutRows) return;
        if (this.native) { this.model.applyLayout(rows, save); return; }
        const Home = window.TigerestHomeData;
        if (save) saveHomeSetting('libraryLayout', Home.writeLayout(Home.layoutKey(this.api), rows));
        this.layoutRows = rows;
        this.libraries = this.shownFolders();
        this.renderFolders();
        if (!this.folder(this.rows.recent.library?.Id)) {
            const first = this.firstFolder();
            if (first) this.preview(first.Id);
        }
    };

    // ---- banners ---------------------------------------------------------------
    Gallery.prototype.bannerKey = function (library) { return [this.api.serverId(), this.api.getCurrentUserId(), library.Id].join('|'); };
    Gallery.prototype.banner = function (key) {
        if (!this.banners.has(key)) this.banners.set(key, bannerStore.read(key).then(record => record ? {url: URL.createObjectURL(record.blob), blob: record.blob, x: record.x, y: record.y} : null));
        return this.banners.get(key);
    };
    Gallery.prototype.setBanner = function (key, entry) {
        const prior = this.banners.get(key);
        this.banners.set(key, Promise.resolve(entry));
        prior?.then(old => { if (old && old.url !== entry?.url) setTimeout(() => URL.revokeObjectURL(old.url), 1000); });
    };
    Gallery.prototype.paintBanner = function (image, entry, focus) {
        if (!image) return;
        const fallback = image.dataset.default;
        image.style.objectPosition = entry ? entry.x + '% ' + entry.y + '%' : focus || '';
        image.classList.toggle('is-custom', !!entry);
        const url = entry?.url || fallback;
        if (image.getAttribute('src') === url) return;
        // A picture this profile can no longer read falls back to the default.
        image.onerror = entry ? () => { image.onerror = null; image.style.objectPosition = focus || ''; image.classList.remove('is-custom'); image.src = fallback; } : null;
        image.src = url;
    };
    Gallery.prototype.paintBanners = function () {
        if (this.native) { this.model.bannersChanged(); return; }
        const generation = this.generation;
        for (const node of this.libraryList.children) {
            const library = this.folder(node.dataset.libraryId);
            if (!library || !this.api) continue;
            this.banner(this.bannerKey(library)).then(entry => { if (this.valid(generation) && node.isConnected) this.paintBanner(node.querySelector('img'), entry); });
        }
    };
    // Under the native home the page is hidden; its dialogs stand beside it.
    Gallery.prototype.dialogHome = function () { return this.native ? document.body : this.root; };
    // A dialog goes with its close event, or, when it is seen leaving (liveMotion.js), after it.
    const shut = dialog => window.TigerestMotion ? window.TigerestMotion.close(dialog, () => { if (dialog.tgClosed) dialog.remove(); }) : dialog.close();
    const gone = dialog => { if (dialog.classList.contains('tg-leaving')) dialog.tgClosed = true; else dialog.remove(); };
    Gallery.prototype.editBanner = async function (library, returnTo) {
        // A long press can arrive twice (the pointer timer and a shell's own
        // contextmenu): one editor at a time, decided before the first await.
        if (!library || !this.valid() || this.bannerOpening || this.dialogHome().querySelector('.tg-banner-editor:not(.tg-leaving)')) return;
        const generation = this.generation, key = this.bannerKey(library), art = artKey(library), name = library.Name || '媒体库';
        this.bannerOpening = true;
        let saved;
        try { saved = await this.banner(key); } finally { this.bannerOpening = false; }
        if (!this.valid(generation) || this.dialogHome().querySelector('.tg-banner-editor:not(.tg-leaving)')) return;
        let draft = saved && {...saved}, busy = false, saving = false, drag = null, revision = 0, kept = null;
        const created = [];
        const dialog = element('dialog', 'tg-home-dialog tg-banner-editor');
        dialog.setAttribute('aria-labelledby', 'tg-banner-title');
        dialog.innerHTML = `<div class="tg-dialog-head"><h2 id="tg-banner-title">更换横幅</h2><button type="button" class="tg-dialog-close" data-dismiss aria-label="关闭">${icon('close', 20)}</button></div>
            <div class="tg-dialog-body"><div class="tg-banner-art"><img alt="" draggable="false"><span class="tg-banner-label"><span></span>${icon('next', 16)}</span></div>
            <div class="tg-banner-pick"><input type="file" hidden accept="image/jpeg,image/png,image/webp"><button type="button" class="tg-dialog-button" data-pick>${icon('image', 18)}选择图片</button><small>JPG、PNG 或 WebP，最大 12 MB</small></div>
            <div class="tg-banner-framing" hidden><label for="tg-banner-focus"></label><input id="tg-banner-focus" type="range" min="0" max="100" step="1"><button type="button" class="tg-dialog-button" data-center>居中</button></div>
            <p class="tg-dialog-tip" role="status"></p></div>
            <div class="tg-dialog-actions"><button type="button" class="tg-dialog-button" data-restore>${icon('refresh', 16)}恢复默认</button><span></span><button type="button" class="tg-dialog-button" data-dismiss>取消</button><button type="button" class="tg-dialog-button is-primary" data-save>保存</button></div>`;
        const find = selector => dialog.querySelector(selector);
        const preview = find('.tg-banner-art'), image = find('.tg-banner-art img'), input = find('input[type=file]'), framing = find('.tg-banner-framing');
        const slider = find('#tg-banner-focus'), sliderLabel = find('.tg-banner-framing label'), tip = find('.tg-dialog-tip');
        const save = find('[data-save]'), reset = find('[data-restore]'), pick = find('[data-pick]');
        find('.tg-banner-label > span').textContent = name;
        find('#tg-banner-title').textContent = '更换「' + name + '」横幅';
        image.dataset.default = artBase(this.options) + '/' + art + '.png';
        const card = !this.native && Array.from(this.libraryList.children).find(node => node.dataset.libraryId === library.Id);
        if (this.native && this.cardRatio) preview.style.aspectRatio = String(this.cardRatio);
        else if (card?.offsetHeight) preview.style.aspectRatio = card.offsetWidth + ' / ' + card.offsetHeight;
        const stop = new AbortController();
        const position = () => {
            const ratio = image.naturalWidth / image.naturalHeight, box = preview.clientWidth / preview.clientHeight;
            framing.hidden = true; preview.classList.remove('is-movable');
            // A pending blob can still report the previous banner's dimensions.
            if (!draft || !image.complete || image.currentSrc !== draft.url || !ratio || !box) return null;
            const horizontal = ratio > box, axis = horizontal ? 'x' : 'y';
            const overflow = horizontal ? preview.clientHeight * ratio - preview.clientWidth : preview.clientWidth / ratio - preview.clientHeight;
            framing.hidden = !(overflow > 1); preview.classList.toggle('is-movable', !framing.hidden);
            if (!framing.hidden) { slider.value = String(draft[axis]); sliderLabel.textContent = horizontal ? '左右位置' : '上下位置'; }
            return {axis, overflow};
        };
        const render = (error = '') => {
            this.paintBanner(image, draft, ART_FOCUS[art]);
            position();
            reset.disabled = busy || !draft;
            pick.disabled = busy;
            slider.disabled = find('[data-center]').disabled = busy;
            dialog.querySelectorAll('[data-dismiss]').forEach(node => { node.disabled = saving; });
            save.disabled = busy || (draft?.blob === saved?.blob && draft?.x === saved?.x && draft?.y === saved?.y);
            tip.classList.toggle('is-error', !!error);
            tip.textContent = error || (busy ? '正在处理图片…' : draft ? '拖动图片或用滑块调整构图。图片只保存在这台设备上。'
                : '也可以把图片拖到上面。图片只保存在这台设备上，不会上传。');
        };
        const choose = async file => {
            if (!file || busy) return;
            const current = ++revision;
            busy = true; render();
            let error = '';
            try {
                const blob = await bannerImage(file);
                if (current === revision && dialog.open) { const url = URL.createObjectURL(blob); created.push(url); draft = {url, blob, x: 50, y: 50}; }
            } catch (failure) { error = failure?.message || '无法读取这张图片，请换一张重试。'; }
            if (current === revision && dialog.open) { busy = false; render(error); }
        };
        const close = () => { if (dialog.open && !saving) shut(dialog); };
        dialog.addEventListener('cancel', event => { event.preventDefault(); close(); });
        dialog.querySelectorAll('[data-dismiss]').forEach(node => node.addEventListener('click', close));
        dialog.addEventListener('keydown', event => event.stopPropagation());
        dialog.addEventListener('click', event => {
            if (event.target !== dialog) return;
            const box = dialog.getBoundingClientRect();
            if (event.clientX < box.left || event.clientX > box.right || event.clientY < box.top || event.clientY > box.bottom) close();
        });
        dialog.addEventListener('close', () => {
            stop.abort(); revision++;
            for (const url of created) if (url !== kept) URL.revokeObjectURL(url);
            gone(dialog);
            if (returnTo?.isConnected) returnTo.focus({preventScroll: true});
        });
        image.addEventListener('load', position);
        window.addEventListener('resize', position, {signal: stop.signal});
        input.addEventListener('change', () => { choose(input.files[0]); input.value = ''; });
        pick.addEventListener('click', () => input.click());
        dialog.addEventListener('dragover', event => { event.preventDefault(); preview.classList.add('is-over'); });
        dialog.addEventListener('dragleave', event => { if (!dialog.contains(event.relatedTarget)) preview.classList.remove('is-over'); });
        dialog.addEventListener('drop', event => { event.preventDefault(); preview.classList.remove('is-over'); choose(event.dataTransfer?.files?.[0]); });
        slider.addEventListener('input', () => { const value = Number(slider.value), place = position(); if (!busy && draft && place) { draft[place.axis] = value; render(); } });
        find('[data-center]').addEventListener('click', () => { if (draft) { draft.x = draft.y = 50; render(); } });
        preview.addEventListener('pointerdown', event => {
            const place = framing.hidden ? null : position();
            if (busy || !place || event.button !== 0 || !event.isPrimary) return;
            drag = {id: event.pointerId, axis: place.axis, overflow: place.overflow, start: place.axis === 'x' ? event.clientX : event.clientY, from: draft[place.axis]};
            preview.setPointerCapture(event.pointerId);
        });
        preview.addEventListener('pointermove', event => {
            if (busy || !draft || drag?.id !== event.pointerId) return;
            const now = drag.axis === 'x' ? event.clientX : event.clientY;
            draft[drag.axis] = Math.max(0, Math.min(100, Math.round(drag.from - 100 * (now - drag.start) / drag.overflow)));
            render();
        });
        preview.addEventListener('lostpointercapture', () => { drag = null; });
        reset.addEventListener('click', () => { draft = null; render(); });
        save.addEventListener('click', async () => {
            if (busy || !this.valid(generation)) return;
            const entry = draft ? {...draft} : null;
            saving = busy = true; drag = null; render();
            try {
                if (entry) await bannerStore.write(key, {format: 1, blob: entry.blob, x: entry.x, y: entry.y});
                else await bannerStore.remove(key);
            } catch (error) { saving = busy = false; render('无法保存到这台设备，原横幅已保留。'); return; }
            saving = false;
            if (!dialog.open) {
                // The page left during the transaction. Its preview URL is
                // released on close, so fetch the persisted blob next time.
                this.banners.get(key)?.then(old => { if (old) URL.revokeObjectURL(old.url); });
                this.banners.delete(key);
                return;
            }
            kept = entry?.url || null;
            this.setBanner(key, entry);
            if (this.valid(generation)) { this.paintBanners(); this.organizeRefresh?.(); }
            close();
        });
        this.dialogHome().append(dialog);
        dialog.showModal();
        render();
        window.TigerestMotion?.open(dialog);
    };

    // ---- 整理首页: which folders show, their order, their banners --------------
    Gallery.prototype.organize = function (returnTo) {
        if (!this.valid() || !this.layoutRows || this.dialogHome().querySelector('.tg-organize:not(.tg-leaving)')) return;
        const Home = window.TigerestHomeData, generation = this.generation;
        let rows = this.layoutRows.map(row => ({...row}));
        const dialog = element('dialog', 'tg-home-dialog tg-organize');
        dialog.setAttribute('aria-labelledby', 'tg-organize-title');
        dialog.innerHTML = `<div class="tg-dialog-head"><h2 id="tg-organize-title">整理首页</h2><button type="button" class="tg-dialog-close" data-dismiss aria-label="关闭">${icon('close', 20)}</button></div>
            <div class="tg-dialog-body"><p class="tg-dialog-hint">点图片更换横幅，用箭头调整顺序，取消勾选就在首页隐藏。只对当前服务器和账号生效。</p><ol class="tg-organize-list"></ol><p class="tg-dialog-tip" role="status"></p></div>
            <div class="tg-dialog-actions"><button type="button" class="tg-dialog-button" data-reset>恢复排列</button><span></span><button type="button" class="tg-dialog-button" data-dismiss>取消</button><button type="button" class="tg-dialog-button is-primary" data-done>完成</button></div>`;
        const list = dialog.querySelector('.tg-organize-list'), tip = dialog.querySelector('.tg-dialog-tip');
        const base = artBase(this.options);
        const draw = focus => {
            list.replaceChildren(...rows.map((row, index) => {
                const library = folderOf(row.library), name = folderName(library, index);
                const item = element('li', 'tg-organize-row'); item.dataset.index = index; item.dataset.key = library.Id;
                const show = button('tg-organize-show', icon('check', 15), '在首页显示' + name); show.dataset.edit = 'show'; show.setAttribute('aria-pressed', String(row.visible));
                const banner = button('tg-organize-banner', '', '更换' + name + '横幅'); banner.dataset.edit = 'banner';
                const image = element('img'); image.alt = ''; image.draggable = false; image.dataset.default = base + '/' + artKey(library) + '.png'; image.src = image.dataset.default;
                image.style.objectPosition = ART_FOCUS[artKey(library)];
                banner.append(image); banner.insertAdjacentHTML('beforeend', icon('image', 14));
                this.banner(this.bannerKey(library)).then(entry => { if (image.isConnected) this.paintBanner(image, entry, ART_FOCUS[artKey(library)]); });
                const up = button('tg-organize-move', icon('down', 18), '上移' + name), down = button('tg-organize-move', icon('down', 18), '下移' + name);
                up.dataset.edit = 'up'; down.dataset.edit = 'down'; up.disabled = index === 0; down.disabled = index === rows.length - 1;
                item.append(show, banner, element('strong', '', name), up, down);
                return item;
            }));
            if (focus) {
                const target = list.children[focus.index]?.querySelector(`[data-edit="${focus.edit}"]`);
                (target && !target.disabled ? target : list.children[focus.index]?.querySelector('[data-edit="show"]'))?.focus();
            }
        };
        const flow = (change, moved) => window.TigerestMotion ? window.TigerestMotion.flow(list, row => row.dataset.key, change, {moved}) : change();
        this.organizeRefresh = () => draw();
        list.addEventListener('click', event => {
            const control = event.target.closest('[data-edit]');
            if (!control) return;
            const index = Number(control.closest('[data-index]').dataset.index), edit = control.dataset.edit;
            tip.textContent = '';
            if (edit === 'banner') { this.editBanner(folderOf(rows[index].library), control); return; }
            if (edit === 'show') {
                if (rows[index].visible && rows.filter(row => row.visible).length === 1) { tip.textContent = '首页至少保留一个媒体夹。'; return; }
                rows[index] = {...rows[index], visible: !rows[index].visible};
                draw({index, edit});
                return;
            }
            const to = index + (edit === 'up' ? -1 : 1);
            if (to < 0 || to >= rows.length) return;
            [rows[index], rows[to]] = [rows[to], rows[index]];
            flow(() => draw({index: to, edit}), folderOf(rows[to].library).Id);
        });
        const close = () => { if (dialog.open) shut(dialog); };
        dialog.addEventListener('cancel', event => { event.preventDefault(); close(); });
        dialog.querySelectorAll('[data-dismiss]').forEach(node => node.addEventListener('click', close));
        dialog.querySelector('[data-reset]').addEventListener('click', () => { rows = Home.arrange(this.candidates, null); tip.textContent = ''; flow(() => draw()); });
        dialog.querySelector('[data-done]').addEventListener('click', () => {
            if (this.valid(generation)) {
                const plain = Home.arrange(this.candidates, null);
                const unchanged = rows.every((row, index) => row.visible && row.library === plain[index]?.library);
                saveHomeSetting('libraryLayout', Home.writeLayout(Home.layoutKey(this.api), unchanged ? null : rows));
                this.applyLayout(rows, false);
            }
            close();
        });
        dialog.addEventListener('keydown', event => event.stopPropagation());
        dialog.addEventListener('close', () => {
            if (this.organizeRefresh) this.organizeRefresh = null;
            gone(dialog);
            if (returnTo?.isConnected) returnTo.focus({preventScroll: true});
        });
        this.dialogHome().append(dialog);
        draw();
        dialog.showModal();
        window.TigerestMotion?.open(dialog);
    };

    // ---- the rows ---------------------------------------------------------------
    Gallery.prototype.forget = function () { this.cache.clear(); this.counts.clear(); };
    const shelfKey = (kind, library) => kind + ' ' + library.Id;
    Gallery.prototype.loadRow = async function (kind, library, refresh = false) {
        const row = this.rows[kind], key = shelfKey(kind, library);
        row.abort?.abort(); row.abort = new AbortController(); row.turning = false;
        const generation = this.generation, signal = row.abort.signal, token = ++row.token;
        const current = () => this.valid(generation) && !signal.aborted && token === row.token;
        const known = refresh ? null : this.cache.get(key);
        if (known) {
            // Until its posters are ready the row stays as it is, and works.
            row.turning = true;
            const nodes = this.coverNodes(row, known);
            if (row.list.childElementCount) await this.postersReady(row, nodes, POSTER_MS);
            if (!current()) return false;
            row.turning = false;
            // The work above goes with its row, also where the new one has none.
            if (this.source === kind) { this.cards = []; this.index = 0; }
            this.turnRow(row, library, known);
            this.freshenRow(row, this.cache.get(key), signal, current);
            return true;
        }
        if (this.source === kind && this.cards.length) {
            // Retain just the backdrop for the crossfade. Old actions must
            // never resolve against the new library, even if the request fails.
            this.cards = []; this.index = 0; ++this.selection;
            clearTimeout(this.artworkSettle); clearTimeout(this.artworkStall);
            this.artworkStall = setTimeout(() => this.fadeOutArt(), STALL_MS);
        }
        // The words change once; a wait worth telling is told, also when one look follows another.
        if (this.source === kind && this.root.classList.contains('tg-ready')) {
            clearTimeout(row.slow);
            row.slow = setTimeout(() => { if (current() && row.loading && this.source === kind && !this.cards.length) this.showStatus('正在载入作品…'); }, 300);
        }
        row.library = library; row.cards = []; row.failed = false; row.loading = true;
        row.list.inert = true; row.empty.hidden = true; row.node.classList.add('is-loading');
        this.headRow(row);
        if (kind === 'recent') this.markFolders();
        this.markCovers();
        try {
            const cards = await (this.ahead?.key === key && !refresh ? this.ahead.cards : this.data.load(library, signal, this.order));
            if (!current()) return false;
            const shelf = {cards, at: Date.now()};
            this.cache.set(key, shelf);
            const nodes = this.coverNodes(row, shelf);
            if (row.list.childElementCount) await this.postersReady(row, nodes, POSTER_MS);
            if (!current()) return false;
            this.turnRow(row, library, shelf);
            this.countRow(cards, signal, generation);
            return true;
        } catch (error) {
            if (!current()) return false;
            row.list.replaceChildren(); this.syncRow(row);
            row.failed = true; row.empty.textContent = '作品加载失败。'; row.empty.hidden = false;
            return false;
        } finally {
            if (token === row.token) { row.loading = false; row.list.inert = false; row.node.classList.remove('is-loading'); clearTimeout(row.slow); }
        }
    };
    // The row stays with the folder it shows: what was being read for that one goes on.
    Gallery.prototype.stayRow = function (row) {
        row.abort.abort(); row.abort = new AbortController(); row.turning = false;
        const generation = this.generation, signal = row.abort.signal, token = ++row.token;
        this.freshenRow(row, this.cache.get(shelfKey(row.kind, row.library)), signal,
            () => this.valid(generation) && !signal.aborted && token === row.token);
    };
    Gallery.prototype.freshenRow = function (row, shelf, signal, current) {
        if (shelf && (Date.now() - shelf.at >= FRESH_MS || shelf.cards !== row.cards)) this.renewRow(row, shelf, signal, current);
        else this.countRow(row.cards, signal, this.generation);
    };
    Gallery.prototype.turnRow = function (row, library, shelf) {
        row.library = library; row.cards = shelf.cards; row.failed = row.loading = false;
        // A folder not known yet may have been on its way: it left the row dimmed and out of reach.
        row.list.inert = false; row.node.classList.remove('is-loading'); clearTimeout(row.slow);
        this.headRow(row);
        if (row.kind === 'recent') this.markFolders();
        this.renderCards(row, shelf);
        row.empty.hidden = !!shelf.cards.length;
        if (!shelf.cards.length) row.empty.textContent = emptyText(library);
    };
    Gallery.prototype.countRow = function (cards, signal, generation) {
        return this.data.loadWatchProgress(cards, signal, card => {
            if (card.watchState) this.counts.set(card.item.Id, card.watchState);
            if (this.valid(generation) && !signal.aborted) this.updateWatchState(card);
        }).catch(error => { if (error.name !== 'AbortError') console.warn('Tigerest Theater: unable to refresh home watch progress', error); });
    };
    // What the folder has by now, behind the works shown from before: only what
    // differs changes, and the work on show stays on show. It may have been read
    // already, with another folder looked at before the row could show it.
    Gallery.prototype.renewRow = async function (row, shelf, signal, current) {
        const generation = this.generation, library = row.library;
        try {
            if (Date.now() - shelf.at >= FRESH_MS) {
                const cards = await this.data.load(library, signal, this.order);
                if (!current()) return;
                shelf = {cards, at: Date.now(), nodes: shelf.nodes};
                this.cache.set(shelfKey(row.kind, library), shelf);
            }
            const cards = shelf.cards;
            await this.postersReady(row, this.coverNodes(row, shelf), POSTER_MS);
            // Not under a finger or a dragged card: it waits until they are gone, or another folder is looked at.
            while (current() && (this.touching || this.moving || row.list.classList.contains('tigerest-shelf-dragging')))
                await new Promise(resolve => setTimeout(resolve, 150));
            if (!current()) return;
            // Nobody chose anything here: a folder chosen and still on its way gets the big picture all the same.
            const request = this.heroRequest, shown = this.source === row.kind ? this.cards[this.index]?.item.Id : null;
            this.turnRow(row, library, shelf);
            if (shown) {
                const at = cards.findIndex(card => card.item.Id === shown);
                if (at >= 0) { this.cards = cards; this.index = at; this.markCovers(); this.fillHero(cards[at]); }
                else if (cards.length) { this.select(0, false, 0, row.kind); this.heroRequest = request; }
                else this.finishRows(request, 'keep');
            } else if (cards.length && !this.cards.length && !this.rows.keep.loading && !this.rows.recent.loading)
                this.finishRows(request, row.kind);   // nothing was on show
            this.countRow(cards, signal, generation);
        } catch (error) { /* The works from before stay; the next look asks again. */ }
    };
    // With a mouse a row turns as fast as the pointer passes over the folders,
    // so their works and first posters are read while the home rests: one folder
    // at a time, and none after a failure.
    Gallery.prototype.readAhead = async function (generation) {
        if (!hoverable()) return;
        const row = this.rows.recent;
        for (const library of this.libraries.slice()) {
            await new Promise(resolve => window.requestIdleCallback ? window.requestIdleCallback(resolve, {timeout: 1500}) : setTimeout(resolve, 50));
            if (!this.valid(generation)) return;
            const key = shelfKey('recent', library), known = this.cache.get(key);
            if (row.library?.Id === library.Id || (known && Date.now() - known.read < AHEAD_MS)) continue;
            try {
                const cards = this.data.load(library, this.abort.signal, this.order);
                this.ahead = {key, cards};
                const shelf = {cards: await cards, at: Date.now(), nodes: known?.nodes};
                shelf.read = shelf.at;
                if (!this.valid(generation)) return;
                if (this.cache.get(key) !== known) continue;   // looked at in the meantime
                this.cache.set(key, shelf);
                await this.postersReady(row, this.coverNodes(row, shelf));
            } catch (error) { return; } finally { if (this.ahead?.key === key) this.ahead = null; }
        }
    };
    Gallery.prototype.headRow = function (row) {
        const library = row.library, favorites = library?.kind === 'favorites', text = rowText(row.kind, library, this.order);
        row.label.textContent = text.title; row.sticker.dataset.art = text.sticker;
        row.more.hidden = !text.more; row.moreText.textContent = text.more || (row.kind === 'keep' ? '查看收藏' : '进入媒体库');
        row.list.setAttribute('aria-label', text.title);
        if (row.kind === 'keep') {
            row.node.dataset.showing = favorites ? 'favorites' : 'continue';
            row.switch.setAttribute('aria-label', '首页这一行显示：' + row.label.textContent + '，可切换');
            row.menu.querySelectorAll('[data-summary]').forEach(item => item.setAttribute('aria-checked', String(item.dataset.summary === (favorites ? 'favorites' : 'continue'))));
            return;
        }
        row.more.setAttribute('aria-label', (favorites ? '查看收藏' : '进入媒体库：' + (library?.Name || '')));
    };
    // As many covers as the row shows at once.
    Gallery.prototype.inView = function (row) {
        const first = row.list.firstElementChild, wide = first?.offsetWidth;
        return wide ? Math.ceil(row.list.clientWidth / wide) + 1 : 10;
    };
    // The covers of a shelf. A work it already had keeps its cover, so its poster is not drawn anew.
    Gallery.prototype.coverNodes = function (row, shelf) {
        if (shelf.nodes?.cards === shelf.cards) return shelf.nodes;
        const old = new Map((shelf.nodes || []).map(node => [node.dataset.itemId, node])), inView = this.inView(row);
        shelf.nodes = shelf.cards.map((card, index) => {
            const url = this.data.artwork(card.item, 'poster');
            let node = old.get(card.item.Id);
            if (!node || node.tgPoster !== url) {
                node = element('button', 'tg-cover'); node.type = 'button'; node.tgPoster = url;
                const poster = element('span', 'tg-cover-poster');
                if (url) {
                    const image = element('img'); image.alt = ''; image.draggable = false;
                    image.loading = index < inView ? 'eager' : 'lazy'; image.src = url; poster.append(image);
                }
                const label = element('span', 'tg-cover-label');
                label.append(element('span', 'tg-cover-name'), element('span', 'tg-watch-progress'));
                node.append(poster, label);
                node.dataset.itemId = card.item.Id; node.dataset.row = row.kind;
            }
            return node;
        });
        shelf.nodes.cards = shelf.cards;
        return shelf.nodes;
    };
    // Decoded, the posters in view are drawn together with their row instead of one by one after it.
    Gallery.prototype.postersReady = function (row, nodes, limit) {
        const images = nodes.slice(0, this.inView(row)).map(node => node.querySelector('.tg-cover-poster img')).filter(image => image?.decode);
        const all = Promise.all(images.map(image => { image.loading = 'eager'; return image.decode().catch(() => {}); }));
        return limit ? Promise.race([all, new Promise(resolve => setTimeout(resolve, limit))]) : all;
    };
    Gallery.prototype.renderCards = function (row, shelf) {
        const nodes = this.coverNodes(row, shelf), list = row.list;
        nodes.forEach((node, index) => {
            const card = shelf.cards[index];
            node.dataset.index = index;
            if (!counted(card)) card.lastCount = this.counts.get(card.item.Id);
            this.paintWatch(node, card);
        });
        if (list.childElementCount !== nodes.length || nodes.some((node, index) => node !== list.children[index])) {
            const focused = list.contains(document.activeElement) ? document.activeElement : null;
            list.replaceChildren(...nodes);
            if (focused?.isConnected) focused.focus({preventScroll: true});
        }
        this.markCovers();
        requestAnimationFrame(() => this.measureRow(row));
    };
    Gallery.prototype.paintWatch = function (node, card) {
        const poster = node.querySelector('.tg-cover-poster');
        poster.querySelector('.tg-watch-badge')?.remove(); poster.querySelector('.tg-resume-progress')?.remove();
        const text = coverText(card);
        node.querySelector('.tg-cover-name').textContent = text.name;
        if (text.badge) poster.append(element('span', 'tg-watch-badge', text.badge));
        else if (text.dot) poster.append(element('span', 'tg-watch-badge is-dot'));
        if (text.percent > 0) {
            const bar = element('span', 'tg-resume-progress'), fill = element('i');
            fill.style.width = text.percent + '%'; bar.append(fill); poster.append(bar);
        }
        node.querySelector('.tg-watch-progress').textContent = text.line || ' ';
        node.setAttribute('aria-label', text.label);
    };
    Gallery.prototype.updateWatchState = function (card) {
        for (const row of Object.values(this.rows)) {
            const index = row.cards.indexOf(card);
            if (index >= 0 && row.list.children[index]) this.paintWatch(row.list.children[index], card);
        }
        if (this.cards[this.index] === card) this.fillHero(card);
    };
    Gallery.prototype.markCovers = function () {
        for (const row of Object.values(this.rows)) {
            for (const node of row.list.children) {
                const on = row.kind === this.source && !!row.cards.length && Number(node.dataset.index) === this.index;
                node.classList.toggle('is-selected', on);
                node.setAttribute('aria-current', on ? 'true' : 'false');
            }
        }
    };
    Gallery.prototype.measureRow = function (row) {
        const poster = row.list.querySelector('.tg-cover-poster');
        if (poster) {
            const box = poster.getBoundingClientRect(), track = row.track.getBoundingClientRect();
            if (box.height) row.track.style.setProperty('--rail-middle', (box.top - track.top + box.height / 2) + 'px');
        }
        this.syncRow(row);
    };
    // Each arrow shows only while its row can move that way.
    Gallery.prototype.syncRow = function (row) {
        const list = row.list, limit = list.scrollWidth - list.clientWidth;
        const start = list.scrollLeft <= 1, end = list.scrollLeft >= limit - 1, focused = document.activeElement;
        // An arrow that goes away hands the keyboard to the cover at its end.
        if (((start && focused === row.prev) || (end && focused === row.next)) && focusVisible(focused))
            (start ? list.firstElementChild : list.lastElementChild)?.focus({preventScroll: true});
        row.prev.disabled = limit < 2 || start; row.next.disabled = limit < 2 || end;
        list.classList.toggle('tg-scrollable', limit > 1);
        const name = row.label.textContent;
        row.prev.setAttribute('aria-label', name + '，向左浏览'); row.next.setAttribute('aria-label', name + '，向右浏览');
    };
    Gallery.prototype.slideRow = function (row, direction) {
        const list = row.list, first = list.firstElementChild;
        if (!first) return;
        const pitch = first.getBoundingClientRect().width + (parseFloat(getComputedStyle(list).columnGap) || 0);
        const step = pitch * Math.max(1, Math.floor(list.clientWidth / pitch)), limit = list.scrollWidth - list.clientWidth;
        list.scrollTo({left: Math.max(0, Math.min(limit, list.scrollLeft + direction * step)), behavior: reduced() ? 'auto' : 'smooth'});
    };
    // Keeps the chosen cover in view by moving its row only, never the page.
    Gallery.prototype.follow = function (row, index) {
        const node = row.list.children[index];
        if (!node) return;
        const box = node.getBoundingClientRect(), frame = row.list.getBoundingClientRect();
        const shift = box.left < frame.left ? box.left - frame.left - 4 : box.right > frame.right ? box.right - frame.right + 4 : 0;
        if (shift) row.list.scrollBy({left: shift, behavior: reduced() ? 'auto' : 'smooth'});
    };
    Gallery.prototype.openMenu = function () {
        const row = this.rows.keep;
        row.menu.hidden = false; row.switch.setAttribute('aria-expanded', 'true');
        (row.menu.querySelector('[aria-checked=true]') || row.menu.firstElementChild)?.focus();
    };
    Gallery.prototype.closeMenu = function (refocus) {
        const row = this.rows.keep;
        if (row.menu.hidden) return;
        row.menu.hidden = true; row.switch.setAttribute('aria-expanded', 'false');
        if (refocus) row.switch.focus({preventScroll: true});
    };
    // The summary row: what was watched in part, or the favorites (home.summaryEntry).
    Gallery.prototype.useSummary = function (value) {
        if (!this.valid() || !this.layoutRows) return;
        const Home = window.TigerestHomeData, next = Home.summaryEntry(value);
        if (next.Id === this.summary?.Id) return;   // the row may still be turning to it
        saveHomeSetting('summaryEntry', next.kind === 'favorites' ? 'favorites' : 'continue');
        this.summary = next;
        this.candidates = this.candidates.map(library => everywhere(library) ? next : library);
        this.layoutRows = (this.layoutRows || []).map(row => everywhere(row.library) ? {...row, library: next} : row);
        const generation = this.generation, request = this.source === 'keep' ? ++this.heroRequest : this.heroRequest;
        this.loadRow('keep', next).then(() => {
            if (!this.valid(generation) || this.rows.keep.library !== next) return;
            this.rows.keep.list.scrollLeft = 0;
            if (this.source === 'keep' || !this.cards.length) this.finishRows(request, 'keep');
        });
    };

    // ---- the big picture ----------------------------------------------------------
    Gallery.prototype.choose = function (node, settle) {
        const kind = node.dataset.row, index = Number(node.dataset.index);
        clearTimeout(this.folderSettle);
        if (kind === this.source && index === this.index && this.cards.length) { ++this.heroRequest; return; }
        this.select(index, false, settle, kind);
    };
    Gallery.prototype.advance = function (delta) {
        const count = this.cards?.length || 0;
        if (count < 2 || !this.valid()) return;
        this.select((this.index + delta + count) % count, true, 0, this.source);
        // A picture turned by hand stays its full time.
        if (this.timer) this.rotate(this.generation);
    };
    Gallery.prototype.rotate = function (generation) {
        if (this.timer) clearInterval(this.timer);
        this.timer = setInterval(() => this.tick(generation), ROTATE_MS);
    };
    // settle delays the artwork (never the text or the marks) until the
    // selection has rested that long; a later selection within it takes over.
    Gallery.prototype.select = function (index, scroll, settle = 0, source = this.source) {
        const row = this.rows[source], card = row?.cards[index];
        if (!card || !this.valid()) return;
        ++this.heroRequest;
        this.source = source; this.cards = row.cards; this.index = index;
        const selection = ++this.selection;
        this.root.dataset.source = source;
        this.status.hidden = true; this.heroCopy.hidden = this.heroNav.hidden = false;
        this.markCovers(); this.markFolders();
        this.fillHero(card);
        if (scroll) this.follow(row, index);
        this.root.classList.add('tg-ready');
        this.loadArt(card, selection, settle);
    };
    Gallery.prototype.fillHero = function (card) {
        const count = this.cards.length, text = heroText(card, {keep: this.source === 'keep', library: this.rows[this.source].library, index: this.index,
            playable: !!(card.resumeItem && typeof this.options.playback?.play === 'function')});
        this.heroNav.hidden = count < 2;
        this.mark.style.width = 100 / count + '%'; this.mark.style.left = 100 * this.index / count + '%';
        this.counter.textContent = pad2(this.index + 1) + ' / ' + pad2(count);
        this.kicker.textContent = text.kicker; this.title.textContent = text.title; this.subtitle.textContent = text.subtitle;
        this.overview.textContent = text.overview; this.overview.hidden = !text.overview;
        for (const [node, action] of [[this.primary, text.primary], [this.secondary, text.secondary], [this.tertiary, text.tertiary]]) {
            node.hidden = !action;
            if (!action) continue;
            node.dataset.hero = action.act; node.replaceChildren();
            if (action.icon) node.insertAdjacentHTML('beforeend', icon(action.icon, 16));
            node.append(action.text);
        }
        this.meter.hidden = !(text.meter.percent > 0);
        this.meterFill.style.width = text.meter.percent + '%'; this.meterText.textContent = text.meter.text;
        this.hero.setAttribute('aria-label', text.label);
    };
    Gallery.prototype.loadArt = function (card, selection, settle) {
        clearTimeout(this.artworkStall); clearTimeout(this.artworkSettle);
        // A decoded layer can still be waiting for the previous fade to end.
        // Invalidate it now, before the new hover's settling delay.
        this.art.cancelPending();
        const url = this.data.artwork(card.item, 'hero');
        this.ambient(url ? this.data.artwork(card.item, 'ambient') : '', selection);
        if (!url) { this.fadeOutArt(); return; }
        const shown = this.heroImages.lastElementChild;
        if (shown && !shown.classList.contains('tg-leaving') && shown.getAttribute('src') === url) return;
        const current = () => this.valid() && selection === this.selection;
        const load = () => {
            if (!current()) return;
            const image = element('img', 'tg-poster-image tg-pending'); image.alt = ''; image.draggable = false; image.decoding = 'async';
            if (!hasBackdrop(card.item)) image.classList.add('is-poster');
            this.art.queue(image);
            // Decoded off the main thread before it shows, so its first frame
            // is not a decode; a newer selection meanwhile keeps it hidden.
            image.onload = () => {
                const ready = () => { if (current()) { clearTimeout(this.artworkStall); this.art.loaded(image); } };
                image.decode ? image.decode().then(ready, ready) : ready();
            };
            image.onerror = () => { image.remove(); if (current()) { clearTimeout(this.artworkStall); this.art.reset(); this.fadeOutArt(); } };
            this.artworkStall = setTimeout(() => { if (current() && this.art.loading(image)) this.fadeOutArt(); }, STALL_MS);
            image.src = url;
        };
        if (settle) this.artworkSettle = setTimeout(load, settle); else load();
    };
    // The page's background shows the picture too, far out of focus: once it
    // has stayed a moment, so passing over covers does not keep it moving.
    // With less motion asked for, it keeps the first picture while the artwork turns.
    Gallery.prototype.ambient = function (url, selection) {
        clearTimeout(this.ambientSettle);
        if (this.root.getAttribute('data-tigerest-ambient-art') === url) return;
        if (reduced() && this.root.hasAttribute('data-tigerest-ambient-art')) return;
        this.ambientSettle = setTimeout(() => {
            if (!this.valid() || selection !== this.selection) return;
            this.root.setAttribute('data-tigerest-ambient-art', url);
        }, 900);
    };
    // The artwork on show fades out, leaving the panel's own colour.
    Gallery.prototype.fadeOutArt = function () {
        for (const node of this.heroImages.querySelectorAll('.is-visible:not(.tg-leaving)')) {
            if (node === this.art.fading) this.art.fading = null;
            node.classList.add('tg-leaving');
            if (reduced() || !node.animate) { node.remove(); continue; }
            node.animate([{opacity: 1}, {opacity: 0}], {duration: FADE_MS, easing: FADE_EASE, fill: 'forwards'}).finished.then(() => node.remove(), () => node.remove());
        }
    };
    Gallery.prototype.clearArtwork = function () {
        clearTimeout(this.artworkStall); clearTimeout(this.artworkSettle);
        this.art.reset(); this.heroImages.replaceChildren();
    };
    Gallery.prototype.clear = function () {
        ++this.selection; this.root.classList.remove('tg-ready');
        this.cards = []; this.index = 0; this.source = 'keep'; this.root.dataset.source = 'keep';
        this.title.textContent = this.subtitle.textContent = this.overview.textContent = this.kicker.textContent = this.counter.textContent = '';
        this.overview.hidden = true;
        this.clearArtwork();
    };
    // Every 6.5 s the next work of the row on show, unless the viewer is
    // pointing at the picture or a row, using the keyboard, dragging, in a
    // dialog, or prefers reduced motion; never while the window is hidden.
    Gallery.prototype.paused = function () {
        if (this.touching || this.moving || this.rows.recent.loading) return true;
        if (this.root.querySelector('.tigerest-shelf-dragging') || !this.rows.keep.menu.hidden) return true;
        if (hoverable() && (this.hero.matches(':hover') || this.rail.matches(':hover'))) return true;
        const focused = document.activeElement;
        if (focused && focused !== document.body && this.root.contains(focused) && focusVisible(focused)) return true;
        for (const dialog of document.querySelectorAll('dialog[open], [aria-modal="true"]')) if (dialog.getClientRects().length) return true;
        return false;
    };
    Gallery.prototype.tick = function (generation) {
        if (!this.valid(generation)) { this.stop(); return; }
        if (document.hidden || !this.cards || this.cards.length < 2 || reduced() || this.paused()) return;
        this.select((this.index + 1) % this.cards.length, true);
    };

    // ---- today's broadcasts --------------------------------------------------------
    // The panel keeps its place while a library of shows can fill it, and
    // goes once that library has nothing on today.
    Gallery.prototype.prepareToday = function () {
        const available = !!(window.TigerestAnimeIndex?.instance?.enabled?.() && this.scheduleLibrary());
        for (const link of this.root.querySelectorAll('[data-go="schedule"]')) link.hidden = !(available && window.TigerestAnimeWall?.showSchedule);
        this.todayEntries = []; this.todaySaid = ''; this.todayLibrary = available ? this.scheduleLibrary() : null;
        this.todayDate.textContent = '';
        this.todayList.replaceChildren(...(available ? [element('p', 'tg-today-note', '正在读取今日放送…')] : []));
        this.today.hidden = !available; this.root.classList.toggle('tg-no-today', !available);
    };
    Gallery.prototype.loadToday = function (generation) {
        const A = window.TigerestAnimeIndex, store = A?.instance, library = this.scheduleLibrary();
        if (!this.valid(generation)) return;
        if (!A || !store?.enabled?.() || !library) { this.showToday(null); return; }
        let shelf = null;
        try { shelf = store.open({id: library.Id, name: library.Name || '', type: 'tvshows'}); } catch (error) { shelf = null; }
        if (!shelf) { this.showToday(null); return; }
        let timer = 0;
        const draw = async () => {
            const index = shelf.index;
            if (!this.valid(generation)) return;
            if (!index) {
                if (shelf.failed || shelf.error) this.showToday(null);
                return;
            }
            const now = () => this.valid(generation) && shelf.index === index;
            const dayOf = answer => { try { return A.schedule({...index, clock: A.clockAt(store.now(), store.local)}, answer, {}).week.find(day => day.today); } catch (error) { return null; } };
            let answer = null, slow = 0;
            // A backend that does not answer: what it said before stands meanwhile, as in homeModel.js.
            if (index.enriched) {
                if (!this.todayEntries?.length) slow = setTimeout(() => { const kept = now() && store.keptSchedule?.(), day = kept && dayOf(kept); if (day?.items.length) this.showToday({library, day}); }, 2000);
                try { answer = await store.schedule(); } catch (error) { answer = null; } finally { clearTimeout(slow); }
            }
            if (!now()) return;
            const day = dayOf(answer);
            if (answer && !day?.items.length && shelf.learning) { shelf.learning.then(() => { if (now()) draw(); }); return; }
            this.showToday({library, day, quiet: !!answer && A.keepsUp(index)});
        };
        const off = shelf.on(() => { clearTimeout(timer); timer = setTimeout(draw, 250); });
        // The day turns, and what was to come today has been broadcast.
        const minutes = setInterval(draw, 60e3);
        this.todayLeave = () => { off?.(); clearTimeout(timer); clearInterval(minutes); };
        draw();
    };
    Gallery.prototype.showToday = function (today) {
        const items = today?.day?.items || [], before = this.todayEntries || [], held = before[this.todayList.contains(document.activeElement) ? document.activeElement.dataset?.entry : -1];
        this.todayEntries = items; this.todayLibrary = today?.library || this.todayLibrary;
        // Nothing today in a library that new episodes come to: the panel stays and says so.
        const quiet = !items.length && !!today?.day && today.quiet === true, shown = items.length > 0 || quiet;
        this.today.hidden = !shown; this.root.classList.toggle('tg-no-today', !shown);
        this.todayBody.classList.toggle('is-more', items.length > 4); this.todayBody.classList.toggle('is-off', quiet);
        if (!items.length) {
            if (quiet && this.todaySaid !== NOTHING_TODAY) this.todayList.replaceChildren(drawing('tg-today-off'), element('p', 'tg-today-note', NOTHING_TODAY));
            else if (!quiet) this.todayList.replaceChildren();
            this.todaySaid = quiet ? NOTHING_TODAY : ''; if (quiet) this.todayDate.textContent = dayText(today.day);
            this.syncToday(); return;
        }
        const top = this.todayDate.textContent === dayText(today.day) ? this.todayList.scrollTop : 0;
        this.todayDate.textContent = dayText(today.day);
        const pictures = items.map(entry => {
            try { return entry.poster && this.api ? this.api.getImageUrl(entry.poster.id, {type: 'Primary', maxWidth: 120, tag: entry.poster.tag, quality: 90}) : ''; } catch (error) { return ''; }
        });
        // Looked at every minute: what says the same stays, with its focus and its place.
        const said = JSON.stringify([items.map(broadcastText), pictures]);
        if (said === this.todaySaid) return;
        this.todaySaid = said;
        this.todayList.replaceChildren(...items.map((entry, index) => {
            const node = button('tg-broadcast'), said = broadcastText(entry); node.dataset.entry = index;
            const time = element('time', '', said.time); if (said.tip) time.title = said.tip;
            const art = element('span', 'tg-broadcast-art');
            if (pictures[index]) {
                const image = element('img'); image.alt = ''; image.loading = 'lazy'; image.draggable = false;
                image.src = pictures[index]; art.append(image);
            }
            const text = element('span', 'tg-broadcast-text'), small = element('small');
            if (said.number) small.append(said.number + '　');
            small.append(element('span', {new: 'is-new', in: 'is-in', wait: 'is-wait'}[said.tone] || '', said.state));
            text.append(element('strong', '', said.title), small);
            node.append(time, art, text); node.insertAdjacentHTML('beforeend', icon('next', 16));
            node.setAttribute('aria-label', said.label);
            return node;
        }));
        const at = held ? items.findIndex(entry => entry.title === held.title && entry.number === held.number) : -1;
        if (at >= 0) this.todayList.children[at].focus({preventScroll: true});
        this.todayList.scrollTop = top;
        this.syncToday();
    };
    Gallery.prototype.syncToday = function () {
        const list = this.todayList, bar = this.todayBar, more = list.scrollHeight - list.clientHeight;
        bar.hidden = more < 2;
        if (bar.hidden) return;
        const room = bar.clientHeight, size = Math.max(24, room * list.clientHeight / list.scrollHeight), thumb = bar.firstChild;
        thumb.style.height = size + 'px'; thumb.style.top = Math.max(0, Math.min(1, list.scrollTop / more)) * (room - size) + 'px';
    };
    Gallery.prototype.openBroadcast = function (entry, node) {
        if (!entry?.card) { this.openSchedule(); return; }
        const card = {item: {Id: entry.card.id, Name: entry.card.name, Type: entry.card.kind === 'movie' ? 'Movie' : 'Series', IsFolder: entry.card.kind !== 'movie'}};
        this.open(card, node?.querySelector('img'), this.todayLibrary);
    };

    // ---- leaving the home ------------------------------------------------------------
    Gallery.prototype.coverOf = function (card) {
        for (const kind of [this.source, this.source === 'keep' ? 'recent' : 'keep']) {
            const row = this.rows[kind], index = row.cards.indexOf(card);
            if (index >= 0) return {row, node: row.list.children[index]};
        }
        return null;
    };
    // Where the poster of a work opened from the home flies back to.
    Gallery.prototype.pictureOf = function (id) {
        if (!this.rows) return null;
        for (const kind of ['keep', 'recent']) {
            const row = this.rows[kind], index = row.cards.findIndex(card => String(card.item.Id) === String(id));
            const picture = index >= 0 && row.list.children[index]?.querySelector('img');
            if (picture) return picture;
        }
        return null;
    };
    Gallery.prototype.open = function (card, source, library) {
        if (!card || !this.valid() || window.TigerestHomeMotion?.busy) return;
        const found = this.coverOf(card);
        source = source || found?.node?.querySelector('img');
        library = library || found?.row.library || this.rows[this.source].library;
        const navigate = () => this.options.router.showItem({...card.item, ServerId: this.api.serverId()}, this.api.serverId());
        const result = window.TigerestHomeMotion ? window.TigerestHomeMotion.openItem({gallery: this, card, library, source, navigate}) : navigate();
        return Promise.resolve(result).catch(error => console.warn('Tigerest Theater: unable to open home work', error));
    };
    Gallery.prototype.resume = function (card) {
        const item = card?.resumeItem, playback = this.options.playback;
        if (!item || typeof playback?.play !== 'function' || !this.valid()) return this.open(card);
        const ticks = Number(item.UserData?.PlaybackPositionTicks) || 0;
        return Promise.resolve(playback.play({ids: [item.Id], serverId: this.api.serverId(), fullscreen: true, ...(ticks > 0 ? {startPositionTicks: ticks} : {})}))
            .catch(error => { console.warn('Tigerest Theater: unable to resume from the home', String(error?.message || error)); this.open(card); });
    };
    // to: the tab of the bar that was pressed. The favorites and the week are
    // tabs wherever they are opened from; a folder's banner opens into it.
    Gallery.prototype.openLibrary = function (library, to = library?.kind === 'favorites' ? 'favorites' : undefined) {
        if (!library || library.kind === 'continue' || !this.valid() || window.TigerestHomeMotion?.busy) return;
        const navigate = () => library.kind === 'favorites' ? (this.options.openFavorites || (() => this.options.router.showFavorites()))()
            : this.options.router.showItem({...library, ServerId: this.api.serverId()}, this.api.serverId());
        const result = window.TigerestHomeMotion ? window.TigerestHomeMotion.openLibrary({gallery: this, library, navigate, to}) : navigate();
        return Promise.resolve(result).catch(error => console.warn('Tigerest Theater: unable to open home library', error));
    };
    // The week of the poster wall's schedule, fresh.
    Gallery.prototype.openSchedule = function () {
        const library = this.todayLibrary || this.scheduleLibrary(), wall = window.TigerestAnimeWall;
        if (!library || !this.valid() || window.TigerestHomeMotion?.busy) return;
        if (typeof wall?.showSchedule !== 'function') return this.openLibrary(library);
        const navigate = () => wall.showSchedule({...library, ServerId: this.api.serverId()});
        const result = window.TigerestHomeMotion ? window.TigerestHomeMotion.openLibrary({gallery: this, library, navigate, to: 'schedule'}) : navigate();
        return Promise.resolve(result).catch(error => console.warn('Tigerest Theater: unable to open the schedule', error));
    };
    Gallery.prototype.go = function (name) {
        if (name === 'home') { this.host.scrollTo?.({top: 0, behavior: reduced() ? 'auto' : 'smooth'}); return; }
        if (!this.valid()) return;
        if (name === 'library') {
            const folder = this.rows.recent.library;
            return this.openLibrary(folder && folder.kind !== 'favorites' ? folder : this.firstFolder(), 'library');
        }
        if (name === 'schedule') return this.openSchedule();
        if (name === 'favorites') return this.openLibrary(this.libraries.find(library => library.kind === 'favorites') || FAVORITES);
        if (name === 'search') return showSearch(this.options.router);
        if (name === 'settings') return window.tigerestOpenSettings();
    };
    Gallery.prototype.scrollToBeginning = function () {
        if (!this.rows) { this.model?.toTop(); return; }
        this.host.scrollTop = 0; this.libraryList.scrollLeft = 0;
        Object.values(this.rows).forEach(row => { row.list.scrollLeft = 0; });
    };
    Gallery.prototype.stop = function () {
        ++this.starting;
        if (!this.rows) { this.stopNative(); return; }
        if (live === this) live = null;
        this.touchPress = this.press = this.swipe = this.tappedFolder = null;
        this.touching = false; this.moving = null; this.suppressUntil = this.swipeUntil = 0;
        this.active = false; ++this.generation; this.abort?.abort();
        document.body.classList.remove('tg-home-active');
        this.animations.forEach(animation => animation.cancel()); this.animations = [];
        if (this.timer) clearInterval(this.timer); this.timer = null;
        for (const timer of [this.folderSettle, this.pressTimer, this.todayTimer, this.aheadTimer]) clearTimeout(timer);
        this.todayLeave?.(); this.todayLeave = null;
        this.closeMenu(); this.folderMenu.close(); this.everyFolder = null;
        for (const dialog of this.root.querySelectorAll('dialog')) { if (dialog.open) dialog.close(); dialog.remove(); }
        this.organizeRefresh = null;
        for (const row of Object.values(this.rows)) {
            clearTimeout(row.wheelTimer); row.list.style.scrollSnapType = '';
            row.abort?.abort(); row.token++; row.cards = []; row.library = null; row.failed = false; row.loading = false;
            row.turning = row.list.inert = false; clearTimeout(row.slow);
            row.list.replaceChildren(); row.empty.hidden = true; row.node.classList.remove('is-loading');
            this.headRow(row); this.syncRow(row);
        }
        // The works stay known for the way back, to be read again when they are
        // looked at; their pictures do not stay in memory. Where to go on is only
        // told once that is done: it may have been watched by then.
        for (const shelf of this.cache.values()) {
            shelf.at = 0; shelf.nodes = null;
            for (const card of shelf.cards) delete card.resumeItem;
        }
        this.ahead = null; this.clear();
        this.hero.removeAttribute('aria-label');
        this.candidates = []; this.layoutRows = null; this.todayLibrary = null;
        this.setLibraryControls(false);
        this.libraries = []; this.libraryList.replaceChildren();
        for (const link of this.root.querySelectorAll('[data-go="schedule"]')) link.hidden = true;
        this.todayList.replaceChildren(); this.todayDate.textContent = '';
        this.today.hidden = true; this.root.classList.add('tg-no-today'); this.todayEntries = [];
    };
    Gallery.prototype.destroy = function () {
        this.stop(); this.forget(); this.unbuild();
        for (const entry of this.banners.values()) entry.then(banner => { if (banner) URL.revokeObjectURL(banner.url); });
        this.banners.clear();
        this.host.classList.remove('tg-home-host');
    };
    // The words and rules the native home shares with this one.
    Gallery.shared = Object.freeze({nameDrawings, identity, who, everywhere, folderOf, folderName, artKey, artFocus, counted, hasBackdrop, coverText, heroText, rowText, emptyText,
        broadcastText, dayText, NOTHING_TODAY, bannerPicture, saveHomeSetting, searchable, showSearch, LINKS});
    window.TigerestHomeGallery = Gallery;
}());
