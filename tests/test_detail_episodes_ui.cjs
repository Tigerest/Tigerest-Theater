// The one detail page owns vertical scrolling, even when Emby caps each reply.
// All API requests, playback calls, menus and item routes below stay in this fixture.
const assert = require('node:assert/strict');
const path = require('node:path');
const withBrowser = require('./community_browser.cjs');
const embedded = process.argv.includes('--webengine') || Boolean(process.env.TIGEREST_ANDROID_FIXTURE);
const page = `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<style>body{margin:0;background:#10131a;color:white;font:16px sans-serif}.itemView{position:fixed;inset:0;overflow:auto}.hide{display:none!important}</style>
<div class="view page itemView" id="item"><div class="itemMainScrollSlider scrollSlider">
 <div class="detailMainContainer"><div class="detailTextContainer"></div></div>
 <div class="trackListSection">原生季页</div>
 <div class="details-additionalContent"><div class="seriesItemsSection">原生选季</div><div class="moreFromSeasonSection">原生同季剧集</div></div>
</div></div>
${embedded ? '' : '<script src="/homeGallery.js"></script><script src="/detailPage.js"></script>'}`;

function fixture() {
    const v = document.getElementById('item'), q = s => v.querySelector(s), all = s => [...v.querySelectorAll(s)];
    const state = {user:'one', pages:[], widths:[], calls:[], played:[], menus:[], delayed:null, failed:'', hidden:false, seen:3};
    const series = {Id:'show', Type:'Series', ServerId:'srv', Name:'动画'};
    const seasons = [0,1,2].map(n => ({...series, Id:'s'+n, SeriesId:'show', Type:'Season', IndexNumber:n, Name:n ? '第 '+n+' 季' : '特别篇'}));
    const row = (n,s=1) => ({...series, Type:'Episode', SeriesId:'show', SeasonId:'s'+s, Id:'e'+s+'-'+n, IndexNumber:n, ParentIndexNumber:s,
        Name:n===8 ? '<img src=x onerror=fail()>' : '标题'+n, Overview:'简介'+n, ImageTags:{Primary:'ep'+n},
        RunTimeTicks:1440e7, UserData:{Played:n<=state.seen, PlaybackPositionTicks:n===4 ? 642e7 : 0}});
    const api = window.ApiClient = {
        getCurrentUserId:()=>state.user, serverId:()=>series.ServerId, getUserViews:async()=>({Items:[]}),
        getSeasons:async()=>({Items:seasons}), getItem:async(user,id)=>row(Number(id.split('-')[1])),
        getResumableItemsFromSeries:async()=>({Items:state.resume ? [row(3,2)] : []}),
        getImageUrl(id,options) { state.widths.push(options.maxWidth); return '/still.svg?id='+id; },
        async getEpisodes(id, options, signal) {
            const {SeasonId, UserId, StartIndex} = options;
            state.pages.push([id,SeasonId,UserId,StartIndex]);
            if (SeasonId===state.delayed) await new Promise(resolve=>{state.release=resolve;state.signal=signal;});
            if (SeasonId===state.failed) throw Error('offline');
            const s = Number(SeasonId.slice(1)), total = [2,28,state.long ? 253 : 31][s];
            const items = Array.from({length:total},(_,i)=>row(total-i,s));
            return {Items:items.slice(StartIndex,StartIndex+10), TotalRecordCount:total};
        }
    };
    window.Emby = {importModule: async url => url.endsWith('itemcontextmenu.js') ?
        {show:async options=>{state.menus.push(options.items[0].Id);state.seen=4;return {command:'played'};}} :
        {hideEpisodeSpoilerInfo:()=>state.hidden}};
    const events = new Map();
    window.TigerestDetailPage.attach({
        router:{back(){},show(){},showItem(item,server){state.calls.push([item.Id,server]);}},
        playback:{play:async options=>state.played.push(options)},
        events:{on(target,name,fn){events.set(name,fn);},off(target,name,fn){if(events.get(name)===fn)events.delete(name);}}
    });
    const show = item => v.dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item}}));
    const choose = id => {q('.tg-ep-season').value=id;q('.tg-ep-season').dispatchEvent(new Event('change',{bubbles:true}));};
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
    Object.assign(window,{v,q,state,series,seasons,row,show,choose,cards,measure,settled});
    v.dispatchEvent(new CustomEvent('viewshow',{bubbles:true})); show(series);
}

withBrowser({
    '/':{type:'text/html',body:page},
    '/homeGallery.js':{path:path.join(__dirname,'../native/homeGallery.js')},
    '/detailPage.js':{path:path.join(__dirname,'../native/detailPage.js')},
    '/still.svg':{type:'image/svg+xml',body:'<svg xmlns="http://www.w3.org/2000/svg" width="640" height="360"><rect width="640" height="360" fill="#405878"/></svg>'}
}, async ({call,evaluate})=>{
    const wait = async expr => assert.ok(await evaluate(`(async()=>{const end=performance.now()+4500;
        while(performance.now()<end){if(${expr})return true;await new Promise(r=>setTimeout(r,35));}return false;})()`),expr);
    await evaluate('('+fixture.toString()+')()');
    await wait('cards().length===28');
    assert.deepEqual(await evaluate('state.pages'),[0,10,20].map(i=>['show','s1','one',i]));
    assert.deepEqual(await evaluate(`[q('.tg-ep-season').value,q('.tg-ep-count').textContent,cards()[0].dataset.id,
        cards()[0].querySelector('.tg-ep-runtime').textContent,cards()[3].querySelector('small').textContent,
        !!cards()[0].querySelector('.tg-ep-tick'),cards()[7].querySelectorAll('img').length,
        getComputedStyle(q('.seriesItemsSection')).display]`),['s1','3 / 28 集已看','e1-1','24:00','已看到 10:42',true,1,'none']);
    assert.ok(await evaluate(`Math.abs(parseFloat(q('.tg-ep-progress i').style.width)-44.58)<.02`));
    assert.ok(await evaluate('state.widths.length===28 && state.widths.every(width=>width===640)'));
    for(const [width,columns] of [[1440,5],[820,3],[390,2]]) {
        await call('Emulation.setDeviceMetricsOverride',{width,height:740,deviceScaleFactor:1,mobile:false});
        const measured = await evaluate('measure()');
        console.log(width, measured);
        assert.deepEqual(measured,{id:'e1-28',columns,hit:true,fits:true,all:true});
    }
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
    await evaluate(`q('.tg-ep-grid').click();q('.tg-ep-sort').click();q('.tg-ep-link').click();q('[data-id="e1-4"] .tg-ep-play').click();choose('')`);
    assert.deepEqual(await evaluate('state.calls'),[['e1-28','srv'],['s1','srv']]);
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
    assert.deepEqual(await evaluate(`[q('.tg-ep-season').value,cards().length]`),['s0',2]);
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
    assert.deepEqual(await evaluate(`[q('.tg-ep-season').value,q('.tg-ep-count').textContent,cards().at(-1).dataset.id]`),
        ['s2','4 / 253 集已看','e2-253']);
    assert.deepEqual(await evaluate('measure()'),{id:'e2-253',columns:2,hit:true,fits:true,all:true});
    await evaluate(`delete ApiClient.getSeasons;show(row(1))`);
    await wait('cards().length===28');
    assert.equal(await evaluate(`q('.tg-ep-season').value`),'s1');
    await evaluate(`window.TigerestDetailPage.dispose()`);
    assert.ok(await evaluate(`!cards().length && getComputedStyle(q('.moreFromSeasonSection')).display!=='none'`));
    console.log('Emby episode panel checks passed');
}).catch(error=>{console.error(error);process.exitCode=1;});
