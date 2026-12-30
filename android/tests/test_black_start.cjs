// A film starts in black: the page goes dark at the press, the first picture comes out of the dark, and every way out ends it.
// SCENES=quick,slow,... picks some; RECORD=<folder> keeps a recording of each. Needs test-artifacts/playback-fixture.mp4 (LENGTH: its seconds).
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),{spawn}=require('node:child_process');
const {run,delay,adb,serial}=require('./cdp.cjs');
// The words all clients share: a line for the start, the same one to the end, and below it what is waited for.
const words=JSON.parse(fs.readFileSync(path.resolve(__dirname,'../../tests/fixtures/wait-words.json'),'utf8')),opened=d=>words.opening.indexOf(d.controls.loadingLabel.split('\n')[0]),says=(d,key)=>d.controls.loadingLabel.includes(words.soon[key]+'\n'+words.leave.replace('{leave}',words.leaveWays.phone));
const media=path.resolve(__dirname,'../test-artifacts/playback-fixture.mp4'),LENGTH=Number(process.env.LENGTH||60),only=process.env.SCENES?.split(','),record=process.env.RECORD;
const page='background:linear-gradient(160deg,#5b8def,#f2a65a 60%,#e94f64);height:200vh;margin:0;padding:48px 24px;color:#fff;font:600 28px sans-serif';
require('./media_fixture.cjs')(async({c,url})=>{
 const info=()=>c.evaluate('api.system.debugInformation()'),results=[];
 const until=async(test,message,ms=12000)=>{const from=Date.now();let d;while(Date.now()-from<ms){d=await info();if(test(d))return d;await delay(60);}throw Error(message+': '+JSON.stringify({start:d.start,active:d.active,shown:d.videoVisible,label:d.controls.loadingLabel}));};
 const back=()=>run('shell','input','keyevent','4');
 const plays=d=>d.active&&d.videoVisible&&!d.start.waiting&&d.start.darkness===0&&!d.controls.opening;
 const away=d=>!d.active&&!d.videoVisible&&!d.start.waiting&&d.start.darkness===0;
 if(/^emulator-/.test(serial))await c.evaluate(`api.settings.setValue('video','hardwareDecoding','disabled')`);
 // Emby's order: the request, the server's answer after some time, then play() of the shared player script.
 await c.evaluate(`(()=>{document.body.style.cssText=${JSON.stringify(page)};document.body.innerHTML='<h1>页面</h1>'+'<p>一行文字</p>'.repeat(30);
  const store=new Map([['tigerest-mpv-volume-v2',100]]),heard=new Map();window.happened=[];window.dialogs=0;
  const events={on:(t,n,f)=>heard.set(n,f),off(){},trigger:(t,n)=>{if(n!=='timeupdate')happened.push(n);}};
  window.TigerestFaultReports={record(){},setPlayback(){}};
  window.vp=new window._mpvVideoPlayer({events,requests:{},loading:{show(){},hide(){}},appRouter:{showVideoOsd(){}},globalize:{translate:v=>v},appHost:{},appSettings:{get:k=>store.get(k),set:(k,v)=>store.set(k,v)},
   confirm:async()=>{dialogs++;throw Error('declined');},dashboard:{default:{setBackdropTransparency(){}}},connectionManager:{getApiClient:()=>null}});
  window.press=(file,{wait=100,id='film-'+file,at=0,ask=true}={})=>{happened.length=0;const item={Id:id,Name:'片子 '+id,MediaType:'Video',Type:'Movie'};
   if(ask)heard.get('playbackrequest')({},vp,{NowPlayingItem:item});
   setTimeout(()=>vp.play({url:${JSON.stringify(url)}+'/'+file,playMethod:'DirectStream',fullscreen:true,playerStartPositionTicks:at*1e7,item,mediaSource:{Id:id,DefaultSubtitleStreamIndex:null,DefaultAudioStreamIndex:0,MediaStreams:[]}}).catch(()=>{}),wait);};
  return true;})()`);
 const press=(file,options={})=>c.evaluate(`(press(${JSON.stringify(file)},${JSON.stringify(options)}),true)`);
 const leave=async()=>{if((await info()).videoVisible)back();await until(away,'the page is back');await delay(500);};
 // The line of a start that is given up at once; the next start has the one after it.
 const sayings=async()=>{await c.evaluate(`api.player.expectPlayback(true)`);const d=await until(d=>d.start.darkness===1,'dark');await c.evaluate(`api.player.expectPlayback(false)`);await until(away,'the page is back',1500);return opened(d);};
 const scenes={
  async quick(){await press('film.mp4');await until(d=>d.start.waiting,'dark at the press',2000);await until(plays,'the picture comes');await delay(700);},
  // The place it was left at is the first picture, not the beginning of the file.
  async place(){await press('film.mp4',{at:9});const d=await until(plays,'the picture comes');assert.ok((await c.evaluate('api.player.getPosition()'))>=8900);await delay(700);},
  async slow(){const before=await sayings();await press('film.mp4',{wait:6000});await delay(1200);let d=await info();const line=opened(d);assert.deepEqual([d.start.waiting,d.start.darkness,d.videoVisible,d.controls.loadingLabel],[true,1,false,words.opening[line]]);
   assert.equal(line,(before+1)%words.opening.length,'the next line of the list');
   d=await until(d=>says(d,'asked'),'says what it waits for',5000);assert.equal(opened(d),line,'and keeps its line');await until(plays,'the picture comes');await delay(700);},
  async never(){await press('never.mp4');await until(d=>d.active&&says(d,'server'),'says what it waits for');back();await until(away,'the page is back',2000);await delay(400);},
  // Given up while the server was asked: the film does not open when the answer comes.
  async back(){await press('film.mp4',{wait:2500});await delay(1000);assert.equal((await info()).start.darkness,1);back();await until(away,'the page is back',1500);
   for(let i=0;i<30;i++){const d=await info();assert.ok(!d.videoVisible&&!d.start.waiting,'nothing opens any more');await delay(100);}assert.equal((await info()).active,false);
   await press('film.mp4');await until(plays,'another press plays');},
  async early(){await press('film.mp4',{wait:2500});await delay(120);back();await until(away,'the page is back',1500);await delay(3000);assert.equal((await info()).active,false);},
  async broken(){await press('broken.mp4');await until(d=>d.start.waiting,'dark at the press',2000);await until(away,'the page is back');await delay(400);},
  async lost(){await c.evaluate(`api.player.expectPlayback(true)`);await until(d=>d.start.darkness===1,'dark');await c.evaluate(`api.player.expectPlayback(false)`);await until(away,'the page is back',1500);},
  // A server that never answers: after 75 seconds the page is back, and the film does not open any more. Only when it is named, for it takes its time.
  async silent(){if(!only?.includes('silent'))return;const from=Date.now();await press('film.mp4',{wait:79000});await until(d=>d.start.darkness===1,'dark');await delay(70000);assert.equal((await info()).start.waiting,true,'still waited for');
   await until(away,'the page is back',9000);const took=Date.now()-from;assert.ok(took>74000&&took<78500,'after 75 s, not '+took);
   for(let i=0;i<50;i++){const d=await info();assert.ok(!d.videoVisible&&!d.start.waiting,'nothing opens any more');await delay(100);}await press('film.mp4');await until(plays,'another press plays');},
  async jump(){await press('film.mp4');await until(plays,'the picture comes');await c.evaluate('api.player.seekTo(12000)');for(let i=0;i<25;i++){assert.equal((await info()).start.waiting,false,'no black in mid-film');await delay(80);}},
  async quality(){await press('film.mp4',{id:'one'});await until(plays,'the picture comes');await delay(600);await press('film.mp4?low',{id:'one',ask:false,at:5});let dark=false;for(let i=0;i<40;i++){dark||=(await info()).start.waiting;await delay(60);}assert.equal(dark,false,'another quality needs no black');await until(plays,'it goes on');},
  // One ends, the page asks for the next.
  async next(){const queue=`[{PlaylistItemId:'p1',Id:'n1',Name:'一',IndexNumber:1,Type:'Episode'},{PlaylistItemId:'p2',Id:'n2',Name:'二',IndexNumber:2,Type:'Episode'}]`;await c.evaluate(`api.player.setWebPlaylist(${queue},'p1')`);await press('film.mp4',{id:'n1',at:LENGTH-4});await until(plays,'the picture comes');
   await c.evaluate(`(()=>{const timer=setInterval(()=>{if(happened.includes('stopped')){clearInterval(timer);api.player.setWebPlaylist(${queue},'p2');setTimeout(()=>press('film.mp4',{id:'n2',wait:900}),250);}},20);return true})()`);
   await until(d=>!d.active,'the first one ends',20000);let page=false;for(let i=0;i<60;i++){const d=await info();if(plays(d))break;page||=d.start.overPage;await delay(50);}assert.equal(page,false,'the page is not seen between two episodes');await until(plays,'the second one plays');await c.evaluate(`api.player.setWebPlaylist([],'')`);},
  async home(){await press('film.mp4',{wait:5000});await delay(1200);run('shell','input','keyevent','3');await delay(1500);run('shell','am','start','--activity-reorder-to-front','-n','top.tigerest.theater.debug/top.tigerest.theater.MainActivity');await delay(900);
   assert.equal((await info()).start.waiting,true,'still waited for');await until(plays,'the picture comes');},
  async small(){await press('stall.mp4');await until(d=>d.active&&d.start.darkness===1,'dark');await delay(400);run('shell','input','keyevent','3');await delay(3500);const d=await info();assert.ok(d.smallWindow.active&&d.start.waiting&&d.controls.loadingLabel,'the small window has the sign too');release();await delay(2500);assert.equal((await info()).start.waiting,false);
   run('shell','am','start','--activity-reorder-to-front','-n','top.tigerest.theater.debug/top.tigerest.theater.MainActivity');await until(d=>plays(d)&&!d.smallWindow.active,'the player is back');await delay(800);},
  // Unfolded while the server is asked, folded while the film is loaded.
  async fold(){if(!/^emulator-/.test(serial))return;const size=(...a)=>{run('shell','wm','size',...a);run('shell','wm','density',a[0]==='reset'?'reset':'390');};
   try{await press('film.mp4',{wait:3500});await delay(900);size('2076x2152');await delay(1500);let d=await info();assert.deepEqual([d.start.waiting,d.start.darkness,d.width],[true,1,2076],'dark on the other screen too');
    await until(plays,'the picture comes');d=await info();assert.equal(d.videoBounds.right-d.videoBounds.left,2076);await delay(300);back();await until(away,'the page is back');
    await press('stall.mp4');await until(d=>d.active&&d.start.darkness===1,'dark');size('reset');await delay(1500);d=await info();assert.equal(d.start.waiting,true,'still dark');release();await until(plays,'the picture comes');await delay(500);
    d=await info();assert.ok(d.width>d.height&&d.videoBounds.right-d.videoBounds.left===d.width,'the phone lies on its side');}finally{size('reset');}},
  async music(){await c.evaluate(`api.player.load(${JSON.stringify(url)}+'/film.mp4',{autoplay:true},{type:'music',metadata:{Name:'歌'}},1,-1)`);for(let i=0;i<20;i++){const d=await info();assert.ok(!d.start.waiting&&!d.videoVisible,'music has no black');await delay(80);}await c.evaluate('api.player.stop()');},
  async still(){run('shell','settings','put','global','animator_duration_scale','0');try{await delay(300);await press('film.mp4',{wait:1500});await delay(400);assert.equal((await info()).start.darkness,1,'black at once');await until(plays,'the picture comes');await delay(500);back();await until(away,'the page is back');}finally{run('shell','settings','put','global','animator_duration_scale','1');}},
 };
 for(const [name,scene]of Object.entries(scenes)){
  if(only&&!only.includes(name))continue;
  let film;if(record){film=spawn(adb,['-s',serial,'shell',`screenrecord --bit-rate 16M --time-limit 14 /data/local/tmp/${name}.mp4`],{windowsHide:true,stdio:'ignore'});await delay(1200);}
  released=false;
  try{await scene();await delay(300);await leave();results.push(name);console.log('ok',name);}
  finally{if(film){try{run('shell','pkill','-INT','screenrecord');}catch{}await new Promise(r=>film.exitCode===null?film.on('exit',r):r());await delay(300);fs.mkdirSync(record,{recursive:true});run('pull',`/data/local/tmp/${name}.mp4`,path.join(record,name+'.mp4'));run('shell','rm',`/data/local/tmp/${name}.mp4`);}}
 }
 console.log(JSON.stringify({passed:true,results}));
},(req,res)=>{
 const name=req.url.split('?')[0];
 if(name==='/never.mp4')return true; // accepted, never answered
 if(name==='/broken.mp4'){res.writeHead(404);res.end();return true;}
 if(name==='/stall.mp4'&&!released){held.push([req,res]);return true;}
 if(name==='/film.mp4'||name==='/stall.mp4'){send(req,res);return true;}
 return false;
}).catch(e=>{console.error(e);process.exitCode=1;});
const held=[];let released=false;
function release(){released=true;for(const [req,res]of held.splice(0))if(!res.destroyed)send(req,res);}
function send(req,res){const total=fs.statSync(media).size,m=/bytes=(\d+)-(\d*)/.exec(req.headers.range||''),start=m?+m[1]:0,end=m&&m[2]?Math.min(+m[2],total-1):total-1;
 if(start>=total){res.writeHead(416);res.end();return;}
 res.writeHead(m?206:200,{'Content-Type':'video/mp4','Accept-Ranges':'bytes','Content-Length':end-start+1,...(m?{'Content-Range':`bytes ${start}-${end}/${total}`}:{})});fs.createReadStream(media,{start,end}).pipe(res);}
