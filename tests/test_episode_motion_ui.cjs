const assert=require('node:assert/strict'),path=require('node:path'),withBrowser=require('./community_browser.cjs');
const root=path.resolve(__dirname,'..');
const embedded=process.argv.includes('--webengine')||Boolean(process.env.TIGEREST_ANDROID_FIXTURE);
const routesOnly=process.argv.includes('--routes-only');
// A series page with landscape episode cards (one episode also appears in a
// "next up" row above its season) and an episode page with its large still.
const page=`<meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;background:#101722;color:white;font:18px sans-serif}.page{position:fixed;inset:0;padding:40px;box-sizing:border-box;background:linear-gradient(120deg,#34495c,#101722)}.hide{display:none}
.itemsContainer{display:flex;gap:16px;margin:12px 0}.cardImageContainer{width:240px;height:135px;border-radius:8px;overflow:hidden}.cardImage{width:100%;height:100%;object-fit:cover;display:block}
#series .detailImageContainer{width:120px;height:180px}#episode .detailImageContainer{width:480px;height:270px;margin:30px 0 0 60px}#episode .detailImageContainer img{width:100%;height:100%;object-fit:cover}</style>
<div class="page view-item-item" id="series"><div class="detailImageContainer"><img src="/thumb.svg" style="width:100%;height:100%;object-fit:cover"></div><h2>下一集</h2><div class="itemsContainer" id="next"><div class="card" data-id="ep2"><div class="cardImageContainer"><img class="cardImage" src="/thumb.svg"></div></div></div>
<h2>第 1 季</h2><div class="itemsContainer" id="season"><div class="card" data-id="ep1"><div class="cardImageContainer"><img class="cardImage" src="/thumb.svg"></div></div><div class="card" data-id="ep2"><div class="cardImageContainer"><img class="cardImage" src="/thumb.svg"></div></div></div></div>
<div class="page view-item-item hide" id="episode"><div class="detailImageContainer"><img class="cardImage" src="/thumb.svg"></div><h1>第 2 集</h1></div>
<script src="/transitions.js"></script><script src="/motion.js"></script>`;
const routes={
 '/':{type:'text/html',body:embedded?page.replace('<script src="/transitions.js"></script><script src="/motion.js"></script>',''):page},
 '/thumb.svg':{type:'image/svg+xml',body:'<svg xmlns="http://www.w3.org/2000/svg" width="480" height="270"><rect width="480" height="270" fill="#2f5d7c"/><circle cx="330" cy="120" r="70" fill="#e3c28f"/></svg>'},
 '/transitions.js':{path:path.join(root,'native/homeTransitions.js')},'/motion.js':{path:path.join(root,'native/homeMotion.js')}
};
// Exercise Emby's history, independently of GPU timing. A title link normally
// pushes another route without ever passing through router.showItem.
async function episodeRoutes(){
 const motion=window.TigerestHomeMotion,renderer=window.TigerestHomeTransitions,detail=window.TigerestDetailPage;
 const series=document.querySelector('#series'),episode=document.querySelector('#episode');
 const wall=document.createElement('div'),title=document.createElement('h1');
 wall.className='page';wall.style.cssText='height:180px;overflow:auto';
 wall.innerHTML='<div style="height:700px"><img style="margin-top:160px;width:60px" src="/thumb.svg"></div>';
 title.className='itemName-primary';title.innerHTML='<a href="#">番剧</a>';episode.append(title);document.body.append(wall);
 const resume=document.createElement('div');
 resume.className='detailResumeInfo';resume.innerHTML='<div class="resumeName"><a href="/item?id=ep1&serverId=srv&context=tvshows">S2:E3</a></div>';series.append(resume);
 const link=title.firstChild,stack=['wall'],seriesItem={Id:'series',ServerId:'srv',Type:'Series'};
 const route=({Id,ServerId})=>'/item?id='+Id+'&serverId='+ServerId+'&context=tvshows';
 const show=()=>{
  const id=stack.at(-1);
  wall.classList.toggle('hide',id!=='wall');series.classList.toggle('hide',id!=='series');episode.classList.toggle('hide',!id.startsWith('ep'));
  if(id==='wall')wall.scrollTop=0; // Force the original wall entry to restore the poster's position.
 };
 const router={getRouteUrl:route,showItem(item){stack.push(item.Id);show();},back(){stack.pop();show();},
  show(path){stack.push(new URL(path,location.href).searchParams.get('id'));show();}};
 const anchor=resume.querySelector('a');
 anchor.onclick=e=>{e.preventDefault();router.show(anchor.href);};
 const pageJs={replace(path){stack[stack.length-1]=new URL(path,location.href).searchParams.get('id');show();}};
 const viewManager={currentViewInfo:()=>({params:{id:stack.at(-1),serverId:'srv'},contextPath:route({...seriesItem,Id:stack.at(-1)})})};
 const manager={currentApiClient:()=>({serverId:()=> 'srv',getCurrentUserId:()=> 'one'})};
 const click=(item=seriesItem,keys={})=>{
  link.href=route(item);
  let native=false;
  link.onclick=e=>{native=!e.defaultPrevented;e.preventDefault();};
  link.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true,...keys}));
  return native;
 };
 const instant={cancel(){},async poster({navigate,restoreScroll}){await navigate();restoreScroll?.();}};
 window.TigerestHomeTransitions=instant;
 window.TigerestDetailPage={includesSeries:id=>['series','sibling'].includes(id)};
 series.classList.add('itemView');episode.classList.add('itemView');
 const dispose=motion.attach({router,pageJs,manager,viewManager});
 const openSeries=async(item=seriesItem)=>{
  motion.reset();stack.splice(0,stack.length,'wall');show();wall.scrollTop=160;
  await motion.openItem({origin:'library',card:{item},library:{Id:'tv'},source:wall.querySelector('img'),navigate:()=>router.showItem(item)});
 };
 const results={};
 try{
  for(const via of ['title','resume','next','sibling','foreignEpisode','foreignSeries']){
   const item=via==='foreignSeries'?{...seriesItem,ServerId:'other'}:seriesItem;
   const trace=results[via]=[];
   await openSeries(item);
   const original=motion.entry;
   if(via==='resume'){
    anchor.click();await new Promise(requestAnimationFrame);
    trace.push([stack.slice(),motion.entry?.itemId]);
   }else await router.showItem({Type:'Episode',Id:'ep1',SeriesId:via==='sibling'?'sibling':'series',ServerId:via==='foreignEpisode'?'other':'srv'});
   if(via.startsWith('foreign'))trace.push(click());
   if(via==='title'||via==='resume'){
    episode.classList.remove('itemView');const outside=click();episode.classList.add('itemView');
    trace.push({outside,other:click({...seriesItem,Id:'other'}),server:click({...seriesItem,ServerId:'other'}),ctrl:click(seriesItem,{ctrlKey:true})});
    if(click()){stack.push('series');show();}
    await new Promise(requestAnimationFrame);
   }else{
    await router.showItem({Type:'Episode',Id:'ep2',SeriesId:'series',ServerId:'srv'});
    if(via.startsWith('foreign')){trace.push(stack.slice());continue;}
    trace.push([stack.slice(),motion.entry?.itemId,motion.entry?.parent===original]);
    await router.back();
   }
   trace.push([stack.slice(),motion.entry===original]);
   await router.back();
   trace.push([stack.slice(),motion.entry===null,wall.scrollTop]);
  }
  // A text resume link stays active on the comments tab and after a season
  // change. Neither page has a visible card to fly back to. Use the real
  // transition (including the input shield), even on software renderers.
  // The episode's own card, when it is shown, still receives the poster.
  const season=document.querySelector('#season'),card=season.querySelector('[data-id="ep1"]');
  const idle=async()=>{do{await new Promise(requestAnimationFrame);}while(motion.busy);};
  results.resumeReturns=[];
  try{
   for(const state of ['hidden','otherSeason','visible']){
    await openSeries();
    season.style.display=state==='hidden'?'none':'';
    card.dataset.id=state==='otherSeason'?'ep9':'ep1';
    window.TigerestHomeTransitions=renderer;
    anchor.click();await idle();
    const from=stack.at(-1),start=performance.now();
    click();await idle();
    const back={from,to:stack.at(-1),elapsed:performance.now()-start,fallback:renderer.last.fallback,
     targetFound:Number.isFinite(renderer.last.targetMs),
     blocked:!!document.querySelector('.tigerest-motion-input')};
    window.TigerestHomeTransitions=instant;
    await router.back();
    results.resumeReturns.push({state,...back,wall:stack.at(-1),scroll:wall.scrollTop});
   }
  }finally{season.style.display='';card.dataset.id='ep1';}
  return results;
 }finally{
  dispose();window.TigerestHomeTransitions=renderer;window.TigerestDetailPage=detail;
  wall.remove();title.remove();resume.remove();series.classList.remove('itemView','hide');episode.classList.remove('itemView');episode.classList.add('hide');
 }
}
withBrowser(routes,async({evaluate,call})=>{
 await call('Emulation.setEmulatedMedia',{features:[{name:'prefers-reduced-motion',value:'no-preference'}]});
 const toWall=[[['wall','series'],true],[['wall'],true,160]];
 const switched=[[['wall','series','ep2'],'ep2',true],...toWall];
 const foreign=[true,['wall','series','ep1','ep2']];
 const actual=await evaluate('('+episodeRoutes+')()');
 assert.deepEqual(actual.title,[{outside:true,other:true,server:true,ctrl:true},...toWall]);
 assert.deepEqual(actual.resume,[[['wall','series','ep1'],'ep1'],...actual.title]);
 assert.deepEqual(actual.next,switched);assert.deepEqual(actual.sibling,switched);
 assert.deepEqual(actual.foreignEpisode,foreign);assert.deepEqual(actual.foreignSeries,foreign);
 console.log('Resume and return with and without a visible episode card:',actual.resumeReturns);
 for(const {state,elapsed,targetFound,fallback,...result} of actual.resumeReturns){
  assert.deepEqual(result,{from:'ep1',to:'series',blocked:false,wall:'wall',scroll:160});
  if(state==='visible'){
   // A slow renderer can miss the flight deadline after locating the card.
   assert.ok(targetFound && (!fallback || fallback==='late-target'),'Expected a visible episode target: '+fallback);
   continue;
  }
  assert.ok(elapsed<1000,'No invisible card should hold the input shield for '+elapsed+' ms');
  assert.equal(fallback,'no-episode-card');
 }
 console.log('Native title, episode replacement and merged series return to the original wall');
 if(routesOnly)return;
 const software=await withBrowser.softwareRenderer(evaluate);
 if(software){console.log('SKIP: frame-precise motion needs a hardware GPU ('+software+')');process.exitCode=withBrowser.SKIP_CODE;return;}
 await evaluate(`window.fixture={state:{params:{id:'series'},contextPath:'/item?id=series'},show(name,id){document.querySelectorAll('.page').forEach(p=>p.classList.toggle('hide',p.id!==name));this.state.params={id};this.state.contextPath='/item?id='+id;},
  route(name,id){return new Promise(resolve=>setTimeout(()=>{this.show(name,id);resolve();},120));}};
  window.router={showItem:item=>fixture.route('episode',item.Id),back:()=>fixture.route('series','series'),goHome:()=>{},getRouteUrl:()=>'/library'};
  document.querySelectorAll('.itemsContainer').forEach(list=>list.getItemFromElement=card=>({Id:card.dataset.id,Type:'Episode'}));
  TigerestHomeMotion.attach({router,pageJs:{replace:()=>{}},manager:{currentApiClient:()=>({serverId:()=> 'fixture',getCurrentUserId:()=> 'one'})},viewManager:{currentViewInfo:()=>fixture.state}});
  // Record the floating poster's first and last rectangles of each flight.
  // Slow software rendering can drop the frame after the last sample: read the final
  // rectangle again just before the flight layer is removed.
  window.flights=[];const tracked=[],remove=Element.prototype.remove;
  Element.prototype.remove=function(){for(const [flight,node] of tracked)if(node.isConnected&&this.contains(node))flight.last=node.getBoundingClientRect().toJSON();return remove.call(this);};
  new MutationObserver(records=>records.forEach(r=>r.addedNodes.forEach(added=>{const node=added.querySelector?.('.tigerest-motion-poster');if(!node)return;
   const flight={first:node.getBoundingClientRect().toJSON(),last:null};flights.push(flight);tracked.push([flight,node]);
   const sample=()=>{if(!node.isConnected)return;flight.last=node.getBoundingClientRect().toJSON();requestAnimationFrame(sample);};sample();}))).observe(document.body,{childList:true});
  true`);
 await evaluate(`Promise.all(Array.from(document.images,i=>i.decode().catch(()=>{})))`);
 const pressed=await evaluate(`(()=>{const image=document.querySelector('#season [data-id="ep2"] img');image.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true}));window.opening=router.showItem({Id:'ep2',Type:'Episode'});return image.getBoundingClientRect().toJSON();})()`);
 await evaluate('opening');
 const opened=await evaluate(`({metric:TigerestHomeTransitions.last,flight:flights.at(-1),target:document.querySelector('#episode .detailImageContainer img').getBoundingClientRect().toJSON(),
  leaks:document.querySelectorAll('.tigerest-motion-layer,.tigerest-motion-poster,[data-tigerest-poster-held]').length,busy:TigerestHomeTransitions.busy,id:fixture.state.params.id,entry:TigerestHomeMotion.entry?.itemId})`);
 const near=(a,b)=>Math.max(...['x','y','width','height'].map(k=>Math.abs(a[k]-b[k])));
 assert.equal(opened.id,'ep2');assert.equal(opened.busy,false);assert.equal(opened.leaks,0,'no transition layer remains');
 assert.ok(opened.flight,'pressing an episode thumbnail starts a poster flight');
 assert.ok(near(opened.flight.first,pressed)<1,'the flight starts from the pressed thumbnail: '+JSON.stringify(opened.flight.first));
 assert.ok(opened.metric.kind==='poster'&&!opened.metric.fallback&&opened.metric.landingErrorPx<2,'the thumbnail lands on the episode still: '+JSON.stringify(opened.metric));
 assert.ok(near(opened.flight.last,opened.target)<2,'last poster frame covers the episode still');
 assert.equal(opened.entry,'ep2');
 await evaluate('router.back()');
 const returned=await evaluate(`({metric:TigerestHomeTransitions.last,flight:flights.at(-1),pressed:document.querySelector('#season [data-id="ep2"] img').getBoundingClientRect().toJSON(),
  first:document.querySelector('#next [data-id="ep2"] img').getBoundingClientRect().toJSON(),leaks:document.querySelectorAll('.tigerest-motion-layer,.tigerest-motion-poster,[data-tigerest-poster-held]').length,
  id:fixture.state.params.id,entry:TigerestHomeMotion.entry,flights:flights.length})`);
 assert.equal(returned.id,'series');assert.equal(returned.leaks,0);assert.equal(returned.flights,2,'one flight each way');
 assert.ok(returned.metric.kind==='poster'&&!returned.metric.fallback&&returned.metric.landingErrorPx<2,'the still flies back: '+JSON.stringify(returned.metric));
 assert.ok(near(returned.flight.last,returned.pressed)<2&&near(returned.flight.last,returned.first)>20,'the return lands on the pressed season card, not the earlier next-up card');
 assert.equal(returned.entry,null,'no return flight is invented for a series page opened elsewhere');
 // Below 50em Emby hides the episode's own image and shows the still only as
 // the page's top backdrop. The thumbnail lands there and flies back from it.
 await evaluate(`(()=>{const episode=document.querySelector('#episode');episode.querySelector('.detailImageContainer').style.display='none';
  episode.insertAdjacentHTML('afterbegin','<div class="itemBackdropContainer" style="position:relative;height:300px"><div class="itemBackdrop" style="position:absolute;inset:60px 0 0;background:url(/thumb.svg) center/cover"></div></div>');
  const image=document.querySelector('#season [data-id="ep1"] img');image.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true}));window.opening=router.showItem({Id:'ep1',Type:'Episode'});return true;})()`);
 await evaluate('opening');
 const compact=await evaluate(`({metric:TigerestHomeTransitions.last,flight:flights.at(-1),target:document.querySelector('#episode .itemBackdrop').getBoundingClientRect().toJSON(),id:fixture.state.params.id})`);
 assert.equal(compact.id,'ep1');
 assert.ok(compact.metric.kind==='poster'&&!compact.metric.fallback&&compact.metric.landingErrorPx<2,'the thumbnail lands on the compact backdrop: '+JSON.stringify(compact.metric));
 assert.ok(near(compact.flight.last,compact.target)<2,'last poster frame covers the backdrop still: '+JSON.stringify({last:compact.flight.last,target:compact.target}));
 await evaluate('router.back()');
 const back=await evaluate(`({metric:TigerestHomeTransitions.last,flight:flights.at(-1),pressed:document.querySelector('#season [data-id="ep1"] img').getBoundingClientRect().toJSON(),
  leaks:document.querySelectorAll('.tigerest-motion-layer,.tigerest-motion-poster,[data-tigerest-poster-held]').length,id:fixture.state.params.id})`);
 assert.equal(back.id,'series');assert.equal(back.leaks,0);
 assert.ok(back.metric.kind==='poster'&&!back.metric.fallback&&near(back.flight.last,back.pressed)<2,'the backdrop still flies back to its card: '+JSON.stringify(back.metric));
 // Emby 4.9 shows the backdrop about 100 ms before it puts the card in the
 // main image. The poster waits for that card instead of taking the backdrop.
 await evaluate(`(()=>{const episode=document.querySelector('#episode');
  episode.innerHTML='<div class="itemBackdropContainer" style="position:relative;height:300px"><div class="itemBackdrop" style="position:absolute;inset:60px 0 0;background:url(/thumb.svg) center/cover"></div></div>'
   +'<div class="detailImageContainer detailImageContainer-main" style="width:auto;height:auto"></div><h1>第 1 集</h1>';
  const observer=new MutationObserver(()=>{if(episode.classList.contains('hide'))return;observer.disconnect();
   setTimeout(()=>episode.querySelector('.detailImageContainer-main').innerHTML='<div class="card"><img class="cardImage" src="/thumb.svg" style="width:240px;height:135px"></div>',150);});
  observer.observe(episode,{attributes:true,attributeFilter:['class']});
  const image=document.querySelector('#season [data-id="ep1"] img');image.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true}));window.opening=router.showItem({Id:'ep1',Type:'Episode'});return true;})()`);
 await evaluate('opening');
 const late=await evaluate(`({metric:TigerestHomeTransitions.last,flight:flights.at(-1),target:document.querySelector('#episode .detailImageContainer-main img').getBoundingClientRect().toJSON(),
  backdrop:document.querySelector('#episode .itemBackdrop').getBoundingClientRect().toJSON(),id:fixture.state.params.id})`);
 assert.equal(late.id,'ep1');
 assert.ok(late.metric.kind==='poster'&&!late.metric.fallback&&late.metric.landingErrorPx<2,'the thumbnail waits for the late main image: '+JSON.stringify(late.metric));
 assert.ok(near(late.flight.last,late.target)<2&&near(late.flight.last,late.backdrop)>20,'last poster frame covers the main image, not the backdrop: '+JSON.stringify({last:late.flight.last,target:late.target}));
 await evaluate('router.back()');
 console.log('episode motion fixture:',JSON.stringify({opened:opened.metric.landingErrorPx,returned:returned.metric.landingErrorPx,compact:compact.metric.landingErrorPx,compactReturn:back.metric.landingErrorPx,lateMain:late.metric.landingErrorPx}));
},{gpu:!routesOnly,visible:!routesOnly}).catch(error=>{console.error(error);process.exitCode=1;});
