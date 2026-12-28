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
    const trackIcon = path => {
        const svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="black" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.75"><path d="' + path + '"/></svg>';
        return 'url("data:image/svg+xml,' + encodeURIComponent(svg) + '")';
    };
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
      /* A cached page can still contain the previous, unredacted native art
         and synopsis when the user enables spoiler protection elsewhere. */
      .itemView.tg-detail-concealed :is(.overview-text, .itemBackdropContainer, .detailImageContainer-main, .item-fixed-side) {
        display: none !important;
      }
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
        .itemView.tg-detail-live .mainDetailButtons > .detailButton-autotext { min-width: 3.1em; }
        .itemView.tg-detail-live .detailButton-autotext-text { white-space: nowrap; }
        .itemView.tg-detail-live .mainDetailButtons { column-gap: 8px; flex-wrap: wrap; }
        .itemView.tg-detail-live .mainDetailButtons > .detailButton.raised { padding-inline: 12px !important; }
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
      .itemView .detailSelectSeasonContainer .emby-select-inline { border-radius: 999px !important; }
      /* Keep the original playback form and its custom Emby menus intact.
         These are flex items on desktop and grid items in the portrait layout. */
      .itemView.tg-detail:is([data-tg-type="Episode"], [data-tg-type="Movie"]) .detailTextContainer:not(:where(.detailMainContainer:has(.detailImageContainer-portrait) > *)) {
        display: flex; flex-direction: column;
      }
      .itemView.tg-detail .detailTextContainer { min-width: 0; }
      .itemView.tg-detail .detailTextContainer > .mainDetailButtons { order: 3; }
      .itemView.tg-detail .detailTextContainer > .trackSelections {
        order: 4; align-self: stretch; width: 100%; min-width: 0; max-width: 100% !important; box-sizing: border-box;
        margin: 16px 0 0 !important; padding: 0 !important; gap: clamp(10px,1.6vw,22px); align-items: center; flex-wrap: nowrap;
        --tg-track-lead: 24px; --tg-track-arrow: 20px;
        font: 500 14px/1.35 'Segoe UI', 'PingFang SC', 'Microsoft YaHei UI', system-ui, sans-serif;
        color: #d6dce6;
      }
      .itemView.tg-detail .trackSelections:not(.hide):not([hidden]) { display: flex; }
      /* Emby also renders a disabled video description for the selected
         version. Only show that readout when it is the sole video field. */
      .tg-detail .trackSelections:has(.selectSourceContainer:not(.hide,[hidden]) select:enabled)
        .selectVideoContainer:has(select:disabled) { display: none !important; }
      .tg-detail .trackSelections :is(.trackSelectionFieldContainer, .tg-track-quality) {
        --tg-track-icon: ${trackIcon('M4 4h16q2 0 2 2v11H2V6q0-2 2-2ZM8 20h8')};
        --tg-track-tail: var(--tg-track-arrow);
        position: relative; margin: 0 !important; padding: 0; min-width: 0; max-width: min(26ch, 100%);
        color: inherit; font: inherit; white-space: nowrap; box-sizing: border-box; flex: 0 1 auto;
      }
      .tg-detail .trackSelections .selectAudioContainer {
        --tg-track-icon: ${trackIcon('M3 9h4l5-5v16l-5-5H3ZM16 8q3.5 4 0 8m3-11q6 7 0 14')};
      }
      .tg-detail .trackSelections .selectSubtitlesContainer {
        --tg-track-icon: ${trackIcon('M4 5h16q2 0 2 2v10q0 2-2 2H4q-2 0-2-2V7q0-2 2-2ZM6 11h2m4 0h6M6 15h6m4 0h2')};
      }
      .tg-detail .trackSelections :is(.trackSelectionFieldContainer, .tg-track-quality)::before {
        content: ''; position: absolute; left: 0; top: 50%; width: 17px; height: 17px; transform: translateY(-50%);
        background: currentColor; -webkit-mask: var(--tg-track-icon) center / contain no-repeat;
        mask: var(--tg-track-icon) center / contain no-repeat; pointer-events: none;
      }
      .tg-detail .trackSelections .trackSelectionFieldContainer:has(select:enabled)::after {
        content: ''; position: absolute; right: 3px; top: 50%; width: 6px; height: 6px;
        transform: translateY(-70%) rotate(45deg); border: solid currentColor; border-width: 0 1.5px 1.5px 0;
        opacity: .78; pointer-events: none;
      }
      .tg-detail .trackSelections .trackSelectionFieldContainer:has(select:disabled) { --tg-track-tail: 0px; }
      /* Don't spend a short selection's entire width on its icon and
         chevron. Leave two characters even beside a long edition name. */
      .tg-detail .trackSelections .trackSelectionFieldContainer:has(select:enabled) {
        min-width: min(22%, calc(var(--tg-track-lead) + var(--tg-track-tail) + 2.25em));
      }
      .tg-detail .trackSelections .trackSelectionFieldContainer > .selectLabel-inline { width: 100%; }
      .tg-detail .trackSelections .trackSelectionFieldContainer:has(select:enabled):is(:hover,:focus-within) { color: var(--tgs-accent,#FFB638); }
      .tg-detail .trackSelections .trackSelectionFieldContainer:has(select:focus-visible) {
        outline: 2px solid var(--tgs-accent,#FFB638); outline-offset: 3px; border-radius: 5px;
      }
      .tg-detail .trackSelections .selectLabelText {
        position: absolute; clip-path: inset(50%); width: 1px; height: 1px; overflow: hidden;
      }
      .tg-detail .trackSelections .selectArrowContainer { display: none; }
      .tg-detail .trackSelections :is(label, .emby-select-wrapper, .detailTrackSelect) {
        box-sizing: border-box; min-width: 0; max-width: 100%; color: inherit !important; font: inherit;
        background: transparent !important; border: 0 !important; border-radius: 0 !important; box-shadow: none !important;
        backdrop-filter: none !important; -webkit-backdrop-filter: none !important; height: 36px; margin: 0;
      }
      .tg-detail .trackSelections :is(label, .trackSelectionFieldContainer > select) {
        padding: 0 var(--tg-track-tail) 0 var(--tg-track-lead) !important;
      }
      .tg-detail .trackSelections .selectLabel-inline:has(select:enabled) { cursor: pointer; }
      .tg-detail .trackSelections .emby-select-wrapper > .detailTrackSelect { padding: 0 !important; }
      .tg-detail .trackSelections .detailTrackSelect {
        appearance: none; -webkit-appearance: none; field-sizing: content; width: auto;
        text-overflow: ellipsis; white-space: nowrap; overflow: hidden; opacity: 1 !important; -webkit-text-fill-color: currentColor;
      }
      .tg-detail .trackSelections .detailTrackSelect option { color: #f6f8fc; background: #20252f; }
      .tg-detail .trackSelections span.tg-track-quality {
        padding-left: var(--tg-track-lead); line-height: 36px; overflow: hidden; text-overflow: ellipsis;
      }
      .tg-detail .tg-track-time {
        border-left: 1px solid #10131a36; padding-left: 13px; margin-left: 6px; color: #394150;
        font-weight: 500; font-variant-numeric: tabular-nums; font-size: .92em;
      }
      .tg-detail[data-tg-type="Episode"] .mainDetailButtons:has(.btnResume:not(.hide) .tg-track-time) .detailResumeInfo:not(:has(a,button)) { display: none; }
      @media (max-width: 760px) {
        .itemView.tg-detail .detailTextContainer > .trackSelections {
          --tg-track-lead: 19px; --tg-track-arrow: 15px;
          font-size: clamp(12px, 3.1vw, 13px); gap: 8px; margin-top: 12px !important;
        }
        .tg-detail .trackSelections :is(.trackSelectionFieldContainer, .tg-track-quality)::before { width: 15px; height: 15px; }
        .tg-detail .trackSelections :is(label,.emby-select-wrapper,.detailTrackSelect) { height: 40px; }
      }
      @media (min-width: 50em) and (max-width: 1200px) {
        .itemView.tg-detail-live.tg-detail-has-art .overview-text { max-width: 47vw; }
        .itemView.tg-detail-live.tg-detail-has-art .tg-detail-art::before {
          background: linear-gradient(90deg, rgba(12,15,21,.62), rgba(12,15,21,.5) 15%, rgba(12,15,21,.36) 36%, transparent 66%);
        }
      }

      /* The art: wide windows only. The page itself is see-through: the same
         picture lies behind it far out of focus, and the art's left and lower
         edges fade into it. */
      .tg-detail-art { display: none; }
      @media (min-width: 50em) {
        .itemView.tg-detail-has-art { background: transparent; }
        .itemView.tg-detail-has-art .itemMainScrollSlider { position: relative; isolation: isolate; }
        .itemView.tg-detail-has-art .tg-detail-art {
          display: block; position: absolute; z-index: -1; top: 0; right: 0; pointer-events: none; overflow: hidden;
          width: 73%; height: clamp(475px, 36vw, 738px); contain: strict;
          -webkit-mask-image: linear-gradient(90deg, transparent, #000 30%), linear-gradient(180deg, #000 52%, transparent 99%);
          -webkit-mask-composite: source-in;
          mask-image: linear-gradient(90deg, transparent, #000 30%), linear-gradient(180deg, #000 52%, transparent 99%);
          mask-composite: intersect;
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
          background: linear-gradient(90deg, rgba(12, 15, 21, .66) 0%, rgba(12, 15, 21, .52) 13%, rgba(12, 15, 21, .3) 32%, rgba(12, 15, 21, .04) 64%);
        }
        .tg-detail-art::after {
          background: linear-gradient(180deg, rgba(8, 11, 16, .72), rgba(12, 15, 21, .08) 24%, transparent 51%);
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
      /* The same when the user has switched movement off in the client. */
      html[data-tigerest-motion="off"] .tg-detail-art img { transition: none; }
      /* Only replace the Emby chrome while a live item has our navigation.
         The native drawer and header remain mounted for their real actions. */
      body:has(.itemView.tg-detail-live:not(.hide):not([hidden])) :is(.mainDrawer, .skinHeader, #tigerest-update-button.tg-update-fallback) { display: none !important; }
      .itemView.tg-detail-live {
        --tg-detail-edge: clamp(20px, 4.5vw, 104px);
        --tg-detail-left: calc(var(--tg-detail-edge) + var(--tgs-safe-left, 0px));
        --tg-detail-right: calc(var(--tg-detail-edge) + var(--tgs-safe-right, 0px));
        --tg-detail-bar-height: calc(74px + var(--tgs-safe-top, 0px));
        --tg-back-x: calc(28px + var(--tgs-safe-left, 0px));
        left: 0 !important; right: 0 !important; inset-inline: 0 !important; width: 100% !important; max-width: none !important;
        margin-inline: 0 !important; padding-inline: 0 !important; box-sizing: border-box;
        scroll-padding-top: calc(var(--tg-detail-bar-height) + 12px);
      }
      .itemView.tg-detail-live > .itemMainScrollSlider { padding-top: var(--tg-detail-bar-height) !important; }
      @media not all and (min-width: 50em) {
        /* The slider already clears our sticky bar and the system inset.
           Emby's hidden header must not push the same picture down again. */
        .tg-detail-live .itemBackdropContainer:not(.itemBackdropContainer-small) { --header-height: 0px; }
        /* See-through, as on wide windows: the still fades into the blurred
           picture behind the page. */
        .tg-detail-live[data-tg-type="Episode"] {
          --tg-episode-surface: transparent;
          background: var(--tg-episode-surface);
        }
        .tg-detail-live[data-tg-type="Episode"]:not(.tg-detail-concealed) .topDetailsMain:has(
          > .itemBackdropContainer:not(.hide,[hidden]) > .itemBackdrop:not(.hide,[hidden])[style*="url(" i]
        ) {
          --tg-episode-overlap: clamp(24px, 8vw, 52px);
        }
        .tg-detail-live[data-tg-type="Episode"] .itemBackdropContainer:has(> .itemBackdrop[style*="url(" i]) {
          position: relative; height: min(56.25vw, 60vh); background: var(--tg-episode-surface);
        }
        .tg-detail-live[data-tg-type="Episode"] .itemBackdropContainer:not(:has(
          > .itemBackdrop:not(.hide,[hidden])[style*="url(" i], img, picture
        )) { display: none; }
        .tg-detail-live[data-tg-type="Episode"] .itemBackdropContainer > .itemBackdrop[style*="url(" i] {
          position: absolute; inset: 0; width: 100%; height: 100%; aspect-ratio: auto;
          background-position: center 42%; background-size: cover;
          mask-image: linear-gradient(to bottom,black 55%,rgba(0,0,0,.88) 68%,rgba(0,0,0,.14) 92%,transparent);
        }
        /* A series poster and a landscape still may differ. Only collapse
           the redundant episode thumbnail while Emby supplies its banner. */
        .tg-detail-live[data-tg-type="Episode"] .itemBackdropContainer:not(.hide,[hidden]):has(
          > .itemBackdrop:not(.hide,[hidden])[style*="url(" i]
        ) ~ .detailMainContainerParent .detailImageContainer-main { display: none !important; }
        .tg-detail-live[data-tg-type="Episode"] .detailImageContainer-main { margin-top: 0; }
        .tg-detail-live[data-tg-type="Episode"] .detailMainContainer {
          margin-top: calc(-1 * var(--tg-episode-overlap,0px)); position: relative;
          padding: 0 var(--tg-detail-right) 0 var(--tg-detail-left) !important;
        }
        .tg-detail-live[data-tg-type="Episode"] .detailTextContainer {
          margin: 0; padding: 0 !important; width: 100%; min-width: 0; box-sizing: border-box;
        }
        .tg-detail-live[data-tg-type="Episode"] .detailNameContainer { padding: 0; margin: 0 0 10px !important; }
        .tg-detail-live[data-tg-type="Episode"] .itemName-primary { line-height: 32px; }
        .tg-detail-live[data-tg-type="Episode"] .itemName-primary a { display: inline-block; color: #c2cbda; }
        .tg-detail-live[data-tg-type="Episode"] .itemSecondaryNameContainer { margin-top: 3px !important; }
        .tg-detail-live[data-tg-type="Episode"] .tg-episode-title {
          font: 750 clamp(26px,7.2vw,36px)/1.25 'Segoe UI','PingFang SC','Microsoft YaHei UI',system-ui,sans-serif;
          letter-spacing: .01em; margin: 0; overflow-wrap: anywhere;
        }
        .tg-detail-live[data-tg-type="Episode"] .detail-mediaInfoPrimary {
          margin: 0 !important; gap: 4px 8px; font-size: clamp(12px,3.2vw,14px); line-height: 21px;
          color: #b7c2d2; align-items: center;
        }
        .tg-detail-live[data-tg-type="Episode"] .detail-mediaInfoPrimary > .mediaInfoItem { gap: 5px; }
        .tg-detail-live[data-tg-type="Episode"] .detail-mediaInfoPrimary > .mediaInfoItem + .mediaInfoItem::before { margin-right: 3px; }
        .tg-detail-live[data-tg-type="Episode"] .overview-container { margin: 12px 0 0 !important; }
        .tg-detail-live[data-tg-type="Episode"] .btnOverviewText { margin: 0; padding: 0; }
        .tg-detail-live[data-tg-type="Episode"] .overview-text { font-size: 14px; line-height: 1.75; color: #bcc5d3; }
        .tg-detail-live[data-tg-type="Episode"] .mainDetailButtons {
          margin: 18px 0 0 !important; gap: clamp(4px,1.8vw,10px); align-items: center; justify-content: flex-start;
        }
        .itemView.tg-detail-live[data-tg-type="Episode"] .mainDetailButtons > .detailButton {
          order: 3; box-sizing: border-box; height: 44px; min-height: 44px; align-items: center;
          justify-content: center; padding: 0 !important; min-width: 44px; gap: 5px; font-size: 14px;
        }
        .itemView.tg-detail-live[data-tg-type="Episode"] .mainDetailButtons > .detailButton:is(.btnResume,.btnMainPlay) {
          order: 0; flex: 1 1 var(--tg-play-basis,76px) !important;
          max-width: var(--tg-play-basis,250px); white-space: nowrap;
        }
        /* A wide translation or fallback font can fill even a button above
           the compact breakpoint. Keep the icon and clock intact, letting
           only the visible label truncate without changing its full name. */
        .tg-detail-live[data-tg-type="Episode"] .mainDetailButtons > :is(.btnResume,.btnMainPlay) > .button-icon {
          flex: 0 0 1em;
        }
        .tg-detail-live[data-tg-type="Episode"] .mainDetailButtons > :is(.btnResume,.btnMainPlay) > :is(.resumeButtonText,.playButtonText) {
          min-width: 0; overflow: hidden; text-overflow: ellipsis;
        }
        .tg-detail-live[data-tg-type="Episode"] .tg-track-time { flex: none; margin-left: 3px; padding-left: 8px; }
        .itemView.tg-detail-live[data-tg-type="Episode"] .mainDetailButtons > .detailButton:is(.fab,.tw-detail-entry,.btnPlayTrailer) {
          background: #ffffff12 !important; border-radius: 50% !important;
          flex: 0 0 44px !important; width: 44px;
        }
        .itemView.tg-detail-live[data-tg-type="Episode"] .mainDetailButtons > :is(.fab,.tw-detail-entry,.btnPlayTrailer):is(:hover,:focus-visible) {
          background: #ffffff26 !important;
        }
        .itemView.tg-detail-live[data-tg-type="Episode"] .mainDetailButtons > :is(.tw-detail-entry,.btnPlayTrailer) { order: 1; }
        .tg-detail-live[data-tg-type="Episode"] .mainDetailButtons :is(.detailButton-autotext-icon,.button-icon) {
          padding: 0 !important; margin: 0 !important; font-size: 20px !important; line-height: 1;
        }
        .tg-detail-live[data-tg-type="Episode"] .mainDetailButtons :is(.detailButton-autotext-text,.tw-detail-entry > span,.btnPlayTrailer > span) {
          position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap;
        }
        /* A trailer or permission-specific action can narrow the resume
           button even on a larger phone. Keep its icon and timestamp. */
        .tg-detail-live[data-tg-type="Episode"] .mainDetailButtons > .btnResume:has(.tg-track-time) {
          container: tg-resume / inline-size;
        }
        @container tg-resume (width < 9.6em) {
          .resumeButtonText { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); }
        }
        @container tg-resume (width < 11.2em) {
          .tg-detail-live[data-tg-type="Episode"] .btnResume .tg-track-time { padding-left: 4px; margin-left: 0; font-size: 12px; }
        }
        .itemView.tg-detail-live[data-tg-type="Episode"] .detailTextContainer > .trackSelections { margin-top: 10px !important; }
      }
      @media (max-width: 379px) {
        .tg-detail-live[data-tg-type="Episode"] .mainDetailButtons { gap: 4px; }
        .itemView.tg-detail-live[data-tg-type="Episode"] .mainDetailButtons > .btnResume { font-size: 13px; gap: 2px; }
        .tg-detail-live[data-tg-type="Episode"] .tg-track-time { padding-left: 5px; }
        .itemView.tg-detail-live[data-tg-type="Episode"] .detailTextContainer > .trackSelections {
          --tg-track-lead: 17px; --tg-track-arrow: 12px; gap: 5px;
        }
      }
      @media (max-width: 359px) {
        /* Six actions cannot all fit at 320px. Group the five secondary
           controls on a separate row instead of orphaning More. */
        .tg-detail-live[data-tg-type="Episode"] .mainDetailButtons:is(.tw-watch-on,:has(> .btnPlayTrailer:not(.hide))):has(
          > :is(.btnDeleteItem,.btnSyncDownload):not(.hide)
        ) {
          --tg-play-basis: 100%; justify-content: center;
        }
      }
      .tg-detail-bar.tg-home-bar {
        --accent: var(--tgs-accent, #FFB638); --pad-l: var(--tg-detail-left); --pad-r: var(--tg-detail-right);
        order: -1; flex: none; box-sizing: border-box; height: var(--tg-detail-bar-height); min-height: 0;
        padding-left: max(var(--pad-l), calc(var(--tg-back-x) + 52px));
        margin: 0 0 calc(-1 * var(--tg-detail-bar-height)); z-index: 12;
        backdrop-filter: none; -webkit-backdrop-filter: none;
        color: #f6f8fc; font: 15px/1.5 'Segoe UI Variable', 'Segoe UI', 'PingFang SC', 'Microsoft YaHei UI', system-ui, sans-serif;
        background: linear-gradient(#090c12a6, transparent); transition: background-color .18s ease;
      }
      .tg-detail-bar.is-scrolled { background-color: rgb(14 18 27 / .74); backdrop-filter: blur(20px) saturate(1.4); -webkit-backdrop-filter: blur(20px) saturate(1.4); }
      .tg-detail-bar .tg-home-brand, .tg-detail-bar .tg-home-links { flex-shrink: 0; }
      .tg-detail-bar .tg-home-tool, .tg-detail-bar .tg-home-window-mode { flex: none; }
      .tg-detail-bar .tg-home-window-mode { width: 40px; height: 40px; border-radius: 12px; }
      .tg-detail-bar .tg-home-window-mode:hover { background: #ffffff17; }
      .tg-detail-bar .tigerest-window-label { display: none; }
      .tg-detail-bar [data-go="settings"] { position: relative; margin-left: 10px; }
      .tg-detail-bar [data-go="settings"]::before { content: ''; position: absolute; left: -10px; height: 18px; border-left: 1px solid #ffffff38; }
      .tg-detail-bar .tg-detail-menu-button { border-radius: 50%; width: 34px; height: 34px; min-width: 34px; background: #ffffff18; border: 1px solid #ffffff40; }
      .tg-detail-bar .tg-detail-menu-button:is(:hover,[aria-expanded=true]) { border-color: var(--accent); }
      .tg-detail-bar .tg-detail-menu-button img { width: 100%; height: 100%; border-radius: 50%; object-fit: cover; }
      .tg-detail-bar .tg-detail-back {
        position: absolute; left: var(--tg-back-x); top: calc(var(--tgs-safe-top, 0px) + 18px); width: 36px; height: 36px;
        border: 1px solid #ffffff1f; border-radius: 50%; background: #10131a7a; color: #d1d6df; transition: background-color .18s ease, color .18s ease;
      }
      .tg-detail-bar .tg-detail-back:hover { background: #ffffff24; color: #fff; }
      .tg-detail-live .detailNameContainer:has(.itemName-secondary) .itemName-primary a::before { display: none; }
      @media (min-width: 50em) {
        .itemView.tg-detail-live.tg-detail-has-art .detailMainContainer { padding-inline: var(--tg-detail-left) var(--tg-detail-right) !important; padding-top: clamp(14px, 1.8vw, 42px) !important; }
        .itemView.tg-detail-live.tg-detail-has-art .detailTextContainer { display: flex; flex-direction: column; align-items: flex-start; max-width: min(54vw, 790px); }
        .tg-detail-live.tg-detail-has-art .detailTextContainer > * { max-width: 100%; }
        .tg-detail-live.tg-detail-has-art .mainDetailButtons { flex-wrap: wrap; }
        /* Keep the episode copy narrow, but let the admin actions use the remaining hero width. */
        .tg-detail-live.tg-detail-has-art[data-tg-type="Episode"] .detailTextContainer > .mainDetailButtons {
          width: max-content; max-width: calc(100vw - var(--tg-detail-left) - var(--tg-detail-right));
        }
        .tg-detail-live.tg-detail-has-art .detailResumeInfo { order: 2; flex-basis: 100%; }
        .tg-detail-live .tg-detail-art::after { background: linear-gradient(180deg,#080b10bc,transparent 32%); }
      }
      @media (min-width: 50em) and (max-width: 1000px) {
        .itemView.tg-detail-live .mainDetailButtons { gap: 8px; }
        .itemView.tg-detail-live .mainDetailButtons > .detailButton { min-height: 44px; font-size: 14px; }
        .itemView.tg-detail-live .mainDetailButtons > .detailButton.raised { padding-inline: 14px !important; }
        .itemView.tg-detail-live .mainDetailButtons > .detailButton.fab { width: 44px; height: 44px; }
      }
      @media (max-width: 980px) {
        .tg-detail-bar .tg-home-brand b { display: none; }
        .tg-detail-bar .tg-home-tools { gap: 3px; }
      }
      @media (max-width: 760px) {
        .itemView.tg-detail-live { --tg-detail-bar-height: calc(60px + var(--tgs-safe-top, 0px)); --tg-detail-edge: 16px; --tg-back-x: calc(12px + var(--tgs-safe-left, 0px)); }
        .tg-detail-bar.tg-home-bar { padding-left: calc(var(--tg-back-x) + 46px); }
        .tg-detail-bar .tg-detail-back { top: calc(var(--tgs-safe-top, 0px) + 12px); }
        .tg-detail-bar .tg-home-brand b { display: block; }
        .tg-detail-bar.tg-home-bar { gap: 6px; }
        .tg-detail-bar .tg-home-tool, .tg-detail-bar .tg-home-window-mode { width: 36px; }
        .tg-detail-bar [data-go="settings"] { margin-left: 0; }
        .tg-detail-bar [data-go="settings"]::before { display: none; }
      }
      @media (max-width: 530px) { .tg-detail-bar .tg-home-brand b { display: none; } }
      @media (max-width: 389px) { .tg-detail-bar .tg-home-window-mode { display: none; } }
      @media (prefers-reduced-motion: reduce) { .tg-detail-bar.tg-home-bar, .tg-detail-bar .tg-detail-back { transition: none; } }
      html[data-tigerest-motion="off"] :is(.tg-detail-bar.tg-home-bar, .tg-detail-bar .tg-detail-back) { transition: none; }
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

    function imageAddress(item, api, maxWidth) {
        const art = artOf(item);
        if (!art || typeof api?.getImageUrl !== 'function') return '';
        const width = maxWidth || Math.min(2560, Math.max(960, Math.round((window.innerWidth || 1440) * .75 * (window.devicePixelRatio || 1) / 160) * 160));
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

    // Seasons and episodes as Emby gives them: what this page and the native one
    // (workModel.js) both go by. No document in here.
    const EPISODE_FIELDS = 'Overview,PrimaryImageAspectRatio,RunTimeTicks,SpecialEpisodeNumbers';
    const seasonLabel = season => season.Name || (season.IndexNumber === 0 ? '特别篇' :
        number(season.IndexNumber) !== null ? '第 ' + season.IndexNumber + ' 季' : '本季');
    const clock = ticks => {
        const seconds = Math.floor(ticks / 10000000), minutes = Math.floor(seconds / 60);
        const pair = n => String(n).padStart(2, '0');
        return (minutes >= 60 ? Math.floor(minutes / 60) + ':' : '') + pair(minutes % 60) + ':' + pair(seconds % 60);
    };
    const onServer = (row, server) => token(row?.Id) && (!row.ServerId || String(row.ServerId) === server);
    // Emby merges series folders: the requested show's seasons can have
    // different SeriesIds. Prefer the selected season's ID over its folder.
    function inSeason(row, season, seasons, series) {
        if (row.SeasonId === season.Id) return true;
        if (!row.SeasonId) return !row.SeriesId || row.SeriesId === (season.SeriesId || series);
        // A server can interleave specials from S00 with regular episodes.
        const special = row.ParentIndexNumber === 0 || row.IsSpecialEpisode ||
            seasons.some(s => s.Id === row.SeasonId && (s.IndexNumber === 0 || s.IsSpecialSeason));
        return special && (!row.SeriesId || row.SeriesId === series || seasons.some(s => s.SeriesId === row.SeriesId));
    }
    // The seasons of the show an item belongs to. The item's own is always one of them.
    function seasonsOf(answer, item, series, server) {
        const current = item.Type === 'Season' ? item.Id : item.Type === 'Episode' ? token(item.SeasonId) : '';
        const seasons = (answer?.Items || []).filter(row => onServer(row, server) && (!row.Type || row.Type === 'Season'));
        if (current && !seasons.some(row => row.Id === current)) {
            seasons.push(item.Type === 'Season' ? item : {Id:current, Type:'Season', Name:item.SeasonName, IndexNumber:item.ParentIndexNumber, SeriesId:series});
        }
        return seasons;
    }
    // The season a page opens with; next is the show's next episode, for a series.
    function firstSeason(seasons, item, next) {
        const current = item.Type === 'Season' ? item.Id : item.Type === 'Episode' ? token(item.SeasonId) : '';
        const preferred = current || next?.SeasonId;
        const index = number(item.Type === 'Episode' ? item.ParentIndexNumber : next?.ParentIndexNumber);
        const season = seasons.find(row => row.Id === preferred) || seasons.find(row => index !== null && row.IndexNumber === index)
            || seasons.find(row => row.IndexNumber !== 0 && !row.IsSpecialSeason) || seasons[0];
        return !season || (item.Type === 'Episode' && !current && (index === null || season.IndexNumber !== index)) ? null : season;
    }
    // Some servers cap each response. A season counts only once every
    // advertised item has been read; null when nobody waits for it any more.
    // An answer that is not as expected leaves the web page with Emby's own list. Where there
    // is none (lenient), what the server gives for the season is shown: only what is no episode
    // or comes twice is left out.
    async function readSeason({api, series, season, seasons, user, server, signal, active, fields = EPISODE_FIELDS, lenient = false}) {
        const rows = [], ids = new Set();
        let total, read = 0;
        do {
            const result = await api.getEpisodes(series, {UserId:user, SeasonId:season.Id, EnableUserData:true, ImageTypeLimit:1,
                Fields:fields, StartIndex:read, Limit:250}, signal);
            if (!active()) return null;
            if (!result?.Items?.length) throw Object.assign(Error('Empty season'), {empty: !read && !!result?.Items});
            read += result.Items.length;
            for (const row of result.Items) {
                if (lenient && onServer(row, server) && ((row.Type && row.Type !== 'Episode') || ids.has(row.Id))) continue;
                if (!onServer(row, server) || (row.Type && row.Type !== 'Episode') || !(lenient || inSeason(row, season, seasons, series)) || ids.has(row.Id)) throw Error('Unexpected episode');
                ids.add(row.Id);
                rows.push(row);
            }
            total = Number(result.TotalRecordCount);
        } while (read < total);
        if (!rows.length) throw Object.assign(Error('Empty season'), {empty: true});
        // Preserve the server's interleaved specials and multi-episode files.
        if (rows.every(row => number(row.IndexNumber) !== null && (!row.SeasonId || row.SeasonId === season.Id))) {
            rows.sort((a,b) => a.IndexNumber - b.IndexNumber);
        }
        return rows;
    }

    const shown = new WeakMap();
    // The native page draws these items itself. Emby's page then stays as Emby
    // made it, under the native one; the last item of each view is kept for
    // when that changes.
    const held = new WeakMap();
    const native = () => window.TigerestNativePages?.enabled?.() === true && !!window.TigerestWorkModel;

    // The wall plugin receives Emby's real router, including the poster-flight
    // wrapper. Keep native navigation until those services are available.
    let services = null, activeView = null;
    // The libraries of each account as last told: the next page has them at once, also when they cannot be asked for.
    const libraries = new Map();

    function navigation(view, state, api) {
        const {router} = services;
        const Gallery = window.TigerestHomeGallery;
        const {bar, links, tools, searchButton} = Gallery.createHeader({}, 'library');
        bar.classList.add('tg-detail-bar');
        bar.setAttribute(OWNED, 'detail-page');
        const signal = new AbortController();
        const live = () => !signal.signal.aborted && shown.get(view) === state && state.account === session()?.key;
        // Always at the top left, where the poster wall and the schedule have it.
        const back = document.createElement('button');
        back.type = 'button';
        back.className = 'tg-detail-back';
        back.setAttribute('aria-label', back.title = '返回');
        back.innerHTML = '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10 3L5 8l5 5"/></svg>';
        back.onclick = () => { if (live()) router.back(); };
        bar.prepend(back);
        const compact = matchMedia('(max-width: 760px)');

        const menuButton = document.createElement('button');
        menuButton.className = 'tg-home-tool tg-detail-menu-button';
        menuButton.type = 'button';
        menuButton.setAttribute('aria-label', '账户与更多菜单');
        menuButton.setAttribute('aria-expanded', 'false');
        menuButton.title = '账户与更多菜单';
        menuButton.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" aria-hidden="true"><circle cx="12" cy="8" r="3.6"/><path d="M4.5 20a7.5 6.5 0 0 1 15 0" stroke-linecap="round"/></svg>';
        tools.append(menuButton);
        // Keep the person icon until this account's image has actually loaded.
        async function showAvatar() {
            try {
                const id = api.getCurrentUserId?.();
                if (!id || !api.getCurrentUser || !api.getUserImageUrl) return;
                const user = await api.getCurrentUser();
                if (!live() || !user?.PrimaryImageTag || (user.Id && user.Id !== id)) return;
                const url = api.getUserImageUrl(id, {type: 'Primary', tag: user.PrimaryImageTag, height: 96, format: 'jpg'});
                if (!url) return;
                const image = new Image();
                image.alt = '';
                image.addEventListener('load', () => {
                    if (live()) menuButton.replaceChildren(image);
                }, {once: true, signal: signal.signal});
                image.src = url;
            } catch { /* The menu works without a profile picture. */ }
        }
        showAvatar();
        const hanging = Gallery.barMenu(bar, signal.signal, add => add('返回首页', () => run(home)));
        hanging.menu.classList.add('tg-detail-menu');
        const schedule = links.querySelector('[data-go=schedule]');
        const library = links.querySelector('[data-go=library]');
        const home = () => router.goHome ? router.goHome() : router.show('/home');
        const search = () => router.showSearch ? router.showSearch() : document.querySelector('.drawer-search, .headerSearchButton')?.click();
        searchButton.hidden = !router.showSearch && !document.querySelector('.drawer-search, .headerSearchButton');
        let folders = libraries.get(state.account) || null, week = null;
        const run = action => {
            if (!live()) return;
            hanging.close();
            Promise.resolve().then(action).catch(error => console.warn('Tigerest Theater: item navigation failed', error));
        };
        // The tabs of the bar go to the side they stand on; a folder is the
        // same tab as this page and takes its place.
        const visit = (to, item, navigate) => window.TigerestHomeMotion
            ? window.TigerestHomeMotion.openLibrary({library: item, navigate, to, from: 'detail'}) : navigate();
        const openFolder = item => visit('library', item, () => router.showItem({...item, ServerId: api.serverId()}, api.serverId()));
        const actions = {
            home, search,
            favorites: () => visit('favorites', Gallery.FAVORITES, () => router.show('/home?tab=favorites')),
            schedule: () => week && visit('schedule', week, () => window.TigerestAnimeWall.showSchedule({...week, ServerId: api.serverId()})),
            settings: () => window.tigerestOpenSettings(),
        };
        // The drawer holds the libraries too. They have a menu of their own. Until they are known, whatever
        // stands for an item of the server is taken for one.
        const isLibrary = (node, label) => {
            const id = node.dataset.id || node.closest('.itemsContainer')?.getItemFromElement?.(node)?.Id;
            return folders ? folders.some(folder => folder.Id === id || folder.Name === label) : Boolean(id);
        };
        const choices = (anchor, foldersOnly) => live() && hanging.open(anchor, entry => {
            const add = (label, action) => entry(label, () => run(action));
            if (!foldersOnly) {
                if (compact.matches) {
                    add('首页', home);
                    add('媒体库', () => choices(menuButton, true));
                    if (!schedule.hidden) add('新番时间表', actions.schedule);
                    add('收藏', actions.favorites);
                    entry(null);
                }
                if (router.showUserMenu) add('账户', () => router.showUserMenu({positionTo: menuButton, positionX: 'right', positionY: 'bottom', transformOrigin: 'right top'}));
                // Delegate server-specific commands (casting, client settings,
                // metadata etc.) to their own handlers. Never copy HTML or IDs.
                const selectors = '.skinHeader .headerRight button, .mainDrawer .navMenuOption';
                for (const node of document.querySelectorAll(selectors)) {
                    if (node.matches('.tigerest-window-minimize,#tigerest-message-entry,#tigerest-update-button,#tigerest-settings-button,.headerSearchButton,.drawer-search,.drawer-home') ||
                        (node.matches('.headerUserButton') && router.showUserMenu) ||
                        (node.id === 'tigerest-window-mode-button' && tools.querySelector('[data-tigerest-window-mode]')?.getClientRects().length) ||
                        node.disabled || node.closest('.hide,[hidden],.tigerest-moved-settings-row') ||
                        getComputedStyle(node).display === 'none') continue;
                    const label = (node.getAttribute('aria-label') || node.title || node.querySelector('.listItemBodyText')?.textContent || node.textContent || '').trim();
                    if (label && !isLibrary(node, label)) add(label, () => node.click());
                }
            } else {
                for (const folder of folders || []) add(folder.Name, () => openFolder(folder));
            }
        });
        menuButton.onclick = () => choices(menuButton, false);
        library.setAttribute('aria-expanded', 'false');
        library.setAttribute('aria-haspopup', 'true');
        bar.addEventListener('click', event => {
            const target = event.target.closest('[data-go]');
            if (!target) return;
            const name = target.dataset.go;
            if (name === 'library') choices(target, true);
            else if (actions[name]) run(actions[name]);
        });
        const scroll = () => bar.classList.toggle('is-scrolled', view.scrollTop > 12);
        view.addEventListener('scroll', scroll, {passive: true, signal: signal.signal});
        scroll();
        view.prepend(bar);
        view.classList.add('tg-detail-live');
        document.dispatchEvent(new Event('tigerest-message-entry-mounted'));
        if (api.getUserViews && window.TigerestHomeData) {
            // Every library, also those the home leaves out; the week is read from one the home may show.
            const data = new window.TigerestHomeData(api);
            data.views(signal.signal).then(async rows => {
                libraries.set(state.account, folders = rows.filter(row => row.Name));
                const home = await data.candidates(signal.signal, rows);
                if (!live()) return;
                week = Gallery.scheduleLibrary(home.filter(row => !row.kind));
                schedule.hidden = !(week && window.TigerestAnimeIndex?.instance?.enabled?.() && window.TigerestAnimeWall?.showSchedule);
            }).catch(() => { /* The home and original drawer commands still work offline. */ });
        }
        return () => { signal.abort(); bar.remove(); view.classList.remove('tg-detail-live'); };
    }

    function deactivate(view) {
        const state = shown.get(view);
        if (state?.closeNav) {
            // Removing the header shortens the scroll range. At the last row
            // Chromium clamps scrollTop before Emby has saved the old view.
            state.scrollTop = view.scrollTop;
            state.closeNav();
            state.closeNav = null;
        }
        if (activeView === view) activeView = null;
    }
    function activate(view, state, current) {
        if (activeView && activeView !== view) deactivate(activeView);
        activeView = view;
        if (!services?.router?.back || !window.TigerestHomeGallery?.createHeader || !current?.api ||
            !view.querySelector('.itemMainScrollSlider') || state.closeNav || !view.isConnected) return;
        state.closeNav = navigation(view, state, current.api);
        if (state.scrollTop != null) {
            view.scrollTop = state.scrollTop;
            delete state.scrollTop;
        }
        // Emby caches the series when opening an episode. Keep the actual
        // cards (including the return target), season, sort and tab until it
        // evicts the view. Only the active page owns the document controls.
        if (!state.closeSections && state.type !== 'Movie') {
            state.closeSections = makeSections(view, state.item, current.api, services.router);
        }
        if (!state.eviction && view.parentElement) {
            state.eviction = new MutationObserver(() => {
                if (!view.isConnected) clear(view);
            });
            state.eviction.observe(view.parentElement, {childList: true});
        }
    }
    function onViewHide(event) {
        if (event.target === activeView) deactivate(activeView);
    }

    // Episode and section controllers
    // The entire season flows with the detail page, including the last row. Keep Emby's
    // own sections alive so a missing API, a stale account or an empty season is safe.
    function makeEpisodes(view, item, api, router, host) {
        const series = token(item.Type === 'Series' ? item.Id : item.SeriesId);
        const account = session(), user = api?.getCurrentUserId?.(), server = account?.server || item.ServerId;
        if (!series || !user || !server || !host || typeof api.getEpisodes !== 'function' ||
            typeof router?.showItem !== 'function' || (item.ServerId && String(item.ServerId) !== server)) return () => {};

        const node = (tag, name, text) => {
            const el = document.createElement(tag);
            if (name) el.className = 'tg-ep-' + name;
            if (text != null) el.textContent = text;
            return el;
        };
        const style = node('style');
        style.setAttribute(OWNED, 'detail-page');
        style.textContent = `
          .itemView[data-tg-episodes="Series"] .seriesItemsSection,
          .itemView[data-tg-episodes="Season"] .trackListSection,
          .itemView[data-tg-episodes="Episode"] .moreFromSeasonSection { display:none !important }
          .tg-detail-episodes { --ep-ink:#f5f7fc; --ep-sub:#acb7c8; --ep-accent:var(--tgs-accent,#ffb638); min-width:0 }
          .tg-detail-episodes .tg-ep-tools { display:flex; flex-wrap:wrap; align-items:center; gap:10px clamp(8px,1.2vw,18px); padding-top:16px; margin-bottom:18px; color:var(--ep-ink) }
          .tg-detail-episodes button {
            appearance:none; -webkit-appearance:none; cursor:pointer; font:inherit; color:inherit; border:0; background:none; margin:0; padding:0; box-sizing:border-box;
          }
          .tg-detail-episodes button:focus-visible { outline:2px solid var(--ep-accent); outline-offset:3px }
          .tg-detail-episodes svg { display:block; pointer-events:none }
          /* All seasons side by side. Too many for the line, they have lines of their own above the rest. */
          .tg-detail-episodes .tg-ep-seasons { display:flex; flex-wrap:wrap; gap:8px; min-width:0; max-width:100% }
          .tg-detail-episodes .tg-ep-seasons .tg-ep-season { display:block; flex:none; width:auto; max-width:min(100%,20em); height:36px; padding:0 14px; overflow:hidden; white-space:nowrap; text-overflow:ellipsis;
            border-radius:10px; background:#ffffff14; color:#d6dce8; font-size:15px; font-weight:500; line-height:36px }
          .tg-detail-episodes .tg-ep-seasons .tg-ep-season[aria-pressed=true] { background:var(--ep-accent); color:var(--tgs-accent-ink,#14161c); font-weight:600 }
          .tg-detail-episodes .tg-ep-seasons span.tg-ep-season { padding:0; background:none; color:inherit; font-size:16px; font-weight:600 }
          .tg-detail-episodes .tg-ep-side { display:flex; flex:1 0 auto; align-items:center; gap:inherit }
          .tg-detail-episodes .tg-ep-count { color:var(--ep-sub); white-space:nowrap; margin-right:auto; font-size:14px; font-variant-numeric:tabular-nums }
          .tg-detail-episodes .tg-ep-switch { display:flex; flex:none; padding:3px; border-radius:10px; background:#ffffff10 }
          .tg-detail-episodes .tg-ep-tools button { display:grid; place-items:center; width:36px; height:32px; border-radius:7px; color:var(--ep-sub) }
          .tg-detail-episodes .tg-ep-switch [aria-pressed=true] { background:#ffffff21; color:white; box-shadow:0 2px 5px #0002 }
          .tg-detail-episodes .tg-ep-sort[aria-pressed=true] { color:var(--ep-accent) }
          .tg-detail-episodes .tg-ep-sort[aria-pressed=true] svg { transform:scaleY(-1) }
          .tg-detail-episodes .tg-ep-error { font-size:14px; color:var(--ep-sub); margin:0 0 16px }
          .tg-detail-episodes .tg-ep-cards { display:grid; grid-template-columns:repeat(5,minmax(0,1fr)); gap:28px clamp(12px,1.7vw,30px); align-items:start }
          .tg-detail-episodes .tg-ep-card { position:relative; min-width:0; color:var(--ep-ink); --still-width:100% }
          .tg-detail-episodes .tg-ep-link { display:block; width:100%; text-align:left; border-radius:12px }
          .tg-detail-episodes .tg-ep-still { display:block; position:relative; overflow:hidden; aspect-ratio:16/9; width:var(--still-width); border-radius:12px; background:linear-gradient(140deg,#29303e,#18202b); box-shadow:inset 0 0 0 1px #ffffff0d }
          .tg-detail-episodes .tg-ep-still img.cardImage { display:block; position:absolute; inset:0; object-fit:cover; width:100%; height:100%; opacity:1; transform:none }
          .tg-detail-episodes .tg-ep-still > svg { position:absolute; inset:0; margin:auto; color:#9daac0; opacity:.78 }
          .tg-detail-episodes .tg-ep-runtime, .tg-detail-episodes .tg-ep-tick {
            position:absolute; display:grid; place-items:center; color:white; background:#0d1019c4; border-radius:5px; font-size:12px; line-height:20px; backdrop-filter:blur(8px);
          }
          .tg-detail-episodes .tg-ep-runtime { right:9px; bottom:9px; padding:1px 6px; font-variant-numeric:tabular-nums }
          .tg-detail-episodes .tg-ep-tick { border-radius:50%; width:22px; height:22px; left:9px; top:9px }
          /* Begun: where it stopped, the way a player draws it. */
          .tg-detail-episodes .tg-ep-progress { position:absolute; inset:auto 0 0; display:flex; align-items:center; gap:8px; padding:26px 10px 9px; color:#fff; background:linear-gradient(transparent,#06080dd9 78%); font-size:12px; font-weight:600; line-height:16px; font-variant-numeric:tabular-nums }
          .tg-detail-episodes .tg-ep-progress b { flex:1; min-width:0; height:5px; overflow:hidden; border-radius:3px; background:#ffffff5c }
          .tg-detail-episodes .tg-ep-progress i { display:block; min-width:5px; height:100%; background:var(--ep-accent); border-radius:3px }
          .tg-detail-episodes .tg-ep-progress span:last-child { font-weight:500; color:#d6dce8 }
          .tg-detail-episodes .tg-ep-current { position:absolute; right:9px; top:9px; padding:1px 8px; border-radius:5px; background:var(--ep-accent); color:var(--tgs-accent-ink,#14161c); font-size:12px; font-weight:600; line-height:20px }
          .tg-detail-episodes .tg-ep-text small.is-begun { color:var(--ep-accent) }
          .tg-detail-episodes [aria-current=true] .tg-ep-still { outline:2px solid var(--ep-accent); outline-offset:2px }
          .tg-detail-episodes .tg-ep-text { display:block; min-width:0 }
          .tg-detail-episodes .tg-ep-text strong, .tg-detail-episodes .tg-ep-text small { display:block; overflow:hidden; white-space:nowrap; text-overflow:ellipsis; line-height:1.45 }
          .tg-detail-episodes .tg-ep-text strong { font-size:clamp(15px,1.1vw,19px); font-weight:600; margin-top:12px }
          .tg-detail-episodes .tg-ep-number { margin-right:10px; font-weight:500; font-size:.93em; color:#97a4bb }
          .tg-detail-episodes .tg-ep-text small { font-size:13px; margin-top:5px; color:var(--ep-sub) }
          .tg-detail-episodes .tg-ep-overview { display:none }
          .tg-detail-episodes .tg-ep-play { position:absolute; top:0; left:calc(var(--still-width) / 2); margin-top:calc(var(--still-width) * .28125); transform:translate(-50%,-50%); display:grid; place-items:center; border-radius:50%; background:white; color:#121621; width:42px; height:42px; opacity:0; pointer-events:none }
          .tg-detail-episodes .tg-ep-play:focus-visible { opacity:1; pointer-events:auto }
          @media (hover:hover) {
            .tg-detail-episodes .tg-ep-card:hover .tg-ep-play { opacity:1; pointer-events:auto }
            .tg-detail-episodes .tg-ep-card:hover img.cardImage { transform:scale(1.04); filter:brightness(.85) }
            .tg-detail-episodes .tg-ep-tools button:hover { color:var(--ep-accent) }
            .tg-detail-episodes .tg-ep-seasons .tg-ep-season[aria-pressed=false]:hover { background:#ffffff26; color:#fff }
          }
          @media (prefers-reduced-motion:no-preference) {
            .tg-detail-episodes .tg-ep-still img.cardImage { transition:transform .22s ease, filter .18s ease }
            .tg-detail-episodes .tg-ep-play { transition:opacity .15s ease }
          }
          html[data-tigerest-motion="off"] .tg-detail-episodes :is(.tg-ep-still img.cardImage, .tg-ep-play) { transition:none }
          @media (max-width:1279px) { .tg-detail-episodes .tg-ep-cards { grid-template-columns:repeat(4,minmax(0,1fr)) } }
          @media (max-width:920px) { .tg-detail-episodes .tg-ep-cards { grid-template-columns:repeat(3,minmax(0,1fr)) } }
          @media (max-width:600px) {
            .tg-detail-episodes .tg-ep-cards { grid-template-columns:repeat(2,minmax(0,1fr)); gap:20px 12px }
            .tg-detail-episodes .tg-ep-tools { gap:6px; margin-bottom:14px }
            .tg-detail-episodes .tg-ep-tools .tg-ep-sort { flex:none }
            /* On a phone they are one line to swipe. */
            .tg-detail-episodes .tg-ep-seasons { flex-wrap:nowrap; overflow-x:auto; scrollbar-width:none; overscroll-behavior-x:contain; touch-action:pan-x pan-y }
            .tg-detail-episodes .tg-ep-seasons::-webkit-scrollbar { display:none }
            .tg-detail-episodes .tg-ep-seasons .tg-ep-season { max-width:15em; height:34px; line-height:34px; padding:0 12px; font-size:14px }
            .tg-detail-episodes .tg-ep-count, .tg-detail-episodes .tg-ep-text small { font-size:12px }
            .tg-detail-episodes .tg-ep-still { border-radius:9px }
            .tg-detail-episodes .tg-ep-runtime { right:5px; bottom:6px; padding:0 4px; font-size:11px; line-height:18px }
            .tg-detail-episodes .tg-ep-current { right:6px; top:6px; padding:0 6px; font-size:11px; line-height:18px }
            .tg-detail-episodes .tg-ep-progress { gap:6px; padding:20px 8px 6px; font-size:11px }
            .tg-detail-episodes .tg-ep-progress b { height:4px }
            .tg-detail-episodes .tg-ep-tick { left:6px; top:6px; width:19px; height:19px }
            .tg-detail-episodes .tg-ep-number { margin-right:6px }
            .tg-detail-episodes .tg-ep-text strong { margin-top:9px; font-size:14px }
          }
          @media (max-width:374px) {
            .tg-detail-episodes .tg-ep-tools { gap:4px }
            .tg-detail-episodes .tg-ep-switch button { width:32px }
            .tg-detail-episodes .tg-ep-count span { position:absolute; width:1px; height:1px; overflow:hidden; clip-path:inset(50%) }
          }
          .tg-detail-episodes .tg-ep-cards.is-list { grid-template-columns:minmax(0,1fr); gap:0 }
          .tg-detail-episodes .is-list .tg-ep-card { --still-width:min(38%,256px); border-bottom:1px solid #ffffff17; padding-bottom:16px; margin-bottom:16px }
          .tg-detail-episodes .is-list .tg-ep-link { display:flex; align-items:center; gap:clamp(12px,2vw,24px) }
          .tg-detail-episodes .is-list .tg-ep-still { flex:none }
          .tg-detail-episodes .is-list strong { margin-top:0 }
          @media (min-width:601px) {
            .tg-detail-episodes .is-list .tg-ep-overview { display:-webkit-box; -webkit-box-orient:vertical; -webkit-line-clamp:2; overflow:hidden; margin-top:10px; color:var(--ep-sub); font-size:14px; line-height:1.6 }
          }
        `;

        const icon = (path, size = 19) => {
            const svg = document.createElementNS('http://www.w3.org/2000/svg','svg');
            svg.setAttribute('viewBox','0 0 24 24');
            svg.setAttribute('width',size); svg.setAttribute('height',size);
            svg.setAttribute('aria-hidden','true');
            const line = document.createElementNS(svg.namespaceURI,'path');
            line.setAttribute('d',path); line.setAttribute('stroke','currentColor'); line.setAttribute('stroke-width','2');
            line.setAttribute('stroke-linejoin','round'); line.setAttribute('stroke-linecap','round'); line.setAttribute('fill','none');
            svg.append(line);
            return svg;
        };
        const button = (name, title, path) => {
            const el = node('button', name);
            el.type = 'button';
            el.setAttribute('aria-label', el.title = title);
            if (path) el.append(icon(path));
            return el;
        };
        const tools = node('div','tools'), choose = node('div','seasons');
        const count = node('span','count'), error = node('div','error'), cards = node('div','cards');
        const sort = button('sort','改为倒序','M3 5h11M3 11h8M3 17h5M18 8v12m-4-4 4 4 4-4');
        const grid = button('grid','网格视图','M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z');
        const list = button('list','列表视图','M3 5h1m4 0h13M3 12h1m4 0h13M3 19h1m4 0h13');
        const toggle = node('div','switch'), side = node('div','side');
        choose.setAttribute('role','group');
        choose.setAttribute('aria-label','选择季');
        error.setAttribute('role','status');
        error.hidden = true;
        toggle.append(grid,list);
        side.append(count,sort,toggle);
        tools.append(choose,side);

        const detail = shown.get(view);
        let disposed = false, menuOpen = false, descending = false;
        let selected, seasons = [], episodes = [], pending, refreshTimer;
        const initial = new AbortController();
        const {events, playback} = services || {};
        const live = () => !disposed && host.isConnected && view.contains(host) && session()?.key === account?.key
            && (!view.dataset.tgItem || view.dataset.tgItem === String(item.Id));
        const label = seasonLabel;
        const open = (row, event) => {
            if (!live() || !row || window.TigerestHomeMotion?.busy) return;
            if (row.Id === item.Id) {
                view.scrollTo?.({top:0});
                // Keep the next Tab in the header after keyboard activation.
                // A tap or mouse click should only move the scroll position.
                if (event?.detail === 0) {
                    for (const selector of ['.mainDetailButtons .btnResume', '.mainDetailButtons .btnMainPlay', '.tg-detail-back']) {
                        const target = view.querySelector(selector);
                        if (!target || target.disabled || !target.getClientRects().length) continue;
                        target.focus({preventScroll:true});
                        if (document.activeElement === target) break;
                    }
                }
                return;
            }
            router.showItem({...row, ServerId:server}, server);
        };
        async function play(row) {
            if (!live()) return;
            try {
                const position = Number(row.UserData?.PlaybackPositionTicks);
                await playback.play({ids:[row.Id], serverId:server, fullscreen:true, ...(position > 0 ? {startPositionTicks:position} : {})});
            } catch { open(row); }
        }
        // Use the server's permission-aware item menu, including mark played and queue.
        async function menu(event, row, anchor) {
            if (!live() || !row || !api.getItem || !window.Emby?.importModule) return;
            event.preventDefault();
            if (menuOpen) return;
            menuOpen = true;
            try {
                const [fresh, loaded, currentUser] = await Promise.all([
                    api.getItem(user, row.Id), window.Emby.importModule('./modules/itemcontextmenu.js'), api.getCurrentUser?.()
                ]);
                const actions = loaded?.show ? loaded : loaded?.default;
                if (!live() || !anchor.isConnected || !onServer(fresh, server) || fresh.Id !== row.Id ||
                    (fresh.Type && row.Type && fresh.Type !== row.Type)) return;
                const did = await actions?.show?.({items:[fresh], user:currentUser, play:true, queue:true, programInfo:true,
                    positionTo:anchor, positionY:'bottom', positionX:'after', ...(event.clientX || event.clientY
                        ? {positionClientX:event.clientX, positionClientY:event.clientY} : {})});
                if (did) refresh();
            } catch (e) {
                if (e && live()) console.warn('Tigerest Theater: episode menu unavailable');
            } finally { menuOpen = false; }
        }
        function card(row) {
            const current = item.Type === 'Episode' && row.Id === item.Id;
            const seen = !!row.UserData?.Played, hidden = !seen && detail.hideSpoilers;
            const missing = row.IsMissing || row.LocationType === 'Virtual' || row.IsVirtualUnaired;
            const n = number(row.IndexNumber), end = number(row.IndexNumberEnd);
            const index = n === null ? '' : String(n).padStart(2,'0') + (end > n ? '–' + end : '');
            const own = hidden ? '' : row.Name && (window.TigerestHomeGallery?.episodeTitle?.(row) ?? row.Name);
            const title = own || (index ? '第 ' + index + ' 集' : '单集');
            const full = index && own ? '第 ' + index + ' 集 ' + title : title;
            const article = node('article','card'), link = button('link',full), still = node('span','still');
            article.dataset.id = row.Id;
            if (current) link.setAttribute('aria-current','true');
            // Keep img.cardImage and data-id: homeMotion uses them to fly back to this exact card.
            const address = !hidden && imageAddress(row, api, 640);
            if (address) {
                const image = node('img');
                image.className = 'cardImage'; image.alt = ''; image.loading = 'lazy'; image.decoding = 'async'; image.draggable = false;
                image.onerror = () => image.remove();
                image.src = address;
                still.append(image);
            } else if (hidden) {
                still.append(icon('M3 3l18 18M9.7 5.4A11 11 0 0 1 12 5c6 0 10 7 10 7a20 20 0 0 1-3.1 3.9M6.1 6.9A20 20 0 0 0 2 12s4 7 10 7c1.9 0 3.5-.6 4.9-1.5M10 10a3 3 0 0 0 4 4',20));
            }
            const ticks = Number(row.RunTimeTicks), pos = Number(row.UserData?.PlaybackPositionTicks);
            const pct = ticks > 0 && pos > 0 ? pos * 100 / ticks : Number(row.UserData?.PlayedPercentage);
            const duration = ticks > 0 ? clock(ticks) : '';
            const begun = !seen && pct > 0, left = ticks > 0 && pos > 0 && pos < ticks ? Math.max(1, Math.floor((ticks - pos) / 600000000)) : 0;
            if (current) still.append(node('span','current','当前集'));
            if (duration && !begun) still.append(node('span','runtime',duration));
            if (seen) {
                const tick = node('span','tick');
                tick.append(icon('M5 12l4 4L19 6',16));
                still.append(tick);
            } else if (begun) {
                const progress = node('span','progress'), track = node('b'), bar = node('i');
                bar.style.width = Math.min(pct,100) + '%';
                track.append(bar);
                progress.append(...(pos > 0 ? [node('span',null,clock(pos))] : []), track, ...(duration ? [node('span',null,duration)] : []));
                still.append(progress);
            }
            const state = missing ? '尚未入库' : seen ? '已看完' : !begun ? '未观看' :
                '已看 ' + Math.max(1,Math.min(Math.round(pct),99)) + '%' + (left ? ' · 还剩 ' + left + ' 分钟' : '');
            const text = node('span','text'), name = node('strong');
            if (index && own) name.append(node('span','number',index));
            name.append(title);
            const status = node('small',null,state);
            status.classList.toggle('is-begun',begun && !missing);
            text.append(name,status);
            if (row.Overview && !hidden) text.append(node('span','overview',row.Overview));
            link.setAttribute('aria-label', [full, hidden && '已隐藏剧透', current && '当前集', duration, pos > 0 && begun && '看到 ' + clock(pos), state].filter(Boolean).join('，'));
            link.append(still,text);
            link.onclick = event => open(row, event);
            article.append(link);
            if (!missing && typeof playback?.play === 'function') {
                const quick = button('play','播放' + full,'M6 4l13 8-13 8z');
                quick.onclick = () => play(row);
                article.append(quick);
            }
            article.oncontextmenu = e => menu(e,row,article);
            return article;
        }

        function layout(rows) {
            cards.classList.toggle('is-list', rows);
            grid.setAttribute('aria-pressed', String(!rows));
            list.setAttribute('aria-pressed', String(rows));
        }
        grid.onclick = () => layout(false);
        list.onclick = () => layout(true);
        layout(false);
        function arrange() {
            sort.setAttribute('aria-pressed',String(descending));
            sort.setAttribute('aria-label',sort.title = descending ? '改为正序' : '改为倒序');
            const old = document.activeElement, focused = old?.closest?.('.tg-ep-card');
            const at = focused && cards.contains(focused) ? focused.dataset.id : null;
            const rows = descending ? [...episodes].reverse() : episodes;
            cards.replaceChildren(...rows.map(card));
            if (at) Array.from(cards.children).find(el => el.dataset.id === at)
                ?.querySelector(old.classList.contains('tg-ep-play') ? '.tg-ep-play' : '.tg-ep-link')?.focus({preventScroll:true});
            count.replaceChildren(episodes.filter(row => row.UserData?.Played).length + ' / ' + episodes.length, node('span',null,' 集已看'));
        }
        sort.onclick = () => { descending = !descending; arrange(); };
        // Every season is a button; a show with one has its name there.
        function offer() {
            choose.replaceChildren(...seasons.map(season => {
                const el = seasons.length > 1 ? button('season',label(season)) : node('span','season');
                el.textContent = label(season);
                el.dataset.id = season.Id;
                el.onclick = seasons.length > 1 ? () => load(season) : null;
                el.oncontextmenu = e => menu(e, season, el);
                return el;
            }));
        }
        function mark(season) {
            for (const el of choose.children) {
                const on = el.dataset.id === season.Id;
                if (seasons.length > 1) el.setAttribute('aria-pressed',String(on));
                // Only their own line moves, never the page.
                if (on && choose.scrollWidth > choose.clientWidth) choose.scrollLeft = el.offsetLeft - choose.offsetLeft - (choose.clientWidth - el.offsetWidth) / 2;
            }
        }

        // Take over from the original page only with a whole season, with no
        // nested scroller.
        async function load(season) {
            if (!live() || !season) return;
            pending?.abort();
            const request = pending = new AbortController();
            const active = () => live() && pending === request;
            cards.setAttribute('aria-busy','true');
            error.hidden = true;
            mark(season);
            try {
                const rows = await readSeason({api, series, season, seasons, user, server, signal: request.signal, active});
                if (!rows) return;
                // A cached detail can reappear during the return animation. Do not
                // replace the target image when its episode data hasn't changed.
                if (selected === season && episodes.length === rows.length &&
                    rows.every((row,i) => JSON.stringify(row) === JSON.stringify(episodes[i]))) return;
                episodes = rows;
                selected = season;
                arrange();
                if (!style.parentNode) {
                    host.append(style,tools,error,cards);
                    host.dataset.tgEpisodesReady = 'true';
                    view.dataset.tgEpisodes = item.Type;
                    mark(season);   // it has a size only now
                }
            } catch {
                if (active() && selected) {
                    mark(selected);
                    error.hidden = false;
                    error.textContent = '暂时无法加载，已保留' + label(selected) + '。';
                }
            } finally {
                if (pending === request) { pending = null; cards.removeAttribute('aria-busy'); }
            }
        }

        async function start() {
            const signal = initial.signal;
            const optional = fn => Promise.resolve().then(fn).catch(() => null);
            const [result, resume] = await Promise.all([
                optional(() => api.getSeasons?.(series,{UserId:user, EnableImages:false},signal)),
                item.Type === 'Series' && optional(() => api.getResumableItemsFromSeries?.({SeriesId:series, UserId:user, Limit:1, EnableImages:false},signal)),
                detail.settingsReady
            ]);
            if (!live()) return;
            seasons = seasonsOf(result, item, series, server);
            detail.seriesIds = new Set([series, ...seasons.map(row => token(row.SeriesId)).filter(Boolean)]);
            const season = firstSeason(seasons, item, resume?.Items?.[0]);
            if (!season) return;
            offer();
            await load(season);
        }
        function refresh() {
            if (!selected || pending || !live()) return;
            clearTimeout(refreshTimer);
            refreshTimer = setTimeout(() => { if (!pending) load(selected); }, 160);
        }
        function onMessage(event, message) {
            const data = message?.Data;
            if (message?.MessageType !== 'UserDataChanged' || (data?.UserId && data.UserId !== user)) return;
            const ids = new Set(data?.UserDataList?.map?.(row => row.ItemId));
            if (selected && (ids.has(series) || ids.has(selected.Id) || (selected.SeriesId && ids.has(selected.SeriesId)) ||
                episodes.some(row => ids.has(row.Id)))) refresh();
        }
        if (events?.on && events?.off) {
            events.on(api,'message',onMessage);
            if (playback) events.on(playback,'playbackstop',refresh);
        }
        detail.refreshSpoilers = () => { if (episodes.length && live()) arrange(); };
        view.addEventListener('viewshow',refresh);
        start().catch(() => {}); // Emby's own list stays visible on a failed first read.
        return () => {
            disposed = true;
            delete detail.seriesIds;
            delete detail.refreshSpoilers;
            initial.abort(); pending?.abort(); clearTimeout(refreshTimer);
            view.removeEventListener('viewshow',refresh);
            if (events?.on && events?.off) {
                events.off(api,'message',onMessage);
                if (playback) events.off(playback,'playbackstop',refresh);
            }
            if (style.parentNode) {
                delete view.dataset.tgEpisodes;
                delete host.dataset.tgEpisodesReady;
                for (const el of [style,tools,error,cards]) el.remove();
            }
        };
    }

    // Keep Emby's scrollers, forms and lazy sections in their original parents.
    // A section belongs to a tab even while Emby has it hidden or is filling it.
    function makeSections(view, item, api, router) {
        if (!['Series', 'Season', 'Episode'].includes(item.Type)) return () => {};
        const labels = {episodes: '剧集', comments: '评论', cast: '演职人员', facts: '作品资料', related: '相关推荐'};
        const emptyText = {episodes: '暂无可显示的剧集', comments: '暂无可用的评论区', cast: '暂无演职人员信息',
            facts: '暂无作品资料', related: '暂无相关推荐'};
        const prefix = 'tg-section-' + (makeSections.serial = (makeSections.serial || 0) + 1) + '-';
        const root = document.createElement('section'), style = document.createElement('style');
        root.className = 'tg-detail-sections';
        root.setAttribute('data-tigerest-owned', 'detail-page');
        style.textContent = `
            .tg-detail-sections {
                position:relative; box-sizing:border-box; width:100%; min-width:0; margin:0;
                padding-left:var(--tg-detail-left,4vw); padding-right:var(--tg-detail-right,4vw);
                color:var(--tgs-text,#f6f8fc); font-family:inherit; text-align:start;
            }
            .tg-detail-sections [hidden], .itemView [data-tg-section-inactive] { display:none !important; }
            .itemView .aboutSection.hide[data-tg-season-info] { display:block !important; }
            .tg-detail-section-head {
                display:flex; align-items:center; gap:clamp(22px,3.65vw,46px); min-width:0;
                overflow-x:auto; overflow-y:hidden; scrollbar-width:none; overscroll-behavior-x:contain;
                box-shadow:inset 0 -1px #ffffff20;
            }
            .tg-detail-section-head::-webkit-scrollbar { display:none; }
            .tg-detail-section-head [role="tab"] {
                position:relative; display:inline-flex; flex:none; align-items:center; justify-content:center;
                gap:.65em; height:clamp(60px,7.6vw,76px); margin:0; padding:0; border:0; background:none;
                font:inherit; font-size:clamp(16px,1.23vw,20px); font-weight:500; color:#aab7cb;
                line-height:1.4; white-space:nowrap; cursor:pointer; -webkit-tap-highlight-color:transparent;
            }
            .tg-detail-section-head [role="tab"] small { color:#97a6bc; font-size:.82em; font-weight:500; font-variant-numeric:tabular-nums; }
            .tg-detail-section-head [role="tab"]:hover { color:#fff; }
            .tg-detail-section-head [role="tab"][aria-selected="true"] { font-weight:700; color:#fff; }
            .tg-detail-section-head [role="tab"]:focus-visible { outline:2px solid var(--tgs-accent,#ffb638); outline-offset:-2px; border-radius:5px; }
            .tg-detail-section-head [role="tab"]::after {
                content:''; position:absolute; bottom:0; height:3px; border-radius:3px;
                width:2em; background:var(--tgs-accent,#ffb638); transform:scaleX(0);
            }
            .tg-detail-section-head [role="tab"][aria-selected="true"]::after { transform:scaleX(1); }
            @media (prefers-reduced-motion:no-preference) {
                .tg-detail-section-head [role="tab"]::after { transition:transform .16s ease-out; }
            }
            html[data-tigerest-motion="off"] .tg-detail-section-head [role="tab"]::after { transition:none; }
            @media (max-width:760px) {
                .itemView .itemMainScrollSlider.verticalSections:has(> .topDetailsContainer + .details-additionalContent > .tg-detail-sections) {
                    row-gap:12px;
                }
                .tg-detail-section-head { gap:20px; }
                .tg-detail-section-head [role="tab"] { height:44px; font-size:15px; }
            }
            /* She lies on the line under the tabs, where the picture has faded out. */
            .tg-detail-maid {
                position:absolute; right:calc(var(--tg-detail-right,4vw) + 1.6vw); top:calc(clamp(60px,7.6vw,76px) - 1px); z-index:1;
                width:clamp(210px,21vw,330px); aspect-ratio:720/378; transform:translateY(-100%); transform-origin:50% 0 /* her foot, as she is moved up */; pointer-events:none;
                background:var(--tg-art-lounge) 50% 100% / contain no-repeat;
            }
            @media (max-width:760px), (max-height:520px) { .tg-detail-maid { display:none; } }
            .tg-detail-section-empty { padding-block:28px 44px; line-height:1.75; color:#aab7cb; overflow-wrap:anywhere; }
            /* Only the comment panel is visible beside the tab list in this state.
               Leave Emby's row spacing alone when other native sections are active. */
            .itemView .details-additionalContent:has(> .tg-detail-sections ~ #tigerest-community:not([data-tg-section-inactive])) {
                row-gap:0;
            }
            .itemView .details-additionalContent > .tg-detail-sections ~ #tigerest-community { padding-top:0; }
            .itemView .details-additionalContent > .tg-detail-sections ~ #tigerest-community .tc-content > h2:first-child { display:none; }
            .itemView .details-additionalContent > .tg-detail-sections ~ #tigerest-community .tc-content {
                padding-left:var(--tg-detail-left,4vw) !important; padding-right:var(--tg-detail-right,4vw) !important;
            }`;
        const head = document.createElement('div'), episodes = document.createElement('div'), empty = document.createElement('div');
        head.className = 'tg-detail-section-head';
        head.setAttribute('role', 'tablist'); head.setAttribute('aria-label', '详情内容');
        episodes.className = 'tg-detail-episodes'; episodes.id = prefix + 'episodes';
        empty.className = 'tg-detail-section-empty'; empty.id = prefix + 'empty';
        empty.setAttribute('role', 'status'); empty.hidden = true;
        const maid = document.createElement('div');
        maid.className = 'tg-detail-maid'; maid.setAttribute('aria-hidden', 'true');
        root.append(style, head, maid, episodes, empty);
        const count = document.createElement('small');
        const tabs = Object.keys(labels).map(key => {
            const tab = document.createElement('button');
            tab.type = 'button'; tab.dataset.tgTab = key; tab.setAttribute('role', 'tab');
            tab.id = prefix + 'tab-' + key; tab.textContent = labels[key];
            if (key === 'comments') { count.hidden = true; tab.append(count); }
            head.append(tab);
            return tab;
        });
        episodes.setAttribute('role', 'tabpanel'); episodes.setAttribute('aria-labelledby', tabs[0].id);
        const facts = '.genresSection, .tagsSection, .studiosSection, .linksSection';
        const native = new Map();
        let active = 'episodes', parent, disposeEpisodes, lastTarget, sequence = 0;
        function group(node) {
            if (node.id === 'tigerest-community') return 'comments';
            if (node.matches('.peopleSection, #peopleSection, .castSection, #castCollapsible, .castCollapsible, .mainCreditsSection')) return 'cast';
            if (node.matches('.similarSection, .similarOnLiveTVCollapsible, .appearsOnListsSection, .linkedItems, .recommendationsSection')) return 'related';
            if (node.matches(facts) || node.matches('.aboutSection, .dateLastPlayedSection, .mediaInfoSection, .audioVideoMediaInfo, #mediaInfoCollapsible, .mediaInfoCollapsible')) return 'facts';
            return 'episodes';
        }
        // A direct Season link can have just episodes. Emby also leaves empty
        // section shells in the DOM and populates others after itemshow.
        const hasSeasonLinks = node => !!node.querySelector(':is(' + facts + '):not(.hide,[hidden]) a');
        function seasonTabs(nodes) {
            const keys = new Set(['episodes']);
            for (const node of nodes) {
                const key = group(node);
                if (keys.has(key) || node.matches('[hidden],.mediainfo-forcehide') || node.style.display === 'none') continue;
                if (node.matches('.hide')) {
                    if (node.matches('.aboutSection') && hasSeasonLinks(node)) keys.add(key);
                    continue;
                }
                // The scroller and its heading can precede the actual cards.
                if (node.querySelector('.itemsContainer') && !node.querySelector('.itemsContainer > *')) continue;
                // Comments remain useful even before the first message is posted.
                const content = node.children.length ? node.querySelector(
                    ':scope > :not(h2,h3,.sectionTitle,.hide,[hidden])') : node.textContent.trim();
                if (key === 'comments' || content) keys.add(key);
            }
            return keys;
        }
        function release(node, id) {
            node.removeAttribute('data-tg-section-inactive');
            node.removeAttribute('data-tg-season-info');
            if (id && node.id === id) node.removeAttribute('id');
            native.delete(node);
        }
        function detach() {
            disposeEpisodes?.(); disposeEpisodes = null;
            for (const [node, id] of native) release(node, id);
            root.remove(); episodes.replaceChildren(); delete episodes.dataset.tgEpisodesReady;
            parent = null; lastTarget = null;
        }
        function sync() {
            const next = view.querySelector('.details-additionalContent');
            if (parent && (parent !== next || root.parentElement !== parent)) detach();
            if (!next) return;
            if (!parent) {
                parent = next;
                parent.prepend(root);
                disposeEpisodes = makeEpisodes(view, item, api, router, episodes);
            }
            const community = view.querySelector('#tigerest-community');
            const pagination = community?.querySelector('.tc-pagination:not([hidden]) [aria-live]');
            const total = pagination?.textContent.match(/共\s*(\d+)\s*条/)?.[1] || '';
            if (count.textContent !== total) { count.textContent = total; count.hidden = !total; }
            // The plugin focuses a message's reply while its tab may still be
            // hidden. Reveal that target once, without trapping later tab changes.
            const status = community?.querySelector('.tc-status');
            const target = community?.querySelector('.tc-highlight') ||
                (/^目标(?:评论|回复)已不可用/.test(status?.textContent || '') ? status : null);
            const reveal = target && target !== lastTarget && active !== 'comments';
            lastTarget = target;
            if (reveal) active = 'comments';
            const nodes = new Set(Array.from(parent.children).filter(node =>
                node !== root && !node.matches('style,script,template,[data-tigerest-owned]')));
            // The Season track list is above the extra sections on Emby.
            if (item.Type === 'Season') {
                const tracks = view.querySelector('.trackListSection');
                if (tracks) nodes.add(tracks);
            }
            if (community) nodes.add(community);
            for (const [node, id] of native) if (!nodes.has(node)) release(node, id);
            const available = item.Type === 'Season' ? seasonTabs(nodes) : null;
            const fallback = available && !available.has(active);
            const restoreFocus = fallback && head.contains(document.activeElement);
            if (fallback) active = 'episodes';
            const controls = {episodes: [episodes.id], comments: [], cast: [], facts: [], related: []};
            let populated = active === 'episodes' && (episodes.dataset.tgEpisodesReady === 'true' || !!episodes.querySelector(':scope > :not(style,[hidden])'));
            for (const node of nodes) {
                const key = group(node);
                if (!native.has(node)) {
                    const id = node.id ? null : prefix + 'native-' + ++sequence;
                    if (id) node.id = id;
                    native.set(node, id);
                }
                controls[key].push(node.id);
                node.toggleAttribute('data-tg-section-inactive', active !== key);
                // Emby 4.9 fills the native links, then hides their parent on
                // seasons. Only reveal a group the server actually populated.
                if (item.Type === 'Season' && node.matches('.aboutSection')) {
                    node.toggleAttribute('data-tg-season-info', active === 'facts' && hasSeasonLinks(node));
                }
                if (active === key && !node.matches('.hide:not([data-tg-season-info]),[hidden],.mediainfo-forcehide') && node.style.display !== 'none') populated = true;
            }
            if (episodes.hidden !== (active !== 'episodes')) episodes.hidden = active !== 'episodes';
            if (empty.hidden !== populated) empty.hidden = populated;
            if (!populated && empty.textContent !== emptyText[active]) empty.textContent = emptyText[active];
            for (const tab of tabs) {
                const key = tab.dataset.tgTab, selected = key === active;
                const hidden = !!available && !available.has(key);
                if (tab.hidden !== hidden) tab.hidden = hidden;
                const ids = controls[key];
                if (selected && !populated) ids.push(empty.id);
                tab.tabIndex = selected ? 0 : -1;
                tab.setAttribute('aria-selected', String(selected));
                tab.setAttribute('aria-controls', ids.join(' ') || empty.id);
            }
            if (restoreFocus) {
                tabs[0].focus({preventScroll:true});
                revealTab(tabs[0]);
            } else if (reveal && active === 'comments') {
                revealTab(tabs[1]);
                (target === status ? tabs[1] : target).focus({preventScroll: true});
                target.scrollIntoView({block: 'center'});
            }
        }
        function revealTab(tab) {
            const box = head.getBoundingClientRect(), rect = tab.getBoundingClientRect();
            if (rect.left < box.left) head.scrollLeft += rect.left - box.left;
            else if (rect.right > box.right) head.scrollLeft += rect.right - box.right;
        }
        function select(tab) {
            if (tab.hidden) return;
            active = tab.dataset.tgTab;
            sync();
            tab.focus({preventScroll:true});
            revealTab(tab);
        }
        head.addEventListener('click', event => {
            const tab = event.target.closest('[role="tab"]');
            if (!tab) return;
            event.stopPropagation(); select(tab);
        });
        head.addEventListener('keydown', event => {
            const visible = tabs.filter(tab => !tab.hidden);
            const index = visible.indexOf(event.target);
            if (index < 0 || event.altKey || event.metaKey || event.ctrlKey) return;
            const step = {ArrowLeft: -1, ArrowRight: 1}[event.key];
            const next = event.key === 'Home' ? visible[0] : event.key === 'End' ? visible[visible.length - 1]
                : step ? visible[(index + step + visible.length) % visible.length] : null;
            if (next) { event.preventDefault(); event.stopPropagation(); select(next); }
        });
        // Ignore changes to the hero, card images and typing in the composer.
        // Neither the selected tab nor its underline needs to be recreated.
        const observer = new MutationObserver(records => {
            if (!parent || !view.contains(root) || records.some(({target}) =>
                target === parent || target === episodes || target.parentElement === parent ||
                (item.Type === 'Season' && target.matches('.itemsContainer') && parent.contains(target)) ||
                target.matches('.trackListSection, .tc-highlight') || target.closest(
                    '.tc-pagination, .tc-status, .aboutSection') || target.querySelector('.tc-highlight'))) sync();
        });
        observer.observe(view, {subtree:true, childList:true, attributes:true, attributeFilter:['class','hidden','data-tg-episodes-ready']});
        sync();
        return () => { observer.disconnect(); detach(); };
    }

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
    function paintTracks(view, item) {
        const form = view.querySelector('.trackSelections');
        if (!form) return;
        // Emby fills these asynchronously, rebuilding the video, audio and
        // subtitle choices on a version change. Only provide a read-only
        // summary when the server didn't render a visible video control.
        const visible = selector => form.querySelector(selector + ':not(.hide):not([hidden])');
        const version = visible('.selectSourceContainer'), video = visible('.selectVideoContainer');
        const source = item.MediaSources?.length === 1 ? item.MediaSources[0] : null;
        const stream = (source?.MediaStreams || item.MediaStreams)?.find(s => s.Type === 'Video');
        let quality = '';
        if (!version && !video && !form.matches('.hide,[hidden]')) {
            if (Number.isInteger(stream?.Height) && stream.Height > 0) {
                quality = stream.Height + (stream.IsInterlaced ? 'i' : 'p');
                if (source?.VideoType === 'BluRay') quality += ' · Blu-ray';
            } else if (typeof stream?.DisplayTitle === 'string') quality = stream.DisplayTitle;
        }
        episodeLabel(form, 'span', 'tg-track-quality', quality);

        // Only a real playback position deserves a timestamp. Preserve
        // the server's play handler, title and any linked resume details.
        const resume = view.querySelector('.mainDetailButtons .btnResume');
        if (!resume) return;
        const ticks = item.UserData?.PlaybackPositionTicks;
        const seconds = Number.isFinite(ticks) ? Math.floor(ticks / 1e7) : 0;
        const time = seconds > 0 ? [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60]
            .slice(seconds >= 3600 ? 0 : 1).map(n => String(n).padStart(2, '0')).join(':') : '';
        const stamp = episodeLabel(resume, 'span', 'tg-track-time', time);
        if (stamp && stamp !== resume.lastElementChild) resume.append(stamp);
    }
    function paintEpisode(view, item, concealed) {
        const label = episodeIndex(item);
        const title = concealed ? label || '单集' : typeof item.Name === 'string' ? item.Name.trim() : '';
        episodeLabel(view.querySelector('.itemSecondaryNameContainer'), 'h2', 'tg-episode-title', title);
        const index = episodeLabel(view.querySelector('.detail-mediaInfoPrimary'), 'div', 'tg-episode-index', concealed ? '' : label);
        if (index && !index.classList.contains('mediaInfoItem')) index.classList.add('mediaInfoItem');
        paintTracks(view, item);
    }

    function clear(view) {
        deactivate(view);
        const state = shown.get(view);
        state?.eviction?.disconnect();
        state?.closeSections?.();
        state?.observer?.disconnect();
        shown.delete(view);
        view.classList.remove('tg-detail', 'tg-detail-has-art', 'tg-detail-concealed');
        delete view.dataset.tgType;
        delete view.dataset.tgItem;
        view.style.removeProperty('--tg-detail-top');
        view.querySelectorAll(`[${OWNED}="detail-page"]`).forEach(node => node.remove());
    }

    // Share Emby's preference between the hero and the whole season. Never
    // request an unwatched still while an asynchronous settings read is pending.
    const concealed = state => state.type === 'Episode' && !!state.hideSpoilers && !state.item.UserData?.Played;

    function syncSpoilers(view, state) {
        if (state.type === 'Movie') return;
        const previous = state.hideSpoilers;
        if (state.settings) {
            try { state.hideSpoilers = !!state.settings.hideEpisodeSpoilerInfo?.(); }
            catch { state.hideSpoilers = true; }
        } else if (!state.settingsReady && typeof window.Emby?.importModule === 'function') {
            state.hideSpoilers = true;
            state.settingsReady = Promise.resolve()
                .then(() => window.Emby.importModule('./modules/common/usersettings/usersettings.js'))
                .then(settings => {
                    const current = session();
                    if (shown.get(view) !== state || state.account !== current?.key) return;
                    state.settings = settings?.default || settings || {};
                    syncSpoilers(view, state);
                    if (state.concealed !== concealed(state)) paintHeader(view, state, current.api);
                }, () => { state.settingsReady = null; }); // Retry on the next visit.
        }
        if (previous !== state.hideSpoilers) state.refreshSpoilers?.();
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
            held.delete(view);
            if (id) view.dataset.tgItem = id;
            return;
        }
        const server = current.server || String(item.ServerId || '');
        if (previous && (previous.id !== id || previous.server !== server || previous.type !== item.Type)) clear(view);
        view.dataset.tgItem = id;
        held.set(view, item);
        if (native()) {
            if (previous) { clear(view); view.dataset.tgItem = id; }
            view.removeAttribute('data-tigerest-ambient-art');
            return;
        }
        mountStyle();
        view.classList.add('tg-detail');
        view.dataset.tgType = item.Type;
        const state = shown.get(view) || {id, type: item.Type, server, account: current.key};
        shown.set(view, state);
        state.item = item;
        syncSpoilers(view, state);
        activate(view, state, current);
        if (item.Type === 'Episode' && !state.observer) {
            let frame = 0;
            state.observer = new MutationObserver(() => {
                if (frame) return;
                frame = requestAnimationFrame(() => {
                    frame = 0;
                    if (shown.get(view) !== state || state.account !== session()?.key) return;
                    if (state.concealed !== concealed(state)) paintHeader(view, state, current.api);
                    else paintEpisode(view, state.item, state.concealed);
                });
            });
            const main = view.querySelector('.detailMainContainer') || view;
            state.observer.observe(main, {childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'hidden']});
        }
        paintHeader(view, state, current.api);
    }

    function paintHeader(view, state, api) {
        const {item} = state;
        state.concealed = concealed(state);
        view.classList.toggle('tg-detail-concealed', state.concealed);
        if (item.Type === 'Episode') paintEpisode(view, item, state.concealed);
        const address = state.concealed ? '' : imageAddress(item, api);
        // The same picture, small, behind the whole page; none while it is concealed.
        let ambient = '';
        if (address) { const small = new URL(address); small.searchParams.set('maxWidth', '320'); small.searchParams.set('quality', '70'); ambient = small.href; }
        if (view.getAttribute('data-tigerest-ambient-art') !== ambient) view.setAttribute('data-tigerest-ambient-art', ambient);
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
        const top = slider.getBoundingClientRect().top - view.getBoundingClientRect().top + view.scrollTop + parseFloat(getComputedStyle(slider).paddingTop || '0');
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
        if (activeView && activeView !== view && view?.classList?.contains('view')) deactivate(activeView);
        if (!view?.classList?.contains('itemView')) return;
        const state = shown.get(view), current = session();
        if (state && state.account !== current?.key) clear(view);
        // The native pages have come or gone since it was left.
        else if (window.TigerestNativePages && view.dataset.tgItem && held.has(view) && native() === !!state) show(view, held.get(view));
        else if (state) {
            syncSpoilers(view, state);
            if (state.concealed !== concealed(state)) paintHeader(view, state, current.api);
            activate(view, state, current);
        }
        appeared.set(view, performance.now());
    }
    function waiting(view, id) {
        if (!view?.classList?.contains('itemView') || !token(String(id ?? ''))) return false;
        if (view.dataset.tgItem === String(id)) return false;
        // An Emby that says nothing is waited for once, never for good.
        if (!appeared.has(view)) appeared.set(view, performance.now());
        return performance.now() - appeared.get(view) < 1200;
    }

    // The page shows this item, with its art decoded where it has some: what
    // the dissolve from another item page waits for, briefly.
    function settled(view, id) {
        if (native()) return !!view?.dataset?.tgItem && (!id || view.dataset.tgItem === String(id));
        const state = shown.get(view);
        if (!state || (id && state.id !== String(id))) return false;
        const art = view.querySelector('.tg-detail-art');
        return !art?.getClientRects().length || art.classList.contains('is-ready');
    }

    function onTrackSheetOpen(event) {
        // Emby positions the sheet after dispatching its non-bubbling open
        // event. Use the native "above" placement so the page stays still
        // and the original select retains its selection and focus handling.
        const sheet = event.target;
        if (!sheet?.classList?.contains('actionSheet') || activeView?.dataset.tgType !== 'Episode') return;
        const options = sheet.dialogOptions;
        const select = options?.positionTo;
        if (options?.positionY !== 'bottom' || options.size === 'fullscreen' || options.positionClientY != null ||
            !select?.matches?.('.trackSelections select.detailTrackSelect:enabled') || !activeView.contains(select)) return;
        const {top, bottom, height} = select.getBoundingClientRect();
        const below = window.innerHeight - bottom;
        // Allow for three two-line tracks and the sheet's own padding.
        if (!height || below >= 256 || top <= below || Object.isFrozen(options)) return;
        options.positionY = 'above';
        sheet.classList.replace('dialog-transformorigin-top', 'dialog-transformorigin-bottom');
    }

    function onItemShow(event) {
        const view = event.target?.closest?.('.itemView') || (event.target?.classList?.contains('itemView') ? event.target : null);
        try { show(view, event.detail?.item); } catch (error) { console.warn('Tigerest Theater: item page not restyled', error); }
    }

    if (document.head) mountStyle(); else document.addEventListener('DOMContentLoaded', mountStyle, {once: true});
    document.addEventListener('itemshow', onItemShow, true);
    document.addEventListener('viewshow', onViewShow, true);
    document.addEventListener('viewhide', onViewHide, true);
    document.addEventListener('open', onTrackSheetOpen, true);

    window.TigerestDetailPage = {
        artSelector: '.itemView.tg-detail-has-art .tg-detail-art img',
        attach(bindings) {
            services = bindings;
            window.TigerestWorkModel?.attach(bindings);
            const state = shown.get(activeView);
            if (state && state.account === session()?.key) activate(activeView, state, session());
        },
        show,
        waiting,
        settled,
        // The native pages have come or gone: every page there is, once more.
        refresh() {
            document.querySelectorAll('.itemView[data-tg-item]').forEach(view => { if (held.has(view)) show(view, held.get(view)); });
        },
        includesSeries(id) {
            if (native()) return window.TigerestWorkModel.includesSeries(id);
            const detail = shown.get(activeView);
            return !!detail && detail.account === session()?.key && detail.seriesIds?.has(String(id)) === true;
        },
        episodeIndex,
        artOf,
        rules: Object.freeze({token, number, clock, seasonLabel, onServer, seasonsOf, firstSeason, readSeason, EPISODE_FIELDS}),
        dispose() {
            document.removeEventListener('itemshow', onItemShow, true);
            document.removeEventListener('viewshow', onViewShow, true);
            document.removeEventListener('viewhide', onViewHide, true);
            document.removeEventListener('open', onTrackSheetOpen, true);
            if (activeView) deactivate(activeView);
            document.querySelectorAll('.itemView.tg-detail').forEach(clear);
            style?.remove();
        },
    };
})();
