// Offline checks for a reused Emby view and Jellyfin's stock wide title row.
// The selects and click handlers below stand in for the server's own controls.
const assert = require('node:assert/strict');
const path = require('node:path');
const withBrowser = require('./community_browser.cjs');
const embedded = process.argv.includes('--webengine') || Boolean(process.env.TIGEREST_ANDROID_FIXTURE);
const fixtures = path.join(__dirname, 'fixtures/jellyfin-detail');
const page = `<!doctype html><html class="layout-desktop"><head><meta charset="utf-8">
 <meta name="viewport" content="width=device-width,initial-scale=1">
 <link rel="stylesheet" href="/stock.css"><link id="theme" rel="stylesheet" href="/theme.css">
 <style>body{margin:0;background:#10131a;color:white}.itemView{position:fixed;inset:0;overflow:auto}.itemMainScrollSlider{min-height:100%}</style>
 ${embedded ? '' : '<script src="/detail.js"></script><script src="/jellyfin.js"></script>'}
 </head><body dir="ltr">
 <div class="itemView view page view-item-item" id="item">
  <div class="itemMainScrollSlider scrollSlider"><div class="detailTextContainer">
   <div class="detailNameContainer"><h1 class="itemName-primary"><a href="#series">父作品</a></h1>
    <div class="itemSecondaryNameContainer"><h3 class="itemName-secondary"></h3><button class="btnDetailEdit">编辑</button></div>
   </div>
   <div class="detail-mediaInfoPrimary"><span>24 分钟</span></div>
  </div></div>
 </div>
 <div id="reactRoot"></div>
 </body></html>`;
const jf = `<div id="itemDetailPage" class="page libraryPage itemDetailPage mainAnimatedPage noSecondaryNavPage">
 <div id="itemBackdrop" class="itemBackdrop"></div>
 <div class="detailPageWrapperContainer"><div class="detailPagePrimaryContainer">
  <div class="detailImageContainer hide-mobile"><div class="card backdropCard"><div class="cardPadder cardPadder-backdrop"></div></div></div>
  <div class="detailRibbon padded-left padded-right">
   <div class="infoWrapper"><div class="nameContainer"><h1 class="parentName"><a href="#series">作品名</a></h1>
     <h3 class="itemName infoText subtitle"><bdi>S01:E04 - 一段取自服务器的分集标题与副标题</bdi></h3>
   </div><div class="itemMiscInfo itemMiscInfo-primary"><span class="mediaInfoItem">2024</span><span class="mediaInfoItem">45 分钟</span><span class="mediaInfoItem">预计 22:30 结束</span></div></div>
   <div class="mainDetailButtons focuscontainer-x">${['btnPlay','btnPlaystate','btnUserRating','btnMoreCommands'].map(name =>
    '<button type="button" class="button-flat '+name+' detailButton emby-button"><span class="detailButton-content"><span class="detailButton-icon"></span></span></button>').join('')}</div>
  </div>
  <div class="detailPagePrimaryContent padded-right"><form class="trackSelections">
   ${['视频','音轨','字幕'].map(name => '<div class="selectContainer"><label class="selectLabel">'+name+'</label><select class="detailTrackSelect"><option>默认</option><option>备选</option></select></div>').join('')}
  </form></div>
 </div></div>
</div>`;

withBrowser({
    '/': {type: 'text/html', body: page},
    '/stock.css': {type: 'text/css', path: path.join(fixtures, 'jellyfin-10.11.css')},
    '/theme.css': {type: 'text/css', path: path.join(fixtures, 'branded-theme.css')},
    '/detail.js': {path: path.join(__dirname, '../native/detailPage.js')},
    '/jellyfin.js': {path: path.join(__dirname, '../native/jellyfinPlugin.js')},
    '/still.svg': {type: 'image/svg+xml', body: '<svg xmlns="http://www.w3.org/2000/svg" width="960" height="540"><rect width="960" height="540" fill="blue"/></svg>'}
}, async ({evaluate, call}) => {
    const resize = (width, height) => call('Emulation.setDeviceMetricsOverride', {width, height, deviceScaleFactor: 1, mobile: false});
    await resize(1440, 900);
    await call('Emulation.setEmulatedMedia', {features: [{name: 'prefers-reduced-motion', value: 'reduce'}]});
    const failures = await evaluate(`(async()=>{
        const v=document.getElementById('item'), q=selector=>v.querySelector(selector);
        const errors=[], check=(ok,label)=>{if(!ok)errors.push(label);};
        let server='first',user='one';
        window.ApiClient={serverId:()=>server,getCurrentUserId:()=>user,getImageUrl:(id,o)=>'/still.svg?id='+id+'&tag='+o.tag};
        const episode={Type:'Episode',Id:'42',ServerId:server,Name:'旧名',ParentIndexNumber:1,IndexNumber:4,ImageTags:{Primary:'first'}};
        const show=item=>v.dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item}}));
        const redraw=()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));
        const title=()=>q('.tg-episode-title')?.textContent, index=()=>q('.tg-episode-index')?.textContent;
        const edit=q('.btnDetailEdit'),original=q('.itemName-secondary');
        original.textContent='S1:E4 旧名';show(episode);
        check(title()==='旧名','first episode');
        original.textContent='S0:E8 改名后的特别篇';
        show({...episode,Name:'改名后的特别篇',ParentIndexNumber:0,IndexNumber:8});
        await redraw();
        check(title()==='改名后的特别篇'&&index()==='特别篇 · 第 8 集','same ID metadata refresh');
        show({...episode,Name:'',IndexNumber:null});
        check(!title()&&!index()&&getComputedStyle(original).display!=='none','missing metadata restores native text');
        show(episode);
        const oldImage=q('.tg-detail-art img');
        user='two';
        v.dispatchEvent(new CustomEvent('viewshow',{bubbles:true}));
        check(!title()&&!index()&&!v.dataset.tgItem,'no stale account before the next itemshow');
        server='second';
        original.textContent='S3:E5 新服分集';
        show({...episode,ServerId:server,Name:'新服分集',ParentIndexNumber:3,IndexNumber:5});
        check(title()==='新服分集'&&index()==='第 3 季 · 第 5 集'&&q('.tg-detail-art img')!==oldImage,'same ID on another server');
        show({...episode,Id:'100',Name:'旧服务器的迟到事件'});
        check(v.dataset.tgItem==='42'&&title()==='新服分集','foreign event must not replace the current episode');
        show({...episode,ServerId:server,Name:'新服分集',ParentIndexNumber:3,IndexNumber:5});
        const previous=q('.tg-detail-art img');
        show({...episode,ServerId:server,Id:'43',Name:'下一集',IndexNumber:6,ImageTags:{Primary:'second'}});
        // A request already in flight can fail after its old image is detached.
        previous?.dispatchEvent(new Event('error'));
        await redraw();
        check(v.classList.contains('tg-detail-has-art')&&q('.tg-detail-art img')?.src.includes('id=43'),'old image error must not hide current art');
        original.textContent='第二季';
        show({Id:'43',ServerId:server,Type:'Season',Name:'第二季'});
        await redraw();
        check(!title()&&!index()&&getComputedStyle(original).display!=='none','a season has no leftover episode labels');
        check(q('.btnDetailEdit')===edit&&q('a').getAttribute('href')==='#series','native controls are preserved');
        return errors;
    })()`);
    await evaluate(`document.getElementById('item').remove();document.getElementById('reactRoot').innerHTML=${JSON.stringify(jf)};
        window.jfPlugin=new _tigerestJellyfinPlugin({events:{on(){}},appRouter:{},ServerConnections:{currentApiClient:()=>null}});true`);
    for (const [width,height] of [[390,844],[900,720],[1001,720],[1440,900],[1920,1080]]) {
        await resize(width,height);
        for (const theme of [false,true]) {
            const geometry = await evaluate(`(async()=>{
                document.getElementById('theme').sheet.disabled=!${theme};
                const page=document.getElementById('itemDetailPage');
                page.dispatchEvent(new CustomEvent('viewshow',{bubbles:true}));
                await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));
                const box=selector=>page.querySelector(selector).getBoundingClientRect();
                const info=box('.infoWrapper'),tracks=box('.trackSelections'),more=box('.btnMoreCommands');
                const hits=[...page.querySelectorAll('select,.btnMoreCommands')].every(node=>{
                    const b=node.getBoundingClientRect();
                    return b.width>0&&b.height>0&&b.left>=0&&b.right<=innerWidth+1;
                });
                return {infoBottom:info.bottom,tracksTop:tracks.top,moreBottom:more.bottom,hits};
            })()`);
            if (!geometry.hits || Math.max(geometry.infoBottom, geometry.moreBottom) > geometry.tracksTop + 1)
                failures.push('Jellyfin ' + width + ' theme=' + theme + ' ' + JSON.stringify(geometry));
        }
    }
    assert.deepEqual(failures, []);
    console.log('Emby detail reuse, delayed images and Jellyfin title/track geometry passed');
}).catch(error => { console.error(error); process.exitCode=1; });
