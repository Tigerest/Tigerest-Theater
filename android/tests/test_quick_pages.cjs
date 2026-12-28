// Run against a disposable emulator. The server and all model traffic stay on loopback.
const assert=require('node:assert/strict');
const withBrowser=require('./android_browser.cjs');
const {run,delay,ownDanmakuServer}=require('./cdp.cjs');
const path=require('node:path');
const routes={'/':{type:'text/html; charset=utf-8',body:'<!doctype html><meta name="viewport" content="width=device-width"><body>Web fallback</body>'}};
for(const art of ['anime','movies','series','sky'])routes['/'+art+'.png']={type:'image/png',path:path.resolve(__dirname,'../../native/home-art/'+art+'.png')};
if(process.env.QUICK_MEDIA)routes['/clip.mp4']={type:'video/mp4',path:process.env.QUICK_MEDIA};

(async()=>{
 assert.match(process.env.ANDROID_SERIAL || '', /^emulator-\d+$/, 'Use a disposable Android emulator');
 if(process.env.QUICK_MEDIA){
  run('shell','am','force-stop','top.tigerest.theater.debug');
  require('./tutorial_fixture.cjs')();
 }
 await withBrowser(routes, async({evaluate,url})=>{
  const attach=await evaluate(`(async()=>{
    await window.TigerestNativePages.ready;
    await new Promise(r=>setTimeout(r,1500));
    const native=api.nativePages;
    if (!native) return {accepted:false,reason:'no api'};
    const result=await new Promise(resolve=>native.attach({kind:'emby',protocol:1,origin:location.origin,
      methods:['home.start','home.go','home.library','wall.ready','work.start','menu','ui','open','anchors','home.folder']},resolve));
    if(!result.accepted)return result;
    const epoch=result.epoch;
    window.feed=(name,body)=>native.publish(epoch,name,JSON.stringify(body));
    window.requests=[];
    native.requested.connect((from,id,method,json)=>{
      if(from===epoch){window.requests.push([method,json]);native.answer(from,id,true,'{}');}
    });
    feed('session',{signedIn:true,key:'demo',serverName:'离线测试'});
    feed('prefs',{motion:'off'});
    feed('view',{name:'home'});
    return result;
  })()`);
  assert.equal(attach.accepted,true,JSON.stringify(attach));
  // visible: the page has the touches. drawn: it is to be seen, also under a window of the web page.
  async function visible(expected,drawn=expected){
   for(let i=0;i<45;i++){
    const state=await evaluate('api.system.systemInformation()');
    if(state.nativePagesVisible===expected&&state.nativePagesDrawn===drawn)return;
    await delay(100);
   }
   throw Error('Qt Quick visibility did not become '+expected+', drawn '+drawn);
  }
  await visible(true);
  await evaluate(`(()=>{
    feed('bar',{folders:[{id:'a',name:'动画'},{id:'b',name:'电影'}]});
    const cards=['anime','movies','series','sky'].map((art,i)=>{
      const poster=location.origin+'/'+art+'.png',name=['晴空来信','越过群星','晚风','月色'][i];
      return {id:art,name,type:'Movie',poster,line:'2026',label:name,percent:0,hero:{
       kicker:'最近添加',title:name,subtitle:'2026 · 动画',overview:'小城的夏天，和一场特别的旅行。',
       art:poster,wide:true,label:name,primary:{act:'detail',text:'查看详情',icon:'play'}}};
    });
    feed('home.row',{state:'ready',reason:'start',row:'keep',library:{id:'a',name:'动画'},title:'继续观看',sticker:'reel',ids:cards.map(c=>c.id),cards});
    feed('home.status',{state:'ready',hero:'keep'});
    feed('home.folders',{reason:'start',items:[{id:'a',name:'动画',label:'动画',art:'anime',visible:true},{id:'b',name:'电影',label:'电影',art:'movies',visible:true}]});
    feed('home.today',{state:'ready',title:'今日放送',items:[{key:'1',title:'移动端测试',time:'12:00',number:'第 1 集',tone:'new',id:'test',type:'Episode'}]});
  })()`);
  await delay(2300);
  if(process.env.QUICK_CAPTURE){run('shell','screencap','-p','/data/local/tmp/quick.png');run('pull','/data/local/tmp/quick.png',process.env.QUICK_CAPTURE);}
  assert.ok((await evaluate("requests")).some(([name])=>name==='home.start'));
  assert.equal((await evaluate('api.system.systemInformation()')).nativePagesPaced,true,'Qt draws when the screen asks for it');
  await evaluate("feed('overlay',{open:true,input:true,why:'settings'})"); await visible(false,true);
  await evaluate("feed('overlay',{open:false})"); await visible(true);
  await evaluate("feed('view',{name:'wall',libraryId:'a'})"); await visible(true);
  await evaluate("feed('view',{name:'schedule',libraryId:'a'})"); await visible(true);
  await evaluate("feed('view',{name:'item',itemId:'1',itemType:'Episode'})"); await visible(true);
  await evaluate("feed('view',{name:'search'})"); await visible(false);
  await evaluate("feed('view',{name:'home'})"); await visible(true);
  await evaluate("window.handledBack=false;window.tigerestClientMenuBack=()=>{window.handledBack=true;return true};void 0");
  run('shell','input','keyevent','4');
  for(let i=0;i<30&&!(await evaluate("window.handledBack"));i++)await delay(100);
  assert.equal(await evaluate("window.handledBack"),true,'Qt delegates unhandled back to WebView');
  // A keyboard, a pad or a remote: Tab and the arrows walk, Enter opens, Escape goes back.
  const before=await evaluate("window.handledBack=false;requests.length");
  for(const key of ['61','20','66']){run('shell','input','keyevent',key);await delay(250);}
  for(let i=0;i<30&&await evaluate("requests.length")<=before;i++)await delay(100);
  const asked=await evaluate(`requests.slice(${before})`);
  assert.ok(asked.some(([name])=>name==='home.library'),'Enter opens the library the keys chose: '+JSON.stringify(asked));
  await evaluate("feed('view',{name:'home'})"); await visible(true);
  run('shell','input','keyevent','111');
  for(let i=0;i<30&&!(await evaluate("window.handledBack"));i++)await delay(100);
  assert.equal(await evaluate("window.handledBack"),true,'Escape goes back');
  // The tour asks where things are. A finger put there by the web page's own measure meets them.
  // It asks for its stop first, as onboardingTour.js does: on a screen on its side the libraries are further down.
  async function touchLibrary(when){
   await evaluate("requests.length=0;feed('overlay',{open:true,input:true,why:'tour'});feed('tour',{at:'libraries'})");
   let place;
   for(let i=0;i<40&&!place;i++){await delay(100);place=await evaluate("requests.filter(([name])=>name==='anchors').map(([,json])=>JSON.parse(json).libraries).filter(Boolean).pop()");}
   assert.ok(place&&place.w>100&&place.h>30,when+': the tour is told where the libraries are');
   const top=await evaluate("tigerestWindowMetrics.safeInsets.top"),density=await evaluate("tigerestWindowMetrics.density");
   assert.ok(place.y>top,when+': measured from the top of the window');
   await evaluate("feed('overlay',{open:false})"); await visible(true);
   // The upper left corner of the block is the first library: a touch chooses it, or opens it when it was chosen before.
   run('shell','input','tap',...[place.x+40,place.y+18].map(value=>String(Math.round(value*density))));await delay(600);
   assert.ok((await evaluate("requests")).some(([name,json])=>/^home\.(folder|library)$/.test(name)&&JSON.parse(json).id==='a'),when+': a touch meets the library: '+JSON.stringify((await evaluate("requests")).map(([name])=>name)));
  }
  await touchLibrary('at first');
  // A fold and a projector add a display, and the window gets another size. That does not make the pages larger.
  const [,wide,high]=run('shell','wm','size').match(/(\d+)x(\d+)\s*$/).map(Number);
  try {
   run('shell','settings','put','global','overlay_display_devices','720x1280/320');await delay(1500);
   run('shell','wm','size',`${wide}x${Math.round(high*.8)}`);await delay(2000);
   await touchLibrary('with a second display');
  } finally {
   run('shell','settings','delete','global','overlay_display_devices');
   run('shell','wm','size','reset');
  }
  await delay(2000);
  await touchLibrary('alone again');
  if(process.env.QUICK_MEDIA){
   const restore=await ownDanmakuServer({evaluate},url);
   const hardware=await evaluate("api.settings.value('video','hardwareDecoding')");
   try {
    await evaluate("api.settings.setValue('video','hardwareDecoding','enabled')");
    for(let iteration=0;iteration<2;iteration++){
     await evaluate(`api.player.load('${url}/clip.mp4',{autoplay:true,startMilliseconds:0},{type:'video',metadata:{Id:'quick',Name:'本地测试'},headers:{}},1,-1)`);
     await visible(false);
     for(let i=0;i<60&&await evaluate('api.player.getPosition()')<800;i++)await delay(100);
     assert.ok(await evaluate('api.player.getPosition().then(p=>p>=800)'), 'mpv advances');
     assert.equal((await evaluate('api.system.systemInformation()')).videoVisible,true);
     await evaluate('api.player.stop()');
     await visible(true);
     assert.equal((await evaluate('api.system.systemInformation()')).videoVisible,false);
     await delay(600);
    }
    console.log('mpv decoded the local test pattern and returned to Qt Quick twice');
   } finally {
    await restore({evaluate});
    await evaluate(`api.settings.setValue('video','hardwareDecoding',${JSON.stringify(hardware)})`).catch(()=>{});
   }
  }
  for(const enabled of [false,true]){
   await evaluate(`void api.settings.setValue("main","nativePages",${enabled})`);
   let status;
   for(let i=0;i<80;i++){
    await delay(100);
    status=await evaluate("document.readyState==='complete'&&window.api&&[!!api.nativePages,!!window.TigerestNativePages]")
     .catch(()=>null);
    if(status&&status[0]===enabled&&status[1]===enabled)break;
   }
   assert.deepEqual(status,[enabled,enabled],'document switches rendering mode');
  }
  console.log('Android Qt Quick view: attach, home, requests, overlay, wall, schedule, detail, web, back, keys, a second display and settings OK');
 });
})().catch(error=>{console.error(error);process.exitCode=1;});
