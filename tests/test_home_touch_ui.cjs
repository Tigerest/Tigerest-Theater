// The home under a finger, on a phone-sized page: the first touch chooses,
// the second opens; a held finger changes a banner and never opens anything.
const assert=require('node:assert/strict'),path=require('node:path'),fs=require('node:fs'),withBrowser=require('./community_browser.cjs');
const shell=fs.readFileSync(path.resolve(__dirname,'../native/nativeshell.js'),'utf8');
const back=shell.slice(shell.indexOf('let clientMenu ='),shell.indexOf('function onClientMenuPointer('));
const root=path.resolve(__dirname,'..'),routes={
 '/':{type:'text/html',body:'<meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;background:#0b0d12}</style><div id="home"></div><script src="/data.js"></script><script src="/gallery.js"></script>'},
 '/data.js':{path:path.join(root,'native/homeData.js')},'/gallery.js':{path:process.env.TIGEREST_GALLERY_SOURCE||path.join(root,'native/homeGallery.js')},
 '/poster.svg':{type:'image/svg+xml',body:'<svg xmlns="http://www.w3.org/2000/svg" width="480" height="720"><rect width="480" height="720" fill="#79623b"/></svg>'}
};
for(const name of ['anime','movies','series','favorites','tigerest'])routes['/art/'+name+'.png']={type:'image/png',path:path.join(root,'native/home-art',name+'.png')};
withBrowser(routes,async({evaluate,call})=>{
 await evaluate('(()=>{'+back+'})()');
 await call('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
 await call('Emulation.setTouchEmulationEnabled',{enabled:true,maxTouchPoints:1});
 await call('Emulation.setEmulatedMedia',{features:[{name:'prefers-reduced-motion',value:'no-preference'}]});
 const result=await evaluate('('+ (async function(){
  let checks=0;
  const check=(value,message)=>{if(!value)throw Error(message);checks++;},sleep=ms=>new Promise(r=>setTimeout(r,ms));
  const wait=async(fn,label)=>{for(let i=0;i<300;i++){if(fn())return;await sleep(10);}throw Error('fixture not ready: '+label);};
  window.TigerestHomeMotion=null;
  const opened=[],api={serverId:()=> 'fixture',serverAddress:()=>location.origin,getCurrentUserId:()=> 'one',getUserViews:async()=>({Items:[{Id:'zero',Name:'动漫',CollectionType:'movies'},{Id:'one',Name:'电影',CollectionType:'movies'}]}),
   getResumableItems:async()=>({Items:[]}),getItems:async(user,q)=>q.Ids||q.IsFavorite||q.IsPlayed||!q.ParentId?{Items:[]}:({Items:Array.from({length:6},(_,i)=>({Id:q.ParentId+'-'+i,Type:'Movie',Name:'作品'+i,DateCreated:'2026-10-0'+(9-i),ImageTags:{Primary:'art'}}))}),getImageUrl:()=>location.origin+'/poster.svg'};
  const gallery=window.gallery=new TigerestHomeGallery(document.getElementById('home'),{apiProvider:()=>api,router:{showItem:item=>opened.push(item.Id)},openFavorites:()=>opened.push('favorites'),artBase:'/art'});
  await gallery.start();await wait(()=>gallery.root.classList.contains('tg-entered')&&gallery.rows.recent.cards.length,'home');
  clearInterval(gallery.timer); // Run the actual rotation tick at each gesture boundary below.
  const tap=node=>{node.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,pointerType:'touch',isPrimary:true}));window.dispatchEvent(new PointerEvent('pointerup',{pointerType:'touch',isPrimary:true}));node.click();};
  const folder=id=>gallery.libraryList.querySelector('[data-library-id="'+id+'"]'),cover=index=>gallery.rows.recent.list.children[index];
  check(gallery.rows.keep.empty.textContent.includes('看了一半')&&!gallery.rows.keep.empty.hidden,'an empty 继续观看 row says so');
  check(gallery.source==='recent'&&gallery.rows.recent.library.Id==='zero','with nothing to continue the big picture starts on the first folder');
  tap(folder('zero'));check(opened.at(-1)==='zero','the folder already shown opens on the first touch');opened.length=0;
  tap(folder('one'));check(opened.length===0,'the first touch on another folder does not route');
  await wait(()=>gallery.rows.recent.library?.Id==='one'&&gallery.cards[0]?.item.Id==='one-0','preview');
  tap(folder('one'));check(opened.at(-1)==='one','the second touch opens the folder');
  const count=opened.length;tap(cover(1));
  check(opened.length===count&&gallery.index===1,'the first touch on a poster chooses it');
  tap(cover(1));check(opened.at(-1)==='one-1'&&opened.length===count+1,'the second touch opens it');
  gallery.select(0,false);const before=opened.length;tap(cover(0));check(opened.length===before+1&&opened.at(-1)==='one-0','a poster the rotation chose opens on the first touch');
  // A native touch focuses the button before its click: that focus must not
  // turn the first touch on another folder into navigation.
  const other=folder('zero');other.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,pointerType:'touch',isPrimary:true}));other.focus();window.dispatchEvent(new PointerEvent('pointerup',{pointerType:'touch',isPrimary:true}));const beforeSwitch=opened.length;other.click();
  check(opened.length===beforeSwitch,'the first touch chooses despite the focus before it');
  await wait(()=>gallery.rows.recent.library?.Id==='zero','zero shown');
  gallery.rows.recent.more.click();check(opened.at(-1)==='zero','进入媒体库 follows the folder on show');
  check(gallery.rows.recent.moreText.textContent==='进入媒体库'&&!gallery.root.textContent.includes('再点'),'no second-touch instruction in the page');
  // A held finger opens the banner editor; lifting it opens nothing.
  const held=folder('one'),box=held.getBoundingClientRect(),beforeHold=opened.length;
  held.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,pointerType:'touch',isPrimary:true,clientX:box.left+10,clientY:box.top+10}));
  await wait(()=>gallery.root.querySelector('.tg-banner-editor[open]'),'editor');
  window.dispatchEvent(new PointerEvent('pointerup',{pointerType:'touch'}));held.click();
  check(opened.length===beforeHold,'the release of a long press opens nothing');
  const depth=history.length;
  check(tigerestClientMenuBack()===true,'native back closes the held banner editor');
  const list=gallery.folderMenu;list.open(gallery.root.querySelector('.tg-home-bar button,.tg-home-tools button')||held,add=>add('库',()=>{}));
  check(!list.menu.hidden&&tigerestClientMenuBack()===true&&list.menu.hidden,'native back closes the list of libraries');
  await wait(()=>!gallery.root.querySelector('.tg-banner-editor'),'editor dismissed');
  check(document.activeElement===held,'dismiss restores the folder focus');
  // A finger that moves is scrolling: no editor.
  held.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,pointerType:'touch',isPrimary:true,clientX:box.left+10,clientY:box.top+10}));
  window.dispatchEvent(new PointerEvent('pointermove',{pointerType:'touch',clientX:box.left+10,clientY:box.top+40}));
  await sleep(650);check(!gallery.root.querySelector('.tg-banner-editor'),'a moving finger never opens the editor');
  window.dispatchEvent(new PointerEvent('pointerup',{pointerType:'touch'}));
  // The edge arrows stay on a phone, inside the window and at least 44 px.
  const row=gallery.rows.recent,arrow=row.next.getBoundingClientRect();
  check(!row.next.disabled&&arrow.width>=44&&arrow.right<=innerWidth&&arrow.left>innerWidth-80,'the forward arrow sits at the right edge: '+JSON.stringify(arrow.toJSON()));
  cover(0).click();check(opened.at(-1)==='zero-0','mouse and keyboard activation stay immediate');
  // Once Chromium takes over panning it sends pointercancel while the finger
  // is still on the row. A rotation then would pull the row out from under it.
  document.activeElement.blur();
  const tick=()=>{const before=gallery.index;gallery.tick(gallery.generation);return gallery.index!==before;};
  for(const end of ['touchend','touchcancel']){
   const node=cover(1),finger=new Touch({identifier:1,target:node,clientX:200,clientY:600});
   const pointer=type=>node.dispatchEvent(new PointerEvent(type,{bubbles:true,pointerType:'touch',isPrimary:true,pointerId:1}));
   const touch=type=>node.dispatchEvent(new TouchEvent(type,{bubbles:true,touches:type==='touchstart'?[finger]:[],changedTouches:[finger]}));
   pointer('pointerdown');touch('touchstart');pointer('pointercancel');
   check(!tick(),'a held finger still pauses rotation after pointercancel until '+end);
   touch(end);
   check(tick(),end+' releases the rotation');
  }
  // Reordering replaces the drag source before dragend can bubble to the list.
  const from=folder('zero'),to=folder('one'),dataTransfer=new DataTransfer();
  const drag=(node,type)=>node.dispatchEvent(new DragEvent(type,{bubbles:true,cancelable:true,dataTransfer}));
  drag(from,'dragstart');drag(to,'dragover');
  check(!tick(),'dragging a folder pauses rotation');
  drag(to,'drop');drag(from,'dragend');
  check(gallery.libraryList.firstElementChild===folder('one')&&tick(),'a successful reorder resumes rotation');
  const order=()=>Array.from(gallery.libraryList.children,n=>n.dataset.libraryId).join(',');
  const after=order(),external=new DataTransfer();external.setData('text/plain','outside');
  for(const type of ['dragover','drop'])folder('one').dispatchEvent(new DragEvent(type,{bubbles:true,cancelable:true,dataTransfer:external}));
  check(order()===after,'a later external drop cannot move the old drag source again');
  // Each event is smaller than half a poster. Scroll snapping must not
  // consume all eight small increments individually.
  row.list.scrollLeft=0;
  for(let i=0;i<8;i++){
   row.list.dispatchEvent(new WheelEvent('wheel',{bubbles:true,cancelable:true,shiftKey:true,deltaY:22}));
   await sleep(20);
  }
  await sleep(350);
  check(row.list.scrollLeft>0,'small Shift+wheel deltas accumulate across snap points');
  // Native Back must consume only the top modal, without submitting the draft
  // or popping the route under the organizer.
  const arrange=gallery.root.querySelector('.tg-row-organize');
  arrange.click();
  const organize=gallery.root.querySelector('.tg-organize[open]'),priorOrder=gallery.libraries.map(l=>l.Id).join();
  organize.querySelector('[data-edit=show]').click();
  const edit=organize.querySelector('[data-edit=banner]');
  edit.click();
  await wait(()=>gallery.root.querySelector('.tg-banner-editor[open]'),'nested banner');
  check(tigerestClientMenuBack()===true&&organize.open,'back keeps the organizer open');
  await wait(()=>!gallery.root.querySelector('.tg-banner-editor'),'nested editor dismissed');
  check(document.activeElement===edit,'focus returns to the image in the organizer');
  check(tigerestClientMenuBack()===true,'second back closes the organizer');
  await wait(()=>!gallery.root.querySelector('.tg-organize'),'organizer dismissed');
  check(document.activeElement===arrange&&gallery.libraries.map(l=>l.Id).join()===priorOrder,'cancel preserves the list and returns focus');
  check(history.length===depth&&tigerestClientMenuBack()===false,'native navigation resumes with no extra history entries');
  // Empty and temporarily unavailable libraries have no poster to select.
  // The second touch must still enter the folder, even after a hero fallback.
  const items=api.getItems;
  for(const id of ['one','zero']){
   api.getItems=async(user,q,signal)=>{
    if(q.ParentId!==id)return items(user,q,signal);
    if(id==='zero')throw Error('offline');
    return {Items:[]};
   };
   gallery.forget();
   const before=opened.length;
   tap(folder(id));
   await wait(()=>row.library.Id===id&&!row.loading,'unavailable folder');
   check(!row.cards.length&&opened.length===before&&row.failed===(id==='zero'),'first touch tries to preview '+id);
   tap(folder(id));
   check(opened.length===before+1&&opened.at(-1)===id,'second touch enters '+id+' without a preview');
  }
  gallery.destroy();return {checks,navigation:opened};
 }).toString()+')()');assert.equal(result.checks,35);console.log('touch/gallery checks:',JSON.stringify(result));
},{gpu:true,visible:true,settings:{appearance:{motion:'full'}}}).catch(error=>{console.error(error);process.exitCode=1;});
