const assert=require('node:assert/strict');const {delay}=require('./cdp.cjs');
// 3.3.5: the community sign-in changing while a video's danmaku is being matched (start-up, sign-in,
// sign-out) used to throw the match away with nothing said. The search here answers slowly; the
// account changes twice while it waits; the video still gets its danmaku.
let searches=0;
require('./media_fixture.cjs')(async({c,url,wait})=>{
 await c.evaluate('api.settings.setValue("mpv","enableDanmaku",true)');
 if(/^emulator-/.test(process.env.ANDROID_SERIAL||''))await c.evaluate(`api.settings.setValue('video','hardwareDecoding','disabled')`);
 const item={Id:`account-${Date.now()}`,SeriesName:'验收作品',Name:'第三集',ParentIndexNumber:2,IndexNumber:3};
 await c.evaluate(`api.player.load('${url}/media.mp4',{autoplay:true,startMilliseconds:1000},{type:'video',metadata:${JSON.stringify(item)}},1,-1)`);
 for(let i=0;i<50&&!searches;i++)await delay(100);
 assert.ok(searches>0,'the automatic match asked the danmaku server');
 // Signed in with another account, then signed out, while the search is still on its way.
 await c.evaluate('api.system.communitySetEmbySession({token:"other-token",serverId:"0123456789abcdef0123456789abcdef",userId:"fedcba9876543210fedcba9876543210"})');
 await delay(300);
 await c.evaluate('api.system.communitySetEmbySession({})');
 await wait('api.danmaku.sources().then(s=>s.some(v=>v.id==="203"))','danmaku loaded although the account changed during the match');
 const sources=await c.evaluate('api.danmaku.sources()');
 await c.evaluate('api.player.stop()');
 console.log(JSON.stringify({passed:true,searches,sources:sources.map(s=>({id:s.id,count:s.count}))}));
},(req,res)=>{
 if(!req.url.startsWith('/api/'))return false;res.setHeader('Content-Type','application/json');
 if(req.url.startsWith('/api/v2/search/anime')){searches++;setTimeout(()=>res.end(JSON.stringify({animes:[{bangumiId:1,animeTitle:'验收作品'},{bangumiId:2,animeTitle:'验收作品 第二季'}]})),2500);}
 else if(req.url==='/api/v2/bangumi/2')res.end(JSON.stringify({bangumi:{episodes:[{episodeId:203,episodeNumber:3,episodeTitle:'第二季第三集'}]}}));
 else if(req.url.includes('/comment/203'))res.end(JSON.stringify({comments:Array.from({length:50},(_,i)=>({p:`${i/5},1,16777215`,m:'弹幕'+i}))}));
 else{res.writeHead(404);res.end('{}');}
 return true;
});
