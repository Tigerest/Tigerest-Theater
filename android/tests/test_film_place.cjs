// getFilmPosition: -1 as long as a film has no place yet - none loaded, its file not open - and never the place of the
// film before. A watch-together room takes a member's first place from here; a 0 from before the start would send everybody
// to it. "playing" is not told for a file that is not open either. An external subtitle still on its way holds up nothing.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const media=path.resolve(__dirname,'../test-artifacts/playback-fixture.mp4');
let held=[],wait=0,lateAt=0;const later=(ms,answer)=>{held.push(setTimeout(answer,ms));return true;};
require('./media_fixture.cjs')(async({c,url})=>{
 if(/^emulator-/.test(process.env.ANDROID_SERIAL||''))await c.evaluate(`api.settings.setValue('video','hardwareDecoding','disabled')`);
 await c.evaluate(`(()=>{window.told=[];for(const n of ['playing','paused','error'])api.player[n].connect(()=>told.push(n));
  window.follow=async(url,start,subtitle,during)=>{told.length=0;const seen=[],from=performance.now();
   await api.player.load(url,{autoplay:false,startMilliseconds:start},{type:'video'},1,subtitle);
   if(during){await api.player.play();await api.player.pause();}
   let known=0;while(performance.now()-from<20000){const place=await api.player.getFilmPosition(),duration=await api.player.getDuration();
    if(place<0){assertTold();if(duration>0)known++;}else{seen.push(place);if(Math.abs(place-start)<100)break;}await new Promise(r=>setTimeout(r,40));}
   function assertTold(){if(told.includes('playing'))throw Error('playing told before the file is open');}
   return{after:Math.round(performance.now()-from),seen,known,told:[...told]};};})()`);
 assert.equal(await c.evaluate('api.player.getFilmPosition()'),-1,'no film, no place');
 wait=2500;const first=await c.evaluate(`follow('${url}/slow.mp4',20000,-1,true)`);console.log(JSON.stringify({first}));
 assert.ok(first.after>2300,'the file opens late');assert.ok(first.seen.every(ms=>ms===0||Math.abs(ms-20000)<100)&&Math.abs(first.seen.at(-1)-20000)<100,'the place of the film: '+first.seen);
 assert.ok(!first.told.includes('playing')&&!first.told.includes('error'),'told: '+first.told);
 // A slow device may need a while for its first pictures; its two answers are asked for one after the other.
 await c.evaluate('api.player.play()');let playing;for(let i=0;i<60&&!(playing?.[0]>20500);i++){await new Promise(r=>setTimeout(r,250));playing=await c.evaluate('Promise.all([api.player.getFilmPosition(),api.player.getPosition(),told])');}
 console.log(JSON.stringify({playing}));assert.ok(playing[0]>20500&&playing[1]>=playing[0]&&playing[1]-playing[0]<1500,'an open film: the same place as ever: '+playing);assert.equal(playing[2].at(-1),'playing');
 wait=0;const second=await c.evaluate(`follow('${url}/slow.mp4',40000,'#,${url}/late.srt',false)`);console.log(JSON.stringify({second}));
 assert.equal(lateAt,0,'the film has its place before the subtitle is there');assert.ok(second.after<2800,'does not wait for its subtitle: '+second.after);
 assert.ok(second.seen.every(ms=>ms===0||Math.abs(ms-40000)<100)&&Math.abs(second.seen.at(-1)-40000)<100,'never the place of the film before: '+second.seen);
 await c.evaluate('api.player.stop()');for(let i=0;i<40&&await c.evaluate('api.player.getFilmPosition()')!==-1;i++)await new Promise(r=>setTimeout(r,50));
 assert.equal(await c.evaluate('api.player.getFilmPosition()'),-1,'stopped: no place');console.log(JSON.stringify({passed:true}));
},(req,res)=>{
 if(req.url==='/late.srt')return later(3000,()=>{lateAt=Date.now();res.setHeader('Content-Type','application/x-subrip');res.end('1\n00:00:00,000 --> 00:01:30,000\n字幕\n');});
 if(req.url!=='/slow.mp4')return false;
 return later(wait,()=>{const total=fs.statSync(media).size,m=/bytes=(\d+)-(\d*)/.exec(req.headers.range||''),start=m?+m[1]:0,end=m&&m[2]?Math.min(+m[2],total-1):total-1;
  res.writeHead(m?206:200,{'Content-Type':'video/mp4','Accept-Ranges':'bytes','Content-Length':end-start+1,...(m?{'Content-Range':`bytes ${start}-${end}/${total}`}:{})});fs.createReadStream(media,{start,end}).on('error',()=>res.destroy()).pipe(res);});
}).catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>held.forEach(clearTimeout));
