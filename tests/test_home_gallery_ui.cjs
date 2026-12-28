// The 3.3.6 home, in isolation: fixture data only, never a server or an account.
// Runs in a Chromium (argv[2]) or, with --webengine, in the client itself, whose
// compiled-in scripts then provide the gallery.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const withBrowser=require('./community_browser.cjs');
const root=path.resolve(__dirname,'..'),embedded=process.argv.includes('--webengine')||Boolean(process.env.TIGEREST_ANDROID_FIXTURE);
const shell=fs.readFileSync(path.join(root,'native/nativeshell.js'),'utf8');
const controls=shell.slice(shell.indexOf('function installHeaderControlsStyle()'),shell.indexOf('\ninstallMpvSettingsEntry();'));
const hue=i=>(i*47)%360;
const routes={
 '/':{type:'text/html',body:'<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;background:#101216;color:white;font:16px system-ui}#home{position:relative}</style><header class="skinHeader">Tigerest Theater</header><aside class="mainDrawer">Original Emby navigation</aside><main id="home"></main>'+(!embedded?'<script src="/data.js"></script><script src="/gallery.js"></script><script src="/controls.js"></script>':'')},
 '/controls.js':{body:'window.initCompleted=Promise.resolve();window.api={window:{isFullScreen:async()=>false,setFullScreen:async()=>{},fullScreenSwitched:{connect(){}}}};'+controls+';installWindowModeEntry();'},
 '/data.js':{path:path.join(root,'native/homeData.js')},'/gallery.js':{path:path.join(root,'native/homeGallery.js')},
};
for(let i=0;i<40;i++){
 routes['/p/'+i+'.svg']={type:'image/svg+xml',body:`<svg xmlns="http://www.w3.org/2000/svg" width="400" height="600"><rect width="400" height="600" fill="hsl(${hue(i)},45%,34%)"/><circle cx="200" cy="230" r="110" fill="hsl(${hue(i)+180},60%,70%)" opacity=".6"/></svg>`};
 routes['/b/'+i+'.svg']={type:'image/svg+xml',body:`<svg xmlns="http://www.w3.org/2000/svg" width="1600" height="900"><rect width="1600" height="900" fill="hsl(${hue(i)},40%,24%)"/><circle cx="1100" cy="350" r="240" fill="hsl(${hue(i)+180},60%,70%)" opacity=".55"/></svg>`};
}
for(const name of ['anime','movies','series','favorites','tigerest'])routes['/art/'+name+'.png']={type:'image/png',path:path.join(root,'native/home-art',name+'.png')};
assert.deepEqual(fs.readFileSync(routes['/art/tigerest.png'].path),fs.readFileSync(path.join(root,'resources/images/icon.png')),'use the actual application icon');

// A white still or a user's white banner must leave the labels readable. Hide
// the actual glyphs so the screenshot samples the composited backdrop underneath.
async function checkBrightArtwork(evaluate,call,width){
 const samples=await evaluate(`(async()=>{
  const g=gallery,art=g.libraryList.querySelector('.tg-library-art');
  const style=document.head.appendChild(document.createElement('style'));
  const custom=art.classList.contains('is-custom');
  window.restoreBrightFixture=()=>{style.remove();art.classList.toggle('is-custom',custom);};
  art.classList.add('is-custom');
  style.textContent='.tg-hero-images,.tg-home .tg-library{background:white!important}.tg-poster-image,.tg-library-art{visibility:hidden}.tg-home-hero *,.tg-library-name{-webkit-text-fill-color:transparent!important;text-shadow:none!important}';
  await new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done)));
  return [g.kicker,g.counter,g.title,g.subtitle,g.overview,art.nextElementSibling.firstElementChild].flatMap(el=>{
   const range=document.createRange();range.selectNodeContents(el);
   const b=el.getBoundingClientRect(),r=range.getClientRects()[0];
   if(!r||!b.height)return [];
   const color=getComputedStyle(el).color.match(/[\\d.]+/g).map(Number);
   return [{name:el.className,x:Math.floor(Math.min(b.right,r.right))-3,y:Math.floor((r.top+r.bottom)/2),color}];
  });
 })()`);
 try{
  const {data}=await call('Page.captureScreenshot',{format:'png'});
  const pixels=await evaluate(`(async()=>{
   const img=new Image();img.src="data:image/png;base64,${data}";await img.decode();
   const c=document.createElement('canvas');c.width=img.width;c.height=img.height;
   const ctx=c.getContext('2d');ctx.drawImage(img,0,0);
   return ${JSON.stringify(samples)}.map(({x,y})=>Array.from(ctx.getImageData(x,y,1,1).data));
  })()`);
  const luminance=rgb=>rgb.map(n=>n/255).reduce((sum,v,i)=>sum+[.2126,.7152,.0722][i]*(v<=.04045?v/12.92:((v+.055)/1.055)**2.4),0);
  for(const name of ['tg-hero-kicker','tg-hero-counter','tg-library-name'])assert.ok(samples.some(s=>s.name===name),name+' measured');
  samples.forEach(({name,color},i)=>{
   assert.equal(pixels[i][3],255,name+' in view at '+width+'px '+JSON.stringify(samples[i]));
   const bg=pixels[i].slice(0,3),fg=bg.map((v,k)=>v+(color[k]-v)*(color[3]??1));
   const ratio=(luminance(fg)+.05)/(luminance(bg)+.05);
   assert.ok(ratio>=(name==='tg-hero-title'?3:4.5),name+' on white at '+width+'px: '+ratio.toFixed(2));
  });
 }finally{await evaluate('restoreBrightFixture();delete window.restoreBrightFixture;true');}
}

withBrowser(routes,async({evaluate,call})=>{
 // Keyboard focus needs an active page even when the native test window is in
 // the background; motion checks must not depend on the runner's preference.
 await call('Emulation.setFocusEmulationEnabled',{enabled:true});
 await call('Emulation.setEmulatedMedia',{features:[{name:'prefers-reduced-motion',value:'no-preference'}]});
 await call('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
 await call('Input.dispatchMouseEvent',{type:'mouseMoved',x:1,y:1});
 await evaluate('('+(function(embedded){
  const check=(value,message)=>{if(!value)throw Error(message);};
  const sleep=ms=>new Promise(r=>setTimeout(r,ms));
  const wait=async(fn,label)=>{for(let i=0;i<500;i++){const value=fn();if(value)return value;await sleep(10);}throw Error('timeout: '+label);};
  const titles=['长夜微光','夏日来信','光影之间','远方的旅人','雨后庭院','白昼之月','灯塔守望','向晚花火','南国碎片','冬日回声','钟楼少年','星屑电台'];
  const folders=[['我的媒体库 1','tvshows'],['我的媒体库 2','movies'],['我的媒体库 3','movies'],['番剧','tvshows'],['新番','tvshows'],['剧集','tvshows'],['电影','movies']];
  const work=(id,i,type='Series',extra={})=>({Id:id,Name:titles[i%titles.length],Type:type,ProductionYear:2020+i%6,DateCreated:'2026-12-'+String(10+i%8).padStart(2,'0'),
   Overview:i===0?'<p>这是作品简介。<br>人物相遇 &amp; 故事开始。</p>':'',ImageTags:{Primary:'p'},BackdropImageTags:['b'],...extra});
  const fx=window.fx={check,sleep,wait,opened:[],played:[],requests:[],schedules:[],user:'one',held:null,heldResolve:null};
  fx.api={serverId:()=>'fixture-server',serverAddress:()=>location.origin,getCurrentUserId:()=>fx.user,
   getUserViews:async()=>{fx.requests.push({user:fx.user,views:true});if(fx.offline)throw Error('offline');return {Items:folders.map(([Name,CollectionType],i)=>({Id:'library'+i,Name,CollectionType,Type:'CollectionFolder'}))};},
   getResumableItems:async(user,q)=>({Items:q.StartIndex?[]:[0,1,2].map(i=>({Id:'episode'+i,Type:'Episode',SeriesId:'resume'+i,SeriesName:titles[i],Name:'第 '+(i+3)+' 话',ParentIndexNumber:1,IndexNumber:i+3,
    UserData:{PlaybackPositionTicks:(642+i*60)*1e7,PlayedPercentage:40+i*10,LastPlayedDate:'2026-12-1'+(7-i)+'T10:00:00Z'}}))}),
   getItems:async(user,q,signal)=>{
    fx.requests.push({user,query:q});
    if(q.Ids)return {Items:q.Ids.split(',').map(id=>work(id,Number(id.replace(/\D/g,''))||0))};
    if(q.Limit===0)return {Items:[],TotalRecordCount:q.IsPlayed?8:12};
    if(q.IsPlayed||q.Filters==='IsResumable'||q.IncludeItemTypes==='Episode'||q.StartIndex)return {Items:[]};
    if(q.IsFavorite)return {Items:[4,5].map(i=>work('favorite'+i,i))};
    if(q.ParentId==='library1'){fx.held=new Promise(resolve=>fx.heldResolve=resolve);return fx.held;}
    if(q.ParentId==='library6')return {Items:Array.from({length:24},(_,i)=>work('long'+i,i,'Movie'))};
    return {Items:[work(q.ParentId+'-new',0,'Movie'),work(q.ParentId+'-old',1,'Movie',{DateCreated:'2026-12-01'})]};
   },
   getImageUrl:(id,o)=>{if(fx.brokenArt&&o.type==='Backdrop')return location.origin+'/missing.png';const n=[...String(id)].reduce((sum,c,i)=>sum+c.charCodeAt(0)*(i+1),0)%40;return location.origin+(o.type==='Backdrop'?'/b/':'/p/')+n+'.svg';}};
  // The client's own settings object in --webengine runs (an isolated profile).
  if(!window.jmpInfo?.settings?.home)window.jmpInfo={...(window.jmpInfo||{}),settings:{...(window.jmpInfo?.settings||{}),home:{}}};
  Object.assign(jmpInfo.settings.home,{summaryEntry:'continue',displayOrder:'recent',libraryLayout:''});
  // The 6.5 s rotation never runs on its own here: rotateOnce drives it.
  const schedule=window.setInterval;
  window.setInterval=(fn,ms,...rest)=>{if(ms===6500){window.rotateOnce=fn;return schedule(()=>{},1e9);}return schedule(fn,ms,...rest);};
  // This fixture verifies the Gallery alone; navigation has its own fixture.
  window.TigerestHomeMotion=null;window.TigerestAnimeIndex=null;window.TigerestAnimeWall=null;
  fx.options={apiProvider:()=>fx.api,router:{showItem:(item,server)=>fx.opened.push({id:item.Id,server}),show:url=>fx.opened.push({url})},openFavorites:()=>fx.opened.push({favorites:true}),
   playback:{play:options=>{fx.played.push(options);return Promise.resolve();}},artBase:embedded?undefined:location.origin+'/art'};
  fx.make=()=>{window.gallery?.destroy();window.gallery=new TigerestHomeGallery(document.getElementById('home'),fx.options);return window.gallery;};
  // Reading the folders ahead has a step of its own; elsewhere it would answer the held requests.
  fx.readAhead=TigerestHomeGallery.prototype.readAhead;TigerestHomeGallery.prototype.readAhead=async()=>{};
  fx.open=async()=>{const g=window.gallery;await g.start({});g.finishEntrance();await wait(()=>g.root.classList.contains('tg-ready')||!g.status.hidden,'home ready');return g;};
  fx.cover=(row,index)=>gallery.rows[row].list.children[index];
  fx.hover=node=>node.dispatchEvent(new PointerEvent('pointerover',{bubbles:true,pointerType:'mouse'}));
  fx.layers=()=>({all:gallery.heroImages.querySelectorAll('.tg-poster-image').length,visible:gallery.heroImages.querySelectorAll('.is-visible:not(.tg-leaving)').length});
  fx.settledArt=async label=>{await wait(()=>{const l=fx.layers();return l.all===1&&l.visible===1&&!gallery.art.fading&&!gallery.art.next;},label);};
 }).toString()+')('+JSON.stringify(embedded)+')');
 const step=async(label,body)=>{const result=await evaluate('(async()=>{const {check,sleep,wait}=fx;'+body+'})()');console.log('passed:',label,result===undefined?'':JSON.stringify(result));return result;};

 await step('structure and entrance',`
  const g=fx.make();
  const enter=g.enter;g.enter=function(generation){enter.call(this,generation);this.animations.forEach(a=>{a.pause();a.currentTime=0;});};
  await g.start({});
  check(getComputedStyle(document.querySelector('.skinHeader')).display==='none'&&getComputedStyle(document.querySelector('.mainDrawer')).display==='none','original chrome hidden on the home');
  check(g.root.dataset.style==='v3'&&!document.querySelector('.tg-home-style-button'),'v3 design, no style switcher');
  const mark=g.bar.querySelector('.tg-home-brand img');
  check(mark?.src.endsWith('/tigerest.png')&&!mark.draggable,'use the untinted brand image');
  await mark.decode();
  check(mark.naturalWidth===512&&mark.naturalHeight===512,'the packaged icon decodes');
  check(!g.root.classList.contains('tg-entered')&&g.animations.length===4,'four parts rise in: '+g.animations.length);
  check([g.hero,g.today,g.nav,g.rail].every(node=>g.animations.some(a=>a.effect.target===node)),'stage, today, folders and rows each animate');
  check(g.animations.every(a=>a.effect.getTiming().duration<=420),'the entrance is short');
  g.animations.forEach(a=>a.finish());
  await wait(()=>g.root.classList.contains('tg-entered'),'entered');g.enter=enter;
  const libraries=[...g.libraryList.children];
  check(libraries.length===8,'seven libraries plus 我的收藏: '+libraries.length);
  const last=libraries.at(-1);
  check(last.dataset.libraryId==='tigerest-favorites'&&last.textContent.includes('我的收藏')&&last.dataset.art==='favorites','the summary entry shows as the 我的收藏 folder');
  for(const [name,art] of [['番剧','anime.png'],['新番','anime.png'],['剧集','series.png'],['电影','movies.png'],['我的媒体库 2','movies.png'],['我的收藏','favorites.png']]){
   const button=libraries.find(node=>node.querySelector('.tg-library-name').textContent===name),file=button?.querySelector('img')?.src.split('/').pop();
   check(file===art,name+' should use '+art+', got '+file);
  }
  check(getComputedStyle(last.querySelector('img')).objectPosition==='92% 50%','the favorites album keeps its bookmark in frame (92% 50%)');
  check(getComputedStyle(libraries[0].querySelector('img')).objectPosition==='73% 50%','the other banners keep their subject at 73%');
  await wait(()=>last.querySelector('img').complete,'banner art');check(last.querySelector('img').naturalWidth>0,'packaged banner art loads in this browser');
  // A phone has no window to switch.
  check(g.tools.matches('.tg-home-nav-heading')&&Boolean(g.tools.querySelector(':scope > .tg-home-window-mode'))===!window.api?.system?.isAndroid,'the window control is a direct child of the shell heading');
  check(rotateOnce&&g.timer,'the rotation is scheduled every 6.5 s');
  check(g.tools.querySelector('[data-tigerest-messages]')&&g.tools.querySelector('[data-tigerest-update]'),'host placeholders for messages and updates');
  check(!g.root.querySelector('[data-go=schedule]:not([hidden])')&&g.today.hidden,'no schedule link or today panel without the poster wall');
  return {libraries:libraries.length};`);

 await step('the two rows and the big picture',`
  const g=gallery;
  await wait(()=>g.rows.keep.cards.length===3&&g.rows.recent.cards.length===2,'rows loaded');
  check(g.rows.keep.label.textContent==='继续观看'&&g.rows.recent.label.textContent==='我的媒体库 1 · 最近入库','row headings: '+g.rows.keep.label.textContent+' / '+g.rows.recent.label.textContent);
  check(g.source==='keep'&&g.index===0&&g.title.textContent===g.rows.keep.cards[0].item.Name,'the big picture starts on what was watched last');
  check(g.kicker.textContent==='上次播放'&&g.counter.textContent==='01 / 03','label and counter: '+g.kicker.textContent+' '+g.counter.textContent);
  check(/^第 1 季 · 第 \\d+ 集/.test(g.subtitle.textContent),'the episode being watched: '+g.subtitle.textContent);
  const initialCard=g.rows.keep.cards[0];
  const episode={...initialCard.resumeItem,Type:'Episode',ParentIndexNumber:0,IndexNumber:3};
  for(const name of ['第 3 话','第03集','Episode 3','EP03']) {
   g.fillHero({...initialCard,resumeItem:{...episode,Name:name}});
   check(g.subtitle.textContent==='特别篇 · 第 3 集','generic episode numbers are not repeated: '+g.subtitle.textContent);
  }
  for(const name of ['第3话 冬日','第 5 话','Episode 3.5']) {
   g.fillHero({...initialCard,resumeItem:{...episode,Name:name}});
   check(g.subtitle.textContent.endsWith('　'+name),'a distinct title survives: '+name);
  }
  // An unidentified episode carries its file name.
  for(const [name,title] of [['灯火之海 (2023) [tmdbid=100001] S00E03 第3集 - 冬日的约定','冬日的约定'],['灯火之海 (2023) [tmdbid=100001] S00E03 第03集',''],
   ['Sea.of.Lamps.S00E03.1080p.WEB-DL.x265-GROUP.mkv',''],['Sea.of.Lamps.S00E03.A.Winter.Promise.1080p.BluRay.mkv','A Winter Promise'],['Sea of Lamps - S00E03 - A Web of Lights [BD 1080p]','A Web of Lights'],
   ['灯火之海 S01E07 另一集','灯火之海 S01E07 另一集'],['冬日的约定 {tmdb-100001}','冬日的约定']]) {
   g.fillHero({...initialCard,resumeItem:{...episode,Name:name}});
   check(g.subtitle.textContent==='特别篇 · 第 3 集'+(title&&'　'+title),'a file name is not a title: '+name+' → '+g.subtitle.textContent);
  }
  g.fillHero({...initialCard,resumeItem:null,latestEpisode:{...episode,Name:'第3集'}});
  check(g.subtitle.textContent.includes('S0:E3')&&!g.subtitle.textContent.includes('第3集'),'recent specials keep their own season: '+g.subtitle.textContent);
  g.fillHero(initialCard);
  check(/^从 \\d+:\\d\\d 继续$/.test(g.primary.textContent)&&g.secondary.textContent==='作品详情'&&!g.secondary.hidden,'resume and details: '+g.primary.textContent);
  check(!g.meter.hidden&&parseFloat(g.meterFill.style.width)>0,'the meter shows how far');
  check(document.querySelectorAll('.tg-cover.is-selected').length===1&&fx.cover('keep',0).classList.contains('is-selected'),'only the chosen cover is marked');
  check(fx.cover('keep',0).querySelector('.tg-resume-progress > i'),'the resume bar on the cover');
  g.primary.click();const play=await wait(()=>fx.played.at(-1),'resume asked');
  check(play&&play.ids[0]===g.rows.keep.cards[0].resumeItem.Id&&play.serverId==='fixture-server'&&play.startPositionTicks===g.rows.keep.cards[0].resumeItem.UserData.PlaybackPositionTicks&&play.fullscreen===true,'resume plays the episode from where it stopped');
  g.secondary.click();check(fx.opened.at(-1).id===g.rows.keep.cards[0].item.Id,'作品详情 opens the work');
  await fx.settledArt('first artwork');
  check(g.heroImages.querySelector('.is-visible').src.includes('/b/'),'the backdrop is the big picture');
  // A cover of the lower row: the words change at once, the picture after it rests.
  const before=g.heroImages.querySelector('.is-visible');
  fx.hover(fx.cover('recent',1));
  check(g.source==='recent'&&g.index===1&&g.title.textContent===g.rows.recent.cards[1].item.Name,'hover changes the words at once');
  check(g.root.dataset.source==='recent'&&document.querySelectorAll('.tg-cover.is-selected').length===1&&fx.cover('recent',1).classList.contains('is-selected'),'the mark moves rows');
  check(g.libraryList.querySelector('.is-selected')?.dataset.libraryId===g.rows.recent.library.Id,'the folder of the lower row is marked');
  check(g.primary.textContent==='作品详情'&&g.tertiary.textContent==='进入媒体库'&&!g.tertiary.hidden,'a library work: details and enter the library');
  check(fx.layers().all===1&&before.isConnected,'no picture is fetched before the selection rests');
  await wait(()=>fx.layers().all===2,'the picture loads once the selection rested 120 ms');
  await fx.settledArt('second artwork');
  check(!before.isConnected,'the previous picture leaves after the fade');
  g.hero.click();check(fx.opened.at(-1).id===g.rows.recent.cards[1].item.Id,'the picture opens the work');
  fx.cover('recent',0).click();check(fx.opened.at(-1).id===g.rows.recent.cards[0].item.Id,'a mouse click on a cover opens it at once');
  g.tertiary.click();check(fx.opened.at(-1).id===g.rows.recent.library.Id,'进入媒体库 opens the library');
  g.select(0,false,0,'recent');
  check(g.overview.textContent==='这是作品简介。 人物相遇 & 故事开始。'&&!g.overview.querySelector('*')&&!g.overview.hidden,'the synopsis is plain text');
  g.select(1,false,0,'recent');check(g.overview.hidden,'no empty synopsis block');`);

 await step('媒体库 lists every library, also those the home leaves out',`
  const g=gallery,link=g.root.querySelector('.tg-home-links [data-go=library]'),menu=g.root.querySelector('.tg-bar-menu'),names=()=>[...menu.querySelectorAll('button')].map(n=>n.textContent);
  g.stop();const candidates=TigerestHomeData.prototype.candidates;
  TigerestHomeData.prototype.candidates=async function(...given){return (await candidates.apply(this,given)).filter(row=>!['library5','library6'].includes(row.Id));};
  try{await fx.open();}finally{TigerestHomeData.prototype.candidates=candidates;}
  const opened=fx.opened.length;link.click();
  check(!menu.hidden&&names().join()==='我的媒体库 1,我的媒体库 2,我的媒体库 3,番剧,新番,剧集,电影'&&fx.opened.length===opened,'all of them under the link: '+names());
  const a=link.getBoundingClientRect(),b=menu.getBoundingClientRect();check(Math.abs(b.left-a.left)<=30&&b.top>=a.bottom-6&&b.top<a.bottom+40,'right under it');
  link.click();check(menu.hidden,'pressed again it closes');
  link.click();[...menu.querySelectorAll('button')].at(-1).click();check(menu.hidden&&fx.opened.length===opened+1&&fx.opened.at(-1).id==='library6','one the home leaves out opens');
  link.click();g.stop();check(menu.hidden&&!menu.childElementCount,'no names stay when the home is left');
  await fx.open();g.root.querySelector('.tg-home-tabs [data-go=library]').click();check(menu.hidden&&fx.opened.length===opened+2,'the phone tab goes straight to one');`);

 await step('folders feed the lower row',`
  const g=gallery,folder=id=>g.libraryList.querySelector('[data-library-id="'+id+'"]');
  folder('library2').click();check(fx.opened.at(-1).id==='library2','a click enters the library');
  folder('tigerest-favorites').click();check(fx.opened.at(-1).favorites,'我的收藏 opens the favorites');
  fx.hover(folder('library1'));await wait(()=>fx.heldResolve,'slow folder asked');
  fx.hover(folder('library2'));await sleep(150);
  await wait(()=>g.rows.recent.library?.Id==='library2'&&g.rows.recent.cards.length,'second folder shown');
  check(g.rows.recent.label.textContent==='我的媒体库 3 · 最近入库','the row is named by its folder');
  check(g.source==='recent'&&g.title.textContent===g.rows.recent.cards[0].item.Name,'the big picture follows the folder');
  fx.heldResolve({Items:[{Id:'stale',Type:'Movie',Name:'过期作品',DateCreated:'2026-12-10'}]});await sleep(60);
  check(!document.querySelector('[data-item-id="stale"]'),'a slow earlier folder cannot overwrite the chosen one');
  fx.hover(folder('tigerest-favorites'));await wait(()=>g.rows.recent.library?.kind==='favorites'&&g.rows.recent.cards.length===2,'favorites in the lower row');
  check(g.rows.recent.label.textContent==='我的收藏'&&g.rows.recent.moreText.textContent==='查看收藏','favorites heading');`);

 // Each frame while a row turns: never empty, never a poster that is not drawn yet.
 await step('a row turns without a flash',`
  const g=gallery,row=g.rows.recent,get=fx.api.getItems,ids=()=>[...row.list.children].map(node=>node.dataset.itemId).join();
  const watch=async(turn,until,label)=>{
   const seen=[],height=row.node.offsetHeight;let on=true;
   const look=()=>{if(!on)return;const images=[...row.list.querySelectorAll('img')].slice(0,2);
    seen.push({count:row.list.children.length,drawn:images.every(image=>image.complete&&image.naturalWidth>0),height:row.node.offsetHeight,dim:Number(getComputedStyle(row.list).opacity),status:!g.status.hidden});requestAnimationFrame(look);};
   requestAnimationFrame(look);turn();await wait(until,label);await sleep(80);
   // A slow device draws fewer frames in that time.
   for(let i=0;i<50&&seen.length<3;i++)await sleep(20);on=false;
   check(seen.length>2&&seen.every(f=>f.count>0&&f.drawn&&f.height===height&&!f.status),label+': '+JSON.stringify(seen.filter(f=>!f.count||!f.drawn||f.height!==height||f.status).slice(0,3)));
   return seen;
  };
  g.forget();await g.preview('library2');
  // Not known yet: the old works stay, dimmed and out of reach, until the new ones are there.
  let release;fx.api.getItems=async(user,q,signal)=>{if(q.ParentId==='library3')await new Promise(r=>release=r);return get(user,q,signal);};
  try{
   const first=watch(()=>g.preview('library3'),()=>ids().includes('library3-new'),'first look');
   await wait(()=>release,'folder asked');await sleep(200);
   check(ids().includes('library2-new')&&row.list.inert&&!row.cards.length&&g.markCovers()===undefined&&!row.list.querySelector('.is-selected'),'the old works wait, not usable');
   const count=fx.opened.length;row.list.children[0].click();g.hero.click();check(fx.opened.length===count,'neither they nor the picture open anything');
   release();const frames=await first;check(frames.some(f=>f.dim<1)&&!row.list.inert,'dimmed while waiting, usable again after');
  }finally{fx.api.getItems=get;}
  // Known: at once, without asking, and with the very same covers.
  const asked=fx.requests.length,cover=row.list.children[0];
  await watch(()=>g.preview('library2'),()=>ids().includes('library2-new'),'back to a known folder');
  await watch(()=>g.preview('library3'),()=>ids().includes('library3-new'),'and again');
  check(row.list.children[0]===cover&&!fx.requests.slice(asked).some(r=>r.query?.ParentId?.startsWith('library')),'kept covers, nothing read twice within a minute');
  check(g.source==='recent'&&g.title.textContent===row.cards[0].item.Name,'the big picture follows');
  // Turning back at once: the folder passed over does not come in later.
  g.preview('library2');g.preview('library3');await sleep(300);
  check(row.library.Id==='library3'&&ids().includes('library3-new')&&!row.turning,'the last choice stays');
  // From one not known yet back to a known one: that row is bright and works, and the late answer changes nothing.
  release=null;g.cache.delete('recent library4');fx.api.getItems=async(user,q,signal)=>{if(q.ParentId==='library4')await new Promise(r=>release=r);return get(user,q,signal);};
  try{
   g.preview('library4');await wait(()=>release,'a folder that does not answer');check(row.list.inert,'the old row waits');
   await g.preview('library3');
   const usable=()=>!row.list.inert&&!row.node.classList.contains('is-loading')&&!row.loading;
   check(ids().includes('library3-new')&&usable(),'back on a known folder the row works again');
   const count=fx.opened.length;row.list.children[0].click();check(fx.opened.length===count+1,'and its covers open');
   await wait(()=>Number(getComputedStyle(row.list).opacity)===1,'bright again');
   release();await sleep(60);check(ids().includes('library3-new')&&usable()&&g.status.hidden,'the late answer changes nothing');
  }finally{fx.api.getItems=get;}
  // A look at another folder taken back at once: what was being counted for the row on show goes on.
  const counts=[],held=[];for(const card of row.cards)card.item.Type='Series';
  fx.api.getItems=async(user,q,signal)=>{if(q.Limit===0){counts.push(q.ParentId);await new Promise((r,no)=>{held.push(r);signal?.addEventListener('abort',()=>no(new DOMException('','AbortError')));});}return get(user,q,signal);};
  try{
   for(const card of row.cards)delete card.watchState;
   g.preview('library2');g.preview('library3');await wait(()=>counts.length,'counted again');
   check(counts.every(id=>id.startsWith('library3'))&&!row.turning,'for the folder that stays: '+counts);
   for(const until=Date.now()+3000;Date.now()<until&&!row.cards.every(card=>card.watchState);){held.splice(0).forEach(r=>r());await sleep(20);}
   check(row.cards.every(card=>card.watchState?.total===12)&&row.list.querySelector('.tg-watch-badge'),'and shown');
  }finally{fx.api.getItems=get;for(const card of row.cards)card.item.Type='Movie';}
  // A folder without works, known already: the big picture goes to the upper row, as at the first look.
  fx.api.getItems=async(user,q,signal)=>q.ParentId==='library5'?{Items:[]}:get(user,q,signal);
  try{
   for(const look of ['first','second']){
    await g.preview('library3');check(g.source==='recent','a folder with works');
    await g.preview('library5');check(!row.cards.length&&!row.empty.hidden&&g.source==='keep'&&g.cards.length===3&&g.title.textContent===g.rows.keep.cards[0].item.Name,look+' look at an empty folder: '+g.source);
   }
   // It has works by now, and nothing else is on show: they get the big picture.
   const kept=g.rows.keep.cards;g.rows.keep.cards=[];
   try{
    g.cache.get('recent library5').at=0;await g.preview('library3');fx.api.getItems=get;
    await g.preview('library5');await wait(()=>row.cards.length&&g.source==='recent'&&g.cards.length,'the works that came since');
    check(g.status.hidden&&g.title.textContent===row.cards[0].item.Name,'shown above too: '+g.title.textContent);
   }finally{g.rows.keep.cards=kept;}
  }finally{fx.api.getItems=get;}
  // What came for a folder known already waits for the finger on the page.
  await g.preview('library3');g.cache.get('recent library2').at=0;g.touching=true;
  await g.preview('library2');await wait(()=>g.cache.get('recent library2').at,'read again');await sleep(250);
  const fresh=g.cache.get('recent library2').cards;check(row.cards!==fresh,'not under a finger');
  g.touching=false;await wait(()=>row.cards===fresh&&g.cards===fresh,'taken once it is gone');
  g.cache.get('recent library2').at=0;await g.preview('library3');g.touching=true;await g.preview('library2');
  await wait(()=>g.cache.get('recent library2').at,'read again');await g.preview('library3');g.touching=false;await sleep(250);
  check(row.library.Id==='library3'&&g.cards===row.cards,'and not at all when another folder was chosen');
  // Read again, but another folder is looked at before that was shown, and at once this one again: it is shown now, without
  // asking a second time, with the same covers and the same work on show. Once it waits for a poster, once for the finger.
  const decode=HTMLImageElement.prototype.decode,again=()=>fx.requests.filter(r=>r.query?.ParentId==='library2'&&r.query.Limit!==0).length;let came='';
  fx.api.getItems=async(user,q,signal)=>{const page=await get(user,q,signal);return q.ParentId==='library2'&&page.Items.length?{Items:[work(came),...page.Items]}:page;};
  const work=id=>({Id:id,Name:id,Type:'Movie',DateCreated:'2026-12-22',ImageTags:{Primary:'p'},BackdropImageTags:['b']});
  try{
   for(const by of ['poster','finger']){
    came='library2-'+by;await g.preview('library3');g.cache.get('recent library2').at=0;g.touching=by==='finger';
    if(by==='poster')HTMLImageElement.prototype.decode=function(){return this.closest('[data-item-id="'+came+'"]')?new Promise(()=>{}):decode.call(this);};
    await g.preview('library2');await wait(()=>g.cache.get('recent library2').at,'read again');
    const shown='library2-new';g.select(row.cards.findIndex(card=>card.item.Id===shown),false,0,'recent');
    const cover=row.list.querySelector('[data-item-id="'+shown+'"]'),asked=again();
    check(!ids().includes(came)&&g.source==='recent','not shown yet, waiting for the '+by);
    await watch(()=>{g.preview('library3');g.preview('library2');check(!row.turning,'back before the row turned');g.touching=false;},()=>ids().includes(came),'shown after all, held back by the '+by);
    const at=row.cards.findIndex(card=>card.item.Id===shown);
    check(row.library.Id==='library2'&&row.cards===g.cache.get('recent library2').cards&&g.cards===row.cards&&g.index===at&&at>0&&row.list.children[at]===cover&&cover.classList.contains('is-selected'),'the work on show stays, with its cover: '+g.index);
    check(again()===asked,'and nothing is read a second time: '+(again()-asked));
   }
   // Not under a finger that came back with it.
   came='library2-later';await g.preview('library3');g.cache.get('recent library2').at=0;g.touching=true;await g.preview('library2');await wait(()=>g.cache.get('recent library2').at,'read again');
   g.preview('library3');g.preview('library2');await sleep(350);check(!ids().includes(came),'nothing moves under the finger');
   row.list.classList.add('tigerest-shelf-dragging');g.touching=false;await sleep(350);check(!ids().includes(came),'nor under a dragged card');
   row.list.classList.remove('tigerest-shelf-dragging');await wait(()=>ids().includes(came),'but as soon as it is gone');
  }finally{HTMLImageElement.prototype.decode=decode;fx.api.getItems=get;g.touching=false;row.list.classList.remove('tigerest-shelf-dragging');}
  await g.preview('library3');g.cache.delete('recent library2');await g.preview('library2');await g.preview('library3');
  // Two folders not known yet, one right after the other: the wait is told.
  for(const id of ['library4','library5'])g.cache.delete('recent '+id);
  let answer=[];fx.api.getItems=async(user,q,signal)=>{if(/^library[45]$/.test(q.ParentId))await new Promise(r=>answer.push(r));return get(user,q,signal);};
  try{
   g.preview('library4');await sleep(60);const second=g.preview('library5');await wait(()=>!g.status.hidden,'told');
   check(g.message.textContent==='正在载入作品…','what is waited for: '+g.message.textContent);
   for(const until=Date.now()+3000;Date.now()<until&&!(g.source==='recent'&&g.cards.length);){answer.splice(0).forEach(r=>r());await sleep(20);}
   await second;check(g.status.hidden&&row.library.Id==='library5','and gone with the works');
  }finally{fx.api.getItems=get;}
  // The upper row is read again while a folder not known yet is on its way: the big picture waits for the folder chosen.
  const keep=g.rows.keep,keepKey='keep '+keep.library.Id;
  fx.api.getItems=async(user,q,signal)=>{if(q.ParentId==='library4')await new Promise(r=>release=r);return q.ParentId==='library5'?{Items:[]}:get(user,q,signal);};
  try{
   for(const empty of [false,true]){
    await g.preview('library3');
    if(empty){g.cache.delete('recent library5');keep.cards=[];await g.preview('library5');check(!g.cards.length&&!g.status.hidden,'neither row has works');}
    release=null;g.cache.delete('recent library4');const look=g.preview('library4');await wait(()=>release,'a folder on its way');
    g.cache.set(keepKey,{cards:keep.cards,at:0});g.loadRow('keep',keep.library);
    await wait(()=>g.cache.get(keepKey).at&&keep.cards.length&&keep.cards===g.cache.get(keepKey).cards,'the upper row read again');await sleep(60);
    check(!g.cards.length,'it leaves the big picture to that folder'+(empty?', also where nothing was on show':'')+': '+g.source);
    release();await look;check(g.source==='recent'&&row.library.Id==='library4'&&g.title.textContent===row.cards[0].item.Name,'which gets it: '+g.source);
   }
   // The work on show is gone from the upper row by then: the first one stands in until the folder is there.
   const resumed=fx.api.getResumableItems;let reread;await g.preview('library3');
   fx.api.getResumableItems=async(...args)=>{await new Promise(r=>reread=r);const page=await resumed(...args);return {...page,Items:page.Items.slice(0,2)};};
   try{
    g.cache.set(keepKey,{cards:keep.cards,at:0});await g.loadRow('keep',keep.library);await wait(()=>reread,'the upper row being read again');
    g.select(2,false,0,'keep');const gone=g.cards[2].item.Id;
    release=null;g.cache.delete('recent library4');const look=g.preview('library4');await wait(()=>release,'a folder on its way');
    for(const until=Date.now()+3000;Date.now()<until&&keep.cards.length!==2;){reread();await sleep(20);}
    check(g.source==='keep'&&g.index===0&&g.cards.length===2&&!g.cards.some(card=>card.item.Id===gone),'the first work stands in: '+g.source+' '+g.index);
    release();await look;check(g.source==='recent'&&row.library.Id==='library4'&&g.title.textContent===row.cards[0].item.Name,'the folder chosen still gets the big picture: '+g.source);
   }finally{fx.api.getResumableItems=resumed;g.cache.delete(keepKey);await g.loadRow('keep',keep.library);}
  }finally{fx.api.getItems=get;}
  await g.preview('library3');
  // Older than a minute: shown at once, read again behind it, and only what differs changes.
  for(const shelf of g.cache.values())shelf.at-=120000;
  fx.api.getItems=async(user,q,signal)=>{const page=await get(user,q,signal);
   if(q.ParentId==='library2'&&page.Items.length)return {Items:[{Id:'library2-extra',Name:'刚入库',Type:'Movie',DateCreated:'2026-12-22',ImageTags:{Primary:'p'},BackdropImageTags:['b']},...page.Items]};return page;};
  try{
   const kept=g.cache.get('recent library2').nodes[0];
   await watch(()=>g.preview('library2'),()=>ids().includes('library2-new'),'an older one at once');
   await wait(()=>ids().startsWith('library2-extra'),'and what is new behind it');
   check(row.list.children[1]===kept&&kept.dataset.index==='1'&&kept.classList.contains('is-selected')&&g.index===1&&g.title.textContent===row.cards[1].item.Name,'the same covers, and the work on show stays on show');
  }finally{fx.api.getItems=get;}
  // Read ahead: each other folder once, one at a time, before anyone looks. Fingers ask for nothing ahead.
  if(!matchMedia('(hover: hover)').matches){
   g.forget();await g.preview('library2');const reads=fx.requests.length,known=[...g.cache.keys()].join();await fx.readAhead.call(g,g.generation);
   check(fx.requests.length===reads&&[...g.cache.keys()].join()===known,'nothing is read ahead without a mouse');await g.preview('tigerest-favorites');return {touch:true};
  }
  g.forget();await g.preview('library2');fx.heldResolve=null;fx.requests.length=0;
  const ahead=fx.readAhead.call(g,g.generation);
  await wait(()=>fx.heldResolve,'the held folder is read ahead');
  const turn=g.preview('library1');await sleep(30);
  check(fx.requests.filter(r=>r.query?.ParentId==='library1'&&!r.query.IsPlayed&&!r.query.Filters&&r.query.Limit!==0).length===1,'a look at it joins that request');
  fx.heldResolve({Items:[{Id:'ahead',Type:'Movie',Name:'预读的作品',DateCreated:'2026-12-10'}]});await turn;await ahead;
  check(ids()==='ahead'&&g.libraries.every(library=>g.cache.has('recent '+library.Id)),'and all are known');
  const reads=fx.requests.length;await fx.readAhead.call(g,g.generation);check(fx.requests.length===reads,'not again right after');
  await watch(()=>g.preview('library4'),()=>ids().includes('library4-new'),'a folder never looked at');
  check(!fx.requests.slice(reads).some(r=>r.query?.ParentId==='library4'),'without a request');
  // Everything is old after a while elsewhere. A folder is looked at while it is read ahead, left and looked at again at
  // once: what came ahead is shown, with the covers that were there, although the row's own reading was broken off.
  await g.preview('library2');await g.preview('library3');for(const shelf of g.cache.values())shelf.read=Date.now();
  const before=g.cache.get('recent library2'),known=before.nodes[0],load=g.data.load,answers=[];came='came-ahead';before.at=before.read=0;
  g.data.load=(library,...rest)=>library.Id==='library2'?new Promise(r=>answers.push(()=>r(load.call(g.data,library,...rest)))):load.call(g.data,library,...rest);
  fx.api.getItems=async(user,q,signal)=>{const page=await get(user,q,signal);
   return q.ParentId==='library2'&&page.Items.length?{Items:[{Id:came,Name:'刚入库',Type:'Movie',DateCreated:'2026-12-22',ImageTags:{Primary:'p'},BackdropImageTags:['b']},...page.Items]}:page;};
  try{
   const reading=fx.readAhead.call(g,g.generation);await wait(()=>answers.length===1,'being read ahead');
   await g.preview('library2');check(row.list.children[0]===known,'the old works at once');await wait(()=>answers.length===2,'and read again');
   answers[0]();await reading;check(row.cards===before.cards&&g.cache.get('recent library2')!==before,'the reading ahead does not touch the row');
   g.preview('library3');g.preview('library2');await wait(()=>ids().startsWith('came-ahead'),'what came ahead');
   check(answers.length===2&&row.list.children[1]===known&&g.title.textContent===row.cards[1].item.Name,'the same covers, the work on show stays on show, and no third reading: '+answers.length);
   // The same while the row still waits for the posters of the works it knew.
   await g.preview('library3');const old=g.cache.get('recent library2');old.at=old.read=answers.length=0;came='came-later';
   const next=fx.readAhead.call(g,g.generation);await wait(()=>answers.length===1,'being read ahead again');
   const held=[];HTMLImageElement.prototype.decode=function(){return known.contains(this)?new Promise(r=>held.push(r)):decode.call(this);};
   const look=g.preview('library2');answers[0]();await wait(()=>g.cache.get('recent library2')!==old,'it came');check(row.turning,'before the row turned');
   await look;await wait(()=>ids().startsWith('came-later'),'what came meanwhile');held.forEach(r=>r());await next;check(answers.length===1,'read once: '+answers.length);
  }finally{HTMLImageElement.prototype.decode=decode;fx.api.getItems=get;g.data.load=load;g.cache.delete('recent library2');}
  await g.preview('tigerest-favorites');`);

 // Coming back, a folder seen before may be looked at before the first row has answered.
 await step('back on the home a known folder works at once',`
  const g=gallery,row=g.rows.recent,get=fx.api.getItems;
  await g.preview('library2');
  row.cards[0].resumeItem={Id:'half',Name:'第 5 集',UserData:{PlaybackPositionTicks:75e8,PlayedPercentage:50}};
  g.select(0,false,0,'recent');check(/继续$/.test(g.primary.textContent),'half watched: '+g.primary.textContent);
  g.stop();
  const held={};fx.api.getItems=async(user,q,signal)=>{if(/^library[02]$/.test(q.ParentId)&&q.Limit!==0)await new Promise(r=>held[q.ParentId]=r);return get(user,q,signal);};
  try{
   const start=g.start({});g.finishEntrance();await wait(()=>held.library0&&g.libraryList.children.length,'the first row is asked for');
   check(row.list.inert,'and waits');
   await g.preview('library2');
   check(row.library.Id==='library2'&&row.cards.length===2&&!row.list.inert&&!row.node.classList.contains('is-loading'),'the known folder is there and works');
   check(g.source==='recent'&&g.primary.textContent==='作品详情'&&!row.list.querySelector('.tg-resume-progress'),'where to go on is not told from before: '+g.primary.textContent);
   for(const until=Date.now()+3000;Date.now()<until&&!g.cache.get('recent library2').at;){for(const id of Object.keys(held)){held[id]();delete held[id];}await sleep(20);}
   await start;check(row.library.Id==='library2'&&!row.list.inert&&g.source==='recent','the late first row changes nothing');
  }finally{fx.api.getItems=get;}
  g.stop();await fx.open();await g.preview('tigerest-favorites');`);

 await step('the summary row switches',`
  const g=gallery,row=g.rows.keep;
  row.switch.click();check(!row.menu.hidden&&row.switch.getAttribute('aria-expanded')==='true','the heading opens its menu');
  check(row.menu.querySelector('[data-summary=continue]').getAttribute('aria-checked')==='true','继续观看 is ticked');
  check(g.paused(),'an open menu pauses the rotation');
  row.menu.querySelector('[data-summary=favorites]').click();
  check(row.menu.hidden&&jmpInfo.settings.home.summaryEntry==='favorites','the choice is saved as home.summaryEntry');
  await wait(()=>row.label.textContent==='我的收藏'&&row.cards.length===2&&!row.loading,'favorites row');
  check(!row.more.hidden&&row.moreText.textContent==='查看收藏','查看收藏 beside the favorites row');
  row.switch.click();row.menu.querySelector('[data-summary=continue]').click();
  await wait(()=>row.label.textContent==='继续观看'&&row.cards.length===3&&!row.loading,'back to continue');
  // On Android the app's answer to the first choice can come after the second one was made.
  await wait(()=>jmpInfo.settings.home.summaryEntry==='continue','the choice back is saved');check(row.more.hidden,'continue has no page of its own');
  // Both are known by now. Chosen back before the row turned: the last choice counts.
  g.useSummary('favorites');check(row.turning&&row.label.textContent==='继续观看','on its way');g.useSummary('continue');await sleep(350);
  check(row.label.textContent==='继续观看'&&row.cards.length===3&&!row.turning,'the last choice: '+row.label.textContent);
  await wait(()=>jmpInfo.settings.home.summaryEntry==='continue','and is the one saved');
  row.switch.click();g.root.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
  check(row.menu.hidden,'Escape closes the menu');`);

 await step('arrows, keys and the wheel move a row',`
  const g=gallery,row=g.rows.recent;
  fx.hover(g.libraryList.querySelector('[data-library-id="library6"]'));
  await wait(()=>row.library?.Id==='library6'&&row.list.children.length===24,'long row');
  await sleep(50);g.syncRow(row);
  check(row.prev.disabled&&!row.next.disabled,'only the forward arrow at the start');
  const arrow=row.next.getBoundingClientRect(),poster=row.list.firstElementChild.querySelector('.tg-cover-poster').getBoundingClientRect();
  check(arrow.width>=44&&arrow.height>=44,'arrows are at least 44 px');
  check(Math.abs((arrow.top+arrow.bottom)/2-(poster.top+poster.bottom)/2)<2,'arrows sit at the middle of the posters');
  const scroller=g.host.scrollTop;
  row.next.click();await wait(()=>row.list.scrollLeft>100,'the arrow pages forward');
  check(g.host.scrollTop===scroller,'a row moves sideways only');
  await wait(()=>!row.prev.disabled,'the back arrow appears');
  row.list.scrollLeft=row.list.scrollWidth;await wait(()=>row.next.disabled,'the forward arrow goes at the end');
  row.list.scrollLeft=0;await sleep(30);
  row.list.dispatchEvent(new WheelEvent('wheel',{deltaY:300,shiftKey:true,bubbles:true,cancelable:true}));
  check(row.list.scrollLeft>0,'Shift+wheel turns the row');
  const vertical=new WheelEvent('wheel',{deltaY:300,bubbles:true,cancelable:true});row.list.dispatchEvent(vertical);
  check(!vertical.defaultPrevented,'a plain wheel stays the page’s');
  row.list.scrollLeft=0;row.list.firstElementChild.focus({preventScroll:true});
  row.list.firstElementChild.dispatchEvent(new KeyboardEvent('keydown',{key:'End',bubbles:true}));
  check(document.activeElement===row.list.lastElementChild&&row.list.scrollLeft>0,'End reaches the last cover');
  await wait(()=>g.index===23&&g.source==='recent','the focused cover is chosen after it rests');
  check(g.paused(),'keyboard focus pauses the rotation');
  document.activeElement.blur();`);

 await step('crossfade under fast changes',`
  const g=gallery;
  g.select(0,false,0,'recent');await fx.settledArt('start');
  let peak=0,sampling=true;(function sample(){peak=Math.max(peak,fx.layers().visible);if(sampling)requestAnimationFrame(sample);})();
  for(let i=1;i<16;i++){fx.hover(fx.cover('recent',i));await sleep(i%4?15:140);}
  const final=g.data.artwork(g.rows.recent.cards[15].item,'hero');
  await wait(()=>[...g.heroImages.querySelectorAll('.is-visible')].some(node=>node.src===final),'the picture is the last cover’s');
  await fx.settledArt('sweep');sampling=false;
  check(peak<=2,'never more than two pictures on show: '+peak);
  const shown=g.heroImages.querySelector('.is-visible').src;
  check(shown===final,'and stays it');
  // decode() resolving late for an older choice: only the current choice commits.
  const decode=HTMLImageElement.prototype.decode;let slow=true;
  HTMLImageElement.prototype.decode=function(){const run=decode.call(this);return slow?run.then(()=>sleep(250)):run;};
  try{
   g.select(2,false,0,'recent');await sleep(60);slow=false;g.select(3,false,0,'recent');
   const newer=g.data.artwork(g.rows.recent.cards[3].item,'hero');
   await wait(()=>[...g.heroImages.querySelectorAll('.is-visible')].some(node=>node.src===newer),'the newer picture');
   await fx.settledArt('decode race');await sleep(300);
   check(g.heroImages.querySelector('.is-visible').src===g.data.artwork(g.rows.recent.cards[3].item,'hero')&&fx.layers().all===1,'a picture decoded after a newer choice never shows');
  }finally{HTMLImageElement.prototype.decode=decode;}
  // Timing of one fade, measured on its animation.
  g.select(4,false,0,'recent');const node=await wait(()=>g.heroImages.querySelector('.tg-poster-image:not(.tg-pending):last-child'),'fading layer');
  const timing=node.getAnimations()[0]?.effect.getTiming();
  check(timing&&timing.duration===320&&/^cubic-bezier\\(0?\\.2, ?0?\\.8, ?0?\\.2, ?1\\)$/.test(timing.easing),'a 320 ms fade: '+JSON.stringify(timing));
  const frames=node.getAnimations()[0].effect.getKeyframes();
  check(frames[0].opacity==0&&/translate3d\\(12px/.test(frames[0].transform)&&frames.at(-1).transform==='none','it moves the last 12 px as it fades in');
  await fx.settledArt('timing');
  return {peak,fade:timing.duration};`);

 await step('a decoded picture waiting behind a fade cannot overtake a newer hover',`
  const g=gallery,row=g.rows.recent;
  g.select(8,false,0,'recent');
  const fade=await wait(()=>g.art.fading?.getAnimations()[0],'first fade');
  fade.pause();
  g.select(9,false,0,'recent');
  const queued=await wait(()=>g.art.next?.tgReady&&g.art.next,'decoded but still queued');
  fx.hover(fx.cover('recent',10));
  check(g.index===10,'the next hover changes selection immediately');
  fade.finish();await fade.finished;
  check(!queued.isConnected,'the stale picture must be discarded before the hover delay elapses');
  await wait(()=>g.heroImages.querySelector('.is-visible:last-child')?.src===g.data.artwork(row.cards[10].item,'hero'),'latest hover');
  await fx.settledArt('latest hover completed');
  check(fx.layers().all===1,'the latest picture is the only remaining layer');`);

 await step('slow and broken pictures',`
  const g=gallery;
  const create=document.createElement.bind(document);
  document.createElement=function(tag,...rest){const node=create(tag,...rest);if(tag==='img')Object.defineProperty(node,'src',{set(){},get(){return '';},configurable:true});return node;};
  let gone;
  try{
   const old=g.heroImages.querySelector('.is-visible');g.select(5,false,0,'recent');
   const asked=performance.now();check(g.title.textContent===g.rows.recent.cards[5].item.Name,'the words do not wait for a slow picture');
   // On a busy machine the 200 ms can end after the 450.
   await sleep(200);check(performance.now()-asked>430||old.isConnected&&!old.classList.contains('tg-leaving'),'the previous picture stays while the new one may still come');
   await wait(()=>old.classList.contains('tg-leaving')||!old.isConnected,'after 450 ms the previous work’s picture fades out');
   await wait(()=>!old.isConnected,'old picture removed');gone=true;
  }finally{document.createElement=create;}
  fx.brokenArt=true;g.select(6,false,0,'recent');await sleep(30);g.select(7,false,0,'recent');
  await wait(()=>!g.heroImages.querySelector('.tg-pending')&&!g.heroImages.querySelector('.is-visible:not(.tg-leaving)'),'broken picture');
  fx.brokenArt=false;check(!g.heroImages.querySelector('img:not(.tg-leaving)'),'a broken picture leaves the panel’s own colour');
  g.select(8,false,0,'recent');await fx.settledArt('recovered');
  return {gone};`);

 await step('touch: first tap chooses, second opens',`
  const g=gallery,tap=node=>{node.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,pointerType:'touch',isPrimary:true}));window.dispatchEvent(new PointerEvent('pointerup',{pointerType:'touch',isPrimary:true}));node.click();};
  const count=fx.opened.length,cover=fx.cover('keep',2);
  tap(cover);check(fx.opened.length===count&&g.source==='keep'&&g.index===2,'the first touch chooses the cover');
  tap(cover);check(fx.opened.length===count+1&&fx.opened.at(-1).id===g.rows.keep.cards[2].item.Id,'the second touch opens it');
  const folder=g.libraryList.querySelector('[data-library-id="library3"]');
  tap(folder);check(fx.opened.length===count+1,'the first touch on a folder does not route');
  await wait(()=>g.rows.recent.library?.Id==='library3'&&g.source==='recent','the folder previews');
  tap(folder);check(fx.opened.at(-1).id==='library3','the second touch enters it');
  const index=g.index,box=g.hero.getBoundingClientRect(),y=box.top+box.height/2;
  g.hero.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,pointerType:'touch',isPrimary:true,pointerId:7,clientX:box.left+300,clientY:y}));
  window.dispatchEvent(new PointerEvent('pointerup',{pointerType:'touch',isPrimary:true,pointerId:7,clientX:box.left+160,clientY:y+6}));
  check(g.index===(index+1)%g.cards.length,'a swipe on the picture moves to the next work');
  const opened=fx.opened.length;g.hero.click();check(fx.opened.length===opened,'the swipe’s own click does not open the work');`);

 const drag=await step('banners: right click, preview and save',`
  const g=gallery,folder=()=>gallery.libraryList.querySelector('[data-library-id="library3"]');
  folder().dispatchEvent(new MouseEvent('contextmenu',{bubbles:true,cancelable:true,clientX:20,clientY:20}));
  const dialog=await wait(()=>g.root.querySelector('.tg-banner-editor[open]'),'editor opens on right click');
  check(dialog.textContent.includes('更换「番剧」横幅')&&g.paused(),'the editor names the folder and pauses the rotation');
  check(dialog.querySelector('[data-save]').disabled&&dialog.querySelector('[data-restore]').disabled,'nothing to save or reset yet: '+JSON.stringify([dialog.querySelector('[data-save]').disabled,dialog.querySelector('[data-restore]').disabled,dialog.querySelector('.tg-dialog-tip').textContent]));
  const canvas=Object.assign(document.createElement('canvas'),{width:1200,height:300}),context=canvas.getContext('2d');
  context.fillStyle='#2a6';context.fillRect(0,0,1200,300);context.fillStyle='#fd4';context.fillRect(900,60,200,180);
  const file=new File([await new Promise(r=>canvas.toBlob(r,'image/png'))],'私人照片.png',{type:'image/png'});
  const transfer=new DataTransfer();transfer.items.add(file);
  const input=dialog.querySelector('input[type=file]');input.files=transfer.files;input.dispatchEvent(new Event('change'));
  await wait(()=>dialog.querySelector('.tg-banner-art img').src.startsWith('blob:')&&!dialog.querySelector('[data-save]').disabled,'chosen picture previews');
  await wait(()=>!dialog.querySelector('.tg-banner-framing').hidden,'a wide picture can be framed');
  const slider=dialog.querySelector('#tg-banner-focus');slider.value='80';slider.dispatchEvent(new Event('input'));
  const preview=dialog.querySelector('.tg-banner-art img');
  check(preview.complete&&preview.currentSrc===preview.src&&slider.value==='80'&&preview.style.objectPosition==='80% 50%',
   'the slider frames the decoded preview: '+JSON.stringify([preview.naturalWidth,preview.naturalHeight,preview.complete,slider.value,preview.style.objectPosition]));
  // Hold a competing transaction until the pointer has moved. A late edit
  // must not change the in-memory copy of the picture already being saved.
  const db=await new Promise((resolve,reject)=>{
   const req=indexedDB.open('tigerest-home-banners');req.onsuccess=()=>resolve(req.result);req.onerror=()=>reject(req.error);
  });
  const store=db.transaction('banners','readwrite').objectStore('banners'),until=performance.now()+10000;
  fx.holdSave=true;
  const hold=()=>{if(fx.holdSave&&performance.now()<until)store.get('fixture').onsuccess=hold;else db.close();};
  hold();
  dialog.querySelector('[data-save]').click();
  const box=dialog.querySelector('.tg-banner-art').getBoundingClientRect();
  return {x:box.left+box.width/2,y:box.top+box.height/2};`);
 try{
  await call('Input.dispatchMouseEvent',{type:'mousePressed',...drag,button:'left',buttons:1,clickCount:1});
  await call('Input.dispatchMouseEvent',{type:'mouseMoved',x:drag.x+60,y:drag.y,button:'left',buttons:1});
  await call('Input.dispatchMouseEvent',{type:'mouseReleased',x:drag.x+60,y:drag.y,button:'left',buttons:0,clickCount:1});
 }finally{
  await evaluate('fx.holdSave=false');
  await call('Input.dispatchMouseEvent',{type:'mouseMoved',x:1,y:1});
 }
 await step('banners: saved framing, long press, keep and reset',`
  const folder=()=>gallery.libraryList.querySelector('[data-library-id="library3"]');
  await wait(()=>!gallery.root.querySelector('.tg-banner-editor'),'saved');
  await wait(()=>folder().querySelector('img').src.startsWith('blob:'),'the folder shows the picture');
  const image=folder().querySelector('img');
  check(image.classList.contains('is-custom')&&image.style.objectPosition==='80% 50%','the chosen framing is kept: '+image.className+' '+image.style.objectPosition);
  check(!document.body.innerHTML.includes('私人照片'),'the file name is never written anywhere');
  // A fresh home reads it back from this profile.
  fx.make();await fx.open();
  await wait(()=>folder()?.querySelector('img').src.startsWith('blob:'),'kept across a fresh home');
  check(folder().querySelector('img').style.objectPosition==='80% 50%','the saved framing survives a new gallery');
  // A long press does the same on touch; its release is not a press.
  const target=folder(),box=target.getBoundingClientRect(),count=fx.opened.length;
  const pressed=performance.now();target.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,pointerType:'touch',isPrimary:true,clientX:box.left+20,clientY:box.top+20}));
  await sleep(300);check(performance.now()-pressed>480||!gallery.root.querySelector('.tg-banner-editor'),'not before the press is long');
  const again=await wait(()=>gallery.root.querySelector('.tg-banner-editor[open]'),'long press opens the editor');
  window.dispatchEvent(new PointerEvent('pointerup',{pointerType:'touch'}));target.click();
  check(fx.opened.length===count,'the release after a long press opens nothing');
  again.querySelector('[data-restore]').click();again.querySelector('[data-save]').click();
  await wait(()=>!again.isConnected,'reset saved');
  await wait(()=>folder().querySelector('img').src.endsWith('/anime.png'),'back to the packaged banner');
  check(!folder().querySelector('img').classList.contains('is-custom'),'default framing again');
  // Keyboard: Shift+F10 on a focused folder.
  folder().focus({preventScroll:true});folder().dispatchEvent(new KeyboardEvent('keydown',{key:'F10',shiftKey:true,bubbles:true}));
  const keyed=await wait(()=>gallery.root.querySelector('.tg-banner-editor[open]'),'Shift+F10 opens the editor');
  keyed.querySelector('[data-dismiss]').click();await wait(()=>!keyed.isConnected,'cancelled');
  check(document.activeElement===folder(),'focus returns to the folder');`);

 await step('整理首页: show, order, banners',`
  const g=gallery;
  g.rows.keep.node.querySelector('.tg-row-organize').click();
  const sheet=await wait(()=>g.root.querySelector('.tg-organize[open]'),'organize sheet');
  const rows=()=>[...sheet.querySelectorAll('.tg-organize-row')];
  check(rows().length===8&&rows().at(-1).textContent.includes('我的收藏'),'every folder is listed');
  check(rows()[0].querySelector('[data-edit=up]').disabled&&rows().at(-1).querySelector('[data-edit=down]').disabled,'ends cannot move further');
  rows()[0].querySelector('[data-edit=show]').click();
  check(rows()[0].querySelector('[data-edit=show]').getAttribute('aria-pressed')==='false','a folder can be hidden');
  rows()[6].querySelector('[data-edit=up]').click();
  check(rows()[5].textContent.includes('电影'),'a folder moves up');
  check(document.activeElement===rows()[5].querySelector('[data-edit=up]'),'the moved control keeps the focus');
  sheet.querySelector('[data-done]').click();
  await wait(()=>!sheet.isConnected,'done');
  const saved=JSON.parse(jmpInfo.settings.home.libraryLayout)['fixture-server/one'];
  check(saved[0]==='!library0'&&saved[5]==='library6'&&saved[6]==='library5','the layout is saved per server and account: '+JSON.stringify(saved));
  const names=[...g.libraryList.children].map(node=>node.querySelector('.tg-library-name').textContent);
  check(names.length===7&&!names.includes('我的媒体库 1')&&names[4]==='电影','the folders follow at once: '+names.join(','));
  // Dragging one folder onto another reorders them (mouse only).
  const list=g.libraryList,from=list.children[4],to=list.children[0],data=new DataTransfer();
  from.dispatchEvent(new DragEvent('dragstart',{bubbles:true,dataTransfer:data}));
  to.dispatchEvent(new DragEvent('dragover',{bubbles:true,cancelable:true,dataTransfer:data}));
  check(to.classList.contains('tg-drop-target'),'the drop target is marked');
  to.dispatchEvent(new DragEvent('drop',{bubbles:true,cancelable:true,dataTransfer:data}));from.dispatchEvent(new DragEvent('dragend',{bubbles:true}));
  check(list.children[0].querySelector('.tg-library-name').textContent==='电影','dragging moves a folder');
  check(JSON.parse(jmpInfo.settings.home.libraryLayout)['fixture-server/one'][1]==='library6','and saves the order');
  // The drag source is now detached. Its dragend cannot bubble to the list.
  const order=jmpInfo.settings.home.libraryLayout,external=new DataTransfer(),target=list.children[2];
  external.setData('text/plain','unrelated');
  target.dispatchEvent(new DragEvent('dragover',{bubbles:true,cancelable:true,dataTransfer:external}));
  target.dispatchEvent(new DragEvent('drop',{bubbles:true,cancelable:true,dataTransfer:external}));
  check(!g.moving&&!list.querySelector('.tg-dragging,.tg-drop-target')&&jmpInfo.settings.home.libraryLayout===order,'a completed reorder leaves no drag for a later external drop');
  g.rows.keep.node.querySelector('.tg-row-organize').click();
  const reset=await wait(()=>g.root.querySelector('.tg-organize[open]'),'sheet again');
  reset.querySelector('[data-reset]').click();reset.querySelector('[data-done]').click();
  check(jmpInfo.settings.home.libraryLayout===''&&g.libraryList.children.length===8,'reset applies synchronously');
  await wait(()=>!reset.isConnected,'reset');
  // The preceding drag and the reset are two writes in one JS task. The
  // close event can run between their WebChannel notifications. Read back
  // from the isolated Qt host before asserting the final mirrored value.
  if(${process.argv.includes('--webengine')})check(await window.api.settings.value('home','libraryLayout')==='','the native profile also forgot the layout');
  check(jmpInfo.settings.home.libraryLayout===''&&g.libraryList.children.length===8,'恢复排列 forgets the layout');
  check(g.rows.keep.node.querySelector('.tg-row-organize').getAttribute('aria-label')==='整理首页','organize button is named');`);

 await step('today’s broadcasts from the poster wall',`
  const minutes=[],every=window.setInterval;window.setInterval=(run,wait,...rest)=>{if(wait===60e3)minutes.push(run);return every(run,wait,...rest);};
  const g=gallery,listeners=[],items=[0,1,2,3].map(i=>({title:['世界尽头的灯','海风来信','星屑电台','在钟楼上等了很久很久的少年与他从未寄出的一百封长长的信'][i],time:['22:00','22:00','22:30','23:45'][i],number:10,
   state:[['new','已入库 · 还有 1 集没看'],['new','已入库 · 还有 1 集没看'],['in','已入库'],['wait','今天 23:45 播出']][i],card:{id:'today'+i,name:'作品'+i,kind:'series'},poster:{id:'today'+i,tag:'t'}}));
  const shelf={index:{enriched:true,clock:{today:'2026-12-17'}},on:listener=>{listeners.push(listener);return ()=>{listeners.length=0;};}};
  window.TigerestAnimeIndex={keepsUp:()=>fx.keepsUp!==false,clockAt:now=>({now}),WEEKDAYS:['周日','周一','周二','周三','周四','周五','周六'],instance:{now:Date.now,local:null,enabled:()=>true,open:library=>{fx.scheduleLibrary=library;return shelf;},schedule:async()=>fx.answer===undefined?{}:fx.answer},
   schedule:()=>({week:[{weekday:3,day:'2026-12-16',today:false,items:[]},{weekday:4,day:'2026-12-17',today:true,items}]})};
  window.TigerestAnimeWall={showSchedule:item=>{fx.schedules.push(item);return true;}};
  await fx.open();
  await wait(()=>!gallery.today.hidden&&gallery.todayList.querySelectorAll('.tg-broadcast').length===4,'today panel');
  const today=gallery.today;
  check(fx.scheduleLibrary.id==='library3'&&fx.scheduleLibrary.type==='tvshows','the schedule is read from the anime library');
  check(gallery.todayDate.textContent==='12 月 17 日 · 周四','the date: '+gallery.todayDate.textContent);
  check(!gallery.root.classList.contains('tg-no-today'),'the panel takes its column');
  const hero=gallery.hero.getBoundingClientRect(),panel=today.getBoundingClientRect();
  check(panel.left>hero.right&&Math.abs(panel.top-hero.top)<1&&Math.abs(panel.height-hero.height)<1,'beside the picture, as tall');
  check(Math.abs(hero.width/panel.width-2.12)<.25,'the 2.12 : 1 split: '+(hero.width/panel.width).toFixed(2));
  const first=gallery.todayList.querySelector('.tg-broadcast');
  check(first.querySelector('time').textContent==='22:00'&&first.querySelector('.is-new')&&first.getAttribute('aria-label').includes('世界尽头的灯'),'an entry: time, title, state');
  check(gallery.root.querySelector('.tg-home-links [data-go=schedule]:not([hidden])'),'新番时间表 joins the links');
  const last=gallery.todayList.lastElementChild,long=last.querySelector('strong');
  check(last.getBoundingClientRect().right<=gallery.todayList.getBoundingClientRect().right+1&&long.scrollWidth>long.clientWidth&&getComputedStyle(long).textOverflow==='ellipsis','a long title ends inside the panel: '+last.offsetWidth+' of '+gallery.todayList.clientWidth);
  const list=gallery.todayList,bar=gallery.todayBar,thumb=bar.firstChild,at=n=>n.getBoundingClientRect(),frame=()=>new Promise(requestAnimationFrame);
  check(bar.hidden&&list.scrollHeight<=list.clientHeight+1,'four fit, no scrollbar: '+list.scrollHeight+' in '+list.clientHeight);
  items.push(...[0,1,2].map(i=>({...items[i],title:'深夜的第 '+(i+1)+' 部'})));listeners.forEach(listener=>listener());
  await wait(()=>list.children.length===7&&!bar.hidden,'seven today');await frame();
  check(at(list.children[4]).top<at(list).bottom-12&&at(list.children[4]).bottom>at(list).bottom+8,'the fifth one looks in from below: '+[at(list.children[4]).top,at(list).bottom,at(list.children[4]).bottom]);
  check(at(thumb).left>=at(today).left+2&&at(thumb).right<=at(list).left&&at(thumb).height>=24,'the scrollbar stands left of the list: '+[at(thumb).left,at(thumb).right,at(list).left]);
  check(Math.abs(at(thumb).top-at(bar).top)<1,'it starts at the top');
  list.scrollLeft=50;check(list.scrollLeft===0&&getComputedStyle(list).overflowX==='hidden','the list does not move sideways');
  list.scrollTop=1e4;await frame();await frame();check(Math.abs(at(thumb).bottom-at(bar).bottom)<1,'and reaches the end with the list');
  bar.setPointerCapture=()=>{};bar.dispatchEvent(new PointerEvent('pointerdown',{clientY:at(bar).top+1,button:0,pointerId:1,bubbles:true,cancelable:true}));check(list.scrollTop===0,'a press on it scrolls the list: '+list.scrollTop);bar.dispatchEvent(new PointerEvent('pointerup',{pointerId:1}));
  // The minute goes by: nothing new leaves the list as it is, news keep the focus and the place.
  check(minutes.length>0,'it is looked at every minute');
  const minute=async()=>{minutes.at(-1)();await new Promise(r=>setTimeout(r,60));},kept=list.children[2];kept.focus({preventScroll:true});list.scrollTop=20;const place=list.scrollTop; // a phone's screen puts it at 19.8
  await minute();check(list.children[2]===kept&&document.activeElement===kept&&place>19&&list.scrollTop===place,'nothing new: the same entries, focus and place');
  items[3].state=['late','已播出 · 等待入库'];await minute();
  check(list.children[3].textContent.includes('等待入库')&&list.children[2]!==kept&&document.activeElement===list.children[2]&&Math.abs(list.scrollTop-place)<1,'what was to come has been broadcast: '+list.children[3].textContent+' '+list.scrollTop);
  document.activeElement.blur();
  list.firstElementChild.click();check(fx.opened.at(-1).id==='today0','an entry opens its series');
  today.querySelector('.tg-week').click();check(fx.schedules.at(-1)?.Id==='library3'&&fx.schedules.at(-1).ServerId==='fixture-server','整周 opens the week of that library');
  gallery.root.querySelector('.tg-home-links [data-go=schedule]').click();check(fx.schedules.length===2,'the link opens it too');
  shelf.index={enriched:true,clock:{today:'2026-12-17'}};window.TigerestAnimeIndex.schedule=()=>({week:[{weekday:4,day:'2026-12-17',today:true,items:[]}]});
  // A day without a broadcast in a library that keeps up: somebody keeps the place, and may be patted.
  listeners.forEach(listener=>listener());await wait(()=>gallery.todayBody.classList.contains('is-off'),'nobody broadcasts today');
  const off=gallery.todayList.querySelector('.tg-today-off'),note=gallery.todayList.querySelector('.tg-today-note');
  check(!gallery.today.hidden&&!gallery.root.classList.contains('tg-no-today')&&note.textContent==='今天没有更新'&&off.getAttribute('aria-hidden')==='true','the panel stays, with its words: '+note.textContent);
  check(at(off).width>=200&&at(off).left>=at(today).left&&at(off).right<=at(today).right&&at(off).bottom<=at(note).top+1&&at(note).bottom<=at(today).bottom&&getComputedStyle(off).backgroundImage.includes('today-off.png'),'who keeps it: '+JSON.stringify(at(off)));
  const tap=(x,y,by=0)=>{const target=document.elementFromPoint(x,y);for(const [type,dx] of [['pointerdown',0],['pointerup',by]])target.dispatchEvent(new PointerEvent(type,{clientX:x+dx,clientY:y,button:0,pointerId:7,isPrimary:true,bubbles:true,cancelable:true}));};
  const hearts=()=>document.querySelectorAll('body > .tg-hearts > svg').length,middle=node=>[at(node).left+at(node).width/2,at(node).top+at(node).height*.54];
  tap(...middle(off));check(hearts()===2&&off.getAnimations().length===1,'one pat, two hearts: '+hearts());
  await wait(()=>!hearts()&&!off.getAnimations().length,'they go again');
  tap(...middle(off),40);check(!hearts(),'a finger that scrolls does not pat');
  tap(at(off).left+3,at(off).top+3);check(!hearts(),'nor one beside her');
  const lid=document.body.appendChild(document.createElement('div'));lid.style.cssText='position:fixed;inset:0;z-index:99999';
  tap(...middle(off));check(!hearts(),'nor one on a window over her');lid.remove();
  for(let i=0;i<4;i++)tap(...middle(off));check(hearts()>=9,'more of them when it goes on: '+hearts());await wait(()=>!hearts(),'and they go, too');
  const calm=window.TigerestMotion;window.TigerestMotion={level:()=>'off'};await new Promise(r=>setTimeout(r,950));tap(...middle(off));check(!hearts()&&off.getAnimations().length===1,'without motion only a gleam');window.TigerestMotion=calm;
  const nap=g.rows.keep.track.querySelector('.tg-home-maid'),seen=fx.opened.length;nap.scrollIntoView({block:'center'});await frame();
  tap(at(nap).left+at(nap).width/2,at(nap).top+at(nap).height*.4);check(hearts()>0&&fx.opened.length===seen,'she who sleeps on the row, too');await wait(()=>!hearts(),'hearts of the row');gallery.root.scrollTop=0;
  fx.answer=null;listeners.forEach(listener=>listener());await wait(()=>gallery.today.hidden,'without the answer nobody knows');delete fx.answer;listeners.forEach(listener=>listener());await wait(()=>!gallery.today.hidden,'the answer is there again');
  fx.keepsUp=false;listeners.forEach(listener=>listener());await wait(()=>gallery.today.hidden,'nothing today');check(!gallery.todayBody.classList.contains('is-off')&&!gallery.todayList.children.length,'and nothing stays of it');delete fx.keepsUp;
  check(gallery.root.classList.contains('tg-no-today'),'a day without broadcasts gives the picture the whole width');
  // A failed initial download has no index yet. It still notifies the shelf.
  shelf.index=null;
  await fx.open();
  await wait(()=>listeners.length&&!g.today.hidden,'waiting for a new schedule');
  shelf.failed=true;shelf.error='fixture offline';listeners.forEach(listener=>listener());
  await wait(()=>g.today.hidden&&g.root.classList.contains('tg-no-today'),'a failed shelf must not leave the loading panel up');
  const count=fx.schedules.length;
  fx.user='offline-user';fx.offline=true;
  try{
   await g.start({});
   const link=g.root.querySelector('.tg-home-links [data-go=schedule]');
   link.click();
   check(link.hidden&&fx.schedules.length===count,'a new account may not open the previous account’s schedule');
  }finally{fx.user='one';fx.offline=false;window.setInterval=every;}
  window.TigerestAnimeIndex=null;window.TigerestAnimeWall=null;`);

 await step('late initial continue results respect a chosen folder',`
  const g=gallery,resume=fx.api.getResumableItems;
  let release;
  const gate=new Promise(resolve=>release=resolve);
  fx.api.getResumableItems=async(...args)=>{await gate;return resume(...args);};
  const opening=fx.open();
  try{
   await wait(()=>g.rows.recent.cards.length&&g.rows.keep.loading,'first folder before continue');
   fx.hover(g.libraryList.querySelector('[data-library-id="library3"]'));
   await wait(()=>g.cards[g.index]?.item.Id==='library3-new','a folder chosen while continue loads');
  }finally{fx.api.getResumableItems=resume;release();}
  await opening;
  check(g.rows.keep.cards.length===3&&g.source==='recent'&&g.cards[g.index]?.item.Id==='library3-new','initial continue data fills the row without stealing the picture');`);

 await step('a late folder does not undo a later cover choice',`
  const g=gallery;
  await fx.open();
  fx.heldResolve=null;
  const pending=g.preview('library1');
  await wait(()=>fx.heldResolve,'folder waiting for data');
  fx.hover(fx.cover('keep',1));
  await wait(()=>g.source==='keep'&&g.index===1,'continue chosen while the folder loads');
  fx.heldResolve({Items:[{Id:'late',Type:'Movie',Name:'迟到的作品',DateCreated:'2026-12-10'}]});
  await pending;
  check(g.rows.recent.cards[0]?.item.Id==='late'&&g.source==='keep'&&g.cards[g.index]?.item.Id==='resume1','a slow library fills only its own row');`);

 await step('a failed folder cannot leave another folder’s work actionable',`
  const g=gallery,get=fx.api.getItems,resume=fx.api.getResumableItems;
  fx.api.getItems=async(user,q,signal)=>{
   if(q.ParentId==='library2')throw Error('fixture folder offline');
   return get(user,q,signal);
  };
  try{
   for(const hasContinue of [true,false]){
    fx.api.getResumableItems=hasContinue?resume:async()=>({Items:[]});
    await fx.open();g.forget();await g.preview('library3');
    check(g.cards[g.index]?.item.Id==='library3-new','start from a different library');
    await g.preview('library2');
    check(g.rows.recent.failed&&g.rows.recent.library.Id==='library2','the requested folder failed');
    const count=fx.opened.length;
    g.hero.click();g.advance(1);g.hero.click();
    check(!fx.opened.slice(count).some(item=>item.id?.startsWith('library3-')),'the old picture must not open either old work');
    if(hasContinue)check(g.source==='keep'&&g.cards===g.rows.keep.cards,'a usable continue row takes over');
    else check(!g.cards.length&&g.heroCopy.hidden&&!g.status.hidden&&!g.retry.hidden,'without any works the hero clears and offers retry');
   }
  }finally{fx.api.getItems=get;fx.api.getResumableItems=resume;}`);

 await step('rotation and what pauses it',`
  await fx.open();
  document.activeElement?.blur();
  const g=gallery,rotates=()=>{const before=g.index;rotateOnce();return before!==g.index;};
  check(g.source==='keep'&&rotates(),'an idle home moves to the next work');
  check(g.rows.keep.list.children[g.index].classList.contains('is-selected'),'the mark follows');
  const dialog=document.body.appendChild(document.createElement('dialog'));dialog.showModal();
  check(!rotates(),'a dialog pauses it');dialog.close();dialog.remove();
  g.rows.keep.list.classList.add('tigerest-shelf-dragging');check(!rotates(),'dragging a row pauses it');g.rows.keep.list.classList.remove('tigerest-shelf-dragging');
  check(rotates(),'and it goes on');`);
 await call('Emulation.setEmulatedMedia',{features:[{name:'prefers-reduced-motion',value:'reduce'}]});
 const quiet=`
  const g=gallery,before=g.index;rotateOnce();check(g.index===before,'reduced motion stops the rotation on the open page');
  g.stop();await g.start({});
  check(g.root.classList.contains('tg-entered')&&!g.animations.length,'no entrance');
  await wait(()=>g.root.classList.contains('tg-ready'),'ready');
  await wait(()=>fx.layers().visible===1,'picture');
  check(!g.heroImages.querySelector('.is-visible').getAnimations().length,'pictures change without a fade');
  const only=g.data.artwork(g.rows.keep.cards[1].item,'hero');fx.hover(fx.cover('keep',1));await wait(()=>g.heroImages.querySelector('.is-visible')?.src===only,'the new picture');
  check(fx.layers().all===1&&g.heroImages.querySelector('.is-visible').src===g.data.artwork(g.rows.keep.cards[1].item,'hero'),'the new picture replaces the old one at once');`;
 await step('reduced motion',quiet);
 await call('Emulation.setEmulatedMedia',{features:[{name:'prefers-reduced-motion',value:'no-preference'}]});
 await withBrowser.setMotion(evaluate,'off');await step('movement switched off in the settings',quiet);await withBrowser.setMotion(evaluate);

 await step('account change, failure and retry, leaving',`
  const g=gallery;
  fx.heldResolve=null;fx.hover(g.libraryList.querySelector('[data-library-id="library1"]'));await wait(()=>fx.heldResolve,'slow folder');
  const resolve=fx.heldResolve;fx.user='two';g.stop();resolve({Items:[{Id:'old-user',Type:'Movie',Name:'前账号',DateCreated:'2026-12-10'}]});
  fx.requests.length=0;await fx.open();
  check(!document.querySelector('[data-item-id="old-user"]'),'the previous account’s works are gone');
  check(fx.requests.length&&fx.requests.every(r=>r.user==='two'),'the new account asks with its own identity');
  fx.user='three';fx.offline=true;await g.start({});
  check(!g.retry.hidden&&!g.status.hidden&&g.status.textContent.includes('重试'),'a failure offers retry');
  const previous=jmpInfo.settings.home.libraryLayout;
  g.rows.keep.node.querySelector('.tg-row-organize').click();
  check(!g.rows.recent.label.textContent&&!g.root.querySelector('.tg-organize[open]')&&!g.libraryList.children.length,'a failed account switch exposes no old folder names or layout editor');
  check(jmpInfo.settings.home.libraryLayout===previous,'no old layout is written to the new account');
  fx.offline=false;g.retry.click();
  await wait(()=>g.root.classList.contains('tg-ready'),'retried');
  check(g.libraryList.children.length===8&&fx.requests.some(r=>r.views&&r.user==='three'),'retry uses the new account’s libraries');
  g.stop();
  check(!g.timer&&g.abort.signal.aborted,'leaving stops the rotation and the requests');
  check(getComputedStyle(document.querySelector('.skinHeader')).display!=='none','leaving restores the original chrome');
  check(!g.libraryList.children.length&&!g.rows.keep.list.children.length,'nothing stale stays');`);

 await call('Emulation.setDeviceMetricsOverride',{width:720,height:640,deviceScaleFactor:1,mobile:false});
 await step('End reveals the final folder above the sticky tabs',`
  const g=gallery,views=fx.api.getUserViews;
  fx.api.getUserViews=async()=>({Items:Array.from({length:16},(_,i)=>({Id:'many'+i,Name:'媒体夹 '+i,CollectionType:'movies',Type:'CollectionFolder'}))});
  try{
   await fx.open();g.scrollToBeginning();
   const first=g.libraryList.firstElementChild,last=g.libraryList.lastElementChild;
   check(last.getBoundingClientRect().top>innerHeight,'the last of many folders starts below the viewport');
   first.focus({preventScroll:true});
   first.dispatchEvent(new KeyboardEvent('keydown',{key:'End',bubbles:true,cancelable:true}));
   await wait(()=>{
    const box=last.getBoundingClientRect(),host=g.host.getBoundingClientRect(),tabs=g.tabs.getBoundingClientRect();
    return document.activeElement===last&&box.top>=host.top-1&&box.bottom<=Math.min(host.bottom,tabs.top)+1;
   },'End scrolls the focused folder into the visible part of the window');
   last.dispatchEvent(new KeyboardEvent('keydown',{key:'Home',bubbles:true,cancelable:true}));
   await sleep(100);
   check(document.activeElement===first&&first.getBoundingClientRect().top>=g.bar.getBoundingClientRect().bottom-1,
    'Home reveals the first folder below the sticky header');
  }finally{fx.api.getUserViews=views;g.stop();}`);

 // Sizes: v3's two columns above, one column with tabs on a phone.
 const directory=process.env.TIGEREST_HOME_SCREENSHOTS;
 if(directory)fs.mkdirSync(directory,{recursive:true});
 await evaluate(`(async()=>{window.TigerestAnimeIndex={keepsUp:()=>fx.keepsUp!==false,clockAt:now=>({now}),WEEKDAYS:['周日','周一','周二','周三','周四','周五','周六'],instance:{now:Date.now,local:null,enabled:()=>true,open:()=>({index:{enriched:true},on:()=>()=>{}}),schedule:async()=>({})},
  schedule:()=>({week:[{weekday:4,day:'2026-12-17',today:true,items:[0,1,2,3].map(i=>({title:'今日作品 '+i,time:'2'+i+':00',number:10,state:['in','已入库'],card:{id:'t'+i,kind:'series'},poster:{id:'t'+i,tag:'t'}}))}]})};
  window.TigerestAnimeWall={showSchedule(){}};await fx.open();await new Promise(r=>setTimeout(r,400));})()`);
 for(const [width,height] of [[1920,1080],[1440,900],[1050,790],[768,1024],[390,844],[320,640]]){
  await call('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<700});
  await evaluate('gallery.host.scrollTop=0;new Promise(r=>setTimeout(r,250))');
  const m=await evaluate(`(()=>{const g=gallery,box=n=>n.getBoundingClientRect(),cover=g.rows.keep.list.firstElementChild,badge=cover?.querySelector('.tg-watch-badge');
   return {overflow:g.root.scrollWidth-g.host.clientWidth,hero:box(g.hero).toJSON(),today:box(g.today).toJSON(),nav:box(g.nav).toJSON(),tabs:getComputedStyle(g.tabs).display,links:getComputedStyle(g.links).display,
    columns:getComputedStyle(g.libraryList).gridTemplateColumns.split(' ').length,folder:box(g.libraryList.firstElementChild).width,cover:box(cover).toJSON(),badge:badge?box(badge).toJSON():null,poster:box(cover.querySelector('.tg-cover-poster')).toJSON(),
    arrow:box(g.rows.recent.next).width,host:g.host.getBoundingClientRect().height,bar:box(g.bar).toJSON(),brandFits:g.bar.querySelector('.tg-home-brand').scrollWidth<=g.bar.querySelector('.tg-home-brand').clientWidth+1,
    logo:box(g.bar.querySelector('.tg-home-brand img')).toJSON(),maid:[...g.root.querySelectorAll('.tg-home-maid')].filter(n=>n.getClientRects().length).map(n=>box(n).top-box(g.libraryList).bottom),toolsFit:g.tools.scrollWidth<=g.tools.clientWidth+1}})()`);
  const where=width+'x'+height+' '+JSON.stringify(m);
  assert.ok(m.overflow<=1,'nothing runs off the side at '+where);
  assert.equal(Math.round(m.host),height,'the home takes the window height at '+where);
  assert.ok(m.maid.length===1&&m.maid[0]>=0,'the maid on the posters keeps clear of the folders at '+where);
  assert.ok(m.brandFits&&m.toolsFit,'the top bar fits at '+where);
  assert.equal(m.logo.width,width>760?30:26,'brand size at '+where);
  assert.equal(m.logo.height,m.logo.width,'square brand at '+where);
  if(width>760){
   assert.ok(m.today.left>m.hero.right&&Math.abs(m.today.top-m.hero.top)<1,'today beside the picture at '+where);
   assert.equal(m.tabs,'none');assert.equal(m.links,'flex');assert.ok(m.columns>=3&&8%m.columns!==1&&m.folder>=200,'folders in even rows of wide banners at '+where);
  }else{
   assert.ok(m.today.top>m.nav.bottom&&Math.abs(m.today.left-m.hero.left)<1,'today below the folders on a phone at '+where);
   const gap=await evaluate(`gallery.hero.getBoundingClientRect().right-gallery.heroCopy.getBoundingClientRect().right+
      parseFloat(getComputedStyle(gallery.heroCopy,'::before').right)`);
   assert.ok(gap<=1,'even a short title shades the full phone width at '+where);
   assert.equal(m.tabs,'grid','the tab bar on a phone');assert.equal(m.links,'none');assert.equal(m.columns,2,'two folders a row at '+where);
  }
  assert.ok(m.badge&&m.badge.left>=m.poster.left&&m.badge.right<=m.poster.right&&m.badge.top>=m.poster.top,'the badge stays on the poster at '+where);
  assert.ok(Math.abs(m.poster.height/m.poster.width-1.5)<.02,'posters are 2:3 at '+where);
  assert.ok(m.arrow>=44,'arrows stay 44 px at '+where);
  if(!process.env.TIGEREST_ANDROID_FIXTURE&&[1440,390].includes(width))await checkBrightArtwork(evaluate,call,width);
  if(directory)fs.writeFileSync(path.join(directory,'home-'+width+'.png'),Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));
  console.log('passed: layout at '+width+'x'+height);
 }
 // Emby 4.8 hosts the home in a flex row (.tabContent.flex).
 await call('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
 const spans=await evaluate('(async()=>{const host=document.getElementById("home"),widths={};for(const display of ["block","flex"]){host.style.display=display;await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));widths[display]=[host.clientWidth,gallery.root.getBoundingClientRect().width];}host.style.display="";return widths;})()');
 for(const [display,[host,home]] of Object.entries(spans))assert.ok(Math.abs(host-home)<=1,'the home spans a '+display+' host '+JSON.stringify(spans));
 // Phones: no window control on Android, 44 px targets on touch.
 for(const android of process.env.TIGEREST_ANDROID_FIXTURE?[true]:[false,true]){
  await call('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
  await call('Emulation.setTouchEmulationEnabled',{enabled:true,maxTouchPoints:1});
  const layout=await evaluate(`(async()=>{${process.env.TIGEREST_ANDROID_FIXTURE?'':`window.tigerestAndroidApi=${android?'{}':'null'};`}fx.make();await fx.open();await new Promise(r=>setTimeout(r,200));
   const button=gallery.root.querySelector('.tg-home-window-mode');return {window:!!button,height:button&&!button.hidden?button.getBoundingClientRect().height:null};})()`);
  assert.equal(layout.window,!android,'the window control follows the platform');
  if(layout.height!==null)assert.ok(layout.height>=40,'the window control is large enough to touch');
 }
 await call('Emulation.setTouchEmulationEnabled',{enabled:false});
 if(process.argv.includes('--webengine')){
  await call('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
  await evaluate('window.tigerestAndroidApi=null;true');
  // Exercise the compiled shell and QWebChannel, not the settings fixture's mock.
  await step('settings overlay and the active home share a layout',`
   const g=gallery, prior=window.TigerestHomeMotion;
   window.TigerestHomeMotion={gallery:g};
   window.tigerestSessionConnections={currentApiClient:()=>fx.api};
   try {
    await window.tigerestOpenMpvSettings('home');
    const boxes=()=>document.querySelectorAll('#tigerest-settings-overlay .tgs-library-row input');
    await wait(()=>boxes().length===8,'account folders in the overlay');
    boxes()[2].click();
    const saved=await api.settings.value('home','libraryLayout');
    const key=TigerestHomeData.layoutKey(fx.api);
    check(JSON.parse(saved)[key].includes('!library2'),'hidden by the client settings');
    document.querySelector('#tigerest-settings-overlay .tgs-close').click();
    await wait(()=>!document.querySelector('#tigerest-settings-overlay'),'close the overlay');
    check(!g.folder('library2'),'a hidden banner disappears without leaving the page');
    g.moveFolder('library6','library0');
    check(JSON.parse(await api.settings.value('home','libraryLayout'))[key].includes('!library2'),'dragging preserves the other change');
   } finally {window.TigerestHomeMotion=prior;delete window.tigerestSessionConnections;}
  `);
  await step('resetting a section updates both the native and visible accent',`
   await window.tigerestOpenMpvSettings('appearance');
   document.querySelector('.tgs-section.active .tgs-accent [aria-label="薄荷青"]').click();
   check(await api.settings.value('appearance','accent')==='#5CDEC6','picked a non-default accent');
   const panel=document.getElementById('tigerest-settings-overlay');
   panel.querySelector('.tgs-section.active .tgs-reset').click();
   document.querySelector('.tgs-confirm-modal button:last-child').click();
   await wait(()=>panel.querySelector('.tgs-status').textContent==='已恢复默认值。','the page is drawn again after a reset');
   check(await api.settings.value('appearance','accent')==='#FFB638','native reset');
   check(jmpInfo.settings.appearance.accent==='#FFB638','reset reached the page mirror');
   check(getComputedStyle(document.documentElement).getPropertyValue('--tgs-accent').trim()==='#FFB638','the page uses the reset colour');
   document.querySelector('#tigerest-settings-overlay .tgs-close').click();
  `);
 }
 const left=await evaluate('(()=>{window.tigerestAndroidApi=null;const host=document.getElementById("home");gallery.destroy();return {children:host.children.length,height:host.style.height,cls:host.className};})()');
 assert.deepEqual(left,{children:0,height:'',cls:''},'destroy releases the host');
 console.log('home gallery checks passed');
},{gpu:true,visible:true,startupTimeout:30000,settings:{appearance:{motion:'full'}}}).catch(error=>{console.error(error);process.exitCode=1;});
