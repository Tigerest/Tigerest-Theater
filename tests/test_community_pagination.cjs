// Shared desktop/Android fixture: all API data stays inside this browser profile.
const assert = require('node:assert/strict');
const path = require('node:path');
const withBrowser = require('./community_browser.cjs');

// Match Emby's detail template: page padding lives on section headings/scrollers,
// and complete cast/media sections are siblings inside details-additionalContent.
const detailSections = '<section class="overviewSection padded-left padded-left-page padded-right"><h2>简介</h2></section><div class="details-additionalContent"><section class="verticalSection peopleSection"><h2 class="sectionTitle sectionTitle-cards padded-left padded-left-page padded-right">演职人员</h2><div class="emby-scroller scroller padded-left padded-left-page padded-right"><span>演员</span></div></section><section class="verticalSection mediaInfoSection"><h2 class="sectionTitle sectionTitle-cards padded-left padded-left-page padded-right">媒体信息</h2></section></div>';
const routes = {
    '/': {type:'text/html', body:'<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;background:#151923;color:white;font:16px sans-serif}.itemMainScrollSlider{display:flex;flex-direction:column;width:100%}.detailSection{padding:24px 5%}h2{margin:0}.padded-left,.padded-left-page{padding-inline-start:3.4%}.padded-right{padding-inline-end:3.4%}.sectionTitle-cards{margin-inline:11px}.scroller{display:flex;overflow:auto;height:140px}</style><div class="itemView"><div class="itemMainScrollSlider"></div></div><script src="/client.js"></script><script src="/plugin.js"></script>'},
    '/client.js': {path:path.join(__dirname,'../native/communityClient.js')},
    '/plugin.js': {path:path.join(__dirname,'../native/communityPlugin.js')},
    '/live.js': {path:path.join(__dirname,'../native/liveMotion.js')}
};
// Reproduce bundled WebView CSS on a desktop browser without needing a device.
if(process.argv.includes('--android-css')){
    routes['/android-responsive.css']={type:'text/css',path:path.join(__dirname,'../android/app/src/main/assets/androidResponsive.css')};
    routes['/'].body+='<link rel="stylesheet" href="/android-responsive.css">';
}
withBrowser(routes, async ({evaluate,call}) => {
    await call('Emulation.setDeviceMetricsOverride',{width:1440,height:1000,deviceScaleFactor:1,mobile:false});
    await evaluate(`(() => {
        window.fixtureFailures=[];
        window.check=(value,message)=>{if(!value)throw Error(message);};
        window.textLeft=el=>{const range=document.createRange();range.selectNodeContents(el);return range.getBoundingClientRect().left;};
        // Alignment runs in the next animation frame; a timer alone can win that race.
        window.tick=()=>new Promise(r=>setTimeout(()=>requestAnimationFrame(()=>requestAnimationFrame(r)),40));
        window.author={id:'author',name:'测试用户',avatarPath:null};
        window.root=(scope,n)=>({id:scope+'-'+n,topicId:scope+'-topic',rootId:null,state:'visible',body:'第 '+n+' 条主评论',createdAt:'2026-10-01T02:00:00Z',author,
            permissions:{canReply:true,canDelete:true},replyCount:1,replies:[{id:scope+'-'+n+'-reply',rootId:scope+'-'+n,state:'visible',body:'随主评论显示的回复',author,permissions:{canReply:true}}],repliesNextCursor:null});
        window.setup=async (sections=${JSON.stringify(detailSections)})=>{
            window.plugin?.destroy();
            const view=document.querySelector('.itemView');view.querySelector('.itemMainScrollSlider').innerHTML=sections;
            window.requests=[];window.hold=null;window.pending=null;window.failNext=false;window.missing=false;window.token='fixture-token';
            window.roots={episode:Array.from({length:25},(_,n)=>root('episode',n+1)),work:Array.from({length:13},(_,n)=>root('work',n+1))};
            window.fetch=async(url,options)=>{
                const u=new URL(url),p=u.pathname.split('/v1')[1];
                const record={path:p,query:u.searchParams.toString(),options};requests.push(record);
                let data={};
                if(p==='/me')data={author,isCommentAdmin:false,muted:false};
                else if(p==='/topics/resolve')data={id:JSON.parse(options.body).scope+'-topic',title:'作品'};
                else if(p.startsWith('/topics/')&&options.method==='GET'){
                    const scope=p.includes('episode-topic')?'episode':'work',items=roots[scope];
                    if(missing&&u.searchParams.has('anchorId'))return Response.json({error:{code:'NOT_FOUND'}},{status:404});
                    const offset=u.searchParams.has('anchorId')?items.findIndex(r=>r.id===u.searchParams.get('anchorId')):Number(u.searchParams.get('cursor')?.split(':')[1]||0);
                    const limit=Number(u.searchParams.get('limit'));
                    data={items:items.slice(offset,offset+limit),nextCursor:offset+limit<items.length?scope+':'+(offset+limit):null,rootCount:items.length};
                    if(failNext){failNext=false;throw Error('offline');}
                }else if(p.includes('/replies')&&options.method==='GET')data={items:[{id:'episode-21-later',rootId:'episode-21',state:'visible',body:'消息中的目标回复',author,permissions:{canReply:true}}],nextCursor:null};
                else if(options.method==='POST'&&p.endsWith('/comments')){roots.episode.unshift(root('episode',99));data={comment:root('episode',99)};}
                else if(options.method==='DELETE'){const id=p.split('/').pop();for(const scope of ['episode','work'])roots[scope]=roots[scope].filter(r=>r.id!==id);}
                if(hold?.(record))return new Promise(resolve=>{window.pending={record,release:()=>resolve(Response.json({data}))};});
                return Response.json({data});
            };
            const api={serverId:()=> '62526c3bf747439c99327ddec5fed4a8',getCurrentUserId:()=> 'user',accessToken:()=>token,serverAddress:()=> 'https://nas.tigerest.top:18445'};
            window.TigerestCommunityAccount=undefined; window.TigerestCommunityClient.trustedServerId=undefined; window.plugin=new window._communityPlugin({connectionManager:{currentApiClient:()=>api},events:{on:()=>{},off:()=>{}},appRouter:{show:async()=>{}}});
            window.show=(id='episode')=>view.dispatchEvent(new CustomEvent('itemshow',{bubbles:true,detail:{item:{Id:id,Type:'Episode',Name:'剧集'}}}));
            window.click=label=>{const b=Array.from(plugin.state.panel.querySelectorAll('button')).find(b=>b.textContent===label&&!b.hidden);check(b,'missing button '+label);b.click();};
            window.ids=()=>Array.from(plugin.state.list.children).map(row=>row.dataset.commentId).filter(Boolean);
            window.discuss=()=>plugin.openDiscussion({availability:'available',location:{embyServerId:api.serverId(),itemId:'episode',scope:'episode',topicId:'episode-topic',rootId:'episode-21',commentId:'episode-21-later',canNavigate:true}});
            show();await tick();
        };
    })()`);
    const cases = {
        'detail mutation bursts coalesce alignment before paint': `await setup('<section class="detailSection peopleSection"><h2>Cast</h2><div class="scroller"></div></section>');await tick();let reads=0;const align=plugin.alignPanel;plugin.alignPanel=function(state){reads++;return align.call(this,state);};const heading=document.querySelector('.peopleSection h2'),cards=document.querySelector('.peopleSection .scroller');for(let i=0;i<12;i++){heading.style.marginLeft=(i+1)+'px';cards.textContent='Loaded '+i;await Promise.resolve();}await Promise.resolve();check(reads===0,'mutation callbacks must not synchronously force repeated layout; got '+reads);await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));check(reads<=2,'one pending measurement per frame, including a possible resize notification');check(Math.abs(parseFloat(plugin.state.content.style.paddingLeft)-(heading.getBoundingClientRect().left-plugin.state.panel.getBoundingClientRect().left))<.5,'scheduled measurement uses the latest heading geometry');`,
        'closing detail cancels pending alignment': `await setup('<section class="detailSection peopleSection"><h2>Cast</h2><div class="scroller"></div></section>');await tick();let reads=0;const align=plugin.alignPanel;plugin.alignPanel=function(state){reads++;return align.call(this,state);};document.querySelector('.peopleSection .scroller').textContent='late';await Promise.resolve();plugin.close();await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));check(reads===0,'closed view must not be measured');check(!document.querySelector('#tigerest-community'),'closed panel stays removed');`,
        'Emby detail hierarchy inherits page padding': `await setup('<div class="details-additionalContent"><div class="verticalSection peopleSection"><h2 class="sectionTitle sectionTitle-cards padded-left padded-left-page padded-right">演职人员</h2><div class="emby-scroller"><div class="scrollSlider peopleItemsContainer">演员卡片</div></div></div><div class="verticalSection chaptersSection"><h2>章节</h2></div></div>');const style=document.createElement('style');style.textContent='.padded-left-page{padding-inline-start:3.4%}.padded-right{padding-inline-end:3.4%}.sectionTitle-cards{margin-inline:11px!important}';document.head.appendChild(style);await tick();const textLeft=el=>{const r=document.createRange();r.selectNodeContents(el);return r.getBoundingClientRect().left;};check(Math.abs(textLeft(plugin.state.panel.querySelector('h2'))-textLeft(document.querySelector('.peopleSection h2')))<2,'Emby padded heading text aligns');check(plugin.state.panel.parentElement.classList.contains('details-additionalContent'),'panel is cast section sibling');style.remove();`,
        'position and page-content alignment': `await setup();const p=plugin.state.panel,c=document.querySelector('.peopleSection');check(p.nextElementSibling===c,'comments must precede the whole cast section');check(!p.closest('.scroller'),'comments cannot be inside cast scroller');check(Math.abs(textLeft(p.querySelector('h2'))-textLeft(c.querySelector('h2')))<2,'comment and cast heading text share left edge');`,
        'hidden cast does not collapse comment content': `await setup('<section class="detailSection peopleSection" style="display:none"><h2>演职人员</h2></section>');const p=plugin.state.panel,c=plugin.state.content;check(c.getBoundingClientRect().right<=p.getBoundingClientRect().right+1,'hidden cast cannot create oversized padding');check(parseFloat(getComputedStyle(c).paddingRight)<=48,'hidden section uses normal fallback gutter');document.querySelector('.peopleSection').style.display='block';plugin.alignPanel(plugin.state);check(Math.abs(textLeft(p.querySelector('h2'))-textLeft(document.querySelector('.peopleSection h2')))<2,'visible cast restores heading alignment');`,
        'fallback placement and late cast insertion': `await setup('<section class="detailSection overviewSection"><h2>简介</h2></section><section class="detailSection chaptersSection"><h2>章节</h2></section><section class="detailSection mediaInfoSection"><h2>媒体信息</h2></section>');check(plugin.state.panel.nextElementSibling.classList.contains('chaptersSection'),'no cast: comments before chapters');const cast=document.createElement('section');cast.className='detailSection peopleSection';cast.innerHTML='<h2>演职人员</h2><div class="scroller"></div>';document.querySelector('.overviewSection').after(cast);await tick();check(plugin.state.panel.nextElementSibling===cast,'late cast render repositions panel');`,
        'ten root pages replace previous roots and retain attached replies': `await setup();check(ids().length===10,'first page must contain exactly 10 roots');check(ids()[0]==='episode-1'&&ids()[9]==='episode-10','first page range');check(plugin.state.list.querySelectorAll('.tc-replies [data-comment-id]').length===10,'replies remain attached');click('下一页');await tick();check(ids().length===10&&ids()[0]==='episode-11'&&ids()[9]==='episode-20','second page replaces roots');click('下一页');await tick();check(ids().length===5&&ids()[0]==='episode-21','last page remainder');check(Array.from(plugin.state.panel.querySelectorAll('button')).find(b=>b.textContent==='下一页').disabled,'last page disables next');click('上一页');await tick();check(ids()[0]==='episode-11'&&ids().length===10,'previous page works');check(requests.filter(r=>r.path.endsWith('/comments')).every(r=>new URLSearchParams(r.query).get('limit')==='10'),'all root requests bounded to 10');`,
        'scope histories remain independent and refresh returns to newest': `await setup();click('下一页');await tick();click('作品评论');await tick();check(ids()[0]==='work-1','work starts on own first page');click('下一页');await tick();check(ids()[0]==='work-11','work own second page');click('本集评论');await tick();check(ids()[0]==='episode-11','episode restores own page');click('刷新评论');await tick();check(ids()[0]==='episode-1','refresh returns to newest');click('作品评论');await tick();check(ids()[0]==='work-11','refresh does not change other scope');`,
        'deep link to another scope clears the previous reply target': `await setup();plugin.state.reply={id:'episode-1',rootId:null,author:{id:'episode-author',name:'甲'}};plugin.updateComposer(plugin.state);plugin.state.input.value='本集回复草稿';plugin.state.input.dispatchEvent(new Event('input'));await plugin.openDiscussion({availability:'available',location:{embyServerId:'62526c3bf747439c99327ddec5fed4a8',itemId:'episode',scope:'work',topicId:'work-topic',rootId:'work-11',commentId:'work-11',canNavigate:true}});check(ids()[0]==='work-11','deep link switches scope');check(!plugin.state.reply&&plugin.state.input.value==='','previous scope reply cannot be sent into new scope');`,
        'empty discussion and rapid clicks keep page navigation bounded': `await setup();roots.episode=[];click('刷新评论');await tick();check(ids().length===0&&plugin.state.list.textContent.includes('暂无评论'),'empty discussion has readable state');check(Array.from(plugin.state.panel.querySelectorAll('button')).filter(b=>['上一页','下一页'].includes(b.textContent)).every(b=>b.disabled),'empty list has no page navigation');await setup();hold=r=>r.path.endsWith('/comments')&&r.query.includes('cursor=');click('下一页');click('下一页');await tick();check(requests.filter(r=>r.path.endsWith('/comments')).length===2,'double click starts only one next-page request');hold=null;pending.release();await tick();check(ids()[0]==='episode-11'&&ids().length===10,'double click cannot skip a page');`,
        'failed page preserves current rows and can retry': `await setup();failNext=true;click('下一页');await tick();check(ids()[0]==='episode-1'&&ids().length===10,'failed page keeps visible rows');click('下一页');await tick();check(ids()[0]==='episode-11','retry loads the requested page');`,
        'a discussion that cannot be read does not go on loading': `await setup();plugin.close();failNext=true;show('other');await tick();check(plugin.state.topicLabel.textContent==='','still says: '+plugin.state.topicLabel.textContent);check(plugin.state.status.textContent,'and says why');click('刷新评论');await tick();check(plugin.state.topicLabel.textContent.startsWith('本集 · '),'then it is there: '+plugin.state.topicLabel.textContent);`,
        'tab changes cancel and reject a late page': `await setup();hold=r=>r.path.endsWith('/comments')&&r.query.includes('cursor=');click('下一页');await tick();const old=pending;check(old,'pending next page');hold=null;click('作品评论');await tick();check(old.record.options.signal.aborted,'tab change aborts old page request');old.release();await tick();check(ids()[0]==='work-1'&&ids().length===10,'late page cannot append into another topic');`,
        'navigation and logout cancel late pages': `await setup();hold=r=>r.path.endsWith('/comments')&&r.query.includes('cursor=');click('下一页');await tick();const old=pending;hold=null;show('other-episode');await tick();old.release();await tick();check(ids()[0]==='episode-1'&&ids().length===10,'old detail page cannot affect new item');hold=r=>r.path.endsWith('/comments')&&r.query.includes('cursor=');click('下一页');await tick();const stale=pending;plugin.sessionChanged();stale.release();await tick();check(!document.querySelector('#tigerest-community'),'logout cannot remount late roots');`,
        'deep link keeps later root/reply, paginates, and returns to newest': `await setup();roots.episode.push(...Array.from({length:10},(_,n)=>root('episode',n+26)));await discuss();check(ids()[0]==='episode-21'&&ids().length===10,'anchor opens a later root without fetching all preceding pages');check(document.querySelector('[data-comment-id="episode-21-later"]').classList.contains('tc-highlight'),'later reply is highlighted');check(requests.filter(r=>r.path.endsWith('/comments')).length===2,'deep link uses one bounded anchor request');click('下一页');await tick();check(ids()[0]==='episode-31'&&ids().length===5,'anchor next page uses continuation cursor');click('上一页');await tick();check(ids()[0]==='episode-21'&&ids().length===10,'anchor previous page restores anchored root range');click('返回最新评论');await tick();check(ids()[0]==='episode-1'&&ids().length===10,'anchor return resets first-page cursor');missing=true;await discuss();check(ids()[0]==='episode-1','unavailable anchor falls back');check(plugin.state.status.textContent.includes('目标评论已不可用'),'unavailable anchor explained');`,
        // v1 accepts no new posts; a held delete is the mutation that must defer a deep link.
        'write completion resets page and defers deep link during mutation': `await setup();click('下一页');await tick();hold=r=>r.options.method==='DELETE';click('删除');click('确认删除');await tick();const send=pending;check(send,'write held');check(Array.from(plugin.state.panel.querySelectorAll('button')).filter(b=>['上一页','下一页'].includes(b.textContent)).every(b=>b.disabled),'paging disabled during mutation');await discuss();hold=null;send.release();await tick();await tick();check(document.querySelector('[data-comment-id="episode-21-later"]')?.classList.contains('tc-highlight'),'deep link queued during mutation survives reload');click('返回最新评论');await tick();check(ids()[0]==='episode-1'&&ids().length===10,'newest page after reset');`,
        'delete reloads newest bounded page': `await setup();click('下一页');await tick();click('删除');click('确认删除');await tick();check(ids()[0]==='episode-1'&&ids().length===10,'delete invalidates current cursor history');click('下一页');await tick();check(ids()[0]==='episode-12'&&ids().length===10,'next page uses refreshed server cursor');`,
        'comments opened before their page has loaded stay open and go to it afterwards': `await setup();plugin.close();plugin.shownView=document.createElement('div');document.body.append(plugin.shownView);
            plugin.openDrawer({Id:'episode',Type:'Episode',Name:'剧集',SeriesName:'作品'});await tick();const drawer=()=>document.getElementById('tigerest-community-drawer'),panel=plugin.state.panel;
            check(drawer()?.contains(panel)&&ids().length===10,'opened');plugin.state.input.value='刚写的话';const asked=requests.length;
            show();await tick();check(drawer()?.contains(panel)&&plugin.state.panel===panel,'still open');check(plugin.state.input.value==='刚写的话'&&requests.length===asked,'as it was');
            plugin.closeDrawer();await tick();check(!drawer()&&document.querySelector('.itemView').contains(panel),'and in its page when closed');
            document.querySelector('.peopleSection').after(Object.assign(document.createElement('i')));await tick();check(document.querySelector('.itemView').contains(panel),'where it stays');
            plugin.openDrawer({Id:'episode',Type:'Episode',Name:'剧集'});show('other-episode');await tick();check(!drawer()&&plugin.state.item.Id==='other-episode','another item takes it along');plugin.shownView.remove();`,
        'a comment that comes or goes lets the others make room, a new page does not move them': `await setup();if(!window.TigerestMotion)await new Promise(r=>document.head.append(Object.assign(document.createElement('script'),{src:'/live.js',onload:r})));
            window.jmpInfo||={settings:{}};const before=jmpInfo.settings.appearance;jmpInfo.settings.appearance={motion:'full'};TigerestMotion.refresh();
            try{
                const moves=id=>plugin.state.list.querySelector('[data-comment-id="'+id+'"]').getAnimations().map(a=>a.effect.getKeyframes()[0].translate).filter(Boolean);
                plugin.state.panel.scrollIntoView();
                const height=plugin.state.list.children[0].offsetHeight;
                click('删除');click('确认删除');await tick();
                check(ids()[0]==='episode-2','the first is gone');check(Math.abs(parseFloat((moves('episode-2')[0]||'').split(' ')[1])-height)<1.5,'the next one comes up from its old place: '+moves('episode-2'));
                roots.episode[1].replies.push({...roots.episode[1].replies[0],id:'late-reply'});click('刷新评论');await tick();
                check(moves('late-reply')[0]==='0px 12px','a new reply rises: '+moves('late-reply'));check(!moves('episode-2').length&&!moves('episode-4').length,'and the comments stay');
                click('下一页');await tick();check(ids().every(id=>!moves(id).length),'a page of others is simply there');
            }finally{jmpInfo.settings.appearance=before||{motion:'off'};TigerestMotion.refresh();}`
    };
    const failures=[];
    for (const [name,code] of Object.entries(cases)) {
        const error=await evaluate(`(async()=>{try{${code};return null;}catch(error){return error.message;}finally{plugin?.destroy();}})()`);
        if(error)failures.push(name+': '+error);
        console.log((error?'FAIL ':'PASS ')+name+(error?' — '+error:''));
    }
    await call('Emulation.setDeviceMetricsOverride',{width:412,height:915,deviceScaleFactor:1,mobile:true});
    const mobile=await evaluate(`(async()=>{await setup();const p=plugin.state.panel,c=document.querySelector('.peopleSection');const result={left:textLeft(p.querySelector('h2')),castLeft:textLeft(c.querySelector('h2')),width:document.documentElement.scrollWidth,viewport:innerWidth};plugin.destroy();return result;})()`);
    assert.ok(Math.abs(mobile.left-mobile.castLeft)<2,'phone heading text aligns: '+JSON.stringify(mobile));
    assert.ok(mobile.width<=mobile.viewport,'phone comments do not overflow horizontally');
    assert.deepEqual(failures,[],'shared comment pagination regressions');
    console.log('PASS mobile alignment and overflow');
}).catch(error=>{console.error(error);process.exitCode=1;});
