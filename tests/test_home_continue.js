// The home's summary entry: Continue Watching by default, Favorites by choice
// (home.summaryEntry). Continue Watching gathers the works watched in part
// from every library of the account.
const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
function Home(home={}){
 const c={Date,Promise,Map,Set,AbortController,jmpInfo:{settings:{home}}};c.window=c;
 vm.runInNewContext(fs.readFileSync(__dirname+'/../native/homeData.js','utf8'),c);return c.TigerestHomeData;
}
const slice=(items,q)=>({Items:items.slice(q.StartIndex||0,(q.StartIndex||0)+q.Limit),TotalRecordCount:items.length});
// A server answering playback history, recent additions, single-series
// questions and series lookups separately, as Emby does.
function server({resume=[],history=[],recent=[],series=()=>({}),single=()=>[]}={}){
 const calls=[];
 return {calls,serverId:()=>'server',getCurrentUserId:()=>'user',
  getUserViews:async()=>({Items:[{Id:'tv',Name:'TV',CollectionType:'tvshows'},{Id:'films',Name:'Films',CollectionType:'movies'}]}),
  getResumableItems:async(user,q)=>{calls.push({resume:true,q});return slice(resume,q);},
  getItems:async(user,q)=>{calls.push({q});
   if(q.Ids)return {Items:q.Ids.split(',').map(Id=>({Id,Type:'Series',Name:'Series '+Id,UserData:{Played:false},...series(Id)}))};
   if(q.ParentId)return {Items:single(q)};
   return slice(q.IsPlayed?history:recent,q);}};
}
const paused=(Id,date,extra={})=>({Id,Type:'Movie',Name:Id,DateCreated:'2026-01-01',...extra,UserData:{PlaybackPositionTicks:100,LastPlayedDate:date}});
const seen=(Id,date)=>({Id,Type:'Movie',Name:Id,DateCreated:'2026-01-01',UserData:{Played:true,LastPlayedDate:date}});
const stopped=(Id,SeriesId,date)=>({Id,SeriesId,Type:'Episode',SeriesName:SeriesId,DateCreated:'2026-01-01',UserData:{PlaybackPositionTicks:100,LastPlayedDate:date}});
const played=(Id,SeriesId,date)=>({Id,SeriesId,Type:'Episode',SeriesName:SeriesId,DateCreated:'2026-01-01',UserData:{Played:true,LastPlayedDate:date}});
const added=(Id,SeriesId,date)=>({Id,SeriesId,Type:'Episode',SeriesName:SeriesId,DateCreated:date,UserData:{Played:false}});
const CONTINUE={Id:'tigerest-continue',Name:'继续观看',kind:'continue'};
const ids=cards=>Array.from(cards,card=>card.item.Id);

test('the home ends with Continue Watching unless the viewer chose Favorites',async()=>{
 const last=async home=>{const libraries=await new (Home(home))(server()).libraries();assert.deepEqual(Array.from(libraries.slice(0,-1),l=>l.Id),['tv','films']);return {...libraries.at(-1)};};
 assert.deepEqual(await last({}),CONTINUE);
 assert.deepEqual(await last({summaryEntry:'continue'}),CONTINUE);
 assert.deepEqual(await last({summaryEntry:'favorites'}),{Id:'tigerest-favorites',Name:'收藏',kind:'favorites'});
 assert.deepEqual(await last({summaryEntry:'something else'}),CONTINUE,'an unknown value falls back to the default');
});
test('the summary entry keeps its place and its tick in a saved layout whichever of the two it is',async()=>{
 const key='server/user';
 for(const [saved,chosen,expected] of [['tigerest-favorites','continue','tigerest-continue'],['tigerest-continue','favorites','tigerest-favorites'],['tigerest-continue','continue','tigerest-continue']]){
  const H=Home({summaryEntry:chosen,libraryLayout:JSON.stringify({[key]:['films','!'+saved,'tv']})}),source=new H(server());
  const rows=H.arrange(await source.candidates(),H.readLayout(H.layoutKey(source.api)));
  assert.deepEqual(Array.from(rows,row=>(row.visible?'':'!')+row.library.Id),['films','!'+expected,'tv'],saved+' saved, '+chosen+' chosen');
  assert.deepEqual(Array.from(await source.libraries(),l=>l.Id),['films','tv'],'hidden stays hidden');
  assert.deepEqual(JSON.parse(H.writeLayout(key,rows))[key],['films','!'+expected,'tv'],'written back under the entry now shown');
 }
});
test('Continue Watching gathers the works watched in part from every library, newest play first',async()=>{
 const a=server({resume:[paused('film-midway','2026-10-05'),stopped('a-3','show-a','2026-10-10')],
  history:[played('b-1','show-b','2026-10-08'),played('c-12','show-c','2026-10-09'),seen('film-done','2026-10-11')],
  recent:[{Id:'film-new',Type:'Movie',Name:'never played',DateCreated:'2026-10-12',UserData:{Played:false}}],
  series:Id=>Id==='show-c'?{UserData:{Played:true}}:{}});
 const cards=await new (Home())(a).load(CONTINUE);
 assert.deepEqual(ids(cards),['show-a','show-b','film-midway'],'a finished series, a finished film and a work never played stay out');
 assert.equal(cards[0].item.Type,'Series');assert.equal(cards[0].resumeItem.Id,'a-3');assert.equal(cards[2].resumeItem.Id,'film-midway');
 const lists=a.calls.filter(c=>!c.q.Ids);
 assert.ok(lists.length>=3&&lists.every(c=>c.q.ParentId===undefined&&c.q.Recursive===true),'every list is read across the libraries');
 assert.ok(lists.every(c=>c.q.IncludeItemTypes==='Episode,Movie,Video'),'only what can be watched part of the way');
 assert.ok(lists.every(c=>c.q.IsFavorite===undefined));
});
test('an unwatched episode that arrived after the last play brings its series to the front',async()=>{
 const a=server({resume:[paused('film-midway','2026-10-05')],history:[played('d-1','show-d','2026-09-01')],recent:[added('d-2','show-d','2026-10-12')]});
 const cards=await new (Home())(a).load(CONTINUE);
 assert.deepEqual(ids(cards),['show-d','film-midway']);assert.equal(cards[0].newEpisode.Id,'d-2');
});
test('another display order sorts the same works and adds none',async()=>{
 const a=server({resume:[paused('film-midway','2026-10-05',{CommunityRating:6.5,PremiereDate:'2020-05-01'}),stopped('a-3','show-a','2026-10-10')],
  history:[played('b-1','show-b','2026-10-08'),seen('film-done','2026-10-11')],
  recent:[{Id:'film-new',Type:'Movie',Name:'never played',DateCreated:'2026-10-12',CommunityRating:9.9,UserData:{Played:false}}],
  series:Id=>Id==='show-a'?{CommunityRating:7.2,PremiereDate:'2026-10-01'}:{CommunityRating:8.8,PremiereDate:'2019-01-01'}});
 const H=Home();
 assert.deepEqual(ids(await new H(a).load(CONTINUE,undefined,'rating')),['show-b','show-a','film-midway']);
 assert.deepEqual(ids(await new H(a).load(CONTINUE,undefined,'release')),['show-a','film-midway','show-b']);
});
test('reading goes on past finished shows until the row has its works or the history ends',async()=>{
 const finished=Array.from({length:100},(_,i)=>played('f-'+i,'done-'+i,new Date(Date.parse('2026-10-01')-i*3600e3).toISOString()));
 const a=server({history:finished.concat(played('g-1','show-g','2026-08-01'),played('h-1','show-h','2026-07-01')),series:Id=>({UserData:{Played:Id.startsWith('done-')}})});
 const cards=await new (Home())(a).load(CONTINUE);
 assert.deepEqual(ids(cards),['show-g','show-h']);
 assert.ok(a.calls.some(c=>c.q.IsPlayed&&c.q.StartIndex===100),'a first page of finished shows does not end the search');
 // A library row may stop there: finished works belong in it.
 const b=server({history:finished.concat(played('g-1','show-g','2026-08-01')),series:Id=>({UserData:{Played:Id.startsWith('done-')}})});
 b.getItems=(inner=>async(user,q)=>inner(user,q.ParentId==='tv'&&!q.Ids?{...q,ParentId:undefined}:q))(b.getItems);
 await new (Home())(b).load({Id:'tv',CollectionType:'tvshows'});
 assert.ok(!b.calls.some(c=>c.q.IsPlayed&&c.q.StartIndex===100));
});
test('a series whose own state cannot be read is kept, and an empty account gets an empty row',async()=>{
 const a=server({history:[played('x-1','show-x','2026-10-01')]});
 a.getItems=(inner=>async(user,q)=>{if(q.Ids)throw new Error('lookup failed');return inner(user,q);})(a.getItems);
 assert.deepEqual(ids(await new (Home())(a).load(CONTINUE)),['show-x']);
 assert.deepEqual(ids(await new (Home())(server()).load(CONTINUE)),[]);
});
test('the gallery, the settings page and the three platforms know the entry',()=>{
 const read=file=>fs.readFileSync(__dirname+'/../'+file,'utf8');
 const gallery=read('native/homeGallery.js');
 // The home's first row shows the entry; the folders name it 我的收藏 either way.
 assert.match(gallery,/row\.label\.textContent = text\.title/);assert.match(gallery,/title: favorites \? '我的收藏' : '继续观看'/);assert.match(gallery,/还没有看了一半的作品/);
 assert.match(gallery,/saveHomeSetting\('summaryEntry', next\.kind === 'favorites' \? 'favorites' : 'continue'\)/,'the row heading switches the entry');
 assert.match(gallery,/if \(!library \|\| library\.kind === 'continue' \|\|/,'it has no page of its own to open');
 assert.match(read('native/homeMotion.js'),/library\.kind === 'continue'\) return null/,'and no address a return could wait at');
 const shell=read('native/nativeshell.js');
 const list=shell.slice(shell.indexOf('function createHomeLibraryControl('),shell.indexOf('const TIGEREST_ACCENT_DEFAULT'));
 assert.match(list,/\['continue', 'favorites'\]\.includes\(row\.library\.kind\)\s*\? '我的收藏'/,'the folder checkbox always names the favorites banner');
});
