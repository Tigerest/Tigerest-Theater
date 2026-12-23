// A stand-in for Emby's page: two works, a router whose views come with Emby's events, and a comment
// account that answers by itself. For test_native_pages_ui.cjs and test_native_pages_link.cjs.
const items={show:{Id:'show',Type:'Series',Name:'某部番',ProviderIds:{Tmdb:'100'},DisplayOrder:'aired'},episode:{Id:'episode',Type:'Episode',Name:'第三集',SeriesId:'show',SeriesName:'某部番',ParentIndexNumber:1,IndexNumber:3}};
const client={serverId:()=>'fixture',getCurrentUserId:()=>'user',accessToken:()=>'token',serverAddress:()=>location.origin,isLoggedIn:()=>true,getItem:async(user,id)=>({...items[id]}),getItems:async()=>({Items:[items.show],TotalRecordCount:1}),getImageUrl:(id,o)=>'/'+id+'?'+o.type};
TigerestCommunityClient.supported=session=>!!session?.token;TigerestCommunityClient.trustedServerId='fixture';
const author={id:'a',name:'小河',avatarPath:null},comments=Array.from({length:12},(all,index)=>({id:'c'+index,author,body:'第 '+(index+1)+' 条评论，写得长一点才看得出换行和间距。',state:'visible',createdAt:'2026-10-01T02:00:00Z',replyCount:0,permissions:{canReply:true},replies:[]}));
window.asked=[];
window.fetch=async()=>{throw Error('nothing goes out');};
const request=async(url,options={})=>{asked.push(url);await new Promise(done=>setTimeout(done,10));
 if(url==='/me')return {author,isCommentAdmin:false,muted:false,muteState:'none'};
 if(url==='/topics/resolve')return {id:options.body.scope+'-topic',title:'验收',scope:options.body.scope};
 return {items:comments,nextCursor:null,rootCount:comments.length};};
const account={session:{setSession(){},fingerprint:'one',discover:async()=>{},terms:()=>null,moderation:()=>false,tokens:{},request},avatars:null,subscribe(){},subscribeProfile(){},sync(){},reset(){},show(){}};
window.TigerestCommunityAccount={get:()=>account};
const on={},events={on:(o,n,f)=>(on[n]||=[]).push(f),off(){}};let current={};
window.go=(path,params={})=>{const old=current.view,view=document.createElement('div');view.className='view '+(path==='/item'?'itemView view-item-item':'home');
 if(old){old.dispatchEvent(new CustomEvent('viewbeforehide',{bubbles:true}));old.classList.add('hide');}
 view.innerHTML='<div class="stubborn">页面内容</div><div class="details-additionalContent"></div>';document.getElementById('pages').append(view);
 const detail={path,contextPath:path,params,view};view.dispatchEvent(new CustomEvent('viewbeforeshow',{bubbles:true,detail}));current=detail;document.body.classList.toggle('tg-home-active',path==='/home');
 view.dispatchEvent(new CustomEvent('viewshow',{bubbles:true,detail}));if(params.id)view.dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item:{...items[params.id]}}}));return view;};
window.router={showItem:async item=>{router.shown=item.Id;go('/item',{id:item.Id});},show:async route=>go('/item',{id:new URLSearchParams(route.split('?')[1]).get('id')}),back(){go('/home');},goHome(){go('/home');}};
const services={connectionManager:{currentApiClient:()=>client},events,appRouter:router,playbackManager:{},viewManager:{currentViewInfo:()=>current}};
window.community=new _communityPlugin(services);community.messages=null;go('/home');new _nativePagesPlugin(services);
window.seen=node=>!!node&&getComputedStyle(node).visibility==='visible'&&node.getBoundingClientRect().width>0;
