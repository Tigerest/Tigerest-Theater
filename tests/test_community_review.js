const {test}=require('node:test');
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const emby={serverId:'62526c3bf747439c99327ddec5fed4a8',userId:'user',token:'fixture',address:'https://nas.tigerest.top:18445'};
function context(){
 const c={URL,URLSearchParams,AbortController,setTimeout,clearTimeout,crypto:require('node:crypto').webcrypto,fetch,addEventListener(){}};c.window=c;
 for(const f of ['communityClient','communitySession','communityPublicClient','communityAccount','communityMessages','communityPlugin'])vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../native/'+f+'.js'),'utf8'),c);
 return c;
}
const element=()=>({textContent:'',hidden:false,replaceChildren(){this.cleared=true;},setAttribute(){}});
function pluginState(c){
 const p=Object.create(c._communityPlugin.prototype),state={item:{Id:'movie',Type:'Movie'},channel:'public',scope:'work',version:0,drafts:new Map(),pages:new Map(),avatars:new Map(),urls:new Set(),rootIds:new Set(['old']),input:{value:'draft'},reply:null,dialog:element(),list:element(),pagination:element(),status:element(),topicLabel:element(),tabs:[],me:{author:{id:'a'}},topic:{id:'public-topic'},loadedKey:'public:work'};
 p.state=state;p.session=()=>emby;p.valid=s=>s===state;p.privateClient=new c.TigerestCommunityClient();p.publicClient=new c.TigerestCommunityPublicClient({setSession(){},fingerprint:'emby'});p.client=p.publicClient;p.client.setContext(emby,'movie');p.updateComposer=()=>{};p.adminButton=()=>{};p.showTabs=()=>{};
 return {p,state};
}
test('same-item private message selects private transport before resolving focus',()=>{
 const c=context(),{p,state}=pluginState(c);p.applyFocus(state,{channel:'private',scope:'work',topicId:'private-topic'});
 assert.equal(state.channel,'private');assert.equal(p.client,p.privateClient);assert.equal(state.focus.topicId,'private-topic');
});
test('unknown send outcome keeps UUID through scope roundtrip and reload cancellation',async()=>{
 const c=context(),{p,state}=pluginState(c);p.load=()=>{};let attempts=[];
 p.client.request=async(_,o)=>{attempts.push(o.body.clientRequestId);throw Error('lost response');};
 await assert.rejects(p.client.send('public-topic','draft'));p.selectContext(state,'public','episode');p.selectContext(state,'public','work');
 p.client.cancelRequests({preserveSend:true});await assert.rejects(p.client.send('public-topic','draft'));
 assert.equal(attempts.length,2);assert.equal(attempts[1],attempts[0]);
 p.client.clear();assert.equal(p.client.pendingSend,null,'identity/media changes clear retry IDs');
});
test('transient detail reload failure preserves successful content and permissions',async()=>{
 const c=context(),{p,state}=pluginState(c);p.client.me=async()=>{throw Object.assign(Error('unavailable'),{status:503});};
 await p.load(state,true);assert.equal(state.list.cleared,undefined);assert.equal(state.me.author.id,'a');assert.equal(state.topic.id,'public-topic');assert.equal(state.status.textContent,'unavailable');
});
test('mapping capability failure retries after backoff; 404 is the sole legacy signal',async()=>{
 const c=context();let status=503,probes=0,credentials=[];
 c.TigerestCommunityBridge=class{constructor(){this.store={read:async()=>null};this.setEmby=async s=>credentials.push(s);this.transport=async path=>{
  if(path==='/mapping-capabilities'){probes++;return {status,body:JSON.stringify({success:true,writeAuth:['emby-session']})};}
  return {status:200,body:JSON.stringify({data:{enabled:true,auth:['emby-exchange'],embyExchangeServerId:emby.serverId,mediaIdentity:'tmdb-aired'}})};
 };}};
 const api={serverId:()=>emby.serverId,getCurrentUserId:()=>emby.userId,accessToken:()=>emby.token,serverAddress:()=>emby.address};
 const account=c.TigerestCommunityAccount.get({currentApiClient:()=>api});await account.session.discover();await new Promise(r=>setTimeout(r,0));
 assert.equal(probes,1);await account.mappingSession(emby);assert.equal(probes,1,'backoff avoids poll storms');
 status=200;account.mappingRetryAt=0;await account.mappingSession(emby);assert.equal(probes,2);assert.equal(credentials.at(-1)?.token,emby.token);
 await account.mappingSession(null);status=404;await account.mappingSession(emby);assert.equal(credentials.at(-1)?.mappingAuth,'legacy');
 await account.mappingSession(null);status=401;await account.mappingSession(emby);assert.equal(credentials.at(-1),null);
});
test('comment account subscription emits only identity changes',async()=>{
 const c=context();c.TigerestCommunityBridge=class{constructor(){this.store={};this.setEmby=async()=>{};this.transport=async()=>{throw Error('offline');};}};
 const account=c.TigerestCommunityAccount.get({currentApiClient:()=>null}),changes=[];
 assert.equal(typeof account.subscribe,'function');account.subscribe(change=>changes.push(change));
 account.session.tokens={author:{id:'a',name:'A'}};account.session.onChange();account.session.tokens={author:{id:'a',name:'A'},accessToken:'rotated'};account.session.onChange();
 account.session.tokens=null;account.session.onChange();account.session.tokens={author:{id:'b',name:'B'}};account.session.onChange();
 assert.equal(changes.length,3);
});
test('comment identity switch invalidates hidden public drafts while preserving private draft',()=>{
 const c=context(),{p,state}=pluginState(c);state.channel='private';state.drafts.set('public:work',{text:'author A'});state.drafts.set('private:work',{text:'Emby draft'});
 p.commentIdentityChanged();assert.equal(state.drafts.has('public:work'),false);assert.equal(state.drafts.get('private:work').text,'Emby draft');
});
test('old author send completion cannot clear or unlock a new author composer',async()=>{
 const c=context(),{p,state}=pluginState(c);state.send={disabled:false};let done;p.client.send=()=>new Promise(r=>done=r);
 const send=p.submit(state);state.version++;state.input.value='new author draft';state.busy=true;done({});await send;
 assert.equal(state.input.value,'new author draft');assert.equal(state.busy,true);
});
// Report: the first send after an episode sometimes posted nothing; the button
// locked for a while and unlocked without a word, and a second click worked.
test('a send the service never answered is retried once with the same request ID',async()=>{
 const c=context(),{p,state}=pluginState(c);state.send={disabled:false};p.load=async()=>{};p.resumeFocus=async()=>false;const warnings=[];c.console={warn:line=>warnings.push(line)};
 const ids=[];p.client.request=async(_,o)=>{ids.push(o.body.clientRequestId);if(ids.length===1)throw Object.assign(Error('公共评论网络暂不可用，请稍后重试。'),{code:'NETWORK_UNAVAILABLE',status:0});return {comment:{id:'posted'},replayed:false};};
 await p.submit(state);
 assert.equal(ids.length,2);assert.equal(ids[1],ids[0],'the retry must not create a second comment');
 assert.equal(state.input.value,'','the accepted comment leaves the composer');assert.equal(state.busy,false);
 assert.equal(warnings.length,1);assert.match(warnings[0],/^\[Community\] comment send failed: attempt 1, NETWORK_UNAVAILABLE, status 0, \d+ ms$/);
});
test('a send that fails twice, is refused or is cancelled keeps the draft and says so',async()=>{
 const c=context(),{p,state}=pluginState(c);state.send={disabled:false};p.load=async()=>{};p.resumeFocus=async()=>false;c.console={warn(){}};
 let calls=0;p.client.request=async()=>{calls++;throw Object.assign(Error('公共评论网络暂不可用，请稍后重试。'),{code:'NETWORK_UNAVAILABLE',status:0});};
 await p.submit(state);
 assert.equal(calls,2,'one retry only');assert.equal(state.input.value,'draft');assert.equal(state.busy,false);assert.equal(state.status.textContent,'公共评论网络暂不可用，请稍后重试。');
 calls=0;p.client.cooldownUntil=0;p.client.request=async()=>{calls++;throw Object.assign(Error('内容不符合社区规则，请修改后再试。'),{code:'CONTENT_REJECTED',status:422});};
 await p.submit(state);
 assert.equal(calls,1,'an answer from the service is final');assert.equal(state.status.textContent,'内容不符合社区规则，请修改后再试。');
 calls=0;p.client.request=async()=>{calls++;throw Object.assign(Error('请求已取消'),{name:'AbortError'});};
 await p.submit(state);
 assert.equal(calls,1,'a cancelled send may have reached the service under a request ID that is gone');
 assert.equal(state.input.value,'draft');assert.equal(state.busy,false);assert.equal(state.status.textContent,'评论没有发出去，请再点一次「发表评论」。');
});

function externalMessages(){
 const c=context();c.document=Object.assign(new EventTarget(),{hidden:true,querySelector:()=>null});
 c.TigerestCommunityBridge=class{constructor(){this.store={};this.setEmby=async()=>{};this.transport=async()=>{throw Error('offline');};}};
 let userId='external-user';
 const api={serverId:()=> 'external-server',getCurrentUserId:()=>userId,accessToken:()=> 'private-external-token',serverAddress:()=> 'http://external.invalid'};
 const connectionManager={currentApiClient:()=>api};
 const account=c.TigerestCommunityAccount.get(connectionManager);
 const messages=new c.TigerestCommunityMessages({connectionManager,account});messages.sync();
 return {account,messages,document:c.document,switchUser:next=>{userId=next;account.sync();messages.sync();}};
}

test('mounting a message entry resyncs the active controller only',()=>{
 const {messages,document}=externalMessages();
 let calls=0;
 messages.sync=()=>{calls++;};
 const mount=()=>document.dispatchEvent(new Event('tigerest-message-entry-mounted'));
 mount();
 assert.equal(calls,1,'new headers immediately receive the current message state');
 messages.destroy();
 mount();
 assert.equal(calls,1,'destroyed controllers no longer handle header changes');
});

test('Emby logout blocks message identity callbacks and polls until the external identity changes',()=>{
 const {account,messages,switchUser}=externalMessages();
 assert.ok(messages.client.context);
 account.reset();
 assert.equal(account.session.emby,null,'identity callback must not reattach an Emby session whose logout is pending');
 assert.equal(messages.client.context,null,'message data stays detached during pending Emby logout');
 messages.reset(true);
 for(let poll=0;poll<3;poll++){account.sync();messages.sync();}
 assert.equal(account.session.emby,null,'polling the still-present Emby token must remain blocked');
 assert.equal(messages.client.context,null);
 switchUser('new-external-user');
 assert.equal(account.session.emby.userId,'new-external-user');
 assert.ok(messages.client.context,'a different Emby identity can establish a fresh message context');
 messages.destroy();
});

test('message logout block uses the external session key and explicit sign-in can release it',()=>{
 const {account,messages}=externalMessages();
 messages.reset(true);messages.sync();
 assert.equal(messages.client.context,null,'an external session must be blocked just like a supported private session');
 // Same ordering as the plugin localusersignedin handler.
 account.blockedKey=null;account.sync();messages.reset();messages.sync();
 assert.ok(messages.client.context,'a real sign-in event explicitly releases the message block');
 messages.destroy();
});
test('native code hears who asks for the danmaku: each token once, nobody after signing out or on another server',async()=>{
 const c=context(),told=[];let system={communitySetUser(){}},server=emby.serverId;
 c.TigerestCommunityBridge=class{constructor(){this.system=system;this.store={read:async()=>null,write:async()=>true,remove:async()=>true};this.setEmby=async()=>{};
  this.setUser=async(token,until)=>{told.push([token,until]);};this.transport=async()=>{throw Error('offline');};}};
 const account=c.TigerestCommunityAccount.get({currentApiClient:()=>({serverId:()=>server,getCurrentUserId:()=>'user',accessToken:()=>'emby',serverAddress:()=>emby.address})});
 assert.deepEqual(told,[['',0]],'a page that starts takes back what the one before has said');
 assert.equal(c.TigerestCommunityAccount.current,account);
 const sign=(id,end)=>{account.session.tokens={accessToken:'tga_'+id,expiresAt:new Date(end).toISOString(),author:{id:'a',name:'A'}};account.session.onChange();};
 sign('one',5e12);account.session.onChange();sign('two',6e12);
 assert.deepEqual(told.slice(1),[['tga_one',5e12],['tga_two',6e12]]);
 await account.session.logout().catch(()=>{});assert.deepEqual(told.at(-1),['',0]);
 sign('three',7e12);server='another';account.sync();assert.deepEqual(told.slice(-2),[['tga_three',7e12],['',0]]);
 let kept=0;account.session.keep=async()=>{kept++;return true;};
 assert.equal(await account.keepUser(),true);system={};account.bridge.system=system;assert.equal(await account.keepUser(),false,'where native code has the session itself nothing is renewed here');assert.equal(kept,1);
});
test('the next token is there before one ends, not while nobody looks, and one that failed is not asked for again and again',async()=>{
 const c=context(),told=[],timers=new Map(),listeners={};let count=0,kept=0,hidden=false,playing=false,now=1e12;
 c.Date=class extends Date{static now(){return now;}};c.document={get hidden(){return hidden;},addEventListener(name,run){listeners[name]=run;},querySelector:()=>null};
 c.playbackManager={isPlaying:()=>playing};
 c.setTimeout=(run,wait)=>{timers.set(++count,{run,wait});return count;};c.clearTimeout=id=>timers.delete(id);
 c.TigerestCommunityBridge=class{constructor(){this.system={communitySetUser(){}};this.store={read:async()=>null,write:async()=>true,remove:async()=>true};this.setEmby=async()=>{};
  this.setUser=async(token,until)=>{told.push([token,until]);};this.transport=async()=>{throw Error('offline');};}};
 const account=c.TigerestCommunityAccount.get({currentApiClient:()=>({serverId:()=>emby.serverId,getCurrentUserId:()=>'user',accessToken:()=>'emby',serverAddress:()=>emby.address})});
 account.session.keep=async()=>{kept++;return true;};
 const sign=(id,end)=>{account.session.tokens=id?{accessToken:'tga_'+id,expiresAt:new Date(end).toISOString(),author:{id:'a',name:'A'}}:null;account.session.onChange();};
 const due=()=>[...timers.values()].filter(one=>one.wait>=5000&&one.wait<9e5),ring=()=>{const [id,one]=[...timers].find(([,one])=>due().includes(one));timers.delete(id);one.run();};
 timers.clear();sign('one',now+900000);assert.deepEqual(due().map(one=>one.wait),[790000],'110 seconds before its end');
 sign('one',now+900000);assert.equal(due().length,1,'one timer');
 now+=790000;ring();assert.equal(kept,1);assert.equal(due().length,0,'a renewal that brings nothing is not repeated by the clock');
 sign('two',now+900000);assert.equal(due().length,1);
 hidden=true;ring();assert.equal(kept,1,'nobody looks, nothing plays');
 sign('three',now+900000);playing=true;ring();assert.equal(kept,2,'the picture of a film stands before the page');
 playing=false;listeners.visibilitychange();assert.equal(kept,2);hidden=false;listeners.visibilitychange();assert.equal(kept,3,'seen again');
 sign('four',now+900000);sign(null);assert.equal(due().length,0,'signed out');listeners.visibilitychange();assert.equal(kept,3);
});
