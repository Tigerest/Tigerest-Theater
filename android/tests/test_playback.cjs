const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict'),http=require('node:http');
const {connect,run,delay,ownDanmakuServer}=require('./cdp.cjs');
const media=path.resolve(__dirname,'../test-artifacts/playback-fixture.mp4');
// What the system knows of playback (lock screen, headset, watch), and where its own clock has the video by now.
function session(){
 const text=run('shell','cat /proc/uptime; dumpsys media_session'),own=text.split('package=top.tigerest.theater.debug')[1]||'';
 const m=/state=PlaybackState \{state=(\w+)\(\d\), position=(\d+),.*?speed=([\d.]+), updated=(\d+)/.exec(own);assert.ok(m,'media session: '+own.slice(0,800));
 const value={active:/active=true/.test(own.slice(0,m.index)),status:m[1],position:+m[2],speed:+m[3],updated:+m[4]};
 return {...value,shown:value.position+(value.status==='PLAYING'?(parseFloat(text)*1000-value.updated)*value.speed:0)};
}
async function test(){
 const server=http.createServer((req,res)=>{
  if(req.url==='/media.mp4'){
   const total=fs.statSync(media).size,m=/bytes=(\d+)-(\d*)/.exec(req.headers.range||''),start=m?+m[1]:0,end=m&&m[2]?+m[2]:total-1;
   res.writeHead(m?206:200,{'Content-Type':'video/mp4','Accept-Ranges':'bytes','Content-Length':end-start+1,...(m?{'Content-Range':`bytes ${start}-${end}/${total}`}:{})});fs.createReadStream(media,{start,end}).pipe(res);return;
  }
  res.setHeader('Content-Type','text/html');res.end('<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><script src="apploader.js" defer></script><body style="background:#101010;color:white"><h1>安卓播放器验收</h1></body>');
 });
 await new Promise(r=>server.listen(0,'127.0.0.1',r));const port=server.address().port;let c,restoreDanmaku;
 try{
  run('reverse','tcp:'+port,'tcp:'+port);run('shell','am','force-stop','top.tigerest.theater.debug');require('./tutorial_fixture.cjs')();run('shell','am','start','-n','top.tigerest.theater.debug/top.tigerest.theater.MainActivity','--es','url','http://127.0.0.1:'+port);
  c=await connect();for(let i=0;i<120;i++){if(await c.evaluate('!!window.api'))break;await delay(100);}
  restoreDanmaku=await ownDanmakuServer(c,'http://127.0.0.1:'+port);
  await c.evaluate(`(()=>{window.playEvents=[];for(const n of ['playing','paused','finished','stopped','error','positionUpdate','updateDuration'])api.player[n].connect((...args)=>playEvents.push({name:n,args}));return api.player.load('http://127.0.0.1:${port}/media.mp4',{autoplay:true,startMilliseconds:5000},{type:'video',metadata:{Id:'fixture',Name:'双音轨测试'},headers:{}},1,-1)})()`);
  for(let i=0;i<150;i++){if(await c.evaluate('playEvents.some(e=>e.name==="positionUpdate"&&e.args[0]>6000)'))break;await delay(100);}
  const before=await c.evaluate('({position:playEvents.filter(e=>e.name==="positionUpdate").at(-1)?.args[0],duration:playEvents.find(e=>e.name==="updateDuration")?.args[0],errors:playEvents.filter(e=>e.name==="error")})');assert.ok(before.position>6000,JSON.stringify(before));assert.ok(before.duration>=89000);assert.equal(before.errors.length,0);
  // The system is not told of every frame: its clock runs on from the start.
  const heard=session();await delay(3000);const later=session(),clock=await c.evaluate('api.player.getPosition()');assert.deepEqual([heard.status,heard.active],['PLAYING',true]);
  assert.equal(later.updated,heard.updated,'no report while the video just plays on');assert.ok(Math.abs(later.shown-clock)<1000,`the system shows the right time: ${later.shown}, player ${clock}`);
  await c.evaluate('api.player.pause()');await delay(350);const paused=await c.evaluate('api.player.getPosition()');await delay(600);assert.ok(Math.abs(await c.evaluate('api.player.getPosition()')-paused)<100,'paused clock');
  let system=session();assert.equal(system.status,'PAUSED');assert.ok(Math.abs(system.position-paused)<100,`paused at ${system.position}, player ${paused}`);
  await c.evaluate('api.player.seekTo(30000)');await delay(400);assert.ok(Math.abs(await c.evaluate('api.player.getPosition()')-30000)<350,'seek milliseconds');assert.ok(Math.abs(session().position-30000)<350,'the system hears of a seek while paused');
  await c.evaluate('api.player.setPlaybackRate(1500)');await c.evaluate('api.player.setAudioStream(2)');await c.evaluate('api.player.play()');
  // Another audio track opens the output again, which takes a phone most of a second, and the clip may buffer on its way through
  // a wireless adb: the speed counts while the video moves.
  const at=()=>c.evaluate('api.player.getPosition().then(position=>({position,time:performance.now()}))');let from=await at();for(let i=0;i<50&&from.position<30400;i++){await delay(100);from=await at();}
  let to,rate;for(let i=0;i<6&&!(Math.abs(rate-1.5)<.15);i++){if(to)from=to;await delay(1200);to=await at();rate=(to.position-from.position)/(to.time-from.time);}
  const after=to.position;assert.ok(after<45000&&Math.abs(rate-1.5)<.15,`speed 1.5: ${JSON.stringify({from,to,rate})}`);
  system=session();assert.deepEqual([system.status,system.speed],['PLAYING',1.5]);await c.evaluate('api.player.seekTo(50000)');await delay(1500);
  system=session();const sought=await c.evaluate('api.player.getPosition()');assert.ok(sought>50000&&Math.abs(system.shown-sought)<1000,`after a seek: ${system.shown}, player ${sought}`);
  const diagnostic=await c.evaluate('api.player.mpvDiagnostics()');assert.ok(diagnostic.version.includes('mpv'));
  assert.equal(diagnostic.audioTrack,2);assert.equal(diagnostic.tracks.filter(t=>t.type==='audio').length,2);
  run('shell','screencap','-p','/sdcard/tigerest-playback.png');run('pull','/sdcard/tigerest-playback.png',path.resolve(__dirname,'../test-artifacts/playback.png'));
  await c.evaluate('api.player.seekTo(89000)');await delay(2000);assert.ok(await c.evaluate('playEvents.some(e=>e.name==="finished")'),'natural EOF distinct from error');assert.deepEqual([session().status,session().active],['STOPPED',false]);assert.ok(await c.evaluate('!playEvents.some(e=>e.name==="error")'));
  await c.evaluate(`api.player.load('http://127.0.0.1:${port}/media.mp4',{autoplay:false,startMilliseconds:7000},{type:'video',metadata:{Name:'暂停启动'}},1,-1)`);await delay(500);assert.ok(await c.evaluate('api.system.debugInformation().then(s=>s.paused)'),'autoplay false remains paused');system=session();assert.equal(system.status,'PAUSED','the system knows that it waits');
  await c.evaluate('api.player.stop()');await delay(200);assert.ok(await c.evaluate('playEvents.some(e=>e.name==="stopped")'));assert.deepEqual([session().status,session().active],['STOPPED',false]);
  console.log(JSON.stringify({passed:true,before,paused,after,diagnostic},null,2));
 }finally{if(c)await restoreDanmaku?.(c);c?.close();run('reverse','--remove','tcp:'+port);await new Promise(r=>server.close(r));}
}
test().catch(e=>{console.error(e);process.exitCode=1;});
