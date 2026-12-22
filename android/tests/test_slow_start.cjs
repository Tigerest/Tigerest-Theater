// A server that sends 100 KB/s takes longer than the 75 seconds a start is given: the player asks it
// for data and goes on waiting. CASE=slow: it plays. CASE=dead: it says that nothing came.
// CASE=leave: leaving the player ends the wait. Each takes about 100 seconds.
// Needs test-artifacts/slow-fonts.mkv: ffmpeg -f lavfi -i testsrc2=size=320x180:rate=24 -f lavfi -i sine -t 60
//   -c:v libx264 -crf 34 -c:a aac -attach <10 MB of random bytes>.ttf -metadata:s:t mimetype=application/x-truetype-font slow-fonts.mkv
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');const {run,delay}=require('./cdp.cjs');
const kase=process.env.CASE||'slow',file=path.resolve(__dirname,'../test-artifacts/slow-fonts.mkv'),size=fs.statSync(file).size,fd=fs.openSync(file,'r'),RATE=100*1024;
let sent=0,probes=0,last=Date.now(),budget=0;const open=new Set();
const pump=setInterval(()=>{ // one bucket for every connection
 const now=Date.now();budget=Math.min(RATE/4,budget+RATE*(now-last)/1000);last=now;if(kase==='dead'&&sent>1024*1024)return;
 const live=[...open].filter(c=>!c.res.writableNeedDrain);
 for(const c of live){const n=Math.min(Math.floor(budget/live.length),c.end-c.at+1);if(n<=0)continue;const b=Buffer.alloc(n);fs.readSync(fd,b,0,n,c.at);c.at+=n;sent+=n;c.res.write(b);if(c.at>c.end){open.delete(c);c.res.end();}}
 if(live.length)budget=0;
},50);
require('./media_fixture.cjs')(async({c,url,shot})=>{
 if(/^emulator-/.test(process.env.ANDROID_SERIAL||''))await c.evaluate(`api.settings.setValue('video','hardwareDecoding','disabled')`);
 await c.evaluate(`(async()=>{const store=new Map([['tigerest-mpv-volume-v2',100]]);window.faults=[];window.dialogs=[];window.events=[];
  window.TigerestFaultReports={record:f=>faults.push(f),setPlayback(){}};
  window.vp=new window._mpvVideoPlayer({events:{trigger:(t,n)=>{if(n!=='timeupdate')events.push(n);}},loading:{show(){},hide(){}},appRouter:{showVideoOsd(){}},globalize:{translate:v=>v},appHost:{},
   appSettings:{get:k=>store.get(k),set:(k,v)=>store.set(k,v)},confirm:async o=>{dialogs.push(o.text||o);throw Error('declined');},dashboard:{default:{setBackdropTransparency(){}}},connectionManager:{getApiClient:()=>null}});
  vp.play({url:'${url}/slow.mkv',playMethod:'DirectStream',fullscreen:true,playerStartPositionTicks:0,item:{Name:'慢服务器'},mediaSource:{DefaultSubtitleStreamIndex:null,DefaultAudioStreamIndex:0,MediaStreams:[]}}).catch(()=>{});return true})()`);
 const look=()=>c.evaluate(`api.system.debugInformation().then(d=>({events,faults:faults.map(f=>f.message),dialogs:dialogs.length,started:vp._started,opened:vp._mediaOpened,position:vp._currentTime||0,timer:vp._startupTimer!=null,notice:!!document.querySelector('.tigerest-slow-start'),visible:d.videoVisible,loading:d.controls.loading,active:d.active}))`);
 const from=Date.now(),seconds=()=>Math.round((Date.now()-from)/1000);let row,left=0;
 while(seconds()<150){
  row=await look();assert.equal(row.notice,false,'the page under the player shows no notice');
  if(kase==='slow'&&row.started&&row.position>1000||row.faults.length)break;
  if(probes&&!left&&kase!=='dead'){shot('slow-start');assert.ok(row.visible&&row.loading,'the player still shows that it loads');if(kase==='leave'){left=seconds();run('shell','input','keyevent','4');}else left=1;}
  if(kase==='leave'&&left>1&&seconds()>left+26)break;
  await delay(500);
 }
 row=await look();const asked=probes;console.log(JSON.stringify({kase,seconds:seconds(),sentKB:Math.round(sent/1024),probes,...row}));
 if(kase==='slow'){assert.ok(seconds()>75&&row.started&&!row.faults.length&&!row.dialogs,'a slow server is waited for');assert.ok(asked>0);}
 if(kase==='dead'){assert.match(row.faults[0]||'',/服务器没有传来视频数据/);assert.ok(seconds()<100);}
 if(kase==='leave'){assert.equal(asked,1,'nobody asks the server any more');assert.deepEqual(row.faults,[]);assert.equal(row.dialogs,0);assert.equal(row.timer,false);assert.equal(row.visible,false);}
 await c.evaluate('api.player.stop()').catch(()=>{});console.log(JSON.stringify({passed:true,kase}));
},(req,res)=>{
 if(req.url!=='/slow.mkv')return false;
 const m=/bytes=(\d+)-(\d*)/.exec(req.headers.range||''),at=m?+m[1]:0,end=m&&m[2]?Math.min(+m[2],size-1):size-1;
 if(req.headers.range==='bytes=0-65535')probes++;
 if(kase==='dead'&&sent>1024*1024)return true; // accepted, never answered
 res.writeHead(m?206:200,{'Content-Type':'video/x-matroska','Accept-Ranges':'bytes','Content-Length':end-at+1,...(m?{'Content-Range':`bytes ${at}-${end}/${size}`}:{})});
 const client={res,at,end};open.add(client);res.on('close',()=>open.delete(client));return true;
}).catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>clearInterval(pump));
