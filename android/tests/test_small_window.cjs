// The small window (picture in picture): debug package on a phone or an emulator, generated clips, ffmpeg on PATH.
// Its buttons belong to the system's menu, which uiautomator does not see: they are pressed where Android draws them.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),http=require('node:http');
const {execFileSync}=require('node:child_process');
const {connect,run,delay,ownDanmakuServer}=require('./cdp.cjs');
const emulator=/^emulator-/.test(process.env.ANDROID_SERIAL||'');
const folder=path.resolve(__dirname,'../test-artifacts');fs.mkdirSync(folder,{recursive:true});
const clip=(name,size)=>{const file=path.join(folder,name);if(!fs.existsSync(file))execFileSync('ffmpeg',['-v','error','-y','-f','lavfi','-i',`testsrc2=size=${size}:rate=30:duration=120`,'-f','lavfi','-i','sine=frequency=330:duration=120','-c:v','libx264','-preset','veryfast','-pix_fmt','yuv420p','-c:a','aac','-shortest',file]);return file;};
const files={'/wide.mp4':clip('small-wide.mp4','1280x720'),'/old.mp4':clip('small-old.mp4','960x720')};
const app='top.tigerest.theater.debug',activity=app+'/top.tigerest.theater.MainActivity';
(async()=>{
 let lookups=0;
 const server=http.createServer((req,res)=>{
  if(req.url.startsWith('/api/')){lookups++;res.writeHead(404);res.end();return;}
  const file=files[req.url];
  if(!file){res.setHeader('Content-Type','text/html; charset=utf-8');res.end('<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><script src="apploader.js" defer></script><body style="background:#101010;color:white">小窗验收');return;}
  const total=fs.statSync(file).size,m=/bytes=(\d+)-(\d*)/.exec(req.headers.range||''),start=m?+m[1]:0,end=m?.[2]?Math.min(+m[2],total-1):total-1;
  if(start>=total){res.writeHead(416);res.end();return;}
  res.writeHead(m?206:200,{'Content-Type':'video/mp4','Accept-Ranges':'bytes','Content-Length':end-start+1,...(m?{'Content-Range':`bytes ${start}-${end}/${total}`}:{})});fs.createReadStream(file,{start,end}).pipe(res);
 });
 await new Promise(r=>server.listen(0,'127.0.0.1',r));const port=server.address().port,url='http://127.0.0.1:'+port;
 const results={device:run('shell','getprop','ro.product.model'),sdk:run('shell','getprop','ro.build.version.sdk')};let c,automatic,restoreDanmaku;
 try{
  if(emulator)run('shell','settings','put','secure','immersive_mode_confirmations','confirmed');
  run('reverse','tcp:'+port,'tcp:'+port);run('shell','am','force-stop',app);require('./tutorial_fixture.cjs')();
  run('shell','am','start','-n',activity,'--es','url',url);
  c=await connect();
  for(let i=0;i<150&&!await c.evaluate('!!window.api&&document.readyState==="complete"');i++)await delay(100);
  const info=()=>c.evaluate('api.system.debugInformation()'),position=()=>c.evaluate('api.player.getPosition()');
  const wait=async(test,message,ms=8000)=>{for(const end=Date.now()+ms;;await delay(80)){let d;try{d=await info();}catch{}if(d&&test(d))return d;if(Date.now()>end)throw Error(message+': '+JSON.stringify(d&&{width:d.width,height:d.height,active:d.active,paused:d.paused,video:d.videoVisible,small:d.smallWindow}));}};
  const item=n=>({Id:'media-'+n,PlaylistItemId:'queue-'+n,Name:`第 ${n} 集`,ParentIndexNumber:1,IndexNumber:n});
  // An emulator's own H.264 decoder hangs now and then.
  if(emulator)await c.evaluate(`api.settings.setValue('video','hardwareDecoding','disabled')`);
  restoreDanmaku=await ownDanmakuServer(c,url);automatic=await c.evaluate('api.settings.value("video","autoPictureInPicture")');
  const setting=on=>c.evaluate(`api.settings.setValue('video','autoPictureInPicture',${on})`);
  await setting(true);await c.evaluate(`api.player.setWebPlaylist(${JSON.stringify([1,2].map(item))},'queue-1')`);
  const load=(name,n=1)=>c.evaluate(`api.player.load('${url}/${name}',{autoplay:true},{type:'video',metadata:${JSON.stringify(item(n))}},1,-1)`);
  const playing=d=>d.active&&d.videoVisible&&!d.paused&&!d.controls.opening;
  const advances=async message=>{const a=await position();await delay(1200);const b=await position();assert.ok(b-a>500,`${message}: ${a} -> ${b}`);};
  const home=()=>run('shell','input','keyevent','3'),open=()=>run('shell','am','start','-n',activity);
  const small=d=>d.smallWindow.active&&d.width<d.height*3&&d.width*d.height<1.2e6,full=d=>!d.smallWindow.active&&Math.min(d.width,d.height)>=1000;
  const frame=()=>{const m=/mode=pinned[\s\S]{0,400}?ounds=\[?(?:Rect\()?(\d+),\s?(\d+)\]?(?:\[| - )(\d+),\s?(\d+)/.exec(run('shell','dumpsys','activity','activities'));return m&&{left:+m[1],top:+m[2],right:+m[3],bottom:+m[4]};};
  const press=(x,y)=>{const f=frame();assert.ok(f,'a small window');run('shell','input','tap',String(f.left+(f.right-f.left)*x|0),String(f.top+(f.bottom-f.top)*y|0));};
  const button=async label=>{
   let d=await info();if(!d.controlsVisible){run('shell','input','tap',String(d.width/2|0),String(d.height/2|0));d=await wait(x=>x.controlsVisible,'controls');}
   const b=d.controls.buttons.find(x=>x.label===label);assert.ok(b,'button '+label);assert.ok(b.width/d.density>=47&&b.height/d.density>=47,'48 dp target');
   run('shell','input','tap',String((b.left+b.right)/2|0),String((b.top+b.bottom)/2|0));
  };
  const diagnostics=()=>c.evaluate('api.player.mpvDiagnostics()');
  // The system shrinks exactly the picture, wherever it is on the screen by now.
  const hinted=async(ratio,message)=>{
   const {hint:h,surface:s}=(await info()).smallWindow;assert.ok(h,message+': a picture to shrink');const width=h.right-h.left,height=h.bottom-h.top;
   assert.ok(Math.abs(width/height-ratio)<.01&&Math.abs(h.left+h.right-s.left-s.right)<=2&&Math.abs(h.top+h.bottom-s.top-s.bottom)<=2&&(Math.abs(width-s.right+s.left)<=2||Math.abs(height-s.bottom+s.top)<=2),`${message}: ${JSON.stringify({h,s})}`);
  };

  // Leaving during a video: it goes on in the small window, on the same surface.
  await load('wide.mp4');let d=await wait(x=>playing(x)&&x.smallWindow.automatic,'the video plays');await delay(1500);
  await hinted(16/9,'landscape');const before=await diagnostics(),screen=await info();home();
  d=await wait(small,'leaving shrinks the player');assert.equal(d.paused,false);assert.equal(d.smallWindow.danmaku,false,'no danmaku in the small window');
  assert.ok(Math.abs(d.width/d.height-16/9)<.03,'the window has the shape of the picture');
  const s=d.smallWindow.surface,scale=(s.right-s.left)/+before.surfaceSize.split('x')[0];
  assert.ok(Math.abs((s.bottom-s.top)/+before.surfaceSize.split('x')[1]-scale)<.01,'the surface is scaled as a whole');
  await advances('it goes on playing');
  const after=await diagnostics();assert.equal(after.surfaceSize,before.surfaceSize);assert.equal(after.hwdec,before.hwdec);

  // The system's menu: back, pause, forward.
  press(.5,.5);await delay(500);const p0=await position();press(.73,.81);await delay(700);const p1=await position();assert.ok(p1-p0>8000,`forward 10 s: ${p0} -> ${p1}`);
  press(.5,.81);await wait(x=>x.paused,'pause');press(.27,.81);await delay(700);const p2=await position();assert.ok(p1-p2>7000,`back 10 s: ${p1} -> ${p2}`);
  press(.5,.81);await wait(x=>!x.paused,'play');results.buttons=true;

  // The next episode starts in it, however long the server takes; its shape follows the picture.
  await delay(4500);await c.evaluate('api.player.stop()');await delay(5000);
  d=await info();assert.ok(d.smallWindow.active&&d.videoVisible,'the small window waits for the next episode');
  await load('old.mp4',2);await wait(x=>playing(x)&&small(x)&&Math.abs(x.width/x.height-4/3)<.03,'the next episode plays in the small window, 4:3');await advances('the next episode goes on');results.nextEpisode=true;

  // Back to the full screen, on the output mpv already has: a rebuilt one stops the video for a moment.
  const outputs=()=>(run('shell','logcat','-d','-s','mpv:V').match(/Set property: vo=/g)||[]).length;
  run('shell','logcat','-c');open();d=await wait(x=>full(x)&&playing(x)&&x.controlsVisible,'back on the full screen');await wait(x=>x.width===screen.width&&x.height===screen.height&&x.smallWindow.surface.right-x.smallWindow.surface.left===x.width,'the surface is the whole screen again');
  assert.equal((await info()).requestedOrientation,screen.requestedOrientation);await advances('on the full screen');assert.equal(outputs(),0,'the output is not rebuilt');results.fullScreen=true;
  await button('竖屏');d=await wait(x=>x.height>x.width&&!x.smallWindow.active,'portrait');await delay(2500);await hinted(4/3,'portrait');run('shell','logcat','-c');home();await wait(small,'small from portrait');await delay(1500);
  open();await wait(x=>full(x)&&x.height>x.width,'back in portrait');await delay(1500);assert.equal(outputs(),0,'nor from portrait');await hinted(4/3,'portrait again');await button('横屏');await wait(x=>x.width>x.height,'landscape');await delay(1500);await hinted(4/3,'landscape again');results.portrait=true;

  // The last episode ends: the window closes, the app shows the page next time.
  home();await wait(small,'small again');await delay(800);await c.evaluate('api.player.stop()');
  await wait(x=>!x.smallWindow.active,'the window closes after the last episode',7000);assert.equal(frame(),null);
  open();await wait(x=>full(x)&&!x.videoVisible&&x.requestedOrientation===-1,'the page');results.lastEpisode=true;

  // A menu does not come along, and the system's close button pauses.
  await load('wide.mp4');await wait(playing,'plays');await delay(1500);await button('更多');await delay(700);home();await wait(small,'small with a menu open');await delay(1200);
  const windows=run('shell','dumpsys','window','windows').split('\n').filter(l=>/Window #\d+ Window\{.*top\.tigerest\.theater\.debug/.test(l));assert.equal(windows.length,1,'only the player is left: '+windows);
  await delay(3500);press(.5,.5);await delay(500);press(.9,.19);await wait(x=>x.paused&&x.active,'closing the small window pauses');assert.equal(frame(),null);
  open();d=await wait(x=>full(x)&&x.videoVisible&&x.paused,'the paused video is still there');results.close=true;

  // A paused video does not shrink by itself; the button still does it.
  assert.equal((await info()).smallWindow.automatic,false);home();await delay(1500);assert.equal(frame(),null,'paused: no small window');
  open();await wait(full,'open');await delay(500);await button('小窗');await wait(x=>small(x)&&x.paused,'the button shrinks a paused video');open();await wait(full,'full');
  await c.evaluate('api.player.play()');await wait(playing,'plays');

  // Switched off: leaving pauses, the button works.
  // The system ignores Home while the window is still growing.
  await setting(false);await wait(x=>!x.smallWindow.automatic,'switched off');await delay(1000);home();await wait(x=>x.paused,'leaving pauses');assert.equal(frame(),null);
  open();await wait(full,'open');await c.evaluate('api.player.play()');await wait(playing,'plays');await delay(500);await button('小窗');await wait(x=>small(x)&&!x.paused,'the button');await advances('from the button');results.setting=true;
  open();await wait(full,'full');

  // Another font size recreates the activity inside the small window: still only the picture.
  if(emulator){
   await setting(true);await delay(1000);home();await wait(small,'small');run('shell','settings','put','system','font_scale','1.15');await delay(2500);c.close();c=await connect();
   d=await wait(x=>x.smallWindow.active&&x.videoVisible,'recreated as a small window',15000);assert.equal(d.controls.buttons.length,0);assert.equal(d.smallWindow.danmaku,false);
   open();await wait(x=>full(x)&&playing(x)&&x.controls.buttons.length>5,'full screen after that');results.recreated=true;
  }
  assert.ok(lookups>0,'danmaku is looked up on the test server');
  console.log(JSON.stringify({passed:true,...results}));
 }finally{
  if(emulator)run('shell','settings','put','system','font_scale','1.0');
  if(c){await restoreDanmaku?.(c);await c.evaluate(`api.settings.setValue('video','autoPictureInPicture',${automatic??true})`).catch(()=>{});await c.evaluate('api.player.stop().then(()=>api.player.setWebPlaylist([],""))').catch(()=>{});c.close();}
  run('reverse','--remove','tcp:'+port);server.closeAllConnections();await new Promise(r=>server.close(r));
 }
})().catch(e=>{console.error(e);process.exitCode=1;});
