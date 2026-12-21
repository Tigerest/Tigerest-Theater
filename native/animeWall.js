// The poster wall and the weekly schedule: the client's own page for a
// library of shows or films. What it shows is computed by animeIndex.js; this
// script draws it, keeps what the user chose, and takes the place of Emby's
// library page wherever a library is opened.
(function () {
    'use strict';

    const PLUGIN = 'tigerest-anime-wall', PATH = '/plugins/' + PLUGIN + '/wall.html', TYPES = ['tvshows', 'movies'];
    const PREFS = 'tigerest-wall-prefs', SOFT = 'cubic-bezier(.2,.8,.2,1)';
    // How long the pointer stays on a card or a schedule entry before the info strip turns to it,
    // and how far it may drift meanwhile and still count as resting (the schedule's entries).
    const REST_MS = 280, REST_DRIFT = 8;
    // After a command of Emby's menu that the server goes on working at (a refresh of the metadata), the library is read once more.
    const MENU_AGAIN = 20e3;
    // The phone's layout (the same width as the style sheet's), where the top of the page goes away
    // with the wall (Tuck); and whether the scroller says when it has come to rest.
    const NARROW = '(max-width: 760px)', SCROLL_ENDS = 'onscrollend' in window;
    const esc = text => String(text ?? '').replace(/[&<>"']/g, char => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'}[char]));
    const pad = number => String(number).padStart(2, '0');
    const people = count => count >= 10000 ? (count / 10000).toFixed(1).replace(/[.]0$/, '') + ' 万' : String(count);
    const md = day => Number(day.slice(5, 7)) + '/' + Number(day.slice(8, 10));
    const still = () => Boolean(window.matchMedia?.('(prefers-reduced-motion: reduce)').matches);
    const A = () => window.TigerestAnimeIndex;

    // The page hides Emby's header, and with it the client's own buttons there. The client's
    // scripts fill and show these copies by their attribute: the message centre
    // (communityMessages.js), the client update (updatePlugin.js), the settings and the window
    // mode (nativeshell.js; the latter desktop only). One a platform lacks stays hidden.
    const HOST_ACTIONS = '<button type="button" class="tw-host" data-tigerest-messages hidden></button>'
        + '<button type="button" class="tw-host tw-host-icon" data-tigerest-update hidden></button>'
        + '<button type="button" class="tw-host tw-host-icon" data-tigerest-settings hidden></button>'
        + '<button type="button" class="tw-host" data-tigerest-window-mode hidden></button>';

    // Every rule is under .tgw, so nothing here reaches Emby's pages and Emby's
    // rules for bare elements lose to these.
    const css = `
    body.tigerest-wall-active .skinHeader, body.tigerest-wall-active .mainDrawer, body.tigerest-wall-active .appFooter, body.tigerest-wall-active .appfooter { display: none !important; }
    body.tigerest-wall-active #tigerest-update-button.tg-update-fallback { display: none !important; }
    .view.tigerest-wall-view { left: 0 !important; right: 0 !important; top: 0 !important; bottom: 0 !important; width: 100% !important; height: 100% !important; margin: 0 !important; padding: 0 !important; overflow: hidden !important; }
    .tgw { --bg: #0b0d12; --ink: #07090d; --panel: #11141b; --panel-2: #171a21; --panel-3: #1d2129;
        --glass: #ffffff0a; --glass-2: #ffffff14; --line: #ffffff12; --line-2: #ffffff22; --line-3: #ffffff3d;
        --text: #f6f8fc; --dim: #d1d6df; --mute: #a6aebd; --faint: #8b95a6;
        --gold: var(--tgs-accent, #FFB638); --gold-hi: var(--tgs-accent-hi, #FFD58C); --gold-deep: var(--tgs-accent-deep, #E0A031); --gold-line: var(--tgs-accent, #FFB638); --gold-soft: rgb(var(--tgs-accent-rgb, 255 182 56) / 0.13); --gold-ink: var(--tgs-accent-ink, #14161C);
        --red: #e03c4a; --coral: #ffb4a8; --green: #8fd6ad; --blue: #9cc2f5; --ease: cubic-bezier(.2, .8, .2, 1);
        position: absolute; inset: 0; z-index: 0; display: flex; flex-direction: column; overflow: hidden; isolation: isolate; color-scheme: dark; outline: 0;
        padding: var(--tgs-safe-top, 0px) var(--tgs-safe-right, 0px) var(--tgs-safe-bottom, 0px) var(--tgs-safe-left, 0px);
        background: var(--bg); color: var(--text); text-align: left; user-select: none; -webkit-user-select: none;
        font: 14px/1.45 "Segoe UI", "PingFang SC", "Microsoft YaHei UI", "Noto Sans CJK SC", system-ui, sans-serif; -webkit-font-smoothing: antialiased; }
    .tgw, .tgw *, .tgw *::before, .tgw *::after { box-sizing: border-box; }
    .tgw button, .tgw input, .tgw select { font: inherit; color: inherit; margin: 0; text-transform: none; letter-spacing: inherit; min-width: 0; }
    .tgw button, .tgw [role="link"] { cursor: pointer; -webkit-tap-highlight-color: transparent; }
    .tgw h3, .tgw p { margin: 0; font-size: inherit; font-weight: inherit; }
    .tgw b { font-weight: 600; }
    .tgw em, .tgw i { font-style: normal; }
    .tgw option { background: var(--panel-2); color: var(--text); }
    .tgw ::-webkit-scrollbar { width: 10px; height: 10px; }
    .tgw ::-webkit-scrollbar-thumb { background: #ffffff1a; border-radius: 5px; border: 3px solid transparent; background-clip: content-box; }
    .tgw ::-webkit-scrollbar-thumb:hover { background: #ffffff3d; background-clip: content-box; }
    .tgw ::-webkit-scrollbar-corner { background: transparent; }
    .tgw :focus-visible { outline: 2px solid var(--gold); outline-offset: 2px; }

    /* The poster that has the focus, far out of focus, behind the whole page.
       Each layer is a quarter of the window, blurred small and scaled up, so the
       blur costs a sixteenth of what it would at full size. */
    .tgw .tw-ambient { position: absolute; inset: 0; z-index: 0; overflow: hidden; pointer-events: none; background: var(--tgs-backdrop, none), var(--bg); }
    .tgw .tw-ambient i { position: absolute; left: -6%; top: -6%; width: 28%; height: 28%; transform: scale(4); transform-origin: 0 0;
        background: center / cover no-repeat; filter: blur(18px) saturate(1.5); opacity: 0; transition: opacity 1.1s ease; }
    .tgw .tw-ambient i.on { opacity: .62; }
    /* Over the theme colour's glow (webAppearance.js): dark enough to read the
       filters on the left, light enough to let the colour through. */
    .tgw .tw-ambient::after { content: ""; position: absolute; inset: 0;
        background: linear-gradient(90deg, #0b0d12c2, #0b0d1294 22%, #0b0d1259 60%, #0b0d1270),
            linear-gradient(0deg, #0b0d12b8, #0b0d1200 45%); }

    .tgw .tw { position: relative; z-index: 1; flex: 1; min-height: 0; display: flex; flex-direction: column; }
    .tgw .tw-loading { margin: auto; padding: 40px 24px; color: var(--mute); text-align: center; }
    .tgw .tw-loading button { margin-top: 14px; height: 34px; padding: 0 16px; border: 1px solid var(--line-2); border-radius: 6px; background: var(--glass); color: var(--dim); }
    .tgw .tw-loading button:hover { background: var(--glass-2); color: var(--text); }
    .tgw .tw-top { flex: none; display: flex; align-items: center; gap: 12px 20px; flex-wrap: wrap; padding: 16px 28px 14px; border-bottom: 1px solid var(--line); }
    .tgw .tw-back { flex: none; display: inline-flex; align-items: center; justify-content: center; width: 36px; height: 36px; padding: 0; border: 1px solid var(--line); border-radius: 50%; background: var(--glass); color: var(--dim); transition: background .18s, border-color .18s, color .18s, transform .18s var(--ease); }
    .tgw .tw-back:hover { background: var(--glass-2); border-color: var(--line-3); color: var(--text); transform: translateX(-2px); }
    .tgw .tw-brand { position: relative; display: flex; align-items: baseline; gap: 11px; min-width: 0; }
        .tgw .tw-brand small { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap; }
    .tgw .tw-brand b { font-size: 22px; font-weight: 750; letter-spacing: .025em; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tgw .tw-brand span { font-size: 12px; color: var(--mute); font-variant-numeric: tabular-nums; white-space: nowrap; }
    .tgw .tw-retry { margin-left: 6px; padding: 1px 9px; border: 1px solid var(--gold-line); border-radius: 999px; background: var(--gold-soft); color: var(--gold-hi); font: inherit; cursor: pointer; }
    .tgw .tw-retry:hover { background: var(--gold); color: var(--gold-ink); }
    .tgw .tw-search { flex: 1 1 260px; max-width: 540px; display: flex; align-items: center; gap: 9px; height: 40px; padding: 0 14px; background: var(--glass); border: 1px solid var(--line); border-radius: 8px; transition: background .2s, border-color .2s, box-shadow .2s; }
    .tgw .tw-search:hover { background: #ffffff10; border-color: var(--line-2); }
    .tgw .tw-search:focus-within { background: #ffffff14; border-color: var(--gold-line); box-shadow: 0 0 0 3px rgb(var(--tgs-accent-rgb, 255 182 56) / 0.12); }
    .tgw .tw-search svg { flex: none; opacity: .5; transition: opacity .2s, color .2s; }
    .tgw .tw-search:focus-within svg { opacity: 1; color: var(--gold); }
    .tgw .tw-search input { flex: 1; min-width: 0; height: 100%; padding: 0; border: 0; outline: 0; background: none; box-shadow: none; user-select: text; -webkit-user-select: text; }
    .tgw .tw-search input::placeholder { color: var(--mute); }
    .tgw .tw-search input::-webkit-search-cancel-button { filter: invert(1); opacity: .5; }
    .tgw .tw-search kbd { font: 11px/1 ui-monospace, Consolas, monospace; color: var(--mute); border: 1px solid var(--line-2); border-radius: 4px; padding: 3px 6px; }
    .tgw .tw-tools { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; margin-left: auto; }
    .tgw .tw-sort { height: 36px; padding: 0 30px 0 12px; background: var(--glass) url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='10' height='6'%3E%3Cpath d='M1 1l4 4 4-4' fill='none' stroke='%23c9c5bb' stroke-width='1.5'/%3E%3C/svg%3E") no-repeat right 11px center; border: 1px solid var(--line); border-radius: 6px; appearance: none; -webkit-appearance: none; color: var(--dim); transition: background-color .18s, border-color .18s, color .18s; }
    .tgw .tw-sort:hover { background-color: var(--glass-2); border-color: var(--line-2); color: var(--text); }
    .tgw .tw-seg { display: inline-flex; height: 36px; padding: 3px; gap: 2px; border: 1px solid var(--line); border-radius: 6px; background: var(--glass); }
    .tgw .tw-seg button { display: inline-flex; align-items: center; justify-content: center; width: 36px; border: 0; border-radius: 4px; background: none; padding: 0; color: var(--mute); transition: background .18s, color .18s; }
    .tgw .tw-seg button span { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap; }
    .tgw .tw-seg button:hover { color: var(--text); }
    .tgw .tw-seg button.on { background: #ffffff1f; color: var(--text); box-shadow: 0 2px 5px #0003; }
    .tgw .tw-seg button:focus-visible { outline: 2px solid var(--gold); outline-offset: 1px; }
    .tgw .tw-link { display: inline-flex; align-items: center; gap: 7px; height: 36px; padding: 0 15px; border: 1px solid rgb(var(--tgs-accent-rgb, 255 182 56) / 0.38); border-radius: 8px; background: rgb(var(--tgs-accent-rgb, 255 182 56) / 0.13); color: var(--gold); font-weight: 600; white-space: nowrap; transition: background .2s, color .2s, box-shadow .2s, transform .2s var(--ease), border-color .2s; }
        .tgw .tw-link:hover { background: linear-gradient(135deg, var(--tgs-accent-hi, #FFD58C), var(--gold-deep)); color: var(--gold-ink); border-color: transparent; box-shadow: 0 8px 24px rgb(var(--tgs-accent-rgb, 255 182 56) / 0.22); transform: translateY(-1px); }
        .tgw .tw-host { position: relative; display: inline-flex; align-items: center; justify-content: center; gap: 6px; height: 36px; min-width: 36px; padding: 0 12px; border: 1px solid var(--line); border-radius: 6px; background: var(--glass); color: var(--dim); font: inherit; white-space: nowrap; cursor: pointer; transition: background .2s, color .2s, border-color .2s; }
    .tgw .tw-host[hidden] { display: none; }
    .tgw .tw-host:hover { background: var(--glass-2); color: var(--text); border-color: var(--line-3); }
    .tgw .tw-host:focus-visible { outline: 2px solid var(--gold); outline-offset: 2px; }
    .tgw .tw-host:disabled { opacity: .5; cursor: default; }
    .tgw .tw-host.tw-host-icon { padding: 0; width: 36px; }
    .tgw .tw-host svg { flex: none; width: 18px; height: 18px; }
    .tgw .tw-host [data-update-dot] { position: absolute; top: 6px; right: 6px; width: 7px; height: 7px; border-radius: 50%; background: var(--red); box-shadow: 0 0 0 2px var(--bg); }
    .tgw .tw-host [data-update-dot][hidden] { display: none; }
    .tgw .tw-host[data-unread] { color: var(--gold); border-color: rgb(var(--tgs-accent-rgb, 255 182 56) / 0.5); }
    .tgw .tw-toggle { display: inline-flex; align-items: center; gap: 7px; height: 36px; padding: 0 14px; border: 1px solid var(--line); border-radius: 6px; background: var(--glass); color: var(--dim); white-space: nowrap; transition: background .18s, border-color .18s, color .18s, transform .18s var(--ease); }
    .tgw .tw-toggle:hover { background: var(--glass-2); border-color: var(--line-3); color: var(--text); transform: translateY(-1px); }
    .tgw .tw-toggle[data-toggle]::before { content: ""; width: 8px; height: 8px; border-radius: 50%; box-shadow: inset 0 0 0 1.5px var(--mute); transition: background .18s, box-shadow .18s; }
    .tgw .tw-toggle.on { border-color: rgb(var(--tgs-accent-rgb, 255 182 56) / 0.7); color: var(--gold); background: var(--gold-soft); }
    .tgw .tw-toggle.on[data-toggle]::before { background: var(--gold); box-shadow: 0 0 8px rgb(var(--tgs-accent-rgb, 255 182 56) / 0.7); }

    .tgw .tw-body { flex: 1; min-height: 0; display: flex; }
    .tgw .tw-rail { flex: none; width: 264px; overflow-y: auto; padding: 18px 14px 30px 28px; border-right: 1px solid var(--line); scrollbar-width: thin; scrollbar-color: #ffffff1a transparent; }
    .tgw .tw-all-filters, .tgw .tw-facet-title { display: flex; align-items: center; gap: 8px; border: 0; padding: 0; background: transparent; }
    .tgw .tw-all-filters { width: 100%; min-height: 38px; padding: 0 12px; margin-bottom: 16px; background: var(--glass-2); border-radius: 9px; font-weight: 600; }
    .tgw .tw-all-filters::after, .tgw .tw-facet-title::after { content: ''; width: 6px; height: 6px; transform: rotate(45deg); border: solid currentColor; border-width: 1.5px 1.5px 0 0; opacity: .6; }
    .tgw .tw-all-filters::after { margin-left: auto; }
    .tgw :is(.tw-all-filters, .tw-facet-title):hover { color: var(--gold); }
    .tgw .tw-filters { --side: 24px; position: fixed; inset: var(--tgs-safe-top,0px) var(--tgs-safe-right,0px) var(--tgs-safe-bottom,0px) var(--tgs-safe-left,0px);
        width: min(860px, 100vw - 32px - var(--tgs-safe-left,0px) - var(--tgs-safe-right,0px)); max-width: none;
        height: min(648px, 100vh - 40px - var(--tgs-safe-top,0px) - var(--tgs-safe-bottom,0px)); max-height: none;
        padding: 0; margin: auto; overflow: hidden; border: 1px solid var(--line-2); border-radius: 20px; background: #1b202a; color: var(--text); box-shadow: 0 20px 70px #0009; }
    .tgw .tw-filters[open] { display: flex; flex-direction: column; }
    .tgw .tw-filters:focus { outline: none; }
    .tgw .tw-filters::backdrop { background: #080c14ab; backdrop-filter: blur(6px); -webkit-backdrop-filter: blur(6px); }
    .tgw .tw-filters [hidden] { display: none !important; }
    .tgw .tw-filters button { display: inline-flex; justify-content: center; align-items: center; gap: 7px; flex: none; padding: 0 10px; height: 40px;
        border: 0; border-radius: 9px; color: var(--dim); background: transparent; font-size: 13px; font-weight: 550; white-space: nowrap; }
    .tgw .tw-filters button:hover:enabled { color: white; background: #ffffff14; }
    .tgw .tw-filters button:focus-visible { outline: 2px solid var(--gold); outline-offset: -2px; }
    .tgw .tw-filters button:disabled { color: var(--faint); cursor: default; }
    .tgw .tw-filters :is(header,footer) { flex: none; display: flex; align-items: center; justify-content: space-between; padding: 12px var(--side); }
    .tgw .tw-filters header { border-bottom: 1px solid var(--line); }
    .tgw .tw-filters header strong { font-size: 20px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .tgw .tw-filters [data-filter-close] { font-size: 24px; width: 40px; margin-right: -10px; }
    .tgw .tw-filters footer { border-top: 1px solid var(--line); }
    .tgw .tw-filters [data-filter-reset] { margin-left: -10px; }
    .tgw .tw-filters [data-filter-apply], .tgw .tw-filters [data-filter-apply]:enabled:hover { color: #14161c; background: var(--text); min-width: 134px; border-radius: 24px; font-size: 14px; font-weight: 700; }
    .tgw .tw-filter-body { display: flex; flex: 1; min-height: 0; }
    .tgw .tw-filter-body nav { flex: none; display: flex; flex-direction: column; width: 162px; padding: 12px; overflow: auto; background: #10141c66; gap: 2px; }
    .tgw .tw-filter-body nav button { width: 100%; justify-content: space-between; height: 36px; }
    .tgw .tw-filter-body nav button[aria-pressed=true] { color: var(--gold); background: var(--gold-soft); }
    .tgw .tw-filter-body section { flex: 1; display: flex; flex-direction: column; min-width: 0; min-height: 0; padding: 12px var(--side); }
    .tgw .tw-filter-body h3 { display: flex; align-items: center; gap: 8px; font-weight: 650; font-size: 16px; }
    .tgw .tw-filter-body small { font-size: 12px; color: var(--mute); font-weight: 400; }
    .tgw .tw-filter-body [data-filter-clear] { margin: 0 -10px 0 auto; }
    .tgw .tw-filter-body input { flex: none; border: 1px solid transparent; border-radius: 10px; padding: 0 12px; height: 40px; width: 100%;
        margin: 6px 0 14px; outline: 0; background: var(--glass-2); user-select: text; -webkit-user-select: text; }
    .tgw .tw-filter-body input:focus { border-color: var(--gold); }
    .tgw .tw-filter-options { display: grid; align-content: start; grid-template-columns: repeat(4,minmax(0,1fr)); gap: 7px; overflow-y: auto; overscroll-behavior: contain; }
    .tgw .tw-filter-options button { background: #ffffff0a; justify-content: start; }
    .tgw .tw-filter-options button[aria-pressed=true] { background: var(--gold-soft); color: var(--gold); }
    .tgw .tw-filter-options button[aria-pressed=true]::before { content: '✓'; }
    .tgw .tw-filter-options span { overflow: hidden; text-overflow: ellipsis; }
    .tgw .tw-filter-options em { margin-left: auto; font-size: 12px; color: var(--mute); }
    .tgw .tw-filter-options p { grid-column: 1 / -1; margin-top: 28px; text-align: center; color: var(--mute); }
    .tgw .tw-filter-pages { display: flex; justify-content: center; align-items: center; margin-top: auto; padding-top: 6px; gap: 14px; color: var(--mute); font-size: 12px; }
    @media (max-width: 760px) {
        .tgw .tw-filters { --side: 14px; height: min(666px, 100vh - 24px - var(--tgs-safe-top,0px) - var(--tgs-safe-bottom,0px)); }
        .tgw .tw-filter-body { flex-direction: column; }
        .tgw .tw-filter-body nav { flex-direction: row; width: 100%; padding: 8px; scrollbar-width: none; }
        .tgw .tw-filter-body nav button { width: auto; height: 40px; }
        .tgw .tw-filter-options { grid-template-columns: repeat(2,minmax(0,1fr)); }
        .tgw .tw-filter-options button, .tgw .tw-filters [data-filter-apply] { height: 44px; }
        .tgw .tw-filter-body input { font-size: 16px; }
        .tgw .tw-filter-body section { padding-block: 4px 12px; }
    }
    @media (max-height: 500px) {
        .tgw .tw-filters { --side: 12px; height: calc(100vh - 16px - var(--tgs-safe-top,0px) - var(--tgs-safe-bottom,0px)); }
        .tgw .tw-filters :is(header,footer), .tgw .tw-filter-body section { padding-block: 3px; }
        .tgw .tw-filter-body { flex-direction: row; }
        .tgw .tw-filter-body nav { flex-direction: column; width: 120px; padding: 6px; }
        .tgw .tw-filter-body input { margin: 0 0 6px; }
        .tgw .tw-filter-options { grid-template-columns: repeat(auto-fit, minmax(min(125px,100%),1fr)); }
    }
    .tgw .tw-facet { margin-bottom: 20px; }
    .tgw .tw-facet h3 { display: flex; align-items: baseline; gap: 8px; margin: 0 0 8px; font-size: 13px; font-weight: 650; letter-spacing: .02em; color: var(--text); }
    .tgw .tw-facet h3 small { font-size: 10px; font-weight: 400; letter-spacing: 0; color: var(--faint); }
    .tgw .tw-clear { margin-left: auto; border: 0; background: none; padding: 0; font-size: 11px; letter-spacing: 0; color: var(--gold); opacity: .8; transition: opacity .15s; }
    .tgw .tw-clear:hover { opacity: 1; text-decoration: underline; }
    .tgw .tw-mode { display: flex; width: max-content; max-width: 100%; gap: 2px; margin: -2px 0 8px; padding: 2px; border-radius: 9px; background: var(--glass-2); }
    .tgw .tw-mode button { flex: none; border: 0; border-radius: 7px; padding: 3px 9px; background: none; color: var(--mute); font-size: 11px; line-height: 16px; white-space: nowrap; transition: background .15s, color .15s; }
    .tgw .tw-mode button:hover { color: var(--text); }
    .tgw .tw-mode button[aria-pressed=true] { background: var(--gold-soft); color: var(--gold); font-weight: 600; }
    .tgw .tw-filter-mode .tw-mode { margin: 2px 0 4px; }
    .tgw .tw-filter-mode .tw-mode button { padding: 5px 12px; font-size: 13px; line-height: 18px; }
    .tgw .tw-opts { display: grid; grid-template-columns: repeat(var(--cols, 2), minmax(0, 1fr)); gap: 5px; }
    .tgw .tw-opt { display: flex; align-items: center; justify-content: space-between; gap: 6px; min-height: 32px; padding: 4px 10px; border: 0; border-radius: 6px; background: #ffffff09; box-shadow: inset 0 0 0 1px #ffffff0b; color: var(--dim); text-align: left; min-width: 0; transition: background .16s, color .16s, box-shadow .16s, transform .16s var(--ease); }
    .tgw .tw-opt span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .tgw .tw-opt i { font-size: 10px; color: var(--mute); }
    .tgw .tw-opt em { flex: none; font-size: 11px; color: var(--faint); font-variant-numeric: tabular-nums; transition: color .16s; }
    .tgw .tw-opt:hover { background: #ffffff17; box-shadow: inset 0 0 0 1px #ffffff2b; color: var(--text); }
    .tgw .tw-opt:hover em { color: var(--dim); }
    .tgw .tw-opt:active { transform: scale(.96); }
    .tgw .tw-opt.on { background: linear-gradient(180deg, rgb(var(--tgs-accent-rgb, 255 182 56) / 0.22), rgb(var(--tgs-accent-rgb, 255 182 56) / 0.12)); box-shadow: inset 0 0 0 1px rgb(var(--tgs-accent-rgb, 255 182 56) / 0.75); color: var(--gold-hi); }
    .tgw .tw-opt.on:hover { background: linear-gradient(180deg, rgb(var(--tgs-accent-rgb, 255 182 56) / 0.3), rgb(var(--tgs-accent-rgb, 255 182 56) / 0.17)); }
    .tgw .tw-opt.on em, .tgw .tw-opt.on i { color: var(--gold); }
    .tgw .tw-opt.zero { opacity: .34; }
    /* Plain choices read as a two-column list (v3); years, quarters and weekdays stay cells. */
    .tgw .tw-opts:not(.cells) { gap: 2px 10px; }
    .tgw .tw-opts:not(.cells) .tw-opt { min-height: 30px; padding: 4px 6px; background: none; box-shadow: none; }
    .tgw .tw-opts:not(.cells) .tw-opt:hover { background: #ffffff10; box-shadow: none; }
    .tgw .tw-opts:not(.cells) .tw-opt.on { background: rgb(var(--tgs-accent-rgb, 255 182 56) / 0.14); box-shadow: inset 2px 0 0 var(--gold); color: var(--gold-hi); }
    .tgw .tw-opts.cells .tw-opt { flex-direction: column; justify-content: center; gap: 0; padding: 5px 2px; text-align: center; }
    .tgw .tw-opts.cells .tw-opt em { font-size: 10px; line-height: 1.1; }
    .tgw .tw-opts.cells .tw-opt.wide { grid-column: span 2; }
    .tgw .tw-more { margin-top: 7px; border: 0; background: none; padding: 2px 0; font-size: 12px; color: var(--mute); transition: color .15s; }
    .tgw .tw-more:hover { color: var(--gold); }

    .tgw .tw-main { flex: 1; min-width: 0; display: flex; flex-direction: column; }
    .tgw .tw-presets { flex: none; display: flex; gap: 8px; padding: 14px 28px 2px; overflow-x: auto; scrollbar-width: none; }
    .tgw .tw-presets::-webkit-scrollbar { display: none; }
    .tgw .tw-preset { flex: none; display: inline-flex; align-items: center; gap: 8px; height: 36px; padding: 0 9px 0 16px; border: 1px solid var(--line); border-radius: 18px; background: var(--glass); color: var(--dim); white-space: nowrap; transition: background .18s, border-color .18s, color .18s, transform .18s var(--ease), box-shadow .18s; }
    .tgw .tw-preset.bare { padding-right: 16px; }
    .tgw .tw-preset em { min-width: 22px; padding: 1px 7px; border-radius: 10px; background: #ffffff12; font-size: 11px; color: var(--mute); text-align: center; font-variant-numeric: tabular-nums; transition: background .18s, color .18s; }
    .tgw .tw-preset:hover { background: var(--glass-2); border-color: var(--line-3); color: var(--text); transform: translateY(-1px); }
    .tgw .tw-preset:hover em { color: var(--dim); }
    .tgw .tw-preset:active { transform: scale(.97); }
    .tgw .tw-preset.on { border-color: transparent; background: linear-gradient(135deg, var(--tgs-accent-hi, #FFD58C), var(--gold-deep)); color: var(--gold-ink); font-weight: 650; box-shadow: 0 6px 22px rgb(var(--tgs-accent-rgb, 255 182 56) / 0.2); }
    .tgw .tw-preset.on em { background: #1d160829; color: #3d2d0a; }
    .tgw .tw-chips { flex: none; display: flex; align-items: center; gap: 6px; flex-wrap: wrap; min-height: 46px; max-height: min(18vh,114px); padding: 9px 28px; overflow-y: auto; overscroll-behavior: contain; }
    .tgw .tw-chip { display: inline-flex; align-items: center; gap: 6px; height: 28px; padding: 0 11px; border: 1px solid rgb(var(--tgs-accent-rgb, 255 182 56) / 0.65); border-radius: 14px; background: var(--gold-soft); color: var(--gold); font-size: 13px; transition: background .16s, border-color .16s, color .16s; }
    .tgw .tw-chip::after { content: "×"; opacity: .6; transition: opacity .16s; }
    .tgw .tw-chip:hover { background: rgb(var(--tgs-accent-rgb, 255 182 56) / 0.22); border-color: var(--gold); }
    .tgw .tw-chip:hover::after { opacity: 1; }
    .tgw .tw-chip.suggest { border-style: dashed; border-color: var(--line-2); background: none; color: var(--dim); }
    .tgw .tw-chip.suggest::after, .tgw .tw-chip[data-more]::after { content: none; }
    .tgw .tw-chip > span { min-width: 0; white-space: nowrap; text-overflow: ellipsis; overflow: hidden; }
    .tgw .tw-chip { max-width: 100%; }
    .tgw .tw-chip.suggest::before { content: "+"; color: var(--gold); }
    .tgw .tw-chip.suggest:hover { border-color: var(--gold-line); border-style: solid; background: var(--gold-soft); color: var(--gold); }
    .tgw .tw-count { margin-left: auto; font-size: 12px; color: var(--mute); font-variant-numeric: tabular-nums; white-space: nowrap; }
    .tgw .tw-reset { border: 0; background: none; font-size: 12px; color: var(--gold); padding: 0 4px; opacity: .8; }
    .tgw .tw-reset:hover { opacity: 1; text-decoration: underline; }
    .tgw .tw-filter-button { display: none; }

    .tgw .tw-listhead { flex: none; display: none; }
    /* The scrollbar's place is kept from the start: a bar that appears once the rows are in would narrow
       the wall, lay it out again and throw away the entrance the first rows were playing. */
    .tgw .tw-scroll { flex: 1; min-height: 0; overflow-y: scroll; overflow-x: hidden; position: relative; overscroll-behavior: contain; }
    .tgw .tw-canvas { position: relative; }
    .tgw .tw-row { position: absolute; left: 0; right: 0; display: flex; }
    /* A row drawn after a change of filter rises into place. The wall gives a row this
       class when it makes it, and never to one made for the entrance, whose cards come
       in one by one. It must not be switched by a class on the canvas: taking such a
       class away at the end of the entrance starts the rise on every row at once, and
       the whole wall dips to .3 and comes back (seen and measured in the demo). */
    .tgw .tw-row.rise { animation: tgw-rise .34s var(--ease); }
    @keyframes tgw-rise { from { opacity: .3; transform: translateY(7px); } }
    .tgw .tw-head { align-items: center; gap: 11px; }
    .tgw .tw-head::before { content: ""; flex: none; width: 3px; height: 16px; border-radius: 2px; background: var(--gold); }
    .tgw .tw-head b { font-size: 18px; font-weight: 750; letter-spacing: .02em; }
    .tgw .tw-head span { font-size: 11px; letter-spacing: .12em; color: var(--mute); font-variant-numeric: tabular-nums; }
    .tgw .tw-head::after { content: ""; flex: 1; height: 1px; background: linear-gradient(90deg, #ffffff26, #ffffff00); }
    .tgw .tw-empty { padding: 60px 24px; text-align: center; color: var(--mute); }

    /* Pointing lifts the poster and turns it like a card held in the hand: the
       side under the pointer comes forward, the light sits where the pointer is
       and the picture slides a little behind its badges. --px and --py are the
       pointer's place on the poster from -1 to 1; without them (keys, or less
       motion asked for) the poster only lifts. The card the info strip is about
       keeps a gold ring after the pointer has left. */
    .tgw .tw-card { position: relative; display: flex; flex-direction: column; min-width: 0; border-radius: 8px; outline: 0; }
    .tgw .tw-card:hover, .tgw .tw-card:focus-visible { z-index: 2; }
    .tgw .tw-row:has(.tw-card:hover), .tgw .tw-row:has(.tw-card:focus-visible) { z-index: 3; }
    .tgw .tw-poster { position: relative; display: block; overflow: hidden; border-radius: 8px; background: var(--panel-2); box-shadow: 0 0 0 1px #ffffff12, 0 4px 14px #0000004d; transition: transform .36s var(--ease), box-shadow .3s ease; }
    /* A poster fades in when it has loaded, over the dark frame that held its place. */
    .tgw .tw-poster img { width: 100%; height: 100%; object-fit: cover; display: block; opacity: 0; transition: transform .65s var(--ease), filter .35s ease, opacity .4s ease; }
    .tgw .tw-poster img.in { opacity: 1; }
    .tgw .tw-poster::after { content: ""; position: absolute; inset: 0; z-index: 4; background: radial-gradient(circle at calc(50% + var(--px, 0) * 50%) calc(50% + var(--py, -1.3) * 50%), #ffffff47, #ffffff14 30%, #ffffff00 62%); opacity: 0; transition: opacity .3s ease; pointer-events: none; }
    .tgw .tw-card:hover .tw-poster::after { opacity: 1; }
    .tgw .tw-card.focus .tw-poster { box-shadow: 0 0 0 2px var(--gold-line), 0 10px 28px #00000099, 0 0 26px rgb(var(--tgs-accent-deep-rgb, 224 160 49) / 0.17); }
    .tgw .tw-card:hover .tw-poster, .tgw .tw-card:focus-visible .tw-poster { transform: perspective(820px) translateY(-8px) scale(1.12) rotateX(calc(var(--py, 0) * 10deg)) rotateY(calc(var(--px, 0) * -10deg)); box-shadow: 0 0 0 1px #ffffff47, calc(var(--px, 0) * -16px) calc(26px - var(--py, 0) * 12px) 46px #000000c2; transition: transform .16s ease-out, box-shadow .3s ease; }
    .tgw .tw-card.focus:hover .tw-poster, .tgw .tw-card.focus:focus-visible .tw-poster { box-shadow: 0 0 0 2px var(--gold), calc(var(--px, 0) * -16px) calc(26px - var(--py, 0) * 12px) 46px #000000c2, 0 0 38px rgb(var(--tgs-accent-deep-rgb, 224 160 49) / 0.3); }
    .tgw .tw-card:hover .tw-poster img, .tgw .tw-card:focus-visible .tw-poster img { transform: scale(1.1) translate(calc(var(--px, 0) * -5px), calc(var(--py, 0) * -5px)); }
    .tgw .tw-score { position: absolute; z-index: 2; top: 7px; left: 7px; display: inline-flex; align-items: baseline; gap: 4px; padding: 2px 7px; border-radius: 5px; background: #0b0d12d1; box-shadow: inset 0 0 0 1px #ffffff17; color: var(--text); font-size: 12.5px; font-weight: 700; font-variant-numeric: tabular-nums; }
    .tgw .tw-score.top { color: var(--gold); box-shadow: inset 0 0 0 1px rgb(var(--tgs-accent-rgb, 255 182 56) / 0.4); }
    .tgw .tw-score.tmdb { color: var(--dim); font-weight: 600; }
    .tgw .tw-score i { font-size: 9px; font-weight: 400; letter-spacing: .06em; color: var(--mute); }
    .tgw .tw-unwatched { position: absolute; z-index: 2; top: 7px; right: 7px; min-width: 22px; height: 22px; padding: 0 7px; border-radius: 11px; background: #0b0d12d1; box-shadow: inset 0 0 0 1px #ffffff26; color: var(--text); font-size: 12px; font-weight: 700; line-height: 22px; text-align: center; font-variant-numeric: tabular-nums; }
    .tgw .tw-unwatched.new { background: var(--red); box-shadow: 0 0 0 2px #0b0d1299, 0 4px 12px #e03c4a66; color: #fff; }
    .tgw .tw-done { position: absolute; z-index: 2; top: 7px; right: 7px; width: 22px; height: 22px; border-radius: 50%; background: #0b0d12d1; box-shadow: inset 0 0 0 1px #8fd6ad59; color: var(--green); font-size: 12px; line-height: 22px; text-align: center; }
    .tgw .tw-ribbon { position: absolute; z-index: 2; left: 0; right: 0; bottom: 0; padding: 28px 8px 8px; background: linear-gradient(#07090d00, #07090dd1 58%, #07090df2); font-size: 12px; line-height: 1.4; color: var(--text); white-space: normal; text-wrap: balance; }
    .tgw .tw-ribbon span { display: inline-block; max-width: 100%; overflow-wrap: anywhere; }
    .tgw .tw-ribbon.airing { color: var(--gold); font-weight: 600; }
    .tgw .tw-ribbon.airing::before { content: ""; display: inline-block; width: 6px; height: 6px; margin: 0 6px 1px 1px; border-radius: 50%; background: currentColor; box-shadow: 0 0 8px currentColor; animation: tgw-live 2.4s ease-in-out infinite; }
    @keyframes tgw-live { 50% { opacity: .3; } }
    .tgw .tw-ribbon.gap { color: var(--coral); }
    .tgw .tw-ribbon.soon { color: var(--blue); }
    .tgw .tw-progress { position: absolute; z-index: 3; left: 0; right: 0; bottom: 0; height: 3px; background: #ffffff26; }
    .tgw .tw-progress i { display: block; height: 100%; border-radius: 0 2px 2px 0; background: linear-gradient(90deg, var(--gold-deep), var(--tgs-accent-hi, #FFD58C)); box-shadow: 0 0 8px rgb(var(--tgs-accent-rgb, 255 182 56) / 0.6); }
    .tgw .tw-title { margin-top: 9px; font-size: 13.5px; font-weight: 600; line-height: 1.32; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; transition: color .2s; }
    .tgw .tw-card:hover .tw-title, .tgw .tw-card.focus .tw-title, .tgw .tw-card:focus-visible .tw-title { color: var(--gold-hi); }
    .tgw .tw-meta { margin-top: 3px; font-size: 12px; color: #bcbab3; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; font-variant-numeric: tabular-nums; }
    .tgw .tw-tags { font-size: 12px; color: var(--mute); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }

    .tgw .tw-line, .tgw .tw-listhead.on { display: grid; grid-template-columns: 40px minmax(180px, 2.4fr) 136px 96px 64px 76px minmax(90px, 1fr) 92px 84px; align-items: center; gap: 0 12px; }
    .tgw .tw-listhead.on { padding: 7px 28px; border-bottom: 1px solid var(--line); font-size: 10px; letter-spacing: .16em; color: #afa89e; }
    .tgw .tw-listhead button { border: 0; background: none; padding: 0; text-align: left; color: inherit; letter-spacing: inherit; transition: color .15s; }
    .tgw .tw-listhead button:hover { color: var(--text); }
    .tgw .tw-listhead button.on { color: var(--gold); }
    .tgw .tw-line { flex: 1; height: 100%; padding: 0 4px; border-bottom: 1px solid #ffffff0a; border-radius: 6px; color: var(--dim); font-size: 13px; font-variant-numeric: tabular-nums; outline: 0; transition: background .18s, color .18s, box-shadow .18s; }
    .tgw .tw-line:hover, .tgw .tw-line.focus, .tgw .tw-line:focus-visible { background: linear-gradient(90deg, rgb(var(--tgs-accent-rgb, 255 182 56) / 0.11), #ffffff0a 42%, #ffffff00); color: var(--text); }
    .tgw .tw-line.focus { box-shadow: inset 3px 0 0 var(--gold); }
    .tgw .tw-line img, .tgw .tw-line .blank { width: 34px; height: 50px; object-fit: cover; border-radius: 4px; background: var(--panel-2); box-shadow: 0 0 0 1px #ffffff14; transition: transform .25s var(--ease), box-shadow .25s; }
    .tgw .tw-line:hover img { transform: scale(1.14); box-shadow: 0 0 0 1px #ffffff40, 0 6px 16px #000000a6; }
    .tgw .tw-line .name { min-width: 0; }
    .tgw .tw-line .name b { display: block; color: var(--text); font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; transition: color .18s; }
    .tgw .tw-line:hover .name b, .tgw .tw-line.focus .name b { color: var(--gold-hi); }
    .tgw .tw-line .name span { display: block; font-size: 12px; color: var(--mute); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tgw .tw-line .cell { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tgw .tw-line .gold { color: var(--gold); font-weight: 600; }
    .tgw .tw-line .warn { color: var(--coral); }
    .tgw .tw-pill { display: inline-block; padding: 1px 9px; border-radius: 10px; font-size: 11px; background: #ffffff0a; box-shadow: inset 0 0 0 1px #ffffff1f; color: var(--dim); }
    .tgw .tw-pill.gold { background: var(--gold-soft); box-shadow: inset 0 0 0 1px rgb(var(--tgs-accent-rgb, 255 182 56) / 0.6); color: var(--gold); }
    .tgw .tw-pill.red { background: #e03c4a26; box-shadow: inset 0 0 0 1px #e03c4a99; color: #ff9aa2; }
    .tgw .tw-pill.green { background: #8fd6ad17; box-shadow: inset 0 0 0 1px #8fd6ad59; color: var(--green); }

    .tgw .tw-strip { position: relative; flex: none; display: flex; gap: 22px; height: 160px; padding: 16px 28px; border-top: 1px solid var(--line); background: linear-gradient(180deg, rgb(22 26 38 / .52), rgb(11 13 18 / .74)); box-shadow: 0 -24px 30px -14px #0b0d1299, inset 0 1px 0 #ffffff0d; overflow: hidden; }
    .tgw .tw-strip::before { content: ""; position: absolute; left: 0; right: 0; top: -1px; height: 1px; background: linear-gradient(90deg, rgb(var(--tgs-accent-rgb, 255 182 56) / 0.65), rgb(var(--tgs-accent-rgb, 255 182 56) / 0.15) 32%, rgb(var(--tgs-accent-rgb, 255 182 56) / 0) 62%); }
    .tgw .tw-strip > * { animation: tgw-settle .32s var(--ease) both; }
    @keyframes tgw-settle { from { opacity: 0; transform: translateY(5px); } }
    .tgw .tw-strip.empty { align-items: center; justify-content: center; color: var(--mute); font-size: 13px; }
    .tgw .tw-strip-thumb { flex: none; width: 84px; height: 126px; border-radius: 6px; overflow: hidden; background: var(--panel-2); box-shadow: 0 0 0 1px #ffffff1f, 0 12px 26px #00000080; }
    .tgw .tw-strip-thumb img { width: 100%; height: 100%; object-fit: cover; display: block; }
    .tgw .tw-strip-main { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 6px; }
    .tgw .tw-strip-title { display: flex; align-items: baseline; gap: 10px; min-width: 0; }
    .tgw .tw-strip-title b { font-size: 19px; font-weight: 700; letter-spacing: .01em; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tgw .tw-strip-title span { font-size: 12px; color: var(--mute); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tgw .tw-strip-facts { display: flex; align-items: baseline; gap: 4px 14px; flex-wrap: wrap; max-height: 21px; overflow: hidden; font-size: 13px; color: var(--dim); }
    .tgw .tw-strip-facts .score { color: var(--gold); font-weight: 700; font-size: 15px; font-variant-numeric: tabular-nums; }
    /* The facts row clips at one line. Move the separator and count together. */
    .tgw .tw-strip-votes { display: inline-block; white-space: nowrap; }
    .tgw .tw-strip-facts label { color: var(--mute); margin-right: 5px; }
    .tgw .tw-strip button.add { border: 0; background: none; padding: 0; color: inherit; border-bottom: 1px dashed #ffffff40; transition: color .15s, border-color .15s; }
    .tgw .tw-strip button.add:hover { color: var(--gold); border-bottom: 1px solid var(--gold); }
    .tgw .tw-strip-tags { display: flex; gap: 6px; flex-wrap: wrap; max-height: 24px; overflow: hidden; }
    .tgw .tw-strip-tags button { border: 0; background: #ffffff0d; box-shadow: inset 0 0 0 1px #ffffff1f; border-radius: 12px; height: 24px; padding: 0 10px; font-size: 12px; color: var(--dim); transition: background .16s, box-shadow .16s, color .16s; }
    .tgw .tw-strip-tags button:not(:disabled):hover { background: var(--gold-soft); box-shadow: inset 0 0 0 1px var(--gold-line); color: var(--gold); }
    .tgw .tw-strip-tags button:disabled { cursor: default; }
    .tgw .tw-strip-summary { margin: 0; font-size: 13px; line-height: 1.55; color: #aba69c; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; }
    /* Reserve the natural width of both actions. Progress and season labels
       may wrap or truncate, so they need not enlarge the action column. */
    .tgw .tw-strip-side { flex: none; width: min(400px, 34%); display: flex; flex-direction: column; gap: 9px; min-width: min-content; }
    .tgw .tw-strip-progress, .tgw .tw-strip-seasons { contain: inline-size; }
    .tgw .tw-strip-progress { font-size: 13px; color: var(--dim); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tgw .tw-strip-progress b { color: var(--text); }
    .tgw .tw-strip-actions { display: flex; gap: 8px; min-width: max-content; }
    @media (min-width: 761px) and (max-width: 960px) {
        .tgw .tw-strip { padding-inline: 16px; gap: 14px; }
        .tgw .tw-strip-thumb { width: 68px; height: 102px; align-self: center; }
        .tgw .tw-strip-title b { flex-shrink: 0; max-width: 100%; }
        .tgw .tw-strip-actions .tw-btn { padding-inline: 10px; }
    }
    .tgw .tw-btn { display: inline-flex; align-items: center; height: 34px; padding: 0 16px; border-radius: 6px; border: 1px solid var(--line-2); background: var(--glass); color: var(--dim); font-size: 13px; white-space: nowrap; transition: background .18s, color .18s, box-shadow .2s, transform .2s var(--ease), filter .2s; }
    .tgw .tw-btn:hover { background: var(--glass-2); color: var(--text); }
    .tgw .tw-btn.primary { border: 0; background: linear-gradient(135deg, var(--tgs-accent-hi, #FFD58C), var(--gold-deep)); color: var(--gold-ink); font-weight: 650; box-shadow: 0 6px 18px rgb(var(--tgs-accent-rgb, 255 182 56) / 0.16); }
    .tgw .tw-btn.primary.play { background: #f7f9fe; color: #10131a; box-shadow: 0 6px 18px #0004; }
    .tgw .tw-btn.primary.play:hover { background: #e0e5eb; color: #10131a; filter: none; box-shadow: 0 10px 26px #0005; }
    .tgw .tw-btn.primary.play::before { content: "▶"; margin-right: 8px; font-size: 10px; }
    .tgw .tw-btn.primary:hover { filter: brightness(1.07); box-shadow: 0 10px 26px rgb(var(--tgs-accent-rgb, 255 182 56) / 0.32); transform: translateY(-1px); color: var(--gold-ink); }
    .tgw .tw-strip-seasons { display: flex; gap: 6px; flex-wrap: wrap; max-height: 52px; overflow: hidden; }

    .tgw .sc { flex: 1; min-height: 0; display: flex; flex-direction: column; }
    .tgw .sc-summary { flex: none; padding: 12px 28px 10px; font-size: 13px; color: var(--dim); display: flex; gap: 6px 18px; flex-wrap: wrap; align-items: baseline; }
    .tgw .sc-summary b { color: var(--text); font-variant-numeric: tabular-nums; }
    .tgw .sc-summary small { font-size: 12px; color: var(--mute); }
    .tgw .sc-time-help { display: none; }
    .tgw .sc-actions { display: contents; }
    /* A day keeps room for a title: a window too narrow for seven of them (a tablet held upright) scrolls sideways. */
    .tgw .sc-grid { flex: 1; min-height: 0; display: grid; grid-template-columns: repeat(7, minmax(160px, 1fr)); gap: 0 10px; overflow: auto; padding: 0 22px 18px; overscroll-behavior: contain; }
    .tgw .sc-day { min-width: 0; display: flex; flex-direction: column; padding: 0 5px; border-radius: 8px 8px 0 0; background: linear-gradient(180deg, #ffffff0b, #ffffff03 70%, transparent); }
    .tgw .sc-day h3 { position: sticky; top: 0; z-index: 2; display: flex; align-items: baseline; gap: 8px; margin: 0 -5px 10px; padding: 10px 11px 9px; border-radius: 8px 8px 0 0; background: rgb(18 22 32 / .66); backdrop-filter: blur(14px) saturate(1.3); border-bottom: 1px solid var(--line-2); font-size: 15px; font-weight: 700; }
    .tgw .sc-day h3 small { font-size: 11px; font-weight: 400; color: var(--mute); font-variant-numeric: tabular-nums; }
    .tgw .sc-day h3 em { margin-left: auto; font-size: 11px; font-weight: 400; color: var(--mute); }
    .tgw .sc-day.today { background: linear-gradient(rgb(var(--tgs-accent-rgb, 255 182 56) / 0.09), rgb(var(--tgs-accent-rgb, 255 182 56) / 0.03) 260px, rgb(var(--tgs-accent-rgb, 255 182 56) / 0) 520px); }
    .tgw .sc-day.today h3 { color: var(--gold); background: linear-gradient(var(--gold-soft),var(--gold-soft)),var(--panel); border-bottom: 2px solid var(--gold); padding-bottom: 8px; }
    .tgw .sc-day.today h3 small { color: var(--gold); opacity: .8; }
    .tgw .sc-day.past .sc-item { opacity: .78; }
    .tgw .sc-day.past .sc-item:hover { opacity: 1; }
    .tgw .sc-item { position: relative; display: flex; gap: 10px; padding: 7px; margin: 0 0 7px; border-radius: 8px; background: #ffffff08; box-shadow: inset 0 0 0 1px #ffffff0d; min-width: 0; outline: 0; transition: transform .22s var(--ease), background .2s, box-shadow .22s, opacity .2s; }
    .tgw .sc-item:hover, .tgw .sc-item.focus, .tgw .sc-item:focus-visible { background: #ffffff14; box-shadow: inset 0 0 0 1px #ffffff33, 0 12px 26px #00000073; transform: translateY(-2px); }
    .tgw .sc-item img, .tgw .sc-item .blank { flex: none; width: 48px; height: 68px; object-fit: cover; border-radius: 5px; background: var(--panel-2); box-shadow: 0 0 0 1px #ffffff14; transition: filter .3s ease; }
    .tgw .sc-item:hover img { filter: brightness(1.1); }
    .tgw .sc-item div { min-width: 0; display: flex; flex-direction: column; gap: 2px; }
    .tgw .sc-item b { font-size: 13px; font-weight: 600; line-height: 1.3; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; transition: color .18s; }
    .tgw .sc-item:hover b { color: var(--gold-hi); }
    .tgw .sc-time { font-size: 12px; color: var(--dim); font-variant-numeric: tabular-nums; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tgw .sc-state { font-size: 11px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; color: var(--mute); }
    .tgw .sc-state.in { color: var(--green); }
    .tgw .sc-state.new { color: #ff9aa2; font-weight: 600; }
    .tgw .sc-state.wait { color: var(--gold); }
    /* Said in words: a gold frame looked like part of today's gold column. */
    .tgw .sc-mine { position: absolute; left: 7px; top: 7px; padding: 0 5px; border-radius: 5px 0 5px 0; background: var(--gold); color: var(--tgs-accent-ink, #14161c); font-size: 11px; font-style: normal; font-weight: 700; line-height: 16px; }
    .tgw .sc-item.absent { background: none; box-shadow: inset 0 0 0 1px #ffffff0a; }
    .tgw .sc-item.absent img { filter: grayscale(1) brightness(.55); }
    .tgw .sc-item.absent b { color: var(--mute); font-weight: 400; }
    .tgw .sc-item.absent:hover { background: #ffffff0d; box-shadow: inset 0 0 0 1px #ffffff26; }
    .tgw .sc-item.absent:hover img { filter: grayscale(.25) brightness(.9); }
    .tgw .sc-item.absent:hover b { color: var(--dim); }
    .tgw .sc-none { padding: 14px 6px; font-size: 12px; color: var(--faint); }
    .tgw .sc-loose { flex: none; max-height: min(20vh,120px); overflow: auto; overscroll-behavior: contain; overflow-wrap: anywhere; padding: 9px 28px 14px; font-size: 12px; color: var(--mute); border-top: 1px solid var(--line); }

    @media (max-width: 1180px) {
        .tgw .tw-line, .tgw .tw-listhead.on { grid-template-columns: 40px minmax(150px, 2.4fr) 136px 96px 64px 84px; }
        .tgw .tw-line .c-rank, .tgw .tw-line .c-studio, .tgw .tw-line .c-updated, .tgw .tw-listhead .c-rank, .tgw .tw-listhead .c-studio, .tgw .tw-listhead .c-updated { display: none; }
    }
    @media (max-width: 760px) {
        .tgw .tw-top { padding: 12px 12px 8px; gap: 8px; }
        /* The top of the page, down to the wall, lies over the wall, which reaches up under it, and goes
           away with it (see Tuck). Over cards it has a ground of its own; gone, it stays out of the status bar. */
        .tgw .tw { clip-path: inset(0 -100vw -100vh); }
        .tgw .tw-top, .tgw .tw-presets, .tgw .tw-chips, .tgw .tw-listhead.on, .tgw .sc-summary { position: relative; z-index: 3; transition: background-color .2s, box-shadow .2s; }
        .tgw .tw-over { background-color: rgb(12 15 23 / .86); box-shadow: 0 12px 18px -14px #000e; }
        .tgw .tw-tucking { transition: translate .22s var(--ease), background-color .2s, box-shadow .2s; }
        .tgw .tw-scroll, .tgw .sc-grid { isolation: isolate; }
        .tgw .tw-brand small { display: none; }
        .tgw .tw-brand b { font-size: 19px; }
        /* Three rows, as v3 has them: the library and the client's buttons, the
           search, then sort, view and the timetable side by side. */
        .tgw .tw-tools { display: contents; }
        .tgw .tw-brand { order: 1; flex: 1 1 0; flex-wrap: wrap; gap: 1px 7px; }
        .tgw .tw-host { order: 2; }
        .tgw .tw-host:is([data-tigerest-window-mode],[data-tigerest-messages]) { width: 36px; padding: 0; font-size: 0; gap: 0; }
        .tgw .tw-host .tigerest-window-label { display: none; }
        .tgw .tw-host[data-tigerest-messages]::before { content: ""; width: 20px; height: 20px; background-color: currentColor;
            mask: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='none' stroke='black' stroke-width='2' stroke-linejoin='round'%3E%3Crect x='2' y='4' width='20' height='16' rx='3'/%3E%3Cpath d='M3 6l9 7 9-7'/%3E%3C/svg%3E") center / contain no-repeat; }
        .tgw .tw-host[data-unread]::after { content: ""; position: absolute; width: 7px; height: 7px; right: 4px; top: 4px; border-radius: 50%; background-color: var(--red); }
        .tgw .tw-search { order: 3; flex-basis: 100%; max-width: none; }
        .tgw .tw-search kbd { display: none; }
        .tgw .tw-sort { order: 4; flex: 1 1 0; min-width: 0; }
        .tgw .tw-seg { order: 5; flex: none; }
        .tgw .tw-link { order: 6; flex: none; padding: 0 12px; }
        .tgw .sc-actions { order: 4; display: flex; gap: 8px; flex: 1 0 100%; }
        .tgw .sc-actions .tw-toggle { flex: 1; justify-content: center; padding-inline: 4px; font-size: 13px; height: 40px; }
        .tgw .tw-top:not(.direct) .sc-actions [data-page="wall"] { display: none; }
        .tgw .tw-rail { display: none; }
        .tgw .tw-opts { grid-template-columns: repeat(max(var(--cols, 2), 3), minmax(0, 1fr)); }
        .tgw .tw-presets { padding: 10px 12px 0; }
        .tgw .tw-chips { padding: 8px 12px; max-height: 78px; }
        .tgw .tw-filter-button { display: inline-flex; align-items: center; gap: 6px; height: 28px; padding: 0 12px; border: 1px solid var(--line-2); border-radius: 14px; background: var(--glass-2); color: var(--text); font-size: 13px; }
        .tgw .tw-strip { height: 128px; padding: 10px 12px; gap: 12px; }
        .tgw .tw-strip-thumb { width: 60px; height: 90px; }
        .tgw .tw-strip-side { display: none; }
        .tgw .tw-strip-summary { -webkit-line-clamp: 1; }
        .tgw .tw-line, .tgw .tw-listhead.on { grid-template-columns: 36px minmax(0, 1fr) 76px 52px; gap: 0 8px; }
        .tgw .tw-listhead.on { padding: 6px 12px; }
        .tgw .tw-line .c-eps, .tgw .tw-line .c-state, .tgw .tw-listhead .c-eps, .tgw .tw-listhead .c-state { display: none; }
        .tgw .sc-summary { padding: 8px 12px; }
        .tgw .sc-summary span:nth-of-type(2) { flex-basis: 100%; order: 2; }
        .tgw .sc-time-help { display: inline-flex; background: transparent; border: 0; padding: 0 2px; margin-left: auto; color: var(--mute); font-size: 12px; text-decoration: underline; text-underline-offset: 4px; }
        .tgw .sc-time-help[aria-expanded=false] ~ small { display: none; }
        .tgw .sc-summary small { order: 3; }
        .tgw .sc-grid { grid-template-columns: repeat(7, 78vw); gap: 0; scroll-snap-type: x mandatory; padding: 0 0 12px; }
        .tgw .sc-day { scroll-snap-align: center; padding: 0 12px; border-radius: 0; }
        .tgw .sc-day h3 { margin: 0 -12px 8px; padding: 8px 12px; border-radius: 0; }
    }
    /* A finger has no pointer to rest on a card: nothing lifts. */
    @media (hover: none) {
        .tgw .tw-card:hover .tw-poster, .tgw .tw-card:hover .tw-poster img { transform: none; }
        .tgw .tw-poster::after { content: none; }
    }
    @media (prefers-reduced-motion: reduce) { .tgw *, .tgw *::before, .tgw *::after { transition: none !important; animation: none !important; } }
    `;
    let style = null;
    function ensureStyle() {
        if (style?.isConnected) return;
        style = document.createElement('style');
        style.id = 'tigerest-wall-style';
        style.textContent = css;
        document.head.appendChild(style);
    }

    // ---- what the parts of the page say ---------------------------------------
    //
    // context: {index, selection, text, total, image(poster, width)}

    // Tags: one at a time, unless several are asked for, and then all of them or any.
    const TAG_MODES = [['one', '单选'], ['all', '同时满足'], ['any', '满足其一']];
    const tagModes = mode => ({tag: mode === 'all' ? 'all' : 'any'});
    const modeHtml = (mode, name) => `<div class="tw-mode" role="group" aria-label="标签的选法">${TAG_MODES.map(([value, label]) =>
        `<button aria-pressed="${value === mode}" ${name}="${value}">${label}</button>`).join('')}</div>`;

    function railHtml(context, counts) {
        const {index, selection} = context;
        const groups = index.facets.map(facet => {
            const chosen = new Set(selection[facet.key] || []), row = counts.get(facet.key);
            let options = facet.options.map((option, at) => ({...option, count: row[at], on: chosen.has(option.value)}));
            const total = options.length;
            if (facet.open) {
                // Keep the rail compact even for a large selection. The full set is in the editor.
                const limit = facet.shown;
                options = options.filter(option => option.on).concat(options.filter(option => !option.on).sort((a, b) => b.count - a.count).slice(0, limit)).slice(0, limit);
            }
            const cells = (facet.columns || 2) >= 4;
            const buttons = options.map(option => `<button class="tw-opt${option.on ? ' on' : ''}${!option.count && !option.on ? ' zero' : ''}${cells && option.label.length > 5 ? ' wide' : ''}" data-facet="${facet.key}" data-value="${esc(option.value)}" title="${esc(option.label)}${option.hint ? '（' + esc(option.hint) + '）' : ''}：${option.count} 部">`
                + `<span>${esc(option.label)}${option.hint && !cells ? ` <i>${esc(option.hint)}</i>` : ''}</span><em>${option.count}</em></button>`).join('');
            const tags = facet.key === 'tag';
            return `<section class="tw-facet"><h3><button class="tw-facet-title" data-more="${facet.key}" aria-haspopup="dialog">${esc(facet.label)}</button>${facet.note && !tags ? `<small>${esc(facet.note)}</small>` : ''}${chosen.size ? `<button class="tw-clear" data-clear="${facet.key}">清除</button>` : ''}</h3>`
                + (tags ? modeHtml(context.tagMode, 'data-tag-mode') : '')
                + `<div class="tw-opts${cells ? ' cells' : ''}" style="--cols:${facet.columns || 2}">${buttons}</div>`
                + (facet.open && total > facet.shown ? `<button class="tw-more" aria-haspopup="dialog" data-more="${facet.key}">更多（${total}）</button>` : '') + '</section>';
        });
        return '<button class="tw-all-filters" data-sheet="open" aria-haspopup="dialog">全部筛选</button>' + groups.join('');
    }

    function chipsHtml(context, suggestions) {
        const {index, selection, text} = context, parts = [];
        let active = 0;
        for (const facet of index.facets) {
            const selected = (selection[facet.key] || []).filter(value => facet.index.has(value));
            active += selected.length;
            if (selected.length > 3) {
                parts.push(`<button class="tw-chip" data-more="${facet.key}" aria-haspopup="dialog">${esc(facet.label)} · ${selected.length} 项</button>`);
                continue;
            }
            for (const value of selected) {
                const option = facet.options[facet.index.get(value)];
                parts.push(`<button class="tw-chip" data-facet="${facet.key}" data-value="${esc(value)}"><span>${esc(option.label)}${option.hint && facet.key === 'quarter' ? ' ' + esc(option.hint) : ''}</span></button>`);
            }
        }
        if (text) parts.push(`<button class="tw-chip" data-clear-text="1"><span>搜索：${esc(text)}</span></button>`);
        for (const suggestion of suggestions) parts.push(`<button class="tw-chip suggest" data-facet="${suggestion.facet.key}" data-value="${esc(suggestion.value)}" data-suggest="1"><span>${esc(suggestion.facet.label)}：${esc(suggestion.value)}</span></button>`);
        return `<button class="tw-filter-button" data-sheet="open">筛选${active ? ' · ' + active : ''}</button>` + parts.join('')
            + (active || text ? '<button class="tw-reset" data-reset="1">清除全部</button>' : '')
            + `<span class="tw-count">${context.total === index.cards.length ? `共 ${context.total} 部` : `${context.total} / ${index.cards.length} 部`}</span>`;
    }

    const adder = (key, value) => `<button class="add" data-facet="${key}" data-value="${esc(value)}" data-add="1">${esc(value)}</button>`;
    function facts(info, enriched, hasFacet) {
        const out = [];
        if (enriched && info.score) {
            const votes = info.votes ? ` <span class="tw-strip-votes">· ${people(info.votes)}人评分</span>` : '';
            out.push(`<span><span class="score">${Number(info.score).toFixed(1)}</span> Bangumi${info.rank ? ' #' + info.rank : ''}${votes}</span>`);
        }
        else if (info.tmdbRating) out.push(`<span><span class="score">${Number(info.tmdbRating).toFixed(1)}</span> TMDB</span>`);
        if (enriched && info.source) out.push(`<span><label>原作</label>${hasFacet('source') ? adder('source', info.source) : esc(info.source)}</span>`);
        if (info.studios?.length) out.push(`<span><label>${info.kind === 'movie' ? '制作' : '动画制作'}</label>${info.studios.map(name => hasFacet('studio') ? adder('studio', name) : esc(name)).join('、')}</span>`);
        if (info.directors?.length) out.push(`<span><label>${info.kind === 'movie' ? '导演' : '监督'}</label>${info.directors.map(name => hasFacet('director') ? adder('director', name) : esc(name)).join('、')}</span>`);
        return out.join('');
    }

    // The strip under the wall, about the card that has the focus.
    function stripHtml(entry, context, overview) {
        const card = entry.card, index = context.index, enriched = index.enriched, season = entry.season || card.latest, movie = card.kind === 'movie';
        const hasFacet = key => index.facets.some(facet => facet.key === key);
        const info = enriched ? {...card, score: entry.season?.score || card.score, rank: entry.season?.rank || card.rank, votes: entry.season?.votes || card.votes}
            : {...card, studios: movie ? card.studios : [], directors: movie ? card.directors : []};
        const tags = enriched ? card.tags : (movie ? card.genres || [] : []);
        let progress = '', action = '打开', act = 'open';
        if (movie) { progress = card.watched ? '<b>看过了</b>' : '还没看'; action = card.watched ? '再看一遍' : '播放'; act = 'play'; }
        else if (!index.complete) progress = context.failed ? '集数和观看进度没有读完，点上方的「重试」' : '正在读取集数和观看进度…';
        else if (card.next) {
            progress = card.next.started ? `看了 <b>${card.watched}</b> / ${card.files} 集 · 还有 <b>${card.unwatched}</b> 集没看` : `<b>${card.files}</b> 集 · 还没开始看`;
            action = card.next.started ? `继续看 ${card.seasons.length > 1 ? `第 ${card.next.s} 季 ` : ''}第 ${card.next.e} 集` : '从第 1 集开始';
            act = 'play';
        } else progress = `<b>${card.files}</b> 集 · 全部看完`;
        const pills = (card.seasons || []).map(one => {
            const many = card.seasons.length > 1, quarters = one.quarters.map(quarter => quarter.label).join(' / ');
            if (!index.complete) return `<span class="tw-pill ${one === season && many ? 'gold' : ''}">${[many ? `第 ${one.i} 季` : '', quarters].filter(Boolean).map(esc).join(' · ')}</span>`;
            const state = one.airing ? ['gold', `更新至 ${pad(one.maxIndex)}`] : one.missing ? ['red', `${one.count}/${one.expected} 集`] : ['', `${one.count} 集`];
            const seen = one.watched && !one.unwatched ? ' ✓' : one.watched ? ` · 看到 ${one.watched}` : '';
            return `<span class="tw-pill ${one === season && many ? 'gold' : state[0]}" title="${one.missing ? `Bangumi 记的是 ${one.expected} 集，片库里有 ${one.count} 集` : ''}">${many ? `第 ${one.i} 季 · ` : ''}${esc(quarters)}${quarters ? ' · ' : ''}${state[1]}${seen}</span>`;
        }).join('');
        const image = context.image(A().posterOf(card, entry.season), 200);
        return `<div class="tw-strip-thumb">${image ? `<img alt="" src="${esc(image)}">` : ''}</div>`
            + `<div class="tw-strip-main"><div class="tw-strip-title"><b>${esc(card.name)}</b><span>${esc(card.original && card.original !== card.name ? card.original : '')}</span></div>`
            + `<div class="tw-strip-facts">${facts(info, enriched, hasFacet)}</div>`
            + (tags.length ? `<div class="tw-strip-tags">${tags.map(tag => hasFacet('tag') ? `<button data-facet="tag" data-value="${esc(tag)}" data-add="1">${esc(tag)}</button>` : `<button disabled>${esc(tag)}</button>`).join('')}</div>` : '')
            + `<p class="tw-strip-summary">${esc((enriched && card.summary) || overview || '')}</p></div>`
            + `<div class="tw-strip-side"><div class="tw-strip-progress">${progress}</div>`
            + `<div class="tw-strip-actions"><button class="tw-btn primary${act === 'play' ? ' play' : ''}" data-act="${act}">${action}</button>${act === 'play' ? '<button class="tw-btn" data-act="open">详情</button>' : ''}</div>`
            + `<div class="tw-strip-seasons">${pills}</div></div>`;
    }

    // A title that is not in the library (the schedule shows those greyed).
    function stripSubject(subject, entry, image) {
        const info = {...subject, kind: 'series', tmdbRating: 0};
        return `<div class="tw-strip-thumb">${image ? `<img alt="" src="${esc(image)}">` : ''}</div>`
            + `<div class="tw-strip-main"><div class="tw-strip-title"><b>${esc(subject.nameCn || subject.name || entry.title)}</b><span>${esc(subject.nameCn ? subject.name : '')}</span></div>`
            + `<div class="tw-strip-facts">${facts(info, true, () => false)}</div>`
            + (subject.tags?.length ? `<div class="tw-strip-tags">${subject.tags.map(tag => `<button disabled>${esc(tag)}</button>`).join('')}</div>` : '')
            + `<p class="tw-strip-summary">${esc(subject.summary || '')}</p></div>`
            + '<div class="tw-strip-side"><div class="tw-strip-progress">片库里没有这部</div></div>';
    }

    const LIST_COLUMNS = [['', ''], ['name', '片名', 'c-name'], ['premiere', '季度', 'c-quarter'], ['', '集数', 'c-eps'], ['score', '评分', 'c-score'], ['rank', '排名', 'c-rank'], ['', '制作', 'c-studio'], ['recent', '最近更新', 'c-updated'], ['', '状态', 'c-state']];
    const listHead = (sort, sorts) => LIST_COLUMNS.map(([key, label, name]) => key && sorts.some(rule => rule.value === key)
        ? `<button class="${name}${sort === key ? ' on' : ''}" data-sort="${key}">${label}${sort === key ? ' ↓' : ''}</button>` : `<span class="${name || ''}">${label}</span>`).join('');

    function scheduleHtml(model, image) {
        const {week, totals} = model, WEEKDAYS = A().WEEKDAYS, MINE = '看了一部分，还没看完';
        const mine = `<span title="${MINE}">我在追 <b>${totals.mine}</b> 部</span>`;
        const item = entry => {
            const classes = 'sc-item' + (entry.mine ? ' mine' : '') + (entry.card ? '' : ' absent');
            const time = [entry.time, entry.number ? `第 ${entry.number} 集` : ''].filter(Boolean).join(' · '), picture = image(entry);
            return `<div class="${classes}" data-sc="${entry.at}" tabindex="0"${entry.card ? ` role="link" data-id="${esc(entry.card.id)}"` : ''}>`
                + (picture ? `<img loading="lazy" alt="" src="${esc(picture)}">` : '<span class="blank"></span>')
                + `<div><b>${esc(entry.title)}</b>${time ? `<span class="sc-time" title="${esc(entry.timeTitle)}">${esc(time)}</span>` : ''}<span class="sc-state ${entry.state[0]}">${esc(entry.state[1])}</span></div>${entry.mine ? `<i class="sc-mine" title="${MINE}">在追</i>` : ''}</div>`;
        };
        const columns = week.map(day => `<section class="sc-day${day.today ? ' today' : ''}${day.past ? ' past' : ''}"><h3>${WEEKDAYS[day.weekday]}<small>${md(day.day)}${day.today ? ' · 今天' : ''}</small><em>${day.items.length} 部</em></h3>`
            + (day.items.map(item).join('') || '<div class="sc-none">没有</div>') + '</section>').join('');
        const span = `<span>本周 <b>${md(week[0].day)} – ${md(week[6].day)}</b></span><button type="button" class="sc-time-help" aria-expanded="false">时间说明</button>`;
        const summary = model.enriched
            ? `${span}<span>这一季在播 <b>${totals.all}</b> 部 · 片库里有 <b>${totals.library}</b> 部 · ${mine}</span><small>一天从 05:00 算起，深夜档记在前一天：25:30 就是次日 01:30。时间是这台设备的本地时间。</small>`
            : `${span}<span>片库里正在放送 <b>${totals.all}</b> 部 · ${mine}</span><small>只列片库里已有的：星期按最近三集的播出日推算，没有具体时间。</small>`;
        const loose = [model.finished.length ? `这一季已经播完：${model.finished.map(esc).join('、')}` : '', model.later.length ? `还没开播：${model.later.map(esc).join('、')}` : ''].filter(Boolean).join('　·　');
        return `<div class="sc"><div class="sc-summary">${summary}</div><div class="sc-grid">${columns}</div>${loose ? `<div class="sc-loose">${loose}</div>` : ''}</div>`;
    }

    // ---- the grid ---------------------------------------------------------------

    // A card is dealt in: it comes up from below lying back and stands up on its
    // lower edge, a little past upright before it settles, as the home's library
    // tiles do. Only movement and opacity; the last frame is the card's own
    // place, so one that loses its animation is simply there.
    const CARD_IN = [
        {opacity: 0, transformOrigin: '50% 100%', transform: 'perspective(900px) translate3d(0,56px,0) rotateX(24deg) scale(.9)', offset: 0, easing: SOFT},
        {opacity: 1, transformOrigin: '50% 100%', transform: 'perspective(900px) translate3d(0,-5px,0) rotateX(-1.5deg) scale(1.01)', offset: .72, easing: 'ease-out'},
        {opacity: 1, transformOrigin: '50% 100%', transform: 'perspective(900px) translate3d(0,0,0) rotateX(0deg) scale(1)', offset: 1},
    ];
    const LINE_IN = [{opacity: 0, transform: 'translate3d(0,14px,0)', easing: SOFT}, {opacity: 1, transform: 'translate3d(0,0,0)'}];
    const HEAD_IN = [{opacity: 0, transform: 'translate3d(-26px,0,0)', easing: SOFT}, {opacity: 1, transform: 'translate3d(0,0,0)'}];

    // Only the rows on screen, and a little above and below, are in the page.
    class Wall {
        // hooks: peek(entry) when a card is pointed at or reached with the keys, open(entry) when it is pressed.
        constructor(scroll, canvas, hooks) {
            // inset: how far down its scroller the wall begins; on a phone the top of the page lies over that much (Tuck).
            Object.assign(this, {scroll, canvas, hooks, entries: [], rows: [], offsets: [], shown: new Map(), focus: -1, options: {view: 'poster'}, context: null, hover: 0, entering: false, quiet: false, laidOut: 0, inset: 0, wanted: {top: 0, quiet: false}});
            scroll.addEventListener('scroll', () => this.draw(), {passive: true});
            this.observer = new ResizeObserver(() => this.layout(false));
            this.observer.observe(scroll);
            canvas.addEventListener('pointerover', event => {
                const card = event.target.closest('[data-at]');
                if (!card || event.pointerType === 'touch') return;
                clearTimeout(this.hover);
                this.hover = setTimeout(() => this.setFocus(Number(card.dataset.at), false), REST_MS);
            });
            canvas.addEventListener('pointerout', () => clearTimeout(this.hover));
            canvas.addEventListener('focusin', event => { const card = event.target.closest('[data-at]'); if (card) this.setFocus(Number(card.dataset.at), false); });
            canvas.addEventListener('click', event => {
                const card = event.target.closest('[data-at]');
                if (card) { event.preventDefault(); this.setFocus(Number(card.dataset.at), false); this.hooks.open(this.entries[Number(card.dataset.at)]); }
            });
            // Where the pointer is on the poster under it, from -1 to 1 each way: the
            // style sheet turns the poster and places its light by these. The card is
            // measured, not the poster, which is the one that moves.
            let leaning = null;
            const level = () => { leaning?.style.removeProperty('--px'); leaning?.style.removeProperty('--py'); leaning = null; };
            canvas.addEventListener('pointermove', event => {
                const card = event.pointerType === 'touch' || still() ? null : event.target.closest('.tw-card'), poster = card?.firstElementChild || null;
                if (poster !== leaning) level();
                if (!poster) return;
                const box = card.getBoundingClientRect(), along = (at, size) => Math.min(1, Math.max(-1, at / size * 2 - 1)).toFixed(3);
                if (!box.width) return;
                leaning = poster;
                poster.style.setProperty('--px', along(event.clientX - box.left, box.width));
                poster.style.setProperty('--py', along(event.clientY - box.top, this.posterHeight * box.width / this.cardWidth));
            });
            canvas.addEventListener('pointerleave', level);
            // load does not bubble; caught on its way down, it marks a poster as ready to be shown.
            canvas.addEventListener('load', event => { if (event.target.tagName === 'IMG') event.target.classList.add('in'); }, true);
        }
        destroy() { this.observer.disconnect(); clearTimeout(this.hover); }

        // Deals in what is in view, a row after a row and left to right, and
        // returns the animations for the caller to end early; the caller calls
        // entered() when they are over. The rows already drawn lose their own
        // rise for good and rows drawn meanwhile never get it.
        enter() {
            this.entering = true;
            for (const row of this.shown.values()) row.classList.remove('rise');
            const {scroll, offsets} = this, top = scroll.scrollTop - this.inset, bottom = top + scroll.clientHeight, animations = [];
            const rows = [...this.shown].filter(([at]) => offsets[at + 1] > top && offsets[at] < bottom).sort((a, b) => a[0] - b[0]);
            rows.forEach(([, row], line) => {
                if (row.classList.contains('tw-head')) return void animations.push(row.animate(HEAD_IN, {duration: 420, delay: 130 + line * 62, fill: 'backwards'}));
                [...row.children].forEach((card, column) => {
                    const listed = card.classList.contains('tw-line');
                    animations.push(card.animate(listed ? LINE_IN : CARD_IN, {duration: listed ? 360 : 540, delay: 130 + line * (listed ? 26 : 62) + column * 30, fill: 'backwards'}));
                });
            });
            return animations;
        }
        entered() {
            this.entering = false;
        }

        // keep: the same wall with newer data: it stays where it is, on the card it was on.
        // place: {top, focus}, where an earlier visit left the wall.
        set(entries, options, context, keep = false, place = null) {
            const held = keep ? this.entries[this.focus]?.card.id : place?.focus, top = keep ? this.scroll.scrollTop : place?.top || 0;
            this.entries = entries;
            this.options = options;
            this.context = context;
            entries.forEach((entry, at) => { entry.at = at; });
            const again = held ? entries.findIndex(entry => entry.card.id === held) : -1;
            this.focus = again >= 0 ? again : entries.length ? (keep ? Math.min(Math.max(this.focus, 0), entries.length - 1) : 0) : -1;
            // A wall that is not on screen has no width to lay out for: it is laid out when it has, as asked here.
            this.wanted = {top, quiet: keep || Boolean(place)};
            if (!this.scroll.clientWidth) this.laidOut = 0;
            this.quiet = this.wanted.quiet;
            this.layout(true, top);
            this.quiet = false;
        }

        layout(rebuild, top = 0) {
            const width = this.scroll.clientWidth;
            if (!width || !this.context) return;
            // The observer also reports the size the wall was just laid out for: nothing to do then.
            if (!rebuild && width === this.laidOut) return void this.draw();
            const first = !this.laidOut, resized = !rebuild && !first;
            if (!rebuild) top = first ? this.wanted.top : this.scroll.scrollTop;
            this.laidOut = width;
            const narrow = width < 560, edge = narrow ? 12 : 24, inner = width - edge * 2, rows = [];
            this.edge = edge;
            if (!this.entries.length) {
                this.canvas.style.height = '';
                this.canvas.innerHTML = `<div class="tw-empty">${esc(this.options.empty || '没有符合条件的作品。去掉一个条件试试。')}</div>`;
                this.rows = []; this.shown.clear();
                return;
            }
            if (this.options.view === 'list') {
                this.columns = 1;
                for (const entry of this.entries) rows.push({type: 'line', items: [entry], height: 60});
            } else {
                const least = narrow ? 98 : width < 1100 ? 132 : 144, gap = narrow ? 10 : 16;
                const columns = Math.max(2, Math.floor((inner + gap) / (least + gap))), cardWidth = Math.floor((inner - gap * (columns - 1)) / columns);
                Object.assign(this, {columns, cardWidth, gap, posterHeight: Math.round(cardWidth * 1.5)});
                this.context.posterWidth = Math.min(600, Math.ceil(cardWidth * (window.devicePixelRatio || 1) / 100) * 100);
                const height = this.posterHeight + (this.context.index.enriched ? 76 : 58) + 14;
                let group = null, line = null, head = null;
                for (const entry of this.entries) {
                    const label = this.options.groupOf ? this.options.groupOf(entry) : null;
                    if (label !== group) { group = label; line = null; head = label ? {type: 'head', label, count: 0, height: 46} : null; if (head) rows.push(head); }
                    if (!line || line.items.length === columns) { line = {type: 'cards', items: [], height}; rows.push(line); }
                    line.items.push(entry);
                    if (head) head.count++;
                }
            }
            const offsets = new Array(rows.length + 1);
            offsets[0] = this.lead = this.options.view === 'list' ? 12 : 30;    // room for the first row's posters to rise
            rows.forEach((row, at) => { row.at = at; for (const entry of row.items || []) entry.row = at; offsets[at + 1] = offsets[at] + row.height; });
            Object.assign(this, {rows, offsets});
            this.canvas.style.height = offsets[rows.length] + 20 + 'px';
            this.canvas.textContent = '';
            this.shown.clear();
            const quiet = this.quiet;
            this.quiet = quiet || resized || (first && this.wanted.quiet);
            this.scroll.scrollTop = top;
            this.draw();
            this.quiet = quiet;
        }

        draw() {
            const {rows, offsets, scroll} = this;
            if (!rows.length) return;
            const top = scroll.scrollTop - this.inset - 500, bottom = scroll.scrollTop - this.inset + scroll.clientHeight + 700;
            let low = 0, high = rows.length - 1;
            while (low < high) { const middle = (low + high) >> 1; if (offsets[middle + 1] < top) low = middle + 1; else high = middle; }
            const wanted = new Set();
            for (let at = low; at < rows.length && offsets[at] < bottom; at++) {
                wanted.add(at);
                if (!this.shown.has(at)) { const element = this.rowElement(rows[at]); this.shown.set(at, element); this.canvas.appendChild(element); }
            }
            // The row that holds the focus stays in the page: the poster that flies back from a detail page lands on it.
            const kept = this.entries[this.focus]?.row;
            for (const [at, element] of this.shown) if (!wanted.has(at) && (at !== kept || !element.contains(document.activeElement))) { element.remove(); this.shown.delete(at); }
        }

        rowElement(row) {
            const element = document.createElement('div'), edge = this.edge;
            element.className = this.entering || this.quiet ? 'tw-row' : 'tw-row rise';
            element.style.cssText = `top:${this.offsets[row.at]}px;height:${row.height}px;padding:0 ${edge}px;`;
            if (row.type === 'head') { element.classList.add('tw-head'); element.innerHTML = `<b>${esc(row.label)}</b><span>${row.count} 部</span>`; return element; }
            if (row.type === 'line') { element.innerHTML = this.lineHtml(row.items[0]); return element; }
            element.style.gap = this.gap + 'px';
            element.innerHTML = row.items.map(entry => this.cardHtml(entry)).join('');
            return element;
        }

        cardHtml(entry) {
            const context = this.context, view = A().view(entry, {enriched: context.index.enriched, selection: context.selection, complete: context.index.complete}), image = context.image(view.poster, context.posterWidth);
            return `<div class="tw-card${entry.at === this.focus ? ' focus' : ''}${view.done ? ' done' : ''}" role="link" tabindex="0" data-at="${entry.at}" data-id="${esc(entry.card.id)}" style="width:${this.cardWidth}px">`
                + `<span class="tw-poster" style="height:${this.posterHeight}px">${image ? `<img loading="lazy" decoding="async" alt="" src="${esc(image)}">` : ''}`
                + (view.score ? `<span class="tw-score${view.score.tmdb ? ' tmdb' : view.score.top ? ' top' : ''}">${view.score.text}${view.score.tmdb ? '<i>TMDB</i>' : ''}</span>` : '')
                + (view.unwatched ? `<span class="tw-unwatched${view.fresh ? ' new' : ''}" title="${view.fresh ? '有新入库的集，' : ''}还有 ${view.unwatched} 集没看">${view.unwatched}</span>` : view.done ? '<span class="tw-done" title="看完了">✓</span>' : '')
                + (view.ribbon ? `<span class="tw-ribbon ${view.kind}"><span>${esc(view.ribbon).replace(' · ', ' ·</span> <span>')}</span></span>` : '')
                + (view.progress ? `<span class="tw-progress"><i style="width:${Math.round(view.progress * 100)}%"></i></span>` : '') + '</span>'
                + `<span class="tw-title">${esc(view.title)}</span><span class="tw-meta">${esc(view.meta)}</span>${view.tags ? `<span class="tw-tags">${esc(view.tags)}</span>` : ''}</div>`;
        }

        lineHtml(entry) {
            const context = this.context, index = context.index, enriched = index.enriched, card = entry.card, season = entry.season || card.latest, movie = card.kind === 'movie';
            const view = A().view(entry, {enriched, selection: context.selection, complete: index.complete}), image = context.image(view.poster, 100);
            const state = movie ? (card.watched ? ['green', '看过'] : ['', '没看'])
                : card.my.includes('new') ? ['red', '有新集'] : card.my.includes('following') ? ['gold', '在追'] : card.my.includes('done') ? ['green', '看完'] : card.my.includes('shelved') ? ['', '搁置'] : index.complete ? ['', '没看过'] : ['', ''];
            const episodes = movie ? (card.minutes ? card.minutes + ' 分' : '') : season?.airing ? `更新至 ${pad(season.maxIndex)}` : !index.complete ? '' : season?.missing && (entry.season || card.seasons.length === 1) ? `${season.count}/${season.expected}` : `${entry.season ? season.count : card.count} 集`;
            return `<div class="tw-line${entry.at === this.focus ? ' focus' : ''}" role="link" tabindex="0" data-at="${entry.at}" data-id="${esc(card.id)}">`
                + (image ? `<img loading="lazy" alt="" src="${esc(image)}">` : '<span class="blank"></span>')
                + `<span class="name"><b>${esc(card.name)}</b><span>${esc(enriched && card.tags.length ? card.tags.slice(0, 4).join(' · ') : card.original)}</span></span>`
                + `<span class="cell c-quarter">${esc(view.meta)}</span><span class="cell c-eps${index.complete && season?.missing ? ' warn' : ''}">${esc(episodes)}</span>`
                + `<span class="cell c-score${view.score && !view.score.tmdb ? ' gold' : ''}">${view.score ? view.score.text : '—'}</span><span class="cell c-rank">${enriched && card.rank ? '#' + card.rank : '—'}</span>`
                + `<span class="cell c-studio">${esc(enriched || movie ? (card.studios || []).join('、') : '')}</span><span class="cell c-updated">${esc((card.lastAdded || '').slice(0, 10))}</span>`
                + `<span class="cell c-state">${state[1] ? `<span class="tw-pill ${state[0]}">${state[1]}</span>` : ''}</span></div>`;
        }

        setFocus(at, reveal) {
            if (!(at >= 0) || at >= this.entries.length) return;
            const before = this.canvas.querySelector('.focus');
            if (before && Number(before.dataset.at) !== at) before.classList.remove('focus');
            this.focus = at;
            const entry = this.entries[at];
            if (reveal) {
                // In the scroller's terms. A row brought down into view stands below the top of the page, should that be there.
                const top = this.inset + this.offsets[entry.row], bottom = this.inset + this.offsets[entry.row + 1];
                if (top < this.scroll.scrollTop + this.inset + this.lead - 4) this.scroll.scrollTop = top - this.inset - this.lead;
                else if (bottom > this.scroll.scrollTop + this.scroll.clientHeight - 8) this.scroll.scrollTop = bottom - this.scroll.clientHeight + 12;
                this.draw();
            }
            const element = this.canvas.querySelector(`[data-at="${at}"]`);
            if (element) { element.classList.add('focus'); if (reveal) element.focus({preventScroll: true}); }
            this.hooks.peek(entry);
        }

        // Arrow keys: across a row, and to the same column of the next row of cards.
        // false when there is nowhere to go that way, so the key can leave the wall.
        move(dx, dy) {
            if (!this.entries.length) return false;
            if (this.focus < 0) { this.setFocus(0, true); return true; }
            const entry = this.entries[this.focus], row = this.rows[entry.row], column = row.items.indexOf(entry);
            if (dx) {
                if ((dx < 0 && column === 0) || (dx > 0 && this.focus === this.entries.length - 1)) return false;
                this.setFocus(this.focus + dx, true);
                return true;
            }
            for (let at = entry.row + dy; at >= 0 && at < this.rows.length; at += dy) {
                const next = this.rows[at];
                if (!next.items) continue;
                this.setFocus(next.items[Math.min(column, next.items.length - 1)].at, true);
                return true;
            }
            return false;
        }
    }

    // On a phone the top of the page (its bar, the presets, the chips and the list's head; on the
    // schedule its bar and the week's summary) goes away with the wall as it scrolls down, at the
    // wall's pace, and comes back as soon as it scrolls up, wherever the wall is. The scroller reaches
    // up under the top and begins the wall below it, so the top covers only cards and only moves,
    // which costs no layout. It never goes further than the wall has scrolled, which leaves no gap
    // above the first row; stopped part of the way, it goes on the way the wall last went. While the
    // search box has the focus it stays.
    class Tuck {
        // parts: the top's pieces, from the top down. placed(height): the scroller now begins the wall that far down.
        // riders: what sticks to the top of the scroller's content (the days' names), which is where the top
        // ends while it is all there; they go up with the top, so they stay right below it.
        constructor(scroll, parts, placed = () => {}, riders = []) {
            Object.assign(this, {scroll, parts, placed, riders: [...riders], height: 0, hidden: 0, over: false, last: scroll.scrollTop, drift: 0, rising: false, timer: 0, media: matchMedia(NARROW)});
            this.scrolled = this.scrolled.bind(this);
            this.settle = this.settle.bind(this);
            this.remeasure = () => this.measure(true);
            this.shown = () => this.set(0, true);
            scroll.addEventListener('scroll', this.scrolled, {passive: true});
            if (SCROLL_ENDS) scroll.addEventListener('scrollend', this.settle, {passive: true});
            this.media.addEventListener('change', this.remeasure);
            this.observer = new ResizeObserver(this.remeasure);
            for (const part of parts) { this.observer.observe(part, {box: 'border-box'}); part.addEventListener('focusin', this.shown); }
            this.measure();
        }
        destroy() {
            this.observer.disconnect();
            this.media.removeEventListener('change', this.remeasure);
            this.scroll.removeEventListener('scroll', this.scrolled);
            this.scroll.removeEventListener('scrollend', this.settle);
            clearTimeout(this.timer);
        }
        // steady: the wall is where the user left it, and the cards in view stay put; not when it was just placed (reset).
        measure(steady = false) {
            // Hidden with its view (Emby is showing a work): everything stays as it was left.
            if (!this.scroll.getClientRects().length) return;
            // offsetHeight rounds each row separately. Sum the border boxes
            // before rounding, without picking up the entrance transform.
            const height = this.media.matches ? Math.round(this.parts.reduce((sum, part) => {
                if (!part.getClientRects().length) return sum;
                return sum + parseFloat(getComputedStyle(part).height);
            }, 0)) : 0, before = this.height;
            if (height !== before) {
                this.height = height;
                Object.assign(this.scroll.style, {marginTop: height ? -height + 'px' : '', paddingTop: height ? height + 'px' : ''});
                this.placed(height);
                if (steady && before && height && this.scroll.scrollTop > 0) this.scroll.scrollTop += height - before;
                this.last = this.scroll.scrollTop;
            }
            this.set(Math.min(this.hidden, this.most()), false);
        }
        // As far as the top may go now: as far as the wall has scrolled, and no further than all of it.
        most() { return Math.min(this.height, Math.max(0, this.scroll.scrollTop)); }
        scrolled() {
            const scroll = this.scroll;
            // Past either end (iOS springs back from there), the wall has not moved.
            const at = Math.min(Math.max(scroll.scrollTop, 0), Math.max(0, scroll.scrollHeight - scroll.clientHeight)), moved = at - this.last;
            this.last = at;
            if (!this.height) return;
            // Which way the wall went last, by more than the finger's jitter as it lifts.
            this.drift = (Math.sign(moved) === Math.sign(this.drift) ? this.drift : 0) + moved;
            if (Math.abs(this.drift) >= 6) this.rising = this.drift < 0;
            const typing = Boolean(document.activeElement?.matches?.('.tw-search input'));
            this.set(typing ? 0 : Math.min(Math.max(this.hidden + moved, 0), this.most()), false);
            if (!SCROLL_ENDS) { clearTimeout(this.timer); this.timer = setTimeout(this.settle, 180); }
        }
        settle() {
            const most = this.most();
            if (this.hidden > 0 && this.hidden < most) this.set(this.rising ? 0 : most, true);
        }
        // The wall was put somewhere else at once (a visit comes back, the page was filled): the top stands as it was left.
        reset(hidden = 0) {
            this.measure();
            this.last = this.scroll.scrollTop;
            this.set(Math.min(hidden, this.most()), false);
        }
        // smooth: the top glides there; otherwise it is where the wall puts it.
        set(hidden, smooth) {
            // Cards are under the top (the wall's lead is empty).
            const over = this.height > 0 && this.scroll.scrollTop - hidden > 12;
            if (hidden === this.hidden && over === this.over && !smooth) return;
            Object.assign(this, {hidden, over});
            for (const part of [...this.parts, ...this.riders]) {
                part.classList.toggle('tw-tucking', smooth);
                if (this.parts.includes(part)) part.classList.toggle('tw-over', over);
                part.style.translate = hidden ? `0 ${-hidden}px` : '';
            }
        }
    }

    // ---- one library's page ---------------------------------------------------------

    const names = new Map();        // library id -> its name, learned from the links that lead here
    const kept = new Map();         // library -> what its page was showing when a work was opened from it
    let services = null;            // {router, manager, playback, original: {getRouteUrl, showItem}}
    const pages = new WeakMap();    // Emby's view element -> Page
    let showing = null;             // the page Emby is showing now
    const hintOf = enriched => enriched ? '片名、拼音、别名，也可以搜标签和制作公司' : '片名、拼音';
    const scheduleName = enriched => enriched ? '新番时间表' : '更新时间表';

    const prefs = {
        all() { try { return JSON.parse(localStorage.getItem(PREFS) || '{}') || {}; } catch { return {}; } },
        get(key) { return this.all()[key] || {}; },
        set(key, value) { const all = this.all(); all[key] = value; try { localStorage.setItem(PREFS, JSON.stringify(all)); } catch { /* no room: the choice lasts as long as the page */ } },
    };

    class Page {
        constructor(view) {
            ensureStyle();
            this.view = view;
            // The class also tells webAppearance.js that this page brings itself in. Emby may have
            // put the view in the document before this runs: what that script did to it by then is undone.
            view.classList.add('tigerest-wall-view');
            view.classList.remove('tigerest-page-pending', 'tigerest-page-enter');
            this.root = document.createElement('div');
            this.root.className = 'tgw';
            // The wall draws its own picture behind it: the page's shared one stays bare.
            this.root.setAttribute('data-tigerest-ambient-art', '');
            this.root.tabIndex = -1;
            this.root.innerHTML = '<div class="tw-ambient" aria-hidden="true"><i></i><i></i></div><div class="tw"><div class="tw-loading">正在读取片库…</div></div>';
            view.replaceChildren(this.root);
            this.app = this.root.querySelector('.tw');
            this.layers = [...this.root.querySelectorAll('.tw-ambient i')];
            Object.assign(this, {state: null, library: null, shelf: null, unsubscribe: null, current: null, wall: null, context: null, shown: [], model: null, answer: null, entrance: [], dealt: false,
                ambientAt: 0, ambientUrl: null, ambientTimer: 0, hoverTimer: 0, resting: null, peeked: null, peekedHtml: null, overviews: new Map(), sortBeforeSearch: null, active: false,
                left: null, restore: null, enterDue: false, tuck: null});
            this.root.addEventListener('click', event => this.click(event));
            // A right click, the menu key or a finger's long press on a work: Emby's own menu for it.
            this.root.addEventListener('contextmenu', event => this.contextmenu(event));
            this.root.addEventListener('keydown', event => this.keydown(event));
            this.root.addEventListener('input', event => { if (event.target.matches('.tw-search input')) this.typed(event.target.value); });
            this.root.addEventListener('change', event => { if (event.target.matches('.tw-sort')) { this.state.sort = event.target.value; this.remember(); this.refresh(); } });
            // The schedule's strip follows the pointer only once it has come to rest on an
            // entry, as the wall's does on a card. On its way down to the strip's buttons the
            // pointer crosses other entries, slowly at times: the strip keeps what it showed.
            const rest = (item, event) => {
                clearTimeout(this.hoverTimer);
                this.resting = {item, x: event.clientX, y: event.clientY};
                this.hoverTimer = setTimeout(() => { this.resting = null; if (item.isConnected) this.peekSchedule(Number(item.dataset.sc)); }, REST_MS);
            };
            this.root.addEventListener('pointerover', event => {
                const item = event.target.closest('[data-sc]');
                if (!item || event.pointerType === 'touch' || item === this.resting?.item || item.classList.contains('focus')) return;
                rest(item, event);
            });
            this.root.addEventListener('pointermove', event => {
                const resting = this.resting;
                if (resting && Math.hypot(event.clientX - resting.x, event.clientY - resting.y) > REST_DRIFT) rest(resting.item, event);
            });
            this.root.addEventListener('pointerout', event => {
                if (this.resting && !this.resting.item.contains(event.relatedTarget)) { clearTimeout(this.hoverTimer); this.resting = null; }
            });
            this.root.addEventListener('focusin', event => { const item = event.target.closest('[data-sc]'); if (item) this.peekSchedule(Number(item.dataset.sc)); });
            // A key, a press or the wheel ends the entrance there: it never holds the page back.
            // Not the press of a finger or a pen: iOS gives no click for a press under which the
            // page changed, and nothing of the entrance stands in the way of a tap. Their scroll
            // ends it (the press is cancelled, and no click is to come).
            for (const type of ['keydown', 'pointerdown', 'pointercancel', 'wheel']) this.root.addEventListener(type, event => {
                if (this.entrance.length && !(type === 'pointerdown' && event.pointerType && event.pointerType !== 'mouse')) this.settle();
            }, {capture: true, passive: true});
        }

        get api() { return services?.manager.currentApiClient?.() || null; }
        get store() { return A()?.instance || null; }
        // The name this library's records go by: server, user and library.
        get record() { return this.shelf?.key || ''; }
        find(selector) { return this.root.querySelector(selector); }
        // Keys reach the page through what has the focus: with nothing chosen, the page itself has it.
        hold() { if (this.active && !this.root.contains(document.activeElement)) this.root.focus({preventScroll: true}); }

        // Emby shows the page: for the first time, or again on the way back from a work.
        // options: refresh is false when Emby kept the page as it was left; back says
        // whether it is being returned to (not known on an Emby that does not tell).
        resume(params = {}, options = {}) {
            this.active = true;
            showing = this;
            document.body.classList.add('tigerest-wall-active');
            const id = String(params.parentId || '');
            if (options.refresh === false && this.library?.id === id && this.state && this.shelf?.live()) {
                // Everything is as it was left: only what changed meanwhile is read.
                const left = this.left, scroll = this.tuck?.scroll;
                if (left && scroll && Math.abs(scroll.scrollTop - left.top) > .5) { scroll.scrollTop = left.top; this.wall?.draw(); }
                if (left) this.tuck?.reset(left.tucked);
                this.shelf.refresh();
                this.hold();
                return;
            }
            this.open({id, type: TYPES.includes(params.type) ? params.type : '', name: names.get(id) || ''}, options.back !== false, params.page === 'schedule' ? 'schedule' : 'wall');
        }
        pause() {
            this.settle();
            // The wall's scroller, or the schedule's: the top of the page goes with either (Tuck).
            if (this.active) this.left = this.tuck ? {top: this.tuck.scroll.scrollTop, tucked: this.tuck.hidden} : null;
            this.active = false;
            // A menu the page was left under (Emby plays from it) may never answer: the keys are the wall's again when it is back.
            this.menuFor = null;
            this.filters?.close(false);
            // Only the page on show gives the window back to Emby: one that is dropped
            // later, behind another library's wall, leaves that wall its whole window.
            if (showing !== this) return;
            showing = null;
            document.body.classList.remove('tigerest-wall-active');
        }
        destroy() {
            this.pause();
            this.unsubscribe?.();
            this.wall?.destroy();
            this.tuck?.destroy();
            clearTimeout(this.ambientTimer); clearTimeout(this.hoverTimer); this.resting = null;
            this.view.classList.remove('tigerest-wall-view');
            this.root.remove();
        }
        // Back, before it leaves the page: out of the filter sheet, and from the schedule to the wall.
        back() {
            // Emby's menu is open over the page: Back closes that, and it is Emby's to do.
            if (this.menuFor) return false;
            if (this.filters) { this.filters.close(); return true; }
            // Opened as a page of its own, the schedule goes back to where it was opened from.
            if (this.state?.page !== 'schedule' || this.state.direct) return false;
            this.swap(() => { this.state.page = 'wall'; });
            return true;
        }

        // back: the page is being returned to, so what it showed when a work was opened from it comes back.
        // page: where a fresh visit starts (the home's 今日放送 opens the week).
        async open(library, back = true, page = 'wall') {
            const store = this.store, api = this.api;
            this.unsubscribe?.();
            this.wall?.destroy();
            this.tuck?.destroy();
            Object.assign(this, {library, shelf: null, unsubscribe: null, current: null, wall: null, tuck: null, model: null, answer: null, dealt: false, peeked: null, left: null, restore: null});
            if (!library.type && api && library.id) {
                // Opened by an address alone: ask what kind of library this is.
                try { const item = await api.getItem(api.getCurrentUserId(), library.id); library.type = item.CollectionType || ''; library.name ||= item.Name || ''; } catch { /* Emby's own page says what is wrong */ }
                if (this.library !== library) return;
            }
            const shelf = store && TYPES.includes(library.type) ? store.open(library) : null;
            // Switched off, or no library of shows or films: Emby's own page takes this one's place.
            if (!shelf) return this.original(true);
            const saved = back ? kept.get(shelf.key) : null, chosen = prefs.get(shelf.key);
            kept.delete(shelf.key);
            this.state = saved?.state || {page: page === 'schedule' && library.type === 'tvshows' ? 'schedule' : 'wall', view: chosen.view === 'list' ? 'list' : 'poster', sort: chosen.sort || 'recent', selection: {}, text: '', mine: false, all: false,
                tagMode: TAG_MODES.some(([value]) => value === chosen.tagMode) ? chosen.tagMode : 'one'};
            if (!saved) this.state.direct = this.state.page === 'schedule';
            this.restore = saved || null;
            this.shelf = shelf;
            this.unsubscribe = shelf.on(() => this.updated());
            this.mount();
            // A page that comes back is not brought in again: the poster flying back to it is the motion.
            // When the home is bringing the page in, its transition says when to start.
            if (this.enterDue || (!saved && !window.TigerestHomeTransitions?.busy)) this.enter();
            this.enterDue = false;
            this.hold();
            if (!library.name && api) api.getItem(api.getCurrentUserId(), library.id).then(item => {
                if (this.library !== library || !item?.Name) return;
                library.name = item.Name;
                names.set(library.id, item.Name);
                const name = this.find('.tw-brand b');
                if (name && this.state.page === 'wall') name.textContent = item.Name;
            }).catch(() => {});
        }

        // The library's own page in Emby, in this one's place: the wall is switched off or
        // cannot show this library. (3.3.6 has no button for it any more; 设置 → 新海报墙 turns the wall off.)
        original(replace = false) {
            const router = services?.router, library = this.library;
            if (!router || !library?.id) return;
            const url = services.original.getRouteUrl.call(router, {Id: library.id, Name: library.name, Type: 'CollectionFolder', CollectionType: library.type || undefined, IsFolder: true, ServerId: this.api?.serverId?.()});
            if (replace && typeof router.replaceState === 'function') router.replaceState(url, true); else router.show(url);
        }

        // The poster that flies back from a work's page asks for its card: it is brought
        // into view and named by the id it has on this wall; '' when the wall does not show it.
        // signal: the viewer has started to look around by themselves.
        async reveal(id, limit = 1500, signal = null) {
            const until = performance.now() + limit;
            while (this.active && !signal?.aborted && !this.wall && this.state?.page !== 'schedule' && performance.now() < until) await new Promise(done => setTimeout(done, 32));
            if (signal?.aborted) return '';
            const own = this.shelf?.index?.byId.has(String(id)) ? String(id) : this.shelf?.hidden?.[String(id)] || '';
            const at = this.wall && own ? this.shown.findIndex(entry => entry.card.id === own) : -1;
            if (at < 0) return '';
            this.wall.setFocus(at, true);
            return own;
        }

        // ---- what the index gives this page ----

        derive() {
            const index = this.shelf.index, Search = window.TigerestLibrarySearch;
            if (this.current?.index === index) return this.current;
            let titles = null;
            if (Search?.TitleIndex) {
                const items = [];
                for (const card of index.cards) {
                    items.push({Id: card.id, Type: card.kind === 'movie' ? 'Movie' : 'Series', Name: card.name, OriginalTitle: card.original});
                    // The backend's other names find the card too: each is one more line of the index.
                    if (index.enriched) (card.aliases || []).forEach((alias, at) => { if (alias !== card.name && alias !== card.original) items.push({Id: card.id + '|' + at, Type: 'Series', Name: alias}); });
                }
                titles = Search.TitleIndex.fromItems(items);
            }
            // Until every episode is read nobody knows what is being followed: those shortcuts wait.
            const presets = A().presets(index).filter(preset => index.complete || !preset.selection?.my);
            // A choice the newer index has no option for is dropped.
            const selection = this.state.selection;
            for (const key of Object.keys(selection)) {
                const facet = index.facets.find(candidate => candidate.key === key), valid = facet ? selection[key].filter(value => facet.index.has(value)) : [];
                if (valid.length) selection[key] = valid; else delete selection[key];
            }
            this.narrowTags(selection, this.tagMode());
            return this.current = {index, titles, presets, episodes: index.complete ? index.cards.reduce((sum, card) => sum + (card.kind === 'series' ? card.count : 0), 0) : 0};
        }

        searchAllowed() {
            const term = this.state.text.trim(), current = this.current;
            if (!term) return null;
            const allowed = new Map();
            if (current.titles) {
                for (const position of current.titles.search(term, {limit: 20000})) {
                    const id = current.titles.ids[position].split('|')[0];
                    if (!allowed.has(id)) allowed.set(id, allowed.size);
                }
            } else {
                const low = term.toLowerCase();
                for (const card of current.index.cards) if ((card.name + ' ' + (card.original || '')).toLowerCase().includes(low)) allowed.set(card.id, allowed.size);
            }
            return allowed;
        }

        // Typing a tag, a studio or a director offers it as a filter.
        suggestions(index) {
            const term = this.state.text.trim().toLowerCase(), out = [];
            if (!term) return out;
            for (const key of ['tag', 'studio', 'director']) {
                const facet = index.facets.find(candidate => candidate.key === key);
                if (!facet) continue;
                const chosen = this.state.selection[key] || [];
                const hits = facet.options.filter(option => option.label.toLowerCase().includes(term) && !chosen.includes(option.value));
                hits.sort((a, b) => (a.label.toLowerCase() === term ? 0 : 1) - (b.label.toLowerCase() === term ? 0 : 1));
                for (const option of hits.slice(0, 2)) out.push({facet, value: option.value});
            }
            return out.slice(0, 4);
        }

        sortsFor(index) {
            const list = A().SORTS.filter(rule => !rule.enriched || index.enriched).map(rule => ({value: rule.value, label: rule.value === 'premiere' && index.type !== 'tvshows' ? '上映时间' : rule.value === 'score' && !index.enriched ? '评分（TMDB）' : rule.label}));
            if (this.state.text.trim()) list.unshift({value: 'match', label: '匹配度'});
            return list;
        }

        image(poster, width) {
            const api = this.api;
            if (!poster || !api) return '';
            try { return api.getImageUrl(poster.id, {type: 'Primary', maxWidth: width, tag: poster.tag, quality: 90}); } catch { return ''; }
        }

        // ---- drawing ----

        // The shelf has something new: its first cards, every episode read, the backend's answer, or what changed.
        updated() {
            const shelf = this.shelf;
            if (!shelf) return;
            if (!shelf.index) return this.mount();
            if (!this.wall && this.state.page === 'wall') return this.mount();
            if (this.state.page === 'schedule') return this.mountSchedule(true);
            this.refresh(true);
        }

        mount() {
            this.filters?.close(false);
            const shelf = this.shelf;
            this.wall?.destroy();
            this.tuck?.destroy();
            this.wall = this.tuck = null;
            if (!shelf.index) {
                // Nothing to show yet: the top of the page stands, the wall waits for its first cards.
                this.app.innerHTML = this.topHtml(null) + (shelf.error
                    ? `<div class="tw-loading">读不到这个片库：${esc(shelf.error)}<br><button data-act="retry">重试</button></div>`
                    : '<div class="tw-loading">正在读取片库…</div>');
                return;
            }
            const index = this.derive().index, state = this.state;
            if (state.page === 'schedule' && index.type !== 'tvshows') state.page = 'wall';
            if (state.page === 'schedule') return this.mountSchedule(false);
            this.app.innerHTML = this.topHtml(index)
                + '<div class="tw-body"><aside class="tw-rail"></aside><main class="tw-main"><div class="tw-presets"></div><div class="tw-chips"></div><div class="tw-listhead"></div>'
                + '<div class="tw-scroll"><div class="tw-canvas"></div></div><div class="tw-strip empty"></div></main></div>';
            this.find('.tw-search input').value = state.text;
            const wall = this.wall = new Wall(this.find('.tw-scroll'), this.find('.tw-canvas'), {peek: entry => this.peek(entry), open: entry => this.openWork(entry)});
            this.tuck = new Tuck(wall.scroll, ['.tw-top', '.tw-presets', '.tw-chips', '.tw-listhead'].map(selector => this.find(selector)), height => { wall.inset = height; wall.draw(); });
            // Back where the page was when a work was opened from it, the top of the page as it was too.
            const restore = this.restore;
            this.restore = null;
            this.refresh(false, restore?.scroll !== undefined ? {top: restore.scroll, focus: restore.focus} : null);
            this.tuck.reset(restore?.tucked || 0);
            if (this.dealt === 'due') this.deal();
            this.hold();
        }

        // How many works, and whether the episodes are all read (or failed to be: then a way to try again).
        countHtml(index) {
            if (index.complete) return `${index.cards.length} 部${this.current?.episodes ? ` · ${this.current.episodes} 集` : ''}`;
            if (this.shelf?.failed) return `${index.cards.length} 部 · 集数没有读完 <button class="tw-retry" data-act="retry" title="${esc(this.shelf.error)}">重试</button>`;
            return `${index.cards.length} 部 · 正在读取集数`;
        }

        topHtml(index) {
            const library = this.library, current = this.current;
            const count = !index ? '' : this.countHtml(index);
            const back = '<button class="tw-back" data-act="back" title="返回" aria-label="返回"><svg width="16" height="16" viewBox="0 0 16 16"><path d="M10 3L5 8l5 5" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg></button>';
            if (!index) return `<header class="tw-top">${back}<div class="tw-brand"><small>Library</small><b>${esc(library.name)}</b><span></span></div><div class="tw-tools">${HOST_ACTIONS}</div></header>`;
            return `<header class="tw-top">${back}<div class="tw-brand"><small>Library</small><b>${esc(library.name)}</b><span>${count}</span></div>
                <label class="tw-search"><svg width="16" height="16" viewBox="0 0 16 16"><circle cx="7" cy="7" r="5" fill="none" stroke="currentColor" stroke-width="1.6"/><path d="M11 11l4 4" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/></svg>
                    <input type="search" autocomplete="off" spellcheck="false" placeholder="${hintOf(index.enriched)}"><kbd>/</kbd></label>
                <div class="tw-tools"><select class="tw-sort" title="排序"></select>
                    <span class="tw-seg"><button data-view="poster" title="海报" aria-label="海报"><svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true"><rect x="2" y="2" width="5" height="5" rx="1.2" fill="none" stroke="currentColor" stroke-width="1.5"/><rect x="9" y="2" width="5" height="5" rx="1.2" fill="none" stroke="currentColor" stroke-width="1.5"/><rect x="2" y="9" width="5" height="5" rx="1.2" fill="none" stroke="currentColor" stroke-width="1.5"/><rect x="9" y="9" width="5" height="5" rx="1.2" fill="none" stroke="currentColor" stroke-width="1.5"/></svg><span>海报</span></button><button data-view="list" title="列表" aria-label="列表"><svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true"><path d="M5.5 3.5h8M5.5 8h8M5.5 12.5h8" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/><circle cx="2.6" cy="3.5" r="1" fill="currentColor"/><circle cx="2.6" cy="8" r="1" fill="currentColor"/><circle cx="2.6" cy="12.5" r="1" fill="currentColor"/></svg><span>列表</span></button></span>
                    ${index.type === 'tvshows' ? `<button class="tw-link" data-page="schedule"><svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true"><rect x="2" y="3" width="12" height="11" rx="2" fill="none" stroke="currentColor" stroke-width="1.5"/><path d="M2 6.5h12M5.5 1.5v3M10.5 1.5v3" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/></svg>${scheduleName(index.enriched)}</button>` : ''}${HOST_ACTIONS}</div></header>`;
        }

        // Filters, order or search changed, or (keep) the same view has newer data.
        // place: where an earlier visit left the wall, to stand there again.
        refresh(keep = false, place = null) {
            const index = this.derive().index, state = this.state, wall = this.wall;
            if (!wall) return;
            const sorts = this.sortsFor(index);
            if (!sorts.some(rule => rule.value === state.sort)) state.sort = sorts[0].value === 'match' ? 'match' : 'recent';
            const allowed = this.searchAllowed(), result = A().query(index, state.selection, allowed, tagModes(this.tagMode()));
            const list = state.sort === 'match' && allowed ? result.list.sort((a, b) => allowed.get(a.card.id) - allowed.get(b.card.id)) : A().sort(result.list, state.sort, {enriched: index.enriched, selection: state.selection});
            this.shown = list;
            const context = this.context = {index, failed: Boolean(this.shelf?.failed), selection: state.selection, tagMode: this.tagMode(), text: state.text.trim(), total: list.length, posterWidth: 300, image: (poster, width) => this.image(poster, width)};
            const groupOf = state.sort === 'premiere' && state.view === 'poster' ? entry => A().groupOf(entry.premiere || '') : null;
            this.find('.tw-rail').innerHTML = railHtml(context, result.counts);
            this.find('.tw-chips').innerHTML = chipsHtml(context, this.suggestions(index));
            this.filters?.sync();
            const chosen = JSON.stringify(Object.entries(state.selection).filter(([, values]) => values.length).sort());
            const same = preset => !state.text.trim() && state.sort === preset.sort && JSON.stringify(Object.entries(preset.selection).sort()) === chosen;
            this.find('.tw-presets').innerHTML = this.current.presets.map(preset => `<button class="tw-preset${!preset.random && same(preset) ? ' on' : ''}${preset.count === undefined ? ' bare' : ''}" data-preset="${preset.key}">${esc(preset.label)}${preset.count !== undefined ? `<em>${preset.count}</em>` : ''}</button>`).join('');
            this.find('.tw-sort').innerHTML = sorts.map(rule => `<option value="${rule.value}"${rule.value === state.sort ? ' selected' : ''}>${esc(rule.label)}</option>`).join('');
            for (const button of this.root.querySelectorAll('[data-view]')) button.classList.toggle('on', button.dataset.view === state.view);
            const head = this.find('.tw-listhead');
            head.className = 'tw-listhead' + (state.view === 'list' ? ' on' : '');
            head.innerHTML = state.view === 'list' ? listHead(state.sort, sorts) : '';
            const count = this.find('.tw-brand span');
            if (count) count.innerHTML = this.countHtml(index);
            const search = this.find('.tw-search input'), link = this.find('.tw-link[data-page="schedule"]');
            if (search) search.placeholder = hintOf(index.enriched);
            // Only the words change; the calendar before them stays.
            if (link) link.lastChild.textContent = scheduleName(index.enriched);
            wall.set(list, {view: state.view, groupOf, empty: index.cards.length ? '' : '这个片库里还没有作品。'}, context, keep, place);
            if (list.length) this.peek(list[Math.max(0, wall.focus)], keep);
            else { const strip = this.find('.tw-strip'); strip.className = 'tw-strip empty'; strip.textContent = ''; this.peeked = null; this.ambient(''); }
        }

        // The poster that has the focus, far out of focus, behind the whole page. Two
        // layers take turns, so one picture fades into the next; a pointer sweeping
        // across the wall only changes it where it comes to rest.
        ambient(url) {
            clearTimeout(this.ambientTimer);
            this.ambientTimer = setTimeout(() => {
                if (url === this.ambientUrl || this.layers.length < 2) return;
                this.ambientUrl = url;
                const swap = () => {
                    if (this.ambientUrl !== url) return;
                    const last = this.layers[this.ambientAt], next = this.layers[this.ambientAt ^= 1];
                    next.style.backgroundImage = url ? `url("${url}")` : '';
                    next.classList.toggle('on', Boolean(url));
                    last.classList.remove('on');
                };
                if (!url) return swap();
                const image = new Image();
                image.onload = swap;
                image.src = url;
            }, 260);
        }

        peek(entry, quiet = false) {
            const strip = this.find('.tw-strip');
            if (!strip || !entry) return;
            const card = entry.card, index = this.context.index;
            // Newer data for the card the strip is already about: nothing to draw again unless it says something else.
            const html = stripHtml(entry, this.context, this.overviews.get(card.id) || '');
            if (quiet && this.peeked?.card.id === card.id && this.peekedHtml === html) return;
            this.peeked = entry;
            this.peekedHtml = html;
            strip.className = 'tw-strip';
            strip.innerHTML = html;
            this.ambient(this.image(A().posterOf(card, entry.season), 100));
            // Without the backend's summary Emby's own is fetched for the card in view.
            if (!(index.enriched && card.summary) && !this.overviews.has(card.id)) this.overview(card);
        }
        overview(card) {
            const api = this.api;
            if (!api) return;
            this.overviews.set(card.id, '');
            api.getItem(api.getCurrentUserId(), card.id).then(item => {
                const text = String(item?.Overview || '').replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim();
                this.overviews.set(card.id, text);
                const summary = this.peeked?.card.id === card.id ? this.find('.tw-strip-summary') : null;
                if (summary && text) { summary.textContent = text; this.peekedHtml = null; }
            }).catch(() => this.overviews.delete(card.id));
        }

        // ---- the schedule ----

        mountSchedule(keep) {
            const index = this.derive().index, state = this.state, store = this.store;
            const draw = () => {
                if (this.state.page !== 'schedule' || this.current?.index !== index) return;
                const old = this.find('.sc-grid'), top = keep ? old?.scrollTop || 0 : 0, left = keep ? old?.scrollLeft || 0 : null;
                // The top of the page as the schedule had it (Tuck), and how far down the days began then.
                const tucked = keep ? this.tuck?.hidden || 0 : 0, before = this.tuck?.height || 0;
                this.tuck?.destroy();
                const answer = index.enriched ? this.answer : null;
                this.context = {index, selection: {}, text: '', total: 0, posterWidth: 300, image: (poster, width) => this.image(poster, width)};
                this.model = A().schedule(index, answer, {mine: state.mine, all: state.all});
                const today = index.clock.today, month = Math.floor((Number(today.slice(5, 7)) - 1) / 3) * 3 + 1;
                const picture = entry => entry.card ? this.image(entry.poster, 100) : store.imageUrl(entry.subjectId) || '';
                this.app.innerHTML = `<header class="tw-top${state.direct ? ' direct' : ''}"><button class="tw-back" ${state.direct ? 'data-act="back" title="返回" aria-label="返回"' : 'data-page="wall" title="回海报墙" aria-label="回海报墙"'}><svg width="16" height="16" viewBox="0 0 16 16"><path d="M10 3L5 8l5 5" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg></button>
                    <div class="tw-brand"><small>On air</small><b>${scheduleName(index.enriched)}</b><span>${esc(today.slice(0, 4) + ' ' + (A().SEASON_NAMES[month] || ''))}</span></div>
                    <div class="tw-tools"><div class="sc-actions"><button class="tw-toggle${state.mine ? ' on' : ''}" aria-pressed="${state.mine}" data-toggle="mine">只看我在追的</button>
                    ${answer ? `<button class="tw-toggle${state.all ? ' on' : ''}" aria-pressed="${state.all}" data-toggle="all">展示全部当季新番</button>` : ''}
                    <button class="tw-toggle" data-page="wall">回海报墙</button></div>${HOST_ACTIONS}</div></header>`
                    + scheduleHtml(this.model, picture) + '<div class="tw-strip empty">选中一部，这里显示它的资料</div>';
                const grid = this.find('.sc-grid');
                // On a phone the bar and the summary go away with the days, and the days' names stay right below them.
                this.tuck = new Tuck(grid, [this.find('.tw-top'), this.find('.sc-summary')], undefined, grid.querySelectorAll('.sc-day h3'));
                if (keep) { grid.scrollTop = top && top - before + this.tuck.height; grid.scrollLeft = left; }
                else if (grid.scrollWidth > grid.clientWidth + 1) {
                    // Today in the middle: sideways only, the days beginning where they are, below the top of the page.
                    const day = this.find('.sc-day.today')?.getBoundingClientRect(), port = grid.getBoundingClientRect();
                    if (day) grid.scrollLeft += day.left + day.width / 2 - port.left - grid.clientLeft - grid.clientWidth / 2;
                }
                this.tuck.reset(tucked);
            };
            this.wall?.destroy();
            this.wall = null;
            draw();
            // The backend's list for this quarter, when there is one and it was not asked for yet.
            if (index.enriched && !this.answer) Promise.resolve(store.schedule()).then(answer => { if (answer && !this.answer) { this.answer = answer; keep = true; draw(); } }).catch(() => {});
        }

        peekSchedule(at) {
            const entry = this.model?.entries[at], strip = this.find('.tw-strip');
            if (!entry || !strip || this.state.page !== 'schedule') return;
            for (const node of this.root.querySelectorAll('.sc-item.focus')) node.classList.remove('focus');
            this.find(`[data-sc="${at}"]`)?.classList.add('focus');
            strip.className = 'tw-strip';
            if (entry.card) {
                const pair = {card: entry.card, season: entry.season};
                this.peeked = pair;
                strip.innerHTML = stripHtml(pair, this.context, this.overviews.get(entry.card.id) || '');
                this.ambient(this.image(entry.poster, 100));
                if (!(this.context.index.enriched && entry.card.summary) && !this.overviews.has(entry.card.id)) this.overview(entry.card);
            } else {
                // The schedule's own entry carries what the backend knows of a title the library does not hold.
                const subject = this.answer?.items.find(item => String(item.subject) === entry.subjectId) || this.store.worksFor()?.subjects?.[entry.subjectId], image = this.store.imageUrl(entry.subjectId);
                this.peeked = null;
                strip.innerHTML = subject ? stripSubject(subject, entry, image) : `<div class="tw-strip-main"><div class="tw-strip-title"><b>${esc(entry.title)}</b></div></div><div class="tw-strip-side"><div class="tw-strip-progress">片库里没有这部</div></div>`;
                this.ambient(image || '');
            }
        }

        // ---- the entrance ----
        // Played on coming into a library or the schedule; never on a filter change,
        // and never on the way back from a detail page, where the poster's own flight
        // is the motion. The parts arrive in the order the eye reads the page: the
        // name, the filters from the left, the shortcuts from the right, then the
        // cards dealt in and the info strip from below. Everything fills backwards
        // and only moves and fades, so the page under it is whole from the first frame.

        settle() {
            for (const animation of this.entrance.splice(0)) { try { animation.finish(); } catch { /* its element is gone */ } }
            this.wall?.entered();
        }
        moving() { return !still() && typeof this.app.animate === 'function'; }
        enter() {
            // Asked for before Emby has shown the page: played when it is.
            if (!this.state) return void (this.enterDue = true);
            this.settle();
            // Cards that are not here yet are dealt when they come.
            this.dealt = this.wall || this.state.page === 'schedule' ? true : 'due';
            if (!this.moving()) return;
            const list = [], app = this.app, ambient = this.find('.tw-ambient');
            if (ambient) list.push(ambient.animate([{opacity: 0}, {opacity: 1}], {duration: 700, easing: 'ease-out', fill: 'backwards'}));
            const slide = (selector, from, {duration, delay, step = 0, most = 12}) => app.querySelectorAll(selector).forEach((node, at) => list.push(
                node.animate([{opacity: 0, transform: from, easing: SOFT}, {opacity: 1, transform: 'translate3d(0,0,0)'}], {duration, delay: delay + Math.min(at, most) * step, fill: 'backwards'})));
            const brand = app.querySelector('.tw-brand');
            try { if (brand) list.push(brand.animate([{transform: 'scaleY(0)'}, {transform: 'scaleY(1)'}], {duration: 460, easing: SOFT, fill: 'backwards', pseudoElement: '::before'})); } catch { /* an engine that cannot animate the bar leaves it standing */ }
            slide('.tw-back', 'translate3d(-16px,0,0)', {duration: 420, delay: 0});
            slide('.tw-brand > *', 'translate3d(-30px,0,0)', {duration: 480, delay: 40, step: 60});
            slide('.tw-search', 'translate3d(0,-12px,0)', {duration: 440, delay: 100});
            slide('.tw-tools > *', 'translate3d(16px,0,0)', {duration: 420, delay: 150, step: 40});
            slide('.tw-rail > .tw-facet', 'translate3d(-28px,0,0)', {duration: 460, delay: 90, step: 42, most: 9});
            slide('.tw-preset', 'translate3d(24px,0,0)', {duration: 420, delay: 130, step: 36});
            slide('.tw-chips, .tw-listhead.on, .sc-summary, .sc-loose', 'translate3d(0,8px,0)', {duration: 380, delay: 220});
            slide('.sc-day', 'translate3d(0,34px,0)', {duration: 500, delay: 120, step: 48});
            slide('.tw-strip', 'translate3d(0,44px,0)', {duration: 520, delay: 240});
            if (this.wall) list.push(...this.wall.enter());
            this.play(list);
        }
        // The first cards came after the rest of the page had made its entrance.
        deal() {
            this.dealt = true;
            if (!this.wall || !this.moving()) return;
            const list = [];
            const slide = (selector, from, {duration, delay, step = 0, most = 12}) => this.app.querySelectorAll(selector).forEach((node, at) => list.push(
                node.animate([{opacity: 0, transform: from, easing: SOFT}, {opacity: 1, transform: 'translate3d(0,0,0)'}], {duration, delay: delay + Math.min(at, most) * step, fill: 'backwards'})));
            slide('.tw-search', 'translate3d(0,-12px,0)', {duration: 440, delay: 0});
            slide('.tw-tools > *', 'translate3d(16px,0,0)', {duration: 420, delay: 30, step: 40});
            slide('.tw-rail > .tw-facet', 'translate3d(-28px,0,0)', {duration: 460, delay: 0, step: 42, most: 9});
            slide('.tw-preset', 'translate3d(24px,0,0)', {duration: 420, delay: 30, step: 36});
            slide('.tw-strip', 'translate3d(0,44px,0)', {duration: 520, delay: 140});
            list.push(...this.wall.enter());
            this.play([...this.entrance, ...list]);
        }
        play(list) {
            this.entrance = list;
            Promise.allSettled(list.map(animation => animation.finished)).then(() => { if (this.entrance === list) this.settle(); });
        }
        // For the home's transition: resolves when the first cards are drawn, or when the time is up.
        drawn(limit) {
            return new Promise(resolve => {
                const started = performance.now(), check = () => this.wall?.shown.size || this.state?.page === 'schedule' || performance.now() - started >= limit ? resolve() : setTimeout(check, 16);
                check();
            });
        }

        // One page out, the next one in: between the wall and the schedule.
        swap(change) {
            this.settle();
            const turn = () => { change(); this.dealt = true; this.mount(); };
            if (!this.moving()) return turn();
            const out = this.app.animate([{opacity: 1, transform: 'none'}, {opacity: 0, transform: 'scale(.985)'}], {duration: 150, easing: 'cubic-bezier(.4,0,1,1)', fill: 'forwards'});
            // A window that is not being drawn never finishes an animation: do not wait on it for long.
            Promise.race([out.finished.catch(() => {}), new Promise(done => setTimeout(done, 320))]).then(() => { turn(); out.cancel(); this.enter(); });
        }

        // ---- what the user does ----

        remember() { if (this.record) prefs.set(this.record, {sort: this.state.sort === 'match' ? this.sortBeforeSearch || 'recent' : this.state.sort, view: this.state.view, tagMode: this.tagMode()}); }
        tagMode() { return this.state?.tagMode || 'one'; }
        // From several tags back to one: the one chosen last stays.
        narrowTags(selection, mode) { if (mode === 'one' && selection.tag?.length > 1) selection.tag = selection.tag.slice(-1); }

        typed(value) {
            const state = this.state, had = Boolean(state.text.trim());
            state.text = value;
            const has = Boolean(state.text.trim());
            if (has && !had) { this.sortBeforeSearch = state.sort; state.sort = 'match'; }
            if (!has && had && state.sort === 'match') state.sort = this.sortBeforeSearch || 'recent';
            this.refresh();
        }

        // The rail is immediate. Only the full editor owns a draft; both
        // paths share the index's season, tag and search semantics.
        openFilters(key, trigger, pointer = false) {
            if (this.filters || !this.wall || !this.current.index.facets.length) return;
            const state = this.state, dialog = document.createElement('dialog'), pageSize = 48;
            let draft = Object.fromEntries(Object.entries(state.selection).map(([name, values]) => [name, values.slice()]));
            let draftMode = this.tagMode();
            let group, result, page = 0;
            dialog.className = 'tw-filters';
            dialog.setAttribute('aria-labelledby', 'tw-filters-title');
            dialog.innerHTML = '<header><strong id="tw-filters-title"></strong><button aria-label="关闭筛选" data-filter-close>×</button></header>'
                + '<div class="tw-filter-body"><nav aria-label="筛选分组"></nav><section>'
                + '<h3><span></span><small></small><button data-filter-clear>清除此组</button></h3><div class="tw-filter-mode" hidden></div>'
                + '<input type="search" autocomplete="off" spellcheck="false"><div class="tw-filter-options"></div>'
                + '<div class="tw-filter-pages" hidden><button data-filter-prev>上一页</button><span></span><button data-filter-next>下一页</button></div>'
                + '</section></div><footer><button data-filter-reset>重置条件</button><button data-filter-apply aria-live="polite"></button></footer>';
            const find = selector => dialog.querySelector(selector);
            const input = find('input'), nav = find('nav'), list = find('.tw-filter-options'), pages = find('.tw-filter-pages'), modes = find('.tw-filter-mode');
            find('strong').textContent = '筛选' + (this.library.name || '媒体库');
            const drawOptions = () => {
                const term = input.value.trim().toLowerCase(), counts = result.counts.get(group.key);
                const chosen = new Set(draft[group.key]), options = [];
                // Search all names, but materialize just one page even for a
                // studio or director index with thousands of entries.
                group.options.forEach((option, at) => {
                    if (!term || (option.label + ' ' + (option.hint || '')).toLowerCase().includes(term)) options.push(at);
                });
                const count = Math.ceil(options.length / pageSize);
                page = Math.max(0, Math.min(page, count - 1));
                pages.hidden = count <= 1;
                find('[data-filter-prev]').disabled = page === 0;
                find('[data-filter-next]').disabled = page + 1 >= count;
                pages.querySelector('span').textContent = (page + 1) + ' / ' + count;
                list.innerHTML = options.slice(page * pageSize, (page + 1) * pageSize).map(at => {
                    const option = group.options[at], on = chosen.has(option.value);
                    const label = esc(option.label + (option.hint ? ' ' + option.hint : ''));
                    return '<button data-option="' + esc(option.value) + '" aria-pressed="' + on + '" title="' + label + '">'
                        + '<span>' + label + '</span><em>' + counts[at] + '</em></button>';
                }).join('') || '<p>没有匹配的选项</p>';
            };
            const sync = () => {
                const index = this.current.index;
                if (!index.facets.length) { close(); return; }
                // An index refresh can remove a group while a draft is open.
                for (const name of Object.keys(draft)) {
                    const facet = index.facets.find(item => item.key === name);
                    draft[name] = draft[name].filter(value => facet?.index.has(value));
                    if (!draft[name].length) delete draft[name];
                }
                group = index.facets.find(item => item.key === key) || index.facets[0];
                key = group.key;
                result = A().query(index, draft, this.searchAllowed(), tagModes(draftMode));
                nav.innerHTML = index.facets.map(item => {
                    const count = draft[item.key]?.length;
                    return '<button data-filter-group="' + esc(item.key) + '" aria-pressed="' + (item === group) + '">' + esc(item.label)
                        + (count ? '<em>' + count + '</em>' : '') + '</button>';
                }).join('');
                find('h3 span').textContent = group.label;
                const tags = group.key === 'tag';
                find('h3 small').textContent = tags ? '' : group.note || '';
                modes.hidden = !tags;
                modes.innerHTML = tags ? modeHtml(draftMode, 'data-filter-mode') : '';
                find('[data-filter-clear]').disabled = !draft[key]?.length;
                find('[data-filter-reset]').disabled = !Object.keys(draft).length;
                find('[data-filter-apply]').textContent = '查看 ' + result.list.length + ' 部';
                input.placeholder = '搜索' + group.label;
                input.setAttribute('aria-label', input.placeholder);
                drawOptions();
            };
            const close = (refocus = true, pointer = false) => {
                if (this.filters?.close !== close) return;
                this.filters = null;
                if (dialog.open) dialog.close();
                dialog.remove();
                if (!refocus) return;
                const target = trigger.isConnected ? trigger : this.find(matchMedia(NARROW).matches ? '.tw-filter-button' : '.tw-all-filters');
                // Closed by a tap or a click, the opener takes the focus back unringed:
                // WebKit would ring it (seen on iPad), Chromium already leaves it bare.
                // Escape, the keyboard and a remote keep the ring on the way back.
                target?.focus(pointer ? {preventScroll: true, focusVisible: false} : {preventScroll: true});
            };
            const revealGroup = () => nav.querySelector('[aria-pressed=true]')?.scrollIntoView({block: 'nearest', inline: 'nearest'});
            input.addEventListener('input', () => { page = 0; drawOptions(); list.scrollTop = 0; });
            dialog.addEventListener('cancel', event => { event.preventDefault(); close(); });
            dialog.addEventListener('keydown', event => {
                event.stopPropagation();
                if (event.key === 'Escape' && !event.isComposing) { event.preventDefault(); close(); }
            });
            dialog.addEventListener('click', event => {
                event.stopPropagation();
                const pointer = event.detail > 0;
                if (event.target === dialog) {
                    const box = dialog.getBoundingClientRect();
                    if (event.clientX < box.left || event.clientX > box.right || event.clientY < box.top || event.clientY > box.bottom) close(true, pointer);
                    return;
                }
                const button = event.target.closest('button');
                if (!button || button.disabled) return;
                const set = button.dataset;
                if ('filterClose' in set) return close(true, pointer);
                if ('filterApply' in set) {
                    if (!this.active || this.state !== state || state.page !== 'wall') return close(false);
                    state.selection = draft;
                    state.tagMode = draftMode;
                    this.remember();
                    this.refresh();
                    return close(true, pointer);
                }
                if ('filterNext' in set || 'filterPrev' in set) {
                    page += 'filterNext' in set ? 1 : -1;
                    drawOptions(); list.scrollTop = 0;
                    return;
                }
                if (set.filterMode) {
                    draftMode = set.filterMode;
                    this.narrowTags(draft, draftMode);
                    sync();
                    modes.querySelector(`[data-filter-mode="${draftMode}"]`)?.focus({preventScroll: true});
                    return;
                }
                if (set.option !== undefined) {
                    if (!this.toggle(key, set.option, 'toggle', draft, draftMode)) return;
                    sync();
                    Array.from(list.children).find(item => item.dataset.option === set.option)?.focus({preventScroll: true});
                    return;
                }
                if (set.filterGroup) key = set.filterGroup;
                else if ('filterClear' in set) delete draft[key];
                else if ('filterReset' in set) draft = {};
                else return;
                input.value = ''; page = 0; sync(); list.scrollTop = 0;
                const selected = nav.querySelector('[aria-pressed=true]');
                if (set.filterGroup) selected?.focus({preventScroll: true});
                revealGroup();
            });
            this.filters = {close, sync};
            this.root.append(dialog);
            sync();
            dialog.showModal();
            // showModal focuses ×. After a tap or a click WebKit rings it, and on a
            // phone a ringed × reads as a chosen state, so the panel holds the focus
            // instead: Tab still reaches × first and Escape closes as before. From
            // the keyboard or a remote (a click with no count) × keeps it, ring and all.
            if (pointer) { dialog.tabIndex = -1; dialog.focus({preventScroll: true}); }
            revealGroup();
            if (!still()) dialog.animate([{opacity: 0, transform: 'translateY(10px)'}, {opacity: 1, transform: 'none'}],
                {duration: 170, easing: 'cubic-bezier(.2,.8,.2,1)'});
        }

        // A tag typed in the search or picked on a work's strip is added the same way:
        // in place of the chosen one while tags go one at a time.
        toggle(key, value, mode, selection = this.state.selection, tagMode = this.tagMode()) {
            const facet = this.current.index.facets.find(candidate => candidate.key === key);
            if (!facet || !facet.index.has(value)) return false;
            const chosen = selection[key] || [], has = chosen.includes(value), single = facet.single || (key === 'tag' && tagMode === 'one');
            if (mode === 'add') { if (!has) selection[key] = single ? [value] : [...chosen, value]; }
            else if (has) selection[key] = chosen.filter(one => one !== value);
            else selection[key] = single ? [value] : [...chosen, value];
            if (!selection[key].length) delete selection[key];
            return true;
        }

        item(card) {
            return {Id: card.id, Name: card.name, Type: card.kind === 'movie' ? 'Movie' : 'Series', IsFolder: card.kind !== 'movie', ServerId: this.api?.serverId?.(), PrimaryImageAspectRatio: 2 / 3};
        }
        // On a card, a line of the list or a work of the schedule that the library holds.
        contextmenu(event) {
            const card = event.target.closest?.('.tw-canvas [data-at]'), slot = card ? null : event.target.closest?.('[data-sc]');
            const entry = card ? this.shown[Number(card.dataset.at)] : slot && !slot.dataset.facet ? this.model?.entries[Number(slot.dataset.sc)] : null;
            if (!entry?.card || typeof window.Emby?.importModule !== 'function') return;
            event.preventDefault();
            if (card) this.wall?.setFocus(Number(card.dataset.at), false);
            void this.menu(entry.card, card || slot, event);
        }
        // Emby's own menu for a work, the one a card of its library pages opens: play, mark as watched,
        // favourite, edit the metadata and the pictures, identify, refresh, delete, whatever this server
        // lets this user do. The item is read afresh, for the menu is made from what the server says of it.
        async menu(card, anchor, event) {
            const api = this.api, shelf = this.shelf;
            if (!api || this.menuFor) return;
            // The hold belongs to this menu alone: an older one that answers late does not lift it.
            const mine = this.menuFor = {id: card.id};
            let did = null;
            try {
                const [item, loaded, user] = await Promise.all([api.getItem(api.getCurrentUserId(), card.id), window.Emby.importModule('./modules/itemcontextmenu.js'),
                    typeof api.getCurrentUser === 'function' ? api.getCurrentUser() : null]);
                const menu = typeof loaded?.show === 'function' ? loaded : loaded?.default;
                if (typeof menu?.show !== 'function' || !this.active || this.shelf !== shelf) return;
                // Where the pointer is; the menu key gives no place, and the menu opens by the card.
                const pointed = event && (event.clientX || event.clientY);
                did = await menu.show({items: [item], play: true, queue: true, playAllFromHere: false, queueAllFromHere: false, user, programInfo: true, positionTo: anchor, positionY: 'bottom', positionX: 'after',
                    ...(pointed ? {positionClientX: event.clientX, positionClientY: event.clientY} : {})});
            } catch (error) {
                // Closed without a choice: Emby rejects with nothing then. Anything else is worth a line.
                if (error) console.warn('Tigerest Theater: the menu of Emby for a work did not open or did not finish', String(error?.message || error));
            } finally { if (this.menuFor === mine) this.menuFor = null; }
            if (!did || this.shelf !== shelf) return;
            // Watched, favourite, new metadata, gone: what the command did is read from the server. A refresh of
            // the metadata goes on over there after the command has returned, so that is looked at once more.
            await shelf.refresh(true);
            if (['refresh', 'identify', 'edit', 'editimages'].includes(did.command)) setTimeout(() => { if (this.shelf === shelf && shelf.live()) shelf.refresh(true); }, MENU_AGAIN);
        }
        // Into the work's own page. What this page shows is kept, should Emby drop the page meanwhile.
        openWork(entry) {
            const router = services?.router;
            if (!entry?.card || !router) return;
            if (this.record) kept.set(this.record, {state: JSON.parse(JSON.stringify(this.state)), scroll: this.wall?.scroll.scrollTop, tucked: this.tuck?.hidden, focus: entry.card.id});
            const item = this.item(entry.card);
            return router.showItem(item, item.ServerId);
        }
        // The next episode, or the film: straight into playback, from where it was left.
        async playWork(entry) {
            const api = this.api, playback = services?.playback, card = entry?.card;
            if (!card || !api || typeof playback?.play !== 'function') return this.openWork(entry);
            const id = card.kind === 'movie' ? card.id : card.next ? this.shelf.episodeId(card.id, card.next.s, card.next.e) : '';
            if (!id) return this.openWork(entry);
            try {
                const item = await api.getItem(api.getCurrentUserId(), id), position = item?.UserData?.PlaybackPositionTicks || 0;
                await playback.play({ids: [id], serverId: api.serverId(), fullscreen: true, ...(position ? {startPositionTicks: position} : {})});
            } catch (error) {
                console.warn('Tigerest Theater: could not start playback from the poster wall', String(error?.message || error));
                this.openWork(entry);
            }
        }

        click(event) {
            const help = event.target.closest('.sc-time-help');
            if (help) {
                help.setAttribute('aria-expanded', String(help.getAttribute('aria-expanded') !== 'true'));
                return;
            }
            const target = event.target.closest('[data-act],[data-facet],[data-clear],[data-more],[data-reset],[data-clear-text],[data-sheet],[data-sort],[data-preset],[data-view],[data-page],[data-toggle],[data-tag-mode],[data-sc]');
            if (!target || !this.state) return;
            const set = target.dataset, state = this.state;
            if (set.act === 'back') return void services?.router.back();
            if (set.act === 'retry') { this.shelf.retry(); return this.mount(); }
            if (set.act === 'open') return void this.openWork(this.peeked);
            if (set.act === 'play') return void this.playWork(this.peeked);
            if (set.sc !== undefined && !set.facet) {
                const entry = this.model?.entries[Number(set.sc)];
                this.peekSchedule(Number(set.sc));
                if (entry?.card) this.openWork({card: entry.card, season: entry.season});
                return;
            }
            if (set.page) return this.swap(() => { state.page = set.page; state.direct = false; });
            if (set.toggle) { state[set.toggle] = !state[set.toggle]; return this.mountSchedule(true); }
            if (set.sheet || set.more) return this.openFilters(set.more, target, event.detail > 0);
            if (set.facet) {
                event.preventDefault();
                if (!this.toggle(set.facet, set.value, set.add || set.suggest ? 'add' : 'toggle')) return;
                if (set.suggest) { state.text = ''; if (state.sort === 'match') state.sort = this.sortBeforeSearch || 'recent'; }
                if (state.page !== 'wall') { state.page = 'wall'; this.dealt = true; return this.mount(); }
                if (set.suggest) this.find('.tw-search input').value = '';
                return this.refresh();
            }
            if (state.page !== 'wall') return;
            if (set.clear) delete state.selection[set.clear];
            else if (set.tagMode) {
                state.tagMode = set.tagMode;
                this.narrowTags(state.selection, set.tagMode);
                this.remember();
                this.refresh();
                // The rail is drawn again: from the keyboard or a remote the choice keeps the focus.
                if (!event.detail) this.find(`.tw-rail [data-tag-mode="${set.tagMode}"]`)?.focus({preventScroll: true});
                return;
            }
            else if (set.reset || set.clearText) {
                if (set.reset) state.selection = {};
                state.text = '';
                this.find('.tw-search input').value = '';
                if (state.sort === 'match') state.sort = this.sortBeforeSearch || 'recent';
            } else if (set.sort) { state.sort = set.sort; this.remember(); }
            else if (set.view) { state.view = set.view; this.remember(); }
            else if (set.preset) {
                const preset = this.current.presets.find(one => one.key === set.preset);
                if (!preset) return;
                if (preset.random) { if (this.shown.length) this.wall.setFocus(Math.floor(Math.random() * this.shown.length), true); return; }
                const on = target.classList.contains('on');
                state.selection = on ? {} : JSON.parse(JSON.stringify(preset.selection));
                state.sort = on ? (prefs.get(this.record).sort || 'recent') : preset.sort;
                state.text = '';
                this.find('.tw-search input').value = '';
            } else return;
            this.refresh();
        }

        keydown(event) {
            // Emby's menu is open over the page and the keys are its own.
            if (this.menuFor) return;
            const active = document.activeElement, typing = /^(INPUT|SELECT|TEXTAREA)$/.test(active?.tagName || '');
            if (event.key === 'Escape') {
                if (this.filters) { this.filters.close(); event.stopPropagation(); event.preventDefault(); }
                else if (typing) { active.blur(); event.stopPropagation(); event.preventDefault(); }
                return;
            }
            if (typing || event.ctrlKey || event.metaKey || event.altKey) return;
            const scheduled = active?.closest?.('[data-sc]');
            if (scheduled && (event.key === 'Enter' || event.key === ' ')) {
                const entry = this.model?.entries[Number(scheduled.dataset.sc)];
                event.preventDefault(); event.stopPropagation();
                if (entry?.card) this.openWork({card: entry.card, season: entry.season});
                return;
            }
            if (!this.wall) return;
            if (event.key === '/') { event.preventDefault(); event.stopPropagation(); const search = this.find('.tw-search input'); search.focus(); search.select(); return; }
            // The arrows walk the wall while a card has the focus, or nothing has; elsewhere they are Emby's.
            const onCard = active?.closest?.('.tw-canvas [data-at]'), free = !active || active === document.body || active === this.view || active === this.root;
            if (!onCard && !free) return;
            const moves = {ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1]};
            if (moves[event.key]) { if (this.wall.move(...moves[event.key])) { event.preventDefault(); event.stopPropagation(); } }
            // Enter opens the card the info strip is about, also when the page itself holds the focus
            // (a wall made again on the way back); Space stays the page's to scroll with there.
            else if (event.key === 'Enter' || (event.key === ' ' && onCard)) {
                const entry = this.shown[onCard ? Number(onCard.dataset.at) : this.wall.focus];
                if (!entry) return;
                event.preventDefault(); event.stopPropagation();
                this.openWork(entry);
            }
        }
    }
    // ---- taking the place of Emby's library page --------------------------------------

    const enabled = () => Boolean(A()?.instance?.enabled?.());
    const isLibrary = (item, options) => Boolean(item && typeof item === 'object' && item.Id && TYPES.includes(item.CollectionType)
        && (item.Type === 'CollectionFolder' || item.Type === 'UserView') && !(options && (options.section || options.start || options.tab)));
    function routeFor(item) {
        if (item.Name) names.set(String(item.Id), item.Name);
        const server = item.ServerId || services?.manager.currentApiClient?.()?.serverId?.() || '';
        return PATH + '?serverId=' + encodeURIComponent(server) + '&parentId=' + encodeURIComponent(item.Id) + '&type=' + item.CollectionType;
    }
    // Every way into a library goes through the router's getRouteUrl or showItem:
    // the home's rail, Emby's side menu and its lists of libraries.
    function attach(options) {
        if (services?.router === options.router) return services.dispose;
        services?.dispose();
        const router = options.router, original = {getRouteUrl: router.getRouteUrl, showItem: router.showItem};
        const getRouteUrl = function (item, ...rest) { return enabled() && isLibrary(item, rest[0]) ? routeFor(item) : original.getRouteUrl.call(this, item, ...rest); };
        const showItem = function (item, ...rest) {
            if (!enabled() || !isLibrary(item, rest[0])) return original.showItem.call(this, item, ...rest);
            // A fresh visit starts from the library's own view, not from where an earlier one was left.
            const api = options.manager.currentApiClient?.();
            if (api) kept.delete([api.serverId(), api.getCurrentUserId(), item.Id].join('|'));
            return router.show(routeFor(item));
        };
        router.getRouteUrl = getRouteUrl;
        router.showItem = showItem;
        const dispose = () => {
            if (router.getRouteUrl === getRouteUrl) router.getRouteUrl = original.getRouteUrl;
            if (router.showItem === showItem) router.showItem = original.showItem;
            if (services?.dispose === dispose) services = null;
        };
        services = {...options, original, dispose};
        return dispose;
    }

    // Keys go to what has the focus. Emby leaves it on the body after a dialog, and a
    // page that was hidden for a moment loses it: the keys are the wall's all the same.
    document.addEventListener('keydown', event => {
        const page = showing;
        if (!page?.active || (event.target !== document.body && event.target !== document.documentElement)) return;
        if (page.entrance.length) page.settle();
        page.keydown(event);
    }, true);

    window.TigerestAnimeWall = {
        PLUGIN, PATH, attach, routeFor, isLibrary, enabled,
        // view: the element Emby made for the route. Returns the page that lives in it.
        create(view) { const page = new Page(view); pages.set(view, page); return page; },
        // The page in one of Emby's views: the home's transition into a library and the
        // poster flying back from a work ask it to come in and to show a card.
        pageIn(view) { return (view && pages.get(view)) || null; },
        // The week's schedule of a library of shows, fresh (the home's 今日放送).
        showSchedule(item) {
            if (!services?.router || !enabled() || !isLibrary(item)) return false;
            const api = services.manager.currentApiClient?.();
            if (api) kept.delete([api.serverId(), api.getCurrentUserId(), item.Id].join('|'));
            return services.router.show(routeFor(item) + '&page=schedule');
        },
        // Back, while one of these pages is shown: true when the page used it up.
        back() { return Boolean(showing?.active && showing.back()); },
        _parts: {Wall, Page, railHtml, chipsHtml, stripHtml, scheduleHtml, listHead, css},
    };
})();
