// The player turns the screen: debug package on a phone or an emulator, generated clips, ffmpeg on PATH.
// Tilting needs an emulator (adb emu sensor); the large screen is simulated there with wm size.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),http=require('node:http');
const {execFileSync}=require('node:child_process');
const {connect,run,delay,ownDanmakuServer,cdpPort}=require('./cdp.cjs');
const emulator=/^emulator-/.test(process.env.ANDROID_SERIAL||'');
const folder=path.resolve(__dirname,'../test-artifacts');fs.mkdirSync(folder,{recursive:true});
const clip=(name,...args)=>{const file=path.join(folder,name);if(!fs.existsSync(file))execFileSync('ffmpeg',['-v','error','-y',...args,file]);return file;};
const picture=size=>['-f','lavfi','-i',`testsrc2=size=${size}:rate=30:duration=60`,'-f','lavfi','-i','sine=frequency=330:duration=60','-c:v','libx264','-preset','veryfast','-pix_fmt','yuv420p','-c:a','aac','-shortest'];
const wide=clip('rotation-wide.mp4',...picture('1280x720'));
const files={'/wide.mp4':wide,'/tall.mp4':clip('rotation-tall.mp4',...picture('720x1280')),
 // A phone clip: stored 16:9 with a quarter turn.
 '/turned.mp4':clip('rotation-turned.mp4','-display_rotation','90','-i',wide,'-c','copy'),
 '/song.m4a':clip('rotation-song.m4a','-f','lavfi','-i','sine=frequency=440:duration=20','-c:a','aac')};
const LANDSCAPE=6,PORTRAIT=1,SYSTEM=-1;
(async()=>{
 const server=http.createServer((req,res)=>{
  const file=files[req.url];
  if(!file){res.setHeader('Content-Type','text/html; charset=utf-8');res.end('<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><script src="apploader.js" defer></script><body style="background:#101010;color:white">旋转验收');return;}
  const total=fs.statSync(file).size,m=/bytes=(\d+)-(\d*)/.exec(req.headers.range||''),start=m?+m[1]:0,end=m?.[2]?Math.min(+m[2],total-1):total-1;
  if(start>=total){res.writeHead(416);res.end();return;}
  res.writeHead(m?206:200,{'Content-Type':file.endsWith('m4a')?'audio/mp4':'video/mp4','Accept-Ranges':'bytes','Content-Length':end-start+1,...(m?{'Content-Range':`bytes ${start}-${end}/${total}`}:{})});fs.createReadStream(file,{start,end}).pipe(res);
 });
 await new Promise(r=>server.listen(0,'127.0.0.1',r));const port=server.address().port,url='http://127.0.0.1:'+port;
 const auto=run('shell','settings','get','system','accelerometer_rotation'),user=run('shell','settings','get','system','user_rotation');
 const tilt=vector=>run('emu','sensor','set','acceleration',vector);
 const results={device:run('shell','getprop','ro.product.model'),sdk:run('shell','getprop','ro.build.version.sdk')};let c,restoreDanmaku;
 try{
  // The rotation lock is on and the system is in portrait, the case the player has to overrule.
  run('shell','settings','put','system','accelerometer_rotation','0');run('shell','settings','put','system','user_rotation','0');
  // A fresh emulator covers the first full screen with its own explanation.
  if(emulator){tilt('0:9.8:0');run('shell','settings','put','secure','immersive_mode_confirmations','confirmed');}
  run('reverse','tcp:'+port,'tcp:'+port);run('shell','am','force-stop','top.tigerest.theater.debug');require('./tutorial_fixture.cjs')();
  run('shell','am','start','-n','top.tigerest.theater.debug/top.tigerest.theater.MainActivity','--es','url',url);
  c=await connect();
  const info=()=>c.evaluate('api.system.debugInformation()');
  const wait=async(test,message,ms=8000)=>{for(const end=Date.now()+ms;;await delay(80)){let d;try{d=await info();}catch{}if(d&&test(d))return d;if(Date.now()>end)throw Error(message+': '+JSON.stringify(d&&{width:d.width,height:d.height,requested:d.requestedOrientation,rotation:d.displayRotation,active:d.active,visible:d.videoVisible}));}};
  for(let i=0;i<150&&!await c.evaluate('!!window.api&&document.readyState==="complete"');i++)await delay(100);
  // An emulator's own H.264 decoder hangs now and then, also without turning; the turning is what is checked here.
  if(emulator)await c.evaluate(`api.settings.setValue('video','hardwareDecoding','disabled')`);
  restoreDanmaku=await ownDanmakuServer(c,url);
  const load=(name,type='video')=>c.evaluate(`api.player.load('${url}/${name}',{autoplay:true},{type:'${type}',metadata:{Name:'${name}'}},1,-1)`);
  const playing=d=>d.videoVisible&&!d.controls.loading;
  const wideScreen=d=>d.width>d.height,tallScreen=d=>d.height>d.width;
  const button=async label=>{
   let d=await info();if(!d.controlsVisible){run('shell','input','tap',String(d.width/2|0),String(d.height/2|0));d=await wait(x=>x.controlsVisible,'controls');}
   const b=d.controls.buttons.find(x=>x.label===label);assert.ok(b,'button '+label+' in '+d.controls.buttons.map(x=>x.label));
   assert.ok(b.width/d.density>=47&&b.height/d.density>=47,'48 dp target');assert.ok(b.left>=d.safeContent.left-1&&b.right<=d.safeContent.right+1,'inside the safe area');
   run('shell','input','tap',String((b.left+b.right)/2|0),String((b.top+b.bottom)/2|0));
  };
  const watch=async(ms,test,message)=>{for(const end=Date.now()+ms;Date.now()<end;await delay(60))assert.ok(test(await info()),message);};
  let d=await wait(x=>tallScreen(x)&&x.requestedOrientation===SYSTEM,'browsing starts in portrait');
  assert.equal(d.automaticRotation,false);

  let started=Date.now();await load('wide.mp4');
  await wait(x=>wideScreen(x)&&x.requestedOrientation===LANDSCAPE,'a video turns the locked phone to landscape');results.landscapeMs=Date.now()-started;
  await wait(playing,'the video plays');results.startedMs=Date.now()-started;
  // A tap that meets the controls just as they hide would only bring them back.
  await wait(x=>!x.controlsVisible,'the controls hide');await button('竖屏');await wait(x=>tallScreen(x)&&x.requestedOrientation===PORTRAIT,'the button turns to portrait');
  await delay(600);await button('横屏');await wait(x=>wideScreen(x)&&x.requestedOrientation===LANDSCAPE,'and back');

  if(emulator){
   const side=async vector=>{tilt(vector);await delay(1800);const x=await info();assert.ok(wideScreen(x),'tilting never leaves landscape');return x.displayRotation;};
   const one=await side('9.8:0:0'),other=await side('-9.8:0:0');assert.notEqual(one,other,'tilting swaps the landscape side');assert.deepEqual([one,other].sort(),[1,3]);
   await side('0:9.8:0');results.tilt=true;
  }

  // The controls stay up while paused: the player has to be at rest then, not laying itself out again and again.
  await c.evaluate("window.changes=0;addEventListener('tigerest-window-changed',()=>window.changes++);api.player.pause()");await wait(x=>x.paused,'pause');
  d=await info();if(!d.controlsVisible)run('shell','input','tap',String(d.width/2|0),String(d.height/2|0));await wait(x=>x.controlsVisible,'controls while paused');await delay(2000);
  const restless=await c.evaluate('window.changes');await delay(2000);results.windowChangesAtRest=await c.evaluate('window.changes')-restless;assert.ok(results.windowChangesAtRest<10,'at rest: '+results.windowChangesAtRest);
  await c.evaluate('api.player.play()');await wait(x=>!x.paused,'plays on');

  // The next episode: the page stops one and asks the server for the other.
  await c.evaluate('api.player.stop()');await watch(1500,wideScreen,'the screen does not turn between two episodes');await load('wide.mp4');await wait(playing,'next episode');
  await watch(800,wideScreen,'nor when the next one starts');
  await button('竖屏');await wait(tallScreen,'portrait chosen');
  await c.evaluate('api.player.stop()');await delay(1000);await load('wide.mp4');await wait(playing,'next episode in portrait');
  await watch(1200,tallScreen,'the choice lasts through the next episode');results.nextEpisode=true;

  // Leaving the player gives the screen back at once, and the choice is forgotten.
  await button('横屏');await wait(wideScreen,'landscape before leaving');await delay(500);
  started=Date.now();run('shell','input','keyevent','4');await wait(x=>tallScreen(x)&&x.requestedOrientation===SYSTEM,'leaving turns back',2500);results.backMs=Date.now()-started;
  await load('wide.mp4');await wait(x=>playing(x)&&wideScreen(x),'the next playback starts in landscape again');
  await c.evaluate('api.player.stop()');await wait(x=>tallScreen(x)&&x.requestedOrientation===SYSTEM,'a stop from the page turns back a little later');

  // A theme song right after a video.
  await load('wide.mp4');await wait(x=>playing(x)&&wideScreen(x),'video before the song');
  await c.evaluate('api.player.stop()');await load('song.m4a','music');await wait(x=>tallScreen(x)&&x.requestedOrientation===SYSTEM&&x.active&&!x.videoVisible,'music leaves the screen to the system');
  await c.evaluate('api.player.stop()');results.music=true;

  for(const name of ['tall.mp4','turned.mp4']){
   await load(name);await wait(x=>playing(x)&&tallScreen(x)&&x.requestedOrientation===PORTRAIT,name+' stays upright');await watch(800,tallScreen,name+' keeps upright');
   await button('横屏');await wait(x=>wideScreen(x)&&x.requestedOrientation===LANDSCAPE,name+' turns on request');
   run('shell','input','keyevent','4');await wait(x=>tallScreen(x)&&x.requestedOrientation===SYSTEM,'back from '+name);
  }
  results.upright=true;

  // Locking during a video keeps the direction from before it.
  run('shell','settings','put','system','accelerometer_rotation','1');await delay(500);
  await load('wide.mp4');await wait(x=>playing(x)&&wideScreen(x),'landscape with automatic rotation');
  run('shell','settings','put','system','accelerometer_rotation','0');await watch(1000,wideScreen,'the lock does not turn the video');
  run('shell','input','keyevent','4');await wait(x=>tallScreen(x)&&x.requestedOrientation===PORTRAIT,'browsing keeps the portrait it had before the video');results.lockDuringVideo=true;

  if(emulator){
   // Unfolded: the system decides until the button is used.
   run('shell','settings','put','system','accelerometer_rotation','1');run('shell','wm','size','2224x2488');await delay(2500);
   await load('wide.mp4');await wait(playing,'video on a large screen');await watch(1200,x=>tallScreen(x)&&x.requestedOrientation===SYSTEM,'a large screen does not turn by itself');
   await button('横屏');await wait(x=>wideScreen(x)&&x.requestedOrientation===LANDSCAPE,'the button turns a large screen');
   run('shell','input','keyevent','4');await wait(tallScreen,'and leaving turns it back');results.largeScreen=true;
  }
  console.log(JSON.stringify({passed:true,...results}));
 }finally{
  if(c){await c.evaluate('api.player.stop()').catch(()=>{});await restoreDanmaku?.(c);c.close();}
  if(emulator){tilt('0:9.8:0');run('shell','wm','size','reset');}
  run('shell','settings','put','system','accelerometer_rotation',auto);run('shell','settings','put','system','user_rotation',user);
  run('reverse','--remove','tcp:'+port);run('forward','--remove','tcp:'+cdpPort);server.closeAllConnections();await new Promise(r=>server.close(r));
 }
})().catch(e=>{console.error(e);process.exitCode=1;});
