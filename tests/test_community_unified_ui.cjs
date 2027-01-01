// The complete account stack must keep trusted announcement replies on their original topic.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const withBrowser=require('./community_browser.cjs');
const files=['communityClient','communityBridge','communitySession','communityPublicClient','communityAvatar','communityAccount','communityMessages','communityPlugin'];
const routes=Object.fromEntries(files.map(f=>['/'+f+'.js',{path:path.join(__dirname,'../native/'+f+'.js')}]));
routes['/']={type:'text/html',body:'<html><meta charset="utf-8"><style>body{margin:32px;background:#151923;color:#e7edf7;font:16px "Microsoft YaHei",sans-serif}.itemView{max-width:1050px;margin:auto}.headerRight{text-align:right}</style><div class="headerRight"></div><div class="itemView"><h1>公告影片</h1><div class="peopleSection"></div></div>'+files.map(f=>'<script src="/'+f+'.js"></script>').join('')+'</html>'};
withBrowser(routes,async({evaluate,call})=>{
 const waitFor=async expression=>{for(let i=0;i<100;i++){if(await evaluate(expression))return;await new Promise(r=>setTimeout(r,50));}throw Error('Timed out: '+expression);};
 await evaluate(`
 window.requests=[];window.publicCalls=[];window.oldItems=null;window.series={Id:'series',Type:'Series',ProviderIds:{Tmdb:'4242'},DisplayOrder:'Aired'};window.shows=[];window.topicScope='work';let listener;
 window.fixtureAuthor={id:'admin',name:'公告管理员',avatarPath:null};
 window.fixtureRoot={id:'announcement',topicId:'original-topic',rootId:null,state:'visible',body:'公告正文',author:fixtureAuthor,createdAt:'2026-10-01T00:00:00Z',permissions:{canReply:true,canDelete:true,canModerate:true},replies:[],replyCount:1};
 window.fixtureReply={id:'announcement-reply',topicId:'original-topic',rootId:'announcement',replyToId:'announcement',state:'visible',body:'原公告下的回复',author:fixtureAuthor,replyToAuthor:fixtureAuthor,createdAt:'2026-10-01T00:01:00Z',permissions:{canReply:true,canDelete:true,canModerate:true}};
 window.fetch=async(url,options={})=>{
  const parsed=new URL(url),p=parsed.pathname.replace('/community/v1',''),body=options.body?JSON.parse(options.body):null;
  if(!parsed.pathname.startsWith('/community/v1/'))throw Error('Unexpected fixture request');
  requests.push({path:p,search:parsed.search,method:options.method||'GET',body,headers:options.headers});
  let data;
  if(p==='/me')data={author:fixtureAuthor,isCommentAdmin:true,muted:false};
  else if(p==='/topics/resolve'){topicScope=body.scope;data={id:'original-topic',scope:body.scope,title:'公告影片'};}
  else if(p==='/topics/original-topic/comments')data={items:oldItems||[fixtureRoot],nextCursor:null,rootCount:(oldItems||[fixtureRoot]).length};
  else if(p==='/comments/announcement/replies')data=options.method==='POST'?{comment:fixtureReply,replayed:false}:{items:[fixtureReply],nextCursor:null};
  else data={items:[],nextCursor:null,unreadCount:0,readThroughToken:'fixture-read'};
  return new Response(JSON.stringify({data}),{status:200,headers:{'Content-Type':'application/json'}});
 };
 window.api={system:{communityResponse:{connect:f=>listener=f},communityCancel(){},communitySetEmbySession(s,cb){cb(true)},communityCredential(op,k,v,cb){cb({ok:true,value:''})},communityRequest(id,r){
  publicCalls.push(r.path);
  const respond=data=>setTimeout(()=>listener(id,{status:200,body:JSON.stringify({data}),headers:{}}),0);
  if(r.path==='/capabilities'){window.completeCapabilities=()=>respond({enabled:true,auth:['password','emby-exchange'],embyExchangeServerId:'62526c3bf747439c99327ddec5fed4a8',registrationEnabled:true,mediaIdentity:'tmdb-aired'});return;}
  if(r.path.startsWith('/auth/'))respond({accessToken:'fixture-access',refreshToken:'fixture-refresh',tokenType:'Bearer',expiresAt:'2099-01-01T00:00:00Z',refreshExpiresAt:'2099-02-01T00:00:00Z',author:fixtureAuthor});
  else if(r.path==='/me')respond({author:fixtureAuthor,isCommentAdmin:false});
  else if(r.path==='/topics/resolve'){const body=JSON.parse(r.body);window.publicTopic=body;respond({id:'public-'+body.scope,scope:body.scope,title:'公共话题'});}
  else respond({items:[],nextCursor:null,unreadCount:0});
 }}};
 window.emby={serverId:()=> '62526c3bf747439c99327ddec5fed4a8',getCurrentUserId:()=> 'fixture-user',accessToken:()=> 'fixture-emby',getItems:async()=>{shows.push(1);return {Items:series?[series]:[]};},serverAddress:()=> 'https://nas.tigerest.top:18445'};
 window.plugin=new _communityPlugin({connectionManager:{currentApiClient:()=>emby},appRouter:{show:async route=>{window.lastRoute=route;}}});
 document.querySelector('.itemView').dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item:{Id:'announcement-item',Type:'Movie',Name:'公告影片'}}}));
 `);
 await waitFor(`typeof completeCapabilities==='function'`);
 assert.equal(await evaluate(`requests.length`),0,'unverified trust must not issue private requests');
 await evaluate(`completeCapabilities()`);
 await waitFor(`!plugin.state.loading`);
 assert.equal(await evaluate(`plugin.state.topic?.id`),'original-topic','trusted announcements without TMDB metadata keep their original discussion');
 assert.equal(await evaluate(`document.querySelector('#tigerest-community h2').textContent`),'评论区');
 assert.equal(await evaluate(`Array.from(document.querySelectorAll('#tigerest-community button')).some(b=>/切换到.*评论/.test(b.textContent))`),false,'one discussion has no public/private toggle');
 assert.equal(await evaluate(`plugin.state.list.textContent.includes('公告正文')`),true);
 assert.equal(await evaluate(`publicCalls.includes('/topics/resolve')`),false,'trusted details resolve using the Emby item');
 assert.equal(await evaluate(`Array.from(document.querySelectorAll('#tigerest-community button')).some(b=>b.textContent==='管理删除')`),true,'moderation permissions survive automatic routing');
 assert.equal(await evaluate(`Array.from(document.querySelectorAll('#tigerest-community button')).some(b=>b.textContent==='上报问题'&&!b.hidden)`),true,'private report action remains available');
 // v1 no longer accepts posts: the original discussion stays readable, without a composer or replies.
 assert.equal(await evaluate(`plugin.state.composer.hidden&&!plugin.state.readOnlyNote.hidden`),true,'the dedicated discussion is read-only');
 assert.equal(await evaluate(`Array.from(plugin.state.list.querySelectorAll('button')).some(b=>b.textContent==='回复')`),false,'read-only discussions offer no reply');
 assert.equal(await evaluate(`requests.some(r=>r.method==='POST'&&r.path!=='/topics/resolve')`),false);
 await evaluate(`plugin.openDiscussion({availability:'available',location:{embyServerId:emby.serverId(),itemId:'announcement-item',scope:'work',topicId:'original-topic',rootId:'announcement',commentId:'announcement-reply',canNavigate:true}})`);
 await waitFor(`!plugin.state.loading`);
 assert.equal(await evaluate(`document.querySelector('[data-comment-id="announcement-reply"]')?.classList.contains('tc-highlight')`),true,'notification anchors still locate the original reply');
 if(process.env.TIGEREST_COMMUNITY_SCREENSHOT){
  await call('Emulation.setDeviceMetricsOverride',{width:1280,height:960,deviceScaleFactor:1,mobile:false});
  await evaluate(`window.scrollTo(0,0)`);
  const screenshot=await call('Page.captureScreenshot',{format:'png',captureBeyondViewport:true});
  fs.mkdirSync(path.dirname(process.env.TIGEREST_COMMUNITY_SCREENSHOT),{recursive:true});
  fs.writeFileSync(process.env.TIGEREST_COMMUNITY_SCREENSHOT,Buffer.from(screenshot.data,'base64'));
 }
 await evaluate(`Array.from(document.querySelectorAll('#tigerest-community button')).find(b=>b.textContent==='上报问题').click()`);
 await waitFor(`!!document.querySelector('#tigerest-report-form')`);
 assert.equal(await evaluate(`plugin.messages.client.public===true`),false,'report action keeps the private message client');
 // The panel says only what holds for this work, and opens where one can write.
 const seen=()=>evaluate(`(()=>{const {state}=plugin,shown=node=>!!node.getClientRects().length;return {channel:state.channel,scope:state.scope,note:shown(state.readOnlyNote)?state.readOnlyNote.textContent:'',write:shown(state.composer)&&!state.input.disabled,
  tabs:[...state.panel.querySelectorAll('[data-channel],[data-scope]')].filter(shown).map(tab=>tab.textContent+(tab.getAttribute('aria-pressed')==='true'?'*':'')),status:state.status.textContent,label:state.topicLabel.textContent,list:state.list.textContent};})()`);
 const open=async item=>{await evaluate(`plugin.close();requests.length=0;publicCalls.length=0;document.querySelector('.itemView').dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item:${JSON.stringify(item)}}}))`);await waitFor(`!plugin.state.loading`);return seen();};
 const press=async text=>{await evaluate(`(()=>{const tab=[...plugin.state.panel.querySelectorAll('[data-channel],[data-scope]')].find(tab=>tab.textContent===${JSON.stringify(text)});tab.focus();tab.click();})()`);await waitFor(`!plugin.state.loading`);return seen();};
 const message=async(id,scope='work')=>{await evaluate(`plugin.openDiscussion({availability:'available',location:{embyServerId:emby.serverId(),itemId:${JSON.stringify(id)},scope:'${scope}',topicId:'original-topic',rootId:'announcement',commentId:'announcement-reply',canNavigate:true}})`);await waitFor(`!plugin.state.loading`);return seen();};
 const NONE='这部作品缺少可靠的 TMDB 信息，暂时不能发表评论。',OLD='旧的专属评论只能查看。想发言请到「公共评论」。';
 let view=await open({Id:'announcement-item',Type:'Movie',Name:'公告影片'});
 assert.deepEqual([view.channel,view.note,view.write,view.tabs,view.status,view.label],['private',NONE,false,['作品评论*'],'','作品 · 公告影片']);
 // A work with a TMDB identity: public, and not a word about the old comments nobody asked for.
 const film={Id:'film',Type:'Movie',Name:'影片',ProviderIds:{Tmdb:'77'}};
 view=await open(film);
 assert.deepEqual([view.channel,view.note,view.write,view.tabs],['public','',true,['作品评论*']]);
 assert.equal(await evaluate(`requests.length`),0,'no request to the old service just to know');
 // A message leads to an old comment of the same work: readable, and the way to write stands beside it.
 view=await message('film');
 assert.deepEqual([view.channel,view.note,view.write,view.tabs],['private',OLD,false,['公共评论','旧的专属评论*','作品评论*']]);
 assert.equal(await evaluate(`document.querySelector('[data-comment-id="announcement-reply"]')?.classList.contains('tc-highlight')`),true);
 const shot=async name=>{if(!process.env.TIGEREST_COMMUNITY_SCREENSHOT)return;const picture=await call('Page.captureScreenshot',{format:'png',captureBeyondViewport:true});fs.writeFileSync(process.env.TIGEREST_COMMUNITY_SCREENSHOT.replace(/(\.png)?$/,'-'+name+'.png'),Buffer.from(picture.data,'base64'));};
 await shot('old');
 view=await press('公共评论');
 assert.deepEqual([view.channel,view.note,view.write,view.tabs],['public','',true,['公共评论*','旧的专属评论','作品评论*']],'the old ones hold a comment and keep their tab');
 assert.equal(await evaluate(`document.activeElement.dataset.channel`),'public','the focus stays where it was pressed');
 await shot('public');
 view=await press('旧的专属评论');
 assert.deepEqual([view.channel,view.note],['private',OLD]);
 // Old comments that are gone: nothing to come back to, and nothing vanishes under the focus.
 await evaluate(`oldItems=[]`);
 await open(film);view=await message('film');
 assert.deepEqual([view.channel,view.list,view.tabs],['private','暂无评论。',['公共评论','旧的专属评论*','作品评论*']]);
 view=await press('公共评论');
 assert.deepEqual([view.channel,view.tabs,await evaluate(`document.activeElement.dataset.channel`)],['public',['公共评论*','作品评论*'],'public']);
 await evaluate(`document.activeElement.blur();plugin.load(plugin.state,true)`);await waitFor(`!plugin.state.loading`);
 assert.deepEqual((await seen()).tabs,['作品评论*']);
 await evaluate(`oldItems=null`);
 // An episode: its own comments; of a show counted another way the comments of the work, since those are open.
 const episode={Id:'episode',Type:'Episode',Name:'第二集',SeriesId:'series',ParentIndexNumber:1,IndexNumber:2};
 view=await open(episode);
 assert.deepEqual([view.channel,view.scope,view.write,view.tabs],['public','episode',true,['本集评论*','作品评论']]);
 await evaluate(`series.DisplayOrder='dvd'`);
 view=await open(episode);
 assert.deepEqual([view.channel,view.scope,view.write,view.note,view.tabs],['public','work',true,'',['本集评论','作品评论*']]);
 assert.equal(await evaluate(`requests.length`),0);
 view=await press('本集评论');
 assert.deepEqual([view.channel,view.scope,view.write,view.note,view.tabs],['private','episode',false,OLD,['公共评论','旧的专属评论*','本集评论*','作品评论']]);
 view=await press('公共评论');
 assert.deepEqual([view.channel,view.scope,view.write,view.tabs],['public','work',true,['公共评论*','旧的专属评论','本集评论','作品评论*']]);
 // Old comments of an episode, opened by a message: the show is asked for, since it alone says whether one can write.
 await evaluate(`series.DisplayOrder='Aired';plugin.close();shows.length=0;document.querySelector('.itemView').dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item:{Id:'other',Type:'Movie',ProviderIds:{Tmdb:'5'}}}}));plugin.pendingFocus={itemId:'episode',scope:'episode',topicId:'original-topic',rootId:'announcement',commentId:'announcement',sessionKey:JSON.stringify(plugin.session()),channel:'private'};document.querySelector('.itemView').dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item:${JSON.stringify(episode)}}}))`);
 await waitFor(`plugin.state.item.Id==='episode'&&!plugin.state.loading`);
 view=await seen();
 assert.deepEqual([view.channel,view.scope,view.note,view.tabs,await evaluate(`shows.length`)],['private','episode',OLD,['公共评论','旧的专属评论*','本集评论*','作品评论'],1]);
 view=await press('作品评论');
 assert.deepEqual([view.channel,view.scope],['private','work'],'who reads the old comments goes on reading them');
 view=await press('公共评论');
 assert.deepEqual([view.channel,view.scope,view.write],['public','work',true]);
 await evaluate(`series=null`);
 view=await open(episode);
 assert.deepEqual([view.channel,view.scope,view.note,view.tabs],['private','episode',NONE,['本集评论*','作品评论']]);
 // The show cannot be asked for: the old comments open all the same, and nothing is claimed about the work.
 await evaluate(`emby.getItems=async()=>{throw Error('offline')};plugin.close();plugin.pendingFocus={itemId:'episode',scope:'episode',topicId:'original-topic',rootId:null,commentId:null,sessionKey:JSON.stringify(plugin.session()),channel:'private'};document.querySelector('.itemView').dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item:${JSON.stringify(episode)}}}))`);
 await waitFor(`!plugin.state.loading`);
 view=await seen();
 assert.deepEqual([view.note,view.tabs,view.list.includes('公告正文')],['旧的专属评论只能查看。',['本集评论*','作品评论'],true]);
 // On somebody's own server there are no old comments: the reason stands where the comments would be.
 await evaluate(`emby.serverId=()=>'own-server';emby.serverAddress=()=>'https://media.example'`);
 view=await open({Id:'home-video',Type:'Movie',Name:'影片'});
 assert.deepEqual([view.channel,view.status,view.write,view.tabs,await evaluate(`requests.length`)],['public',NONE,false,['作品评论*'],0]);
 await evaluate(`plugin.destroy()`);
 console.log('unified trusted announcement detail, read-only discussion, notification anchor, moderation and report fixture passed');
}).catch(error=>{console.error(error);process.exitCode=1;});
