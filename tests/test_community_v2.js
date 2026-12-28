const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
function load(){
 const c={URL,URLSearchParams,AbortController,setTimeout,clearTimeout,crypto:require('node:crypto').webcrypto,fetch};c.window=c;
 for(const f of ['communityClient','communitySession','communityPublicClient']){const p=path.join(__dirname,'../native/'+f+'.js');if(fs.existsSync(p))vm.runInNewContext(fs.readFileSync(p,'utf8'),c);}
 assert.equal(typeof c.TigerestCommunitySession,'function');return c;
}
const guid='62526c3bf747439c99327ddec5fed4a8';
const emby={serverId:guid,userId:'u1',token:'EMBY-PRIVATE',address:'https://nas.tigerest.top:18445'};
const caps={enabled:true,auth:['password','emby-exchange'],embyExchangeServerId:guid,registrationEnabled:true,mediaIdentity:'tmdb-aired'};
function tokens(id='1',expiry=9999999999999){return {accessToken:'access'+id,refreshToken:'refresh'+id,tokenType:'Bearer',expiresAt:new Date(expiry).toISOString(),refreshExpiresAt:new Date(9999999999999).toISOString(),author:{id:'author',name:'Tester'}};}
function response(data,status=200,headers={}){return {status,headers,body:JSON.stringify(status<400?{data}:{error:{code:data},requestId:'11111111-1111-4111-8111-111111111111'})};}
function harness(c,handler){const calls=[],saved=new Map();const s=new c.TigerestCommunitySession({transport:async(p,o)=>{calls.push([p,o]);return handler?handler(p,o):response(p==='/capabilities'?caps:p.startsWith('/auth/')?tokens():{author:{id:'author',name:'Tester'}});},store:{read:async k=>saved.get(k)||null,write:async(k,v)=>{saved.set(k,v);return true;},remove:async k=>saved.delete(k)}});return {s,calls,saved};}
test('trusted GUID exchange carries Emby headers only to exchange; business Bearer only',async()=>{const c=load(),{s,calls}=harness(c);s.setSession({...emby,serverId:'62526C3B-F747-439C-9932-7DDEC5FED4A8'});await s.request('/me');assert.equal(calls[1][0],'/auth/emby');assert.equal(calls[1][1].headers['X-Emby-Token'],emby.token);assert.deepEqual(Object.keys(calls[2][1].headers),['Authorization']);assert.equal(calls[2][1].headers.Authorization,'Bearer access1');});
test('external Emby secret never leaves device, independent login persists comment credentials',async()=>{const c=load(),{s,calls,saved}=harness(c);s.setSession({...emby,serverId:'external'});await assert.rejects(s.ready(),e=>e.code==='LOGIN_REQUIRED');await s.login('tester','long-test-password');await s.request('/me');assert.ok(!JSON.stringify(calls).includes('EMBY-PRIVATE'));assert.equal(saved.size,1);});
test('refresh singleflight rotates and saves before concurrent business calls',async()=>{const c=load();let refresh=0,release;const {s,calls,saved}=harness(c,async(p)=>{if(p==='/capabilities')return response(caps);if(p==='/auth/login')return response(tokens('old',1));if(p==='/auth/refresh'){refresh++;await new Promise(r=>release=r);return response(tokens('new'));}return response({});});s.setSession({...emby,serverId:'external'});await s.login('tester','long-test-password');const a=s.request('/me'),b=s.request('/me');await new Promise(r=>setTimeout(r,5));assert.equal(refresh,1);release();await Promise.all([a,b]);assert.match([...saved.values()][0],/refreshnew/);assert.equal(calls.filter(x=>x[0]==='/me').length,2);assert.ok(calls.filter(x=>x[0]==='/me').every(x=>x[1].headers.Authorization==='Bearer accessnew'));});
test('lost refresh response is not retried and saved token is tombstoned before rotation',async()=>{const c=load();let count=0;const {s,saved}=harness(c,async(p)=>{if(p==='/capabilities')return response(caps);if(p==='/auth/login')return response(tokens('old',1));if(p==='/auth/refresh'){count++;assert.ok(![...saved.values()].some(v=>v.includes('refreshold')));throw Error('socket secret');}return response({});});s.setSession({...emby,serverId:'external'});await s.login('tester','long-test-password');await assert.rejects(s.ready(),/重新登录/);await assert.rejects(s.ready(),/登录/);assert.equal(count,1);});
test('account switch discards delayed exchange without persisting credentials',async()=>{const c=load();let release;const {s,saved}=harness(c,p=>p==='/capabilities'?response(caps):new Promise(r=>release=r));s.setSession(emby);const pending=s.ready();await new Promise(r=>setTimeout(r,5));s.setSession({...emby,userId:'other'});release(response(tokens()));await assert.rejects(pending,e=>e.name==='AbortError');assert.equal(saved.size,0);});
test('capability 503 fails closed without registration or sending Emby token',async()=>{const c=load(),{s,calls}=harness(c,()=>response('AUTH_UNAVAILABLE',503));s.setSession(emby);await assert.rejects(s.ready(),e=>e.status===503);assert.equal(calls.length,1);assert.ok(!JSON.stringify(calls).includes('EMBY-PRIVATE'));});
test('TMDB identity uses series not episode provider; specials allowed, unknown order rejected',()=>{const c=load(),C=c.TigerestCommunityPublicClient;const item={Type:'Episode',ProviderIds:{Tmdb:'999'},ParentIndexNumber:0,IndexNumber:2},series={Type:'Series',ProviderIds:{Tmdb:'123'},DisplayOrder:'Aired'};assert.deepEqual(JSON.parse(JSON.stringify(C.mediaIdentity(item,series,'episode'))),{mediaType:'tv',tmdbId:'123',scope:'episode',season:0,episode:2,order:'aired'});assert.throws(()=>C.mediaIdentity({...item,DisplayOrder:'dvd'},series,'episode'),/集序/);assert.throws(()=>C.mediaIdentity(item,{...series,DisplayOrder:undefined},'episode'),/集序/);assert.throws(()=>C.mediaIdentity(item,null,'work'),/TMDB/);assert.throws(()=>C.mediaIdentity({...item,IndexNumberEnd:3},series,'episode'),/集序/);});
test('public operations omit private item headers and v1 message type; preserve send retry UUID',async()=>{const c=load(),{s,calls}=harness(c);s.setSession(emby);const client=new c.TigerestCommunityPublicClient(s);client.setContext(emby,'item');client.setMedia({Type:'Movie',ProviderIds:{Tmdb:'42'}});await client.resolve('work');await client.messages('replies');const request=calls.find(x=>x[0].startsWith('/me/messages'));assert.ok(!request[0].includes('type='));assert.ok(!JSON.stringify(calls).includes('X-Tigerest-Item-Id'));await assert.rejects(client.comments('topic','cursor','anchor'),/定位/);let bodies=[];client.request=async(p,o)=>{bodies.push(o.body);if(bodies.length===1)throw Error('lost');return {};};await assert.rejects(client.send('topic','hello'));await client.send('topic','hello');assert.equal(bodies[0].clientRequestId,bodies[1].clientRequestId);});
test('cross-server navigation only accepts one exact current-library media match',async()=>{const C=load().TigerestCommunityPublicClient;const movie={Id:'local-movie',Type:'Movie',ProviderIds:{Tmdb:'42'}};let items=[movie];const api={getCurrentUserId:()=> 'local-user',getItems:async()=>({Items:items,TotalRecordCount:items.length})};const media={mediaType:'movie',tmdbId:'42',scope:'work'};assert.equal((await C.locateMedia(api,media)).Id,'local-movie');items=[movie,{...movie,Id:'duplicate'}];assert.equal(await C.locateMedia(api,media),null);items=[{...movie,ProviderIds:{Tmdb:'43'}}];assert.equal(await C.locateMedia(api,media),null);});
test('refresh 503 retains account state, never replays old refresh, and does not suggest registration',async()=>{const c=load();let attempts=0;const {s}=harness(c,p=>{if(p==='/capabilities')return response(caps);if(p==='/auth/login')return response(tokens('old',1));if(p==='/auth/refresh'){attempts++;return response('AUTH_UNAVAILABLE',503);}return response({});});s.setSession({...emby,serverId:'external'});await s.login('tester','test-password');await assert.rejects(s.ready(),e=>e.status===503);assert.equal(s.tokens?.author.name,'Tester');await assert.rejects(s.ready(),e=>e.status===503);assert.equal(attempts,1);});
test('logout still revokes server family if secure credential removal fails',async()=>{const c=load(),{s,calls}=harness(c);s.setSession({...emby,serverId:'external'});await s.login('tester','test-password');s.store.remove=async()=>{throw Error('store unavailable');};await assert.rejects(s.logout());assert.ok(calls.some(c=>c[0]==='/auth/logout'));assert.equal(s.tokens,null);});
test('secure credential restore announces author before business responses',async()=>{const c=load(),{s,saved}=harness(c);s.setSession({...emby,serverId:'external'});saved.set(s.key,JSON.stringify({...tokens(),kind:'password'}));const authors=[];s.onChange=()=>authors.push(s.tokens?.author.id);await s.ready();assert.deepEqual(authors,['author']);});
test('episode lookup explicitly requests authoritative display order and rejects unknown order',async()=>{const C=load().TigerestCommunityPublicClient,queries=[];let order='Aired';const api={getCurrentUserId:()=> 'u',getItems:async(_,q)=>{queries.push(q);return {Items:q.IncludeItemTypes==='Series'?[{Id:'s',Type:'Series',ProviderIds:{Tmdb:'42'},DisplayOrder:order}]:[{Id:'e',Type:'Episode',ParentIndexNumber:0,IndexNumber:2}]};}};const media={mediaType:'tv',tmdbId:'42',scope:'episode',season:0,episode:2};assert.equal((await C.locateMedia(api,media)).Id,'e');assert.ok(queries.every(q=>q.Fields.includes('DisplayOrder')));order=undefined;assert.equal(await C.locateMedia(api,media),null);});
test('registration explains the invalid field without sending or exposing the password',async()=>{
 const {s,calls}=harness(load());s.setSession({...emby,serverId:'external'});
 for(const [username,name,password,message] of [
  ['connlost','connlost','test-pass',/密码.*12–128.*9/],
  ['1invalid','Display','valid-password',/用户名.*3–32/],
  ['connlost',' '.repeat(2),'valid-password',/显示名称.*1–60/],
  ['connlost','Display','x'.repeat(129),/密码.*12–128.*129/]
 ])await assert.rejects(s.register(username,name,password),error=>{assert.match(error.message,message);assert.ok(!error.message.includes(password));return true;});
 assert.ok(calls.every(call=>call[0]==='/capabilities'),'invalid registration never submits credentials; anonymous policy discovery is allowed');
});
test('registration counts Unicode codepoints and preserves the original password',async()=>{
 const {s,calls}=harness(load());s.setSession({...emby,serverId:'external'});
 const password='🔑'.repeat(12);await s.register('connlost','Display',password);
 assert.equal(JSON.parse(calls.find(c=>c[0]==='/auth/register')[1].body).password,password);
});
test('a session is kept for the danmaku of a film that begins: renewed in time, nobody signed in, read once',async()=>{
 const soon=Date.now()+60000,later=Date.now()+900000,stored=(s,record)=>s.store.write(s.key,JSON.stringify(record));
 const auth=calls=>calls.map(call=>call[0]).filter(path=>path.startsWith('/auth/'));
 // Nobody has signed in: also with an Emby account that could be exchanged, nothing is.
 for(const serverId of [guid,'external']){const {s,calls}=harness(load());s.setSession({...emby,serverId});assert.equal(await s.keep(),false);assert.deepEqual(auth(calls),[]);assert.equal(s.tokens,null);}
 {const {s,calls}=harness(load());assert.equal(await s.keep(),false);assert.deepEqual(calls,[]);}
 // Known to be nobody: not even the service is asked what it can do, at every film.
 {const {s,calls}=harness(load());s.setSession({...emby,serverId:'external'});await s.keep();const asked=calls.length;await s.keep();await s.keep();assert.equal(calls.length,asked);}
 // Good for longer than the margin: it stays. About to end: renewed, the way of its kind.
 for(const [serverId,kind,expiry,expected] of [['external','password',later,[]],['external','password',soon,['/auth/refresh']],[guid,'emby',later,[]],[guid,'emby',soon,['/auth/emby']]]){
  const {s,calls}=harness(load(),path=>path==='/capabilities'?response(caps):response(tokens('new')));let told=0;s.onChange=()=>told++;
  s.setSession({...emby,serverId});await stored(s,{...tokens('old',expiry),kind});
  assert.equal(await s.keep(),true);assert.deepEqual(auth(calls),expected);assert.equal(s.tokens.accessToken,expected.length?'accessnew':'accessold');assert.ok(told>0);
 }
 // Deleted by its owner: it is not made again.
 {const {s,calls}=harness(load());s.setSession(emby);await stored(s,{left:true});assert.equal(await s.keep(),false);assert.deepEqual(auth(calls),[]);}
 // The comments ask while the store is still being read: they wait for the same answer and do not think that nobody is there.
 {const {s}=harness(load());s.setSession({...emby,serverId:'external'});await stored(s,{...tokens('old',later),kind:'password'});
  const read=s.store.read;let reads=0;s.store.read=async key=>{reads++;await new Promise(done=>setTimeout(done,20));return read(key);};
  const [kept,record]=await Promise.all([s.keep(),new Promise(done=>setTimeout(done,5)).then(()=>s.ready())]);
  assert.equal(kept,true);assert.equal(record.accessToken,'accessold');assert.equal(reads,1);}
});
