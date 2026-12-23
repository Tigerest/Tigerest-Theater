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
  // change. The return dissolves whether or not the episode's card is shown.
  // Use the real transition (including the input shield), even on software renderers.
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
    const back={from,to:stack.at(-1),elapsed:performance.now()-start,kind:renderer.last.kind,fallback:renderer.last.fallback,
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
 for(const {state,elapsed,fallback,...result} of actual.resumeReturns){
  assert.deepEqual(result,{from:'ep1',to:'series',kind:'dissolve',blocked:false,wall:'wall',scroll:160},state);
  assert.ok(elapsed<1500,'The input shield is gone after '+elapsed+' ms ('+state+')');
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
 // Episodes change over in place: the page on show fades while the next one is
 // already under it. No thumbnail flies, and no frame is without a page.
 const change=async(act,label)=>{
  const result=await evaluate(`(async()=>{
   let running=true,frames=0,empty=0;const visible=node=>!!node&&!node.classList.contains('hide')&&Number(getComputedStyle(node).opacity)>.9;
   const watch=()=>{if(!running)return;frames++;
    const layer=document.querySelector('.tigerest-motion-layer'),covered=layer&&[...layer.querySelectorAll('*')].some(node=>Number(getComputedStyle(node).opacity)>.9&&node.getBoundingClientRect().width>=innerWidth-1);
    if(!covered&&![...document.querySelectorAll('.page')].some(visible))empty++;
    requestAnimationFrame(watch);};
   requestAnimationFrame(watch);
   ${act};
   await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));running=false;
   return {frames,empty,metric:TigerestHomeTransitions.last,flights:flights.length,busy:TigerestHomeTransitions.busy,id:fixture.state.params.id,entry:TigerestHomeMotion.entry?.itemId??null,
    leaks:document.querySelectorAll('.tigerest-motion-layer,.tigerest-motion-poster,.tigerest-motion-input,[data-tigerest-poster-held]').length};})()`);
  assert.equal(result.metric.kind,'dissolve',label+': '+JSON.stringify(result.metric));
  assert.ok(!result.metric.fallback,label+' needs no way out: '+result.metric.fallback);
  assert.equal(result.flights,0,label+' flies no thumbnail');assert.equal(result.leaks,0,label+' leaves no layer');assert.equal(result.busy,false);
  assert.ok(result.frames>3&&result.empty===0,label+' never shows an empty screen: '+result.empty+' of '+result.frames);
  return result;
 };
 const press=id=>`const image=document.querySelector('#season [data-id="${id}"] img');image.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true}));await router.showItem({Id:'${id}',Type:'Episode'})`;
 const opened=await change(press('ep2'),'opening an episode');assert.equal(opened.id,'ep2');assert.equal(opened.entry,'ep2');
 const returned=await change('await router.back()','back to the series');assert.equal(returned.id,'series');assert.equal(returned.entry,null,'a series page opened elsewhere gets no return of its own');
 // Without the main image (narrow Emby pages) it is the same change.
 await evaluate(`document.querySelector('#episode .detailImageContainer').style.display='none';true`);
 const compact=await change(press('ep1'),'opening an episode on a narrow page');assert.equal(compact.id,'ep1');
 const back=await change('await router.back()','back from a narrow page');assert.equal(back.id,'series');
 console.log('episode motion fixture:',JSON.stringify([opened,returned,compact,back].map(({metric,frames})=>({totalMs:Math.round(metric.totalMs),frames}))));
},{gpu:!routesOnly,visible:!routesOnly,settings:{appearance:{motion:'full'}}}).catch(error=>{console.error(error);process.exitCode=1;});
