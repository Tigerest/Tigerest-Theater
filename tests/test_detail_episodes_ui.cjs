// The one detail page owns vertical scrolling, even when Emby caps each reply.
// All API requests, playback calls, menus and item routes below stay in this fixture.
const assert = require('node:assert/strict');
const path = require('node:path');
const withBrowser = require('./community_browser.cjs');
const embedded = process.argv.includes('--webengine') || Boolean(process.env.TIGEREST_ANDROID_FIXTURE);
const page = `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<style>body{margin:0;background:#10131a;color:white;font:16px sans-serif}.itemView{position:fixed;inset:0;overflow:auto}.hide{display:none!important}</style>
<div class="view page itemView" id="item"><div class="itemMainScrollSlider scrollSlider">
 <div class="detailMainContainer"><div class="detailTextContainer">
  <div class="itemSecondaryNameContainer"><h3 class="itemName-secondary"></h3></div>
  <p class="overview-text">原生简介</p>
 </div></div>
 <div class="trackListSection">原生季页</div>
 <div class="details-additionalContent"><div class="seriesItemsSection">原生选季</div><div class="moreFromSeasonSection">原生同季剧集</div></div>
</div></div>
${embedded ? '' : '<script src="/homeGallery.js"></script><script src="/detailPage.js"></script>'}`;

function fixture() {
    const v = document.getElementById('item'), q = s => v.querySelector(s), all = s => [...v.querySelectorAll(s)];
    const state = {user:'one', pages:[], images:[], calls:[], played:[], menus:[], delayed:null, failed:'', hidden:true, seen:3};
    const series = {Id:'show', Type:'Series', ServerId:'srv', Name:'动画'};
    const seasons = [0,1,2].map(n => ({...series, Id:'s'+n, SeriesId:'show', Type:'Season', IndexNumber:n, Name:n ? '第 '+n+' 季' : '特别篇'}));
    const row = (n,s=1) => ({...series, Type:'Episode', SeriesId:seasons[s].SeriesId, SeasonId:'s'+s, Id:'e'+s+'-'+n, IndexNumber:n, ParentIndexNumber:s,
        Name:n===8 ? '<img src=x onerror=fail()>' : '标题'+n, Overview:'简介'+n, ImageTags:{Primary:'ep'+n},
        RunTimeTicks:1440e7, UserData:{Played:n<=state.seen, PlaybackPositionTicks:n===4 ? 642e7 : 0}});
    const api = window.ApiClient = {
        getCurrentUserId:()=>state.user, serverId:()=>series.ServerId, getUserViews:async()=>({Items:[]}),
        getSeasons:async()=>({Items:state.seasons || seasons}),
        getItem:async(user,id)=>seasons.find(s=>s.Id===id) || row(Number(id.split('-')[1]),Number(id[1])),
        getResumableItemsFromSeries:async()=>({Items:state.resume ? [row(3,2)] : []}),
        getImageUrl(id,{type,maxWidth}) { state.images.push({id,type,maxWidth}); return '/still.svg?id='+id; },
        async getEpisodes(id, options, signal) {
            const {SeasonId, UserId, StartIndex} = options;
            state.pages.push([id,SeasonId,UserId,StartIndex]);
            if (SeasonId===state.delayed) await new Promise(resolve=>{state.release=resolve;state.signal=signal;});
            if (SeasonId===state.failed) throw Error('offline');
            const s = Number(SeasonId.slice(1)), total = [2,28,state.long ? 253 : 31][s];
            const items = state.episodes?.[SeasonId] || Array.from({length:total},(_,i)=>row(total-i,s));
            return {Items:items.slice(StartIndex,StartIndex+10), TotalRecordCount:items.length};
        }
    };
    const settings = new Promise(resolve => {state.releaseSettings = () => resolve({hideEpisodeSpoilerInfo:()=>state.hidden});});
    window.Emby = {importModule: async url => url.endsWith('itemcontextmenu.js') ?
        {show:async options=>{state.menus.push(options.items[0].Id);state.seen=4;return {command:'played'};}} :
        settings};
    const events = new Map();
    window.TigerestDetailPage.attach({
        router:{back(){},show(){},showItem(item,server){state.calls.push([item.Id,server]);}},
        playback:{play:async options=>state.played.push(options)},
        events:{on(target,name,fn){events.set(name,fn);},off(target,name,fn){if(events.get(name)===fn)events.delete(name);}}
    });
    const show = item => v.dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item}}));
    const choose = id => q('.tg-ep-season[data-id="'+id+'"]').click();
    // The season that is on: the pressed one, or the only one by its name.
    const season = () => (q('.tg-ep-season[aria-pressed=true]') || q('span.tg-ep-season'))?.dataset.id;
    // Their places: how many lines, and whether each can be pressed where it is seen.
    const seasonRow = async () => {
        q('.tg-ep-tools').scrollIntoView({block:'center',behavior:'instant'});
        await settled();
        const box = q('.tg-ep-seasons').getBoundingClientRect(), parts = all('.tg-ep-season').map(el=>({el,rect:el.getBoundingClientRect()}));
        const seen = parts.filter(({rect})=>rect.left>=box.left-1 && rect.right<=box.right+1), views = q('.tg-ep-switch').getBoundingClientRect();
        return {lines:new Set(parts.map(({rect})=>Math.round(rect.top))).size, seen:seen.length, on:seen.some(({el})=>el.dataset.id===season()),
            hit:seen.every(({el,rect})=>document.elementFromPoint(rect.x+rect.width/2,rect.y+rect.height/2)===el),
            together:Math.abs(q('.tg-ep-count').getBoundingClientRect().top+q('.tg-ep-count').offsetHeight/2-views.top-views.height/2)<3 && views.right>v.clientWidth*.8,
            beside:Math.abs(box.top+box.height/2-views.top-views.height/2)<3,
            fits:v.scrollWidth<=v.clientWidth+1 && views.right<=v.clientWidth};
    };
    const cards = () => all('.tg-ep-card');
    // The packaged client animates the entire view (including a restored
    // view). Measure layout and hit targets only after that transform ends.
    const settled = async () => {
        await new Promise(requestAnimationFrame);
        const deadline = performance.now() + 3000;
        while (v.matches('.tigerest-page-pending,.tigerest-page-enter')) {
            if (performance.now() > deadline) throw Error('detail entrance did not finish');
            await new Promise(requestAnimationFrame);
        }
        await new Promise(requestAnimationFrame);
    };
    const seasonMenu = async () => {
        const picker = q('.tg-ep-season[data-id="'+season()+'"]');
        picker.scrollIntoView({block:'center',behavior:'instant'});
        await settled();
        const rect = picker.getBoundingClientRect();
        const hit = document.elementFromPoint(rect.x+rect.width/2,rect.y+rect.height/2);
        return picker.contains(hit) &&
            !hit.dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true,button:2}));
    };
    const measure = async () => {
        await settled();
        const grid = q('.tg-ep-cards'), last = cards().at(-1), first = cards()[0];
        last.scrollIntoView({block:'end',behavior:'instant'});
        await new Promise(requestAnimationFrame);
        const rect = last.getBoundingClientRect();
        return {id:last.dataset.id, columns:cards().filter(el=>el.offsetTop===first.offsetTop).length,
            hit:document.elementFromPoint(rect.x+12,rect.y+12)?.closest('.tg-ep-card')===last,
            fits:rect.bottom<=innerHeight+1 && rect.top>=0 && grid.scrollWidth<=grid.clientWidth+1 && v.scrollWidth<=v.clientWidth+1,
            all:grid.scrollHeight<=grid.clientHeight+1 && v.scrollTop>0 && getComputedStyle(grid).overflowY==='visible'};
    };
    const hero = n => {
        const item = row(n);
        return {
            title:q('.itemSecondaryNameContainer').textContent.includes(item.Name),
            overview:getComputedStyle(q('.overview-text')).display!=='none',
            still:q('.tg-detail-art img')?.src.endsWith('?id='+item.Id) ?? false,
            requested:state.images.some(image => image.id===item.Id && image.type==='Primary' && image.maxWidth>=960)
        };
    };
    const cardInfo = n => {
        const item = row(n), card = q('.tg-ep-card[data-id="'+item.Id+'"]');
        return {
            title:card.textContent.includes(item.Name),
            still:!!card.querySelector('img'),
            overview:card.textContent.includes(item.Overview),
            label:card.querySelector('.tg-ep-link').getAttribute('aria-label').includes(item.Name),
            protected:!!card.querySelector('.tg-ep-link[aria-label*="已隐藏剧透"] .tg-ep-still > svg')
        };
    };
    function restore(hidden) {
        v.dispatchEvent(new CustomEvent('viewhide',{bubbles:true}));
        v.classList.add('hide');
        state.images.length=0;
        state.hidden=hidden;
        state.start=state.pages.length;
        v.classList.remove('hide');
        v.dispatchEvent(new CustomEvent('viewshow',{bubbles:true}));
    }
    Object.assign(window,{v,q,all,state,series,seasons,row,show,choose,season,seasonRow,seasonMenu,cards,measure,settled,hero,cardInfo,restore});
    v.dispatchEvent(new CustomEvent('viewshow',{bubbles:true})); show(row(6));
}

// Emby can present matching series from two folders as one show. Both folders
// return the same seasons, each retaining its original SeriesId and episode IDs.
async function mergedSeasons(evaluate, wait) {
    await evaluate(`seasons[1].SeriesId='sibling'; state.resume=true;
        state.seasons=[seasons[1],seasons[2],{...seasons[0],ServerId:'other'},row(1)];
        state.episodes={s1:Array.from({length:12},(_,i)=>row(i+1)),s2:Array.from({length:11},(_,i)=>row(i+1,2))};
        show(series)`);
    await wait('cards().length===11');
    assert.deepEqual(await evaluate("['show','sibling','foreign'].map(id=>TigerestDetailPage.includesSeries(id))"),
        [true,true,false], 'only the current merged work belongs to this navigation chain');
    const checkPicker = async (selected, ids=['s1','s2']) => {
        const many = ids.length > 1;
        assert.deepEqual(await evaluate(`[all('.tg-ep-season').map(el=>el.dataset.id),season(),all('button.tg-ep-season').length,
            all('.tg-ep-season[aria-pressed=true]').length,!!q('.tg-ep-season-detail')]`),
            [ids,selected,many ? ids.length : 0,many ? 1 : 0,false],'only real seasons, one of them on, and no separate season detail link');
    };
    await checkPicker('s2'); // Keep the resumable season.
    await evaluate("choose('s1')");
    await wait("!q('.tg-ep-cards').hasAttribute('aria-busy')");
    assert.deepEqual(await evaluate('cards().map(c=>c.dataset.id)'),Array.from({length:12},(_,i)=>'e1-'+(i+1)));
    await checkPicker('s1');
    await evaluate(`cards().at(-1).querySelector('.tg-ep-link').click();
        cards()[3].dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true}))`);
    await wait('state.menus.length===1');
    assert.deepEqual(await evaluate('state.calls'),[['e1-12','srv']]);
    assert.ok(await evaluate('seasonMenu()'),'right-click the selected season in a merged series');
    await wait('state.menus.length===2');
    assert.deepEqual(await evaluate('state.menus'),['e1-4','s1']);

    // Starting from the other folder must also work on season and episode pages.
    for (const entry of ['seasons[1]','row(4)']) {
        await evaluate('show('+entry+')');
        await wait('cards().length===12');
        await checkPicker('s1');
        await evaluate("choose('s2')");
        await wait('cards().length===11');
        await checkPicker('s2');
        assert.equal(await evaluate('cards().at(-1).dataset.id'),'e2-11');
    }
    // Reject unrelated rows, including a wrong ordinary season from the same folder.
    // A bad second page must leave the prior full season and selection intact.
    for (const bad of [{ServerId:'other'},{Type:'Movie'},{SeriesId:'foreign',SeasonId:'foreign'},
        {SeasonId:'s9'},{SeasonId:null,SeriesId:'foreign'}]) {
        await evaluate(`state.episodes.s1[11]={...row(12),...${JSON.stringify(bad)}};choose('s1')`);
        await wait("!q('.tg-ep-error').hidden");
        await checkPicker('s2');
        assert.deepEqual(await evaluate('cards().map(c=>c.dataset.id)'),Array.from({length:11},(_,i)=>'e2-'+(i+1)));
    }
    await evaluate(`state.episodes.s1=[{...row(1),SeasonId:null},{...row(9,0),SeriesId:'sibling'},row(2)];choose('s1')`);
    await wait('cards().length===3');
    assert.deepEqual(await evaluate('cards().map(c=>c.dataset.id)'),['e1-1','e0-9','e1-2'],'preserve interleaved specials');
    await evaluate(`delete state.episodes;state.seasons=[seasons[1]];show(row(1))`);
    await wait('cards().length===28');
    await checkPicker('s1',['s1']);
    assert.ok(await evaluate('seasonMenu()'),'right-click a single season');
    await wait('state.menus.length===3');
    assert.deepEqual(await evaluate('state.menus'),['e1-4','s1','s1']);
    assert.deepEqual(await evaluate('state.calls'),[['e1-12','srv']],'switching seasons stays on the current page');
    await evaluate(`seasons[1].SeriesId='show';delete state.seasons;
        state.resume=false;state.seen=3;state.calls.length=state.menus.length=0`);
    console.log('Merged folders, season navigation, episode menu and season isolation passed');
}

withBrowser({
    '/':{type:'text/html',body:page},
    '/homeGallery.js':{path:path.join(__dirname,'../native/homeGallery.js')},
    '/detailPage.js':{path:path.join(__dirname,'../native/detailPage.js')},
    '/android.css':{type:'text/css',path:path.join(__dirname,'../android/app/src/main/assets/androidResponsive.css')},
    '/still.svg':{type:'image/svg+xml',body:'<svg xmlns="http://www.w3.org/2000/svg" width="640" height="360"><rect width="640" height="360" fill="#405878"/></svg>'}
}, async ({call,evaluate})=>{
    const wait = async expr => assert.ok(await evaluate(`(async()=>{const end=performance.now()+4500;
        while(performance.now()<end){if(${expr})return true;await new Promise(r=>setTimeout(r,35));}return false;})()`),expr);
    await call('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
    await evaluate('('+fixture.toString()+')()');
    // Start on an unwatched episode. Neither the raw title nor the still
    // should appear even for a frame while user settings are loading.
    const hidden = {title:false,overview:false,still:false,requested:false}, shown = {title:true,overview:true,still:true,requested:true};
    assert.deepEqual(await evaluate('hero(6)'),hidden,'no spoilers before the settings promise resolves');
    await evaluate('settled()');
    assert.deepEqual(await evaluate('hero(6)'),hidden,'no still requested while waiting for settings');
    await evaluate('state.releaseSettings()');
    await wait('cards().length===28');
    // The maid lies on the line under the tabs, clear of them and of every press.
    for (const [width, shows] of [[834,true],[390,false],[1440,true]]) {
        await call('Emulation.setDeviceMetricsOverride',{width,height:900,deviceScaleFactor:1,mobile:false});
        await wait('innerWidth==='+width);
        const maid = await evaluate(`(()=>{const box=n=>n.getBoundingClientRect(),head=q('.tg-detail-section-head'),maid=q('.tg-detail-maid'),tabs=[...head.children].filter(n=>n.offsetWidth);
            return {shows:!!maid.getClientRects().length,above:Math.round(box(head).bottom-box(maid).bottom),room:box(maid).left-box(tabs.at(-1)).right,right:box(head).right-box(maid).right,
                events:getComputedStyle(maid).pointerEvents,hidden:maid.getAttribute('aria-hidden')}})()`);
        assert.equal(maid.shows,shows,'the maid at '+width+': '+JSON.stringify(maid));
        assert.deepEqual([maid.events,maid.hidden],['none','true']);
        if (shows) assert.ok(maid.above>=0&&maid.above<=2&&maid.room>16&&maid.right>=0,'on the line, right of the tabs at '+width+': '+JSON.stringify(maid));
    }
    assert.deepEqual(await evaluate('hero(6)'),hidden,'protected episode header');
    const card = visible => ({title:visible,still:visible,overview:visible,label:visible,protected:!visible});
    assert.deepEqual(await evaluate('cardInfo(6)'),card(false));
    assert.deepEqual(await evaluate('cardInfo(1)'),card(true));
    // A cached page can resume without a fresh itemshow. The same API rows
    // must be re-evaluated if the user changed their preference while away.
    let previous = true;
    for (const protect of [false,true,true]) {
        await evaluate(`state.last=cards().at(-1);restore(${protect})`);
        await wait('state.pages.length>state.start && !q(".tg-ep-cards").hasAttribute("aria-busy")');
        await evaluate('settled()');
        assert.deepEqual(await evaluate('hero(6)'),protect ? hidden : shown,'cached episode header after viewshow');
        assert.deepEqual(await evaluate('cardInfo(6)'),card(!protect),'cached card follows the spoiler preference');
        if (protect===previous) {
            assert.ok(await evaluate('state.last===cards().at(-1)'),'unchanged protection keeps the return target');
        }
        previous=protect;
    }
    await evaluate('state.images.length=0;show(row(1))');
    await wait('cards().length===28');
    assert.deepEqual(await evaluate('hero(1)'),shown,'watched episode keeps its title and still');
    // A failed read with a real Emby loader stays protected. On return the
    // same page can recover without a fresh itemshow or losing its season.
    await evaluate(`state.images.length=0; state.loader=Emby.importModule;
        Emby.importModule=()=>Promise.reject(Error('offline')); show(row(7))`);
    await wait('cards().length===28');
    assert.deepEqual(await evaluate('hero(7)'),hidden);
    assert.deepEqual(await evaluate('cardInfo(7)'),card(false));
    await evaluate('Emby.importModule=state.loader; restore(false)');
    await wait('hero(7).title && cardInfo(7).still');
    assert.deepEqual(await evaluate('hero(7)'),shown);
    // A late settings result from the old page cannot expose the new item.
    await evaluate(`Emby.importModule=()=>new Promise(resolve=>{state.unlock=resolve});show(row(8))`);
    await wait('!!state.unlock');
    await evaluate(`state.hidden=true; state.images.length=0; Emby.importModule=state.loader;
        show(row(9)); state.unlock({hideEpisodeSpoilerInfo:()=>false})`);
    await wait('cards().length===28');
    assert.deepEqual(await evaluate('hero(9)'),hidden);
    assert.deepEqual(await evaluate('cardInfo(9)'),card(false));
    await mergedSeasons(evaluate,wait);
    await evaluate('state.pages.length=state.images.length=0;state.hidden=false;show(series)');
    await wait('cards().length===28');
    assert.deepEqual(await evaluate('state.pages'),[0,10,20].map(i=>['show','s1','one',i]));
    assert.deepEqual(await evaluate(`[season(),q('.tg-ep-count').textContent,cards()[0].dataset.id,
        cards()[0].querySelector('.tg-ep-runtime').textContent,cards()[3].querySelector('small').textContent,
        !!cards()[0].querySelector('.tg-ep-tick'),cards()[7].querySelectorAll('img').length,
        getComputedStyle(q('.seriesItemsSection')).display]`),['s1','3 / 28 集已看','e1-1','24:00','已看 45% · 还剩 13 分钟',true,1,'none']);
    assert.ok(await evaluate(`Math.abs(parseFloat(q('.tg-ep-progress i').style.width)-44.58)<.02`));
    assert.deepEqual(await evaluate(`(()=>{const at=cards()[3].querySelector('.tg-ep-progress'),box=at.getBoundingClientRect(),still=cards()[3].querySelector('.tg-ep-link').getBoundingClientRect();
        return [cards()[3].textContent.includes('10:42'),at.querySelector('b').getBoundingClientRect().height>=4,box.left>=still.left&&box.right<=still.right+1]})()`),[true,true,true],'the bar tells the place, and stays inside the picture');
    assert.ok(await evaluate('state.images.length===28 && state.images.every(image=>image.maxWidth===640)'));
    for(const [width,columns] of [[1440,5],[820,3],[390,2]]) {
        await call('Emulation.setDeviceMetricsOverride',{width,height:740,deviceScaleFactor:1,mobile:false});
        const measured = await evaluate('measure()');
        console.log(width, measured);
        assert.deepEqual(measured,{id:'e1-28',columns,hit:true,fits:true,all:true});
    }
    // A few seasons share the line with the count and the views; many have lines of their own,
    // on a phone one line that begins at the season that is on.
    await call('Emulation.setDeviceMetricsOverride',{width:1440,height:740,deviceScaleFactor:1,mobile:false});
    assert.deepEqual(await evaluate('seasonRow()'),{lines:1,seen:3,on:true,hit:true,together:true,beside:true,fits:true});
    await evaluate(`state.seasons=[...seasons,...Array.from({length:29},(_,i)=>({...seasons[1],Id:'x'+i,IndexNumber:i+3,Name:i===5?'一个相当长的季名，长到一行里放不下的那种，后面还有副标题':'第 '+(i+3)+' 季'}))];show(row(1))`);
    await wait(`all('.tg-ep-season').length===32 && cards().length===28`);
    const wide = await evaluate('seasonRow()');
    assert.ok(wide.lines>1 && wide.lines<5,'many seasons wrap: '+JSON.stringify(wide));
    assert.deepEqual({...wide,lines:0},{lines:0,seen:32,on:true,hit:true,together:true,beside:false,fits:true});
    await call('Emulation.setDeviceMetricsOverride',{width:390,height:740,deviceScaleFactor:1,mobile:false});
    await evaluate(`state.release=null;state.delayed='x20';choose('x20')`);
    assert.equal(await evaluate('season()'),'x20','the season lights up at once');
    await wait('state.release');
    await evaluate(`state.delayed=null;state.release()`);
    await wait(`!q('.tg-ep-error').hidden && season()==='s1'`);   // the fixture has no such season
    await evaluate(`choose('s2')`);
    await wait('cards().length===31');
    const narrow = await evaluate('seasonRow()');
    assert.ok(narrow.seen>=2,'a phone shows some of them: '+JSON.stringify(narrow));
    assert.deepEqual({...narrow,seen:0},{lines:1,seen:0,on:true,hit:true,together:true,beside:false,fits:true});
    await evaluate(`delete state.seasons;show(series)`);
    await wait(`all('.tg-ep-season').length===3 && cards().length===28`);
    // Three names and the rest are too much for a phone's line: the rest goes under them as a whole.
    assert.deepEqual(await evaluate('seasonRow()'),{lines:1,seen:3,on:true,hit:true,together:true,beside:false,fits:true});
    await evaluate('measure()');
    assert.ok(await evaluate(`(async()=>{
        const last=cards().at(-1), top=v.scrollTop;
        v.dispatchEvent(new CustomEvent('viewhide',{bubbles:true}));
        v.classList.add('hide');
        await new Promise(requestAnimationFrame);
        v.classList.remove('hide');
        v.dispatchEvent(new CustomEvent('viewshow',{bubbles:true}));
        show(series);
        await settled();
        return cards().at(-1)===last && Math.abs(v.scrollTop-top)<2 && last.getBoundingClientRect().bottom<=innerHeight+1;
    })()`),'return from the last episode keeps the card and scroll position');
    await evaluate(`q('.tg-ep-list').click()`);
    assert.deepEqual(await evaluate('measure()'),{id:'e1-28',columns:1,hit:true,fits:true,all:true});
    await evaluate(`q('.tg-ep-grid').click();q('.tg-ep-sort').click();q('.tg-ep-link').click();q('[data-id="e1-4"] .tg-ep-play').click()`);
    assert.deepEqual(await evaluate('state.calls'),[['e1-28','srv']]);
    assert.deepEqual(await evaluate('state.played'),[{ids:['e1-4'],serverId:'srv',fullscreen:true,startPositionTicks:642e7}]);
    await evaluate(`q('[data-id="e1-4"]').dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true}))`);
    await wait(`q('.tg-ep-count').textContent==='4 / 28 集已看'`);
    assert.deepEqual(await evaluate('state.menus'),['e1-4']);
    await evaluate(`state.delayed='s2';choose('s2');choose('s0')`);
    await wait('cards().length===2');
    assert.equal(await evaluate(`state.release();state.signal.aborted`),true);
    assert.equal(await evaluate('cards()[0].dataset.id'),'e0-2');
    await evaluate(`state.delayed=null;state.failed='s2';choose('s2')`);
    await wait(`!q('.tg-ep-error').hidden`);
    assert.deepEqual(await evaluate(`[season(),cards().length]`),['s0',2]);
    await evaluate(`state.failed='';show(seasons[2])`);
    await wait('cards().length===31');
    assert.deepEqual(await evaluate(`[cards().at(-1).dataset.id,getComputedStyle(q('.trackListSection')).display]`),['e2-31','none']);
    await evaluate(`state.hidden=true;show(row(4))`);
    await wait('cards().length===28');
    assert.deepEqual(await evaluate(`[q('.tg-ep-link[aria-current=true]').closest('article').dataset.id,
        !!cards()[5].querySelector('img'),cards()[5].textContent.includes('标题6'),getComputedStyle(q('.moreFromSeasonSection')).display]`),
        ['e1-4',false,false,'none']);
    await evaluate(`state.release=null;state.delayed='s1';show(series)`);
    await wait('state.release');
    assert.ok(await evaluate(`!cards().length && getComputedStyle(q('.seriesItemsSection')).display!=='none'`));
    await evaluate(`state.user='two';state.release()`);
    assert.equal(await evaluate('cards().length'),0);
    await evaluate(`state.delayed=null;state.failed='s1';show(series)`);
    await wait(`state.pages.at(-1)[2]==='two'`);
    assert.ok(await evaluate(`!cards().length && getComputedStyle(q('.seriesItemsSection')).display!=='none'`));
    await evaluate(`state.failed='';state.user='three';state.hidden=false;state.resume=true;state.long=true;show(series)`);
    await wait('cards().length===253');
    assert.deepEqual(await evaluate(`[season(),q('.tg-ep-count').textContent,cards().at(-1).dataset.id]`),
        ['s2','4 / 253 集已看','e2-253']);
    assert.deepEqual(await evaluate('measure()'),{id:'e2-253',columns:2,hit:true,fits:true,all:true});
    await evaluate(`delete ApiClient.getSeasons;show(row(1))`);
    await wait('cards().length===28');
    assert.deepEqual(await evaluate(`[season(),all('button.tg-ep-season').length,q('.tg-ep-season').textContent]`),['s1',0,'第 1 季']);
    // Activating the current episode jumps to the top. Tab must not carry
    // the viewer all the way back down to that card's quick play button.
    await evaluate(`q('.detailTextContainer').insertAdjacentHTML('beforeend',
        '<div class="mainDetailButtons"><button class="btnResume">继续播放</button><button class="btnMainPlay">播放</button></div>');
        show(row(28))`);
    await wait('cards().length===28 && cards().at(-1).querySelector("[aria-current=true]")');
    for (const expected of ['.btnResume','.btnMainPlay','.tg-detail-back']) {
        await evaluate(`q('.btnResume').classList.toggle('hide',${expected!=='.btnResume'});
            q('.btnMainPlay').disabled=${expected==='.tg-detail-back'};
            q('[aria-current=true].tg-ep-link').focus()`);
        assert.ok(await evaluate('v.scrollTop>0'));
        await evaluate('document.activeElement.click()');
        await wait('v.scrollTop===0');
        assert.ok(await evaluate(`document.activeElement.matches('${expected}')`),
            'keyboard activation returns focus to ' + expected);
    }
    // Android WebView can stall on the first scroll when it composites a
    // separate backdrop blur for every runtime and watched mark in the season.
    if (!embedded || process.env.TIGEREST_ANDROID_FIXTURE) {
        if (!embedded) await evaluate(`new Promise((resolve,reject)=>{
            const css=document.createElement('link');
            css.rel='stylesheet';css.href='/android.css';
            css.onload=()=>resolve(true);css.onerror=reject;document.head.append(css);
        })`);
        assert.ok(await evaluate(`['.tg-ep-runtime','.tg-ep-tick'].every(selector=>{
            const badges=[...v.querySelectorAll(selector)];
            return badges.length && badges.every(el=>getComputedStyle(el).backdropFilter==='none' &&
                el.getBoundingClientRect().width>0 && getComputedStyle(el).backgroundColor!=='rgba(0, 0, 0, 0)');
        })`),'Android keeps visible episode badges without per-card backdrop filters');
    }
    await evaluate(`window.TigerestDetailPage.dispose()`);
    assert.ok(await evaluate(`!cards().length && getComputedStyle(q('.moreFromSeasonSection')).display!=='none'`));
    console.log('Emby episode panel checks passed');
}).catch(error=>{console.error(error);process.exitCode=1;});
