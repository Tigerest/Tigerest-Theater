// The 3.3.6 item page (native/detailPage.js) on a copy of Emby 4.9's item
// page markup, as the real server draws it: the work's own art at the top in
// a wide window, the series as a crumb above an episode's own title, white
// 播放 beside round buttons, and Emby's poster and banner below 50em.
const assert = require('node:assert/strict'), path = require('node:path'), withBrowser = require('./community_browser.cjs');
const root = path.resolve(__dirname, '..');
const embedded = process.argv.includes('--webengine') || Boolean(process.env.TIGEREST_ANDROID_FIXTURE);

// Emby's own classes and nesting (item/item.html, 4.9.3); only what the page
// script and its styles look at.
const view = id => `<div class="itemView view flex flex-direction-column scrollFrameY page scrollY view-item-item" id="${id}" style="position:fixed;inset:0;overflow:auto">
 <div class="scrollSlider flex-grow padded-top-page itemMainScrollSlider verticalSections" style="padding-top:80px">
  <div class="topDetailsContainer flex flex-direction-row verticalSections-item">
   <div class="item-fixed-side hide"></div>
   <div class="flex-grow topDetailsMain flex flex-direction-column">
    <div class="itemBackdropContainer"><div class="itemBackdrop" style="background-image:url(/still.svg)"></div></div>
    <div class="detailMainContainerParent verticalSections">
     <div class="padded-left verticalSection detailMainContainer flex flex-direction-row align-items-flex-start" style="display:flex;gap:40px;padding-left:44px">
      <div class="detailImageContainer detailImageContainer-main flex flex-direction-column"><div class="card"><img class="cardImage" src="/poster.svg" style="width:320px;height:480px;display:block"></div></div>
      <div class="flex-grow detailTextContainer verticalFieldItems">
       <div class="detailNameContainer"><div class="verticalFieldItem itemPrimaryNameContainer"><h1 class="itemName-primary">名字</h1></div></div>
       <div class="mediaInfo detail-mediaInfoPrimary flex align-items-center flex-wrap-wrap mediaInfoItems" style="display:flex"><div class="starRatingContainer mediaInfoItem"><i class="md-icon starIcon">★</i>8.5</div><div class="mediaInfoItem">2023 - 现在</div></div>
       <div class="detailButtons mainDetailButtons flex" style="display:flex">
        <button is="emby-button" type="button" class="btnResume raised detailButton" data-mode="resume"><span>恢复播放</span></button>
        <button is="emby-button" type="button" class="btnPlay btnMainPlay raised detailButton hide" data-mode="play"><span>播放</span></button>
        <button is="emby-playstatebutton" type="button" class="btnPlaystate fab detailButton detailButton-autotext"><i class="md-icon">✓</i></button>
        <button is="emby-ratingbutton" type="button" class="btnUserRating fab detailButton detailButton-autotext"><i class="md-icon">♡</i></button>
       </div>
       <div class="overview-container"><div class="overview-text">一段简介。</div></div>
      </div>
     </div>
    </div>
   </div>
  </div>
  <div class="details-additionalContent"><div style="height:1400px"></div></div>
 </div>
</div>`;
const page = `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<style>body{margin:0;background:#0b0d12;color:white;font:16px sans-serif}.hide{display:none!important}button{font:inherit;border:0}</style>
${view('a')}
<script>
// Emby's API client, as the page has it once signed in.
window.ApiClient={serverId:()=>'srv',getImageUrl:(id,o)=>'/Items/'+encodeURIComponent(id)+'/Images/'+o.type+'?tag='+encodeURIComponent(o.tag)+'&maxWidth='+o.maxWidth+'&quality='+o.quality,
  asked:[]};
const real=window.ApiClient.getImageUrl;window.ApiClient.getImageUrl=(id,o)=>{window.ApiClient.asked.push([id,o.type,o.tag]);return real(id,o);};
window.fixture={
 show(item,id='a'){const v=document.getElementById(id);v.dispatchEvent(new CustomEvent('viewshow',{bubbles:true}));v.dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item}}));},
 secondary(text){const c=document.querySelector('#a .detailNameContainer');c.querySelector('.itemSecondaryNameContainer')?.remove();
   if(text!==null)c.insertAdjacentHTML('beforeend','<div class="verticalFieldItem itemSecondaryNameContainer"><h3 class="itemName-secondary"></h3><button class="btnDetailEdit">✎</button></div>');
   if(text!==null)c.querySelector('.itemName-secondary').textContent=text;}
};
</script>
${embedded ? '' : '<script src="/homeData.js"></script><script src="/homeGallery.js"></script><script src="/homeTransitions.js"></script><script src="/homeMotion.js"></script><script src="/detailPage.js"></script>'}`;
const svg = (w, h, fill) => `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}"><rect width="${w}" height="${h}" fill="${fill}"/></svg>`;
const routes = {
    '/': {type: 'text/html', body: page},
    '/poster.svg': {type: 'image/svg+xml', body: svg(320, 480, '#5a4a7a')},
    '/still.svg': {type: 'image/svg+xml', body: svg(960, 540, '#2f5d7c')},
    '/homeTransitions.js': {path: path.join(root, 'native/homeTransitions.js')},
    '/homeMotion.js': {path: path.join(root, 'native/homeMotion.js')},
    '/detailPage.js': {path: path.join(root, 'native/detailPage.js')},
    '/homeGallery.js': {path: path.join(root, 'native/homeGallery.js')},
    '/homeData.js': {path: path.join(root, 'native/homeData.js')},
    '/home-art/tigerest.png': {type:'image/png',path:path.join(root,'native/home-art/tigerest.png')},
};
// Images under /Items/ answer with a 16:9 picture, except an id of 'broken'.
for (const id of ['show-1', 'ep-4', 'show-2', 'film', 'show-x']) for (const type of ['Backdrop', 'Primary', 'Thumb'])
    routes[`/Items/${id}/Images/${type}`] = {type: 'image/svg+xml', body: svg(1920, 1080, '#3d6b5a')};

const SERIES = {Id: 'show-1', ServerId: 'srv', Type: 'Series', Name: '葬送的芙莉莲', BackdropImageTags: ['bd1'], ImageTags: {Primary: 'p1'}};
const EPISODE = {Id: 'ep-4', ServerId: 'srv', Type: 'Episode', Name: '灵魂长眠之地', ParentIndexNumber: 1, IndexNumber: 4,
    ImageTags: {Primary: 'still4'}, ParentBackdropItemId: 'show-1', ParentBackdropImageTags: ['bd1']};

// Emby's compact episode layout plus the original header allowance in
// webAppearance.js. The new detail header must reserve this space only once.
async function compactEpisode(safeTop, episode) {
    const view = document.getElementById('a'), q = selector => view.querySelector(selector);
    const bar = q('.tg-detail-bar'), slider = q('.itemMainScrollSlider'), frame = q('.itemBackdropContainer');
    const banner = q('.itemBackdrop'), poster = q('.detailImageContainer-main'), image = poster.querySelector('img');
    const scroll = view.scrollTop, style = document.createElement('style');
    const buttons = q('.mainDetailButtons'), actions = buttons.cloneNode(false), watchStyle = document.createElement('style');
    const tracks = document.createElement('form');
    tracks.className = 'trackSelections hide';
    const original = [slider, frame, banner, poster, image].map(el => [el, el.className, el.getAttribute('style')]);
    const src = image.getAttribute('src'), shown = el => !!el.getClientRects().length && getComputedStyle(el).visibility !== 'hidden';
    const settled = () => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)));
    style.textContent = `
        body { --header-height: 68px; --tgs-safe-top: ${safeTop}px; }
        .itemMainScrollSlider-nopaddingtop { padding-top: 0 !important; }
        .itemBackdropContainer { position: relative; height: min(calc(var(--header-height) + 56.25vw), 62vh); }
        .itemBackdropContainer > .itemBackdrop { position: absolute; inset: var(--header-height) 0 0; background-size: cover; }
        .detailMainContainer { flex-direction: column; }
        .detailImageContainer-main { width: 60vw; }
        .detailImageContainer-main img { width: 100% !important; height: auto !important; }
        .mainDetailButtons { flex-wrap: wrap; }
        .mainDetailButtons > .detailButton { position: relative; display: inline-flex; }
        .mainDetailButtons .md-icon { display: inline-block; width: 1em; height: 1em; line-height: 1; overflow: hidden; font-style: normal; }
        .detailButton-stacked { flex-basis: calc(50% - .6em) !important; flex-grow: 1; }
        .detailButton-highres, .detailButton-highres3 { display: none !important; }
        .detailButton-autotext { flex-direction: column; }`;
    // watchTogether.js installs this rule after the page styles when Emby
    // announces a playable episode, giving both raised buttons half a row.
    watchStyle.textContent = `
        .mainDetailButtons.tw-watch-on>.btnPlayTrailer{display:none!important}
        @media not all and (min-width:50em) {
            .mainDetailButtons.tw-watch-on>.detailButton.raised:not(.hide){flex-grow:1;flex-basis:calc(50% - .6em)!important}
            .mainDetailButtons.tw-watch-on>.tw-detail-entry{order:1}
        }`;
    // reloadPlayButtons in Emby 4.9 chooses the regular play button on an
    // unwatched episode. On resume the other play button is desktop-only.
    async function measureActions(resuming, withTrailer, admin, {watch = resuming, long = false, hour = false} = {}) {
        const fab = (cls, text, icon) => `<button type="button" class="${cls} fab detailButton detailButton-autotext emby-button" title="${text}" aria-label="${text}">
            <i class="md-icon detailButton-autotext-icon fab-icon">${icon}</i><div class="detailButton-autotext-text secondaryText">${text}</div></button>`;
        const playIcon = '<i class="md-icon md-icon-fill button-icon button-icon-left autortl">&#xe037;</i>';
        actions.classList.toggle('tw-watch-on', watch);
        actions.innerHTML = `
          <button type="button" class="btnResume raised detailButton emby-button ${resuming ? 'detailButton-primary detailButton-stacked' : 'hide'}" data-mode="resume" title="继续播放">
            ${playIcon}<span class="resumeButtonText detailButton-lowres">继续播放</span><span class="resumeButtonText detailButton-highres">继续播放</span>
          </button>
          <button type="button" class="btnPlay btnMainPlay raised detailButton emby-button ${resuming ? 'detailButton-highres3' : 'detailButton-primary'} ${withTrailer ? 'detailButton-stacked' : ''}" data-mode="play" title="播放">
            ${playIcon}<span class="playButtonText">${resuming ? '从头播放' : '播放'}</span>
          </button>
          <button type="button" class="raised detailButton emby-button detailButton-stacked tw-detail-entry ${watch ? '' : 'hide'}" title="一起看">
            <i class="md-icon button-icon button-icon-left tw-detail-icon">◉</i><span>一起看</span>
          </button>
          <button type="button" class="btnPlayTrailer btnPlayTrailer-main raised detailButton emby-button detailButton-stacked ${withTrailer ? '' : 'hide'}" title="预告片" aria-label="预告片">
            <i class="md-icon button-icon button-icon-left">&#xe8da;</i><span>预告片</span>
          </button>
          ${fab('btnPlaystate','标记已看','&#xe5ca;')}${fab('btnUserRating','收藏','&#xe87d;')}
          ${admin ? fab('btnDeleteItem','删除','&#xe872;') : ''}${fab('btnMoreCommands','更多','&#xe5d3;')}`;
        const main = q(resuming ? '.btnResume' : '.btnMainPlay');
        const text = long ? (resuming ? '从上次观看位置继续' : '从头开始播放此视频') : main.title;
        if (long) {
            main.title = text;
            for (const span of main.querySelectorAll('.resumeButtonText,.playButtonText')) span.textContent = text;
        }
        const ticks = hour ? 3792e7 : 642e7;
        TigerestDetailPage.show(view, {...episode, UserData:{PlaybackPositionTicks:resuming ? ticks : 0}});
        await settled();
        const rect = el => el.getBoundingClientRect(), rows = [...actions.children].filter(shown);
        const inside = (box, child) => child.width >= 10 && child.height >= 10 && child.left >= box.left - 1 &&
            child.right <= box.right + 1 && child.top >= box.top - 1 && child.bottom <= box.bottom + 1;
        const separate = (a,b) => a.right <= b.left + 1 || b.right <= a.left + 1 || a.bottom <= b.top + 1 || b.bottom <= a.top + 1;
        const stamp = main.querySelector('.tg-track-time'), label = main.querySelector(resuming ? '.detailButton-lowres' : '.playButtonText');
        const icon = rect(main.querySelector('i')), content = [icon, rect(label), ...(stamp ? [rect(stamp)] : [])];
        const visible = content.filter(r => r.width > 1 && r.height > 1);
        const expected = [main, q('.btnPlaystate'), q('.btnUserRating'), q('.btnMoreCommands')];
        if (withTrailer) expected.push(q('.btnPlayTrailer'));
        if (watch) expected.push(q('.tw-detail-entry'));
        if (admin) expected.push(q('.btnDeleteItem'));
        return {
            boxes: rows.map(b => [b.title, ...[rect(b).x,rect(b).y,rect(b).width,rect(b).height].map(Math.round)]),
            reachable: rows.length === expected.length && rows.every((b, i) => {
                const r = rect(b), glyph = rect(b.querySelector('i'));
                return expected.includes(b) && glyph.width >= 16 && r.width >= 44 && r.height >= 44 && r.left >= -1 && r.right <= innerWidth + 1 &&
                    inside(r, glyph) && b.contains(document.elementFromPoint(glyph.x+glyph.width/2, glyph.y+glyph.height/2)) &&
                    rows.slice(0,i).every(other => separate(r, rect(other)));
            }),
            oneRow: rows.every(b => Math.abs(rect(b).top - rect(main).top) <= 1),
            secondRow: rows.slice(1).every(b => rect(b).top >= rect(main).bottom && Math.abs(rect(b).top - rect(rows[1]).top) <= 1),
            content: visible.map(r => [r.x, r.width].map(Math.round)),
            named: main.title === text && shown(label) && label.textContent === text && !label.closest('[aria-hidden="true"]'),
            fits: main.scrollWidth <= main.clientWidth + 1 && actions.scrollWidth <= actions.clientWidth + 1 &&
                (resuming ? stamp?.textContent === (hour ? '01:03:12' : '10:42') &&
                    stamp.scrollWidth <= stamp.clientWidth + 1 && inside(rect(main), rect(stamp)) : inside(rect(main), rect(label))) &&
                visible.every((r,i) => inside(rect(main),r) && (!i || visible[i-1].right <= r.left + 1))
        };
    }
    try {
        document.head.prepend(style);
        document.head.append(watchStyle);
        actions.classList.add('tw-watch-on');
        actions.append(buttons.querySelector('.btnResume').cloneNode(true));
        actions.insertAdjacentHTML('beforeend', `<button type="button" class="raised detailButton emby-button detailButton-stacked tw-detail-entry" title="一起看">
            <i class="md-icon button-icon tw-detail-icon">◉</i><span>一起看</span></button>`);
        for (const fab of buttons.querySelectorAll('.fab')) actions.append(fab.cloneNode(true));
        actions.insertAdjacentHTML('beforeend', '<button type="button" class="btnMoreCommands detailButton fab">⋯</button>');
        buttons.replaceWith(actions);
        slider.classList.add('itemMainScrollSlider-nopaddingtop');
        poster.classList.add('detailImageContainer-backdrop');
        image.src = '/still.svg';
        await image.decode();
        view.scrollTop = 0;
        await settled();
        const nav = bar.getBoundingClientRect(), art = banner.getBoundingClientRect();
        const row = [...actions.children].map(el => el.getBoundingClientRect());
        const stats = {
            top: nav.top, height: nav.height, inset: parseFloat(getComputedStyle(bar).paddingTop),
            gap: art.top - nav.bottom, wide: art.width >= innerWidth * .9 && art.height > 100 && art.width > art.height,
            banner: shown(banner) && getComputedStyle(banner).backgroundImage !== 'none',
            duplicate: shown(image) || shown(q('.tg-detail-art')),
            buttons: row.map(r => [r.x, r.y, r.width, r.height].map(Math.round)),
            oneRow: row.length === 5 && row.every((r, i) => Math.abs(r.top - row[0].top) <= 1 &&
                r.width >= 44 && r.height >= 44 && r.left >= -1 && r.right <= innerWidth + 1 &&
                (!i || r.left >= row[i - 1].right - 1))
        };
        actions.before(tracks);
        stats.play = await measureActions(false, false, false);
        stats.trailer = await measureActions(false, true, false);
        stats.admin = await measureActions(true, false, true);
        // At 390px the five-action row leaves 154px for resume. A wide
        // translated label can squeeze out the icon before Watch Together
        // arrives and reduces that button to the icon-and-time layout.
        stats.longActions = {
            longTrailer: await measureActions(true, true, false, {watch:false, long:true}),
            longAdmin: await measureActions(true, false, true, {watch:false, long:true}),
            longTogether: await measureActions(true, false, true, {long:true, hour:true}),
            longPlay: await measureActions(false, false, true, {long:true})
        };
        const fallback = () => shown(image) && image.getBoundingClientRect().width > 0 &&
            frame.getBoundingClientRect().height === 0 && Math.abs(image.getBoundingClientRect().top - nav.bottom) <= 2;
        // A cached still can retain its URL while spoiler protection hides
        // the entire frame. There is no longer any banner to overlap.
        view.classList.add('tg-detail-concealed');
        await settled();
        stats.protectedGap = q('.detailMainContainer').getBoundingClientRect().top - bar.getBoundingClientRect().bottom;
        view.classList.remove('tg-detail-concealed');
        banner.style.backgroundImage = 'none';
        await settled();
        stats.noArt = fallback();
        banner.style.backgroundImage = 'url(/still.svg)';
        frame.classList.add('hide');
        await settled();
        stats.hiddenFrame = !shown(banner) && fallback();
        frame.classList.remove('hide');
        banner.classList.add('hide');
        await settled();
        stats.hiddenBanner = !shown(banner) && fallback();
        return stats;
    } finally {
        tracks.remove();
        TigerestDetailPage.show(view, episode);
        actions.replaceWith(buttons);
        watchStyle.remove();
        style.remove();
        image.setAttribute('src', src);
        for (const [el, classes, css] of original) {
            el.className = classes;
            if (css === null) el.removeAttribute('style'); else el.setAttribute('style', css);
        }
        view.scrollTop = scroll;
    }
}

withBrowser(routes, async ({evaluate, call}) => {
    const size = (width, height = 900) => call('Emulation.setDeviceMetricsOverride', {width, height, deviceScaleFactor: 1, mobile: width < 600});
    const until = async (expression, label) => {
        for (let i = 0; i < 100; i++) { if (await evaluate(expression)) return; await new Promise(r => setTimeout(r, 30)); }
        assert.fail('timed out: ' + label);
    };
    await until('!!window.TigerestDetailPage && !!document.getElementById("tigerest-detail-page-style")', 'the page script and its styles');
    await call('Emulation.setEmulatedMedia', {features: [{name: 'prefers-reduced-motion', value: 'no-preference'}]});
    await size(1440);

    // A series: its own backdrop, the poster hidden, the title in a serif face.
    await evaluate(`fixture.show(${JSON.stringify(SERIES)})`);
    await until(`document.querySelector('#a .tg-detail-art')?.classList.contains('is-ready')`, 'series art shown');
    // The buttons ease into their colours; read where they settle.
    const settle = () => evaluate(`document.getAnimations().forEach(a=>{try{a.finish()}catch{}});true`);
    await settle();
    const series = await evaluate(`(()=>{const v=document.getElementById('a'),art=v.querySelector('.tg-detail-art'),r=art.getBoundingClientRect(),
        title=getComputedStyle(v.querySelector('.itemName-primary')),play=getComputedStyle(v.querySelector('.btnResume')),fab=v.querySelector('.btnPlaystate').getBoundingClientRect();
        return {cls:v.className,type:v.dataset.tgType,src:art.querySelector('img').getAttribute('src'),asked:ApiClient.asked.at(-1),r:[r.left,r.top,r.width,r.height],vw:innerWidth,
          poster:getComputedStyle(v.querySelector('.detailImageContainer-main')).display,font:title.fontFamily,size:parseFloat(title.fontSize),
          playBg:play.backgroundColor,playInk:play.color,fab:[fab.width,fab.height],first:art.parentElement===v.querySelector('.itemMainScrollSlider')&&art===art.parentElement.firstElementChild,
          bg:getComputedStyle(v).backgroundColor,ambient:v.getAttribute('data-tigerest-ambient-art')}})()`);
    assert.ok(series.cls.includes('tg-detail') && series.cls.includes('tg-detail-has-art') && series.type === 'Series', JSON.stringify(series));
    assert.deepEqual(series.asked, ['show-1', 'Backdrop', 'bd1'], 'the series asks for its own backdrop');
    assert.match(series.src, /\/Items\/show-1\/Images\/Backdrop\?tag=bd1&maxWidth=\d+&quality=90$/);
    assert.ok(series.first, 'the art is the first thing on the page, behind the rest');
    assert.ok(Math.abs(series.r[0] + series.r[2] - series.vw) < 20 && series.r[1] === 0 && series.r[2] > series.vw * .65 && series.r[3] >= 475,
        'the art fills the top right of the page: ' + series.r);
    assert.equal(series.poster, 'none', 'the poster gives way to the art in a wide window');
    assert.match(series.font, /Serif|Song|SimSun|serif/, 'a serif title: ' + series.font);
    assert.ok(series.size >= 50, 'a large title: ' + series.size);
    assert.equal(series.playBg, 'rgb(247, 249, 254)', 'the main play button is white');
    assert.equal(series.playInk, 'rgb(16, 19, 26)');
    assert.deepEqual(series.fab, [49, 49], 'round buttons');
    assert.equal(series.bg, 'rgba(0, 0, 0, 0)', 'the page is see-through over the background');
    assert.match(series.ambient, /\/Items\/show-1\/Images\/Backdrop\?tag=bd1&maxWidth=320&quality=70$/, 'the background shows the same picture, small, far out of focus');
    console.log('series page');

    // Between 50em and 900px the compact poster grid used to reserve an
    // empty column for a poster the wide detail page has hidden.
    await size(860);
    const middle = await evaluate(`(()=>{
        const main=document.querySelector('#a .detailImageContainer-main');
        main.classList.add('detailImageContainer-portrait');
        const x=q=>document.querySelector('#a '+q).getBoundingClientRect().x;
        return {title:x('.itemName-primary'),play:x('.btnResume'),poster:getComputedStyle(main).display};
    })()`);
    assert.ok(middle.poster==='none' && Math.abs(middle.title-middle.play)<2, 'no empty poster column at 860px: '+JSON.stringify(middle));

    // Narrow: Emby's own banner and poster come back; the art is not drawn.
    await size(390, 844);
    await settle();
    const narrow = await evaluate(`(()=>{const v=document.getElementById('a');return {art:getComputedStyle(v.querySelector('.tg-detail-art')).display,
        poster:getComputedStyle(v.querySelector('.detailImageContainer-main')).display,fab:getComputedStyle(v.querySelector('.btnPlaystate')).backgroundColor}})()`);
    assert.ok(narrow.art === 'none' && narrow.poster !== 'none' && narrow.fab === 'rgba(0, 0, 0, 0)',
        'below 50em the page keeps Emby\'s layout and labelled buttons: ' + JSON.stringify(narrow));
    await evaluate(`document.querySelector('#a .detailImageContainer-main').classList.remove('detailImageContainer-portrait')`);
    await size(1440);
    console.log('narrow window');

    // An episode: its own still, the series as a crumb, its own title and number.
    await evaluate(`fixture.secondary('S1:E4 - 灵魂长眠之地');document.querySelector('#a .itemName-primary').innerHTML='<a href="#">葬送的芙莉莲</a>';fixture.show(${JSON.stringify(EPISODE)})`);
    await until(`document.querySelector('#a .tg-detail-art')?.classList.contains('is-ready')`, 'episode art shown');
    const episode = await evaluate(`(()=>{const v=document.getElementById('a');return {type:v.dataset.tgType,asked:ApiClient.asked.at(-1),
        title:v.querySelector('.tg-episode-title')?.textContent,index:v.querySelector('.tg-episode-index')?.textContent,
        h3:getComputedStyle(v.querySelector('.itemName-secondary')).display,crumb:parseFloat(getComputedStyle(v.querySelector('.itemName-primary')).fontSize),
        edit:getComputedStyle(v.querySelector('.btnDetailEdit')).display,width:v.querySelector('.tg-detail-art').getBoundingClientRect().width/innerWidth}})()`);
    assert.equal(episode.type, 'Episode');
    assert.deepEqual(episode.asked, ['ep-4', 'Primary', 'still4'], 'an episode shows its own still');
    assert.equal(episode.title, '灵魂长眠之地');
    assert.equal(episode.index, '第 1 季 · 第 4 集');
    assert.equal(episode.h3, 'none', 'Emby\'s "S1:E4 - " line gives way to the title');
    assert.notEqual(episode.edit, 'none', 'Emby\'s edit buttons beside it stay');
    assert.ok(episode.crumb <= 15, 'the series is a small crumb: ' + episode.crumb);
    assert.ok(episode.width > .6 && episode.width < .7, 'an episode\'s art is a little narrower: ' + episode.width);
    console.log('episode page');

    // Emby redraws its name row; the episode's title comes back.
    await evaluate(`fixture.secondary('S1:E4 - 灵魂长眠之地')`);
    await until(`document.querySelector('#a .tg-episode-title')?.textContent==='灵魂长眠之地'`, 'title back after a redraw');
    console.log('redraw');

    // Numbers: specials, a double episode, no number.
    assert.deepEqual(await evaluate(`[{ParentIndexNumber:0,IndexNumber:1},{ParentIndexNumber:2,IndexNumber:3,IndexNumberEnd:4},{ParentIndexNumber:1},{IndexNumber:7},{ParentIndexNumber:1,IndexNumber:-1}]
        .map(TigerestDetailPage.episodeIndex)`), ['特别篇 · 第 1 集', '第 2 季 · 第 3–4 集', '', '第 7 集', '']);
    console.log('episode numbers');

    // Text from the server is only ever text; odd ids or tags ask for nothing.
    await evaluate(`ApiClient.asked.length=0;fixture.secondary('x');fixture.show({...${JSON.stringify(EPISODE)},Id:'ep-5',Name:'<img src=x onerror="window.hacked=1">',ImageTags:{Primary:'a"b) url(x'},ParentBackdropItemId:'show-1',ParentBackdropImageTags:['bd1']})`);
    await until(`document.querySelector('#a .tg-episode-title')?.textContent.includes('<img')`, 'markup kept as text');
    const odd = await evaluate(`({hacked:!!window.hacked,imgs:document.querySelectorAll('#a .tg-episode-title img').length,asked:ApiClient.asked})`);
    assert.deepEqual(odd, {hacked: false, imgs: 0, asked: [['show-1', 'Backdrop', 'bd1']]}, 'a tag that is not letters and digits is passed over for the next art');
    await evaluate(`ApiClient.asked.length=0;fixture.secondary(null);fixture.show({Id:'show-x',ServerId:'srv',Type:'Series',Name:'x',BackdropImageTags:['a b']})`);
    const none = await evaluate(`({cls:document.getElementById('a').className,art:!!document.querySelector('#a .tg-detail-art'),asked:ApiClient.asked.length,
        poster:getComputedStyle(document.querySelector('#a .detailImageContainer-main')).display})`);
    assert.ok(none.cls.includes('tg-detail') && !none.cls.includes('tg-detail-has-art') && !none.art && none.asked === 0 && none.poster !== 'none',
        'no usable art: Emby\'s poster stays: ' + JSON.stringify(none));
    await evaluate(`fixture.show({...${JSON.stringify(SERIES)},Id:'show-2',ServerId:'another'})`);
    assert.equal(await evaluate(`!!document.querySelector('#a .tg-detail-art')`), false, 'an item from another server than the API client\'s gets no art');
    console.log('server text');

    // A broken picture: the poster comes back.
    await evaluate(`fixture.show({...${JSON.stringify(SERIES)},Id:'film',Type:'Movie',BackdropImageTags:['zz'],ImageTags:{}})`);
    await until(`!!document.querySelector('#a .tg-detail-art')`, 'movie art');
    await evaluate(`ApiClient.getImageUrl=()=>'/Items/broken/Images/Backdrop?tag=zz';fixture.show({...${JSON.stringify(SERIES)},Id:'show-2',BackdropImageTags:['zz']})`);
    await until(`!document.getElementById('a').classList.contains('tg-detail-has-art')`, 'broken art taken away');
    assert.notEqual(await evaluate(`getComputedStyle(document.querySelector('#a .detailImageContainer-main')).display`), 'none');
    await evaluate(`ApiClient.getImageUrl=real`);
    console.log('broken art');

    // Another kind of item on the same page: everything of ours goes.
    await evaluate(`fixture.show({Id:'person',ServerId:'srv',Type:'Person',Name:'某人'})`);
    const person = await evaluate(`({cls:document.getElementById('a').className,owned:document.querySelectorAll('#a [data-tigerest-owned]').length,type:document.getElementById('a').dataset.tgType})`);
    assert.ok(!person.cls.includes('tg-detail') && person.owned === 0 && person.type === undefined, JSON.stringify(person));
    console.log('other items');

    // The poster flight waits briefly for Emby to name the page's item, then
    // lands on the art; an Emby that never says is not waited on for good.
    const waits = await evaluate(`(async()=>{const v=document.getElementById('a'),out=[];
        v.dispatchEvent(new CustomEvent('viewshow',{bubbles:true}));out.push(TigerestDetailPage.waiting(v,'show-1'));
        v.dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item:${JSON.stringify(SERIES)}}}));out.push(TigerestDetailPage.waiting(v,'show-1'));
        out.push(TigerestDetailPage.waiting(v,'other'));await new Promise(r=>setTimeout(r,1300));out.push(TigerestDetailPage.waiting(v,'other'));return out;})()`);
    assert.deepEqual(waits, [true, false, true, false]);
    console.log('flight target');

    // Exercise the real router hook and renderer together. The server takes
    // longer to deliver the wide backdrop than the flight takes to finish.
    const flight = await evaluate(`(async()=>{
        const page=document.getElementById('a'), item=${JSON.stringify(SERIES)}, state={};
        const wall=document.createElement('div');wall.className='page';
        wall.style.cssText='position:fixed;inset:0';
        wall.innerHTML='<div class="itemsContainer"><div class="card" data-id="show-1"><img class="cardImage" src="/poster.svg" style="width:140px;height:210px;display:block;margin:140px"></div></div>';
        document.body.prepend(wall);
        const source=wall.querySelector('img');await source.decode();
        wall.firstElementChild.getItemFromElement=()=>item;
        const route=detail=>{
            state.params=detail?{id:item.Id}:{parentId:'library'};state.contextPath=detail?'/item':'/library';
            wall.classList.toggle('hide',detail);page.classList.toggle('hide',!detail);
            if(detail)fixture.show(item);
        };
        route(false);
        const router={showItem:()=>route(true),back:()=>route(false),goHome:()=>route(false)};
        const dispose=TigerestHomeMotion.attach({router,manager:{currentApiClient:()=>({serverId:()=> 'srv',getCurrentUserId:()=> 'one'})},
            viewManager:{currentViewInfo:()=>state}});
        const image=page.querySelector('.tg-detail-art img');
        // Hold just this image's ready state, independent of network speed.
        Object.defineProperty(image,'complete',{value:false,configurable:true});
        image.parentNode.classList.remove('is-ready');
        page.querySelector('.itemName-primary').textContent='晴空之下的夏日旅行';
        let frame=0;
        const measure=async (action,returning=false)=>{
            let count=0,worst=0,first=null,last=null;
            const sample=()=>{
                const layer=document.querySelector('.tigerest-motion-poster');
                if(layer){
                    const {x,y,width,height}=layer.getBoundingClientRect();
                    if(width&&height){count++;worst=Math.max(worst,Math.abs(width/height-2/3));last={x,y,width,height};first??=last;}
                }
                frame=requestAnimationFrame(sample);
            };
            const done=action();sample();await done;cancelAnimationFrame(frame);
            // On Android a real wall card stays covered for six draw frames.
            if(returning)for(let i=0;i<8 && document.querySelector('.tigerest-motion-flight');i++)
                await new Promise(resolve=>requestAnimationFrame(resolve));
            return {first,last,count,worst,metric:TigerestHomeTransitions.last,route:state.contextPath,busy:TigerestHomeMotion.busy,
                tail:!!document.querySelector('.tigerest-motion-flight,[data-tigerest-poster-held]')};
        };
        try {
            source.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,pointerType:'mouse'}));
            const enter=await measure(()=>router.showItem(item));
            const textRight=page.querySelector('.detailTextContainer').getBoundingClientRect().right;
            delete image.complete;image.parentNode.classList.add('is-ready');
            const back=await measure(()=>router.back(),true);
            return {enter,back,textRight};
        } finally {
            cancelAnimationFrame(frame);delete image.complete;dispose();wall.remove();route(true);
        }
    })()`);
    for (const [name, path] of [['enter','/item'],['back','/library']]) {
        const m=flight[name];
        if (process.env.TIGEREST_DETAIL_TRACE) console.log(name,JSON.stringify(m));
        assert.ok(m.count && m.route===path && !m.busy && !m.tail && m.metric.kind==='poster' && !m.metric.interrupted,
            name+' finishes without a floating poster: '+JSON.stringify(m));
        assert.ok(m.worst<.04, name+' preserves the card aspect ratio: '+JSON.stringify(m));
        if (name==='enter' && m.metric.fallback==='late-target') {
            // If the page arrived too late for a 120 ms flight by 650 ms,
            // the card must fade in place, without a rushed flight.
            const {aim,targetMs,plannedEndMs,posterFlightStartsMs}=m.metric;
            const center=r=>r.x+r.width/2;
            assert.ok(aim==='lift' && targetMs>530 && posterFlightStartsMs===undefined
                && Math.abs(plannedEndMs-targetMs-120)<1 && Math.abs(center(m.first)-center(m.last))<1,
                'late page uses only the short reveal: '+JSON.stringify(m));
        } else {
            // The final rAF may precede the landing on a throttled window.
            // The renderer compares the actual box with the destination
            // synchronously before it removes the poster.
            assert.ok(!m.metric.fallback && Number.isFinite(m.metric.posterFlightStartsMs) && m.metric.landingErrorPx<2,
                name+' lands on its target: '+JSON.stringify(m));
        }
    }
    // Returning starts on the same art rectangle, even after a late reveal.
    assert.ok(flight.back.first.x>=flight.textRight-2 && flight.back.first.width>0,
        'the art target is beside the title: '+JSON.stringify(flight));
    console.log('wide art transition and return');

    // Reduced motion: the art appears without a fade.
    await call('Emulation.setEmulatedMedia', {features: [{name: 'prefers-reduced-motion', value: 'reduce'}]});
    const fade = () => evaluate(`getComputedStyle(document.querySelector('#a .tg-detail-art img')).transitionDuration`);
    assert.equal(await fade(), '0s');
    await call('Emulation.setEmulatedMedia', {features: [{name: 'prefers-reduced-motion', value: 'no-preference'}]});
    // liveMotion.js may have answered to the switch above and hears of this one a little later.
    await until(`getComputedStyle(document.querySelector('#a .tg-detail-art img')).transitionDuration==='0.36s'`, 'the fade is back');
    await withBrowser.setMotion(evaluate, 'off'); assert.equal(await fade(), '0s', 'and so with movement switched off in the settings'); await withBrowser.setMotion(evaluate);
    await call('Emulation.setEmulatedMedia', {features: [{name: 'prefers-reduced-motion', value: 'reduce'}]});
    // Attach the same services as the wall plugin, including direct opens
    // where the home gallery has never run. Simulate a docked Emby drawer.
    await size(1440);
    await evaluate(`(()=>{
        document.body.insertAdjacentHTML('afterbegin','<aside class="mainDrawer"><button class="navMenuOption">元数据管理器</button>'+[['films','电影'],['anime','番剧'],['shows','剧集'],['live','直播回放']].map(([id,name])=>'<button class="navMenuOption" data-id="'+id+'">'+name+'</button>').join('')+'</aside><header class="skinHeader"><div class="headerRight"><button title="投屏"></button></div></header>');
        const view=document.querySelector('#a');
        Object.assign(view.style,{left:'238px',width:'calc(100% - 238px)',display:'flex',flexDirection:'column'});
        view.querySelector('.itemMainScrollSlider').style.flexShrink='0';
        window.eventsSeen=[];window.tigerestOpenSettings=()=>eventsSeen.push('settings');
        document.querySelector('.navMenuOption').onclick=()=>eventsSeen.push('metadata');
        document.querySelector('.headerRight button').onclick=()=>eventsSeen.push('cast');
        window.TigerestAnimeIndex={instance:{enabled:()=>true}};
        window.TigerestAnimeWall={showSchedule:item=>eventsSeen.push('week:'+item.Id)};
        ApiClient.getCurrentUserId=()=>'one';
        ApiClient.getCurrentUser=async()=>({Id:'one',PrimaryImageTag:'face'});
        ApiClient.getUserImageUrl=(id,options)=>id==='one'&&options.tag==='face'?'/poster.svg':'/missing';
        // A home that leaves one of the libraries out.
        const candidates=TigerestHomeData.prototype.candidates;
        TigerestHomeData.prototype.candidates=async function(...given){return (await candidates.apply(this,given)).filter(row=>row.Id!=='live');};
        // The libraries take a while the first time, and cannot be read once more after that.
        const told=new Promise(done=>window.tellLibraries=done);let asked=0;
        ApiClient.getUserViews=async()=>{if(asked++>1)throw Error('offline');await told;return {Items:[{Id:'films',Name:'电影',CollectionType:'movies'},{Id:'anime',Name:'番剧',CollectionType:'tvshows'},{Id:'shows',Name:'剧集',CollectionType:'tvshows'},{Id:'live',Name:'直播回放'}]};};
        const router={goHome:()=>eventsSeen.push('home'),back:()=>eventsSeen.push('back'),showSearch:()=>eventsSeen.push('search'),
          showItem:item=>eventsSeen.push('item:'+item.Id),show:p=>eventsSeen.push(p)};
        TigerestDetailPage.attach({router});
        fixture.show(${JSON.stringify(SERIES)});
        fixture.show(${JSON.stringify(SERIES)});
        return true;
    })()`);
    const accountMenu=()=>evaluate(`(()=>{const button=document.querySelector('#a .tg-detail-menu-button');button.click();const all=[...document.querySelectorAll('.tg-detail-menu button')].map(b=>b.textContent);button.click();return all;})()`);
    assert.deepEqual(await accountMenu(),['元数据管理器','投屏'],'the libraries of the drawer stay out of the account menu before they are known');
    await evaluate('tellLibraries()');
    await until('document.querySelector(".tg-detail-bar [data-go=schedule]:not([hidden])")','library metadata enables schedule');
    await until('document.querySelector(".tg-detail-bar img")?.naturalWidth>0','direct detail loads the real icon');
    await until('document.querySelector(".tg-detail-menu-button img")?.naturalWidth===320','current account photo');
    await size(390, 595);
    await evaluate('new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(()=>done(true))))');
    await evaluate(`(()=>{
        const drawer=document.querySelector('.mainDrawer');
        for(let i=0;i<18;i++)drawer.insertAdjacentHTML('beforeend','<button class="navMenuOption extra">command '+i+'</button>');
        document.querySelector('.tg-detail-menu-button').click();
    })()`);
    await settle();
    assert.deepEqual(await evaluate(`(()=>{
        const menu=document.querySelector('.tg-detail-menu'), bottom=parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--tgs-safe-bottom'))||0;
        const clear=menu.getBoundingClientRect().bottom<=innerHeight-bottom-63;
        menu.scrollTop=menu.scrollHeight;
        const last=menu.lastElementChild.getBoundingClientRect().bottom<=menu.getBoundingClientRect().bottom;
        document.querySelector('.tg-detail-menu-button').click();
        document.querySelectorAll('.mainDrawer .extra').forEach(el=>el.remove());
        return [clear,last];
    })()`),[true,true],'phone menu ends above the bottom tabs and the last command is reachable');
    assert.deepEqual(await evaluate(`(async()=>{
        document.querySelector('.tg-detail-menu-button').click();
        const list=()=>[...document.querySelectorAll('.tg-detail-menu button')];
        const entries=list().map(b=>b.textContent);
        list().find(b=>b.textContent==='媒体库').click();
        await Promise.resolve();
        const folders=list().map(b=>b.textContent);
        document.querySelector('.tg-detail-menu-button').click();
        return [entries,folders];
    })()`),[['首页','媒体库','新番时间表','收藏','元数据管理器','投屏'],['电影','番剧','剧集','直播回放']]);
    // A phone keeps its status bar clear.
    const safeTop=await evaluate(`parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--tgs-safe-top'))||0`);
    for (const width of [1440,980,800,761,760,390,320]) {
        await size(width);
        await evaluate('new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done)))');
        const data=await evaluate(`(()=>{
            const v=document.querySelector('#a'),bar=v.querySelector('.tg-detail-bar'),back=v.querySelector('.tg-detail-back');
            for(const el of bar.querySelectorAll('[data-tigerest-messages],[data-tigerest-update],[data-tigerest-window-mode]'))el.hidden=false;
            const box=bar.getBoundingClientRect();
            return [v.getBoundingClientRect().left,box.top,bar.scrollWidth<=bar.clientWidth+1,
                document.querySelectorAll('.tg-detail-bar').length,document.querySelectorAll('.tg-detail-back').length,
                back.offsetWidth===36&&back.offsetHeight===36?[back.getBoundingClientRect().left,Math.round(back.getBoundingClientRect().top)]:null,!!back.getClientRects().length,...['.skinHeader','.mainDrawer'].map(s=>getComputedStyle(document.querySelector(s)).display)];
        })()`);
        assert.deepEqual(data,[0,0,true,1,1,[width<=760?12:28,Math.round((width<=760?12:18)+safeTop)],true,'none','none'],'one full-width header, the return in its one place at '+width+' '+JSON.stringify(data));
    }
    await size(1440);
    await evaluate(`document.querySelector('#a').scrollTop=240`);
    await until('document.querySelector(".tg-detail-bar.is-scrolled")?.getBoundingClientRect().top===0','header stays readable on scroll');
    // The menu of the account is no list of libraries; the one of the bar has them all, also those the home leaves out.
    assert.deepEqual(await evaluate(`(()=>{
        const labels=s=>{const button=document.querySelector('#a '+s);button.click();const all=[...document.querySelectorAll('.tg-detail-menu button')].map(b=>b.textContent);button.click();return all;};
        return [labels('.tg-detail-menu-button'),labels('[data-go=library]')];
    })()`),[['元数据管理器','投屏'],['电影','番剧','剧集','直播回放']]);
    await evaluate(`(()=>{
        const click=s=>document.querySelector('#a '+s).click(), choose=label=>[...document.querySelectorAll('.tg-detail-menu button')].find(b=>b.textContent===label).click();
        for(const name of ['home','favorites','search','schedule','settings'])click('[data-go='+name+']');
        click('[data-go=library]');choose('番剧');
        click('.tg-detail-menu-button');choose('元数据管理器');
        click('.tg-detail-menu-button');choose('投屏');
        click('.tg-detail-back');
    })()`);
    assert.deepEqual(await evaluate('eventsSeen.slice().sort()'),['home','/home?tab=favorites','search','week:anime',
        'settings','item:anime','metadata','cast','back'].sort());
    await evaluate(`fixture.show(${JSON.stringify(EPISODE)});document.getElementById('a').dispatchEvent(new CustomEvent('viewhide',{bubbles:true}))`);
    assert.ok(await evaluate(`!document.querySelector('.tg-detail-bar,.tg-detail-back,.tg-detail-live')&&document.querySelector('.mainDrawer').getClientRects().length>0`),'native drawer returns after leaving an episode');
    await evaluate(`ApiClient.getCurrentUser=async()=>({Id:'one'});document.getElementById('a').dispatchEvent(new CustomEvent('viewshow',{bubbles:true}))`);
    assert.equal(await evaluate(`document.querySelectorAll('.tg-detail-bar').length`),1,'cached episode restores its navigation');
    await evaluate('new Promise(done=>setTimeout(done,50))');
    assert.deepEqual(await evaluate(`(()=>{
        const labels=s=>{const button=document.querySelector('#a '+s);button.click();const all=[...document.querySelectorAll('.tg-detail-menu button')].map(b=>b.textContent);button.click();return all;};
        return [labels('.tg-detail-menu-button'),labels('[data-go=library]')];
    })()`),[['元数据管理器','投屏'],['电影','番剧','剧集','直播回放']],'the next page keeps the libraries when they cannot be read again');
    assert.ok(await evaluate(`!!document.querySelector('.tg-detail-menu-button svg')`),'no profile picture keeps the icon');
    // Emby 4.10 puts the administrator's delete action beside More. Its
    // 22.3px icons plus 7.8px spacing make six controls wider than the copy.
    for (const width of [800,834,1024]) {
        await size(width, 1080);
        await until("document.querySelector('#a.tg-detail-has-art[data-tg-type=Episode]')", 'wide episode art');
        const rows = await evaluate(`(() => {
            const text = document.querySelector('#a .detailTextContainer'), row = document.createElement('div');
            row.className = 'mainDetailButtons tw-watch-on';
            row.style.display = 'flex';
            row.innerHTML = '<button class="detailButton raised btnResume">继续播放<span class="tg-track-time"></span></button>' +
                '<button class="detailButton raised tw-detail-entry">一起看</button>' +
                ['已看','收藏','删除','更多'].map(t => '<button class="detailButton fab" title="'+t+'">●</button>').join('');
            for (const button of row.querySelectorAll('.raised')) {
                button.style.cssText = 'display:inline-flex;align-items:center;white-space:nowrap;flex:none';
                button.insertAdjacentHTML('afterbegin','<i style="width:22.3px;margin-right:7.8px"></i>');
            }
            text.append(row);
            try {
                const measure = (time, limited = false) => {
                    if (limited) row.style.setProperty('--tg-detail-right', '50vw');
                    row.querySelector('.tg-track-time').textContent = time;
                    const boxes = [...row.children].map(n => n.getBoundingClientRect());
                    const available = limited ? innerWidth / 2 : text.closest('.detailMainContainer').getBoundingClientRect().right;
                    return {copy: text.offsetWidth, actions: row.offsetWidth, limited,
                        fits: boxes.every(b => b.width >= 44 && b.right <= available + 1) && row.scrollWidth <= row.clientWidth + 1,
                        oneRow: boxes.every(b => b.top === boxes[0].top)};
                };
                return [measure('10:42'), measure('1:23:45'), measure('1:23:45', true)];
            } finally { row.remove(); }
        })()`);
        for (const {copy, actions, limited, fits, oneRow} of rows) {
            assert.ok(copy <= Math.ceil(width * .54) && fits && (limited ? !oneRow : actions > copy && oneRow),
                'episode actions use available width and respect the right inset at ' + width + ': ' + JSON.stringify(rows));
        }
    }
    for (const [width, height, safe] of [[390,844,38], [360,800,0], [320,690,0], [768,1024,0]]) {
        await size(width, height);
        const {play, trailer, admin, longActions, ...m} = await evaluate('(' + compactEpisode.toString() + ')(' + safe + ',' + JSON.stringify(EPISODE) + ')');
        const details = width + 'px ' + JSON.stringify(m);
        assert.ok(Math.abs(m.top) <= 2 && m.inset === safe && m.height >= safe + 44, 'header respects safe area: ' + details);
        assert.ok(m.banner && m.wide && !m.duplicate && Math.abs(m.gap) <= 2,
            'one wide episode image immediately under navigation: ' + details);
        assert.ok(m.noArt && m.hiddenFrame && m.hiddenBanner, 'missing or hidden banner leaves the thumbnail without a blank band: ' + details);
        assert.ok(m.protectedGap >= -1 && m.protectedGap <= 16, 'protected episode starts below navigation: ' + details);
        assert.ok(m.oneRow, 'playback, watch together and three actions fit one row: ' + details);
        for (const [name, mode] of Object.entries({play, trailer, admin, ...longActions})) {
            const report = width + 'px ' + name + ' ' + JSON.stringify(mode);
            assert.ok(mode.reachable, 'all action icons are separate and hit-testable: ' + report);
            assert.ok(mode.named, 'full playback label remains accessible: ' + report);
            assert.ok(mode.fits, 'play icon, label and time fit the primary button: ' + report);
            if (mode.boxes.length === 6 && width === 320) {
                assert.ok(mode.secondRow, 'five secondary actions share a separate row: ' + report);
            } else assert.ok(mode.oneRow, 'regular episode actions fit one row: ' + report);
            if (width === 390 && name.startsWith('long')) {
                // A native scrollbar can use part of the viewport. The key
                // distinction is whether the label remains in the layout.
                const visibleLabelAndTime = name === 'longAdmin' || name === 'longTrailer';
                assert.equal(mode.content.length, visibleLabelAndTime ? 3 : 2, report);
                if (name === 'longTogether') assert.deepEqual(mode.boxes[1].slice(3), [44, 44], report);
                console.log('compact playback', report);
            }
        }
        console.log('compact episode', details);
    }
    await size(1440);
    await evaluate(`fixture.show({Id:'person',Type:'Person',ServerId:'srv'})`);
    assert.ok(await evaluate(`!document.querySelector('.tg-detail-bar,.tg-detail-live,.tg-detail-sections')`),'non-media pages retain native navigation');
    console.log('detail header navigation, desktop and compact, cached return and teardown');
    console.log('detail page checks passed');
}, {settings: {appearance: {motion: 'full'}}}).catch(error => { console.error(error); process.exit(1); });
