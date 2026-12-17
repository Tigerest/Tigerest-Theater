(function () {
    'use strict';
    // The 3.3.6 item page (docs/design/v3.3.6/v3): a work's own art fills the
    // right of the top of its page, under a large serif title, its facts, two
    // lines of overview and white 播放 beside round buttons. Emby's own page
    // and its actions stay; this only restyles them and adds the art behind.
    // Jellyfin's item page keeps jellyfinPlugin.js's banner and takes the type
    // and buttons from here.
    //
    // The art is an <img> whose address Emby's own API client builds from the
    // item's ids and image tags; no server text is ever put into a style.
    // Narrow windows (below 50em) keep Emby's top banner and poster, which the
    // poster flight in homeMotion.js already lands on.
    window.TigerestDetailPage?.dispose?.();

    const TYPES = new Set(['Series', 'Season', 'Episode', 'Movie']);
    const OWNED = 'data-tigerest-owned';
    const SERIF = `'Noto Serif SC', 'Source Han Serif SC', 'Source Han Serif CN', 'Songti SC', 'STSong', 'SimSun', serif`;
    const css = `
      /* Type and actions on every Emby and Jellyfin item page. */
      .itemView .itemName-primary, #itemDetailPage .nameContainer .itemName:not(.parentName),
      .itemView .tg-episode-title {
        font-family: ${SERIF}; font-weight: 700; letter-spacing: .035em; line-height: 1.22; text-wrap: balance;
      }
      .itemView .itemName-primary { font-size: clamp(30px, 3.9vw, 80px); margin: 0; }
      #itemDetailPage .nameContainer .itemName:not(.parentName) { font-size: clamp(28px, 3.6vw, 72px); }
      /* Jellyfin's desktop ribbon overlaps the backdrop by 7.2em. Keep
         that offset but let a long title push the track controls down.
         The compact layout in jellyfinPlugin uses a grid below this width. */
      @media not all and (max-width: 62.5em) {
        html.layout-desktop #itemDetailPage .detailRibbon { height: auto; min-height: 7.2em; }
        html.layout-desktop #itemDetailPage .infoWrapper .nameContainer { flex-wrap: nowrap; }
        html.layout-desktop #itemDetailPage .infoWrapper .nameContainer > * { white-space: normal; overflow-wrap: anywhere; }
        html.layout-desktop #itemDetailPage .nameContainer .itemName.subtitle { margin-block: .15em; }
      }
      /* On a season or an episode the series is the way back: a small crumb
         above the season's or episode's own title. */
      .itemView .detailNameContainer:has(.itemName-secondary) .itemName-primary {
        font-family: inherit; font-weight: 500; letter-spacing: .25px; font-size: 14px; line-height: 28px; color: #c1c9d6;
      }
      .itemView .detailNameContainer:has(.itemName-secondary) .itemName-primary a::before {
        content: ''; display: inline-block; width: 7px; height: 7px; margin: 0 10px 2px 2px;
        border: solid currentColor; border-width: 0 0 1.5px 1.5px; transform: rotate(45deg);
      }
      .itemView .detailNameContainer:has(.itemName-secondary) .itemName-primary a:hover { color: #fff; }
      .itemView .itemName-secondary, .itemView .tg-episode-title {
        font-family: ${SERIF}; font-weight: 700; letter-spacing: .03em; line-height: 1.24;
        font-size: clamp(26px, 3.3vw, 68px); margin: .18em 0 0; text-wrap: balance;
      }
      .itemView .itemSecondaryNameContainer:has(.tg-episode-title) .itemName-secondary { display: none; }
      .itemView .tg-episode-index { color: #e3e6ee; font-weight: 600; }
      .itemView .detail-mediaInfoPrimary, .itemView .detail-mediaInfoSecondary {
        gap: 4px 12px; color: #e3e6ee; font-size: clamp(14px, 1.05vw, 18px); font-weight: 500;
      }
      .itemView .detail-mediaInfoPrimary > .mediaInfoItem { margin: 0 !important; display: inline-flex; align-items: center; gap: 6px; }
      .itemView .detail-mediaInfoPrimary > .mediaInfoItem + .mediaInfoItem::before {
        content: ''; width: 3px; height: 3px; border-radius: 50%; background: #9299a6; margin-right: 6px; flex: none;
      }
      .itemView .detail-mediaInfoPrimary .starIcon { color: var(--tgs-accent, #FFB638) !important; }
      .itemView .overview-text { color: #c3cad6; font-size: clamp(15px, 1.13vw, 19px); line-height: 1.8; max-width: 34em; }

      .itemView .mainDetailButtons, #itemDetailPage .mainDetailButtons { gap: 12px; }
      .itemView .mainDetailButtons > .detailButton, #itemDetailPage .mainDetailButtons > .detailButton {
        margin: 0 !important; min-height: 49px; border-radius: 25px !important; box-shadow: none !important;
        background: rgba(255, 255, 255, .10) !important; color: #f6f8fc !important; font-weight: 600;
        transition: background-color 160ms ease, color 160ms ease;
      }
      .itemView .mainDetailButtons > .detailButton.raised { padding: 0 22px !important; }
      /* Below 50em Emby labels its round buttons underneath; they keep that. */
      @media not all and (min-width: 50em) {
        .itemView .mainDetailButtons > .detailButton.fab { background: transparent !important; min-height: 0; border-radius: 12px !important; }
      }
      @media (min-width: 50em) {
        .itemView .mainDetailButtons > .detailButton.fab { width: 49px; height: 49px; padding: 0 !important; }
      }
      .itemView .mainDetailButtons > .detailButton:is(:hover, :focus-visible),
      #itemDetailPage .mainDetailButtons > .detailButton:is(:hover, :focus-visible) { background: rgba(255, 255, 255, .19) !important; }
      .itemView .mainDetailButtons > .detailButton:focus-visible,
      #itemDetailPage .mainDetailButtons > .detailButton:focus-visible { outline: 2px solid var(--tgs-accent, #FFB638); outline-offset: 3px; }
      /* The main play button stays white; the accent marks state, not 播放. */
      .itemView .mainDetailButtons > .btnResume:not(.hide),
      .itemView .mainDetailButtons:not(:has(> .btnResume:not(.hide))) > .btnPlay:not(.hide),
      #itemDetailPage .mainDetailButtons > .btnPlay:not(.hide) {
        background: #f7f9fe !important; color: #10131a !important;
      }
      .itemView .mainDetailButtons > .btnResume:not(.hide):is(:hover, :focus-visible),
      .itemView .mainDetailButtons:not(:has(> .btnResume:not(.hide))) > .btnPlay:not(.hide):is(:hover, :focus-visible),
      #itemDetailPage .mainDetailButtons > .btnPlay:not(.hide):is(:hover, :focus-visible) { background: #e0e5eb !important; }
      .itemView .mainDetailButtons .playstatebutton-icon-played, .itemView .mainDetailButtons .ratingbutton-icon-withrating,
      #itemDetailPage .mainDetailButtons .playstatebutton-icon-played, #itemDetailPage .mainDetailButtons .ratingbutton-icon-withrating {
        color: var(--tgs-accent, #FFB638) !important;
      }
      /* Watched is a quiet tick on the still, as on the home rows; the accent
         is kept for focus, selection and progress. */
      .itemView .playedIndicator { background: rgba(16, 19, 26, .74) !important; color: #fff !important; box-shadow: 0 0 0 1px rgba(255, 255, 255, .18); }
      .itemView .listItem .playstatebutton-icon-played { color: var(--tgs-accent, #FFB638) !important; }
      .itemView .itemProgressBarForeground { background-color: var(--tgs-accent, #FFB638) !important; }
      .itemView .detailSelectSeasonContainer .emby-select-inline, .itemView .detailTrackSelect {
        border-radius: 999px !important;
      }

      /* The art: wide windows only. The page turns to the plain surface so
         the art meets it without the blurred page backdrop behind. */
      .tg-detail-art { display: none; }
      @media (min-width: 50em) {
        .itemView.tg-detail-has-art { background: var(--tgs-bg, #10131A); }
        .itemView.tg-detail-has-art .itemMainScrollSlider { position: relative; isolation: isolate; }
        .itemView.tg-detail-has-art .tg-detail-art {
          display: block; position: absolute; z-index: -1; top: 0; right: 0; pointer-events: none; overflow: hidden;
          width: 73%; height: clamp(475px, 36vw, 738px); contain: strict;
        }
        .itemView.tg-detail-has-art[data-tg-type="Episode"] .tg-detail-art { width: 67%; }
        .tg-detail-art img {
          position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; object-position: 50% 42%;
          opacity: 0; transition: opacity 360ms cubic-bezier(.2, .8, .2, 1);
        }
        .itemView[data-tg-type="Episode"] .tg-detail-art img { object-position: 50% 36%; }
        .tg-detail-art.is-ready img { opacity: 1; }
        .tg-detail-art::before, .tg-detail-art::after { content: ''; position: absolute; inset: 0; z-index: 1; }
        .tg-detail-art::before {
          background: linear-gradient(90deg, var(--tgs-bg, #10131A) 0%, rgba(16, 19, 26, .86) 13%, rgba(16, 19, 26, .48) 32%, rgba(16, 19, 26, .06) 64%);
        }
        .tg-detail-art::after {
          background: linear-gradient(180deg, rgba(8, 11, 16, .72), rgba(12, 15, 21, .08) 24%, transparent 51%, rgba(16, 19, 26, .24) 68%, var(--tgs-bg, #10131A) 99.5%);
        }
        .itemView.tg-detail-has-art .detailImageContainer-main,
        .itemView.tg-detail-has-art .item-fixed-side { display: none !important; }
        .itemView.tg-detail-has-art .detailMainContainer {
          min-height: calc(clamp(475px, 36vw, 738px) - var(--tg-detail-top, 80px));
          align-items: center !important; padding-top: clamp(24px, 3vw, 72px) !important; padding-bottom: clamp(28px, 3.4vw, 72px) !important;
          box-sizing: border-box;
        }
        .itemView.tg-detail-has-art .detailTextContainer { max-width: min(48vw, 750px); padding-left: 0 !important; margin-left: 0 !important; }
        .itemView.tg-detail-has-art .mainDetailButtons { margin-top: 26px !important; }
      }
      @media (prefers-reduced-motion: reduce) {
        .tg-detail-art img { transition: none; }
      }
    `;

    let style = null;
    function mountStyle() {
        if (!document.head) return;
        if (!style) {
            style = document.createElement('style');
            style.id = 'tigerest-detail-page-style';
            style.setAttribute(OWNED, 'detail-page');
            style.textContent = css;
        }
        if (!style.isConnected) document.head.appendChild(style);
    }

    // A server's ids and image tags are letters and digits; anything else is
    // not asked for.
    const token = value => typeof value === 'string' && /^[0-9A-Za-z_-]{1,80}$/.test(value) ? value : '';
    const number = value => Number.isInteger(value) && value >= 0 && value < 100000 ? value : null;

    function artOf(item) {
        const own = (type, tag) => token(item.Id) && token(tag) ? {id: item.Id, type, tag} : null;
        const parent = (id, tag) => token(id) && token(tag) ? {id, type: 'Backdrop', tag} : null;
        if (item.Type === 'Episode') {
            const still = own('Primary', item.ImageTags?.Primary);
            if (still) return still;
        }
        return own('Backdrop', item.BackdropImageTags?.[0])
            || parent(item.ParentBackdropItemId, item.ParentBackdropImageTags?.[0])
            || own('Thumb', item.ImageTags?.Thumb)
            || (token(item.ParentThumbItemId) && token(item.ParentThumbImageTag) ? {id: item.ParentThumbItemId, type: 'Thumb', tag: item.ParentThumbImageTag} : null);
    }

    function session() {
        const api = window.ApiClient;
        try {
            const server = String((typeof api?.serverId === 'function' ? api.serverId() : api?.serverInfo?.()?.Id) || '');
            const user = typeof api?.getCurrentUserId === 'function' ? api.getCurrentUserId() : '';
            return {api, server, key: JSON.stringify([server, user])};
        } catch (error) { return null; }
    }

    function imageAddress(item, api) {
        const art = artOf(item);
        if (!art || typeof api?.getImageUrl !== 'function') return '';
        const width = Math.min(2560, Math.max(960, Math.round((window.innerWidth || 1440) * .75 * (window.devicePixelRatio || 1) / 160) * 160));
        try {
            const address = api.getImageUrl(art.id, {type: art.type, tag: art.tag, maxWidth: width, quality: 90});
            const url = new URL(address, location.href);
            return ['http:', 'https:'].includes(url.protocol) ? url.href : '';
        } catch (error) { return ''; }
    }

    function episodeIndex(item) {
        const season = number(item.ParentIndexNumber), episode = number(item.IndexNumber);
        if (episode === null) return '';
        const last = number(item.IndexNumberEnd);
        const numbers = last !== null && last > episode ? `第 ${episode}–${last} 集` : `第 ${episode} 集`;
        if (season === 0) return `特别篇 · ${numbers}`;
        return season === null ? numbers : `第 ${season} 季 · ${numbers}`;
    }

    const shown = new WeakMap();

    // Metadata edits can keep both the item ID and the name row. Only
    // write changed text, since the observer also sees our own updates.
    function episodeLabel(parent, tag, name, text) {
        if (!parent) return;
        let node = parent.querySelector('.' + name);
        if (!text) { node?.remove(); return; }
        if (!node) {
            node = document.createElement(tag);
            node.className = name;
            node.setAttribute(OWNED, 'detail-page');
            parent.prepend(node);
        }
        if (node.textContent !== text) node.textContent = text;
        return node;
    }
    function paintEpisode(view, item) {
        const title = typeof item.Name === 'string' ? item.Name.trim() : '';
        episodeLabel(view.querySelector('.itemSecondaryNameContainer'), 'h2', 'tg-episode-title', title);
        const index = episodeLabel(view.querySelector('.detail-mediaInfoPrimary'), 'div', 'tg-episode-index', episodeIndex(item));
        index?.classList.add('mediaInfoItem');
    }

    function clear(view) {
        const state = shown.get(view);
        state?.observer?.disconnect();
        shown.delete(view);
        view.classList.remove('tg-detail', 'tg-detail-has-art');
        delete view.dataset.tgType;
        delete view.dataset.tgItem;
        view.style.removeProperty('--tg-detail-top');
        view.querySelectorAll(`[${OWNED}="detail-page"]`).forEach(node => node.remove());
    }

    function show(view, item) {
        if (!view?.classList?.contains('itemView')) return;
        const current = session(), previous = shown.get(view);
        if (previous && previous.account !== current?.key) clear(view);
        // A previous server's event cannot rename a page in the current
        // session, even when both servers use the same numeric item IDs.
        if (!current || (item?.ServerId && current.server && String(item.ServerId) !== current.server)) return;
        const id = token(item?.Id);
        if (!id || !TYPES.has(item.Type)) {
            clear(view);
            if (id) view.dataset.tgItem = id;
            return;
        }
        const server = current.server || String(item.ServerId || '');
        if (previous && (previous.id !== id || previous.server !== server || previous.type !== item.Type)) clear(view);
        view.dataset.tgItem = id;
        mountStyle();
        view.classList.add('tg-detail');
        view.dataset.tgType = item.Type;
        const state = shown.get(view) || {id, type: item.Type, server, account: current.key};
        shown.set(view, state);
        state.item = item;
        if (item.Type === 'Episode') {
            paintEpisode(view, item);
            if (!state.observer) {
                let frame = 0;
                state.observer = new MutationObserver(() => {
                    if (frame) return;
                    frame = requestAnimationFrame(() => { frame = 0; if (shown.get(view) === state) paintEpisode(view, state.item); });
                });
                const main = view.querySelector('.detailMainContainer') || view;
                state.observer.observe(main, {childList: true, subtree: true});
            }
        }
        const address = imageAddress(item, current.api);
        const slider = view.querySelector('.itemMainScrollSlider') || view.querySelector('.scrollSlider');
        let art = view.querySelector('.tg-detail-art');
        if (!address || !slider) {
            art?.remove();
            view.classList.remove('tg-detail-has-art');
            return;
        }
        if (!art) {
            art = document.createElement('div');
            art.className = 'tg-detail-art';
            art.setAttribute(OWNED, 'detail-page');
            art.setAttribute('aria-hidden', 'true');
            const image = document.createElement('img');
            image.alt = '';
            image.decoding = 'async';
            image.draggable = false;
            art.appendChild(image);
        }
        if (art.parentElement !== slider) slider.insertBefore(art, slider.firstChild);
        const image = art.querySelector('img');
        const top = slider.getBoundingClientRect().top - view.getBoundingClientRect().top + parseFloat(getComputedStyle(slider).paddingTop || '0');
        if (Number.isFinite(top)) view.style.setProperty('--tg-detail-top', Math.max(0, Math.round(top)) + 'px');
        view.classList.add('tg-detail-has-art');
        if (image.getAttribute('src') === address) return;
        art.classList.remove('is-ready');
        const ticket = state.ticket = (state.ticket || 0) + 1;
        const live = () => shown.get(view) === state && state.ticket === ticket &&
            art.parentElement === slider && state.account === session()?.key;
        image.onload = () => {
            if (!live()) return;
            const ready = () => { if (live()) art.classList.add('is-ready'); };
            if (typeof image.decode === 'function') image.decode().then(ready, ready); else ready();
        };
        // No art after all: Emby's own poster comes back.
        image.onerror = () => {
            if (!live()) return;
            art.remove();
            view.classList.remove('tg-detail-has-art');
        };
        image.src = address;
    }

    // The poster flight asks where to land before Emby has said which item
    // the page shows; for a short while after a page appears it waits, so it
    // lands on the art rather than the poster this page is about to hide.
    const appeared = new WeakMap();
    function onViewShow(event) {
        const view = event.target;
        if (!view?.classList?.contains('itemView')) return;
        const state = shown.get(view);
        if (state && state.account !== session()?.key) clear(view);
        appeared.set(view, performance.now());
    }
    function waiting(view, id) {
        if (!view?.classList?.contains('itemView') || !token(String(id ?? ''))) return false;
        if (view.dataset.tgItem === String(id)) return false;
        // An Emby that says nothing is waited for once, never for good.
        if (!appeared.has(view)) appeared.set(view, performance.now());
        return performance.now() - appeared.get(view) < 1200;
    }

    function onItemShow(event) {
        const view = event.target?.closest?.('.itemView') || (event.target?.classList?.contains('itemView') ? event.target : null);
        try { show(view, event.detail?.item); } catch (error) { console.warn('Tigerest Theater: item page not restyled', error); }
    }

    if (document.head) mountStyle(); else document.addEventListener('DOMContentLoaded', mountStyle, {once: true});
    document.addEventListener('itemshow', onItemShow, true);
    document.addEventListener('viewshow', onViewShow, true);

    window.TigerestDetailPage = {
        artSelector: '.itemView.tg-detail-has-art .tg-detail-art img',
        show,
        waiting,
        episodeIndex,
        artOf,
        dispose() {
            document.removeEventListener('itemshow', onItemShow, true);
            document.removeEventListener('viewshow', onViewShow, true);
            document.querySelectorAll('.itemView.tg-detail').forEach(clear);
            style?.remove();
        },
    };
})();
